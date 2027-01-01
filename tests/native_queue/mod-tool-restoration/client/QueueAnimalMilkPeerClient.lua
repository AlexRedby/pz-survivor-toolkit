local config=require 'QueueTestSelection'
if config.cases[1]~='animal-milk-peers' then return end
require 'ISUI/Animal/ISAnimalContextMenu'
local F=require 'QueueAnimalMilkPeers'
local Reconnect=F.variant=='late' and require 'QueueAnimalMilkPeerReconnect' or nil
local P=require 'QueueEnergyPlacement'
local player,role,queue,ids,animal,tool,placing,body,phase,since,setting,oldSetting
local startedNative,remoteGuest,firstGap
local lastPreparation,reportedWait,rejoinPose
local evidence={}
local function mark(nextPhase)
 phase,since=nextPhase,getTimestampMs()
end
local function send(command,args)
 sendClientCommand(F.module,command,args or {targetId=ids.targetId})
end
local function activeBody()
 local native=body and body.action
 local live=native and queue.current==body and body:isStarted() and not native:finished()
   and not native:isForceComplete() and player:getCharacterActions():contains(native) or false
 if live then
  assert(not startedNative or startedNative==native,'active care body changed its native action')
  local input=body.Type=='ISMilkAnimal' and body.bucket or body.food
  assert(body.animal==animal and body.character==player and input and input:getID()==ids.tools[role],
    'active native action switched its cow, player or input')
 end
 return live
end
local function observed()
 local sample={actor=player:getOnlineID(),targetId=animal:getAnimalID(),pose=F.pose(animal),active=activeBody(),
   at=getTimestampMs(),idle=#queue.queue==0 and not player:hasTimedActions(),
   item=F.amount(player,ids,role),body=body and body.Type or false}
 -- A server command can arrive between ticks, including just before clear.
 if sample.active and not sample.pose.blocked and not evidence.firstLocalUnblocked then
  evidence.firstLocalUnblocked=sample.at
 end
 return sample
end
-- The host receives the guest's action state, not the guest's NetTimedAction.
-- Sample the same remote actor through the host's terminal callback.
local function observeGuest(sample)
 local guest=getPlayerByOnlineID(ids.actors.client2)
 if not remoteGuest and sample then remoteGuest=guest end
 local same=guest~=nil and guest==remoteGuest and guest~=player and guest:getUsername()=='client2'
 local state=guest and guest:getActionStateName() or false
 local milking=guest and guest:getVariableBoolean('milkanimal') or false
 if not firstGap and (not same or state~='milkanimal' or not milking) then firstGap=getTimestampMs() end
 if sample then
  sample.guestReplica={actor=guest and guest:getOnlineID() or -1,state=state,milking=milking,
    sameActor=same,firstGap=firstGap or false}
 end
end
local function fail(reason)
 if setting then setting:setValue(oldSetting) end
 print('[QUEUE_TEST] FAIL mod-tool-restoration milk peers '..tostring(phase)..' '..tostring(reason))
 phase='failed'
end
local function start()
 assert(#queue.queue==0 and not player:hasTimedActions() and F.target(ids)==animal and F.tool(player,ids,role)==tool)
 if F.variant=='full' and role=='client1' then
  assert(player:getInventory():getItemsFromFullType(tool:getFullType()):size()==1,'alternate native bottle available')
 end
 evidence.firstLocalUnblocked=false
 evidence.before=observed()
 local feed=F.variant=='feed' and role=='client1'
 if feed then AnimalContextMenu.onFeedAnimalFood(player,animal,tool)
 else AnimalContextMenu.onMilkAnimal(animal,player,tool,false) end
 local kind=feed and 'ISFeedAnimalFromHand' or 'ISMilkAnimal'
 for _,action in ipairs(queue.queue) do
  if action.Type==kind and action.animal==animal then assert(not body);body=action end
 end
 assert(body and not body.action and queue.current~=body and (feed and body.food or body.bucket)==tool
   and F.blocked(animal),'wrong pending native care body or movement flag')
 evidence.queued=observed()
 if config.mode=='toolkit' then
  local canceled,reason=PZSurvivorToolkit.ActionQueue.cancel(queue,body)
  assert(canceled==false and (reason=='edit_animal_care' or reason=='edit_unknown')
    and queue:indexOf(body)>1 and F.blocked(animal),'pending care cancellation was opened without a movement proof')
  evidence.denial=reason
 end
 mark('working')
end
-- The model can load while the animal is still interpolating from the
-- corner of its tile. The native menu takes a single walk target.
local function atPosition(x,y,z)
 return animal:getZ()==z and math.abs(animal:getX()-x)<=.1 and math.abs(animal:getY()-y)<=.1
end
local function receive(command,args)
 if command=='Place' then
  assert(phase=='join' or phase=='rejoining')
  placing=P.beginCentered(player,args);mark('placing')
 elseif command=='Prepared' then
  assert(phase=='prepared' and args.actors[role]==player:getOnlineID())
  ids=args;mark('loading')
 elseif command=='Leave' then
  assert(Reconnect and role=='client2' and phase=='ready' and args.targetId==ids.targetId)
  assert(#queue.queue==0 and not player:hasTimedActions(),'observer has work before native reconnect')
  setting:setValue(oldSetting)
  Reconnect.begin();mark('leaving')
 elseif command=='Start' then
  assert(phase=='ready' and args.targetId==ids.targetId)
  if evidence.rejoined then
   rejoinPose=assert(args.pose)
   mark('sync')
  else start() end
 elseif command=='Stop' then
  assert(phase=='active' and args.targetId==ids.targetId)
  evidence.cancel=observed()
  assert(evidence.cancel.active,'care action already ended before native stop')
  if role=='client1' and Reconnect then observeGuest(evidence.cancel) end
  ISTimedActionQueue.clear(player);mark('stopping')
  send('Canceled',evidence.cancel)
 elseif command=='ObserveHostAtJoin' then
  assert(Reconnect and role=='client1' and phase=='active' and args.targetId==ids.targetId)
  ids.actors.client2=assert(args.guestActor)
  evidence.atGuestJoin=observed()
  assert(evidence.atGuestJoin.active,'host native action ended during guest reconnect')
  send('HostAtJoin',evidence.atGuestJoin)
 elseif command=='Observe' then
  assert(args.targetId==ids.targetId and (role=='client1' and phase=='ended' or role=='client2' and phase=='active'))
  evidence.overlap=observed()
  if role=='client1' then observeGuest(evidence.overlap) end
  assert(evidence.overlap.active==(role=='client2'),'guest did not still hold a native milking action')
  send('Overlap',evidence.overlap)
 elseif command=='Complete' then
  assert(phase=='ended' and args.targetId==ids.targetId)
  evidence.queueEnabled=PZSurvivorToolkit.Settings.actionQueue()
  setting:setValue(oldSetting)
  evidence.optionRestored=setting:getValue()==oldSetting
  evidence.variant=F.variant
  F.raw('MILK_PEER_CLIENT',evidence)
  F.raw('COMPLETE',{cases={F.case}})
  mark('done')
 else error('unexpected milk peer response') end
end
Events.OnServerCommand.Add(function(name,command,args)
 if name~=F.module or phase=='failed' then return end
 local ok,reason=pcall(receive,command,args)
 if not ok then fail(reason) end
end)
local preflight=require 'QueuePreflight'
preflight.onGameStart(Events,function()
 player=getPlayer()
 role=player:getUsername()
 queue=ISTimedActionQueue.getTimedActionQueue(player)
 player:setGodMod(true);player:setGhostMode(true);player:setAutoDrink(false)
 setting=PZAPI.ModOptions:getOptions('PZSurvivorToolkit'):getOption('ActionQueue')
 oldSetting=setting:getValue();setting:setValue(config.mode=='toolkit')
 if Reconnect and Reconnect.rejoining() then
  ids,animal,tool,placing,body,startedNative=nil,nil,nil,nil,nil,nil
  evidence={}
  mark('rejoin-hello')
 else mark('hello') end
end)
local function tick()
 -- The initial partner may still be loading. The runner owns this deadline.
 if phase=='join' then return end
 assert(getTimestampMs()-since<90000,'milk peer client timed out')
 if remoteGuest and not evidence.overlap and not firstGap then observeGuest() end
 if phase=='hello' then
  assert(isClient() and not player:isTimedActionInstant(),'ordinary native Host actions required')
  local origin=role=='client1' and P.choose(player,function(value)
   local square=getCell():getGridSquare(value.x+2,value.y,value.z)
   return square and square:isFree(false) and not square:getRoom()
  end) or false
  send('Join',{origin=origin});mark('join')
 elseif phase=='rejoin-hello' then
  if player:getOnlineID()<0 or not player:getSquare() then return end
  Reconnect.connected(player)
  send('Rejoin',{actor=player:getOnlineID()});mark('rejoining')
 elseif phase=='placing' then
  local proof=P.poll(placing)
  if proof then send('Placed',proof);mark('prepared') end
 elseif phase=='loading' then
  animal=F.target(ids);tool=F.tool(player,ids,role)
  if not animal or not animal:isExistInTheWorld() or not tool or not animal:getAttachmentWorldPos('leftmilk')
    or not animal:getAttachmentWorldPos('rightmilk') or animal:getData():getMilkQuantity()<1 then return end
  if Reconnect and role=='client2' and Reconnect.rejoining() then
   evidence.rejoined=observed()
  else
   local pos=ids.placement
   if not atPosition(pos.x+1.5,pos.y+.5,pos.z) then return end
  end
  send('Ready');mark('ready')
 elseif phase=='sync' and atPosition(rejoinPose.x,rejoinPose.y,rejoinPose.z) then
  start()
 elseif phase=='working' and activeBody() then
  startedNative=body.action
  evidence.started=observed()
  if role=='client1' and not Reconnect then observeGuest(evidence.started) end
  send('Started',evidence.started);mark('active')
 elseif phase=='working' then
  -- The first player can finish while the other is still approaching the
  -- cow. Distinguish a stalled approach from an actual overlapping action.
  local current=queue.current
  local index=queue:indexOf(body)
  local waiting=getTimestampMs()-since>=5000
  if current~=lastPreparation or index<1 or (waiting and not reportedWait) then
   lastPreparation,reportedWait=current,waiting
   local location=current and current.Type=='ISWalkToTimedActionF' and current.location
   F.raw('MILK_PEER_PREPARATION',{role=role,current=current and current.Type or false,position=index,
      actor={x=player:getX(),y=player:getY()},cow=F.pose(animal),at=getTimestampMs(),
      target=location and {x=location:x(),y=location:y()} or false})
  end
  assert(index>0,'pending care action disappeared before it started')
 elseif (phase=='active' or phase=='stopping') and #queue.queue==0 and not player:hasTimedActions() then
  assert(startedNative and (not body.action or startedNative==body.action),'terminal care action was replaced')
  evidence.sameNative=true
  evidence.ended=observed();send('Ended',evidence.ended);mark('ended')
 elseif phase=='active' then
  assert(not body.action or startedNative==body.action,'care action replaced while active')
  if role=='client2' then assert(body.action==startedNative and queue.current==body,'guest stopped before server request') end
  if not evidence.firstLocalUnblocked and activeBody() and not F.blocked(animal) then evidence.firstLocalUnblocked=getTimestampMs() end
 end
end
preflight.onTick(Events,function()
 if not phase or phase=='failed' or phase=='done' or phase=='leaving' then return end
 local ok,reason=pcall(tick)
 if not ok then fail(reason) end
end)
