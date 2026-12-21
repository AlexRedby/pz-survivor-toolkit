local F=require 'QueueCarriedFeed'
local Supplies=require 'QueueCarriedFeedSupplies'
local Animals=require 'QueueAnimalRestoration'
local C={}

local function chooseFood(p,animal,food)
    local holder=p:getPrimaryHandItem()
    assert(holder==p:getSecondaryHandItem() and holder:getAnimal()==animal)
    local menu=assert(ISInventoryPaneContextMenu.createMenu(p:getPlayerNum(),true,{holder},0,0),'no carried animal inventory menu')
    local selected,position
    for _,root in ipairs(menu.options)do
        if root.subOption then
            local sub=menu:getSubMenu(root.subOption)
            for i,option in ipairs(sub.options)do
                if option.onSelect==AnimalContextMenu.onFeedAnimalFood and option.target==p
                    and option.param1==animal and option.param2==food then
                    assert(not selected and not option.notAvailable and not option.isDisabled)
                    selected,position=sub,i
                end
            end
        end
    end
    assert(selected,'selected food absent from inventory menu')
    selected:setVisible(true)
    selected.mouseOver=position
    selected:onMouseUp(0,0)
end

local function assertProtected(q,body)
    local policy=PZSurvivorToolkit.ActionQueuePolicy
    local decision=policy.previewCancel(q,body,false)
    assert(not policy.inspect(body) and not decision.allowed and decision.reason=='edit_unknown'
        and not PZSurvivorToolkit.ActionQueue.cancel(q,body)
        and not PZSurvivorToolkit.ActionQueue.move(q,body,q.current,false),'this carried feed must stay protected')
    return decision.reason
end

local function queueFeed(state,q,food)
    local p,holder,animal=state.player,state.holder,state.animal
    local count=#q.queue
    chooseFood(p,animal,food)
    local body=q.queue[#q.queue]
    local kind=state.ids.bagId and 'PZSurvivorToolkitFeedFromBag' or 'ISFeedAnimalFromHand'
    assert(count>0 and #q.queue==count+1 and not body.action and body.Type==kind
        and body.food==food and body.animal==animal and F.holder(p,state.ids)==holder,'unexpected feed preparation')
    assert(body:isValid(),'original selected food must be accessible')
    if not PZSurvivorToolkit.Settings.actionQueue() then return body end
    if state.ids.bagId or state.ids.nextId then return body,assertProtected(q,body) end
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
        begin=function(action,phase)
            if not terminal(action,phase) then return false end
            -- A full animal skips the second meal in a single native tick.
            -- It can reach completion between consecutive client updates.
            if not state.ids.nextId and action==state.nextBody and action.foodID==-1 and not evidence.second then
                assert(state.first and action.food==state.food and action.animal==state.animal)
                evidence.second=F.snapshot(state)
            end
            return true
        end,
        finish=function(action,phase,ok)
            if terminal(action,phase) then
                local index=action==state.body and 1 or 2
                table.insert(evidence.finished,ok and index or -index)
            end
        end,
    }))
end

local function observeAdjacentFeeds(state,evidence)
    evidence.finished={}
    evidence.adjacentPhases={}
    local function phaseName(action,phase)
        if phase~='perform' and (isClient() or phase~='complete') then return end
        if action==state.body then return 'first-'..phase end
        if action==state.nextBody then return 'second-'..phase end
        if action==state.tail and phase=='perform' then return 'tail-perform' end
    end
    assert(PZSurvivorToolkit.ActionQueueLifecycle.registerObserver('fixture-adjacent-carried-feeds',{
        begin=function(action,phase)
            local name=phaseName(action,phase)
            if name=='first-perform' or name=='second-perform' then
                local holder,animal=F.holder(state.player,state.ids)
                assert(holder==state.holder and animal==state.animal and action.animal==animal
                    and action.food==state.food and action.action and action:isStarted())
                -- Feed.start marks the branch that runs stock.start, which
                -- blocks the animal and starts the feeding sound.
                local witness={luaTime=action.maxTime,nativeTime=action.action:getTime(),
                    startedMeal=action.startedMeal==true,sound=action.sound~=nil}
                if name=='first-perform' then
                    evidence.firstStart=witness
                else
                    evidence.secondStart=witness
                    -- SP has already run the first complete callback. Host
                    -- replicates stats, inventory and XP independently of Done.
                    if not isClient() then evidence.second=F.snapshot(state) end
                end
            end
            return name~=nil
        end,
        finish=function(action,phase,ok)
            local name=phaseName(action,phase)
            if not name then return end
            assert(ok,'adjacent feed or independent walk failed at '..name)
            table.insert(evidence.adjacentPhases,name)
            if name=='first-complete' then
                state.first=F.snapshot(state)
                assert(F.firstPaid(state.ids,state.first),'SP first completion did not settle the meal')
            end
            if phase==(isClient() and 'perform' or 'complete') then
                if action==state.body then table.insert(evidence.finished,1) end
                if action==state.nextBody then table.insert(evidence.finished,2) end
            end
            if name=='tail-perform' then
                local at,square=state.ids.placement,state.player:getSquare()
                evidence.tailArrived=action.result==BehaviorResult.Succeeded
                    and square:getX()==at.x and square:getY()==at.y and square:getZ()==at.z
            end
        end,
    }))
    if not isClient() then return end
    -- Capture in the verified Started dispatch, even if a one-tick native
    -- action finishes before the next fixture tick. Retain the exact receipt
    -- so its Completed can be checked after the queue has advanced.
    local ack=require 'PZSurvivorToolkit/ActionQueueAcknowledgements'
    state.receipts={}
    state.onFeedStarted=function(module,command,args)
        if module~='PZSurvivorToolkitActions' or command~='State' or type(args)~='table'
            or args.state~='started' or args.kind~=state.body.Type or args.player~=state.player:getOnlineID() then return end
        for _,action in ipairs({state.body,state.nextBody})do
            local record=ack.capture(action)
            if record and record.state=='started' and record.transaction==args.transaction and record.token==args.token then
                state.receipts[action]=record
            end
        end
    end
    Events.OnServerCommand.Add(state.onFeedStarted)
end

local function observeMilkCompletion(state,evidence)
    -- Require Toolkit's listener before ours so the receipt has been settled
    -- in this same dispatch, before any subsequent stat packet or tick.
    local ack=require 'PZSurvivorToolkit/ActionQueueAcknowledgements'
    local action=state.nextBody
    local record
    local function onState(module,command,args)
        if module~='PZSurvivorToolkitActions' or command~='State' or type(args)~='table'
            or args.protocol~=1 or args.kind~='ISFeedAnimalFromHand' or args.player~=state.player:getOnlineID() then return end
        if args.state=='started' then
            local current=ack.capture(action)
            if current and current.state=='started' and current.transaction==args.transaction
                and current.token==args.token then record=current end
            return
        end
        if not record or args.transaction~=record.transaction or args.token~=record.token
            or args.state~='completed' or ack.observe(action,record)~='completed' then return end
        Events.OnServerCommand.Remove(onState)
        local holder,animal=F.holder(state.player,state.ids)
        assert(holder==state.holder and animal==state.animal,'milk receipt lost the original held animal')
        local online=animal:getOnlineID()
        assert(online>=0 and getAnimal(online)==animal,'milk receipt lost the registered animal')
        local stats=animal:getStats()
        local meal=args.carriedMeal
        local replay=rawget(action,'toolkitMilkPlayback')
        local seen=type(replay)=='table' and replay.actor==state.player and replay.holder==holder
            and replay.animal==animal and {milk=replay.milk,beforeHunger=replay.beforeHunger,
                beforeThirst=replay.beforeThirst,hunger=replay.hunger,thirst=replay.thirst} or false
        evidence.milkCompletion={replay=seen,online=online,hunger=stats:get(CharacterStat.HUNGER),thirst=stats:get(CharacterStat.THIRST),
            server=type(meal)=='table' and {carrier=meal.carrier,animal=meal.animal,online=meal.online,
                tool=meal.tool,kind=meal.kind,hunger=meal.hunger,thirst=meal.thirst,milk=meal.milk} or false}
    end
    Events.OnServerCommand.Add(onState)
end

function C.produce(state,evidence)
    local p,ids=state.player,state.ids
    local q=ISTimedActionQueue.getTimedActionQueue(p)
    if ids.bagId and not state.bag then
        local bag=assert(p:getInventory():getItemById(ids.bagId))
        if not state.wearing then
            state.wearing=true
            ISInventoryPaneContextMenu.onWearItems({bag},p:getPlayerNum())
            return false
        end
        if p:hasTimedActions() or #q.queue>0 then return false end
        assert(p:isEquipped(bag) and bag:getContainer()==p:getInventory())
        state.bag=bag
    end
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
    evidence.menu='ISInventoryPaneContextMenu.createMenu+ISContextMenu.onMouseUp'
    if state.bag then assert(evidence.picked.inBag and evidence.picked.worn and not p:getInventory():contains(food)) end
    local at=ids.placement
    -- A separate walk keeps the body pending during the preview.
    ISTimedActionQueue.add(ISWalkToTimedAction:new(p,getSquare(at.x-1,at.y,at.z)))
    state.body,evidence.denial=queueFeed(state,q,food)
    if ids.initialHunger then
        -- Both menu choices happen before the first payment.
        if ids.case~=F.adjacent then
            local walk=ISWalkToTimedAction:new(p,getSquare(at.x,at.y,at.z))
            ISTimedActionQueue.add(walk)
            state.between=walk
        end
        if ids.nextId then state.secondFood=assert(p:getInventory():getItemWithID(ids.nextId)) end
        state.nextBody,evidence.nextDenial=queueFeed(state,q,state.secondFood or food)
        assert(not state.body.action and state.nextBody~=state.body)
        if isClient() and ids.case==Supplies.milkLeftCase then observeMilkCompletion(state,evidence) end
    end
    if ids.bagId or ids.nextId then
        local tailX=ids.initialHunger and ids.case~=F.adjacent and at.x-1 or at.x
        state.tail=ISWalkToTimedAction:new(p,getSquare(tailX,at.y,at.z))
        ISTimedActionQueue.add(state.tail)
    end
    if ids.case==F.adjacent then observeAdjacentFeeds(state,evidence)
    elseif ids.initialHunger or ids.bagId then observeFeeds(state,evidence) end
    return {producer='onFeedAnimalFood',bodyType=state.body.Type,tailQueued=true}
end

local function checkFood(state,evidence,body,expected)
    if body.food==expected then return end
    -- Host can replace the queued Lua reference while replicating the
    -- accepted move. Only accept that exact object in its new root slot.
    local root=state.player:getInventory()
    local id=state.ids.toolId
    assert(isClient() and state.ids.case==F.lost and body==state.body and evidence.movedAt
        and evidence.usedTool==id and body.foodID==id and expected:getID()==id
        and body.food and body.food:getID()==id and body.food:getFullType()==expected:getFullType()
        and body.food:getContainer()==root and root:getItemWithID(id)==body.food,
        'carried feed lost the selected inventory item')
end

function C.tick(state,evidence,queue)
    local body=queue.current
    if not body or not body:isStarted() then return end
    if state.ids.case==F.seed then
        if body==state.pickup then evidence.pickupStarted=true end
        return
    end
    if body==state.tail then
        assert(state.player:getPrimaryHandItem()==state.holder and state.player:getSecondaryHandItem()==state.holder)
        evidence.tailProgress=true
        return
    end
    if body==state.between and not state.first then
        if state.ids.nextId and isClient() then
            -- Inventory and the stat receipt can cross different native callbacks.
            local ack=PZSurvivorToolkit.ActionQueueAcknowledgements
            if ack.observe(state.body,state.receipts and state.receipts[state.body])~='completed' then return end
        end
        local current=F.snapshot(state)
        if F.firstPaid(state.ids,current) then
            local pending=state.nextBody
            assert(not pending.action and queue:indexOf(pending)>0 and pending:isValid())
            if evidence.editor then
                if state.ids.nextId then assertProtected(queue,pending)
                else
                    assert(not PZSurvivorToolkit.ActionQueuePolicy.inspect(pending)
                        and not PZSurvivorToolkit.ActionQueue.cancel(queue,pending),'stale portion retained an edit contract')
                end
            end
            if state.ids.nextId then evidence.betweenProgress=true end
            state.first=current
        end
        return
    end
    if body~=state.body and body~=state.nextBody or body:getJobDelta()<=0 and body.foodID~=-1 then return end
    local holder,animal=F.holder(state.player,state.ids)
    assert(holder==state.holder and animal==state.animal and body.animal==animal)
    checkFood(state,evidence,body,body==state.nextBody and state.secondFood or state.food)
    if body==state.body then
        evidence.usedTool=body.food:getID()
        evidence.usedAnimal=animal:getAnimalID()
    elseif not evidence.second and state.ids.case~=F.adjacent then
        assert(state.first and evidence.usedTool,'no food debit observed before second feed')
        evidence.second=F.snapshot(state)
        if state.secondFood then evidence.usedSecond=body.food:getID() end
    end
    if isClient() and (state.nextBody or state.ids.case==F.reload or state.bag) then
        state.receipts=state.receipts or {}
        state.receipts[body]=state.receipts[body] or PZSurvivorToolkit.ActionQueueAcknowledgements.capture(body)
    end
    if state.ids.case==F.lost and not evidence.movedAt then
        local accepted=not isClient() or PZSurvivorToolkit.ActionQueueAcknowledgements.state(body,state.receipts[body])=='started'
        if not accepted then return end
        evidence.movedAt=body:getJobDelta()
        assert(evidence.movedAt>0 and evidence.movedAt<.8)
        if isClient() then sendClientCommand('ModToolRestorationTest','MoveAcceptedMeal',{case=state.ids.case})
        else F.moveMeal(state) end
    end
end

function C.done(state,evidence)
    if not isClient() or (not state.nextBody and state.ids.case~=F.reload and not state.bag) then return end
    local ack=PZSurvivorToolkit.ActionQueueAcknowledgements
    evidence.terminals={}
    for i,body in ipairs({state.body,state.nextBody})do
        local status=ack.observe(body,state.receipts and state.receipts[body])
        if status=='started' or not status and state.ids.case==F.adjacent then return false end
        evidence.terminals[i]=status or false
    end
    if state.ids.case==F.adjacent then
        assert(evidence.terminals[1]=='completed' and evidence.terminals[2]=='completed',
            'the adjacent Host feeds did not both receive accepted completion')
        -- Wait for the owner's inventory, stats and XP to catch up independently.
        local current=F.snapshot(state)
        if not F.firstPaid(state.ids,current) then return false end
        state.first=current
        Events.OnServerCommand.Remove(state.onFeedStarted)
    end
end
return C
