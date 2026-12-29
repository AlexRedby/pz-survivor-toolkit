if not isServer()then return end
local P=require 'QueueEnergyPlacement'
local JSON=require 'QueueHealthEvents'
local config=require 'QueueTestSelection'
local itemFixture=require 'QueueRecoveryItems'
local F=itemFixture.isItemCase(config.cases[1]) and itemFixture or require 'QueueRecovery'
local state,pending;local index=1
local function raw(event,value)print('[QUEUE_RECOVERY] '..event..' '..JSON.encode(value))end
local function fail(player,error)
 pending=nil;print('[QUEUE_TEST] FAIL queue-recovery server '..tostring(error))
 sendServerCommand(player,'QueueRecoveryTest','Failed',{error=tostring(error)})
end
Events.OnClientCommand.Add(function(module,command,player,args)
 if module~='QueueRecoveryTest'then return end
 local ok,error=pcall(function()
  assert(type(args)=='table'and player:getUsername()=='client1'and args.case==config.cases[index],'unexpected recovery actor/case order')
  if command=='Prepare'then
   assert(not state and not pending,'duplicate recovery prepare')
   local target=P.target(args.placement)
   local proof=args.clientPlacement
   assert(type(proof)=='table'and proof.mode=='local'and proof.teleports==1,'missing recovery owning-client placement')
   local requested=P.target(proof.target)
   assert(requested.x==target.x and requested.y==target.y and requested.z==target.z,'recovery client placement target differs')
   pending={command=command,player=player,case=args.case,target=target,arrival=P.observe(player,target),since=getTimestampMs()}
  elseif command=='LoseSheet'then
   assert(state and state.player==player and not pending,'unexpected Sheet loss request')
   raw('AUTHORITY_SHEET_LOST',itemFixture.loseSheet(state,args.boundary))
  else
   assert((command=='Baseline'or command=='Verify')and state and state.player==player and not pending,'unexpected recovery authority request')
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
   state=F.prepare(player,pending.case,config.mode,pending.target,proof)
   raw('PREPARED',state.ids);sendServerCommand(player,'QueueRecoveryTest','Prepared',state.ids);pending=nil
  end)
  if not ok then fail(player,error)end
  return
 end
 local ok,receipt,actual=pcall(function()
  if pending.command=='Baseline' then return F.baseline(state) end
  if F.observedDrink then
   local bottle=state.player:getInventory():getItemById(state.ids.items.drink.id)
   state.drinkDebit=assert(queueRecoveryDrinkReceipt(state.player,bottle),'missing or inconsistent server drink events')
  end
  return F.verify(state)
 end)
 if ok and receipt then
  local command=pending.command
  if state.drinkDebit then raw('DRINK_DEBIT',state.drinkDebit) end
  raw(command=='Baseline'and 'BASELINE'or 'VERIFIED',receipt)
  if state.drinkDebit then receipt={case=state.ids.case,snapshot=receipt,drinkDebit=state.drinkDebit} end
  sendServerCommand(state.player,'QueueRecoveryTest',command=='Baseline'and 'Baselined'or 'Verified',receipt)
  pending=nil
  if command=='Verify'then state=nil;index=index+1 end
 elseif not ok or getTimestampMs()-pending.since>20000 then
  fail(state.player,ok and JSON.encode(actual or F.snapshot(state))or receipt)
 elseif not pending.diagnosed and getTimestampMs()-pending.since>2000 then
  pending.diagnosed=true;raw('AUTHORITY_WAIT',{command=pending.command,actual=actual or F.snapshot(state)})
 end
end)
