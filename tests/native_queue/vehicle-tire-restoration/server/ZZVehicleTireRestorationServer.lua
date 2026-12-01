if not isServer()then return end
local F=require 'QueueVehicleTireRestoration';local P=require 'QueueEnergyPlacement';local J=require 'QueueHealthEvents';local config=require 'QueueTestSelection'
local index,state,previous,pending=1,nil,nil,nil
local function raw(name,value)print('[VEHICLE_TIRE_RESTORATION] '..name..' '..J.encode(value))end
require 'Vehicles/TimedActions/ISInflateTire'
local stockServerStop=ISInflateTire.serverStop
local stopSource=assert(getFilenameOfClosure(stockServerStop));assert(stopSource:match('ISInflateTire.lua$'),'foreign server tire stop')
ISInflateTire.serverStop=function(action,...)
 local exact=state and state.ids.interrupted and action.character==state.player
  and action.vehicle==F.vehicleFor(state.ids)and action.part==action.vehicle:getPartById(state.ids.part)
  and action.item and action.item:getID()==state.ids.pumpId
 if not exact then return stockServerStop(action,...)end
 local ids=state.ids
 assert(not state.stopObserved,'duplicate exact server tire stop')
 local progress=action.netAction:getProgress()
 local expected=math.floor(action.psiStart+(action.psiTarget-action.psiStart)*progress)
 local result=stockServerStop(action,...)
 local observation={case=ids.case,player=state.player:getOnlineID(),vehicleId=action.vehicle:getId(),part=action.part:getId(),pumpId=action.item:getID(),
  psiStart=action.psiStart,psiTarget=action.psiTarget,progress=progress,expected=expected,pressure=action.part:getContainerContentAmount(),source=stopSource}
 state.stopObserved=observation;raw('NATIVE_STOP',observation);sendServerCommand(state.player,'VehicleTireRestorationTest','Stopped',observation)
 return result
end
local function fail(p,error)print('[QUEUE_TEST] FAIL vehicle-tire-restoration server '..tostring(error));sendServerCommand(p,'VehicleTireRestorationTest','Failed',{error=tostring(error)});pending=nil end
Events.OnClientCommand.Add(function(module,command,p,args)
 if module~='VehicleTireRestorationTest'then return end
 local ok,error=pcall(function()
  assert(p:getUsername()=='client1'and args.case==config.cases[index]and not pending,'actor/order differs');assert(command=='Layout'or command=='Prepare'or command=='Verify','foreign request')
  pending={command=command,player=p,args=args,since=getTimestampMs()};if command=='Prepare'then pending.arrival=P.observeCentered(p,args.layout.placement)end
 end);if not ok then fail(p,error)end
end)
Events.OnTick.Add(function()
 if not pending then return end;local p=pending.player
 local ok,error=pcall(function()
  assert(getTimestampMs()-pending.since<25000,'authority timeout '..pending.command)
  if pending.command=='Layout'then local layout=F.layout(p,pending.args.case);if not layout then return end;raw('LAYOUT',layout);sendServerCommand(p,'VehicleTireRestorationTest','Layout',layout);pending=nil
  elseif pending.command=='Prepare'then local proof=P.poll(pending.arrival);if not proof then return end
   state=F.prepare(p,pending.args.case,pending.args.layout,proof,previous);previous=nil;raw('PREPARED',state.ids);sendServerCommand(p,'VehicleTireRestorationTest','Prepared',state.ids);pending=nil
  else local final=F.verify(state);if not final then return end;raw('AUTHORITY',final);sendServerCommand(p,'VehicleTireRestorationTest','Verified',final);previous=state;state=nil;pending=nil;index=index+1 end
 end);if not ok then fail(p,error)end
end)
