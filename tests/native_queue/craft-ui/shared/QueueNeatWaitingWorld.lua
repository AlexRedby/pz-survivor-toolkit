-- Waiting single craft with distinct directly adjacent fixed furniture sources.
local F={}
local World=require 'QueueNeatWorldSource'
function F.isCase(case)return case=='neat-move-waiting-world-tools'end
local function receipt(spec,sourceCount,rootCount)
 local value={};for key,item in pairs(spec)do value[key]=item end
 value.sourceCount=sourceCount;value.rootCount=rootCount;value.totalCount=sourceCount+rootCount
 value.direct=true;value.adjacent=true;value.unlocked=true;value.reachable=true
 return value
end
function F.unpaid(run,player,ids,members,panel)
 local root=player:getInventory();local proof={}
 if not run.worldInput then
  run.worldInput={square=player:getCurrentSquare(),sources={},items={},pickups={},approaches={},starts={},finishes={},
   approachRecords={},approachArgs={},approachResolvers={},walkingStarts=0,panel=panel,returned={}}
 end
 local original=run.worldInput
 assert(player:getCurrentSquare()==original.square,'world waiting move changed its source position')
 for i,spec in ipairs(ids.worldSources)do
  local source=assert(World.fixed(spec,player,original.sources[i]),'world waiting move replaced its original fixed furniture')
  local item=assert(source:getItemById(spec.id));local pickup,approach
  assert(item:getContainer()==source and item:getFullType()==ids.toolMeta[i].kind and item:getCondition()==ids.toolMeta[i].condition
   and source:getItems():size()==1,'world waiting move changed its exact unpaid canonical item')
  for index,member in ipairs(members)do
   if member.Type=='ISInventoryTransferAction'and member.item:getID()==spec.id then pickup,approach=member,members[index-1]end
  end
  assert(pickup and approach and pickup.srcContainer==source and pickup.destContainer==root
   and pickup.item==item and not pickup.action and not pickup.started and not pickup:isStarted()
   and not approach.action and not approach:isStarted()
   and PZSurvivorToolkit.ActionQueueApproach.isContainer(approach,source,player),'world waiting move lost its original unstarted source approach/pickup')
  if original.sources[i]then
   assert(original.items[i]==item and original.pickups[i]==pickup and original.approaches[i]==approach
    and approach.toolkitQueueCommand==original.approachRecords[i]and approach.args==original.approachArgs[i]
    and approach.addActionsFunction==original.approachResolvers[i],'world waiting move replaced native source members')
  else
   original.sources[i],original.items[i],original.pickups[i],original.approaches[i]=source,item,pickup,approach
   original.approachRecords[i],original.approachArgs[i],original.approachResolvers[i]=approach.toolkitQueueCommand,approach.args,approach.addActionsFunction
   original.starts[i],original.finishes[i]=0,0
  end
  proof[i]=receipt(spec,1,0)
 end
 assert(original.sources[1]~=original.sources[2],'world waiting fixture must not introduce native merged pickups')
 for _,id in ipairs(ids.materials)do local item=assert(root:getItemById(id));assert(item:getContainer()==root,'world waiting move paid its material')end
 return proof
end
function F.started(run,action)
 local original=run.worldInput;if not original then return end
 for i,approach in ipairs(original.approaches)do if action==approach then original.starts[i]=original.starts[i]+1 end end
 if action.Type=='ISWalkToTimedAction'or action.Type=='ISWalkToTimedActionF'or action.Type=='ISPathFindAction'then
  original.walkingStarts=original.walkingStarts+1
 end
end
function F.finished(run,action,phase,succeeded)
 local original=run.worldInput;if not original or phase~='perform'then return end
 for i,approach in ipairs(original.approaches)do if action==approach then
  assert(succeeded and approach.toolkitQueueCommand==original.approachRecords[i]and approach.args==original.approachArgs[i]
   and approach.addActionsFunction==original.approachResolvers[i],'world waiting original approach changed or failed')
  original.finishes[i]=original.finishes[i]+1
 end end
end
function F.transfer(run,action,ids)
 local original=run.worldInput;if not original then return end
 for i,spec in ipairs(ids.worldSources)do if action.item and action.item:getID()==spec.id then
  local source=assert(World.fixed(spec,action.character,original.sources[i]))
  local root=action.character:getInventory()
  if action.destContainer==root then
   assert(action==original.pickups[i]and action.srcContainer==source,'world waiting pickup was reconstructed or changed source')
  else
   assert(action.srcContainer==root and action.destContainer==source and action.allowMissingItems
    and action.onCompleteFunc==NC_ReturnToPlace.onContainerTransferComplete,'world waiting native return changed endpoint/callback')
   local job=assert(NC_VanillaInputTransfer.activeReturnJobs[action.character])
   local entry=assert(job.entries[job.index])
   assert(job.panel==original.panel and entry.itemId==spec.id and entry.originalContainer==source
    and(not job.pending or job.pending.action==action and job.pending.entry==entry),'world waiting return lost exact stock owner/entry')
   assert(not original.returned[i]or original.returned[i]==action,'world waiting stock return was recreated')
   original.returned[i]=action
  end
 end end
end
function F.finish(run,player,ids)
 local original=assert(run.worldInput);local approaches={}
 for i,spec in ipairs(ids.worldSources)do
  assert(original.returned[i],'world waiting exact stock return absent')
  approaches[i]={id=spec.id,starts=original.starts[i],finishes=original.finishes[i],original=true}
 end
 return {sameTile=player:getCurrentSquare()==original.square,walkingStarts=original.walkingStarts,
  approaches=approaches,stockReturnsExact=true}
end
function F.verify(state)
 local result={}
 for i,spec in ipairs(state.worldSources)do
  local source=World.fixed(spec,state.player,state.worldContainers[i]);if not source then return nil,'world waiting original furniture changed'end
  local item=source:getItemById(spec.id);local meta=state.toolMeta[i]
  if not item or item:getContainer()~=source or item:getFullType()~=meta.kind or item:getCondition()~=meta.condition
   or state.root:getItemById(spec.id)or source:getItems():size()~=1 then return nil,'world waiting exact stock return endpoint differs'end
  result[i]=receipt(spec,1,0)
 end
 return result
end
function F.cleanup(state)
 assert(state.verified and F.verify(state),'world waiting cleanup needs verified exact return endpoints')
 for _,spec in ipairs(state.worldSources)do local object=assert(World.object(spec));object:getSquare():transmitRemoveItemFromSquare(object)end
end
return F
