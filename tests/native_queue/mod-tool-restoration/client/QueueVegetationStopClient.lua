require 'Animal/ISScytheGrassCursor'
local F=require 'QueueVegetationStop'
local T=PZSurvivorToolkit
local C={}
local active

Events.OnServerCommand.Add(function(module,command,args)
    if module~='VegetationStopTest' or command~='Paid' or not active then return end
    if args.case==active.ids.case and args.toolId==active.ids.toolId then
        active.paid=args
    end
end)

function C.produce(s)
    local player,ids=s.player,s.ids
    local item=assert(player:getInventory():getItemById(ids.toolId))
    active=s
    if F.tree(ids.case) then
        ISWorldObjectContextMenu.doChopTree(player,assert(F.target(ids)))
        return {producer='doChopTree',bodyType='ISChopTreeAction',tailQueued=ids.case=='cut-tree-stop'}
    end
    local cursor=ISScytheGrassCursor:new(player,item)
    local square=assert(getSquare(ids.x-1,ids.y-1,ids.z))
    assert(cursor.radius==3 and cursor:isValid(square),'stock full-size scythe cursor refused the seeded patch')
    cursor:create(square:getX(),square:getY(),square:getZ(),false,nil)
    return {producer='ISScytheGrassCursor:create',bodyType='ISScything',
        expectedBodyItemId=ids.toolId,tailQueued=true}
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
    if s.ids.case=='cut-tree-return' then
        if not s.tail then
            for _,queued in ipairs(q.queue) do
                if queued.Type=='ISDrinkFluidAction' and queued.item:getID()==s.ids.tailId then s.tail=queued end
            end
            assert(s.tail,'missing independent drink behind the chop')
        end
        if not e.atHit and action and action.Type==e.bodyType and F.paid(s) then
            assert(action.tree==F.target(s.ids) and action.axe:getID()==s.ids.toolId,'wrong tree or axe')
            e.paid=F.paid(s)
            e.atHit=assert(F.snapshot(s))
        end
        if action==s.tail and not e.beforeDrink then e.beforeDrink=assert(F.snapshot(s)) end
        return
    end
    if not e.atStop and action and action.Type==e.bodyType and action.action and action:isStarted() then
        if F.tree(s.ids.case) then
            local paid=F.paid(s)
            if not paid then return end
            assert(action.tree==F.target(s.ids) and action.axe and action.axe:getID()==s.ids.toolId,
                'different native tree or tool at paid stop')
            e.paid=paid
        else
            local delta=action:getJobDelta()
            if delta<=0 then return end
            if isClient() then
                local ack=T.ActionQueueAcknowledgements
                if ack.state(action,ack.capture(action))~='started' then return end
            end
            assert(action.sq==getSquare(s.ids.x-1,s.ids.y-1,s.ids.z) and action.radius==3,
                'scythe action did not target the selected patch')
            e.cancelDelta=delta
        end
        e.atStop=assert(F.snapshot(s))
        action:forceStop()
    elseif e.atStop and not s.fresh and #q.queue==0 and not s.player:hasTimedActions() then
        s.fresh=true
        drink(s)
    end
end

function C.done()
    active=nil
end

return C
