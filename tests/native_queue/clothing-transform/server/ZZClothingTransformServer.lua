if not isServer()then return end
local F=require 'QueueClothingTransform';local JSON=require 'QueueHealthEvents';local config=require 'QueueTestSelection'
local state,previous,pending;local index=1
local function raw(marker,value)print('[CLOTHING_TRANSFORM] '..marker..' '..JSON.encode(value))end
local function fail(player,error)pending=nil;print('[QUEUE_TEST] FAIL clothing-transform server '..tostring(error));sendServerCommand(player,'ClothingTransformTest','Failed',{error=tostring(error)})end
Events.OnClientCommand.Add(function(module,command,player,args)
 if module~='ClothingTransformTest'then return end
 local ok,error=pcall(function()
  assert(player:getUsername()=='client1'and args.case==config.cases[index]and not pending,'unexpected transform actor/case/request')
  if command=='Prepare'then
   assert(not state);state=F.prepare(player,args.case,previous);previous=nil
   raw('PREPARED',state.ids);sendServerCommand(player,module,'Prepared',state.ids)
  elseif command=='Verify'then assert(state);pending={since=getTimestampMs(),expected=args.id}
  else error('unknown transform command')end
 end)
 if not ok then fail(player,error)end
end)
Events.OnTick.Add(function()
 if not pending then return end
 local ok,value=pcall(F.snapshot,state.player,state.ids)
 if ok and value and value.id==pending.expected and not state.player:hasTimedActions()then
  raw('VERIFIED',value);sendServerCommand(state.player,'ClothingTransformTest','Verified',value)
  state.resultId=value.id;previous=state;state,pending=nil,nil;index=index+1
 elseif not ok or getTimestampMs()-pending.since>20000 then fail(state.player,ok and 'native authority did not converge'or value)end
end)
