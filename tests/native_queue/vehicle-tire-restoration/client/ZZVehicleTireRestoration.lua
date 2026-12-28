require 'Vehicles/ISUI/ISVehiclePartMenu'
require 'Vehicles/ISUI/ISVehicleMechanics'
require 'Vehicles/TimedActions/ISInflateTire'
require 'Vehicles/TimedActions/ISDeflateTire'
require 'PZSurvivorToolkit/ActionQueuePanel'
local F=require 'QueueVehicleTireRestoration';local P=require 'QueueEnergyPlacement';local J=require 'QueueHealthEvents';local config=require 'QueueTestSelection';local T=PZSurvivorToolkit
local Checks=require 'QueueScenarioChecks'
local phase,index,since,started,done='layout',1,getTimestampMs(),false,false
local layout,ids,state,authority,previous,receipt,placing,proof,evidence,body,tail,quiet,lastDiagnostic
local native,stopReceipt,stoppedQuiet,followupApproach
local seen={}
local bodies,bodySlots={},{}
local function raw(name,value)print('[VEHICLE_TIRE_RESTORATION] '..name..' '..J.encode(value))end
local function q()return ISTimedActionQueue.getTimedActionQueue(getPlayer())end
local function empty()return #q().queue==0 and not getPlayer():hasTimedActions()end
local function request(command)
 local args={case=config.cases[index],layout=layout,proof=proof}
 if isClient()then sendClientCommand('VehicleTireRestorationTest',command,args)
 elseif command=='Layout'then layout=F.layout(getPlayer(),args.case);if layout then raw('LAYOUT',layout)end
 elseif command=='Prepare'then authority=F.prepare(getPlayer(),args.case,layout,proof,previous);previous=nil;ids=authority.ids;raw('PREPARED',ids)
 else receipt=F.verify(authority);if receipt then raw('AUTHORITY',receipt)end end
end
Events.OnServerCommand.Add(function(module,command,args)
 if module=='PZSurvivorToolkitActions'and command=='State'and stopReceipt then
  local r=stopReceipt
  if args.player==getPlayer():getOnlineID()and args.protocol==1 and args.transaction==r.transaction and args.kind==r.kind and args.token==r.token then evidence.cancelReceipts[#evidence.cancelReceipts+1]=args end
 end
 if module~='VehicleTireRestorationTest'or done then return end
 if command=='Failed'then print('[QUEUE_TEST] FAIL vehicle-tire-restoration '..tostring(args.error));done=true
 elseif command=='Stopped'then assert(not evidence.serverStop,'duplicate server stop observation');evidence.serverStop=args
 elseif command=='Layout'then layout=args elseif command=='Prepared'then ids=args elseif command=='Verified'then receipt=args end
end)
local owners={};local ownerCount=0
local function owner(action)
 local operation=action.toolkitQueueOperation;if not operation then return false end
 if not owners[operation]then ownerCount=ownerCount+1;owners[operation]=ownerCount end;return owners[operation]
end
local function scan()
 local p=getPlayer();local root=p:getInventory();local bag=F.find(p,ids.bagId)
 for _,action in ipairs(q().queue)do
  if not seen[action]then
   seen[action]=true;evidence.actions[#evidence.actions+1]={type=action.Type,itemId=action.item and action.item:getID()or false,duration=action.maxTime,primary=action.primary==true,owner=owner(action),source=action.srcContainer==root and'root'or bag and action.srcContainer==bag:getItemContainer()and'bag'or false,destination=action.destContainer==root and'root'or bag and action.destContainer==bag:getItemContainer()and'bag'or false}
  end
  if ids.adjacentPart and action.Type=='ISPathFindAction'and action.goal and action.goal[1]=='VehicleArea'
     and action.goal[3]==ids.adjacentPart then
   assert(action.character==p and action.goal[2]==F.vehicleFor(ids),'adjacent tire path selected another actor or vehicle')
   assert(not followupApproach or followupApproach==action,'duplicate approach to the adjacent tire')
   followupApproach=action
  end
  if action.Type==(ids.inflate and'ISInflateTire'or'ISDeflateTire')then
   local slot=ids.adjacentPart and action.part:getId()==ids.adjacentPart and 2 or 1
   local expected=slot==2 and ids.adjacentPart or ids.part
   assert(action.vehicle:getId()==ids.vehicleId and action.part==action.vehicle:getPartById(expected),'native tire body selected another target')
   assert(action.character==p,'native tire body selected another actor')
   assert(not ids.inflate or action.item:getID()==ids.pumpId,'native tire body selected another pump')
   if not bodySlots[action]then
    assert(#bodies+1==slot,'duplicate or out-of-order tire body')
    bodies[slot]=action;bodySlots[action]=slot
   end
   body=body or action
  end
 end
end
local function selectTireMenu(part)
 local p=getPlayer();local vehicle=assert(F.vehicleFor(ids))
 local existing=getPlayerMechanicsUI(p:getPlayerNum());assert(not existing or not existing:getIsVisible(),'unowned mechanics window visible')
 local context=getPlayerContextMenu(p:getPlayerNum());assert(not context or not context:getIsVisible(),'unowned context menu visible')
 local callback=ids.inflate and ISVehiclePartMenu.onInflateTire or ISVehiclePartMenu.onDeflateTire
 local window=ISVehicleMechanics:new(30,30,p,vehicle);window:initialise();window:addToUIManager();window:setVisible(true);window:doPartContextMenu(part,100,100)
 local option;for _,candidate in ipairs(assert(window.context).options)do if candidate.onSelect==callback and candidate.target==p and candidate.param1==part then assert(not option,'duplicate native tire menu option');option=candidate end end
 raw('MENU',{case=ids.case,part=part:getId(),callback=evidence.producer,found=option~=nil,enabled=option and not option.notAvailable or false,snapshot=F.snapshot(state)})
 assert(option and not option.notAvailable,'exact native tire menu option missing or disabled')
 local menu={callback=evidence.producer,enabled=not option.notAvailable,part=option.param1:getId(),playerNum=option.target:getPlayerNum()}
 option.onSelect(option.target,option.param1,option.param2,option.param3,option.param4,option.param5)
 window.context:hideAndChildren();window:close()
 scan()
 return menu
end
local function produce()
 local p=getPlayer()
 local editorEnabled=config.mode~='native'and(not ids.adjacentPart or not config.options or config.options.queue_editor_enabled~=false)
 PZAPI.ModOptions:getOptions('PZSurvivorToolkit'):getOption('ActionQueue'):setValue(editorEnabled)
 assert(T.Settings.actionQueue()==editorEnabled,'tire queue editor setting differs from selection')
 local retired=PZAPI.ModOptions:getOptions('PZSurvivorToolkit'):getOption('ForceReequip')
 if retired then retired:setValue(false) end
 assert(not T.Settings.forceReequip or not T.Settings.forceReequip(),'retired forced restoration is active')
 local book=assert(F.find(p,ids.bookId));book:setAlreadyReadPages(book:getNumberOfPages()-1);p:setAlreadyReadPages(book:getFullType(),book:getNumberOfPages()-1)
 evidence={case=ids.case,clientPlacement=proof,editor=T.Settings.actionQueue()==true,noP4=true,producer=ids.inflate and'onInflateTire'or'onDeflateTire',forceReequip=ids.forceReequip,cancelReceipts={},bodyCommitted=false,actions={},boundaries={},bodyProgress=false,tailProgress=false,independentTail=false}
 if ids.adjacentPart then evidence.followup={approaches={},returnStarts={},moveGuard=false} end
 phase='running';since=getTimestampMs()
 local vehicle=assert(F.vehicleFor(ids));evidence.menu=selectTireMenu(assert(vehicle:getPartById(ids.part)))
 raw('PRODUCER',{case=ids.case,producer=evidence.producer,actions=evidence.actions})
end
local function submitFollowup(active)
 local followup=evidence.followup
 local vehicle=assert(F.vehicleFor(ids));local part=assert(vehicle:getPartById(ids.adjacentPart))
 local p=getPlayer();local pump=assert(F.find(p,ids.pumpId))
 assert(q().current==active and active==body and active:getJobDelta()>0 and active:getJobDelta()<1,'second menu missed active first inflate')
 assert(p:getPrimaryHandItem()==pump and pump:getContainer()==p:getInventory(),'second tire menu opened without the held pump')
 followup.submitted=assert(F.snapshot(state));followup.firstDelta=active:getJobDelta()
 followup.editor=T.Settings.actionQueue()==true
 followup.menu=selectTireMenu(part)
 local queue=q()
 assert(followupApproach and bodies[2]and queue:indexOf(followupApproach)>queue:indexOf(body)
  and queue:indexOf(bodies[2])>queue:indexOf(followupApproach),'second menu did not enqueue its native approach and body')
 raw('FOLLOWUP_SUBMITTED',{case=ids.case,menu=followup.menu,snapshot=followup.submitted})
end
local function submitTail()
 local p=getPlayer();ISInventoryPaneContextMenu.readItem(assert(F.find(p,ids.bookId)),p:getPlayerNum())
 for _,action in ipairs(q().queue)do if action.Type=='ISReadABook'and action.item:getID()==ids.bookId then tail=action end end
 assert(tail,'independent native reader absent');evidence.independentTail=true
 evidence.tailOwner=owner(tail);evidence.bodyOwner=owner(body)
 raw('TAIL_SUBMITTED',{case=ids.case,bodyOwner=evidence.bodyOwner,tailOwner=evidence.tailOwner})
end
local function checkFollowupMove(active)
 local queue=q()
 local pending=assert(bodies[2])
 local approach=assert(followupApproach)
 local currentIndex,approachIndex,pendingIndex,tailIndex=queue:indexOf(active),queue:indexOf(approach),queue:indexOf(pending),queue:indexOf(tail)
 local firstNative=assert(active.action)
 local delta=active:getJobDelta()
 assert(queue.current==active and currentIndex==1 and active:isStarted()and delta>0 and delta<1,
  'tire move guard missed the live first inflate')
 assert(currentIndex<approachIndex and approachIndex<pendingIndex and pendingIndex<tailIndex and not approach.action and not pending.action and not tail.action,
  'tire move guard lacks the pending second operation and independent reader')
 assert(owner(active)~=owner(pending)and owner(pending)==owner(approach)and owner(pending)~=owner(tail),
  'tire move guard did not select separate native operations')
 local snapshot=assert(F.snapshot(state))
 local reason='edit_unknown'
 Checks.deniedMove(queue,T.ActionQueue,T.ActionQueuePolicy,pending,active,false,reason)
 assert(queue.current==active and active.action==firstNative and active:isStarted()and not approach.action and not pending.action and not tail.action,
  'denied tire move changed native execution state')
 assert(F.same(snapshot,F.snapshot(state)),'denied tire move changed exact tire or inventory state')
 local result={case=ids.case,reason=reason,vehicleId=active.vehicle:getId(),firstPart=active.part:getId(),
  firstTireId=assert(active.part:getInventoryItem()):getID(),secondPart=pending.part:getId(),
  secondTireId=assert(pending.part:getInventoryItem()):getID(),pumpId=pending.item:getID(),bookId=tail.item:getID(),
  firstOwner=owner(active),secondOwner=owner(pending),tailOwner=owner(tail),firstDelta=delta,currentIndex=currentIndex,
  approachIndex=approachIndex,pendingIndex=pendingIndex,tailIndex=tailIndex,queueSize=#queue.queue,
  queueAndStateUnchanged=true,snapshot=snapshot}
 evidence.followup.moveGuard=result
 raw('FOLLOWUP_MOVE_GUARD',result)
end
assert(T.ActionQueueLifecycle.registerObserver('vehicle-tire-restoration-test',{
 started=function(action)
  local followup=evidence and evidence.followup
  if phase~='running'or not followup or action.character~=getPlayer()then return end
  if action==followupApproach then
   followup.approaches[#followup.approaches+1]={vehicleId=action.goal[2]:getId(),area=action.goal[3],
    firstDrained=q():indexOf(body)==-1,snapshot=F.snapshot(state)or false}
  elseif action.Type=='ISInventoryTransferAction'and action.item and action.item:getID()==ids.pumpId then
   local bag=F.find(getPlayer(),ids.bagId)
   if bag and action.srcContainer==getPlayer():getInventory()and action.destContainer==bag:getItemContainer()then
    followup.returnStarts[#followup.returnStarts+1]={
     afterBody=bodies[2]~=nil and followup.body~=nil and q():indexOf(bodies[2])==-1,
     snapshot=F.snapshot(state)or false}
   end
  end
 end,
 begin=function(action,boundary)
  if evidence and bodySlots[action]and(boundary=='perform'or boundary=='complete')then evidence.bodyCommitted=true end
  return true
 end,
 finish=function(action,boundary,ok)
  if phase=='running'and bodySlots[action]then
   evidence.boundaries[#evidence.boundaries+1]={phase=boundary,succeeded=ok==true,itemId=action.item and action.item:getID()or false,slot=bodySlots[action]}
   if boundary=='complete'and ok then evidence.complete=true end
  end
 end,
}))
require('QueuePreflight').onGameStart(Events,function()started=true;since=getTimestampMs()end)
require('QueuePreflight').onTick(Events,function()
 if not started or done then return end
 local ok,error=pcall(function()
  local p=getPlayer();if not p then return end;assert(getTimestampMs()-since<180000,'phase timeout '..phase)
  if phase=='layout'then
   if isClient()~=(config.kind=='mp')or isClient()and(p:getOnlineID()<0 or p:getUsername()~='client1')then return end
   assert(not P4TidyUpMeister and not getActivatedMods():contains('P4TidyUpMeister'),'P4 must be absent');assert(not p:isTimedActionInstant(),'native durations required')
   p:setGodMod(true);p:setGhostMode(true);p:setAutoDrink(false);getCore():setOptionAutoDrink(false);getCore():setOptionPauseOnFocusloss(false)
   if SurvivalGuide and SurvivalGuide.instance then SurvivalGuide.instance:setVisible(false)end;assert(empty())
   if isClient()then phase='layout-wait';request('Layout')else request('Layout');if layout then phase='placement'end end
  elseif phase=='layout-wait'and layout then phase='placement'
  elseif phase=='placement'then
   if isClient()and not getVehicleById(layout.vehicleId)then return end
   placing=placing or P.beginCentered(p,layout.placement);proof=P.poll(placing);if not proof then return end
   phase='prepared';since=getTimestampMs();request('Prepare')
  elseif phase=='prepared'and ids then
   state=state or F.resolve(p,ids);if not state then
    if not lastDiagnostic or getTimestampMs()-lastDiagnostic>5000 then raw('BASELINE_WAIT',{case=ids.case,snapshot=F.snapshot({player=p,ids=ids})or false,expected=ids.baseline});lastDiagnostic=getTimestampMs()end
    return
   end;produce()
  elseif phase=='running'then
   scan()
   local followup=evidence.followup
   assert(not followup or T.Settings.actionQueue()==evidence.editor,'adjacent tire queue editor setting changed')
   if followup and followup.returnStarts[1]then
    assert(followup.returnStarts[1].afterBody,'pump returned before the second inflate drained')
   end
   for slot,active in ipairs(bodies)do
    if not evidence.canceled and q().current==active and active.action and active:isStarted()and active:getJobDelta()>0 then
     local pump=assert(F.find(p,ids.pumpId));local bag=assert(F.find(p,ids.bagId))
     local observation={type=active.Type,duration=active.maxTime,owner=owner(active),itemId=active.item and active.item:getID()or false,vehicleId=active.vehicle:getId(),part=active.part:getId(),psiStart=active.psiStart,psiTarget=active.psiTarget,pressure=active.part:getContainerContentAmount(),pumpSource=pump:getContainer()==p:getInventory()and'root'or pump:getContainer()==bag:getItemContainer()and'bag'or'other',primary=p:getPrimaryHandItem()and p:getPrimaryHandItem():getID()or false,secondary=p:getSecondaryHandItem()and p:getSecondaryHandItem():getID()or false}
     if slot==2 then
      assert(observation.pumpSource=='root'and p:getPrimaryHandItem()==pump,'adjacent inflate started without the exact held pump')
      if not followup.body then
       observation.tireId=assert(active.part:getInventoryItem()):getID();observation.delta=active:getJobDelta()
       followup.body=observation;raw('FOLLOWUP_BODY',observation)
      end
     else
      evidence.bodyProgress=true;evidence.body=observation
     end
     if not ids.interrupted then
      if not tail then
       raw('BODY',evidence.body)
       if followup then submitFollowup(active)end
       submitTail()
       if followup and evidence.editor then checkFollowupMove(active)end
      end
     elseif not evidence.canceled and active:getJobDelta()>=.55 then
      assert(active:getJobDelta()<.85 and evidence.body.pressure>active.psiStart and evidence.body.pressure<active.psiTarget,'inflate stop missed actual partial pressure')
      local acknowledgements=T.ActionQueueAcknowledgements
      stopReceipt=acknowledgements.capture(active)
      if not isClient()or stopReceipt and acknowledgements.observe(active,stopReceipt)=='started'then
       evidence.cancelBefore=assert(F.snapshot(state));evidence.cancelDelta=active:getJobDelta()
       evidence.cancelEntrypoint='ISBaseTimedAction.forceStop';native=assert(active.action);evidence.cancelNativeRef=tostring(native)
       evidence.cancelStopSource=assert(getFilenameOfClosure(active.stop));assert(evidence.cancelStopSource:match('ISInflateTire.lua$'),'foreign tire stop')
       if isClient()then local r=stopReceipt;evidence.cancelStarted={protocol=1,player=p:getOnlineID(),transaction=r.transaction,kind=r.kind,token=r.token,state=r.state}end
       evidence.canceled=true;raw('STOP_REQUESTED',{case=ids.case,body=evidence.body,snapshot=evidence.cancelBefore,delta=evidence.cancelDelta})
       active:forceStop()
      end
     end
    end
   end
   if ids.interrupted and evidence.canceled then
    evidence.nativeDrained=native==body.action and not p:getCharacterActions():contains(native)and q():indexOf(body)==-1
    evidence.nativeStopCleanup=evidence.nativeDrained and body.item:getJobDelta()==0
    evidence.nativeStop=evidence.nativeStopCleanup and not evidence.bodyCommitted
    local acked=not isClient()or evidence.serverStop and #evidence.cancelReceipts==1 and evidence.cancelReceipts[1].state=='canceled'
    if not tail and evidence.nativeStop and acked and empty()then
     stoppedQuiet=stoppedQuiet or getTimestampMs()
     if getTimestampMs()-stoppedQuiet>=500 and(not isClient()or F.snapshot(state).pressure==evidence.serverStop.pressure)then
      evidence.stopped=assert(F.snapshot(state));evidence.tailAfterNativeStop=true;submitTail()
     end
    elseif not tail then stoppedQuiet=nil end
   end
   if ids.interrupted and not tail then quiet=nil;return end
   if tail and q().current==tail and tail.action and tail:isStarted()and tail:getJobDelta()>0 then
    evidence.tailProgress=true;if not evidence.tailStart then evidence.tailStart={snapshot=F.snapshot(state),nativeBodies=#bodies};raw('TAIL_START',{case=ids.case,observation=evidence.tailStart})end
   end
   if not empty()then quiet=nil;return end;quiet=quiet or getTimestampMs();if getTimestampMs()-quiet<1200 then return end
   assert(evidence.bodyProgress and evidence.tailProgress,'actual tire body/reader progress missing')
   assert(not followup or followup.body and #followup.approaches==1 and #followup.returnStarts==1,'adjacent native body, approach or pump return missing')
   raw('IDLE',{case=ids.case,snapshot=F.snapshot(state),evidence=evidence});phase='receipt';since=getTimestampMs();request('Verify')
  elseif phase=='receipt'then
   if not isClient()and not receipt then request('Verify')end;if not receipt then return end;local final=F.verify(state);if not final then return end
   local copy={};for k,v in pairs(receipt)do if k~='authority'then copy[k]=v end end;final.authority=nil
   if not F.same(final,copy)then assert(getTimestampMs()-since<5000,'authority/client tire snapshot differs');return end
   evidence.after=final;evidence.authority=receipt;raw('EVIDENCE',evidence);if not isClient()then previous=authority end
   index=index+1;if not config.cases[index]then raw('COMPLETE',{cases=config.cases});done=true;return end
   layout,ids,state,authority,receipt,placing,proof,evidence,body,tail,quiet,lastDiagnostic=nil,nil,nil,nil,nil,nil,nil,nil,nil,nil,nil,nil;native,stopReceipt,stoppedQuiet,followupApproach=nil,nil,nil,nil;seen={};bodies,bodySlots={},{};owners={};ownerCount=0;phase='layout';since=getTimestampMs()
  end
 end)
 if not ok then done=true;print('[QUEUE_TEST] FAIL vehicle-tire-restoration '..tostring(error));raw('FAILED',{phase=phase,error=tostring(error),evidence=evidence or false,snapshot=state and F.snapshot(state)or false})end
end)
