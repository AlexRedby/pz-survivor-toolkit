local F=require 'QueueCarriedFeed'
local Animals=require 'QueueAnimalRestoration'
local C={}

local function chooseFood(p,animal,food)
    local menu=ISContextMenu.get(p:getPlayerNum(),0,0)
    AnimalContextMenu.doFeedFromHandMenu(p,animal,menu)
    local choice
    for _,root in ipairs(menu.options)do
        if root.subOption then
            for _,option in ipairs(menu:getSubMenu(root.subOption).options)do
                if option.onSelect==AnimalContextMenu.onFeedAnimalFood and option.target==p
                    and option.param1==animal and option.param2==food then
                    assert(not choice and not option.notAvailable)
                    choice=option
                end
            end
        end
    end
    menu:hideAndChildren()
    assert(choice,'selected food absent from native feed menu')
    choice.onSelect(choice.target,choice.param1,choice.param2)
end

function C.produce(state,evidence)
    local p,ids=state.player,state.ids
    local q=ISTimedActionQueue.getTimedActionQueue(p)
    if not state.pickup then
        -- A newly streamed Host animal can appear before its registry and
        -- tile settle. Dispatch only once, after a stable, reachable target.
        local target=Animals.target(ids)
        if not target or not target:isExistInTheWorld() or not target:getSquare()
            or isClient() and getAnimal(ids.online)~=target
            or p:getSquare():DistTo(target:getSquare())>=3 or not p:getSquare():canReachTo(target:getSquare())
            or p:isPlayerMoving() or p:hasTimedActions() or #q.queue>0 then
            state.readySince=nil
            return false
        end
        p:faceThisObject(target)
        if p:shouldBeTurning() or target~=state.candidate then
            state.candidate,state.readySince=target,nil
            return false
        end
        state.readySince=state.readySince or getTimestampMs()
        if getTimestampMs()-state.readySince<500 then return false end
        AnimalContextMenu.onPickupAnimal(target,p)
        for _,action in ipairs(q.queue)do
            if action.Type=='ISPickupAnimal' then state.pickup=action end
        end
        assert(state.pickup and state.pickup.animal:getAnimalID()==ids.targetId,'no stock pickup queued')
        state.deadline=getTimestampMs()+15000
        return false
    end
    if q.current==state.pickup and state.pickup:isStarted() then evidence.pickupStarted=true end
    local holder,animal=F.holder(p,ids)
    if #q.queue>0 or p:hasTimedActions() or not holder or animal:getStats():get(CharacterStat.HUNGER)<.99 then
        if getTimestampMs()>state.deadline then
            local item=p:getPrimaryHandItem()
            local a=item and instanceof(item,'AnimalInventoryItem') and item:getAnimal()
            error('pickup incomplete, started='..tostring(evidence.pickupStarted)
                ..' valid='..tostring(state.pickup:isValid())..' current='..tostring(q.current and q.current.Type)
                ..' primary='..tostring(item and item:getFullType())..' both='..tostring(item==p:getSecondaryHandItem())
                ..' root='..tostring(item and item:getContainer()==p:getInventory())
                ..' target='..tostring(ids.targetId)..' held='..tostring(a and a:getAnimalID())
                ..' inWorld='..tostring(a and a:isExistInTheWorld())..' vehicle='..tostring(a and a:getVehicle())
                ..' hunger='..tostring(a and a:getStats():get(CharacterStat.HUNGER)))
        end
        return false
    end
    assert(evidence.pickupStarted,'animal appeared in hands without a running pickup')
    local food=assert(p:getInventory():getItemById(ids.toolId))
    state.holder,state.animal,state.food=holder,animal,food
    evidence.picked=F.snapshot(state)
    local at=ids.placement
    -- A separate walk keeps the body pending during the preview.
    ISTimedActionQueue.add(ISWalkToTimedAction:new(p,getSquare(at.x-1,at.y,at.z)))
    local count=#q.queue
    chooseFood(p,animal,food)
    local body=q.queue[#q.queue]
    assert(count>0 and #q.queue==count+1 and not body.action and body.Type=='ISFeedAnimalFromHand'
        and body.food==food and body.animal==animal and F.holder(p,ids)==holder,'unexpected feed preparation')
    if evidence.editor then
        local policy=PZSurvivorToolkit.ActionQueuePolicy
        local facts=policy.inspect(body)
        -- A carried Host animal has no world AI state. Its debug behavior
        -- string dereferences that absent state, so check the queue's actual
        -- movement dependency here and the menu setter in the Lua model.
        assert(facts and facts.carriedFeed and not facts.animalMovement
            and facts.items[holder:getID()] and facts.items[ids.toolId]
            and facts.targets[animal] and facts.cancelOperation==false,'missing carried feed binding')
        local decision=policy.previewCancel(q,body,false)
        evidence.denial=decision.reason
        assert(not decision.allowed and decision.blocker==body and not PZSurvivorToolkit.ActionQueue.cancel(q,body))
    end
    state.body=body
    return {producer='onFeedAnimalFood',bodyType=body.Type,tailQueued=true}
end

function C.tick(state,evidence,queue)
    local body=state.body
    if queue.current~=body or not body:isStarted() or body:getJobDelta()<=0 or evidence.usedTool then return end
    local holder,animal=F.holder(state.player,state.ids)
    assert(holder==state.holder and animal==state.animal and body.food==state.food and body.animal==animal)
    evidence.usedTool=body.food:getID()
    evidence.usedAnimal=animal:getAnimalID()
end
return C
