local F=require 'QueueAnimalRestoration'
local C={}
local profiles={
    ['animal-butcher']={'onButcherAnimal','ISButcherAnimal'},
    ['animal-shear']={'onShearAnimal','ISShearAnimal'},
    ['animal-feed']={'onFeedAnimalFood','ISFeedAnimalFromHand'},
    ['animal-water']={'onGiveWater','ISGiveWaterToAnimal'},
}
local observed
Events.OnServerCommand.Add(function(module,command,args)
    if not observed or module~='PZSurvivorToolkitActions' or command~='State' or args.kind~='ISShearAnimal'
        or args.player~=observed.player:getOnlineID() then return end
    if args.state=='started' then observed.token,observed.transaction=args.token,args.transaction end
    if args.token==observed.token and args.transaction==observed.transaction then
        observed.state,observed.outcome=args.state,args.shearOutcome or false
    end
end)
function C.produce(state)
    local p,ids=state.player,state.ids
    local a=assert(F.target(ids),'selected animal is absent')
    local tool=assert(p:getInventory():getItemById(ids.toolId))
    local profile=profiles[ids.case] or profiles['animal-shear']
    local movement
    if F.checkMovement(ids.case) then
        if not isClient() then a:getBehavior():setBlockMovement(false) end
        movement={before=F.blocked(a)}
    end
    observed=isClient() and profile[2]=='ISShearAnimal' and {player=p} or nil
    if profile[1]=='onButcherAnimal' or profile[1]=='onShearAnimal' then
        AnimalContextMenu[profile[1]](a,p,tool)
    else
        AnimalContextMenu[profile[1]](p,a,tool)
    end
    if movement then movement.queued=F.blocked(a) end
    if movement and PZSurvivorToolkit.Settings.actionQueue() then
        local queue=ISTimedActionQueue.queues[p]
        local policy=PZSurvivorToolkit.ActionQueuePolicy
        local body
        for _,action in ipairs(queue.queue)do
            if action.Type==profile[2] and action.animal==a then body=action end
        end
        assert(body,'missing queued care action')
        local contract,source=policy.inspect(body)
        assert(source=='toolkit.animal-care' and contract and contract.targets[a] and contract.items[tool:getID()]
            and contract.knownInputs==false and contract.cancelOperation==false,'missing protected care inputs')
        local decision=policy.previewCancel(queue,body,false)
        assert(not decision.allowed and decision.reason=='edit_animal_care' and decision.blocker==body,
            'unexpected care cancellation preview '..tostring(decision.reason))
    end
    if movement then movement.afterPreview=F.blocked(a) end
    return {producer=profile[1],bodyType=profile[2],movement=movement}
end
function C.tick(state,evidence,queue)
    local action=queue.current
    if not action or not action.action or not action:isStarted() or action:getJobDelta()<=0 then return end
    if action.Type==evidence.bodyType and not evidence.usedTool then
        if state.ids.case=='animal-shear-stop' and isClient() and
            not PZSurvivorToolkit.ActionQueueAcknowledgements.capture(action) then return end
        local tool=state.player:getPrimaryHandItem()
        evidence.usedTool=tool and tool:getID() or false
        local t=F.target(state.ids)
        evidence.usedTarget=t~=nil and (action.animal==t or action.body==t)
        if evidence.movement then evidence.movement.active=F.blocked(t) end
        if state.ids.case=='animal-shear-stop' then
            evidence.stoppedByPlayer=true
            action:forceStop()
        end
    elseif action.Type=='ISDrinkFluidAction' and action.item:getID()==state.ids.tailId and not evidence.beforeTail then
        evidence.beforeTail=F.snapshot(state)
    end
end
function C.done(state,evidence,bodyAction,bodyReceipt)
    if evidence.movement then evidence.movement.settled=F.blocked(F.target(state.ids)) end
    if not isClient() or evidence.bodyType~='ISShearAnimal' then return end
    local ack=PZSurvivorToolkit.ActionQueueAcknowledgements
    local terminal=bodyAction and bodyReceipt and ack.observe(bodyAction,bodyReceipt)
    if not terminal or terminal=='started' then
        state.receiptDeadline=state.receiptDeadline or getTimestampMs()+5000
        if getTimestampMs()<state.receiptDeadline then return false end
    end
    evidence.shearTerminal=terminal or false
    evidence.shearOutcome=bodyAction and bodyReceipt and ack.shearOutcome(bodyAction,bodyReceipt) or false
    evidence.wireTerminal=observed and observed.state or false
    evidence.wireOutcome=observed and observed.outcome or false
    observed=nil
end
return C
