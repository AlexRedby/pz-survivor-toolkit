require 'PZSurvivorToolkit/ActionQueuePanel'
require 'Vehicles/ISUI/ISVehicleMenu'
require 'Vehicles/TimedActions/ISRemoveBurntVehicle'
local F=require 'QueueWreckRestoration';local P=require 'QueueEnergyPlacement';local J=require 'QueueHealthEvents';local config=require 'QueueTestSelection'
local Proof=require 'PZSurvivorToolkit/SourceProof';local Preflight=require 'QueuePreflight';local T=PZSurvivorToolkit
local phase,index,since,started,done='layout',1,getTimestampMs(),false,false
local ids,state,authority,previous,receipt,layout,placing,proof,evidence,body,tail,quiet,ack
local methods={};for _,name in ipairs({'new','getDuration','isValid','start','serverStart','stop','update','perform','complete','checkAddItem','forceStop'})do methods[name]=ISRemoveBurntVehicle[name]end
local function raw(name,value)print('[WRECK_RESTORATION] '..name..' '..J.encode(value))end
local function q()return ISTimedActionQueue.getTimedActionQueue(getPlayer())end
local function empty()return #q().queue==0 and not getPlayer():hasTimedActions()and getPlayer():getCharacterActions():isEmpty()end
local function request(command)
 local args={case=config.cases[index],layout=layout,proof=proof}
 if isClient()then sendClientCommand('WreckRestorationTest',command,args)
 elseif command=='Layout'then layout=F.layout(getPlayer(),args.case);if layout then raw('LAYOUT',layout)end
 elseif command=='Prepare'then authority=F.prepare(getPlayer(),args.case,layout,proof,previous);previous=nil;ids=authority.ids;raw('PREPARED',ids)
 else receipt=F.verify(authority);if receipt then raw('AUTHORITY',receipt)end end
end
Events.OnServerCommand.Add(function(module,command,args)
 if module=='PZSurvivorToolkitActions' and command=='State' and evidence and evidence.ack then
  local record=evidence.ack;local p=getPlayer()
  if p and args.player==p:getOnlineID() and args.kind==record.kind and args.transaction==record.transaction
   and args.token==record.token and (args.state=='canceled' or args.state=='completed' or args.state=='rejected') then
   -- A native queue clear can retire the local receipt lease before the
   -- server's matching terminal arrives. The fixture still seals that packet.
   assert(record.state=='started' or record.state==args.state,'conflicting native terminal')
   record.state=args.state
  end
  return
 end
 if module~='WreckRestorationTest'or done then return end
 if command=='Failed'then print('[QUEUE_TEST] FAIL wreck-restoration '..tostring(args.error));done=true
 elseif command=='Layout'then layout=args elseif command=='Prepared'then ids=args elseif command=='Verified'then receipt=args end
end)
local function intact()
 assert(getmetatable(body)==ISRemoveBurntVehicle and body.character==getPlayer()and body.vehicle==state.vehicle,'native wreck body/target reference replaced')
 for name,callback in pairs(methods)do
  assert(body[name]==callback and ISRemoveBurntVehicle[name]==callback,'native wreck method replaced '..name)
  assert(Proof.closure(callback,name=='forceStop'and'ISBaseTimedAction.lua'or'ISRemoveBurntVehicle.lua'),'native wreck source differs '..name)
 end
 for _,name in ipairs({'onStartFunc','onCancelFunc','onCompleteFunc','onFailFunc','additionalTest','additionalContext'})do assert(not body[name],'injected native wreck callback '..name)end
end
local seen={}
local function scan()
 local p=getPlayer();local root=p:getInventory();local bag=F.find(p,ids.items.bag.id)
 for _,action in ipairs(q().queue)do
  if not seen[action]then seen[action]=true;evidence.actions[#evidence.actions+1]={type=action.Type,itemId=action.item and action.item:getID()or false,
   source=action.srcContainer==root and'root'or action.srcContainer==bag:getItemContainer()and'bag'or false,
   destination=action.destContainer==root and'root'or action.destContainer==bag:getItemContainer()and'bag'or false}
  end
  if action.Type=='ISRemoveBurntVehicle'then
   assert(not body or body==action,'duplicate native wreck body')
   if not body then
    body=action;assert(not body.action and body.maxTime==800,'native wreck body was not observed pending with stock duration');intact()
    evidence.body={type=body.Type,admittedDuration=body.maxTime,sourceBound=true,boundaries={},progress=false,targetReference=body.vehicle==state.vehicle}
   end
  end
 end
end
local function reader()
 local p=getPlayer();local book=assert(F.find(p,ids.items.book.id))
 ISInventoryPaneContextMenu.readItem(book,p:getPlayerNum())
 for _,action in ipairs(q().queue)do if action.Type=='ISReadABook'and action.item==book then assert(not tail,'duplicate independent reader');tail=action end end
 assert(tail and not(body.toolkitQueueOperation and body.toolkitQueueOperation==tail.toolkitQueueOperation),'reader missing or joined wreck operation');evidence.independentTail=true
end
assert(T.ActionQueueLifecycle.registerObserver('wreck-restoration-test',{
 begin=function()return true end,
 finish=function(action,boundary,ok)
  if evidence and body and action==body then evidence.body.boundaries[#evidence.body.boundaries+1]={phase=boundary,succeeded=ok==true}end
 end,
}))
Preflight.onGameStart(Events,function()started=true;since=getTimestampMs()end)
Preflight.onTick(Events,function()
 if not started or done then return end
 local ok,error=pcall(function()
  local p=getPlayer();if not p then return end
  assert(getTimestampMs()-since<180000,'phase timeout '..phase)
  if phase=='layout'then
   if isClient()~=(config.kind=='mp')or isClient()and(p:getOnlineID()<0 or p:getUsername()~='client1')then return end
   assert(not P4TidyUpMeister and not getActivatedMods():contains('P4TidyUpMeister'),'P4 must be absent')
   assert(not p:isTimedActionInstant()and not p:isMechanicsCheat()and not getDebug(),'ordinary native wreck duration required')
   assert(Proof.matches('media/lua/shared/Vehicles/TimedActions/ISRemoveBurntVehicle.lua',1374894181,nil,true),'native wreck source pin differs')
   assert(Proof.matches('media/scripts/generated/vehicles/burntAndSmashedVehicles/burntvehicles.txt',387771762,nil,true),'stock burnt-vehicle scripts differ')
   PZAPI.ModOptions:getOptions('PZSurvivorToolkit'):getOption('ActionQueue'):setValue(config.cases[index]~='complete-editor-off')
   p:setGodMod(true);p:setGhostMode(true);p:setAutoDrink(false);getCore():setOptionAutoDrink(false);getCore():setOptionPauseOnFocusloss(false)
   if SurvivalGuide and SurvivalGuide.instance then SurvivalGuide.instance:setVisible(false)end;assert(empty())
   if isClient()then phase='layout-wait';request('Layout')else request('Layout');if layout then phase='placement'end end
  elseif phase=='layout-wait'and layout then phase='placement'
  elseif phase=='placement'then
   if isClient()and not getVehicleById(layout.vehicleId)then return end
   placing=placing or P.beginFromCenter(p,layout.placement);proof=P.poll(placing);if not proof then return end
   phase='prepared';since=getTimestampMs();request('Prepare')
  elseif phase=='prepared'and ids then
   if not state then
    local actual
    state,actual=F.resolve(p,ids)
    if not state then
     if actual and not quiet and getTimestampMs()-since>3000 then
      raw('SETUP_ACTUAL',{case=ids.case,actual=actual});quiet=getTimestampMs()
     end
     return
    end
    quiet=nil
   end
   local book=assert(F.find(p,ids.items.book.id));p:setAlreadyReadPages(book:getFullType(),book:getAlreadyReadPages());p:setPerkLevelDebug(Perks.Mechanics,0)
   evidence={case=ids.case,noP4=true,editor=T.Settings.actionQueue()==true,clientPlacement=proof,nativeSource=true,
    producer='ISVehicleMenu.onRemoveBurntVehicle',before=F.snapshot(state),actions={},tailProgress=false,independentTail=false}
   phase='running';since=getTimestampMs()
   ISVehicleMenu.onRemoveBurntVehicle(p,state.vehicle);scan();raw('PRODUCER',{case=ids.case,producer=evidence.producer,snapshot=evidence.before})
  elseif phase=='running'then
   scan();if body then intact()end
   if isClient()and body and not ack and q().current==body then ack=T.ActionQueueAcknowledgements.capture(body)
    if ack then assert(ack.state=='started','native Host capture was not started');evidence.ack={kind=ack.kind,transaction=ack.transaction,token=ack.token,state='started'}end
   end
   if ack then
    local outcome=T.ActionQueueAcknowledgements.observe(body,ack)
    if outcome and outcome~='started' then evidence.ack.state=outcome end
   end
   if body and q().current==body and body.action and body:isStarted()and body:getJobDelta()>0 then
    local row=evidence.body;local actual=assert(F.snapshot(state))
    assert(p:getCharacterActions():contains(body.action),'progressed wreck body lacks its real Java action')
    if not row.progress then
     assert(actual.primary==ids.items.torch.id and actual.maskWorn and not actual.hatWorn,'native producer did not prepare exact torch/mask')
     assert(body.item==F.find(p,ids.items.torch.id)and actual.items.torch.uses==10 and actual.items.torch.container=='root'and actual.items.mask.container=='root','native body selected foreign or unpaid gear')
     row.progress=true;row.delta=body:getJobDelta();row.snapshot=actual;row.nativePresent=true;row.nativeRef=tostring(body.action)
     row.effectiveDuration=body.maxTime;row.nativeDuration=body:adjustMaxTime(row.admittedDuration)
    end
    if not evidence.control and(not isClient()or ack)then
     evidence.control=true
     if ids.stop then
      evidence.stop={source='ISRemoveBurntVehicle.forceStop',delta=body:getJobDelta(),nativeRef=tostring(body.action),snapshot=actual,current=q().current==body,nativePresent=true}
      assert(evidence.stop.delta<1);body:forceStop();raw('STOP',{case=ids.case,control=evidence.stop})
     else reader()end
    end
   end
   if tail and q().current==tail and tail.action and tail:isStarted()and tail:getJobDelta()>0 then evidence.tailProgress=true end
   if not empty()then quiet=nil;return end;quiet=quiet or getTimestampMs();if getTimestampMs()-quiet<1200 then return end
   assert(body and evidence.body.progress and evidence.control,'native wreck body never progressed')
   if ids.stop and not tail then evidence.stoppedIdle=F.snapshot(state);evidence.stopDequeued=true;reader();quiet=nil;return end
   assert(evidence.tailProgress,'independent reader did not progress')
   if ack then assert(evidence.ack.state==(ids.stop and'canceled'or'completed'),'native Host terminal outcome differs')end
   raw('IDLE',{case=ids.case,snapshot=F.snapshot(state),actions=evidence.actions})
   phase='receipt';since=getTimestampMs();request('Verify')
   assert(isClient() or receipt,'SP wreck queue drained without the expected authoritative outcome')
  elseif phase=='receipt'then
   if not isClient()and not receipt then request('Verify')end;if not receipt then return end
   local final=F.verify(state);if not final then return end;local copy={};for k,v in pairs(receipt)do if k~='authority'then copy[k]=v end end;final.authority=nil
   if not F.same(final,copy)then assert(getTimestampMs()-since<5000,'final wreck authority/client snapshot differs');return end
   evidence.after=final;evidence.authority=receipt;raw('EVIDENCE',evidence);if not isClient()then previous=authority end
   index=index+1;if not config.cases[index]then raw('COMPLETE',{cases=config.cases});done=true;return end
   ids,state,authority,receipt,layout,placing,proof,evidence,body,tail,quiet,ack=nil,nil,nil,nil,nil,nil,nil,nil,nil,nil,nil,nil
   seen={};phase='layout';since=getTimestampMs()
  end
 end)
 if not ok then done=true;print('[QUEUE_TEST] FAIL wreck-restoration '..tostring(error));raw('FAILED',{phase=phase,error=tostring(error),evidence=evidence or false,snapshot=state and F.snapshot(state)or false})end
end)
