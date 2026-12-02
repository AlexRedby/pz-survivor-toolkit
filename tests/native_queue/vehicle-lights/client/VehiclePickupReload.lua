-- Disposable native SP fixture: engine, lights and asymmetric body panels must
-- survive a real chunk/vehicles.db unload and reload without reconstruction.
local config=require 'QueueTestSelection'
if not config.cases or config.cases[1]~='pickup-reload' then return end
if VehiclePickupReloadFixture then return VehiclePickupReloadFixture end
require 'Vehicles/TimedActions/ISOpenVehicleDoor'
require 'Vehicles/TimedActions/ISExitVehicle'
local F=require 'VehicleLightsFixture'
assert(config.kind=='sp' and not isClient() and not isServer(),'pickup-reload requires disposable native single player')
local state={stage='joining',since=getTimestampMs(),draws=0}
VehiclePickupReloadFixture=state
local car,sql,origin,baseline,view,initialPosition,beforeRestorePosition,restoredPosition
local inspectionLights=F.newInspectionLights({{4,1},{1,4},{-3,-1}})
local removed={'WindowFrontLeft','DoorFrontLeft'}
local retained={'WindowFrontRight','DoorFrontRight','EngineDoor'}
local opened={'DoorFrontRight','EngineDoor'}
local views={{name='removed-side',x=-2.2,z=.6,inspection=true},
 {name='retained-side',x=2.2,z=1.2,inspection=true},
 {name='beam',x=-2.2,z=.6,inspection=false}}
local function now() return getTimestampMs() end
local function log(text) print('[VEHICLE_LIGHTS] '..text) end
local function stage(name)
 state.stage=name;state.since=now();state.drawAfter=state.draws
 log('PICKUP_STAGE '..name)
end
local function idle(player)
 return #ISTimedActionQueue.getTimedActionQueue(player).queue==0 and not player:hasTimedActions()
end
local function empty(player)
 assert(not player:getVehicle() and idle(player),'pickup fixture actor must be unoccupied and idle')
end
local function actorText(player)
 local square=player:getSquare()
 local target=baseline and getCell():getGridSquare(math.floor(baseline.x),math.floor(baseline.y),baseline.z)
 return 'queueDrained='..tostring(idle(player))..' unoccupied='..tostring(not player:getVehicle())
  ..' god='..tostring(player:isGodMod())..' ghost='..tostring(player:isGhostMode())..' autoDrink='..tostring(player:getAutoDrink())
  ..' square='..(square and square:getX()..','..square:getY()..','..square:getZ() or 'nil')
  ..' targetLoaded='..tostring(target~=nil)..' targetFree='..tostring(target and target:isFree(false))
  ..' '..lightsFixtureMotionProbe()
end
local function settledPosition(sample,player,label)
 local motionIdle=lightsFixtureMotionIdle()
 local ready=F.observePositionSettlement(sample,player,now(),idle(player) and not player:getVehicle() and motionIdle)
 local interval=sample.logs<12 and 500 or 5000
 if not sample.loggedAt or now()-sample.loggedAt>=interval or ready then
  log('POSITION_'..(ready and 'SETTLED' or 'SETTLING')..' stage='..label..' '..F.settlementText(sample,now())
   ..' '..(baseline and F.positionText(player,baseline) or '')..' '..actorText(player))
  sample.logs=sample.logs+1;sample.loggedAt=now()
 end
 return ready
end
local function panelChecks(label)
 if car:getScript():getFullName()~='Base.PickUpTruck' then return false,'pickup script changed' end
 if not car:getSquare() or not car:getSquare():isOutside() then return false,'pickup must remain outdoors' end
 for seat=0,car:getMaxPassengers()-1 do if car:getCharacter(seat) then return false,'pickup must remain unoccupied' end end
 if not car:isEngineRunning() then return false,'pickup engine stopped '..label end
 if not car:getHeadlightsOn() then return false,'pickup headlights switched off '..label end
 if math.abs(car:getCurrentSpeedKmHour())>=.1 then return false,'pickup not parked '..label end
 if (car:getX()-origin.x)^2+(car:getY()-origin.y)^2>=.25 then return false,'pickup moved while parked '..label end
 for _,id in ipairs(removed) do
  if car:getPartById(id):getInventoryItem() then return false,'removed panel returned '..id..' '..label end
 end
 for _,id in ipairs(retained) do
  if not car:getPartById(id):getInventoryItem() then return false,'retained panel absent '..id..' '..label end
 end
 for _,id in ipairs(opened) do
  if not car:getPartById(id):getDoor():isOpen() then return false,'retained panel closed '..id..' '..label end
 end
 for _,id in ipairs({'HeadlightLeft','HeadlightRight'}) do
  local part=car:getPartById(id)
  if not part or not part:getInventoryItem() or not part:getLight() or not part:getLight():getActive() then
   return false,'headlight inactive '..id..' '..label
  end
 end
 return true
end
local function saveBaseline(player)
 local b={x=player:getX(),y=player:getY(),z=player:getZ(),dir=player:getDir(),
  forwardX=player:getForwardDirectionX(),forwardY=player:getForwardDirectionY(),god=player:isGodMod(),
  ghost=player:isGhostMode(),auto=player:getAutoDrink(),time=getGameTime():getTimeOfDay(),
  ui=ISUIHandler.allUIVisible,climate={},panes={},options={},
  guide=SurvivalGuide and SurvivalGuide.instance}
 if b.guide then b.guideVisible=b.guide:getIsVisible() end
 for _,index in ipairs({ClimateManager.FLOAT_AMBIENT,ClimateManager.FLOAT_DAYLIGHT_STRENGTH,
   ClimateManager.FLOAT_NIGHT_STRENGTH,ClimateManager.FLOAT_FOG_INTENSITY,
   ClimateManager.FLOAT_PRECIPITATION_INTENSITY,ClimateManager.FLOAT_CLOUD_INTENSITY}) do
  local value=getClimateManager():getClimateFloat(index)
  b.climate[index]={enabled=value:isEnableAdmin(),value=value:getAdminValue()}
 end
 for _,fn in ipairs({getPlayerInventory,getPlayerLoot,getPlayerInfoPanel}) do
  if fn and fn(0) then b.panes[#b.panes+1]={pane=fn(0),visible=fn(0):getIsVisible()} end
 end
 local options=PZAPI.ModOptions:getOptions('PZSurvivorToolkit')
 for _,key in ipairs({'VehicleBeamShape','VehicleLightSpill'}) do b.options[key]=options:getOption(key):getValue() end
 local mhp=PZAPI.ModOptions:getOptions('MiniHealthPlus')
 b.mhp=mhp and mhp:getOption('DisableMod');if b.mhp then b.mhpValue=b.mhp:getValue() end
 return b
end
local function inspection(enabled)
 inspectionLights:set(car,enabled)
end
local function night()
 -- Keep ambient climate fixed across inspection and beam views. Switching
 -- daylight here leaves interpolated illumination after a source is removed.
 getGameTime():setTimeOfDay(2)
 for index,value in pairs({[ClimateManager.FLOAT_AMBIENT]=0,
   [ClimateManager.FLOAT_DAYLIGHT_STRENGTH]=0,
   [ClimateManager.FLOAT_NIGHT_STRENGTH]=1,
   [ClimateManager.FLOAT_FOG_INTENSITY]=0,[ClimateManager.FLOAT_PRECIPITATION_INTENSITY]=0,
   [ClimateManager.FLOAT_CLOUD_INTENSITY]=1}) do
  local setting=getClimateManager():getClimateFloat(index);setting:setAdminValue(value);setting:setEnableAdmin(true)
 end
end
local function position(player,x,z)
 local pos=Vector3f.new();car:getWorldPos(x,0,z,pos)
 F.restorePosition(player,{x=pos:x(),y=pos:y(),z=0})
end
local function prepareView(player,label,index)
 view={label=label,index=index,since=now(),drawAfter=state.draws}
 local spec=views[index]
 inspection(spec.inspection);position(player,spec.x,spec.z);lightsFixtureCamera(spec.name=='beam' and 1.2 or .65)
 state.poseSince=nil
end
local function viewTick(player)
 local spec=views[view.index]
 if not pickupReloadRendered(car) then state.poseSince=nil;return false end
 state.poseSince=state.poseSince or now()
 if not inspectionLights:ready(spec.inspection) then view.lightSince=nil;return false end
 if not view.lightSince then view.lightSince=now();view.lightDraw=state.draws end
 -- Wall-clock waits alone can elapse while no new frame is drawn. Observe
 -- fresh frames after native lighting has acknowledged this view's rig.
 if now()-view.lightSince<750 or state.draws-view.lightDraw<2 then return false end
 if now()-view.since<1800 or now()-state.poseSince<750 or state.draws<=view.drawAfter then return false end
 local logical,reason=panelChecks(view.label)
 local ready=pickupReloadReady(car)
 if not logical or not ready then
  log('PICKUP_VIEW_DIAGNOSTIC state='..view.label..' view='..spec.name..' logical='..tostring(logical)..' ready='..tostring(ready)
   ..' reason='..(not logical and tostring(reason) or 'native-proof-incomplete;see-probe-status'))
 end
 local shot='vehicle-pickup-reload-'..view.label..'-'..spec.name..'.png'
 getCore():TakeFullScreenshot(shot)
 log('PICKUP_VIEW state='..view.label..' view='..spec.name..' sql='..sql..' inspectionLights='..tostring(spec.inspection)
  ..' engine='..tostring(car:isEngineRunning())..' headlights='..tostring(car:getHeadlightsOn())
  ..' unoccupied='..tostring(not car:getDriver())..' shot='..shot..' probe='..pickupReloadObserve(view.label..'-'..spec.name,car))
 if views[view.index+1] then prepareView(player,view.label,view.index+1);return false end
 inspection(false);view=nil;return true
end
local function waitDiagnostics()
 if not sql or now()-(state.lastDiagnostic or 0)<3000 then return end
 if state.stage~='prepared' and state.stage~='away' and state.stage~='return'
    and state.stage~='before' and state.stage~='after' then return end
 state.lastDiagnostic=now()
 local observed,proof=pcall(function()
  return car and pickupReloadObserve('waiting',car) or pickupReloadUnloaded()
 end)
 log('PICKUP_WAIT stage='..state.stage..' observation='..tostring(observed)..' probe='..tostring(proof))
end
local function stripPanels()
 for _,id in ipairs(removed) do
  local part=assert(car:getPartById(id));local item=assert(part:getInventoryItem(),'fixture panel missing '..id)
  part:setInventoryItem(nil)
  local uninstall=part:getTable('uninstall')
  if uninstall and uninstall.complete then VehicleUtils.callLua(uninstall.complete,car,part,item) end
 end
 car:updatePartStats();car:doDamageOverlay()
 log('PICKUP_PARTS removed='..table.concat(removed,',')..' retained='..table.concat(retained,',')
  ..' open='..table.concat(opened,',')..' nativeUninstallCallback=true')
end
local function restoreSettings(player)
 inspection(false)
 for index,prior in pairs(baseline.climate) do
  local setting=getClimateManager():getClimateFloat(index);setting:setAdminValue(prior.value);setting:setEnableAdmin(prior.enabled)
 end
 getGameTime():setTimeOfDay(baseline.time)
 local options=PZAPI.ModOptions:getOptions('PZSurvivorToolkit')
 for key,value in pairs(baseline.options) do options:getOption(key):setValue(value) end
 PZSurvivorToolkit.VehicleLighting.refreshBeams()
 player:setGodMod(baseline.god);player:setGhostMode(baseline.ghost);player:setAutoDrink(baseline.auto)
 player:setDir(baseline.dir);player:setForwardDirection(baseline.forwardX,baseline.forwardY)
 if ISUIHandler.allUIVisible~=baseline.ui then ISUIHandler.toggleUI() end
 for _,entry in ipairs(baseline.panes) do entry.pane:setVisible(entry.visible) end
 if baseline.guide then baseline.guide:setVisible(baseline.guideVisible) end
 if baseline.mhp then
  baseline.mhp:setValue(baseline.mhpValue)
  if TwisTonFire_MHP_RefreshModOptions then TwisTonFire_MHP_RefreshModOptions() end
 end
 lightsFixtureRestore()
end
local function tick()
 local player=getPlayer()
 if not player then return end
 if state.stage=='joining' then
  if not player:getSquare() then return end
  initialPosition=initialPosition or F.newPositionSettlement(nil)
  if not F.observePositionSettlement(initialPosition,player,now(),idle(player) and not player:getVehicle() and lightsFixtureMotionIdle()) then return end
  baseline=saveBaseline(player);empty(player);night()
  log('PICKUP_ACTOR_BASELINE '..F.positionText(player,baseline)..' '..actorText(player))
  player:setGodMod(true);player:setGhostMode(true);player:setAutoDrink(false);lightsFixtureInput(0)
  assert(not player:hasTrait(CharacterTrait.NIGHT_VISION),'pickup beam fixture must not have night vision')
  if ISUIHandler.allUIVisible then ISUIHandler.toggleUI() end
  for _,entry in ipairs(baseline.panes) do entry.pane:setVisible(false) end
  if baseline.guide then baseline.guide:setVisible(false) end
  if baseline.mhp then baseline.mhp:setValue(true);if TwisTonFire_MHP_RefreshModOptions then TwisTonFire_MHP_RefreshModOptions() end end
  local options=PZAPI.ModOptions:getOptions('PZSurvivorToolkit')
  options:getOption('VehicleBeamShape'):setValue(true);options:getOption('VehicleLightSpill'):setValue(3)
  PZSurvivorToolkit.VehicleLighting.refreshBeams()
  local x,y,dir=F.position(player)
  car=F.prepare(player,x,y,F.lampDirection(dir,'front'),'Base.PickUpTruck')
  origin={x=car:getX(),y=car:getY(),z=car:getZ()}
  player:teleportTo(x+2,y+2,0)
  car:enter(0,player);car:setCharacterPosition(player,0,'inside');car:transmitCharacterPosition(0,'inside')
  triggerEvent('OnEnterVehicle',player);assert(car:isDriver(player),'pickup native driver entry failed')
  car:tryStartEngine(true);stage('engine')
 elseif state.stage=='engine' then
  if not car:isEngineRunning() then return end
  car:setHeadlightsOn(true)
  ISTimedActionQueue.add(ISExitVehicle:new(player));stage('exit')
 elseif state.stage=='exit' then
  if player:getVehicle() or not idle(player) then return end
  empty(player)
  stripPanels();state.partIndex=1;stage('opening')
 elseif state.stage=='opening' then
  if not idle(player) then return end
  local id=opened[state.partIndex]
  if id then
   local part=assert(car:getPartById(id));local door=assert(part:getDoor())
   door:setLocked(false)
   if not door:isOpen() then
    position(player,id=='EngineDoor' and 0 or 2.2,id=='EngineDoor' and 3 or 0)
    ISTimedActionQueue.add(ISOpenVehicleDoor:new(player,car,part));return
   end
   state.partIndex=state.partIndex+1;return
  end
  local logical,reason=panelChecks('before');assert(logical,reason)
  sql=pickupReloadBegin(car)
  assert(sql>=0,'pickup did not receive persistent SQL identity')
  log('PICKUP_IDENTITY sql='..sql..' id='..car:getId()..' engine=true headlights=true')
  stage('prepared')
 elseif state.stage=='prepared' then
  if now()-state.since<1800 or not pickupReloadRendered(car) then return end
  local observation=pickupReloadObserve('before',car)
  if not observation then return end
  log('PICKUP_BASELINE sql='..sql..' probe='..observation)
  prepareView(player,'before',1);stage('before')
 elseif state.stage=='before' then
  if not viewTick(player) then return end
  empty(player)
  log('PICKUP_STREAM depart sql='..sql..' probe='..pickupReloadObserve('depart',car))
  -- The helper uses the native SP debug teleport path, which notifies the
  -- chunk map/world simulation. Retaining a Lua vehicle ref would pin it.
  car=nil;F.vehicle=nil
  pickupReloadTeleport(origin.x+800,origin.y+800,0);stage('away')
 elseif state.stage=='away' then
  if not player:getSquare() or math.abs(player:getX()-(origin.x+800))>8 or math.abs(player:getY()-(origin.y+800))>8 then return end
  if not pickupReloadIsUnloaded() then return end
  log('PICKUP_STREAM away sql='..sql..' probe='..pickupReloadUnloaded())
  pickupReloadTeleport(origin.x+3,origin.y+3,0);stage('return')
 elseif state.stage=='return' then
  if not player:getSquare() or math.abs(player:getX()-origin.x)>8 or math.abs(player:getY()-origin.y)>8 then return end
  car=pickupReloadFind()
  if not car or not car:getSquare() or not pickupReloadRendered(car) then return end
  F.vehicle=car
  log('PICKUP_STREAM return sql='..sql..' probe='..pickupReloadObserve('return',car))
  prepareView(player,'after',1);stage('after')
 elseif state.stage=='after' then
  if not viewTick(player) then return end
  empty(player)
  -- The verifier owns the functional verdict. A model/part/light regression is
  -- evidence to keep, and must not prevent removal of this exact owned fixture
  -- or restoration of the actor and local settings.
  local logical,reason=panelChecks('cleanup')
  log('PICKUP_RELOADED sql='..sql..' engine='..tostring(car:isEngineRunning())
   ..' headlights='..tostring(car:getHeadlightsOn())..' unoccupied=true logical='..tostring(logical))
  if not logical then log('PICKUP_LOGICAL_DIAGNOSTIC state=cleanup reason='..tostring(reason)) end
  log('PICKUP_SCENARIO_RECORDED sql='..sql..' verdict=external-verifier before=true after=true')
  F.remove(car);car=nil;pickupReloadFinish()
  restoreSettings(player)
  log('BASELINE_STATE_RESTORED '..F.positionText(player,baseline)..' '..actorText(player))
  -- Restore flags/input first and let native character integration drain at
  -- the current position. Only then perform the single exact-position restore;
  -- otherwise an old action/teleport integration step can overwrite it.
  beforeRestorePosition=F.newPositionSettlement(nil);stage('beforeRestore')
 elseif state.stage=='beforeRestore' then
  if not settledPosition(beforeRestorePosition,player,'before') then return end
  assert(getCell():getGridSquare(math.floor(baseline.x),math.floor(baseline.y),baseline.z),'baseline actor square not loaded')
  local before,after=F.restorePosition(player,baseline)
  log('POSITION_RESTORE before='..before..' after='..after..' '..actorText(player))
  restoredPosition=F.newPositionSettlement(baseline);stage('restoring')
 elseif state.stage=='restoring' then
  if not settledPosition(restoredPosition,player,'after') then return end
  empty(player)
  assert(player:isGodMod()==baseline.god and player:isGhostMode()==baseline.ghost and player:getAutoDrink()==baseline.auto,'pickup actor flags not restored')
  log('RESTORED queueDrained=true settings=true ownedVehicleRemoved=true position=true')
  stage('complete');log('COMPLETE pickup-reload')
 end
end
Events.OnPostUIDraw.Add(function()
 state.draws=state.draws+1
 if view then
  getTextManager():DrawString(UIFont.Medium,25,30,'Pickup reload | '..view.label..' | '..views[view.index].name
   ..' | engine and headlights on | '..(views[view.index].inspection and 'inspection lights' or '02:00 controlled night'),1,1,1,1)
 end
end)
require('QueuePreflight').onGameStart(Events,function() state.started=true;state.since=now() end)
require('QueuePreflight').onTick(Events,function()
 if not state.started or state.stage=='complete' or state.stage=='failed' or not isIngameState() then return end
 local ok,err=pcall(function()
  local limit=(state.stage=='away' or state.stage=='return') and 180000 or 60000
  assert(now()-state.since<limit,'pickup stage timeout '..state.stage)
  tick()
  waitDiagnostics()
 end)
 if not ok then
  local failed=state.stage;state.stage='failed'
  if sql then
   local observed,proof=pcall(function()
    return car and pickupReloadObserve('failure',car) or pickupReloadUnloaded()
   end)
   if observed then log('PICKUP_FAILURE_PROBE '..proof) end
  end
  pcall(inspection,false);pcall(lightsFixtureRestore)
  log('FAIL pickup-reload stage='..failed..' '..tostring(err))
 end
end)
return state
