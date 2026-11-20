if not isServer()then return end
local F=require 'QueueRecipeOutputRestoration'
local P=require 'QueueEnergyPlacement'
local J=require 'QueueHealthEvents'
local config=require 'QueueTestSelection'
local index,state,previous,pending=1,nil,nil,nil
local function raw(name,row)print('[RECIPE_OUTPUT_RESTORATION] '..name..' '..J.encode(row))end
local function fail(player,reason)print('[QUEUE_TEST] FAIL recipe-output-restoration server '..tostring(reason));sendServerCommand(player,'RecipeOutputRestorationTest','Failed',{error=tostring(reason)});pending=nil end
Events.OnClientCommand.Add(function(module,command,player,args)
 if module~='RecipeOutputRestorationTest'then return end
 local ok,reason=pcall(function()
  assert(player:getUsername()=='client1'and args.case==config.cases[index]and not pending,'recipe-output actor/order/request differs')
  if command=='Prepare'then
   assert(not state and args.proof.centered,'recipe-output authority seed missing client placement')
   pending={command=command,player=player,case=args.case,target=P.target(args.placement),arrival=P.observeCentered(player,args.placement),since=getTimestampMs()}
  elseif command=='Inject'then
   assert(state and state.player==player,'recipe-output decoy actor differs')
   local row=F.inject(state);raw('INJECTED',{case=state.ids.case,item=row});sendServerCommand(player,'RecipeOutputRestorationTest','Injected',{item=row})
  else assert(command=='Verify'and state and state.player==player,'unexpected recipe-output request');pending={command=command,player=player,since=getTimestampMs()}end
 end)
 if not ok then fail(player,reason)end
end)
Events.OnTick.Add(function()
 if not pending then return end
 local player=pending.player
 local ok,reason=pcall(function()
  assert(getTimestampMs()-pending.since<25000,'recipe-output authority timeout '..pending.command)
  if pending.command=='Prepare'then
   local proof=P.poll(pending.arrival);if not proof then return end
   state=F.prepare(player,pending.case,pending.target,proof,previous);previous=nil;raw('PREPARED',state.ids);sendServerCommand(player,'RecipeOutputRestorationTest','Prepared',state.ids);pending=nil
  else
   local value=F.verify(state)
   if not value then
    if not pending.loggedAt or getTimestampMs()-pending.loggedAt>3000 then pending.loggedAt=getTimestampMs();raw('VERIFY_WAIT',{case=state.ids.case,snapshot=F.snapshot(state)})end
    return
   end
   raw('AUTHORITY',value);sendServerCommand(player,'RecipeOutputRestorationTest','Verified',value);previous=state;state=nil;pending=nil;index=index+1
  end
 end)
 if not ok then fail(player,reason)end
end)
