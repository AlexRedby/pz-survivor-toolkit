require 'PZSurvivorToolkit/ActionQueuePanel'
require 'ISUI/ISFitnessUI'
require 'Definitions/FitnessExercises'
require 'TimedActions/ISFitnessAction'
local F=require 'QueueFitnessFixture'
local Settlement=require 'PZSurvivorToolkit/ActionQueueSettlement'
local O=require 'QueueFitnessObservation'
local JSON=require 'QueueHealthEvents'
local config=require 'QueueTestSelection'
local native=config.mode=='native'
local T=PZSurvivorToolkit
if config.options and config.options.fitness_competing_worn_choice then assert(require('QueueFitnessWornChoice').installClient())end
local API,Ops=T.ActionQueue,T.ActionQueueOperations
local state,authority,previous,ids,receipt,mutation,command,ui,front,tail,requests,seen,ack,progressSeen,menuGate
local started,done,phase,index,failed,since,quiet,idle=false,false,'prepare',1,0,0,nil,0
local peerCase,peerBook,peerComplete,actor,stopReached,returnSeen,recoverySeen,recoveryActions
local ready,setupSince,preparedInitialized,prepareLogged=false,0,false,nil
local peersReady,peersReceipt,isolationAuthority,isolationFinalAuthority=false,nil,nil,nil
local peerSpec,compState,compGranted,compReported,compReady,competitionReady
local observeSettled,recoveryProofs
local function negativeCase(id)return id=='storage-walk-away'or id=='storage-peer-pickup'end
local function negative()return require 'QueueFitnessStorageNegative'end
local function case()return config.cases[index]end
local function minutes()
 if case()=='late-exhaustion'then return config.kind=='mp'and 60 or 30 end
 return (case()=='burpees-30'or case()=='squats-30')and 30 or 10
end
local function multiCase(id)return id=='multi-storage'or id=='multi-storage-closed'end
local function exerciseForCase(id)return (id=='burpees-30'or id=='late-exhaustion')and 'burpees'or (id=='missing-dumbbell'or F.borrowedCase(id)or multiCase(id))and 'bicepscurl'or 'squats'end
local function immediate(id)return id=='empty'or id=='empty-restore'or id=='active-cancel'or id=='get-up-cancel'or id=='burpees-30'or id=='squats-30'or id=='late-exhaustion'or F.restorationCase(id)or multiCase(id)or negativeCase(id)end
local function queue()return ISTimedActionQueue.getTimedActionQueue(getPlayer())end
local function empty()return #queue().queue==0 and not getPlayer():hasTimedActions()end
-- Retain the exact workout after it stops being the head. Native removal and
-- queue continuation are independent gates and share this first deadline sample.
local function sampleDurationStop(action)
 if not command or not action or not seen[action]
  or action.Type~='ISFitnessAction'then return end
 local sample=stopReached[action]
 if not sample then
  local progress=T.ActionQueueFitness.timing(action)
  if not progress or not progress.stopMS then return end
  sample={workoutStartMS=progress.startMS,workoutEndMS=progress.endMS,
   stopNativeClock=progress.stopMS,reachedNativeClock=progress.stopMS,reachedTimestampMilliseconds=progress.stopTimestampMS}
  stopReached[action]=sample
  command.durationStops=command.durationStops or {}
  command.durationStops[#command.durationStops+1]={startMS=progress.startMS,endMS=progress.endMS,
   stopMS=progress.stopMS,confirmed=progress.confirmed}
 end
 if (case()=='burpees-30'or case()=='squats-30'or case()=='late-exhaustion')and command.durationStopDelayMilliseconds==nil and not action.character:getCharacterActions():contains(action.action)then
  command.durationStopDelayMilliseconds=getTimestampMs()-sample.reachedTimestampMilliseconds
 end
 return sample
end
local function observeDurationContinuation(nextAction)
 if command and type(seen)=='table'then
  for action in pairs(seen)do sampleDurationStop(action)end
 end
 if (case()~='burpees-30'and case()~='squats-30'and case()~='late-exhaustion')or not command or not state or command.durationContinuation
  or not nextAction or nextAction.Type~='ISReadABook'or getmetatable(nextAction)~=ISReadABook
  or nextAction.character~=state.player or not nextAction.item
  or nextAction.item:getID()~=state.ids.items.tail or nextAction.item:getFullType()~='Base.BookFirstAid1'then return end
 for action in pairs(seen)do
  local sample=sampleDurationStop(action)
  if sample then
   local record=ack[action]
   local terminal=isClient()and record and T.ActionQueueAcknowledgements.observe(action,record)or not isClient()and 'singleplayer'
   command.durationContinuation={workoutStartMS=sample.workoutStartMS,workoutEndMS=sample.workoutEndMS,
    reachedNativeClock=sample.reachedNativeClock,stopNativeClock=sample.stopNativeClock,reachedTimestampMilliseconds=sample.reachedTimestampMilliseconds,
    continuationNativeClock=sample.stopNativeClock,continuationTimestampMilliseconds=getTimestampMs(),
    delayMilliseconds=getTimestampMs()-sample.reachedTimestampMilliseconds,tailId=nextAction.item:getID(),
    callback='ISBaseTimedAction.begin',nativeAbsent=not action.character:getCharacterActions():contains(action.action),
    terminalState=terminal or false,token=record and record.token or false}
  end
 end
end
-- The shared native begin boundary runs before native actions allocate/start,
-- including queue-disabled mode. Observation changes no callback or queue work.
assert(T.ActionQueueLifecycle.registerObserver('fitness-independent-tail',{started=function(action)
 if state and state.ids and state.ids.wornChoice then require('QueueFitnessWornChoice').start(state,action,command)end
 if state and state.ids.negativeStorage then negative().begin(state,action,'start')end
 if compState then require('QueueFitnessCompetition').begin(compState,action,'start')end
 observeDurationContinuation(action)
 if state and state.isolation and state.isolation.status=='started'then F.isolationStarted(state,action);return end
 if command and state and multiCase(case())then
  local witness=F.multiStart(state,action)
  if witness then command.multiStarts[#command.multiStarts+1]=witness end
  if action.Type=='ISReadABook'and action.character==state.player and action.item
   and action.item:getID()==state.ids.items.tail then
   command.multiBeforeTail={callback='ISBaseTimedAction.begin',nativeClock=O.durationClock(),frameNo=getWorld():getFrameNo(),snapshot=F.multiSnapshot(state),inventory=F.inventory(state.player)}
  end
 end
 if command and state and negativeCase(case())and action.Type=='ISReadABook'and action.item and action.item:getID()==state.ids.items.tail then
  command.negativeBeforeTail=negative().snapshot(state.player,state.ids.negativeStorage)
  if case()=='storage-walk-away'then
   if command.freshReader then
    assert(not command.freshReader.begin and getmetatable(action)==ISReadABook and action.minutesPerPage==2,'fresh native reader differs or repeated')
    command.freshReader.begin={callback='ISBaseTimedAction.begin',id=action.item:getID(),kind=action.item:getFullType(),
     snapshot=command.negativeBeforeTail,timestampMS=getTimestampMs()}
   else command.oldTailStarted=true end
  end
 end
 if command and state and case()=='get-up-cancel'and action==tail then
  assert(command.getUpCancel and not command.getUpTail and getmetatable(action)==ISReadABook
   and action.character==state.player and action.item:getID()==state.ids.items.tail,
   'reader started without a single get-up cancellation')
  for _,member in ipairs(queue().queue)do
   assert(member.toolkitQueueOperation~=state.getUpToken,'reader started before the cancelled Fitness group retired')
  end
  command.getUpTail={id=action.item:getID(),independent=true,sitting=action.character:isSitting()}
  command.beforeTail={inventory=F.inventory(action.character),callback='ISBaseTimedAction.begin'}
 end
 if not command or not state or not F.borrowedCase(case())then return end
 if action.Type=='ISEquipWeaponAction'and getmetatable(action)==ISEquipWeaponAction and action.character==state.player
  and action.item and action.item:getID()==state.ids.items.dumbbell and action.item:getFullType()=='Base.DumbBell'then
  command.propEquipObserved=true
 end
 local returned=F.observeReturnStart(state,action,returnSeen)
 if returned then
  command.returnCount=command.returnCount+1;returned.ordinal=command.returnCount
  command.returnStarts[#command.returnStarts+1]=returned
 end
 local recovered=F.observeRecoveryStart(state,action,recoverySeen)
 if recovered then
  recovered.ordinal=#command.recoveryStarts+1;command.recoveryStarts[#command.recoveryStarts+1]=recovered
  recoveryActions[#recoveryActions+1]=action
 end
 if action.Type=='ISReadABook'and action.item==state.items.tail and action.character==getPlayer()then
  if config.options and config.options.fitness_editor_toggles and config.options.fitness_editor_toggles[case()]=='off-pending-outcome'then
   assert(not command.receiptFaultTailAt,'pending outcome independent tail began twice');command.receiptFaultTailAt=getTimestampMs()
  end
  command.beforeTail={inventory=F.inventory(action.character),activation=F.activation(action.character),nativeClock=O.clock(),
   callback='ISBaseTimedAction.begin',storage=F.storage(action.character,state.ids.items.bag)}
 end
end,begin=function(action,phase)
 if state and state.ids.negativeStorage and negative().begin(state,action,phase)then return true end
 if compState and require('QueueFitnessCompetition').begin(compState,action,phase)then return true end
 if state and state.isolation and state.isolation.status=='started'then return F.isolationBegin(state,action,phase)end
 if command and state and action and action.Type=='ISFitnessAction' and action.character==state.player and phase=='stop' then
  if multiCase(case())then command.multiStopFrame=getWorld():getFrameNo()end
  if negativeCase(case())then command.negativeStop={callback='ISFitnessAction.stop',state=O.stopState(action),snapshot=negative().snapshot(state.player,state.ids.negativeStorage)}end
  command.nativeStopCalls=(command.nativeStopCalls or 0)+1
  if O.durationStop then O.durationStop(action,T.ActionQueueFitness.timing(action))end
  sampleDurationStop(action) -- Observe before native reset/pruning can retire this exact body.
  if case()=='late-exhaustion'then
   assert(not command.exhaustionStop,'duplicate local exhaustion stop')
   command.exhaustionStop={state=O.noteStop(action),timing=T.ActionQueueFitness.timing(action),timestampMilliseconds=getTimestampMs()}
  end
 end
 if command and state and multiCase(case())and action and action.character==state.player
  and (phase=='perform'or phase=='complete')and action.Type=='ISDropWorldItemAction'
  and getmetatable(action)==ISDropWorldItemAction and action.item then
  for _,ref in ipairs(state.ids.multiStorage.bags)do
   if action.item:getID()==ref.id and action.item:getFullType()==ref.kind then return true end
  end
 end
 -- Queue-disabled ActionCompletion dispatches finish only for an accepted observer.
 return command~=nil and state~=nil and F.borrowedCase(case())and action~=nil
  and (phase=='perform'or phase=='complete')and action.character==state.player
  and action.Type=='ISDropWorldItemAction'and getmetatable(action)==ISDropWorldItemAction and action.item~=nil
  and action.item:getID()==state.ids.items.bag and action.item:getFullType()=='Base.Bag_Schoolbag'
end,finish=function(action,phase,succeeded)
 if state and state.ids.negativeStorage then negative().finish(state,action,phase,succeeded)end
 if compState then require('QueueFitnessCompetition').finish(compState,action,phase,succeeded)end
 if state and state.isolation and state.isolation.status=='started'then F.isolationFinish(state,action,phase,succeeded);return end
 if command and state and action and action.Type=='ISFitnessAction' and action.character==state.player and phase=='stop' and succeeded then
  command.nativeStopReturns=(command.nativeStopReturns or 0)+1
 end
 if not isClient()and not isServer()and command and state and multiCase(case())and phase=='complete'
  and action.character==state.player and action.Type=='ISDropWorldItemAction'then O.multiDrop(action,'ISDropWorldItemAction.complete',succeeded==true)end
 if not isClient()and not isServer()and command and state and F.borrowedCase(case())
  and action.character==state.player and action.Type=='ISDropWorldItemAction'and getmetatable(action)==ISDropWorldItemAction
  and action.item and action.item:getID()==state.ids.items.bag and action.item:getFullType()=='Base.Bag_Schoolbag'and phase=='complete'then
  O.placements[#O.placements+1]=F.placement(action.character,state.ids.items.bag,'ISDropWorldItemAction.complete',succeeded==true)
 end
end,settled=function(action)if observeSettled then observeSettled(action)end end}),'fitness native reader boundary observer unavailable')
local function emit(row)
 row.suite,row.kind,row.mode,row.actor='fitness',config.kind,config.mode,actor;JSON.emit(row)
end
local function raw(marker,row)print('[FITNESS_TEST] '..marker..' '..JSON.encode(row))end
local diagnostics=require('QueueFitnessDiagnostics').install(config,{case=case,player=getPlayer,emit=raw,
 active=function()return actor=='client1'and state~=nil end})
local function nativeActiveCancel(action)
 assert(native and action==queue().current and action==queue().queue[1]and action.Type=='ISFitnessAction'
  and action.action and action:isStarted(),'native UI cancellation lost its actual current workout')
 local book=state.items.tail
 command.nativeActiveCancel={callback='ISFitnessUI:CANCEL',at=getTimestampMs(),nativeClock=O.durationClock(),
  actionRef=tostring(action),nativeRef=tostring(action.action),kind=action.Type,started=true,
  tailId=state.ids.items.tail,tailRetained=queue():indexOf(tail)~=-1,
  tailPages=state.player:getAlreadyReadPages(book:getFullType()),tailTotalPages=book:getNumberOfPages()}
end
local function editorToggle()
 return config.options and config.options.fitness_editor_toggles and config.options.fitness_editor_toggles[case()]
end
observeSettled=function(action)
 if native or not command or not state or not editorToggle()or not action
  or action.character~=state.player or queue().current~=action or queue().queue[1]~=action
  or action.Type~='ISInventoryTransferAction'or getmetatable(action)~=ISInventoryTransferAction
  or not action.item or not action.action or not Settlement.requiredStep(action)or not Settlement.drainingAction(action)then return end
 local role
 if recoverySeen[action]and action.item:getID()==state.ids.items.bag and action.item:getFullType()=='Base.Bag_Schoolbag'then role='carrier-recovery'
 elseif returnSeen[action]and action.item:getID()==state.ids.items.dumbbell and action.item:getFullType()=='Base.DumbBell'then role='borrowed-return'end
 if not role then return end
 local original,completed=Settlement.operationState(requests[1]),Settlement.operationState(action)
 if not original or not completed or Settlement.completionState(queue(),action)~='ready'then return end
 if role=='carrier-recovery'then
  local earned=0
  for _,step in ipairs(completed.steps)do
   if step.plannedTransfer and step.transferDirection=='pickup'and step.kind==action.Type
    and step.itemId==state.ids.items.bag and step.itemType=='Base.Bag_Schoolbag'
    and step.phase=='cleanup'and step.started and step.state=='earned'then earned=earned+1 end
  end
  if earned~=1 then return end
  recoveryProofs[action]=completed
 else
  if #original.borrowings~=1 or original.borrowings[1].id~=state.ids.items.dumbbell
   or original.borrowings[1].fullType~='Base.DumbBell'or original.borrowings[1].state~='completed'then return end
  command.settlement=original;command.confirmedReturn=true
 end
 local row={case=case(),ordinal=#command.settledLedgers+1,boundary='Lifecycle.settled',source='Settlement.operationState',
  at=getTimestampMs(),nativeClock=O.clock(),role=role,kind=action.Type,itemId=action.item:getID(),itemType=action.item:getFullType(),
  actionRef=tostring(action),currentRef=tostring(queue().current),nativeRef=tostring(action.action),
  token=tostring(action.toolkitQueueOperation),generation=queue().toolkitOperationGeneration or 0,
  requiredStep=true,drainingAction=true,completionState='ready',originalState=original,actionState=completed}
 command.settledLedgers[#command.settledLedgers+1]=row;raw('SETTLED_LEDGER',row)
end
local function editorBoundary(action,boundary)
 local q=queue()
 assert(q.current==action and q.queue[1]==action,'editor boundary lost exact current action')
 return {case=case(),boundary=boundary,at=getTimestampMs(),nativeClock=O.clock(),
  actionRef=tostring(action),currentRef=tostring(q.current),nativeRef=action.action and tostring(action.action)or false,
  kind=action.Type,itemId=action.item and action.item:getID()or false,itemType=action.item and action.item:getFullType()or false,
  token=action.toolkitQueueOperation and tostring(action.toolkitQueueOperation)or false,
  generation=q.toolkitOperationGeneration or 0,tailRef=tostring(tail),tailId=state.ids.items.tail,
  tailRetained=q:indexOf(tail)~=-1,requestRetained=q.toolkitGroupCancel~=nil,
  drainingAction=Settlement.drainingAction(action),requiredStep=Settlement.requiredStep(action)}
end
local function setEditor(value,witness)
 local entry=editorBoundary(queue().current,witness.boundary)
 entry.enabled=value;entry.generationBefore=entry.generation
 PZAPI.ModOptions:getOptions('PZSurvivorToolkit'):getOption('ActionQueue'):setValue(value)
 entry.generationAfter=queue().toolkitOperationGeneration or 0
 entry.tailRetained=queue():indexOf(tail)~=-1
 entry.requestRetained=queue().toolkitGroupCancel~=nil
 assert(T.Settings.actionQueue()==value and entry.tailRetained,'fitness editor transition lost independent tail')
 command.editorTransitions[#command.editorTransitions+1]=entry;raw('EDITOR_TRANSITION',entry)
end
-- A test-only retained genuine packet defines the pending window; no outcome is invented.
local function observePendingOutcome()
 if editorToggle()~='off-pending-outcome'then return end
 local action,record,nativeAction=diagnostics.pendingFault()
 if not action then return end
 assert(action.character==state.player and action.action==nativeAction,'pending receipt lost original native episode')
 local present=state.player:getCharacterActions():contains(nativeAction)
 if case()=='active-cancel-restore'and present then return end
 -- A paid drop is held in Java until its sealed Completed receipt; Done alone cannot remove it.
 if case()=='placement-cancel-restore'then assert(present,'pending completed placement lost its held native episode')end
 local q=queue();local retained=q:indexOf(tail)~=-1
 local unread=state.player:getAlreadyReadPages(state.items.tail:getFullType())<state.items.tail:getNumberOfPages()
 local sealed=false
 if not native then
  assert(command.editorCancelBoundary and q.current==action and q.queue[1]==action,
   'pending outcome no longer owns the canceled current action')
  sealed=T.ActionQueueAcknowledgements.capture(action)==record and T.ActionQueueAcknowledgements.state(action,record)=='started'
  assert(sealed and retained and unread,'pending outcome lost sealed Started receipt or independent unread tail')
  local boundary=editorBoundary(action,'pending-outcome')
  command.editorPendingBoundary=boundary;raw('EDITOR_PENDING',boundary);setEditor(false,boundary)
 end
 diagnostics.markPending({mode=config.mode,editorEnabled=T.Settings.actionQueue(),sealedStarted=sealed,
  tailRetained=retained,tailUnread=unread})
end
local function editorCleanup(current)
 if native or editorToggle()~='reenable-during-cleanup'or #command.editorTransitions~=1 then return end
 if current and queue().current==current and current.action and current:isStarted()
  and Settlement.requiredStep(current)and Settlement.drainingAction(current)then
  local witness=editorBoundary(current,'cleanup-current')
  command.editorCleanupBoundary=witness;raw('EDITOR_CLEANUP',witness);setEditor(true,witness)
 end
end
local function cancel(action,message)
 local accepted,reason=API.cancelOperation(queue(),action)
 if not accepted then
  local policy=T.ActionQueuePolicy;local decision=policy.evaluateCancel(queue(),action,true);local members={}
  for _,member in ipairs(queue().queue)do
   local contract,adapter=policy.inspect(member)
   members[#members+1]={kind=member.Type,stage=member.toolkitFitnessStage or false,adapter=adapter or false,
    managed=T.ActionQueueFitness.isManaged(member),cancelWaiting=contract and contract.cancelWaiting or false,
    cancelOperation=contract and contract.cancelOperation~=false or false,preparation=contract and contract.preparation or false,
    preparationFinish=contract and contract.preparationFinish or false,deferred=contract and contract.deferred or false,
    adding=member._isAddingActions==true,completeCallback=member.onCompleteFunc~=nil,
    completeCallbackSafe=member.onCompleteFunc==member.toolkitQueueSafeOnComplete}
  end
  raw('CANCEL_REJECTED',{case=case(),reason=reason or false,decisionReason=decision.reason or false,
   blocker=decision.blocker and decision.blocker.Type or false,first=decision.first or false,last=decision.last or false,
   current=action.Type,preparationCanFinish=policy.preparationCanFinish(action),members=members})
 end
 assert(accepted,message..' ('..tostring(reason)..')')
 if editorToggle()then
  local witness=editorBoundary(action,'accepted-cancel')
  assert(witness.requestRetained and witness.tailRetained,'editor disabled after accepted request was lost')
  command.editorCancelBoundary=witness;raw('EDITOR_CANCEL',witness)
  if editorToggle()~='off-pending-outcome'then setEditor(false,witness)end
 end
end
local function run(fn,...)
 if native then return fn(...)end
 return Ops.run(fn,...)
end
local function read(book)
 local before={};for _,action in ipairs(queue().queue)do before[action]=true end
 run(ISInventoryPaneContextMenu.onLiteratureItems,{book},getPlayer():getPlayerNum())
 local action
 for _,candidate in ipairs(queue().queue)do
  if not before[candidate]and candidate.Type=='ISReadABook'and candidate.item==book then
   assert(not action,'duplicate native fitness reader');action=candidate
  end
 end
 assert(action,'native fitness reader not queued')
 assert(action.Type=='ISReadABook'and action.item==book and action.minutesPerPage==2,'reader native duration differs')
 return action
end
local function finish()
 emit({event='complete',cases=config.cases,expected=#config.cases,performed=index-1,failed=failed,skipped=0})
 print('[FITNESS_TEST] COMPLETE');done=true
end
local function request(name)
 if isClient()then sendClientCommand('FitnessQueueTest',name,{case=case(),clientQuiescent=empty(),failedCaseRecorded=state and state.failedCaseRecorded==true,items=state and state.ids.items or nil,isolationPhase=state and state.isolation and 'after'or 'before'});return end
 if name=='Prepare'then
  authority=F.prepare(getPlayer(),case(),previous,config.options and config.options.fitness_restoration_provider=='native-returns',config.options and config.options.fitness_competing_worn_choice);previous=nil;ids=authority.ids;raw('PREPARED',ids)
 elseif name=='Mutate'then mutation=F.mutate(authority);raw('MUTATED',mutation)
 elseif name=='Verify'then receipt=F.receipt(authority);receipt.serverSettleMilliseconds=getTimestampMs()-quiet;raw('VERIFIED',receipt);authority.verified=true
 elseif name=='Next'then F.releaseEquipment(authority);previous=authority;authority=nil;phase='released'end
end
Events.OnServerCommand.Add(function(module,name,value)
 -- Sample before the next queue tick can prune a settled workout's private record.
 -- The peer's independent reader uses a boolean seen flag, not workout records.
 if command and type(seen)=='table'then
  for action in pairs(seen)do sampleDurationStop(action)end
 end
 if module~='FitnessQueueTest'then return end
 if name=='Failed'then
  if phase=='isolation-ready'or phase=='isolating'or phase=='isolation-verifying'then
   raw('ISOLATION_FAILED',{case=case(),actor='client1',mode='native',kind='mp',phase='failed',reason=tostring(value and value.error),failedCaseRecorded=true})
  end
  print('[QUEUE_TEST] FAIL fitness authority '..tostring(value and value.error))
  emit({event='error',id=case(),reason=tostring(value and value.error)});done=true;return
 end
 if name=='IsolationReady'then
  assert(value.case==case(),'native isolation authority case differs')
  if value.phase=='before'then isolationAuthority=value elseif value.phase=='after'then isolationFinalAuthority=value else error('native isolation authority phase differs')end
 elseif name=='Prepared'then ids=value elseif name=='Verified'then receipt=value elseif name=='Mutated'then mutation=value
 elseif name=='NativeRep'then
  if command and value.case==case()then command.authoritativeReps=value.reps end
 elseif name=='Released'then phase='released'elseif name=='Peer'then peerCase,peerBook=value.case,value.book;peerSpec=value.storage;compState,compGranted,compReported,compReady=nil,false,false,false
 elseif name=='CompetitionReady'then assert(value.case==case(),'competition ready case differs');competitionReady=true
 elseif name=='CompetitionPickup'then assert(peerCase==value.case and peerSpec and value.bag==peerSpec.bag.id,'competition grant differs');compGranted=true
 elseif name=='PeerComplete'then peerComplete=true elseif name=='PeersReady'then peersReceipt=value end
end)
require('QueuePreflight').onGameStart(Events,function()
 -- Host identity and the local player can still be incomplete in this callback.
 -- The role file is written by the common runner; validate the live peer on ticks.
 started=true;setupSince=getTimestampMs();since=setupSince
end)
local function initialize()
 if not actor then
  local reader=assert(getFileReader('smoke-user.txt',false),'fitness runner role missing')
  actor=reader:readLine();reader:close()
  assert(actor=='client1'or config.kind=='mp'and actor=='client2','unexpected fitness runner actor')
 end
 local player=getPlayer()
 if not isIngameState()or not player or not player:getSquare()or player:isDead()then return false end
 if isClient()~=(config.kind=='mp')then return false end
 if config.kind=='mp'and (player:getOnlineID()<0 or player:getUsername()~=actor)then return false end
 local option=assert(PZAPI.ModOptions:getOptions('PZSurvivorToolkit'):getOption('ActionQueue'));option:setValue(not native)
 assert(not player:isTimedActionInstant(),'fitness requires native SP/Host timing')
 getCore():setOptionPauseOnFocusloss(false);player:setGhostMode(true);player:setAutoDrink(false)
 if SurvivalGuide and SurvivalGuide.instance then SurvivalGuide.instance:setVisible(false)end
 ready=true;since=getTimestampMs()
 raw('IDENTITY_READY',{actor=actor,kind=config.kind,onlineID=config.kind=='mp'and player:getOnlineID()or -1})
 local p4Absent
 if config.options and config.options.fitness_restoration_provider=='native-returns'then
  p4Absent=P4TidyUpMeister==nil and not getActivatedMods():contains('P4TidyUpMeister')
  assert(p4Absent,'P4 active during Toolkit Fitness restoration')
 end
 if actor=='client1'then emit({event='setup',cases=config.cases,expected=#config.cases,nativeDurations=true,queueEnabled=not native,p4Absent=p4Absent})end
 if config.kind=='mp'then sendClientCommand('FitnessQueueTest','Ready',{actor=actor,onlineID=player:getOnlineID()})end
 return true
end
local function open()
 ui=ISFitnessUI:new(20,20,700,450,getPlayer(),getPlayer():getSquare());ui:initialise();ui:addToUIManager();ui:setVisible(true)
 assert(tonumber(ui.exeTime:getInternalText())==10,'native fitness menu default duration changed')
end
local function rejectedRequest(exercise,first,last)
 local children={}
 for i=first,last do local action=queue().queue[i]
  children[#children+1]={kind=action.Type,stage=action.toolkitFitnessStage or false,
   deferred=action.onCompleteArgs and action.onCompleteArgs.p1 and action.onCompleteArgs.p1.Type or false}
 end
 local function closure(fn)
  return type(fn)=='function'and getFilenameOfClosure and getFilenameOfClosure(fn)or 'unavailable'
 end
 local callbacks={uiClick=closure(ISFitnessUI.onClick)}
 for _,kind in ipairs({'ISFitnessAction','ISQueueActionsAction','ISUnequipAction','ISEquipWeaponAction','ISInventoryTransferAction','ISWearClothing','ISDropWorldItemAction'})do
  local class=_G[kind];local methods={}
  for _,name in ipairs({'new','isValid','start','perform','complete'})do methods[name]=closure(class and class[name])end
  callbacks[kind]=methods
 end
 raw('REQUEST_REJECTED',{case=case(),exercise=exercise,children=children,callbacks=callbacks})
end
local multiMergeObserved=false
local function observeMultiMerge()
 if not multiCase(case())or multiMergeObserved then return end
 local transfers=assert(T.ActionQueueTransfers,'native transfer observation unavailable')
 local previous=ISInventoryTransferAction.checkQueueList
 transfers.observeTransfers(function(action)
  if state and multiCase(case())and action.character==state.player then
   F.multiStart(state,action,'ISInventoryTransferAction.checkQueueList')
  end
 end,function(action)return state~=nil and multiCase(case())and action.character==state.player end)
 assert(ISInventoryTransferAction.checkQueueList==previous,'fixture must not replace native transfer methods')
 multiMergeObserved=true
end
local function enqueue(exercise)
 ui.selectedExe=exercise;ui:selectedNewExercise();ui.exeTime:setText(tostring(minutes()));ui:updateButtons(queue().queue[1])
 if not ui.ok.enable then
  raw('MENU_NOT_READY',F.menuDiagnostic(ui,case(),menuGate and getTimestampMs()-menuGate.since or 0,'dispatch-disabled'))
  error('native fitness OK not enabled')
 end
 local before=#queue().queue;ui:onClick(ui.ok)
 if multiCase(case())then observeMultiMerge()end
 local first=assert(queue().queue[before+1],'native fitness menu produced no request')
 local requestAction
 for i=before+1,#queue().queue do
  local action=queue().queue[i]
  local candidate,deferred=F.requestedAction(action,ui,native,exercise)
  if candidate then requestAction=candidate;if deferred then command.nativeGetUpDeferred=true end end
 end
 if not requestAction then rejectedRequest(exercise,before+1,#queue().queue);error('native fitness/request action missing')end
 requests[#requests+1]=requestAction
 if native and case()=='empty-restore'then command.requestNativeClock={constructorStartMS=requestAction.startMS,deadlineMS=requestAction.endMS}end
 if native and F.borrowedCase(case())then state.requestedCurrent=requestAction.fitness:getCurrentExe()end
 if not native then
  local managed=T.ActionQueueFitness.isManaged(requestAction)and requestAction.toolkitFitnessExercise==exercise
   and requestAction.toolkitFitnessMinutes==minutes()
  if not managed then rejectedRequest(exercise,before+1,#queue().queue);error('fitness command did not snapshot menu parameters')end
 end
 return first,requestAction
end
local function dispatch()
 local id=case();requests,seen,ack,progressSeen,stopReached,returnSeen,recoverySeen,recoveryActions={},{},{},{},{},{},{},{}
 command={menuDispatched=true,nativeDurations=true,minutes=minutes(),frontMinutes=immediate(id)and 0 or 12,
  waitingNoExercise=true,waitingNoClinicalEffects=true,activeObserved=false,activeCancelled=false,pendingCancelled=false,
  reordered=false,closedUI=false,startedOrder={},activeAcks={},terminalAcks={},progressSamples={},durationStops={},queueDrained=false}
 recoveryProofs={}
 if editorToggle()then command.editorTransitions={};command.settledLedgers={}end
 if multiCase(id)then command.multiStarts={}end
 if negativeCase(id)then command.negativeBefore=negative().snapshot(state.player,state.ids.negativeStorage)end
 if not immediate(id)then front=read(state.items.front)end
 local sit
 if id=='get-up-cancel'then
  require 'TimedActions/ISSitOnGround'
  assert(empty()and not state.player:isSitting(),'get-up requires a standing actor and an empty native queue')
  sit=ISSitOnGround:new(state.player)
  ISTimedActionQueue.add(sit)
 end
 local first=enqueue(exerciseForCase(id))
 if id=='sequential'then enqueue('pushups')end
 if F.borrowedCase(id)then command.propEquipObserved=false;command.returnCount=0;command.returnStarts={};command.recoveryStarts={} end
 tail=read(state.items.tail)
 if sit then
  local q=queue()
  assert(q.queue[1]==sit and q:indexOf(sit)<q:indexOf(first)and q:indexOf(first)<q:indexOf(tail),
   'get-up requires native sit, Fitness request and independent reader in order')
  state.getUpToken=assert(first.toolkitQueueOperation)
  command.getUpProducer={kind=sit.Type,request=first.Type,tailId=state.ids.items.tail}
 end
 if id=='late-exhaustion'then
  command.tailInitiallyQueued=queue():indexOf(tail)~=-1
  command.tailPagesAtRequest=state.player:getAlreadyReadPages(state.items.tail:getFullType())
  command.tailTotalPages=state.items.tail:getNumberOfPages()
 end
 command.waitStartMS=O.clock();command.initialClinical=O.clinical(getPlayer())
 if front then command.waitingNoExercise=not getPlayer():getFitness():getCurrentExe()end
 if id=='pending-cancel'and not native then
  assert(API.cancelOperation(queue(),first),'pending fitness cancellation rejected')
  command.pendingCancelled=true
  assert(queue():indexOf(front)~=-1 and queue():indexOf(tail)~=-1,'fitness cancellation removed independent readers')
 elseif id=='pending-reorder'and not native then
  assert(API.move(queue(),first,tail,true),'pending fitness reorder rejected')
  command.reordered=true
  assert(queue():indexOf(front)<queue():indexOf(tail)and queue():indexOf(tail)<queue():indexOf(first),'whole workout order differs')
 elseif id=='closed-ui-restore'or id=='multi-storage-closed'then ui:onClick(ui.close);command.closedUI=true end
 if id=='missing-dumbbell'or id=='exhaustion'then request('Mutate')end
 phase='running';since=getTimestampMs();quiet=nil
end
local function switchOffDuringPickup(player, pickup)
 local torch=player:getPrimaryHandItem()
 assert(torch and torch:getID()==state.ids.items.hammer and torch:isActivated(),'original lit torch no longer held')
 local index=player:getPlayerNum()
 local menu=assert(ISInventoryPaneContextMenu.createMenu(index,true,{torch},150,150,getPlayerInventory(index).inventoryPane))
 local option=assert(menu:getOptionFromName(getText('ContextMenu_Turn_Off')),'inventory Turn Off option missing')
 assert(not option.notAvailable and option.target==torch and option.onSelect==ISInventoryPaneContextMenu.onActivateItem
  and option.param1==index,'unexpected inventory toggle owner')
 option.onSelect(option.target,option.param1)
 menu:hideAndChildren()
 assert(not torch:isActivated() and player:getPrimaryHandItem()==torch,'held torch did not switch off')
 command.switchOff={item=torch:getID(),pickup=pickup.item:getID(),progress=pickup:getJobDelta(),held=true,active=false}
end
local function observe()
 local player=getPlayer();local current=queue().queue[1]
 if editorToggle()then editorCleanup(current)end
 if negativeCase(case())then negative().observeWalk(state)end
 if case()=='exhaustion'and command.mutationObserved then player:getStats():set(CharacterStat.ENDURANCE,.01)end
 O.sample(current)
 if case()=='get-up-cancel'and not command.getUpCancel and current and current.Type=='ISWaitWhileGettingUp'
  and current:isStarted()and player:isSitting()and player:getVariableBoolean('forceGetUp')then
  local q=queue()
  assert(q.current==current and current.character==player and current.toolkitQueueOperation==state.getUpToken
   and T.ActionQueueFitness.isManaged(current),'native get-up does not belong to this Fitness request')
  local cleanup
  for _,member in ipairs(q.queue)do
   if member.toolkitQueueOperation==state.getUpToken and member.toolkitFitnessStage=='cleanup'then cleanup=member end
  end
  assert(cleanup and q:indexOf(cleanup)<q:indexOf(tail),'pending Fitness restoration or independent reader missing')
  command.getUpCancel={kind=current.Type,stage=current.toolkitFitnessStage,started=current:isStarted(),sitting=player:isSitting(),
   forceGetUp=player:getVariableBoolean('forceGetUp'),inventory=F.inventory(player),tailId=state.ids.items.tail,
   cleanupPending=not cleanup:isStarted()}
  cancel(current,'started native get-up cancellation rejected')
  assert(q:indexOf(tail)~=-1,'get-up cancellation removed the independent reader')
 end
 if F.borrowedCase(case())and current and current.Type=='ISInventoryTransferAction'and current.item
  and current.item:getID()==state.ids.items.dumbbell and current.srcContainer==state.items.bag:getItemContainer()
  and current.destContainer==player:getInventory()and current:isStarted()and current:getJobDelta()>0 then
  command.borrowedTransferProgress=true;command.borrowedTool=state.ids.items.dumbbell
  command.borrowedSourceBag=state.ids.items.bag
  if case()=='active-cancel-restore' and config.options and config.options.fitness_switch_off_during_pickup
   and not command.switchOff then switchOffDuringPickup(player,current) end
  if case()=='pickup-cancel-restore'and not command.pickupCancelled then
   command.pickupCancelInventory=F.inventory(player);command.pickupCancelStorage=F.storage(player,state.ids.items.bag)
   command.pickupCancel={id=current.item:getID(),kind=current.item:getFullType(),source=state.ids.items.bag,
    destination='root',progress=current:getJobDelta(),started=current:isStarted(),transaction=current.transactionId or 0}
   if native then ui:onClick(ui.cancel);command.cancelCallback='ISFitnessUI:CANCEL'
   else cancel(current,'in-flight fitness pickup cancellation rejected');command.cancelCallback='ActionQueue.cancelOperation'end
   command.pickupCancelled=true
   assert(queue():indexOf(tail)~=-1,'pickup cancellation removed independent tail')
  end
 end
 if case()=='placement-cancel-restore'and current and current.Type=='ISDropWorldItemAction'and current.item
  and current.item:getID()==state.ids.items.bag and current:isStarted()and current:getJobDelta()>0 and not command.placementCancelled then
  command.placementCancel={id=current.item:getID(),kind=current.item:getFullType(),progress=current:getJobDelta(),started=true,
   isPlaceItem=current.isPlaceItem==true,square={x=current.sq:getX(),y=current.sq:getY(),z=current.sq:getZ()},storage=F.storage(player,state.ids.items.bag),inventory=F.inventory(player)}
  if native then ui:onClick(ui.cancel);command.cancelCallback='ISFitnessUI:CANCEL'
  else cancel(current,'in-flight fitness placement cancellation rejected');command.cancelCallback='ActionQueue.cancelOperation'end
  command.placementCancelled=true
  assert(queue():indexOf(tail)~=-1,'placement cancellation removed independent tail')
 end
 if not native and F.borrowedCase(case())then
  command.recoverySettlements={}
  for _,action in ipairs(recoveryActions)do
   command.recoverySettlements[#command.recoverySettlements+1]=recoveryProofs[action]or Settlement.operationState(action)or false
  end
  local status=Settlement.operationState(requests[1])
  if status then
   command.settlement=status
   for _,binding in ipairs(status.borrowings)do
    if binding.id==state.ids.items.dumbbell and binding.fullType=='Base.DumbBell'then
     if binding.state=='active'then command.confirmedPickup=true end
     if binding.state=='completed'then command.confirmedReturn=true end
    end
   end
   if current and current.Type=='ISFitnessAction'then
    local earned,count=true,0
    for _,step in ipairs(status.steps)do
     if step.observedPreparation then count=count+1;if step.state~='earned'then earned=false end end
    end
    if earned and count==6 then command.confirmedPreparation=true;command.preparationAtCancel=status end
   end
  end
 end
 if front and queue():indexOf(front)~=-1 then
  command.waitMS=O.clock()-command.waitStartMS
  if player:getFitness():getCurrentExe()then command.waitingNoExercise=false end
  local now=O.clinical(player);local before=command.initialClinical
  if now.fitnessXP~=before.fitnessXP or now.strengthXP~=before.strengthXP then command.waitingNoClinicalEffects=false end
 end
 if current and current.Type=='ISFitnessAction'and current:isStarted()then
  command.activeObserved=true
  if not seen[current]then
   seen[current]=true;command.startedOrder[#command.startedOrder+1]=current.exeDataType
   if case()=='pending-reorder'and not native then
    command.reorderedTailBeforeStart=getPlayer():getAlreadyReadPages(state.items.tail:getFullType())==state.items.tail:getNumberOfPages()
   end
   assert(current.timeToExe==minutes() and current.getDuration==ISFitnessAction.getDuration and current:getDuration()==5000000,'native fitness duration modified')
  end
  local timing=T.ActionQueueFitness.timing(current)
  local progress=not native and T.ActionQueueFitness.progress(current)
  if case()=='empty-restore'and not command.nativeWorkoutClock and timing and timing.confirmed then
   command.nativeWorkoutClock={constructorStartMS=current.startMS,deadlineMS=current.endMS,
    observedBodyStartMS=O.clock(),source='actual started ISFitnessAction'}
  end
  if not native and not progressSeen[current]then
   if progress and progress.fraction>0 then
    local sampleMS=progress.sampleMS;local expected=math.max(0,math.min(minutes(),(sampleMS-progress.startMS)/60000))
    assert(progress.total==minutes() and progress.elapsed>0 and progress.elapsed<=minutes() and progress.fraction<=1
     and math.abs(progress.elapsed-expected)<.000001 and math.abs(progress.fraction-progress.elapsed/minutes())<.000001,
     'fitness displayed progress differs from selected native time')
    local description=T.ActionQueueFitness.describe(current)
    assert(description and type(description.target)=='string'and description.target~='','fitness progress label missing')
    command.progressSamples[#command.progressSamples+1]={exercise=current.exeDataType,total=progress.total,
     elapsed=progress.elapsed,fraction=progress.fraction,startMS=progress.startMS,sampleMS=sampleMS,label=description.target}
    progressSeen[current]=true
   end
  end
  if isClient()then
   local record=T.ActionQueueAcknowledgements.capture(current)
   if record and not ack[current]then ack[current]=record;command.activeAcks[#command.activeAcks+1]=record.token end
  end
  if case()=='storage-walk-away'and not command.walkAway then
   command.walkActiveSince=command.walkActiveSince or getTimestampMs()
   local reps=isClient()and (command.authoritativeReps or 0)>0 or not isClient()and current.repnb>0
   if reps and getTimestampMs()-command.walkActiveSince>=3500 and timing and timing.confirmed then
    command.walkAway=negative().walk(state,tail)
   end
  end
  local clinical=O.clinical(player)
  -- In Host the authoritative rep witness is server-side. Native animation progress plus
  -- at least three real seconds and a started acknowledgement precede cancellation.
  if (case()=='active-cancel'or case()=='active-cancel-restore')and not command.activeCancelled then
   command.activeSince=command.activeSince or getTimestampMs()
   local repObserved=isClient()and (command.authoritativeReps or 0)>0 or not isClient()and current.repnb>0
   if repObserved and getTimestampMs()-command.activeSince>=3500 and (not isClient()or native or ack[current])and (case()~='active-cancel-restore'or native or command.confirmedPreparation)then
    if native then nativeActiveCancel(current);ui:onClick(ui.cancel)else cancel(current,'active fitness cancellation rejected')end
    command.activeCancelled=true
    command.cancelCallback=native and 'ISFitnessUI:CANCEL'or 'ActionQueue.cancelOperation'
   end
  end
 end
 if case()=='empty-restore'and command.nativeWorkoutClock and not command.nativeWorkoutClock.observedRemovalMS then
  for action in pairs(seen)do
   if action.Type=='ISFitnessAction'and not player:getCharacterActions():contains(action.action)then
    local clock=command.nativeWorkoutClock;clock.observedRemovalMS=O.clock()
    clock.constructorStartAtRemovalMS=action.startMS;clock.deadlineAtRemovalMS=action.endMS
   end
  end
 end
 for action in pairs(seen)do sampleDurationStop(action)end
 for action,record in pairs(ack or {})do
  if record.state~='started'and not seen[record] then
   seen[record]=true;command.terminalAcks[#command.terminalAcks+1]={token=record.token,state=record.state}
  end
 end
end
local function finishCase()
 local localInventory=F.inventory(getPlayer())
 command.queueDrained=empty();command.clientInventory=localInventory
 if state.ids.wornChoice then command.wornChoice=require('QueueFitnessWornChoice').receipt(state)end
 if F.borrowedCase(case())then command.clientActivation=F.activation(getPlayer());command.clientStorage=F.storage(getPlayer(),state.ids.items.bag)end
 if multiCase(case())then command.multiFinal=F.multiSnapshot(state)end
 if negativeCase(case())then command.negativeFinal=negative().snapshot(state.player,state.ids.negativeStorage)end
 command.clientCurrentExerciseCleared=not getPlayer():getFitness():getCurrentExe()
 local problem
 if case()=='get-up-cancel'and (not command.getUpCancel or state.player:isSitting())then
  problem='native-get-up-stage-not-proved'
 elseif native and (case()=='active-cancel'or case()=='active-cancel-restore')then
  command.nativeTailPagesAtFinish=state.player:getAlreadyReadPages(state.items.tail:getFullType())
  if receipt.tailRead or command.beforeTail or receipt.tailStart then problem='native-explicit-cancel-retained-tail'end
 elseif case()=='late-exhaustion'then
  command.tailPagesAtFinish=getPlayer():getAlreadyReadPages(state.items.tail:getFullType())
  if receipt.tailRead~=(not native)then problem='exhaustion-tail-control-differs'end
 elseif not receipt.tailRead then problem='independent-tail-not-preserved'
 end
 if not problem and (not receipt.serverStopSettled or not receipt.currentExerciseCleared)then problem='native-fitness-stop-not-settled'end
 if editorToggle()then command.editorEnabled=T.Settings.actionQueue()end
 if editorToggle()=='off-pending-outcome'then command.receiptFault=diagnostics.faultComplete()end
 local published={event='case',id=case(),status=problem and 'failed'or 'passed',reason=problem,command=command,receipt=receipt}
 emit(published)
 if editorToggle()then PZAPI.ModOptions:getOptions('PZSurvivorToolkit'):getOption('ActionQueue'):setValue(not native)end
 if problem then failed=failed+1 end
 if ui then ui:onClick(ui.close);ui=nil end
 if native and isClient()and F.borrowedCase(case())and problem and #receipt.records==0
  and receipt.currentExerciseCleared and not command.clientCurrentExerciseCleared then
  state.failedCaseRecorded,state.lastReceipt,state.failedRow=true,receipt,published
  state.failedRowEncoding=JSON.encode(published);state.strandedCurrent=getPlayer():getFitness():getCurrentExe()
  phase='isolation-ready';since=getTimestampMs();quiet=nil;isolationAuthority=nil;request('IsolationReady');return
 end
 -- Preserve the failed row and original receipt before fixture-only recovery.
 if native and problem and not receipt.currentExerciseCleared and #receipt.records==0
  and (case()=='missing-dumbbell'or case()=='exhaustion')then
  state.verified,state.failedCaseRecorded,state.lastReceipt=true,true,receipt
  state.strandedCurrent=getPlayer():getFitness():getCurrentExe()
  if state.strandedCurrent then raw('RECOVERY',F.recoverStranded(state))end
 end
 phase='release';request('Next')
end
local function peerTick()
 if peerCase and peerBook then
  local book=getPlayer():getInventory():getItemById(peerBook);if not book then return end
  if peerSpec and peerCase=='storage-peer-pickup'and not compReported then
   local C=require 'QueueFitnessCompetition'
   compState=compState or C.approach(getPlayer(),peerSpec)
   local phase=C.poll(compState)
   if phase=='ready'and not compReady then
    sendClientCommand('FitnessQueueTest','CompetitionReady',{case=peerCase,bag=peerSpec.bag.id});compReady=true
   end
   if phase=='ready'and compGranted then C.pickup(compState);phase=C.poll(compState)end
   if phase~='picked'then return end
   local proof=C.result(compState);proof.snapshot=negative().snapshot(getPlayer(),peerSpec,nil,'client2')
   sendClientCommand('FitnessQueueTest','CompetitionPicked',{case=peerCase,proof=proof});compReported=proof
  end
  if not seen then
   book:setAlreadyReadPages(book:getNumberOfPages()-1);getPlayer():setAlreadyReadPages(book:getFullType(),book:getNumberOfPages()-1)
   read(book);seen=true
  elseif empty()and getPlayer():getAlreadyReadPages(book:getFullType())==book:getNumberOfPages()then
   emit({event='case',id=peerCase,book=peerBook,read=true,queueDrained=true,peerPickup=compReported or false})
   peerCase,peerBook,seen=nil,nil,nil
  end
 end
 if peerComplete and not peerCase then print('[FITNESS_TEST] COMPLETE');done=true end
end
require('QueuePreflight').onTick(Events,function()
 if not started or done then return end
 local ok,problem=pcall(function()
  if not ready then
   assert(getTimestampMs()-setupSince<90000,'fitness network-ready identity deadline')
   if not initialize()then return end
  end
  if not isIngameState()or not getPlayer()or not getPlayer():getSquare()then return end
  if config.kind=='mp'and not peersReady then
   assert(getTimestampMs()-since<90000,'fitness peer readiness deadline')
   if not peersReceipt then return end
   assert(type(peersReceipt.client1)=='number'and type(peersReceipt.client2)=='number'
    and peersReceipt.client1>=0 and peersReceipt.client2>=0 and peersReceipt.client1~=peersReceipt.client2
    and peersReceipt[actor]==getPlayer():getOnlineID(),'fitness peer readiness identity differs')
   peersReady=true;raw('PEERS_READY',{actor=actor,client1=peersReceipt.client1,client2=peersReceipt.client2})
  end
  if actor=='client2'then peerTick();return end
  assert(getTimestampMs()-since<210000,'native fitness deadline '..phase..' '..tostring(case()))
  local editorOff=not native and editorToggle()and command and #command.editorTransitions==1
   and (phase=='running'or phase=='receipt')
  assert(T.Settings.actionQueue()==(not native and not editorOff),'fitness queue mode changed')
  if diagnostics then diagnostics.poll()end
  if phase=='running'then observePendingOutcome()end
  idle=empty()and idle+1 or 0
  if phase=='prepare'then
   if idle<10 or getPlayer():tooDarkToRead()then return end
   phase='prepared';request('Prepare')
  elseif phase=='prepared'then
   local cached=state
   state=ids and F.resolve(getPlayer(),ids)or nil
   if state and not preparedInitialized then
    -- Initialize once even when later packets replace the exact-ID item replicas.
    for name,pages in pairs({front=6,tail=1})do local book=state.items[name]
     book:setAlreadyReadPages(book:getNumberOfPages()-pages);getPlayer():setAlreadyReadPages(book:getFullType(),book:getNumberOfPages()-pages)
    end
    getPlayer():getStats():set(CharacterStat.ENDURANCE,1);getPlayer():getStats():set(CharacterStat.FATIGUE,0)
    preparedInitialized=true
   end
   if case()=='storage-peer-pickup'and not competitionReady then return end
   if not F.prepareReady(state)then
    local now=getTimestampMs()
    if not prepareLogged or now-prepareLogged>=5000 then
     prepareLogged=now;raw('PREPARE_WAIT',F.prepareDiagnostic(getPlayer(),ids,cached,case(),now-since))
    end
    return
   end
   open();ui.selectedExe=exerciseForCase(case())
   ui:selectedNewExercise();menuGate={since=getTimestampMs(),ticks=0};phase='menuReady'
  elseif phase=='menuReady'then
   local now=getTimestampMs();local readiness=F.menuReady(ui,queue().queue[1],menuGate,now)
   if readiness=='ready'then
    raw('MENU_READY',F.menuDiagnostic(ui,case(),now-menuGate.since,'ready'));dispatch()
   elseif readiness=='expired'then
    raw('MENU_NOT_READY',F.menuDiagnostic(ui,case(),now-menuGate.since,'expired'))
    error('native fitness menu did not become ready')
   elseif not ui.ok.enable and (not menuGate.logged or now-menuGate.logged>=5000)then
    menuGate.logged=now;raw('MENU_WAIT',F.menuDiagnostic(ui,case(),now-menuGate.since,'waiting'))
   end
  elseif phase=='running'then
   if mutation then
    assert(mutation.case==case(),'fitness mutation case differs')
    if case()=='exhaustion'then getPlayer():getStats():set(CharacterStat.ENDURANCE,mutation.endurance)end
    if case()=='missing-dumbbell'and getPlayer():getInventory():getItemById(mutation.removed)then return end
    command.mutationObserved=true;command.mutation=mutation;mutation=nil
   end
   observe()
   if idle>=10 then
    if case()=='storage-walk-away'and command.walkAway and not command.freshReader then
     local witness=negative().observeWalk(state)
     assert(witness.nativeStarted and witness.nativeCompleted and witness.maxDisplacement>=2 and witness.oldTailCancelled,'native walk did not leave the exercise origin')
     command.afterWalk=negative().snapshot(state.player,state.ids.negativeStorage)
     local pages,total=state.player:getAlreadyReadPages(state.items.tail:getFullType()),state.items.tail:getNumberOfPages()
     assert(pages<total,'old reader consumed pages before native interruption')
     command.freshReader={callback='ISInventoryPaneContextMenu.onLiteratureItems',snapshot=command.afterWalk,timestampMS=getTimestampMs(),pages=pages,total=total}
     tail=read(state.items.tail);idle=0;quiet=nil;return
    end
    quiet=quiet or getTimestampMs()
    if getTimestampMs()-quiet>=2000 then phase='receipt';request('Verify')end
   else quiet=nil end
  elseif phase=='receipt'and receipt then finishCase()
  elseif phase=='isolation-ready'then
   assert(getTimestampMs()-since<45000,'native isolation server-ready deadline')
   if isolationAuthority then
    raw('ISOLATION_STARTED',F.beginNativeIsolation(state,isolationAuthority));phase='isolating';since=getTimestampMs();quiet=nil
   end
  elseif phase=='isolating'then
   if getTimestampMs()-since>=45000 then
    error('native isolation cleanup deadline; original failure retained')
   end
   assert(not O.active and #O.records==0 and not getPlayer():getFitness():getCurrentExe(),'native isolation started a workout')
   if empty()then
    quiet=quiet or getTimestampMs()
    if getTimestampMs()-quiet>=2000 then
     phase='isolation-verifying';since=getTimestampMs();isolationFinalAuthority=nil;request('IsolationReady')
    end
   else quiet=nil end
  elseif phase=='isolation-verifying'then
   assert(getTimestampMs()-since<45000,'native isolation final authority deadline')
   assert(not O.active and #O.records==0 and empty()and not getPlayer():getFitness():getCurrentExe(),'native isolation final boundary not idle')
   if isolationFinalAuthority then
    raw('ISOLATION_SETTLED',F.finishNativeIsolation(state,isolationFinalAuthority));phase='release';request('Next')
   end
  elseif phase=='released'then
   index=index+1
   if not case()then finish();return end
   ids,receipt,mutation,state,command,front,tail,requests,seen,ack,progressSeen,menuGate=nil,nil,nil,nil,nil,nil,nil,nil,nil,nil,nil,nil
   phase='prepare';since=getTimestampMs();idle=0;preparedInitialized=false;prepareLogged=nil;competitionReady=false
  end
 end)
 if not ok then
  if phase=='isolation-ready'or phase=='isolating'or phase=='isolation-verifying'then
   raw('ISOLATION_FAILED',{case=case(),actor='client1',mode='native',kind='mp',phase='failed',reason=tostring(problem),failedCaseRecorded=true})
  end
  print('[QUEUE_TEST] FAIL fitness client '..tostring(problem));emit({event='error',id=case(),reason=tostring(problem)});done=true
 end
end)
