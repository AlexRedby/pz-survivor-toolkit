-- Matched side views for reviewing a mild limp, the return to normal gait and hand contact.
local config=assert(CartMotionConfig)
assert(config.disposable and getWorld():getWorld()=='CartTestArea' and not isClient() and not isServer())
local p,area=assert(getPlayer()),assert(CartTestArea)
assert(area.ready and toolkitCartInjurySupported(p),'Native injury bridge unavailable')
local inventory=p:getInventory()
local kind=config.cartType or 'SaucedWheelbarrow.WheelbarrowWood'
-- The random starting outfit can hide the knees or fingers in both views.
p:setFemale(false);p:getDescriptor():setFemale(false);p:clearWornItems()
p:getHumanVisual():setHairModel('CrewCut');p:getHumanVisual():setBeardModel('')
for _,name in ipairs({'Base.Tshirt_DefaultTEXTURE_TINT','Base.Shorts_LongDenim'}) do
 local item=assert(inventory:AddItem(name),name);p:setWornItem(item:getBodyLocation(),item)
end
p:resetModel()
local worn={}
for i=0,p:getWornItems():size()-1 do worn[i+1]=p:getWornItems():getItemByIndex(i) end
local cases={}
for _,side in ipairs({'left','right'}) do
 for _,view in ipairs({'near-left','near-right'}) do
  cases[#cases+1]={name=side..'-'..view,side=side,heading=view=='near-left' and -math.pi/4 or math.pi*3/4,
                   bareKey=view=='near-left' and 3 or 2}
 end
end
cases=CartLabSelectScenes(cases)
if WoodPrototypeTick then Events.OnTick.Remove(WoodPrototypeTick) end
local god=p:isGodMod()
local initial=p:getPrimaryHandItem()
local function clearHands()
 p:setPrimaryHandItem(nil);p:setSecondaryHandItem(nil);SaucedCarts.clearCartPose(p)
 p:updateHandEquips()
end
clearHands()
if initial and initial:getFullType()==kind then inventory:Remove(initial) end
local cart=assert(inventory:AddItem(kind))
assert(cart:getInventory():getItems():isEmpty(),'Expected an empty reference cart')
p:setGodMod(false);p:getBodyDamage():RestoreToFullHealth()
p:setPrimaryHandItem(cart);p:setSecondaryHandItem(cart);p:updateHandEquips()
local targetWeight=p:getInventoryWeight()
local capacity=p:getMaxWeight()
local ballast,index,c,mode,phase,start,phaseAt,x,y,videoSince
local phases={'injured','healed'}
local function stop()
 cartLabDrive(-1);cartLabGait(0);p:getBodyDamage():RestoreToFullHealth();p:setGodMod(god)
 clearHands()
 if ballast and ballast:getContainer()==inventory then inventory:Remove(ballast) end
 if cart:getContainer()==inventory then inventory:Remove(cart) end
 Events.OnTick.Remove(WoodPrototypeTick);WoodPrototypeTick=nil
end
local function resetPosition()
 cartLabDrive(0);cartLabGait(0)
 p:setX(area.x);p:setY(area.y);p:setZ(area.z);p:setNextX(area.x);p:setNextY(area.y);p:setLastX(area.x);p:setLastY(area.y)
 p:ensureOnTile();p:setCurrentSquareFromPosition();p:setMovingSquareNow()
 if mode=='cart' then cartLabPoseHeading(c.heading) else cartLabNativePoseHeading(c.heading) end
end
local function equip(cartMode)
 clearHands()
 if ballast and ballast:getContainer()==inventory then inventory:Remove(ballast) end
 if cart:getContainer()==inventory then inventory:Remove(cart) end
 if cartMode then
  inventory:AddItem(cart);p:setPrimaryHandItem(cart);p:setSecondaryHandItem(cart);SaucedCarts.applyCartPose(p)
 else
  ballast=assert(inventory:AddItem('Base.Log'));ballast:setCustomWeight(true);ballast:setActualWeight(0)
  local weight=targetWeight-p:getInventoryWeight();assert(weight>=0,'Negative native ballast')
  ballast:setActualWeight(weight)
 end
 p:updateHandEquips()
end
local function beginTrial(name)
 mode=name;phase=1;equip(mode=='cart');resetPosition()
 p:getBodyDamage():RestoreToFullHealth();p:setGodMod(false)
 local foot=p:getBodyDamage():getBodyPart(c.side=='left' and BodyPartType.Foot_L or BodyPartType.Foot_R)
 foot:setScratched(true,false);foot:setScratchTime(8);foot:setBleeding(false);foot:setBleedingTime(0)
 foot:SetInfected(false);foot:setInfectedWound(false)
 phaseAt=cartLabMillis();start=nil
end
local function nextCase()
 index=index+1;c=cases[index]
 if not c then stop();print('[WOOD_BANK] ALL_COMPLETE cases='..#cases);return end
 beginTrial('bare');videoSince=getTimestampMs()
 assert(toolkitVideoStart(config.videoRoot..'/injury-reference-'..c.name..'-'..videoSince,config.ffmpeg))
 print('[WOOD_BANK] CASE '..c.name..' attempt=0 wall='..videoSince)
end
local function tick()
 local now=cartLabMillis()
 local status=toolkitVideoStatus()
 assert(status.state~='failed','Reference capture failed')
 if phase==3 then
  assert(now-phaseAt<10000,'Reference encoder deadline')
  if status.state=='completed' then
   print('[WOOD_BANK] COMPLETE '..c.name..' wall='..videoSince..' file='..status.file..' frames='..status.frames..' seconds='..status.seconds)
   nextCase()
  end
  return
 end
 area.checkPosition(p)
 p:getStats():reset(CharacterStat.ENDURANCE)
 assert(p:getWornItems():size()==#worn,'Reference outfit changed')
 for i,item in ipairs(worn) do assert(p:getWornItems():getItemByIndex(i-1)==item,'Reference outfit changed') end
 assert(not p:isDead() and not p:isGodMod() and p:getMaxWeight()==capacity and math.abs(p:getInventoryWeight()-targetWeight)<.001)
 assert(p:getCharacterActions():isEmpty() and not p:hasPath() and not p:isRunning() and not p:isSprinting())
 local held=mode=='cart'
 assert((held and p:getPrimaryHandItem()==cart and p:getSecondaryHandItem()==cart and cart:getContainer()==inventory)
     or (not held and not p:getPrimaryHandItem() and not p:getSecondaryHandItem() and cart:getContainer()~=inventory and ballast:getContainer()==inventory))
 if not start then
  if now-phaseAt<1000 then return end
  x,y=p:getX(),p:getY();start=now;cartLabDrive(held and 1 or c.bareKey);return
 end
 if now-start<2600 then return end
 local dx,dy=p:getX()-x,p:getY()-y
 local along=dx*math.cos(c.heading)+dy*math.sin(c.heading)
 local across=math.abs(dy*math.cos(c.heading)-dx*math.sin(c.heading))
 assert(along>1 and across<.35 and math.cos(cartLabHeading()-c.heading)>.96,'Reference actor did not walk in the selected direction')
 local left=p:getBodyDamage():getBodyPart(BodyPartType.Foot_L):getScratchTime()
 local right=p:getBodyDamage():getBodyPart(BodyPartType.Foot_R):getScratchTime()
 local limp=p:getVariableFloat('WalkInjury',0)
 if phase==1 then
  assert(c.side=='left' and left>5 and right<=0 and limp>.15 or c.side=='right' and right>5 and left<=0 and limp<-.15,'Injury side differs')
 else assert(left<=0 and right<=0 and math.abs(limp)<.02,'Healed gait still injured') end
 assert(held==cartLabSteeringActive(),'Unexpected controller for reference actor')
 print('[CART_REFERENCE] WALK scene='..c.name..' mode='..mode..' phase='..phases[phase]..' cart='..kind..
       ' id='..cart:getID()..' weight='..targetWeight..' along='..along..' at='..(getTimestampMs()-videoSince))
 cartLabDrive(0)
 if phase==1 then
  phase=2;p:getBodyDamage():RestoreToFullHealth();resetPosition();phaseAt=now;start=nil
 elseif mode=='bare' then beginTrial('cart')
 else phase=3;phaseAt=now;assert(toolkitVideoStop()) end
end
index=0
for i=1,16 do getCore():doZoomScroll(0,-1) end
WoodPrototypeTick=function()
 local ok,reason=pcall(tick)
 if not ok then toolkitVideoStop();stop();print('[WOOD_BANK] FAIL '..tostring(reason)) end
end
Events.OnTick.Add(WoodPrototypeTick);print('[WOOD_BANK] RUN_STARTED');nextCase()
