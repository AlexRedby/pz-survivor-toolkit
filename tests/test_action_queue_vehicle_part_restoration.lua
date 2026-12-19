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

local function fixture(client, installing, explicitSource, extraMaterial, composedSecondary, editor, shelf)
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
    local screwdriver = f.tool(2802, 'Base.Screwdriver', f.source)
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
        equip=composedSecondary and 'secondary' or 'primary', count=1}}}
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
    if not composedSecondary then
        scrap.vehiclePart = function(callback, character, target, binding, ...)
            assert(character == actor)
            f.target, f.binding = target, binding
            target.binding = binding
            return callback(...)
        end
    else
        f.initialPrimary = f.tool(2810, 'Base.Pen', f.inventory)
        f.initialSecondary = f.tool(2811, 'Base.Pencil', f.inventory)
        actor.primary, actor.secondary = f.initialPrimary, f.initialSecondary
        actor.isEquipped = function(self, item) return self.primary == item or self.secondary == item end
        actor.faceThisObject = noop
        e.getPlayerData = e.getPlayerData or function() end
        actor.getPathFindBehavior2 = function()
            return {pathToVehicleArea=noop, cancel=noop}
        end
    end
    local integration = e.require('PZSurvivorToolkit/ActionQueueVehicleParts')
    assert(integration.install(), 'stock vehicle part source gates rejected the fixture')
    local rows = composedSecondary and f.queue.queue or {}
    if not composedSecondary then e.ISTimedActionQueue.add = function(action) rows[#rows + 1] = action end end
    local selected = e.ISVehiclePartMenu[installing and 'onInstallPart' or 'onUninstallPart']
    if explicitSource then
        local native = e.ISUninstallVehiclePart.new
        e.ISUninstallVehiclePart.new = function(...) return native(...) end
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

-- A stock secondary-tool operation and a later explicit same-tool selection
-- share the actual Queue/Settlement pipeline. The temporary grip must release
-- before native equip, whose already-satisfied result would clear its tail.
local function checkSecondary(client, editor, shelf)
    local f = fixture(client, true, false, false, true, editor, shelf)
    local e = f.env
    local body
    for _, action in ipairs(f.queue.queue) do
        if action.Type == 'ISInstallVehiclePart' then body = action end
    end
    assert(body, 'composed stock install lost its body')
    local explicit
    if not shelf then
        e.ISInventoryPaneContextMenu.OnSecondWeapon({f.screwdriver}, 0)
        explicit = f.queue.queue[#f.queue.queue]
        assert(explicit.Type == 'ISEquipWeaponAction' and explicit.item == f.screwdriver and not explicit.primary,
            'explicit secondary tool intent lost its native action')
    end
    e.ISInventoryPaneContextMenu.readItem(f.book(2812, f.inventory), 0)
    local tail = f.queue.queue[#f.queue.queue]
    local finished = {}
    for index = 1, 45 do
        local action = f.queue.current
        if not action then break end
        assert(index < 45, 'composed secondary-tool operation failed to settle')
        if action.Type == 'ISInventoryTransferAction' then f.advance(1000) end
        for attempt = 1, 3 do
            if not action:waitToStart() then break end
            assert(attempt < 3, 'composed native command remained blocked: ' .. action.Type .. ' client=' .. tostring(client)
                .. ' index=' .. index .. ' native-body-finished=' .. tostring(finished[body])
                .. ' primary=' .. tostring(f.player.primary and f.player.primary:getFullType())
                .. ' secondary=' .. tostring(f.player.secondary and f.player.secondary:getFullType()))
        end
        if action.Type == 'ISPathFindAction' then
            action.action.setPathfinding = function() end
            action.action.setAllowedWhileDraggingCorpses = function() end
        end
        if action.Type == 'ISEquipWeaponAction' then
            assert(not action:isAlreadyEquipped(), 'temporary secondary grip would reject explicit native equip')
        end
        if action == body then
            f.player.square = f.adjacent
            if shelf == 'removed' then
                table.remove(f.source:getParent().fixtureObjects)
                f.source.available = false
            end
        end
        f.start(action)
        if client then
            if action.Type == 'ISInventoryTransferAction' then
                if action.transactionId ~= 0 then f.deliver(action) end
            elseif action.Type == 'ISEquipWeaponAction' then
                assert(action:complete())
                f.acknowledge(action, 'completed')
            elseif action == body or action.Type == 'ISUnequipAction' then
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

for _, mode in ipairs({'sp', 'host'}) do
    checkSecondary(mode == 'host', true)
    checkSecondary(mode == 'host', false)
    checkSecondary(mode == 'host', true, 'available')
    checkSecondary(mode == 'host', true, 'removed')
end

if TestCoverage then TestCoverage('source-contract', 'passed') end
print('Stock vehicle-part producers, borrowed gear and physical part outcomes passed.')
