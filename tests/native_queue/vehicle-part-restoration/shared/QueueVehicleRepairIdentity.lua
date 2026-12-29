require 'Vehicles/TimedActions/ISFixVehiclePartAction'

local Layout = require 'QueueVehicleServiceLayout'
local Placement = require 'QueueEnergyPlacement'
local Json = require 'QueueHealthEvents'
local F = require 'QueueVehiclePartRestoration'

local R = {
    case = 'repair-installed-identity', module = 'VehicleRepairIdentityTest', partId = 'EngineDoor',
    same = F.same,
}
R.items = {
    {'materialA', 'Base.SheetMetal'}, {'materialB', 'Base.SheetMetal'}, {'torch', 'Base.BlowTorch'},
    {'wrench', 'Base.Wrench'}, {'bag', 'Base.Bag_Military'}, {'front', 'Base.BookCarpentry1', 2},
    {'between', 'Base.BookForaging1', 2}, {'gate', 'Base.BookCooking1', 6}, {'cross', 'Base.BookFarming1', 2},
}

function R.source(callback)
    return getFilenameOfClosure(callback):gsub('\\', '/')
end

function R.repairSource(config)
    local source = config.options.vehicle_repair_source
    local mods = getActivatedMods()
    assert(source == 'stock' or source == 'cleanui', 'missing repair source selection')
    assert(mods:contains('CleanUI') == (source == 'cleanui'), 'wrong repair source mod selection')
    assert(not mods:contains('P4TidyUpMeister') and not mods:contains('VehicleRepairOverhaul')
        and not mods:contains('VehicleSalvageOverhaulB42'), 'repair source mods conflict')
    assert((CleanUI_FixingHelper ~= nil) == (source == 'cleanui'), 'wrong repair lookup provider')
    return source
end

function R.raw(event, value)
    print('[VEHICLE_PART_RESTORATION] ' .. event .. ' ' .. Json.encode(value))
end

function R.layout(state, player)
    return Layout.forPart(state, player, R.case, R.partId)
end

function R.train(player)
    for _, perk in ipairs({Perks.Mechanics, Perks.MetalWelding}) do
        player:setPerkLevelDebug(perk, 4)
        player:getXp():setXPToLevel(perk, 4)
    end
    player:learnRecipe('Basic Mechanics')
end

local function inventoryItems(container, id)
    local matches = {}
    local function scan(inventory)
        if not inventory then return end
        local items = inventory:getItems()
        for i = 0, items:size() - 1 do
            local item = items:get(i)
            if item:getID() == id then matches[#matches + 1] = item end
            if instanceof(item, 'InventoryContainer') then scan(item:getItemContainer()) end
        end
    end
    scan(container)
    return matches
end

function R.rootItem(player, id)
    local root = player:getInventory()
    local items = inventoryItems(root, id)
    if #items == 1 and items[1]:getContainer() == root then return items[1] end
end

function R.part(player, ids, authority)
    local vehicle = authority and authority.vehicle or getVehicleById(ids.vehicleId)
    if vehicle and vehicle:getScriptName() == ids.script and vehicle:getId() == ids.vehicleId then
        local part = vehicle:getPartById(R.partId)
        if part and part:getVehicle() == vehicle then return part end
    end
end

local function itemRow(item, count, source)
    return {id=item:getID(), type=item:getFullType(), condition=item:getCondition(),
        repairs=item:getHaveBeenRepaired(), count=item:getCount(), uses=item:getCurrentUses(),
        copies=count, source=source}
end

function R.snapshot(player, ids, authority)
    local root = player:getInventory()
    local part = R.part(player, ids, authority)
    if not part then return end
    local hood = part:getInventoryItem()
    local snapshot = {
        case=R.case, vehicleId=ids.vehicleId, part=part:getId(), script=part:getVehicle():getScriptName(),
        fitted=hood and hood:getID() or false, partCondition=part:getCondition(), items={}, readers={},
    }
    for key, id in pairs(ids.items) do
        local found = inventoryItems(root, id)
        if hood and hood:getID() == id then
            snapshot.items[key] = itemRow(hood, #found + 1, 'vehicle')
        elseif #found == 1 then
            local item = found[1]
            snapshot.items[key] = itemRow(item, #found, item:getContainer() == root and 'root' or 'nested')
        else return end
    end
    for _, spec in ipairs(R.items) do
        if spec[3] then
            local book = R.rootItem(player, ids.items[spec[1]])
            if not book then return end
            snapshot.readers[spec[1]] = {id=book:getID(), pages=book:getAlreadyReadPages(), total=book:getNumberOfPages()}
        end
    end
    return snapshot
end

function R.expected(ids, complete)
    local baseline = ids.baseline
    local after = {
        case=R.case, vehicleId=ids.vehicleId, part=R.partId, script=ids.script,
        fitted=ids.items.replacement, partCondition=baseline.items.replacement.condition, items={}, readers={},
    }
    for key, row in pairs(baseline.items) do
        local copy = {}
        for field, value in pairs(row) do copy[field] = value end
        if key == 'old' then copy.source = 'root'
        elseif key == 'replacement' then copy.source = 'vehicle' end
        after.items[key] = copy
    end
    for key, row in pairs(baseline.readers) do
        local finished = complete or key == 'front' or key == 'between'
        after.readers[key] = {id=row.id, total=row.total, pages=finished and row.total or row.pages}
    end
    return after
end

function R.matchesSwap(actual, expected)
    if not actual then return false end
    -- The running gate accrues pages independently of the vehicle transaction.
    expected.readers.gate.pages = actual.readers.gate.pages
    return R.same(actual, expected)
end

function R.hostIdentity(player, ids)
    return {case=R.case, actor=player:getUsername(), onlineId=player:getOnlineID(),
        vehicleId=ids.vehicleId, part=R.partId, old=ids.items.old, replacement=ids.items.replacement}
end

function R.physical(snapshot)
    return {case=snapshot.case, vehicleId=snapshot.vehicleId, part=snapshot.part, script=snapshot.script,
        fitted=snapshot.fitted, partCondition=snapshot.partCondition, items=snapshot.items}
end

function R.prepare(state, player, layout, proof, repairSource)
    assert(not isClient() and Placement.atCentered(player, layout.placement), 'authority placement differs')
    assert(not player:isMechanicsCheat() and not player:isTimedActionInstant(), 'stock timing and permissions required')
    R.train(player)
    local part = assert(R.part(player, layout, state))
    local vehicle = state.vehicle
    local old = assert(part:getInventoryItem())
    assert(old:getFullType() == 'Base.EngineDoor1', 'unexpected stock hood on CarNormal')
    vehicle:shutOff()
    part:getDoor():setOpen(false)
    local driverDoor = assert(vehicle:getPartById('DoorFrontLeft'))
    driverDoor:getDoor():setLocked(false)
    part:setCondition(45)
    local root = player:getInventory()
    local replacement = assert(root:AddItem(old:getFullType()))
    replacement:setCondition(80)
    local ids = {
        case=R.case, vehicleId=layout.vehicleId, script=layout.script, placement=layout.placement, placementProof=proof,
        items={old=old:getID(), replacement=replacement:getID()},
    }
    local owned = {replacement}
    for _, spec in ipairs(R.items) do
        local item = assert(root:AddItem(spec[2]))
        ids.items[spec[1]] = item:getID()
        owned[#owned + 1] = item
        if spec[3] then
            local initial = item:getNumberOfPages() - spec[3]
            item:setAlreadyReadPages(initial)
            player:setAlreadyReadPages(item:getFullType(), initial)
        end
    end
    local perks = assert(part:getTable('install').skills)
    ids.chance = VehicleUtils.calculateInstallationSuccess(perks, player, VehicleUtils.getPerksTableForChr(perks, player))
    assert(ids.chance == 100, 'native hood trial must satisfy stock skill requirements')
    ids.repairSource = repairSource
    ids.repairConstructor = R.source(ISFixVehiclePartAction.new)
    ids.repairCompletion = R.source(ISFixVehiclePartAction.complete)
    ids.repairConstructorLine = getFirstLineOfClosure(ISFixVehiclePartAction.new)
    ids.repairCompletionLine = getFirstLineOfClosure(ISFixVehiclePartAction.complete)
    ids.baseline = assert(R.snapshot(player, ids, state))
    assert(ids.baseline.items.torch.uses >= 2, 'stock repair fuel absent')
    if isServer() then
        vehicle:transmitPartDoor(driverDoor)
        vehicle:transmitPartDoor(part)
        vehicle:transmitPartItem(part)
        vehicle:transmitPartCondition(part)
        for _, item in ipairs(owned) do sendAddItemToContainer(root, item) end
    end
    return ids
end

return R
