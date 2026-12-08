local M={}
local F=require 'QueueNeatMergedFixture'
local Batch=require 'QueueNeatBatchCancel'
local run,prepared
function M.reset()run,prepared=nil,nil end
function M.isCase(case)return F.isCase(case)end
function M.prepareAll(owner,logic,ids)
 if prepared then
  assert(prepared.owner==owner and prepared.logic==logic and prepared.ids==ids and owner.allCompatibleConsumables==true
   and owner:getMaxCraftCount(true)==3,'merged ALL retry changed the prepared owner or inputs')
  return
 end
 assert(owner.allCompatibleConsumables==false and owner:getMaxCraftCount(true)==1,'merged preferred craft count differs')
 local input=logic:getRecipe():getInputs():get(0)
 local selected=logic:getManualInputsFor(input,ArrayList.new());local seen={}
 assert(selected and selected:size()==3,'merged preferred inputs are not the three original Planks')
 for i=0,selected:size()-1 do seen[selected:get(i):getID()]=true end
 for i=1,3 do assert(seen[ids.materials[i]],'merged preferred input identity differs')end
 local button=assert(owner.allCompatibleButton)
 assert(button.enable and button:getIsVisible(),'merged native ALL control unavailable');button:forceClick()
 assert(owner.allCompatibleConsumables==true and button.isActive==true and owner:getMaxCraftCount(true)==3,'merged native ALL toggle/count differs')
 prepared={owner=owner,logic=logic,ids=ids}
end
function M.dispatched(owner,logic,ids,state,recipe)
 assert(not run,'merged fixture dispatched twice')
 assert(prepared and prepared.owner==owner and prepared.logic==logic and prepared.ids==ids,'merged native ALL toggle was not observed')
 run={owner=owner,logic=logic,ids=ids,state=state,recipe=recipe,crafts={},states={},begins={},finishes={},
  craftPerform=0,craftComplete=0,tailStarts=0,tailFinish=0,returnWorker=false,proof={allButtonNative=true,selectedTypeCount=1,compatibleCount=3}}
end
local function capture(action)
 local r=run
 if not r or action.Type~='ISInventoryTransferAction'or action.destContainer~=r.state.root then return end
 if r.executor then return r.executor==action end
 local owner=r.owner;local pending=owner.ncPendingTransferIds
 if owner.craftTimes~=2 or not owner.progressiveCraftBatch or not pending or #pending~=3 then return end
 local source=assert(r.state.root:getItemById(r.ids.bags[1])):getItemContainer()
 assert(action.srcContainer==source and getPlayer():getWornItem(source:getContainingItem():canBeEquipped())==source:getContainingItem(),
  'merged pickup source is not the exact worn bag')
 local chosen,seen={},{}
 for _,id in ipairs(pending)do
  local item=assert(source:getItemById(id),'merged pending item absent from original source')
  assert(item:getFullType()=='Base.TreeBranch2'and item:getWeight()>0.1 and not seen[id],'merged pending allocation differs')
  seen[id]=true;chosen[#chosen+1]=id
 end
 local snapshots={}
 for _,entry in ipairs(owner.ncIterationInputs or {})do for _,selected in ipairs(entry.items)do snapshots[selected.id]=true end end
 for _,id in ipairs(chosen)do assert(snapshots[id],'merged pending transfer absent from stock iteration snapshot')end
 local available={};for i=4,9 do available[r.ids.materials[i]]=true end
 for _,id in ipairs(chosen)do assert(available[id],'merged stock selected a foreign alternative')end
 r.executor,r.native,r.source,r.token=action,action.action,source,assert(action.toolkitQueueOperation)
 r.proof.chosenIds=chosen;r.proof.stockSnapshot=true;r.proof.sourceWorn=true
 r.proof.executorStarts=0
 return true
end
function M.started(action)
 local r=run;if not r then return end
 if action.Type=='ISHandcraftAction'and action.craftRecipe==r.recipe then
  assert(not r.crafts[1]or r.crafts[1]==action,'merged cancellation started a second craft')
  assert(action.onStartTarget==r.owner and action.onCompleteTarget==r.owner and action.onCancelTarget==r.owner
   and action.onStartFunc==r.owner.onHandcraftActionStart and action.onCompleteFunc==r.owner.onHandcraftActionComplete
   and action.onCancelFunc==r.owner.onHandcraftActionCancelled and action:getDuration()==150
   and not action.character:isTimedActionInstant(),'merged first craft callbacks or native duration differ')
  r.crafts[1]=action;r.token=action.toolkitQueueOperation
 end
 if capture(action)then r.proof.executorStarts=r.proof.executorStarts+1 end
 if action==r.tail then r.tailStarts=r.tailStarts+1;assert(action.toolkitQueueOperation==r.tailToken,'merged reader regrouped')end
end
local function transaction(action)
 local id=action.transactionId or 0
 return {transaction=id,done=isClient()and id~=0 and isItemTransactionDone(id)==true or false,
  rejected=isClient()and id~=0 and isItemTransactionRejected(id)==true or false}
end
function M.begin(action,phase)
 local r=run;if not r then return end
 if phase~='perform'and phase~='complete'then return end
 if action==r.crafts[1]then
  if phase=='perform'then
   r.craftNative=r.craftNative or action.action
   assert(action.action==r.craftNative,'merged first craft native allocation changed')
   local snapshot=assert(r.firstInputs,'merged first craft has no earlier canonical input witness')
   assert(action.items==snapshot.list and action.items:size()==#snapshot.entries,'merged first craft input allocation changed')
   for i=0,action.items:size()-1 do
    local item=action.items:get(i)
    local original=snapshot.entries[i+1]
    assert(item==original.item and item:getID()==original.id and item:getFullType()==original.kind,'merged first craft original input identity changed')
    if not isClient()or original.keep then
     assert(item:getContainer()==r.state.root and r.state.root:getItemById(original.id)==item,'merged first craft unpaid or keep input left root')
    else
     assert(not r.state.root:getItemById(original.id),'merged first Host craft material was not paid before native perform')
    end
   end
   if isClient()then
    assert(#r.states==2 and r.states[1].state=='started'and r.states[2].state=='completed',
     'merged first Host craft payment lacks its original terminal receipt')
   end
  end
  return true
 end
 if phase=='perform'and capture(action)then
  r.native=r.native or action.action
  assert(action.action==r.native and action.toolkitQueueOperation==r.token,'merged executor native identity changed')
  local row=transaction(action);row.id=action.item:getID();row.groups=#action.queueList
  assert(#r.begins<2,'merged future internal group performed')
  assert(row.id==r.proof.chosenIds[#r.begins+1],'merged internal group order differs from stock pending IDs')
  if isClient()then assert(row.transaction~=0 and row.done and not row.rejected,'merged pickup lacks successful native Host receipt')end
  if r.cancelled then assert(row.transaction==r.cancelTransaction,'merged current Host transaction was replaced after cancel')end
  r.begins[#r.begins+1]=row;return true
 end
 if phase=='perform'and action==r.tail then return true end
end
function M.finished(action,phase,succeeded)
 local r=run;if not r then return end
 if action==r.crafts[1]and(phase=='perform'or phase=='complete')then
  assert(succeeded,'merged first craft native completion failed')
  if phase=='perform'then r.craftPerform=r.craftPerform+1 else r.craftComplete=r.craftComplete+1 end
 end
 if action==r.executor and phase=='perform'then
  assert(succeeded and action.action==r.native,'merged native perform failed or replaced executor')
  local begin=r.begins[#r.begins];assert(begin and #r.finishes+1==#r.begins,'merged native trace unpaired')
  local item=assert(r.state.root:getItemById(begin.id),'merged performed item did not reach root')
  assert(item:getContainer()==r.state.root and not r.source:getItemById(begin.id),'merged performed item remains at source')
  r.finishes[#r.finishes+1]={id=begin.id,inRoot=true,succeeded=true,remainingGroups=#action.queueList,
   transactionAfter=action.transactionId or 0}
  if #r.finishes==1 then
   assert(#action.queueList==2 and action.queueList[1].items[1]:getID()==r.proof.chosenIds[2]
    and action.queueList[2].items[1]:getID()==r.proof.chosenIds[3],'merged first native perform did not preserve the later groups')
   r.proof.mergeObserved=true
  else
   assert(#action.queueList==0 and(action.transactionId or 0)==0,
    'merged native perform reset or submitted the unearned future internal group')
  end
 end
 if action==r.tail and phase=='perform'then assert(succeeded,'merged independent reader failed');r.tailFinish=r.tailFinish+1 end
end
function M.serverState(value)
 local r=run;local first=r and r.crafts[1]
 if not first or value.player~=r.ids.playerId or value.transaction~=first.toolkitNativeTransaction or value.kind~=first.toolkitNativeKind then return end
 local row={protocol=value.protocol,player=value.player,transaction=value.transaction,kind=value.kind,token=value.token,state=value.state}
 r.states[#r.states+1]=row
 print('[CRAFT_UI_TEST] OUTCOME '..require('QueueHealthEvents').encode({case=r.ids.case,receipt=row}));return true
end
function M.observe(queue)
 local r=assert(run)
 assert(not r.failure,r.failure)
 r.returnWorker=r.returnWorker or require('Neat_Crafting/NC_VanillaInputTransfer').isReturningInputs(getPlayer())
 assert(not r.returnWorker,'merged cancellation triggered automatic PutBack')
 for _,action in ipairs(queue.queue)do
  if action.Type=='ISHandcraftAction'and action.craftRecipe==r.recipe then
   if not r.crafts[1]then r.crafts[1]=action end
   assert(action==r.crafts[1],'merged cancellation queued a second craft')
  end
 end
 local current=queue.current
 if current and current.Type=='ISHandcraftAction'and current.craftRecipe==r.recipe and current:isStarted()and current:getJobDelta()>0 then
  if not r.crafts[1]then M.started(current)end
  r.craftNative=r.craftNative or current.action
  if not r.firstInputs then
   local expected,selected,entries={},{},{}
   for i=1,3 do expected[r.ids.materials[i]]=false end
   for _,meta in ipairs(r.ids.toolMeta)do expected[meta.id]=true end
   assert(current.items and current.items:size()==5,'merged first craft concrete allocation differs')
   for i=0,current.items:size()-1 do
    local item=current.items:get(i);local id=item:getID()
    assert(expected[id]~=nil and not selected[id]and item:getContainer()==r.state.root
     and r.state.root:getItemById(id)==item,'merged first craft input was not canonical at positive native progress')
    selected[id]=true;entries[#entries+1]={item=item,id=id,kind=item:getFullType(),keep=expected[id]}
   end
   for id in pairs(expected)do assert(selected[id],'merged first craft omitted an original input')end
   r.firstInputs={list=current.items,entries=entries}
   r.proof.priorInputIds={r.ids.materials[1],r.ids.materials[2],r.ids.materials[3]}
  end
  r.proof.firstCraftProgress=true
 end
 if current and current.Type=='ISInventoryTransferAction'and current.destContainer==r.state.root then capture(current)end
 if current and current==r.executor then r.native=r.native or current.action end
 if r.cancelled and current==r.executor then
  assert(current.action==r.native and current.transactionId==r.cancelTransaction,'merged active allocation/transaction changed after request')
 end
 if current and current==r.tail and current:isStarted()and current:getJobDelta()>0 then r.proof.tailProgress=true end
end
function M.intervene(queue,enqueueReader)
 local r=assert(run);if r.cancelled or not r.executor or #r.finishes~=1 then return r.tail end
 local action=r.executor
 if queue.current~=action or not action:isStarted()or action:getJobDelta()<=0 or action:getJobDelta()>=1 then return end
 local t=transaction(action)
 if isClient()and(t.transaction==0 or t.done or t.rejected)then return end
 assert(#r.begins==1 and #action.queueList==2 and #action.queueList[1].items==1 and #action.queueList[2].items==1,
  'merged cancellation missed current plus unsubmitted internal group')
 local chosen=r.proof.chosenIds
 assert(action.item:getID()==chosen[2]and action.queueList[2].items[1]:getID()==chosen[3],'merged cancellation selected wrong internal group')
 for i=2,3 do assert(r.source:getItemById(chosen[i]),'merged current/future item already paid')end
 assert(r.craftPerform==1 and r.craftComplete==(isClient()and 0 or 1),'merged prior craft boundaries differ')
 for i=1,3 do assert(not r.state.root:getItemById(r.ids.materials[i]),'merged prior preferred material was not paid')end
 local baseline={};for _,id in ipairs(r.ids.baselineOutputIds)do baseline[id]=true end
 local outputs={};for i=0,r.state.root:getItems():size()-1 do local item=r.state.root:getItems():get(i)
  if item:getFullType()=='Base.WoodenStick2'and not baseline[item:getID()]then outputs[#outputs+1]=item:getID()end
 end
 assert(#outputs==1,'merged prior output absent or duplicated');r.proof.priorOutputId=outputs[1]
 local wait=queue.queue[2]
 assert(wait and wait.Type=='NC_InputTransferWait'and wait.toolkitQueueOperation==r.token and not wait.action and not wait:isStarted(),
  'merged original ready barrier absent or allocated')
 r.wait,r.waitCallback,r.waitArgs=wait,wait.onCompleteFunc,wait.onCompleteArgs
 r.tail=enqueueReader();r.tailToken=assert(r.tail.toolkitQueueOperation)
 assert(r.tailToken~=r.token and queue.queue[3]==r.tail and #queue.queue==3 and not r.tail.action,'merged independent tail admission differs')
 r.cancelTransaction=t.transaction;r.proof.progress=action:getJobDelta()
 local groups,group,items=action.queueList,action.queueList[1],action.queueList[1].items
 local workflow,pending=r.owner.progressiveCraftBatch,r.owner.ncPendingTransferIds
 r.proof.operationClick=Batch.click(queue,r.token)
 assert(queue.current==action and action.action==r.native and action.transactionId==t.transaction and action:isStarted()
  and r.token.toolkitCancelled==true and queue.toolkitCancel~=action,'merged header replaced or stopped current native transfer')
 assert(action.queueList==groups and #groups==1 and groups[1]==group and group.items==items and #items==1
  and items[1]==action.item and action.item:getID()==chosen[2]
  and r.owner.progressiveCraftBatch==workflow and r.owner.ncPendingTransferIds==pending
  and queue.queue[2]==wait and wait.onCompleteFunc==r.waitCallback and wait.onCompleteArgs==r.waitArgs
  and not wait.action and queue.queue[3]==r.tail and not r.tail.action,
  'merged header replaced current group/workflow or original pending wait/tail')
 r.proof.currentGroupRetained=true;r.proof.futurePrunedAtClick=true;r.proof.workflowRetained=true
 r.proof.waitRetained=true;r.proof.readerRetained=true
 r.proof.nativeContinued=true;r.cancelled=true
 return r.tail
end
function M.ready()
 local r=assert(run)
 return r.cancelled and(not isClient()or #r.states==2)
end
function M.finish(authority)
 local r=assert(run);local p=r.proof
 assert(not r.failure,r.failure)
 assert(r.cancelled and #r.crafts==1 and #r.begins==2 and #r.finishes==2,'merged exact native execution trace differs')
 assert(r.tailStarts==1 and r.tailFinish==1 and p.tailProgress and authority.tailRead,'merged original independent reader did not finish')
 assert(r.owner.progressiveCraftBatch==nil and r.owner.ncPendingTransferIds==nil and r.owner.ncIterationInputs==nil
  and r.owner.ncCurrentCraftConsumableIds==nil and #(r.owner.ncReturnEntries or {})==0
  and not r.logic:isCraftActionInProgress()and(r.owner.craftTimes or 0)==0,'merged owner retained stale preparation')
 assert(not r.returnWorker and r.wait.onCompleteFunc==r.waitCallback and r.wait.onCompleteArgs==r.waitArgs
  and not r.wait.action,'merged ready barrier ran or was replaced')
 local chosen=p.chosenIds
 for _,m in ipairs(authority.materialStates)do
  if m.id==chosen[1]or m.id==chosen[2]then assert(m.rootCount==1 and m.sourceCount==0,'merged authority did not confirm paid selected group')end
  if m.id==chosen[3]then assert(m.rootCount==0 and m.sourceCount==1,'merged authority paid unsubmitted group')end
 end
 assert(authority.outputIds[1]==p.priorOutputId,'merged paid craft output identity changed')
 if isClient()then assert(r.states[1].state=='started'and r.states[2].state=='completed','merged first craft Host outcome differs')end
 p.nativeTrace={begins=r.begins,finishes=r.finishes};p.transactionAtCancel=r.cancelTransaction
 p.craftPerform=r.craftPerform;p.craftComplete=r.craftComplete;p.tailStarts=r.tailStarts;p.tailFinish=r.tailFinish
 p.futureUnsubmitted=true;p.panelCleared=true;p.waitRetired=true;p.noSecondCraft=true;p.noAutoPutBack=true
 local value={event='case',id=r.ids.case,status='passed',requested=3,actions=1,mergedPickup=p,
  outcomeTrace=r.states,playerId=r.ids.playerId,interrupted=true,tokenCancelled=r.token.toolkitCancelled==true,
  stock={p4Absent=true,progressive=true,direct=false,all=true,returnWorker=false}}
 for key,entry in pairs(authority)do if key~='case'then value[key]=entry end end
 return value
end
-- A failed observation must fail the fixture without aborting or replaying the
-- native callback. Surface the stored error from the next ordinary fixture tick.
for _,name in ipairs({'started','begin','finished'})do
 local callback=M[name]
 M[name]=function(...)
  local ok,value=pcall(callback,...)
  if not ok then if run then run.failure=tostring(value)end;return false end
  return value
 end
end
return M
