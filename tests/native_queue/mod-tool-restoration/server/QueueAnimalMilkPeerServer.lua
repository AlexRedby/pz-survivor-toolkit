if not isServer() or require('QueueTestSelection').cases[1]~='animal-milk-peers' then return end
local F=require 'QueueAnimalMilkPeers'
local P=require 'QueueEnergyPlacement'
local players,targets,localProof,arrival,replicaProof={},{},{},{},{}
local state,ids,since,lastSnapshot
local phase='join'
local ready,started,ended,canceled,heard={},{},{},{},{}
local initial,guestFirst,afterHost,overlap,beforeStop,stopSent,guestEnded,final
local firstAuthorityUnblocked
local oldGuest,connection
local function plan(nextPhase)
 phase,since=nextPhase,getTimestampMs()
end
local function send(role,command,args)
 sendServerCommand(players[role],F.module,command,args or {targetId=ids.targetId})
end
local function snapshot()
 lastSnapshot=F.snapshot(state)
 return lastSnapshot
end
local function recordOverlap(value)
 if not value.pose.blocked and not firstAuthorityUnblocked then firstAuthorityUnblocked=value.at end
end
local function actorPresent(wanted)
 local online=getOnlinePlayers()
 for i=0,online:size()-1 do if online:get(i)==wanted then return true end end
 return false
end
local function fail(reason)
 print('[QUEUE_TEST] FAIL mod-tool-restoration milk peers '..phase..' '..tostring(reason))
 F.raw('MILK_PEER_DIAGNOSTIC',{phase=phase,started=started,ended=ended,heard=heard,snapshot=lastSnapshot or false,
   canceled=canceled,connection=connection or false,joined={client1=players.client1~=nil,client2=players.client2~=nil}})
 phase='failed'
end
local function receive(role,player,command,args)
 if command=='Join' then
  assert(phase=='join' and not players[role])
  players[role]=player
  if role=='client1' then
   local p=P.target(args.origin)
   targets={client1=p,client2={x=p.x+2,y=p.y,z=p.z}}
  end
  if players.client1 and players.client2 then
   plan('placing')
   for name in pairs(players) do send(name,'Place',targets[name]) end
  end
 elseif command=='Rejoin' then
  assert(F.variant=='late' and phase=='late-joining' and connection.disconnectedAt
      and role=='client2' and player~=oldGuest and not actorPresent(oldGuest) and actorPresent(player)
      and args.actor==player:getOnlineID(),'late player did not acquire a new actor')
  players.client2=player
  ids.actors.client2=player:getOnlineID()
  connection.newActor=ids.actors.client2
  connection.actorReplaced=true
  connection.hostAtJoin=snapshot()
  assert(connection.hostAtJoin.client1.amount>connection.hostAtExit.client1.amount
      and not connection.hostAtJoin.client1.full and connection.hostAtJoin.milk>1,
    'host did not draw milk across native disconnect and rejoin')
  localProof.client2,arrival.client2,replicaProof.client2,ready.client2=nil,nil,nil,nil
  plan('late-placing')
  send('client1','ObserveHostAtJoin',{targetId=ids.targetId,guestActor=ids.actors.client2})
  send(role,'Place',targets[role])
 elseif command=='Placed' then
  assert((phase=='placing' or phase=='late-placing' and role=='client2')
      and players[role]==player and not arrival[role] and args.centered and args.mode=='local')
  localProof[role]=args;arrival[role]=P.observeCentered(player,targets[role])
 else
  assert(players[role]==player and ids and args.targetId==ids.targetId)
  if command=='Ready' then
   assert((phase=='ready' or phase=='late-ready' and role=='client2') and not ready[role])
   ready[role]=true
   if phase=='ready' and ready.client1 and ready.client2 then
    -- Calibration finishes before either player requests a care action.
    state.animal:getBehavior():setBlockMovement(false)
    initial=snapshot()
    assert(not initial.pose.blocked and initial.client2.amount==0)
    assert(queueWatchMilkPeers(state.animal),'could not bind native server observation to this cow')
    if F.variant=='late' then plan('late-host');send('client1','Start')
    else plan('guest-first');send('client2','Start') end
   end
  elseif command=='Started' then
   assert(not started[role] and (role=='client2' and (phase=='guest-first' or phase=='late-guest')
       or role=='client1' and (phase=='host-active' or phase=='late-host')))
   started[role]=args
  elseif command=='HostAtJoin' then
   assert(F.variant=='late' and role=='client1' and (phase=='late-placing' or phase=='late-ready')
     and not connection.hostClientAtJoin and args.active)
   connection.hostClientAtJoin=args
  elseif command=='Canceled' then
   assert(args.active and started[role] and not canceled[role] and not ended[role]
     and ((role=='client1' and phase=='host-active' and stopSent) or (role=='client2' and phase=='guest-stop')))
   canceled[role]=args
  elseif command=='Ended' then
   assert(not ended[role] and started[role])
   if role=='client1' then
    assert(phase=='host-active' and ((F.variant~='stop' and F.variant~='late') or canceled[role]))
    plan('host-terminal')
   else
    assert(phase=='guest-stop' and canceled[role]);plan('guest-terminal')
   end
   ended[role]=args
  elseif command=='Overlap' then
   assert(phase=='overlap' and not heard[role])
   heard[role]=args
   if heard.client1 and heard.client2 then
    beforeStop=snapshot();recordOverlap(beforeStop)
    plan('guest-stop');send('client2','Stop')
   end
  else error('unknown milk peer command') end
 end
end
Events.OnClientCommand.Add(function(module,command,player,args)
 if module~=F.module or phase=='failed' then return end
 local role=player:getUsername()
 if role~='client1' and role~='client2' then fail('unexpected actor');return end
 local ok,reason=pcall(receive,role,player,command,args)
 if not ok then fail(reason) end
end)
local function tick()
 if initial then queueSampleMilkPeerHold() end
 if phase=='placing' or phase=='late-placing' then
  for role,planned in pairs(arrival) do
   if not replicaProof[role] then replicaProof[role]=P.poll(planned) end
  end
  if phase=='late-placing' and replicaProof.client2 then
   plan('late-ready');send('client2','Prepared',ids)
  elseif phase=='placing' and replicaProof.client1 and replicaProof.client2 then
   state=F.seed(players,targets,localProof,replicaProof);ids=state.ids
   assert(F.blocked(state.animal),'native behavior flag did not observe fixture setup')
   plan('ready')
   for role in pairs(players) do send(role,'Prepared',ids) end
  end
 elseif phase=='late-host' and started.client1 then
  local value=snapshot()
  if value.client1.amount>initial.client1.amount then
   assert(value.client2.amount==0,'guest drew milk before late join')
   oldGuest=players.client2
   connection={oldActor=ids.actors.client2,hostAtExit=value,
     oldLocalProof=localProof.client2,oldReplicaProof=replicaProof.client2}
   plan('late-joining');send('client2','Leave')
  end
 elseif phase=='late-joining' and not connection.disconnectedAt then
  if not actorPresent(oldGuest) then connection.disconnectedAt=getTimestampMs() end
 elseif phase=='late-ready' and ready.client2 and connection.hostClientAtJoin then
  plan('late-guest');send('client2','Start',{targetId=ids.targetId,pose=connection.hostAtJoin.pose})
 elseif phase=='late-guest' and started.client2 then
  local value=snapshot()
  if value.client2.amount>0 then
   guestFirst=value
   stopSent=value
   plan('host-active');send('client1','Stop')
  end
 elseif phase=='guest-first' and started.client2 then
  local value=snapshot()
  if value.client2.amount>0 then
   assert(value.milk>1,'first guest dose left no milk for the overlapping actions')
   guestFirst=value
   plan('host-active');send('client1','Start')
  end
 elseif phase=='host-active' and F.variant=='stop' and started.client1 and not stopSent then
  local value=snapshot()
  if value.client1.amount>initial.client1.amount then
   stopSent=value;send('client1','Stop')
  end
 elseif phase=='host-terminal' and queueMilkPeerEnded('client1') then
  afterHost=snapshot();recordOverlap(afterHost);plan('host-ended')
 elseif phase=='host-ended' then
  local value=snapshot();recordOverlap(value)
  if value.client2.amount>afterHost.client2.amount then
   assert(value.milk>.1 and not value.client2.full,'guest was no longer able to draw from the cow')
   overlap=value
   plan('overlap')
   for role in pairs(players) do send(role,'Observe') end
  end
 elseif phase=='overlap' then
  if not F.blocked(state.animal) and not firstAuthorityUnblocked then firstAuthorityUnblocked=getTimestampMs() end
 elseif phase=='guest-terminal' and queueMilkPeerEnded('client2') then
  guestEnded=snapshot();plan('quiet')
 elseif phase=='quiet' then
  local value=snapshot()
  assert(value.client2.amount==guestEnded.client2.amount and value.milk==guestEnded.milk,
    'milking effect continued after both native actions ended')
  if value.at-guestEnded.at<1250 then return end
  final=value
  local actions=assert(queueMilkPeerReceipt(),'missing original server action or terminal')
  F.raw('MILK_PEER_AUTHORITY',{ids=ids,actions=actions,initial=initial,guestFirst=guestFirst,afterHost=afterHost,overlap=overlap,
    beforeStop=beforeStop,stopSent=stopSent or false,guestEnded=guestEnded,final=final,started=started,ended=ended,
    canceled=canceled,observations=heard,connection=connection or false,firstAuthorityUnblocked=firstAuthorityUnblocked or false})
  plan('done')
  for role in pairs(players) do send(role,'Complete') end
 end
end
Events.OnTick.Add(function()
 -- Initial asynchronous loading is bounded by the runner. Start the
 -- fixture timer only once both clients have completed preflight and joined.
 if phase=='join' or phase=='failed' or phase=='done' then return end
 if getTimestampMs()-since>=90000 then fail('peer fixture timed out');return end
 local ok,reason=pcall(tick)
 if not ok then fail(reason) end
end)
