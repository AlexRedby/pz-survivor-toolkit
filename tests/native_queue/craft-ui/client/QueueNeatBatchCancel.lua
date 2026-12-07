local Batch={}
local observed
function Batch.waiting(case)return case=='neat-cancel-batch-waiting'end
function Batch.after(case)return case=='neat-cancel-batch-after-first'end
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
  if row.operation==token and (not active and row.header or active and row.item==active)then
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
function Batch.cancelFirst(queue,first,ids,state,tail,owner)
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
 assert(material and tail and tail.toolkitQueueOperation~=first.toolkitQueueOperation
  and not tail.action and not tail:isStarted(),'Neat batch first identity or independent tail differs')
 local native=first.action;local token=first.toolkitQueueOperation
 local proof={firstMaterial=material,inputIds=applied,progress=first:getJobDelta(),nativeContinued=false,
  performFinish=0,completeFinish=0,succeeded=true,tailPending=true,canonicalInputsAtRoot=true,outputMode='inventory'}
 observed={action=first,proof=proof}
 proof.operationClick=Batch.click(queue,token,first)
 proof.nativeContinued=queue.current==first and first.action==native and first:isStarted()
  and first.toolkitQueueOperation==token and token.toolkitCancelled~=true and queue.toolkitCancel~=first
 assert(proof.nativeContinued,'Neat batch graceful request stopped or replaced native first craft')
 return proof
end
function Batch.finished(action,phase,succeeded)
 if not observed or action~=observed.action then return end
 local proof=observed.proof
 if phase=='perform'then proof.performFinish=proof.performFinish+1
 elseif phase=='complete'then proof.completeFinish=proof.completeFinish+1 else return end
 proof.succeeded=proof.succeeded and succeeded==true
end
return Batch
