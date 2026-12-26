require 'Vehicles/ISUI/ISVehicleMechanics'
require 'Vehicles/ISUI/EER_ISVehicleMechanics_AddContextMenu'
require 'Vehicles/ISUI/ELR_ISVehicleMechanics_AddContextMenu'
require 'PZSurvivorToolkit/ActionQueuePanel'
local VRO=require 'VRO/Core'
local E=require 'QueueVROBorrowedEffects'
local Pending=require 'QueueVROPendingChoice'
local F=require 'QueueVROEngineRebuild';local P=require 'QueueEnergyPlacement';local J=require 'QueueHealthEvents';local config=require 'QueueTestSelection'
local index,phase,started,done,since=1,'layout',false,false,getTimestampMs()
local layout,ids,state,authority,previous,receipt,placing,proof,body,evidence,quiet,window,pending
local function emit(event,row)print('[VRO_ENGINE_REBUILD] '..event..' '..J.encode(row))end
local function queue()return ISTimedActionQueue.getTimedActionQueue(getPlayer())end
local function empty()return #queue().queue==0 and not getPlayer():hasTimedActions()end
local function request(command)
 local args={case=config.cases[index],layout=layout,proof=proof}
 if isClient()then sendClientCommand('VROEngineRebuildTest',command,args)
 elseif command=='Layout'then layout=F.layout(getPlayer(),args.case)
 elseif command=='Prepare'then authority=F.prepare(getPlayer(),args.case,layout,proof,previous);previous=nil;ids=authority.ids;emit('PREPARED',ids)
 else receipt=F.verify(authority);if receipt then emit('AUTHORITY',receipt)end end
end
Events.OnServerCommand.Add(function(module,command,args)
 if module~='VROEngineRebuildTest'or done then return end
 if command=='Failed'then done=true;emit('FAIL',args)
 elseif command=='Layout'then layout=args elseif command=='Prepared'then ids=args elseif command=='Verified'then receipt=args end
end)
local function find(menu,part,callback)
 local found
 for _,option in ipairs(menu.options or {})do
  if option.onSelect==callback and option.param1==part then assert(not found,'duplicate rebuild menu');found=option end
  if option.subOption then local sub=menu:getSubMenu(option.subOption);local row=sub and find(sub,part,callback);if row then assert(not found,'duplicate rebuild menu');found=row end end
 end
 return found
end
local function produce(p)
 if E.accepts(ids.case)then
  if ids.readerId and not F.find(p,ids.readerId)then return end
  body,evidence,pending=E.start(p,ids)
  if pending then Pending.submitted(pending,body);evidence.pendingChoice=pending.record end
  phase='running';since=getTimestampMs();return
 end
 local lightbar=F.lightbar(ids.case);local perk=lightbar and Perks.Electricity or Perks.Mechanics
 p:setPerkLevelDebug(perk,ids.level);p:getXp():setXPToLevel(perk,ids.level)
 local editor=not ids.case:find('editor%-off');PZAPI.ModOptions:getOptions('PZSurvivorToolkit'):getOption('ActionQueue'):setValue(editor)
 assert(PZSurvivorToolkit.Settings.actionQueue()==editor,'queue editor setting did not apply')
 assert(PZSurvivorToolkit.Settings.automaticRestoration(p),'automatic restoration must be enabled')
 local existing=getPlayerMechanicsUI(p:getPlayerNum());assert(not existing or not existing:getIsVisible(),'unowned mechanics window visible')
 local context=getPlayerContextMenu(p:getPlayerNum());assert(not context or not context:getIsVisible(),'unowned context menu visible')
 local v=assert(F.vehicle(ids));local part=assert(v:getPartById(ids.partId));local callback=lightbar and ISVehicleMechanics.ELR_onRepairLightbar or ISVehicleMechanics.EER_onRebuildEngine
 window=ISVehicleMechanics:new(30,30,p,v);window:initialise();window:addToUIManager();window:setVisible(true);window:doPartContextMenu(part,100,100)
 local option=assert(find(assert(window.context),part,callback),'native enabled rebuild menu leaf missing')
 assert(not option.notAvailable and option.target==p,'native rebuild unavailable')
 evidence={case=ids.case,editor=editor,noP4=true,menuCallback=true,bodyProgress=false,borrowedAtStart=false,bodyPerformed=false,nativeDuration=ids.duration}
 if lightbar then
  evidence.menu={partId=part:getId(),repairBlocks=option.param2,requiredParts=option.param3,targetCondition=option.param4,requiredSkillLevel=option.param5}
  assert(option.param2==1 and option.param4==100 and option.param5==ids.level
   and F.same(option.param3,{['Base.ElectronicsScrap']=5,['Base.ElectricWire']=1,['Base.LightBulb']=0,['Base.Amplifier']=0}),'native lightbar menu payment differs')
 end
 option.onSelect(option.target,option.param1,option.param2,option.param3,option.param4,option.param5)
 window.context:hideAndChildren();window:close();window=nil
 for _,action in ipairs(queue().queue)do if action.Type==(lightbar and'ELRRepairLightbar'or'ISRebuildEngine')then
  assert(not body and action.item:getID()==ids.toolId and action.part==part and action.character==p,'exact native rebuild body differs')
  assert(action.maxTime==ids.duration and action.maxTime>1,'native rebuild duration changed')
  if lightbar then assert(action.repairBlocks==evidence.menu.repairBlocks and action.targetCondition==evidence.menu.targetCondition
   and F.same(action.requiredParts,evidence.menu.requiredParts),'native lightbar body payment differs')end;body=action
 end end
 assert(body,'native rebuild body missing');phase='running';since=getTimestampMs()
end
assert(PZSurvivorToolkit.ActionQueueLifecycle.registerObserver('vro-engine-rebuild-test',{
 started=function(action)if pending then Pending.started(pending,action)end end,
 begin=function()return true end,
 finish=function(action,boundary,ok)
  if pending then Pending.finished(pending,action,boundary,ok)end
  if action==body and ok then
   if boundary=='perform'then evidence.bodyPerformed=true elseif boundary=='stop'then evidence.bodyStopped=true end
  end
 end,
}))
require('QueuePreflight').onGameStart(Events,function()started=true;since=getTimestampMs()end)
require('QueuePreflight').onTick(Events,function()
 if not started or done then return end
 local ok,err=pcall(function()
  local p=getPlayer();if not p then return end
  assert(getTimestampMs()-since<180000,'rebuild phase timeout '..phase)
  if phase=='layout'then
   if isClient()~=(config.kind=='mp')or isClient()and(p:getOnlineID()<0 or p:getUsername()~='client1')then return end
   assert(not P4TidyUpMeister and not getActivatedMods():contains('P4TidyUpMeister'),'P4 must be absent')
   -- SP bootstrap creates defaults; Host must use the sealed server sandbox.
   if config.kind=='sp'then SandboxVars.VRO_EnableEngineRebuild=true end
   assert(getActivatedMods():contains('VehicleRepairOverhaul')and VRO.IsEngineRebuildEnabled(),'VRO engine rebuild must be enabled')
   assert(not p:isTimedActionInstant()and empty(),'native idle queue required');p:setGodMod(true);p:setGhostMode(true)
   request('Layout');if isClient()then phase='layout-wait'elseif layout then phase='placement'end
  elseif phase=='layout-wait'and layout then phase='placement'
  elseif phase=='placement'then
   if isClient()and not getVehicleById(layout.vehicleId)then return end
   placing=placing or P.beginCentered(p,layout.placement);proof=P.poll(placing);if not proof then return end
   phase='prepared';since=getTimestampMs();request('Prepare')
  elseif phase=='prepared'and ids then
   -- Authority and client seed their fixture skills before comparing baseline XP.
   if E.accepts(ids.case)and not state then E.skills(p)end
   state=state or F.resolve(p,ids);if not state then return end;produce(p)
  elseif phase=='running'then
   if E.accepts(ids.case)and(not evidence.loggedAt or getTimestampMs()-evidence.loggedAt>=5000)then
    evidence.loggedAt=getTimestampMs();local current=queue().current;local types={}
    for _,row in ipairs(queue().queue)do types[#types+1]=row.Type end
    emit('ACTION_WAIT',{case=ids.case,current=current and current.Type or false,queue=types,
     snapshot=F.snapshot(state),bodyProgress=evidence.bodyProgress,bodyPerformed=evidence.bodyPerformed,
     bodyStopped=evidence.bodyStopped,cancelled=evidence.cancelled,nativeDuration=body.maxTime,
     delta=current and current.action and current:getJobDelta()or false})
   end
   local current=queue().current
   if current and current.Type then evidence.lastAction=current.Type end
   if E.accepts(ids.case)then E.observe(p,ids,body,evidence)
   elseif current==body and body.action and body:isStarted()and body:getJobDelta()>0 then
    local tool=assert(F.find(p,ids.toolId));assert(tool:getContainer()==p:getInventory(),'selected tool was not borrowed into root')
    assert(p:getPrimaryHandItem():getID()==(F.lightbar(ids.case)and ids.toolId or ids.primaryId)and p:getSecondaryHandItem():getID()==ids.secondaryId,'native repair grip differs')
    evidence.bodyProgress=true;evidence.borrowedAtStart=true
   end
   if pending then
    Pending.observe(pending)
    if evidence.bodyProgress then Pending.bodyStarted(pending)end
   end
   if not empty()then quiet=nil;return end;quiet=quiet or getTimestampMs();if getTimestampMs()-quiet<1200 then return end
   if not evidence.bodyProgress or not(evidence.bodyPerformed or evidence.cancelled and evidence.bodyStopped)then
    local observed=F.snapshot(state) or {}
    error('repair stopped before verification: '..J.encode({case=ids.case,progress=evidence.bodyProgress,
     performed=evidence.bodyPerformed,lastAction=evidence.lastAction,toolSource=observed.toolSource,condition=observed.condition,
     primary=observed.primary,hoodOpen=observed.hoodOpen,x=p:getX(),y=p:getY()}))
   end
   if not F.verify(state)then
    if E.accepts(ids.case)then assert(getTimestampMs()-quiet<20000,'native VRO post-queue result differs: '..J.encode(F.snapshot(state)))end
    return
   end
   phase='receipt';since=getTimestampMs();request('Verify')
  elseif phase=='receipt'then
   if not isClient()and not receipt then request('Verify')end;if not receipt then return end
   local result=F.verify(state);if not result then return end;assert(F.same(result,receipt),'client/authority result differs')
   evidence.after=result;evidence.authority=receipt;emit('EVIDENCE',evidence)
   if not isClient()then previous=authority end
   index=index+1;if not config.cases[index]then emit('COMPLETE',{cases=config.cases});done=true;return end
   layout,ids,state,authority,receipt,placing,proof,body,evidence,quiet,pending=nil,nil,nil,nil,nil,nil,nil,nil,nil,nil,nil;phase='layout';since=getTimestampMs()
  end
 end)
 if not ok then done=true;if window then window:close()end;emit('FAIL',{phase=phase,error=tostring(err)})end
end)
