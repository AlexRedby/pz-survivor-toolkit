-- Observe the separate original executor after the native same-source run.
local M={}
local F=require 'QueueNeatMergedFixture'
function M.capture(r,queue)
 local id=r.proof.chosenIds[5]
 local source=assert(require('QueueNeatWorldSource').fixed(r.ids.worldSources[2],getPlayer()))
 local item=assert(source:getItemById(id));local found
 for _,action in ipairs(queue.queue)do
  if action.Type=='ISInventoryTransferAction'and action.srcContainer==source and action.item:getID()==id then
   assert(not found,'mixed separate executor duplicated');found=action
  end
 end
 local action=assert(found,'mixed original separate executor absent')
 local groups=action.queueList;local group=groups and groups[1];local items=group and group.items
 assert(action~=r.executor and action.item==item and item:getFullType()=='Base.Rope'
  and item:getContainer()==source and action.destContainer==r.state.root and action.toolkitQueueOperation==r.token
  and not action.action and not action:isStarted()and #groups==1 and #items==1 and items[1]==item,
  'mixed separate stock singleton identity or allocation differs')
 r.separate={action=action,item=item,source=source,groups=groups,group=group,items=items}
 r.proof.sourceSequence={1,1,1,2};r.proof.separateId=id;r.proof.separateOriginal=true
end
function M.pending(r,queue)
 local s=assert(r.separate);local action=s.action
 assert(queue.queue[1]==r.executor and queue.queue[2]==action and not action.action and not action:isStarted()
  and action.queueList==s.groups and #s.groups==1 and s.groups[1]==s.group and s.group.items==s.items
  and #s.items==1 and s.items[1]==s.item and action.item==s.item and action.srcContainer==s.source
  and action.destContainer==r.state.root and action.toolkitQueueOperation==r.token
  and s.source:getItemById(r.proof.separateId)==s.item and s.item:getContainer()==s.source,
  'mixed separate original row allocated, replaced, removed or paid before settlement')
end
function M.started(r,action)
 if F.laterInputReady(r.ids.case)and r.separate and action==r.separate.action then
  local s=r.separate;s.starts=(s.starts or 0)+1;s.native=action.action
  assert(s.starts==1 and #r.finishes==3,'mixed input-ready separate executor started before A settled or replayed')
  return
 end
 assert(not r.separate or action~=r.separate.action,'mixed deferred separate executor started')
end
function M.observe(r,queue)
 if not r.separate or F.laterInputReady(r.ids.case)then return end
 local action=r.separate.action
 assert(not action.action and not action:isStarted(),'mixed deferred separate executor allocated')
 if r.cancelled and queue.current==r.executor then
  M.pending(r,queue)
  assert(queue.queue[3]==r.wait and queue.queue[4]==r.tail and #queue.queue==4
   and not r.wait.action and not r.tail.action,'mixed original suffix did not survive until native drain')
 end
end
function M.begin(r,action,phase)
 local s=r.separate
 if not s or action~=s.action or phase~='perform'then return end
 s.native=s.native or assert(action.action,'mixed input-ready separate native allocation missing')
 local id=r.proof.separateId;local t=action.transactionId or 0
 local done=isClient()and t~=0 and isItemTransactionDone(t)==true or false
 local rejected=isClient()and t~=0 and isItemTransactionRejected(t)==true or false
 local item=done and not rejected and r.state.root:getItemById(id)or s.item
 assert(item and item:getID()==id and item:getFullType()==s.item:getFullType()
  and action.action==s.native and s.starts==1 and #r.begins==3 and #r.finishes==3
  and action.toolkitQueueOperation==r.token and action.srcContainer==s.source and action.destContainer==r.state.root
  and action.queueList==s.groups and #s.groups==1 and s.groups[1]==s.group and s.group.items==s.items
  and #s.items==1 and s.items[1]==item and action.item==item,
  'mixed input-ready original separate allocation or canonical payload differs')
 if isClient()then assert(t~=0 and done and not rejected,'mixed input-ready separate Host receipt not Done')end
 r.begins[#r.begins+1]={id=id,groups=1,payloadIds={id},transaction=t,done=done,rejected=rejected}
 return true
end
function M.finished(r,action,phase,succeeded)
 local s=r.separate
 if not s or action~=s.action or phase~='perform'then return end
 local item=assert(r.state.root:getItemById(r.proof.separateId))
 assert(succeeded and action.action==s.native and action.item==item and item:getContainer()==r.state.root
  and item:getFullType()==s.item:getFullType()and not s.source:getItemById(item:getID())
  and action.queueList==s.groups and #s.groups==0 and(action.transactionId or 0)==0
  and #r.finishes==3 and #r.begins==4,'mixed input-ready separate executor did not settle once at exact root')
 r.finishes[#r.finishes+1]={id=item:getID(),payloadIds={item:getID()},inRoot=true,succeeded=true,remainingGroups=0,transactionAfter=0}
end
function M.finish(r)
 local queue=ISTimedActionQueue.getTimedActionQueue(getPlayer());local s=assert(r.separate)
 assert(not s.action.action and not s.action:isStarted()and not r.wait.action
  and s.source:getItemById(r.proof.separateId)==s.item and s.item:getContainer()==s.source,
  'mixed deferred separate item left its shelf or its executor allocated')
 for _,action in ipairs(queue.queue)do
  assert(action~=s.action and action~=r.wait,'mixed deferred separate row or wait did not retire')
 end
 assert(queue.current~=s.action and queue.current~=r.wait,'mixed deferred separate row or wait became current')
 r.proof.separateStarts=0;r.proof.separateUnallocated=true;r.proof.separateRetired=true
end
return M
