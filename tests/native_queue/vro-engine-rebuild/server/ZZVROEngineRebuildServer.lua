if not isServer()then return end
local F=require 'QueueVROEngineRebuild';local P=require 'QueueEnergyPlacement';local J=require 'QueueHealthEvents';local config=require 'QueueTestSelection'
local index,state,previous,pending=1,nil,nil,nil
Events.OnClientCommand.Add(function(module,command,p,args)
 if module~='VROEngineRebuildTest'then return end
 local ok,err=pcall(function()
  assert(not pending and p:getUsername()=='client1'and args.case==config.cases[index],'rebuild actor/order differs')
  assert(command=='Layout'or command=='Prepare'or command=='Verify','foreign rebuild command')
  pending={player=p,command=command,args=args,since=getTimestampMs()}
  if command=='Prepare'then pending.arrival=P.observeCentered(p,args.layout.placement)end
 end)
 if not ok then print('[VRO_ENGINE_REBUILD] FAIL '..J.encode({error=tostring(err)}));sendServerCommand(p,'VROEngineRebuildTest','Failed',{error=tostring(err)})end
end)
Events.OnTick.Add(function()
 if not pending then return end;local p=pending.player
 local ok,err=pcall(function()
  assert(getTimestampMs()-pending.since<30000,'rebuild authority timeout')
  local command=pending.command
  if command=='Layout'then local layout=F.layout(p,pending.args.case);if not layout then return end
   sendServerCommand(p,'VROEngineRebuildTest','Layout',layout);pending=nil
  elseif command=='Prepare'then local proof=P.poll(pending.arrival);if not proof then return end
   state=F.prepare(p,pending.args.case,pending.args.layout,proof,previous);previous=nil
   print('[VRO_ENGINE_REBUILD] PREPARED '..J.encode(state.ids));sendServerCommand(p,'VROEngineRebuildTest','Prepared',state.ids);pending=nil
  else local result=F.verify(state);if not result then return end
   print('[VRO_ENGINE_REBUILD] AUTHORITY '..J.encode(result));sendServerCommand(p,'VROEngineRebuildTest','Verified',result)
   previous=state;state=nil;pending=nil;index=index+1
  end
 end)
 if not ok then pending=nil;print('[VRO_ENGINE_REBUILD] FAIL '..J.encode({error=tostring(err)}));sendServerCommand(p,'VROEngineRebuildTest','Failed',{error=tostring(err)})end
end)
