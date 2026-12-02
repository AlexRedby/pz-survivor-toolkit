-- Door preparation/restoration are fixture operations. Closure is observed from
-- the real native action; this authority module never closes the tested door.
local P = {}
function P.install(options)
 local state, completed, failed
 local module = 'VehicleLightsPassengerTest'
 local clock = getTimestampMs
 local function log(text) print('[VEHICLE_LIGHTS] '..text) end
 local function fail(reason)
  if failed then return end
  failed=true;log('FAIL passenger '..tostring(reason))
  if state then sendServerCommand(state.player,module,'failed',{id=state.id,generation=state.generation,reason=tostring(reason)}) end
 end
 local function correlated(player,args)
  local vehicle = assert(options.vehicle(), 'passenger owned vehicle missing')
  assert(args.id == vehicle:getId() and args.generation == options.generation(), 'passenger request identity differs')
  assert(player:getUsername() == 'client1', 'unexpected passenger actor')
  return vehicle
 end
 local function parts(vehicle)
  local driver, passenger = assert(vehicle:getPartById('DoorFrontLeft')), assert(vehicle:getPartById('DoorFrontRight'))
  assert(driver:getInventoryItem() and passenger:getInventoryItem() and driver:getDoor() and passenger:getDoor(), 'front doors missing')
  assert(vehicle:getPassengerDoor(1) == passenger, 'authority front passenger door mapping differs')
  return driver,passenger
 end
 local function seated()
  assert(state.vehicle == options.vehicle() and state.generation == options.generation(), 'passenger fixture identity changed')
  assert(state.player:getVehicle() == state.vehicle and state.vehicle:getSeat(state.player) == 1, 'authority passenger seat changed')
 end
 local function reply(command,extra)
  local args = extra or {};args.id=state.id;args.generation=state.generation
  sendServerCommand(state.player,module,command,args)
 end
 Events.OnClientCommand.Add(function(source,command,player,args)
  if source ~= module or failed then return end
  local ok,err = pcall(function()
   local vehicle = correlated(player,args)
   if command == 'prepareSeat' then
    assert(not state and not completed, 'duplicate passenger preparation')
    assert(vehicle:isDriver(player), 'authority driver missing before passenger preparation')
    assert(not vehicle:getCharacter(1), 'foreign actor in fixture passenger seat')
    for _, index in ipairs({0,1}) do
     local seat = assert(vehicle:getPartForSeatContainer(index), 'fixture has no front seat part')
     local pool = seat:getItemContainer()
     assert(not pool or pool:getItems():size() == 0, 'foreign contents in fixture front seat')
     if not seat:getInventoryItem() then
      -- Spawned fixtures may omit a seat. Use the same native creator as vehicle
      -- generation, preserving its script item types and vehicle family choice.
      assert(VehicleUtils.createPartInventoryItem(seat), 'native fixture seat creation failed')
      vehicle:transmitPartItem(seat);vehicle:updatePartStats()
     end
    end
    assert(vehicle:isSeatInstalled(0) and vehicle:isSeatInstalled(1) and not vehicle:isSeatOccupied(1), 'authority front seat unusable')
    local driver,passenger = parts(vehicle)
    state={vehicle=vehicle,player=player,id=args.id,generation=args.generation,stage='seat-ready',since=clock(),
     driver=driver,passenger=passenger,driverOpen=driver:getDoor():isOpen(),passengerOpen=passenger:getDoor():isOpen()}
    reply('seatReady')
   elseif command == 'prepare' then
    assert(state and state.player == player and state.stage == 'seat-ready', 'passenger seat not prepared')
    state.stage='preparing';state.since=clock()
   elseif command == 'clicked' then
    assert(state and state.player == player and state.stage == 'ready', 'unexpected passenger widget click')
    seated();assert(state.driver:getDoor():isOpen(), 'authority driver door changed before passenger click')
    state.stage='closing';state.since=clock();state.samples=0
   elseif command == 'restore' then
    assert(state and state.player == player and state.stage == 'closed', 'premature passenger restoration')
    seated();assert(state.driver:getDoor():isOpen() and not state.passenger:getDoor():isOpen(), 'authority closed proof changed')
    state.driver:getDoor():setOpen(state.driverOpen);state.passenger:getDoor():setOpen(state.passengerOpen)
    vehicle:transmitPartDoor(state.driver);vehicle:transmitPartDoor(state.passenger)
    log('PASSENGER_AUTHORITY_RESTORED id='..state.id..' generation='..state.generation)
    reply('restored',{driverOpen=state.driverOpen,passengerOpen=state.passengerOpen})
    completed=true;state=nil
   else error('unknown passenger command '..tostring(command)) end
  end)
  if not ok then fail(err) end
 end)
 Events.OnTick.Add(function()
  if not state or failed then return end
  local ok,err = pcall(function()
   assert(clock()-state.since < 15000, 'authority passenger stage timeout '..state.stage)
   if state.stage == 'seat-ready' then
    assert(state.vehicle == options.vehicle() and state.generation == options.generation(), 'passenger fixture identity changed')
    local seat = state.vehicle:getSeat(state.player)
    assert(state.player:getVehicle() == state.vehicle and (seat == 0 or seat == 1), 'authority actor left vehicle during native seat switch')
    return
   elseif state.stage == 'preparing' then
    if state.player:getVehicle() ~= state.vehicle or state.vehicle:getSeat(state.player) ~= 1 then return end
    seated()
    state.driver:getDoor():setOpen(true);state.passenger:getDoor():setOpen(true)
    state.vehicle:transmitPartDoor(state.driver);state.vehicle:transmitPartDoor(state.passenger)
    state.stage='ready';state.since=clock();reply('ready')
   else
    seated();assert(state.driver:getDoor():isOpen(), 'authority driver door changed during passenger proof')
    if state.stage == 'ready' then assert(state.passenger:getDoor():isOpen(), 'passenger door closed before widget click')
    elseif state.stage == 'closing' then
     if state.passenger:getDoor():isOpen() or state.player:hasTimedActions() then state.closedSince=nil;state.samples=0;return end
     state.closedSince=state.closedSince or clock();state.samples=state.samples+1
     if clock()-state.closedSince < 750 or state.samples < 15 then return end
     log('PASSENGER_AUTHORITY id='..state.id..' generation='..state.generation..' seat=1 driverOpen=true passengerOpen=false stableMs='..(clock()-state.closedSince)..' samples='..state.samples)
     reply('closed',{seat=1,driverOpen=true,passengerOpen=false,stableMs=clock()-state.closedSince,samples=state.samples})
     state.stage='closed';state.since=clock()
    elseif state.stage == 'closed' then assert(not state.passenger:getDoor():isOpen(), 'authority passenger door reopened before restoration') end
   end
  end)
  if not ok then fail(err) end
 end)
end
return P
