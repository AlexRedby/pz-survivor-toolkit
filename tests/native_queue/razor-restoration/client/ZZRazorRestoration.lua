require 'PZSurvivorToolkit/ActionQueuePanel'
require 'XpSystem/ISUI/ISCharacterScreen'
require 'ISUI/ISInventoryPaneContextMenu'
local Razor=require 'PZSurvivorToolkit/ActionQueueRazorRestoration'
local F=require 'QueueRazorRestoration'
local P=require 'QueueEnergyPlacement'
local JSON=require 'QueueHealthEvents'
local config=require 'QueueTestSelection'
local T=PZSurvivorToolkit
local editorOff=config.options and config.options.queue_editor_enabled==false
local editorTicks=0
local handDelay=config.options and config.options.razor_hand_ack_delay_ms~=nil
local handAuthority
local Proof=require 'PZSurvivorToolkit/SourceProof'
-- Select the fixture character before ZZStartup advances the creation menu.
Events.OnPreUIDraw.Add(function()
 if isIngameState() then return end
 local main=MainScreen and MainScreen.instance
 local panel=main and main.charCreationMain
 if not panel or not panel.genderCombo or not main.desc or not main.avatar then return end
 if main.desc:isFemale() or panel.genderCombo.selected~=2 then
  assert(Proof.closure(panel.onGenderSelected,'CharacterCreationMain.lua'),'native character creation callback unavailable')
  panel.genderCombo.selected=2
  panel:onGenderSelected(panel.genderCombo)
 end
end)
local Approach=T.ActionQueueApproach
local isContainerApproach=Approach and Approach.isContainer
local phase,index,since='prepare',1,getTimestampMs()
local started,ready,done=false,false,false
local state,authority,previous,ids,receipt,placement,placing,placementProof,quiet,beltRequested,beltTraceAt,beltClientWorn,beltClientConfigured
local evidence,actions,tracks,order={},{},{},{}
local menu,cutMenu,primaryMenu,nativeMethods
local originReceipt,originRequestedAt,heavyReceipt,heavyRequestedAt
local observeCancelStop,observePickupStop
local function originCase()return F.sharedCase(ids.case)and not F.sharedStepCase(ids.case)or ids.case=='full-origin'or ids.case=='unavailable-origin'or ids.case=='keep-return'end
local function q()return ISTimedActionQueue.getTimedActionQueue(getPlayer())end
local function empty()return #q().queue==0 and not getPlayer():hasTimedActions()end
local function raw(event,row)print('[RAZOR_RESTORATION] '..event..' '..JSON.encode(row))end
local function emit(row)row.suite='razor-restoration';row.actor='client1';row.kind=config.kind;row.mode=config.mode;JSON.emit(row)end
local waitingFor,observedBaseline,inventory,inventorySent
local function fail(reason)
 if done then return end
 done=true
 local failure={case=config.cases[index],phase=phase,error=tostring(reason),waitingFor=waitingFor,actual=observedBaseline}
 if phase=='running' and state then
  -- Inspect only on failure, after recording the original error. A native
  -- action can be done while its inventory or hand replica is still different.
  local ok,detail=pcall(function()
   failure.waitingFor=empty() and 'final-state' or 'queue'
   failure.current=q().current and q().current.Type or false
   failure.expected=F.expected(state.ids,false)
   failure.actual=F.snapshot(state)
  end)
  if not ok then failure.snapshotError=tostring(detail) end
 end
 raw('FAILED',failure)
 print('[QUEUE_TEST] FAIL razor-restoration '..tostring(reason));emit({event='failure',id=config.cases[index],error=tostring(reason)})
end
local function checkEditor()
 if not editorOff then return end
 local option=PZAPI.ModOptions:getOptions('PZSurvivorToolkit'):getOption('ActionQueue'):getValue()
 local setting=T.Settings.actionQueue()
 assert(option==false and setting==false,'queue editor enabled during editor-off native restore')
 return option,setting
end
local function observeEditor(boundary,action)
 if not editorOff then return end
 local option,setting=checkEditor()
 local observation={boundary=boundary,at=getTimestampMs(),option=option,setting=setting,ticks=editorTicks,actionRef=action and tostring(action)or false}
 evidence.editor[#evidence.editor+1]=observation;raw('EDITOR',{case=ids.case,observation=observation})
end
local function exactApproach(action)
 assert(T.ActionQueueApproach==Approach and Approach.isContainer==isContainerApproach
  and Proof.closure(isContainerApproach,'ActionQueueApproach.lua'),'container approach predicate binding changed')
 local bag=F.find(getPlayer(),ids.bag.id)or state and state.bag
 assert(bag and bag:getID()==ids.bag.id and bag:getFullType()==ids.bag.type,'exact origin bag observation unavailable')
 return isContainerApproach(action,bag:getItemContainer(),getPlayer())==true
end
local function role(action)
 if F.sharedCase(ids.case)and action.Type=='ISCutHair'then return 'second'end
 if action.Type==(ids.case=='cut-hair-scissors'and'ISCutHair'or'ISTrimBeard')then return 'trim'end
 if action.Type=='ISReadABook'then return editorOff and ids.case=='heavy-stone-anvil-cancel'and not evidence.tailResubmitted and'stoppedTail'or'tail'end
 if F.beltCase(ids.case)and action.Type=='ISDetachItemHotbar'then return 'slotDetach'end
 if F.beltCase(ids.case)and action.Type=='ISAttachItemHotbar'then return 'slotAttach'end
 if F.heavyCase(ids.case)and action.Type=='ISInventoryTransferAction'and action.item and action.item:getID()==ids.items.previous.id then return'heavyPickup'end
 if action.Type=='ISInventoryTransferAction'and action.item and action.item:getID()==ids.items.razor.id then
  return action.destContainer==getPlayer():getInventory()and'pickup'or'returned'
 end
 if ids.case=='empty-primary'and action.Type=='ISUnequipAction'and action.item and action.item:getID()==ids.items.razor.id then return 'restore'end
 if action.Type=='ISEquipWeaponAction'and action.item then
  for name,spec in pairs(ids.items)do if action.item:getID()==spec.id then
   return({razor='preparationEquip',previous='restore',replacement='explicitEquip'})[name]or'unknown'
  end end
 end
 if action.Type=='ISQueueActionsAction'then
  if exactApproach(action)then return 'approach'end
  if F.beltPendingCase(ids.case)and not actions.trim then return 'pendingCheck'end
  return 'command'
 end
 return 'unknown'
end
local function track(action)
 if tracks[action]then
  local row=tracks[action]
  assert(row.operation==action.toolkitQueueOperation,'native grooming action operation changed after capture')
  return row
 end
 local name=role(action);assert(name~='unknown','unexpected native producer action '..tostring(action.Type))
 if name~='command'then assert(not actions[name]or actions[name]==action,'duplicate exact native action '..name);actions[name]=action end
 local row={role=name,type=action.Type,actionRef=tostring(action),operationRef=tostring(action.toolkitQueueOperation),itemId=action.item and action.item:getID()or false,
  constructorDuration=action.maxTime,fromHotbar=action.fromHotbar==true,hairStyle=action.Type=='ISCutHair'and action.hairStyle or nil,sourceRef=action.srcContainer and tostring(action.srcContainer)or false,allocated=false,started=false,progress=false,events={},ack={},transfers={}}
 if action.Type=='ISEquipWeaponAction'then row.equipPrimary=action.primary==true;row.equipTwoHands=action.twoHands==true end
 row.actor,row.queue,row.root,row.item,row.operation=action.character,q(),action.character:getInventory(),action.item,action.toolkitQueueOperation
 row.source,row.destination=action.srcContainer,action.destContainer
 tracks[action]=row;order[#order+1]=row
 raw('ACTION',{case=ids.case,action={role=name,type=row.type,actionRef=row.actionRef,itemId=row.itemId,constructorDuration=row.constructorDuration,fromHotbar=row.fromHotbar,hairStyle=row.hairStyle,equipPrimary=row.equipPrimary,equipTwoHands=row.equipTwoHands}})
 return row
end
local function itemIdentity(action,row,boundary)
 if row.itemId==false then return{exact=true,state='none',canonical=true}end
 local current=action.item;local canonical=F.find(row.actor,row.itemId)
 local original=row.item
 local exact=current~=nil and current:getID()==row.itemId and original~=nil and current:getFullType()==original:getFullType()
 if current~=nil then
  assert(exact and(current==original or current==row.boundItem or current==canonical),row.role..'/'..boundary..': foreign item ID/type/reference')
  if current==canonical then row.boundItem=current end
 elseif not isClient()or(row.role~='pickup'and row.role~='returned'and row.role~='heavyPickup')then
  error(row.role..'/'..boundary..': missing exact native item')
 else
  local physical=F.transferSnapshot(state,row.role)
  local tx=action.transactionId
  local terminal=type(tx)=='number'and tx~=0 and isItemTransactionDone(tx)
  assert(physical.canonical and((physical.sourceCount==0 and physical.destinationCount==1 and terminal)or row.transferDone),row.role..'/'..boundary..': nil item without exact completed transfer/physical effect')
  exact=true
 end
 if current~=nil and row.role~='pickup'and row.role~='returned'and row.role~='heavyPickup'and action.action and q().current==action and action:isStarted()then
  assert(current==canonical,row.role..'/'..boundary..': started item is not exact current canonical replica')
 end
 return{exact=exact,state=current==nil and'nil'or current==original and'original'or'canonical-replica',canonical=current==canonical}
end
local function transferObservation(action,row,boundary)
 if row.role~='pickup'and row.role~='returned'and row.role~='heavyPickup'then return end
 if boundary=='poll'and q().current~=action and(not row.started or row.transferDone)then return end
 local identity=itemIdentity(action,row,boundary);local physical=F.transferSnapshot(state,row.role)
 local transaction=action.transactionId or 0
 local done=isClient()and transaction~=0 and isItemTransactionDone(transaction)or false
 local rejected=isClient()and transaction~=0 and isItemTransactionRejected(transaction)or false
 local duration=isClient()and transaction~=0 and getItemTransactionDuration(transaction)or false
 if done then row.transferDone=true end
 local sample={at=getTimestampMs(),boundary=boundary,transaction=transaction,done=done,rejected=rejected,duration=duration,
  physical=physical,itemState=identity.state,itemExact=identity.exact,itemCanonical=identity.canonical,
  nativeRef=tostring(action.action),operationRef=tostring(action.toolkitQueueOperation),
  nativeSame=action.action==row.native,actorSame=action.character==row.actor,operationSame=action.toolkitQueueOperation==row.operation,
  sourceSame=action.srcContainer==row.source,destinationSame=action.destContainer==row.destination,
  queueSame=ISTimedActionQueue.queues[row.actor]==row.queue,rootSame=row.actor:getInventory()==row.root}
 local last=row.transfers[#row.transfers]
 if not last or last.transaction~=transaction or last.done~=done or last.rejected~=rejected or last.itemState~=sample.itemState
  or last.boundary~=boundary or last.physical.destinationCount~=physical.destinationCount then
  row.transfers[#row.transfers+1]=sample;raw('TRANSFER',{case=ids.case,actionRef=row.actionRef,observation=sample})
 end
end
local function acknowledge(action,row,packet)
 if not isClient()or not action.action or row.role=='pickup'or row.role=='returned'or row.role=='heavyPickup'then return end
 local A=T.ActionQueueAcknowledgements
 if not row.receipt then row.receipt=A.capture(action)end
 if not row.receipt then return end
 local status
 if packet then
  -- A native queue reset retires the live lookup before its server reply can arrive.
  if packet.protocol~=1 or packet.player~=row.actor:getOnlineID() or packet.kind~=row.receipt.kind
   or packet.token~=row.receipt.token or packet.transaction~=row.receipt.transaction or packet.state=='started' then return end
  status=packet.state
 else
  if row.lastAck and row.lastAck~='started' then return end
  status=A.observe(action,row.receipt)
 end
 if not status or row.lastAck==status then return end
 row.lastAck=status
 local item={at=getTimestampMs(),state=status,transaction=action.toolkitNativeTransaction or false,kind=action.toolkitNativeKind or false,
  token=row.receipt.token or false,nativeRef=tostring(action.action),operationRef=tostring(action.toolkitQueueOperation),
  nativeSame=action.action==row.native,actorSame=action.character==row.actor and getPlayer()==row.actor,
  queueSame=ISTimedActionQueue.queues[row.actor]==row.queue and q()==row.queue,rootSame=row.actor:getInventory()==row.root,
  itemSame=itemIdentity(action,row,'ack').exact,itemCanonical=itemIdentity(action,row,'ack').canonical,operationSame=action.toolkitQueueOperation==row.operation}
 if packet then
  item.wire={protocol=packet.protocol,player=packet.player,transaction=packet.transaction,kind=packet.kind,token=packet.token,state=packet.state}
 end
 row.ack[#row.ack+1]=item;raw('ACK',{case=ids.case,actionRef=row.actionRef,observation=item})
end
assert(T.ActionQueueLifecycle.registerObserver('fixture-razor-restoration',{
 started=function(action)
  if phase~='running'or action.character~=getPlayer()then return end
  if observeCancelStop then observeCancelStop('before-next-admission',action)end
  if observePickupStop then observePickupStop(action)end
  local row=track(action)
  if F.restoreBoundaryCase(ids.case)and row.role=='returned'then
   local restore=assert(actions.restore);acknowledge(restore,assert(tracks[restore]))
  end
  row.admittedAt=getTimestampMs();observeEditor('native-admission',action)
  if F.beltPendingCase(ids.case)then row.admissions=(row.admissions or 0)+1 end
  if F.restoreBoundaryCase(ids.case)and row.role=='returned'then
   local restore=assert(actions.restore);local restored=assert(tracks[restore])
   evidence.restoreBoundary={at=getTimestampMs(),actionRef=restored.actionRef,nativeRef=tostring(restore.action),
    returnRef=row.actionRef,snapshot=F.snapshot(state)}
   raw('RESTORE_BOUNDARY',{case=ids.case,observation=evidence.restoreBoundary})
  end
  if F.sharedStepCase(ids.case)and row.role=='explicitEquip'then
   evidence.explicitBoundary={at=getTimestampMs(),actionRef=row.actionRef,snapshot=F.snapshot(state),debts=T.ActionQueueSettlement.blockedReturns(getPlayer())}
   raw('EXPLICIT_BOUNDARY',{case=ids.case,observation=evidence.explicitBoundary})
  end
  if row.role=='tail'then evidence.tailBoundary={at=getTimestampMs(),snapshot=F.snapshot(state),debts=T.ActionQueueSettlement.blockedReturns(getPlayer())}end
 end,
 begin=function(action,boundary)
  if phase~='running'or action.character~=getPlayer()then return end
  checkEditor();local row=track(action);if not row.native then row.native=action.action end
  transferObservation(action,row,'begin-'..boundary)
  row.events[#row.events+1]={boundary='begin',phase=boundary,at=getTimestampMs(),nativeRef=tostring(action.action)}
  return true
 end,
 finish=function(action,boundary,succeeded)
  if phase~='running'or action.character~=getPlayer()then return end
  checkEditor();local row=track(action);if not row.native then row.native=action.action end
  transferObservation(action,row,'finish-'..boundary)
  row.events[#row.events+1]={boundary='finish',phase=boundary,succeeded=succeeded==true,at=getTimestampMs(),nativeRef=tostring(action.action)}
  acknowledge(action,row)
 end,
}))
local function request(command)
 local args={case=config.cases[index],placement=placement,clientPlacement=placementProof,requestedAt=command=='ChangeHeavy'and heavyRequestedAt or originRequestedAt}
 if isClient()then sendClientCommand('RazorRestorationTest',command,args)
 elseif command=='Prepare'then authority=F.prepare(getPlayer(),args.case,placement,placementProof,previous);previous=nil;ids=authority.ids;if not F.beltCase(ids.case)then raw('PREPARED',ids)end
 elseif command=='ChangeHeavy'then heavyReceipt=F.removeHeavy(authority,heavyRequestedAt);raw('HEAVY_REMOVED',heavyReceipt)
 elseif command=='ChangeOrigin'then originReceipt=F.changeOrigin(authority,originRequestedAt);raw('ORIGIN',originReceipt)
 else receipt=assert(F.verify(authority),'SP exact physical authority differs');receipt.transfers=authority.transfers or{};receipt.heavyTransitions=authority.heavy or{};raw('VERIFIED',receipt)end
end
Events.OnServerCommand.Add(function(module,command,args)
 if editorOff and not done and phase=='running' and ids and ids.case=='heavy-stone-anvil-cancel'
  and module=='PZSurvivorToolkitActions' and command=='State' and type(args)=='table' then
  local trim=actions.trim
  if trim and evidence.control and tracks[trim].receipt then acknowledge(trim,tracks[trim],args) end
  return
 end
 if module~='RazorRestorationTest'or done then return end
 if command=='Failed'then fail(args.error)
 elseif args and args.case==config.cases[index]then
  if command=='Inventory'then
   if phase~='prepared'or inventory or ids or args.baseline then fail('unexpected razor inventory seed');return end
   inventory=args
  elseif command=='Prepared'or command=='BeltConfigured'then
   if not inventorySent or not F.same(args.bag,inventory.bag)or not F.same(args.items,inventory.items)then
    fail('authority changed razor seed after client receipt');return
   end
   ids=args
  elseif command=='Verified'then receipt=args elseif command=='OriginChanged'then originReceipt=args elseif command=='HeavyChanged'then heavyReceipt=args end
 end
end)
local function callbacksUnchanged()
 if ISCharacterScreen.onTrimBeard~=menu or ISCharacterScreen.onCutHair~=cutMenu or ISInventoryPaneContextMenu.OnPrimaryWeapon~=primaryMenu then return false end
 for class,methods in pairs(nativeMethods)do for name,callback in pairs(methods)do if class[name]~=callback then return false end end end
 return true
end
local function beltWaiting(gate,details)
 if beltTraceAt and getTimestampMs()-beltTraceAt<2000 then return end
 beltTraceAt=getTimestampMs();details=details or{};details.case=ids.case;details.gate=gate;raw('BELT_READY',details)
end
local function beltReady()
 if not F.beltCase(ids.case)then return true end
 local player=getPlayer();local tool=F.find(player,ids.items.razor.id);local belt=F.find(player,ids.items.belt.id)
 if not tool or not belt then
  beltWaiting('replicated-items',{tool=tool and tool:getID()or false,expectedTool=ids.items.razor.id,belt=belt and belt:getID()or false,expectedBelt=ids.items.belt.id});return false
 end
 local root=player:getInventory()
 if root:getItemById(tool:getID())~=tool or tool:getContainer()~=root or root:getItemById(belt:getID())~=belt or belt:getContainer()~=root then
  beltWaiting('canonical-root',{toolRoot=tool:getContainer()==root,beltRoot=belt:getContainer()==root});return false
 end
 if isClient()and not beltClientWorn then
  assert(phase=='prepared'and empty(),'client belt fixture setup escaped pre-menu boundary')
  -- Match the qualified equipment fixture: disposable replica setup uses the
  -- authority-created exact root provider before discovering its actual slots.
  player:setWornItem(belt:getBodyLocation(),belt);beltClientWorn=true
 end
 if player:getWornItem(belt:getBodyLocation())~=belt then
  local worn=player:getWornItem(belt:getBodyLocation())
  beltWaiting('provider-worn',{expected=belt:getID(),worn=worn and worn:getID()or false,sameReference=worn==belt});return false
 end
 local bar=getPlayerHotbar(player:getPlayerNum());if not bar then beltWaiting('native-hotbar');return false end
 bar:refresh();bar:reloadIcons()
 local index=bar:getThisSlotIndex('SmallBeltLeft');local slot=index and bar.availableSlot[index]
 local definition=slot and slot.def
 local mapped=definition and definition.attachments and definition.attachments[tool:getAttachmentType()]
 if not index or not definition or definition.type~='SmallBeltLeft'or slot.slotType~='SmallBeltLeft'or mapped~='Belt Left Screwdriver'then
  error('native left belt slot unavailable or incompatible: '..JSON.encode({index=index or false,kind=definition and definition.type or false,map=mapped or false}))
 end
 if not ids.beltConfigured then
  beltWaiting('authority-configure',{requested=beltRequested==true,index=index})
  if not beltRequested then
   beltRequested=true
   if isClient()then sendClientCommand('RazorRestorationTest','ConfigureBelt',{case=ids.case,slotIndex=index})
   else ids=F.configureBelt(authority,index);raw('PREPARED',ids)end
  end
  return false
 end
 if isClient()and not beltClientConfigured then
  assert(phase=='prepared'and empty()and index==ids.beltIndex,'replica belt configuration escaped confirmed authority setup')
  assert(ids.baseline.belt.tool.id==tool:getID()and ids.baseline.belt.tool.slot==index
   and ids.baseline.belt.provider==belt:getID(),'authority exact belt baseline differs from replica setup')
  -- Native attach(..., false) is disposable initial fixture setup only. No
  -- hand, ownership or attachment repair is permitted after the real menu.
  bar:attachItem(tool,mapped,index,definition,false);bar:reloadIcons();beltClientConfigured=true
 end
 local Belt=require 'PZSurvivorToolkit/ActionQueueBeltTool';local captured=Belt.capture(player,tool)
 local ready=index==ids.beltIndex and tool:getAttachedSlot()==index and tool:getAttachedSlotType()=='SmallBeltLeft'
  and tool:getAttachedToModel()==mapped and bar.attachedItems[index]==tool and bar:isItemAttached(tool)
  and player:getAttachedItem(mapped)==tool and captured~=nil
 if not ready and(not beltTraceAt or getTimestampMs()-beltTraceAt>2000)then
  beltTraceAt=getTimestampMs()
  raw('BELT_READY',{case=ids.case,index=index,expected=ids.beltIndex,slot=tool:getAttachedSlot(),kind=tool:getAttachedSlotType()or false,
   model=tool:getAttachedToModel()or false,map=mapped,cache=bar.attachedItems[index]and bar.attachedItems[index]:getID()or false,
   physical=player:getAttachedItem(mapped)and player:getAttachedItem(mapped):getID()or false,class=getClassSimpleName(tool),
   canonical=player:getInventory():getItemById(tool:getID())==tool,enabled=Razor.enabled(player)==true,captured=captured~=nil,
   nativeGetter=Proof.closure(getPlayerHotbar,'ISPlayerData.lua')==true,nativeAttached=Proof.closure(ISHotbar.isItemAttached,'ISHotbar.lua')==true,
   nativeAnimate=Proof.closure(ISHotbar.setAttachAnim,'ISHotbar.lua')==true})
 end
 return ready
end
local function pendingGrip()
 local player=getPlayer();local queue=q()
 local tool=assert(F.find(player,ids.items.razor.id))
 local bar=assert(getPlayerHotbar(player:getPlayerNum()))
 ISInventoryPaneContextMenu.OnPrimaryWeapon({tool},player:getPlayerNum())
 local manual=queue.current
 assert(#queue.queue==1 and queue.queue[1]==manual and manual and manual.Type=='ISEquipWeaponAction'
  and manual.item==tool and manual.primary and not manual.twoHands and manual.fromHotbar and manual.hotbar==bar
  and manual.maxTimeInit==50 and manual.action and manual.maxTime>1 and manual:getJobDelta()==0
  and player:getCharacterActions():contains(manual.action),'Equip Primary did not allocate one exact pending native belt equip')
 local row=track(manual);row.native=manual.action;row.allocated=true
 local observation={source='ISInventoryPaneContextMenu.OnPrimaryWeapon',at=getTimestampMs(),actionRef=row.actionRef,
  nativeRef=tostring(row.native),itemId=row.itemId,before=evidence.initialRevision,after=T.ActionQueueTidyIntent.primaryRequestRevision(player),
  delta=manual:getJobDelta(),nativePresent=true,iconId=bar.attachedItems[ids.beltIndex]==tool and tool:getID()or false,snapshot=F.snapshot(state)}
 assert(type(observation.after)=='number'and observation.after>observation.before and observation.iconId==row.itemId
  and #row.events==0 and F.same(observation.snapshot,ids.baseline),'manual intent changed the exact belt baseline before grooming')
 evidence.pendingEquip=observation
 return manual
end
local function produce()
 assert(empty()and F.same(F.snapshot(state),ids.baseline),'native producer baseline differs')
 assert(beltReady(),'exact native belt cache/slot not ready at menu boundary')
 assert(Razor.enabled(getPlayer()),'shipped grooming path unavailable for prepared actor')
 actions,tracks,order={},{},{}
 local cut=ids.case=='cut-hair-scissors'
 evidence={before=F.snapshot(state),producer=cut and'ISCharacterScreen.onCutHair'or'ISCharacterScreen.onTrimBeard',target=cut and ids.targetHair or ids.targetBeard,installed=Razor.enabled(getPlayer())==true,
  explicitRequested=false,initialRevision=T.ActionQueueTidyIntent.primaryRequestRevision(getPlayer())}
 if editorOff then evidence.editor={};editorTicks=0;observeEditor('before-producer')end
 assert(evidence.initialRevision~=nil,'own primary intent tracking unavailable')
 local previous=assert(F.find(getPlayer(),ids.items.previous.id))
 local hands=T.ActionQueueEquip.restorationHands(getPlayer())
 if ids.case=='empty-primary'then
  evidence.handSeed={primary=false,secondary=previous:getID(),type=previous:getFullType(),requiresBoth=previous:isRequiresEquippedBothHands(),
   handWeapon=instanceof(previous,'HandWeapon'),supportsTwo=instanceof(previous,'HandWeapon')and previous:isTwoHandWeapon()or false,
   ordinary=hands~=nil and hands.primary==false and hands.secondary and hands.secondary.item==previous}
 else
 evidence.handSeed={id=previous:getID(),type=previous:getFullType(),requiresBoth=previous:isRequiresEquippedBothHands(),
  handWeapon=instanceof(previous,'HandWeapon'),supportsTwo=instanceof(previous,'HandWeapon')and previous:isTwoHandWeapon()or false,
  ordinary=hands~=nil and hands.primary~=nil and hands.primary.item==previous}
  if F.equipmentCase(ids.case)then
   local secondary=assert(F.find(getPlayer(),(ids.items.secondary or ids.items.previous).id))
   evidence.handSeed.secondary=secondary:getID()
   evidence.handSeed.ordinary=evidence.handSeed.ordinary and hands.secondary and hands.secondary.item==secondary
  end
 end
 if F.mandatoryCase(ids.case)or F.heavyCase(ids.case)then
  evidence.handSeed.forceDropHeavy=previous:isForceDropHeavyItem()
  assert(evidence.handSeed.forceDropHeavy==F.heavyCase(ids.case),'fixture force-drop contract differs')
 end
 local weapon=F.axeCase(ids.case)or F.mandatoryType(ids.case)=='Base.WoodAxe'
 if F.heavyCase(ids.case)then
  local player=getPlayer();local captured=T.ActionQueueHeavyPickup.capture(player)
  evidence.handSeed.ordinaryUnavailable=hands==nil
  evidence.handSeed.heavy={captured=captured~=nil,actorSame=captured and captured.actor==player or false,
   rootSame=captured and captured.root==player:getInventory()or false,itemSame=captured and captured.item==previous or false,
   id=captured and captured.id or false,type=captured and captured.fullType or false,
   squareSame=captured and captured.square==player:getCurrentSquare()or false,
   primarySame=player:getPrimaryHandItem()==previous,secondarySame=player:getSecondaryHandItem()==previous,
   position={x=player:getX(),y=player:getY(),z=player:getZ()},
   square={x=player:getCurrentSquare():getX(),y=player:getCurrentSquare():getY(),z=player:getCurrentSquare():getZ()}}
  raw('HAND_SEED',{case=ids.case,observation=evidence.handSeed})
  local heavy=evidence.handSeed.heavy
  assert(evidence.handSeed.ordinary==false and evidence.handSeed.ordinaryUnavailable and heavy.captured
   and heavy.actorSame and heavy.rootSame and heavy.itemSame and heavy.squareSame and heavy.primarySame and heavy.secondarySame
   and heavy.id==ids.items.previous.id and heavy.type==ids.items.previous.type,
   'authority initial heavy item lacks exact native Heavy.capture and shared grips')
 else
  assert(evidence.handSeed.ordinary,'authority initial primary is outside the exact ordinary restoration topology')
 end
 assert(evidence.handSeed.requiresBoth==(F.mandatoryCase(ids.case)or F.heavyCase(ids.case))and evidence.handSeed.supportsTwo==weapon,
  'authority initial item mandatory/optional both-hands contract differs')
 phase='running'
 local manual
 if F.beltPendingCase(ids.case)then manual=pendingGrip()end
 if cut then ISCharacterScreen.onCutHair(getPlayer(),ids.targetHair,300)
 else ISCharacterScreen.onTrimBeard(getPlayer(),ids.targetBeard)end
 for _,action in ipairs(q().queue)do track(action)end
 assert((F.beltCase(ids.case)or actions.pickup)and actions.preparationEquip and actions.trim,'actual razor menu did not produce native pickup/equip/trim')
 local queue=q();local list=queue.queue;local prefix=actions.approach and 1 or 0
 local expected=F.beltCase(ids.case)and{'preparationEquip','trim','command'}or prefix==1 and {'approach','pickup','preparationEquip','trim','command'}or{'pickup','preparationEquip','trim','command'}
 if manual then
  expected={'preparationEquip','pendingCheck','trim','command'}
  local row=tracks[manual]
  assert(queue.current==manual and actions.preparationEquip==manual and manual.action==row.native
   and getPlayer():getCharacterActions():contains(row.native)and manual:getJobDelta()==0 and #row.events==0
   and actions.trim.item==manual.item and not actions.trim.action and F.same(F.snapshot(state),ids.baseline),
   'grooming submission did not preserve the exact pending manual belt equip')
  evidence.pendingEquip.pendingAfterProducer=true
  raw('PENDING_EQUIP',{case=ids.case,observation=evidence.pendingEquip})
 end
 assert(#list==#expected,'actual producer cleanup topology differs')
 evidence.producerQueue,evidence.producerEntries={},{}
 for position,action in ipairs(list)do
  local row=track(action);assert(row.role==expected[position],'actual producer queue role/order differs')
  evidence.producerQueue[#evidence.producerQueue+1]=row.actionRef
  evidence.producerEntries[#evidence.producerEntries+1]={position=position,actionRef=row.actionRef,role=row.role,
   operationRef=tostring(action.toolkitQueueOperation),sameToken=action.toolkitQueueOperation==actions.trim.toolkitQueueOperation,
   actorSame=action.character==getPlayer(),queueEntrySame=list[position]==action}
 end
 evidence.approach=false
 if prefix==1 then
  local bag=assert(F.find(getPlayer(),ids.bag.id));local container=bag:getItemContainer();local action=actions.approach
  evidence.approach={actionRef=tracks[action].actionRef,position=queue:indexOf(action),type=action.Type,
   sourceBound=exactApproach(action),bagId=bag:getID(),containerRef=tostring(container),
   pickupSourceSame=actions.pickup.srcContainer==container,canonicalBag=getPlayer():getInventory():getItemById(ids.bag.id)==bag
    and bag:getContainer()==getPlayer():getInventory()and getPlayer():getWornItems():contains(bag),
   actorSame=action.character==getPlayer(),sameToken=action.toolkitQueueOperation==actions.trim.toolkitQueueOperation,
   operationRef=tostring(action.toolkitQueueOperation),queueSame=q()==queue,listSame=queue.queue==list,queueEntrySame=list[1]==action}
 end
 for position,entry in ipairs(evidence.producerEntries)do
  assert(list[position]and tracks[list[position]].actionRef==entry.actionRef
   and entry.sameToken==(list[position]~=manual)and entry.actorSame
   and entry.queueEntrySame and q()==queue and queue.queue==list,'producer receipt escaped exact queue array/token/actor')
 end
 if F.sharedCase(ids.case)then return end
 ISInventoryPaneContextMenu.readItem(assert(F.find(getPlayer(),ids.items.tail.id)),getPlayer():getPlayerNum())
 for _,action in ipairs(q().queue)do track(action)end
 local reader=actions.tail or actions.stoppedTail
 assert(reader and reader.toolkitQueueOperation~=actions.trim.toolkitQueueOperation,'native independent reader tail missing')
end
local function ownedPanel()
 local panel=T.ActionQueuePanel:new(80,80,460,640)
 panel.queue,panel.playerNum=q(),getPlayer():getPlayerNum();panel:initialise();panel:addToUIManager();panel:update()
 return panel
end
handAuthority=require('QueueRazorHandAuthority').install(config,{
 current=function()
  local action=actions.restore
  if not action then return end
  return action,assert(tracks[action]),actions.tail,assert(tracks[actions.tail]),state
 end,
 queue=q,snapshot=function()return F.snapshot(state)end,panel=ownedPanel,evidence=function()return evidence end,
 emit=function(marker,row)raw(marker,{case=ids.case,observation=row})end,
})
local function cancellationState(trim,row,boundary)
 local player=getPlayer()
 return{at=getTimestampMs(),boundary=boundary,actionRef=row.actionRef,nativeRef=tostring(trim.action),
  actionSame=actions.trim==trim,nativeSame=trim.action==row.native,actorSame=trim.character==row.actor and player==row.actor,
  queueSame=ISTimedActionQueue.queues[row.actor]==row.queue and q()==row.queue,rootSame=player:getInventory()==row.root,
  member=player:getCharacterActions():contains(row.native),current=q().current==trim,beard=player:getHumanVisual():getBeardModel()or''}
end
observeCancelStop=function(boundary,nextAction)
 local control=evidence.control
 if not ids or not F.cancelCase(ids.case)or not control or not control.nativeStop or control.nativeStop.after or control.accepted~=true then return end
 local trim=actions.trim;local row=tracks[trim];local sample=cancellationState(trim,row,boundary)
 assert(sample.actionSame and sample.nativeSame and sample.actorSame and sample.queueSame and sample.rootSame and sample.beard==ids.initialBeard,'canceled trim escaped exact native actor/queue/item episode')
 if not sample.member and not sample.current then
  sample.snapshot=F.snapshot(state);assert(F.same(sample.snapshot,control.before),'native cancellation mutated physical appearance or inventory before cleanup')
  if F.sharedStepCase(ids.case)then
   local second=assert(actions.second)
   sample.cleanupRemoved=true
   for action,tracked in pairs(tracks)do if tracked.role=='command'and tracked.operation==row.operation and q():indexOf(action)~=-1 then sample.cleanupRemoved=false end end
   sample.secondQueued=q():indexOf(second)>0 and second.toolkitQueueOperation==tracks[second].operation
   sample.secondUnallocated=not second.action and not second.started;sample.tailQueued=q():indexOf(actions.tail)>0
   sample.operationCancelled=trim.toolkitQueueOperation.toolkitCancelled==true;sample.debts=T.ActionQueueSettlement.blockedReturns(getPlayer())
   assert(sample.cleanupRemoved and sample.secondQueued and sample.secondUnallocated and sample.tailQueued and not sample.operationCancelled and #sample.debts==0,
    'child trim cancel removed independent work or retained unpaid cleanup')
  end
  control.nativeStop.after=sample;raw('CONTROL',{case=ids.case,observation=control});raw('CANCEL_NATIVE',{case=ids.case,observation=control.nativeStop})
 elseif nextAction and nextAction~=trim then error('razor cleanup/tail admitted before exact canceled native trim disappeared')end
end
-- The completed pickup and unfinished equip are separate native effects.
observePickupStop=function(nextAction)
 local control=evidence.pickupStop
 if not control or control.after then return end
 local action=assert(actions.restore);local row=assert(tracks[action]);local player=getPlayer()
 if not player:getCharacterActions():contains(row.native)and q().current~=action then
  acknowledge(action,row)
  local after={at=getTimestampMs(),actionRef=row.actionRef,nativeRef=tostring(action.action),
   nativeAbsent=true,current=false,snapshot=F.snapshot(state)}
  assert(F.same(after.snapshot,control.before),'stopped heavy equip mutated paid pickup, hands or completed grooming')
  control.after=after;raw('PICKUP_STOP',{case=ids.case,observation=control})
 elseif nextAction and nextAction~=action then error('successor admitted before stopped heavy equip retired')end
end
local function stopAfterPickup()
 if not F.stopAfterPickup(ids.case)then return end
 if evidence.pickupStop then observePickupStop();return end
 local action=actions.restore;local row=action and tracks[action]
 if not row or not row.progress or q().current~=action then return end
 if isClient()and(not row.receipt or T.ActionQueueAcknowledgements.state(action,row.receipt)~='started')then return end
 local heavy=assert(actions.heavyPickup);local picked=assert(tracks[heavy]);local snapshot=F.snapshot(state)
 local previous=assert(F.find(getPlayer(),ids.items.previous.id));local transfer
 for _,sample in ipairs(picked.transfers)do
  if sample.physical.sourceCount==0 and sample.physical.destinationCount==1 and(not isClient()or sample.done)then transfer=sample end
 end
 assert(snapshot.heavy.state=='root'and snapshot.heavy.rootPresent and not snapshot.heavy.worldPresent
  and previous:getWorldItem()==nil and previous:getContainer()==getPlayer():getInventory()
  and snapshot.primary==ids.items.razor.id and snapshot.secondary==false and snapshot.appearance.beard==ids.targetBeard,
  'heavy equip stop missed exact paid pickup/completed grooming')
 assert(transfer and transfer.physical.sourceCount==0 and transfer.physical.destinationCount==1
  and(not isClient()or transfer.done),'heavy pickup has no exact paid transfer outcome')
 evidence.pickupStop={source='ISEquipWeaponAction.forceStop',input='native-force-stop',at=getTimestampMs(),
  actionRef=row.actionRef,nativeRef=tostring(action.action),pickupRef=picked.actionRef,pickupNative=tostring(heavy.action),
  delta=action:getJobDelta(),before=snapshot,nativePresent=getPlayer():getCharacterActions():contains(row.native),
  transfer=transfer,trimRef=tracks[actions.trim].actionRef}
 assert(evidence.pickupStop.nativePresent and evidence.pickupStop.delta>0 and evidence.pickupStop.delta<1,
  'heavy equip native action disappeared or finished before stop')
 action:forceStop()
end
local function cancelActive(trim,row)
 if editorOff then
  local control={source='ISTrimBeard.forceStop',input='native-force-stop',at=getTimestampMs(),trimRef=row.actionRef,
   trimNative=tostring(trim.action),trimDelta=trim:getJobDelta(),before=F.snapshot(state),accepted=true,
   stoppedTailRef=tracks[assert(actions.stoppedTail)].actionRef,tailQueued=q():indexOf(actions.stoppedTail)>0}
  control.nativeStop={before=cancellationState(trim,row,'before-force-stop')};control.at=control.nativeStop.before.at
  assert(control.tailQueued and control.nativeStop.before.member and control.nativeStop.before.current,'native stop missed paid placement/queued tail')
  evidence.control=control;trim:forceStop();control.after=F.snapshot(state);raw('CONTROL',{case=ids.case,observation=control});return
 end
 local panel=ownedPanel();local list=panel.list;list:setYScroll(0)
 local target,expansion;local stepOnly=F.sharedStepCase(ids.case)
 for _,entry in ipairs(list.items)do if entry.header and entry.operation==trim.toolkitQueueOperation then assert(not target,'ambiguous razor header');target=entry end end
 target=assert(target,'real active razor operation header missing')
 if stepOnly then
  local y=list:topOfItem(target.index)+target.height/2
  assert(list:rowUnderMouse(7,y)==target,'real expand hit target differs')
  list:onMouseDown(7,y);assert(list.pressedToggle==trim.toolkitQueueOperation,'real expand press rejected');list:onMouseUp(7,y)
  assert(panel.expanded[trim.toolkitQueueOperation]==true,'real native operation did not expand')
  expansion={source='ActionQueuePanel.List',input='programmatic-press-release',expanded=true,operationRef=tostring(trim.toolkitQueueOperation)}
  target=nil
  for _,entry in ipairs(list.items)do if not entry.header and entry.item==trim then assert(not target,'ambiguous trim child');target=entry end end
  target=assert(target,'real active trim child missing after expansion')
 end
 local x,y=list:cancelX()+1,list:topOfItem(target.index)+target.height/2
 assert(list:rowUnderMouse(x,y)==target,'real cancel hit target differs')
 local before=F.snapshot(state);local token=trim.toolkitQueueOperation
 local control={source='ActionQueuePanel.List',input='programmatic-press-release',at=getTimestampMs(),trimRef=row.actionRef,
  trimNative=tostring(trim.action),trimDelta=trim:getJobDelta(),before=before,header=not stepOnly,hitTested=true,targetRef=tostring(target.item),operationRef=tostring(token)}
 control.nativeStop={before=cancellationState(trim,row,'before-press')};control.at=control.nativeStop.before.at
 assert(control.nativeStop.before.member and control.nativeStop.before.current,'cancel press missed exact allocated active native trim')
 list:onMouseDown(x,y)
 control.pressCaptured=stepOnly and list.pressedCancel==trim and list.pressedOperation==nil
  or not stepOnly and list.pressedOperation~=nil and list.pressedOperation.operation==token
 assert(control.pressCaptured,'real active razor cancel press rejected: '..tostring(list.cancelFeedback and list.cancelFeedback.text))
 local members={}
 if stepOnly then members[1]=row.actionRef;control.expansion=expansion;control.stepOnly=true;control.debtsBefore=T.ActionQueueSettlement.blockedReturns(getPlayer())
 else for _,action in ipairs(list.pressedOperation.members)do members[#members+1]=tostring(action)end end
 control.members=members
 evidence.control=control;list:onMouseUp(x,y)
 for _,action in ipairs(q().queue)do track(action)end
 control.accepted=list.cancelFeedback==nil;control.reason=list.cancelFeedback and list.cancelFeedback.reason or false
 control.after=F.snapshot(state);control.tailQueued=false
 for _,action in ipairs(q().queue)do if action==actions.tail then control.tailQueued=true end end
 if stepOnly then
  local second=assert(actions.second);control.secondRef=tracks[second].actionRef;control.secondOperation=tostring(second.toolkitQueueOperation)
  control.secondQueued=q():indexOf(second)>0 and second.toolkitQueueOperation==tracks[second].operation
  control.secondUnallocated=not second.action and not second.started;control.operationCancelled=token.toolkitCancelled==true
  control.debtsAfter=T.ActionQueueSettlement.blockedReturns(getPlayer())
  assert(control.secondQueued and control.secondUnallocated and not control.operationCancelled and #control.debtsBefore==0 and #control.debtsAfter==0,'child cancel altered independent haircut or invalidated whole operation')
 end
 assert(control.accepted and control.tailQueued,'real active cancel rejected or removed independent tail')
 evidence.control=control;panel:removeFromUIManager();observeCancelStop('after-release')
end
local function keepBlocked()
 local debts=T.ActionQueueExecution.blockedReturns(getPlayer());if #debts==0 then return end
 assert(#debts==1 and debts[1].itemId==ids.items.razor.id and debts[1].state=='blocked','origin failure lost exact live razor debt')
 if not evidence.blocked then
  local tail=tracks[actions.tail]
  evidence.blocked={at=getTimestampMs(),debts=debts,snapshot=F.snapshot(state),tailRef=tail.actionRef,tailStarted=tail.started,tailProgress=tail.progress}
  if editorOff then
   evidence.blocked.ui={source='disabled-editor',visible=false,id=false,itemId=false,reason=false,tooltip=false}
  else
   local panel=ownedPanel();local selected=panel.returnEntries and panel.returnEntries[panel.returnIndex or 1]
   evidence.blocked.ui={tooltip=panel.keepReturnButton and panel.keepReturnButton.tooltip or false,reason=selected and selected.reason or false,source='ActionQueuePanel.KeepReturn',visible=panel:getIsVisible()and panel.keepReturnButton and panel.keepReturnButton:getIsVisible()or false,
    id=selected and selected.id or false,itemId=selected and selected.itemId or false}
   assert(evidence.blocked.ui.visible and evidence.blocked.ui.id==debts[1].id and evidence.blocked.ui.itemId==ids.items.razor.id,'exact blocked razor debt is absent from real footer')
   panel:removeFromUIManager()
  end
  if actions.returned then
   local action=actions.returned;local attempt=tracks[action];local queued=false
   for _,candidate in ipairs(q().queue)do if candidate==action then queued=true end end
   evidence.blocked.returnAttempt={at=getTimestampMs(),actionRef=attempt.actionRef,nativeRef=tostring(action.action),
    reason=debts[1].reason,itemId=attempt.itemId,allocated=action.action~=nil,started=attempt.started,progress=attempt.progress,queued=queued,physical=F.transferSnapshot(state,'returned')}
  end
  raw('BLOCKED',{case=ids.case,observation=evidence.blocked})
 end
 if ids.case~='keep-return'or evidence.keep or not tracks[actions.tail].progress then return end
 local panel=ownedPanel();assert(panel:getIsVisible()and panel.keepReturnButton and panel.keepReturnButton:getIsVisible(),'real blocked return footer missing')
 local selected=assert(panel.returnEntries[panel.returnIndex or 1]);assert(selected.id==debts[1].id,'real Keep selected foreign debt')
 local button=panel.keepReturnButton;local before=F.snapshot(state)
 local receipt={source='ActionQueuePanel.KeepReturn',input='programmatic-press-callback',at=getTimestampMs(),id=selected.id,itemId=selected.itemId,
  visible=true,before=before,tailRef=tracks[actions.tail].actionRef,tailStarted=tracks[actions.tail].started,tailProgress=tracks[actions.tail].progress,queueActive=not empty()}
 button:onMouseDown(1,1);receipt.pressCaptured=button.returnId==selected.id
 panel:keepFailedReturn(button)
 receipt.after=F.snapshot(state);receipt.cleared=#T.ActionQueueExecution.blockedReturns(getPlayer())==0
 receipt.sameSnapshot=F.same(before,receipt.after);receipt.accepted=receipt.pressCaptured and receipt.cleared and receipt.sameSnapshot and not panel.returnRejected
 assert(receipt.pressCaptured and receipt.cleared and receipt.sameSnapshot and receipt.accepted and receipt.queueActive,'real Keep did not retire exact blocked debt without physical mutation')
 evidence.keep=receipt;raw('KEEP',{case=ids.case,observation=receipt});panel:removeFromUIManager()
end
local function observe()
 observeCancelStop('poll')
 assert(callbacksUnchanged(),'fixture observed replaced native action or UI callbacks')
 for _,action in ipairs(q().queue)do track(action)end
 for action,row in pairs(tracks)do
  if action.action then
   if not row.native then row.native=action.action end
   assert(row.native==action.action,row.role..'/poll: native allocation changed')
   assert(row.operation==action.toolkitQueueOperation,row.role..'/poll: operation token changed')
   assert(action.character==row.actor and ISTimedActionQueue.queues[row.actor]==row.queue,row.role..'/poll: actor/queue changed')
   assert(action.srcContainer==row.source and action.destContainer==row.destination,row.role..'/poll: transfer endpoints changed')
   itemIdentity(action,row,'poll')
   transferObservation(action,row,'poll')
   row.allocated=true;row.nativeRef=tostring(action.action);row.operationRef=tostring(action.toolkitQueueOperation)
   row.effectiveDuration=math.max(row.effectiveDuration or -1,action.action:getTime())
   if q().current==action and action:isStarted()then
    if not row.started then row.started=true;row.startedAt=getTimestampMs()end
    local delta=action:getJobDelta();if delta>0 and delta<1 then row.progress=true end
   end
   acknowledge(action,row)
  end
 end
 if handAuthority then handAuthority.poll()end
 stopAfterPickup()
 local trim=actions.trim;local row=tracks[trim]
 -- Local animation can advance before Host admits the timed action.
 -- Use the same current Started receipt required by the grooming cancel policy.
 if row.progress and q().current==trim and (not isClient() or row.receipt
  and T.ActionQueueAcknowledgements.state(trim,row.receipt)=='started') then
  if(F.oneHandedCase(ids.case)or F.mandatoryCase(ids.case)or F.heavyCase(ids.case)or F.beltPendingCase(ids.case))and not evidence.preparationBoundary then
   local prepared=assert(actions.preparationEquip);local equipped=assert(tracks[prepared])
   evidence.preparationBoundary={at=getTimestampMs(),actionRef=equipped.actionRef,nativeRef=tostring(prepared.action),
    groomingRef=row.actionRef,groomingNative=tostring(trim.action),groomingDelta=trim:getJobDelta(),snapshot=F.snapshot(state)}
   if F.beltPendingCase(ids.case)then
    local snapshot=evidence.preparationBoundary.snapshot
    assert(snapshot.primary==ids.items.razor.id and snapshot.belt.occupant==false
     and F.same(snapshot.belt.tool,ids.baseline.belt.tool),'grooming advanced before the exact belt scissors reached the hand')
   end
   raw('PREPARATION_BOUNDARY',{case=ids.case,observation=evidence.preparationBoundary})
  end
  if F.unavailableHeavy(ids.case)and not heavyRequestedAt then
   heavyRequestedAt=getTimestampMs();request('ChangeHeavy')
  end
  if F.sharedCase(ids.case)and not evidence.shared then
   local before=F.snapshot(state);local existing={};for _,action in ipairs(q().queue)do existing[action]=true end
   ISCharacterScreen.onCutHair(getPlayer(),ids.targetHair,300)
   for _,action in ipairs(q().queue)do track(action)end
   local second=assert(actions.second,'actual second native consumer missing')
   assert(second.item==trim.item and second.item:getID()==ids.items.razor.id and not second.action,'second consumer did not bind exact paid tool')
   evidence.shared={at=getTimestampMs(),firstRef=row.actionRef,secondRef=tracks[second].actionRef,itemId=second.item:getID(),sameItem=second.item==trim.item,
    firstOperation=tostring(trim.toolkitQueueOperation),secondOperation=tostring(second.toolkitQueueOperation),before=before,after=F.snapshot(state),producer='ISCharacterScreen.onCutHair',added={}}
   for _,action in ipairs(q().queue)do if not existing[action]then evidence.shared.added[#evidence.shared.added+1]=tracks[action].actionRef end end
   assert(F.same(before,evidence.shared.after)and second.toolkitQueueOperation~=trim.toolkitQueueOperation,'second producer changed physical state or shared consumer token')
   ISInventoryPaneContextMenu.readItem(assert(F.find(getPlayer(),ids.items.tail.id)),getPlayer():getPlayerNum())
   for _,action in ipairs(q().queue)do track(action)end
   raw('SHARED',{case=ids.case,observation=evidence.shared})
  end
  if F.cancelCase(ids.case)and not evidence.control then cancelActive(trim,row)end
  if originCase()and not F.sharedCase(ids.case)and not originRequestedAt then
   originRequestedAt=getTimestampMs()
   evidence.control={source='authority.ChangeOrigin',input='authority-command',at=originRequestedAt,requestedAt=originRequestedAt,
    trimRef=row.actionRef,trimNative=tostring(trim.action),trimDelta=trim:getJobDelta(),before=F.snapshot(state),accepted=false}
   request('ChangeOrigin')
  end
 end
 if F.sharedCase(ids.case)and actions.second then
  local second=actions.second;local secondRow=tracks[second]
  if secondRow.progress and q().current==second and(not isClient()or secondRow.receipt and T.ActionQueueAcknowledgements.state(second,secondRow.receipt)=='started')and not evidence.secondBoundary then
   assert(not F.cancelCase(ids.case)or evidence.control and evidence.control.nativeStop.after,'second consumer preceded confirmed first cancel')
   originRequestedAt=getTimestampMs();evidence.secondBoundary={at=originRequestedAt,actionRef=secondRow.actionRef,nativeRef=tostring(second.action),snapshot=F.snapshot(state),delta=second:getJobDelta()}
   if F.sharedStepCase(ids.case)then evidence.secondBoundary.debts=T.ActionQueueSettlement.blockedReturns(getPlayer())end
   raw('SECOND_BOUNDARY',{case=ids.case,observation=evidence.secondBoundary})
   if not F.sharedStepCase(ids.case)then request('ChangeOrigin')end
  end
 end
 if heavyReceipt and not evidence.heavyRemoval then
  evidence.heavyRemoval=heavyReceipt;raw('HEAVY_REMOVAL_CLIENT',heavyReceipt)
 end
 if originReceipt and not evidence.origin then
  evidence.origin=originReceipt;if not F.sharedCase(ids.case)then evidence.control.accepted=true;evidence.control.acceptedAt=originReceipt.at end
  if isClient()and originReceipt.kind=='full'then
   local bag=assert(F.find(getPlayer(),ids.bag.id));local source=bag:getItemContainer();local razor=assert(F.find(getPlayer(),ids.items.razor.id))
   local active=F.sharedCase(ids.case)and actions.second or trim
   assert(q().current==active and active:isStarted()and active:getJobDelta()>0 and active:getJobDelta()<1 and bag:getFullType()==ids.bag.type
    and razor:getContainer()==getPlayer():getInventory()and getPlayer():getPrimaryHandItem()==razor,'capacity replica confirmation missed actual active trim')
   local replica={source='authority-confirmed-capacity',case=ids.case,at=getTimestampMs(),authorityAt=originReceipt.at,requestedAt=originRequestedAt,bagId=bag:getID(),itemId=razor:getID(),
    capacityBefore=source:getCapacity(),roomBefore=source:hasRoomFor(getPlayer(),razor),trimRef=tracks[active].actionRef,trimNative=tostring(active.action),trimDelta=active:getJobDelta(),before=F.snapshot(state)}
   assert(originReceipt.authority==true and originReceipt.capacityAfter==0 and originReceipt.roomAfter==false and replica.capacityBefore>0 and replica.roomBefore,'capacity authority/replica intervention mismatch')
   -- ItemContainer capacity is fixture-local data; mirror only the exact authoritative intervention, as the native wring fixture does.
   source:setCapacity(0);replica.capacityAfter=source:getCapacity();replica.roomAfter=source:hasRoomFor(getPlayer(),razor);replica.after=F.snapshot(state)
   replica.unchanged=F.same(replica.before,replica.after);assert(replica.capacityAfter==0 and not replica.roomAfter and replica.unchanged,'full origin replica did not preserve exact native inventory')
   evidence.originReplica=replica;raw('ORIGIN_REPLICA',replica)
  end
  if not F.sharedCase(ids.case)then raw('CONTROL',{case=ids.case,observation=evidence.control})end;raw('ORIGIN_CLIENT',originReceipt)
 end
 if originCase()then keepBlocked()end
 if ids.case=='belt-scissors-replace'and row.progress and q().current==trim and not evidence.replacement then
  if isClient()and(not row.receipt or T.ActionQueueAcknowledgements.state(trim,row.receipt)~='started')then return end
  local bar=assert(getPlayerHotbar(getPlayer():getPlayerNum()));bar:refresh();bar:reloadIcons()
  local slot=assert(bar.availableSlot[ids.beltIndex]);local replacement=assert(F.find(getPlayer(),ids.items.replacement.id))
  assert(slot.def.type=='SmallBeltLeft'and slot.def.attachments[replacement:getAttachmentType()]=='Belt Left Screwdriver')
  local before=F.snapshot(state);bar:attachItem(replacement,'Belt Left Screwdriver',ids.beltIndex,slot.def,true)
  for _,action in ipairs(q().queue)do track(action)end
  assert(actions.slotDetach and actions.slotAttach and not actions.slotDetach.action and not actions.slotAttach.action)
  evidence.replacement={at=getTimestampMs(),source='ISHotbar.attachItem',before=before,after=F.snapshot(state),trimRef=row.actionRef,trimNative=tostring(trim.action),trimDelta=trim:getJobDelta(),detachRef=tracks[actions.slotDetach].actionRef,attachRef=tracks[actions.slotAttach].actionRef}
  raw('REPLACEMENT',{case=ids.case,observation=evidence.replacement})
 end
 if F.sharedStepCase(ids.case)then assert(#T.ActionQueueSettlement.blockedReturns(getPlayer())==0,'canceled shared loan created automatic debt')end
 if F.sharedStepCase(ids.case)and evidence.secondBoundary and q().current==actions.second and not evidence.explicitRequested then
  local second=actions.second;local secondRow=tracks[second]
  assert(secondRow.progress and getPlayer():getPrimaryHandItem()==F.find(getPlayer(),ids.items.razor.id),'later primary menu missed actual haircut scissors')
  local before=T.ActionQueueTidyIntent.primaryRequestRevision(getPlayer());local snapshot=F.snapshot(state)
  local queued={};for _,action in ipairs(q().queue)do queued[#queued+1]=tracks[action].actionRef end
  assert(#queued==2 and q().queue[1]==second and q().queue[2]==actions.tail,'child cancel left cleanup or changed native successor order')
  ISInventoryPaneContextMenu.OnPrimaryWeapon({assert(F.find(getPlayer(),ids.items.replacement.id))},getPlayer():getPlayerNum())
  for _,action in ipairs(q().queue)do track(action)end
  local explicit=assert(actions.explicitEquip);local after=T.ActionQueueTidyIntent.primaryRequestRevision(getPlayer())
  assert(#q().queue==3 and q().queue[1]==second and q().queue[2]==actions.tail and q().queue[3]==explicit and not explicit.action,
   'native later primary menu reordered successors or inserted work before haircut/reader')
  assert(type(after)=='number'and after>before and F.same(snapshot,F.snapshot(state)),'later primary menu changed physical hands or lacked accepted intent')
  evidence.explicitRequested=true;evidence.intent={source='ISInventoryPaneContextMenu.OnPrimaryWeapon',at=getTimestampMs(),before=before,after=after,
   trimRef=secondRow.actionRef,trimNative=tostring(second.action),trimDelta=second:getJobDelta(),snapshot=snapshot,afterSnapshot=F.snapshot(state),
   queueBefore=queued,queueAfter={secondRow.actionRef,tracks[actions.tail].actionRef,tracks[explicit].actionRef},
   explicitActionRef=tracks[explicit].actionRef,explicitUnallocated=true}
  raw('INTENT',{case=ids.case,observation=evidence.intent})
 end
 if F.intentCase(ids.case)and row.progress and q().current==trim and not evidence.explicitRequested then
  assert(getPlayer():getPrimaryHandItem()==F.find(getPlayer(),ids.items.razor.id),'explicit request missed actual razor held during trim')
  local before=T.ActionQueueTidyIntent.primaryRequestRevision(getPlayer())
  local snapshot=F.snapshot(state);local count=#q().queue
  ISInventoryPaneContextMenu.OnPrimaryWeapon({assert(F.find(getPlayer(),ids.items.replacement.id))},getPlayer():getPlayerNum())
  for _,action in ipairs(q().queue)do track(action)end
  assert(#q().queue==count+1 and actions.explicitEquip and not actions.explicitEquip.action,'native primary UI intent topology differs')
  local after=T.ActionQueueTidyIntent.primaryRequestRevision(getPlayer())
  assert(type(after)=='number'and after>before,'explicit native primary menu request was not accepted')
  evidence.explicitRequested=true;evidence.intent={at=getTimestampMs(),before=before,after=after,trimRef=row.actionRef,
   trimNative=tostring(trim.action),trimDelta=trim:getJobDelta(),snapshot=snapshot,explicitActionRef=tracks[actions.explicitEquip].actionRef,explicitUnallocated=actions.explicitEquip.action==nil}
  raw('INTENT',{case=ids.case,observation=evidence.intent})
 end
end
require('QueuePreflight').onGameStart(Events,function()started=true;since=getTimestampMs()end)
require('QueuePreflight').onTick(Events,function()
 if not started or done then return end
 local ok,reason=pcall(function()
  local player=getPlayer();if not isIngameState()or not player or not player:getSquare()then return end
  if not ready then
   if isClient()~=(config.kind=='mp')or isClient()and(player:getOnlineID()<0 or player:getUsername()~='client1')then return end
   assert(config.mode=='toolkit'and not player:isTimedActionInstant(),'ordinary Toolkit native durations required')
   assert(not P4TidyUpMeister and not getActivatedMods():contains('P4TidyUpMeister'),'native own return provider required')
   PZAPI.ModOptions:getOptions('PZSurvivorToolkit'):getOption('ActionQueue'):setValue(not editorOff)
   assert(Razor.enabled(),'shipped grooming activation unavailable')
   player:setGodMod(true);player:setGhostMode(true);player:setAutoDrink(false);getCore():setOptionAutoDrink(false);getCore():setOptionPauseOnFocusloss(false)
   if SurvivalGuide and SurvivalGuide.instance then SurvivalGuide.instance:setVisible(false)end
   menu,cutMenu,primaryMenu=ISCharacterScreen.onTrimBeard,ISCharacterScreen.onCutHair,ISInventoryPaneContextMenu.OnPrimaryWeapon
   nativeMethods={}
   for _,class in ipairs({ISInventoryTransferAction,ISEquipWeaponAction,ISUnequipAction,ISTrimBeard,ISCutHair,ISReadABook})do
    local methods={};for name,callback in pairs(class)do if type(callback)=='function'then methods[name]=callback end end;nativeMethods[class]=methods
   end
   ready=true;emit({event='setup',cases=config.cases,nativeDurations=true,provider='native-returns',installed=true});since=getTimestampMs()
  end
  checkEditor();if editorOff and phase=='running'then editorTicks=editorTicks+1 end
  assert(getTimestampMs()-since<120000,'razor restoration timeout '..phase)
  if authority and not isClient()then
   local transfer=F.observeTransferAuthority(authority);if transfer then raw('TRANSFER_AUTHORITY',transfer)end
   local heavy=F.observeHeavyAuthority(authority);if heavy then raw('HEAVY_AUTHORITY',heavy)end
  end
  if phase=='prepare'then
   assert(empty());placement=placement or P.choose(player);placing=placing or P.beginCentered(player,placement);placementProof=P.poll(placing);if not placementProof then return end
   raw('CLIENT_PLACEMENT',{case=config.cases[index],proof=placementProof});phase='prepared';waitingFor='server';request('Prepare')
  elseif phase=='prepared'and inventory and not inventorySent then
   local observed
   observed,waitingFor=F.inventoryReady(player,inventory)
   if not observed then return end
   assert(empty(),'inventory setup overlapped a timed action')
   inventorySent=true;waitingFor='authority-hands'
   raw('INVENTORY_READY',observed)
   sendClientCommand('RazorRestorationTest','InventoryReady',observed)
  elseif phase=='prepared'and ids then
   if not beltReady()then waitingFor='belt';return end
   state,waitingFor,observedBaseline=F.resolve(player,ids)
   if not state then
    if F.beltCase(ids.case)then
     local missing={};for name,spec in pairs(ids.items)do if not F.find(player,spec.id)then missing[#missing+1]=name..':'..tostring(spec.id)end end
     local primary=player:getPrimaryHandItem();local secondary=player:getSecondaryHandItem();local bag=F.find(player,ids.bag.id)
     beltWaiting('baseline-resolve',{missing=missing,primary=primary and primary:getID()or false,expectedPrimary=ids.baseline.primary,
      secondary=secondary and secondary:getID()or false,expectedSecondary=ids.baseline.secondary,beard=player:getHumanVisual():getBeardModel(),
      bagWorn=bag and player:getWornItems():contains(bag)or false})
    end
    return
   end
   local pane=assert(getPlayerInventory(player:getPlayerNum()));pane:refreshBackpacks();local available=false
   local bag=F.find(player,ids.bag.id)
   for _,entry in ipairs(pane.backpacks)do if entry.inventory==bag:getItemContainer()then available=true end end
   if available then
    if isClient()then
     local first,second=player:getPrimaryHandItem(),player:getSecondaryHandItem()
     raw('HANDS_READY',{case=ids.case,primary=first and first:getID()or false,secondary=second and second:getID()or false})
    end
    produce()
   else waitingFor='inventory-pane' end
  elseif phase=='running'then
   observe();if not empty()then return end
   if editorOff and ids.case=='heavy-stone-anvil-cancel'and not evidence.tailResubmitted then
    assert(evidence.control and evidence.control.nativeStop.after and actions.stoppedTail and not tracks[actions.stoppedTail].allocated,
     'native stop did not retire active trim and unstarted original reader')
    evidence.tailResubmitted=true;evidence.tailResubmittedAt=getTimestampMs()
    ISInventoryPaneContextMenu.readItem(assert(F.find(player,ids.items.tail.id)),player:getPlayerNum())
    for _,action in ipairs(q().queue)do track(action)end
    assert(actions.tail and actions.tail~=actions.stoppedTail,'fresh normal reader missing after native stop');return
   end
   assert(actions.trim and tracks[actions.trim].started and tracks[actions.trim].progress,'real native trim did not progress')
   assert(actions.tail and tracks[actions.tail].started and tracks[actions.tail].progress,'independent native reader did not progress')
   local debts=T.ActionQueueSettlement.blockedReturns(player)
   if F.sharedCase(ids.case)then
    assert(evidence.shared and evidence.secondBoundary and tracks[actions.second].started and tracks[actions.second].progress,'shared exact second consumer did not complete')
    assert((not F.cancelCase(ids.case)or evidence.control and evidence.control.nativeStop.after)and(F.sharedStepCase(ids.case)or evidence.origin),'shared cancel/origin evidence missing')
    if F.sharedStepCase(ids.case)then assert(evidence.explicitRequested and actions.explicitEquip and tracks[actions.explicitEquip].progress and evidence.explicitBoundary,
     'later explicit primary menu did not execute after preserved native haircut/reader')end
    if F.cancelCase(ids.case)then
     assert(not actions.restore and not actions.returned and not evidence.blocked and #debts==0,'canceled first consumer left automatic shared cleanup or debt')
    else
     assert(evidence.blocked and #debts==1 and debts[1].itemId==ids.items.razor.id and debts[1].state=='blocked','completed shared consumer lost exact blocked debt')
    end
   elseif F.beltCase(ids.case)then
    assert(not actions.pickup and not actions.returned and #debts==0,'belt tool created inventory loan/debt')
    if ids.case=='belt-scissors-replace'then assert(evidence.replacement and actions.slotAttach and actions.slotDetach ,'newer native slot intent lost native actions')
    elseif F.beltPendingCase(ids.case)then
     local manual=tracks[actions.preparationEquip];local check=tracks[actions.pendingCheck]
     assert(not actions.restore and evidence.preparationBoundary and manual.admissions==1 and manual.allocated and manual.progress
      and check.admissions==1 and check.admittedAt<=tracks[actions.trim].admittedAt,
      'manual belt equip or pending check did not run exactly once')
     local phases=isClient()and{'perform'}or{'perform','complete'}
     assert(#manual.events==#phases*2,'duplicate or missing native manual Equip completion')
     for i,boundary in ipairs(phases)do
      local first,last=manual.events[i*2-1],manual.events[i*2]
      assert(first.phase==boundary and first.boundary=='begin'and last.phase==boundary and last.boundary=='finish'
       and last.succeeded and first.nativeRef==evidence.pendingEquip.nativeRef and last.nativeRef==first.nativeRef,
       'native manual Equip completion differs from the original allocation')
     end
     if isClient()then
      if not manual.lastAck or manual.lastAck=='started'then return end
      assert(manual.lastAck=='completed','Host did not complete the exact pending Equip')
     end
    elseif F.cancelCase(ids.case)then assert(not actions.restore,'unfinished belt grooming restored the old grip')
    else assert(actions.restore,'belt grooming hand restoration missing')end
    if F.cancelCase(ids.case)then assert(evidence.control and evidence.control.nativeStop.after,'belt active cancel lacked native stop')end
   elseif F.stopAfterPickup(ids.case)then
    assert(evidence.pickupStop and evidence.pickupStop.after and actions.heavyPickup and actions.restore
     and not actions.returned and #debts==1 and debts[1].itemId==ids.items.razor.id and debts[1].state=='blocked',
     'stopped heavy equip replayed pickup/return or lost exact borrowed-tool debt')
   elseif handDelay then
    evidence.handAuthority=handAuthority.complete()
    assert(actions.restore and not actions.returned and #debts==0,'hand Keep constructed a location return or lost debt retirement')
   elseif F.cancelCase(ids.case)then
    assert(evidence.control and evidence.control.nativeStop.after and not actions.heavyPickup and not actions.restore and not actions.returned and #debts==0,'unfinished grooming created automatic cleanup or debt')
   elseif F.returnedCase(ids.case)then
    assert((not F.heavyCase(ids.case)or actions.heavyPickup)and actions.restore and actions.returned and #debts==0 and not evidence.explicitRequested,'ordinary producer restore/return missing')
   elseif F.unavailableHeavy(ids.case)then
    assert(evidence.heavyRemoval and not actions.heavyPickup and not actions.restore and not actions.returned,'unavailable heavy recovery constructed native work')
    assert(#debts==1 and debts[1].itemId==ids.items.razor.id and debts[1].state=='blocked','unavailable heavy lost exact unpaid razor debt')
   elseif F.intentCase(ids.case)then
    assert(evidence.explicitRequested and actions.explicitEquip and not actions.restore and not actions.returned,
     'new primary intent allowed old restore or borrowed return construction')
    assert(#debts==1 and debts[1].itemId==ids.items.razor.id and debts[1].state=='blocked','new primary intent lost exact unpaid razor debt')
   else
    assert(evidence.origin and evidence.blocked and actions.restore and not evidence.explicitRequested,'origin change lost authority receipt, restored hammer, or visible debt')
    if ids.case=='keep-return'then assert(evidence.keep and #debts==0,'real Keep did not retire exact debt')
    else assert(#debts==1 and debts[1].itemId==ids.items.razor.id and debts[1].state=='blocked','unpaid blocked razor debt missing')end
   end
   if not F.verify(state)then return end
   if F.beltPendingCase(ids.case)then
    local bar=assert(getPlayerHotbar(player:getPlayerNum()));local tool=assert(F.find(player,ids.items.razor.id))
    assert(bar.attachedItems[ids.beltIndex]==tool,'primary scissors lost the native belt icon')
    evidence.finalIconId=tool:getID()
   end
   quiet=quiet or getTimestampMs();if getTimestampMs()-quiet<500 then return end
   evidence.debts=debts;evidence.queueIdle=true;evidence.nativeCallbacksUntouched=callbacksUnchanged();phase='verified';request('Verify')
  elseif phase=='verified'and receipt then
   local client=assert(F.verify(state));local published={}
   for _,row in ipairs(order)do
    local copy={};for key,value in pairs(row)do if key~='native'and key~='item'and key~='operation'and key~='receipt'and key~='lastAck'and key~='actor'and key~='queue'and key~='root'and key~='source'and key~='destination'and key~='transferDone'and key~='boundItem'then copy[key]=value end end
    published[#published+1]=copy
   end
   evidence.actions=published;evidence.after=client;observeEditor('after-completion')
   emit({event='case',id=ids.case,status='passed',ids=ids,clientPlacement=placementProof,client=client,server=receipt,evidence=evidence})
   if not isClient()then previous=authority end
   index=index+1
   if not config.cases[index]then emit({event='complete',cases=config.cases,performed=index-1,failed=0,skipped=0});raw('COMPLETE',{cases=config.cases});done=true;return end
   for _,debt in ipairs(T.ActionQueueSettlement.blockedReturns(player))do assert(T.ActionQueueExecution.keepReturn(player,debt.id),'explicit fixture debt retirement refused')end
   state,authority,ids,receipt,placement,placing,placementProof,quiet=nil,nil,nil,nil,nil,nil,nil,nil
   inventory,inventorySent,waitingFor,observedBaseline=nil,nil,nil,nil
   originReceipt,originRequestedAt,heavyReceipt,heavyRequestedAt,beltRequested,beltTraceAt,beltClientWorn,beltClientConfigured=nil,nil,nil,nil,nil,nil,nil,nil
   actions,tracks,order,evidence={},{},{},{};phase='prepare';since=getTimestampMs()
  end
 end)
 if not ok then fail(reason)end
end)
