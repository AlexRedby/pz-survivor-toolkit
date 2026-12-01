-- Observe real attachment commands, their paid prefixes and native forceStop.
local F=require 'QueueWeaponUpgradeRestoration'
local Base=require 'QueueMedicalMusicRestoration'
local C={}
local current
local function queue(s)return ISTimedActionQueue.getTimedActionQueue(s.player)end
local function hands(p)return{primary=p:getPrimaryHandItem()and p:getPrimaryHandItem():getID()or false,secondary=p:getSecondaryHandItem()and p:getSecondaryHandItem():getID()or false}end
local function bodyType(s)return F.install(s.ids.case)and'ISUpgradeWeapon'or'ISRemoveWeaponUpgrade'end
local function track(s,action)
 if action.character~=s.player or action.Type~=bodyType(s)or not action.weapon or action.weapon:getID()~=s.ids.gunId then return end
 local id=F.install(s.ids.case)and action.part and action.part:getID()
  or action.partType==s.ids.partType and s.ids.partId or action.partType==s.ids.secondPartType and s.ids.secondPartId
 local ordinal
 for i,partId in ipairs(s.ids.partOrder or{s.ids.partId})do if id==partId then ordinal=i end end
 assert(ordinal,'native attachment body changed exact part selection')
 local old=s.bodies[ordinal];assert(not old or old==action,'duplicate exact native attachment body');s.bodies[ordinal]=action
 local row=s.evidence.bodies[ordinal]
 if not row then
  row={type=action.Type,itemId=s.ids.gunId,partId=id,ordinal=ordinal,nativeSource=assert(getFilenameOfClosure(action.complete))}
  assert(row.nativeSource:match(action.Type..'.lua$'),'native attachment completion replaced')
  s.evidence.bodies[ordinal]=row
 end
 return row
end
assert(PZSurvivorToolkit.ActionQueueLifecycle.registerObserver('fixture-upgrade-native',{
 started=function(action)
  local s=current;if not s or action.character~=s.player then return end
  if action.Type=='ISEquipWeaponAction'and action.item and action.item:getID()==s.ids.toolId and action.primary then
   assert(not s.equip or s.equip==action,'duplicate native screwdriver equip');s.equip=action
   s.evidence.equipNative=s.evidence.equipNative or{type=action.Type,itemId=s.ids.toolId,nativeSource=assert(getFilenameOfClosure(action.perform))}
   local row=s.evidence.equipNative;row.started=true;row.nativeRef=action.action and tostring(action.action)or false
  end
  local row=track(s,action)
  if row then row.started=true;row.startedAt=getTimestampMs();row.nativeRef=action.action and tostring(action.action)or false;row.handsAtStart=hands(s.player)end
 end,
 begin=function(action,boundary)
  local s=current;if not s or action.character~=s.player then return false end
  if action==s.stopAction and boundary=='stop'then s.evidence.stopEntered=true end
  if action==s.stopAction and(boundary=='perform'or boundary=='complete')then s.evidence.stopCommitted=true end
  if boundary~='perform'then return false end
  local row=track(s,action)
  if action==s.equip then s.evidence.equipNative.performEntered=true;return true end
  if row then row.performRef=action.action and tostring(action.action)or false;return true end
  return false
 end,
 finish=function(action,boundary,succeeded)
  local s=current;if not s or action.character~=s.player or boundary~='perform'then return end
  if action==s.equip then s.evidence.equipNative.completed=succeeded==true end
  local row=track(s,action)
  if row then row.completed=succeeded==true and row.nativeRef~=false and row.performRef==row.nativeRef;row.finishedAt=getTimestampMs()end
 end,
}))
Events.OnServerCommand.Add(function(module,command,args)
 local s=current;local receipt=s and s.stopReceipt
 if not receipt or module~='PZSurvivorToolkitActions'or command~='State'or type(args)~='table'then return end
 if args.protocol==1 and args.player==s.player:getOnlineID()and args.transaction==receipt.transaction and args.kind==receipt.kind and args.token==receipt.token then s.evidence.cancelReceipts[#s.evidence.cancelReceipts+1]=args end
end)
local function find(menu,callback,target,part,p,bulk)
 local found
 for _,option in ipairs(menu.options)do
  local exact=option.onSelect==callback and option.target==target
   and(bulk or option.param1==part and option.param2==p)
  if exact then assert(not found,'duplicate real attachment option');found=option end
  if option.subOption then local nested=find(menu:getSubMenu(option.subOption),callback,target,part,p,bulk)
   if nested then assert(not found,'duplicate nested attachment option');found=nested end
  end
 end
 return found
end
function C.produce(s,e)
 local p,ids=s.player,s.ids;local inv=p:getInventory();local gun=assert(inv:getItemWithIDRecursiv(ids.gunId))
 current=s;s.evidence=e;s.bodies={};e.bodies={};e.cancelReceipts={};e.stopCommitted=false
 local force=F.force(ids.case)
 local retired=PZAPI.ModOptions:getOptions('PZSurvivorToolkit'):getOption('ForceReequip')
 if retired then retired:setValue(false) end
 assert(not PZSurvivorToolkit.Settings.forceReequip or not PZSurvivorToolkit.Settings.forceReequip(),'retired forced restoration is active');e.forceReequip=false
 local bulk=F.bulk(ids.case);local callback,part
 if bulk then
  assert(PZSurvivorToolkit.Settings.bulkRemoveAttachments(),'bulk attachment setting disabled')
  assert(not gun:isFavorite(),'ordinary bulk gun must be eligible')
  callback=assert(PZSurvivorToolkit.BulkFirearms.queueAttachments)
 else callback=assert(ISInventoryPaneContextMenu.onUpgradeWeapon);part=assert(inv:getItemById(ids.partId))end
 local menu=ISInventoryPaneContextMenu.createMenu(p:getPlayerNum(),true,{gun},0,0,getPlayerInventory(p:getPlayerNum()).inventoryPane)
 local option=assert(find(menu,callback,bulk and p or gun,part,p,bulk),'actual exact attachment menu option missing')
 assert(not option.notAvailable,'attachment option unavailable')
 if bulk then
  local entries=option.param1
  assert(#entries==1 and entries[1].item==gun and #entries[1].parts==2,'actual bulk UI selection differs')
  for i,item in ipairs(entries[1].parts)do assert(item:getID()==ids.partOrder[i],'actual native bulk part order differs')end
 end
 local source=assert(getFilenameOfClosure(callback));assert(source:match(bulk and'BulkFirearms.lua$'or'ActionQueueWeaponUpgrades.lua$'),'attachment UI callback changed')
 option.onSelect(option.target,option.param1,option.param2,option.param3,option.param4,option.param5,option.param6,option.param7,option.param8);menu:hideAndChildren()
 for _,action in ipairs(queue(s).queue)do track(s,action)end
 return{producer='ISInventoryPaneContextMenu.createMenu/'..(bulk and'BulkFirearms.queueAttachments'or'onUpgradeWeapon'),bodyType=bodyType(s),
  expectedBodyItemId=ids.gunId,selectedGunId=ids.gunId,selectedPartId=ids.partId,selectedPartIds=ids.partOrder or{ids.partId},
  menuExact=true,menuSource=source,bodySource=assert(getFilenameOfClosure(_G[bodyType(s)].complete)),noP4=not P4TidyUpMeister and not getActivatedMods():contains('P4TidyUpMeister')}
end
function C.tick(s,e,q)
 for _,action in ipairs(q.queue)do track(s,action)end
 local active=q.current;local row=active and track(s,active)
 if row and active.action and active:isStarted()then
  row.nativeRef=row.nativeRef or tostring(active.action)
  row.runningTicks=(row.runningTicks or 0)+1;row.duration=active.maxTime
  e.bodyProgress=true;e.bodyDuration=active.maxTime;e.bodyItemId=s.ids.gunId
 end
 local stage=F.stopStage(s.ids.case)
 if not stage then
  if active and active.Type=='ISDrinkFluidAction'and active.item and active.item:getID()==s.ids.tailId and active.action and active:isStarted()and not e.tailGate then
   local actual=assert(F.snapshot(s));local expected=F.expected(s.ids,2,false,s.ids.primaryId,s.ids.secondaryId,false)
   assert(Base.same(actual,expected),'native independent tail overtook attachment payments or returns')
   e.tailGate={snapshot=actual,completed=true}
  end
  return
 end
 if e.canceled then
  e.nativeDrained=s.stopAction.action==s.stopNative and not s.player:getCharacterActions():contains(s.stopNative)and q:indexOf(s.stopAction)==-1
  local gun=assert(s.player:getInventory():getItemWithIDRecursiv(s.ids.gunId))
  e.nativeStopCleanup=e.nativeDrained and gun:getJobDelta()==0
  if stage=='pickup'then e.nativeStopCleanup=e.nativeStopCleanup and s.stopAction.started==false and s.stopAction.item:getJobDelta()==0 end
  e.nativeStop=e.nativeStopCleanup and not e.stopCommitted
  return
 end
 local action=stage=='prep'and s.equip or s.bodies[stage=='second'and 2 or 1]
 if stage=='pickup'then
  action=nil
  for _,candidate in ipairs(q.queue)do
   if candidate.Type=='ISInventoryTransferAction'and candidate.item and candidate.item:getID()==s.ids.toolId and candidate.destContainer==s.player:getInventory()then action=candidate;break end
  end
 end
 if not action or q.current~=action or not action.action or not action:isStarted()then return end
 local ack=PZSurvivorToolkit.ActionQueueAcknowledgements
 if stage~='pickup'then s.stopReceipt=s.stopReceipt or ack.capture(action)end
 if stage~='pickup'and isClient()and(not s.stopReceipt or ack.observe(action,s.stopReceipt)~='started')then return end
 if stage=='prep'then e.equipNative.nativeRef=e.equipNative.nativeRef or tostring(action.action)end
 local before=assert(F.snapshot(s));local paid=stage=='second'and 1 or 0
 local primary,secondary=F.stopHands(s.ids,stage)
 if not F.install(s.ids.case)and stage~='prep'and stage~='pickup'then
  assert(before.secondary==false or before.secondary==s.ids.secondaryId,'foreign native stopped secondary');secondary=before.secondary
 end
 assert(Base.same(before,F.expected(s.ids,paid,stage=='pickup'and'gun'or true,primary,secondary,false)),'stop missed exact collected gear, earned grip or paid part prefix')
 if stage~='prep'and stage~='pickup'then assert(e.equipNative.completed,'body stop lacks native screwdriver equip')end
 if stage=='second'then assert(e.bodies[1].completed,'second stop lacks first native payment')end
 s.stopAction=action;s.stopNative=action.action
 e.cancelBefore=before;e.cancelStage=stage;e.canceled=true;e.cancelEntrypoint='ISBaseTimedAction.forceStop'
 e.cancelNativeRef=tostring(action.action);e.cancelType=action.Type;e.cancelStopSource=assert(getFilenameOfClosure(action.stop));e.cancelDuration=action.maxTime
 assert(e.cancelStopSource:match(action.Type..'.lua$'),'native attachment stop replaced')
 if stage=='pickup'then
  local function count(container,id)local n=0;local items=container:getItems();for i=0,items:size()-1 do if items:get(i):getID()==id then n=n+1 end end;return n end
  e.pickupNative={type=action.Type,itemId=s.ids.toolId,nativeRef=tostring(action.action),nativeSource=assert(getFilenameOfClosure(action.start)),
   allocated=action.action~=nil and action.started==true,transactionId=action.transactionId,
   source=tostring(action.srcContainer),destination=tostring(action.destContainer),sourceCount=count(action.srcContainer,s.ids.toolId),destinationCount=count(action.destContainer,s.ids.toolId)}
  assert(e.pickupNative.allocated and e.pickupNative.sourceCount==1 and e.pickupNative.destinationCount==0,'native pickup already paid or unallocated')
 end
 if isClient()and stage~='pickup'then local r=s.stopReceipt;e.cancelStarted={protocol=1,player=s.player:getOnlineID(),transaction=r.transaction,kind=r.kind,token=r.token,state=r.state}end
 action:forceStop()
end
function C.done(s,e)
 C.tick(s,e,queue(s))
 if F.stopStage(s.ids.case)then
  assert(e.canceled and e.nativeStop and e.nativeDrained and e.nativeStopCleanup and not e.stopCommitted and not e.tailProgress,'attachment native stop committed, failed to drain or ran tail')
  if isClient()and F.stopStage(s.ids.case)~='pickup'then assert(#e.cancelReceipts==1 and e.cancelReceipts[1].state=='canceled','native attachment Host stop receipt missing')end
  local after=assert(F.snapshot(s));assert(after.primary==e.cancelBefore.primary and after.secondary==e.cancelBefore.secondary,'Canceled attachment work automatically changed exact stopped grip')
 else
  assert(e.tailGate,'explicit native independent tail missing')
  for i=1,2 do local row=assert(e.bodies[i]);assert(row.started and row.completed and(row.runningTicks or 0)>0,'bulk native attachment body did not run and finish')end
 end
 current=nil
end
return C
