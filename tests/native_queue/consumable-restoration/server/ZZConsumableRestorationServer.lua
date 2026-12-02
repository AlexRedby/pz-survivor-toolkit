if not isServer()then return end
local F=require 'QueueConsumableRestoration'
local P=require 'QueueEnergyPlacement'
local J=require 'QueueHealthEvents'
local config=require 'QueueTestSelection'
local index,state,previous,pending=1,nil,nil,nil
local function raw(name,row)print('[CONSUMABLE_RESTORATION] '..name..' '..J.encode(row))end
local function fail(player,reason)print('[QUEUE_TEST] FAIL consumable-restoration server '..tostring(reason));sendServerCommand(player,'ConsumableRestorationTest','Failed',{error=tostring(reason)});pending=nil end
Events.OnClientCommand.Add(function(module,command,player,args)
 if module~='ConsumableRestorationTest'then return end
 local ok,reason=pcall(function()
  assert(player:getUsername()=='client1'and args.case==config.cases[index]and not pending,'consumable actor/order/request differs')
  if command=='Prepare'then
   assert(not state and args.proof.centered,'consumable authority seed missing client placement')
   pending={command=command,player=player,case=args.case,target=P.target(args.placement),arrival=P.observeCentered(player,args.placement),since=getTimestampMs()}
  else assert((command=='Verify'or command=='ObserveStop')and state and state.player==player,'unexpected consumable request');pending={command=command,player=player,since=getTimestampMs()}end
 end)
 if not ok then fail(player,reason)end
end)
Events.OnTick.Add(function()
 if not pending then return end
 local player=pending.player
 local ok,reason=pcall(function()
  assert(getTimestampMs()-pending.since<25000,'consumable authority timeout '..pending.command)
  if pending.command=='Prepare'then
   local proof=P.poll(pending.arrival);if not proof then return end
   state=F.prepare(player,pending.case,pending.target,proof,previous);previous=nil;raw('PREPARED',state.ids);sendServerCommand(player,'ConsumableRestorationTest','Prepared',state.ids);pending=nil
  else
   if F.stopCase(state.ids.case)and player:hasTimedActions()then return end
   local value=F.stopCase(state.ids.case)and F.observeStopped(state)or F.verify(state)
   if not value then
    if not pending.loggedAt or getTimestampMs()-pending.loggedAt>3000 then pending.loggedAt=getTimestampMs();raw('VERIFY_WAIT',{case=state.ids.case,snapshot=F.snapshot(state)})end
    return
   end
   if pending.command=='ObserveStop'then
    assert(F.stopCase(state.ids.case),'unexpected normal consumable stop observation')
    raw('STOPPED_AUTHORITY',value);sendServerCommand(player,'ConsumableRestorationTest','Stopped',value);pending=nil;return
   end
   raw('AUTHORITY',value);sendServerCommand(player,'ConsumableRestorationTest','Verified',value);previous=state;state=nil;pending=nil;index=index+1
  end
 end)
 if not ok then fail(player,reason)end
end)
