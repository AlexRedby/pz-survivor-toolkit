local M={}
local Placement=require 'QueueNeatPlacement'
local run
function M.isCase(case)return case=='neat-edit-pending-returns'or Placement.keptCase(case)end
function M.reset()run=nil end
local function boundary()return {starts=0,performBegin=0,performFinish=0,stopBegin=0,stopFinish=0,succeeded=true}end
function M.start(player,state,ids,owner)
 assert(not run,'duplicate pending return fixture')
 assert(not owner.outputDestination or owner.outputDestination.mode=='inventory','pending return output mode differs')
 run={player=player,state=state,ids=ids,records={},placed=Placement.keptCase(ids.case),proof={transfers={},order={}}}
 if run.placed then run.proof.nativePlacedReturns=0 end
 for i,meta in ipairs(ids.toolMeta)do
  run.proof.transfers[i]={id=meta.id,bag=ids.bags[i],pickup=boundary(),putback=boundary()}
 end
end
function M.reader(action)
 assert(run and action.Type=='ISReadABook'and action.item==run.state.book,'pending return independent reader differs')
 run.reader=action
end
local function record(action)
 if not run or action.Type~='ISInventoryTransferAction'or not action.item then return end
 local prior=run.records[action];if prior then return prior end
 for i,meta in ipairs(run.ids.toolMeta)do if meta.id==action.item:getID()then
  local root=run.state.root;local bag=assert(root:getItemById(run.ids.bags[i])):getItemContainer()
  local source=run.placed and i==1 and ISInventoryPage.GetFloorContainer(run.player:getPlayerNum())or bag
  local role=action.srcContainer==source and action.destContainer==root and 'pickup'
   or action.srcContainer==root and action.destContainer==bag and 'putback'
  assert(role,'pending return escaped former endpoint')
  local trace=run.proof.transfers[i][role]
  assert(not trace.seen,'pending return transfer recreated or retried');trace.seen=true
  prior={trace=trace,role=role,id=meta.id};run.records[action]=prior;return prior
 end end
end
function M.event(action,stage,succeeded)
 if not run then return end
 if run.placed and action.Type=='NC_ReturnPlacedItemAction'then
  run.proof.nativePlacedReturns=run.proof.nativePlacedReturns+1;error('kept pending placement allocated a native return')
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
function M.tick(q,actions,boundaries)
 if not run or run.proof.keep then return end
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
 if run.placed then
  assert(first.item:getID()==run.ids.placement.id and first.placed==true and first.origin==first.entry.worldOrigin
   and first.destination==ISInventoryPage.GetFloorContainer(run.player:getPlayerNum()),'pending placed row lost exact stock origin')
  assert(Placement.matches(first.origin,run.ids.placement.pose),'pending placed row pose differs')
  proof.placedRow={id=first.item:getID(),placed=true,originalFloor=true,origin=assert(Placement.keptSnapshot(run.player,run.ids.placement,true)).hint}
 end
 proof.before=order(rows);proof.kept=first.item:getID();proof.remaining=second.item:getID()
 local panel=panelFor(q);local list=panel.list;list:setYScroll(0)
 if not run.placed then
 local source,sourceIndex=find(list,second.entry);local target,targetIndex=find(list,first.entry)
 local mouseX,mouseY=30,list:topOfItem(sourceIndex)+source.height/2
 local getX,getY=list.getMouseX,list.getMouseY
 list.getMouseX=function()return mouseX end;list.getMouseY=function()return mouseY end
 list:onMouseDown(mouseX,mouseY)
 local captured=list.dragPendingReturn and list.dragPendingReturn.entry==second.entry
 assert(captured and not list.dragAction,'pending drag did not capture exact virtual row')
 mouseY=list:topOfItem(targetIndex)+2;list:onMouseMove(0,-source.height)
 assert(list.dragPendingReturn and list.dragPendingReturn.entry==second.entry,'pending drag did not start')
 list:onMouseUp(mouseX,mouseY)
 list.getMouseX,list.getMouseY=getX,getY
 rows=api.pendingPutBack(run.player);proof.reordered=order(rows)
 assert(#rows==2 and rows[1].entry==second.entry and rows[2].entry==first.entry,'live stock return order unchanged')
 proof.move={source='ActionQueuePanel.pending',pressCaptured=true,releaseAccepted=true}
 end
 panel:update();local kept,index=find(list,first.entry)
 local x,y=list:cancelX()+12,list:topOfItem(index)+kept.height/2
 list:onMouseDown(x,y)
 assert(list.pressedPendingReturn and list.pressedPendingReturn.entry==first.entry,'pending X did not capture exact row')
 list:onMouseUp(x,y)
 rows=api.pendingPutBack(run.player)
 assert(#rows==1 and rows[1].entry==second.entry,'pending X kept wrong return entry')
 proof.keep={source='ActionQueuePanel.pending',pressCaptured=true,releaseAccepted=true}
 unsubmitted(q,job)
 proof.liveJobSame=worker.activeReturnJobs[run.player]==job
 proof.readerUnchanged=q.current==reader and reader.action==native and reader:isStarted()
 assert(proof.liveJobSame and proof.readerUnchanged,'pending edit replaced worker or reader')
 proof.bodyPaid=true;proof.noNativeBeforeEdit=true;proof.readerIndependent=true;proof.outputId=outputs[1]
end
function M.finish()
 assert(run and (run.placed or run.proof.move)and run.proof.keep,'pending return edit checkpoint absent')
 if run.placed then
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
