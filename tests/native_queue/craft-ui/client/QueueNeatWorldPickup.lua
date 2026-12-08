local World=require 'QueueNeatWorldSource'
local F={}
local run
function F.reset()run=nil end
function F.capture(queue,ids,state)
 local pickups,approaches,wait={},{},nil
 for _,action in ipairs(queue.queue)do
  if action.Type=='ISInventoryTransferAction'then
   pickups[#pickups+1]=action
  elseif action.Type=='NC_InputTransferWait'then
   assert(not wait,'world pickup original wait duplicated');wait=action
  elseif action.Type=='ISQueueActionsAction'then
   approaches[#approaches+1]=action
  else error('world pickup producer queued unexpected member '..tostring(action.Type))end
 end
 assert(#pickups==2 and pickups[1]~=pickups[2]and #approaches==2 and approaches[1]~=approaches[2]and wait,
  'adjacent world pickup requires distinct original transfers and deferred container approaches')
 local sources={}
 for i,action in ipairs(pickups)do
  sources[i]=assert(World.fixed(ids.worldSources[i],getPlayer()))
  assert(action.item:getID()==ids.toolMeta[i].id and action.srcContainer==sources[i]and action.destContainer==state.root,
   'world pickup original native order/source differs')
  assert(PZSurvivorToolkit.ActionQueueApproach.isContainer(approaches[i],sources[i],getPlayer())
   and queue.queue[i*2-1]==approaches[i]and queue.queue[i*2]==action,
   'world pickup original deferred source approach differs')
 end
 assert(sources[1]~=sources[2]and wait.action==nil and not wait:isStarted(),'world pickup distinct sources/wait differ')
 run={pickups=pickups,sources=sources,approaches=approaches,wait=wait,callback=wait.onCompleteFunc,args=wait.onCompleteArgs,
  approachRecords={approaches[1].toolkitQueueCommand,approaches[2].toolkitQueueCommand},
  approachResolvers={approaches[1].addActionsFunction,approaches[2].addActionsFunction},
  approachArgs={approaches[1].args,approaches[2].args},approachFinishes={0,0},
  -- Lifecycle.started precedes native allocation. The initial head can
  -- already own its native action when the fixture first sees this queue.
  approachStarts={approaches[1].action and 1 or 0,approaches[2].action and 1 or 0},
  pendingPerform=pickups[2].perform,pendingStop=pickups[2].stop,
  starts={pickups[1].action and 1 or 0,pickups[2].action and 1 or 0},walkingStarts=0}
end
function F.started(action)
 if not run then return end
 for i,pickup in ipairs(run.pickups)do if action==pickup then run.starts[i]=run.starts[i]+1 end end
 for i,approach in ipairs(run.approaches)do if action==approach then run.approachStarts[i]=run.approachStarts[i]+1 end end
 if action.Type=='ISWalkToTimedAction'or action.Type=='ISWalkToTimedActionF'or action.Type=='ISPathFindAction'then
  run.walkingStarts=run.walkingStarts+1
 end
end
local function sameApproach(r,i)
 local action=r.approaches[i]
 return action.toolkitQueueCommand==r.approachRecords[i]and action.addActionsFunction==r.approachResolvers[i]
  and action.args==r.approachArgs[i]and PZSurvivorToolkit.ActionQueueApproach.isContainer(action,r.sources[i],getPlayer())
end
function F.finished(action,phase,succeeded)
 if not run or phase~='perform'then return end
 for i,approach in ipairs(run.approaches)do if action==approach then
  assert(succeeded and sameApproach(run,i),'original world deferred approach was replaced or failed')
  run.approachFinishes[i]=run.approachFinishes[i]+1
 end end
end
function F.cancel(queue,current,ids,state,tail,tokenRef,click,allProof,trace)
 local r=assert(run);local pending=r.pickups[2];local wait=r.wait;local approach=r.approaches[2]
 assert(current==r.pickups[1]and queue.queue[1]==current and queue.queue[2]==approach and queue.queue[3]==pending
  and queue.queue[4]==wait and queue.queue[5]==tail and #queue.queue==5,
  'world pickup original native lineup changed before cancellation')
 for i,action in ipairs(r.pickups)do
  assert(World.fixed(ids.worldSources[i],getPlayer(),r.sources[i])and action.srcContainer==r.sources[i]
   and action.item:getContainer()==r.sources[i]and r.sources[i]:getItemById(ids.toolMeta[i].id)==action.item
   and action.destContainer==state.root and action.toolkitQueueOperation==current.toolkitQueueOperation,
   'world pickup exact unpaid sources/operation changed')
  local group=assert(action.queueList and action.queueList[1])
  assert(#action.queueList==1 and #group.items==1 and group.items[1]==action.item,'world native transfer was merged')
 end
 assert(r.approachStarts[1]==1 and r.approachFinishes[1]==1 and r.approachStarts[2]==0 and r.approachFinishes[2]==0,
  'world approach lifecycle differs: '..table.concat(r.approachStarts,',')..' starts, '..table.concat(r.approachFinishes,',')..' finishes')
 assert(sameApproach(r,1)and sameApproach(r,2)and not approach.action and not approach:isStarted(),
  'world approach callback changed or pending approach began early')
 assert(r.starts[1]==1 and r.starts[2]==0 and r.walkingStarts==0 and not pending.action and not pending:isStarted(),
  'world pickup lifecycle differs: '..table.concat(r.starts,',')..' starts, '..r.walkingStarts..' walks')
 assert(not wait.action and not wait:isStarted()and wait.onCompleteFunc==r.callback and wait.onCompleteArgs==r.args
  and not tail.action and not tail:isStarted(),'world wait callback changed or pending wait/reader began early')
 local token=current.toolkitQueueOperation;local native=assert(current.action);local transaction=current.transactionId or 0
 local item=current.item;local perform=current.perform;local stop=current.stop
 local proof={groupToken=tokenRef(token),pickupTokens={{id=item:getID(),token=tokenRef(token)}},
  waitToken=tokenRef(wait.toolkitQueueOperation),tailToken=tokenRef(tail.toolkitQueueOperation),
  completedPickupIds={},pickupId=item:getID(),sourceWorld=ids.worldSources[1],pendingWorld=ids.worldSources[2],
  pendingPickupId=pending.item:getID(),physicallyUnpaid=true,bodyAbsent=true,transactionAtCancel=transaction,nativeTrace=trace,
  singleton=true,readyBarrier=true,distinctTransfers=true,distinctApproaches=r.approachRecords[1]~=r.approachRecords[2],
  approachCounts={1,1},approachStarts={1,0},approachFinishes={1,0},pendingApproachUnallocated=true,
  walkingStarts=0,pendingStarts=0,
  pendingUnallocated=true,sourceWorldFixed=true,all=allProof}
 proof.operationClick=click(queue,token);proof.cancelAllowed=true
 proof.nativeContinued=queue.current==current and current.action==native and current:isStarted()and current.item==item
  and current.transactionId==transaction and current.srcContainer==item:getContainer()and current.perform==perform and current.stop==stop
 proof.pendingRetainedAtClick=queue.queue[2]==approach and queue.queue[3]==pending and sameApproach(r,2)
  and not approach.action and not approach:isStarted() and pending.perform==r.pendingPerform and pending.stop==r.pendingStop
  and not pending.action and not pending:isStarted()and pending.item:getContainer()==r.sources[2]
 assert(proof.nativeContinued and proof.pendingRetainedAtClick and queue.queue[4]==wait and queue.queue[5]==tail
  and wait.onCompleteFunc==r.callback and wait.onCompleteArgs==r.args,'world cancellation changed original native lineup')
 r.proof=proof
 return proof,wait
end
function F.finish(queue)
 local r=assert(run);local proof=assert(r.proof);local pending=r.pickups[2]
 assert(r.starts[1]==1 and r.starts[2]==0 and r.walkingStarts==0 and not pending.action and not pending:isStarted()
  and pending.perform==r.pendingPerform and pending.stop==r.pendingStop,'world pending pickup was started or rewritten')
 assert(r.approachStarts[1]==1 and r.approachFinishes[1]==1 and r.approachStarts[2]==0 and r.approachFinishes[2]==0
  and sameApproach(r,2)and not r.approaches[2].action and not r.approaches[2]:isStarted(),
  'world pending deferred approach was started or rewritten')
 for _,action in ipairs(queue.queue)do
  assert(action~=pending and action~=r.wait and action~=r.approaches[2],'world pending pickup/wait survived cancellation drain')
 end
 proof.pendingRemoved=true;proof.pendingApproachRemoved=true;proof.pendingStarts=r.starts[2];proof.walkingStarts=r.walkingStarts
end
return F
