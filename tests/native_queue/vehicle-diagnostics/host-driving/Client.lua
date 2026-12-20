if require('QueueTestSelection').cases[1]~='driving-muldraugh' then return end
local Lane=require 'DrivingApproachLane'
local Config=require 'HostDrivingConfig'
local World=require 'HostDrivingWorld'
local samples={}
local sceneAt,readySince,parked
local D=require 'PZSurvivorToolkit/VehicleDiagnosticsClient'
local Window=require 'PZSurvivorToolkit/VehicleDiagnostics'
local M='HostDrivingPilot'
-- The controlled cohort ends at 383 tiles. Leave space to brake before the next intersection.
local distance=Config.encounters and 465 or 500
local phase,since='joining',getTimestampMs()
local car,id,window,origin,started,stepAt,slowAt,completeRoute
local function log(s) print('[HOST_DRIVE] '..s) end
local function set(nextPhase) phase=nextPhase;since=getTimestampMs();log('STAGE '..phase) end
local function send(cmd,args) sendClientCommand(M,cmd,args or {}) end
local function click(control)
 assert(control and control.enable and not control.disabledOptions[control.optionsIndex[1]],'Diagnostics checkbox unavailable')
 control.mouseOverOption=1;control:onMouseDown(4,4);control:onMouseUp(4,4)
end
local function states(state)
 window:refresh()
 return D.localStatus()==state and D.server.status==state and not D.server.pending
end
local function choose(p)
 local px,py=math.floor(p:getX()),math.floor(p:getY())
 local function street(x,y)
  local sq=getCell():getGridSquare(x,y,0)
  if not sq or not sq:isOutside() or not sq:isFree(false) or sq:getVehicleContainer() then return end
  local f=sq:getFloor();local s=f and f:getSprite();local n=s and s:getName()
  return n and n:find('street',1,true) and sq
 end
 local function footprint(x,y)
  for ahead=-4,4 do for side=-2,2 do
   if not street(x+side,y+ahead) then return false end
  end end
  return true
 end
 local function original()
 -- The road centre frequently contains crash scenes beyond the loaded prefix.
 -- Prefer a through lane, with the original footprint and approach checks.
 for _,x in ipairs({10589,10590}) do
  for y=10648,10644,-2 do
   if footprint(x,y) then return street(x,y),'N',180 end
  end
 end
 for radius=2,32,2 do for dx=-radius,radius,2 do for dy=-radius,radius,2 do
  if math.abs(dx)==radius or math.abs(dy)==radius then
   local x,y=px+dx,py+dy
   if footprint(x,y) then return street(x,y),'N',180 end
  end
 end end end
 error('No loaded Muldraugh street footprint')
 end
 local square=assert(Lane.choose(p,original,street,500),'No clear northbound approach')
 return square:getX(),square:getY()
end
-- A ready file marks downloaded data. Only the public in-memory flag
-- also covers decoding. Never load the mod or read server identity.
local function navigatorReady()
    local sync = rawget(_G, "NavigatorRouteDataClientSync")
    if type(sync) ~= "table" or type(sync.IsReady) ~= "function" then return nil end
    local ok, ready = pcall(sync.IsReady)
    if ok and type(ready) == "boolean" then return ready end
end

local function receive(cmd,args)
 if cmd=='spawned' then
  assert(phase=='spawn');id=args.id;
  if Config.mode=='seed' then getPlayer():getModData()[World.store]=Config.token end
  getPlayer():teleportTo(args.x+3,args.y+3,0);set('locating')
 elseif cmd=='seed-ready' then
  assert(Config.mode=='seed' and (phase=='seed-wait' or phase=='locating'));id=args.id;set('seed-parked')
 elseif cmd=='seeded' then
  assert(Config.mode=='seed' and phase=='sealing' and args.token==Config.token)
  getPlayer():getModData()[World.store]=Config.token
  log('SEED_READY token='..Config.token);set('done');log('COMPLETE driving-muldraugh client1 seed')
 elseif cmd=='restored' then
  assert(Config.mode=='restore' and phase=='restore' and args.token==Config.token)
  id=args.id;log('RESTORE_READY token='..args.token);set('locating')
 elseif cmd=='drive' then assert(phase=='boarded');set('recording')
 elseif cmd=='capturing' then assert(phase=='capture');set('stationary')
 elseif cmd=='go' then
  assert(phase=='arm' and navigatorReady()==true,'Navigator unavailable at start')
  World.release(getPlayer())
  hostDrivePhase(2);set('driving')
 elseif cmd=='finished' then
  assert(phase=='finishing')
  set('done')
  log((completeRoute and 'COMPLETE' or 'PARTIAL')..' driving-muldraugh client1')
 else error('Unexpected server message '..tostring(cmd)) end
end
local function tick()
 local p=getPlayer();local now=getTimestampMs()
 assert(now-since<(phase=='navigator' and 300000 or 150000),'Client stage timed out '..phase)
 if phase=='driving' then assert(navigatorReady()==true,'Navigator readiness lost during drive') end
 World.whileParked(p)
 if phase=='joining' then
  assert(isClient() and isCoopHost() and p:getUsername()=='client1','One menu Host owner required')
  if SurvivalGuide and SurvivalGuide.instance then SurvivalGuide.instance:onClose() end
  local ui=getPlayerData(p:getPlayerNum())
  if ui and ui.characterInfo then ui.characterInfo:setVisible(false) end
  World.checkTraffic()
  local z=SandboxVars.ZombieConfig
  assert(z and z.PopulationMultiplier==1.2 and z.PopulationStartMultiplier==1.5 and z.PopulationPeakMultiplier==2
   and z.PopulationPeakDay==28 and z.RespawnHours==0 and z.RespawnUnseenHours==0 and z.RespawnMultiplier==0
   and z.RedistributeHours==12 and SandboxVars.ZombieRespawn==4 and SandboxVars.ZombieMigrate==true,'Wrong native population')
  log('POPULATION native extinction=1.2 start=1.5 peak=2 peak_day=28 respawn=off migration=true redistribute_hours=12')
  if Config.mode=='restore' then
   assert(p:getModData()[World.store]==Config.token,'Saved character ownership missing; creation fallback refused')
   assert(not p:getVehicle() and math.abs(p:getX()-Config.expected.x)<10 and math.abs(p:getY()-Config.expected.y)<10,'Saved actor left start')
   set('restore');send('restore');return
  end
  assert(math.abs(p:getX()-10594)<3 and math.abs(p:getY()-10650)<3,'Wrong Muldraugh spawn')
  local x,y=choose(p);set('spawn');send('spawn',{x=x,y=y})
 elseif phase=='locating' then
  car=getVehicleById(id);if not car or not car:getSquare() then return end
  assert(car:getScript():getFullName()=='Base.SportsCar')
  if Config.mode=='seed' then set('seed-wait');return end
  car:enter(0,p);car:setCharacterPosition(p,0,'inside');car:transmitCharacterPosition(0,'inside')
  triggerEvent('OnEnterVehicle',p);assert(car:isDriver(p),'Native seat entry failed')
  -- Let the real client finish sync while parked, before ignition, trace
  -- activation and the stationary baseline. Never trigger a preload here.
  parked={x=car:getX(),y=car:getY(),peak=0}
  set('navigator')
 elseif phase=='seed-parked' then
  car=getVehicleById(id);if not car or not car:getSquare() then return end
  assert(not p:getVehicle() and not car:isEngineRunning() and math.abs(car:getCurrentSpeedKmHour())<.2,'Seed not parked')
  -- Only create the saved start here. Both actual drives wait for
  -- Navigator after seating, with the engine off and before capture.
  if now-since>=2000 then set('sealing');send('seal',{id=id}) end
 elseif phase=='navigator' then
  -- A newly spawned vehicle can settle during the first physics updates.
  -- Bound the actual position for the whole wait and require a stopped driver
  -- continuously for the final readiness interval, before sending 'seated'.
  local dx,dy=car:getX()-parked.x,car:getY()-parked.y
  local speed=math.abs(car:getCurrentSpeedKmHour())
  parked.peak=math.max(parked.peak,speed)
  assert(dx*dx+dy*dy<=.25,'Vehicle left the start while waiting for Navigator')
  if not car:isDriver(p) or speed>=.5 or navigatorReady()~=true then readySince=nil;return end
  readySince=readySince or now
  if now-readySince<2000 then return end
  log('NAVIGATOR ready=true t='..now..' wait_ms='..(now-since)..' settled_ms='..(now-readySince)
   ..' peak_kmh='..parked.peak..' speed='..speed..' dx='..dx..' dy='..dy)
  set('boarded');send('seated',{id=id})
 elseif phase=='recording' and car:isEngineRunning() then
  window=window or Window.show();if not states('off') then return end
  click(window.record);click(window.serverRecord);set('activating')
 elseif phase=='activating' then
  if not states('active') then return end
  log('TRACE client='..D.localPath()..' server='..D.server.path)
  window:close();window=nil
  hostDriveBegin(car,p);started=true;origin={x=car:getX(),y=car:getY()}
  set('capture');send('capture',{id=id})
 elseif phase=='stationary' and now-since>=8000 then
  getCore():TakeFullScreenshot('host-drive-max-zoom.png')
  set('arm');send('go',{id=id})
 elseif phase=='driving' then
  assert(car:isDriver(p) and car:isEngineRunning(),'Driver or engine lost on route')
  if Config.mode=='restore' then
   assert(not p:isDead() and not p:isGhostMode() and not p:isGodMod(),'Driver state changed on route')
  end
  local progress=origin.y-car:getY();local lateral=car:getX()-origin.x;local speed=math.abs(car:getCurrentSpeedKmHour())
  assert(math.abs(lateral)<3 and progress>=-1,'Left Muldraugh route')
  local square=car:getSquare();local floor=square and square:getFloor();local sprite=floor and floor:getSprite()
  assert(sprite and sprite:getName():find('street',1,true),'Left native loaded street')
  -- A blocked road ends the workload, not the capture. Finish both traces outside the driving tick.
  local elapsed=now-since
  local routeEnd
  routeEnd,slowAt=World.stopReason(progress,distance,speed,elapsed,slowAt)
  if routeEnd then
   -- Keep COMPLETE reserved for existing full-route tools. Classify at the crossing,
   -- before braking can move the car back across the line.
   completeRoute=routeEnd=='distance' and speed>=30 and elapsed<90000
   hostDrivePhase(3);send('brake',{id=id});set('braking')
   log('ROUTE reason='..routeEnd..' target='..distance..' progress='..progress..' speed='..speed
    ..' elapsed_ms='..elapsed..' slow_ms='..(slowAt and elapsed-slowAt or 0))
  end
 elseif phase=='braking' and math.abs(car:getCurrentSpeedKmHour())<=.2 then
  window=Window.show();set('check-traces')
 elseif phase=='check-traces' then
  -- Refresh requests a new asynchronous status when the window was closed for >2s.
  local active=states('active')
  if D.server.pending then
   assert(now-since<6000,'Host did not acknowledge the reopened trace window')
   return
  end
  assert(active,'Vehicle recording stopped while closed')
  click(window.record);click(window.serverRecord);set('stopping')
 elseif phase=='stopping' then
  if not states('off') then return end
  window:close();window=nil
  assert(car:isDriver(p) and math.abs(car:getCurrentSpeedKmHour())<=.2,'Driver moved while stopping')
  hostDrivePhase(4);hostDriveFinish();started=false
  for _,sample in ipairs(samples) do log(sample) end
  samples={}
  set('finishing');send('finish',{id=id,x=car:getX(),y=car:getY()})
 end
 if started then
  hostDriveTick()
  if not stepAt or now-stepAt>=250 then
   stepAt=now
   if not sceneAt or now-sceneAt>=1000 then
    sceneAt=now
    local climate=getClimateManager()
    local navigator=navigatorReady()
    samples[#samples+1]='SCENE t='..now..' phase='..phase..' visible='..hostDriveVisible()
     ..' fog='..climate:getFogIntensity()..' precipitation='..climate:getPrecipitationIntensity()
     ..' navigatorReady='..tostring(navigator)
   end
   samples[#samples+1]='SAMPLE t='..now..' phase='..phase..' vehicle='..id..' driver='..p:getOnlineID()
    ..' pos='..car:getX()..','..car:getY()..' speed='..car:getCurrentSpeedKmHour()
    ..' zoom='..getCore():getZoom(0)..' zombies='..getCell():getZombieList():size()
  end
 end
end
local function guard(fn,...)
 if phase=='done' or phase=='failed' then return end
 local ok,err=pcall(fn,...)
 if not ok then
  if started then pcall(hostDrivePhase,3);pcall(hostDriveFinish) end
  pcall(send,'failed',{reason=tostring(err)})
  if D.localStatus()=='active' then pcall(D.setLocal,false) end
  if not D.server.pending then pcall(D.setServer,false) end
  for _,sample in ipairs(samples) do log(sample) end
  phase='failed';log('FAIL client '..tostring(err))
 end
end
Events.OnServerCommand.Add(function(module,cmd,args) if module==M then guard(receive,cmd,args) end end)
require('QueuePreflight').onTick(Events,function()
 if isIngameState() and getPlayer() and getPlayer():getSquare() then guard(tick) end
end)

if Config.animalTrial then
 Events.OnGameStart.Add(function()
  if isClient() and not isServer() then hostDriveAnimalEntry() end
 end)
end
