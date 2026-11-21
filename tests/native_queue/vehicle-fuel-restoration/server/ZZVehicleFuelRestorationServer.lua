if not isServer()then return end
local F=require 'QueueVehicleFuelRestoration';local P=require 'QueueEnergyPlacement';local J=require 'QueueHealthEvents';local config=require 'QueueTestSelection'
local index,state,previous,pending=1,nil,nil,nil
local function raw(name,value)print('[VEHICLE_FUEL_RESTORATION] '..name..' '..J.encode(value))end
local function fail(p,error)print('[QUEUE_TEST] FAIL vehicle-fuel-restoration server '..tostring(error));sendServerCommand(p,'VehicleFuelRestorationTest','Failed',{error=tostring(error)});pending=nil end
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
  if pending.command=='Layout'then local layout=F.layout(p,pending.args.case);if not layout then return end;raw('LAYOUT',layout);sendServerCommand(p,'VehicleFuelRestorationTest','Layout',layout);pending=nil
  elseif pending.command=='Prepare'then local proof=P.poll(pending.arrival);if not proof then return end
   state=F.prepare(p,pending.args.case,pending.args.layout,proof,previous);previous=nil;raw('PREPARED',state.ids);sendServerCommand(p,'VehicleFuelRestorationTest','Prepared',state.ids);pending=nil
  else local final=F.verify(state);if not final then return end;raw('AUTHORITY',final);sendServerCommand(p,'VehicleFuelRestorationTest','Verified',final);previous=state;state=nil;pending=nil;index=index+1 end
 end);if not ok then fail(p,error)end
end)
