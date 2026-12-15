require 'PZSurvivorToolkit/ActionQueuePanel'
require 'ISUI/ISInventoryPaneContextMenu'
require 'ISUI/ISWorldObjectContextMenu'
require 'ISUI/ISFluidContainerMenu'
local F=require 'QueueConsumableRestoration'
local P=require 'QueueEnergyPlacement'
local J=require 'QueueHealthEvents'
local config=require 'QueueTestSelection'
local T=PZSurvivorToolkit
local Operations=require 'PZSurvivorToolkit/ActionQueueOperations'
local Stops=require 'QueueConsumableStops'
local index,phase,started,ready,done=1,'prepare',false,false,false
local ids,state,authority,previous,receipt,placing,placement,proof,quiet,evidence
local since=getTimestampMs()
local bodyAction
local transfers={}
local transferRows={}
local function raw(name,row)print('[CONSUMABLE_RESTORATION] '..name..' '..J.encode(row))end
local function q()return ISTimedActionQueue.getTimedActionQueue(getPlayer())end
local function empty()return #q().queue==0 and not getPlayer():hasTimedActions()end
local function editor()
 local expected=config.options.queue_editor_enabled~=false
 local actual=PZAPI.ModOptions:getOptions('PZSurvivorToolkit'):getOption('ActionQueue'):getValue()
 assert(actual==expected and T.Settings.actionQueue()==expected,'consumable queue editor setting changed');return actual
end
local function diagnostics()
 local player=getPlayer();local rows={}
 for _,entry in ipairs(transferRows)do
  if entry.action.allowMissingItems==true then local supported,detail=T.ActionQueueSettlement.returnExecutionSupported(entry.action,T.ActionQueueExecution.matches);entry.row.returnSupported=supported;entry.row.returnDetail=detail or false end
  rows[#rows+1]=entry.row
 end
 local fluid=bodyAction and T.ActionQueueRestoration.fluidItem(bodyAction)
 local matching=bodyAction and T.ActionQueuePolicy.matchesNative(bodyAction)or false
 local carried=state and T.ActionQueuePolicy.isCarriedContainer(state.bag:getItemContainer(),player)or false
 return{operation=bodyAction and T.ActionQueueSettlement.operationState(bodyAction)or false,
  blocked=player and T.ActionQueueSettlement.blockedReturns(player)or{},snapshot=state and F.snapshot(state)or false,
  body=bodyAction and{type=bodyAction.Type,itemId=bodyAction.item and bodyAction.item:getID()or false,
   native=bodyAction.action~=nil,started=bodyAction:isStarted(),delta=bodyAction:getJobDelta(),source=tostring(bodyAction.srcContainer),destination=tostring(bodyAction.destContainer)}or false,
  transfers=rows,policyMatches=matching,fluidItemId=fluid and fluid:getID()or false,carriedSource=carried}
end
local function observeTransfers()
 for _,action in ipairs(q().queue)do
  if action.Type==evidence.bodyType then bodyAction=action end
  if action.Type=='ISInventoryTransferAction'and not transfers[action]then
   local row={type=action.Type,itemId=action.item and action.item:getID()or false,
    source=tostring(action.srcContainer),destination=tostring(action.destContainer),native=false,started=false,progress=false,transaction=0}
   local entry={action=action,row=row};transfers[action]=entry;transferRows[#transferRows+1]=entry
  end
 end
 for _,entry in ipairs(transferRows)do local action,row=entry.action,entry.row
  row.native=row.native or action.action~=nil;row.started=row.started or action:isStarted()
  row.progress=row.progress or q().current==action and action:getJobDelta()>0
  row.transaction=action.transactionId or row.transaction
  if isClient()and row.transaction~=0 then
   row.done=isItemTransactionDone(row.transaction);row.rejected=isItemTransactionRejected(row.transaction)
  end
 end
end
local function request(command)
 local args={case=config.cases[index],placement=placement,proof=proof}
 if isClient()then sendClientCommand('ConsumableRestorationTest',command,args)
 elseif command=='Prepare'then authority=F.prepare(getPlayer(),args.case,placement,proof,previous);previous=nil;ids=authority.ids;raw('PREPARED',ids)
 elseif command=='ObserveStop'then local stopped=assert(F.observeStopped(authority));raw('STOPPED_AUTHORITY',stopped);Stops.receiveAuthority(stopped)
 else receipt=assert(F.stopCase(ids.case)and F.observeStopped(authority)or F.verify(authority),'SP consumable final effects differ');raw('AUTHORITY',receipt)end
end
Events.OnServerCommand.Add(function(module,command,args)
 if module~='ConsumableRestorationTest'or done then return end
 if command=='Failed'then print('[QUEUE_TEST] FAIL consumable-restoration '..tostring(args.error));done=true
 elseif command=='Prepared'then ids=args elseif command=='Stopped'then Stops.receiveAuthority(args)elseif command=='Verified'then receipt=args end
end)
local function produce()
 local player=getPlayer();local input=assert(F.find(player,ids.inputId));local before=F.snapshot(state)
 local pane=assert(getPlayerInventory(player:getPlayerNum()));pane:refreshBackpacks()
 local available=false;for _,entry in ipairs(pane.backpacks)do if entry.inventory==state.bag:getItemContainer()then available=true end end
 if not available then return end
 player:getStats():set(CharacterStat.HUNGER,.5);player:getStats():set(CharacterStat.THIRST,.8);player:getBodyDamage():setHealthFromFoodTimer(0);player:getMoodles():Update()
 if isClient()then syncPlayerStats(player,SyncPlayerStatsPacket.getBitMaskForStat(CharacterStat.HUNGER)+SyncPlayerStatsPacket.getBitMaskForStat(CharacterStat.THIRST))end
 local name
 if ids.case=='compost'then
  local compost=F.compost(ids);if not compost or compost:getCompost()~=35 then return end
  name='ISWorldObjectContextMenu.onGetCompost';Operations.run(ISWorldObjectContextMenu.onGetCompost,compost,input,player)
 elseif F.fluidCase(ids.case)then name='ISFluidContainerMenu.emptyFluidContainer';Operations.run(ISFluidContainerMenu.emptyFluidContainer,player,input:getFluidContainer())
 else name='ISInventoryPaneContextMenu.onEatItems';Operations.run(ISInventoryPaneContextMenu.onEatItems,{input},ids.case=='food-partial'and .5 or 1,player:getPlayerNum())end
 local body=ids.case=='compost'and'PZSurvivorToolkitCollectCompost'or F.fluidCase(ids.case)and'ISFluidEmptyAction'or'ISEatFoodAction'
 evidence={case=ids.case,producer=name,inputId=input:getID(),editor=editor(),before=before,actions={},bodyType=body,bodyProgress=false,tailProgress=false,editorTicks=0}
 for _,action in ipairs(q().queue)do evidence.actions[#evidence.actions+1]={type=action.Type,itemId=action.item and action.item:getID()or false,duration=action.maxTime}end
 ISInventoryPaneContextMenu.onDrinkFluid(assert(F.find(player,ids.tailId)),1,player)
 Stops.begin(state,evidence)
 assert(not empty(),'native consumable producer queued no work');phase='running';since=getTimestampMs();quiet=nil
 raw('PRODUCER',evidence)
end
require('QueuePreflight').onGameStart(Events,function()started=true;since=getTimestampMs()end)
require('QueuePreflight').onTick(Events,function()
 if not started or done then return end
 local ok,reason=pcall(function()
  local player=getPlayer();if not player then return end
  if not ready then
   if isClient()~=(config.kind=='mp')or isClient()and(player:getOnlineID()<0 or player:getUsername()~='client1')then return end
   assert(not P4TidyUpMeister and not getActivatedMods():contains('P4TidyUpMeister'),'consumable native own-return provider required')
   assert(not player:isTimedActionInstant(),'ordinary consumable native durations required')
   if config.options.legacy_force_reequip then
    local options=PZAPI.ModOptions:getOptions('PZSurvivorToolkit')
    assert(options:getOption('ForceReequip')==nil and not T.Settings.restorationContextMenu(),
     'legacy restoration profile did not migrate as expected')
    raw('LEGACY_PROFILE',{contextMenu=false,forceOptionRegistered=false})
   end
   PZAPI.ModOptions:getOptions('PZSurvivorToolkit'):getOption('ActionQueue'):setValue(config.options.queue_editor_enabled~=false)
   player:setGodMod(true);player:setGhostMode(true);player:setAutoDrink(false);getCore():setOptionAutoDrink(false);getCore():setOptionPauseOnFocusloss(false)
   if SurvivalGuide and SurvivalGuide.instance then SurvivalGuide.instance:setVisible(false)end
   ready=true
  end
  editor();assert(getTimestampMs()-since<120000,'consumable phase timeout '..phase)
  if phase=='prepare'then
   assert(empty());placement=placement or P.choose(player);placing=placing or P.beginCentered(player,placement);proof=P.poll(placing);if not proof then return end
   phase='prepared';request('Prepare')
  elseif phase=='prepared'and ids then state=F.resolve(player,ids);if state then produce()end
  elseif phase=='running'then
   observeTransfers()
   evidence.editorTicks=evidence.editorTicks+1
   local action=q().current
   if action and action:isStarted()and action:getJobDelta()>0 then
    if action.Type==evidence.bodyType then local item=action.item or action.container and action.container:getOwner();assert(item and item:getID()==ids.inputId,'started consumable body changed exact input');evidence.bodyProgress=true;evidence.bodyDuration=action.maxTime;evidence.bodyItemId=item:getID();if not evidence.bodyDiagnostic then evidence.bodyDiagnostic=diagnostics();raw('BODY',{case=ids.case,diagnostics=evidence.bodyDiagnostic})end end
    if action.Type=='ISDrinkFluidAction'and action.item and action.item:getID()==ids.tailId then evidence.tailProgress=true end
   end
   local pendingStop=Stops.tick(q())
   if pendingStop=='observe-stop'then request('ObserveStop')end
   if pendingStop then return end
   if not empty()then quiet=nil;return end
   quiet=quiet or getTimestampMs();if getTimestampMs()-quiet<1000 then return end
   if not F.stopCase(ids.case)then assert(evidence.bodyProgress and evidence.tailProgress,'native consumable body or independent tail did not progress')end
   Stops.finish(q());evidence.diagnostics=diagnostics();raw('SETTLEMENT',{case=ids.case,diagnostics=evidence.diagnostics,cancellation=evidence.cancellation})
   assert(#T.ActionQueueSettlement.blockedReturns(player)==0,'consumable return left blocked debt')
   phase='receipt';since=getTimestampMs();request('Verify')
  elseif phase=='receipt'and receipt then
   assert(empty(),'consumable receipt arrived before native/Lua idle')
   local final=F.stopCase(ids.case)and F.observeStopped(state)or F.verify(state);if not final then return end
   final.authority=nil;local copy={};for k,v in pairs(receipt)do if k~='authority'then copy[k]=v end end
   assert(F.same(final,copy),'consumable client/authority final receipts differ')
   evidence.after=final;evidence.authority=receipt;raw('EVIDENCE',evidence)
   if not isClient()then previous=authority end
   index=index+1;if not config.cases[index]then raw('COMPLETE',{cases=config.cases});done=true;return end
   ids,state,authority,receipt,placing,placement,proof,quiet,evidence,bodyAction=nil,nil,nil,nil,nil,nil,nil,nil,nil,nil;transfers={};transferRows={};phase='prepare';since=getTimestampMs()
  end
 end)
 if not ok then print('[QUEUE_TEST] FAIL consumable-restoration client '..tostring(reason));raw('FAILED',{phase=phase,error=tostring(reason),diagnostics=diagnostics()});done=true end
end)
