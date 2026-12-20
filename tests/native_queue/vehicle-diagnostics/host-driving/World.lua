-- Persistent ownership only for this disposable fixture. Never repairs or repositions a restored car.
local W={store='HostDrivingSeedV1'}
local C=require 'HostDrivingConfig'

function W.checkTraffic()
 local rate=SandboxVars.CarSpawnRate
 assert(SandboxVars.EnableVehicles==true and rate==(C.traffic=='controlled' and 1 or 3),
  'Unexpected Host driving traffic settings')
 print('[HOST_DRIVE] TRAFFIC mode='..C.traffic..' carSpawnRate='..rate)
end

function W.stopReason(progress,distance,speed,elapsed,slowAt)
 if progress>=distance then return 'distance' end
 if elapsed>8000 and speed<15 then
  slowAt=slowAt or elapsed
  if elapsed-slowAt>=5000 then return 'low_speed',slowAt end
 else
  slowAt=nil
 end
 if elapsed>=90000 then return 'time_limit' end
 return nil,slowAt
end

-- Only in the disposable seed/restore fixture. Attacks while stationary
-- during route sync can kill the driver later, invalidating a timed drive.
local parked=C.mode=='seed' or C.mode=='restore'
-- A normal Host role can decline the cheat toggles. Clear any injury
-- incurred during synchronization, including the last tick before "go".
local function clearParkedDamage(player)
 local body=player:getBodyDamage()
 if body:getOverallBodyHealth()<100 or body:HasInjury() then body:RestoreToFullHealth() end
end
function W.whileParked(player)
 if not parked then return end
 assert(not player:isDead(),'Parked driver died')
 if not player:isGodMod() then player:setGodMod(true) end
 if not player:isGhostMode() then player:setGhostMode(true) end
 clearParkedDamage(player)
end
function W.release(player)
 if C.mode~='restore' then return end
 assert(parked and not player:isDead(),'Invalid start of restored drive')
 clearParkedDamage(player)
 parked=false
 player:setGhostMode(false);player:setGodMod(false)
 assert(not player:isGodMod() and not player:isGhostMode(),'Unexpected driver protection')
 print('[HOST_DRIVE] DRIVER_RELEASED token='..C.token)
end
local function equal(a,b)
 for _,k in ipairs({'token','sql','x','y','z','angle','state'}) do assert(a[k]==b[k],'Seed record differs: '..k) end
end
function W.record(car)
 assert(car:getSqlId()>0 and not car:isEngineRunning() and math.abs(car:getCurrentSpeedKmHour())<.2,'Seed not stopped/persistable')
 return {token=C.token,sql=car:getSqlId(),x=car:getX(),y=car:getY(),z=car:getZ(),angle=car:getAngleZ(),state=hostDriveVehicleState(car)}
end
function W.check(car,expected)
 assert(car:getSqlId()==expected.sql and car:getScriptName()=='Base.SportsCar','Wrong saved vehicle')
 assert(car:getModData()[W.store]==expected.token,'Saved car ownership differs')
 assert(math.abs(car:getX()-expected.x)<.05 and math.abs(car:getY()-expected.y)<.05
  and math.abs(car:getZ()-expected.z)<.1 and math.abs(car:getAngleZ()-expected.angle)<.0001,'Saved car start placement differs')
 assert(math.abs(car:getCurrentSpeedKmHour())<.2 and hostDriveVehicleState(car)==expected.state,'Saved car state differs')
end
function W.seal(car)
 local record=W.record(car)
 car:getModData()[W.store]=record.token
 local store=ModData.getOrCreate(W.store)
 assert(not store.record,'Seed already exists')
 store.record=record
 return record
end
function W.find()
 local store=ModData.getOrCreate(W.store)
 local expected=assert(store.record,'Saved seed record missing')
 equal(expected,C.expected)
 local found
 local it=getCell():getVehicles():iterator()
 while it:hasNext() do
  local v=it:next()
  if v:getSqlId()==expected.sql or v:getModData()[W.store]==expected.token then
   assert(not found,'Duplicate saved fixture vehicle')
   assert(v:getSqlId()==expected.sql and v:getModData()[W.store]==expected.token,'Saved identity collision')
   found=v
  end
 end
 if found and found:getSquare() then W.check(found,expected);return found,expected end
end
function W.log(event,r)
 local function n(v) return string.format('%.17g',v) end
 print('[HOST_DRIVE] '..event..' token='..r.token..' sql='..r.sql..' x='..n(r.x)..' y='..n(r.y)..' z='..n(r.z)..' angle='..n(r.angle)..' state='..r.state)
end
return W
