-- Expose each producer's private classifier without replacing the selection rules.
local lua = ProjectRoot..'/PZSurvivorToolkit/42/media/lua/'
local root = lua..'client/PZSurvivorToolkit/'
local client = false
local env = setmetatable({
    PZSurvivorToolkit = {ActionQueueOperations = {isCommand = function(a) return a.owned end}},
    isClient = function() return client end,
}, {__index = _G})
local tools = setfenv(assert(loadfile(root..'ActionQueueToolPreparation.lua')), env)()
env.require = function(name)
    if name == 'PZSurvivorToolkit/ActionQueueToolPreparation' then return tools end
    if name == 'PZSurvivorToolkit/CarriedAnimal' then
        return setfenv(assert(loadfile(lua..'shared/'..name..'.lua')), env)()
    end
    assert(name == 'PZSurvivorToolkit/SourceProof')
    return {}
end
local function classifier(name, module)
    local path = root..'ActionQueue'..(module or name..'Restoration')..'.lua'
    local source
    if NativeReadText then
        source = NativeReadText(path)
    else
        local file = assert(io.open(path))
        source = file:read('*a')
        file:close()
    end
    local body, n = source:gsub('return '..name..'%s*$', 'return preparation')
    assert(n == 1)
    return setfenv(assert(loadstring(body)), env)()
end

local function item(id, kind, bag)
    return {getID = function() return id end, getFullType = function() return kind end,
        getContainer = function() return bag end}
end
local function check(name, first, second, worn)
    local classify = classifier(name)
    client = false
    local bag, pocket = {}, {}
    local primary, other = item(1, 'tool', bag), item(2, 'input', pocket)
    local target = {root = {}, [first] = tools.fromSource(primary), [second] = tools.fromSource(other)}
    local move = {Type = 'ISInventoryTransferAction', item = other,
        srcContainer = pocket, destContainer = target.root}
    assert(classify(move, target) == 'gear')
    move.srcContainer = bag
    assert(not classify(move, target), 'swapped bag accepted')
    move.srcContainer, move.item = pocket, item(2, 'input', pocket)
    assert(not classify(move, target), 'SP accepted a replacement object')
    client = true
    assert(classify(move, target) == 'gear', 'Host rejected the replicated input')
    move.item = item(2, 'other', pocket)
    assert(not classify(move, target), 'Host accepted an unrelated item with the same ID')
    local equip = {Type = 'ISEquipWeaponAction', item = primary, primary = true}
    assert(classify(equip, target) == 'gear')
    for _, flag in ipairs({'twoHands', 'fromHotbar', 'alwaysTurnOn'}) do
        equip[flag] = true
        assert(not classify(equip, target), 'unexpected equip mode accepted: '..flag)
        equip[flag] = nil
    end
    equip.primary = false
    assert(not classify(equip, target), 'primary tool allowed in the other hand')
    equip.item = other
    assert((classify(equip, target) == 'gear') == (not worn), 'incorrect secondary grip')
    equip.Type = 'ISWearClothing'
    assert((classify(equip, target) == 'gear') == worn, 'incorrect worn slot')
    local command = {Type = 'ISQueueActionsAction'}
    assert(not classify(command, target), 'foreign command ignored')
    command.owned = true
    assert(classify(command, target) == 'ignore')
end
check('Lamp', 'driver', 'scrap', false)
check('Corpse', 'starter', 'can', false)
check('Wreck', 'torch', 'mask', true)

-- Unlike paired inputs, these menus may first reveal the tool during pickup.
-- A preceding action must never select it, even if it carries an item field.
env.Events = {OnGameStart = {Add = function() end}}
env.instanceof = function(value, class) return class == 'InventoryItem' and value.getID ~= nil end
env.PZSurvivorToolkit.ActionQueuePolicy = {
    isOrdinaryTransfer = function(a) return not a.custom end,
    isCarriedContainer = function(source, actor) return source == actor.bag end,
}
local function carried(name, module, kind, twoHands, effect)
    local classify = classifier(name, module)
    local bag, inventory = {}, {}
    local actor = {bag = bag, getInventory = function() return inventory end}
    local target = {actor = actor, inventory = inventory, effect = effect or 'destroy', toolType = kind}
    local function tool(id)
        local value = item(id, kind, bag)
        value.isBroken = function() return false end
        value.getType = value.getFullType
        value.isRequiresEquippedBothHands = function() return true end
        value.isTwoHandWeapon = function() return true end
        return value
    end
    client = false
    local walk = {Type = 'ISWalkToTimedActionF', item = tool(1)}
    assert(not classify(walk, target), 'unrecognized approach accepted')
    walk.Type = 'ISWalkToTimedAction'
    assert((classify(walk, target) == 'ignore') == (name ~= 'Tire'))
    local move = {Type = 'ISInventoryTransferAction', item = tool(2), srcContainer = bag, destContainer = inventory}
    if name == 'Tire' then
        local other = item(3, 'Base.Pencil', bag)
        assert(not classify({Type = move.Type, item = other, srcContainer = bag, destContainer = inventory}, target),
            'unrelated item claimed the pump pickup')
    end
    assert(classify(move, target) == 'gear', 'approach captured a different item')
    move.destContainer = {}
    assert(not classify(move, target), 'pickup into another inventory accepted')
    move.destContainer = inventory
    move.srcContainer = {}
    assert(not classify(move, target), 'foreign pickup accepted')
    move.srcContainer, move.custom = bag, true
    assert(not classify(move, target), 'custom transfer accepted')
    local equip = {Type = 'ISEquipWeaponAction', item = move.item, primary = true, twoHands = twoHands}
    assert(classify(equip, target) == 'gear')
    if name == 'Construction' then
        equip.item.isRequiresEquippedBothHands = function() return false end
    else
        equip.twoHands = not twoHands
    end
    assert(not classify(equip, target), 'unexpected grip accepted')
    equip.twoHands = name == 'Ground' or effect == 'dig'
    assert(classify(equip, target) == 'gear')
    equip.item = tool(2)
    assert(not classify(equip, target), 'SP accepted a replacement between pickup and equip')
    client = true
    assert(classify(equip, target) == 'gear', 'Host rejected a replacement between pickup and equip')
    equip.item = tool(3)
    assert(not classify(equip, target), 'Host accepted a different item of the same type')
end
carried('Construction', 'Construction', 'Sledgehammer', true)
carried('Ground', 'GroundActions', 'Shovel', true)
carried('Farming', 'FarmingRestoration', 'Shovel', true, 'dig')
carried('Farming', 'FarmingRestoration', 'WateringCan', false, 'water')
carried('Tire', 'TireRestoration', 'Base.TirePump', false)

-- Menus that follow an animal can use a functional walk. It must not
-- select any tool before the actual gear rows arrive.
local follow = classifier('Care', 'AnimalCareRestoration')
local moving = {}
assert(follow({Type='ISWalkToTimedActionF'}, moving) == 'ignore' and not moving.input)

-- Vehicle fuel is tied to the first queued can object. Cleaning can
-- repeat either selected input, including a new proxy for the same item.
do
    local fuel = setfenv(assert(loadfile(root..'ActionQueueVehicleFuel.lua')), env)()
    local cleaning = setfenv(assert(loadfile(root..'ActionQueueCleaning.lua')), env)()
    local policy = env.PZSurvivorToolkit.ActionQueuePolicy
    local bag, inventory, token = {}, {}, {}
    local function pickup(value)
        return {Type='ISInventoryTransferAction', item=value, srcContainer=bag,
            destContainer=inventory, toolkitQueueOperation=token}
    end
    local function check(prepare, kind, isFuel)
        local function candidate()
            local value = item(11, kind, bag)
            value.getFluidContainer = function() return {} end
            value.hasTag = function() return true end
            value.isBroken = function() return false end
            return value
        end
        local selected = candidate()
        local first, repeatRow = pickup(selected), pickup(selected)
        local loan = {action=first, source=bag, item=tools.reference(selected)}
        local queued = true
        local episode = {root=inventory, target={binding={}}, loans={loan},
            queue={indexOf=function(_, row) return queued and row==first and 1 or -1 end}}
        local function duplicate()
            return prepare(repeatRow, episode, policy)=='duplicate'
        end
        assert(duplicate())
        for _,field in ipairs({'srcContainer','destContainer','toolkitQueueOperation','custom'}) do
            local prior = repeatRow[field]
            repeatRow[field] = {}
            assert(not duplicate(), 'suppressed a different pickup: '..field)
            repeatRow[field] = prior
        end
        local ordinary = policy.isOrdinaryTransfer
        policy.isOrdinaryTransfer = function(row) row.destContainer = {}; return true end
        assert(not duplicate(), 'suppressed a pickup redirected during inspection')
        repeatRow.destContainer, policy.isOrdinaryTransfer = inventory, ordinary
        queued = false
        assert(not duplicate(), 'a retired pickup suppressed a live transfer')
        queued = true
        if isFuel then first.item = candidate() else repeatRow.item = candidate() end
        assert(duplicate() == (not isFuel), 'incorrect pickup identity rule')
        first.item, repeatRow.item = selected, selected
        local other = item(12, kind, bag)
        table.insert(episode.loans, 1, {action=pickup(other), source=bag, item=tools.reference(other)})
        assert(duplicate() == (not isFuel), 'incorrect pickup scope')
    end
    env.ItemTag = {CLEAN_STAINS={}}
    check(fuel.preparation, 'Base.PetrolCan', true)
    check(cleaning.preparation, 'Base.Mop', false)

    -- The second transferIfNeeded may arrive while the first pickup is
    -- represented by a command, not the native transfer. A matching item
    -- and operation alone cannot prove this command still owns that row.
    local selected = item(13, 'Base.Mop', bag)
    local first, repeated = pickup(selected), pickup(selected)
    first.transactionId, first.queueList = 0, {{items={selected}}}
    local loan = {action=first, source=bag, item=tools.reference(selected)}
    local queued
    local episode = {actor={bag=bag}, root=inventory, seen={},
        queue={indexOf=function(_, row) return row==queued and 1 or -1 end}}
    local toolkit = env.PZSurvivorToolkit
    toolkit.Settings = {actionQueue=function() return true end}
    toolkit.ActionQueueTidyIntent = {pendingGrip=function() return true end}
    toolkit.ActionQueueOperations.adopt = function(row, owner) row.toolkitQueueOperation=owner end
    env.ISTimedActionQueue = {add=function(row) queued=row end}
    tools.deferPickup(episode, inventory, loan, nil, function() return {character=episode.actor, owned=true} end)
    local function repeats() return tools.repeatsQueuedPickup(repeated, episode, loan, policy) end
    assert(queued and first.ignoreAction and repeats())
    local original = queued
    queued = nil
    assert(not repeats(), 'removed command suppressed a pickup')
    queued = original
    queued.toolkitQueueOperation = {}
    assert(not repeats(), 'reassigned command suppressed a pickup')
    queued.toolkitQueueOperation = token
    first.destContainer = {}
    assert(not repeats(), 'redirected original suppressed a pickup')
    first.destContainer = inventory
    loan.action = pickup(selected)
    assert(not repeats(), 'a different transfer inherited the queued command')
end

-- Policy hooks may reenter while classifying a pickup. The result belongs
-- to the route that was checked, even if the new route also looks valid.
do
    local policy = env.PZSurvivorToolkit.ActionQueuePolicy
    local bag, inventory = {}, {}
    local tool = item(21, 'Base.Shovel', bag)
    local target = {actor={bag=bag}, inventory=inventory, input=tools.reference(tool)}
    local row = {Type='ISInventoryTransferAction', item=tool, srcContainer=bag, destContainer=inventory}
    local carried = policy.isCarriedContainer
    for _,field in ipairs({'item','srcContainer','destContainer'}) do
        local prior = row[field]
        policy.isCarriedContainer = function(source, actor)
            row[field] = {}
            return carried(source, actor)
        end
        assert(not tools.classifyFixed(row, target), 'pickup changed during inspection: '..field)
        row[field] = prior
    end
    policy.isCarriedContainer = carried

    -- Fishing records the selection without keeping the first action.
    local loans = {{item=target.input, source=bag}}
    assert(tools.repeatsPickup(row, loans, inventory, policy))
    row.item = item(22, 'Base.Shovel', bag)
    assert(not tools.repeatsPickup(row, loans, inventory, policy))
    row.item = tool
    local ordinary = policy.isOrdinaryTransfer
    policy.isOrdinaryTransfer = function(a) a.item = item(22, 'Base.Shovel', bag); return true end
    assert(not tools.repeatsPickup(row, loans, inventory, policy), 'substituted pickup was ignored')
    policy.isOrdinaryTransfer = ordinary
end

-- Even after the menu recognizes a stock transfer, only a matching
-- batch pickup can replace it with a capacity-checked return.
do
    local token, bag = {}, {}
    local can = item(11, 'Base.PetrolCan', bag)
    local function keepsTransfer(selected, destination, operation)
        local episode = {clientTool={nativeReturnOrder='after-cleanup'}, deviceFuelBatch=true,
            body={toolkitQueueOperation=token}, loans={{item=tools.reference(can), source=bag}}}
        local action = {item=selected, destContainer=destination, toolkitQueueOperation=operation}
        local accepted = tools.observeNativeReturn(episode, action)
        assert(not action.ignoreAction, 'replaced an unproven batch return')
        if operation ~= token then
            assert(not accepted and not episode.trailingReturn, 'claimed a transfer from another operation')
        else
            assert(accepted and episode.trailingReturn == action, 'lost the existing stock return')
        end
    end
    keepsTransfer(item(12, 'Base.PetrolCan', bag), bag, token)
    keepsTransfer(can, {}, token)
    keepsTransfer(can, bag, {})
end

-- A matching ID alone is insufficient at start. The primary grip has to be
-- the live root member, even if an old Host replica still exists elsewhere.
local inventory, actor = {}, {}
local original = item(42, 'Base.Shovel', inventory)
local replica = item(42, 'Base.Shovel', inventory)
local target = {actor=actor, inventory=inventory, input=tools.reference(original)}
actor.getPrimaryHandItem = function(self) return self.grip end
actor.getSecondaryHandItem = function(self) return self.secondary end
actor.getInventory = function(self) return self.inventory end
inventory.getItemById = function(self) return self.current end
actor.inventory, actor.grip, inventory.current = inventory, original, original
client = false
assert(tools.heldPrimary(target) == original)
actor.grip, inventory.current = replica, replica
assert(not tools.heldPrimary(target), 'SP accepted a foreign shovel')
client = true
assert(tools.heldPrimary(target) == replica, 'Host lost the current replica')
actor.secondary = original
assert(not tools.heldPrimary(target, true), 'a stale secondary proxy authorized a two-handed grip')
assert(tools.heldPrimary(target) == replica, 'a one-handed action claimed the secondary hand')
actor.secondary = replica
assert(tools.heldPrimary(target, true) == replica, 'Host lost the current two-handed grip')
actor.grip = original
assert(not tools.heldPrimary(target), 'a stale hand proxy authorized restoration')
actor.grip, actor.inventory = replica, {}
assert(not tools.heldPrimary(target), 'a replaced inventory authorized restoration')
