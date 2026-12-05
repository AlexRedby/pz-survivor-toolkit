local M={}
local directions={{x=1,y=0,out=7,back=5},{x=-1,y=0,out=5,back=7},{x=0,y=1,out=6,back=8},{x=0,y=-1,out=8,back=6}}
local function xp(p)return{fitness=p:getXp():getXP(Perks.Fitness),sprinting=p:getXp():getXP(Perks.Sprinting),nimble=p:getXp():getXP(Perks.Nimble),sneak=p:getXp():getXP(Perks.Sneak)}end
local function idle(p)return #ISTimedActionQueue.getTimedActionQueue(p).queue==0 end
local function position(p)return{x=p:getX(),y=p:getY(),t=getTimestampMs()}end
local function lane(origin,direction,length)
 local previous=origin
 for step=1,length do
  local square=getCell():getGridSquare(origin:getX()+direction.x*step,origin:getY()+direction.y*step,origin:getZ())
  if not square or not square:TreatAsSolidFloor()or not square:isFree(false)or previous:isBlockedTo(square)then return nil end
  previous=square
 end
 if type(stexFixtureLane)=='function'and stexFixtureInputActive()
  and not stexFixtureLane(origin:getX()+.5,origin:getY()+.5,origin:getZ(),direction.x,direction.y,length)then return nil end
 return previous
end
function M.targetSquare(origin,length)
 for _,direction in ipairs(directions)do local square=lane(origin,direction,length);if square then return square end end
 error('no clear native zombie lane')
end
local function corridor(origin)
 local queue={{square=origin,depth=0}};local seen={[origin:getX()..':'..origin:getY()]=true};local index=1
 while index<=#queue do
  local node=queue[index];index=index+1
  if require('STExperienceScene').clearAt(node.square,8)then
   for _,direction in ipairs(directions)do if lane(node.square,direction,7)then return node.square,direction end end
  end
  if node.depth<64 then
   for _,direction in ipairs(directions)do
    local x,y=node.square:getX()+direction.x,node.square:getY()+direction.y;local key=x..':'..y
    if not seen[key]then
     seen[key]=true;local square=getCell():getGridSquare(x,y,origin:getZ())
     if square and square:TreatAsSolidFloor()and square:isFree(false)and not node.square:isBlockedTo(square)then queue[#queue+1]={square=square,depth=node.depth+1}end
    end
   end
  end
 end
 error('no connected clear scene for logical native locomotion')
end
function M.stage(player)
 assert(type(stexFixtureInput)=='function','declared test-only native input producer missing')
 stexFixtureInput(0,0,false)
 require('STExperienceScene').profile();require('STExperienceScene').observe()
 local square,direction=corridor(player:getSquare())
 stexFixtureInput(-1,0,false)
 local p=position(player)
 local s={player=player,square=square,direction=direction,since=getTimestampMs(),start=p,previous=p,distance=0}
 if square~=player:getSquare()then
  local walk=ISWalkToTimedAction:new(player,square);assert(walk.maxTime==-1,'native staging walk duration changed');ISTimedActionQueue.add(walk)
 end
 print('[STEX_TEST] SCENE_WALK_BEGIN '..require('QueueHealthEvents').encode({x=square:getX(),y=square:getY(),z=square:getZ()}))
 return s
end
function M.stageUpdate(s)
 local p=s.player;assert(getTimestampMs()-s.since<120000,'native quiet-scene staging walk deadline')
 local current=position(p);local step=math.sqrt((current.x-s.previous.x)^2+(current.y-s.previous.y)^2)
 assert(step<1.5,'staging walk position jump');s.distance=s.distance+step;s.previous=current
 if not idle(p)then return false end
 assert(math.abs(p:getX()-s.square:getX()-.5)<1 and math.abs(p:getY()-s.square:getY()-.5)<1,'staging walk failed')
 stexFixtureInput(0,0,false);s.scene=require('STExperienceScene').verify();stexFixtureInput(-1,0,false)
 s.scene.placement={producer='ISWalkToTimedAction',distance=s.distance,fromX=s.start.x,fromY=s.start.y,x=p:getX(),y=p:getY(),z=p:getZ()}
 print('[STEX_TEST] SCENE_WALK_COMPLETE '..require('QueueHealthEvents').encode(s.scene.placement))
 return true
end
local function drive(s,value)
 stexFixtureInput(value,s.phase==1 and 1 or 0,s.phase==2)
 assert(stexFixtureInputActive(),'owned logical input is not active')
end
local function phase(s,number)
 s.phase=number;s.since=getTimestampMs();s.movingMs=0;s.distance=0;s.legs=0;s.cooldown=nil;s.stillMs=0;s.sampleAt=s.since
 s.before=xp(s.player);s.previous=position(s.player)
 s.origin=s.sceneOrigin
 local along=(s.player:getX()-s.origin.x)*s.direction.x+(s.player:getY()-s.origin.y)*s.direction.y
 s.out=along<1.5
 s.player:setSneaking(number==3);drive(s,0)
 assert(stexFixtureLane(s.origin.x,s.origin.y,s.origin.z,s.direction.x,s.direction.y,7),'validated native lane changed')
 if number==2 then
  s.aimWeapon=assert(s.player:getInventory():AddItem('Base.Pistol'));s.player:setPrimaryHandItem(s.aimWeapon);s.player:setSecondaryHandItem(nil)
  stexFixtureAim(s.origin.x+s.direction.x*5,s.origin.y+s.direction.y*5,s.origin.z+.5)
 elseif number==3 then
  s.player:setPrimaryHandItem(nil);s.player:setSecondaryHandItem(nil)
  local square=assert(getCell():getGridSquare(math.floor(s.origin.x+s.direction.x*6),math.floor(s.origin.y+s.direction.y*6),s.origin.z))
  require('STExperienceScene').empty()
  local zombies=assert(addZombiesInOutfit(square:getX(),square:getY(),square:getZ(),1,'Generic01',50));assert(zombies:size()==1,'native zombie target creation failed')
  s.zombie=zombies:get(0);s.zombie:setUseless(true);s.zombie:setNoTeeth(true);s.zombie:setTarget(nil)
  require('STExperienceScene').owned(s.zombie)
 end
 drive(s,s.out and s.direction.out or s.direction.back);print('[STEX_TEST] LOCOMOTION_BEGIN phase='..number)
end
function M.begin(player)
 local staging=M.stage(player)
 local s={player=player,rows={},direction=staging.direction,staging=staging,setup=true,ui={},
  primary=player:getPrimaryHandItem(),secondary=player:getSecondaryHandItem(),sneaking=player:isSneaking()}
 for _,page in ipairs({getPlayerInventory(player:getPlayerNum()),getPlayerLoot(player:getPlayerNum())})do
  s.ui[#s.ui+1]={page=page,visible=page:getIsVisible()};if page:getIsVisible()then page:close()end
 end
 return s
end
function M.update(s)
 local p=s.player;local time=getTimestampMs()
 if s.setup then
  if not M.stageUpdate(s.staging)then return end
  s.scene=s.staging.scene
  s.setup=false;s.sceneOrigin={x=p:getX(),y=p:getY(),z=p:getZ()};phase(s,1);return
 end
 assert(stexFixtureInputActive(),'logical native input ownership lost')
 if s.zombie then require('STExperienceScene').owned(s.zombie)end
 local current=position(p);local step=math.sqrt((current.x-s.previous.x)^2+(current.y-s.previous.y)^2);assert(step<1.5,'locomotion position jump');s.distance=s.distance+step
 local qualified=false
 if step>.0005 and p:isPlayerMoving()then
  if s.phase==1 then qualified=(p:IsRunning()or p:isSprinting())and p:getStats():getLastEndurance()>p:getStats():getEnduranceWarning()
  elseif s.phase==2 then qualified=p:isAiming()and not p:isSprinting()
  else qualified=p:isSneaking()and p:getStats():getNumVisibleZombies()==1 and stexFixtureVisible(s.zombie)
   and p:getStats():getNumChasingZombies()==0 end
 end
 local dt=time-s.previous.t
 if qualified then s.movingMs=s.movingMs+dt end
 s.stillMs=step<.0005 and s.stillMs+dt or 0
 s.previous=current;local currentXP=xp(p);local change={};for key,value in pairs(currentXP)do change[key]=value-s.before[key]end
 assert(time-s.since<90000,'locomotion condition/reward deadline phase='..s.phase..' qualifiedMs='..s.movingMs..' running='..tostring(p:IsRunning())..' aiming='..tostring(p:isAiming())..' distance='..s.distance)
 local paid=s.phase==1 and change.fitness>=1 and change.sprinting>=5 or s.phase==2 and change.nimble>=10 or s.phase==3 and change.sneak>=5
 if time-s.sampleAt>=3000 then
  s.sampleAt=time;print('[STEX_TEST] LOCOMOTION_SAMPLE '..require('QueueHealthEvents').encode({phase=s.phase,x=p:getX(),y=p:getY(),
   distance=s.distance,movingMs=s.movingMs,stillMs=s.stillMs,nativeMoving=p:isPlayerMoving(),running=p:IsRunning(),aiming=p:isAiming(),delta=change}))
 end
 if s.movingMs>=14000 and s.distance>=8 and s.legs>=4 and paid then
  drive(s,0);if s.stillMs<250 then return end
  local row={phase=s.phase,movingMs=s.movingMs,distance=s.distance,legs=s.legs,delta=change}
  s.rows[#s.rows+1]=row;print('[STEX_TEST] LOCOMOTION_PHASE '..require('QueueHealthEvents').encode(row));stexFixtureInput(-1,0,false)
  if s.phase<3 then phase(s,s.phase+1)
  else
   p:setSneaking(s.sneaking);p:setPrimaryHandItem(s.primary);p:setSecondaryHandItem(s.secondary)
   if s.aimWeapon then assert(p:getInventory():contains(s.aimWeapon),'owned aim weapon left its root');p:getInventory():Remove(s.aimWeapon)end
   s.zombie:removeFromWorld();s.zombie:removeFromSquare();assert(not getCell():getZombieList():contains(s.zombie),'owned zombie cleanup failed')
   for _,entry in ipairs(s.ui)do entry.page:setVisible(entry.visible)end
   return{phases=s.rows,producer='logical GameKeyboard movement; native running/aiming/sneaking conditions',nativeZombie=true,cleanup=true,inputReleased=not stexFixtureInputActive(),scene=s.scene}
  end
  return
 end
 local along=(p:getX()-s.origin.x)*s.direction.x+(p:getY()-s.origin.y)*s.direction.y
 local across=math.abs((p:getX()-s.origin.x)*s.direction.y-(p:getY()-s.origin.y)*s.direction.x)
 assert(along>-2 and along<6 and across<1.5,'logical native movement escaped its validated lane')
 if s.cooldown then
  if time<s.cooldown or s.stillMs<250 then return end
  s.cooldown=nil;s.out=not s.out;drive(s,s.out and s.direction.out or s.direction.back)
 elseif s.out and along>=3 or not s.out and along<=0 then drive(s,0);s.cooldown=time+750;s.legs=s.legs+1 end
end
return M
