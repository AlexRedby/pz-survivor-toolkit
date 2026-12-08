-- Separate stock executors deliberately share only the craft lifecycle probe.
local M={}
local F=require 'QueueNeatMergedFixture'
local World=require 'QueueNeatWorldSource'
local Batch=require 'QueueNeatBatchCancel'
local function transaction(action)
 local id=action.transactionId or 0
 return {transaction=id,done=isClient()and id~=0 and isItemTransactionDone(id)==true or false,
  rejected=isClient()and id~=0 and isItemTransactionRejected(id)==true or false}
end
local function singleton(action,item)
 local groups=action.queueList
 assert(groups and #groups==1 and #groups[1].items==1 and groups[1].items[1]==item and action.item==item,
  'separate stock singleton was merged, replaced or replayed')
 return groups,groups[1],groups[1].items
end
local function paidItem(r,entry,t)
 if not t.done or t.rejected then return entry.item end
 -- Vanilla swaps the queued references to the received item when Host pays.
 local id=entry.item:getID()
 local item=r.state.root:getItemById(id)
 assert(item and item:getContainer()==r.state.root and item:getFullType()==entry.item:getFullType()
  and not entry.source:getItemById(id),'separate Host Done did not install the exact item at root')
 return item
end
function M.capture(r,action)
 if r.transfers then
  for index,entry in ipairs(r.transfers)do if entry.action==action then return index end end
  return
 end
 local pending=r.owner.ncPendingTransferIds
 if r.owner.craftTimes~=2 or not r.owner.progressiveCraftBatch or not pending or #pending~=3 then return end
 local queue=ISTimedActionQueue.getTimedActionQueue(getPlayer())
 assert(queue.queue[1]==action and r.state.worldSourcesDiscovered==true,'separate stock source discovery/current differs')
 local transfers,chosen,seen={},{},{}
 local snapshot={};for _,entry in ipairs(r.owner.ncIterationInputs or {})do
  for _,item in ipairs(entry.items)do snapshot[item.id]=true end
 end
 local available={};for i=4,#r.ids.materials do available[r.ids.materials[i]]=i end
 for i,id in ipairs(pending)do
  local original=available[id];local slot=F.sourceIndex(r.ids.case,i+3)
  local source=assert(World.fixed(r.ids.worldSources[slot],getPlayer()))
  local member=assert(queue.queue[i]);local item=assert(source:getItemById(id))
  assert(original and F.sourceIndex(r.ids.case,original)==slot and snapshot[id]and not seen[id]
   and item:getFullType()==({'Base.TreeBranch2','Base.Nails','Base.Screws'})[i]
   and member.Type=='ISInventoryTransferAction'and member.item==item and member.srcContainer==source
   and member.destContainer==r.state.root and member.toolkitQueueOperation==action.toolkitQueueOperation,
   'separate original stock allocation/source/order differs')
  local groups,group,items=singleton(member,item)
  if i>1 then assert(not member.action and not member:isStarted()and source~=transfers[i-1].source,
   'separate future executor was allocated or shares its adjacent source')end
  seen[id]=true;chosen[i]=id
  transfers[i]={action=member,item=item,source=source,slot=slot,starts=0,groups=groups,group=group,items=items}
 end
 local wait=queue.queue[4]
 assert(#queue.queue==4 and wait and wait.Type=='NC_InputTransferWait'and not wait.action and not wait:isStarted()
  and wait.toolkitQueueOperation==action.toolkitQueueOperation,'separate original local wait differs')
 r.token=assert(action.toolkitQueueOperation);r.transfers=transfers;r.executor=transfers[2].action
 r.wait,r.waitCallback,r.waitArgs=wait,wait.onCompleteFunc,wait.onCompleteArgs
 r.proof.chosenIds=chosen;r.proof.stockSnapshot=true;r.proof.stockDiscovery=true
 r.proof.sourceSequence={1,2,1};r.proof.originalSingletons=true
 return 1
end
function M.started(r,action)
 if action.Type=='ISInventoryTransferAction'and action.destContainer==r.state.root then
  local index=M.capture(r,action)
  assert(index and index<=(F.laterInputReady(r.ids.case)and 3 or 2),'separate cancellation started a foreign or deferred transfer')
  local entry=r.transfers[index];entry.starts=entry.starts+1
  assert(entry.starts==1,'separate original transfer restarted')
  entry.native=action.action
 end
 if action==r.tail then r.tailStarts=r.tailStarts+1;assert(action.toolkitQueueOperation==r.tailToken,'separate reader regrouped')end
end
function M.begin(r,action,phase)
 if phase~='perform'then return end
 if action==r.tail then return true end
 local index=M.capture(r,action)
 if not index then return end
 assert(index<=(F.laterInputReady(r.ids.case)and 3 or 2)and index==#r.begins+1,'separate future pickup performed or native boundary replayed')
 local entry=r.transfers[index]
 entry.native=entry.native or assert(action.action,'separate native transfer allocation missing')
 assert(action.action==entry.native and action.toolkitQueueOperation==r.token,'separate native executor replaced')
 local row=transaction(action);row.id=entry.item:getID();row.index=index;row.sourceIndex=entry.slot
 if isClient()then assert(row.transaction~=0 and row.done and not row.rejected,'separate Host pickup lacks native Done')end
 local groups,group,items=singleton(action,paidItem(r,entry,row))
 assert(groups==entry.groups and group==entry.group and items==entry.items
  and action.srcContainer==entry.source and action.destContainer==r.state.root,'separate native payload or endpoints replaced')
 if r.cancelled then assert(index==2 and row.transaction==r.cancelTransaction,'separate current transaction changed after cancel')end
 r.begins[#r.begins+1]=row;return true
end
function M.finished(r,action,phase,succeeded)
 if action==r.tail and phase=='perform'then assert(succeeded,'separate original reader failed');r.tailFinish=r.tailFinish+1 end
 if phase~='perform'or not r.transfers then return end
 local index
 for i,entry in ipairs(r.transfers)do if action==entry.action then index=i;break end end
 if not index then return end
 local entry=r.transfers[index]
 assert(succeeded and index==#r.finishes+1 and index<=(F.laterInputReady(r.ids.case)and 3 or 2)and action.action==entry.native
  and #action.queueList==0 and(action.transactionId or 0)==0,'separate native singleton did not finish exactly once')
 local item=assert(r.state.root:getItemById(entry.item:getID()))
 assert(action.item==item and item:getContainer()==r.state.root and item:getFullType()==entry.item:getFullType()
  and not entry.source:getItemById(item:getID()),'separate paid singleton did not reach exact root')
 r.finishes[#r.finishes+1]={index=index,id=item:getID(),sourceIndex=entry.slot,inRoot=true,succeeded=true,
  remainingGroups=0,transactionAfter=0}
end
function M.observe(r,queue)
 local current=queue.current
 if current and current.Type=='ISInventoryTransferAction'and current.destContainer==r.state.root then M.capture(r,current)end
 if r.transfers then
  for _,entry in ipairs(r.transfers)do
   if current==entry.action and current.action then
    entry.native=entry.native or current.action
    assert(entry.native==current.action,'separate native transfer allocation replaced')
   end
  end
 end
 if r.cancelled and current==r.executor then
  assert(current.action==r.transfers[2].native and current.transactionId==r.cancelTransaction,
   'separate active native allocation/transaction changed after request')
  local groups,group,items=singleton(current,paidItem(r,r.transfers[2],transaction(current)))
  assert(groups==r.cancelGroups and group==r.cancelGroup and items==r.cancelItems,'separate current payload allocation replaced')
 end
 if current==r.tail and current and current:isStarted()and current:getJobDelta()>0 then r.proof.tailProgress=true end
end
function M.intervene(r,queue,enqueueReader)
 if r.cancelled or not r.transfers or #r.finishes~=1 then return r.tail end
 local action=r.executor
 if queue.current~=action or not action:isStarted()then return end
 local progress=action:getJobDelta()
 if progress<0 or progress>=1 or(progress==0 and not isClient())then return end
 local t=transaction(action)
 if isClient()and(t.transaction==0 or t.done or t.rejected)then return end
 local first,current,deferred=r.transfers[1],r.transfers[2],r.transfers[3]
 current.native=current.native or assert(action.action,'separate active native allocation missing')
 assert(first.starts==1 and current.starts==1 and deferred.starts==0 and #r.begins==1
  and r.craftPerform==1 and r.craftComplete==(isClient()and 0 or 1), 'separate boundary lacks paid prefix/craft')
 assert(queue.queue[1]==action and queue.queue[2]==deferred.action and queue.queue[3]==r.wait and #queue.queue==3
  and not deferred.action.action and not deferred.action:isStarted()and not r.wait.action and not r.wait:isStarted()
  and r.wait.onCompleteFunc==r.waitCallback and r.wait.onCompleteArgs==r.waitArgs,'separate original suffix/wait changed')
 for _,entry in ipairs({current,deferred})do
  assert(entry.source:getItemById(entry.item:getID())==entry.item and entry.item:getContainer()==entry.source,
   'separate unperformed input left its original shelf')
 end
 for i=1,3 do assert(not r.state.root:getItemById(r.ids.materials[i]),'separate first craft material remains')end
 local baseline={};for _,id in ipairs(r.ids.baselineOutputIds)do baseline[id]=true end
 local outputs={};for i=0,r.state.root:getItems():size()-1 do local item=r.state.root:getItems():get(i)
  if item:getFullType()=='Base.WoodenStick2'and not baseline[item:getID()]then outputs[#outputs+1]=item:getID()end
 end
 assert(#outputs==1,'separate first output absent or duplicated');r.proof.priorOutputId=outputs[1]
 r.tail=enqueueReader();r.tailToken=assert(r.tail.toolkitQueueOperation)
 assert(r.tailToken~=r.token and queue.queue[4]==r.tail and #queue.queue==4 and not r.tail.action,
  'separate original independent reader admission differs')
 local groups,group,items=singleton(action,current.item)
 local workflow,pending=r.owner.progressiveCraftBatch,r.owner.ncPendingTransferIds
 r.cancelTransaction=t.transaction;r.proof.progress=progress
 r.proof.operationClick=Batch.click(queue,r.token)
 assert(queue.current==action and action.action==current.native and action.transactionId==t.transaction and action:isStarted()
  and r.token.toolkitCancelled==true and queue.toolkitCancel~=action,'separate header stopped or replaced active singleton')
 local afterGroups,afterGroup,afterItems=singleton(action,current.item)
 assert(afterGroups==groups and afterGroup==group and afterItems==items and queue.queue[1]==action
  and queue.queue[2]==deferred.action and queue.queue[3]==r.wait and queue.queue[4]==r.tail and #queue.queue==4
  and not deferred.action.action and not deferred.action:isStarted()and not r.wait.action and not r.tail.action
  and r.wait.onCompleteFunc==r.waitCallback and r.wait.onCompleteArgs==r.waitArgs
  and r.owner.progressiveCraftBatch==workflow and r.owner.ncPendingTransferIds==pending,
  'separate header changed original current/workflow/suffix/wait/reader')
 r.cancelGroups,r.cancelGroup,r.cancelItems=groups,group,items
 r.proof.activeSingletonRetained=true;r.proof.deferredRetainedUntilSettlement=true;r.proof.workflowRetained=true
 r.proof.waitRetained=true;r.proof.readerRetained=true;r.proof.nativeContinued=true;r.cancelled=true
 return r.tail
end
local function same(a,b)
 if type(a)~=type(b)then return false end
 if type(a)~='table'then return a==b end
 for key,value in pairs(a)do if not same(value,b[key])then return false end end
 for key in pairs(b)do if a[key]==nil then return false end end
 return true
end
function M.finish(r,authority)
 local p=r.proof
 local queue=ISTimedActionQueue.getTimedActionQueue(getPlayer())
 assert(queue.current~=r.transfers[3].action and queue.current~=r.wait,'separate deferred member became current')
 for _,member in ipairs(queue.queue)do
  assert(member~=r.transfers[3].action and member~=r.wait,'separate deferred transfer/wait was not retired')
 end
 assert(r.cancelled and #r.crafts==1 and #r.begins==2 and #r.finishes==2,'separate exact native execution trace differs')
 assert(r.transfers[1].starts==1 and r.transfers[2].starts==1 and r.transfers[3].starts==0
  and not r.transfers[3].action.action and not r.wait.action,'separate deferred transfer/wait allocated')
 assert(r.tailStarts==1 and r.tailFinish==1 and p.tailProgress and authority.tailRead,'separate original reader did not finish')
 assert(r.owner.progressiveCraftBatch==nil and r.owner.ncPendingTransferIds==nil and r.owner.ncIterationInputs==nil
  and r.owner.ncCurrentCraftConsumableIds==nil and #(r.owner.ncReturnEntries or {})==0
  and not r.logic:isCraftActionInProgress()and(r.owner.craftTimes or 0)==0,'separate owner retained stale preparation')
 assert(not r.returnWorker and r.wait.onCompleteFunc==r.waitCallback and r.wait.onCompleteArgs==r.waitArgs
  and p.walkingStarts==0 and p.deferredApproachStarts==0 and p.continuationScopeAbsent,
  'separate cancellation allocated PutBack, an approach or physical walking')
 local localState={player=getPlayer()};for key,value in pairs(r.ids)do localState[key]=value end
 local receipt=assert(F.verify(localState),'separate local exact endpoint verification failed')
 assert(same(receipt,authority)and authority.outputIds[1]==p.priorOutputId,'separate authority/client exact endpoints or output differ')
 local paid={[p.chosenIds[1]]=true,[p.chosenIds[2]]=true}
 p.finalRootIds={};p.finalSourceIds={}
 for i,entry in ipairs(receipt.materialStates)do
  if i>3 then
   assert(entry.rootCount==(paid[entry.id]and 1 or 0)and entry.sourceCount==(paid[entry.id]and 0 or 1),
    'separate exact paid/deferred material endpoint differs')
   local list=entry.rootCount==1 and p.finalRootIds or p.finalSourceIds;list[#list+1]=entry.id
  end
 end
 table.sort(p.finalRootIds);table.sort(p.finalSourceIds)
 p.transferStarts={r.transfers[1].starts,r.transfers[2].starts,r.transfers[3].starts}
 p.nativeTrace={begins=r.begins,finishes=r.finishes};p.transactionAtCancel=r.cancelTransaction
 p.craftPerform=r.craftPerform;p.craftComplete=r.craftComplete;p.tailStarts=r.tailStarts;p.tailFinish=r.tailFinish
 p.deferredPruned=true;p.panelCleared=true;p.waitRetired=true;p.noSecondCraft=true;p.noAutoPutBack=true
 local value={event='case',id=r.ids.case,status='passed',requested=3,actions=1,separatePickup=p,
  outcomeTrace=r.states,playerId=r.ids.playerId,interrupted=true,tokenCancelled=r.token.toolkitCancelled==true,
  stock={p4Absent=true,progressive=true,direct=false,all=true,returnWorker=false}}
 for key,entry in pairs(authority)do if key~='case'then value[key]=entry end end
 return value
end
return M
