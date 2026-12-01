-- Exercises the installed passenger dashboard through native widget callbacks.
-- Hit testing does not claim physical OS pointer/input coverage.
local P = {}
local active
local module = 'VehicleLightsPassengerTest'
local function receive(source, command, args)
 if source ~= module or not active then return end
 local ok, err = pcall(function()
  assert(args.id == active.vehicle:getId() and args.generation == active.generation, 'passenger acknowledgement identity differs')
  if command == 'failed' then error(args.reason) end
  assert(({seatReady='seatPreparing',ready='preparing',closed='closing',restored='restoring'})[command] == active.stage,
   'unexpected passenger acknowledgement '..tostring(command))
  assert(not active.acks[command], 'duplicate passenger acknowledgement')
  if command == 'closed' then
   assert(args.seat == 1 and args.driverOpen == true and args.passengerOpen == false,
    'authority did not prove occupied front-right close with driver open')
   assert(type(args.stableMs) == 'number' and args.stableMs >= 750 and type(args.samples) == 'number' and args.samples >= 15,
    'authority passenger state did not settle')
  elseif command == 'restored' then
   assert(type(args.driverOpen) == 'boolean' and type(args.passengerOpen) == 'boolean', 'invalid restored door states')
  end
  active.acks[command] = args
 end)
 if not ok then active.failure = tostring(err) end
end
local function hit(panel, button)
 assert(panel:getIsVisible() and UIManager.getUI():contains(panel.javaObject), 'passenger dashboard not managed')
 assert(button:getIsVisible(), 'passenger close widget hidden')
 local x, y, w, h = button:getAbsoluteX(), button:getAbsoluteY(), button:getWidth(), button:getHeight()
 assert(w > 0 and h > 0 and x >= 0 and y >= 0 and x+w <= getCore():getScreenWidth()
  and y+h <= getCore():getScreenHeight(), 'passenger close widget outside viewport')
 assert(button:getX() >= 0 and button:getY() >= 0 and button:getX()+w <= panel:getWidth()
  and button:getY()+h <= panel:getHeight(), 'passenger close widget outside parent hit bounds')
 for _, point in ipairs({{1,1},{w-1,1},{1,h-1},{w-1,h-1},{w/2,h/2}}) do
  assert(panel:isPointOver(x+point[1],y+point[2]) and button:isPointOver(x+point[1],y+point[2]),
   'native passenger widget hit test rejected')
 end
 for _, child in pairs(panel:getChildren()) do
  if child ~= button and child:getIsVisible() then
   assert(not (button:getX() < child:getX()+child:getWidth() and child:getX() < button:getX()+w
    and button:getY() < child:getY()+child:getHeight() and child:getY() < button:getY()+h),
    'passenger widget overlaps visible child')
  end
 end
 local stack, found = UIManager.getUI(), false
 for index = 0, stack:size()-1 do
  local root = stack:get(index)
  if root == panel.javaObject then found = true
  elseif found and root:isVisible() then assert(not root:isPointOver(x+w/2,y+h/2), 'later UI root covers passenger widget') end
 end
 return x,y,w,h
end
function P.start(options)
 assert(not active, 'passenger stage already started')
 assert(isClient(), 'passenger authority proof requires Host')
 local player, vehicle = getPlayer(), assert(options.vehicle)
 local log, clock = options.log or function(text) print('[VEHICLE_LIGHTS] '..text) end, options.clock or getTimestampMs
 local state = {vehicle=vehicle,generation=assert(options.generation),stage='seatPreparing',acks={},since=clock(),draws=0}
 local function queue() return ISTimedActionQueue.getTimedActionQueue(player).queue end
 local function idle() return #queue() == 0 and not player:hasTimedActions() end
 local function send(command) sendClientCommand(module,command,{id=vehicle:getId(),generation=state.generation}) end
 local function seated()
  assert(player:getVehicle() == vehicle and vehicle:getSeat(player) == 1, 'passenger seat changed')
  assert(vehicle:getPassengerDoor(1) == vehicle:getPartById('DoorFrontRight'), 'front passenger door mapping differs')
 end
 local function doors()
  return assert(vehicle:getPartById('DoorFrontLeft'):getDoor()), assert(vehicle:getPartById('DoorFrontRight'):getDoor())
 end
 local function dashboard()
  local panel = assert(YourDashPassengerDashboard and YourDashPassengerDashboard.instances[0], 'installed passenger dashboard missing')
  assert(panel.vehicle == vehicle and panel.character == player, 'passenger dashboard targets another actor/vehicle')
  assert(not panel.__paxRetracted, 'passenger dashboard retracted')
  return panel, assert(panel.pzstCloseDoorButton, 'installed passenger close widget missing')
 end
 local function capture(name)
  if options.capture then options.capture(name) end
  getCore():TakeFullScreenshot('vehicle-lights-'..name..'.png')
 end
 local function poses(open)
  local driver, passenger = doors()
  assert(driver:isOpen() and passenger:isOpen() == open, 'client doors changed during passenger visual proof')
  local left = lightsFixtureDoorPose('DoorFrontLeft')
  local right = lightsFixtureDoorPose('DoorFrontRight')
  state.lastPoses='driverPose='..left..' passengerPose='..right
  local ready = left:find('/settled=true',1,true) and right:find('/settled=true',1,true)
  return ready,left,right
 end
 local function settledPoses(open)
  local ready,left,right = poses(open)
  if not ready then state.poseSince=nil;state.poseSamples=0;return false end
  state.poseSince=state.poseSince or clock();state.poseSamples=(state.poseSamples or 0)+1
  return clock()-state.poseSince >= 750 and state.poseSamples >= 15,left,right
 end
 local function switch(seat)
  local from = vehicle:getSeat(player)
  assert(player:getVehicle() == vehicle and idle() and vehicle:isSeatInstalled(seat)
   and not vehicle:isSeatOccupied(seat) and vehicle:canSwitchSeat(from,seat), 'fixture seat unavailable for native switch')
  -- Match ISSwitchVehicleSeat.perform: keep the actor in this vehicle and send
  -- the dedicated switch packet, rather than racing VehicleExit/VehicleEnter.
  vehicle:switchSeat(player,seat)
  sendSwitchSeat(vehicle,player,from,seat)
  vehicle:playPassengerAnim(seat,'idle')
  triggerEvent('OnSwitchVehicleSeat',player)
  local data = getPlayerData(player:getPlayerNum())
  if data then data.playerInventory:refreshBackpacks();data.lootInventory:refreshBackpacks() end
  if not vehicle:getDriver() then vehicle:onHornStop() end
  assert(player:getVehicle() == vehicle and vehicle:getSeat(player) == seat, 'native fixture seat switch failed')
 end
 assert(vehicle:isDriver(player) and idle(), 'passenger stage requires idle owned driver')
 active = state
 Events.OnServerCommand.Add(receive)
 Events.OnPostUIDraw.Add(function() if state.stage ~= 'complete' then state.draws=state.draws+1 end end)
 send('prepareSeat')
 function state.tick()
  assert(not state.failure, state.failure)
  if state.stage == 'complete' then return true end
  assert(clock()-state.since < 15000, 'passenger stage timeout '..state.stage..' '..(state.lastPoses or ''))
  if state.stage == 'seatPreparing' then
   assert(vehicle:isDriver(player) and idle(), 'driver changed before passenger seat preparation')
   if not state.acks.seatReady or not vehicle:isSeatInstalled(0) or not vehicle:isSeatInstalled(1) then return false end
   assert(not vehicle:isSeatOccupied(1), 'prepared passenger seat occupied')
   switch(1);seated();state.stage='preparing';state.since=clock();send('prepare')
   return false
  end
  seated()
  local driver, passenger = doors()
  if state.stage == 'preparing' then
   if not state.acks.ready or not driver:isOpen() or not passenger:isOpen() then return false end
   -- Server preparation establishes authority state; start the installed Open
   -- model clips on this rendering client, as ISOpenVehicleDoor.start does.
   -- Merely replicating setOpen cannot replace an existing static Closed track.
   vehicle:playPartAnim(vehicle:getPartById('DoorFrontLeft'),'Open')
   vehicle:playPartAnim(vehicle:getPartById('DoorFrontRight'),'Open')
   state.stage='opening';state.since=clock();return false
  elseif state.stage == 'opening' then
   if not settledPoses(true) then return false end
   state.stage='openView';state.since=clock();state.drawAfter=state.draws;return false
  elseif state.stage == 'openView' then
   local ready,left,right = poses(true)
   assert(ready, 'settled open model pose changed')
   if state.draws <= state.drawAfter then return false end
   local panel, button = dashboard()
   if not button.enable or button.tooltip ~= getText('ContextMenu_Close_door') then return false end
   assert(idle(), 'passenger queue not empty before widget click')
   local x,y,w,h = hit(panel,button)
   log('PASSENGER_WIDGET state=open id='..vehicle:getId()..' generation='..state.generation..' seat=1 x='..x..' y='..y..' w='..w..' h='..h)
   log('PASSENGER_WORLD state=open driverPose='..left..' passengerPose='..right)
   capture('passenger_front_right_open')
   button:onMouseDown(w/2,h/2);button:onMouseUp(w/2,h/2)
   local count = 0
   for _, action in ipairs(queue()) do
    assert(action.Type == 'ISCloseVehicleDoor' and action.character == player and action.vehicle == vehicle
     and action.part == vehicle:getPartById('DoorFrontRight'), 'passenger widget queued wrong native action')
    count = count+1
   end
   assert(count == 1, 'passenger widget did not queue exact native close')
   state.stage='closing';state.since=clock();state.poseSince=nil;state.poseSamples=0;send('clicked')
  elseif state.stage == 'closing' then
   assert(driver:isOpen(), 'client driver door changed during passenger close')
   if not state.acks.closed or passenger:isOpen() or not idle() then return false end
   if not settledPoses(false) then return false end
   state.stage='closedView';state.since=clock();state.drawAfter=state.draws;return false
  elseif state.stage == 'closedView' then
   local ready,left,right = poses(false)
   assert(ready and idle(), 'settled closed model/queue changed')
   if state.draws <= state.drawAfter then return false end
   local panel, button = dashboard()
   if button.enable then return false end
   log('PASSENGER_WORLD state=closed driverPose='..left..' passengerPose='..right)
   hit(panel,button);capture('passenger_front_right_closed')
   log('PASSENGER_CLOSED id='..vehicle:getId()..' generation='..state.generation..' seat=1 driverOpen=true passengerOpen=false widget=true queueDrained=true authority=true')
   state.stage='restoring';state.since=clock();send('restore')
  elseif state.stage == 'restoring' then
   local ack = state.acks.restored
   if not ack or driver:isOpen() ~= ack.driverOpen or passenger:isOpen() ~= ack.passengerOpen then return false end
   assert(idle(), 'passenger queue not empty at restoration')
   switch(0)
   assert(vehicle:isDriver(player), 'driver seat restoration failed')
   log('PASSENGER_RESTORED id='..vehicle:getId()..' generation='..state.generation..' seat=0 queueDrained=true')
   state.stage='complete';return true
  end
  return false
 end
 return state
end
return P
