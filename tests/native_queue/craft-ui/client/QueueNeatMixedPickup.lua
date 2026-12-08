-- Observe the separate original executor after the native same-source run.
local M={}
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
 assert(not r.separate or action~=r.separate.action,'mixed deferred separate executor started')
end
function M.observe(r,queue)
 if not r.separate then return end
 local action=r.separate.action
 assert(not action.action and not action:isStarted(),'mixed deferred separate executor allocated')
 if r.cancelled and queue.current==r.executor then
  M.pending(r,queue)
  assert(queue.queue[3]==r.wait and queue.queue[4]==r.tail and #queue.queue==4
   and not r.wait.action and not r.tail.action,'mixed original suffix did not survive until native drain')
 end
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
