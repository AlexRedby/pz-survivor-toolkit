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

local function queueFeed(state,q)
    local p,holder,animal,food=state.player,state.holder,state.animal,state.food
    local count=#q.queue
    chooseFood(p,animal,food)
    local body=q.queue[#q.queue]
    assert(count>0 and #q.queue==count+1 and not body.action and body.Type=='ISFeedAnimalFromHand'
        and body.food==food and body.animal==animal and F.holder(p,state.ids)==holder,'unexpected feed preparation')
    if not PZSurvivorToolkit.Settings.actionQueue() then return body end
    local policy=PZSurvivorToolkit.ActionQueuePolicy
    local facts=policy.inspect(body)
    -- The carried animal has no world AI state on Host.
    assert(facts and facts.carriedFeed and not facts.animalMovement
        and facts.items[holder:getID()] and facts.items[state.ids.toolId]
        and facts.targets[animal] and facts.cancelOperation==false,'missing carried feed binding')
    local decision=policy.previewCancel(q,body,false)
    assert(not decision.allowed and decision.blocker==body and not PZSurvivorToolkit.ActionQueue.cancel(q,body))
    return body,decision.reason
end

local function observeFeeds(state,evidence)
    local function terminal(action,phase)
        return (action==state.body or action==state.nextBody) and phase==(isClient() and 'perform' or 'complete')
    end
    evidence.finished={}
    assert(PZSurvivorToolkit.ActionQueueLifecycle.registerObserver('fixture-carried-feeds',{
        begin=terminal,
        finish=function(action,phase,ok)
            if terminal(action,phase) then
                local index=action==state.body and 1 or 2
                table.insert(evidence.finished,ok and index or -index)
            end
        end,
    }))
end

function C.produce(state,evidence)
    local p,ids=state.player,state.ids
    local q=ISTimedActionQueue.getTimedActionQueue(p)
    if ids.case==F.reload then
        local before,server=evidence.before,ids.baseline
        print('[MOD_TOOL_RESTORATION] LOADED '..require('QueueHealthEvents').encode(before))
        assert(server.registered and before.registered and server.online==before.online and server.online>=0
            and server.carrier==ids.carrierId and before.carrier==server.carrier
            and before.animal==ids.targetId and server.animal==ids.targetId
            and before.carrot and server.carrot and math.abs(before.food-server.food)<.0001
            and math.abs(before.food+.08)<.0001
            and not before.fed and not server.fed,'restored Host holder, animal route or carrot differs')
    elseif not state.pickup then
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
        if ids.case==F.seed then
            return {producer='onPickupAnimal',bodyType='ISPickupAnimal',tailQueued=true}
        end
        state.deadline=getTimestampMs()+15000
        return false
    end
    if state.pickup and q.current==state.pickup and state.pickup:isStarted() then evidence.pickupStarted=true end
    local holder,animal=F.holder(p,ids)
    local hunger=animal and animal:getStats():get(CharacterStat.HUNGER)
    if #q.queue>0 or p:hasTimedActions() or not holder or math.abs(hunger-(ids.initialHunger or 1))>.01 then
        assert(ids.case~=F.reload,'restored pickup is not ready for native feeding')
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
    assert(ids.case==F.reload or evidence.pickupStarted,'animal appeared in hands without a running pickup')
    local food=assert(p:getInventory():getItemById(ids.toolId))
    state.holder,state.animal,state.food=holder,animal,food
    evidence.picked=F.snapshot(state)
    local at=ids.placement
    -- A separate walk keeps the body pending during the preview.
    ISTimedActionQueue.add(ISWalkToTimedAction:new(p,getSquare(at.x-1,at.y,at.z)))
    state.body,evidence.denial=queueFeed(state,q)
    if ids.initialHunger then
        -- Queue both requests before any debit. Observe the surviving item
        -- during a real walk, before the next feed has a native action.
        local walk=ISWalkToTimedAction:new(p,getSquare(at.x,at.y,at.z))
        ISTimedActionQueue.add(walk)
        state.between=walk
        state.nextBody,evidence.nextDenial=queueFeed(state,q)
        assert(not state.body.action and state.nextBody~=state.body)
        observeFeeds(state,evidence)
    end
    return {producer='onFeedAnimalFood',bodyType=state.body.Type,tailQueued=true}
end

function C.tick(state,evidence,queue)
    local body=queue.current
    if not body or not body:isStarted() then return end
    if state.ids.case==F.seed then
        if body==state.pickup then evidence.pickupStarted=true end
        return
    end
    if body==state.between and not state.first then
        local current=F.snapshot(state)
        if current.food and current.food>state.ids.baseline.food and current.fed then
            local pending=state.nextBody
            assert(not pending.action and queue:indexOf(pending)>0 and pending:isValid())
            if evidence.editor then
                assert(not PZSurvivorToolkit.ActionQueuePolicy.inspect(pending)
                    and not PZSurvivorToolkit.ActionQueue.cancel(queue,pending),'stale portion retained an edit contract')
            end
            state.first=current
        end
        return
    end
    if body~=state.body and body~=state.nextBody or body:getJobDelta()<=0 then return end
    local holder,animal=F.holder(state.player,state.ids)
    assert(holder==state.holder and animal==state.animal and body.food==state.food and body.animal==animal)
    if body==state.body then
        evidence.usedTool=body.food:getID()
        evidence.usedAnimal=animal:getAnimalID()
    elseif not evidence.second then
        assert(state.first and evidence.usedTool,'no partial food debit observed before second feed')
        evidence.second=F.snapshot(state)
    end
    if isClient() and (state.nextBody or state.ids.case==F.reload) then
        state.receipts=state.receipts or {}
        state.receipts[body]=state.receipts[body] or PZSurvivorToolkit.ActionQueueAcknowledgements.capture(body)
    end
end

function C.done(state,evidence)
    if not isClient() or (not state.nextBody and state.ids.case~=F.reload) then return end
    local ack=PZSurvivorToolkit.ActionQueueAcknowledgements
    evidence.terminals={}
    for i,body in ipairs({state.body,state.nextBody})do
        local status=ack.observe(body,state.receipts and state.receipts[body])
        if status=='started' then return false end
        evidence.terminals[i]=status or false
    end
end
return C
