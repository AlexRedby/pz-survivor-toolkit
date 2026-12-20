if require('QueueTestSelection').cases[1]~='driving-muldraugh' then return end
local Road=require 'VehicleLightsFixture'
local Config=require 'HostDrivingConfig'
local World=require 'HostDrivingWorld'
local M='HostDrivingPilot'
local player,car,started,parking
local phase,since='joining',getTimestampMs()
local function log(s) print('[HOST_DRIVE] '..s) end
local function set(p) phase=p;since=getTimestampMs();log('SERVER_STAGE '..phase) end
local function send(cmd,args) sendServerCommand(player,M,cmd,args or {}) end
local function receive(cmd,p,args)
 assert(p:getUsername()=='client1' and (not player or player==p),'Foreign Host pilot actor')
 if cmd=='spawn' or cmd=='restore' then World.checkTraffic() end
 if cmd=='restore' then
  assert(Config.mode=='restore' and phase=='joining' and not car and not p:getVehicle(),'Invalid restore request')
  World.whileParked(p)
  player=p;set('restoring')
 elseif cmd=='spawn' then
  assert(Config.mode~='restore','Restore cannot spawn a new car')
  assert(phase=='joining' and not car and not p:getVehicle(),'Duplicate spawn')
  assert(math.abs(args.x-10594)<40 and math.abs(args.y-10650)<40,'Wrong route origin')
  if Config.mode=='seed' then
   World.whileParked(p)
   -- Host saves its authoritative network player on a clean exit.
   p:getModData()[World.store]=Config.token
  end
  player=p;car=Road.prepare(p,args.x,args.y,'N','Base.SportsCar')
  set(Config.mode=='seed' and 'seed-settling' or 'boarding');send('spawned',{id=car:getId(),x=car:getX(),y=car:getY()})
 elseif cmd=='failed' then
  if started then hostDriveFinish();started=false end
  set('failed');log('FAIL remote '..tostring(args.reason))
 else
  assert(car and args.id==car:getId() and player==p,'Vehicle ownership differs')
  if cmd=='seal' then
   assert(Config.mode=='seed' and phase=='seed-ready' and not p:getVehicle(),'Invalid seed seal')
   assert(not p:isDead(),'Seed character died before seal')
   p:getModData()[World.store]=Config.token
   local r=World.seal(car);World.log('SEED',r);set('done');send('seeded',{token=r.token})
  elseif cmd=='seated' then
   assert(phase=='boarding');set('starting')
  elseif cmd=='capture' then
   assert(phase=='ready' and car:isDriver(player) and toolkitVehicleTraceStatus()=='active','Host trace/authority unavailable')
   hostDriveBegin(car,player);started=true;set('stationary');send('capturing')
  elseif cmd=='go' then
   assert(phase=='stationary');World.release(player)
   hostDrivePhase(2);set('driving');send('go')
  elseif cmd=='brake' then assert(phase=='driving');hostDrivePhase(3);set('braking')
  elseif cmd=='finish' then
   assert(phase=='braking' and car:isDriver(player) and toolkitVehicleTraceStatus()=='off','Host ownership/trace mismatch')
   parking={x=args.x,y=args.y}
   set('settling')
  else error('Unknown Host pilot command '..tostring(cmd)) end
 end
end
-- Fixed exposure in a disposable, paired drive only. No animals on the road itself.
local cohort={{10540,'hen','rhodeisland'},{10405,'ewe','suffolk'},{10265,'cow','holstein'}}
local encounter=1
local function expose()
 local spec=cohort[encounter]
 if not spec or car:getY()>spec[1] then return end
 local floor
 for _,dx in ipairs({7,-7,8,-8,9,-9,10,-10}) do
  local sq=getSquare(math.floor(car:getX())+dx,spec[1]-6,0)
  if sq and sq:getFloor() and sq:isFree(false) then floor=sq;break end
 end
 assert(floor,'Missing off-road animal square')
 local breed=assert(AnimalDefinitions.getDef(spec[2]):getBreedByName(spec[3]))
 local a=assert(addAnimal(getCell(),floor:getX()+.5,floor:getY()+.5,0,spec[2],breed))
 a:setWild(false);a:addToWorld();a:stopAllMovementNow()
 a:getBehavior():setBlockMovement(true)
 log('COHORT kind='..spec[2]..' x='..floor:getX()..' y='..floor:getY()..' car='..car:getY())
 encounter=encounter+1
end

local function tick()
 if phase=='joining' or phase=='done' or phase=='failed' then return end
 assert(getTimestampMs()-since<((phase=='boarding' or phase=='seed-ready') and 320000 or 150000),'Host stage timeout '..phase)
 World.whileParked(player)
 if phase=='driving' and Config.mode=='restore' then
  assert(not player:isDead() and not player:isGhostMode() and not player:isGodMod(),'Authority driver state changed on route')
 end
 if phase=='driving' and Config.encounters then expose() end
 if phase=='restoring' then
  local r;car,r=World.find()
  if car then World.log('RESTORED',r);set('boarding');send('restored',{id=car:getId(),x=car:getX(),y=car:getY(),token=r.token}) end
 elseif phase=='seed-settling' then
  assert(not player:getVehicle() and not car:isEngineRunning(),'Seed actor or engine changed')
  local now,x,y=getTimestampMs(),car:getX(),car:getY()
  parking=parking or {x=x,y=y}
  assert((x-parking.x)^2+(y-parking.y)^2<.0025,'Seed car left selected start')
  if math.abs(car:getCurrentSpeedKmHour())>=.2 then parking.at=nil
  elseif not parking.at then parking.at=now
  elseif now-parking.at>=1250 and car:getSqlId()>0 then
   set('seed-ready');send('seed-ready',{id=car:getId()})
  end
 elseif phase=='starting' and car:isDriver(player) then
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
