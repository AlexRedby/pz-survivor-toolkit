local F=require 'QueueFireSprayer';local P=require 'QueueEnergyPlacement';local J=require 'QueueHealthEvents'
local config=require 'QueueTestSelection';local C,s={},nil
require 'TimedActions/ISEquipWeaponAction'
local function q(p)return ISTimedActionQueue.getTimedActionQueue(p)end
local function raw(name,value)print('[FIRE_TEST] '..name..' '..J.encode(value))end
local function send(command)
 if isClient()then sendClientCommand('FireQueueTest',command,{case=s.case,trial=1,target=s.placement,clientPlacement=s.proof})
 elseif command=='Prepare'then s.ids=F.prepare(getPlayer(),s.case,s.placement,s.proof,1)
 else local value,reason=F.verify(getPlayer(),s.case);assert(value,reason);s.receipt=value end
end
function C.response(command,value)
 assert(s and value.ok~=false,value.error);assert(value.case==s.case and value.trial==1,'sprayer response identity differs')
 if command=='Prepared'then s.ids=value elseif command=='Verified'then s.receipt=value else error('unexpected sprayer response')end
end
assert(PZSurvivorToolkit.ActionQueueLifecycle.registerObserver('fire-sprayer-fixture',{
 begin=function(a)return s and a==s.body end,
 finish=function(a,b,ok)
  if s and a==s.body and ok then
   s.boundaries[#s.boundaries+1]={phase=b,succeeded=true}
   if b=='complete'then s.effect=F.snapshot(a.character,s.ids)end
  end
 end
}))
function C.tick(p,case)
 if not s then s={case=case,phase='prepare',since=getTimestampMs(),boundaries={}}end
 assert(s.case==case and getTimestampMs()-s.since<180000,'sprayer phase deadline '..s.phase)
 if s.phase=='prepare'then
  assert(config.mode=='toolkit'and not P4TidyUpMeister and not getActivatedMods():contains('P4TidyUpMeister'),'sprayer requires Toolkit without P4')
  assert(not p:isTimedActionInstant(),'native sprayer durations required')
  p:setGodMod(true);p:setGhostMode(true);p:setAutoDrink(false);getCore():setOptionAutoDrink(false)
  s.placement=s.placement or P.choose(p);s.placing=s.placing or P.beginCentered(p,s.placement);s.proof=P.poll(s.placing);if not s.proof then return end
  raw('CLIENT_PLACEMENT',{case=case,trial=1,actor='client1',target=s.placement,proof=s.proof});send('Prepare');s.phase='ready';return
 end
 if s.phase=='ready'then
  if not s.ids then return end
  local ids=s.ids;local root=p:getInventory()
  if isClient()and not s.loadoutReady and root:getItemById(ids.tool)and root:getItemById(ids.selected)and root:getItemById(ids.book)and root:getItemById(ids.oldSecondary)then
   F.initializeLoadout(p,ids);p:setSecondaryHandItem(root:getItemById(ids.oldSecondary))
   local book=root:getItemById(ids.book);book:setAlreadyReadPages(book:getNumberOfPages()-1);p:setAlreadyReadPages(book:getFullType(),book:getNumberOfPages()-1)
   s.loadoutReady=true;return
  end
  if not F.same(F.snapshot(p,ids),ids.baseline)then return end
  assert(P.atCentered(p,s.placement),'sprayer left placement before admission')
  s.before=F.snapshot(p,ids);raw('ADMITTED',{case=case,trial=1,actor='client1'})
  -- Deliberate user equipment intent, through the unmodified stock action.
  s.body=ISEquipWeaponAction:new(p,assert(root:getItemById(ids.selected)),50,true,false)
  assert(s.body.maxTime==50 and not s.body.fromHotbar,'native explicit equip duration changed')
  ISTimedActionQueue.add(s.body)
  ISInventoryPaneContextMenu.readItem(assert(root:getItemById(ids.book)),p:getPlayerNum())
  for _,a in ipairs(q(p).queue)do if a.Type=='ISReadABook'and a.item:getID()==ids.book then s.tail=a end end
  assert(s.tail and s.tail.toolkitQueueOperation~=s.body.toolkitQueueOperation,'independent sprayer reader absent')
  s.phase='running';return
 end
 if s.phase=='running'then
  local current=q(p).current
  if current==s.body and s.body.action and s.body:isStarted()and s.body:getJobDelta()>0 then s.progress=true end
  if current==s.tail and s.tail.action and s.tail:isStarted()and s.tail:getJobDelta()>0 then
   s.tailProgress=true;s.tailSnapshot=s.tailSnapshot or F.snapshot(p,s.ids)
   assert(s.tailSnapshot.backCanonical and s.tailSnapshot.input==false and #s.tailSnapshot.outputs==1 and s.tailSnapshot.back==s.tailSnapshot.outputs[1].id
    and s.tailSnapshot.primary==s.ids.selected,'reader preceded native sprayer stow')
  end
  if #q(p).queue>0 or p:hasTimedActions()then return end
  assert(s.progress and s.tailProgress,'native equip/reader progress absent')
  s.after=F.snapshot(p,s.ids);send('Verify');s.phase='receipt';return
 end
 if s.phase=='receipt'then
  if not s.receipt then return end
  assert(F.same(s.receipt.before,s.before)and F.same(s.receipt.after,s.after),'sprayer client/authority snapshots differ')
  local result={event='case',id=case,trial=1,status='passed',actionType='ISEquipWeaponAction',nativeDuration=50,
   explicitEquip=true,noP4=true,actionProgress=s.progress,tailProgress=s.tailProgress,before=s.before,after=s.after,
   tailSnapshot=s.tailSnapshot,bodyEffect=s.effect or false,boundaries=s.boundaries,authorityVerified=true}
  raw('SPRAYER_DIAG',{case=case,trial=1});F.cleanupLoadout(p,s.ids);s=nil;return result
 end
end
return C
