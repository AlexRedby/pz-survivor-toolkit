-- Expose each producer's private classifier without replacing the selection rules.
local root = ProjectRoot..'/PZSurvivorToolkit/42/media/lua/client/PZSurvivorToolkit/'
local client = false
local env = setmetatable({
    PZSurvivorToolkit = {ActionQueueOperations = {isCommand = function(a) return a.owned end}},
    isClient = function() return client end,
}, {__index = _G})
local tools = setfenv(assert(loadfile(root..'ActionQueueToolPreparation.lua')), env)()
env.require = function(name)
    if name == 'PZSurvivorToolkit/ActionQueueToolPreparation' then return tools end
    assert(name == 'PZSurvivorToolkit/SourceProof')
    return {}
end
local function classifier(name)
    local path = root..'ActionQueue'..name..'Restoration.lua'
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
