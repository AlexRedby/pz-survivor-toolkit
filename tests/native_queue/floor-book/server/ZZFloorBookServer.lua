if not isServer()then return end
local F=require 'QueueFloorBook';local P=require 'QueueEnergyPlacement';local JSON=require 'QueueHealthEvents';local config=require 'QueueTestSelection'
local state,previous,pending;local index=1
local function raw(marker,row)print('[FLOOR_BOOK] '..marker..' '..JSON.encode(row))end
local function fail(player,error)pending=nil;print('[QUEUE_TEST] FAIL floor-book server '..tostring(error));sendServerCommand(player,'FloorBookTest','Failed',{error=tostring(error)})end
Events.OnClientCommand.Add(function(module,command,player,args)
 if module~='FloorBookTest'then return end
 local ok,error=pcall(function()
  assert(player:getUsername()=='client1'and args.case==config.cases[index]and not pending,'unexpected floor-book actor/case/request')
  if command=='Prepare'then
   assert(not state and args.proof.centered==true,'floor-book placement receipt missing')
   pending={command=command,player=player,target=P.target(args.target),arrival=P.observeCentered(player,P.target(args.target)),since=getTimestampMs()}
  elseif command=='Verify'then assert(state and state.player==player);pending={command=command,player=player,since=getTimestampMs()}
  else error('unexpected floor-book command')end
 end);if not ok then fail(player,error)end
end)
Events.OnTick.Add(function()
 if not pending then return end
 local player=pending.player
 local ok,error=pcall(function()
  assert(getTimestampMs()-pending.since<30000,'floor-book authority deadline '..pending.command)
  if pending.command=='Prepare'then local proof=P.poll(pending.arrival);if not proof then return end
   state=F.prepare(player,config.cases[index],pending.target,proof,previous);previous=nil
   raw('PREPARED',state.ids);sendServerCommand(player,'FloorBookTest','Prepared',state.ids);pending=nil
  else local value=F.verify(state);if not value then return end
   raw('VERIFIED',value);sendServerCommand(player,'FloorBookTest','Verified',value);previous=state;state,pending=nil,nil;index=index+1
  end
 end);if not ok then fail(player,error)end
end)

Events.OnTick.Add(function()
 if not state then return end
 local ok,error=pcall(function()local borrowed=F.observeAuthority(state);if borrowed then raw('BORROWED_AUTHORITY',{case=state.ids.case,observation=borrowed})end end)
 if not ok then fail(state.player,error)end
end)
