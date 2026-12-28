if not isServer() or require('QueueTestSelection').cases[1]~='world-food-replacement' then return end
local F=require 'QueueFoodReplacementFixture'
local P=require 'QueueEnergyPlacement'
local state,pending,stage=nil,nil,'Prepare'
local nextStage={Prepare='Arm',Arm='Pickup',Pickup='Verify',Verify='Cleanup',Cleanup='Complete'}
local function fail(player,problem)
 F.emit('FAIL',{error=tostring(problem),stage=stage})
 pending=nil;stage='Failed'
 sendServerCommand(player,F.module,'Failed',{error=tostring(problem)})
end
Events.OnClientCommand.Add(function(module,command,player,args)
 if module~=F.module then return end
 local ok,problem=pcall(function()
  assert(player:getUsername()=='client1' and type(args)=='table' and args.case==F.case
    and command==stage and not pending and (not state or state.player==player),'wrong food replacement episode')
  pending={player=player,since=getTimestampMs()}
  if command=='Prepare' then pending.arrival=P.observe(player,P.target(args.origin)) end
 end)
 if not ok then fail(player,problem) end
end)
Events.OnTick.Add(function()
 if not pending then return end
 local player=pending.player
 local ok,problem=pcall(function()
  assert(getTimestampMs()-pending.since<120000,'authority timeout '..stage)
  local value
  if stage=='Prepare' then
   local proof=P.poll(pending.arrival);if not proof then return end
   state=F.prepare(player,proof.target,proof);value=state.ids
  elseif stage=='Arm' then value=F.arm(state)
  elseif stage=='Pickup' then value=F.pickup(state)
  elseif stage=='Verify' then value=F.verify(state)
  elseif stage=='Cleanup' then value=F.cleanup(state) end
  if not value then return end
  local reply=stage
  F.emit(reply:upper(),{value=value})
  stage=nextStage[reply];pending=nil
  sendServerCommand(player,F.module,reply,{value=value})
  if stage=='Complete' then F.complete() end
 end)
 if not ok then fail(player,problem) end
end)
