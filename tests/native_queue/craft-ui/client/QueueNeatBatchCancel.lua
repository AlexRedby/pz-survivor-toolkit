local Batch={}
local observed,previous
function Batch.waiting(case)return case=='neat-cancel-batch-waiting'end
function Batch.later(case)return case=='neat-cancel-batch-later'end
function Batch.after(case)return case=='neat-cancel-batch-after-first'or Batch.later(case)end
function Batch.reset()observed,previous=nil,nil end
function Batch.isCase(case)return Batch.waiting(case)or Batch.after(case)end
function Batch.click(queue,token,active)
 local Toolkit=PZSurvivorToolkit
 Toolkit.ActionQueuePanel.refresh()
 local windows=UIManager.getUI();local panel
 for i=0,windows:size()-1 do
  local element=windows:get(i);local value=element and element.getTable and element:getTable()
  if type(value)=='table'and getmetatable(value)==Toolkit.ActionQueuePanel and value.queue==queue and value:getIsVisible()then panel=value;break end
 end
 assert(panel,'Neat batch queue window unavailable');panel:update()
 local list=panel.list;local target,index
 for i,row in ipairs(list.items)do
  if row.operation==token and (not active and row.header or active and not row.header and row.item==active)then
   target,index=row,i;break
  end
 end
 assert(target,'Neat batch cancellation row unavailable')
 local x=list:cancelX()+4;local top=list:topOfItem(index)
 list:setYScroll(0)
 local y=top+target.height/2
 assert(list:rowUnderMouse(x,y)==target,'Neat batch header click geometry differs')
 list:onMouseDown(x,y)
 local captured=list.pressedOperation
 local pressed=captured and captured.operation==token and captured.item==target.item or list.pressedCancel==target.item
 if not pressed then
  local reason=PZSurvivorToolkit.ActionQueuePolicy.evaluateCancel(queue,target.item,target.header).reason
  error('Neat batch cancel press denied: '..tostring(reason))
 end
 list:onMouseUp(x,y)
 assert(not list.cancelFeedback,list.cancelFeedback and list.cancelFeedback.text or 'Neat batch cancel release denied')
 return {source='ActionQueuePanel.operation',header=target.header==true,pressCaptured=true,releaseAccepted=true}
end
local function nativeProof(queue,first,ids,state,tail,owner)
 assert(queue.current==first and first.action and first:isStarted()and first.craftStarted==true
  and first:getJobDelta()>0 and first:getJobDelta()<1,'Neat batch request missed native first iteration')
 assert(not owner.outputDestination or owner.outputDestination.mode=='inventory','Neat batch output destination differs')
 local applied,material={},nil
 for i=0,first.items:size()-1 do
  local item=first.items:get(i);local id=item:getID()
  assert(item:getContainer()==state.root and state.root:getItemById(id)==item,'Neat batch noncanonical first input')
  applied[#applied+1]=id
  for _,wanted in ipairs(ids.materials)do if id==wanted then assert(not material,'Neat batch first craft allocated multiple planks');material=id end end
 end
 table.sort(applied)
 assert(material,'Neat batch original input absent')
 if tail then
  assert(tail.toolkitQueueOperation~=first.toolkitQueueOperation and not tail.action and not tail:isStarted(),
   'Neat batch independent tail differs')
 end
 local proof={firstMaterial=material,inputIds=applied,progress=first:getJobDelta(),nativeContinued=false,
  performFinish=0,completeFinish=0,succeeded=true,tailPending=true,canonicalInputsAtRoot=true,outputMode='inventory'}
 return proof
end
function Batch.trackFirst(queue,first,ids,state,owner)
 if not previous then previous={action=first,proof=nativeProof(queue,first,ids,state,nil,owner)}end
end
function Batch.cancelFirst(queue,first,ids,state,tail,owner)
 local proof=nativeProof(queue,first,ids,state,assert(tail),owner)
 local native=first.action;local token=first.toolkitQueueOperation
 observed={action=first,proof=proof}
 proof.operationClick=Batch.click(queue,token,first)
 proof.nativeContinued=queue.current==first and first.action==native and first:isStarted()
  and first.toolkitQueueOperation==token and token.toolkitCancelled~=true and queue.toolkitCancel~=first
 assert(proof.nativeContinued,'Neat batch graceful request stopped or replaced native first craft')
 return proof
end
function Batch.cancelLater(queue,second,ids,state,tail,owner,kind)
 assert(previous and previous.action~=second and previous.action.toolkitQueueOperation==second.toolkitQueueOperation,
  'Neat later iteration escaped original operation')
 local paid=previous.proof
 assert(paid.performFinish==1 and paid.completeFinish==(kind=='sp'and 1 or 0)and paid.succeeded,
  'Neat first iteration did not finish through native boundaries')
 assert(not state.root:getItemById(paid.firstMaterial),'Neat first original material was not spent')
 local baseline={};for _,id in ipairs(ids.baselineOutputIds)do baseline[id]=true end
 local outputs={}
 for i=0,state.root:getItems():size()-1 do
  local item=state.root:getItems():get(i)
  if item:getFullType()=='Base.WoodenStick2'and not baseline[item:getID()]then outputs[#outputs+1]=item:getID()end
 end
 assert(#outputs==1,'Neat first iteration did not produce exactly one new output before second cancel')
 local proof=Batch.cancelFirst(queue,second,ids,state,tail,owner)
 assert(proof.firstMaterial~=paid.firstMaterial,'Neat second iteration reused consumed original')
 proof.activeMaterial=proof.firstMaterial;proof.firstMaterial=nil
 proof.iteration=2;proof.sameOperation=true;proof.readerEnqueuedWhileSecondCurrent=true
 proof.previous={material=paid.firstMaterial,inputIds=paid.inputIds,progress=paid.progress,
  performFinish=paid.performFinish,completeFinish=paid.completeFinish,succeeded=paid.succeeded,
  consumedBeforeCancel=true,outputId=outputs[1]}
 return proof
end
function Batch.finished(action,phase,succeeded)
 local record=observed and action==observed.action and observed or previous and action==previous.action and previous
 if not record then return end
 local proof=record.proof
 if phase=='perform'then proof.performFinish=proof.performFinish+1
 elseif phase=='complete'then proof.completeFinish=proof.completeFinish+1 else return end
 proof.succeeded=proof.succeeded and succeeded==true
end
return Batch
