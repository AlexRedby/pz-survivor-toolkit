require 'TimedActions/ISLightActions'
require 'TimedActions/ISReadABook'
local F=require 'QueueFireLamp';local P=require 'QueueEnergyPlacement';local J=require 'QueueHealthEvents'
local T=PZSurvivorToolkit;local config=require 'QueueTestSelection'
local C,s={},nil
local function raw(name,value)print('[FIRE_TEST] '..name..' '..J.encode(value))end
local function q(p)return ISTimedActionQueue.getTimedActionQueue(p)end
local function phase(value)s.phase=value;s.since=getTimestampMs()end
local function send(command)
 local args={case=s.case,trial=1,target=s.placement,clientPlacement=s.proof}
 if isClient()then sendClientCommand('FireQueueTest',command,args)
 elseif command=='Prepare'then s.ids=F.prepare(getPlayer(),s.case,s.placement,s.proof,1)
 else local result,reason=F.verify(getPlayer(),s.case);assert(result,reason);s.receipt=result end
end
function C.response(command,value)
 assert(s and value.ok~=false,value.error);assert(value.case==s.case and value.trial==1,'lamp response identity differs')
 if command=='Prepared'then s.ids=value elseif command=='Verified'then s.receipt=value else error('unexpected lamp response')end
end
local function effect(p)
 local value=assert(F.snapshot(p,s.ids));local spec=F.cases[s.case]
 if spec.battery then return value end
 assert(value.lamp.useBattery and value.resources[3].count==0,'lamp returned before exact conversion and scrap debit')
 return value
end
local function settled(p,body)
 if isClient()then
  -- Keep the completion evidence observed before the next stock menu resets the queue epoch.
  if not s.completions[body]then
   local ack=assert(s.acks[body],'native lamp Started receipt absent')
   assert(T.ActionQueueAcknowledgements.observe(body,ack)=='completed','native lamp authority completion absent')
   assert(not p:getCharacterActions():contains(ack.native),'native lamp body remains before return/reader')
   s.completions[body]={transaction=ack.transaction,kind=ack.kind,token=ack.token,completed=true,nativeRemoved=true}
  end
 else
  assert(s.performed[body]and s.completed[body],'native local lamp completion absent')
 end
 return effect(p)
end
assert(T.ActionQueueLifecycle.registerObserver('fire-lamp-fixture',{
 begin=function(a,b)return s and s.bodies[a]end,
 finish=function(a,b,ok)
  if not s or not s.bodies[a]then return end
  s.boundaries[#s.boundaries+1]={mode=a.mode,phase=b,succeeded=ok==true}
  if b=='perform'and ok then s.performed[a]=true
  elseif b=='complete'and ok then s.completed[a]=true;s.effects[a]=F.snapshot(a.character,s.ids)end
 end
}))
local function queueReader(p,queue)
 local ids=s.ids
 ISInventoryPaneContextMenu.readItem(assert(p:getInventory():getItemById(ids.book)),p:getPlayerNum())
 for _,a in ipairs(queue.queue)do if a.Type=='ISReadABook'and a.item:getID()==ids.book then s.tail=a end end
 assert(s.tail and s.tail.minutesPerPage==2.0 and s.tail.maxTime>1,'independent native lamp reader missing')
 if ids.editor then assert(s.tail.toolkitQueueOperation~=s.order[1].toolkitQueueOperation,'lamp reader shares conversion owner')end
end
local function admit(p,removeBattery)
 local ids=s.ids;local spec=F.cases[s.case];local lamp=assert(F.lamp(ids));local queue=q(p)
 local prior={};for _,a in ipairs(queue.queue)do prior[a]=true end
 if spec.battery then
  local battery=not removeBattery and assert(p:getInventory():getItemById(ids.battery))or nil
  ISWorldObjectContextMenu.onLightBattery({},lamp,p:getPlayerNum(),removeBattery==true,battery)
 else ISWorldObjectContextMenu.onLightModify({},lamp,p:getPlayerNum())end
 for _,a in ipairs(queue.queue)do if not prior[a]then
  if a.Type=='ISLightActions'then
   assert(a.character==p and a.lightswitch==lamp and a:getDuration()==ids.nativeDuration,'native lamp body binding differs')
   s.bodies[a]=true;s.order[#s.order+1]=a
  elseif a.Type=='ISInventoryTransferAction'then
   s.transfers[#s.transfers+1]=a
  elseif a.Type=='ISEquipWeaponAction'then s.equips[#s.equips+1]=a
  else assert(a.Type~='ISWalkToTimedAction'and a.Type~='ISPathFindAction','adjacent native lamp produced movement')end
 end end
 assert(#s.order==(removeBattery and 2 or 1),'native lamp body count differs')
 if spec.battery then
  if removeBattery then
   assert(s.order[2].mode=='RemoveBattery'and not s.order[2].item,'native remove battery callback differs')
  else
   assert(s.order[1].mode=='AddBattery'and s.order[1].item:getID()==ids.battery,'native add battery callback differs')
  end
  assert(#s.equips==0 and #s.transfers==1,'battery control unexpectedly prepared equipment')
  -- The second stock menu call waits for the battery to be installed and replicated.
  if not removeBattery or isClient() then return end
 else
  assert(s.order[1].mode=='ModifyLamp'and s.order[1].item:getID()==ids.scrap,'native conversion callback differs')
  assert(#s.equips==2 and #s.transfers==2,'native lamp backpack preparations differ')
  assert(s.equips[1].item:getID()==ids.driver and s.equips[1].primary==true
   and s.equips[2].item:getID()==ids.scrap and s.equips[2].primary==false,'native lamp equipment order differs')
 end
 queueReader(p,queue)
end
function C.tick(p,case)
 if not s then s={case=case,phase='prepare',since=getTimestampMs(),bodies={},order={},boundaries={},performed={},completed={},effects={},
  acks={},completions={},transfers={},equips={},progress={},pickupProgress={},equipProgress={},restores={},returns={}}end
 assert(s.case==case and getTimestampMs()-s.since<180000,'lamp phase deadline '..s.phase)
 local spec=F.cases[case]
 if s.phase=='prepare'then
  assert(config.mode=='toolkit'and not P4TidyUpMeister and not getActivatedMods():contains('P4TidyUpMeister'),'lamp requires Toolkit without P4')
  assert(not p:isTimedActionInstant(),'native lamp duration required')
  p:setGodMod(true);p:setGhostMode(true);p:setAutoDrink(false);getCore():setOptionAutoDrink(false)
  s.placement=s.placement or P.choose(p);s.placing=s.placing or P.beginCentered(p,s.placement);s.proof=P.poll(s.placing);if not s.proof then return end
  raw('CLIENT_PLACEMENT',{case=case,trial=1,actor='client1',target=s.placement,proof=s.proof});send('Prepare');phase('ready');return
 end
 if s.phase=='ready'then
  if not s.ids then return end
  local current=F.snapshot(p,s.ids)
  if isClient()and not s.loadoutReady and current and F.same(current.resources,s.ids.baseline.resources)
   and F.same(current.lamp,s.ids.baseline.lamp)then F.initializeLoadout(p,s.ids);s.loadoutReady=true;return end
  if not F.same(current,s.ids.baseline)then assert(getTimestampMs()-s.since<20000,'lamp baseline not replicated '..J.encode(current));return end
  assert(P.atCentered(p,s.placement),'lamp player left centered placement')
  local options=PZAPI.ModOptions:getOptions('PZSurvivorToolkit');options:getOption('ActionQueue'):setValue(s.ids.editor)
  local old=options:getOption('ForceReequip');if old then old:setValue(false)end
  p:getModData().P4TidyUpMeister={doNotReequip=false}
  assert(T.Settings.actionQueue()==s.ids.editor and T.Settings.automaticRestoration(p),'lamp settings differ')
  s.before=current;raw('ADMITTED',{case=case,trial=1,actor='client1'});admit(p);phase('running');return
 end
 if s.phase=='running'then
  local ids=s.ids;local queue=q(p);local current=queue.current
  for _,a in ipairs(s.order)do if isClient()and not s.acks[a]then s.acks[a]=T.ActionQueueAcknowledgements.capture(a)end end
  if current and current.action and current:isStarted()and current:getJobDelta()>0 then
   for _,a in ipairs(s.transfers)do if current==a then
    assert(a.srcContainer==assert(p:getInventory():getItemById(ids.bag)):getItemContainer()and a.destContainer==p:getInventory(),'lamp borrowed pickup binding changed')
    s.pickupProgress[a]=true
   end end
   for _,a in ipairs(s.equips)do if current==a then s.equipProgress[a]=true end end
   if s.bodies[current]then
    -- The base game adjusts maxTime when starting the action (e.g. body temperature).
    -- Admission already verified this mode's unadjusted native duration.
    s.progress[current]=true;assert(current.maxTime>1,'lamp body became instant')
    if not spec.battery then
     assert(p:getPrimaryHandItem()and p:getPrimaryHandItem():getID()==ids.driver
      and p:getSecondaryHandItem()and p:getSecondaryHandItem():getID()==ids.scrap,'lamp exact prepared grip differs')
     if spec.stop and not s.stopDelta then
      s.stopDelta=current:getJobDelta();s.stopSnapshot=assert(F.snapshot(p,ids))
      assert(s.stopDelta<.15 and not s.stopSnapshot.lamp.useBattery and s.stopSnapshot.resources[3].count==1,'lamp stop missed pre-effect boundary')
      current:forceStop();return
     end
    end
   elseif current.Type=='ISEquipWeaponAction'and current.item and(current.item:getID()==ids.oldPrimary or current.item:getID()==ids.oldSecondary)then
    assert(not spec.stop and not spec.battery,'lamp queued unearned hand return');settled(p,s.order[1]);s.restores[current]=true
    assert(not s.tail:isStarted(),'lamp restored grip after reader')
   elseif current.Type=='ISInventoryTransferAction'and current.item and current.item:getID()==ids.driver
    and current.srcContainer==p:getInventory()then
    assert(not spec.stop and not spec.battery,'lamp queued unearned driver return');settled(p,s.order[1]);s.returns[current]=true
    assert(current.destContainer==assert(p:getInventory():getItemById(ids.bag)):getItemContainer()and not s.tail:isStarted(),'lamp driver returned to wrong source or after reader')
   end
   if current==s.tail then
    assert(not spec.stop,'lamp forceStop advanced independent reader')
    for _,a in ipairs(s.order)do settled(p,a)end
    s.tailProgress=true;s.tailSnapshot=s.tailSnapshot or assert(F.snapshot(p,ids))
    local expected=F.expected(ids,'tail');if spec.battery then expected.outputs=s.tailSnapshot.outputs end
    assert(F.same(s.tailSnapshot,expected),'native reader preceded exact lamp settlement '..J.encode(s.tailSnapshot))
   end
  end
  if #queue.queue>0 or p:hasTimedActions()then s.quiet=nil;return end
  s.quiet=s.quiet or getTimestampMs();if getTimestampMs()-s.quiet<500 then return end
  if spec.battery and #s.order==1 then
   local inserted=settled(p,s.order[1])
   assert(inserted.lamp.hasBattery and inserted.lamp.power==ids.installedPower and inserted.resources[2].count==0
    and inserted.primary==ids.oldPrimary and inserted.secondary==ids.oldSecondary,'native battery input was not installed exactly')
   admit(p,true);s.quiet=nil;return
  end
  if spec.battery and isClient() and not s.tail then
   local body=s.order[2]
   local ack=assert(s.acks[body],'native battery removal Started receipt absent')
   local removed=assert(F.snapshot(p,ids))
   if T.ActionQueueAcknowledgements.observe(body,ack)~='completed' or removed.lamp.hasBattery or #removed.outputs~=1 then
    assert(getTimestampMs()-s.quiet<8000,'native battery output or completion did not replicate')
    return
   end
   settled(p,body);queueReader(p,queue);s.quiet=nil;return
  end
  assert(s.progress[s.order[1]]and(spec.stop or s.tailProgress),'native lamp body/reader progress missing')
  for _,a in ipairs(s.transfers)do assert(s.pickupProgress[a],'lamp pickup native progress absent')end
  for _,a in ipairs(s.equips)do assert(s.equipProgress[a],'lamp equipment native progress absent')end
  s.after=assert(F.snapshot(p,ids));send('Verify');phase('receipt');return
 end
 if s.phase=='receipt'then
  if not s.receipt then return end
  assert(F.same(s.receipt.before,s.before)and F.same(s.receipt.after,s.after),'client/authority lamp snapshots differ')
  local function number(values)local n=0;for _ in pairs(values)do n=n+1 end;return n end
  local profiles={}
  for _,a in ipairs(s.order)do profiles[#profiles+1]={mode=a.mode,input=a.item and a.item:getID()or false,
   progress=s.progress[a]==true,authorityCompletion=s.completions[a]or false,bodyEffect=s.effects[a]or false}end
  local restores,returns=number(s.restores),number(s.returns)
  assert(restores==((spec.stop or spec.battery)and 0 or 2)and returns==((spec.stop or spec.battery)and 0 or 1),'lamp exact cleanup action counts differ')
  raw('LAMP_DIAG',{case=case,trial=1,restoreCount=restores,returnCount=returns})
  local result={event='case',id=case,trial=1,status='passed',actionType='ISLightActions',nativeDuration=s.ids.nativeDuration,
   editor=s.ids.editor,menu=true,noWalk=true,noP4=true,before=s.before,after=s.after,tailSnapshot=s.tailSnapshot or false,
   tailProgress=s.tailProgress==true,stopDelta=s.stopDelta or false,stopSnapshot=s.stopSnapshot or false,
   pickupCount=number(s.pickupProgress),equipCount=number(s.equipProgress),restoreCount=restores,returnCount=returns,
   cleanupBeforeTail=not spec.stop and not spec.battery,profiles=profiles,boundaries=s.boundaries,authorityVerified=true}
  PZAPI.ModOptions:getOptions('PZSurvivorToolkit'):getOption('ActionQueue'):setValue(true)
  s=nil;return result
 end
end
return C
