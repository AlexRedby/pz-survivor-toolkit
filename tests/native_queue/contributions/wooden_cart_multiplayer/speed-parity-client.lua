local C=require 'QueueTestSelection'
local P=require 'CartMPSpeed';local Pad=require 'CartMPSpeedPad';local Menu=require 'CartMPSpeedMenu'
require 'SaucedCarts/ContextMenu';require 'ISUI/ISContextMenu';require 'ISUI/ISInventoryPaneContextMenu';require 'TimedActions/ISTimedActionQueue'
local r=assert(getFileReader('smoke-user.txt',false));local role=r:readLine();r:close()
assert(role=='client1' or role=='client2','Unknown speed actor')
local started,failed,finished=false,false,false
local spec,request,operation,start,cleanup=nil,nil,nil,nil,nil
local prepared,armed,doneSent,checkpoint=false,false,false,false
local readySince,lastPublish,lastPending=nil,0,0
local published=false
local since,lastReady,lastSample,phaseIndex=0,0,0,0
local action
local function emit(event,row,wall) P.emit(role,event,row,wall) end
local function send(command,row)
 row=row or {};if spec then row.cartID=spec.cartID;row.ownerID=spec.ownerID;row.request=request end
 sendClientCommand(getPlayer(),P.module,command,row)
end
local function release() cartLabDrive(-1);cartLabGait(0) end
local function fail(why)
 if failed then return end;failed=true;release();emit('ERROR',{reason=tostring(why)})
 print('[QUEUE_TEST] FAIL CART_MP_SPEED '..tostring(why))
 if spec then send('Failed',{reason=tostring(why)}) end
end
local function find(context)
 local selected
 for _,o in ipairs(context.options) do
  local match=o.name==getText('UI_SaucedCarts_PushCart') or o.name=='Push Cart'
  if match then assert(not selected,'Ambiguous Push Cart menu');selected=o end
  if o.subOption then local nested=find(context:getSubMenu(o.subOption));if nested then assert(not selected,'Ambiguous Push Cart submenu');selected=nested end end
 end
 return selected
end
local function invoke(p,command,cart)
 assert(p==getPlayer() and role=='client1' and P.queueEmpty(p,false) and not p:isTimedActionInstant(),'Exact idle native menu owner required')
 assert(cart and cart:getID()==spec.cartID and cart:getFullType()==P.cartType,'Exact menu cart missing')
 local function callback()
  if command=='release' then
   assert(p:getPrimaryHandItem()==cart and p:getSecondaryHandItem()==cart,'Native release requires exact held cart')
   ISInventoryPaneContextMenu.onUnEquip({cart},p:getPlayerNum())
  else
   local context=ISContextMenu.get(p:getPlayerNum(),50,50)
   triggerEvent(command=='inventory' and 'OnFillInventoryObjectContextMenu' or 'OnFillWorldObjectContextMenu',p:getPlayerNum(),context,
    {command=='inventory' and cart or assert(cart:getWorldItem())},false)
   local option=assert(find(context),'Native Push Cart menu missing')
   assert(option.onSelect and not option.notAvailable,'Native Push Cart menu unavailable');context:hideAndChildren()
   option.onSelect(option.target,option.param1,option.param2,option.param3,option.param4,option.param5,
    option.param6,option.param7,option.param8,option.param9,option.param10)
  end
 end
 assert(PZSurvivorToolkit.ActionQueueOperations,'Native action operation scope missing').run(callback)
 local q=ISTimedActionQueue.getTimedActionQueue(p);assert(#q.queue>=1,'Native menu queued no action')
 action={since=getTimestampMs(),route=command,progress=false,started=false,types={},maxTime=0}
 emit('MENU',{scene=spec.scene,request=request,route=command,cartID=spec.cartID,ownerID=spec.ownerID,syntheticEquip=false})
end
local function pollAction(p)
 local q=ISTimedActionQueue.getTimedActionQueue(p)
 Menu.observe(action,p,q)
 if not P.queueEmpty(p,false) then return false end
 local native=Menu.terminal(action);if not native then return false end
 assert(getTimestampMs()-action.since>=200,'Native menu lifecycle elapsed time missing')
 local types={};for name in pairs(action.types) do types[#types+1]=name end;table.sort(types)
 emit('MENU_DONE',{scene=spec.scene,request=request,route=action.route,cartID=spec.cartID,ownerID=spec.ownerID,
  nativeStarted=true,nativeProgress=true,nativeMaxTime=action.maxTime,nativeTime=native.nativeTime,nativeTerminalProgress=native.nativeProgress,nativeState=native.nativeState,receiptToken=native.receiptToken,receiptTransaction=native.receiptTransaction,receiptGeneration=native.receiptGeneration,elapsed=getTimestampMs()-action.since,actionTypes=table.concat(types,','),inputReleased=true})
 send('MenuDone',{route=action.route,nativeStarted=true,nativeProgress=true,nativeMaxTime=action.maxTime,nativeTime=native.nativeTime,nativeTerminalProgress=native.nativeProgress,nativeState=native.nativeState,receiptToken=native.receiptToken,receiptTransaction=native.receiptTransaction,receiptGeneration=native.receiptGeneration,elapsed=getTimestampMs()-action.since})
 action=nil;return true
end
Events.OnServerCommand.Add(function(module,command,args)
 if module~=P.module or failed or finished then return end
 local ok,why=pcall(function()
  if command=='Scene' then
   assert(type(args)=='table' and args.cartType==P.cartType and type(args.female)=='boolean' and args.scene==P.sceneName(args.female,args.sceneIndex),'Malformed speed scene')
   assert(not spec or args.sceneIndex==spec.sceneIndex+1,'Duplicate or reordered speed scene')
   spec=args;request=args.request;operation='inventory';prepared=false;armed=false;doneSent=false;checkpoint=false;published=false;readySince=nil;start=nil;action=nil
   emit('SCENE',args)
  elseif command=='Operation' then
   assert(spec and args.cartID==spec.cartID and args.ownerID==spec.ownerID and args.request>request,'Stale speed operation')
   request=args.request;operation=args.operation;spec=args.spec;prepared=false;armed=false;doneSent=false;checkpoint=false;published=false;readySince=nil;start=nil;action=nil
   emit('OPERATION',{scene=spec.scene,request=request,operation=operation,trial=spec.trial,cartID=spec.cartID,ownerID=spec.ownerID})
  elseif command=='Ballast' then
   assert(spec and args.cartID==spec.cartID and args.request==request and operation=='release','Unexpected speed ballast')
   spec=args.spec;emit('BALLAST',args)
  elseif command=='Start' then
   assert(spec and armed and args.request==request and args.cartID==spec.cartID and not start
    and args.epoch>getTimestampMs() and args.duration==P.duration,'Stale/malformed speed start')
   spec=args.spec;start=args;phaseIndex=0;lastSample=0;emit('START',args)
  elseif command=='Cleanup' then
   assert(spec and args.request>request,'Stale speed cleanup');request=args.request;cleanup=args;start=nil;release()
   operation='cleanup';prepared=false;armed=false;published=false;emit('CLEANUP_REQUEST',args)
  elseif command=='Removed' then
   assert(cleanup and args.request==request and args.floors==63*63,'Unexpected speed floor cleanup')
   cleanup.removed=true;emit('REMOVED',args)
  elseif command=='Failed' then fail(args.reason)
  else error('Unknown speed server command '..tostring(command)) end
 end)
 if not ok then fail(why) end
end)
Events.OnConnectFailed.Add(function(a,b) fail('connect '..tostring(a)..' '..tostring(b)) end)
require('QueuePreflight').onGameStart(Events,function()
 started=true;since=getTimestampMs();release()
 local p=getPlayer();p:setGodMod(false);p:setGhostMode(false);p:setAutoDrink(false)
 getCore():setOptionPauseOnFocusloss(false);getCore():setOptionAutoDrink(false)
 P.standard(role,'setup',{cases=C.cases,expected=1});emit('CONNECTED',{username=p:getUsername(),onlineID=p:getOnlineID(),female=p:isFemale()})
end)
require('QueuePreflight').onTick(Events,function()
 if not started or failed or finished then return end
 local ok,why=pcall(function()
  local now=getTimestampMs();local observedMono=cartLabMillis();local p=getPlayer();assert(now-since<600000,'Host speed client deadline')
  assert(not p:isDead() and p:getUsername()==role,'Speed actor lifetime changed')
  if not spec then if now-lastReady>=1000 then lastReady=now;send('Ready',{}) end;return end
  if operation=='cleanup' then
   if not prepared then
    assert(P.queueEmpty(p,false),'Cleanup has queued action');P.position(p,role=='client1' and spec.area.ownerReturn or spec.area.observerReturn)
    prepared=true
   end
   if not published and now-lastPublish>=500 then
    local ready=cartMPSpeedPublish(p,p:getOnlineID(),request);assert(type(ready)=='boolean','Native return publication refused')
    published=ready;lastPublish=now
    if published then send('Returned',{});emit('RETURNED',{request=request,ownerID=spec.ownerID,cartID=spec.cartID,inputReleased=true}) end
   end
   if cleanup.removed and Pad.gone(spec.area) then
    emit('COMPLETE',{request=request,ownerID=spec.ownerID,cartID=spec.cartID,inputReleased=true,floors=0,worldCount=0})
    P.standard(role,'case',{id='speed-parity',status='captured',speedMeasurement=true})
    P.standard(role,'complete',{expected=1,performed=1,passed=1,failed=0,skipped=0});finished=true
   end
   return
  end
  if not P.padReady(spec.area) then return end
  local owner=P.owner(spec);if not owner then return end
  if not prepared then
   if role=='client1' then
    if not p:getInventory():getItemById(spec.cartID) and operation=='inventory' then return end
    for _,id in ipairs(spec.clothes) do if not p:getInventory():getItemById(id) then return end end
    assert(p:isFemale()==spec.female,'Natural owner sex differs from authority');p:clearWornItems()
    for _,id in ipairs(spec.clothes) do local item=p:getInventory():getItemById(id);p:setWornItem(item:getBodyLocation(),item) end
    p:getBodyDamage():RestoreToFullHealth();P.pin(p);p:resetModel();sendVisual(p)
   end
   release();P.position(p,role=='client1' and spec.area.owner or spec.area.observer);cartLabPoseHeading(P.heading)
   prepared=true
  end
  if role=='client1' then
   assert(p:getPerkLevel(Perks.Sprinting)==10 or not start,'Authoritative Sprinting replication missing')
   P.pin(p)
   if not start and not action and not armed then
    local row,cart=P.inspect(p,spec,role)
    if operation=='inventory' and row.primaryID==-1 and row.cartCount==1 then invoke(p,'inventory',cart)
    elseif operation=='release' and row.primaryID==spec.cartID then invoke(p,'release',cart)
    elseif operation=='pickup' and row.worldCount==1 and row.primaryID==-1 then invoke(p,'pickup',cart) end
   end
   if action then assert(now-action.since<30000,'Native speed menu deadline');pollAction(p) end
  end
  local mode=operation=='release' and 'bare' or 'cart'
  local row=P.inspect(owner,spec,role)
  if not start then
   if not action and P.matches(row,spec,mode,operation~='inventory') and (operation~='release' or spec.ballastID) then
    if role=='client1' and not checkpoint then
     local actual={x=p:getX(),y=p:getY(),z=p:getZ(),heading=p:getDirectionAngleRadians()}
     cartLabDrive(0);cartLabGait(0);P.position(p,spec.area.owner);cartLabPoseHeading(P.heading);checkpoint=true
     emit('POSITIONED',{scene=spec.scene,trial=spec.trial,request=request,ownerID=spec.ownerID,cartID=spec.cartID,nativeMenuEndpoint=actual,target=spec.area.owner,heading=P.heading})
     row=P.inspect(owner,spec,role)
    end
    if not armed and now-lastPublish>=500 then
     local ready=cartMPSpeedPublish(p,p:getOnlineID(),request);assert(type(ready)=='boolean','Native position publication refused')
     published=ready;lastPublish=now
    end
    if not published or not P.positioned(row,spec.area.owner) then readySince=nil
    elseif not armed then
     readySince=readySince or now
     if now-readySince>=300 then
      armed=true;send('Armed',{state=row,positionHold=now-readySince});emit('ARMED',{scene=spec.scene,request=request,cartID=spec.cartID,ownerID=spec.ownerID,mode=mode,state=row,positionHold=now-readySince})
     end
    end
   else readySince=nil end
   if not armed and now-lastPending>=1000 then
    lastPending=now;emit('PENDING_START',{scene=spec.scene,request=request,ownerID=spec.ownerID,cartID=spec.cartID,mode=mode,
     nativeActionPending=action~=nil,checkpoint=checkpoint,nativePublished=published,positioned=P.positioned(row,spec.area.owner),state=row,target=spec.area.owner})
   end
   return
  end
  local elapsed=now-start.epoch
  if elapsed<0 then return end
  if elapsed>=P.duration then
   release()
   if not doneSent then
    assert(P.matches(row,spec,mode,true),'Speed terminal ownership changed')
    send('Done',{state=row});emit('DONE',{scene=spec.scene,trial=spec.trial,request=request,ownerID=spec.ownerID,cartID=spec.cartID,inputReleased=true});doneSent=true
   end
   return
  end
  assert(P.bounds(p,spec.area) and P.bounds(owner,spec.area),'Speed actor left guarded pad')
  local phase=P.phase(elapsed)
  if role=='client1' then cartLabGait(phase[4]==1 and spec.gait or 0);cartLabDrive(phase[4]) end
  if now-lastSample>=50 then
   lastSample=now;assert(P.matches(row,spec,mode,true),'Speed measured ownership/state changed')
   row.scene=spec.scene;row.trial=spec.trial;row.request=request;row.mode=mode;row.gait=spec.gait;row.phase=phase[1];row.epoch=start.epoch
   row.elapsed=elapsed;row.drive=phase[4];row.mono=observedMono;row.frame=cartLabFrame()
   if role=='client1' then
    row.runKey=isKeyDown(getCore():getKey('Run'));row.sprintKey=isKeyDown(getCore():getKey('Sprint'))
    row.tracks=cartLabTracks();row.steering=cartLabSteeringActive();row.heldModels=cartLabNativeHeldModels()
    row.nativeWeapon=p:getVariableString('Weapon') or ''
   end
   emit('SAMPLE',row,now)
  end
 end)
 if not ok then fail(why) end
end)
