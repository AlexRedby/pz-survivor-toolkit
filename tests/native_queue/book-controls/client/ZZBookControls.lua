require 'PZSurvivorToolkit/ActionQueuePanel'
require 'RadioCom/RadioWindowModules/RWMMergedTV'
require 'TimedActions/ISReadABook'
local F=require 'QueueBookControls';local JSON=require 'QueueHealthEvents';local config=require 'QueueTestSelection'
local T=PZSurvivorToolkit;local Proof=require 'PZSurvivorToolkit/SourceProof';local native=config.mode=='native'
local restorationProfile=config.options and config.options.book_restoration_provider=='native-returns'
-- The selected pack may itself be P4-free. Keep the requested performance
-- profile separate from the provider that owns this book.
local nativeReturns=true
for _,id in ipairs(config.mods)do if id=='P4TidyUpMeister'then nativeReturns=false end end
local restorationEvidence,loanModule,loanReader
local phase,index,since='prepare',1,0;local entered,ready,done=false,false,false
local state,previous,ids,authorityBaseline,authorityFinal,baseline,tracks,records,starts,boundary,front,tail,volume,equip,window
local oldNative,resume,quiet,failure,draining,tailSnapshot,volumeSnapshot,equipSnapshot
local placementSetup={helper=require 'QueueEnergyPlacement'}
local capacityReceipt,capacityRequestedAt,blockedEvidence,failureUI,nativeDebtAbsent
local performance,tickSpacing,lastTick,transferEpisode,replicaGaps
local failures=0;local serial,tokenSerial=0,0;local tokens={};local classes={}
local producer,readProducer,volumeProducer,equipProducer
local requestsEnabled=config.options and config.options.require_native_requests==true
local requestSettlement,nativeRequestState,requestSample,requestModule,requestPending,requestObserver
local requestPolicy,nativeStopMatcher
local preciseTiming=config.options and config.options.precise_timing==true
local gestureLifetime=config.options and config.options.gesture_lifetime and require 'QueueBookPriorityLifetime'
local activeEditEnabled=config.options and config.options.active_edit_observation==true
local editObservation=activeEditEnabled and require 'QueueBookEditObservation'or nil
local activeEditReceipt
local performanceClock,performanceClockInfo,coldGesture
local function now()return getTimestampMs()end
local function timingNow()
 if not preciseTiming then return now()end
 assert(performanceClock and bookControlsMonotonicMs==performanceClock,'monotonic clock binding changed')
 local value=performanceClock()
 assert(bookControlsMonotonicMs==performanceClock and type(value)=='number'and value==value and value>=0 and value<math.huge,
  'monotonic clock returned an invalid value')
 return value
end
local function case()return config.cases[index]end
local function control()return ids and F.parseControl(ids.control)end
local function deviceOnly()if not ids then return false end;local _,_,_,value=F.parseControl(ids.control);return value end
local function capacityLost()if not ids then return false end;local _,lost=F.parseControl(ids.control);return lost end
local function favoriteWorld()if not ids then return false end;local _,_,favorite=F.parseControl(ids.control);return favorite end
local function favoriteUnmoved()return favoriteWorld()and not isClient()end
local function returnRetired()return nativeReturns and not native and ids.source~='root'and control()=='header-cancel'end
local function failedReturnExpected()return not returnRetired()and(capacityLost()or favoriteUnmoved())end
local function queue()return ISTimedActionQueue.getTimedActionQueue(getPlayer())end
local function empty()return #queue().queue==0 and not getPlayer():hasTimedActions()and getPlayer():getCharacterActions():isEmpty()end
local function raw(marker,value)print('[BOOK_CONTROLS] '..marker..' '..JSON.encode(value))end
local function emit(value)value.suite,value.kind,value.mode,value.actor='book-controls',config.kind,config.mode,'client1';JSON.emit(value)end
local function tokenID(token)
 if type(token)~='table'then return false end
 if not tokens[token]then tokenSerial=tokenSerial+1;tokens[token]=tokenSerial end;return tokens[token]
end
local function ref(value)return value and tostring(value)or false end
local function role(action)
 if not state or action.character~=state.player then return end
 local item=action.item
 if action.Type=='ISReadABook'and item then
  if item:getID()==ids.front.id then return 'front'elseif item:getID()==ids.tail.id then return 'tail'end
 elseif action.Type=='ISInventoryTransferAction'and item and item:getID()==ids.front.id then
  return action.destContainer==state.player:getInventory()and 'pickup'or 'return'
 elseif action.Type=='ISEquipWeaponAction'and item and item:getID()==ids.pen.id then return 'equip'
 elseif action.Type=='ISRadioAction'and action.device==state.tv and action.mode=='SetVolume'then return 'volume'end
 return 'preparation'
end
local function register(action)
 if not tracks or not state then return end
 if tracks[action]then return tracks[action]end
 if action.character~=state.player then return end
 local name=role(action);if not name then return end
 serial=serial+1
 local duration=action.maxTime
 if action.Type=='ISInventoryTransferAction'and action.queueList and action.queueList[1]then duration=action.queueList[1].time end
 local row={sequence=serial,role=name,type=action.Type,mode=action.mode or false,item=action.item and action.item:getID()or false,
  actionRef=ref(action),token=tokenID(action.toolkitQueueOperation),duration=duration,started=false,progress=false,finishes={},receipts={},
  nativeSource=true}
 -- Source checks are applied independently rather than relying on Lua's and/or value propagation.
 if name=='front'or name=='tail'then row.nativeSource=Proof.closure(ISReadABook.new,'ISReadABook.lua')end
 if name=='volume'then row.nativeSource=Proof.closure(ISRadioAction.new,'ISRadioAction.lua')end
 if name=='equip'then row.nativeSource=Proof.closure(ISEquipWeaponAction.new,'ISEquipWeaponAction.lua')end
 if name=='preparation'and action.Type=='ISQueueActionsAction'and action.toolkitQueueApproach==true then
  local approach=T.ActionQueueApproach
  row.approach={declared=true,owned=approach and type(approach.isAction)=='function'and approach.isAction(action)==true or false,
   nativeConstructor=Proof.closure(ISQueueActionsAction.new,'ISQueueActionsAction.lua'),
   nativeResolver=Proof.closure(action.addActionsFunction,'ActionQueueApproach.lua'),ownedStart=Proof.closure(action.start,'ActionQueueOperations.lua')}
  if deviceOnly()or activeEditEnabled and config.kind=='sp'and control()=='header-cancel'then
   local identity=F.spatialIdentity(state);row.approach.actor=ref(identity.actor);row.approach.targetSquare=ref(identity.targetSquare)
  end
 end
 if type(duration)=='number'and duration>0 then row.durationBefore=action:adjustMaxTime(duration)end
 tracks[action]=row;records[#records+1]=row
 local class=getmetatable(action)
 if not classes[class]then local saved={};for _,method in ipairs({'new','getDuration','isValid','start','stop','update','perform','complete','animEvent'})do saved[method]=class[method]end;classes[class]=saved end
 if requestsEnabled then requestSample(action,row,'pending')end
 return row
end
-- Observe the public scalar diagnostics without replacing the source-owned
-- bridge, its dispatcher or any native producer. Root readers are explicit
-- negative controls because their producer has no borrowed return action.
requestSample=function(action,row,point)
 if not requestsEnabled or not row or not(row.role=='return'or ids.source=='root'and row.role=='front')then return end
 assert(T.ActionQueueSettlement==requestSettlement and requestSettlement.nativeRequestState==nativeRequestState,
  'native request diagnostic binding changed')
 assert(T.ActionQueueTransferRequests==requestModule and requestModule.pending==requestPending and requestModule.observe==requestObserver,
  'native request watch diagnostic binding changed')
 local observation=nativeRequestState(action)or false
 assert(observation==false or type(observation)=='table','native request diagnostic is not scalar data')
 if observation then for _,value in pairs(observation)do
  assert(type(value)=='boolean'or type(value)=='string'or type(value)=='number','native request diagnostic retained an object')
 end end
 local q=queue()
 local sample={case=case(),sequence=row.sequence,actor=ids.actor,item=action.item and action.item:getID()or false,
  itemType=action.item and action.item:getFullType()or false,token=tokenID(action.toolkitQueueOperation),
  actionRef=row.actionRef,nativeRef=ref(action.action),point=point,current=q.current==action and q.queue[1]==action,
  transaction=action.transactionId or false,observation=observation,
  -- Public pending is only a lookup hint; this never proves an earned owner.
  watchPending=requestPending[action.character]==action}
 row.requestStates=row.requestStates or{}
 -- Compare without timestamps; recurring ticks cannot grow a retained history.
 for _,previous in ipairs(row.requestStates)do
  local same=true
  for key,value in pairs(sample)do if not F.same(value,previous[key])then same=false;break end end
  if same then return end
 end
 assert(#row.requestStates<16,'native request diagnostic exceeded bounded transitions')
 sample.at=now();row.requestStates[#row.requestStates+1]=sample;raw('NATIVE_REQUEST',sample)
end
local function restorationProvider()
 assert(type(getActivatedMods)=='function','native restoration profile requires activated-mod evidence')
 local loaded,selected=P4TidyUpMeister~=nil,getActivatedMods():contains('P4TidyUpMeister')
 assert(loaded==false and selected==false,'P4 is loaded or selected in the native restoration profile')
 return loaded,selected
end
local function restorationSample(point)
 if not restorationEvidence then return end
 assert(T.ActionQueueSettlement==loanModule and loanModule.operationState==loanReader,
  'native restoration ledger diagnostic binding changed')
 local loaded,selected=restorationProvider()
 local view=loanReader(front);local candidates=view and view.borrowings or{}
 local found,observed=nil,false
 for _,value in ipairs(candidates)do
  if value.id==ids.front.id and value.fullType==ids.front.type then assert(not found,'duplicate front borrowing');found=value end
 end
 for _,step in ipairs(view and view.steps or{})do
  if step.phase=='prepare'and step.itemId==ids.front.id and step.itemType==ids.front.type
   and step.observedPreparation then observed=true end
 end
 local sample={case=case(),point=point,loaded=loaded,selected=selected,itemId=ids.front.id,itemType=ids.front.type,
  state=found and found.state or false,candidates=#candidates,observedPreparation=observed}
 if point=='final'and returnRetired()then
  local token=front.toolkitQueueOperation;local absent=true
  for _,action in ipairs(queue().queue)do if action.toolkitQueueOperation==token then absent=false end end
  sample.operation=tokenID(token);sample.operationCancelled=token.toolkitCancelled==true;sample.operationAbsent=absent
 end
 restorationEvidence.samples[#restorationEvidence.samples+1]=sample;raw('RESTORATION',sample)
end
local function intact()
 if restorationEvidence then restorationProvider()end
 assert(ISInventoryPaneContextMenu.onLiteratureItems==producer and ISInventoryPaneContextMenu.readItem==readProducer and RWMVolume.onVolumeChange==volumeProducer and(deviceOnly()or ISInventoryPaneContextMenu.equipWeapon==equipProducer),'native producer callback changed after setup')
 assert(Proof.closure(producer,'ISInventoryPaneContextMenu.lua')and Proof.closure(readProducer,'ActionQueueOperations.lua')and(deviceOnly()or Proof.closure(equipProducer,'ISInventoryPaneContextMenu.lua')),'native literature/equip producer source changed')
 assert(Proof.closure(ISReadABook.new,'ISReadABook.lua')and Proof.closure(ISReadABook.getDuration,'ISReadABook.lua')and Proof.closure(ISRadioAction.new,'ISRadioAction.lua'),'native constructors/timers replaced')
 if requestsEnabled then
  assert(T.ActionQueueSettlement==requestSettlement and requestSettlement.nativeRequestState==nativeRequestState,
   'native request diagnostic binding changed')
  assert(T.ActionQueueTransferRequests==requestModule and requestModule.pending==requestPending and requestModule.observe==requestObserver,
   'native request watch diagnostic binding changed')
 end
 if requestsEnabled or config.kind=='mp'then
  assert(T.ActionQueuePolicy==requestPolicy and requestPolicy.matchesNative==nativeStopMatcher,
   'native transfer source matcher binding changed')
 end
 for class,saved in pairs(classes)do for method,callback in pairs(saved)do assert(class[method]==callback,'native lifecycle changed '..tostring(class.Type)..'.'..method)end end
end
local function updateTransferEpisode(action,row)
 if not isClient()or row.type~='ISInventoryTransferAction'or(row.role~='pickup'and row.role~='return')then return end
 -- A native stop entry is the final live transaction observation; its byte
 -- can remain on an unguarded stopped action after native removal.
 if row.nativeStopEntry then return end
 if transferEpisode and transferEpisode.action==action then transferEpisode.live=false end
 local tx=action.transactionId
 local root=state.player:getInventory();local from=row.role=='pickup'and state.source or root;local to=row.role=='pickup'and root or state.source
 if type(tx)=='number'and tx>0 and row.started and row.nativeRef and action.character==state.player and action.item
  and action.item:getID()==ids.front.id and action.item:getFullType()==ids.front.type and action.srcContainer==from and action.destContainer==to
  and action.action and ref(action.action)==row.nativeRef and queue().current==action then
  if transferEpisode and transferEpisode.action==action then assert(transferEpisode.transaction==tx,'live exact transfer transaction changed')else
   transferEpisode={case=case(),actor=ids.actor,itemId=ids.front.id,itemType=ids.front.type,source=ids.source,role=row.role,
    from=row.role=='pickup'and ids.source or'root',to=row.role=='pickup'and'root'or ids.source,
    sequence=row.sequence,transaction=tx,actionRef=row.actionRef,nativeRef=row.nativeRef,action=action,positive=true}
  end
  transferEpisode.live=true;transferEpisode.observedAt=now();transferEpisode.done=isItemTransactionDone(tx)==true;transferEpisode.rejected=isItemTransactionRejected(tx)==true
 end
end
-- The disposable Java probe calls this after the unchanged native stop returns,
-- while the Base.stop bridge flag still exists. OnTick would race its cleanup.
function bookControlsNativeStopped(action,episode,returned)
 if native or not state or not boundary or action~=front or episode~=oldNative then return end
 local row=assert(tracks[action]);assert(not row.stopReturned,'duplicate exact reader stop')
 intact()
 local q=queue()
 row.stopReturned={case=case(),actionRef=ref(action),nativeRef=ref(episode),item=action.item:getID(),at=now(),returned=returned,
  queueOwned=q.current==action and q.queue[1]==action and action.action==episode,
  nativePresent=state.player:getCharacterActions():contains(episode),bridgeStopped=q.toolkitCancel==action and q.toolkitCancelStopped==true,
  nativeSource=Proof.closure(ISReadABook.stop,'ISReadABook.lua')and T.ActionQueueLifecycle.hasNativeStopBridge()==true,
  finished=episode:finished(),forceComplete=episode:isForceComplete(),pages=action.item:getAlreadyReadPages()}
 raw('STOP_RETURNED',row.stopReturned)
end
-- The disposable JVM probe enters the real native stop before guarded Lua
-- cleanup removes its transaction. Historical Done/Reject queries after removal
-- are intentionally absent: native considers a missing transaction terminal.
function bookControlsNativeTransferStop(action,episode,point,returned)
 if not isClient()or not state then return end
 local row=tracks[action]
 if not row or(row.role~='pickup'and row.role~='return')then return end
 intact()
 local q=queue()
 if point=='entry'then
  assert(not row.nativeStopEntry,'duplicate native transfer stop entry')
  local tx=action.transactionId
  assert(type(tx)=='number'and tx%1==0 and tx~=0 and tx>=-128 and tx<=127,'missing live transfer byte at native stop')
  local guard=action.toolkitTransferGuard
  local guarded=type(guard)=='table'and action.stop==guard.stop
  local root=state.player:getInventory()
  local from=row.role=='pickup'and state.source or root
  local to=row.role=='pickup'and root or state.source
  local entry={case=case(),sequence=row.sequence,actor=ids.actor,item=action.item:getID(),itemType=action.item:getFullType(),
   actionRef=row.actionRef,nativeRef=ref(episode),transaction=tx,at=now(),point=point,
   current=q.current==action and q.queue[1]==action and action.action==episode,
   nativePresent=state.player:getCharacterActions():contains(episode),
   endpointsExact=action.character==state.player and action.srcContainer==from and action.destContainer==to,
   guarded=guarded,
   -- Match the complete reviewed native/Better Containers/SaucedCarts chain.
   -- An approved delegate can come from a different file.
   nativeSource=nativeStopMatcher(action)==true,
   done=isItemTransactionDone(tx)==true,rejected=isItemTransactionRejected(tx)==true,
   observation=requestsEnabled and nativeRequestState(action)or false}
  assert(row.nativeRef==entry.nativeRef and row.transaction==tx,'native stop lost the observed transfer episode')
  row.nativeStopEntry=entry;row.transactionDone=entry.done;row.transactionRejected=entry.rejected
  if transferEpisode and transferEpisode.action==action then
   assert(transferEpisode.transaction==tx,'native stop changed the exact transfer episode')
   transferEpisode.done,transferEpisode.rejected,transferEpisode.observedAt=entry.done,entry.rejected,entry.at
  end
  raw('TRANSFER_STOP_ENTRY',entry)
 elseif point=='returned'then
  local entry=assert(row.nativeStopEntry,'native stop returned without entry')
  assert(not row.nativeStopReturned,'duplicate native transfer stop return')
  row.nativeStopReturned={case=case(),sequence=row.sequence,actor=ids.actor,item=action.item:getID(),itemType=action.item:getFullType(),
   actionRef=row.actionRef,nativeRef=ref(episode),transaction=action.transactionId,at=now(),point=point,returned=returned,
   sameNative=action.action==episode and entry.nativeRef==ref(episode)}
  raw('TRANSFER_STOP_RETURNED',row.nativeStopReturned)
  if transferEpisode and transferEpisode.action==action then
   transferEpisode.live=false;transferEpisode.terminalAt=now()
  end
 else error('unknown native transfer stop boundary')end
end
local function observeStoppedRemoval()
 if native or not boundary or not oldNative or control()=='return-child-cancel'then return end
 local row=tracks[front];local q=queue()
 if not row.stoppedRemoval and q:indexOf(front)==-1 and not state.player:getCharacterActions():contains(oldNative)then
  row.stoppedRemoval={at=now(),actionRef=ref(front),nativeRef=ref(oldNative),sameNative=front.action==oldNative,item=front.item:getID(),pages=front.item:getAlreadyReadPages(),
   queueAbsent=true,nativeAbsent=true,finished=oldNative:finished(),forceComplete=oldNative:isForceComplete()}
 end
end
local function observe()
 local refreshed,diagnostic=F.refresh(state)
 if transferEpisode then
  local ep=transferEpisode;local row=tracks[ep.action]
  if row then updateTransferEpisode(ep.action,row)end
 end
 local status,gap=F.replicaBarrier(state,refreshed and nil or diagnostic,transferEpisode,now())
 if not status then raw('IDENTITY_FAILURE',{case=case(),diagnostic=diagnostic or false,reason=gap});error(gap)end
 if status=='wait'then
  -- An instant command can finish between ticks. Its successful perform
  -- predating this exact transfer cannot be a new start inside the gap.
  local transfer=tracks[transferEpisode.action]
  for action,row in pairs(tracks)do
   if row.role~='pickup'and row.role~='return'and not row.started and(action.action or row.performedAt)then
    local finish=row.finishes and row.finishes[1]
    local earlierCommand=row.role=='preparation'and row.type=='ISQueueActionsAction'and row.duration==-1
     and row.nativeRef and(not action.action or ref(action.action)==row.nativeRef)
     and finish and #row.finishes==1 and finish.phase=='perform'and finish.succeeded==true
     and row.allocatedAt and finish.at and row.performedAt and row.allocatedAt<=finish.at and finish.at<=row.performedAt
     and transfer and transfer.started and transfer.startedAt and row.performedAt<transfer.startedAt
    if not earlierCommand then error('native start crossed replica gap without observed timing')end
   end
  end
  if not gap.emitted then gap.emitted=true;raw('REPLICA_GAP',gap)end;return false end
 if status=='resolved'then gap.emitted=nil;replicaGaps[#replicaGaps+1]=gap;raw('REPLICA_CONVERGED',gap)end
 for _,action in ipairs(queue().queue)do register(action)end
 for action,row in pairs(tracks)do
  if not row.started and not action.action and row.duration and row.duration>0 then row.durationBefore=action:adjustMaxTime(row.duration)end
  if action.action and not row.effectiveDuration and queue():indexOf(action)~=-1 then
   row.nativeRef=ref(action.action);row.allocatedAt=now()
   if action.Type=='ISInventoryTransferAction'and isClient()then
    if action.transactionId and action.maxTime>0 then row.transactionDuration=getItemTransactionDuration(action.transactionId);row.effectiveDuration=action.maxTime end
   else row.durationAfter=action:adjustMaxTime(row.duration);row.effectiveDuration=action.maxTime end
  end
  if queue().current==action and action.action and action:isStarted()then
   if not row.started then
    row.started=true;row.startedAt=now();row.nativeRef=ref(action.action);starts[#starts+1]=row.sequence
    if row.role=='tail'then tailSnapshot=F.snapshot(state);raw('TAIL_STARTED',tailSnapshot)end
    if row.role=='equip'then equipSnapshot=F.snapshot(state);raw('EQUIP_STARTED',equipSnapshot)end
    if row.role=='volume'then volumeSnapshot=F.snapshot(state);raw('VOLUME_STARTED',volumeSnapshot)end
    if boundary and row.role=='front'and action~=front then
     assert(not resume,'duplicate resumed reader')
     resume={oldAction=ref(front),newAction=ref(action),oldNative=ref(oldNative),newNative=ref(action.action),
      item=action.item:getID(),token=tokenID(action.toolkitQueueOperation),startPage=action.startPage,
      pages=action.item:getAlreadyReadPages(),oldNativeAbsent=not state.player:getCharacterActions():contains(oldNative),at=now()}
     if gestureLifetime then gestureLifetime.resumed(assert(placementSetup.gesture),front,action)end
     raw('RESUME',resume)
    end
   end
   local delta=action:getJobDelta();row.firstDelta=row.firstDelta or delta;row.maxDelta=math.max(row.maxDelta or delta,delta)
   row.progress=row.maxDelta>row.firstDelta+.00000001
   if requestsEnabled then requestSample(action,row,'started')end
  end
  if row.type=='ISInventoryTransferAction'and not row.nativeStopEntry and action.transactionId and action.transactionId~=0 then
   row.transaction=action.transactionId;row.transactionDone=isClient()and isItemTransactionDone(action.transactionId)==true or not isClient()
   row.transactionRejected=isClient()and isItemTransactionRejected(action.transactionId)==true or false
  end
 end
 for action,row in pairs(tracks)do updateTransferEpisode(action,row)end
 if boundary and oldNative and not state.player:getCharacterActions():contains(oldNative)then if not boundary.drained then boundary.drained=true;boundary.drainedAt=now();raw('DRAIN',{case=case(),reader=boundary.reader,native=boundary.native,at=boundary.drainedAt,oldNativeAbsent=true})end end
 observeStoppedRemoval();intact();return true
end
local function lifecycleBegin(action,step)
 local row=register(action)
 -- Instant native actions can perform and leave the queue between OnTick
 -- observations. Capture their real episode at the callback boundary; this
 -- records neither an observed start nor fabricated progress/duration.
 if row and step=='perform'and action.action then
  local episode=ref(action.action)
  assert(not row.nativeRef or row.nativeRef==episode,'native perform episode changed')
  row.nativeRef=row.nativeRef or episode;row.allocatedAt=row.allocatedAt or now()
 end
 if requestsEnabled and row and step=='perform'then requestSample(action,row,'perform-begin')end
 if row and step=='perform'and row.type=='ISInventoryTransferAction'and action.transactionId then
  row.transaction=action.transactionId;row.transactionDone=isClient()and isItemTransactionDone(action.transactionId)==true or not isClient()
  row.transactionRejected=isClient()and isItemTransactionRejected(action.transactionId)==true or false
  if transferEpisode and transferEpisode.action==action then
   transferEpisode.done,transferEpisode.rejected,transferEpisode.observedAt=row.transactionDone,row.transactionRejected,now()
  end
 end
 return row~=nil
end
local function lifecycleFinish(action,step,succeeded)
 if transferEpisode and transferEpisode.action==action and(step=='perform'or step=='stop')then transferEpisode.live=false;transferEpisode.terminalAt=now() end
 local row=register(action);if row then
  if requestsEnabled and step=='perform'then requestSample(action,row,'perform-finish')end
  row.finishes[#row.finishes+1]={phase=step,succeeded=succeeded,at=now()};if step=='perform'and succeeded then row.performedAt=now()end
 end
end
local function request(command)
 if isClient()then sendClientCommand('BookControlsTest',command,{case=case(),expected=command=='Verify'and F.snapshot(state)or false,requestedAt=capacityRequestedAt,acceptedAt=boundary and boundary.ui and boundary.ui.acceptedAt or false,placement=command=='Prepare'and placementSetup.target or nil,clientPlacement=command=='Prepare'and placementSetup.proof or nil});return end
 if command=='Prepare'then
  assert(placementSetup.proof and F.same(placementSetup.proof.target,placementSetup.target)and placementSetup.helper.at(getPlayer(),placementSetup.target),'SP book placement is not settled')
  state=F.prepare(getPlayer(),case(),previous,placementSetup.target);previous=nil;ids=state.ids;ids.placementProof=placementSetup.proof;raw('PREPARED',ids)
 elseif command=='CapacityLost'then capacityReceipt=F.capacityLost(state,capacityRequestedAt,boundary.ui and boundary.ui.acceptedAt or false);raw('CAPACITY_LOST',capacityReceipt)
 elseif command=='Baseline'then authorityBaseline=F.snapshot(state);raw('BASELINE',authorityBaseline)
 elseif command=='Verify'then authorityFinal=F.snapshot(state);raw('VERIFIED',authorityFinal);F.restoreCapacity(state)end
end
Events.OnServerCommand.Add(function(module,command,args)
 if done then return end
 if module=='BookControlsTest'then
  if command=='Prepared'then
   assert(phase=='prepared'and args.case==case()and F.same(args.origin,placementSetup.target),'unexpected book preparation receipt');ids=args
  elseif command=='Baselined'then authorityBaseline=args
  elseif command=='CapacityLost'then capacityReceipt=args
  elseif command=='Verified'then authorityFinal=args
  elseif command=='Failed'then error(args.error)end
 elseif module=='PZSurvivorToolkitActions'and command=='State'and state and tracks then
  local found
  for action,row in pairs(tracks)do
   if action.toolkitNativeTransaction==args.transaction and action.toolkitNativeKind==args.kind and args.player==state.player:getOnlineID()
    and(action.toolkitNativeToken==nil or action.toolkitNativeToken==args.token)then
    assert(not found,'ambiguous book-controls native outcome');found=row
   end
  end
  if found then
   local receipt={case=case(),sequence=found.sequence,kind=args.kind,transaction=args.transaction,token=args.token,state=args.state,player=args.player,at=now()}
   found.receipts[#found.receipts+1]=receipt;raw('ACK',receipt)
  end
 end
end)
local function queueEvidence()
 local rows={}
 for _,action in ipairs(queue().queue)do local r=register(action);rows[#rows+1]={sequence=r.sequence,type=r.type,role=r.role,token=tokenID(action.toolkitQueueOperation),actionRef=ref(action),nativeRef=ref(action.action),current=queue().current==action,approach=r.approach}end
 return rows
end
local function enqueue()
 if config.options.cold_gesture then coldGesture=require('QueueBookColdGesture').start(T,timingNow)end
 tracks,records,starts={},{},{};boundary,resume,quiet,failure,draining,tailSnapshot,volumeSnapshot,equipSnapshot=nil,nil,nil,nil,nil,nil,nil,nil
 capacityReceipt,capacityRequestedAt,blockedEvidence,failureUI,nativeDebtAbsent=nil,nil,nil,nil,nil
 performance,tickSpacing,lastTick,transferEpisode,replicaGaps=nil,{},now(),nil,{}
 activeEditReceipt=nil
 local cancellation=not native and ids.source~='root'and(control()=='header-cancel'or control()=='reader-child-cancel')
 restorationEvidence=(restorationProfile or nativeReturns and cancellation)and{provider='native-returns',samples={}}or false
 if restorationEvidence then
  loanModule=T.ActionQueueSettlement;loanReader=assert(loanModule.operationState)
  assert(Proof.closure(loanReader,'ActionQueueSettlement.lua'),'native restoration ledger source unavailable')
  restorationProvider()
 end
 baseline=F.snapshot(state);assert(F.same(baseline,ids.baseline)and F.same(authorityBaseline,baseline),'exact native baseline differs')
 assert(not state.player:hasTrait(CharacterTrait.DISORGANIZED),'native producer requires its normal return contract')
 assert(not state.player:isTimedActionInstant()and not state.player:hasTrait(CharacterTrait.ILLITERATE),'native reading actor unavailable')
 producer({state.front},state.player:getPlayerNum())
 for _,action in ipairs(queue().queue)do register(action);if role(action)=='front'then assert(not front,'duplicate original reader');front=action end end
 assert(front and front.item:getID()==ids.front.id,'native literature producer omitted exact reader')
 if not deviceOnly()then
 equipProducer(state.pen,true,false,state.player:getPlayerNum())
 for _,action in ipairs(queue().queue)do register(action);if role(action)=='equip'then assert(not equip,'duplicate equip setter');equip=action end end
 assert(equip and equip.item==state.pen and equip.primary and not equip.twoHands and equip.item:getContainer()==state.player:getInventory(),'native Pen equip admission differs')
 end
 window=RWMMergedTV:new(-1000,-1000,300,100);window:initialise();window:instantiate();assert(window:readFromObject(state.player,state.tv,state.data,'IsoObject'))
 window.volumeBar.onVolumeChange(window,ids.targetVolume*window.volumeBar:getVolumeSteps())
 for _,action in ipairs(queue().queue)do register(action);if role(action)=='volume'then assert(not volume,'duplicate volume setter');volume=action end end
 assert(volume and volume.secondaryItem==ids.targetVolume and volume.deviceData==state.data and volume.maxTime==30,'native RWM volume admission differs')
 producer({state.tail},state.player:getPlayerNum())
 for _,action in ipairs(queue().queue)do register(action);if role(action)=='tail'then assert(not tail,'duplicate tail reader');tail=action end end
 assert(tail and queue().queue[#queue().queue]==tail,'native independent tail missing')
 raw('ADMISSION',{case=case(),producer='ISInventoryPaneContextMenu.onLiteratureItems/readItem',volumeProducer='RWMVolume.onVolumeChange',equipProducer=not deviceOnly()and'ISInventoryPaneContextMenu.equipWeapon'or false,sourceBound=true,queue=queueEvidence()})
 restorationSample('admission')
 phase='boundary'
end
local function diagnostic(decision,action)
 local contract,adapter=T.ActionQueuePolicy.inspect(action);local blocker=decision.blocker
 return {case=case(),source=ids.source,operation=tokenID(action.toolkitQueueOperation),action=ref(action),type=action.Type,
  reason=decision.reason or false,blocker=blocker and{action=ref(blocker),type=blocker.Type,operation=tokenID(blocker.toolkitQueueOperation),item=blocker.item and blocker.item:getID()or false}or false,
  adapter=adapter or false,resource=decision.resource and tostring(decision.resource)or false,first=decision.first or false,last=decision.last or false,
  contract={knownInputs=contract and contract.knownInputs==true or false,cancelOperation=contract and contract.cancelOperation or false,cancelWaiting=contract and contract.cancelWaiting or false},at=now()}
end
-- Measure each actual mutating handler once; no replay or rollback. Dispatch
-- preparation and diagnostic Policy calls are outside these handler intervals.
local function timedHandler(list,name,x,y)
 local callback=list[name]
 if not preciseTiming then
  callback(list,x,y)
  if gestureLifetime and name=='onMouseDown'then
   placementSetup.gesture=gestureLifetime.pressed(case(),list.parent,front,equip,tokenID(front.toolkitQueueOperation))
  end
  return
 end
 if coldGesture then coldGesture.handler=name end
 local started=timingNow();callback(list,x,y);local finished=timingNow();local elapsed=finished-started
 if coldGesture then coldGesture.handler=nil end
 assert(elapsed>=0,'monotonic handler clock moved backwards')
 return elapsed,started,finished
end
local function realGesture(preview)
 local panel=T.ActionQueuePanel:new(80,80,460,640);panel.queue,panel.playerNum=queue(),state.player:getPlayerNum();panel:initialise();panel:addToUIManager();panel:update()
 if coldGesture then assert(not panel.recoveryVisible and not panel.returnVisible,'unexpected recovery or blocked return')end
 local list=panel.list;list:setYScroll(0);assert(not list:isVScrollBarVisible(),'owned real queue panel must fit all rows')
 local function rowFor(action,header)
  for _,row in ipairs(list.items)do if row.item==action and(row.header==true)==header then return row end end
 end
 local grouped=rowFor(front,true)~=nil
 local keep=control()=='return-child-cancel'
 if (control()=='reader-child-cancel'or keep)and grouped then
  local row=assert(rowFor(front,true));local y=list:topOfItem(row.index)+row.height/2
  assert(list:rowUnderMouse(10,y)==row,'real expand hit target differs');list:onMouseDown(10,y);assert(list.pressedToggle==row.operation,'expand press failed');list:onMouseUp(10,y)
  assert(panel.expanded[row.operation],'expand release failed')
 end
 local demote=control()=='demote-reader'
 local targetAction=demote and volume or front
 if keep then
  targetAction=nil
  for _,action in ipairs(queue().queue)do
   if role(action)=='return'and action.toolkitQueueOperation==front.toolkitQueueOperation then assert(not targetAction,'ambiguous native pending return');targetAction=action end
  end
  assert(targetAction,'exact native pending return missing')
 end
 local target=rowFor(targetAction,not demote and grouped and control()~='reader-child-cancel'and not keep)
 if not target and demote then
  for _,row in ipairs(list.items)do if row.header and row.operation==volume.toolkitQueueOperation then assert(not target,'ambiguous native TV operation header');target=row end end
 end
 assert(target,'real reader/header/return/TV-operation target missing')
 local whole=target.header==true;local moving=control()=='move-volume'or control()=='move-equip'or demote;local movingAction=demote and front or control()=='move-equip'and equip or volume
 local decision
 if not coldGesture then
  decision=moving and T.ActionQueuePolicy.evaluateMove(queue(),movingAction,demote and volume or front,demote)or T.ActionQueuePolicy.evaluateCancel(queue(),target.item,whole)
 end
 local ui={source='ActionQueuePanel.List',input=moving and'programmatic-drag'or'programmatic-press-release',header=whole,singleton=not grouped,
  target=ref(target.item),operation=tokenID(target.operation),hitTested=true,decision=decision and diagnostic(decision,moving and movingAction or target.item),at=now()}
 if deviceOnly()then ui.commonActiveEdit=decision.commonActiveEdit==true;ui.commonActiveEditRoute=decision.commonActiveEditRoute or false;ui.dropAfter=demote;ui.targetAction=ref(targetAction) end
 if keep then
  ui.waiverIdentity={schema=1,case=case(),actor=state.player:getOnlineID(),source=ids.source,
   actionRef=ref(targetAction),token=tokenID(targetAction.toolkitQueueOperation),beforeAt=preview.at,
   before=preview.identity,previewCheckedAt=now(),
   previewUnchanged=preview.action==targetAction and F.returnPreviewUnchanged(targetAction,preview.native)
    and F.same(preview.identity,F.waiverIdentity(state,targetAction))}
  ui.waiverIdentity.actualReplicaReplacement=not preview.identity.sameReference
 end
 local pressMs,releaseMs,pressStartedMs,pressFinishedMs,releaseStartedMs,releaseFinishedMs
 if moving then
  local from=rowFor(movingAction,false)or rowFor(movingAction,true)
  if not from then for _,row in ipairs(list.items)do if row.operation==movingAction.toolkitQueueOperation and row.header then from=row;break end end end
  assert(from,'real pending operation row missing');ui.movingAction=ref(movingAction);ui.movingAnchor=ref(from.item);ui.movingToken=tokenID(from.operation)
  local x,fromY=35,list:topOfItem(from.index)+from.height/2;local toY=list:topOfItem(target.index)+(demote and target.height-2 or 2)
  assert(list:rowUnderMouse(x,fromY)==from and list:rowUnderMouse(x,toY)==target,'real drag hit targets differ')
  pressMs,pressStartedMs,pressFinishedMs=timedHandler(list,'onMouseDown',x,fromY);ui.pressCaptured=list.dragAction==from.item
  -- The actual list onMouseMove reads native pointer coordinates. Use release's
  -- real hit testing with a captured programmatic drag; no pointer getter override.
  list.dragging=ui.pressCaptured and math.abs(fromY-toY)>5;ui.dragging=list.dragging==true
  if deviceOnly()then
   -- Delegate every real commit decision and retain only its scalar receipt.
   -- Restore the source-owned API even when the actual handler raises.
   local policy=T.ActionQueuePolicy;local evaluate=policy.evaluateMove
   local samples,lastDecision=0,nil
   policy.evaluateMove=function(...)
    local value=evaluate(...);samples=samples+1
    lastDecision={allowed=value.allowed==true,reason=value.reason or false,
     commonActiveEdit=value.commonActiveEdit==true,route=value.commonActiveEditRoute or false,spatialValidated=value.spatialValidated==true,preempt=value.preempt==true,demote=value.demote==true}
    return value
   end
   local completed,a,b,c=pcall(timedHandler,list,'onMouseUp',x,toY)
   policy.evaluateMove=evaluate
   if not completed then error(a,0)end
   releaseMs,releaseStartedMs,releaseFinishedMs=a,b,c
   ui.dropDecisionSamples,ui.dropDecision=samples,lastDecision or false
  else releaseMs,releaseStartedMs,releaseFinishedMs=timedHandler(list,'onMouseUp',x,toY)end
  ui.x,ui.fromY,ui.toY=x,fromY,toY
 else
  local x,y=list:cancelX()+12,list:topOfItem(target.index)+target.height/2
  assert(list:rowUnderMouse(x,y)==target,'real cancel hit target differs')
  pressMs,pressStartedMs,pressFinishedMs=timedHandler(list,'onMouseDown',x,y);ui.pressCaptured=whole and list.pressedOperation~=nil or not whole and list.pressedCancel==target.item
  releaseMs,releaseStartedMs,releaseFinishedMs=timedHandler(list,'onMouseUp',x,y);ui.x,ui.y=x,y
 end
 if preciseTiming then
  ui.handlerTiming={timer='System.nanoTime',units='ms',scope='actual-list-handler-work',samples=1,
   pressMs=pressMs,releaseMs=releaseMs,handlerWorkMs=pressMs+releaseMs,
   pressStartedMs=pressStartedMs,pressFinishedMs=pressFinishedMs,releaseStartedMs=releaseStartedMs,releaseFinishedMs=releaseFinishedMs,replayed=false,
   includesHumanPause=false,includesRender=false,includesAsyncSettlement=false,
   warmState=coldGesture and'first-gesture-since-enqueue'or'after-readonly-bank-and-diagnostic-decision',completeEditQualified=false,timerOverhead='included-not-subtracted'}
 end
 if coldGesture then
  ui.coldGesture=coldGesture.finish();coldGesture=nil
  local committed=assert(ui.coldGesture.decisions[#ui.coldGesture.decisions],'real decision missing')
  ui.decision={source=ids.source,reason=committed.reason,allowed=committed.allowed}
 end
 ui.feedback=list.cancelFeedback and list.cancelFeedback.text or false;ui.gestureCleared=not list.pressedOperation and not list.pressedCancel and not list.dragAction
 if keep then
  ui.waiverIdentity.after=F.waiverIdentity(state,targetAction);ui.waiverIdentity.afterAt=now()
  ui.waiverIdentity.groupUnchangedAfterCommit=F.returnGroupUnchanged(targetAction,preview.native)
  ui.bodyContinues=queue().current==front and front.action==oldNative and queue().toolkitCancel==nil
  ui.returnAbsent=queue():indexOf(targetAction)==-1
  ui.bookRoot=F.snapshot(state).books.front.container=='root'
  ui.operationCancelled=front.toolkitQueueOperation.toolkitCancelled==true
  ui.accepted=ui.bodyContinues and ui.returnAbsent and ui.bookRoot and not ui.operationCancelled and ui.pressCaptured==true and not ui.feedback
 else ui.accepted=queue().toolkitCancel==front and front.action==oldNative and ui.pressCaptured==true and not ui.feedback end
 if ui.accepted then ui.acceptedAt=now()else raw('DENIED',ui.decision)end
 panel:removeFromUIManager();return ui
end
local function resetFailure(reason)
 failure=reason;draining={at=now(),natives={}}
 for _,action in ipairs(queue().queue)do if action.action then draining.natives[#draining.natives+1]=action.action end end
 ISTimedActionQueue.clear(state.player);raw('RESET',{case=case(),entrypoint='ISTimedActionQueue.clear',reason=reason,at=now()});phase='reset-drain'
end
local function performanceEntries(q,panel)
 local list=q.queue
 local keep=control()=='return-child-cancel';local target=front
 if keep then for _,action in ipairs(list)do if role(action)=='return'and action.toolkitQueueOperation==front.toolkitQueueOperation then target=action;break end end end
 local whole=not keep and control()~='reader-child-cancel'and ids.source~='root'
 local demote=control()=='demote-reader'
 local moving=demote and front or control()=='move-equip'and equip or volume
 local moveTarget=demote and volume or front
 return {
  {name='evaluateMove',kind='authoritative',call=function()return T.ActionQueuePolicy.evaluateMove(q,moving,moveTarget,demote)end},
  {name='evaluateCancel',kind='authoritative',call=function()return T.ActionQueuePolicy.evaluateCancel(q,target,whole)end},
  {name='previewMove',kind='advisory',call=function()return T.ActionQueuePolicy.previewMove(q,moving,moveTarget,demote)end},
  {name='previewCancel',kind='advisory',call=function()return T.ActionQueuePolicy.previewCancel(q,target,whole)end},
  {name='panelUpdate',kind='advisory',call=function()panel:update()end},
 },{moving=moving,target=moveTarget,after=demote,cancel=target,whole=whole}
end
local function nativeBindingAtBoundary()
 if config.options.native_binding_probe~=true then return end
 local q=queue();local before=F.snapshot(state)
 local list,current=q.queue,q.current
 local owned={}
 for i,action in ipairs(list)do
  owned[i]={action=action,native=action.action,token=action.toolkitQueueOperation,stop=action.stop,perform=action.perform}
 end
 local panel=T.ActionQueuePanel:new(-1000,-1000,460,640)
 panel.queue,panel.playerNum=q,state.player:getPlayerNum();panel:initialise();panel:addToUIManager()
 local entries,intent=performanceEntries(q,panel)
 local callbacks={}
 for _,entry in ipairs(entries)do callbacks[entry.name]=entry.call end
 callbacks.observeActiveEdit=function()
  local selected=control()
  if deviceOnly()or selected=='move-equip'or selected=='move-volume'then
   return T.ActionQueuePolicy.observeActiveEdit(q,{kind='move',action=intent.moving,target=intent.target,after=intent.after})
  end
  local whole=intent.whole or activeEditEnabled and selected=='header-cancel'and not capacityLost()and not favoriteWorld()
  return T.ActionQueuePolicy.observeActiveEdit(q,{kind='cancel',action=intent.cancel,whole=whole})
 end
 -- Separate source checks. Their counters do not belong to the decision bank.
 callbacks.transferSource=function()return T.ActionQueueCompat.isTransferPerform(ISInventoryTransferAction.perform)end
 callbacks.cartStatus=function()local carts=T.ActionQueueCarts;if carts then return carts.status()end end
 local ok,receipt=pcall(bookControlsBindingProbe,callbacks)
 panel:removeFromUIManager()
 assert(q.queue==list and q.current==current and #list==#owned,'binding observation changed queue ownership')
 for index,record in ipairs(owned)do
  local action=record.action
  assert(list[index]==action and action.action==record.native and action.toolkitQueueOperation==record.token
   and action.stop==record.stop and action.perform==record.perform,'binding observation changed an original action')
 end
 assert(F.same(before,F.snapshot(state)),'binding observation changed item/equipment/page effects')
 assert(ok,receipt)
 assert(type(receipt)=='table'and receipt.restored==true,'original factories/checkers were not restored')
 receipt.case=case();receipt.kind=config.kind;receipt.mode=config.mode;receipt.queueCount=#list
 receipt.current=ref(current);receipt.currentNative=ref(current.action);receipt.beforeTiming=true;receipt.readOnly=true
 raw('NATIVE_BINDING_PROBE',receipt)
end
-- Test-only observations of real read-only production entrypoints. The
-- isolated calls and panel update are diagnostics, not complete input/frame work.
-- The optional monotonic clock improves resolution without changing that scope.
local function performanceAtBoundary()
 -- Restoration qualification observes only the real gesture and exact effects.
 -- The independent timing bank retains its original synthetic-suffix contract.
 if restorationProfile or gestureLifetime then return end
 local profileRequested=type(config.options)=='table'and config.options.profileCounts==true
 local liveProfile=profileRequested and PZSurvivorToolkitBookProfile or nil
 if profileRequested then
  assert(type(liveProfile)=='table','diagnostic source profiler not loaded')
  PZSurvivorToolkitBookProfileEnabled=true
 end
 local q=queue();local list=q.queue;local before=F.snapshot(state);local actions,originalSet={},{}
 local radioClass,radioConstructor=ISRadioAction,ISRadioAction.new
 for i,action in ipairs(list)do actions[i]={action=action,native=action.action,token=action.toolkitQueueOperation};originalSet[action]=true end
 local current,generation,cancel,groupCancel=q.current,q.toolkitOperationGeneration,q.toolkitCancel,q.toolkitGroupCancel
 local resumeIntent,outcomeWait,stopIntent=q.toolkitResume,q.toolkitOutcomeWait,q.toolkitStopIntent
 local panel=T.ActionQueuePanel:new(-1000,-1000,460,640)
 panel.queue,panel.playerNum=q,state.player:getPlayerNum();panel:initialise();panel:addToUIManager()
 local entries=performanceEntries(q,panel)
 local function input(count,limits)
  return{case=case(),timer=preciseTiming and'System.nanoTime'or'getTimestampMs',units='ms',coarse=not preciseTiming,
   clockEvidence=preciseTiming and performanceClockInfo or nil,queueEnabled=not native,queueCount=count,warmup=3,samples=20,limits=limits,metrics={},
   measurementScope='isolated-entrypoint-bank',completeEditMeasured=false,frameLoadMeasured=false,assessmentPolicy='correctness-work-complexity-and-impact',performanceAssessment='not-assessed',
   firstUseScope='first-sample-of-this-bank-not-cold-process',tailEstimate='20-samples-p95-order19-p99-sample-maximum',timerOverhead='included-not-subtracted'}
 end
 local function measure(result)
  for _,entry in ipairs(entries)do
   if liveProfile then assert(liveProfile.start(tostring(result.queueCount)..'/'..entry.name),'diagnostic profiler opt-in rejected')end
   local decisionSamples,firstAllowed,firstReason,firstMode,lastAllowed,lastReason,lastMode=0,nil,nil,nil,nil,nil,nil
   local stable=true;local isDecision=entry.name~='panelUpdate'
   local function observe(decision)
    if not isDecision then return end
    assert(type(decision)=='table','read-only decision missing')
    local reason,mode=decision.reason,decision.mode
    assert(reason==nil or type(reason)=='string','nonscalar decision reason')
    assert(mode==nil or type(mode)=='string','nonscalar decision mode')
    local allowed
    if entry.kind=='authoritative'then allowed=decision.allowed;assert(type(allowed)=='boolean','authoritative allowed missing')
    else allowed=reason==nil end
    assert(allowed==(reason==nil),'decision permission/reason inconsistent')
    reason,mode=reason or false,mode or false
    if decisionSamples==0 then firstAllowed,firstReason,firstMode=allowed,reason,mode
    elseif firstAllowed~=allowed or firstReason~=reason or firstMode~=mode then stable=false end
    decisionSamples=decisionSamples+1;lastAllowed,lastReason,lastMode=allowed,reason,mode
   end
   local function sample()
    local started=timingNow();local decision=entry.call();local elapsed=timingNow()-started
    assert(elapsed>=0,'benchmark wall clock moved backwards')
    -- Scalar comparison is outside the timed call; authority snapshots and
    -- execution descriptors never survive this local observation.
    observe(decision);return elapsed
   end
   local row={name=entry.name,kind=entry.kind,firstUseMs=sample(),rawMs={},
    workScope=entry.name=='panelUpdate'and'panel-update-only'or entry.kind=='authoritative'and'policy-decision-call'or'policy-preview-call'}
   for i=1,result.warmup do observe(entry.call())end
   for i=1,result.samples do row.rawMs[i]=sample()end
   if liveProfile then
    row.sourceProfile=liveProfile.stop();row.sourceProfile.entrypointCalls=1+result.warmup+result.samples
    row.sourceProfile.scope=result.queueCount==32 and'probe32'or'natural'
   end
   row.decisionSamples=decisionSamples;row.decisionStable=stable
   if isDecision then
    row.firstDecision={allowed=firstAllowed,reason=firstReason,mode=firstMode}
    row.lastDecision={allowed=lastAllowed,reason=lastReason,mode=lastMode}
    row.decisionClass=not stable and'unstable'or firstAllowed and'allowed'or'denied'
   else row.firstDecision=false;row.lastDecision=false;row.decisionClass='not-decision'end
   local sorted={};for i,value in ipairs(row.rawMs)do sorted[i]=value end;table.sort(sorted)
   row.p95Ms=sorted[math.ceil(#sorted*.95)];row.p99Ms=sorted[math.ceil(#sorted*.99)]
   result.metrics[#result.metrics+1]=row
  end
  result.pathClass=native and'nativeoff-denial-baseline'or'toolkit-observed-decisions'
  result.authorityAllowed=true
  for index,metric in ipairs(result.metrics)do
   if index<=2 and(metric.decisionClass~='allowed'or not metric.decisionStable)then result.authorityAllowed=false end
  end
  result.diagnosticProfile=liveProfile~=nil
  -- Useful raw measurements do not accept or reject a design. Cost needs a
  -- separate assessment of equivalent work, scaling and actual runtime impact.
  result.positiveTimingClaim=false
 end
 local private,privateSet={},{}
 local ok,problem=pcall(function()
  assert(#actions<=32,'fixture exceeds the supported32-member probe')
  performance=input(#actions,'First-use is first fixture call, not process-cold. Tiny real producer queue only; preview excludes hover cache/rendering; no baseline regression, weaker-client or Host contention qualification.')
  measure(performance)
  local probe=input(32,'Synchronous temporary constructor-input probe only, not32-step gameplay. No native enqueue, validity/start/effects or retention-intent publication; not128-borrowing or Host-contention qualification.')
  probe.source='fixture-temporary-native-constructors';probe.originalQueueCount=#actions
  probe.constructor='ISRadioAction.new';probe.nativeDuration=30;probe.nativeConstructorProof=Proof.closure(radioConstructor,'ISRadioAction.lua');probe.temporary={}
  assert(probe.nativeConstructorProof,'temporary constructor source changed')
  for index=#actions+1,32 do
   assert(ISRadioAction==radioClass and radioClass.new==radioConstructor,'native constructor binding changed')
   local action=radioConstructor(radioClass,'SetVolume',state.player,state.tv,.25)
   assert(not originalSet[action]and not privateSet[action],'constructor reused an existing action table');privateSet[action]=true
   assert(action.Type=='ISRadioAction'and action.character==state.player and action.device==state.tv and action.deviceData==state.data
    and action.mode=='SetVolume'and action.secondaryItem==.25 and action.maxTime==30 and not action.action and not action.started,'temporary native constructor changed')
   -- These private grouping tokens are diagnostic metadata only. Do not call
   -- Operations.run/add/enqueued or publish an execution/retention capability.
   action.toolkitQueueOperation={};private[#private+1]=action;list[index]=action
   probe.temporary[#probe.temporary+1]={actionRef=ref(action),type=action.Type,mode=action.mode,duration=action.maxTime,
    nativeRef=false,started=false,unexecuted=true,intentPublished=false}
  end
  measure(probe);performance.probe32=probe
  if config.options and config.options.priority_lifetime then
   assert(ISRadioAction==radioClass and radioClass.new==radioConstructor,'priority constructor binding changed')
   local power=radioConstructor(radioClass,'ToggleOnOff',state.player,state.tv)
   assert(not originalSet[power]and not privateSet[power]and power.maxTime==30 and power.secondaryItem==nil,
    'priority requires a distinct native power button action')
   power.toolkitQueueOperation={}
   placementSetup.lifetime=require('QueueBookPriorityLifetime').observe(T,q,private,power,volume,timingNow)
  end
 end)
 if liveProfile and liveProfile.active then liveProfile.stop()end
 -- This suffix is never handed to a native queue tick: restore synchronously,
 -- even if construction/inspection/projection failed, without replacing tables.
 local unexecuted=true
 for _,action in ipairs(private)do if action.action or action.started then unexecuted=false end end
 for index=#actions+1,32 do list[index]=nil end
 panel:removeFromUIManager()
 assert(q.queue==list and q.current==current and q.toolkitOperationGeneration==generation and q.toolkitCancel==cancel and q.toolkitGroupCancel==groupCancel
  and q.toolkitResume==resumeIntent and q.toolkitOutcomeWait==outcomeWait and q.toolkitStopIntent==stopIntent and #list==#actions,'profiling changed queue ownership/intent')
 for i,entry in ipairs(actions)do assert(list[i]==entry.action and entry.action.action==entry.native and entry.action.toolkitQueueOperation==entry.token,'profiling changed an original action/native/operation')end
 assert(unexecuted,'temporary constructor acquired a native execution')
 assert(ISRadioAction==radioClass and radioClass.new==radioConstructor,'profiling changed native constructor identity')
 assert(F.same(before,F.snapshot(state)),'profiling changed item/equipment/page effects')
 assert(ok,tostring(problem))
 performance.readOnly=true;performance.probe32.readOnly=true
 performance.probe32.restored=true;performance.probe32.queueIdentityUnchanged=true;performance.probe32.originalStateUnchanged=true
 raw('PERFORMANCE',performance)
end
local function atBoundary()
 local record=tracks[front]
 if placementSetup.frames then
  local receipt=placementSetup.frames()
  if not receipt then return end
  placementSetup.frames=nil
  receipt.case=case()
  raw('PANEL_FRAMES',receipt)
  placementSetup.sampled=true
 end
 if queue().current~=front or not record.started or not record.progress then return end
 local actual=F.snapshot(state)
 if actual.books.front.pages<=ids.front.initial or actual.books.front.pages>=ids.front.total then return end
 if config.options.panel_frames and not placementSetup.sampled then
  placementSetup.frames=require('QueueBookPanelFrames').start(T,queue(),state.player,front,volume,equip,timingNow,config.options.panel_costs)
  return
 end
 local preview
 if not native and control()=='return-child-cancel'then
  local target
  for _,action in ipairs(queue().queue)do
   if role(action)=='return'and action.toolkitQueueOperation==front.toolkitQueueOperation then assert(not target,'ambiguous native pending return');target=action end
  end
  assert(target,'native optional return missing before first preview')
  preview={action=target,native=F.captureReturnPreview(target),identity=F.waiverIdentity(state,target),at=now()}
 end
 if config.options.equipment_loan_profile==true then
  local equipmentProfile=require 'QueueBookEquipmentProfile'
  local receipt=equipmentProfile.run({case=case(),kind=config.kind,mode=config.mode,native=native,toolkit=T,queue=queue(),
   front=front,equip=equip,state=state,ids=ids,tracks=tracks,track=register,fixture=F,ref=ref,
   equipProducer=equipProducer,readProducer=readProducer})
  raw('EQUIPMENT_PROFILE',receipt)
 end
 nativeBindingAtBoundary()
 if activeEditEnabled and(control()=='header-cancel'and not case():find('-capacity-lost',1,true)and not case():find('-favorite',1,true)or deviceOnly())then
  local earned=false
  for _,row in ipairs(records)do if row.role=='pickup'and row.performedAt then earned=true end end
  activeEditReceipt=editObservation.run({toolkit=T,queue=queue(),front=front,state=state,fixture=F,ids=ids,
   case=case(),kind=config.kind,mode=config.mode,native=native,control=control(),clock=timingNow,precise=preciseTiming,pickupEarned=earned,
   volume=volume,deviceOnly=deviceOnly(),spatialIdentity=(deviceOnly()or config.kind=='sp'and not native)and F.spatialIdentity(state)or nil})
  raw('ACTIVE_EDIT_OBSERVATION',activeEditReceipt)
  assert(activeEditReceipt.passed or activeEditReceipt.failure=='virtual-return-effect-unavailable'
   or activeEditReceipt.failure=='native-alias-facts-unavailable',
   'active edit native return-effect observation failed: '..tostring(activeEditReceipt.failure))
 end
 if not coldGesture then performanceAtBoundary()end
 if preview then assert(F.returnPreviewUnchanged(preview.action,preview.native),'read-only performance/preview changed native return item/group')end
 restorationSample('boundary')
 -- A paid native page leaves one unread page: a precise stop/resume checkpoint.
 oldNative=front.action
 boundary={case=case(),at=now(),before=actual,reader=ref(front),native=ref(oldNative),token=tokenID(front.toolkitQueueOperation),
  nativeCheckpoint={finished=oldNative:finished(),forceComplete=oldNative:isForceComplete()},
  delta=front:getJobDelta(),tailRetained=queue():indexOf(tail)~=-1,volumePending=not volume.action,equipPending=equip~=nil and not equip.action,requested=not native,drained=false,queue=queueEvidence()}
 assert(boundary.tailRetained and boundary.volumePending and(deviceOnly()and equip==nil or boundary.equipPending),'independent work started before reader edit boundary')
 if native then
  boundary.ui=false;raw('BOUNDARY',boundary)
  if capacityLost()then capacityRequestedAt=now();request('CapacityLost')end
  phase='drain';return
 end
 boundary.ui=realGesture(preview);raw('BOUNDARY',boundary)
 if not boundary.ui.accepted then resetFailure('real panel control denied: '..tostring(boundary.ui.decision.reason));return end
 assert(queue():indexOf(tail)~=-1,'real UI edit discarded independent tail')
 if capacityLost()then capacityRequestedAt=now();request('CapacityLost')end
 phase='drain'
end
local function keepBlocked()
 local execution=assert(T.ActionQueueExecution,'execution failure API missing')
 local info=execution.blockedReturnInfo(state.player);if not info or info.count==0 then return false end
 local entries=execution.blockedReturns(state.player);local entry
 for _,value in ipairs(entries)do if value.itemId==ids.front.id and value.itemType==ids.front.type then assert(not entry,'duplicate exact failed return');entry=value end end
 if not entry then return false end
 blockedEvidence=entry
 restorationSample('blocked')
 if favoriteUnmoved()then assert(entry.reason=='unmoved','favorite refusal must be actual native no-effect, not an unrelated admission failure')end
 assert(entry.state=='blocked'and(entry.reason=='admission'or entry.reason=='server'or entry.reason=='unmoved'),'failed return has no live blocked state')
 T.ActionQueuePanel.refresh()
 local windows=UIManager.getUI();local panel
 for i=0,windows:size()-1 do local element=windows:get(i);local view=element and element.getTable and element:getTable()
  if type(view)=='table'and getmetatable(view)==T.ActionQueuePanel and view.queue==queue()and view:getIsVisible()then panel=view;break end
 end
 local function rejectedFooter(reason)
  failureUI={case=case(),id=entry.id,itemId=entry.itemId,visible=false,reason=reason,at=now()}
  raw('BLOCKED_RETURN',{case=case(),entry=entry});raw('FAILURE_UI',failureUI)
  assert(execution.keepReturn(state.player,entry.id),'failed fixture footer could not safely clean its owned debt')
  resetFailure(reason);return false
 end
 if not panel then return rejectedFooter('idle failed return did not retain its actual queue window')end
 panel:update()
 if not panel.keepReturnButton or not panel.keepReturnButton:getIsVisible()then return rejectedFooter('actual failed-return footer missing')end
 for i=1,info.count do
  local selected=panel.returnEntries and panel.returnEntries[panel.returnIndex or 1]
  if selected and selected.id==entry.id then break end
  panel:nextFailedReturn()
 end
 local selected=assert(panel.returnEntries[panel.returnIndex or 1]);assert(selected.id==entry.id,'footer selected the wrong obligation')
 local button=panel.keepReturnButton
 failureUI={case=case(),source='ActionQueuePanel.KeepReturn',input='programmatic-press-callback',id=entry.id,itemId=entry.itemId,revision=info.revision,count=info.count,
  visible=panel:getIsVisible()and button:getIsVisible(),idle=empty(),bookRoot=F.snapshot(state).books.front.container=='root',at=now()}
 button:onMouseDown(1,1);failureUI.pressCaptured=button.returnId==entry.id
 panel:keepFailedReturn(button)
 local after=execution.blockedReturnInfo(state.player)
 failureUI.cleared=not after or after.count==0;failureUI.bookRetained=F.snapshot(state).books.front.container=='root'
 if not(failureUI.pressCaptured and failureUI.cleared and failureUI.bookRetained)then return rejectedFooter('actual Keep footer did not waive only the exact optional return')end
 raw('BLOCKED_RETURN',{case=case(),entry=blockedEvidence});raw('FAILURE_UI',failureUI);return true
end
function placementSetup.complete()
 if gestureLifetime and failures==0 then
  raw('GESTURE_LIFETIME',gestureLifetime.finish(assert(placementSetup.gesture),queue()))
  placementSetup.gesture=nil
 end
 emit({event='complete',cases=config.cases,performed=#config.cases,skipped=0,failed=failures});raw('COMPLETE',{cases=config.cases,failed=failures});done=true
 if failures>0 then print('[QUEUE_TEST] FAIL book-controls '..failures..' failed cases across complete bank')end
end
local function finish()
 restorationSample('final')
 local actual=F.snapshot(state)
 if requestsEnabled then for action,record in pairs(tracks)do requestSample(action,record,'terminal')end end
 assert(not state.replicaGap,'unresolved exact transfer replica gap at final verification')
 if not failure and performance then
  for _,result in ipairs({performance,performance.probe32})do for _,metric in ipairs(result.metrics)do
   if not metric.decisionStable then failure='unstable read-only decision: '..result.queueCount..'/'..metric.name;break end end end
 end
 if not failure then
  local expected=F.expected(state,boundary,native,nativeReturns)
  if not F.same(actual,expected)or not F.same(authorityFinal,expected)then failure='native final effect/inventory/Pen intent differs from exact requested result' end
 end
 if not failure and not native and performance and not performance.probe32.authorityAllowed then failure='Toolkit32 intended edit denied'end
 if not failure and activeEditReceipt and not activeEditReceipt.passed then failure='active edit observation: '..activeEditReceipt.failure end
 local passed=not failure
 local row={event='case',id=case(),status=passed and'passed'or'failed',reason=failure or false,ids=ids,clientPlacement=placementSetup.proof,baseline=baseline,authorityBaseline=authorityBaseline,
  boundary=boundary,records=records,starts=starts,resume=resume or false,tailSnapshot=tailSnapshot or false,volumeSnapshot=volumeSnapshot or false,equipSnapshot=equipSnapshot or false,
  client=actual,server=authorityFinal,restoration=restorationEvidence or false,performance=performance or false,activeEditObservation=activeEditReceipt or false,replicaGaps=replicaGaps or{},finishedAt=now(),tickSpacingMs=tickSpacing or {},capacity=capacityReceipt or false,nativeDebtAbsent=nativeDebtAbsent,blockedReturn=blockedEvidence or false,failureUI=failureUI or false,nativeMethodsUnchanged=true,reset=draining and{entrypoint='ISTimedActionQueue.clear',drained=true,at=draining.at}or false}
 if failedReturnExpected()then row.returnSucceeded=false end
 if placementSetup.lifetime then
  local lifetime=require('QueueBookPriorityLifetime').finish(placementSetup.lifetime,queue())
  lifetime.case=case()
  raw('PRIORITY_LIFETIME',lifetime)
  placementSetup.lifetime=nil
 end
 emit(row);if not passed then failures=failures+1 end
 if not isClient()then previous=state end
 local completedPlayer,completedPen,completedEquip=state.player,state.pen,equip~=nil
 state,ids,front,tail,volume,equip,window,oldNative,authorityBaseline,authorityFinal=nil,nil,nil,nil,nil,nil,nil,nil,nil,nil
 placementSetup.state,placementSetup.target,placementSetup.proof=nil,nil,nil
 index=index+1;phase='between-cases';since=now()
 if case()and completedEquip then
  -- Clear the completed explicit equip through the real native producer before
  -- authority seeds the next empty-hands baseline. No replica hand repair.
  raw('BETWEEN_CASE_UNEQUIP',{item=completedPen:getID(),producer='ISInventoryPaneContextMenu.onUnEquip',at=now()})
  ISInventoryPaneContextMenu.onUnEquip({completedPen},completedPlayer:getPlayerNum())
 end
 if not case()then
  if gestureLifetime and failures==0 then
   -- The observation maps use actions and tokens as keys. Drop fixture roots
   -- after emitting the result and let this callback unwind before sampling.
   tracks,tokens,transferEpisode,draining,previous=nil,{},nil,nil,nil
   records,starts,boundary,resume,baseline,tailSnapshot,equipSnapshot,volumeSnapshot=nil,nil,nil,nil,nil,nil,nil,nil
   phase='gesture-drain'
  else placementSetup.complete()end
 end
end
require('QueuePreflight').onGameStart(Events,function()entered=true;since=now()end)
require('QueuePreflight').onTick(Events,function()
 if not entered or done then return end
 local ok,problem=pcall(function()
  local player=getPlayer();if not isIngameState()or not player or not player:getCurrentSquare()then return end
  if not ready then
   if isClient()~=(config.kind=='mp')or isClient()and player:getUsername()~='client1'then return end
   assert(T.ActionQueueOperations.installVolumeProducer(),'source-bound native RWM producer unavailable');producer,readProducer,volumeProducer,equipProducer=ISInventoryPaneContextMenu.onLiteratureItems,ISInventoryPaneContextMenu.readItem,RWMVolume.onVolumeChange,ISInventoryPaneContextMenu.equipWeapon
   PZAPI.ModOptions:getOptions('PZSurvivorToolkit'):getOption('ActionQueue'):setValue(not native)
   getCore():setOptionPauseOnFocusloss(false);getCore():setOptionAutoDrink(false);player:setAutoDrink(false)
   if requestsEnabled then
    requestSettlement=T.ActionQueueSettlement;nativeRequestState=requestSettlement and requestSettlement.nativeRequestState
    assert(type(nativeRequestState)=='function'and Proof.closure(nativeRequestState,'ActionQueueSettlement.lua'),
     'source-owned native request diagnostic API missing')
    requestModule=T.ActionQueueTransferRequests;requestPending=requestModule and requestModule.pending;requestObserver=requestModule and requestModule.observe
    assert(type(requestModule)=='table'and getmetatable(requestModule)==nil and type(requestPending)=='table'and getmetatable(requestPending)==nil
     and type(requestObserver)=='function'and Proof.closure(requestObserver,'ActionQueueTransferRequests.lua'),
     'source-owned native request watch diagnostic missing')
   end
   -- Rejection can arrive and its byte be removed inside one native stop,
   -- between ticks. The pre-removal probe is independent of request diagnostics.
   if requestsEnabled or config.kind=='mp'then
    requestPolicy=T.ActionQueuePolicy;nativeStopMatcher=requestPolicy and requestPolicy.matchesNative
    assert(type(requestPolicy)=='table'and getmetatable(requestPolicy)==nil and type(nativeStopMatcher)=='function'
     and Proof.closure(nativeStopMatcher,'ActionQueuePolicy.lua'),'source-owned native transfer matcher missing')
   end
   assert(T.ActionQueueLifecycle.registerObserver('fixture.book-controls',{started=register,begin=lifecycleBegin,finish=lifecycleFinish}),'read-only native observer missing')
   if preciseTiming then
    local info=bookControlsTimingClockInfo
    assert(type(bookControlsMonotonicMs)=='function'and type(info)=='table'and getmetatable(info)==nil
     and info.schema==1 and info.timer=='System.nanoTime'and info.units=='ms'and info.monotonic==true and info.relativeOrigin==true
     and info.source=='disposable-jvm-probe'and info.nativeClock==true
     and info.functionClass=='net.alexredby.bookcontrolsprobe.Main$MonotonicClock','native monotonic clock evidence missing')
    performanceClock=bookControlsMonotonicMs
    performanceClockInfo={schema=info.schema,timer=info.timer,units=info.units,monotonic=info.monotonic,relativeOrigin=info.relativeOrigin,
     source=info.source,functionClass=info.functionClass,nativeClock=info.nativeClock}
    timingNow()
   end
   if config.options.equipment_loan_profile==true then
    assert(type(bookControlsEquipmentTrace)=='function'and type(bookControlsEquipmentSample)=='function','live equipment observer missing')
   end
   if config.options.native_binding_probe==true then
    assert(type(bookControlsBindingProbe)=='function','disposable native checker probe missing')
   end
   local bindings=bookControlsNativeBindings
   if config.options and config.options.require_native_bindings==true then
    assert(type(bindings)=='table','native binding observations unavailable')
    -- Count only the live transfer chain. The fridge installer still has a
    -- compiled prototype, but is absent from the selected callbacks.
    local mods,compat=getActivatedMods(),T.ActionQueueCompat
    bindings.betterContainers=mods:contains('EURY_CONTAINERS') and compat.isInstalled('EURY_CONTAINERS')
    bindings.cartTransfers=mods:contains('SaucedCarts') and compat.isInstalled('SaucedCartsTransfers')
    bindings.legacyFridge=mods:contains('NicksTurnOffFridges') or TurnOffFridges~=nil or compat.isInstalled('NicksTurnOffFridges')
    raw('NATIVE_BINDINGS',bindings)
    assert(bindings.betterContainers==true and bindings.cartTransfers==true and bindings.legacyFridge==false
     and bindings.readOnly==true and bindings.compatFactories==1 and bindings.cartFactories==1
     and bindings.canonicalPairs==true and bindings.plainEnvironment==true and bindings.debugDisabled==true and not bindings.error,
     'native binding-loop source/environment evidence missing')
    if config.options.require_extended_native_bindings==true then
     assert(bindings.policyFactories==2 and bindings.radioFactories==1 and bindings.canonicalIpairs==true and bindings.canonicalGetmetatable==true,
      'extended native binding-loop source/environment evidence missing')
    end
   end
   ready=true;emit({event='setup',cases=config.cases,queueEnabled=not native,nativeDurations=true,sourceBound=true,authorityEquipment=true,
    nativeRequestsObserved=requestsEnabled or nil,nativeBindings=bindings or false,timingClock=performanceClockInfo or false,
    activeEditObserved=activeEditEnabled or nil})
  end
  local elapsed=now()-since
  if placementSetup.frames then assert(elapsed<120000,'panel sample timed out')end
  if elapsed>180000 and(phase=='boundary'or phase=='drain')then resetFailure('native functional timeout '..phase);since=now()
  else assert(elapsed<200000,'book controls setup/identity/drain timeout '..tostring(case())..' '..phase)end
  if state and tracks then
   local tick=now();if lastTick and #tickSpacing<60 then assert(tick>=lastTick,"fixture tick clock moved backwards");tickSpacing[#tickSpacing+1]=tick-lastTick end;lastTick=tick
   if not observe()then return end
  end
  if phase=='gesture-drain'then
   assert(empty(),'queue changed before gesture lifetime sample')
   if elapsed<500 then return end
   placementSetup.complete()
  elseif phase=='between-cases'then if empty()then phase='prepare'end
  elseif phase=='prepare'then
   assert(empty(),'fresh case requires drained native queue');tracks=nil
   placementSetup.target=placementSetup.helper.choose(player);placementSetup.state=placementSetup.helper.begin(player,placementSetup.target);phase='placement'
  elseif phase=='placement'then
   placementSetup.proof=placementSetup.helper.poll(placementSetup.state);if not placementSetup.proof then return end
   assert(placementSetup.helper.at(player,placementSetup.target),'book placement changed before preparation')
   raw('CLIENT_PLACEMENT',{case=case(),proof=placementSetup.proof});phase='prepared';request('Prepare')
  elseif phase=='prepared'and ids then
   if not state then state=F.resolve(player,ids);if not state then return end end
   if player:isPlayerMoving()or player:tooDarkToRead()then return end
   phase='baseline';request('Baseline')
  elseif phase=='baseline'and authorityBaseline then enqueue()
  elseif phase=='boundary'then atBoundary()
  elseif phase=='reset-drain'then
   if not empty()then return end
   for _,value in ipairs(draining.natives)do assert(not player:getCharacterActions():contains(value),'failed-case native allocation escaped reset')end
   phase='verify';request('Verify')
  elseif phase=='drain'then
   if not empty()then quiet=nil;return end
   quiet=quiet or now();if now()-quiet<1500 then return end
   if capacityLost()and not capacityReceipt then return end
   if failedReturnExpected()then
    if not native and not failureUI and not keepBlocked()then return end
    if native then
     local execution=T.ActionQueueExecution;local info=execution and execution.blockedReturnInfo(state.player)
     nativeDebtAbsent=not info or info.count==0
     assert(nativeDebtAbsent,'queue-off control acquired an execution return obligation')
    end
   end
   phase='verify';request('Verify')
  elseif phase=='verify'and authorityFinal then finish()end
 end)
 if not ok then
  if coldGesture then coldGesture.restore();coldGesture=nil end
  if placementSetup.frames then pcall(placementSetup.frames,true);placementSetup.frames=nil end
  emit({event='fatal',id=case(),status='failed',reason=tostring(problem),phase=phase,ids=ids or false,records=records or{}})
  print('[QUEUE_TEST] FAIL book-controls setup/identity '..tostring(problem));done=true
 end
end)
