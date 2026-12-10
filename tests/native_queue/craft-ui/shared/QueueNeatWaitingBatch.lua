-- Native Create All movement: preserve per-iteration selection and original reader.
local M={}
function M.isCase(case)return case=='neat-move-waiting-batch'or case=='neat-move-waiting-all'end
function M.all(case)return case=='neat-move-waiting-all'end
function M.count(case)return M.all(case)and 3 or 2 end
function M.prepare(r,owner,logic,ids,state,recipe)
 assert(owner.allCompatibleConsumables==false,'waiting batch initial ALL differs')
 local initial=owner:getMaxCraftCount(true)
 assert(initial==(M.all(ids.case)and 1 or 2),'waiting batch preferred type count differs')
 if M.all(ids.case)then
  local input=logic:getRecipe():getInputs():get(0)
  local manual=logic:getManualInputsFor(input,ArrayList.new())
  assert(manual and manual:size()==1 and manual:get(0):getID()==ids.materials[1]
   and manual:get(0):getFullType()=='Base.Plank','waiting ALL initial exact Plank selection differs')
  local button=assert(owner.allCompatibleButton)
  assert(button.enable and button:getIsVisible(),'waiting ALL native button unavailable')
  button:forceClick()
  assert(button.isActive and owner.allCompatibleConsumables==true,'waiting ALL native button did not enable')
 end
 assert(owner:getMaxCraftCount(true)==#ids.materials,'waiting batch real compatible count differs')
 r.batchNative={ids=ids,state=state,recipe=recipe,records={},byAction={},seenMaterials={},seenOutputs={},
  proof={all=M.all(ids.case),allButtonNative=M.all(ids.case),selectedTypeCount=initial,compatibleCount=#ids.materials,
   iterations={},readerStarts=0,readerFinish=0,readerSucceeded=true,allCraftsBeforeReader=false}}
 for _,id in ipairs(ids.baselineOutputIds)do r.batchNative.seenOutputs[id]=true end
end
local function run(r)return r and r.batchNative end
local function settle(b,record)
 if record.proof.outputId then return end
 local root=b.state.root;local outputs={}
 for i=0,root:getItems():size()-1 do
  local item=root:getItems():get(i)
  if item:getFullType()=='Base.WoodenStick2'and not b.seenOutputs[item:getID()]then outputs[#outputs+1]=item:getID()end
 end
 assert(#outputs==1 and not root:getItemById(record.proof.material),'waiting batch exact payment/output differs')
 record.proof.outputId=outputs[1];b.seenOutputs[outputs[1]]=true
end
function M.started(r,action,tail)
 local b=run(r);if not b then return end
 if action.Type=='ISHandcraftAction'and action.craftRecipe==b.recipe then
  assert(not b.byAction[action],'waiting batch native iteration restarted')
  local record={action=action,proof={starts=1,performBegin=0,performFinish=0,completeFinish=0,succeeded=true}}
  b.records[#b.records+1]=record;b.byAction[action]=record;b.proof.iterations[#b.proof.iterations+1]=record.proof
 elseif action==tail then
  assert(action.toolkitQueueOperation==b.readerToken,'waiting batch original reader regrouped')
  b.proof.readerStarts=b.proof.readerStarts+1
  assert(#b.records==#b.ids.materials,'waiting batch reader started before all native iterations')
  for _,record in ipairs(b.records)do
   assert(record.proof.performFinish==1 and record.proof.completeFinish==(isClient()and 0 or 1),
    'waiting batch reader overtook an unfinished iteration')
  end
  b.proof.allCraftsBeforeReader=true
 end
end
function M.observe(r,current,token,tail)
 local b=run(r);if not b then return end
 if tail then b.reader=tail;b.readerToken=b.readerToken or tail.toolkitQueueOperation end
 local record=b.byAction[current]
 if record and current:isStarted()and current.craftStarted and current:getJobDelta()>0 and not record.proof.material then
  local position=#b.records
  if position>1 then settle(b,b.records[position-1])end
  assert(current.toolkitQueueOperation==token and current.action,'waiting batch body operation/native identity differs')
  local inputs,material,kind={},nil,nil
  for i=0,current.items:size()-1 do
   local item=current.items:get(i);local id=item:getID();inputs[#inputs+1]=id
   assert(item:getContainer()==b.state.root and b.state.root:getItemById(id)==item,'waiting batch input is not canonical at root')
   for _,wanted in ipairs(b.ids.materials)do if id==wanted then assert(not material);material,kind=id,item:getFullType()end end
  end
  assert(material and not b.seenMaterials[material],'waiting batch consumed a substituted/reused material')
  assert(kind==(M.all(b.ids.case)and position>1 and 'Base.TreeBranch2'or 'Base.Plank'),
   'waiting batch compatible later input selection differs')
  if M.all(b.ids.case)and position==1 then assert(material==b.ids.materials[1],'waiting ALL preferred input identity differs')end
  b.seenMaterials[material]=true;table.sort(inputs)
  record.proof.material=material;record.proof.kind=kind;record.proof.inputIds=inputs
  record.proof.token=token;record.proof.progress=current:getJobDelta();record.native=current.action
 end
 if current==tail and tail:isStarted()and tail:getJobDelta()>0 then
  settle(b,assert(b.records[#b.ids.materials],'waiting batch final iteration absent'))
 end
end
function M.event(r,action,phase,finish,succeeded)
 local b=run(r);if not b then return end
 local record=b.byAction[action]
 if record then
  assert(action.action==record.native and record.proof.material,'waiting batch native iteration changed before completion')
  local key=phase=='perform'and(finish and'performFinish'or'performBegin')or phase=='complete'and finish and'completeFinish'
  if key then record.proof[key]=record.proof[key]+1 end
  if finish then record.proof.succeeded=record.proof.succeeded and succeeded==true end
 elseif action==b.reader and phase=='perform'and finish then
  assert(action.toolkitQueueOperation==b.readerToken,'waiting batch reader identity changed at finish')
  b.proof.readerFinish=b.proof.readerFinish+1;b.proof.readerSucceeded=b.proof.readerSucceeded and succeeded==true
 end
end
function M.finish(r,tokenRef)
 local b=assert(run(r),'waiting batch observation missing')
 assert(#b.records==#b.ids.materials and b.proof.allCraftsBeforeReader,'waiting batch iteration count/order differs')
 for _,record in ipairs(b.records)do
  assert(record.proof.outputId and record.proof.starts==1 and record.proof.performBegin==1
   and record.proof.performFinish==1 and record.proof.completeFinish==(isClient()and 0 or 1)
   and record.proof.succeeded,'waiting batch native completion/payment proof differs')
  record.proof.token=tokenRef(record.proof.token)
 end
 assert(b.proof.readerStarts==1 and b.proof.readerFinish==1 and b.proof.readerSucceeded,'waiting batch reader did not complete once')
 return b.proof
end
return M
