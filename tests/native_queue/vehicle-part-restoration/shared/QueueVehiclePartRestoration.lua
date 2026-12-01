-- Exact battery and borrowed screwdriver evidence shared by the client and authority.
local F = {}
local Placement = require 'QueueEnergyPlacement'
local Layout = require 'QueueVehicleServiceLayout'

function F.same(a, b)
    if type(a) ~= type(b) then return false end
    if type(a) ~= 'table' then return a == b end
    for key, value in pairs(a) do if not F.same(value, b[key]) then return false end end
    for key in pairs(b) do if a[key] == nil then return false end end
    return true
end

function F.storage(ids)
    local spec = ids.storage
    if not spec then return end
    local square = getCell():getGridSquare(spec.x, spec.y, spec.z)
    local objects = square and square:getObjects()
    local object = objects and spec.index >= 0 and spec.index < objects:size() and objects:get(spec.index)
    if object and instanceof(object, 'IsoThumpable') and spec.containerIndex == 0 and object:getModData().PZSTVehiclePartFixture == ids.toolId
            and object:getContainer() and object:getContainerByIndex(0) == object:getContainer()
            and object:getContainer():getSourceGrid() == square and object:getContainer():getType() == spec.type then
        return object:getContainer(), object
    end
end
function F.storageDescriptor(ids)
    local container, object = F.storage(ids)
    if not container then return false end
    local square = object:getSquare()
    return {x=square:getX(), y=square:getY(), z=square:getZ(), index=object:getObjectIndex(), containerIndex=0, type=container:getType()}
end
function F.find(player, id, ids)
    local item = player:getInventory():getItemById(id)
    local storage = ids and F.storage(ids)
    return item or storage and storage:getItemById(id)
end
function F.ground(ids)
    local vehicle = F.vehicleFor(ids)
    if not vehicle then return end
    local found, descriptor, count = nil, nil, 0
    for dx = -8, 8 do for dy = -8, 8 do
        local square = getCell():getGridSquare(math.floor(vehicle:getX()) + dx, math.floor(vehicle:getY()) + dy, 0)
        local objects = square and square:getWorldObjects()
        for i = 0, (objects and objects:size() or 0) - 1 do
            local object = objects:get(i)
            if object:getItem() and object:getItem():getID() == ids.batteryId then
                found, count = object:getItem(), count + 1
                descriptor = {x=square:getX(), y=square:getY(), z=square:getZ(), index=i}
            end
        end
    end end
    return found, descriptor, count
end
function F.vehicleFor(ids) return (not isClient() and F.vehicle) or getVehicleById(ids.vehicleId) end
function F.servicePoint(layout)
    local vehicle = not isClient() and F.vehicle or getVehicleById(layout.vehicleId)
    local part = vehicle and vehicle:getPartById('Battery')
    local area = part and vehicle:getAreaCenter(part:getArea())
    return area and {x=area:getX(), y=area:getY(), z=0}
end

function F.placeNearby(layout, clientPoint)
    local point = clientPoint or layout.inlet
    local service = assert(getCell():getGridSquare(math.floor(point.x), math.floor(point.y), 0))
    local function free(square)
        return square and square:getFloor() and square:isFree(false) and not square:isVehicleIntersecting()
    end
    assert(service:getFloor(), 'native vehicle service destination has no floor')
    local cardinal = {{0,-1}, {-1,0}, {1,0}, {0,1}}
    local neighbours = {{0,1}, {1,0}, {0,-1}, {-1,0}, {1,1}, {1,-1}, {-1,1}, {-1,-1}}
    local chosenStart, chosenStorage
    for _, offset in ipairs(cardinal) do
        local storage = getCell():getGridSquare(service:getX() + offset[1], service:getY() + offset[2], 0)
        if not chosenStart and free(storage) and service:canReachTo(storage) then
            for _, first in ipairs(neighbours) do
                local start = getCell():getGridSquare(storage:getX() + first[1], storage:getY() + first[2], 0)
                if start ~= service and free(start) and start:canReachTo(storage) and start:canReachTo(service) then
                    chosenStart, chosenStorage = start, storage
                    break
                end
            end
        end
    end
    assert(chosenStart and chosenStorage, 'no shelf beside the native service position')
    layout.placement = {x=chosenStart:getX(), y=chosenStart:getY(), z=0}
    layout.storagePlacement = {x=chosenStorage:getX(), y=chosenStorage:getY(), z=0}
    if clientPoint then layout.clientInlet = clientPoint end
    return layout
end

function F.layout(player, case)
    local layout = Layout.forPart(F, player, case, case == 'install-failed-host' and 'EngineDoor' or 'Battery')
    -- The MP client walks to its replicated service point. Authority observes
    -- the actual arrival and inventory transactions, which may be on a
    -- different tile from the server's own estimate of the service point.
    if layout and case == 'uninstall-nearby' and not isServer() then F.placeNearby(layout) end
    return layout
end

local function countIdentity(container, id)
    local count = 0
    local items = container:getItems()
    for i = 0, items:size() - 1 do
        local item = items:get(i)
        if item:getID() == id then count = count + 1 end
        if instanceof(item, 'InventoryContainer') then count = count + countIdentity(item:getItemContainer(), id) end
    end
    return count
end

function F.snapshot(state)
    local player, ids = state.player, state.ids
    local root = player:getInventory()
    local bag, vehicle = F.find(player, ids.bagId), F.vehicleFor(ids)
    if not bag or not vehicle then return end
    local part = vehicle:getPartById(ids.part)
    local installed = part:getInventoryItem()
    local groundBattery, batteryWorld, batteryWorldCount = F.ground(ids)
    local storage = F.storage(ids)
    if ids.storage and not storage then return end
    local battery = installed or F.find(player, ids.batteryId, ids) or groundBattery
    if not battery then return end
    local source = installed and 'vehicle' or groundBattery == battery and 'ground' or battery:getContainer() == root and 'root'
        or battery:getContainer() == bag:getItemContainer() and 'bag' or 'other'
    local rows = {}
    for _, id in ipairs(ids.itemIds) do
        local item = F.find(player, id, ids)
        if not item then return end
        rows[#rows + 1] = {
            id=id, type=item:getFullType(), condition=item:getCondition(),
            count=countIdentity(root, id) + (storage and countIdentity(storage, id) or 0),
            container=item:getContainer() == root and 'root' or item:getContainer() == bag:getItemContainer() and 'bag' or storage and item:getContainer() == storage and 'nearby' or 'other',
            pages=id == ids.bookId and item:getAlreadyReadPages() or false,
            totalPages=id == ids.bookId and item:getNumberOfPages() or false,
        }
    end
    return {
        case=ids.case, vehicleId=vehicle:getId(), script=vehicle:getScriptName(), part=part:getId(),
        partItemId=installed and installed:getID() or false, partCondition=part:getCondition(),
        batteryId=battery:getID(), batteryType=battery:getFullType(), batteryCondition=battery:getCondition(),
        batteryCharge=battery:getCurrentUsesFloat(), batterySource=source,
        batteryInventoryCount=countIdentity(root, ids.batteryId),
        batteryWorld=batteryWorld or false, batteryWorldCount=batteryWorldCount, storage=F.storageDescriptor(ids),
        batteryTotalCount=countIdentity(root, ids.batteryId) + batteryWorldCount + (installed and installed:getID() == ids.batteryId and 1 or 0),
        engine=vehicle:isEngineStarted(), hoodOpen=vehicle:getPartById('EngineDoor'):getDoor():isOpen(),
        hoodItemId=vehicle:getPartById('EngineDoor'):getInventoryItem() and vehicle:getPartById('EngineDoor'):getInventoryItem():getID() or false,
        driverDoorUnlocked=not vehicle:getPartById('DoorFrontLeft'):getDoor():isLocked(),
        bagId=bag:getID(), bagWorn=player:getWornItems():contains(bag), items=rows,
        primary=player:getPrimaryHandItem() and player:getPrimaryHandItem():getID() or false,
        secondary=player:getSecondaryHandItem() and player:getSecondaryHandItem():getID() or false,
    }
end

function F.dispose(state)
    assert(state.verified, 'unverified vehicle part cleanup')
    local final = {}
    for key, value in pairs(state.final) do if key ~= 'authority' and key ~= 'nativeOutcome' and key ~= 'decidedAttempt' and key ~= 'successChance' and key ~= 'damageChance' then final[key] = value end end
    assert(F.same(F.snapshot(state), final), 'verified vehicle part state changed before cleanup')
    local player, ids = state.player, state.ids
    assert(F.find(player, ids.bagId) == state.bag, 'exact fixture bag changed')
    local root, bagContainer = player:getInventory(), state.bag:getItemContainer()
    local contents = bagContainer:getItems()
    for i = 0, contents:size() - 1 do
        local item = contents:get(i)
        assert(state.refs[item:getID()] == item, 'foreign bag contents')
    end
    local ownedItems = {}
    for _, id in ipairs(ids.itemIds) do
        local item = assert(F.find(player, id, ids))
        local storage = F.storage(ids)
        assert(item == state.refs[id] and countIdentity(root, id) + (storage and countIdentity(storage, id) or 0) == 1, 'exact fixture item missing or duplicated')
        local container = item:getContainer()
        assert(container == root or container == bagContainer or container == F.storage(ids), 'fixture item escaped known containers')
        ownedItems[#ownedItems + 1] = item
    end
    -- Preserve failure evidence, then clean only owned objects. A failed
    -- restoration may leave the exact tool in root; that must not suppress the
    -- next independent case. The verifier still rejects that failed return.
    player:setPrimaryHandItem(nil)
    player:setSecondaryHandItem(nil)
    player:removeWornItem(state.bag, false)
    for _, item in ipairs(ownedItems) do
        local container = item:getContainer()
        container:Remove(item)
        if isServer() then sendRemoveItemFromContainer(container, item) end
    end
    if ids.storage then
        local storage, object = F.storage(ids)
        assert(storage and object and storage:getItems():isEmpty(), 'owned storage still contains items')
        object:getSquare():transmitRemoveItemFromSquare(object)
    end
    player:getInventory():Remove(state.bag)
    if isServer() then
        sendRemoveItemFromContainer(player:getInventory(), state.bag)
        sendClothing(player, state.bag:canBeEquipped(), nil)
        sendEquip(player)
    end
end

function F.prepare(player, case, layout, proof, previous)
    assert(not isClient() and Placement.atCentered(player, layout.placement), 'authority placement differs')
    local carriedBattery = previous and (F.find(player, previous.ids.batteryId, previous.ids) or F.ground(previous.ids))
    if previous then F.dispose(previous) end
    local vehicle = assert(F.vehicle)
    local failedAttempt = case == 'install-failed-host'
    assert(not failedAttempt or isServer(), 'failed installation trial requires real Host authority')
    local partId = failedAttempt and 'EngineDoor' or 'Battery'
    local part = assert(vehicle:getPartById(partId))
    if previous and previous.ids.part ~= partId and carriedBattery then
        local previousPart = assert(vehicle:getPartById(previous.ids.part))
        if not previousPart:getInventoryItem() then
            if carriedBattery:getWorldItem() then
                local world = carriedBattery:getWorldItem()
                world:getSquare():transmitRemoveItemFromSquare(world); carriedBattery:setWorldItem(nil)
            elseif carriedBattery:getContainer() then
                local old = carriedBattery:getContainer(); old:Remove(carriedBattery)
                if isServer() then sendRemoveItemFromContainer(old, carriedBattery) end
            end
            previousPart:setInventoryItem(carriedBattery); vehicle:transmitPartItem(previousPart)
        end
        carriedBattery = nil
    end
    local install = case == 'install-bag' or failedAttempt
    if failedAttempt then
        player:setPerkLevelDebug(Perks.Mechanics, 1); player:getXp():setXPToLevel(Perks.Mechanics, 1)
        player:learnRecipe('Basic Mechanics')
    end
    local battery = part:getInventoryItem() or carriedBattery
    if battery and battery:getWorldItem() then
        local world = battery:getWorldItem()
        world:getSquare():transmitRemoveItemFromSquare(world)
        battery:setWorldItem(nil)
    end
    -- Each independent removal starts from the same exact stock part, even
    -- when the previous case intentionally left it on the ground.
    if not install and battery and not part:getInventoryItem() then
        if battery:getContainer() then
            local old = battery:getContainer(); old:Remove(battery)
            if isServer() then sendRemoveItemFromContainer(old, battery) end
        end
        part:setInventoryItem(battery); vehicle:transmitPartItem(part)
    end
    assert(battery, 'exact stock vehicle part item absent')
    assert(not player:isMechanicsCheat() and (not ISVehicleMechanics or not ISVehicleMechanics.cheat), 'mechanics cheat enabled')
    vehicle:shutOff()
    local hood = vehicle:getPartById('EngineDoor')
    hood:getDoor():setOpen(false)
    -- An unlocked stock door satisfies the ordinary battery key requirement.
    local door = vehicle:getPartById('DoorFrontLeft')
    door:getDoor():setLocked(false)
    if isServer() then vehicle:transmitPartDoor(door); vehicle:transmitPartDoor(hood) end
    local root = player:getInventory()
    local bag = assert(root:AddItem('Base.Bag_Military'))
    bag:getItemContainer():setExplored(true)
    local storage, storageObject
    if case == 'uninstall-nearby' then
        local placement = assert(layout.storagePlacement)
        local square = assert(getCell():getGridSquare(placement.x, placement.y, placement.z))
        assert(square ~= player:getCurrentSquare() and player:getCurrentSquare():canReachTo(square), 'fixture shelf must be separate and reachable from actor start')
        storageObject = IsoThumpable.new(getCell(), square, 'carpentry_02_68', false, {})
        storageObject:setCanPassThrough(true); storageObject:setIsContainer(true)
        storage = assert(storageObject:getContainer())
        storage:setType('shelves'); storage:setCapacity(100); storage:setExplored(true)
        square:AddSpecialObject(storageObject)
    end
    local tool = assert((storage or bag:getItemContainer()):AddItem(failedAttempt and 'Base.Wrench' or 'Base.Screwdriver'))
    local storageId
    if storage then
        storageObject:getModData().PZSTVehiclePartFixture = tool:getID()
        local square = storageObject:getSquare()
        storageId = {x=square:getX(), y=square:getY(), z=square:getZ(), index=storageObject:getObjectIndex(), containerIndex=0, type=storage:getType()}
        if isServer() then storageObject:transmitCompleteItemToClients(); storageObject:transmitModData() end
    end
    -- Reset each independent trial's fixture input before its baseline; never
    -- alter the producer, RNG or the result returned by native completion.
    if failedAttempt then battery:setCondition(battery:getConditionMax()) end
    if install then
        if part:getInventoryItem() then part:setInventoryItem(nil); vehicle:transmitPartItem(part) end
        if battery:getContainer() then
            local old = battery:getContainer()
            old:Remove(battery)
            if isServer() then sendRemoveItemFromContainer(old, battery) end
        end
        bag:getItemContainer():AddItem(battery)
    end
    local primary = assert(root:AddItem('Base.Pen'))
    local secondary = assert(root:AddItem('Base.Pencil'))
    local book = assert(root:AddItem('Base.BookMechanic1'))
    book:setAlreadyReadPages(book:getNumberOfPages() - 1)
    player:setAlreadyReadPages(book:getFullType(), book:getNumberOfPages() - 1)
    player:setWornItem(bag:canBeEquipped(), bag)
    player:setPrimaryHandItem(primary)
    player:setSecondaryHandItem(secondary)
    local ids = {
        case=case, install=install, failedAttempt=failedAttempt,
        attempt=failedAttempt and ((previous and previous.ids.case == case and previous.ids.attempt or 0) + 1) or 1,
        maxAttempts=failedAttempt and 24 or 1, toGround=case == 'uninstall-ground',
        toolSource=storage and 'nearby' or 'bag', storage=storageId,
        toolId=tool:getID(), batteryId=battery:getID(), bagId=bag:getID(),
        oldPrimaryId=primary:getID(), oldSecondaryId=secondary:getID(), bookId=book:getID(),
        itemIds={tool:getID(), primary:getID(), secondary:getID(), book:getID()},
        vehicleId=vehicle:getId(), part=partId, placement=layout.placement, placementProof=proof,
        mechanicsLevel=player:getPerkLevel(Perks.Mechanics), workTime=tonumber(part:getTable('install').time),
    }
    if failedAttempt then
        local perks = part:getTable('install').skills
        ids.failurePerks, ids.basicMechanics = perks, player:getKnownRecipes():contains('Basic Mechanics')
        assert(ids.failurePerks == 'Mechanics:3' and ids.basicMechanics, 'stock hood trial requirements differ')
        ids.successChance, ids.damageChance = VehicleUtils.calculateInstallationSuccess(perks, player, VehicleUtils.getPerksTableForChr(perks, player))
        assert(ids.successChance == 50 and ids.damageChance == 50, 'stock hood trial chance differs')
        assert(ids.attempt <= ids.maxAttempts, 'no real undamaged failure within bounded stock trials')
    end
    local refs = {}
    for _, id in ipairs(ids.itemIds) do refs[id] = assert(F.find(player, id, ids)) end
    local state = {player=player, ids=ids, bag=bag, refs=refs}
    ids.baseline = assert(F.snapshot(state))
    if isServer() then
        sendAddItemToContainer(root, bag)
        for _, id in ipairs(ids.itemIds) do
            local item = assert(F.find(player, id, ids))
            if item:getContainer() == root then sendAddItemToContainer(root, item) end
        end
        sendClothing(player, bag:canBeEquipped(), bag)
        sendEquip(player)
    end
    return state
end

function F.resolve(player, ids)
    local state = {player=player, ids=ids}
    if F.same(F.snapshot(state), ids.baseline) then return state end
end

function F.verify(state)
    local result = F.snapshot(state)
    if not result then return end
    for _, item in ipairs(result.items) do
        if item.id == state.ids.bookId and item.pages ~= item.totalPages then return end
    end
    local expected = state.ids.install and 'vehicle' or state.ids.toGround and 'ground' or 'root'
    if state.ids.failedAttempt then
        if result.batterySource ~= 'vehicle' and result.batterySource ~= 'root' then return end
        local baseline = state.ids.baseline
        result.nativeOutcome = result.partItemId == state.ids.batteryId and 'installed'
            or result.batteryCondition < baseline.batteryCondition and 'damaged-failure' or 'undamaged-failure'
        result.decidedAttempt, result.successChance, result.damageChance = state.ids.attempt, state.ids.successChance, state.ids.damageChance
        assert(result.batteryCondition <= baseline.batteryCondition, 'stock trial condition increased')
        assert(result.batteryType == baseline.batteryType and result.batteryCharge == baseline.batteryCharge, 'stock trial item payload changed')
    elseif result.batterySource ~= expected then return end
    if result.batteryTotalCount ~= 1 or result.batteryId ~= state.ids.batteryId then return end
    state.verified = true
    state.final = result
    result.authority = not isClient()
    return result
end
return F
