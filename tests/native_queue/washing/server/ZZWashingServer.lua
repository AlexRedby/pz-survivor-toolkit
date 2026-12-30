if not isServer()then return end
local F=require 'QueueWashingFixture'
local JSON=require 'QueueHealthEvents'
local config=require 'QueueTestSelection'
local state,previous,pending;local step=1
local Soap, soapHook, pendingSoap
local function rotateSoap(args)
 local receipt=Soap.change(state,args.stage,args.id)
 print('[WASHING_TEST] BODY_SOAP_CHANGED '..JSON.encode(receipt))
 sendServerCommand(state.player,'WashingTest','BodySoapChanged',receipt)
end
Events.OnClientCommand.Add(function(module,command,player,args)
 if module~='WashingTest'then return end
 local ok,problem=pcall(function()
  assert(player:getUsername()=='client1'and args.case==config.cases[step],'washing actor/order differs')
  if command=='Prepare'then
   assert(not state);player:setGhostMode(true);state=F.prepare(player,args.case,previous);previous=nil
   if config.options and config.options.washing_body_soap_transition then
    assert(args.case=='body-full' and not soapHook and not WMI_WashYourself.serverStart,'unexpected body soap observer')
    Soap=require 'QueueWashingBodySoap';state.ids.bodySoapTransition=true
    soapHook=function(action)
     assert(WMI_WashYourself.serverStart==soapHook,'foreign body soap observer')
     -- Observe the list once. Completion must run with the original WMI class.
     WMI_WashYourself.serverStart=nil
     Soap.observeStart(assert(state),action)
    end
    WMI_WashYourself.serverStart=soapHook
   end
   if F.isDelayedReplica(args.case)then F.armReplica(state)end
   print('[WASHING_TEST] PREPARED '..JSON.encode(state.ids));sendServerCommand(player,module,'Prepared',state.ids)
  else
   assert(state and state.player==player and not pending,'unexpected washing request')
   if command=='ChangeBodySoap'then
    assert(Soap and not pendingSoap and (args.stage=='menu'or args.stage=='running'),'unexpected body soap request')
    if args.stage=='running'and not state.soapBodyAction then pendingSoap=args else rotateSoap(args)end
   elseif command=='RemoveSoap'then
    local receipt=F.removeSoap(state,args.firstId,args.secondId)
    sendServerCommand(player,module,'SoapRemoved',receipt)
   elseif command=='ReleaseReplica'then
    local receipt=F.releaseReplica(state,args.id,args.rivalId,args.reset)
    print('[WASHING_TEST] REPLICA_RELEASED '..JSON.encode(receipt));sendServerCommand(player,module,'ReplicaReleased',receipt)
   elseif command=='LoseDestination'then
    local receipt=F.loseDestination(state,args.id)
    print('[WASHING_TEST] DESTINATION_LOST '..JSON.encode(receipt));sendServerCommand(player,module,'DestinationLost',receipt)
   elseif command=='ChangeAllInventory'then
    local receipt=F.changeAllInventory(state)
    print('[WASHING_TEST] INVENTORY_CHANGED '..JSON.encode(receipt));sendServerCommand(player,module,'AllInventoryChanged',receipt)
   else assert(command=='Verify','unexpected washing request');pending=getTimestampMs()end
  end
 end)
 if not ok then print('[QUEUE_TEST] FAIL washing authority '..tostring(problem));sendServerCommand(player,module,'Failed',{error=tostring(problem)})end
end)
Events.OnTick.Add(function()
 if pendingSoap and state and state.soapBodyAction then
  local args=pendingSoap;pendingSoap=nil
  local ok,problem=pcall(rotateSoap,args)
  if not ok then
   print('[QUEUE_TEST] FAIL washing body soap '..tostring(problem))
   sendServerCommand(state.player,'WashingTest','Failed',{error=tostring(problem)})
  end
 end
 if state and F.isDelayedReplica(state.case)and not state.replicaHeld then
  local ok,held=pcall(F.inspectHeldReplica,state)
  if not ok then print('[QUEUE_TEST] FAIL washing replica '..tostring(held));state=nil;return end
  if held then print('[WASHING_TEST] REPLICA_HELD '..JSON.encode(held));sendServerCommand(state.player,'WashingTest','ReplicaHeld',held)end
 end
 if not pending then return end
 local ok,value,reason=pcall(F.verify,state)
 if ok and value then
  if soapHook then
   assert(state.soapBodyAction and WMI_WashYourself.serverStart==nil,'body soap start did not restore the WMI class')
   soapHook=nil
  end
  print('[WASHING_TEST] VERIFIED '..JSON.encode(value));sendServerCommand(state.player,'WashingTest','Verified',value)
  previous=state;state,pending=nil,nil;step=step+1
 elseif not ok or getTimestampMs()-pending>20000 then print('[QUEUE_TEST] FAIL washing verification '..tostring(ok and reason or value));pending=nil end
end)
