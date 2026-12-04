if not isServer()then return end
local F=require 'QueueGroomingHeadwear';local P=require 'QueueEnergyPlacement';local J=require 'QueueHealthEvents';local config=require 'QueueTestSelection'
local index,state,previous,pending=1,nil,nil,nil
local function raw(name,value)print('[GROOMING_HEADWEAR] '..name..' '..J.encode(value))end
local function fail(p,error)print('[QUEUE_TEST] FAIL grooming-headwear server '..tostring(error));sendServerCommand(p,'GroomingHeadwearTest','Failed',{error=tostring(error)});pending=nil end
Events.OnClientCommand.Add(function(module,command,p,args)
 if module~='GroomingHeadwearTest'then return end
 local ok,error=pcall(function()
  assert(p:getUsername()=='client1'and args.case==config.cases[index]and not pending,'actor/order differs');assert(command=='Prepare'or command=='Verify','foreign request')
  pending={command=command,player=p,args=args,since=getTimestampMs()};if command=='Prepare'then pending.arrival=P.observeCentered(p,args.placement)end
 end);if not ok then fail(p,error)end
end)
Events.OnTick.Add(function()
 if not pending then return end;local p=pending.player
 local ok,error=pcall(function()
  assert(getTimestampMs()-pending.since<25000,'authority timeout '..pending.command)
  if pending.command=='Prepare'then local proof=P.poll(pending.arrival);if not proof then return end
   state=F.prepare(p,pending.args.case,pending.args.placement,proof,previous);previous=nil;raw('PREPARED',state.ids);sendServerCommand(p,'GroomingHeadwearTest','Prepared',state.ids);pending=nil
  else if p:hasTimedActions()or not p:getCharacterActions():isEmpty()then return end;local final=F.verify(state);if not final then return end;raw('AUTHORITY',final);sendServerCommand(p,'GroomingHeadwearTest','Verified',final);previous=state;state=nil;pending=nil;index=index+1 end
 end);if not ok then fail(p,error)end
end)
