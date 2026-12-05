local Fixture = require 'QueueCartRestoration'
local Proof = require 'PZSurvivorToolkit/SourceProof'
local C = {}

local function find(menu, match)
    for _,option in ipairs(menu.options) do
        if match(option) then return option end
        if option.subOption then
            local nested = find(menu:getSubMenu(option.subOption), match)
            if nested then return nested end
        end
    end
end

function C.produce(s)
    local player, ids = s.player, s.ids
    local install = Fixture.install(ids.case)
    local cart = assert(Fixture.cart(ids))
    local menu = ISContextMenu.get(player:getPlayerNum(),50,50)
    triggerEvent('OnFillWorldObjectContextMenu',player:getPlayerNum(),menu,{cart:getWorldItem()},false)
    local option = assert(find(menu,function(row)
        if row.notAvailable then return false end
        if install then
            return Proof.closure(row.onSelect,'FlashlightMenu.lua')
                and row.param2==cart and row.param3 and row.param3:getID()==ids.partId
        end
        return Proof.closure(row.onSelect,'RepairMenu.lua')
            and row.param1==cart and row.param2 and row.param2:getID()==ids.materialId
    end),'Sauced Carts world menu did not offer the exact input')
    menu:hideAndChildren()
    option.onSelect(option.target,option.param1,option.param2,option.param3,option.param4)
    local queue = ISTimedActionQueue.getTimedActionQueue(player).queue
    local body = assert(queue[1],'Sauced Carts menu queued no work')
    local expectedType = install and 'ISInstallFlashlightAction' or 'ISCartRepairAction'
    assert(#queue==1 and body.Type==expectedType and body.cartId==ids.cartId and body.isGroundCart,
        'Sauced Carts menu did not queue the intended native world action')
    return {producer=install and 'SaucedCarts/FlashlightMenu' or 'SaucedCarts/RepairMenu',
        bodyType=expectedType,cartId=body.cartId,selected=install and body.flashlightId or body.repairItemId,
        attachment=install and body.materialType or false,dose=install and body.materialUses or false,
        tailQueued=ids.case=='cart-repair-stop'}
end

function C.tick(s, evidence, queue)
    if s.ids.case~='cart-repair-stop' then return end
    local action = queue.current
    if not evidence.interrupted and action and action.Type=='ISCartRepairAction'
        and action.action and action:isStarted() and action:getJobDelta()>.12 then
        evidence.interrupted = action:getJobDelta()
        evidence.atStop = Fixture.snapshot(s)
        action:forceStop()
    elseif evidence.interrupted and not s.fresh and #queue.queue==0 and not s.player:hasTimedActions() then
        s.fresh = true
        local player = s.player
        player:getStats():set(CharacterStat.THIRST,.8)
        player:getMoodles():Update()
        if isClient() then syncPlayerStats(player,SyncPlayerStatsPacket.getBitMaskForStat(CharacterStat.THIRST)) end
        ISInventoryPaneContextMenu.onDrinkFluid(assert(player:getInventory():getItemById(s.ids.tailId)),1,player)
    end
end

return C
