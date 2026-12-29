-- Exercise the stock producers and completion bodies. The effects below are the
-- Java inventory, part slot and network delivery boundaries of the source test.
if not NativeActionRoot then
    if TestCoverage then TestCoverage('source-contract', 'skipped', 'Vehicle part checks need installed game Lua.') end
    return
end

local create = assert(loadfile(ProjectRoot .. '/tests/support/borrowing_composition.lua'))()
local menuFile = 'client/Vehicles/ISUI/ISVehiclePartMenu.lua'
local utilsFile = 'server/Vehicles/Vehicles.lua'
local function loadVehicleSources(e, native, nativeFunction)
    local gameFilesInput = e.getGameFilesInput
    -- B42 returns DataInputStream: readLine maps every source byte to a
    -- character. Preserve those Latin-1 units inside Lupa's UTF-8 strings.
    e.getGameFilesInput = function(path)
        local input = gameFilesInput(path)
        if not input then return end
        return {close=function() return input:close() end, readLine=function()
            local line = input:readLine()
            if line == nil then return end
            return (line:gsub('[\128-\255]', function(character)
                local code = string.byte(character)
                return string.char(192 + math.floor(code / 64), 128 + code % 64)
            end))
        end}
    end
    e.triggerEvent, e.sendEquip = function() end, function() end
    e.ISVehicleMechanics = {cheat=false}
    e.ISVehiclePartMenu = {}
    e.VehicleUtils = {}
    e.ISMoveableSpriteProps = {}
    for _, name in ipairs({'toPlayerInventory', 'transferRequiredItems', 'equipRequiredItems', 'onInstallPart', 'onUninstallPart'}) do
        nativeFunction(menuFile, 'function ISVehiclePartMenu.' .. name .. '(')
    end
    for _, name in ipairs({'getItems', 'getItemScripts', 'getPerksTableForChr', 'calculateInstallationSuccess'}) do
        nativeFunction(utilsFile, 'function VehicleUtils.' .. name .. '(')
    end
    nativeFunction('client/ISUI/ISWorldObjectContextMenu.lua', 'function ISWorldObjectContextMenu.transferIfNeeded(')
    nativeFunction('client/ISUI/ISWorldObjectContextMenu.lua', 'ISWorldObjectContextMenu.equip = function(')
    native('client/Vehicles/TimedActions/ISPathFindAction.lua')
    for _, kind in ipairs({'ISOpenVehicleDoor', 'ISCloseVehicleDoor', 'ISInstallVehiclePart', 'ISUninstallVehiclePart'}) do
        native('shared/Vehicles/TimedActions/' .. kind .. '.lua')
    end
    if not CleanUIInventoryContextMenuSource then
        nativeFunction('client/ISUI/ISInventoryPaneContextMenu.lua', 'ISInventoryPaneContextMenu.wearItem = function(')
    end
end

local function fixture(client, installing, explicitSource, extraMaterial, composedGrip, editor, shelf, manualPrimary)
    local f = create(client, {p4=false, carried=not shelf, anchored=shelf, queue=editor ~= false,
        cleanUISelectorSource=CleanUIInventoryPaneSource, cleanUIContextSource=CleanUIInventoryContextMenuSource,
        beforeQueueLoad=loadVehicleSources})
    local e, actor = f.env, f.player
    local function noop() end
    e.require('PZSurvivorToolkit/ActionQueueTidyIntent')
    e.require('PZSurvivorToolkit/ActionQueueWorldScrap')
    e.Perks = {Mechanics='Mechanics'}
    e.IsoObjectChange = {MECHANIC_ACTION_DONE='done'}
    e.sendRemoveItemFromContainer, e.sendAddItemToContainer, e.playServerSound, e.addXp = noop, noop, noop, noop
    e.ZombRand = function(maximum) return maximum == 100 and 0 or 5 end
    local nativeTime = e.getGameTime()
    nativeTime.getCalender = function() return {getTimeInMillis=function() return 100 end} end
    e.getGameTime = function() return nativeTime end
    e.getItem = function(name) return {getFullName=function() return name end} end
    actor.isMechanicsCheat = function() return false end
    actor.removeFromHands, actor.addMechanicsItem = noop, noop
    actor.sendObjectChange = function(_, _, result) f.nativeSuccess = result.success end
    local vehicle = {getMechanicalID=function() return 100 end, transmitPartItem=noop, transmitPartCondition=noop}
    local battery = f.tool(2801, 'Base.CarBattery1', f.source)
    local screwdriver = f.tool(2802, 'Base.Screwdriver', manualPrimary == 'root' and f.inventory or f.source)
    local function condition(item)
        item.condition = 80
        item.getCondition = function(self) return self.condition end
        item.setCondition = function(self, value) self.condition = value end
        item.getTags = function() return {toArray=function() return {} end} end
    end
    condition(screwdriver)
    condition(battery)
    battery.setItemCapacity = noop
    if not installing then battery.container = nil end
    local requirements = {time=150,items={{type='Base.Screwdriver', keep=true,
        equip=composedGrip or 'primary', count=1}}}
    if composedGrip then
        -- The stock battery template uses a tag. An unavailable script can
        -- precede the selected kind in the native candidate list.
        requirements.items[1].type = nil
        requirements.items[1].tags = {split=function() return {'base:screwdriver'} end}
        e.ResourceLocation = {of=function(tag) return tag end}
        e.ItemTag.get = function(tag) return tag end
        e.getScriptManager = function()
            return {getItemsTag=function(_, tag)
                assert(tag == 'base:screwdriver')
                return f.list({e.getItem('Base.OtherDriver'), e.getItem('Base.Screwdriver')})
            end}
        end
    end
    if extraMaterial then
        local material = f.tool(2803, 'Base.ScrapMetal', f.source)
        condition(material)
        requirements.items[2] = {type='Base.ScrapMetal', count=1}
        f.material = material
    end
    local part = {item=not installing and battery or nil, condition=80}
    part.getVehicle = function() return vehicle end
    part.getId = function() return 'Battery' end
    part.getArea = function() return 'Engine' end
    part.getWheelIndex = function() return 0 end
    part.getInventoryItem = function(self) return self.item end
    part.setInventoryItem = function(self, item) self.item = item end
    part.getCondition = function(self) return self.condition end
    part.setCondition = function(self, value)
        self.condition = value
        if self.item then self.item:setCondition(value) end
    end
    part.getContainerContentAmount = function() return 0 end
    part.getTable = function() return requirements end
    vehicle.getPartById = function(_, name) if name == 'Battery' then return part end end
    vehicle.getSquare = function() return f.origin end
    f.ground = {}
    f.origin.getWorldObjects = function() return f.list({}) end
    f.adjacent.getWorldObjects = function() return f.list(f.ground) end
    f.adjacent.AddWorldInventoryItem = function(_, item)
        table.insert(f.ground, {getItem=function() return item end})
    end
    e.ISTransferAction.GetDropItemOffset = function() return 0, 0, 0 end
    e.VehicleUtils.getContainers = function() return {f.source} end
    local scrap = e.PZSurvivorToolkit.ActionQueueWorldScrap
    if not composedGrip then
        scrap.vehiclePart = function(callback, character, target, binding, ...)
            assert(character == actor)
            f.target, f.binding = target, binding
            target.binding = binding
            return callback(...)
        end
    else
        f.initialPrimary = f.tool(2810, 'Base.Pen', f.inventory)
        f.initialSecondary = f.tool(2811, 'Base.Pencil', f.inventory)
        if manualPrimary then
            condition(f.bag)
            condition(f.initialPrimary)
            condition(f.initialSecondary)
            e.VehicleUtils.getContainers = function() return {f.inventory, f.source} end
        end
        actor.primary, actor.secondary = f.initialPrimary, f.initialSecondary
        actor.isEquipped = function(self, item) return self.primary == item or self.secondary == item end
        actor.faceThisObject = noop
        local worn = actor:getWornItems()
        worn.contains = function() return false end
        if manualPrimary == 'bag' then
            worn.contains = function(_, item) return item == f.bag end
            actor.isEquippedClothing = function(_, item) return worn:contains(item) end
            actor.getClothingItem_Back = function() return f.bag end
        end
        actor.getWornItems = function() return worn end
        e.getPlayerData = e.getPlayerData or function() end
        actor.getPathFindBehavior2 = function()
            return {pathToVehicleArea=noop, cancel=noop}
        end
    end
    local previous = #(f.events.OnGameStart or {})
    e.require('PZSurvivorToolkit/VehicleMechanics')
    for index = previous+1, #f.events.OnGameStart do f.events.OnGameStart[index]() end
    local integration = e.require('PZSurvivorToolkit/ActionQueueVehicleParts')
    assert(integration.install(), 'stock vehicle part source gates rejected the fixture')
    local rows = composedGrip and f.queue.queue or {}
    if not composedGrip then e.ISTimedActionQueue.add = function(action) rows[#rows + 1] = action end end
    local selected = e.ISVehiclePartMenu[installing and 'onInstallPart' or 'onUninstallPart']
    if explicitSource then
        local native = e.ISUninstallVehiclePart.new
        e.ISUninstallVehiclePart.new = function(...) return native(...) end
    end
    if manualPrimary then
        f.manualPickup, f.manualEquip = f.queueManualEquip(screwdriver)
        assert((f.manualPickup ~= nil) == (manualPrimary == 'bag') and actor.primary == f.initialPrimary)
    end
    selected(actor, part, installing and battery or nil)
    f.rows, f.part, f.battery, f.screwdriver = rows, part, battery, screwdriver
    return f
end

local function prepare(client, installing)
    local f = fixture(client, installing)
    local binding, target = assert(f.binding, 'producer bypassed'), f.target
    local count, body = 0
    for _, action in ipairs(f.rows) do
        if action.Type == binding.body then
            assert(binding.matchesBody(action, target))
            body = action
        else
            local role = binding.preparation(action, target)
            if action.item == f.battery then
                assert(role ~= 'gear', 'the selected part became a borrowed tool')
            elseif action.item == f.screwdriver then
                assert(role == 'gear', 'lost actual screwdriver pickup/equip')
                count = count + 1
            end
        end
    end
    assert(count == 2 and body, 'stock producer lost required tool preparation or body')
    f.player.square = f.adjacent -- Menu opened before walking to the engine.
    f.screwdriver.container, f.player.primary = f.inventory, f.screwdriver
    if installing then f.battery.container = f.inventory end
    local snapshot = assert(binding.observeStarted(body, target), 'real initial part state was unrecognized')
    return f, body, snapshot
end

local function finish(f, body, snapshot)
    assert(body:complete(), 'stock completion unexpectedly refused')
    if f.binding.observeCompleted then f.binding.observeCompleted(body, f.target, snapshot) end
end

for _, mode in ipairs({'sp', 'host'}) do
    local client = mode == 'host'
    for _, actionKind in ipairs({'uninstall', 'install'}) do
        local installing = actionKind == 'install'
        local f, body, snapshot = prepare(client, installing)
        assert(not f.binding.paid(body, f.target, snapshot), 'pre-attempt state counted as a completed result')
        finish(f, body, snapshot)
        assert(f.nativeSuccess == true and f.binding.paid(body, f.target, snapshot), 'successful stock result was not recognized')
        assert((f.part.item == f.battery) == installing and (f.battery.container == f.inventory) ~= installing,
            'installed and uninstalled part must have exactly the native destination')
        local foreign = f.tool(2899, 'Base.CarBattery1', f.inventory)
        if installing then f.part.item = foreign else f.battery.container = nil end
        assert(not f.binding.paid(body, f.target, snapshot), 'a different part or missing native output earned cleanup')
    end
    for _, actionKind in ipairs({'uninstall', 'install'}) do
        local installing = actionKind == 'install'
        local f, body, snapshot = prepare(client, installing)
        -- The base complete method returns true even though the game rolled
        -- a failure. The selected part may be damaged in its original slot.
        f.env.VehicleUtils.calculateInstallationSuccess = function() return 0, 100 end
        finish(f, body, snapshot)
        assert(f.nativeSuccess == false and f.battery:getCondition() < snapshot.condition)
        assert(f.binding.paid(body, f.target, snapshot), 'lost the completed, damage-proven failed attempt')
        assert((f.part.item == f.battery) ~= installing, 'failed roll moved the selected part')
    end
    local f, body, snapshot = prepare(client, true)
    f.env.VehicleUtils.calculateInstallationSuccess = function() return 0, 0 end
    finish(f, body, snapshot)
    assert(f.nativeSuccess == false and f.battery:getCondition() == snapshot.condition)
    assert((f.binding.paid(body, f.target, snapshot) == true) ~= client,
        'an unchanged Host endpoint needs native completion evidence')
    if client then
        for _,state in ipairs({'started','canceled','rejected'}) do
            assert(not f.binding.paid(body,f.target,snapshot,state), 'uncompleted install released its tool')
        end
        assert(f.binding.paid(body,f.target,snapshot,'completed'), 'missed completed stock roll retaining the same item')
        f.battery.container = nil
        local replica = f.tool(f.battery:getID(), 'Base.CarBattery2', f.inventory)
        replica.getCondition = function() return snapshot.condition end
        assert(not f.binding.paid(body, f.target, snapshot, 'completed'), 'wrong item type counted as a returned part')
        replica.container = nil
        local returned = f.tool(f.battery:getID(), f.battery:getFullType(), f.inventory)
        returned.getCondition = replica.getCondition
        assert(not f.binding.paid(body, f.target, snapshot), 'new replica alone was accepted as an install result')
        assert(f.binding.paid(body, f.target, snapshot, 'completed'), 'missed the completed install with a replaced replica')
        f.part.item = returned
        assert(not f.binding.paid(body, f.target, snapshot, 'completed'), 'duplicated location counted as a completed result')
    end
    -- A Host inventory may receive a new replica while the old hand proxy
    -- stays visible. Its identity must still be the one selected by the menu.
    local held, install = prepare(client, true)
    local old = held.screwdriver
    old.container = nil
    local current = held.tool(old:getID(), old:getFullType(), held.inventory)
    assert((held.binding.observeStarted(install, held.target) ~= nil) == client,
        'only Host may replace a selected tool with another replica')
    old.id = old.id + 100
    assert(not held.binding.observeStarted(install, held.target),
        'a stale hand proxy changed the ID of the selected tool')
    held.player.primary = current
    assert((held.binding.observeStarted(install, held.target) ~= nil) == client,
        'the original selection must survive a stale proxy change')
    current.getFullType = function() return 'Base.Pen' end
    assert(not held.binding.observeStarted(install, held.target),
        'a different tool type occupied the original slot')
    local ground, removal, atEngine = prepare(client, false)
    ground.inventory.room = false
    finish(ground, removal, atEngine)
    assert(#ground.ground == 1 and ground.ground[1]:getItem() == ground.battery)
    assert(ground.binding.paid(removal, ground.target, atEngine),
        'full inventory must preserve the native ground drop at the engine')
    local materials = fixture(client, true, false, true)
    local observed
    for _, action in ipairs(materials.rows) do
        if action.item == materials.material then
            observed = materials.binding.preparation(action, materials.target)
        end
    end
    assert(observed == 'ignore', 'a transferred recipe material must not become a tool loan')
    local custom = fixture(client, false, true)
    assert(not custom.binding and #custom.rows > 0, 'custom removal constructor must keep its own path')
end

local function runQueue(f, client, shelf, started)
    local finished = {}
    for index = 1, 45 do
        local action = f.queue.current
        if not action then break end
        assert(index < 45, 'composed vehicle operation failed to settle')
        if action.Type == 'ISInventoryTransferAction' then f.advance(1000) end
        for attempt = 1, 3 do
            if not action:waitToStart() then break end
            assert(attempt < 3, 'composed native command remained blocked: ' .. action.Type .. ' client=' .. tostring(client)
                .. ' index=' .. index
                .. ' primary=' .. tostring(f.player.primary and f.player.primary:getFullType())
                .. ' secondary=' .. tostring(f.player.secondary and f.player.secondary:getFullType()))
        end
        if action.Type == 'ISPathFindAction' then
            action.action.setPathfinding = function() end
            action.action.setAllowedWhileDraggingCorpses = function() end
        end
        if action.Type == 'ISEquipWeaponAction' then
            assert(not action:isAlreadyEquipped(), 'a redundant equip reached its native queue slot')
        end
        if action.Type == 'ISInstallVehiclePart' then
            f.player.square = f.adjacent
            if shelf == 'removed' then
                table.remove(f.source:getParent().fixtureObjects)
                f.source.available = false
            end
        end
        f.start(action)
        if started and started(action) == 'stopped' then break end
        if client then
            if action.Type == 'ISInventoryTransferAction' then
                if action.transactionId ~= 0 then f.deliver(action) end
            elseif action.Type == 'ISEquipWeaponAction' then
                assert(action:complete())
                f.acknowledge(action, 'completed')
            elseif action.Type == 'ISReadABook' then
                -- Host perform is client-side. Reading happens in the server callback.
                assert(action:complete())
            elseif action.Type == 'ISInstallVehiclePart' or action.Type == 'ISUninstallVehiclePart' or action.Type == 'ISUnequipAction' then
                action.toolkitNativeTransaction, action.toolkitNativeKind = 60 + index, action.Type
                f.acknowledge(action, 'started')
                assert(action:complete())
                f.acknowledge(action, 'completed')
            end
        end
        f.dispatch(action, 'perform')
        finished[action] = true
    end
    assert(f.part.item == f.battery and f.battery.container ~= f.inventory,
        'secondary-tool restoration replayed or returned the installed part')
    return finished
end

-- The queued manual equip satisfies the stock job's later request for the same
-- screwdriver. It stays in the player's chosen hand after the installation.
local function checkLateSatisfiedEquip(client, editor, source, changeGrip)
    local f = fixture(client, true, false, false, 'primary', editor, nil, source)
    local book = f.book(2812, f.inventory)
    f.env.ISInventoryPaneContextMenu.readItem(book, 0)
    local tail = f.queue.queue[#f.queue.queue]
    local pickups, equips, installs, changed = 0, 0, 0, false
    if changeGrip then
        f.afterEquip(f.screwdriver, function()
            if changed then return end
            changed, f.player.primary = true, f.initialPrimary
        end)
    end
    local finished = runQueue(f, client, nil, function(action)
        if action.item == f.screwdriver then
            if action.Type == 'ISInventoryTransferAction' and action.destContainer == f.inventory then
                assert(action == f.manualPickup, 'the stock job allocated a redundant screwdriver pickup')
                pickups = pickups + 1
            elseif action.Type == 'ISEquipWeaponAction' then equips = equips + 1 end
        end
        if action.Type == 'ISInstallVehiclePart' then
            installs = installs + 1
            assert(f.player.primary == f.screwdriver and f.player.secondary == f.initialSecondary)
        end
    end)
    local moves = 0
    for _, effect in ipairs(f.effects) do
        if effect.item == f.screwdriver then
            assert(effect.destination == f.inventory, 'the stock job returned the manual screwdriver')
            moves = moves + 1
        end
    end
    local expectedPickups = f.manualPickup and 1 or 0
    assert(pickups == expectedPickups and moves == expectedPickups and (not f.manualPickup or finished[f.manualPickup]),
        'the manual screwdriver pickup did not move the exact item once')
    assert(finished[f.manualEquip] and equips == (changeGrip and 2 or 1) and installs == 1 and f.part.item == f.battery,
        'the stock job lost its single installation or used the wrong number of equips')
    local expected = changeGrip and f.initialPrimary or f.screwdriver
    assert(f.screwdriver.container == f.inventory and f.player.primary == expected
        and f.player.secondary == f.initialSecondary, 'cleanup changed the grip from before installation')
    assert(finished[tail] and f.player.readItem == book and f.player.readCount == 1,
        'the redundant gear request interrupted the independent reader, client=' .. tostring(client)
            .. ' finished=' .. tostring(finished[tail]) .. ' count=' .. tostring(f.player.readCount))
end

-- A stock secondary-tool operation and a later explicit same-tool selection
-- share the actual Queue/Settlement pipeline. The temporary grip must release
-- before native equip, whose already-satisfied result would clear its tail.
local function checkSecondary(client, editor, shelf)
    local f = fixture(client, true, false, false, 'secondary', editor, shelf)
    local e = f.env
    local explicit
    if not shelf then
        e.ISInventoryPaneContextMenu.OnSecondWeapon({f.screwdriver}, 0)
        explicit = f.queue.queue[#f.queue.queue]
        assert(explicit.Type == 'ISEquipWeaponAction' and explicit.item == f.screwdriver and not explicit.primary,
            'explicit secondary tool intent lost its native action')
    end
    e.ISInventoryPaneContextMenu.readItem(f.book(2812, f.inventory), 0)
    local tail = f.queue.queue[#f.queue.queue]
    local finished = runQueue(f, client, shelf)
    if explicit then
        assert(f.player.secondary == f.screwdriver and f.screwdriver.container == f.inventory and #f.effects == 2
            and finished[explicit], 'cleanup displaced explicit secondary tool choice')
    else
        local destination = shelf == 'available' and f.source or f.inventory
        assert(f.screwdriver.container == destination and f.player.secondary == f.initialSecondary,
            'external tool or previous grip ended in the wrong place')
    end
    assert(f.player.primary == f.initialPrimary and finished[tail], 'unrelated primary hand or independent tail lost')
end

-- The second menu opens after the first equip. Stock equipRequiredItems
-- omits the equip row when its chosen screwdriver is already in that hand.
local function checkReuse(client, editor, grip, variant)
    local f = fixture(client, true, false, false, grip, editor, 'available')
    local e, rows = f.env, f.queue.queue
    local nextPart, output, approach, body, tail, selected
    local installing = variant == 'install'
    local early = variant == 'queued-tool'
    local keepGrip = variant == 'stopped' or variant == 'override'
    local reset = keepGrip or variant == 'unselected' or variant == 'stale'
        or variant == 'area' or variant == 'changed-override'
    local finished = runQueue(f, client, 'available', function(action)
        local preparing = action.Type == 'ISEquipWeaponAction' and action.item == f.screwdriver
        local installingFirst = action.Type == 'ISInstallVehiclePart' and action.part == f.part
        if not nextPart and (early and preparing or not early and installingFirst) then
            assert((f.player[grip] == f.screwdriver) ~= early and f.screwdriver.container == f.inventory)
            local vehicle = f.part:getVehicle()
            output = f.tool(2820, 'Base.CarBattery2')
            output.getCondition, output.setItemCapacity = f.battery.getCondition, f.battery.setItemCapacity
            output.container, output.condition = nil, 80
            nextPart = {item=output, getId=function() return 'Other' end}
            for key, value in pairs(f.part) do if not nextPart[key] then nextPart[key] = value end end
            if installing then nextPart.item, output.container = nil, f.inventory end
            local lookup = vehicle.getPartById
            vehicle.getPartById = function(self, id)
                if id == 'Other' then return nextPart end
                return lookup(self, id)
            end
            selected = f.screwdriver
            if variant == 'other' then
                selected = f.tool(2821, 'Base.Screwdriver', f.inventory)
                selected.getCondition, selected.getTags = f.screwdriver.getCondition, f.screwdriver.getTags
                selected.condition = 80
            end
            local candidates = variant == 'other' and {selected, f.screwdriver} or {selected}
            if variant == 'unselected' then candidates = {} end
            e.VehicleUtils.getContainers = function()
                return {{getItems=function() return f.list(candidates) end}}
            end
            local override = variant == 'override' or variant == 'changed-override'
            local uninstall = {area='TruckBed', items=nextPart:getTable('uninstall').items}
            if override then
                local getTable = nextPart.getTable
                nextPart.getTable = function(self, key)
                    if key == 'uninstall' then return uninstall end
                    return getTable(self, key)
                end
            end
            if early then
                -- The first pickup put the tool in inventory, but its equip
                -- has not finished. Only the later stock job will still need it.
                e.ISInventoryPaneContextMenu.OnPrimaryWeapon({selected}, 0)
                assert(rows[#rows].Type == 'ISEquipWeaponAction' and rows[#rows].item == selected)
            end
            local first = #rows + 1
            if installing then e.ISVehiclePartMenu.onInstallPart(f.player, nextPart, output)
            else e.ISVehiclePartMenu.onUninstallPart(f.player, nextPart) end
            if variant == 'stale' then vehicle.getPartById = lookup end
            approach = rows[first]
            if override then assert(approach.goal[3] == uninstall.area) end
            if variant == 'changed-override' then
                uninstall.area = 'PassengerSeat'
            elseif variant == 'area' or variant == 'override' then
                nextPart.getArea = function() return 'PassengerSeat' end
            end
            for index = first, #rows do
                if rows[index].part == nextPart then body = rows[index] end
            end
            assert(approach.Type == 'ISPathFindAction' and body.Type == (installing and 'ISInstallVehiclePart' or 'ISUninstallVehiclePart'))
            if early then
                assert(rows[first+1].Type == 'ISQueueActionsAction' and rows[first+2] == body)
                table.remove(rows, first-1) -- Withdraw just the pending manual grip.
            elseif variant == 'other' then
                assert(rows[first+1].Type == 'ISEquipWeaponAction' and rows[first+1].item == selected)
            else
                assert(rows[first+1] == body, 'native equip should have been a no-op')
            end
            if variant == 'removed' then table.remove(rows) end
            e.ISInventoryPaneContextMenu.readItem(f.book(2822, f.inventory), 0)
            tail = rows[#rows]
        elseif variant == 'late-removed' and body and action.Type == 'ISQueueActionsAction'
            and not body.action and f.queue:indexOf(body)>1 then
            -- A queue edit can arrive after the return command expands but
            -- before completion admits the next native action.
            table.remove(rows, f.queue:indexOf(body))
        elseif action == approach and reset then
            local expected = keepGrip and f.inventory or f.source
            assert(f.screwdriver.container == expected, 'a stale part or unselected tool delayed the return')
            e.BehaviorResult = {Failed='failed', Succeeded='succeeded'}
            f.player.pressedCancelAction = function() return false end
            f.player.getPathFindBehavior2 = function()
                return {update=function() return e.BehaviorResult.Failed end, cancel=function() end}
            end
            action:update()
            f.stop(action, true)
            return 'stopped'
        elseif action == approach and early then
            assert(selected.container == f.inventory, 'the first job returned a tool still needed by a deferred equip')
        elseif action == approach and variant and not installing then
            assert(f.screwdriver.container == f.source, 'an unrelated or removed consumer withheld a return')
        elseif action == body then
            assert(selected.container == f.inventory and f.player[grip] == selected,
                'the first job returned the selected screwdriver before the next vehicle part')
        end
    end)
    if reset then
        assert(not f.queue.current and #rows == 0 and not finished[body] and not finished[tail])
        assert(nextPart.item == output, 'full reset changed the second part')
        if keepGrip then
            assert(f.player[grip] == f.screwdriver and f.screwdriver.container == f.inventory,
                'full reset must leave the borrowed tool in hand')
        end
        return
    end
    local finalContainer = early and f.inventory or f.source
    assert(finished[tail] and f.screwdriver.container == finalContainer, 'lost the final tool destination or independent reading')
    if early then
        assert(not f.player.primary and f.player.secondary == f.initialSecondary and f.player.readCount == 1,
            'the withdrawn request changed the final hands or replayed the independent reader')
    end
    if installing then
        assert(finished[body] and nextPart.item == output and not output.container, 'lost the second installed part')
    elseif variant == 'removed' or variant == 'late-removed' then
        assert(not finished[body] and nextPart.item == output, 'removed job affected the vehicle')
    else
        assert(finished[body] and not nextPart.item and output.container == f.inventory,
            'lost the uninstalled part or changed its destination')
    end
    if not variant or installing then
        assert(f.player.primary == f.initialPrimary and f.player.secondary == f.initialSecondary,
            'borrowed tool restoration lost the original grips')
    end
end

local function checkPairedStockToolPreparation(client)
    local f = fixture(client, false)
    local e, player = f.env, f.player
    e.PZSurvivorToolkit.Settings.automaticRestoration = function() return false end
    e.VehicleUtils.getContainers = function() return {f.inventory} end
    local tool = f.tool(2896, 'Base.Screwdriver', f.inventory)
    tool.getCondition = function() return 10 end
    tool.getTags = function() return {toArray=function() return {} end} end
    local replacement = f.tool(2897, 'Base.CarBattery1', f.inventory)
    replacement.getCondition = tool.getCondition
    replacement.getTags = tool.getTags
    f.bag.getCondition = tool.getCondition
    f.bag.getTags = tool.getTags
    for _, prepared in ipairs({false, true}) do
        player.primary = prepared and tool or nil
        local equips = {}
        e.ISTimedActionQueue.add = function(action)
            if action.Type == 'ISEquipWeaponAction' then equips[#equips + 1] = action end
        end
        e.ISVehiclePartMenu.onUninstallPart(player, f.part)
        e.ISVehiclePartMenu.onInstallPart(player, f.part, replacement)
        if prepared then
            assert(#equips == 0, 'both stock callbacks must reuse the held tool')
        else
            assert(#equips == 2 and equips[1].item == tool and equips[2].item == tool
                and equips[1].primary and equips[2].primary, 'stock callbacks no longer queue duplicate initial equips')
            player.primary = tool
            assert(equips[2]:complete() == false, 'already-satisfied equip no longer reports failed completion')
        end
    end
end

for _, mode in ipairs({'sp', 'host'}) do
    checkPairedStockToolPreparation(mode == 'host')
    for _, editor in ipairs({true, false}) do
        checkLateSatisfiedEquip(mode == 'host', editor, 'root')
        checkLateSatisfiedEquip(mode == 'host', editor, 'bag')
        checkLateSatisfiedEquip(mode == 'host', editor, 'bag', true)
    end
    checkReuse(mode == 'host', true, 'primary')
    checkReuse(mode == 'host', false, 'secondary')
    checkReuse(mode == 'host', true, 'primary', 'queued-tool')
    checkReuse(mode == 'host', true, 'primary', 'removed')
    checkReuse(mode == 'host', true, 'primary', 'other')
    checkReuse(mode == 'host', false, 'primary', 'install')
    checkReuse(mode == 'host', false, 'primary', 'stopped')
    checkReuse(mode == 'host', true, 'primary', 'stopped')
    checkReuse(mode == 'host', true, 'primary', 'unselected')
    checkReuse(mode == 'host', true, 'primary', 'stale')
    checkReuse(mode == 'host', true, 'primary', 'area')
    checkReuse(mode == 'host', true, 'primary', 'override')
    checkReuse(mode == 'host', true, 'primary', 'changed-override')
    checkReuse(mode == 'host', true, 'primary', 'late-removed')
    checkSecondary(mode == 'host', true)
    checkSecondary(mode == 'host', false)
    checkSecondary(mode == 'host', true, 'available')
    checkSecondary(mode == 'host', true, 'removed')
end

if TestCoverage then TestCoverage('source-contract', 'passed') end
print('Stock vehicle-part producers, borrowed gear and physical part outcomes passed.')
