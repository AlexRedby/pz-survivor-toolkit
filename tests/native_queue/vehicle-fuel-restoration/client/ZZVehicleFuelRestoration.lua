require 'Vehicles/ISUI/ISVehiclePartMenu'
require 'Vehicles/TimedActions/ISAddGasolineToVehicle'
require 'Vehicles/TimedActions/ISTakeGasolineFromVehicle'
require 'PZSurvivorToolkit/ActionQueuePanel'
local F=require 'QueueVehicleFuelRestoration';local P=require 'QueueEnergyPlacement';local J=require 'QueueHealthEvents';local config=require 'QueueTestSelection';local T=PZSurvivorToolkit
local phase,index,since,started,done='layout',1,getTimestampMs(),false,false
local layout,ids,state,authority,previous,receipt,placing,proof,evidence,body,tail,quiet,lastDiagnostic
local seen={}
local function raw(name,value)print('[VEHICLE_FUEL_RESTORATION] '..name..' '..J.encode(value))end
local function q()return ISTimedActionQueue.getTimedActionQueue(getPlayer())end
local function empty()return #q().queue==0 and not getPlayer():hasTimedActions()end
local function request(command)
 local args={case=config.cases[index],layout=layout,proof=proof}
 if isClient()then sendClientCommand('VehicleFuelRestorationTest',command,args)
 elseif command=='Layout'then layout=F.layout(getPlayer(),args.case);if layout then raw('LAYOUT',layout)end
 elseif command=='Prepare'then authority=F.prepare(getPlayer(),args.case,layout,proof,previous);previous=nil;ids=authority.ids;raw('PREPARED',ids)
 else receipt=F.verify(authority);if receipt then raw('AUTHORITY',receipt)end end
end
Events.OnServerCommand.Add(function(module,command,args)
 if module~='VehicleFuelRestorationTest'or done then return end
 if command=='Failed'then print('[QUEUE_TEST] FAIL vehicle-fuel-restoration '..tostring(args.error));done=true
 elseif command=='Layout'then layout=args elseif command=='Prepared'then ids=args elseif command=='Verified'then receipt=args end
end)
local function scan()
 local p=getPlayer();local root=p:getInventory();local bag=F.find(p,ids.bagId)
 for _,action in ipairs(q().queue)do
  if not seen[action]then
   seen[action]=true;evidence.actions[#evidence.actions+1]={type=action.Type,itemId=action.item and action.item:getID()or false,duration=action.maxTime,primary=action.primary==true,source=action.srcContainer==root and'root'or bag and action.srcContainer==bag:getItemContainer()and'bag'or false,destination=action.destContainer==root and'root'or bag and action.destContainer==bag:getItemContainer()and'bag'or false}
  end
  if action.Type==(ids.siphon and'ISTakeGasolineFromVehicle'or'ISAddGasolineToVehicle')then assert(not body or body==action,'single-can producer created multiple fuel bodies');body=action;assert(action.item:getID()==ids.canId and action.vehicle:getId()==ids.vehicleId and action.part:getId()==ids.part,'native fuel body selected another can/target')end
 end
end
local function produce()
 local p=getPlayer();PZAPI.ModOptions:getOptions('PZSurvivorToolkit'):getOption('ActionQueue'):setValue(ids.editor)
 local book=assert(F.find(p,ids.bookId));book:setAlreadyReadPages(book:getNumberOfPages()-1);p:setAlreadyReadPages(book:getFullType(),book:getNumberOfPages()-1)
 evidence={case=ids.case,editor=T.Settings.actionQueue()==true,noP4=true,menu=ids.menu,actions={},boundaries={},bodyProgress=false,tailProgress=false,independentTail=false}
 phase='running';since=getTimestampMs();local vehicle=assert(F.vehicleFor(ids));local part=assert(vehicle:getPartById(ids.part))
 if ids.siphon then
  if ids.menu=='radial'then ISVehiclePartMenu.onTakeGasoline(p,part)else ISVehiclePartMenu.onTakeFuelNew(nil,part,nil,assert(F.find(p,ids.canId)),p:getPlayerNum())end
 elseif ids.menu=='radial'then ISVehiclePartMenu.onAddGasoline(p,part)else ISVehiclePartMenu.onAddFuelNew(nil,part,nil,assert(F.find(p,ids.canId)),p:getPlayerNum())end
 scan();ISInventoryPaneContextMenu.readItem(book,p:getPlayerNum());for _,action in ipairs(q().queue)do if action.Type=='ISReadABook'and action.item:getID()==ids.bookId then tail=action end end
 assert(tail,'independent native reader absent');evidence.independentTail=true;raw('PRODUCER',{case=ids.case,menu=ids.menu,actions=evidence.actions})
end
assert(T.ActionQueueLifecycle.registerObserver('vehicle-fuel-restoration-test',{
 begin=function()return true end,
 finish=function(action,boundary,ok)
  if phase=='running'and action==body then evidence.boundaries[#evidence.boundaries+1]={phase=boundary,succeeded=ok==true};if boundary=='complete'and ok then evidence.complete=true end end
 end,
}))
require('QueuePreflight').onGameStart(Events,function()started=true;since=getTimestampMs()end)
Events.OnTick.Add(function()
 if not started or done then return end
 local ok,error=pcall(function()
  local p=getPlayer();if not p then return end;assert(getTimestampMs()-since<180000,'phase timeout '..phase)
  if phase=='layout'then
   if isClient()~=(config.kind=='mp')or isClient()and(p:getOnlineID()<0 or p:getUsername()~='client1')then return end
   assert(not P4TidyUpMeister and not getActivatedMods():contains('P4TidyUpMeister'),'P4 must be absent');assert(not p:isTimedActionInstant(),'native durations required')
   p:setGodMod(true);p:setGhostMode(true);p:setAutoDrink(false);getCore():setOptionAutoDrink(false);getCore():setOptionPauseOnFocusloss(false)
   if SurvivalGuide and SurvivalGuide.instance then SurvivalGuide.instance:setVisible(false)end;assert(empty())
   if isClient()then phase='layout-wait';request('Layout')else request('Layout');if layout then phase='placement'end end
  elseif phase=='layout-wait'and layout then phase='placement'
  elseif phase=='placement'then
   if isClient()and not getVehicleById(layout.vehicleId)then return end
   placing=placing or P.beginCentered(p,layout.placement);proof=P.poll(placing);if not proof then return end
   phase='prepared';since=getTimestampMs();request('Prepare')
  elseif phase=='prepared'and ids then
   state=state or F.resolve(p,ids);if not state then
    if not lastDiagnostic or getTimestampMs()-lastDiagnostic>5000 then raw('BASELINE_WAIT',{case=ids.case,snapshot=F.snapshot({player=p,ids=ids})or false,expected=ids.baseline});lastDiagnostic=getTimestampMs()end
    return
   end;produce()
  elseif phase=='running'then
   scan()
   if body and q().current==body and body.action and body:isStarted()and body:getJobDelta()>0 then
    local item=assert(F.find(p,ids.canId));local bag=assert(F.find(p,ids.bagId));local hose=ids.hoseId and F.find(p,ids.hoseId);evidence.bodyProgress=true;evidence.duration=body.maxTime
    evidence.body={type=body.Type,hoseId=hose and hose:getID()or false,hoseTagged=hose and hose:hasTag(ItemTag.SIPHON_GAS)or false,hoseSource=hose and(hose:getContainer()==p:getInventory()and'root'or hose:getContainer()==bag:getItemContainer()and'bag'or'other')or false,itemId=body.item:getID(),vehicleId=body.vehicle:getId(),part=body.part:getId(),tankStart=body.tankStart,tankTarget=body.tankTarget,itemStart=body.itemStart,itemTarget=body.itemTarget,source=item:getContainer()==p:getInventory()and'root'or item:getContainer()==bag:getItemContainer()and'bag'or'other',primary=p:getPrimaryHandItem()and p:getPrimaryHandItem():getID()or false,secondary=p:getSecondaryHandItem()and p:getSecondaryHandItem():getID()or false}
   end
   if tail and q().current==tail and tail.action and tail:isStarted()and tail:getJobDelta()>0 then evidence.tailProgress=true end
   if not empty()then quiet=nil;return end;quiet=quiet or getTimestampMs();if getTimestampMs()-quiet<1200 then return end
   assert(evidence.bodyProgress and evidence.tailProgress,'actual fuel body/reader progress missing');raw('IDLE',{case=ids.case,snapshot=F.snapshot(state),evidence=evidence});phase='receipt';since=getTimestampMs();request('Verify')
  elseif phase=='receipt'then
   if not isClient()and not receipt then request('Verify')end;if not receipt then return end;local final=F.verify(state);if not final then return end
   local copy={};for k,v in pairs(receipt)do if k~='authority'then copy[k]=v end end;final.authority=nil
   if not F.same(final,copy)then assert(getTimestampMs()-since<5000,'authority/client fuel snapshot differs');return end
   evidence.after=final;evidence.authority=receipt;raw('EVIDENCE',evidence);if not isClient()then previous=authority end
   index=index+1;if not config.cases[index]then raw('COMPLETE',{cases=config.cases});done=true;return end
   layout,ids,state,authority,receipt,placing,proof,evidence,body,tail,quiet,lastDiagnostic=nil,nil,nil,nil,nil,nil,nil,nil,nil,nil,nil,nil;seen={};phase='layout';since=getTimestampMs()
  end
 end)
 if not ok then done=true;print('[QUEUE_TEST] FAIL vehicle-fuel-restoration '..tostring(error));raw('FAILED',{phase=phase,error=tostring(error),evidence=evidence or false,snapshot=state and F.snapshot(state)or false})end
end)
