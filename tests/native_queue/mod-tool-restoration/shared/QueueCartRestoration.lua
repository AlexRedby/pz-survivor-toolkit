require 'SaucedCarts/Core'
require 'SaucedCarts/Upgrades'
local Common = require 'QueueMedicalMusicRestoration'
local Placement = require 'QueueEnergyPlacement'
local F = {}

function F.install(case)
    return case == 'cart-flashlight'
end

function F.cart(ids)
    local square = getCell():getGridSquare(ids.x, ids.y, ids.z)
    local objects = square and square:getWorldObjects()
    if not objects then return end
    for i = 0, objects:size()-1 do
        local item = objects:get(i):getItem()
        if item and item:getID() == ids.cartId then return item end
    end
end

local function itemRow(item, container, endpoint)
    if not item then return false end
    return {id=item:getID(), kind=item:getFullType(), condition=item:getCondition(),
        uses=item.getCurrentUses and item:getCurrentUses() or false,
        endpoint=item:getContainer()==container and endpoint or 'other'}
end

local function hand(item)
    return item and item:getID() or false
end

function F.snapshot(s)
    local player, ids = s.player, s.ids
    local root = player:getInventory()
    local bag = root:getItemById(ids.bagId)
    local cart, tail = F.cart(ids), root:getItemById(ids.tailId)
    if not bag or not cart or not tail then return end
    local bagInventory = bag:getItemContainer()
    local cartInventory = cart:getItemContainer()
    local install = F.install(ids.case)
    local light = SaucedCarts.Upgrades.getFlashlightData(cart)
    return {case=ids.case, cart={id=cart:getID(), kind=cart:getFullType(),
        condition=cart:getCondition(), max=cart:getConditionMax(), repairs=cart:getHaveBeenRepaired(),
        light=light and light.originalType or false},
        material=itemRow(root:getItemById(ids.materialId), bagInventory, 'bag'),
        part=ids.partId and itemRow(root:getItemById(ids.partId), bagInventory, 'bag') or false,
        decoy=itemRow((install and root or cartInventory):getItemById(ids.decoyId),
            install and root or cartInventory, install and 'root' or 'cart'),
        water=tail:getFluidContainer():getAmount(), bagWorn=player:getWornItems():contains(bag),
        primary=hand(player:getPrimaryHandItem()), secondary=hand(player:getSecondaryHandItem())}
end

function F.prepare(player, case, location)
    assert(not isClient() and Placement.atCentered(player, location), 'cart placement differs')
    local root, square = player:getInventory(), player:getCurrentSquare()
    local bag = assert(root:AddItem('Base.Bag_Military'))
    assert(not player:getWornItem(bag:canBeEquipped()), 'cart material bag slot occupied')
    player:setWornItem(bag:canBeEquipped(), bag)
    local contents = bag:getItemContainer()
    contents:setExplored(true)
    local cart = assert(instanceItem('SaucedCarts.ShoppingCart'))
    cart:setCondition(math.floor(cart:getConditionMax()/3))
    cart:setHaveBeenRepaired(0)
    local cartInventory = cart:getItemContainer()
    cartInventory:setExplored(true)
    local install = F.install(case)
    local kind = install and 'Base.DuctTape' or 'Base.ScrapMetal'
    local material = assert(contents:AddItem(kind))
    local decoy = assert((install and root or cartInventory):AddItem(install and 'Base.Torch' or kind))
    local part = install and assert(contents:AddItem('Base.Torch'))
    if install then
        material:setUsedDelta(1)
        assert(material:getCurrentUses()==4, 'cart tape dose differs')
    end
    square:AddWorldInventoryItem(cart,.66,.67,0,false)
    assert(SaucedCarts.markDropPersistent(cart), 'cart fixture could not mark world owner')
    local tail = assert(root:AddItem('Base.WaterBottle'))
    tail:getFluidContainer():Empty()
    tail:getFluidContainer():addFluid(Fluid.Water,1)
    local ids = {case=case,cartId=cart:getID(),x=location.x,y=location.y,z=location.z,
        bagId=bag:getID(),materialId=material:getID(),tailId=tail:getID(),decoyId=decoy:getID(),
        partId=part and part:getID() or nil}
    if isServer() then
        cart:getWorldItem():transmitCompleteItemToClients()
        if install then sendAddItemToContainer(root,decoy) end
        sendAddItemToContainer(root,bag)
        sendAddItemToContainer(root,tail)
        sendClothing(player,bag:canBeEquipped(),bag)
    end
    local s = {ids=ids,player=player}
    ids.baseline = assert(F.snapshot(s))
    return s
end

function F.resolve(player, ids)
    local s = {ids=ids,player=player}
    if Common.same(F.snapshot(s), ids.baseline) then return s end
end

function F.verify(s)
    local row = F.snapshot(s)
    if not row or math.abs(row.water) > .0001 then return end
    -- The ground repair packet replicates condition only. The server still
    -- must record exactly one repair, including when the cart later gets picked up.
    if not isClient() then
        local repairs = s.ids.case == 'cart-repair' and 1 or 0
        assert(row.cart.repairs == repairs, 'cart authority repair count differs')
    end
    row.cart.repairs = nil
    s.verified = true
    row.authority = not isClient()
    return row
end

function F.dispose(s)
    assert(s.verified, 'unverified cart fixture cleanup')
    local player, ids = s.player, s.ids
    local root = player:getInventory()
    local WorldItem = assert(F.cart(ids)):getWorldItem()
    local square = WorldItem:getSquare()
    square:transmitRemoveItemFromSquare(WorldItem)
    if square:getWorldObjects():contains(WorldItem) then square:removeWorldObject(WorldItem) end
    for _,id in ipairs({ids.tailId,ids.bagId,ids.decoyId}) do
        local item = root:getItemById(id)
        if item then
            if id == ids.bagId then
                player:removeWornItem(item,false)
                if isServer() then sendClothing(player,item:canBeEquipped(),nil) end
            end
            root:Remove(item)
            if isServer() then sendRemoveItemFromContainer(root,item) end
        end
    end
end

return F
