local P=require 'QueueEnergyPlacement';local J=require 'QueueHealthEvents'
local config=require 'QueueTestSelection';local T=PZSurvivorToolkit
require 'TimedActions/ISPutOutFire'
-- One native cursor/equip/body/restore/reader sequence for every suppressant.
return function(F,diagnostic,key)
local C,s={},nil
local function raw(name,value)print('[FIRE_TEST] '..name..' '..J.encode(value))end
local function q(p)return ISTimedActionQueue.getTimedActionQueue(p)end
local function empty(p)return #q(p).queue==0 and not p:hasTimedActions()end
local function send(command)
 local args={case=s.case,trial=1,target=s.placement,clientPlacement=s.proof}
 if isClient()then sendClientCommand('FireQueueTest',command,args)
 elseif command=='Prepare'then s.ids=F.prepare(getPlayer(),s.case,s.placement,s.proof,1)
 elseif command=='Invalidate'then s.invalidated=F.invalidate(getPlayer(),s.case)
 else local result,reason=F.verify(getPlayer(),s.case);assert(result,reason);s.receipt=result end
end
function C.response(command,value)
 if not s then return end
 assert(value.ok~=false,value.error);assert(value.case==s.case and value.trial==1,'extinguish response identity differs')
 if command=='Prepared'then s.ids=value elseif command=='Invalidated'then s.invalidated=value elseif command=='Verified'then s.receipt=value end
end
local function phase(value)s.phase=value;s.since=getTimestampMs()end
local function settled(p)
 if isClient()then
  local ack=T.ActionQueueAcknowledgements;local receipt=assert(s.ack,'native extinguish Started receipt absent')
  local outcome=ack.extinguishOutcome(s.body,receipt)
  if outcome~='completed'then
   error('Host extinguish effect '..tostring(outcome)..' for '..s.case..': '..J.encode(F.snapshot(p,s.ids)))
  end
  assert(not p:getCharacterActions():contains(receipt.native),'native extinguish body remains before tail')
  s.authorityCompletion={transaction=receipt.transaction,kind=receipt.kind,token=receipt.token,completed=true,nativeRemoved=true}
 else
  assert(s.perform==true and s.complete==true,'actual native extinguish completion absent')
 end
end
assert(T.ActionQueueLifecycle.registerObserver(key,{
 begin=function(a,b)return s and a==s.body end,
 finish=function(a,b,ok)
  if not s or a~=s.body then return end
  s.boundaries[#s.boundaries+1]={phase=b,succeeded=ok==true}
  if b=='perform'and ok then s.perform=true elseif b=='complete'and ok then s.complete=true;s.effect=F.snapshot(a.character,s.ids)end
 end
}))
function C.tick(p,case)
 if not s then s={case=case,phase='prepare',since=getTimestampMs(),boundaries={},restoreActions={},wearActions={},releaseActions={}}end
 assert(s.case==case and getTimestampMs()-s.since<180000,'extinguish phase deadline '..s.phase)
 local spec=F.cases[case]
 if s.phase=='prepare'then
  assert(config.mode=='toolkit'and not P4TidyUpMeister and not getActivatedMods():contains('P4TidyUpMeister'),'extinguish requires Toolkit without P4')
  assert(not p:isTimedActionInstant(),'native extinguish durations required')
  p:setGodMod(true);p:setGhostMode(true);p:setAutoDrink(false);getCore():setOptionAutoDrink(false)
  s.placement=s.placement or P.choose(p);s.placing=s.placing or P.beginCentered(p,s.placement);s.proof=P.poll(s.placing);if not s.proof then return end
  raw('CLIENT_PLACEMENT',{case=case,trial=1,actor='client1',target=s.placement,proof=s.proof});send('Prepare');phase('ready');return
 end
 if s.phase=='ready'then
  if not s.ids then return end
  local ids=s.ids
  local current=F.snapshot(p,ids)
  if isClient()and not s.loadoutReady and F.same(current.resources,ids.baseline.resources)
    and F.same(current.fire,ids.baseline.fire)then
   -- The server Equip packet asks the owning client for its hands. Initialize
   -- them on the owner once the exact items have arrived through replication.
   local root=p:getInventory();local book=assert(root:getItemById(ids.book))
   p:setPrimaryHandItem(assert(root:getItemById(spec.active and ids.tool or ids.oldPrimary)))
   p:setSecondaryHandItem(assert(root:getItemById(ids.oldSecondary)))
   book:setAlreadyReadPages(book:getNumberOfPages()-1);p:setAlreadyReadPages(book:getFullType(),book:getNumberOfPages()-1)
   if F.initializeLoadout then F.initializeLoadout(p,ids)end
   s.loadoutReady=true;return
  end
  if not F.same(current,ids.baseline)then
   assert(getTimestampMs()-s.since<20000,'extinguish baseline not replicated: '..J.encode(current))
   return
  end
  assert(P.atCentered(p,s.placement),'extinguish left centered placement before admission')
  local options=PZAPI.ModOptions:getOptions('PZSurvivorToolkit');options:getOption('ActionQueue'):setValue(ids.editor)
  local retired=options:getOption('ForceReequip');if retired then retired:setValue(false)end
  p:getModData().P4TidyUpMeister={doNotReequip=false}
  assert(T.Settings.actionQueue()==ids.editor and T.Settings.automaticRestoration(p),'extinguish settings differ')
  s.before=F.snapshot(p,ids);raw('ADMITTED',{case=case,trial=1,actor='client1'})
  local tool=assert(p:getInventory():getItemById(ids.tool));local square=F.square(ids)
  ISWorldObjectContextMenu.onRemoveFire({},square,tool,p)
  local cursor=assert(getCell():getDrag(p:getPlayerNum()),'stock extinguish menu did not create cursor')
  assert(getmetatable(cursor)==ISExtinguishCursor and cursor.extinguisher==tool,'stock extinguish cursor identity differs')
  assert(cursor:isValidArea(s.placement.x,s.placement.y,s.placement.z),'stock extinguish cursor rejects live fire')
  assert(cursor:walkTo(s.placement.x,s.placement.y,s.placement.z),'stock extinguish walk failed')
  cursor:create(s.placement.x,s.placement.y,s.placement.z,false,nil)
  getCell():setDrag(nil,p:getPlayerNum())
  s.menu=true;s.cursor=true;s.noWalk=true
  for _,a in ipairs(q(p).queue)do
   assert(a.Type~='ISWalkToTimedAction','valid initial extinguish position produced movement')
   if a.Type=='ISPutOutFire'then assert(not s.body);s.body=a end
  end
  assert(s.body and s.body.item==tool and s.body:getDuration()==50 and s.body.usesPerSquare==(ids.usesPerSquare or 1),'stock extinguish body differs')
  ISInventoryPaneContextMenu.readItem(assert(p:getInventory():getItemById(ids.book)),p:getPlayerNum())
  for _,a in ipairs(q(p).queue)do if a.Type=='ISReadABook'and a.item:getID()==ids.book then s.tail=a end end
  assert(s.tail and s.tail.toolkitQueueOperation~=s.body.toolkitQueueOperation,'independent native reader missing')
  phase('running');return
 end
 if s.phase=='running'then
  local ids=s.ids;local current=q(p).current
  assert(p:getSecondaryHandItem()and p:getSecondaryHandItem():getID()==ids.oldSecondary,'untouched secondary changed')
  if isClient()and not s.ack then s.ack=T.ActionQueueAcknowledgements.capture(s.body)end
  if current==s.body and s.body.action and s.body:isStarted()and s.body:getJobDelta()>0 then
   s.progress=true;s.duration=s.body.maxTime
   assert(p:getPrimaryHandItem()and p:getPrimaryHandItem():getID()==ids.tool,'exact extinguish not held during native action')
   if spec.laterPrimary and not s.intent then
    local queue=q(p).queue;local before=F.snapshot(p,ids)
    local prefix={};local bodyIndex,readerIndex,owned=0,0,0
    for n,a in ipairs(queue)do prefix[n]=a;if a==s.body then bodyIndex=n elseif a==s.tail then readerIndex=n end end
    assert(q(p).current==s.body and bodyIndex>0 and readerIndex==#queue and readerIndex>bodyIndex and not s.tail.action,
     'later choice requires active exact body before unallocated independent reader')
    for n=bodyIndex+1,readerIndex-1 do
     assert(s.body.toolkitQueueOperation and prefix[n].toolkitQueueOperation==s.body.toolkitQueueOperation,'foreign work between fire and reader')
     owned=owned+1
    end
    local revision=T.ActionQueueTidyIntent.primaryRequestRevision(p)
    ISInventoryPaneContextMenu.OnPrimaryWeapon({assert(p:getInventory():getItemById(ids.replacement))},p:getPlayerNum())
    s.explicit=queue[#prefix+1]
    local after=T.ActionQueueTidyIntent.primaryRequestRevision(p)
    for n,a in ipairs(prefix)do assert(queue[n]==a,'later choice changed exact queued prefix')end
    assert(#queue==#prefix+1 and s.explicit.Type=='ISEquipWeaponAction'
     and s.explicit.item:getID()==ids.replacement and not s.explicit.action,'later choice changed body/read order or allocated equip')
    assert(type(after)=='number'and after>revision and F.same(before,F.snapshot(p,ids)),'later primary choice lacked admitted revision or changed physical state')
    s.intent={source='ISInventoryPaneContextMenu.OnPrimaryWeapon',before=revision,after=after,bodyDelta=s.body:getJobDelta(),
     bodyNative=true,ownedRows=owned,exactPrefixRetained=true,readerUnallocated=true,explicitUnallocated=true,selected=ids.replacement,
     queueBefore={'ISPutOutFire','ISReadABook'},queueAfter={'ISPutOutFire','ISReadABook','ISEquipWeaponAction'},snapshot=before,afterSnapshot=F.snapshot(p,ids)}
   end
   if spec.stop and not s.stopDelta then
    local before=F.snapshot(p,ids);local delta=s.body:getJobDelta()
    assert(delta<.15 and F.same(before.fire,ids.baseline.fire)and F.same(before.resources[1],ids.baseline.resources[1]),'extinguish forceStop missed early boundary')
    s.stopDelta=delta;s.body:forceStop();return
   end
   if spec.noop and not s.invalidationRequested then
    assert(s.body:getJobDelta()<.15,'no-op request missed early boundary');s.invalidationRequested=true;send('Invalidate')
   end
  end
  if current and current.Type=='ISEquipWeaponAction'and current.item and current.item:getID()==ids.oldPrimary
   and current.action and current:isStarted()and current:getJobDelta()>0 then
   assert(not spec.stop and not spec.noop and not spec.laterPrimary,'extinguish queued an unsafe old-grip return')
   settled(p);s.restoreActions[current]=true;s.restoreBeforeTail=not s.tail:isStarted()
  end
  if spec.laterPrimary and current and current.Type=='ISUnequipAction'and current.item and current.item:getID()==ids.tool
   and current.action and current:isStarted()and current:getJobDelta()>0 then
   settled(p);s.releaseActions[current]=true;s.releaseBeforeTail=not s.tail:isStarted()
  end
  if current==s.explicit and current and current.action and current:isStarted()and current:getJobDelta()>0 then
   assert(s.tailProgress and p:getInventory():getItemById(ids.book):getAlreadyReadPages()==p:getInventory():getItemById(ids.book):getNumberOfPages(),
    'later equip ran before independent reader completed')
   s.explicitProgress=true
  end
  if ids.wornSlot and current and current.Type=='ISWearClothing'and current.item and current.item:getID()==ids.tool
   and current.action and current:isStarted()and current:getJobDelta()>0 then
   assert(not spec.stop,'no-effect extinguish queued a worn return')
   settled(p);s.wearActions[current]=true;s.wearBeforeTail=not s.tail:isStarted()
  end
  if current==s.tail and s.tail.action and s.tail:isStarted()and s.tail:getJobDelta()>0 then
   s.tailProgress=true
   if not spec.noop then settled(p)end
   if not s.tailSnapshot then s.tailSnapshot=F.snapshot(p,ids)end
   local expectedGrip=(spec.stop or spec.noop or spec.active)and ids.tool or ids.oldPrimary
   if spec.laterPrimary then expectedGrip=false;assert(not s.explicit.action and not s.explicitProgress,'later equip ran before reader')end
   if ids.wornSlot then
    assert(s.tailSnapshot.worn.slotItem==ids.tool and s.tailSnapshot.worn.worn,'reader began before exact worn water return')
   end
   if s.tailSnapshot.primary~=expectedGrip then
    local payment=isClient()and T.ActionQueueAcknowledgements.extinguishPayment(s.body,s.ack)or false
    error('reader began before exact old grip restoration for '..s.case..': '..J.encode({
     bodyItem=s.body.item and s.body.item:getID(),snapshot=s.tailSnapshot,payment=payment}))
   end
  end
  if not empty(p)then s.quiet=nil;return end
  s.quiet=s.quiet or getTimestampMs();if getTimestampMs()-s.quiet<500 then return end
  assert(s.progress,'native extinguish progress absent')
  if spec.stop then assert(s.stopDelta and not s.tailProgress,'forceStop ran independent reader')else assert(s.tailProgress,'independent native reader did not run')end
  if spec.noop then assert(s.invalidated,'authority no-op invalidation receipt absent')end
  s.after=F.snapshot(p,ids);send('Verify');phase('receipt');return
 end
 if s.phase=='receipt'then
  if not s.receipt then if not isClient()then send('Verify')end;return end
  assert(F.same(s.receipt.before,s.before)and F.same(s.receipt.after,s.after),'client/authority extinguish snapshots differ')
  local restores=0;for _ in pairs(s.restoreActions)do restores=restores+1 end
  assert(restores==((spec.stop or spec.noop or spec.active or spec.laterPrimary)and 0 or 1),'native old-grip return count differs')
  local result={event='case',id=case,trial=1,status='passed',actionType='ISPutOutFire',nativeDuration=50,editor=s.ids.editor,usesPerSquare=s.ids.usesPerSquare or 1,
   menu=s.menu,cursor=s.cursor,noWalk=s.noWalk,noP4=true,actionProgress=s.progress,tailProgress=s.tailProgress==true,
   restoreCount=restores,restoreBeforeTail=s.restoreBeforeTail==true,before=s.before,after=s.after,
   tailSnapshot=s.tailSnapshot or false,bodyEffect=s.effect or false,boundaries=s.boundaries,
   authorityCompletion=s.authorityCompletion or false,stopDelta=s.stopDelta or false,
   invalidation=s.invalidated or false,toolSurvives=s.after.resources[1].count==1,authorityVerified=true}
  if spec.laterPrimary then
   local releases=0;for _ in pairs(s.releaseActions)do releases=releases+1 end
   assert(s.intent and s.explicitProgress and releases==1 and s.releaseBeforeTail and s.after.primary==s.ids.replacement,
    'later primary lacks exact native release/read/equip sequence')
   result.laterPrimary={intent=s.intent,releaseCount=releases,releaseBeforeTail=s.releaseBeforeTail,explicitProgress=s.explicitProgress,readerCompletedBeforeEquip=true}
  end
  if s.ids.wornSlot then
   local wears=0;for _ in pairs(s.wearActions)do wears=wears+1 end
   assert(wears==((spec.stop or spec.active)and 0 or 1),'native worn-water return count differs')
   result.wornRestoreCount=wears;result.wornRestoreBeforeTail=s.wearBeforeTail==true
  end
  raw(diagnostic,{case=case,trial=1,restoreCount=restores,toolSurvives=result.toolSurvives})
  if F.cleanupLoadout then F.cleanupLoadout(p,s.ids)end
  PZAPI.ModOptions:getOptions('PZSurvivorToolkit'):getOption('ActionQueue'):setValue(true)
  s=nil;return result
 end
end
return C
end
