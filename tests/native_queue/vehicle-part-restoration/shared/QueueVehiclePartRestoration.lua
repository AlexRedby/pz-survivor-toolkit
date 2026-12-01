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

function F.find(player, id) return player:getInventory():getItemById(id) end
function F.vehicleFor(ids) return (not isClient() and F.vehicle) or getVehicleById(ids.vehicleId) end
function F.layout(player, case) return Layout.forPart(F, player, case, 'Battery') end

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
    local battery = installed or F.find(player, ids.batteryId)
    if not battery then return end
    local source = installed and 'vehicle' or battery:getContainer() == root and 'root'
        or battery:getContainer() == bag:getItemContainer() and 'bag' or 'other'
    local rows = {}
    for _, id in ipairs(ids.itemIds) do
        local item = F.find(player, id)
        if not item then return end
        rows[#rows + 1] = {
            id=id, type=item:getFullType(), condition=item:getCondition(),
            count=countIdentity(root, id),
            container=item:getContainer() == root and 'root' or item:getContainer() == bag:getItemContainer() and 'bag' or 'other',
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
        batteryTotalCount=countIdentity(root, ids.batteryId) + (installed and installed:getID() == ids.batteryId and 1 or 0),
        engine=vehicle:isEngineStarted(), hoodOpen=vehicle:getPartById('EngineDoor'):getDoor():isOpen(),
        driverDoorUnlocked=not vehicle:getPartById('DoorFrontLeft'):getDoor():isLocked(),
        bagId=bag:getID(), bagWorn=player:getWornItems():contains(bag), items=rows,
        primary=player:getPrimaryHandItem() and player:getPrimaryHandItem():getID() or false,
        secondary=player:getSecondaryHandItem() and player:getSecondaryHandItem():getID() or false,
    }
end

function F.dispose(state)
    assert(state.verified, 'unverified vehicle part cleanup')
    local final = {}
    for key, value in pairs(state.final) do if key ~= 'authority' then final[key] = value end end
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
        local item = assert(F.find(player, id))
        assert(item == state.refs[id] and countIdentity(root, id) == 1, 'exact fixture item missing or duplicated')
        local container = item:getContainer()
        assert(container == root or container == bagContainer, 'fixture item escaped known containers')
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
    player:getInventory():Remove(state.bag)
    if isServer() then
        sendRemoveItemFromContainer(player:getInventory(), state.bag)
        sendClothing(player, state.bag:canBeEquipped(), nil)
        sendEquip(player)
    end
end

function F.prepare(player, case, layout, proof, previous)
    assert(not isClient() and Placement.atCentered(player, layout.placement), 'authority placement differs')
    local carriedBattery = previous and F.find(player, previous.ids.batteryId)
    if previous then F.dispose(previous) end
    local vehicle = assert(F.vehicle)
    local part = assert(vehicle:getPartById('Battery'))
    local install = case == 'install-bag'
    local battery = part:getInventoryItem() or carriedBattery
    assert(battery, 'exact stock battery absent')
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
    local tool = assert(bag:getItemContainer():AddItem('Base.Screwdriver'))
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
        case=case, install=install, toolId=tool:getID(), batteryId=battery:getID(), bagId=bag:getID(),
        oldPrimaryId=primary:getID(), oldSecondaryId=secondary:getID(), bookId=book:getID(),
        itemIds={tool:getID(), primary:getID(), secondary:getID(), book:getID()},
        vehicleId=vehicle:getId(), part='Battery', placement=layout.placement, placementProof=proof,
        mechanicsLevel=player:getPerkLevel(Perks.Mechanics),
    }
    local refs = {}
    for _, id in ipairs(ids.itemIds) do refs[id] = assert(F.find(player, id)) end
    local state = {player=player, ids=ids, bag=bag, refs=refs}
    ids.baseline = assert(F.snapshot(state))
    if isServer() then
        sendAddItemToContainer(root, bag)
        for _, id in ipairs(ids.itemIds) do
            local item = assert(F.find(player, id))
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
    local expected = state.ids.install and 'vehicle' or 'root'
    if result.batterySource ~= expected or result.batteryTotalCount ~= 1 then return end
    state.verified = true
    state.final = result
    result.authority = not isClient()
    return result
end
return F
