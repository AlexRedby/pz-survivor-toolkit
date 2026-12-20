require 'ISUI/ISFirearmRadialMenu'
local F=require 'QueueFirearmRestoration'
local C={}
local Grouped=require 'QueueFirearmGroupedClient'
local bodies={['firearm-eject']='ISEjectMagazine',['firearm-insert']='ISInsertMagazine',['firearm-rack']='ISRackFirearm',
 ['firearm-reload']='ISReloadWeaponAction',['firearm-reload-chamber']='ISReloadWeaponAction',['firearm-unload']='ISUnloadBulletsFromFirearm',['firearm-radial-insert']='ISInsertMagazine',['firearm-smart-reload']='ISInsertMagazine'}
local callbacks={['firearm-eject']='onEjectMagazine',['firearm-insert']='onInsertMagazine',['firearm-rack']='onRackGun',
 ['firearm-reload']='onLoadBulletsIntoFirearm',['firearm-reload-chamber']='onLoadBulletsIntoFirearm',['firearm-unload']='onUnloadBulletsFromFirearm'}
for _,stage in ipairs({'prep','body','rack'})do for _,suffix in ipairs({'','-force'})do
 local case='firearm-insert-stop-'..stage..suffix;bodies[case]='ISInsertMagazine';callbacks[case]='onInsertMagazine'
end end
local current
local Stops=require 'QueueFirearmStopsClient'
local Ack=PZSurvivorToolkit.ActionQueueAcknowledgements
local chamberChild='ISChamberRound'
local function hands(player)
 local primary=player:getPrimaryHandItem()
 local secondary=player:getSecondaryHandItem()
 local inv=player:getInventory()
 return{primary=primary and primary:getID()or false,secondary=secondary and secondary:getID()or false,
  canonicalPrimary=primary~=nil and inv:getItemById(primary:getID())==primary}
end
function C.diagnostics(s)
 if F.grouped(s.ids.case)then return Grouped.diagnostics(s)end
 return{body=s.evidence and s.evidence.bodyNative or false,child=s.evidence and s.evidence.childNative or false,eject=s.evidence and s.evidence.ejectNative or false,
  reselection=s.evidence and s.evidence.reselection or false,secondEquip=s.evidence and s.evidence.secondEquip or false,
  secondUnload=s.evidence and s.evidence.secondUnload or false,tail=s.evidence and s.evidence.tailGate or false}
end
local function track(action)
 local s=current;if not s or action.character~=s.player then return end
 local evidence,ids=s.evidence,s.ids
 if evidence.reselection then
  local equip=action.Type=='ISEquipWeaponAction'
  local item=equip and action.item or action.gun
  if (equip or action.Type=='ISUnloadBulletsFromFirearm')and item and item:getID()==ids.gunId then
   local key=equip and 'secondEquip'or 'secondUnload'
   assert(not s[key]or s[key]==action,'duplicate second firearm action')
   s[key]=action
   evidence[key]=evidence[key]or{type=action.Type,itemId=item:getID(),nativeSource=getFilenameOfClosure(action.complete)}
   return evidence[key]
  end
 end
 local gun=action.gun
 if not gun or gun:getID()~=ids.gunId or gun:getFullType()~=ids.gunType
     or not isClient()and gun~=s.gun then return end
 if action==s.body then return evidence.bodyNative end
 if action==s.eject then return evidence.ejectNative end
 local expected=F.chamber(ids.case)and chamberChild or F.insert(ids.case)and'ISRackFirearm'
 if expected and action.Type==expected then
  assert(not s.child or s.child==action,'duplicate native firearm continuation');s.child=action
  if not evidence.childNative then
   evidence.childNative={type=action.Type,itemId=action.gun:getID(),nativeSource=getFilenameOfClosure(action.complete),
    sameOperation=action.toolkitQueueOperation==s.body.toolkitQueueOperation and action.toolkitQueueOperation~=nil,initiallyQueued=false}
  end
  return evidence.childNative
 end
end
Events.OnServerCommand.Add(function(module,command,args)
 local s=current;local child=s and s.child
 if s and module=='ModToolRestorationTest' and command=='DeniedReturn'then
  assert(s.evidence.refusal and not s.evidence.refusal.capacity and args.case==s.ids.case)
  s.evidence.refusal.capacity=args
  return
 end
 if not isClient()or not child or not F.chamber(s.ids.case)or module~='PZSurvivorToolkitActions'or command~='State'or type(args)~='table'
  or args.protocol~=1 or args.kind~=chamberChild or args.player~=s.player:getOnlineID()
  or args.transaction~=child.toolkitNativeTransaction then return end
 local row=s.evidence.childNative
 local packet={protocol=args.protocol,player=args.player,transaction=args.transaction,kind=args.kind,token=args.token,state=args.state}
 if args.state=='started'then
  local record=Ack.capture(child)
  assert(record and record.token==args.token and Ack.observe(child,record)=='started'and not row.startedReceipt,'native chamber Started was not accepted once for the exact child')
  s.childReceipt=record;row.startedReceipt=packet
 elseif s.childReceipt and args.token==s.childReceipt.token then
  assert(not row.terminalReceipt and Ack.observe(child,s.childReceipt)==args.state,'native chamber terminal did not settle the captured child')
  row.terminalReceipt=packet
 end
end)
assert(PZSurvivorToolkit.ActionQueueLifecycle.registerObserver('fixture-firearm-native',{
 started=function(action)
  local s=current
  if s then Stops.started(s,action)end
  if s and(s.ids.case=='firearm-smart-reload'or F.chamber(s.ids.case))and action.character==s.player then
   if action.Type=='ISEquipWeaponAction'and F.chamber(s.ids.case)and action.item:getID()==s.ids.gunId and not s.evidence.reselection then
    local before=hands(s.player)
    assert(before.primary==s.ids.primaryId and before.secondary==s.ids.secondaryId and before.canonicalPrimary,
     'shotgun seed changed before first native equip')
   elseif action.Type=='ISEquipWeaponAction'and not F.chamber(s.ids.case)then
    s.evidence.equipStarts[#s.evidence.equipStarts+1]={itemId=action.item and action.item:getID()or false,primary=action.primary==true,twoHands=action.twoHands==true,at=getTimestampMs()}
   elseif action.Type=='ISInventoryTransferAction'and action.item and action.item:getID()==s.ids.gunId and action.srcContainer==s.player:getInventory()
    and not(s.ids.case=='firearm-return-unload'and s.evidence.reselection)then
    assert(not s.evidence.returnGate,'duplicate firearm return start')
    s.returnAction=action
    local child=s.evidence.childNative
    s.evidence.returnGate={at=getTimestampMs(),childCompleted=child and child.completed==true,source=tostring(action.srcContainer),destination=tostring(action.destContainer)}
    if F.chamber(s.ids.case)and isClient()then
     s.evidence.returnGate.childTerminal=s.childReceipt and Ack.observe(s.child,s.childReceipt)or false
    end
   end
  end
  local row=track(action);if not row then return end
  row.started=true;row.startedAt=getTimestampMs();row.handsAtStart=hands(action.character);row.nativeRef=action.action and tostring(action.action)or false
  if s and action==s.child and F.chamber(s.ids.case)then
   local inv=s.player:getInventory();local gun=assert(inv:getItemById(s.ids.gunId));local spare
   for _,id in ipairs(s.ids.bulletIds)do if inv:getItemById(id)then assert(not spare,'parent reload did not pay its round');spare=id end end
   assert(s.player:getPrimaryHandItem()==gun and not gun:isRoundChambered()
    and gun:getCurrentAmmoCount()==s.ids.tubeCapacity and spare,'chamber child did not follow one exact tube load')
   if F.refused(s.ids.case)then
    s.evidence.refusal={}
    sendClientCommand(s.player,'ModToolRestorationTest','DenyReturn',{case=s.ids.case,gun=s.ids.gunId})
   end
   row.tubeAtStart=gun:getCurrentAmmoCount();row.chamberedAtStart=gun:isRoundChambered();row.spareAtStart=spare
  end
 end,
 begin=function(action,boundary)
  if current then Stops.boundary(current,action,boundary,false)end
  local row=track(action);if not row or boundary~='perform'then return false end
  row.performRef=action.action and tostring(action.action)or false;return true
 end,
 finish=function(action,boundary,succeeded)
  if current then Stops.boundary(current,action,boundary,succeeded)end
  local row=track(action);if not row or boundary~='perform'then return end
  row.completed=succeeded==true and row.nativeRef~=false and row.performRef==row.nativeRef
  row.finishedAt=getTimestampMs();row.handsAtFinish=hands(action.character);row.elapsedMs=row.startedAt and row.finishedAt-row.startedAt or 0
 end,
}))
local function find(menu,callback,p,gun,mag)
 local found
 for _,option in ipairs(menu.options)do
  if option.onSelect==callback and (callback==ISInventoryPaneContextMenu.OnTwoHandsEquip
   and option.param1==p:getPlayerNum()and ISInventoryPane.getActualItems(option.target)[1]==gun
   or option.target==p and option.param1==gun and(not mag or option.param2==mag))then
   assert(not found,'duplicate exact native firearm menu option');found=option
  end
  if option.subOption then local nested=find(menu:getSubMenu(option.subOption),callback,p,gun,mag)
   if nested then assert(not found,'duplicate nested firearm option');found=nested end
  end
 end
 return found
end
local function selectMenu(p,gun,mag,name)
 local callback=assert(ISInventoryPaneContextMenu[name])
 local menu=ISInventoryPaneContextMenu.createMenu(p:getPlayerNum(),true,{gun},0,0,getPlayerInventory(p:getPlayerNum()).inventoryPane)
 local option=assert(find(menu,callback,p,gun,mag),'actual exact native firearm option missing: '..name)
 assert(not option.notAvailable,'native firearm option unavailable')
 local source=assert(getFilenameOfClosure(callback))
 if name~='OnTwoHandsEquip'then assert(source:match('ActionQueueFirearmRestoration.lua$'),'own firearm context binding unavailable')end
 option.onSelect(option.target,option.param1,option.param2,option.param3,option.param4,option.param5,option.param6,option.param7,option.param8)
 menu:hideAndChildren()
 return source
end
-- The native callback removes the transaction. Observe the rejection first,
-- then the exact notice before the next menu operation can change the grip.
function C.transferStop(s,action,native,point,returned,transfer)
 if s~=current or action~=s.returnAction or not F.refused(s.ids.case)then return end
 local r=s.evidence.refusal
 local p=s.player
 local q=ISTimedActionQueue.getTimedActionQueue(p)
 local tx=action.transactionId
 assert(action.action==native and action.item:getID()==s.ids.gunId and not r.returned)
 if point=='entry'then
  local waiting=s.request
  local tail=q.queue[#q.queue]
  assert(r.capacity and not r.entry and #q.queue==(waiting and 3 or 2) and tail.Type=='ISDrinkFluidAction')
  assert(not waiting or q.queue[2]==waiting and not waiting.action and PZSurvivorToolkit.ActionQueueOperations.isCommand(waiting))
  local req=assert(PZSurvivorToolkit.ActionQueueSettlement.nativeRequestState(action))
  assert(req.phase=='submitted'and req.sourceExact and not req.ambiguous and req.transaction==tx and req.id==s.ids.gunId
   and req.nativeHandle and req.currentHandle and not req.wireAmbiguous,'rejected shotgun transaction is not current')
  transfer.nativeRef=tostring(native)
  r.entry={at=getTimestampMs(),tx=tx,nativeRef=tostring(native),current=q.current==action and q.queue[1]==action,
   rejected=isItemTransactionRejected(tx)==true,done=isItemTransactionDone(tx)==true,
   root=p:getInventory():getItemById(s.ids.gunId)==action.item and action.item:getContainer()==action.srcContainer,
   waiting=waiting and waiting.toolkitFirearmBody or false,tail=tail.item:getID()}
 else
  assert(point=='returned'and r.entry)
  r.returned={at=getTimestampMs(),tx=tx,nativeRef=tostring(native),ok=returned}
  local failures=PZSurvivorToolkit.ActionQueueSettlement.blockedReturns(p)
  assert(#failures==1,'rejected return did not retain a notice')
  local row=failures[1]
  s.blockedId=row.id
  r.blocked={itemId=row.itemId,itemType=row.itemType,state=row.state,reason=row.reason}
 end
end
local function reselect(s,action)
 if s.evidence.reselection or action~=s.returnAction or not action or not action.action or not action:isStarted()then return end
 local delta=action:getJobDelta()
 local refusal=s.evidence.refusal
 -- An immediate refusal has no positive progress. Wait for submission,
 -- and require an unresolved native request at the exact menu choice.
 if refusal then
  if not action.started or not action.transactionId or action.transactionId==0 then return end
  assert(refusal.capacity and not isItemTransactionRejected(action.transactionId)and not isItemTransactionDone(action.transactionId))
 elseif delta<=0 or delta>=1 then return end
 local p,ids=s.player,s.ids
 local inv=p:getInventory()
 local gun=assert(inv:getItemById(ids.gunId),'return already moved the selected gun')
 assert(action.item==gun and action.destContainer==inv:getItemById(ids.bagId):getItemContainer(),'wrong active shotgun return')
 local name=F.equip(ids.case)and 'OnTwoHandsEquip'or 'onUnloadBulletsFromFirearm'
 s.evidence.reselection={callback=name,itemId=gun:getID(),at=getTimestampMs(),delta=delta,nativeRef=tostring(action.action),
  source=tostring(action.srcContainer),destination=tostring(action.destContainer)}
 if refusal then
  s.evidence.reselection.transaction=action.transactionId
  s.evidence.reselection.pending=true
 end
 selectMenu(p,gun,nil,name)
 local q=ISTimedActionQueue.getTimedActionQueue(p)
 local request=q.queue[#q.queue]
 s.request=request
 assert(q.current==action and q.queue[1]==action and request~=action
  and request.toolkitQueueOperation~=action.toolkitQueueOperation
  and PZSurvivorToolkit.ActionQueueOperations.isCommand(request),'selection replaced or joined the started transfer')
 if name=='OnTwoHandsEquip'and s.evidence.editor then
  assert(not PZSurvivorToolkit.ActionQueuePolicy.cancelReason(q,request),'waiting re-equip is not cancelable at the end of the queue')
 end
 p:getStats():set(CharacterStat.THIRST,.8);p:getMoodles():Update()
 if isClient()then syncPlayerStats(p,SyncPlayerStatsPacket.getBitMaskForStat(CharacterStat.THIRST))end
 ISInventoryPaneContextMenu.onDrinkFluid(assert(inv:getItemById(ids.tailId)),1,p)
end
function C.produce(s,evidence)
 if F.grouped(s.ids.case)then return Grouped.produce(s,evidence)end
 local p,ids=s.player,s.ids;local inv=p:getInventory();local gun=assert(inv:getItemWithIDRecursiv(ids.gunId))
 assert(SandboxVars.FirearmJamMultiplier==0,'test sandbox requires deterministic native rack ammunition outcome')
 local mag=ids.magazineId and assert(inv:getItemWithIDRecursiv(ids.magazineId))or nil
 s.initialCase=F.chamber(ids.case)and 'firearm-reload-chamber'or ids.case
 if F.reselect(ids.case)then evidence.tailQueued=true end
 s.gun=gun;s.evidence=evidence;current=s;Stops.prepare(s)
 local source,producer
 if ids.case=='firearm-smart-reload'then
  assert(getActivatedMods():contains('SmartRadialMenu'),'installed SmartRadial required')
  require 'SRMRadialMenu';require 'SRMSliceActions'
  assert(gun:getContainer()~=inv and p:getPrimaryHandItem()~=gun,'SmartRadial borrowed-gun seed differs')
  local menu=SRMMenuObject:new(0,0,100,200,p:getPlayerNum())
  local builder=assert(SRMRadialMenu.weaponAction);evidence.builderSource=assert(getFilenameOfClosure(builder))
  assert(evidence.builderSource:match('SRMSliceActions.lua$'),'actual SmartRadial weapon builder unavailable')
  builder(p,gun,menu,nil,{gun});local chosen
  for i,slice in ipairs(menu.slices)do
   if slice.text==getText('ContextMenu_Reload')and slice.item==gun then assert(not chosen,'duplicate SmartRadial combined reload');chosen=i end
  end
  assert(chosen,'actual SmartRadial combined reload slice unavailable')
  source=assert(getFilenameOfClosure(menu.slices[chosen].command[1]));assert(source:match('SRMSliceActions.lua$'),'SmartRadial reload callback replaced')
  evidence.equipStarts={}
  menu:executeRadialMenuSliceCommand(chosen);menu:undisplay()
  producer='SRMRadialMenu.weaponAction/Reload'
 elseif ids.case=='firearm-radial-insert'then
  assert(p:getPrimaryHandItem()==gun,'radial requires exact held firearm')
  local radial=ISFirearmRadialMenu:new(p);radial:fillMenu();local menu=getPlayerRadialMenu(p:getPlayerNum());local chosen
  for _,slice in ipairs(menu.slices)do local command=slice.command
   if command[1]and command[2]and command[2].Type=='CInsertMagazine'then assert(not chosen,'duplicate native radial insert');chosen=command end
  end
  assert(chosen and chosen[2]:getWeapon()==gun,'actual native radial insert slice unavailable')
  source=assert(getFilenameOfClosure(chosen[1]));assert(source:match('ISFirearmRadialMenu.lua$'),'radial invoke replaced')
  chosen[1](chosen[2],chosen[3],chosen[4],chosen[5],chosen[6],chosen[7]);menu:undisplay()
  producer='ISFirearmRadialMenu.fillMenu/CInsertMagazine'
 else
  local name=assert(callbacks[s.initialCase])
  source=selectMenu(p,gun,mag,name)
  producer='ISInventoryPaneContextMenu.createMenu/'..name
 end
 for _,action in ipairs(ISTimedActionQueue.getTimedActionQueue(p).queue)do
  if ids.case=='firearm-smart-reload'and action.Type=='ISEjectMagazine'then
   assert(not s.eject,'duplicate combined reload eject');s.eject=action
  end
  if action.Type==bodies[s.initialCase]then assert(not s.body,'duplicate firearm body');s.body=action end
  assert(not(F.insert(ids.case)and action.Type=='ISRackFirearm'),'insert rack must be created by actual native completion')
  assert(not(F.chamber(ids.case)and(action.Type==chamberChild or action.Type=='ISRackFirearm')),'reload chamber child must be created by actual native completion')
 end
 local body=assert(s.body,'native firearm body missing');assert(body.gun==gun and(not mag or body.magazine==mag),'native firearm exact selection differs')
 local nativeSource=assert(getFilenameOfClosure(body.complete));assert(nativeSource:match(body.Type..'.lua$'),'native firearm complete replaced')
 evidence.bodyNative={type=body.Type,itemId=ids.gunId,nativeSource=nativeSource}
 if ids.case=='firearm-smart-reload'then
  local eject=assert(s.eject,'combined reload eject missing');assert(eject.gun==gun,'combined reload targets differ')
  evidence.ejectNative={type=eject.Type,itemId=ids.gunId,nativeSource=getFilenameOfClosure(eject.complete),sameOperation=eject.toolkitQueueOperation==body.toolkitQueueOperation and body.toolkitQueueOperation~=nil}
 end
 return{producer=producer,jamMultiplier=SandboxVars.FirearmJamMultiplier,bodyType=body.Type,expectedBodyItemId=ids.gunId,selectedGunId=ids.gunId,selectedMagazineId=ids.magazineId or false,
  menuExact=true,menuSource=source,bodySource=nativeSource,noP4=not P4TidyUpMeister and not getActivatedMods():contains('P4TidyUpMeister')}
end
-- Measure once with the gun held and once after restoration, before the
-- independent drink changes the bottle. Only use the actual loose outputs.
local function unloadWeight(s,gun)
 local p,ids=s.player,s.ids
 local inv=p:getInventory()
 local weights=PZSurvivorToolkit.ActionQueueWeights
 assert(weights.factoryFree(inv),'unsafe inventory weight probe')
 local capacity,lower=weights.capacity(inv,p)
 assert(capacity==lower and capacity==inv:getCapacityWeight(),'native root capacity differs')
 local bag=assert(inv:getItemById(ids.bagId))
 local function carried(id)
  local item=assert(inv:getItemById(id))
  return p:isEquipped(item)and item:getEquippedWeight()or item:getUnequippedWeight()
 end
 local raw,minimum=weights.unequipped(gun)
 assert(raw==minimum and raw==gun:getUnequippedWeight(),'inexact firearm weight')
 return {total=p:getInventoryWeight(),gun=raw,held=gun:getEquippedWeight(),body=gun:getActualWeight(),
  hands=carried(ids.primaryId)+carried(ids.secondaryId),bag=bag:getEquippedWeight(),
  contents=bag:getItemContainer():getCapacityWeight(),retained=1-bag:getWeightReduction()/100,
  count=gun:getCurrentAmmoCount(),chamber=gun:isRoundChambered()}
end

local function verifyUnloadWeight(s,gun,returned)
 local before=assert(s.unloadWeight,'missing held firearm weight')
 local after=unloadWeight(s,gun)
 local ids=s.ids
 local count,loose,unit=0,0,nil
 local items=s.player:getInventory():getItems()
 for i=0,items:size()-1 do
  local item=items:get(i)
  if item:getFullType()==ids.ammoType then
   assert(not ids.owned[tostring(item:getID())]and item:getCurrentUses()==1,'unexpected loose ammunition')
   unit=unit or item:getUnequippedWeight()
   assert(unit>0 and unit==item:getUnequippedWeight(),'loose ammunition weight differs')
   count=count+1;loose=loose+unit
  end
 end
 assert(count==before.count and count>0 and after.count==0 and before.chamber==after.chamber,'unload payment differs')
 local function close(label,actual,expected)
  -- Native inventory totals accumulate in binary32.
  assert(math.abs(actual-expected)<0.0001,label..' weight '..tostring(actual)..' expected '..tostring(expected))
 end
 close('released rounds',before.gun-after.gun,loose)
 close('retained chamber',after.gun-after.body,after.chamber and unit or 0)
 local stowed=returned and after.gun or 0
 close('bag contents',after.contents-before.contents,stowed)
 close('worn bag',after.bag-before.bag,stowed*before.retained)
 local placed=returned and stowed*before.retained or after.gun
 close('carried',after.total-before.total,loose+placed-before.held+after.hands-before.hands)
 print('[FIREARM_WEIGHT] '..ids.case..' held='..before.held..' loose='..loose..' placed='..placed..' delta='..(after.total-before.total))
 s.weightVerified=true
end

function C.tick(s,evidence,queue)
 if F.grouped(s.ids.case)then return Grouped.tick(s,evidence,queue)end
 if F.reselect(s.ids.case)then reselect(s,queue.current)end
 for _,action in ipairs(queue.queue)do track(action)end
 local action=queue.current;local row=action and track(action)
 if action and action.Type=='ISDrinkFluidAction'and action.item and action.item:getID()==s.ids.tailId and action.action and action:isStarted()and not evidence.tailGate then
  local gun=assert(s.player:getInventory():getItemWithIDRecursiv(s.ids.gunId))
  local origin=s.ids.case=='firearm-radial-insert'and s.player:getInventory()or assert(require('QueueMedicalMusicRestoration').find(s.player,s.ids.bagId)):getItemContainer()
  local childExpected=F.insert(s.ids.case)or F.chamber(s.ids.case)
  evidence.tailGate={at=getTimestampMs(),hands=hands(s.player),gunReturned=gun:getContainer()==origin,childCompleted=not childExpected or evidence.childNative and evidence.childNative.completed==true}
  local returned=not F.equip(s.ids.case)and not F.refused(s.ids.case)
  assert(evidence.tailGate.gunReturned==returned and evidence.tailGate.childCompleted,'independent tail overtook firearm return or native child')
  if F.unload(s.ids.case)or s.ids.case=='firearm-unload'then verifyUnloadWeight(s,gun,returned)end
 end
 if row and action.action and action:isStarted()then
  if action.Type=='ISUnloadBulletsFromFirearm'and not s.unloadWeight then
   local gun=assert(s.player:getInventory():getItemById(s.ids.gunId))
   assert(s.player:getPrimaryHandItem()==gun,'unload started without the live firearm in hand')
   s.unloadWeight=unloadWeight(s,gun)
  end
  row.nativeRef=row.nativeRef or tostring(action.action)
  row.runningTicks=(row.runningTicks or 0)+1
  row.lastStartedAt=getTimestampMs()
  if action==s.body then
   evidence.bodyProgress=true;evidence.bodyDuration=action.maxTime;evidence.bodyItemId=s.ids.gunId
  end
 end
 Stops.tick(s,queue)
end
function C.done(s,evidence)
 if F.grouped(s.ids.case)then return Grouped.done(s,evidence)end
 if F.unload(s.ids.case)or s.ids.case=='firearm-unload'then assert(s.weightVerified,'missing unload weight check')end
 if F.stopStage(s.ids.case)then Stops.done(s);current=nil;return end
 if F.reselect(s.ids.case)then
  assert(evidence.reselection and evidence.secondEquip and evidence.secondEquip.completed,'in-flight selection failed to equip the shotgun')
  if F.unload(s.ids.case)then assert(evidence.secondUnload and evidence.secondUnload.completed,'second unload did not finish')end
 end
 if F.refused(s.ids.case)then
  assert(s.blockedId and evidence.refusal.returned,'no native return refusal observed')
  local rows=PZSurvivorToolkit.ActionQueueSettlement.blockedReturns(s.player)
  if #rows>0 then
   assert(#rows==1 and rows[1].id==s.blockedId and PZSurvivorToolkit.ActionQueueExecution.keepReturn(s.player,s.blockedId),
    'could not retire the refused shotgun return after completion')
  end
 end
 local body=evidence.bodyNative
 assert(body.started and body.completed and(body.runningTicks or 0)>0 and body.elapsedMs>0,'native firearm animation body did not actually run and finish')
 if F.insert(s.ids.case)or F.chamber(s.ids.case)then
  local child=assert(evidence.childNative,'actual native firearm continuation missing')
  assert(child.started and child.completed and(child.runningTicks or 0)>0 and child.elapsedMs>0 and child.sameOperation,'native firearm child lost operation ancestry or real execution')
  if F.chamber(s.ids.case)then
   assert(evidence.returnGate and evidence.returnGate.childCompleted,'borrowed shotgun did not return after its native child')
   if isClient()then
    assert(child.startedReceipt and child.terminalReceipt and child.terminalReceipt.state=='completed'
     and evidence.returnGate.childTerminal=='completed','Host return did not await the exact chamber terminal')
   end
   evidence.chamberXP=F.chamberReward(s)
  end
 end
 if s.ids.case=='firearm-smart-reload'then
  local eject=assert(evidence.ejectNative);assert(eject.started and eject.completed and(eject.runningTicks or 0)>0 and eject.sameOperation,'combined eject did not run in shared operation')
  assert(evidence.returnGate and evidence.returnGate.childCompleted,'combined firearm returned before native rack')
 end
 current=nil
end
return C
