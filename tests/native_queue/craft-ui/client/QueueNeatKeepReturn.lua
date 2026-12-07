local M={}
local run
function M.isCase(case)return case=='neat-keep-tool-return'end
function M.reset()run=nil end
local function boundary()return {starts=0,performBegin=0,performFinish=0,stopBegin=0,stopFinish=0,succeeded=true}end
function M.start(player,state,ids,owner)
 assert(not run,'duplicate Neat keep return dispatch')
 assert(not owner.outputDestination or owner.outputDestination.mode=='inventory','Neat keep return output destination differs')
 local proof={outputMode='inventory',transfers={},order={}}
 run={player=player,state=state,ids=ids,owner=owner,proof=proof,records={}}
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
  assert(not trace.seen,'Neat keep transfer was recreated or retried')
  trace.seen=true
  existing={trace=trace,role=role,id=meta.id,bag=run.ids.bags[i],action=action}
  run.records[action]=existing
  return existing
 end end
end
function M.event(action,stage,succeeded)
 if not run then return end
 if action==run.reader then
  if stage=='starts'then run.proof.order[#run.proof.order+1]='reader' end
  return
 end
 local r=record(action);if not r then return end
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
function M.tick(q,actions,boundaries)
 if not run then return end
 local current=q.current;local proof=run.proof
 if current and current.Type=='ISInventoryTransferAction'then record(current)end
 if proof.click then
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
 proof.click=click(q,current)
 if isClient()then
  assert(not proof.click.pressCaptured and proof.click.rejected and not proof.click.releaseAccepted,
   'Neat keep submitted Host transfer cancellation was admitted')
  proof.nativeContinued=q.current==current and current.action==native and current:isStarted()
  assert(proof.nativeContinued,'Neat keep refused Host click disturbed native transaction')
 else
  assert(proof.click.pressCaptured and proof.click.releaseAccepted and not proof.click.rejected,
   'Neat keep safe SP row X was refused')
  proof.nativeRemoved=false
 end
 proof.readerRetained=q:indexOf(run.reader)~=-1 and run.reader.toolkitQueueOperation~=token
 assert(proof.readerRetained,'Neat keep row X removed independent reader')
 return run.reader
end
function M.finish()
 assert(run and run.proof.click,'Neat keep active return checkpoint absent')
 for _,entry in ipairs(run.proof.transfers)do entry.pickup.seen=nil;entry.putback.seen=nil end
 return run.proof
end
return M
