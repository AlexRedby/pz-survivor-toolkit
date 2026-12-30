-- Test-only observation of the original Pen move across the exact earned return.
local Profile={}
local Observations=require 'QueueBookEditObservation'
local equal,each,kind=rawequal,ipairs,type
local function receipt(decision,authority)
 assert(kind(decision)=='table','equipment decision missing')
 local allowed=decision.reason==nil
 if authority then assert(kind(decision.allowed)=='boolean');allowed=decision.allowed end
 assert(allowed==(decision.reason==nil),'equipment decision reason/permission differs')
 return{allowed=allowed,reason=decision.reason or false,to=decision.to or false,first=decision.first or false,last=decision.last or false,
  preempt=decision.preempt==true,demote=decision.demote==true}
end
local function loanState(settlement,queue,front,pickup,returned,root,source,id,fullType,enabled)
 local ledger=settlement.editLedger(queue,front)
 local found,earned
 for _,loan in each(ledger.borrowings or{})do
  if loan.id==id and loan.fullType==fullType then assert(not found,'duplicate private borrowed-book record');found=loan end
 end
 for _,step in each(ledger.steps or{})do
  if step.phase=='prepare'and step.state=='earned'and equal(step.action,pickup)then earned=true end
 end
 if not enabled then
  assert(not found or found.state~='active','queue-off equipment control acquired an active private loan')
  return false
 end
 assert(ledger.status=='observed'and earned and found and found.state=='active'and not found.ambiguous
  and equal(found.source,source)and equal(found.destination,root)and(found.plannedReturn==nil or equal(found.plannedReturn,returned)),
  'equipment comparison did not reach the exact earned private return')
 return{id=found.id,fullType=found.fullType,state=found.state,sourceExact=true,destinationExact=true,plannedReturnExact=equal(found.plannedReturn,returned),earnedPreparation=true}
end
local function visibleSources(t,returned)
 local compat,carts=t.ActionQueueCompat,t.ActionQueueCarts
 local mods=getActivatedMods()
 assert(mods:contains('CleanUI')and mods:contains('EURY_CONTAINERS')and mods:contains('SaucedCarts')
  and not mods:contains('NicksTurnOffFridges')and not mods:contains('P4TidyUpMeister')
  and TurnOffFridges==nil and P4TidyUpMeister==nil,'equipment profile selected sources differ')
 local cartReady,reason=carts.status()
 assert(compat.isInstalled('EURY_CONTAINERS')and cartReady,'borrowed return source adoption unavailable: '..tostring(reason))
 return{cleanUI=true,betterContainers=true,carts=true,legacyFridge=false,nativeReturn=true,returnType=returned.Type}
end
function Profile.run(context)
 local t,q,front,equip,state=context.toolkit,context.queue,context.front,context.equip,context.state
 local f,ids,tracks=context.fixture,context.ids,context.tracks
 local root=state.player:getInventory()
 assert(q.current==front and q.queue[1]==front and front.action:isStarted()and not front.action:finished()
  and tracks[front].started and tracks[front].progress,'progressed real native reader missing')
 assert(state.front:getContainer()==root and equip.item==state.pen and state.pen:getContainer()==root and equip.primary
  and not equip.twoHands and not equip.action and not equip.started and q:indexOf(equip)>2,'pending native Pen equip differs')
 local returned=q.queue[2]
 assert(returned and returned.Type=='ISInventoryTransferAction'and not returned.action and not returned.started
  and returned.allowMissingItems==true and returned.item:getID()==ids.front.id and returned.item:getFullType()==ids.front.type
  and returned.srcContainer==root and returned.destContainer==state.source
  and (context.native or returned.toolkitQueueOperation==front.toolkitQueueOperation),'exact pending return before equipment differs')
 local pickup,pickupAction
 for action,row in pairs(tracks)do
  if row.role=='pickup'and row.item==ids.front.id and row.performedAt then
   assert(not pickup and action.srcContainer==state.source and action.destContainer==root,'original pickup endpoint or identity changed')
   pickup,pickupAction=row,action
  end
 end
 assert(pickup,'exact original pickup has no native completion')
 local returnRow=context.track(returned)
 local nativeShape=f.captureReturnPreview(returned)
 local before,physical=Observations.capture(q),f.snapshot(state)
 local policy,defs,exec,settle,carts,compat=t.ActionQueuePolicy,t.ActionQueueDefinitions,t.ActionQueueExecution,
  t.ActionQueueSettlement,t.ActionQueueCarts,t.ActionQueueCompat
 local initialLoan=loanState(settle,q,front,pickupAction,returned,root,state.source,ids.front.id,ids.front.type,not context.native)
 local sourceEvidence=visibleSources(t,returned)
 local evaluate,preview=policy.evaluateMove,policy.previewMove
 local callbacks={evaluateMove=function()return evaluate(q,equip,front,false)end,
  previewMove=function()return preview(q,equip,front,false)end}
 local roles={policyInspect=policy.inspect,definitionsInspect=defs.inspect,matchesNative=policy.matchesNative,
  executionInspect=exec.inspect,capacityDeferred=exec.capacityDeferred,returnExecutionSupported=settle.returnExecutionSupported,
  cartInvolvement=carts.involvesCart,compatTransferPerform=compat.isTransferPerform}
 local trace=bookControlsEquipmentTrace(callbacks,roles,{equip=context.equipProducer,read=context.readProducer,
  transfer=ISInventoryTransferAction.new,transferPerform=returned.perform,cleanPane=ISInventoryPane.new})
 assert(trace.restored==true,'equipment observer still attached after diagnosis')
 local timing,cpuAvailable={}
 for _,name in each({'evaluateMove','previewMove'})do
  local baseline=receipt(trace.decisions[name],name=='evaluateMove')
  local callback=callbacks[name]
  local samples={}
  for _=1,3 do assert(f.same(baseline,receipt(callback(),name=='evaluateMove')),'restored equipment route differs during warmup')end
  for index=1,20 do
   local value,elapsed,allocated,cpu=bookControlsEquipmentSample(callback)
   assert(f.same(baseline,receipt(value,name=='evaluateMove')),'restored equipment decision diverged from observed trajectory')
   assert(kind(elapsed)=='number'and elapsed>=0 and elapsed<math.huge
    and(allocated==false or kind(allocated)=='number'and allocated>=0 and allocated%1==0)
    and(cpu==false or kind(cpu)=='number'and cpu>=0 and cpu<1000000),'equipment sample malformed')
   assert(cpuAvailable==nil or cpuAvailable==(cpu~=false),'equipment CPU samples are incomplete')
   cpuAvailable=cpu~=false
   samples[index]={elapsedMs=elapsed,allocatedBytes=allocated,cpuMs=cpu}
  end
  timing[name]={decision=baseline,samples=samples}
 end
 local finalLoan=loanState(settle,q,front,pickupAction,returned,root,state.source,ids.front.id,ids.front.type,not context.native)
 assert(f.same(initialLoan,finalLoan)and Observations.unchanged(before)and f.same(physical,f.snapshot(state))
  and f.returnPreviewUnchanged(returned,nativeShape),'equipment observation changed queue, world or private borrowing')
 assert(equal(policy.evaluateMove,evaluate)and equal(policy.previewMove,preview)
  and equal(settle.returnExecutionSupported,roles.returnExecutionSupported)and equal(exec.capacityDeferred,roles.capacityDeferred),
  'equipment observation changed source-owned API identity')
 trace.decisions=nil -- Decisions may retain native snapshots. Only scalar evidence leaves this call.
 return{schema=2,scope='live-borrowed-return-equipment-decision',kind=context.kind,mode=context.mode,case=context.case,
  current=tracks[front].actionRef,currentNative=context.ref(front.action),equip=tracks[equip].actionRef,
  returned=returnRow.actionRef,pickupSequence=pickup.sequence,returnSequence=returnRow.sequence,
  equipSequence=tracks[equip].sequence,itemId=ids.front.id,queueCount=#q.queue,source=ids.source,loan=initialLoan,
  sourceEvidence=sourceEvidence,readOnly=true,trajectoryUnchanged=true,observerRestoredBeforeTiming=true,trace=trace,timing=timing,
  timer='System.nanoTime',allocationScope='current-jvm-thread-lua-invocation',cpuTimer='ThreadMXBean.getCurrentThreadCpuTime',
  cpuScope='current-jvm-thread-lua-invocation',warmup=3,measuredSamples=20,assessment='not-assessed'}
end
return Profile
