local cfg=assert(AnimalTrailerFixtureConfig, "missing generated fixture configuration")
if cfg.hostPeers then
 local reader=assert(getFileReader('smoke-user.txt',false),'missing runner client identity')
 cfg.role=reader:readLine();reader:close()
 assert(cfg.role=='client1' or cfg.role=='client2','unexpected runner client identity')
end

local function whereabouts(p,ids)
 local items=p:getInventory():getItems();local inv={}
 for i=0,items:size()-1 do local item=items:get(i);if instanceof(item,'AnimalInventoryItem') then local a=item:getAnimal();inv[#inv+1]=item:getID()..'/'..tostring(a and a:getAnimalID()) end end
 local live,world={},{};local sq=p:getSquare();local scanned=0
 for x=sq:getX()-5,sq:getX()+5 do for y=sq:getY()-5,sq:getY()+5 do local square=getSquare(x,y,0);if square then scanned=scanned+1
  local animals=square:getAnimals();for i=0,animals:size()-1 do local a=animals:get(i);live[#live+1]=a:getAnimalID() end
  local objects=square:getWorldObjects();for i=0,objects:size()-1 do local item=objects:get(i):getItem();if item and instanceof(item,'AnimalInventoryItem') then local a=item:getAnimal();world[#world+1]=item:getID()..'/'..tostring(a and a:getAnimalID()) end end
 end end end
 return 'inventory='..table.concat(inv,',')..' groundAlive='..table.concat(live,',')..' groundItems='..table.concat(world,',')..' handsEmpty='..tostring(not p:getPrimaryHandItem() and not p:getSecondaryHandItem())..' scannedSquares='..scanned..' primaryID='..(p:getPrimaryHandItem() and p:getPrimaryHandItem():getID() or -1)..' secondaryID='..(p:getSecondaryHandItem() and p:getSecondaryHandItem():getID() or -1)
end
require 'TimedActions/Animals/ISRemoveAnimalFromTrailer'
require 'ISUI/ISVehicleAnimalUI'
local connecting,advanced,ingame=false,false,false
local function log(s) print('[ANIMAL_TRAILER] CLIENT '..s) end
Events.OnMainMenuEnter.Add(function()
 if cfg.hostPeers or connecting or isClient() or not cfg.connect then return end;connecting=true
 local c=cfg.connect
 assert(c.username and c.password and c.port, 'runner must provide fixture login and port')
 ConnectToServer.instance:connect(MainScreen.instance,'Animal trailer test',c.username,c.password,c.host or '127.0.0.1','',tostring(c.port),'',false,true,1)
end)
Events.OnConnected.Add(function() connecting=true;log('CONNECTED') end)
Events.OnPreUIDraw.Add(function()
 if cfg.hostPeers or not connecting or advanced or isIngameState() then return end
 if MainScreen.instance.charCreationProfession:getIsVisible() or MapSpawnSelect.instance:getIsVisible() then
  advanced=true;MapSpawnSelect.instance:useDefaultSpawnRegion();MapSpawnSelect.instance:setVisible(false)
  MainScreen.instance.charCreationProfession:onOptionMouseDown({internal='NEXT'});MainScreen.instance.charCreationMain:onOptionMouseDown({internal='NEXT'})
 end
end)
require('QueuePreflight').onGameStart(Events,function() ingame=true;log('INGAME '..getCore():getVersion());if SurvivalGuide and SurvivalGuide.instance then SurvivalGuide.instance:setVisible(false) end end)
local function createFixture(Session)
local Events=Session and Session.events or Events
local sendClientCommand=Session and function(module,command,args) Session.send(command,args) end or sendClientCommand
local fixture,index,phase,at,lastReady=nil,1,'waiting',0,0
local equipment=not Session or Session.case:find('equipment') or Session.case:find('combined')
local function controlled() return equipment and not (cfg.hostPeers and index==1) end
local ghost=not Session or Session.case=='ghost'
local movement=require 'QueueAnimalMovement'
local reset,drainAt,setup
local sender=Session or {send=function(command,args) sendClientCommand('AnimalTrailerBaseline',command,args) end}
local function fail(reason)
 phase='failed'
 if Session then Session.quarantine(reason) else error(reason) end
end
if Session then
 assert(not getPlayer():getPrimaryHandItem() and not getPlayer():getSecondaryHandItem(),'session requires initially empty hands')
 log('INGAME '..getCore():getVersion())
end
local function done()
 if Session then
  phase='returning';at=getTimestampMs();reset=movement.restore(Session,getPlayer(),fixture.origin)
 else log('COMPLETE');phase='done';sendClientCommand('AnimalTrailerBaseline','Done',{}) end
end
Events.OnServerCommand.Add(function(module,command,args)
 if module~='AnimalTrailerBaseline' then return end
 if command=='StartPositionIssued' then
  if setup or fixture then fail('duplicate or late fixture start');return end
  setup={origin={x=args.x,y=args.y,z=args.z},vehicleId=args.vehicleId}
  if not movement.issued(setup,args) then fail('invalid fixture start target');return end
  phase='preparing';at=getTimestampMs()
 elseif command=='StartPositionReady' then
  local vehicle=setup and getVehicleById(setup.vehicleId)
  if phase~='preparing' or getTimestampMs()-at>30000 or not vehicle
   or not movement.stagedAt(getPlayer(),setup.origin) or not movement.nearEntry(getPlayer(),vehicle)
   or not movement.confirm(setup,args) then fail('fixture start ACK before native arrival or invalid target');return end
  phase='waiting'
  log('START_POSITION nativeTeleport=true serverAck=true '..movement.describe(getPlayer(),setup.origin))
 elseif command=='Fixture' and not fixture then
  if not setup or not setup.confirmed or args.vehicleId~=setup.vehicleId then fail('fixture before confirmed native start');return end
  fixture=args;at=getTimestampMs();log('FIXTURE '..args.vehicleId)
 elseif command=='Verified' then
  log('SERVER_RESULT index='..args.index..' count='..args.count..' animal='..args.animal)
  if index<=3 then local item=getPlayer():getPrimaryHandItem();if item then ISInventoryPaneContextMenu.onDropItems({item},0) end;phase='dropping';at=getTimestampMs()
  else done() end
 elseif command=='DropVerified' then local v=getVehicleById(fixture.vehicleId);log('DROP_VERIFIED index='..args.index..' found='..tostring(args.found)..' handsEmpty='..tostring(args.handsEmpty)..' clientTrailer='..v:getAnimals():size());if index==3 then done() else index=index+1;if index==2 then sendClientCommand('AnimalTrailerBaseline','EquipWeapon',{});phase='weaponrequest' else phase='waiting' end;at=getTimestampMs() end
 elseif command=='WeaponReady' then fixture.weapon=args.id;phase='weaponwaiting';at=getTimestampMs()
 elseif command=='Cleared' then index=index+1;phase='waiting';at=getTimestampMs() end
 if Session and (command=='ReturnIssued' or command=='PositionReset') then
  if phase~='returning' then Session.quarantine('out-of-phase server position receipt');return end
  local detail=movement.describe(getPlayer(),reset.origin)..' receipt='..tostring(args.x)..','..tostring(args.y)..','..tostring(args.z)
  if getTimestampMs()-at>30000 then Session.quarantine('native position reset or server ACK deadline '..detail);return end
  if command=='ReturnIssued' then
   if not movement.issued(reset,args) then Session.quarantine('native return issue receipt mismatch '..detail) end
  else
   if not movement.at(getPlayer(),reset.origin) or not movement.confirm(reset,args) then Session.quarantine('server position reset receipt mismatch '..detail);return end
   log('POSITION_RESET nativeTeleport=true serverAck=true '..detail);log('COMPLETE');phase='done';Session.finish(true)
  end
 end
end)
require('QueuePreflight').onTick(Events,function()
 if not ingame then return end
 local now=getTimestampMs()
 local p=getPlayer()
 if phase=='failed' then return end
 if setup and not setup.confirmed then
  if now-at>30000 then fail('native fixture start or server ACK deadline');return end
  local vehicle=getVehicleById(setup.vehicleId)
  if vehicle and movement.stagedAt(p,setup.origin) and movement.nearEntry(p,vehicle) then
   movement.observe(setup,sender,p,'VerifyStartPosition')
  end
  return
 end
 local function label(item) return item and (item:getFullType()..'#'..item:getID()..'/'..tostring(instanceof(item,'AnimalInventoryItem') and item:getAnimal() and item:getAnimal():getAnimalID())) or 'nil' end
 local inv={};local items=p:getInventory():getItems();for i=0,items:size()-1 do local it=items:get(i);if instanceof(it,'AnimalInventoryItem') then inv[#inv+1]=label(it) end end
 local q=ISTimedActionQueue.getTimedActionQueue(p)
 local signature=label(p:getPrimaryHandItem())..'|'..label(p:getSecondaryHandItem())..'|inv='..table.concat(inv,',')..'|action='..tostring(q.queue[1] and q.queue[1].Type)
 if signature~=_G.AnimalTraceLast then _G.AnimalTraceLast=signature;log('HANDS index='..index..' phase='..phase..' '..signature) end

 if not fixture then if now-lastReady>2000 then lastReady=now;sendClientCommand('AnimalTrailerBaseline','Ready',{}) end;return end
 local v=getVehicleById(fixture.vehicleId);if not v then return end
 if phase=='weaponwaiting' then
  local bat=p:getInventory():getItemWithID(fixture.weapon)
  if bat then ISTimedActionQueue.add(ISEquipWeaponAction:new(p,bat,50,true,true));phase='waiting';at=now;log('WEAPON_NATIVE_EQUIP id='..bat:getID()) end
 elseif phase=='waiting' and now-at>cfg.waitBeforeGrabMs then
  local a;local ids={}
  for i=0,v:getAnimals():size()-1 do local x=v:getAnimals():get(i);ids[#ids+1]=x:getAnimalID()..'/'..x:getOnlineID();if x:getAnimalID()==fixture.ids[index] then a=x end end
  if not a then if now-at>15000 then log('MISSING index='..index..' ids='..table.concat(ids,','));phase='done' end;return end
  if not movement.nearEntry(p,v) then fail('fixture actor left the reachable trailer entry before grab');return end
  local entry=movement.entry(v)
  log('QUEUE index='..index..' target='..a:getAnimalID()..' ids='..table.concat(ids,',')
   ..' entryDistance='..math.max(math.abs(p:getX()-entry:getX()),math.abs(p:getY()-entry:getY())))
  if controlled() and animalHandsRaceArm then log('ORDER_ARM '..animalHandsRaceArm(p)) else if cfg.hostPeers then log('ORDER_ORDINARY index='..index) end end;ISVehicleAnimalUI.onGrabAnimal({character=p,vehicle=v},a);phase='acting';at=now;drainAt=nil
 elseif phase=='dropping' and now-at>cfg.waitAfterDropMs then sendClientCommand('AnimalTrailerBaseline','VerifyDrop',{index=index});phase='dropverifying'
 elseif phase=='acting' then
  if #q.queue~=0 then drainAt=nil;return end
  drainAt=drainAt or now
  local status=controlled() and animalHandsRaceStatus and animalHandsRaceStatus()
  if status and not (status:find('armed=false pending=-1 ',1,true) and status:match(' releases=1 ') and status:match(' echoedAnimal=%d+ ')) then
   if now-drainAt>15000 then
    if Session then Session.quarantine('native equip echo/release deadline') else error('native equip echo/release deadline') end
   end
   return
  end
  -- Walking time cannot consume the post-action observation window.
  if now-drainAt<=cfg.waitAfterGrabMs then return end
  log('WHERE index='..index..' '..whereabouts(p,fixture.ids));if status then log('ORDER_STATUS '..status) end;local item=p:getPrimaryHandItem();local a=item and item:getAnimal()
  if ghost and index==1 and animalTrailerReplayProbe then log('REPLAY '..animalTrailerReplayProbe(p,v)) end
  local remaining={};for i=0,v:getAnimals():size()-1 do local x=v:getAnimals():get(i);remaining[#remaining+1]=x:getAnimalID()..'/'..x:getOnlineID() end;log('REMAINING '..table.concat(remaining,','))
  log('AFTER index='..index..' count='..v:getAnimals():size()..' hand='..tostring(item)..' animal='..tostring(a and a:getAnimalID())..' queue='..#ISTimedActionQueue.getTimedActionQueue(p).queue)
  sendClientCommand('AnimalTrailerBaseline','Verify',{index=index});phase='verifying'
 elseif phase=='returning' then
  if now-at>30000 then Session.quarantine('native position reset or server ACK deadline '..movement.describe(p,reset.origin))
  else movement.observe(reset,Session,p) end
 end
end)

if Session then
 local lifecycle=require 'QueueAnimalOwnership'
 Session.readyToClean=function()
  if not reset or not reset.confirmed or not movement.at(getPlayer(),reset.origin) then return false end
  if #ISTimedActionQueue.getTimedActionQueue(getPlayer()).queue~=0 then return false end
  if equipment and animalHandsRaceStatus then
   local status=animalHandsRaceStatus()
   if not status:find('armed=false pending=-1',1,true) then return false end
  end
  return true
 end
 Session.cleanup=function()
  if animalHandsRaceReset then assert(animalHandsRaceReset()=='clean','packet-order reset failed') end
  if animalTimerReset then assert(animalTimerReset()=='clean','timer reset failed') end
  local p=getPlayer();assert(not p:getPrimaryHandItem() and not p:getSecondaryHandItem(),'fixture hands retained items')
  assert(reset and reset.arrived and reset.confirmed and movement.at(p,reset.origin),'fixture position reset failed')
  _G.AnimalTraceLast=nil
  log('PROBE_RESET clean=true')
  return true
 end
 Session.clean=function(receipt)
  local clean,reason=lifecycle.verify(receipt,getPlayer())
  if clean then log('OWNED_RESET animals=3 items=4 trailer=1') end
  return clean,reason
 end
end
end
if cfg.cases then
 local session=require 'QueueAnimalLifecycle'
 session.start(cfg,cfg.hostPeers and cfg.role=='client2' and require('QueueAnimalObserver') or createFixture,false)
else createFixture(nil) end
