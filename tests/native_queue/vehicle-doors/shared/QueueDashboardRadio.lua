local Vehicle = require 'VehicleDoorsFixture'
local F = {module='DashboardRadioTest', prefix='[DASHBOARD_RADIO] '}
local Json = require 'QueueHealthEvents'

function F.log(event, row)
    print(F.prefix .. event .. ' ' .. Json.encode(row))
end

function F.seed(player)
    local vehicleId = Vehicle.prepare(player)
    local vehicle = assert(Vehicle.vehicle)
    local radio = assert(vehicle:getPartById('Radio'))
    radio:setInventoryItem(assert(instanceItem('Base.RadioRed')))
    Vehicles.InstallComplete.Radio(vehicle, radio)
    assert(radio:getDeviceData():getMediaType()==0)
    local battery = assert(vehicle:getPartById('Battery'))
    assert(battery:getInventoryItem()):setUsedDelta(1)
    radio:getDeviceData():setPower(1)
    local root = player:getInventory()
    local bag = assert(root:AddItem('Base.Bag_Military'))
    bag:getItemContainer():setExplored(true)
    player:setWornItem(bag:canBeEquipped(), bag)
    local disc = assert(root:AddItem('Base.Disc_Retail'))
    local spare = assert(bag:getItemContainer():AddItem('Base.Disc_Retail'))
    local records = getZomboidRadio():getRecordedMedia():getAllMediaForCategory('CDs')
    assert(records:size()>=2)
    disc:setRecordedMediaData(records:get(0))
    spare:setRecordedMediaData(records:get(1))
    local tail = assert(root:AddItem('Base.WaterBottle'))
    tail:getFluidContainer():Empty()
    tail:getFluidContainer():addFluid(Fluid.Water,1)
    if isServer() then
        vehicle:transmitPartItem(battery)
        vehicle:transmitPartItem(radio)
        for _,item in ipairs({bag,disc,tail}) do sendAddItemToContainer(root,item) end
        sendClothing(player,bag:canBeEquipped(),bag)
    end
    return {vehicleId=vehicleId, radioId=radio:getInventoryItem():getID(), bagId=bag:getID(),
        discId=disc:getID(), index=disc:getRecordedMediaIndex(), name=disc:getDisplayName(), spareId=spare:getID(),
        spareIndex=spare:getRecordedMediaIndex(), tailId=tail:getID()}
end

function F.vehicle(ids)
    return isClient() and getVehicleById(ids.vehicleId) or not isClient() and Vehicle.vehicle
end

function F.snapshot(player, ids)
    local vehicle = F.vehicle(ids)
    local radio = vehicle and vehicle:getPartById('Radio')
    local installed = radio and radio:getInventoryItem()
    local device = radio and radio:getDeviceData()
    if not installed or installed:getID()~=ids.radioId or not device or device:getMediaType()~=0 then return end
    local root = player:getInventory()
    local spare, bag, tail = root:getItemById(ids.spareId), root:getItemWithID(ids.bagId), root:getItemWithID(ids.tailId)
    if not spare or not bag or not tail then return end
    local discs, items = {}, root:getItems()
    for i=0,items:size()-1 do
        local item=items:get(i)
        if item:getFullType()=='Base.Disc_Retail' and item:isRecordedMedia() then
            discs[#discs+1]={id=item:getID(),index=item:getRecordedMediaIndex()}
        end
    end
    return {vehicleId=vehicle:getId(),radioId=installed:getID(),occupied=player:getVehicle()==vehicle,
        media=device:getMediaIndex(),hasMedia=device:hasMedia(), discs=discs,
        originalPresent=root:getItemById(ids.discId)~=nil,spareId=spare:getID(),spareIndex=spare:getRecordedMediaIndex(),
        spareInBag=spare:getContainer()==bag:getItemContainer(),bagWorn=player:getWornItems():contains(bag),
        water=tail:getFluidContainer():getAmount()}
end

return F
