-- Cancel the original ready wait after every paid stock pickup has settled.
local M={}
local F=require 'QueueNeatMergedFixture'
local Batch=require 'QueueNeatBatchCancel'
local function receipt(r)
 local s={player=getPlayer()};for key,value in pairs(r.ids)do s[key]=value end
 return assert(F.verify(s),'later input-ready exact local endpoint verification failed')
end
local function same(a,b)
 if type(a)~=type(b)then return false end
 if type(a)~='table'then return a==b end
 for key,value in pairs(a)do if not same(value,b[key])then return false end end
 for key in pairs(b)do if a[key]==nil then return false end end
 return true
end
function M.intervene(r,queue,enqueueReader)
 local count=F.separate(r.ids.case)and 3 or 4
 if r.cancelled or not r.executor or #r.finishes~=count then return r.tail end
 local wait=r.wait
 if queue.current~=wait or not wait.action then return end
 local native=wait.action
 assert(queue.queue[1]==wait and #queue.queue==1 and wait.Type=='NC_InputTransferWait'
  and wait.toolkitQueueOperation==r.token and wait.onCompleteFunc==r.waitCallback and wait.onCompleteArgs==r.waitArgs
  and not native:finished()and not native:isForceComplete(), 'later input-ready original live wait changed')
 assert(#r.crafts==1 and r.craftPerform==1 and r.craftComplete==(isClient()and 0 or 1)
  and #r.begins==count,'later input-ready paid craft/pickup boundaries differ')
 local localReceipt=receipt(r)
 for _,id in ipairs(r.proof.chosenIds)do
  local item=assert(r.state.root:getItemById(id),'later input-ready selected item absent from root')
  assert(item:getContainer()==r.state.root and not item:getIsCraftingConsumed(),'later input-ready selected item spent or escaped')
 end
 local p={allButtonNative=r.proof.allButtonNative,selectedTypeCount=r.proof.selectedTypeCount,
  compatibleCount=r.proof.compatibleCount,stockSnapshot=r.proof.stockSnapshot,stockDiscovery=r.proof.stockDiscovery,
  firstCraftProgress=r.proof.firstCraftProgress,continuationScopeAbsent=r.proof.continuationScopeAbsent,
  walkingStarts=r.proof.walkingStarts,deferredApproachStarts=r.proof.deferredApproachStarts,
  priorInputIds=r.proof.priorInputIds,chosenIds=r.proof.chosenIds,sourceSequence=r.proof.sourceSequence,
  priorOutputId=localReceipt.outputIds[1],waitType=wait.Type,waitWasCurrent=true,waitAllocated=true,
  waitNativeStarted=native:isStarted(),allPickupsSettledBeforeClick=true,pendingIds={}}
 for _,id in ipairs(r.owner.ncPendingTransferIds or {})do p.pendingIds[#p.pendingIds+1]=id end
 assert(same(p.pendingIds,p.chosenIds),'later input-ready stock pending exact IDs changed')
 r.tail=enqueueReader();r.tailToken=assert(r.tail.toolkitQueueOperation)
 assert(r.tailToken~=r.token and queue.queue[2]==r.tail and #queue.queue==2 and not r.tail.action,
  'later input-ready original reader admission differs')
 p.operationClick=Batch.click(queue,r.token,wait)
 assert(r.token.toolkitCancelled==true and wait.action==native and queue.current==wait and queue.queue[1]==wait
  and wait.onCompleteFunc==r.waitCallback and wait.onCompleteArgs==r.waitArgs
  and not native:finished()and not native:isForceComplete()and queue.toolkitCancel~=wait
  and queue.queue[2]==r.tail and #queue.queue==2 and not r.tail.action and r.tail.toolkitQueueOperation==r.tailToken,
  'later input-ready exact-row click changed native wait or independent reader')
 p.waitNativeRetained=true;p.readerRetained=true
 r.readyProof=p;r.waitNative=native;r.cancelled=true
 return r.tail
end
function M.finish(r,authority)
 local p=assert(r.readyProof);local separate=F.separate(r.ids.case);local count=separate and 3 or 4
 assert(r.cancelled and #r.crafts==1 and #r.begins==count and #r.finishes==count,'later input-ready native trace incomplete or replayed')
 assert(r.tailStarts==1 and r.tailFinish==1 and r.proof.tailProgress and authority.tailRead,'later input-ready independent reader did not finish')
 assert(r.owner.progressiveCraftBatch==nil and r.owner.ncPendingTransferIds==nil and r.owner.ncIterationInputs==nil
  and r.owner.ncCurrentCraftConsumableIds==nil and #(r.owner.ncReturnEntries or {})==0
  and not r.logic:isCraftActionInProgress()and(r.owner.craftTimes or 0)==0,'later input-ready owner retained preparation')
 assert(not r.returnWorker and r.wait.onCompleteFunc==r.waitCallback and r.wait.onCompleteArgs==r.waitArgs
  and r.wait.action==r.waitNative and r.waitNative:finished()and not r.waitNative:isForceComplete(),
  'later input-ready wait was replaced, forced or automatic PutBack ran')
 local q=ISTimedActionQueue.getTimedActionQueue(getPlayer())
 assert(q.current~=r.wait,'later input-ready wait remains current')
 for _,action in ipairs(q.queue)do assert(action~=r.wait and action.toolkitQueueOperation~=r.token,'later input-ready cancelled member remains')end
 if separate then
  p.transferStarts={}
  for i,entry in ipairs(r.transfers)do
   assert(entry.starts==1 and entry.action.action==entry.native and entry.action.queueList==entry.groups
    and #entry.groups==0 and(entry.action.transactionId or 0)==0,'later input-ready original singleton allocation differs')
   p.transferStarts[i]=entry.starts
  end
 else
  local s=assert(r.separate)
  assert(r.executor.action==r.native and r.executor.queueList==r.originalGroups and #r.originalGroups==0
   and(r.executor.transactionId or 0)==0 and s.starts==1 and s.action.action==s.native
   and s.action.queueList==s.groups and #s.groups==0 and(s.action.transactionId or 0)==0,
   'later input-ready original mixed executor allocation differs')
  p.executorStarts=r.proof.executorStarts;p.nativeGroups=r.proof.nativeGroups;p.separateStarts=s.starts
 end
 local localReceipt=receipt(r)
 assert(same(localReceipt,authority)and authority.outputIds[1]==p.priorOutputId,'later input-ready client/authority exact identities differ')
 p.finalRootIds={};p.finalSourceIds={}
 local chosen={};for _,id in ipairs(p.chosenIds)do chosen[id]=true end
 for i,entry in ipairs(localReceipt.materialStates)do
  if i>F.priorCount(r.ids.case)then
   assert(entry.rootCount==(chosen[entry.id]and 1 or 0)and entry.sourceCount==(chosen[entry.id]and 0 or 1),
    'later input-ready paid or untouched material endpoint differs')
   local list=entry.rootCount==1 and p.finalRootIds or p.finalSourceIds;list[#list+1]=entry.id
  end
 end
 table.sort(p.finalRootIds);table.sort(p.finalSourceIds)
 p.authorityRootIds={};p.authoritySourceIds={}
 for _,entry in ipairs(authority.materialStates)do
  if entry.rootCount==1 then p.authorityRootIds[#p.authorityRootIds+1]=entry.id end
  if entry.sourceCount==1 then p.authoritySourceIds[#p.authoritySourceIds+1]=entry.id end
 end
 table.sort(p.authorityRootIds);table.sort(p.authoritySourceIds)
 p.nativeTrace={begins=r.begins,finishes=r.finishes};p.craftPerform=r.craftPerform;p.craftComplete=r.craftComplete
 p.tailStarts=r.tailStarts;p.tailFinish=r.tailFinish;p.tailProgress=r.proof.tailProgress
 p.originalAllocations=true;p.waitNativeFinished=true;p.waitNativeSame=true;p.panelCleared=true
 p.waitRetired=true;p.noSecondCraft=true;p.noAutoPutBack=true
 local value={event='case',id=r.ids.case,status='passed',requested=3,actions=1,inputReadyPickup=p,
  outcomeTrace=r.states,playerId=r.ids.playerId,interrupted=true,tokenCancelled=r.token.toolkitCancelled==true,
  stock={p4Absent=true,progressive=true,direct=false,all=true,returnWorker=false}}
 for key,entry in pairs(authority)do if key~='case'then value[key]=entry end end
 return value
end
return M
