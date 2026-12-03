local config=require 'QueueTestSelection'
if config.options and config.options.cart_inventory_equip==true then require 'CartMPInventoryEquipClient';return end
assert(config.disposable==true,'Cart MP requires fresh owned disposable profiles')
assert(type(config.ffmpeg)=='string' and config.ffmpeg:match('^/'),'Absolute config.ffmpeg required')
assert(type(config.videoRoot)=='table','Per-role config.videoRoot required')
require 'SaucedCarts/Core'
require 'SaucedCarts/CartVisuals'
local J=require 'CartMPJSON'
local admissionProbe=config.options and config.options.cart_action_admission==true and require 'CartActionAdmissionProbe'
local leaseProbe=config.options and config.options.cart_lease_control==true and require 'CartLeaseProbe'
local lifetimeProbe=config.options and config.options.cart_lease_lifetimes==true and require 'CartLeaseLifetimes'
local inventoryMode=config.options and config.options.cart_lease_inventory==true
local invalidationProbe=config.options and config.options.cart_action_invalidation==true and require 'CartActionInvalidation'
local inventoryState=inventoryMode and require 'CartLeaseInventoryState'
local inventoryDriver,inventoryAction,inventorySince,inventoryHeld
local function setupCommand(command,args)
 if inventoryMode or invalidationProbe then sendClientCommand(getPlayer(),'CartMP',command,args)
 else sendClientCommand('CartMP',command,args) end
end
local function inventoryRow(event,row)
 row.actor='client1';row.event=event;row.phase=0;row.owner=getPlayer():getOnlineID();row.wall=getTimestampMs()
 print('[CART_LEASE_INVENTORY] '..J.encode(row))
end
local visual=config.options and config.options.cart_visual_extended==true and require 'CartMPVisualExtended' or nil
if visual then visual.validate(config) end
local vc={stage=-1,ready=false,done=false,sent=false,drive=0,turns={}}
local wallSide=config.options and config.options.cart_wall_exit
local wallBank=wallSide and require 'CartMPWall'
local wallInput=wallSide and require 'CartMPWallInput'
local wallCleanup,wallDone,wallDoneAt,wallReleased,heldDrive=nil,false,nil,{},0
local wallPositioned,wallCleanupSeen,lastTraffic=false,false,0
local variants={['shopping-cart']='SaucedCarts.ShoppingCart',['wooden-wheelbarrow']='SaucedWheelbarrow.WheelbarrowWood',['metal-wheelbarrow']='SaucedWheelbarrow.WheelbarrowMetal'}
local variant=config.options and config.options.cart_variant or 'wooden-wheelbarrow'
local cartType=assert(variants[variant],'Unknown MP cart_variant')
local actions=config.options and config.options.cart_actions and require 'CartMPActions' or nil
local injury=config.options and config.options.cart_injury and require 'CartMPInjury' or nil
vc.padVersion=wallSide and 4 or injury and 5 or visual and 6 or 3
vc.padSize=(wallSide or injury or visual) and 63 or 31
local option=assert(PZAPI.ModOptions:getOptions('PZSurvivorToolkit'):getOption('ActionQueue'));option:setValue(true)
local r=assert(getFileReader('smoke-user.txt',false));local user=r:readLine();r:close()
local videoDirectory=assert(config.videoRoot[user],'Missing role videoRoot')
assert(type(videoDirectory)=='string' and videoDirectory:match('^/'),'Absolute role video directory required')
local started,setup,epoch,done=false,nil,nil,false
local readyAt,lastReady,lastSample,lastEquip,video,stage,lastArm,skillSince=0,0,0,0,nil,-1,0,nil
local function emit(e) e.suite='cart_motion_mp';e.kind='mp';e.mode=config.mode;e.actor=user;J.emit(e) end
local function fail(e) cartLabDrive(0);cartLabGait(0);if visual and user=='client2' then cartMPControlCameraStop() end;if injury and user=='client1' then injury.finish(getPlayer()) end;if video then toolkitVideoStop() end;print('[QUEUE_TEST] FAIL CART_MP '..tostring(e));emit({event='error',reason=tostring(e)});emit({event='complete',failed=1});done=true end
Events.OnConnectFailed.Add(function(a,b) fail('connect '..tostring(a)..' '..tostring(b)) end)
Events.OnServerCommand.Add(function(module,command,args)
 if module~='CartMP' then return end
 if command=='Setup' then setup=args;print('[CART_MP] SETUP '..J.encode(args))
 elseif wallSide and command=='WallCleanup' then wallCleanup=args.wall
 elseif command=='Start' then epoch=args.epoch;print('[CART_MP] START epoch='..epoch)
 elseif injury and command=='InjuryStageIssued' then
  local ok,e=pcall(function()
   assert(vc.injuryStageSent and not vc.injuryStageIssued and args.nativeTeleport==true
    and args.x==setup.x and args.y==setup.y and args.z==setup.z and args.actorId==getPlayer():getOnlineID()
    and type(args.request)=='number' and args.request>0,'Unexpected native injury stage receipt')
   vc.injuryStageIssued=true;vc.injuryStageRequest=args.request
  end);if not ok then fail(e) end
 elseif injury and command=='InjuryPositionsConfirmed' then
  local ok,e=pcall(function()
   assert(vc.injuryObservedSent and not vc.injuryPositionsConfirmed and args.cartId==setup.cartId
    and args.ownerId==vc.injuryPoseReceipt.owner.id and args.observerId==vc.injuryPoseReceipt.observer.id,'Unexpected joint native injury positions receipt')
   vc.injuryPositionsConfirmed=true
  end);if not ok then fail(e) end
 elseif injury and command=='InjuryAck' then local ok,e=pcall(injury.command,args);if not ok then fail(e) end
 elseif visual and command=='VisualControlSetup' then
  local ok,e=pcall(function()
   assert(vc.ready and not vc.preControl and type(args)=='table' and args.id==setup.cartId
    and type(args.route)=='table' and type(args.spec)=='table','Unexpected native control setup')
   vc.preControl=args
  end);if not ok then fail(e) end
 elseif visual and command=='VisualControlStart' then
  local ok,e=pcall(function()
   assert(vc.positioned and vc.preControl and not vc.control and type(args)=='table' and type(args.epoch)=='number' and args.epoch>getTimestampMs()
    and args.duration==visual.controlDuration and type(args.spec)=='table' and args.spec.id==setup.cartId,
    'Duplicate/malformed visual control start');vc.control=args
   visual.emit('CONTROL_START',{actor=user,epoch=args.epoch,spec=args.spec,route=args.route,duration=args.duration})
  end);if not ok then fail(e) end
 elseif visual and command=='VisualCleanup' then
  local ok,e=pcall(function()
   assert(vc.control and vc.sent and type(args)=='table' and args.id==setup.cartId and args.epoch==vc.control.epoch
    and args.cargoID==vc.control.spec.cargoID and args.floors==setup.size*setup.size,'Visual cleanup descriptor differs');vc.cleanup=args
  end);if not ok then fail(e) end
 elseif actions and command:sub(1,6)=='Action' then local ok,e=pcall(actions.command,command,args);if not ok then fail(e) end
 end
end)
require('QueuePreflight').onGameStart(Events,function()
 started=true;readyAt=getTimestampMs();cartLabDrive(0);cartLabGait(0)
 getCore():setOptionPauseOnFocusloss(false);getCore():setOptionAutoDrink(false)
 getPlayer():setGodMod(true);getPlayer():setGhostMode(false);getPlayer():setAutoDrink(false)
 if SurvivalGuide and SurvivalGuide.instance then SurvivalGuide.instance:setVisible(false) end
 emit({event='setup',cases=config.cases,expected=#config.cases})
 print('[CART_MP] CONNECTED '..user)
end)
local function position(p,x,y,z)
 p:teleportTo(math.floor(x),math.floor(y),z);p:setX(x);p:setY(y);p:setZ(z);p:setNextX(x);p:setNextY(y);p:setLastX(x);p:setLastY(y);p:setLastZ(z)
 p:ensureOnTile();p:setCurrentSquareFromPosition();p:setMovingSquareNow()
end
local prepared,armed,stopped,finishedAt,actionsFinished,padSince,padReady=false,false,false,nil,false,nil,false
local lastActionSample=0
local extended=wallSide or config.options and config.options.cart_fast_motion
local duration=wallSide=='front' and 18000 or wallSide and 29000 or extended and 26000 or 15000
if injury then duration=injury.duration end
if visual then duration=visual.motionDuration end
local steps={{0,0,0,'idle'},{2000,1,0,'walk'},{5000,8,0,'turn'},{8000,0,0,'stop'},{10000,4,2,'reverse'},{12000,0,0,'stop-back'}}
if extended and not wallSide then
 steps[#steps+1]={15000,1,1,'run'};steps[#steps+1]={16500,5,2,'sprint-turn'}
 steps[#steps+1]={18500,0,0,'fast-stop'}
end
if wallSide then steps=wallInput.steps(wallSide) end
if visual then steps=visual.steps(false) end
if injury then for _,step in ipairs(injury.steps) do steps[#steps+1]=step end end
local function sampleActionPresentation(owner,now,elapsed)
 -- Short observer cancels can cross .05 progress between100ms motion samples.
 -- Read existing presentation status separately throughout the bounded action bank.
 if actions and not actionsFinished and elapsed>=duration and now-lastActionSample>=25 then
  lastActionSample=now;actions.sample(owner,user)
 end
end
local function wallSample(p,now,elapsed)
 local item=assert(p:getPrimaryHandItem(),'Wall cart missing');local inventory=p:getInventory():getItems();local count=0
 for i=0,inventory:size()-1 do if inventory:get(i):getID()==item:getID() then count=count+1 end end
 local contents=item:getInventory():getItems();assert(contents:size()==1,'Wall cargo missing/duplicated')
 local cargo=contents:get(0);local footprint=cartLabFootprint();local fields={}
 for key,value in footprint:gmatch('(%w+)=([^ ]+)') do fields[key]=value end
 local row={wall=now,elapsed=elapsed,stage=steps[stage][4],drive=heldDrive,gait=0,acceptedHeading=cartLabSteeringHeading(),
  id=item:getID(),primary=item:getID(),secondary=p:getSecondaryHandItem() and p:getSecondaryHandItem():getID() or -1,
  inventoryCount=count,worldID=item:getWorldItem() and item:getWorldItem():getItem():getID() or -1,
  cargoID=cargo:getID(),cargoWeight=cargo:getActualWeight(),queue=#ISTimedActionQueue.getTimedActionQueue(p).queue,
  actions=p:getCharacterActions():size(),path=p:hasPath(),front=tonumber(fields.front)}
 for _,key in ipairs({'blocked','recovering','clear'}) do
  assert(fields[key]=='true' or fields[key]=='false','Invalid native footprint '..key);row[key]=fields[key]=='true'
 end
 if wallSide=='front' then
  local brace=cartMPBrace(p,setup.cartId,setup.wallX,setup.y)
  assert(type(brace)=='string','Native brace diagnostics missing for exact fixture owner/cart')
  for key,value in brace:gmatch('(%w+)=([^ ]+)') do
   if key=='brace' then row.brace=tonumber(value)
   else assert(value=='true' or value=='false','Invalid native brace '..key);row[key]=value=='true' end
  end
 end
 assert(item:getContainer()==p:getInventory() and count==1 and row.secondary==row.id and row.worldID==-1,'Wall cart ownership changed')
 assert(row.queue==0 and row.actions==0 and not row.path,'Wall route enqueued an action/path')
 print('[CART_MP_WALL] INPUT '..J.encode(row))
end
require('QueuePreflight').onTick(Events,function()
 if not started or done then return end
 local ok,e=pcall(function()
  local now=getTimestampMs();local p=getPlayer()
  if admissionProbe then admissionProbe.sample() end
  if now-readyAt>240000 and not epoch then error('MP setup deadline') end
  if not setup then if now-lastReady>1000 then lastReady=now;setupCommand('Ready',{}) end;return end
  if not prepared then
   assert(setup.variant==variant and setup.cartType==cartType,'Server cart variant differs from selection')
   if wallSide then
    if not padSince then padSince=now end
    local receipt=wallBank.receipt(setup)
    assert(now-padSince<30000,'Native wall/floor replication deadline')
    if not receipt.ready then return end
    if not padReady then
     local row={};for key,value in pairs(setup) do row[key]=value end
     row.floors=receipt.floors;row.walls=receipt.walls;row.wall=now
     print('[CART_MP] PAD_READY '..J.encode(row));padReady=true
    end
   elseif extended then
    assert(setup.bankVersion==vc.padVersion and setup.elevated==true and setup.z==7 and setup.size==vc.padSize and setup.floorSprite=='carpentry_02_57','Native elevated pad descriptor missing')
    if not padSince then padSince=now end
    local count=0
    for x=setup.minX,setup.minX+setup.size-1 do for y=setup.minY,setup.minY+setup.size-1 do
     local sq=getCell():getGridSquare(x,y,setup.z);local floor=sq and sq:getFloor()
     if floor and floor:getSpriteName()==setup.floorSprite and sq:TreatAsSolidFloor() then count=count+1 end
    end end
    assert(now-padSince<30000,'Native elevated floor replication deadline')
    if count~=setup.size*setup.size then return end
    if not padReady then
     print('[CART_MP] PAD_READY '..J.encode({bankVersion=setup.bankVersion,floors=count,z=setup.z,minX=setup.minX,minY=setup.minY,size=setup.size,wall=now}))
     padReady=true
    end
   end
   if injury then
    if not injury.prepare(p,setup,user,now,vc,setupCommand) then return end
   else position(p,setup.x,setup.y,setup.z) end
   if user=='client1' then
    local cart=p:getInventory():getItemById(setup.cartId);if not cart then return end
    assert(cart:getFullType()==cartType,'Exact fixture cart type differs')
    if inventoryMode then
     inventoryState.emit(user,'unheld',p,cart,assert(cartLeaseCurrent()))
     inventoryDriver=assert(require 'CartLeaseMenuActions','Inventory entry driver missing')
     inventorySince=now;inventoryAction=inventoryDriver.inventory(p,cart,0,inventoryRow)
    else
     p:setPrimaryHandItem(cart);p:setSecondaryHandItem(cart);SaucedCarts.applyCartPose(p);p:updateHandEquips();SaucedCarts.updateCartVisual(cart,p,true)
    end
    cartLabPoseHeading(wallSide and setup.initialHeading or math.pi*.75)
   else cartLabPoseHeading(wallSide and setup.initialHeading or math.pi*.75) end
   local expectedZoom=user=='client2' and 1 or .25
   assert(cartMPZoom(user=='client2')==expectedZoom,'Native fixture zoom differs from role framing')
   prepared=true;print('[CART_MP] PREPARED '..user..' zoom='..getCore():getZoom(0)..' expectedZoom='..expectedZoom)
  end
  local online=getOnlinePlayers();local owner
  for i=0,online:size()-1 do local v=online:get(i);if v:getUsername()=='client1' then owner=v end end
  if inventoryMode and user=='client1' and not inventoryHeld then
   assert(inventoryAction and now-inventorySince<15000,'Initial inventory entry deadline')
   if not inventoryDriver.poll(inventoryAction) then return end
   local cart=assert(p:getInventory():getItemById(setup.cartId),'Initial inventory cart lost')
   inventoryState.emit(user,'held',p,cart,assert(cartLeaseCurrent()));inventoryHeld=true
  end
  if not inventoryMode and user=='client1' and not epoch and now-lastEquip>1000 then lastEquip=now;p:updateHandEquips() end
  if not epoch and now-lastSample>500 then lastSample=now;for i=0,online:size()-1 do print('[CART_MP_STATE] '..cartMPState(online:get(i))) end end
  local skillReady=user~='client1' or p:getPerkLevel(Perks.Sprinting)==10
  if user=='client1' and not skillReady then
   if not skillSince then skillSince=now end
   assert(now-skillSince<10000,'Authoritative Sprinting snapshot deadline')
   if now-lastReady>1000 then lastReady=now;setupCommand('Ready',{}) end
  else skillSince=nil end
  if skillReady and (not injury or injury.canArm(p,owner,setup,user)) and (not armed or not epoch and now-lastArm>1000) and owner and owner:getPrimaryHandItem() and owner:getPrimaryHandItem():getFullType()==cartType and owner:getSecondaryHandItem()==owner:getPrimaryHandItem() then
   if inventoryMode and not inventoryHeld then
    if not owner:getCharacterActions():isEmpty() or owner:hasPath() then return end
    inventoryState.emit(user,'held',owner,owner:getPrimaryHandItem(),assert(cartLeaseCurrent()));inventoryHeld=true
   end
   setupCommand('Armed',{sprintLevel=p:getPerkLevel(Perks.Sprinting),padFloors=padReady and setup.size*setup.size or 0,padWalls=wallSide and 49 or 0,padVersion=setup.bankVersion,injuryPositionReady=injury and true or nil});armed=true;lastArm=now
   print('[CART_MP] ARMED '..user..' sprintLevel='..p:getPerkLevel(Perks.Sprinting))
  end
  if user=='client2' and owner and not vc.sent then
   if epoch and now>=epoch and not vc.preControl and (p:getX()-owner:getX())^2+(p:getY()-owner:getY())^2>25 then
    local moved=false
    for _,offset in ipairs(wallSide and {{3,3},{3,-3},{4,0}} or {{2,3},{-2,-3},{3,2},{-3,-2}}) do
     local x,y,z=owner:getX()+offset[1],owner:getY()+offset[2],owner:getZ()
     local square=getCell():getGridSquare(math.floor(x),math.floor(y),z)
     if (not wallSide or x>setup.wallX+1.5 and x>=setup.minX+setup.margin and x<=setup.minX+setup.size-setup.margin and y>=setup.minY+setup.margin and y<=setup.minY+setup.size-setup.margin) and square and square:getFloor() and square:TreatAsSolidFloor() and square:isFree(false) and not square:isVehicleIntersecting() then
      position(p,x,y,z);moved=true;print('[CART_MP] OBSERVER_FOLLOW wall='..now);break
     end
    end
    assert(moved,'No safe observer camera position near owner')
   end
   cartMPCamera(owner)
  end
  if not epoch then return end
  local elapsed=now-epoch
  if leaseProbe then leaseProbe.sample(owner,elapsed) end
  if config.options and config.options.cart_time_alignment==true and elapsed>=0 and elapsed<=duration then
   assert(owner,'Native timing owner missing')
   local timingCart=assert(owner:getPrimaryHandItem(),'Native timing cart missing')
   cartMPTimingSample(owner,timingCart:getID(),elapsed)
  end
  if wallSide and not wallPositioned and elapsed>=-8000 then
   assert(elapsed<0,'Wall pose setup missed pre-epoch window')
   position(p,setup.x,setup.y,setup.z);cartLabPoseHeading(setup.initialHeading)
   wallPositioned=true;print('[CART_MP_WALL] POSE_READY '..J.encode({actor=user,wall=now,x=p:getX(),y=p:getY(),heading=cartLabSteeringHeading()}))
  end
  if not video and elapsed>=-2000 then
   assert(toolkitVideoStart(videoDirectory,config.ffmpeg));video=true
   print('[CART_MP] VIDEO '..tostring(toolkitVideoStatus().file))
   if visual then visual.emit('VIDEO_START',{actor=user,epoch=epoch,file=toolkitVideoStatus().file},now) end
  end
  if video and extended and user=='client1' and not vc.sent then
   assert(setup.bankVersion==vc.padVersion and setup.size==vc.padSize and setup.margin==2 and setup.vegetationFree==true,'Validated extended pad descriptor missing')
   assert(p:getX()>=setup.minX+setup.margin and p:getX()<=setup.minX+setup.size-setup.margin
    and p:getY()>=setup.minY+setup.margin and p:getY()<=setup.minY+setup.size-setup.margin and math.abs(p:getZ()-setup.z)<.25,
    'Owner/cart margin left validated pad interior')
  end
  cartMPHideUI()
  if elapsed<0 then return end
  local nextStage=1;for i,s in ipairs(steps) do if elapsed>=s[1] then nextStage=i end end
  if nextStage~=stage then
   stage=nextStage
   if user=='client1' then
    assert(p:getPerkLevel(Perks.Sprinting)==10,'Authoritative Sprinting level changed during motion')
    if injury and steps[stage][4]=='injury-healthy' then
     -- The healthy fast bank finishes near one pad edge. Start the appended
     -- route toward its centre, before either moving injury/healing boundary.
     local cx,cy=setup.minX+setup.size/2,setup.minY+setup.size/2
     cartLabPoseHeading(math.atan2(cy-p:getY(),cx-p:getX()))
     print('[CART_MP_INJURY] ROUTE '..J.encode({wall=now,x=p:getX(),y=p:getY(),targetX=cx,targetY=cy}))
    end
    if injury then injury.phase(p,steps[stage][4],now,epoch) end
    p:getStats():reset(CharacterStat.ENDURANCE)
    cartLabGait(steps[stage][3]);if not wallSide and not visual then cartLabDrive(steps[stage][2]) end
   end
   print('[CART_MP] PHASE '..steps[stage][4]..' wall='..now..' elapsed='..elapsed..' zoom='..getCore():getZoom(0))
   if not wallSide then print('[CART_MP_TRAFFIC] '..cartMPTraffic()) end
  end
  if visual and user=='client1' and elapsed<duration then
   local step=steps[stage];local drive=visual.drive(step,vc.turns,cartLabSteeringHeading(),elapsed)
   if drive~=vc.drive then vc.drive=drive;cartLabDrive(drive) end
   visual.emit('INPUT',{actor=user,phase=step[4],epoch=epoch,elapsed=elapsed,drive=drive,gait=step[3],heading=cartLabSteeringHeading(),id=setup.cartId},now)
  end
  if wallSide and user=='client1' then
   local drive=wallInput.drive(wallSide,steps[stage],wallReleased,cartLabSteeringHeading())
   if drive~=heldDrive then heldDrive=drive;cartLabDrive(drive) end
  end
  if wallSide and now-lastTraffic>=1000 then lastTraffic=now;print('[CART_MP_TRAFFIC] '..cartMPTraffic()) end
  -- Preserve real native ticks during the bounded motion bank. A 100ms throttle
  -- can discard the last available state before a slow frame at a window edge.
  -- After motion, retain the slower state cadence and independent action probe.
  if elapsed<=duration or now-lastSample>=100 then
   lastSample=now
   for i=0,online:size()-1 do print('[CART_MP_STATE] '..cartMPState(online:get(i))) end
   if wallSide and user=='client1' then wallSample(p,now,elapsed) end
   if injury and user=='client1' then injury.sample(p,setup,now,elapsed) end
  end
  sampleActionPresentation(owner,now,elapsed)
  if elapsed>=duration then
   if not visual or not vc.control or vc.done then cartLabDrive(0);cartLabGait(0) end
   if injury and user=='client1' then injury.finish(p) end
   if actions and not actionsFinished then
    assert(elapsed<duration+35000,'MP action bank deadline')
    if user=='client1' then actions.tick(p,setup,now) end
    if not actions.done(owner,now,user) then return end
    if admissionProbe and not admissionProbe.done() then return end
    actionsFinished=true
   end
   if visual then
    if not vc.ready then vc.ready=true;vc.readyAt=now;sendClientCommand('CartMP','VisualReady',{}) end
    if vc.preControl and not vc.positioned then
     local target=vc.preControl.route[user=='client1' and 'owner' or 'observer']
     visual.ground(owner,vc.preControl.spec)
     cartLabDrive(0);cartLabGait(0);position(p,target.x,target.y,target.z)
     cartLabPoseHeading(vc.preControl.route.heading)
     if user=='client2' then cartMPControlCamera(assert(owner)) end
     assert(visual.positioned(p,target),'Native control setup did not centre empty-hand actor')
     local receipt={actor=user,id=setup.cartId,x=p:getX(),y=p:getY(),z=p:getZ(),heading=cartLabHeading()}
     visual.emit('CONTROL_POSITIONED',receipt,now);vc.positioned=true
     sendClientCommand('CartMP','VisualPositioned',receipt)
    end
    if not vc.control then
     assert(now-vc.readyAt<3000+visual.setupDuration+visual.controlLead,'Extended visual control setup deadline');return
    end
    assert(now-vc.control.epoch<visual.controlDuration+40000,'Extended visual control completion deadline')
    local t=now-vc.control.epoch
    if not vc.done then
     local row=visual.ground(assert(owner,'Visual control owner missing'),vc.control.spec)
     row.actor=user;row.epoch=vc.control.epoch;row.elapsed=t;visual.emit('CONTROL_ENDPOINT',row,now)
     if t<0 then return end
     if t<visual.controlDuration then
      local controlSteps=visual.steps(true);local nextControl=1
      for i,step in ipairs(controlSteps) do if t>=step[1] then nextControl=i end end
      local step=controlSteps[nextControl]
      if nextControl~=vc.stage then
       vc.stage=nextControl;visual.emit('CONTROL_PHASE',{actor=user,phase=step[4],epoch=vc.control.epoch,elapsed=t,drive=step[2],gait=step[3]},now)
       if user=='client1' then p:getStats():reset(CharacterStat.ENDURANCE) end
      end
      if user=='client1' then cartLabDrive(step[2]);cartLabGait(step[3]) end
      for i=0,online:size()-1 do print('[CART_MP_STATE] '..cartMPState(online:get(i))) end
      return
     end
     cartLabDrive(0);cartLabGait(0);if user=='client2' then cartMPControlCameraStop() end;vc.done=true
     visual.emit('CONTROL_COMPLETE',{actor=user,id=setup.cartId,epoch=vc.control.epoch,elapsed=t,inputReleased=true},now)
    end
   end
   if invalidationProbe and not invalidationProbe.finish(owner,now) then return end
   if lifetimeProbe and not lifetimeProbe.finish(owner,now) then return end
   if not finishedAt then finishedAt=now end
   if not stopped then
    assert(toolkitVideoStop(),'video stop failed');stopped=true;getCore():TakeFullScreenshot('cart-mp-end.png')
    if visual then visual.emit('VIDEO_STOP',{actor=user,epoch=vc.control.epoch},now) end
   end
   if wallSide then
    if not wallDone then wallDone=true;wallDoneAt=now;sendClientCommand('CartMP','WallDone',{}) end
    if not wallCleanupSeen then
     assert(now-wallDoneAt<10000,'Native wall cleanup acknowledgement deadline')
     if wallCleanup and wallBank.cleanupReady(setup) then
      wallCleanupSeen=true;print('[CART_MP_WALL] CLEANUP_READY '..J.encode({wall=now,walls=0}))
     end
    end
   end
   local status=toolkitVideoStatus();assert(status.state~='failed',status.error)
   if status.state~='completed' then assert(now-finishedAt<10000,'encoder deadline');return end
   if visual then
    if not vc.sent then
     vc.sent=true;position(p,setup.returnX+(user=='client2' and 1 or 0),setup.returnY,setup.returnZ)
     visual.emit('DONE',{actor=user,id=setup.cartId,epoch=vc.control.epoch,inputReleased=true,videoCompleted=true},now)
     sendClientCommand('CartMP','VisualDone',{id=setup.cartId,inputReleased=true,videoCompleted=true})
    end
    if not vc.cleanup or not visual.cleanupReady(setup) then
     assert(now-finishedAt<30000,'Owned visual pad/cart cleanup replication deadline');return
    end
    visual.emit('CLEANUP_READY',{actor=user,id=setup.cartId,cargoID=vc.control.spec.cargoID,epoch=vc.control.epoch,floors=0,worldCount=0},now)
   end
   if wallSide and not wallCleanupSeen then return end
   print('[CART_MP] VIDEO_FINAL '..J.encode({file=status.file,frames=status.frames,captured=status.captured,dropped=status.dropped,seconds=status.seconds}))
   if not wallSide then print('[CART_MP_TRAFFIC] '..cartMPTraffic()) end
   emit({event='case',id='owner_observer_motion',status='captured',cartActions=actions~=nil,cartInjury=injury~=nil,cartVisualExtended=visual~=nil})
   emit({event='complete',expected=1,performed=1,skipped=0,failed=0});done=true
  end
 end)
 if not ok then fail(e) end
end)
