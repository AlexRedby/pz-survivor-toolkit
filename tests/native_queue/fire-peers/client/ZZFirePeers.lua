local config=require 'QueueTestSelection';if config.suite~='fire-peers'then return end
require 'PZSurvivorToolkit/ActionQueuePanel'
require 'TimedActions/ISPutOutFire';require 'TimedActions/ISReadABook'
local F=require 'QueueFirePeers';local P=require 'QueueEnergyPlacement';local N=require 'QueueFireNativeSequence'
local T=PZSurvivorToolkit;local R={index=1,phase='hello',since=0,restores={},boundaries={}}
local started,done=false,false
local function queue()return ISTimedActionQueue.getTimedActionQueue(R.player)end
local function empty()return #queue().queue==0 and not R.player:hasTimedActions()end
local function phase(value)R.phase=value;R.since=getTimestampMs()end
local function send(command,row)
 row=row or{};row.role=R.role;row.index=R.index;row.case=config.cases[R.index];row.token=R.layout and R.layout.token
 sendClientCommand(F.module,command,row)
end
local function fail(problem)
 if done then return end;done=true
 F.emit('FAIL',{case=config.cases[R.index],index=R.index,role=R.role,phase=R.phase,error=tostring(problem)})
 print('[QUEUE_TEST] FAIL fire-peers '..tostring(problem))
end
local function outcome()
 if not R.body then return false,false end
 local A=T.ActionQueueAcknowledgements
 R.ack=R.ack or A.capture(R.body)
 return R.ack and A.extinguishOutcome(R.body,R.ack)or'unknown',R.ack and A.extinguishPayment(R.body,R.ack)or false
end
local function terminal()
 local value,payment=outcome();local count=0;for _ in pairs(R.restores)do count=count+1 end
 local nativeRemoved=not R.body or R.ack and not R.player:getCharacterActions():contains(R.ack.native)or not R.ack and not R.body.action
 local receipt=false
 if R.ack then receipt={transaction=R.ack.transaction,kind=R.ack.kind,token=R.ack.token,outcome=value,payment=payment,nativeRemoved=nativeRemoved}end
 return F.identity(R.seed,{role=R.role,onlineId=R.player:getOnlineID(),before=R.before,
  after=F.snapshot(R.player,R.ids,R.seed),bodyStarted=R.bodyStarted or false,
  menu=R.body~=nil,cursor=R.body~=nil,noWalk=true,noP4=true,nativeDuration=R.body and R.body:getDuration()or false,
  bodyProgress=R.bodyProgress==true,tailProgress=R.tailProgress==true,tailSnapshot=R.tailSnapshot or false,
  receipt=receipt,restoreCount=count,restoreBeforeTail=R.restoreBeforeTail==true,boundaries=R.boundaries,
  queueEmpty=empty(),timed=R.player:hasTimedActions(),elapsed=getTimestampMs()-R.goTime})
end
T.ActionQueueLifecycle.registerObserver('fire-peers-fixture',{
 begin=function(a,point)
  if not R.seed or not R.ids or a.character~=R.player then return false end
  return a==R.body or a.Type=='ISEquipWeaponAction'and a.item and a.item:getID()==R.ids.oldPrimary
 end,
 finish=function(a,point,ok)
  if not R.seed or a.character~=R.player then return end
  if a==R.body then R.boundaries[#R.boundaries+1]={phase=point,succeeded=ok==true}end
  if a.Type=='ISEquipWeaponAction'and a.item and a.item:getID()==R.ids.oldPrimary and point=='perform'and ok then
   R.restorePerformed=true
  end
 end
})
Events.OnServerCommand.Add(function(module,command,args)
 if module~=F.module or done then return end
 local ok,problem=pcall(function()
  if command=='Failed'then error(args.error)end
  if command=='Complete'then F.emit('COMPLETE',args);done=true;return end
  if command=='Next'then
   assert(args.index==R.index+1 and R.phase=='result','out-of-order next fire case')
   R={player=R.player,role=R.role,index=args.index,restores={},boundaries={}};phase('hello');return
  end
  if command=='Layout'then
   assert(R.phase=='layout'and args.case==config.cases[R.index]and args.index==R.index,'foreign fire layout')
   R.layout=args;R.placing=P.beginCentered(R.player,args.targets[R.role]);phase('placing');return
  end
  assert(R.layout and args.token==R.layout.token and args.case==config.cases[R.index]and args.index==R.index,'fire peer response epoch differs')
  if command=='Prepared'then
   assert(R.phase=='prepared');R.seed=args;R.ids=F.actor(args,R.role)
   assert(R.ids.onlineId==R.player:getOnlineID(),'fixture assigned foreign actor')
   if args.case=='player-only-burning-victim'and R.role=='client2'then
    R.player:setGodMod(false);R.player:setFireKillRate(0);R.player:SetOnFire()
    assert(R.player:isOnFire(),'owning victim ignition failed')
    F.emit('IGNITED',F.identity(args,{role=R.role,victim=R.player:getOnlineID(),onFire=true,god=false,source='IsoGameCharacter.SetOnFire'}))
   end
   phase('ready');return
  end
  if command=='Go'then
   assert(R.phase=='go'and empty(),'native fire queue must be initially idle')
   R.before=F.snapshot(R.player,R.ids,R.seed);R.goTime=getTimestampMs()
   if R.seed.case=='shared-fire-contention'or R.role=='client1'then
    R.body,R.tail=N.admit(R.player,R.ids,R.seed.origin,F)
    R.receiptBoundAtAdmission=T.ActionQueueAcknowledgements.capture(R.body)~=nil
   end
   F.emit('ADMITTED',F.identity(R.seed,{role=R.role,snapshot=R.before,body=R.body~=nil}));phase('running');return
  end
  if command=='RequestFinal'then
   if R.seed.case=='player-only-burning-victim'and R.role=='client2'and R.phase=='running'then R.requestFinal=true end
   return
  end
  assert(command=='Result'and R.phase=='result','unexpected fire peer result')
  F.emit('CASE',R.result)
 end)
 if not ok then fail(problem)end
end)
require('QueuePreflight').onGameStart(Events,function()
 started=true;R.player=getPlayer();R.role=R.player:getUsername();assert(R.role=='client1'or R.role=='client2')
 R.player:setGodMod(true);R.player:setGhostMode(true);R.player:setAutoDrink(false)
 getCore():setOptionAutoDrink(false);getCore():setOptionPauseOnFocusloss(false)
 if SurvivalGuide and SurvivalGuide.instance then SurvivalGuide.instance:setVisible(false)end
 local options=PZAPI.ModOptions:getOptions('PZSurvivorToolkit');options:getOption('ActionQueue'):setValue(true)
 local old=options:getOption('ForceReequip');if old then old:setValue(false)end
 R.player:getModData().P4TidyUpMeister={doNotReequip=false};phase('hello')
end)
require('QueuePreflight').onTick(Events,function()
 if not started or done or not isIngameState()then return end
 local ok,problem=pcall(function()
  assert(isClient()and not isServer()and R.player:getOnlineID()>=0,'real menu Host owner required')
  assert(getTimestampMs()-R.since<90000,'fire peer phase deadline '..R.phase)
  if R.phase=='hello'then
   assert(not P4TidyUpMeister and not getActivatedMods():contains('P4TidyUpMeister'),'fire peers require no P4')
   assert(not R.player:isTimedActionInstant()and T.Settings.actionQueue()and T.Settings.automaticRestoration(R.player),'native duration/restoration settings differ')
   send('Hello',{origin=R.role=='client1'and P.choose(R.player)or false});phase('layout')
  elseif R.phase=='placing'then
   local proof=P.poll(R.placing);if not proof then return end
   F.emit('CLIENT_PLACEMENT',F.identity(R.layout,{role=R.role,target=R.layout.targets[R.role],proof=proof}))
   send('Placed',{proof=proof});phase('prepared')
  elseif R.phase=='ready'then
   if not R.initialized then R.initialized=F.initialize(R.player,R.ids);if not R.initialized then return end end
   local snapshot=F.snapshot(R.player,R.ids,R.seed)
   if not F.same(snapshot,R.ids.baseline)then return end
   if R.seed.case=='player-only-burning-victim'and not(snapshot.victim.present and snapshot.victim.onFire)then return end
   F.emit('READY',F.identity(R.seed,{role=R.role,snapshot=snapshot}));send('Ready',{snapshot=snapshot});phase('go')
  elseif R.phase=='running'then
   local current=queue().current
   if R.body then
    outcome()
    if current==R.body and R.body.action and R.body:isStarted()and R.body:getJobDelta()>0 then
     R.bodyProgress=true
     if not R.bodyStarted then
      R.bodyStarted=F.snapshot(R.player,R.ids,R.seed);R.bodyStarted.delta=R.body:getJobDelta()
      F.emit('BODY_STARTED',F.identity(R.seed,{role=R.role,snapshot=R.bodyStarted}))
      send('Started',{snapshot=R.bodyStarted})
     end
    end
    if current and current.Type=='ISEquipWeaponAction'and current.item and current.item:getID()==R.ids.oldPrimary
     and current.action and current:isStarted()and current:getJobDelta()>0 then
     R.restores[current]=true;R.restoreBeforeTail=not R.tail:isStarted()
    end
    if current==R.tail and R.tail.action and R.tail:isStarted()and R.tail:getJobDelta()>0 then
     R.tailProgress=true;R.tailSnapshot=R.tailSnapshot or F.snapshot(R.player,R.ids,R.seed)
    end
   end
   local finished=R.body and empty()and R.bodyProgress or not R.body and R.requestFinal
   if not finished and getTimestampMs()-R.goTime<40000 then return end
   -- This is observation only. A timeout records exact stuck work and never
   -- clears, retries or completes the body to obtain a passing receipt.
   R.result=terminal();send('Finished',{result=R.result});phase('result')
  end
 end)
 if not ok then fail(problem)end
end)
