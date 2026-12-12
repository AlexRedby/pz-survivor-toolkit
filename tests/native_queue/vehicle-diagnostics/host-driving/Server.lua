if require('QueueTestSelection').cases[1]~='driving-muldraugh' then return end
local Road=require 'VehicleLightsFixture'
local M='HostDrivingPilot'
local player,car,started,parking
local phase,since='joining',getTimestampMs()
local function log(s) print('[HOST_DRIVE] '..s) end
local function set(p) phase=p;since=getTimestampMs();log('SERVER_STAGE '..phase) end
local function send(cmd,args) sendServerCommand(player,M,cmd,args or {}) end
local function receive(cmd,p,args)
 assert(p:getUsername()=='client1' and (not player or player==p),'Foreign Host pilot actor')
 if cmd=='spawn' then
  assert(phase=='joining' and not car and not p:getVehicle(),'Duplicate spawn')
  assert(math.abs(args.x-10594)<40 and math.abs(args.y-10650)<40,'Wrong route origin')
  player=p;car=Road.prepare(p,args.x,args.y,'N','Base.SportsCar')
  set('boarding');send('spawned',{id=car:getId(),x=car:getX(),y=car:getY()})
 elseif cmd=='failed' then
  if started then hostDriveFinish();started=false end
  set('failed');log('FAIL remote '..tostring(args.reason))
 else
  assert(car and args.id==car:getId() and player==p,'Vehicle ownership differs')
  if cmd=='seated' then assert(phase=='boarding');set('starting')
  elseif cmd=='capture' then
   assert(phase=='ready' and car:isDriver(player) and toolkitVehicleTraceStatus()=='active','Host trace/authority unavailable')
   hostDriveBegin(car,player);started=true;set('stationary');send('capturing')
  elseif cmd=='go' then assert(phase=='stationary');hostDrivePhase(2);set('driving');send('go')
  elseif cmd=='brake' then assert(phase=='driving');hostDrivePhase(3);set('braking')
  elseif cmd=='finish' then
   assert(phase=='braking' and car:isDriver(player) and toolkitVehicleTraceStatus()=='off','Host ownership/trace mismatch')
   parking={x=args.x,y=args.y}
   set('settling')
  else error('Unknown Host pilot command '..tostring(cmd)) end
 end
end
local function tick()
 if phase=='joining' or phase=='done' or phase=='failed' then return end
 assert(getTimestampMs()-since<(phase=='boarding' and 320000 or 150000),'Host stage timeout '..phase)
 if phase=='starting' and car:isDriver(player) then
  car:tryStartEngine(true);set('engine')
 elseif phase=='engine' and car:isEngineRunning() then set('ready');send('drive') end
 if started then hostDriveTick() end
 if phase=='settling' then
  -- The replica can keep its last nonzero speed after the owner has braked.
  -- Require the actual server position to agree and settle across updates.
  local now,x,y=getTimestampMs(),car:getX(),car:getY()
  assert(now-since<12000,'Server did not settle near the parked driver')
  if (x-parking.x)^2+(y-parking.y)^2>.25 then parking.at=nil;return end
  if not parking.at or (x-parking.px)^2+(y-parking.py)^2>.01 then
   parking.at,parking.px,parking.py=now,x,y
  elseif now-parking.at>=1250 then
   assert(car:isDriver(player) and toolkitVehicleTraceStatus()=='off','Server lost owner or recording restarted')
   log('PARKED x='..x..' y='..y..' owner_x='..parking.x..' owner_y='..parking.y)
   hostDrivePhase(4);hostDriveFinish();started=false;set('done');send('finished')
  end
 end
end
local function guard(fn,...)
 if phase=='failed' or phase=='done' then return end
 local ok,err=pcall(fn,...)
 if not ok then
  if started then pcall(hostDriveFinish);started=false end
  phase='failed';log('FAIL server '..tostring(err))
 end
end
Events.OnClientCommand.Add(function(module,cmd,p,args) if module==M then guard(receive,cmd,p,args) end end)
Events.OnTick.Add(function() guard(tick) end)
