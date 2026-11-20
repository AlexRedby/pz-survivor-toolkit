require 'PZSurvivorToolkit/ActionQueuePanel'
require 'ISUI/ISInventoryPaneContextMenu'
local F=require 'QueueRecipeOutputRestoration'
local P=require 'QueueEnergyPlacement'
local J=require 'QueueHealthEvents'
local config=require 'QueueTestSelection'
local T=PZSurvivorToolkit
local index,phase,started,ready,done=1,'prepare',false,false,false
local ids,state,authority,previous,receipt,placing,placement,proof,quiet,evidence,body
local since=getTimestampMs()
local receiptSince,lastDiagnostic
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
     originalSource=item:getContainer()==state.bag:getItemContainer()and'bag'or item:getContainer()==root and'root'or'other',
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
 settings()
 local recipe=assert(getScriptManager():getCraftRecipe(ids.recipe),'native recipe missing '..ids.recipe)
 player:getStats():set(CharacterStat.HUNGER,.8);player:getBodyDamage():setHealthFromFoodTimer(0);player:getMoodles():Update()
 if isClient()then syncPlayerStats(player,SyncPlayerStatsPacket.getBitMaskForStat(CharacterStat.HUNGER))end
 local source=not sourceKinds[ids.recipe]and sourceDiagnostics(recipe)or nil
 evidence={case=ids.case,producer=ids.eat and'ISInventoryPaneContextMenu.onEatItems'or'ISInventoryPaneContextMenu.OnNewCraft',recipe=ids.recipe,
  option=ids.option,openingOption=T.Settings.restoreOpeningOutputs(),dismantleOption=T.Settings.restoreDismantleOutputs(),
  editor=T.Settings.actionQueue(),before=F.snapshot(state),bodyProgress=false,eatProgress=false,tailProgress=false,
  inputIds=ids.inputIds,actions={},transfers={},nativeDurations=true}
 if ids.eat then
  local lines=recipe:getScriptLines()
  for i=0,lines:size()-1 do
   for key,value in lines:get(i):gmatch('([%w_]+)%s*[:=]%s*([%w_%.]+)')do
    if key:lower()=='oncreate'then evidence.eatCallback=value end
   end
  end
  assert(evidence.eatCallback=='RecipeCodeOnCreate.openAndEat','native meal callback declaration differs')
  evidence.eatRequestedPercentage=50
  T.ActionQueueOperations.run(ISInventoryPaneContextMenu.onEatItems,{input},.5,player:getPlayerNum(),recipe,50)
 else
  T.ActionQueueOperations.run(ISInventoryPaneContextMenu.OnNewCraft,input,recipe,player:getPlayerNum(),false)
 end
 for _,action in ipairs(q().queue)do
  evidence.actions[#evidence.actions+1]={type=action.Type,duration=action.maxTime}
  if action.Type=='ISHandcraftAction'then assert(not body,'multiple initial recipe actions');body=action end
 end
 assert(body and body.craftRecipe==recipe,'native producer failed to queue exact handcraft')
 if ids.eat then evidence.eatActionPercentage=body.eatPercentage;assert(body.eatPercentage==50,'native meal requested wrong percentage')end
 evidence.bodyInputIds={};for n=0,body.items:size()-1 do local item=body.items:get(n);evidence.bodyInputIds[#evidence.bodyInputIds+1]=item:getID()end
 table.sort(evidence.bodyInputIds)
 if source then
  source.nativeSelected={};for n=0,body.items:size()-1 do
   local item=body.items:get(n)
   source.nativeSelected[#source.nativeSelected+1]={id=item:getID(),fullType=item:getFullType(),currentUses=item:getCurrentUses(),
    originalSource=item:getContainer()==state.bag:getItemContainer()and'bag'or item:getContainer()==player:getInventory()and'root'or'other'}
  end
  source.nativeSelectedCount=body.items:size();raw('SOURCE',source);sourceKinds[ids.recipe]=true
 end
 local book=assert(F.find(player,ids.tailId))
 player:setAlreadyReadPages(book:getFullType(),book:getNumberOfPages()-1)
 book:setAlreadyReadPages(book:getNumberOfPages()-1)
 ISTimedActionQueue.add(ISReadABook:new(player,book))
 phase='running';since=getTimestampMs();quiet=nil;raw('PRODUCER',evidence)
end
local function finishCase(final,status,reason)
 final.authority=nil
 evidence.after=final;evidence.authority=receipt;evidence.status=status;evidence.failureReason=reason or false
 raw('EVIDENCE',evidence)
 if not isClient()then previous=authority end
 index=index+1
 if not config.cases[index]then raw('COMPLETE',{cases=config.cases});done=true;return end
 ids,state,authority,receipt,placing,placement,proof,quiet,evidence,body=nil,nil,nil,nil,nil,nil,nil,nil,nil,nil
 phase='prepare';since=getTimestampMs()
end
require('QueuePreflight').onGameStart(Events,function()started=true;since=getTimestampMs()end)
Events.OnTick.Add(function()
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
   local action=q().current
   if action and action:isStarted()and action:getJobDelta()>0 then
    if action==body then
     evidence.bodyProgress=true;evidence.bodyDuration=action.maxTime
     if not evidence.bodyDiagnostic then evidence.bodyDiagnostic=diagnostics();raw('BODY',{case=ids.case,diagnostics=evidence.bodyDiagnostic})end
     if not evidence.injectRequested then evidence.injectRequested=true;evidence.injectProgress=action:getJobDelta();request('Inject')end
    elseif action.Type=='ISEatFoodAction'then evidence.eatProgress=true;evidence.eatItemId=action.item:getID();evidence.eatDuration=action.maxTime;evidence.eatActualPercentage=action.percentage
    elseif action.Type=='ISReadABook'and action.item and action.item:getID()==ids.tailId then evidence.tailProgress=true end
    if action.Type=='ISInventoryTransferAction'and action.item then
     local key=tostring(action);local record=evidence.transfers[key]
     if not record then
      record={id=action.item:getID(),from=action.srcContainer==state.bag:getItemContainer()and'bag'or action.srcContainer==player:getInventory()and'root'or'other',
       to=action.destContainer==state.bag:getItemContainer()and'bag'or action.destContainer==player:getInventory()and'root'or'other',duration=action.maxTime,progress=true}
      evidence.transfers[key]=record
     end
    end
   end
   if not empty()then quiet=nil;return end
   quiet=quiet or getTimestampMs();if getTimestampMs()-quiet<1200 then return end
   assert(evidence.bodyProgress and evidence.tailProgress and evidence.injected and(not ids.eat or evidence.eatProgress),'native recipe, concurrent decoy, eat or independent tail did not progress')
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
