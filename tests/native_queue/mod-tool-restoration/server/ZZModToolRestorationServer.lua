if require('QueueTestSelection').cases[1]=='animal-milk-peers' then require 'QueueAnimalMilkPeerServer';return end
if not isServer()then return end
local F=require 'QueueModToolRestoration'
local P=require 'QueueEnergyPlacement'
local J=require 'QueueHealthEvents'
local config=require 'QueueTestSelection'
if config.cases[1]=='animal-care-peers' then require 'QueueAnimalPeerServer';return end
local Compost=require 'QueueCompostAcceptanceServer'
local index,state,previous,pending=1,nil,nil,nil
local statDelay
local function raw(name,row)print('[MOD_TOOL_RESTORATION] '..name..' '..J.encode(row))end
local function fail(player,reason)
 Compost.cleanup()
 if statDelay then
  sendItemStats=statDelay.original
  if statDelay.held and not statDelay.released then statDelay.original(statDelay.item)end
  statDelay=nil
 end
 print('[QUEUE_TEST] FAIL mod-tool-restoration server '..tostring(reason));sendServerCommand(player,'ModToolRestorationTest','Failed',{error=tostring(reason)});pending=nil end
local function installStatDelay()
 if state.ids.case~='medical-disinfect'then return end
 assert(not statDelay,'duplicate medical stat intervention')
 local item=assert(F.find(state.player,state.ids.inputId));local original=sendItemStats
 local wrapper
 statDelay={player=state.player,item=item,original=original}
 wrapper=function(selected,...)
  if selected~=item then return original(selected,...)end
  assert(not statDelay.held,'native medical debit sent repeatedly')
  assert(math.abs(item:getFluidContainer():getAmount()-.15)<.0001,'held send did not follow native paid fluid debit')
  assert(item:getContainer()==state.player:getInventory(),'held medical debit item not in root inventory')
  statDelay.held={case=state.ids.case,inputId=item:getID(),amount=item:getFluidContainer():getAmount(),capturedAt=getTimestampMs(),container='root',nativeCompleteSource=getFilenameOfClosure(ISDisinfect.complete)}
  raw('STAT_HELD',statDelay.held);sendServerCommand(state.player,'ModToolRestorationTest','StatsHeld',statDelay.held)
 end
 statDelay.wrapper=wrapper;sendItemStats=wrapper
end
local function pollStatDelay()
 if not statDelay or not statDelay.held or statDelay.released then return end
 assert(sendItemStats==statDelay.wrapper,'foreign item-stat interception changed')
 assert(getTimestampMs()-statDelay.held.capturedAt<25000,'medical inventory delay observer timeout')
 if not statDelay.observed or getTimestampMs()-statDelay.held.capturedAt<1000 then return end
 local item=statDelay.item
 assert(item==F.find(statDelay.player,statDelay.held.inputId)and item:getContainer()==statDelay.player:getInventory()and math.abs(item:getFluidContainer():getAmount()-.15)<.0001,'held authoritative debit changed')
 sendItemStats=statDelay.original;sendItemStats(item);statDelay.released=true
 local row={case=statDelay.held.case,inputId=item:getID(),amount=item:getFluidContainer():getAmount(),releasedAt=getTimestampMs(),capturedAt=statDelay.held.capturedAt,bindingRestored=sendItemStats==statDelay.original,observed=statDelay.observed}
 raw('STAT_RELEASED',row);sendServerCommand(statDelay.player,'ModToolRestorationTest','StatsReleased',row)
end
Events.OnClientCommand.Add(function(module,command,player,args)
 if module~='ModToolRestorationTest'then return end
 local ok,reason=pcall(function()
  if command=='CompostObserved'then Compost.observe(player,args);return end
  if command=='MoveAcceptedMeal'then
   assert(state and state.player==player and args.case==state.ids.case and not pending)
   require('QueueCarriedFeed').moveMeal(state)
   return
  end
  if command=='RemoveRepairStorage'then
   assert(state and state.player==player and state.ids.case=='repair-world-removed'
    and args.case==state.ids.case and not pending and not state.removedRepairStorage,'unexpected repair crate removal')
   local before=assert(F.snapshot(state))
   assert(before.worldPresent and before.target.container=='root'
    and before.target.condition==state.ids.baseline.target.condition and before.target.repairs==0,
    'repair crate removal did not follow pickup and precede repair')
   assert(F.module(state.ids.case).removeStorage(state),'authority did not remove the empty repair crate')
   state.removedRepairStorage=true
   return
  end
  if command=='StatsObserved'then
   assert(state and state.player==player and statDelay and statDelay.held and not statDelay.observed and args.case==state.ids.case and args.inputId==state.ids.inputId and math.abs(args.amount-.3)<.0001 and args.container=='root'and args.tailStarted==false,'medical pending native debit observation differs')
   statDelay.observed=args;return
  end
  assert(player:getUsername()=='client1'and args.case==config.cases[index]and not pending,'mod tool actor/order/request differs')
  if command=='DenyReturn'then
   assert(state and state.player==player and args.case==state.ids.case and require('QueueFirearmRestoration').refused(args.case)
    and args.gun==state.ids.gunId and not state.lostCapacity,'unexpected firearm capacity change')
   local root=player:getInventory()
   local source=assert(root:getItemById(state.ids.bagId)):getItemContainer()
   local gun=assert(root:getItemById(args.gun))
   assert(source:hasRoomFor(player,gun),'initial shotgun return unavailable')
   state.lostCapacity=source:getCapacity()
   source:setCapacity(0)
   local denied={case=args.case,item=gun:getID(),bag=state.ids.bagId,before=state.lostCapacity,
    after=source:getCapacity(),denied=not source:hasRoomFor(player,gun)}
   assert(denied.denied,'server still has room for shotgun')
   raw('DENIED',denied)
   sendServerCommand(player,module,'DeniedReturn',denied)
   return
  end
  if command=='ReleaseGear'then
   local gear=previous and F.releaseGear(previous.ids)
   assert(not state and gear and previous.player==player and gear[1]==args.itemId,'unexpected previous gear cleanup')
   F.module(previous.ids.case).dispose(previous)
   previous=nil
   return
  end
  if command=='Prepare'then
   assert(not state and args.proof.centered,'mod tool authority seed missing client placement')
   pending={command=command,player=player,case=args.case,target=P.target(args.placement),arrival=P.observeCentered(player,args.placement),since=getTimestampMs()}
  else
   assert(command=='Verify'and state and state.player==player,'unexpected mod tool request')
   if string.sub(state.ids.case,1,6)=='towel-'then assert(args.towelTerminal,'drying Verify lacks its chosen native terminal')end
   if args.towelTerminal then
    local module=F.module(state.ids.case);assert(module.acceptTerminal,'non-field Verify carried a drying terminal')
    module.acceptTerminal(state,args.towelTerminal)
   end
   pending={command=command,player=player,since=getTimestampMs()}
  end
 end)
 if not ok then fail(player,reason)end
end)
local function groupedSnapshots()
 if not state or not require('QueueFirearmRestoration').grouped(state.ids.case)then return end
 state.groupedPaid=state.groupedPaid or{}
 local ordinal=#state.groupedPaid+1;if ordinal>3 then return end
 local snapshot=require('QueueFirearmRestoration').groupedPaid(state,ordinal);if not snapshot then return end
 local row={case=state.ids.case,ordinal=ordinal,at=getTimestampMs(),authority=true,snapshot=snapshot}
 state.groupedPaid[ordinal]=row;raw('GROUPED_PAID',row);sendServerCommand(state.player,'ModToolRestorationTest','GroupedPaid',row)
end
Events.OnTick.Add(function()
 local compostOK,compostError=pcall(Compost.poll,raw)
 if not compostOK then if state then fail(state.player,compostError)end;return end
 if state and state.pollBloodDrain then
  local ok,reason=pcall(state.pollBloodDrain,state)
  if not ok then state.pollBloodDrain=nil;fail(state.player,reason);return end
 end
 if state then local ok,reason=pcall(groupedSnapshots);if not ok then fail(state.player,reason);return end end
 if statDelay and not statDelay.released then local ok,reason=pcall(pollStatDelay);if not ok then fail(statDelay.player,reason);return end end
 if not pending then return end
 local player=pending.player
 local ok,reason=pcall(function()
  assert(getTimestampMs()-pending.since<25000,'mod tool authority timeout '..pending.command)
  if pending.command=='Prepare'then
   local proof=P.poll(pending.arrival);if not proof then return end
   state=F.prepare(player,pending.case,pending.target,proof,previous);previous=nil;installStatDelay();Compost.install(state,config,raw);raw('PREPARED',state.ids);sendServerCommand(player,'ModToolRestorationTest','Prepared',state.ids);pending=nil
  else
   local value=F.verify(state)
   if not value then
    if not pending.loggedAt or getTimestampMs()-pending.loggedAt>3000 then pending.loggedAt=getTimestampMs();raw('VERIFY_WAIT',{case=state.ids.case,snapshot=F.snapshot(state)})end
    return
   end
   if state.lostCapacity then
    player:getInventory():getItemById(state.ids.bagId):getItemContainer():setCapacity(state.lostCapacity)
   end
   raw('AUTHORITY',value)
   local firearmXP=require('QueueFirearmRestoration').chamberReward(state)
   if firearmXP then raw('CHAMBER_XP',firearmXP)end
   sendServerCommand(player,'ModToolRestorationTest','Verified',value);previous=state;state=nil;pending=nil;index=index+1
  end
 end)
 if not ok then fail(player,reason)end
end)
