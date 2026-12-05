local Fixture = require 'QueueArcheryRestoration'
local Proof = require 'PZSurvivorToolkit/SourceProof'
local T = PZSurvivorToolkit
local C = {}
local bodyType='WPANC_NockArrowAction'

function C.produce(s)
    local player, ids=s.player,s.ids
    local bow=assert(player:getInventory():getItemById(ids.bowId))
    local menu=ISContextMenu.get(player:getPlayerNum(),50,50)
    ISInventoryPaneContextMenu.doReloadMenuForWeapon(player,bow,menu)
    local option
    for _,row in ipairs(menu.options) do
        if Proof.closure(row.onSelect,'WPANC_BowReloadUI.lua') and row.target==player
            and row.param1==bow and row.param2==ids.material and not row.notAvailable then
            assert(not option,'duplicate WPANC material option')
            option=row
        end
    end
    assert(option,'WPANC material option missing')
    menu:hideAndChildren()
    option.onSelect(option.target,option.param1,option.param2)
    return {producer='WPANC.BowReloadUI/nock',bodyType=bodyType,
        expectedBodyItemId=ids.bowId,tailQueued=true,material=ids.material}
end

local function drink(s)
    local player=s.player
    player:getStats():set(CharacterStat.THIRST,.8)
    player:getMoodles():Update()
    if isClient() then syncPlayerStats(player,SyncPlayerStatsPacket.getBitMaskForStat(CharacterStat.THIRST)) end
    ISInventoryPaneContextMenu.onDrinkFluid(assert(player:getInventory():getItemWithID(s.ids.tailId)),1,player)
end

function C.tick(s,e,q)
    local action=q.current
    if action and action.Type==bodyType and action.action and action:isStarted() then
        assert(action.requestedMaterial==s.ids.material,'material differs on started WPANC action')
        e.armed=true
        if s.ids.case=='archery-nock-stop' and not e.interrupted then
            if isClient() then
                s.receipt=s.receipt or T.ActionQueueAcknowledgements.capture(action)
                if T.ActionQueueAcknowledgements.state(action,s.receipt)~='started' then return end
            end
            e.atStop=assert(Fixture.snapshot(s))
            e.interrupted=true
            action:forceStop()
        end
        return
    end
    if s.fresh or #q.queue>0 or s.player:hasTimedActions() or not e.armed then return end
    if s.ids.case=='archery-nock-stop' then
        if not e.interrupted then return end
    elseif not s.choiceQueued then
        local row=Fixture.snapshot(s)
        if not row or row.ammo~=1 or row.originalPresent or row.loadedMaterial~=s.ids.material then return end
        e.nocked=row
        local item=assert(s.player:getInventory():getItemWithID(s.ids.choiceId))
        ISInventoryPaneContextMenu.equipWeapon(item,false,false,s.player:getPlayerNum())
        s.choiceQueued=true
        return
    else
        local row=Fixture.snapshot(s)
        if not row or row.hands.secondary~=s.ids.choiceId or row.ammo~=0 or #row.arrows~=1 then return end
        e.choice=row
    end
    s.fresh=true
    drink(s)
end

return C
