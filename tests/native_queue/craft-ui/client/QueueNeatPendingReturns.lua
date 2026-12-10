local M={}
local Placement=require 'QueueNeatPlacement'
local Sources=require 'QueueNeatPendingSources'
local run
function M.isCase(case)return case=='neat-edit-pending-returns'or Sources.isCase(case)or Placement.keptCase(case)or Placement.movingCase(case)end
function M.reset()run=nil end
local function boundary()return {starts=0,performBegin=0,performFinish=0,stopBegin=0,stopFinish=0,succeeded=true}end
function M.start(player,state,ids,owner)
 assert(not run,'duplicate pending return fixture')
 assert(not owner.outputDestination or owner.outputDestination.mode=='inventory','pending return output mode differs')
 run={player=player,state=state,ids=ids,records={},placed=Placement.keptCase(ids.case)or Placement.movingCase(ids.case),
  moving=Placement.movingCase(ids.case)or Sources.isCase(ids.case),endpoints=Sources.isCase(ids.case),square=player:getCurrentSquare(),proof={transfers={},order={}}}
 if run.endpoints then
  run.returnContainers={assert(Sources.source(player,ids.returnSources,1)),assert(Sources.source(player,ids.returnSources,2))}
  run.returnVehicle=assert(Sources.vehicle(ids.returnSources));run.returnPart=run.returnContainers[2]:getVehiclePart()
  run.returnVehicleSquare=assert(run.returnVehicle:getCurrentSquare())
 end
 if run.placed then run.proof.nativePlacedReturns=0 end
 if run.moving then
  local sq=run.square
  run.proof.position={x=sq:getX(),y=sq:getY(),z=sq:getZ(),sameTile=true,walkingStarts=0}
  if not run.endpoints then run.proof.sourceDirect=true end
 end
 for i,meta in ipairs(ids.toolMeta)do
  run.proof.transfers[i]={id=meta.id,bag=ids.bags[i],pickup=boundary(),putback=boundary()}
 end
end
function M.reader(action)
 assert(run and action.Type=='ISReadABook'and action.item==run.state.book,'pending return independent reader differs')
 run.reader=action
end
local function record(action)
 if not run or not action.item or(action.Type~='ISInventoryTransferAction'and action.Type~='NC_ReturnPlacedItemAction')then return end
 local prior=run.records[action];if prior then return prior end
 for i,meta in ipairs(run.ids.toolMeta)do if meta.id==action.item:getID()then
  local root=run.state.root;local bag=run.endpoints and assert(Sources.source(run.player,run.ids.returnSources,i))or assert(root:getItemById(run.ids.bags[i])):getItemContainer()
  local source=run.placed and i==1 and ISInventoryPage.GetFloorContainer(run.player:getPlayerNum())or bag
  local role=run.moving and i==1 and action.Type=='NC_ReturnPlacedItemAction'and 'putback'
   or action.srcContainer==source and action.destContainer==root and 'pickup'
   or action.srcContainer==root and action.destContainer==bag and 'putback'
  assert(role,'pending return escaped former endpoint')
  local trace=run.proof.transfers[i][role]
  assert(not trace.seen,'pending return transfer recreated or retried');trace.seen=true
  if run.moving and role=='putback'then
   local worker=require 'Neat_Crafting/NC_VanillaInputTransfer'
   local job=worker.activeReturnJobs[run.player]
   assert(job==run.job and job.entries[job.index]==run.entries[meta.id]
    and(not job.pending or job.pending.action==action and job.pending.entry==run.entries[meta.id]),'pending return did not come from exact original stock worker')
  end
  prior={trace=trace,role=role,id=meta.id};run.records[action]=prior;return prior
 end end
end
function M.event(action,stage,succeeded)
 if not run then return end
 if run.moving and stage=='starts'and(action.Type=='ISWalkToTimedAction'or action.Type=='ISPathFindAction'or action.Type=='ISWalkToTimedActionF')then
  run.proof.position.walkingStarts=run.proof.position.walkingStarts+1
 end
 if run.placed and action.Type=='NC_ReturnPlacedItemAction'then
  if not run.moving then error('kept pending placement allocated a native return')end
  if stage=='starts'then run.proof.nativePlacedReturns=run.proof.nativePlacedReturns+1 end
 end
 if action==run.reader then
  if stage=='starts'then run.proof.order[#run.proof.order+1]='reader'end
  return
 end
 local r=record(action);if not r then return end
 r.trace[stage]=r.trace[stage]+1
 if stage=='starts'and r.role=='putback'then run.proof.order[#run.proof.order+1]=r.id end
 if stage=='performFinish'or stage=='stopFinish'then r.trace.succeeded=r.trace.succeeded and succeeded==true end
end
local function panelFor(q)
 local Toolkit=PZSurvivorToolkit;Toolkit.ActionQueuePanel.refresh()
 local windows=UIManager.getUI()
 for i=0,windows:size()-1 do
  local element=windows:get(i);local panel=element and element.getTable and element:getTable()
  if type(panel)=='table'and getmetatable(panel)==Toolkit.ActionQueuePanel and panel.queue==q and panel:getIsVisible()then
   panel:update();return panel
  end
 end
 error('pending return queue panel absent')
end
local function find(list,entry)
 for i,row in ipairs(list.items)do if row.neatPending and row.neatPending.entry==entry then return row,i end end
 error('exact pending return virtual row absent')
end
local function order(rows)
 local out={};for _,row in ipairs(rows)do out[#out+1]=row.item:getID()end;return out
end
local function unsubmitted(q,job)
 assert(not job.pending,'pending return already has a native transfer')
 for _,action in ipairs(q.queue)do
  assert(not run.placed or action.Type~='NC_ReturnPlacedItemAction','pending placed return already allocated a native action')
  if action.Type=='ISInventoryTransferAction'and action.item then
   for _,meta in ipairs(run.ids.toolMeta)do assert(action.item:getID()~=meta.id,'pending return already allocated a transfer')end
  end
 end
 for _,entry in ipairs(run.proof.transfers)do assert(not entry.putback.seen,'pending return started before edit')end
 for _,meta in ipairs(run.ids.toolMeta)do
  local item=assert(run.state.root:getItemById(meta.id));assert(item:getContainer()==run.state.root,'pending tool left root before edit')
 end
end
local function drag(panel,sourceEntry,targetEntry)
 panel:update();local list=panel.list;list:setYScroll(0)
 local source,sourceIndex=find(list,sourceEntry);local target,targetIndex=find(list,targetEntry)
 local mouseX,mouseY=30,list:topOfItem(sourceIndex)+source.height/2
 local getX,getY=list.getMouseX,list.getMouseY
 list.getMouseX=function()return mouseX end;list.getMouseY=function()return mouseY end
 list:onMouseDown(mouseX,mouseY)
 assert(list.dragPendingReturn and list.dragPendingReturn.entry==sourceEntry and not list.dragAction,
  'pending drag did not capture exact virtual row')
 mouseY=list:topOfItem(targetIndex)+2;list:onMouseMove(0,-source.height)
 assert(list.dragPendingReturn and list.dragPendingReturn.entry==sourceEntry,'pending drag did not start')
 list:onMouseUp(mouseX,mouseY)
 list.getMouseX,list.getMouseY=getX,getY
 local rows=PZSurvivorToolkit.ActionQueueNeatCraft.pendingPutBack(run.player)
 assert(#rows==2 and rows[1].entry==sourceEntry and rows[2].entry==targetEntry,'live stock return order unchanged')
 return {source='ActionQueuePanel.pending',pressCaptured=true,releaseAccepted=true},order(rows)
end
local function position()
 if not run.moving then return end
 local proof=run.proof.position;proof.sameTile=proof.sameTile and run.player:getCurrentSquare()==run.square
 if run.endpoints then
  for i,source in ipairs(run.returnContainers)do
   assert(Sources.source(run.player,run.ids.returnSources,i)==source,'pending original return container replaced')
  end
  assert(Sources.vehicle(run.ids.returnSources)==run.returnVehicle and run.returnContainers[2]:getVehiclePart()==run.returnPart,
   'pending original vehicle or cargo part replaced')
  assert(run.returnVehicle:getCurrentSquare()==run.returnVehicleSquare,'pending original vehicle square changed after setup')
  local endpoints,problem=Sources.snapshot(run.player,run.ids.returnSources)
  run.proof.returnSources=assert(endpoints,problem)
  assert(proof.sameTile and proof.walkingStarts==0,'pending source return walked')
  return
 end
 for _,id in ipairs(run.ids.bags)do
  local bag=assert(run.state.root:getItemById(id),'pending original source bag absent')
  run.proof.sourceDirect=run.proof.sourceDirect and bag:getContainer()==run.state.root
 end
 assert(proof.sameTile and proof.walkingStarts==0 and run.proof.sourceDirect,'pending placed return walked or lost direct source')
end
function M.tick(q,actions,boundaries)
 if not run then return end
 position()
 if run.proof.keep or run.proof.moves then return end
 local worker=require 'Neat_Crafting/NC_VanillaInputTransfer'
 local job=worker.activeReturnJobs[run.player];if not job then return end
 local reader=assert(run.reader);local native=reader.action
 if q.current~=reader or not native or not reader:isStarted()then return end
 assert(reader.toolkitQueueOperation~=actions[1].toolkitQueueOperation,'pending return reader joined craft')
 assert(#actions==1 and boundaries.perform==1 and boundaries.complete==(isClient()and 0 or 1),'pending return body payment differs')
 unsubmitted(q,job)
 local root=run.state.root;assert(not root:getItemById(run.ids.materials[1]),'pending return material unpaid')
 local baseline={};for _,id in ipairs(run.ids.baselineOutputIds)do baseline[id]=true end
 local outputs={}
 for i=0,root:getItems():size()-1 do local item=root:getItems():get(i)
  if item:getFullType()=='Base.WoodenStick2'and not baseline[item:getID()]then outputs[#outputs+1]=item:getID()end
 end
 assert(#outputs==1,'pending return paid output differs')
 local api=PZSurvivorToolkit.ActionQueueNeatCraft
 local rows=api.pendingPutBack(run.player);assert(rows and #rows==2,'earned pending return rows differ')
 assert(rows[1].job==job and rows[2].job==job,'pending rows do not reference live worker')
 local first,second=rows[1],rows[2];local proof=run.proof
 if run.endpoints then
  for i,row in ipairs(rows)do
   assert(row.destination==Sources.source(run.player,run.ids.returnSources,i)and row.entry.originalContainer==row.destination,
    'pending row lost exact nested or vehicle original container')
  end
 end
 if run.placed then
  assert(first.item:getID()==run.ids.placement.id and first.placed==true and first.origin==first.entry.worldOrigin
   and first.destination==ISInventoryPage.GetFloorContainer(run.player:getPlayerNum()),'pending placed row lost exact stock origin')
  assert(Placement.matches(first.origin,run.ids.placement.pose),'pending placed row pose differs')
  proof.placedRow={id=first.item:getID(),placed=true,originalFloor=true,origin=assert(Placement.keptSnapshot(run.player,run.ids.placement,true)).hint}
  if run.moving then
   assert(first.movable==true,'pending placed return lacks no-walk admission')
   proof.placedRow.movable=true
  end
 end
 proof.before=order(rows)
 local panel=panelFor(q);local list=panel.list
 if run.moving then
  assert(first.item:getID()==run.ids.toolMeta[1].id and second.item:getID()==run.ids.toolMeta[2].id,
   'pending original Hammer/Saw order differs')
  run.job=job;run.entries={[first.item:getID()]=first.entry,[second.item:getID()]=second.entry}
  proof.moves={};proof.dragOrders={}
  -- Exercise both directions and restore stock order before the final desired drag.
  for i,pair in ipairs({{second.entry,first.entry},{first.entry,second.entry},{second.entry,first.entry}})do
   proof.moves[i],proof.dragOrders[i]=drag(panel,pair[1],pair[2]);unsubmitted(q,job)
  end
 else
  proof.kept=first.item:getID();proof.remaining=second.item:getID()
  if not run.placed then proof.move,proof.reordered=drag(panel,second.entry,first.entry)end
  panel:update();local kept,index=find(list,first.entry)
  local x,y=list:cancelX()+12,list:topOfItem(index)+kept.height/2
 list:onMouseDown(x,y)
 assert(list.pressedPendingReturn and list.pressedPendingReturn.entry==first.entry,'pending X did not capture exact row')
 list:onMouseUp(x,y)
 rows=api.pendingPutBack(run.player)
 assert(#rows==1 and rows[1].entry==second.entry,'pending X kept wrong return entry')
 proof.keep={source='ActionQueuePanel.pending',pressCaptured=true,releaseAccepted=true}
 end
 unsubmitted(q,job)
 proof.liveJobSame=worker.activeReturnJobs[run.player]==job
 proof.readerUnchanged=q.current==reader and reader.action==native and reader:isStarted()
 assert(proof.liveJobSame and proof.readerUnchanged,'pending edit replaced worker or reader')
 proof.bodyPaid=true;proof.noNativeBeforeEdit=true;proof.readerIndependent=true;proof.outputId=outputs[1]
end
function M.finish()
 assert(run and(run.moving and run.proof.moves or(run.placed or run.proof.move)and run.proof.keep),'pending return edit checkpoint absent')
 position()
 if run.placed and not run.moving then
  local q=ISTimedActionQueue.getTimedActionQueue(run.player)
  assert(#q.queue==0 and not require('Neat_Crafting/NC_VanillaInputTransfer').isReturningInputs(run.player),'kept placement inspected before Saw completion')
  local item=assert(run.state.root:getItemById(run.ids.placement.id))
  assert(Placement.keptSnapshot(run.player,run.ids.placement,true),'kept placement hint lost before manual option')
  local menu=ISContextMenu.get(run.player:getPlayerNum(),20,20)
  NC_ReturnToPlace.onFillInventoryObjectContextMenu(run.player:getPlayerNum(),menu,{item})
  local option=assert(menu:getOptionFromName(getText('UI_NC_ReturnToOriginalPlace')),'kept placement native manual entry absent')
  local proof=require 'PZSurvivorToolkit/SourceProof'
  assert(option.onSelect==NC_ReturnToPlace.onContextReturn and option.target==item and option.param1==run.player:getPlayerNum()
   and not option.notAvailable and proof.closure(NC_ReturnToPlace.onFillInventoryObjectContextMenu,'NC_ReturnToPlace.lua')
   and proof.closure(option.onSelect,'NC_ReturnToPlace.lua'),'kept placement native manual entry changed or disabled')
  menu:setVisible(false)
  run.proof.manual={source='NC_ReturnToPlace.onFillInventoryObjectContextMenu',label='UI_NC_ReturnToOriginalPlace',
   id=item:getID(),enabled=true,callbackBound=true,afterSaw=true,dispatched=false}
 end
 for _,entry in ipairs(run.proof.transfers)do entry.pickup.seen=nil;entry.putback.seen=nil end
 return run.proof
end
return M
