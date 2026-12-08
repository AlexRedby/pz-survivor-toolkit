local M={}
local F=require 'QueueNeatMergedFixture'
local Batch=require 'QueueNeatBatchCancel'
local Separate=require 'QueueNeatSeparatePickup'
local Mixed=require 'QueueNeatMixedPickup'
local Ready=require 'QueueNeatLaterInputReady'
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
 if F.multi(ids.case)then
  for index=0,F.mixed(ids.case)and 3 or 2 do
   local script=logic:getRecipe():getInputs():get(index)
   local manual=logic:getManualInputsFor(script,ArrayList.new())
   assert(manual and manual:size()==F.slotCount(ids.case,index),'multi preferred slot allocation differs')
   for i=0,manual:size()-1 do local id=manual:get(i):getID();assert(not seen[id],'multi preferred input duplicated');seen[id]=true end
  end
 else
  assert(selected and selected:size()==3,'merged preferred inputs are not the three original Planks')
  for i=0,selected:size()-1 do seen[selected:get(i):getID()]=true end
 end
 for i=1,F.priorCount(ids.case)do assert(seen[ids.materials[i]],'merged preferred input identity differs')end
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
 if F.worldLater(ids.case)then run.proof.walkingStarts=0;run.proof.deferredApproachStarts=0 end
end
local function capture(action)
 local r=run
 if not r or action.Type~='ISInventoryTransferAction'or action.destContainer~=r.state.root then return end
 if F.separate(r.ids.case)then return Separate.capture(r,action)end
 if r.executor then return r.executor==action end
 local owner=r.owner;local pending=owner.ncPendingTransferIds
 if F.mixed(r.ids.case)and r.craftPerform==1 and owner.craftTimes==2 and owner.progressiveCraftBatch then
  assert(pending and #pending==F.pendingCount(r.ids.case),
   'mixed later transfer allocation count differs: '..tostring(pending and #pending)..' at '..action.item:getFullType())
 end
 if owner.craftTimes~=2 or not owner.progressiveCraftBatch or not pending or #pending~=F.pendingCount(r.ids.case)then return end
 local source
 if F.worldLater(r.ids.case)then
  source=assert(require('QueueNeatWorldSource').fixed(r.ids.worldSources[1],getPlayer()))
  assert(action.srcContainer==source and r.state.worldSourcesDiscovered==true,'later world source was not discovered through stock loot UI')
 else source=assert(r.state.root:getItemById(r.ids.bags[1])):getItemContainer()end
 assert(action.srcContainer==source and(F.worldLater(r.ids.case)or getPlayer():getWornItem(source:getContainingItem():canBeEquipped())==source:getContainingItem()),
  'merged pickup source is not the exact worn bag')
 local chosen,seen={},{}
 for _,id in ipairs(pending)do
  local index=#chosen+1
  local itemSource=F.mixed(r.ids.case)and index==5 and assert(require('QueueNeatWorldSource').fixed(r.ids.worldSources[2],getPlayer()))or source
  local item=assert(itemSource:getItemById(id),'merged pending item absent from original source')
  local kind=F.multi(r.ids.case)and({'Base.TreeBranch2','Base.Nails','Base.Nails','Base.Screws','Base.Rope'})[index]or 'Base.TreeBranch2'
  assert(item:getFullType()==kind and not seen[id],'merged pending allocation differs')
  assert(index~=1 and index~=5 and F.multi(r.ids.case)and item:getWeight()<=0.1 or item:getWeight()>0.1,
   'merged pending native group weight differs')
  seen[id]=true;chosen[#chosen+1]=id
 end
 local snapshots={}
 for _,entry in ipairs(owner.ncIterationInputs or {})do for _,selected in ipairs(entry.items)do snapshots[selected.id]=true end end
 for _,id in ipairs(chosen)do assert(snapshots[id],'merged pending transfer absent from stock iteration snapshot')end
 local available={};for i=F.priorCount(r.ids.case)+1,#r.ids.materials do available[r.ids.materials[i]]=true end
 for _,id in ipairs(chosen)do assert(available[id],'merged stock selected a foreign alternative')end
 r.originalGroups=action.queueList
 r.executor,r.native,r.source,r.token=action,action.action,source,assert(action.toolkitQueueOperation)
 r.proof.chosenIds=chosen;r.proof.stockSnapshot=true;r.proof.sourceWorn=true
 r.proof.executorStarts=action.action and 1 or 0
 if F.worldLater(r.ids.case)then
  r.proof.sourceWorn=nil;r.proof.sourceWorld=r.ids.worldSources[1];r.proof.stockDiscovery=true
 end
 if F.multi(r.ids.case)then
  r.proof.activePayloadIds={chosen[2],chosen[3]};r.proof.deferredIds={chosen[4]}
 end
 if F.mixed(r.ids.case)then Mixed.capture(r,ISTimedActionQueue.getTimedActionQueue(getPlayer()))end
 return true
end
function M.started(action)
 local r=run;if not r then return end
 if F.mixed(r.ids.case)then Mixed.started(r,action)end
 if F.worldLater(r.ids.case)then
  if action.Type=='ISQueueActionsAction'then r.proof.deferredApproachStarts=r.proof.deferredApproachStarts+1 end
  if action.Type=='ISWalkToTimedAction'or action.Type=='ISWalkToTimedActionF'or action.Type=='ISPathFindAction'then
   r.proof.walkingStarts=r.proof.walkingStarts+1
  end
 end
 if action.Type=='ISHandcraftAction'and action.craftRecipe==r.recipe then
  assert(not r.crafts[1]or r.crafts[1]==action,'merged cancellation started a second craft: executor='..tostring(r.executor~=nil)
   ..' transfers='..#r.finishes..' observedProgress='..tostring(r.mixedProgress))
  assert(action.onStartTarget==r.owner and action.onCompleteTarget==r.owner and action.onCancelTarget==r.owner
   and action.onStartFunc==r.owner.onHandcraftActionStart and action.onCompleteFunc==r.owner.onHandcraftActionComplete
   and action.onCancelFunc==r.owner.onHandcraftActionCancelled and action:getDuration()==150
   and not action.character:isTimedActionInstant(),'merged first craft callbacks or native duration differ')
  r.crafts[1]=action;r.token=action.toolkitQueueOperation
 end
 if F.separate(r.ids.case)then Separate.started(r,action);return end
 if capture(action)then r.proof.executorStarts=r.proof.executorStarts+1 end
 if action==r.tail then r.tailStarts=r.tailStarts+1;assert(action.toolkitQueueOperation==r.tailToken,'merged reader regrouped')end
end
local function payloadIds(items)
 local ids={};for _,item in ipairs(items)do ids[#ids+1]=item:getID()end;return ids
end
local function activeIds(r)
 return F.multi(r.ids.case)and r.proof.activePayloadIds or {r.proof.chosenIds[2]}
end
local function futureIds(r)
 return F.multi(r.ids.case)and r.proof.deferredIds or {r.proof.chosenIds[3]}
end
local function assertPayload(items,ids,message)
 assert(#items==#ids,message)
 for i,id in ipairs(ids)do assert(items[i]:getID()==id,message)end
end
local function transaction(action)
 local id=action.transactionId or 0
 return {transaction=id,done=isClient()and id~=0 and isItemTransactionDone(id)==true or false,
  rejected=isClient()and id~=0 and isItemTransactionRejected(id)==true or false}
end
local function assertCurrentPayload(r,action)
 assert(action.queueList==r.cancelGroups and #action.queueList==1 and action.queueList[1]==r.cancelGroup
  and r.cancelGroup.items==r.cancelItems,'multi active group allocation changed after request')
 assertPayload(r.cancelItems,activeIds(r),'multi active payload changed after request')
 local t=transaction(action)
 for i,original in ipairs(r.cancelPayload)do
  local expected=original
  if t.done and not t.rejected then
   expected=assert(r.state.root:getItemById(original:getID()),'multi Host Done exact active item absent from root')
   assert(expected:getContainer()==r.state.root and expected:getFullType()==original:getFullType()
    and not r.source:getItemById(original:getID()),'multi Host Done changed exact payload endpoint')
  end
  assert(r.cancelItems[i]==expected,'multi active member replaced outside native Host Done')
 end
 assert(action.item==r.cancelItems[1],'multi current item differs from native active payload')
end
function M.begin(action,phase)
 local r=run;if not r then return end
 if phase~='perform'and phase~='complete'then return end
 if action==r.crafts[1]then
  if phase=='perform'then
   if F.worldLater(r.ids.case)then
    assert(PZSurvivorToolkit.ActionQueueOperations.preparationScope(action.character)==nil,'later world continuation retained synchronous producer scope')
    r.proof.continuationScopeAbsent=true
   end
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
 if F.separate(r.ids.case)then return Separate.begin(r,action,phase)end
 if F.laterInputReady(r.ids.case)and Mixed.begin(r,action,phase)then return true end
 if phase=='perform'and capture(action)then
  r.native=r.native or action.action
  assert(action.action==r.native and action.toolkitQueueOperation==r.token,'merged executor native identity changed')
  local row=transaction(action);row.id=action.item:getID();row.groups=#action.queueList
  if F.laterInputReady(r.ids.case)then
   assert(action.queueList==r.originalGroups,'input-ready original merged groups allocation replaced')
   local expected=r.originalPayloads and r.originalPayloads[#r.begins]
   if expected then assert(action.queueList[1]==expected.group and expected.group.items==expected.items,
    'input-ready original merged payload table replaced')end
  end
  assert(#r.begins<(F.inputReady(r.ids.case)and 3 or 2),'merged future internal group performed')
  local index=#r.begins+1
  local expectedId=F.multi(r.ids.case)and index==3 and r.proof.chosenIds[4]or r.proof.chosenIds[index]
  assert(row.id==expectedId,'merged internal group order differs from stock pending IDs')
  if isClient()then assert(row.transaction~=0 and row.done and not row.rejected,'merged pickup lacks successful native Host receipt')end
  if r.cancelled and F.multi(r.ids.case)then assertCurrentPayload(r,action)end
  if r.cancelled and F.mixed(r.ids.case)then Mixed.observe(r,ISTimedActionQueue.getTimedActionQueue(getPlayer()))end
  if r.cancelled then assert(not F.inputReady(r.ids.case)and row.transaction==r.cancelTransaction,'merged pickup ran or changed after cancel')end
  if F.multi(r.ids.case)then
   row.payloadIds=#r.begins==0 and {r.proof.chosenIds[1]}or #r.begins==1 and activeIds(r)or futureIds(r)
   -- SP merges inside original perform, so its first boundary is still singleton.
   assertPayload(action.queueList[1].items,row.payloadIds,'multi native perform payload identity differs')
  end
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
 if F.separate(r.ids.case)then Separate.finished(r,action,phase,succeeded);return end
 if F.laterInputReady(r.ids.case)then Mixed.finished(r,action,phase,succeeded)end
 if action==r.executor and phase=='perform'then
  assert(succeeded and action.action==r.native,'merged native perform failed or replaced executor')
  local begin=r.begins[#r.begins];assert(begin and #r.finishes+1==#r.begins,'merged native trace unpaired')
  for _,id in ipairs(begin.payloadIds or {begin.id})do
   local item=assert(r.state.root:getItemById(id),'merged performed item did not reach root')
   assert(item:getContainer()==r.state.root and not r.source:getItemById(id),'merged performed item remains at source')
  end
  r.finishes[#r.finishes+1]={id=begin.id,inRoot=true,succeeded=true,remainingGroups=#action.queueList,
   transactionAfter=action.transactionId or 0}
  if F.multi(r.ids.case)then r.finishes[#r.finishes].payloadIds=begin.payloadIds end
  if #r.finishes==1 then
   assert(#action.queueList==2,'merged first native perform did not preserve the later groups')
   assertPayload(action.queueList[1].items,activeIds(r),'merged stock active native payload differs')
   assertPayload(action.queueList[2].items,futureIds(r),'merged stock future native payload differs')
   if F.multi(r.ids.case)then
    r.proof.nativeGroups={{r.proof.chosenIds[1]},payloadIds(action.queueList[1].items),payloadIds(action.queueList[2].items)}
   end
   if F.laterInputReady(r.ids.case)then
    r.originalPayloads={}
    for i,group in ipairs(action.queueList)do r.originalPayloads[i]={group=group,items=group.items}end
   end
   r.proof.mergeObserved=true
  elseif F.inputReady(r.ids.case)and #r.finishes==2 then
   assert(#action.queueList==1,'input-ready second native group did not preserve the final group')
   assertPayload(action.queueList[1].items,futureIds(r),'input-ready final native payload changed')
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
   for i=1,F.priorCount(r.ids.case)do expected[r.ids.materials[i]]=false end
   for _,meta in ipairs(r.ids.toolMeta)do expected[meta.id]=true end
   assert(current.items and current.items:size()==F.priorCount(r.ids.case)+2,'merged first craft concrete allocation differs')
   for i=0,current.items:size()-1 do
    local item=current.items:get(i);local id=item:getID()
    assert(expected[id]~=nil and not selected[id]and item:getContainer()==r.state.root
     and r.state.root:getItemById(id)==item,'merged first craft input was not canonical at positive native progress')
    selected[id]=true;entries[#entries+1]={item=item,id=id,kind=item:getFullType(),keep=expected[id]}
   end
   for id in pairs(expected)do assert(selected[id],'merged first craft omitted an original input')end
   r.firstInputs={list=current.items,entries=entries}
   r.proof.priorInputIds={};for i=1,F.priorCount(r.ids.case)do r.proof.priorInputIds[i]=r.ids.materials[i]end
  end
  r.proof.firstCraftProgress=true
 end
 if F.separate(r.ids.case)then Separate.observe(r,queue);return end
 if current and current.Type=='ISInventoryTransferAction'and current.destContainer==r.state.root then capture(current)end
 if current and current==r.executor then
  r.native=r.native or current.action
  if F.inputReady(r.ids.case)and not r.wait then
   -- SP merges on perform, so other pickups may still precede the wait.
   for i=2,#queue.queue do
    local member=queue.queue[i]
    if member.toolkitQueueOperation~=r.token then break end
    if member.Type=='NC_InputTransferWait'then
     assert(not r.wait and not member.action,'input-ready original owner wait duplicated or already allocated')
     r.wait,r.waitCallback,r.waitArgs=member,member.onCompleteFunc,member.onCompleteArgs
    end
   end
   assert(r.wait,'input-ready original owner wait missing')
  end
 end
 if r.cancelled and current==r.executor then
  assert(current.action==r.native and current.transactionId==r.cancelTransaction,'merged active allocation/transaction changed after request')
  if F.multi(r.ids.case)then
   assertCurrentPayload(r,current)
  end
 end
 if F.mixed(r.ids.case)then Mixed.observe(r,queue)end
 if current and current==r.tail and current:isStarted()and current:getJobDelta()>0 then r.proof.tailProgress=true end
end
local function cancelInputReady(r,queue,enqueueReader)
 if r.cancelled or not r.executor or #r.finishes~=3 then return r.tail end
 local wait=r.wait
 if queue.current~=wait or not wait.action then return end
 assert(queue.queue[1]==wait and #queue.queue==1 and wait.Type=='NC_InputTransferWait'
  and wait.toolkitQueueOperation==r.token and wait.onCompleteFunc==r.waitCallback and wait.onCompleteArgs==r.waitArgs,
  'input-ready original current wait or continuation changed')
 local native=wait.action
 assert(not native:finished()and not native:isForceComplete(),'input-ready wait already completed before header')
 assert(#r.crafts==1 and r.craftPerform==1 and r.craftComplete==(isClient()and 0 or 1)
  and #r.begins==3 and #r.executor.queueList==0 and(r.executor.transactionId or 0)==0,
  'input-ready boundary lacks a single paid craft and completed original pickup executor')
 local localState={player=getPlayer()};for key,value in pairs(r.ids)do localState[key]=value end
 local receipt=assert(F.verify(localState),'input-ready exact pickups/output did not settle')
 for _,id in ipairs(r.proof.chosenIds)do
  local item=assert(r.state.root:getItemById(id),'input-ready selected pickup absent')
  assert(item:getContainer()==r.state.root and not r.source:getItemById(id)and not item:getIsCraftingConsumed(),
   'input-ready pickup not canonical unspent root')
 end
 r.proof.priorOutputId=receipt.outputIds[1]
 r.tail=enqueueReader();r.tailToken=assert(r.tail.toolkitQueueOperation)
 assert(r.tailToken~=r.token and queue.queue[2]==r.tail and #queue.queue==2 and not r.tail.action,
  'input-ready original independent reader admission differs')
 r.proof.waitType=wait.Type;r.proof.waitWasCurrent=true;r.proof.waitAllocated=true
 r.proof.waitNativeStarted=native:isStarted();r.proof.allPickupsSettledBeforeClick=true
 r.proof.pendingIds={};for _,id in ipairs(r.owner.ncPendingTransferIds or {})do r.proof.pendingIds[#r.proof.pendingIds+1]=id end
 assert(#r.proof.pendingIds==#r.proof.chosenIds,'input-ready stock pending ID count changed')
 for i,id in ipairs(r.proof.chosenIds)do
  assert(r.proof.pendingIds[i]==id,'input-ready stock pending exact IDs changed')
 end
 r.proof.operationClick=Batch.click(queue,r.token,wait)
 assert(r.token.toolkitCancelled==true and wait.action==native and queue.current==wait and queue.queue[1]==wait
  and wait.onCompleteFunc==r.waitCallback and wait.onCompleteArgs==r.waitArgs
  and not native:finished()and not native:isForceComplete()and queue.toolkitCancel~=wait,
  'input-ready header changed or stopped the native local wait')
 assert(queue.queue[2]==r.tail and not r.tail.action and r.tail.toolkitQueueOperation==r.tailToken,
  'input-ready header replaced original independent reader')
 r.waitNative=native;r.proof.waitNativeRetained=true;r.proof.readerRetained=true;r.cancelled=true
 return r.tail
end
function M.intervene(queue,enqueueReader)
 local r=assert(run)
 if F.laterInputReady(r.ids.case)then return Ready.intervene(r,queue,enqueueReader)end
 if F.separate(r.ids.case)then return Separate.intervene(r,queue,enqueueReader)end
 if F.inputReady(r.ids.case)then return cancelInputReady(r,queue,enqueueReader)end
 if r.cancelled or not r.executor or #r.finishes~=1 then return r.tail end
 local action=r.executor
 if queue.current~=action or not action:isStarted()then return end
 local progress=action:getJobDelta()
 if F.mixed(r.ids.case)then r.mixedProgress=math.max(r.mixedProgress or -1,progress)end
 -- A light shelf pickup can receive Done before the world UI observes
 -- positive progress. The original transaction is already live at zero.
 local allowZero=isClient()and F.worldLater(r.ids.case)
 if progress<0 or progress>=1 or(progress==0 and not allowZero)then return end
 local t=transaction(action)
 if isClient()and(t.transaction==0 or t.done or t.rejected)then return end
 assert(#r.begins==1 and #action.queueList==2,
  'merged cancellation missed current plus unsubmitted internal group')
 local chosen=r.proof.chosenIds
 assert(action.item:getID()==chosen[2],'merged cancellation selected wrong internal group')
 assertPayload(action.queueList[1].items,activeIds(r),'merged cancellation active payload differs')
 assertPayload(action.queueList[2].items,futureIds(r),'merged cancellation future payload differs')
 for i=2,F.mixed(r.ids.case)and 4 or #chosen do assert(r.source:getItemById(chosen[i]),'merged current/future item already paid')end
 if F.mixed(r.ids.case)then Mixed.pending(r,queue)end
 assert(r.craftPerform==1 and r.craftComplete==(isClient()and 0 or 1),'merged prior craft boundaries differ')
 for i=1,F.priorCount(r.ids.case)do assert(not r.state.root:getItemById(r.ids.materials[i]),'merged prior preferred material was not paid')end
 local baseline={};for _,id in ipairs(r.ids.baselineOutputIds)do baseline[id]=true end
 local outputs={};for i=0,r.state.root:getItems():size()-1 do local item=r.state.root:getItems():get(i)
  if item:getFullType()=='Base.WoodenStick2'and not baseline[item:getID()]then outputs[#outputs+1]=item:getID()end
 end
 assert(#outputs==1,'merged prior output absent or duplicated');r.proof.priorOutputId=outputs[1]
 local suffix=F.mixed(r.ids.case)and 1 or 0
 local wait=queue.queue[2+suffix]
 assert(wait and wait.Type=='NC_InputTransferWait'and wait.toolkitQueueOperation==r.token and not wait.action and not wait:isStarted(),
  'merged original ready barrier absent or allocated')
 r.wait,r.waitCallback,r.waitArgs=wait,wait.onCompleteFunc,wait.onCompleteArgs
 r.tail=enqueueReader();r.tailToken=assert(r.tail.toolkitQueueOperation)
 assert(r.tailToken~=r.token and queue.queue[3+suffix]==r.tail and #queue.queue==3+suffix and not r.tail.action,'merged independent tail admission differs')
 r.cancelTransaction=t.transaction;r.proof.progress=action:getJobDelta()
 local groups,group,items=action.queueList,action.queueList[1],action.queueList[1].items
 local originals={};for i,item in ipairs(items)do originals[i]=item end
 local workflow,pending=r.owner.progressiveCraftBatch,r.owner.ncPendingTransferIds
 r.proof.operationClick=Batch.click(queue,r.token)
 assert(queue.current==action and action.action==r.native and action.transactionId==t.transaction and action:isStarted()
  and r.token.toolkitCancelled==true and queue.toolkitCancel~=action,'merged header replaced or stopped current native transfer')
 assert(action.queueList==groups and #groups==1 and groups[1]==group and group.items==items and #items==#originals
  and items[1]==action.item and action.item:getID()==chosen[2]
  and r.owner.progressiveCraftBatch==workflow and r.owner.ncPendingTransferIds==pending
  and queue.queue[2+suffix]==wait and wait.onCompleteFunc==r.waitCallback and wait.onCompleteArgs==r.waitArgs
  and not wait.action and queue.queue[3+suffix]==r.tail and not r.tail.action,
  'merged header replaced current group/workflow or original pending wait/tail')
 for i,item in ipairs(originals)do assert(items[i]==item,'merged header replaced a current payload member')end
 assertPayload(items,activeIds(r),'merged header changed active payload identities')
 if F.multi(r.ids.case)then
  r.cancelGroup,r.cancelItems,r.cancelPayload,r.cancelGroups=group,items,originals,groups
  r.proof.activePayloadRetained=true;r.proof.allDeferredPruned=true
 end
 if F.mixed(r.ids.case)then
  Mixed.pending(r,queue);r.proof.separateRetainedUntilSettlement=true
 end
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
 if F.laterInputReady(r.ids.case)then return Ready.finish(r,authority)end
 if F.separate(r.ids.case)then return Separate.finish(r,authority)end
 if F.mixed(r.ids.case)then Mixed.finish(r)end
 local ready=F.inputReady(r.ids.case);local groups=ready and 3 or 2
 assert(r.cancelled and #r.crafts==1 and #r.begins==groups and #r.finishes==groups,'merged exact native execution trace differs')
 assert(r.tailStarts==1 and r.tailFinish==1 and p.tailProgress and authority.tailRead,'merged original independent reader did not finish')
 assert(r.owner.progressiveCraftBatch==nil and r.owner.ncPendingTransferIds==nil and r.owner.ncIterationInputs==nil
  and r.owner.ncCurrentCraftConsumableIds==nil and #(r.owner.ncReturnEntries or {})==0
  and not r.logic:isCraftActionInProgress()and(r.owner.craftTimes or 0)==0,'merged owner retained stale preparation')
 assert(not r.returnWorker and r.wait.onCompleteFunc==r.waitCallback and r.wait.onCompleteArgs==r.waitArgs
  and(ready or not r.wait.action),'merged ready barrier ran or was replaced')
 if ready then
  assert(r.wait.action==r.waitNative and r.waitNative:finished()and not r.waitNative:isForceComplete(),
   'input-ready native wait did not finish naturally')
  p.waitNativeFinished=true;p.waitNativeSame=true
 end
 if F.worldLater(r.ids.case)then
  assert(p.walkingStarts==0 and p.deferredApproachStarts==0 and p.continuationScopeAbsent,
   'later world adjacent continuation allocated a deferred approach or physical walk')
 end
 local localReceipt
 if F.multi(r.ids.case)then
  local localState={player=getPlayer()}
  for key,value in pairs(r.ids)do localState[key]=value end
  localReceipt=assert(F.verify(localState),'multi exact local endpoint verification failed')
 end
 local chosen=p.chosenIds;local paid={[chosen[1]]=true};local deferred={}
 for _,id in ipairs(activeIds(r))do paid[id]=true end
 for _,id in ipairs(futureIds(r))do if ready then paid[id]=true else deferred[id]=true end end
 local rootIds,sourceIds={},{}
 for _,m in ipairs(authority.materialStates)do
  if paid[m.id]then assert(m.rootCount==1 and m.sourceCount==0,'merged authority did not confirm full paid payload')end
  if deferred[m.id]then assert(m.rootCount==0 and m.sourceCount==1,'merged authority paid unsubmitted group')end
  if m.rootCount==1 then rootIds[#rootIds+1]=m.id end
  if m.sourceCount==1 then sourceIds[#sourceIds+1]=m.id end
 end
 if F.multi(r.ids.case)then
  table.sort(rootIds);table.sort(sourceIds)
  p.authorityRootIds=rootIds;p.authoritySourceIds=sourceIds
  p.finalRootIds={};p.finalSourceIds={}
  for _,m in ipairs(localReceipt.materialStates)do
   if m.rootCount==1 then p.finalRootIds[#p.finalRootIds+1]=m.id end
   if m.sourceCount==1 then p.finalSourceIds[#p.finalSourceIds+1]=m.id end
  end
  table.sort(p.finalRootIds);table.sort(p.finalSourceIds)
  assert(#p.finalRootIds==#rootIds and #p.finalSourceIds==#sourceIds,'multi local/authority endpoint counts differ')
  for i,id in ipairs(rootIds)do assert(p.finalRootIds[i]==id,'multi exact local/authority root IDs differ')end
  for i,id in ipairs(sourceIds)do assert(p.finalSourceIds[i]==id,'multi exact local/authority source IDs differ')end
  assert(localReceipt.outputIds[1]==p.priorOutputId and localReceipt.tailRead,'multi local output or original reader differs')
 end
 assert(authority.outputIds[1]==p.priorOutputId,'merged paid craft output identity changed')
 if isClient()then assert(r.states[1].state=='started'and r.states[2].state=='completed','merged first craft Host outcome differs')end
 p.nativeTrace={begins=r.begins,finishes=r.finishes};if not ready then p.transactionAtCancel=r.cancelTransaction end
 p.craftPerform=r.craftPerform;p.craftComplete=r.craftComplete;p.tailStarts=r.tailStarts;p.tailFinish=r.tailFinish
 if not ready then p.futureUnsubmitted=true end
 p.panelCleared=true;p.waitRetired=true;p.noSecondCraft=true;p.noAutoPutBack=true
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
