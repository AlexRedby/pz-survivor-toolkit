if not isServer()then return end
local F=require 'QueueWorldScrap';local P=require 'QueueEnergyPlacement';local J=require 'QueueHealthEvents';local c=require 'QueueTestSelection'
local index,state,previous,pending=1,nil,nil,nil
local function raw(n,v)print('[WORLD_SCRAP] '..n..' '..J.encode(v))end
local function fail(p,e)print('[QUEUE_TEST] FAIL world-scrap server '..tostring(e));sendServerCommand(p,'WorldScrapTest','Failed',{error=tostring(e)});pending=nil end
Events.OnClientCommand.Add(function(m,command,p,args)
 if m~='WorldScrapTest'then return end
 local ok,e=pcall(function()
  assert(p:getUsername()=='client1'and args.case==c.cases[index]and not pending,'actor/order differs')
  assert(command=='Prepare'or command=='Verify'or command=='Confirm','foreign request')
  pending={command=command,player=p,args=args,since=getTimestampMs()}
  if command=='Prepare'then pending.arrival=P.observeCentered(p,args.placement)end
 end);if not ok then fail(p,e)end
end)
Events.OnTick.Add(function()
 if not pending then return end;local p=pending.player
 local ok,e=pcall(function()
  assert(getTimestampMs()-pending.since<25000,'authority timeout '..pending.command)
  if pending.command=='Prepare'then local proof=P.poll(pending.arrival);if not proof then return end
   state=F.prepare(p,pending.args.case,pending.args.placement,proof,previous);previous=nil;if state.ids.metal then raw('SEEDED',state.ids);sendServerCommand(p,'WorldScrapTest','Seeded',state.ids)else raw('PREPARED',state.ids);sendServerCommand(p,'WorldScrapTest','Prepared',state.ids)end;pending=nil
  elseif pending.command=='Confirm'then
   local current=F.snapshot(state);local hat=F.find(p,state.ids.oldHatId)
   if not current or not hat or not p:isEquippedClothing(hat)then
    if not pending.diagnostic or getTimestampMs()-pending.diagnostic>5000 then raw('BASELINE_WAIT',F.diagnose(p,state.ids));pending.diagnostic=getTimestampMs()end;return
   end
   local baseline=state.ids.baseline;for _,row in ipairs(baseline.items)do if row.id==state.ids.oldHatId then row.worn=true end end
   if not F.same(current,baseline)then
    raw('BASELINE_MISMATCH',{case=state.ids.case,expected=baseline,current=current})
    error('owner native wear changed unrelated seed state')
   end
   raw('PREPARED',state.ids);raw('BASELINE_CONFIRMED',{case=state.ids.case,snapshot=current})
   sendServerCommand(p,'WorldScrapTest','Prepared',state.ids);sendServerCommand(p,'WorldScrapTest','BaselineConfirmed',{case=state.ids.case});pending=nil
  else local final=F.verify(state);if not final then return end
   raw('AUTHORITY',final);sendServerCommand(p,'WorldScrapTest','Verified',final);previous=state;state=nil;pending=nil;index=index+1
  end
 end);if not ok then fail(p,e)end
end)
