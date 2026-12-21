if not isServer()then return end
local P=require 'QueueEnergyPlacement'
local F=require 'QueueWringClothing'
local Diagnostics=require 'QueueWringDiagnostics'
local Cleanup=require 'QueueWringCleanup'
local token=assert(require('QueuePreflightConfig').token)
local JSON=require 'QueueHealthEvents'
local config=require 'QueueTestSelection'
local state,pending,failed;local index=1
local function raw(event,value)print('[WRING_CLOTHING] '..event..' '..JSON.encode(value))end
local function reply(player,command,value)
 sendServerCommand(player,'WringClothingTest',command,{token=token,ordinal=index,case=config.cases[index],value=value})
end
local function fail(player,error)
 if failed then return end
 pending=nil;failed=true
 print('[QUEUE_TEST] FAIL wring-clothing server '..tostring(error))
 reply(player,'Failed',tostring(error))
end
Events.OnClothingUpdated.Add(function(player)
 if failed or not state or state.disposing or not F.observesClothing(state.ids) or player~=state.player then return end
 local ok,error=pcall(F.clothingTransition,state);if not ok then fail(player,error)end
end)
Events.OnClientCommand.Add(function(module,command,player,args)
 if failed or module~='WringClothingTest'then return end
 local ok,error=pcall(function()
  assert(player:getUsername()=='client1'and config.cases[index]and args.case==config.cases[index]
   and args.token==token and args.ordinal==index,'unexpected wring actor, run or case order')
  if state and state.verified then assert(command=='Cleanup','verified case must clean up before advancing')end
  if command=='Prepare'then
   assert(not state and not pending,'duplicate wring prepare')
   local target=P.target(args.placement)
   assert(type(args.clientPlacement)=='table'and args.clientPlacement.mode=='local'and args.clientPlacement.centered==true and args.clientPlacement.centers==1,'wring local placement proof missing')
   pending={command=command,player=player,target=target,case=args.case,arrival=P.observeCentered(player,target),since=getTimestampMs()}
  elseif command=='SourceLost'then
   assert(state and state.player==player and not pending and state.ids.returnControl=='unavailable','unexpected source intervention')
   local receipt=F.sourceLost(state);raw('SOURCE_LOST',receipt);reply(player,'SourceLost',receipt)
  elseif command=='CapacityLost'then
   assert(state and state.player==player and not pending and state.ids.returnControl=='full','unexpected capacity intervention')
   local receipt=F.capacityLost(state);raw('CAPACITY_LOST',receipt);reply(player,'CapacityLost',receipt)
  else
   assert(state and state.player==player and not pending,'unexpected wring authority request')
   assert(command=='Cleanup'and state.verified or command=='Verify'or command=='WearBaseline'and state.ids.nativeWearSetup,
    'unexpected wring authority command')
   pending={command=command,since=getTimestampMs()}
  end
 end)
 if not ok then fail(player,error)end
end)
Events.OnTick.Add(function()
 if not pending then return end
 if pending.command=='Prepare'then
  local player=pending.player
  local ok,error=pcall(function()
   local proof=P.poll(pending.arrival);if not proof then return end
   assert(P.atCentered(player,pending.target),'wring replica left settled placement')
   state=F.prepare(player,pending.case,config.mode,pending.target,proof,config.options and config.options.profile_capacity,index)
   raw('PREPARED',state.ids);reply(player,'Prepared',state.ids);pending=nil
  end)
  if not ok then fail(player,error)end
 elseif pending.command=='Cleanup'then
  local ok,receipt=pcall(Cleanup.dispose,state,index)
  if not ok then fail(state.player,receipt);return end
  if receipt.profile then raw('PROFILE_CLEANED',receipt.profile)end
  raw('CLEANED',receipt);reply(state.player,'Cleaned',receipt)
  pending=nil;state=nil;index=index+1
 else
  local baseline=pending.command=='WearBaseline'
  local ok,receipt=pcall(baseline and F.wearBaseline or F.verify,state)
  if ok and receipt then
   raw(baseline and'WEAR_BASELINE'or'VERIFIED',receipt)
   reply(state.player,baseline and'WearBaselined'or'Verified',receipt)
   pending=nil
   if not baseline then state.verified=true end
  elseif not ok or getTimestampMs()-pending.since>20000 then
   fail(state.player,ok and JSON.encode(Diagnostics.capture(state.player,state.ids,state))or receipt)
  elseif not pending.diagnosed and getTimestampMs()-pending.since>2000 then
   pending.diagnosed=true;raw('AUTHORITY_WAIT',{command=pending.command,state=Diagnostics.capture(state.player,state.ids,state)})
  end
 end
end)
