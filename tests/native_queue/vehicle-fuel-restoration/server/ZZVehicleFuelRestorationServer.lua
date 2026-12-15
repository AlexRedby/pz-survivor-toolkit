if not isServer()then return end
local F=require 'QueueVehicleFuelRestoration';local P=require 'QueueEnergyPlacement';local J=require 'QueueHealthEvents';local config=require 'QueueTestSelection'
require 'TimedActions/ISTakeFuel'
local index,state,previous,pending=1,nil,nil,nil
local originalAnimEvent,finishRequest
local function restoreProbe()
 if originalAnimEvent then ISTakeFuel.animEvent=originalAnimEvent;originalAnimEvent=nil end
end
local function raw(name,value)print('[VEHICLE_FUEL_RESTORATION] '..name..' '..J.encode(value))end
local function fail(p,error)restoreProbe();print('[QUEUE_TEST] FAIL vehicle-fuel-restoration server '..tostring(error));sendServerCommand(p,'VehicleFuelRestorationTest','Failed',{error=tostring(error)});pending=nil end
-- Retain the native timed debit and completion. Only shorten the actual server
-- transaction after a real animation update; never call complete() ourselves.
local function residualProbe()
 if not state.ids.residual then return end
 assert(not originalAnimEvent,'residual observer already installed')
 originalAnimEvent=ISTakeFuel.animEvent;finishRequest=nil
 ISTakeFuel.animEvent=function(action,event,parameter)
  local result=originalAnimEvent(action,event,parameter)
  if event~='takeFuel' or finishRequest or action.character~=state.player then return result end
  assert(action.petrolCan and action.petrolCan:getID()==state.ids.canId
   and action.fuelStation==F.deviceObject(state.ids),'residual native authority target differs')
  local progress=action.netAction:getProgress()
  if progress>0.15 then
   assert(progress<0.4,'authority residual probe missed the early native boundary')
   finishRequest={progress=progress,snapshot=assert(F.snapshot(state))}
   raw('FINISH_REQUEST',{case=state.ids.case,observation=finishRequest})
   sendServerCommand(state.player,'VehicleFuelRestorationTest','FinishRequested',finishRequest)
   action.netAction:forceComplete()
  end
  return result
 end
end
Events.OnClientCommand.Add(function(module,command,p,args)
 if module~='VehicleFuelRestorationTest'then return end
 local ok,error=pcall(function()
  assert(p:getUsername()=='client1'and args.case==config.cases[index]and not pending,'actor/order differs');assert(command=='Layout'or command=='Prepare'or command=='Verify','foreign request')
  pending={command=command,player=p,args=args,since=getTimestampMs()};if command=='Prepare'then pending.arrival=P.observeCentered(p,args.layout.placement)end
 end);if not ok then fail(p,error)end
end)
Events.OnTick.Add(function()
 if not pending then return end;local p=pending.player
 local ok,error=pcall(function()
  assert(getTimestampMs()-pending.since<25000,'authority timeout '..pending.command)
  if pending.command=='Layout'then
   -- Retire the verified loadout before the client's next placement round trip.
   if previous then F.dispose(previous);previous=nil end
   local layout=F.layout(p,pending.args.case);if not layout then return end
   raw('LAYOUT',layout);sendServerCommand(p,'VehicleFuelRestorationTest','Layout',layout);pending=nil
  elseif pending.command=='Prepare'then
   assert(not previous and not state,'previous fuel fixture still active')
   local proof=P.poll(pending.arrival);if not proof then return end
   state=F.prepare(p,pending.args.case,pending.args.layout,proof);residualProbe();raw('PREPARED',state.ids);sendServerCommand(p,'VehicleFuelRestorationTest','Prepared',state.ids);pending=nil
  else local final=F.verify(state);if not final then return end;restoreProbe();raw('AUTHORITY',final);sendServerCommand(p,'VehicleFuelRestorationTest','Verified',final);previous=state;state=nil;pending=nil;index=index+1 end
 end);if not ok then fail(p,error)end
end)
