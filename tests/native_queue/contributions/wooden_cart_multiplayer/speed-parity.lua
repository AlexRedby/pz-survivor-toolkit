-- Isolated gameplay movement measurement. No animation acceptance or video.
local C=require 'QueueTestSelection'
local J=require 'CartMPJSON'
local M={version=1,module='CartMPSpeed',duration=10200,heading=-math.pi*.75,
 scenes={'empty-healthy','full-healthy'},
 types={['wooden-wheelbarrow']='SaucedWheelbarrow.WheelbarrowWood',['metal-wheelbarrow']='SaucedWheelbarrow.WheelbarrowMetal',['shopping-cart']='SaucedCarts.ShoppingCart'},
 phases={{'idle',0,1200,0},{'acceleration',1200,3200,1},{'cruise',3200,8200,1},{'braking',8200,10200,0}}}
assert(C.disposable==true and C.suite=='wooden_cart_multiplayer' and C.kind=='mp' and C.mode=='toolkit'
 and #C.cases==1 and C.cases[1]=='speed-parity' and C.options.mp_host==true,'Isolated disposable speed menu Host required')
for key,value in pairs(C.options) do
 if key:sub(1,5)=='cart_' then assert(key=='cart_variant','Speed bank rejects other cart fixture options: '..key) end
end
M.cartType=assert(M.types[C.options.cart_variant],'Exact speed variant required')
function M.emit(actor,event,row,observedWall)
 row=row or {};row.actor=actor;row.event=event;row.version=M.version;row.wall=observedWall or getTimestampMs()
 print('[CART_MP_SPEED] '..J.encode(row))
end
function M.standard(actor,event,row)
 row=row or {};row.actor=actor;row.event=event;row.suite=C.suite;row.kind=C.kind;row.mode=C.mode;J.emit(row)
end
function M.sceneName(female,index)
 return (female and 'female-' or 'male-')..assert(M.scenes[index],'Unknown healthy speed scene')
end
function M.phase(elapsed)
 for _,phase in ipairs(M.phases) do if elapsed<phase[3] then return phase end end
 return M.phases[#M.phases]
end
function M.pin(p)
 for _,stat in ipairs({CharacterStat.ENDURANCE,CharacterStat.FATIGUE,CharacterStat.HUNGER,CharacterStat.THIRST,
  CharacterStat.PANIC,CharacterStat.STRESS,CharacterStat.PAIN}) do p:getStats():set(stat,stat==CharacterStat.ENDURANCE and 1 or 0) end
end
function M.queueEmpty(p,remote)
 if not p:getCharacterActions():isEmpty() or not remote and p:hasPath() then return false end
 if isClient() and not remote then
  local q=ISTimedActionQueue.queues[p]
  if q and (#q.queue>0 or q.current) then return false end
 end
 return true
end
function M.position(p,target)
 assert(M.queueEmpty(p,false),'Setup requires empty native queue/path')
 p:teleportTo(math.floor(target.x),math.floor(target.y),target.z)
 p:setX(target.x);p:setY(target.y);p:setZ(target.z);p:setNextX(target.x);p:setNextY(target.y)
 p:setLastX(target.x);p:setLastY(target.y);p:setLastZ(target.z)
 p:ensureOnTile();p:setCurrentSquareFromPosition();p:setMovingSquareNow()
end
function M.positioned(row,target)
 return math.abs(row.x-target.x)+math.abs(row.y-target.y)<.2 and math.abs(row.z-target.z)<.25
  and math.abs(math.atan2(math.sin(row.heading-M.heading),math.cos(row.heading-M.heading)))<.03 and not row.moving
end
function M.owner(spec)
 local players=getOnlinePlayers()
 for i=0,players:size()-1 do local p=players:get(i)
  if p:getUsername()=='client1' and p:getOnlineID()==spec.ownerID then return p end
 end
end
function M.padReady(area)
 for x=area.minX,area.minX+area.size-1 do for y=area.minY,area.minY+area.size-1 do
  local sq=getCell():getGridSquare(x,y,area.z)
  if not sq or not sq:getFloor() or sq:getFloor():getSpriteName()~=area.floorSprite then return false end
 end end
 return true
end
function M.bounds(p,area)
 return math.abs(p:getZ()-area.z)<.25 and p:getX()>area.minX+area.margin and p:getX()<area.minX+area.size-area.margin
  and p:getY()>area.minY+area.margin and p:getY()<area.minY+area.size-area.margin
end
function M.world(spec)
 local pose=spec.ground
 if not pose then return nil,0 end
 local result,count=nil,0
 for x=math.floor(pose.x)-2,math.floor(pose.x)+2 do for y=math.floor(pose.y)-2,math.floor(pose.y)+2 do
  local sq=getCell():getGridSquare(x,y,pose.z)
  if sq then local objects=sq:getWorldObjects()
   for i=0,objects:size()-1 do local world=objects:get(i);local item=world:getItem()
    if item and item:getID()==spec.cartID then result=item;count=count+1 end
   end
  end
 end end
 return result,count
end
function M.inspect(p,spec,actor)
 local remote=actor=='client2'
 local a,b=p:getPrimaryHandItem(),p:getSecondaryHandItem()
 local cart,count=nil,0
 if remote then if a and a==b and a:getID()==spec.cartID then cart=a end
 else
  local items=p:getInventory():getItems()
  for i=0,items:size()-1 do if items:get(i):getID()==spec.cartID then cart=items:get(i);count=count+1 end end
 end
 local ground,worldCount=M.world(spec);cart=cart or ground
 local cargoID,cargoWeight,cargoCount=-1,0,-1
 if cart then
  assert(cart:getFullType()==M.cartType,'Exact speed cart changed type')
  local contents=cart:getInventory():getItems();cargoCount=contents:size();cargoWeight=cart:getInventory():getCapacityWeight()
  if cargoCount>0 then cargoID=contents:get(0):getID();assert(contents:get(0):getFullType()=='Base.Log','Speed cargo type changed') end
 end
 local nativePose=p:getVariableString('ToolkitCartPose') or ''
 local poseCartID=tonumber(nativePose:match('^1,([%-]?%d+),'))
 local row={toolkitCartPose=nativePose,toolkitCartPoseCartID=poseCartID or -1,cartScriptRunSpeedModifier=cart and cartLabScriptRunSpeedModifier(cart) or nil,ownerID=p:getOnlineID(),ownerUser=p:getUsername(),localOwner=p:isLocalPlayer(),cartID=spec.cartID,
  cartType=cart and cart:getFullType() or '',cartAvailable=cart~=nil,cargoID=cargoID,cargoCount=cargoCount,cargoWeight=cargoWeight,
  primaryID=a and a:getID() or -1,secondaryID=b and b:getID() or -1,handSame=a~=nil and a==b,
  worldCount=worldCount,cartCount=not remote and count or nil,inventoryScope=remote and 'remote-hands-and-world' or 'owner-inventory',
  nativeActions=p:getCharacterActions():size(),hasPath=p:hasPath(),pathScope=remote and 'remote-network' or 'authoritative-approach',
  x=p:getX(),y=p:getY(),z=p:getZ(),heading=p:getDirectionAngleRadians(),run=p:isRunning(),sprint=p:isSprinting(),moving=p:isPlayerMoving(),
  female=p:isFemale(),wornCount=p:getWornItems():size(),skill=p:getPerkLevel(Perks.Sprinting),
  motion=p:getVariableBoolean('ToolkitCartMotion'),injury=p:getVariableFloat('WalkInjury',0),gameMultiplier=getGameTime():getMultiplier(),trueMultiplier=getGameTime():getTrueMultiplier(),fastForward=cartMPSpeedFastForward()}
 if not remote then
  row.inventoryWeight=p:getInventoryWeight();row.capacityWeight=p:getInventory():getCapacityWeight();row.maxWeight=p:getMaxWeight()
  local ballast=spec.ballastID and p:getInventory():getItemById(spec.ballastID)
  row.ballastID=ballast and ballast:getID() or -1;row.ballastWeight=ballast and ballast:getActualWeight() or 0
  row.walkSpeed=p:getVariableFloat('WalkSpeed',0);row.runSpeed=p:getVariableFloat('RunSpeed',0);row.slowFactor=p:getSlowFactor()
  row.thermalMovement=p:getBodyDamage():getThermoregulator():getMovementModifier()
  row.nativeRunSpeedModifier=p:getRunSpeedModifier()
  row.endurance=p:getStats():get(CharacterStat.ENDURANCE);row.fatigue=p:getStats():get(CharacterStat.FATIGUE)
  row.pain=p:getStats():get(CharacterStat.PAIN);row.panic=p:getStats():get(CharacterStat.PANIC)
  row.hunger=p:getStats():get(CharacterStat.HUNGER);row.thirst=p:getStats():get(CharacterStat.THIRST);row.stress=p:getStats():get(CharacterStat.STRESS)
  row.heavyLoad=p:getMoodles():getMoodleLevel(MoodleType.HEAVY_LOAD)
  row.enduranceMoodle=p:getMoodles():getMoodleLevel(MoodleType.ENDURANCE);row.painMoodle=p:getMoodles():getMoodleLevel(MoodleType.PAIN)
  local left=p:getBodyDamage():getBodyPart(BodyPartType.Foot_L);local right=p:getBodyDamage():getBodyPart(BodyPartType.Foot_R)
  row.leftScratch=left:getScratchTime();row.rightScratch=right:getScratchTime();row.leftFracture=left:getFractureTime();row.rightFracture=right:getFractureTime()
  local ids={};for i=0,p:getWornItems():size()-1 do ids[#ids+1]=tostring(p:getWornItems():get(i):getItem():getID()) end;table.sort(ids);row.outfitIDs=table.concat(ids,',')
  row.god=p:isGodMod();row.unlimitedCarry=p:isUnlimitedCarry();row.unlimitedEndurance=p:isUnlimitedEndurance()
 end
 return row,cart
end
function M.matches(row,spec,mode,measuring)
 if row.ownerID~=spec.ownerID or row.ownerUser~='client1' or row.cartID~=spec.cartID or not row.cartAvailable
  or row.cartType~=M.cartType or row.cargoID~=spec.cargoID or row.cargoCount~=spec.cargoCount
  or math.abs(row.cargoWeight-spec.cargoWeight)>.001 or row.female~=spec.female or row.wornCount~=3
  or row.nativeActions~=0 or row.pathScope~='remote-network' and row.hasPath then return false end
 if mode=='cart' then
  if row.primaryID~=spec.cartID or row.secondaryID~=spec.cartID or not row.handSame or row.worldCount~=0 then return false end
 else
  if row.primaryID~=-1 or row.secondaryID~=-1 or row.worldCount~=1 then return false end
 end
 if row.inventoryScope=='owner-inventory' then
  if row.cartCount~=(mode=='cart' and 1 or 0) then return false end
  if measuring and (math.abs(row.inventoryWeight-spec.targetWeight)>.001 or math.abs(row.capacityWeight-spec.targetWeight)>.001
   or row.maxWeight~=spec.targetMax or row.god or row.unlimitedCarry or row.unlimitedEndurance or row.skill~=10
   or mode=='bare' and row.ballastID~=spec.ballastID or mode=='cart' and row.ballastID~=-1) then return false end
 end
 return true
end
return M
