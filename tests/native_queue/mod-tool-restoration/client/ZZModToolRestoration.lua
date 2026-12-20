require 'PZSurvivorToolkit/ActionQueuePanel'
require 'ISUI/ISInventoryPaneContextMenu'
local F=require 'QueueModToolRestoration'
local Medical=require 'QueueMedicalMusicRestorationClient'
local Compost=require 'QueueCompostAcceptanceClient'
local Field=require 'QueueFieldRestorationClient'
local Fishing=require 'QueueFishingRestorationClient'
local Farming=require 'QueueFarmingRestorationClient'
local Upgrades=require 'QueueWeaponUpgradeRestorationClient'
local Firearms=require 'QueueFirearmRestorationClient'
local P=require 'QueueEnergyPlacement'
local J=require 'QueueHealthEvents'
local config=require 'QueueTestSelection'
if config.cases[1]=='animal-care-peers' then require 'QueueAnimalPeerClient';return end
local T=PZSurvivorToolkit
local Operations=require 'PZSurvivorToolkit/ActionQueueOperations'
local index,phase,started,ready,done=1,'prepare',false,false,false
local ids,state,authority,previous,receipt,placing,placement,proof,quiet,evidence,bodyAction,bodyReceipt,delay,compostDelay
local since=getTimestampMs()
local transfers,transferRows={},{}
local releasedGear
local function raw(name,row)print('[MOD_TOOL_RESTORATION] '..name..' '..J.encode(row))end
local function q()return ISTimedActionQueue.getTimedActionQueue(getPlayer())end
local function empty()return #q().queue==0 and not getPlayer():hasTimedActions()end
local function animalCase()return ids and string.sub(ids.case,1,7)=='animal-'end
local function clientModule()
    if ids.case:match('^animal%-feed%-carried') then return require 'QueueCarriedFeedClient' end
    local case=ids.case
    if case=='compost'then return Compost end
    if case:match('^cut%-') then return require 'QueueVegetationStopClient' end
    if case:match('^archery%-') then return require 'QueueArcheryRestorationClient' end
    if case:match('^cart%-') then return require 'QueueCartRestorationClient' end
    if case:match('^repair%-') then return require 'QueueInventoryRepairClient' end
    if case:match('^animal%-hook%-') then return require 'QueueHookRestorationClient' end
    if case:match('^animal%-trough') then return require 'QueueTroughRestorationClient' end
    if case:match('^animal%-lure') then return require 'QueueLureRestorationClient' end
    if case:match('^animal%-slaughter') then return require 'QueueSlaughterRestorationClient' end
    if case:match('^animal%-hutch') then return require 'QueueHutchRestorationClient' end
    if case:match('^animal%-rake') then return require 'QueueRakeRestorationClient' end
    if animalCase()then return require 'QueueAnimalRestorationClient' end;if string.sub(ids.case,1,9)=="worksite-" then return require "QueueWorksiteRestorationClient" end;if string.sub(ids.case,1,8)=='firearm-'then return Firearms end;if string.sub(ids.case,1,8)=='upgrade-'then return Upgrades end;if string.sub(ids.case,1,8)=='farming-'then return Farming end;if string.sub(ids.case,1,8)=='fishing-'then return Fishing end;return F.module(ids.case)==F.module('ground-fill')and Field or Medical end
local function wantedEditor()
 return config.options.queue_editor_enabled~=false and config.cases[index]~='repair-deplete' and config.cases[index]~='repair-floor-full'
end
local function editor()
 local expected=wantedEditor()
 local actual=PZAPI.ModOptions:getOptions('PZSurvivorToolkit'):getOption('ActionQueue'):getValue()
 assert(actual==expected and T.Settings.actionQueue()==expected,'mod tool editor setting changed');return actual
end
local function diagnostics()
 local extra=state and ids and string.sub(ids.case,1,8)=='fishing-'and Fishing.diagnostics(state)or false
 local farm=state and ids and string.sub(ids.case,1,8)=='farming-'and Farming.diagnostics(state)or false
 local firearm=state and ids and string.sub(ids.case,1,8)=='firearm-'and Firearms.diagnostics(state)or false
 return{farmingBody=farm,fishingTimeline=extra,firearm=firearm,snapshot=state and F.snapshot(state)or false,blocked=T.ActionQueueSettlement.blockedReturns(getPlayer()),
  body=bodyAction and{type=bodyAction.Type,native=bodyAction.action~=nil,started=bodyAction.action and bodyAction:isStarted()or false,delta=bodyAction.action and bodyAction:getJobDelta()or false}or false,transfers=transferRows}
end
local function actionItem(action)
 if action.Type=='VRO_DoFixAction' then return action.brokenItem end
 if action.Type=='ISAddFluidFromItemAction' then return action.itemFrom end
 if action.Type=='ISHutchCleanFloor' then return action.mop end
 if action.Type=='ISShovelGround' then return action.emptyBag end
 if action.Type=='ISDisinfect' then return action.alcohol end
 local item=action.item or action.lure or action.rod or action.weapon or action.gun
 if item and instanceof(item,'InventoryItem') then return item end
end
local function trackTransfer(action)
 local entry=transfers[action]
 if not entry then
  local row={itemId=action.item and action.item:getID()or false,source=tostring(action.srcContainer),destination=tostring(action.destContainer),progress=false}
  entry={action=action,row=row};transfers[action]=entry;transferRows[#transferRows+1]=row
 end
 return entry.row
end
function bookControlsNativeTransferStop(action,native,point,returned)
 if state and action==state.returnAction then Firearms.transferStop(state,action,native,point,returned,trackTransfer(action))end
end
local function directCount(container,id)
 if not container then return 0 end
 local items=container:getItems();local count=0
 for i=0,items:size()-1 do if items:get(i):getID()==id then count=count+1 end end
 return count
end
local function transferWitness(action,boundary,succeeded)
 if (phase~='running'and phase~='producing')or action.character~=getPlayer()or action.Type~='ISInventoryTransferAction'then return end
 local row=trackTransfer(action)
 if boundary=='started'then
  row.startedSourceCount=directCount(action.srcContainer,row.itemId);row.startedDestinationCount=directCount(action.destContainer,row.itemId)
 elseif boundary=='begin-perform'then row.nativeRef=action.action and tostring(action.action)or false
 elseif boundary=='finish-perform'then
  row.performed=succeeded==true and action.action~=nil and row.nativeRef==tostring(action.action)
  row.finishSourceCount=directCount(action.srcContainer,row.itemId);row.finishDestinationCount=directCount(action.destContainer,row.itemId)
  if ids and ids.case=='music-manual-transfer'and row.itemId==ids.deviceId and row.performed
   and row.startedSourceCount==1 and row.startedDestinationCount==0 and row.finishSourceCount==0 and row.finishDestinationCount==1 then
   bodyAction=action;evidence.bodyProgress=true;evidence.bodyDuration=action.maxTime;evidence.bodyItemId=row.itemId
   evidence.bodyProgressSource='exact-native-transfer-perform'
  end
 end
end
assert(T.ActionQueueLifecycle.registerObserver('fixture-mod-tool-transfers',{
 started=function(action)transferWitness(action,'started')end,
 begin=function(action,boundary)
  if boundary=='perform'and(phase=='running'or phase=='producing')and action.character==getPlayer()and action.Type=='ISInventoryTransferAction'then transferWitness(action,'begin-perform');return true end
  return false
 end,
 finish=function(action,boundary,succeeded)if boundary=='perform'then transferWitness(action,'finish-perform',succeeded)end end,
}))
local function observe()
 for _,action in ipairs(q().queue)do
  if action.Type==evidence.bodyType then bodyAction=action end
  if action.Type=='ISInventoryTransferAction'then trackTransfer(action)end
 end
 if bodyAction and isClient()then bodyReceipt=bodyReceipt or T.ActionQueueAcknowledgements.capture(bodyAction)end
 for _,entry in pairs(transfers)do local action,row=entry.action,entry.row
  row.progress=row.progress or q().current==action and action.action~=nil and action:isStarted()and action:getJobDelta()>0
 end
end
local function request(command)
 local args={case=config.cases[index],placement=placement,proof=proof,towelTerminal=state and state.towelTerminal or nil}
 if isClient()then sendClientCommand('ModToolRestorationTest',command,args)
 elseif command=='Prepare'then authority=F.prepare(getPlayer(),args.case,placement,proof,previous);previous=nil;ids=authority.ids;raw('PREPARED',ids)
 else
  if args.towelTerminal then F.module(args.case).acceptTerminal(authority,args.towelTerminal)end
  receipt=assert(F.verify(authority),'SP mod tool effects differ');raw('AUTHORITY',receipt)
  local firearmXP=require('QueueFirearmRestoration').chamberReward(authority)
  if firearmXP then raw('CHAMBER_XP',firearmXP)end
 end
end
Events.OnServerCommand.Add(function(module,command,args)
 if module~='ModToolRestorationTest'or done then return end
 if command=='Failed'then print('[QUEUE_TEST] FAIL mod-tool-restoration '..tostring(args.error));done=true
 elseif command=='Prepared'then ids=args elseif command=='Verified'then receipt=args end
end)
local function produce()
 local player=getPlayer();local pane=assert(getPlayerInventory(player:getPlayerNum()));pane:refreshBackpacks()
 evidence=evidence or{case=ids.case,editor=editor(),before=F.snapshot(state),actions={},bodyProgress=false,tailProgress=false,editorTicks=0}
 local result;phase='producing'
 if animalCase() or ids.case:match('^cut%-') or ids.case:match('^archery%-') or ids.case:match('^cart%-') or string.sub(ids.case,1,9)=='worksite-' or require('QueueWeaponUpgradeRestoration').bulk(ids.case)or string.sub(ids.case,1,8)=='fishing-'or ids.case=='firearm-smart-reload'or require('QueueFirearmRestoration').grouped(ids.case)then result=clientModule().produce(state,evidence)
 else Operations.run(function()result=clientModule().produce(state,evidence)end)end
 if result==false then phase='prepared';return end
 if type(result)=='table'then for key,value in pairs(result)do evidence[key]=value end end
 assert(evidence.bodyType and evidence.producer,'case producer metadata missing')
 if not evidence.tailQueued then
  player:getStats():set(CharacterStat.THIRST,.8);player:getMoodles():Update()
  if isClient()then syncPlayerStats(player,SyncPlayerStatsPacket.getBitMaskForStat(CharacterStat.THIRST))end
  ISInventoryPaneContextMenu.onDrinkFluid(assert(F.find(player,ids.tailId)),1,player)
 end
 for _,action in ipairs(q().queue)do local item=actionItem(action);evidence.actions[#evidence.actions+1]={type=action.Type,itemId=item and item:getID()or false,duration=action.maxTime}end
 assert(not empty(),'mod tool native producer queued no work');phase='running';since=getTimestampMs();quiet=nil;raw('PRODUCER',evidence)
end
require('QueuePreflight').onGameStart(Events,function()started=true;since=getTimestampMs()end)
require('QueuePreflight').onTick(Events,function()
 if not started or done then return end
 local ok,reason=pcall(function()
  local player=getPlayer();if not player then return end
  if phase=='receipt'and state and ids and string.sub(ids.case,1,8)=='fishing-'then Fishing.tick(state,evidence,q())end
  if not ready then
   if isClient()~=(config.kind=='mp')or isClient()and(player:getOnlineID()<0 or player:getUsername()~='client1')then return end
   assert(not P4TidyUpMeister and not getActivatedMods():contains('P4TidyUpMeister'),'mod tool own-return provider required')
   assert(not player:isTimedActionInstant(),'ordinary native action durations required')
   if config.options.legacy_force_reequip then
    local options=PZAPI.ModOptions:getOptions('PZSurvivorToolkit')
    assert(options:getOption('ForceReequip')==nil and not T.Settings.restorationContextMenu(),'legacy restoration profile did not migrate')
    raw('LEGACY_PROFILE',{contextMenu=false,forceOptionRegistered=false})
   end
   PZAPI.ModOptions:getOptions('PZSurvivorToolkit'):getOption('ActionQueue'):setValue(wantedEditor())
   player:setGhostMode(true);player:setAutoDrink(false);getCore():setOptionAutoDrink(false);getCore():setOptionPauseOnFocusloss(false)
   if SurvivalGuide and SurvivalGuide.instance then SurvivalGuide.instance:setVisible(false)end
   delay=require('QueueMedicalOutcomeDelay').install(config,{current=function()return state,evidence,bodyAction,bodyReceipt end,queue=q,snapshot=function()return F.snapshot(state)end})
   compostDelay=Compost.install(config,{current=function()return state,evidence,bodyAction,bodyReceipt end,queue=q})
   ready=true
  end
  if phase=='prepare'and config.cases[index]:match('^repair%-')then
   local option=PZAPI.ModOptions:getOptions('PZSurvivorToolkit'):getOption('ActionQueue')
   local expected=wantedEditor()
   if option:getValue()~=expected then option:setValue(expected)end
  end
  editor();assert(getTimestampMs()-since<120000,'mod tool phase timeout '..phase)
  if phase=='prepare'then
   assert(empty())
   if releasedGear then
    -- Do not let a late clear from the previous case erase the new grips.
    if player:getPrimaryHandItem() or player:getSecondaryHandItem() then return end
    for _,id in ipairs(releasedGear) do if F.find(player,id) then return end end
    releasedGear=nil
   end
   if not placement then placement=P.choose(player,F.module(config.cases[index]).hasLane)end
   placing=placing or P.beginCentered(player,placement);proof=P.poll(placing);if not proof then return end
   phase='prepared';request('Prepare')
  elseif phase=='prepared'and ids then state=state or F.resolve(player,ids);if state then produce()end
  elseif phase=='running'then
   observe();evidence.editorTicks=evidence.editorTicks+1
   local action=q().current
   -- Observe the native start of animation-driven actions without a timer.
   if action and action:isStarted() and (action:getJobDelta()>0 or
     (action==bodyAction and action.maxTime==-1
       and (action.Type=='ISLureAnimal' or action.Type=='WPANC_NockArrowAction' or action.Type=='ISChopTreeAction'))) then
    if action.Type==evidence.bodyType then
     local item=actionItem(action)
     if not evidence.bodyProgress then
      local expected=evidence.expectedBodyItemId
      if expected==nil then expected=evidence.bodyItemId end
      local itemId=item and item:getID()or false
      if expected~=nil then assert(itemId==expected,'first progressed native body exact input differs')end
      evidence.bodyDuration=action.maxTime;evidence.bodyItemId=itemId
     end
     evidence.bodyProgress=true
    end
    if action.Type=='ISDrinkFluidAction'and action.item and action.item:getID()==ids.tailId then evidence.tailProgress=true end
   end
   local module=clientModule();if module.tick then module.tick(state,evidence,q())end
   if delay then delay.poll()end
   if compostDelay then compostDelay.poll()end
   if not empty()then quiet=nil;return end
   quiet=quiet or getTimestampMs();if getTimestampMs()-quiet<1000 then return end
   if not animalCase() and not require('QueueFirearmRestoration').stopStage(ids.case)and not require('QueueWeaponUpgradeRestoration').stopStage(ids.case)then assert(evidence.bodyProgress,'native mod tool body did not progress')end
   if not animalCase() and string.sub(ids.case,1,6)~='towel-'and not Fishing.cancel(ids.case)and not Farming.cancel(ids.case)and not require('QueueFirearmRestoration').stopStage(ids.case)and not require('QueueWeaponUpgradeRestoration').stopStage(ids.case)then assert(evidence.tailProgress,'native independent tail did not progress')end
   if module.done and module.done(state,evidence,bodyAction,bodyReceipt)==false then return end;if delay then delay.complete()end;if compostDelay then compostDelay.complete()end
   evidence.diagnostics=diagnostics();raw('SETTLEMENT',{case=ids.case,diagnostics=evidence.diagnostics})
   assert(#T.ActionQueueSettlement.blockedReturns(player)==0,'mod tool return left blocked debt')
   phase='receipt';since=getTimestampMs();request('Verify')
  elseif phase=='receipt'and receipt then
   local final=F.verify(state);if not final then return end
   final.authority=nil;local copy={};for k,v in pairs(receipt)do if k~='authority'then copy[k]=v end end
   if isClient()and bodyAction and bodyAction.Type=='ISShearAnimal'and animalCase()then
    evidence.shearVisualWool={client=final.wool,authority=copy.wool}
   end
   -- Keep both independently observed animal rows. The verifier checks each
   -- case, so one behavioral failure does not hide the rest of the batch.
   if not animalCase()then assert(F.same(final,copy),'mod tool client/authority final receipts differ')end
   evidence.after=final;evidence.authority=receipt;raw('EVIDENCE',evidence)
   if not isClient()then previous=authority end
   index=index+1;if not config.cases[index]then raw('COMPLETE',{cases=config.cases});done=true;return end
   if isClient()then
    releasedGear=F.releaseGear(ids)
    if releasedGear then
     sendClientCommand(player,'ModToolRestorationTest','ReleaseGear',{case=config.cases[index],itemId=releasedGear[1]})
    end
   end
   ids,state,authority,receipt,placing,placement,proof,quiet,evidence,bodyAction,bodyReceipt=nil,nil,nil,nil,nil,nil,nil,nil,nil,nil,nil
   transfers,transferRows={},{};phase='prepare';since=getTimestampMs()
  end
 end)
 if not ok then done=true;print('[QUEUE_TEST] FAIL mod-tool-restoration client '..tostring(reason));local captured,detail=pcall(diagnostics);raw('FAILED',{phase=phase,error=tostring(reason),diagnostics=captured and detail or tostring(detail)})end
end)
