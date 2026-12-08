local M={}
local run
function M.isMoveCase(case)return case=='neat-move-active-return'end
function M.isCase(case)return case=='neat-keep-tool-return'or M.isMoveCase(case)end
function M.reset()run=nil end
local function boundary()return {starts=0,performBegin=0,performFinish=0,stopBegin=0,stopFinish=0,succeeded=true}end
function M.start(player,state,ids,owner)
 assert(not run,'duplicate Neat keep return dispatch')
 assert(not owner.outputDestination or owner.outputDestination.mode=='inventory','Neat keep return output destination differs')
 local proof={outputMode='inventory',transfers={},order={}}
 run={player=player,state=state,ids=ids,owner=owner,proof=proof,records={},moving=M.isMoveCase(ids.case)}
 for i,meta in ipairs(ids.toolMeta)do
  proof.transfers[i]={id=meta.id,bag=ids.bags[i],pickup=boundary(),putback=boundary()}
 end
end
local function record(action)
 if not run then return end
 local existing=run.records[action];if existing then return existing end
 if action.Type~='ISInventoryTransferAction'or not action.item then return end
 for i,meta in ipairs(run.ids.toolMeta)do if meta.id==action.item:getID()then
  local root=run.state.root;local bag=assert(root:getItemById(run.ids.bags[i])):getItemContainer()
  local role=action.srcContainer==bag and action.destContainer==root and 'pickup'
   or action.srcContainer==root and action.destContainer==bag and 'putback'
  assert(role,'Neat keep transfer escaped exact former endpoints')
  local trace=run.proof.transfers[i][role]
  if trace.seen and run.moving and role=='putback'and run.firstAction and meta.id==run.proof.first.id then
   assert(not isClient()and action~=run.firstAction and trace.stopFinish==1 and trace.performBegin==0,
    'Neat move retried an unsafe or already performed native return')
   local entry=run.proof.transfers[i]
   assert(not entry.redispatch,'Neat move redispatched the stock return more than once')
   trace=boundary();entry.redispatch=trace
   run.proof.redispatch={freshAction=action~=run.firstAction,
    readerCompleted=run.proof.reading.trace.performFinish==1}
  end
  assert(not trace.seen,'Neat keep transfer was recreated or retried')
  trace.seen=true
  existing={trace=trace,role=role,id=meta.id,bag=run.ids.bags[i],action=action,
   redispatch=trace==run.proof.transfers[i].redispatch}
  run.records[action]=existing
  return existing
 end end
end
function M.event(action,stage,succeeded)
 if not run then return end
 if action==run.reader then
  if stage=='starts'then run.proof.order[#run.proof.order+1]='reader' end
  if run.moving then
   local trace=run.proof.reading.trace;trace[stage]=trace[stage]+1
   if stage=='performFinish'or stage=='stopFinish'then trace.succeeded=trace.succeeded and succeeded==true end
  end
  return
 end
 local r=record(action);if not r then return end
 if r.redispatch and stage=='performBegin'then
  -- The started observer fires before Java allocation and stock publishes
  -- pending after queue admission. Both are available at native perform.
  local job=require('Neat_Crafting/NC_VanillaInputTransfer').activeReturnJobs[run.player]
  local proof=run.proof.redispatch
  proof.sameJob=job==run.firstJob
  proof.sameEntry=job and job.pending and job.pending.action==action and job.pending.entry==run.firstEntry or false
  proof.freshNative=action.action~=nil and action.action~=run.firstNative
 end
 r.trace[stage]=r.trace[stage]+1
 if stage=='starts'and r.role=='putback'then run.proof.order[#run.proof.order+1]=r.id end
 if stage=='performFinish'or stage=='stopFinish'then r.trace.succeeded=r.trace.succeeded and succeeded==true end
end
local function click(q,action)
 local Toolkit=PZSurvivorToolkit
 Toolkit.ActionQueuePanel.refresh()
 local windows=UIManager.getUI();local panel
 for i=0,windows:size()-1 do
  local element=windows:get(i);local value=element and element.getTable and element:getTable()
  if type(value)=='table'and getmetatable(value)==Toolkit.ActionQueuePanel and value.queue==q and value:getIsVisible()then panel=value;break end
 end
 assert(panel,'Neat keep queue panel unavailable');panel:update()
 panel.expanded[action.toolkitQueueOperation]=true;panel:update()
 local list=panel.list;local target,index
 for i,row in ipairs(list.items)do if not row.header and row.item==action then target,index=row,i;break end end
 assert(target,'Neat keep exact transfer row absent')
 list:setYScroll(0)
 local x,y=list:cancelX()+4,list:topOfItem(index)+target.height/2
 assert(list:rowUnderMouse(x,y)==target,'Neat keep row click geometry differs')
 list:onMouseDown(x,y)
 local captured=list.pressedCancel==action
 assert(not list.pressedOperation,'Neat keep row X became a whole-operation cancellation')
 local denied=list.cancelFeedback and list.cancelFeedback.item==action
 list:onMouseUp(x,y)
 local accepted=captured and not list.cancelFeedback
 return {source='ActionQueuePanel.row',header=false,pressCaptured=captured,releaseAccepted=accepted==true,
  rejected=denied==true}
end
local function drag(q,action,reader)
 local Toolkit=PZSurvivorToolkit;Toolkit.ActionQueuePanel.refresh()
 local windows=UIManager.getUI();local panel
 for i=0,windows:size()-1 do
  local element=windows:get(i);local value=element and element.getTable and element:getTable()
  if type(value)=='table'and getmetatable(value)==Toolkit.ActionQueuePanel and value.queue==q and value:getIsVisible()then panel=value;break end
 end
 assert(panel,'Neat move queue panel unavailable');panel:update()
 panel.expanded[action.toolkitQueueOperation]=true;panel.expanded[reader.toolkitQueueOperation]=true;panel:update()
 local decision=Toolkit.ActionQueuePolicy.previewMove(q,action,reader,true)
 assert((decision.reason==nil)==not isClient(),
  'Neat move exact drop preview differs from native transaction safety: '..tostring(decision.reason))
 local list=panel.list;local source,sourceIndex,target,targetIndex
 for i,row in ipairs(list.items)do
  if not row.header and row.item==action then source,sourceIndex=row,i end
  if not row.header and row.item==reader then target,targetIndex=row,i end
 end
 assert(source and target and q.queue[#q.queue]==reader,'Neat move exact source or last reader row absent')
 list:setYScroll(0)
 local x,y=30,list:topOfItem(sourceIndex)+source.height/2
 assert(list:rowUnderMouse(x,y)==source,'Neat move source row geometry differs')
 local getX,getY=list.getMouseX,list.getMouseY
 list.getMouseX=function()return x end;list.getMouseY=function()return y end
 list:onMouseDown(x,y)
 local captured=list.dragAction==action
 assert(not list.dragPendingReturn and not list.pressedOperation,'Neat move captured another edit authority')
 y=list:topOfItem(targetIndex)+target.height-2
 assert(list:rowUnderMouse(x,y)==target,'Neat move last reader lower-half geometry differs')
 list:onMouseMove(0,y-list:topOfItem(sourceIndex))
 local drop=captured and list.dragging and list.dropTarget==reader and list.dropAfter==true
 if captured then assert(drop,'Neat move did not capture the lower half of the exact last reader')end
 list:onMouseUp(x,y)
 local accepted=drop and(q.toolkitCancel==action or run.records[action].trace.stopBegin==1)
 list.getMouseX,list.getMouseY=getX,getY
 return {source='ActionQueuePanel.row',header=false,target='last-reader',after=true,
  pressCaptured=captured,releaseAccepted=accepted==true,rejected=not captured}
end
function M.tick(q,actions,boundaries)
 if not run then return end
 local current=q.current;local proof=run.proof
 if current and current.Type=='ISInventoryTransferAction'then record(current)end
 if proof.click or proof.move then
  if not isClient()then
   proof.nativeRemoved=not run.player:getCharacterActions():contains(run.firstNative) and q:indexOf(run.firstAction)==-1
  end
  return run.reader
 end
 local r=current and run.records[current]
 if not r or r.role~='putback'or not current.action or not current:isStarted()or current:getJobDelta()<=0 then return end
 local transaction=current.transactionId or 0
 if isClient()and(transaction==0 or isItemTransactionDone(transaction)or isItemTransactionRejected(transaction))then return end
 assert(current:getJobDelta()<1 and r.trace.performBegin==0 and r.trace.performFinish==0,
  'Neat keep intervention missed active native pre-perform transfer')
 local worker=require 'Neat_Crafting/NC_VanillaInputTransfer'
 local job=assert(worker.activeReturnJobs[run.player],'Neat keep real PutBack worker absent')
 assert(job.pending and job.pending.action==current and job.index==1 and #job.entries==2,
  'Neat keep action is not the first earned stock PutBack')
 assert(job.pending.entry.itemId==r.id and job.pending.entry.originalContainer==current.destContainer,
  'Neat keep worker former endpoint changed')
 assert(#actions==1 and boundaries.perform==1 and boundaries.complete==(isClient()and 0 or 1),
  'Neat keep body was not paid exactly once')
 local root=run.state.root
 for _,meta in ipairs(run.ids.toolMeta)do
  local item=assert(root:getItemById(meta.id));assert(item:getContainer()==root,'Neat keep tool left root before edit')
 end
 assert(not root:getItemById(run.ids.materials[1]),'Neat keep original input not paid')
 local baseline={};for _,id in ipairs(run.ids.baselineOutputIds)do baseline[id]=true end
 local outputs={}
 for i=0,root:getItems():size()-1 do local item=root:getItems():get(i)
  if item:getFullType()=='Base.WoodenStick2'and not baseline[item:getID()]then outputs[#outputs+1]=item:getID()end
 end
 assert(#outputs==1,'Neat keep body effect differs before return edit')
 proof.first={id=r.id,bag=r.bag};proof.transaction=transaction;proof.progress=current:getJobDelta()
 run.firstAction,run.firstNative=current,current.action
 run.firstJob,run.firstEntry=job,job.pending.entry
 proof.currentNative=true;proof.beforePerform=true;proof.bodyPaid=true;proof.outputId=outputs[1]
 local native=current.action;local token=current.toolkitQueueOperation
 local before=#q.queue
 ISInventoryPaneContextMenu.onLiteratureItems({run.state.book},run.player:getPlayerNum())
 assert(#q.queue==before+1,'Neat keep native literature producer added unexpected actions')
 run.reader=q.queue[#q.queue]
 assert(run.reader.Type=='ISReadABook'and run.reader.item==run.state.book
  and run.reader.minutesPerPage==2.0 and run.reader.maxTime>1
  and run.reader.toolkitQueueOperation~=token and not run.reader.action and not run.reader:isStarted(),
  'Neat keep independent reader admission differs')
 proof.readerPending=true;proof.readerIndependent=true
 if run.moving then
  local book=run.state.book;local recipes=book:getLearnedRecipes()
  assert(book:getFullType()=='Base.BookCarpentry1'and book:getContainer()==root
   and SkillBook[book:getSkillTrained()]and(not recipes or recipes:isEmpty()),
   'Neat move reader is not an exact root skill book without recipes')
  proof.reading={id=book:getID(),kind=book:getFullType(),title=book:getName(),skill=book:getSkillTrained(),
   recipes=recipes and recipes:size()or 0,root=true,initialPages=book:getAlreadyReadPages(),total=book:getNumberOfPages(),
   minutesPerPage=run.reader.minutesPerPage,maxTime=run.reader.maxTime,trace=boundary()}
  proof.move=drag(q,current,run.reader)
 else proof.click=click(q,current)end
 local gesture=proof.move or proof.click
 if isClient()then
  assert(not gesture.pressCaptured and gesture.rejected and not gesture.releaseAccepted,
   'Neat keep submitted Host transfer cancellation was admitted')
  proof.nativeContinued=q.current==current and current.action==native and current:isStarted()
  assert(proof.nativeContinued,'Neat keep refused Host click disturbed native transaction')
 else
  assert(gesture.pressCaptured and gesture.releaseAccepted and not gesture.rejected,
   'Neat keep safe SP row X was refused')
  proof.nativeRemoved=false
 end
 proof.readerRetained=q:indexOf(run.reader)~=-1 and run.reader.toolkitQueueOperation~=token
 assert(proof.readerRetained,'Neat keep row X removed independent reader')
 return run.reader
end
function M.finish()
 assert(run and(run.proof.click or run.proof.move),'Neat keep active return checkpoint absent')
 if run.moving then
  local proof=run.proof
  if not isClient()then
   assert(proof.redispatch and proof.redispatch.sameJob and proof.redispatch.sameEntry
    and proof.redispatch.freshAction and proof.redispatch.freshNative and proof.redispatch.readerCompleted,
    'Neat move did not naturally redispatch the same stock entry after reading')
  end
 end
 for _,entry in ipairs(run.proof.transfers)do entry.pickup.seen=nil;entry.putback.seen=nil;if entry.redispatch then entry.redispatch.seen=nil end end
 return run.proof
end
return M
