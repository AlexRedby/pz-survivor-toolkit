if require('QueueTestSelection').cases[1]~='animal-care-peers' then return end
require 'PZSurvivorToolkit/ActionQueuePanel'
require 'ISUI/ISInventoryPaneContextMenu'
local P=require 'QueueEnergyPlacement'
local F=require 'QueueAnimalRestoration'
local J=require 'QueueHealthEvents'
local preflight=require 'QueuePreflight'
local T=PZSurvivorToolkit
local module='AnimalCarePeers'
local player,role,queue,ids,animal,tool,placing,body,receipt,phase,since
local evidence={}
local function mark(nextPhase)
    phase,since=nextPhase,getTimestampMs()
end
local function send(command,args)
    sendClientCommand(module,command,args or {targetId=ids.targetId})
end
local function fail(reason)
    print('[QUEUE_TEST] FAIL mod-tool-restoration peers '..tostring(phase)..' '..tostring(reason))
    phase='failed'
end
local function produce(shear)
    assert(#queue.queue==0 and F.target(ids)==animal and not F.blocked(animal),'unexpected initial client hold')
    if shear then AnimalContextMenu.onShearAnimal(animal,player,tool)
    else AnimalContextMenu.onFeedAnimalFood(player,animal,tool) end
    local kind=shear and 'ISShearAnimal' or 'ISFeedAnimalFromHand'
    for _,action in ipairs(queue.queue)do
        if action.Type==kind and action.animal==animal then body=action end
    end
    assert(body and not body.action and F.blocked(animal),'missing queued animal hold')
    assert((shear and body.shear or body.food)==tool,'unexpected care input')
    local decision=T.ActionQueuePolicy.previewCancel(queue,body,false)
    assert(not decision.allowed and decision.blocker==body and decision.reason=='edit_animal_care')
    assert(not T.ActionQueue.cancel(queue,body) and queue:indexOf(body)~=-1 and F.blocked(animal))
    evidence.body,evidence.denial,evidence.queued=kind,decision.reason,true
    mark(shear and 'starting' or 'walking')
end
local function receive(command,args)
    if command=='Place' then
        assert(phase=='join')
        placing=P.beginCentered(player,args)
        mark('placing')
    elseif command=='Prepared' then
        assert(phase=='prepared')
        ids=args
        assert((role=='client1' and ids.owner or ids.peer)==player:getOnlineID())
        mark('loading')
    elseif command=='Shear' then
        assert(phase=='ready' and role=='client1')
        produce(true)
    elseif command=='Approach' then
        assert(phase=='ready' and role=='client2')
        produce(false)
    elseif command=='Stop' then
        assert(phase=='active' and role=='client1' and queue.current==body and F.blocked(animal)
            and T.ActionQueueAcknowledgements.observe(body,receipt)=='started','shear did not overlap peer approach')
        body:forceStop()
        mark('stopping')
    elseif command=='Observe' then
        assert(phase=='waiting' and role=='client2' and F.target(ids)==animal)
        evidence.afterOwner=F.blocked(animal)
        send('Observed')
        mark('complete')
    elseif command=='Complete' then
        assert(phase=='complete')
        evidence.actor,evidence.targetId,evidence.item=player:getOnlineID(),ids.targetId,tool:getID()
        print('[MOD_TOOL_RESTORATION] PEER_CLIENT '..J.encode(evidence))
        print('[MOD_TOOL_RESTORATION] COMPLETE '..J.encode({cases={'animal-care-peers'}}))
        mark('done')
    else error('invalid animal peer response') end
end
Events.OnServerCommand.Add(function(name,command,args)
    if name~=module or phase=='failed' then return end
    local ok,reason=pcall(receive,command,args)
    if not ok then fail(reason) end
end)
preflight.onGameStart(Events,function()
    player=getPlayer()
    role=player:getUsername()
    queue=ISTimedActionQueue.getTimedActionQueue(player)
    player:setGodMod(true)
    player:setGhostMode(true)
    player:setAutoDrink(false)
    PZAPI.ModOptions:getOptions('PZSurvivorToolkit'):getOption('ActionQueue'):setValue(true)
    player:getModData().P4TidyUpMeister={doNotReequip=false}
    mark('hello')
end)
local function tick()
    -- The initial partner may still be loading. The runner owns this deadline.
    if phase=='join' then return end
    assert(getTimestampMs()-since<90000,'animal peer timeout')
    if phase=='hello' then
        assert(isClient() and T.Settings.actionQueue() and T.Settings.automaticRestoration(player)
            and not player:isTimedActionInstant() and not P4TidyUpMeister)
        send('Join',{origin=role=='client1' and P.choose(player) or false})
        mark('join')
    elseif phase=='placing' then
        local proof=P.poll(placing)
        if proof then send('Placed',proof);mark('prepared') end
    elseif phase=='loading' then
        animal=F.target(ids)
        tool=player:getPrimaryHandItem()
        if not animal or not animal:isExistInTheWorld() or not animal:getAttachmentWorldPos('head')
            or not animal:getAttachmentWorldPos('leftshear') or not animal:getAttachmentWorldPos('rightshear')
            or not tool or tool:getID()~=(role=='client1' and ids.shearId or ids.foodId) then return end
        send('Ready')
        mark('ready')
    elseif phase=='starting' and queue.current==body and body:isStarted() and body:getJobDelta()>0 then
        receipt=T.ActionQueueAcknowledgements.capture(body)
        if receipt and T.ActionQueueAcknowledgements.observe(body,receipt)=='started' then
            send('Started')
            mark('active')
        end
    elseif phase=='walking' then
        local walk=queue.current
        assert(walk and (walk.Type=='ISWalkToTimedAction' or walk.Type=='ISWalkToTimedActionF')
            and not body.action,'feed progressed before interruption')
        if not walk:isStarted() then return end
        evidence.walk=walk.Type
        walk:forceStop()
        mark('stopping')
    elseif phase=='stopping' and #queue.queue==0 and not player:hasTimedActions() then
        assert(F.target(ids)==animal and player:getPrimaryHandItem()==tool)
        evidence.afterStop=F.blocked(animal)
        if role=='client1' then send('Stopped');mark('complete')
        else assert(not body.action);send('Interrupted');mark('waiting') end
    end
end
preflight.onTick(Events,function()
    if not phase or phase=='failed' or phase=='done' then return end
    local ok,reason=pcall(tick)
    if not ok then fail(reason) end
end)
