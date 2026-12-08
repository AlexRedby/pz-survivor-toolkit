local Batch={}
local observed,previous,allRun,allTail
function Batch.before(case)return case=='neat-cancel-all-waiting'or case=='neat-cancel-all-pickup'end
function Batch.waiting(case)return case=='neat-cancel-batch-waiting'or case=='neat-cancel-all-waiting'end
function Batch.all(case)return case=='neat-cancel-all-later'or Batch.before(case)end
function Batch.later(case)return case=='neat-cancel-batch-later'or case=='neat-cancel-all-later'end
function Batch.after(case)return case=='neat-cancel-batch-after-first'or Batch.later(case)end
function Batch.reset()observed,previous,allRun,allTail=nil,nil,nil,nil end
function Batch.isCase(case)return Batch.waiting(case)or Batch.after(case)or Batch.before(case)end
-- Observe the genuine ALL control and native allocations without replacing Neat helpers.
function Batch.prepareAll(owner,logic,ids)
 if allRun then return end
 assert(owner.allCompatibleConsumables==false,'ALL fixture initial toggle differs')
 local selected=owner:getMaxCraftCount(true)
 assert(selected==1,'ALL fixture preferred FullType is not exhausted after one craft')
 local input=logic:getRecipe():getInputs():get(0)
 local manual=logic:getManualInputsFor(input,ArrayList.new())
 assert(manual and manual:size()==1 and manual:get(0):getID()==ids.materials[1]
  and manual:get(0):getFullType()=='Base.Plank','ALL fixture initial selection is not the lone preferred Plank')
 local button=assert(owner.allCompatibleButton)
 assert(button.enable and button:getIsVisible(),'native ALL button unavailable')
 button:forceClick()
 assert(owner.allCompatibleConsumables==true and button.isActive==true,'native ALL toggle did not enable')
 local compatible=owner:getMaxCraftCount(true)
 assert(compatible==3,'ALL fixture compatible count differs from three concrete materials')
 allRun={ids=ids,queued={},allocated={},proof={allButtonNative=true,selectedTypeCount=selected,
  compatibleCount=compatible,initialMaterial=ids.materials[1],preferredType='Base.Plank',
  queuedCrafts=0,allocatedCrafts=0,thirdAbsent=true,tailStarts=allTail and allTail.starts or 0,tailFinish=0,tailSucceeded=true}}
 if allTail then allRun.tail,allRun.tailToken=allTail.action,allTail.token;allRun.proof.originalTail=true end
end
function Batch.observe(queue,recipe)
 if not allRun then return end
 for _,action in ipairs(queue.queue)do
  if action.Type=='ISHandcraftAction'and action.craftRecipe==recipe then
   if not allRun.queued[action]then allRun.queued[action]=true;allRun.proof.queuedCrafts=allRun.proof.queuedCrafts+1 end
   if action.action and not allRun.allocated[action]then
    allRun.allocated[action]=true;allRun.proof.allocatedCrafts=allRun.proof.allocatedCrafts+1
   end
   allRun.proof.thirdAbsent=allRun.proof.thirdAbsent and allRun.proof.queuedCrafts<=2 and allRun.proof.allocatedCrafts<=2
   assert(allRun.proof.thirdAbsent,'ALL cancellation queued or allocated a third native craft')
  end
 end
end
function Batch.enqueueReader(action)
 assert(not allTail,'ALL original independent reader admitted twice')
 allTail={action=action,starts=0}
 ISTimedActionQueue.add(action)
 allTail.token=assert(action.toolkitQueueOperation,'ALL original reader token absent')
 if allRun then allRun.tail,allRun.tailToken=action,allTail.token;allRun.proof.originalTail=true end
end
function Batch.preparationProof()
 assert(allRun and allTail,'ALL original preparation/reader proof missing')
 return allRun.proof
end
function Batch.started(action)
 if allTail and action==allTail.action then
  assert(not allTail.token or action.toolkitQueueOperation==allTail.token,'ALL original reader regrouped')
  allTail.starts=allTail.starts+1
 end
 if not allRun or action.Type~='ISReadABook'or not action.item or action.item:getID()~=allRun.ids.book then return end
 assert(action==allRun.tail and action.toolkitQueueOperation==allRun.tailToken,'ALL independent reader was replaced or regrouped')
 allRun.proof.tailStarts=allRun.proof.tailStarts+1
end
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
 if allRun then
  local batch=assert(owner.progressiveCraftBatch)
  local active=assert(state.root:getItemById(proof.activeMaterial))
  assert(batch.allCompatible==true and batch.selectedRemaining==0 and paid.firstMaterial==ids.materials[1]
   and active:getFullType()=='Base.TreeBranch2','ALL second iteration did not switch from the exhausted preferred FullType')
  local locks=assert(batch.selectedTypeLocks)
  assert(#locks==1 and locks[1].types['Base.Plank']==true and not locks[1].types['Base.TreeBranch2'],
   'ALL initial preferred FullType lock changed')
  allRun.tail,allRun.tailToken=tail,tail.toolkitQueueOperation
  allRun.proof.selectedRemaining=batch.selectedRemaining;allRun.proof.activeType=active:getFullType()
  allRun.proof.originalTail=true
  for _,id in ipairs(ids.materials)do
   if id~=paid.firstMaterial and id~=proof.activeMaterial then
    local unused=assert(state.root:getItemById(id));assert(unused:getFullType()=='Base.TreeBranch2'and unused:getContainer()==state.root)
    allRun.proof.unusedMaterial=id
   end
  end
  proof.all=allRun.proof
 end
 proof.previous={material=paid.firstMaterial,inputIds=paid.inputIds,progress=paid.progress,
  performFinish=paid.performFinish,completeFinish=paid.completeFinish,succeeded=paid.succeeded,
  consumedBeforeCancel=true,outputId=outputs[1]}
 return proof
end
function Batch.finished(action,phase,succeeded)
 if allRun and action==allRun.tail and phase=='perform'then
  assert(action.toolkitQueueOperation==allRun.tailToken,'ALL reader token changed at finish')
  allRun.proof.tailFinish=allRun.proof.tailFinish+1
  allRun.proof.tailSucceeded=allRun.proof.tailSucceeded and succeeded==true
 end
 local record=observed and action==observed.action and observed or previous and action==previous.action and previous
 if not record then return end
 local proof=record.proof
 if phase=='perform'then proof.performFinish=proof.performFinish+1
 elseif phase=='complete'then proof.completeFinish=proof.completeFinish+1 else return end
 proof.succeeded=proof.succeeded and succeeded==true
end
return Batch
