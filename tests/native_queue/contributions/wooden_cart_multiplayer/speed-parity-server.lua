local C=require 'QueueTestSelection'
local P=require 'CartMPSpeed';local Pad=require 'CartMPSpeedPad'
local players,armed,done,returned={},{},{},{}
local spec,area,cart,ballast,clothes,sceneIndex,serial,stage,epoch=nil,nil,nil,nil,{},0,0,'ready',nil
local started,lastSample,stageSince,failed,removed=0,0,0,false,false
local menuDone=false
local diagnosticSeen=false
local function emit(event,row,wall) P.emit('server',event,row,wall) end
local function broadcast(command,row) for _,p in pairs(players) do sendServerCommand(p,P.module,command,row) end end
local function fail(why)
 if failed then return end;failed=true;emit('ERROR',{reason=tostring(why)});print('[QUEUE_TEST] FAIL CART_MP_SPEED server '..tostring(why))
 broadcast('Failed',{reason=tostring(why)})
end
local function nextRequest()
 serial=serial+1;spec.request=serial;cartMPSpeedNext(spec.cartID,serial);armed={};done={};epoch=nil;menuDone=false;stageSince=getTimestampMs()
end
local function removeInventory(p,item)
 assert(item and item:getContainer()==p:getInventory() and p:getPrimaryHandItem()~=item and p:getSecondaryHandItem()~=item,'Owned released fixture item required')
 p:getInventory():Remove(item);sendRemoveItemFromContainer(p:getInventory(),item)
end
local function removeBallast()
 if ballast then assert(ballast:getID()==spec.ballastID and ballast:getFullType()=='Base.Log','Exact speed ballast changed');removeInventory(players.client1,ballast);ballast=nil;spec.ballastID=nil end
end
local function exactCart()
 assert(cart and cart:getID()==spec.cartID and cart:getFullType()==P.cartType,'Native speed cart object changed')
 local contents=cart:getInventory():getItems()
 assert(contents:size()==spec.cargoCount and math.abs(cart:getInventory():getCapacityWeight()-spec.cargoWeight)<.001,'Native speed cargo changed')
 if spec.cargoCount==1 then assert(contents:get(0):getID()==spec.cargoID and contents:get(0):getFullType()=='Base.Log','Exact speed cargo ID changed') end
end
local function ground()
 exactCart();local world=cart:getWorldItem()
 if not world or world:getItem()~=cart or cart:getContainer()~=nil or players.client1:getPrimaryHandItem() or players.client1:getSecondaryHandItem() then return false end
 assert(P.bounds(players.client1,area) and world:getSquare():getZ()==area.z,'Released speed cart left owned pad')
 spec.ground={x=world:getWorldPosX(),y=world:getWorldPosY(),z=world:getWorldPosZ()}
 local actual,count=P.world(spec);assert(actual==cart and count==1,'Released speed cart missing or duplicated');return true
end
local function destroyScene()
 assert(ground(),'Scene cleanup requires genuine native cart release');removeBallast()
 local world=assert(cart:getWorldItem());assert(world:getSquare():transmitRemoveItemFromSquare(world,false)>=0,'Native speed cart cleanup failed')
 for _,item in ipairs(clothes) do
  assert(players.client1:getWornItem(item:getBodyLocation())==item and item:getContainer()==players.client1:getInventory(),'Exact speed outfit changed before cleanup')
 end
 players.client1:clearWornItems();syncVisuals(players.client1);sendHumanVisual(players.client1)
 for _,item in ipairs(clothes) do removeInventory(players.client1,item) end
 emit('SCENE_CLEANUP',{scene=spec.scene,cartID=spec.cartID,ownerID=spec.ownerID,request=serial,cargoID=spec.cargoID,clothes=spec.clothes,worldCount=0})
 cart=nil;clothes={}
end
local function operation(name,trial)
 removeBallast();spec.trial=trial;spec.gait=math.floor((trial-1)/2);nextRequest();stage=name
 broadcast('Operation',{cartID=spec.cartID,ownerID=spec.ownerID,request=serial,operation=name,spec=spec})
 emit('OPERATION',{scene=spec.scene,trial=trial,request=serial,operation=name,cartID=spec.cartID,ownerID=spec.ownerID})
end
local function createScene()
 sceneIndex=sceneIndex+1
 if sceneIndex>#P.scenes then
  stage='return';nextRequest();broadcast('Cleanup',{request=serial,area=area,ownerID=spec.ownerID,cartID=spec.cartID})
  emit('CLEANUP_REQUEST',{request=serial,area=area,ownerID=spec.ownerID,cartID=spec.cartID});return
 end
 local p=players.client1;local female=p:isFemale();assert(not spec or female==spec.female,'Natural owner sex changed')
 local scene=P.sceneName(female,sceneIndex);local full=scene:find('-full-',1,true)~=nil
 assert(P.queueEmpty(p,false) and not p:getPrimaryHandItem() and not p:getSecondaryHandItem(),'New speed scene requires released native owner')
 p:setGodMod(false);p:getBodyDamage():RestoreToFullHealth();P.pin(p)
 p:clearWornItems();local ids={}
 for _,name in ipairs({'Base.Tshirt_DefaultTEXTURE_TINT','Base.Trousers_JeanBaggy','Base.Shoes_TrainerTINT'}) do
  local item=assert(p:getInventory():AddItem(name));clothes[#clothes+1]=item;ids[#ids+1]=item:getID();p:setWornItem(item:getBodyLocation(),item);sendAddItemToContainer(p:getInventory(),item)
 end
 cart=assert(p:getInventory():AddItem(P.cartType));local cargo
 if full then cargo=assert(cart:getInventory():AddItem('Base.Log'));cargo:setActualWeight(cart:getInventory():getEffectiveCapacity(p));cargo:setCustomWeight(true) end
 cartMPSpeedBind(p,players.client2,cart);assert(cartMPSpeedSprinting(p)==10,'Authoritative native Sprinting setup failed')
 local speedPenalty=SandboxVars.SaucedCarts and SandboxVars.SaucedCarts.SpeedPenaltyMultiplier
 assert(type(speedPenalty)=='number','Actual SaucedCarts speed policy missing')
 spec={scene=scene,sceneIndex=sceneIndex,female=female,full=full,cartType=P.cartType,cartID=cart:getID(),ownerID=p:getOnlineID(),
  sandboxSpeedPenaltyMultiplier=speedPenalty,cartScriptRunSpeedModifier=cartLabScriptRunSpeedModifier(cart),
  observerID=players.client2:getOnlineID(),clothes=ids,cargoID=cargo and cargo:getID() or -1,cargoCount=cargo and 1 or 0,
  cargoWeight=cart:getInventory():getCapacityWeight(),area=area,trial=0,gait=0}
 sendAddItemToContainer(p:getInventory(),cart);syncVisuals(p);sendHumanVisual(p)
 nextRequest();stage='inventory';broadcast('Scene',spec);emit('SCENE',spec)
end
Events.OnServerStarted.Add(function()
 assert(cartMPSpeedHost(),'Speed measurement requires fresh owned queue-smoke menu Host');print('[QUEUE_TEST] SERVER_READY')
end)
Events.OnClientCommand.Add(function(module,command,p,args)
 if module~=P.module or failed then return end
 local ok,why=pcall(function()
  local user=p:getUsername();assert(user=='client1' or user=='client2','Foreign speed actor')
  assert(not players[user] or players[user]==p,'Native speed actor instance replaced')
  assert(not p:isDead() and p:getCurrentSquare(),'Live speed command actor required')
  if command=='Ready' then
   if stage~='ready' then return end
   players[user]=p;started=started==0 and getTimestampMs() or started
   if players.client1 and players.client2 then
    area=Pad.create(players.client1)
    if area then emit('PAD',area);createScene() end
   end
   return
  end
  assert(spec and type(args)=='table' and args.request==serial and args.cartID==spec.cartID and args.ownerID==spec.ownerID
   and cartMPSpeedRequest(p,args.cartID,args.request),'Stale or foreign native speed request')
  if command=='Failed' then error('Speed client failed: '..tostring(args.reason))
  elseif command=='MenuDone' then
   assert(user=='client1' and not menuDone and (stage=='inventory' or stage=='release' or stage=='pickup')
    and args.route==stage and args.nativeStarted==true and args.nativeProgress==true
    and type(args.nativeMaxTime)=='number' and args.nativeMaxTime>0 and type(args.nativeTime)=='number'
    and args.nativeTime>=0 and type(args.nativeTerminalProgress)=='number' and args.nativeTerminalProgress>=0 and args.nativeTerminalProgress<=1
    and args.nativeState=='completed' and type(args.receiptToken)=='string' and #args.receiptToken==36
    and type(args.receiptTransaction)=='number' and args.receiptTransaction~=0 and type(args.receiptGeneration)=='number' and args.elapsed>=200,'Invalid native speed menu completion')
   menuDone=true;emit('MENU_DONE',{scene=spec.scene,trial=spec.trial,request=serial,cartID=spec.cartID,ownerID=spec.ownerID,route=args.route,nativeStarted=true,nativeProgress=true,nativeMaxTime=args.nativeMaxTime,nativeTime=args.nativeTime,nativeTerminalProgress=args.nativeTerminalProgress,nativeState=args.nativeState,receiptToken=args.receiptToken,receiptTransaction=args.receiptTransaction,receiptGeneration=args.receiptGeneration,elapsed=args.elapsed})
  elseif command=='Armed' then
   assert((stage=='inventory' or stage=='release' or stage=='pickup') and not armed[user],'Unexpected or duplicate speed arming')
   assert(P.matches(args.state,spec,stage=='release' and 'bare' or 'cart',stage~='inventory')
    and P.positioned(args.state,area.owner) and type(args.positionHold)=='number' and args.positionHold>=300,'Speed arming position/state differs')
   armed[user]=true;emit('ARMED',{receivedActor=user,scene=spec.scene,trial=spec.trial,request=serial,state=args.state,positionHold=args.positionHold,cartID=spec.cartID,ownerID=spec.ownerID})
  elseif command=='Done' then
   assert(stage=='trial' and epoch and getTimestampMs()>=epoch+P.duration and not done[user],'Unexpected or early speed completion')
   assert(P.matches(args.state,spec,spec.trial%2==1 and 'bare' or 'cart',true),'Speed completion identity changed')
   done[user]=true;emit('DONE',{receivedActor=user,scene=spec.scene,trial=spec.trial,request=serial,cartID=spec.cartID,ownerID=spec.ownerID})
  elseif command=='Returned' then
   assert(stage=='return' and not returned[user] and P.queueEmpty(p,false),'Unexpected speed return')
   returned[user]=true;emit('RETURNED',{receivedActor=user,request=serial,cartID=spec.cartID,ownerID=spec.ownerID})
  else error('Unknown speed command '..tostring(command)) end
 end)
 if not ok then fail(why) end
end)
Events.OnTick.Add(function()
 if failed or started==0 or removed then return end
 local ok,why=pcall(function()
  local now=getTimestampMs();local observedMono=cartLabMillis();assert(now-started<600000,'Host speed authority deadline')
  if not spec then return end
  for _,p in pairs(players) do assert(cartMPSpeedRequest(p,spec.cartID,serial),'Native speed actor/connection lifetime changed') end
  local p=players.client1
  if stage=='return' then
   if returned.client1 and returned.client2 then
    for user,actor in pairs(players) do
     local target=user=='client1' and area.ownerReturn or area.observerReturn
     if math.abs(actor:getX()-target.x)+math.abs(actor:getY()-target.y)>=.2 or math.abs(actor:getZ()-target.z)>=.25 then return end
    end
    local floors=Pad.cleanup();emit('CLEANUP',{request=serial,ownerID=spec.ownerID,cartID=spec.cartID,floors=floors,worldCount=0})
    broadcast('Removed',{request=serial,floors=floors,ownerID=spec.ownerID,cartID=spec.cartID});emit('COMPLETE',{request=serial,ownerID=spec.ownerID,cartID=spec.cartID,inputReleased=true});removed=true
   end
   return
  end
  exactCart();assert(now-stageSince<45000 or stage=='trial','Native speed phase deadline')
  P.pin(p)
  if stage=='inventory' and menuDone and armed.client1 and armed.client2 and P.positioned(P.inspect(p,spec,'server'),area.owner) then
   local row=P.inspect(p,spec,'server');assert(P.matches(row,spec,'cart',false),'Baseline authority identity changed')
   spec.targetWeight=row.inventoryWeight;spec.targetMax=row.maxWeight;emit('TARGET',{scene=spec.scene,cartID=spec.cartID,ownerID=spec.ownerID,request=serial,targetWeight=spec.targetWeight,targetMax=spec.targetMax})
   operation('release',1)
  elseif stage=='release' then
   if ground() and menuDone then
    if spec.trial==7 then destroyScene();createScene();return end
    if not ballast then
     ballast=assert(p:getInventory():AddItem('Base.Log'));ballast:setActualWeight(0);ballast:setCustomWeight(true)
     local amount=spec.targetWeight-p:getInventoryWeight();assert(amount>=0,'Negative speed ballast adjustment');ballast:setActualWeight(amount)
     spec.ballastID=ballast:getID();spec.ballastWeight=amount;sendAddItemToContainer(p:getInventory(),ballast)
     emit('BALLAST',{scene=spec.scene,trial=spec.trial,cartID=spec.cartID,ownerID=spec.ownerID,request=serial,ballastID=spec.ballastID,ballastWeight=amount,targetWeight=spec.targetWeight})
     broadcast('Ballast',{cartID=spec.cartID,request=serial,spec=spec})
    end
   end
  end
  if (stage=='release' or stage=='pickup') and menuDone and armed.client1 and armed.client2 and P.positioned(P.inspect(p,spec,'server'),area.owner) then
   local row=P.inspect(p,spec,'server');assert(P.matches(row,spec,spec.trial%2==1 and 'bare' or 'cart',true),'Native authority weight/identity mismatch')
   assert(P.bounds(p,area),'Prepared speed owner outside pad');epoch=now+1500;stage='trial';lastSample=0;diagnosticSeen=false
   local start={scene=spec.scene,trial=spec.trial,epoch=epoch,request=serial,cartID=spec.cartID,ownerID=spec.ownerID,spec=spec,state=row,duration=P.duration}
   broadcast('Start',start);emit('START',start)
  elseif stage=='trial' then
   local elapsed=now-epoch
   if spec.trial%2==0 and elapsed>=3200 and elapsed<P.duration-2000 and not diagnosticSeen then
    diagnosticSeen=true;emit('DIAGNOSTIC',{scene=spec.scene,trial=spec.trial,request=serial,cartID=spec.cartID,ownerID=spec.ownerID,phase='cruise',facts=assert(cartMPSpeedDiagnostics(p,spec.cartID,serial,false),'Native speed diagnostic refused')},now)
   end
   if elapsed>=0 and elapsed<P.duration and now-lastSample>=50 then
    lastSample=now;local row=P.inspect(p,spec,'server');assert(P.matches(row,spec,spec.trial%2==1 and 'bare' or 'cart',true),'Native authority measured weight/identity changed')
    assert(P.bounds(p,area),'Native authority owner left guarded pad')
    row.scene=spec.scene;row.trial=spec.trial;row.request=serial;row.mode=spec.trial%2==1 and 'bare' or 'cart';row.gait=spec.gait
    row.phase=P.phase(elapsed)[1];row.elapsed=elapsed;row.epoch=epoch;row.mono=observedMono;emit('SAMPLE',row,now)
   elseif elapsed>=P.duration and done.client1 and done.client2 and not p:isPlayerMoving() and P.queueEmpty(p,false) then
    if spec.trial%2==0 then
     emit('DIAGNOSTIC',{scene=spec.scene,trial=spec.trial,request=serial,cartID=spec.cartID,ownerID=spec.ownerID,phase='after-measurement',facts=assert(cartMPSpeedDiagnostics(p,spec.cartID,serial,true),'Native speed penalty diagnostic refused')},now)
    end
    emit('TRIAL_END',{scene=spec.scene,trial=spec.trial,request=serial,cartID=spec.cartID,ownerID=spec.ownerID,inputReleased=true})
    operation(spec.trial%2==1 and 'pickup' or 'release',spec.trial+1)
   end
  end
 end)
 if not ok then fail(why) end
end)
