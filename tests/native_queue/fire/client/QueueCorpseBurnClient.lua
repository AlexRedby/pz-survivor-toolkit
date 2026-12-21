require 'ISUI/ISWorldObjectContextMenu'
require 'TimedActions/ISBurnCorpseAction'
require 'TimedActions/ISReadABook'
local F=require 'QueueCorpseBurn';local P=require 'QueueEnergyPlacement';local J=require 'QueueHealthEvents'
local T=PZSurvivorToolkit;local config=require 'QueueTestSelection'
local C,s={},nil
local function raw(name,value)print('[FIRE_TEST] '..name..' '..J.encode(value))end
local function q(p)return ISTimedActionQueue.getTimedActionQueue(p)end
local function phase(value)s.phase=value;s.since=getTimestampMs()end
local function number(values)local n=0;for _ in pairs(values)do n=n+1 end;return n end
local function send(command)
 local args={case=s.case,trial=1,target=s.placement,clientPlacement=s.proof}
 if isClient()then sendClientCommand('FireQueueTest',command,args)
 elseif command=='Prepare'then s.ids=F.prepare(getPlayer(),s.case,s.placement,s.proof,1)
 else local result,reason=F.verify(getPlayer(),s.case);assert(result,reason);s.receipt=result end
end
function C.response(command,value)
 assert(s and value.ok~=false,value.error);assert(value.case==s.case and value.trial==1,'corpse burn response identity differs')
 if command=='Prepared'then s.ids=value elseif command=='Verified'then s.receipt=value else error('unexpected corpse burn response')end
end
local function settled(p)
 local spec=F.cases[s.case]
 if isClient()then
  if not s.completion then
   local ack=assert(s.ack,'native corpse burn Started receipt absent')
   assert(T.ActionQueueAcknowledgements.observe(s.body,ack)=='completed','native corpse burn authority completion absent')
   local outcome=T.ActionQueueAcknowledgements.petrolOutcome(s.body,ack)
   assert(outcome==(spec.noFire and'unavailable'or'completed'),'native corpse burn fire/debit outcome differs')
   assert(not p:getCharacterActions():contains(ack.native),'native corpse burn body remains before return/reader')
   s.completion={transaction=ack.transaction,kind=ack.kind,token=ack.token,completed=true,nativeRemoved=true,petrolOutcome=outcome}
  end
 else assert(s.performed and s.completed,'native local corpse burn completion absent')end
 local snapshot=assert(F.snapshot(p,s.ids))
 if not spec.noFire and #snapshot.fire.objects~=1 then
  error('corpse burn fire differs '..J.encode({now=snapshot,effect=s.effect or false,
   beforeComplete=s.beforeComplete or false,ignitions=s.ignitions or 0,plan=s.plan}))
 end
 return snapshot
end
assert(T.ActionQueueLifecycle.registerObserver('corpse-burn-fixture',{
 started=function(a)
  if not s or not s.ids or a.character~=getPlayer()then return end
  local item=(a.Type=='ISInventoryTransferAction'or a.Type=='ISEquipWeaponAction')and a.item
  s.starts[#s.starts+1]={type=a.Type,item=item and item:getID()or false}
 end,
 begin=function(a,b)
  if not s or a~=s.body then return false end
  if b=='complete'then
   local square=F.square(s.ids)
   s.beforeComplete={smoke=square:has(IsoFlagType.smoke),water=square:has(IsoFlagType.water),
    burning=square:has(IsoFlagType.burning),objects=square:getObjects():size(),
    canAdd=IsoFire.CanAddFire(square,true),corpseSquare=a.corpse:getSquare()==square}
  end
  return true
 end,
 finish=function(a,b,ok)
  if not s or a~=s.body then return end
  s.boundaries[#s.boundaries+1]={phase=b,succeeded=ok==true}
  if b=='perform'and ok then s.performed=true
  elseif b=='complete'and ok then s.completed=true;s.effect=F.snapshot(a.character,s.ids)end
 end
}))
Events.OnNewFire.Add(function(fire)
 if s and s.ids and fire:getSquare()==F.square(s.ids)then s.ignitions=(s.ignitions or 0)+1 end
end)
local function find(menu,callback,p,corpse)
 local found
 for _,option in ipairs(menu.options)do
  local direct=option.onSelect==callback and option.param1==p:getPlayerNum()and option.param2==corpse
   and type(option.target)=='table'and option.target[1]==corpse
  local deferred=option.onSelect==ISContextMenu.onGetUpAndThen and option.param1==callback
   and type(option.param2)=='table'and option.param2[1]==corpse
   and option.param3==p:getPlayerNum()and option.param4==corpse
  if direct or deferred then assert(not found,'duplicate exact corpse burn menu option');found=option end
  if option.subOption then local child=find(menu:getSubMenu(option.subOption),callback,p,corpse)
   if child then assert(not found,'duplicate corpse burn submenu option');found=child end
  end
 end
 return found
end
local function admit(p)
 local corpse=assert(F.corpse(s.ids));local callback=assert(ISWorldObjectContextMenu.onBurnCorpse)
 local menu=assert(ISWorldObjectContextMenu.createMenu(p:getPlayerNum(),{corpse},0,0,false),'native corpse world menu missing')
 local option=assert(find(menu,callback,p,corpse),'Java generated exact corpse burn option missing')
 assert(not option.notAvailable,'native corpse burn option disabled')
 s.menu={exact=true,javaBuilder=true,source=getFilenameOfClosure(callback),corpse=s.ids.corpse,
  getUp=option.onSelect==ISContextMenu.onGetUpAndThen}
 option.onSelect(option.target,option.param1,option.param2,option.param3,option.param4,option.param5,option.param6,option.param7,option.param8)
 menu:hideAndChildren();phase('selected')
end
local function capturePlan(p)
 local ids=s.ids;local queue=q(p)
 for _,a in ipairs(queue.queue)do
  assert(a.Type~='ISWalkToTimedAction'and a.Type~='ISPathFindAction','adjacent corpse burn produced movement')
  if a.Type=='ISBurnCorpseAction'then
   assert(not s.body or s.body==a,'duplicate native corpse burn body');s.body=a
  elseif a.Type=='ISInventoryTransferAction'then s.transfers[a]=true
  elseif a.Type=='ISEquipWeaponAction'then s.equips[a]=true end
 end
 if not s.body then return false end
 s.plan={}
 for _,a in ipairs(queue.queue)do
  s.plan[#s.plan+1]={type=a.Type,ownedCleanup=T.ActionQueueSettlement.isCleanup(a)==true}
 end
 assert(s.body.character==p and s.body.corpse==F.corpse(ids)and s.body.lighter:getID()==ids.starter
  and s.body.petrol:getID()==ids.petrol and s.body:getDuration()==110,'native corpse burn exact plan differs')
 assert(number(s.transfers)==2 and number(s.equips)==2,'native corpse burn borrowed preparations differ')
 ISInventoryPaneContextMenu.readItem(assert(p:getInventory():getItemById(ids.book)),p:getPlayerNum())
 for _,a in ipairs(queue.queue)do if a.Type=='ISReadABook'and a.item:getID()==ids.book then s.tail=a end end
 assert(s.tail and s.tail.minutesPerPage==2.0 and s.tail.maxTime>1
  and(not ids.editor or s.tail.toolkitQueueOperation~=s.body.toolkitQueueOperation),'independent corpse burn reader missing')
 return true
end
function C.tick(p,case)
 if not s then s={case=case,phase='prepare',since=getTimestampMs(),boundaries={},starts={},transfers={},equips={},
  pickupProgress={},equipProgress={},restores={},returns={}}end
 assert(s.case==case and getTimestampMs()-s.since<180000,'corpse burn phase deadline '..s.phase)
 local spec=F.cases[case]
 if s.phase=='prepare'then
  assert(config.mode=='toolkit'and not P4TidyUpMeister and not getActivatedMods():contains('P4TidyUpMeister'),'corpse burn requires Toolkit without P4')
  assert(not p:isTimedActionInstant(),'native corpse burn duration required')
  p:setGodMod(true);p:setGhostMode(true);p:setAutoDrink(false);getCore():setOptionAutoDrink(false)
  s.placement=s.placement or P.choose(p);s.placing=s.placing or P.beginCentered(p,s.placement);s.proof=P.poll(s.placing);if not s.proof then return end
  raw('CLIENT_PLACEMENT',{case=case,trial=1,actor='client1',target=s.placement,proof=s.proof});send('Prepare');phase('ready');return
 end
 if s.phase=='ready'then
  if not s.ids then return end
  local current=F.snapshot(p,s.ids)
  -- Inventory and corpse packets are independent. Never initialize or select a menu before both arrive.
  if isClient()and not s.loadoutReady and current and current.corpse==s.ids.corpse
   and F.same(current.resources,s.ids.baseline.resources)then F.initializeLoadout(p,s.ids);s.loadoutReady=true;return end
  if not F.same(current,s.ids.baseline)then assert(getTimestampMs()-s.since<20000,'corpse burn baseline not replicated '..J.encode(current));return end
  assert(P.atCentered(p,s.placement),'corpse burn player left centered placement')
  local options=PZAPI.ModOptions:getOptions('PZSurvivorToolkit');options:getOption('ActionQueue'):setValue(s.ids.editor)
  local old=options:getOption('ForceReequip');if old then old:setValue(false)end
  p:getModData().P4TidyUpMeister={doNotReequip=false}
  assert(T.Settings.actionQueue()==s.ids.editor and T.Settings.automaticRestoration(p),'corpse burn settings differ')
  s.before=current;raw('ADMITTED',{case=case,trial=1,actor='client1'});admit(p);return
 end
 if s.phase=='selected'then if capturePlan(p)then phase('running')end;return end
 if s.phase=='running'then
  local ids=s.ids;local queue=q(p);local current=queue.current
  if isClient()and not s.ack then s.ack=T.ActionQueueAcknowledgements.capture(s.body)end
  if current and current.action and current:isStarted()and current:getJobDelta()>0 then
   if s.transfers[current]then
    assert(current.srcContainer==assert(p:getInventory():getItemById(ids.bag)):getItemContainer()
     and current.destContainer==p:getInventory(),'corpse burn borrowed pickup binding changed');s.pickupProgress[current]=true
   elseif s.equips[current]then s.equipProgress[current]=true
   elseif current==s.body then
    assert(current.maxTime>1 and p:getPrimaryHandItem()and p:getPrimaryHandItem():getID()==ids.starter
     and p:getSecondaryHandItem()and p:getSecondaryHandItem():getID()==ids.petrol,'corpse burn prepared hands differ')
    s.progress=true
    if spec.stop and not s.stopDelta and(not isClient()or s.ack)then
     s.stopDelta=current:getJobDelta();s.stopSnapshot=assert(F.snapshot(p,ids))
     assert(s.stopDelta<.15,'corpse burn stop missed early boundary');current:forceStop();return
    end
   elseif current.Type=='ISEquipWeaponAction'and current.item and(current.item:getID()==ids.oldPrimary or current.item:getID()==ids.oldSecondary)then
    assert(not spec.stop and not spec.noFire,'corpse burn queued unearned hand return');settled(p);s.restores[current]=true
    assert(not s.tail:isStarted(),'corpse burn restored hands after reader')
   elseif current.Type=='ISInventoryTransferAction'and current.item and(current.item:getID()==ids.starter or current.item:getID()==ids.petrol)
    and current.srcContainer==p:getInventory()then
    assert(not spec.stop and not spec.noFire,'corpse burn queued unearned supply return');settled(p);s.returns[current]=true
    assert(current.destContainer==assert(p:getInventory():getItemById(ids.bag)):getItemContainer()and not s.tail:isStarted(),'corpse burn returned to wrong source or after reader')
   end
   if current==s.tail then
    assert(not spec.stop,'corpse burn forceStop advanced independent reader');settled(p)
    s.tailProgress=true;s.tailSnapshot=s.tailSnapshot or assert(F.snapshot(p,ids))
    assert(F.same(s.tailSnapshot,F.expected(ids,'tail',s.tailSnapshot.fire,s.tailSnapshot.corpse)),
     'corpse burn reader preceded exact cleanup '..J.encode({now=s.tailSnapshot,plan=s.plan,effect=s.effect or false,
      restores=number(s.restores),returns=number(s.returns)}))
   end
  end
  if #queue.queue>0 or p:hasTimedActions()then s.quiet=nil;return end
  s.quiet=s.quiet or getTimestampMs();if getTimestampMs()-s.quiet<500 then return end
  if not s.progress or number(s.pickupProgress)~=2 or number(s.equipProgress)~=2 then
   raw('CORPSE_FAILED',{case=case,trial=1,starts=s.starts,plan=s.plan,after=F.snapshot(p,ids)or false,
    pickups=number(s.pickupProgress),equips=number(s.equipProgress),body=s.progress==true,
    tail=s.tailProgress==true,completion=s.completion or false,restores=number(s.restores),returns=number(s.returns)})
   error('corpse burn native preparation/body progress missing')
  end
  s.after=assert(F.snapshot(p,ids));assert(F.same(s.after,F.expected(ids,'after',s.after.fire,s.after.corpse)),'corpse burn final resources/grips/reader differ '..J.encode(s.after))
  send('Verify');phase('receipt');return
 end
 if s.phase=='receipt'then
  if not s.receipt then return end
  assert(F.same(s.receipt.before,s.before)and F.same(s.receipt.after,s.after),'client/authority corpse burn snapshots differ')
  local restores,returns=number(s.restores),number(s.returns)
  assert(restores==((spec.stop or spec.noFire)and 0 or 2)and returns==((spec.stop or spec.noFire)and 0 or spec.last and 1 or 2),'corpse burn exact cleanup counts differ')
  local result={event='case',id=case,trial=1,status='passed',actionType='ISBurnCorpseAction',nativeDuration=110,
   editor=s.ids.editor,noP4=true,noWalk=true,menu=s.menu,before=s.before,after=s.after,tailSnapshot=s.tailSnapshot or false,
   tailProgress=s.tailProgress==true,bodyProgress=s.progress==true,stopDelta=s.stopDelta or false,stopSnapshot=s.stopSnapshot or false,
   pickupCount=number(s.pickupProgress),equipCount=number(s.equipProgress),restoreCount=restores,returnCount=returns,
   boundaries=s.boundaries,bodyEffect=s.effect or false,authorityCompletion=s.completion or false,authorityVerified=true}
  raw('CORPSE_DIAG',{case=case,trial=1,restoreCount=restores,returnCount=returns})
  if isClient()and spec.noFire then F.square(s.ids):getProperties():unset(IsoFlagType.water)end
  PZAPI.ModOptions:getOptions('PZSurvivorToolkit'):getOption('ActionQueue'):setValue(true)
  s=nil;return result
 end
end
return C
