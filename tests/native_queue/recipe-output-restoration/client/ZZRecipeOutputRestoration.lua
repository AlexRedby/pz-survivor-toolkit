require 'PZSurvivorToolkit/ActionQueuePanel'
require 'ISUI/ISInventoryPaneContextMenu'
require 'TimedActions/ISWalkToTimedAction'
local F=require 'QueueRecipeOutputRestoration'
local P=require 'QueueEnergyPlacement'
local J=require 'QueueHealthEvents'
local config=require 'QueueTestSelection'
local T=PZSurvivorToolkit
local index,phase,started,ready,done=1,'prepare',false,false,false
local ids,state,authority,previous,receipt,placing,placement,proof,quiet,evidence,body
local since=getTimestampMs()
local receiptSince,lastDiagnostic,walk
local sourceKinds={}
local function raw(name,row)print('[RECIPE_OUTPUT_RESTORATION] '..name..' '..J.encode(row))end
local function q()return ISTimedActionQueue.getTimedActionQueue(getPlayer())end
local function empty()return #q().queue==0 and not getPlayer():hasTimedActions()end
local function diagnostics()
 local rows={}
 for _,action in ipairs(q().queue)do
  rows[#rows+1]={type=action.Type,started=action:isStarted(),progress=action.action and action:isStarted()and action:getJobDelta()or false,duration=action.maxTime}
 end
 local book=ids and F.find(getPlayer(),ids.tailId)
 local outputs=T.ActionQueueRecipeOutputs
 return{phase=phase,queued=rows,current=q().current and q().current.Type or false,timed=getPlayer():hasTimedActions(),
  receiptsSupported=T.RecipeOutputReceipts and T.RecipeOutputReceipts.supported()or false,
  outputState=outputs and type(outputs.diagnostics)=='function'and outputs.diagnostics(body)or false,
  snapshot=state and F.snapshot(state)or false,bookPlayerPages=book and getPlayer():getAlreadyReadPages(book:getFullType())or false,
  authorityReceived=receipt~=nil}
end
-- Observe the common native boundaries, including sub-tick lightweight drops.
-- No action methods or item state are changed by this observer.
local floorActions={}
local function floorAction(action)
 if phase~='running'or not ids or not ids.floor or action.character~=getPlayer()
  or action.Type~='PZSurvivorToolkitReturnRecipeOutput'or not evidence then return end
 local row=floorActions[action]
 if not row then
  row={id=action.item:getID(),type=action.Type,duration=action.maxTime,
   stockDuration=ISDropWorldItemAction.getDuration(action),allocated=false,started=false,rootBefore=false,worldAbsentBefore=false,events={}}
  floorActions[action]=row;evidence.floorReturns[#evidence.floorReturns+1]=row
 end
 row.allocated=row.allocated or action.action~=nil
 row.started=row.started or action:isStarted()==true
 local held=action.item:getContainer()==getPlayer():getInventory()and getPlayer():getInventory():getItemWithID(row.id)==action.item
 row.rootBefore=row.rootBefore or held
 row.worldAbsentBefore=row.worldAbsentBefore or held and not action.item:getWorldItem()
 return row
end
assert(T.ActionQueueLifecycle.registerObserver('fixture-recipe-floor-output',{
 started=function(action)local row=floorAction(action);if row then row.admitted=true end end,
 begin=function(action,boundary)
  local row=floorAction(action);if not row then return end
  row.events[#row.events+1]={boundary='begin',phase=boundary,allocated=action.action~=nil,started=action:isStarted()==true}
  return true
 end,
 finish=function(action,boundary,succeeded)
  local row=floorAction(action);if not row then return end
  row.events[#row.events+1]={boundary='finish',phase=boundary,succeeded=succeeded==true}
 end,
}))
Events.OnServerCommand.Add(function(module,command,args)
 if module~='PZSurvivorToolkitRecipes'or command~='Created'or not ids or not ids.floor or not evidence then return end
 local row={module=module,command=command,recipe=args.recipe,onlineID=args.onlineID,watchID=args.watchID,floorWatch=args.floorWatch,consumed={},outputs={}}
 for _,entry in ipairs(args.consumed or{})do row.consumed[#row.consumed+1]={id=entry.id,fullType=entry.fullType}end
 for _,entry in ipairs(args.outputs or{})do row.outputs[#row.outputs+1]={id=entry.id,fullType=entry.fullType}end
 table.sort(row.consumed,function(a,b)return a.id<b.id end);table.sort(row.outputs,function(a,b)return a.id<b.id end)
 evidence.serverCreated[#evidence.serverCreated+1]=row;raw('NATIVE_CREATED',{case=ids.case,receipt=row})
end)
local EatSmart=require 'QueueRecipeEatSmart'
for _,case in ipairs(config.cases)do if case=='open-eatsmart'then
 EatSmart.install(function()return phase,ids,evidence end);break
end end
local CanObservation=require 'QueueRecipeCanObservation'
for _,case in ipairs(config.cases)do if case:sub(1,4)=='can-'then
 CanObservation.install(F,function()return phase,ids,state,evidence,body end,raw);break
end end
local function request(command)
 local args={case=config.cases[index],placement=placement,proof=proof}
 if isClient()then sendClientCommand('RecipeOutputRestorationTest',command,args)
 elseif command=='Prepare'then authority=F.prepare(getPlayer(),args.case,placement,proof,previous);previous=nil;ids=authority.ids;raw('PREPARED',ids)
 elseif command=='Inject'then local row=F.inject(authority);state.injected=row;evidence.injected=row;raw('INJECTED',{case=ids.case,item=row})
 else receipt=F.verify(authority);if receipt then raw('AUTHORITY',receipt)end end
end
Events.OnServerCommand.Add(function(module,command,args)
 if module~='RecipeOutputRestorationTest'or done then return end
 if command=='Failed'then print('[QUEUE_TEST] FAIL recipe-output-restoration '..tostring(args.error));done=true
 elseif command=='Prepared'then ids=args
 elseif command=='Injected'then state.injected=args.item;evidence.injected=args.item
 elseif command=='Verified'then receipt=args end
end)
local function settings()
 local options=PZAPI.ModOptions:getOptions('PZSurvivorToolkit')
 local opening=ids.option==(ids.kind=='opening')
 options:getOption('RestoreOpeningOutputs'):setValue(opening)
 options:getOption('RestoreDismantleOutputs'):setValue(not opening)
 assert(T.Settings.restoreOpeningOutputs()==opening and T.Settings.restoreDismantleOutputs()==not opening,'independent recipe output settings did not apply')
end
local function sourceDiagnostics(recipe)
 local root=getPlayer():getInventory();local selected={}
 for _,id in ipairs(ids.inputIds)do selected[#selected+1]=assert(F.find(getPlayer(),id))end
 selected[#selected+1]=assert(F.find(getPlayer(),ids.toolId))
 local rows={};local inputs=recipe:getInputs()
 for n=0,inputs:size()-1 do
  local input=inputs:get(n);local row={index=n,amount=input:getIntAmount(),isKeep=input:isKeep(),isTool=input:isTool(),
   isReplace=input:isReplace(),isVariableAmount=input:isVariableAmount(),resourceType=tostring(input:getResourceType()),candidates={}}
  for _,item in ipairs(selected)do
   if input:containsItem(item:getScriptItem())then
    row.candidates[#row.candidates+1]={id=item:getID(),fullType=item:getFullType(),currentUses=item:getCurrentUses(),
     originalSource=F.location(state,item:getContainer()),
     relativeScale=input:getRelativeScale(item:getFullType())}
   end
  end
  rows[#rows+1]=row
 end
 local declared=false;local lines=recipe:getScriptLines()
 for n=0,lines:size()-1 do
  for key,value in lines:get(n):gmatch('([%w_]+)%s*[:=]%s*([%w_%.]+)')do
   if key:lower()=='oncreate'then declared=value end
  end
 end
 return{recipe=ids.recipe,case=ids.case,inputs=rows,onCreate=declared}
end
local function produce()
 local player=getPlayer();local input=assert(F.find(player,ids.inputIds[1]));local pane=assert(getPlayerInventory(player:getPlayerNum()));pane:refreshBackpacks()
 local available=false;for _,entry in ipairs(pane.backpacks)do if entry.inventory==state.bag:getItemContainer()then available=true end end
 if not available then return end
 if ids.world or ids.floor then
  getPlayerLoot(player:getPlayerNum()):refreshBackpacks()
  local containers=ISInventoryPaneContextMenu.getContainers(player);local source=ids.floor and ISInventoryPage.GetFloorContainer(player:getPlayerNum())or F.worldSource(ids);local exposed=false
  for n=0,containers:size()-1 do if containers:get(n)==source then exposed=true end end
  if not exposed then return end
  assert((ids.floor and F.floorState(state)or F.worldState(state)).reachable,'original native source must begin reachable')
  if ids.floor then assert(input:getContainer()==source and source:contains(input)and input:getWorldItem(),'native exact floor association missing')end
 end
 settings()
 local recipe=assert(getScriptManager():getCraftRecipe(ids.recipe),'native recipe missing '..ids.recipe)
 player:getStats():set(CharacterStat.HUNGER,.8);player:getBodyDamage():setHealthFromFoodTimer(0);player:getMoodles():Update()
 if isClient()then syncPlayerStats(player,SyncPlayerStatsPacket.getBitMaskForStat(CharacterStat.HUNGER))end
 local source=not sourceKinds[ids.recipe]and sourceDiagnostics(recipe)or nil
 evidence={case=ids.case,producer=ids.eat and'ISInventoryPaneContextMenu.onEatItems'or'ISInventoryPaneContextMenu.OnNewCraft',recipe=ids.recipe,
  option=ids.option,openingOption=T.Settings.restoreOpeningOutputs(),dismantleOption=T.Settings.restoreDismantleOutputs(),
  editor=T.Settings.actionQueue(),before=F.snapshot(state),bodyProgress=false,eatProgress=false,tailProgress=false,
  inputIds=ids.inputIds,actions={},transfers={},nativeDurations=true}
 if ids.world then
  evidence.worldSource=ids.worldSource;evidence.worldAtDispatch=F.worldState(state);evidence.worldAccessAtDispatch=F.worldAccess(state)
  assert(evidence.worldAccessAtDispatch.canAccess and evidence.worldAccessAtDispatch.safeHouseAllowed,'native fixed source access required')
 end
 if ids.can then CanObservation.begin(evidence,ids)end
 if ids.floor then
  floorActions={};evidence.floorReturns={};evidence.serverCreated={};evidence.actorOnlineID=player:getOnlineID()
  evidence.floorSource=ids.floorSource;evidence.floorAtDispatch=F.floorState(state)
 end
 if ids.eat then
  local lines=recipe:getScriptLines()
  for i=0,lines:size()-1 do
   for key,value in lines:get(i):gmatch('([%w_]+)%s*[:=]%s*([%w_%.]+)')do
    if key:lower()=='oncreate'then evidence.eatCallback=value end
   end
  end
  assert(evidence.eatCallback=='RecipeCodeOnCreate.openAndEat','native meal callback declaration differs')
  if ids.eatSmart then
   evidence.producer='ISInventoryPaneContextMenu.createMenu/EatSmartInt';evidence.eatStarts={};evidence.eatCommands={};evidence.eatOutputTransfers={}
   evidence.eatActorOnlineID=player:getOnlineID()
   EatSmart.dispatch(player,input,state.bag,pane.inventoryPane,recipe,evidence)
  else
   evidence.eatRequestedPercentage=50
   T.ActionQueueOperations.run(ISInventoryPaneContextMenu.onEatItems,{input},.5,player:getPlayerNum(),recipe,50)
  end
 else
  T.ActionQueueOperations.run(ISInventoryPaneContextMenu.OnNewCraft,input,recipe,player:getPlayerNum(),false)
 end
 for _,action in ipairs(q().queue)do
  evidence.actions[#evidence.actions+1]={type=action.Type,duration=action.maxTime}
  if action.Type=='ISHandcraftAction'then assert(not body,'multiple initial recipe actions');body=action end
 end
 assert(body and body.craftRecipe==recipe,'native producer failed to queue exact handcraft')
 if ids.can then CanObservation.afterProduce(evidence,body,ids)end
 if ids.eat then evidence.eatActionPercentage=body.eatPercentage;assert(body.eatPercentage==evidence.eatRequestedPercentage,'native meal requested wrong percentage')end
 evidence.bodyInputIds={};for n=0,body.items:size()-1 do local item=body.items:get(n);evidence.bodyInputIds[#evidence.bodyInputIds+1]=item:getID()end
 table.sort(evidence.bodyInputIds)
 if source then
  source.nativeSelected={};for n=0,body.items:size()-1 do
   local item=body.items:get(n)
   source.nativeSelected[#source.nativeSelected+1]={id=item:getID(),fullType=item:getFullType(),currentUses=item:getCurrentUses(),
    originalSource=F.location(state,item:getContainer())}
  end
  source.nativeSelectedCount=body.items:size();raw('SOURCE',source);sourceKinds[ids.recipe]=true
 end
 if ids.world or ids.floor then
  if ids.lostReach then
   local at=ids.escape;local square=assert(getCell():getGridSquare(at.x,at.y,at.z))
   walk=ISWalkToTimedAction:new(player,square);assert(walk.maxTime==-1,'native world escape must retain path-based duration')
   evidence.walk={producer='ISWalkToTimedAction:new',target=at,started=false,completed=false,duration=walk.maxTime}
   ISTimedActionQueue.add(walk)
  end
 end
 local book=assert(F.find(player,ids.tailId))
 player:setAlreadyReadPages(book:getFullType(),book:getNumberOfPages()-1)
 book:setAlreadyReadPages(book:getNumberOfPages()-1)
 ISTimedActionQueue.add(ISReadABook:new(player,book))
 phase='running';since=getTimestampMs();quiet=nil;raw('PRODUCER',evidence)
end
local function contractSummary(contract,source)
 return{present=type(contract)=='table',source=source or false,
  cancelWaiting=contract and contract.cancelWaiting==true or false,callbacksSafe=contract and contract.callbacksSafe==true or false,
  cancelOperation=contract and contract.cancelOperation or false,knownInputs=contract and contract.knownInputs or false,
  unknownOutputs=contract and contract.unknownOutputs==true or false}
end
local function cancelReadOnly(queue,target)
 local definitions=T.ActionQueueDefinitions;local candidates={}
 for _,id in ipairs(definitions.behaviorTypes[target.Type]or{})do
  local entry=definitions.entries[id];local ok,result=pcall(entry.behavior.matches,target)
  candidates[#candidates+1]={id=id,ok=ok,matched=ok and result==true or false,error=not ok and tostring(result)or false}
 end
 local contract,source=definitions.inspect(target)
 local policyContract,policySource=T.ActionQueuePolicy.inspect(target)
 local preview=T.ActionQueuePolicy.previewCancel(queue,target,false)
 local methods={}
 for _,name in ipairs({'start','stop','transferItem','forceCancel','onCompleteFunc','toolkitQueueSafeOnComplete'})do
  local callback=target[name];local row={kind=type(callback)}
  if type(callback)=='function'then
   local ok,file=pcall(getFilenameOfClosure,callback);row.source=ok and file or false
   local lineOk,line=pcall(getFirstLineOfClosure,callback);row.line=lineOk and line or false
  end
  methods[name]=row
 end
 local continuation=false
 if type(T.ActionQueueOperations.isContinuationPending)=='function'then continuation=T.ActionQueueOperations.isContinuationPending(target.toolkitQueueOperation)==true end
 local nativeMeta=false
 if type(toolkitLuaMetatableMatches)=='function'then nativeMeta=toolkitLuaMetatableMatches(target,ISInventoryTransferAction)==true end
 return{index=queue:indexOf(target),isCurrent=target==queue.current,nativeAbsent=target.action==nil,started=target.started or false,
  onStart=target.onStartFunc~=nil,onComplete=target.onCompleteFunc~=nil,onCancel=target.onCancelFunc~=nil,
  onFail=target.onFailFunc~=nil,additionalTest=target.additionalTest~=nil,adding=target._isAddingActions or false,
  linked=target.toolkitQueueLinked or false,retrigger=target.retriggerLastAction or false,continuationPending=continuation,
  rawMetatable=getmetatable(target)==ISInventoryTransferAction,nativeMetatable=nativeMeta,
  forceCancelNative=target.forceCancel==ISBaseTimedAction.forceCancel,candidates=candidates,
  definitions=contractSummary(contract,source),policy=contractSummary(policyContract,policySource),
  preview={reason=preview.reason or false,blocker=preview.blocker and preview.blocker.Type or false},methods=methods}
end
local function cancelWorldReturn()
 if not ids.cancelOne or evidence.cancelled then return end
 assert(not isClient(),'pending world return gesture is an SP-only case')
 local queue=q();local source=assert(F.worldSource(ids));local current=queue.current
 if not current or current.Type~='ISInventoryTransferAction'or current.srcContainer~=getPlayer():getInventory()
  or current.destContainer~=source or not current.action or not current:isStarted()then return end
 local candidates,target,token={},nil,current.toolkitQueueOperation
 local before={};local grouped=token~=nil
 for _,action in ipairs(queue.queue)do
  if action.Type=='ISInventoryTransferAction'and action.srcContainer==getPlayer():getInventory()and action.destContainer==source then
   before[#before+1]=action.item:getID();candidates[#candidates+1]=action
   grouped=grouped and action.toolkitQueueOperation==token
   if not target and action~=current and not action.action and not action:isStarted()then target=action end
  end
 end
 if not target then return end
 local created=body.logic:getRecipeData():getAllCreatedItems();local allIds={}
 for n=0,created:size()-1 do
  local item=created:get(n);assert(item:getFullType()==ids.outputType,'foreign native recipe output in cancellation case')
  allIds[#allIds+1]=item:getID()
 end
 assert(#allIds==ids.outputCount and grouped,'native created receipts or visible world-return group differs')
 local targetIndex=queue:indexOf(target);local following=queue.queue[targetIndex+1]
 assert(following and following.Type=='ISInventoryTransferAction'and following.srcContainer==getPlayer():getInventory()and following.destContainer==source
  and not following.action and not following:isStarted(),'first waiting world row needs a following pending sibling')
 local orderBefore={};for i,id in ipairs(before)do orderBefore[i]=id end
 local targetId=target.item:getID();local followingId=following.item:getID();local prestarted=target.action==nil and not target:isStarted()
 local accepted,reason,decision=T.ActionQueue.cancel(queue,target)
 local after={};for _,action in ipairs(queue.queue)do
  if action.Type=='ISInventoryTransferAction'and action.srcContainer==getPlayer():getInventory()and action.destContainer==source then after[#after+1]=action.item:getID()end
 end
 local orderAfter={};for i,id in ipairs(after)do orderAfter[i]=id end
 local readOnly=not accepted and cancelReadOnly(queue,target)or false
 table.sort(allIds);table.sort(before);table.sort(after)
 evidence.cancelled={producer='ActionQueue.cancel',id=targetId,unstarted=prestarted,accepted=accepted==true,reason=reason or false,
  activeSiblingId=current.item:getID(),activeSiblingStarted=true,followingSiblingId=followingId,followingUnstarted=true,
  followingPreserved=queue:indexOf(following)~=-1,queueOrderBefore=orderBefore,queueOrderAfter=orderAfter,
  decision=decision and{allowed=decision.allowed,reason=decision.reason,mode=decision.mode,blocker=decision.blocker and decision.blocker.Type or false}or false,
  readOnly=readOnly,nativeCreatedIds=allIds,queuedBefore=before,queuedAfter=after,removed=queue:indexOf(target)==-1,
  sharedVisibleGroup=grouped,groupPreserved=token and token.toolkitCancelled~=true or false}
 raw('CANCEL',{case=ids.case,control=evidence.cancelled})
 assert(accepted and evidence.cancelled.removed and evidence.cancelled.groupPreserved and evidence.cancelled.followingPreserved and #after==#before-1,
  'real controller did not cancel exactly one waiting world return: '..tostring(reason))
 state.cancelledId=targetId;authority.cancelledId=targetId
end
local function finishCase(final,status,reason)
 final.authority=nil
 evidence.after=final;evidence.authority=receipt;evidence.status=status;evidence.failureReason=reason or false
 raw('EVIDENCE',evidence)
 if not isClient()then previous=authority end
 index=index+1
 if not config.cases[index]then raw('COMPLETE',{cases=config.cases});done=true;return end
 ids,state,authority,receipt,placing,placement,proof,quiet,evidence,body=nil,nil,nil,nil,nil,nil,nil,nil,nil,nil
 walk=nil;phase='prepare';since=getTimestampMs()
end
require('QueuePreflight').onGameStart(Events,function()started=true;since=getTimestampMs()end)
require('QueuePreflight').onTick(Events,function()
 if not started or done then return end
 local ok,reason=pcall(function()
  local player=getPlayer();if not player then return end
  if not ready then
   if isClient()~=(config.kind=='mp')or isClient()and(player:getOnlineID()<0 or player:getUsername()~='client1')then return end
   assert(not P4TidyUpMeister and not getActivatedMods():contains('P4TidyUpMeister'),'recipe-output own-return provider required')
   assert(not player:isTimedActionInstant(),'native recipe durations required')
   PZAPI.ModOptions:getOptions('PZSurvivorToolkit'):getOption('ActionQueue'):setValue(config.options.queue_editor_enabled~=false)
   player:setGodMod(true);player:setGhostMode(true);player:setAutoDrink(false);getCore():setOptionAutoDrink(false);getCore():setOptionPauseOnFocusloss(false)
   if SurvivalGuide and SurvivalGuide.instance then SurvivalGuide.instance:setVisible(false)end;ready=true
  end
  assert(T.Settings.actionQueue()==(config.options.queue_editor_enabled~=false),'recipe-output editor setting changed')
  assert(getTimestampMs()-since<150000,'recipe-output phase timeout '..phase)
  if phase=='prepare'then
   assert(empty());placement=placement or P.choose(player);placing=placing or P.beginCentered(player,placement);proof=P.poll(placing);if not proof then return end
   phase='prepared';request('Prepare')
  elseif phase=='prepared'and ids then state=state or F.resolve(player,ids);if state then produce()end
  elseif phase=='running'then
   cancelWorldReturn()
   if ids.can then CanObservation.poll(evidence,ids,state)end
   local action=q().current
   if walk and action==walk and walk.action and walk:isStarted()then evidence.walk.started=true end
   if action and action:isStarted()and action:getJobDelta()>0 then
    if action==body then
     evidence.bodyProgress=true;evidence.bodyDuration=action.maxTime
     if not evidence.bodyDiagnostic then evidence.bodyDiagnostic=diagnostics();raw('BODY',{case=ids.case,diagnostics=evidence.bodyDiagnostic})end
     if not evidence.injectRequested then evidence.injectRequested=true;evidence.injectProgress=action:getJobDelta();request('Inject')end
    elseif action.Type=='ISEatFoodAction'then evidence.eatProgress=true;evidence.eatItemId=action.item:getID();evidence.eatDuration=action.maxTime;evidence.eatActualPercentage=action.percentage
    elseif action.Type=='ISReadABook'and action.item and action.item:getID()==ids.tailId then evidence.tailProgress=true end
    if (action.Type=='ISInventoryTransferAction'or ids.floor and action.Type=='PZSurvivorToolkitReturnRecipeOutput')and action.item then
     local key=tostring(action);local record=evidence.transfers[key]
     if not record then
      record={id=action.item:getID(),from=F.location(state,action.srcContainer),
       to=action.Type=='PZSurvivorToolkitReturnRecipeOutput'and'floor'or F.location(state,action.destContainer),duration=action.maxTime,progress=true,type=action.Type}
      if action.Type=='PZSurvivorToolkitReturnRecipeOutput'then
       record.from='root';record.rootPresent=action.item:getContainer()==player:getInventory()and player:getInventory():getItemWithID(action.item:getID())==action.item
       record.worldAbsent=not action.item:getWorldItem()
      elseif ids.floor and record.from=='floor'then record.sourceCanonical=action.srcContainer==ISInventoryPage.GetFloorContainer(player:getPlayerNum())end
      evidence.transfers[key]=record
     end
    end
   end
   if not empty()then quiet=nil;return end
   quiet=quiet or getTimestampMs();if getTimestampMs()-quiet<1200 then return end
   assert(evidence.bodyProgress and evidence.tailProgress and evidence.injected and(not ids.eat or evidence.eatProgress)and(not ids.cancelOne or evidence.cancelled and evidence.cancelled.accepted),'native recipe, concurrent decoy, eat or independent tail did not progress')
   if ids.can then CanObservation.finish(evidence,body)end
   if ids.eatSmart then EatSmart.finish(body,evidence)end
   if ids.floor then
    evidence.nativeCreatedIds={}
    if isClient()then
     assert(#evidence.serverCreated==1,'exact native authority-created receipt missing or duplicated')
     evidence.nativeCreatedSource='PZSurvivorToolkitRecipes/Created'
     for _,entry in ipairs(evidence.serverCreated[1].outputs)do evidence.nativeCreatedIds[#evidence.nativeCreatedIds+1]=entry.id end
    else
     evidence.nativeCreatedSource='RecipeData'
     local created=body.logic:getRecipeData():getAllCreatedItems()
     for n=0,created:size()-1 do evidence.nativeCreatedIds[#evidence.nativeCreatedIds+1]=created:get(n):getID()end
    end
    table.sort(evidence.nativeCreatedIds)
   end
   if ids.world or ids.floor then
    local finalSource=ids.floor and F.floorState(state)or F.worldState(state)
    if ids.floor then evidence.floorAtIdle=finalSource else evidence.worldAtIdle=finalSource end
    if walk then
     evidence.walk.completed=walk.result==BehaviorResult.Succeeded
     evidence.walk.final=finalSource.actor
     assert(evidence.walk.started and evidence.walk.completed,'ordinary native world escape did not complete')
    end
   end
   assert(#T.ActionQueueSettlement.blockedReturns(player)==0,'recipe output blocked return debt')
   raw('IDLE',{case=ids.case,diagnostics=diagnostics()})
   phase='receipt';since=getTimestampMs();receiptSince=since;lastDiagnostic=nil;request('Verify')
  elseif phase=='receipt'then
   if not isClient()and not receipt then request('Verify')end
   local final=receipt and F.verify(state)or nil
   if not receipt or not final then
    if not lastDiagnostic or getTimestampMs()-lastDiagnostic>1000 then
     lastDiagnostic=getTimestampMs();raw('VERIFY_WAIT',{case=ids.case,diagnostics=diagnostics()})
    end
    if getTimestampMs()-receiptSince>=5000 then
     local outputState=diagnostics().outputState
     local settled=type(outputState)=='table'and outputState.active==false and outputState.pending==false
     if not isClient()and empty()and settled then
      local failedAuthority=F.recordFailure(authority);local failedClient=F.recordFailure(state)
      assert(failedAuthority and failedClient,'physical failure cannot be safely reseeded')
      receipt=failedAuthority;raw('AUTHORITY',receipt)
      finishCase(failedClient,'failed','stable-idle-physical-outcome')
      return
     end
     error('recipe-output stable idle final receipt differs; unsafe to reseed')
    end
    return
   end
   final.authority=nil;local copy={};for k,v in pairs(receipt)do if k~='authority'then copy[k]=v end end
   assert(F.same(final,copy),'recipe-output client/authority receipts differ')
   finishCase(final,'passed')
  end
 end)
 if not ok then
  done=true
  print('[QUEUE_TEST] FAIL recipe-output-restoration client '..tostring(reason))
  local captured,detail=pcall(diagnostics)
  raw('FAILED',{phase=phase,error=tostring(reason),evidence=evidence or false,diagnostics=captured and detail or{error=tostring(detail)}})
 end
end)
