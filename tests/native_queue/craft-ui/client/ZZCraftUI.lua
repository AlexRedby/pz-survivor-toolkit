require 'PZSurvivorToolkit/ActionQueuePanel'
require 'ISUI/Crafting/ISHandcraftWindow'
require 'Neat_Crafting/NC_CraftActionPanel'
require 'Project_Cook/PJCK_Window'
local Fixture=require 'QueueCraftUIFixture'
local BatchCancel=require 'QueueNeatBatchCancel'
local Shelf=require 'QueueCraftUIBorrowedSource'
local Volume=require 'QueueCraftUIVolume'
local Placement=require 'QueueNeatPlacement'
local Evolved=require 'QueueCookEvolved'
local config=require 'QueueTestSelection'
config.batchCancel=BatchCancel
config.worldPickupFixture=require 'QueueNeatWorldPickup'
config.mergedFixture=require 'QueueNeatMergedPickup'
-- Keep fixture helpers on the existing context to respect Kahlua's upvalue bound.
config.keepReturnFixture=require 'QueueNeatKeepReturn'
config.pendingReturnFixture=require 'QueueNeatPendingReturns'
config.channelFixture=require 'QueueNeatReadingChannel'
config.outputFixture=require 'QueueNeatOutputFixture'
config.routedOutputFixture=require 'QueueNeatRoutedOutput'
config.placedMoveFixture=require 'QueueNeatWaitingPlacement'
config.worldMoveFixture=require 'QueueNeatWaitingWorld'
config.waitingBatchFixture=require 'QueueNeatWaitingBatch'
config.keepPickerFixture=config.options and config.options.neat_keep_picker and require 'QueueNeatKeepPicker'or nil
local JSON=require 'QueueHealthEvents'
local actor=config.actor or 'client1'
local joined=actor=='client2'
local Sandwich=joined and require 'QueueCookSandwich'or nil
local SandwichFixture=joined and require 'QueueCookSandwichFixture'or nil
local Toolkit=PZSurvivorToolkit
local enabled=config.mode=='toolkit'
local neatStock=config.options and config.options.neat_stock_returns==true
local neatTransfers=neatStock and require 'Neat_Crafting/NC_VanillaInputTransfer'
local step,failed,phase,since,idle=1,0,'prepare',0,0
local started,done=false,false
local ids,state,authorityState,authority,previousAuthority,window,owner,logic,tail,actions
local evolvedRun
local preparation,preparationToken,preparationPickups,preparationMembers
local pickupAction,pickupTrace
local moveRun={}
local equipAttempts,equipRetryAt
local preparationTokenRefs = {}
local function tokenRef(token)
 local reference=preparationTokenRefs[token]
 if not reference then
  reference="operation-"..tostring(#preparationTokenRefs+1)
  -- Keep the array for stable serials and the token-keyed lookup for identity.
  preparationTokenRefs[#preparationTokenRefs+1]=token
  preparationTokenRefs[token]=reference
 end
 return reference
end
local stockRecipe,stockReturnSeen
local placementAction,placementProgress,placementBlocked,placementCleared,placementManual,placementIdleAt
local sandwichRun,actorStarted
local observerIds,observerBefore,observerAfter,observerReadySent,observerInstruction
local progress,picked,returned,boundaries={},{},{},{perform=0,complete=0}
local callbacks,callbackClass,returnsBeforeRead,localDeferrals
local interrupted,interruptionProgress
local removal,poolPhaseProof,manualMaterialIds,manualMaterialIdsAfterRemoval
local previousCleanupIds,previousBagIds={},{}
local secondAllocated,secondStarted=false,false
local outcomeTrace={};local tailProgress=false
local function case()return config.cases[step]end
local function evolved()return require('QueueCookEvolvedFixture').isCase(case())end
local function sandwich()return case()=='cook-sandwich-plain-joined'or case()=='cook-sandwich-enriched-joined'end
local function automatic()return case()=='vanilla-auto'or case()=='neat-auto'or case()=='cook-auto'end
local function context()return case():match('^context')~=nil end
local function pool()return case():find('missing-batch-pool',1,true)~=nil end
local function beforeReading()return Shelf.beforeReading(case())end
local function shelfCase()return Shelf.isCase(case())end
local function volumeCase()return Volume.isCase(case())and not Volume.isTailCase(case())end
local function moveCase()return config.waitingBatchFixture.isCase(case())or case()=='neat-move-waiting'or require('QueueNeatFluidFixture').moveCase(case())or config.outputFixture.moveCase(case())or config.routedOutputFixture.isCase(case())or config.placedMoveFixture.isCase(case())or config.worldMoveFixture.isCase(case())or beforeReading()end
local function outputBagCase()return case()=='neat-cancel-waiting-output-bag'end
local function bodyCase()return case()=='neat-cancel-body'or config.routedOutputFixture.cancelCase(case())or require('QueueNeatFluidFixture').bodyCase(case())end
local function preparationCase()return moveCase()or case()=='neat-cancel-preparation'or case()=='neat-complete-preparation'or case()=='neat-cancel-pickup'or config.outputFixture.pickupCase(case())or require('QueueNeatFluidFixture').pickupCase(case())or bodyCase()or case()=='neat-cancel-waiting'or outputBagCase()or require('QueueNeatFluidFixture').isCase(case())or Placement.waitingCase(case())or BatchCancel.isCase(case())end
local function waitingCase()return case()=='neat-cancel-waiting'or outputBagCase()or case()=='neat-cancel-waiting-fluid'or Placement.waitingCase(case())or BatchCancel.waiting(case())end
local function waitingPreparation()return waitingCase()or moveCase()end
local function pickupCase()return BatchCancel.worldPickup(case())or case()=='neat-cancel-pickup'or config.outputFixture.pickupCase(case())or require('QueueNeatFluidFixture').pickupCase(case())or case()=='neat-cancel-all-pickup'or BatchCancel.laterPickup(case())end
local function preparationComplete()return case()=='neat-complete-preparation'end
local function failure()return BatchCancel.isCase(case())or waitingCase()or bodyCase()or pickupCase()or case()=='neat-cancel-preparation'or case():find('cancel-active',1,true)~=nil or pool()end
local function queue()return ISTimedActionQueue.getTimedActionQueue(getPlayer())end
local function sorted(set)local out={};for id in pairs(set)do out[#out+1]=id end;table.sort(out);return out end
local function observeVolumePosition(action)
 config.channelFixture.position(moveRun,action)
 local proof=moveRun.reading and moveRun.reading.volume
 if not volumeCase()or not proof then return end
 proof.sameTile=proof.sameTile and getPlayer():getSquare()==moveRun.volumeSquare
 if action and(action.Type=='ISWalkToTimedAction'or action.Type=='ISPathFindAction'or action.Type=='ISWalkToTimedActionF')then
  proof.walkingStarts=proof.walkingStarts+1
 end
end
local function refreshSources(player,waitForSources)
 getPlayerInventory(player:getPlayerNum()):refreshBackpacks();getPlayerLoot(player:getPlayerNum()):refreshBackpacks()
 local containers=ISInventoryPaneContextMenu.getContainers(player)
 for _,id in ipairs(ids.bags)do
  local bag=assert(state.root:getItemById(id));local found=false
  for i=0,containers:size()-1 do if containers:get(i)==bag:getItemContainer()then found=true end end
  if not found and waitForSources then return false end
  assert(found,'UI did not expose an equipped exact tool source')
 end
 if ids.placement then
  local floor=state.placed:getContainer()
  assert(floor and floor:getType()=='floor'and floor:getItemById(ids.placement.id)==state.placed,
   'UI did not expose the placed tool in the real floor cache')
  if not containers:contains(floor)then containers:add(floor)end
 end
 if ids.returnSources then
  local Sources=require 'QueueNeatPendingSources'
  local cargo=assert(Sources.source(player,ids.returnSources,2))
  if not containers:contains(cargo)and waitForSources then return false end
  assert(containers:contains(cargo),'ordinary loot UI did not expose exact parked cargo')
  containers=Sources.exposeNestedSource(player,ids.returnSources)
 end
 if ids.worldSources then
  local World=require 'QueueNeatWorldSource'
  for _,spec in ipairs(ids.worldSources)do
   local source=assert(World.fixed(spec,player))
   if not containers:contains(source)and waitForSources then return false end
   assert(containers:contains(source),'ordinary loot UI did not expose fixed world pickup source')
  end
  state.worldSourcesDiscovered=true
 end
 state.containers=containers
 return true
end
local function equipBodySources(player)
 local worn=assert(state.root:getItemById(ids.bags[1]))
 local held=assert(state.root:getItemById(ids.bags[2]))
 local needsWear=player:getWornItem(worn:canBeEquipped())~=worn
 local needsHold=player:getSecondaryHandItem()~=held
 if not needsWear and not needsHold then return refreshSources(player,true)end
 local now=getTimestampMs()
 if now<equipRetryAt then return false end
 assert(equipAttempts<3,'Neat source bags did not settle: worn='..tostring(not needsWear)..' held='..tostring(not needsHold))
 if waitingPreparation()then print('[CRAFT_UI_TEST] WAITING_EQUIPMENT attempt='..tostring(equipAttempts+1)
  ..' worn='..tostring(not needsWear)..' held='..tostring(not needsHold))end
 -- Host may still be attaching the local player when a prepared bag is first visible.
 if needsWear then ISInventoryPaneContextMenu.onWearItems({worn},player:getPlayerNum())end
 if needsHold then ISInventoryPaneContextMenu.OnSecondWeapon({held},player:getPlayerNum())end
 equipAttempts=equipAttempts+1;equipRetryAt=now+1000;idle=0
 return false
end
local function emit(value)
 value.suite='craft-ui';value.kind=config.kind;value.mode=config.mode
 value.actor=joined and assert(getPlayer()):getUsername()or 'client1'
 if value.event=='observer'then print('[CRAFT_UI_OBSERVER] '..JSON.encode(value))else JSON.emit(value)end
end
local function observerTick(player)
 assert(player:getUsername()=='client1','joined fixture observer identity differs')
 assert(#queue().queue==0 and not player:hasTimedActions(),'host observer performed unexpected timed actions')
 if not observerReadySent then
  if step==1 then emit({event='setup',cases=config.cases,expected=#config.cases,queueEnabled=enabled,
   nativeDurations=true,participation='observer',producerActor=actor})end
  sendClientCommand('CraftUITest','ObserverReady',{case=case()});observerReadySent=true;phase='observer-awaiting-prepare'
 end
 if not observerIds or not observerInstruction then return end
 local snapshot=SandwichFixture.observerSnapshot(player,observerIds,observerInstruction)
 if not snapshot then return end
 if observerInstruction=='before'then
  assert(not observerBefore,'duplicate independent observer before snapshot');observerBefore=snapshot
  emit({event='observer',id=case(),stage='before',snapshot=snapshot})
  sendClientCommand('CraftUITest','ObservedBefore',{case=case(),snapshot=snapshot})
  observerInstruction=nil;phase='observer-awaiting-effects'
 elseif observerInstruction=='after'then
  assert(observerBefore and not observerAfter,'invalid independent observer after snapshot');observerAfter=snapshot
  emit({event='observer',id=case(),stage='after',snapshot=snapshot})
  sendClientCommand('CraftUITest','Observed',{case=case(),snapshot=snapshot})
  observerInstruction=nil;phase='observer-awaiting-done'
 end
end
local function shelfIntervention(value)
 local proof=moveRun.shelfProof
 assert(not proof.intervention and value.variant==ids.shelf.variant,'unexpected shelf authority reply')
 proof.intervention=value
 if value.variant=='full'then
  -- In Host capacity can be authoritative only. The blocked return itself
  -- will require the native server rejection when client admission succeeds.
  proof.interventionObserved=true
  proof.interventionWhileReading=queue().current==moveRun.resumed and moveRun.resumed:isStarted()
 end
end
local function request(command)
 if isClient()then sendClientCommand('CraftUITest',command,{case=case()})
 elseif command=='Prepare'then
  authorityState=Fixture.prepare(getPlayer(),case(),previousAuthority);previousAuthority=nil;ids=Fixture.descriptor(authorityState)
  print('[CRAFT_UI_TEST] PREPARED '..JSON.encode(ids))
 elseif command=='BlockShelf'then
  shelfIntervention(Shelf.block(authorityState))
 elseif command=='RemovePool'then
  removal=Fixture.removePool(authorityState);print('[CRAFT_UI_TEST] REMOVED '..JSON.encode(removal))
 elseif command=='ClearPlacementBlocker'then
  placementCleared=Fixture.clearPlacementBlocker(authorityState)
 else
  authority=assert(Fixture.verify(authorityState));print('[CRAFT_UI_TEST] VERIFIED '..JSON.encode(authority))
 end
end
Events.OnServerCommand.Add(function(module,command,value)
 if module=='PZSurvivorToolkitActions'and command=='State'and config.keepReturnFixture.serverState(value)then return end
 if module=='PZSurvivorToolkitActions'and command=='State'and config.mergedFixture.isCase(case())
  and config.mergedFixture.serverState(value)then return end
 if module=='PZSurvivorToolkitActions'and command=='State'and value.kind=='ISHandcraftAction'and ids and failure()then
  local first=actions and actions[1]or bodyCase()and queue().current
  if BatchCancel.later(case())then
   first=queue().current
   for _,action in ipairs(actions or {})do
    if value.transaction==action.toolkitNativeTransaction and value.kind==action.toolkitNativeKind then first=action;break end
   end
  end
  if first and value.player==ids.playerId and value.transaction==first.toolkitNativeTransaction
   and value.kind==first.toolkitNativeKind then
   local row={protocol=value.protocol,player=value.player,transaction=value.transaction,kind=value.kind,token=value.token,state=value.state}
   outcomeTrace[#outcomeTrace+1]=row
   print('[CRAFT_UI_TEST] OUTCOME '..JSON.encode({case=case(),receipt=row}));return
  end
 end
 if module~='CraftUITest'then return end
 assert(command~='Failed',value.error)
 if joined and getPlayer()and getPlayer():getUsername()=='client1'then
  assert(value.case==case(),'observer server case differs')
  if command=='ObservePrepared'then
   assert(not observerIds,'duplicate observer preparation');observerIds=value;observerInstruction='before'
  elseif command=='Observe'then
   assert(observerBefore and not observerAfter and not observerInstruction,'observer effect request differs')
   observerInstruction='after'
  elseif command=='Done'then
   assert(observerBefore and observerAfter and not observerInstruction,'observer completed before independent snapshots')
   emit({event='case',id=case(),status='observed',participation='observer',producerActor=actor,
    before=observerBefore,after=observerAfter})
   if step==#config.cases then
    emit({event='complete',cases=config.cases,expected=#config.cases,performed=0,observed=#config.cases,failed=0,skipped=0})
    print('[CRAFT_UI_TEST] COMPLETE actor=client1');done=true
   else
    step=step+1;since=getTimestampMs();phase='observer-ready'
    observerIds,observerBefore,observerAfter,observerReadySent=nil,nil,nil,nil
   end
  else error('unexpected observer server command '..tostring(command))end
  return
 end
 if command=='Start'then assert(joined and value.case==case()and not actorStarted,'actor start barrier differs');actorStarted=true;return end
 if command=='BlockShelf'then shelfIntervention(value)
 elseif command=='Prepared'then ids=value elseif command=='Verified'then authority=value elseif command=='Removed'then removal=value
 elseif command=='PlacementBlockerCleared'then placementCleared=value end
end)
-- Observe the unchanged vanilla transfer at the native callback boundary.
-- Host uses vanilla item transactions rather than the handcraft State protocol.
local function pickupSample(action,stage,succeeded)
 if action~=pickupAction then return false end
 local transaction=action.transactionId or 0
 local item=state.root:getItemById(action.item:getID())
 local row={stage=stage,transaction=transaction,
  done=isClient()and transaction~=0 and isItemTransactionDone(transaction)==true or false,
  rejected=isClient()and transaction~=0 and isItemTransactionRejected(transaction)==true or false,
  inRoot=item and item:getContainer()==state.root or false}
 if stage=='finish'then row.succeeded=succeeded==true end
 pickupTrace[#pickupTrace+1]=row
 return true
end
local function moveTransferSample(action,stage,succeeded)
 if not moveCase()or not moveRun.transfers or(action.Type~='ISInventoryTransferAction'and action.Type~='NC_ReturnPlacedItemAction')then return false end
 if config.outputFixture.event(moveRun,action,stage,succeeded)or config.routedOutputFixture.event(moveRun,action,stage,succeeded)then return true end
 if config.worldMoveFixture.isCase(case())then config.worldMoveFixture.transfer(moveRun,action,ids)end
 local id=action.item and action.item:getID()
 for _,entry in ipairs(moveRun.transfers)do if id==entry.id then
  local direction=config.placedMoveFixture.returnAction(moveRun,action,ids)and'putback'
   or action.destContainer==state.root and 'pickup'or action.srcContainer==state.root and 'putback'
  local witness=direction and entry[direction]
  if not witness then return false end
  witness[stage]=witness[stage]+1
  if direction=='pickup'then
   witness.original=witness.original and entry.action==action
   witness.token=tokenRef(action.toolkitQueueOperation)
  end
  if stage=='finish'then witness.succeeded=witness.succeeded and succeeded==true end
  return true
 end end
 return false
end
local function shelfTransferSample(action,stage,succeeded)
 if not shelfCase()or not moveRun.shelfProof then return false end
 if Shelf.floorCase(case())and action==moveRun.bookReturn then return false end
 local role=action==moveRun.bookPickup and'pickup'or action==(moveRun.floorPlacement or moveRun.bookReturn)and'putback'
 if not role then return false end
 local proof=moveRun.shelfProof[role];proof[stage]=proof[stage]+1
 if stage=='finish'then proof.succeeded=proof.succeeded and succeeded==true end
 return true
end
local function canonicalShelfBook()
 local book=state.root:getItemById(ids.book)
 -- getItemById also sees items inside the worn bag before native pickup.
 if not book or book:getContainer()~=state.root then return end
 assert(book:getFullType()=='Base.BookCarpentry1','canonical borrowed book type changed')
 state.book=book;return book
end
local function sealShelfReturn()
 if moveRun.returnPreview then return end
 local command=moveRun.bookReturn
 local action,before=Toolkit.ActionQueueFloorReturn.originalReturn(command)or command,moveRun.returnStructure
 local group=action.queueList and action.queueList[1]
 assert(before and action.srcContainer==before.source and action.destContainer==before.destination
  and action.item and action.item:getID()==ids.book and action.queueList==before.groups and #action.queueList==1
  and group==before.group and group.items==before.items and #group.items==1 and group.items[1]:getID()==ids.book
  and group.time==before.time and group.type==before.kind,'shelf original native return structure changed during pickup')
 -- Native pickup may replace the root replica; seal each native alias exactly
 -- as it exists at the progressed reader checkpoint, without repairing either.
 if Shelf.floorCase(case())then
  moveRun.returnCommandPreview={command=command,native=action,resolver=command.addActionsFunction,args=command.args,record=command.toolkitQueueCommand}
 end
 moveRun.returnPreview={item=action.item,groups=action.queueList,group=group,items=group.items,member=group.items[1],
  time=group.time,kind=group.type,source=action.srcContainer,destination=action.destContainer}
end
local function shelfReadiness(player)
 local book=canonicalShelfBook();local original=moveRun.current;local q=queue();local found=false
 for _,action in ipairs(q.queue)do if action==original then found=true end end
 local elapsed=getTimestampMs()-moveRun.readerQueuedAt
 if not found or elapsed>15000 and not moveRun.readinessPrinted then
  moveRun.readinessPrinted=true
  print('[CRAFT_UI_TEST] SHELF_READINESS '..JSON.encode({case=case(),elapsed=elapsed,readerQueued=found,
   currentType=q.current and q.current.Type or false,currentReader=q.current==original,
   nativeAllocated=original.action~=nil,nativeStarted=original:isStarted()==true,
   canonicalRoot=book~=nil,sameReaderReplica=book~=nil and original.item==book,
   bookPages=book and book:getAlreadyReadPages()or false,characterPages=player:getAlreadyReadPages('Base.BookCarpentry1'),
   delta=original:getJobDelta()}))
 end
 assert(found,'shelf native reader left queue before paid checkpoint')
 assert(elapsed<90000,'shelf native reader readiness deadline before paid checkpoint')
 if book then assert(book:getAlreadyReadPages()<ids.reading.total,'shelf native reader completed before paid checkpoint')end
 return book
end
local function returnUnchanged()
 local command=moveRun.bookReturn;local action=Toolkit.ActionQueueFloorReturn.originalReturn(command)or command
 local before=moveRun.returnPreview
 if Shelf.floorCase(case())then
  local saved=moveRun.returnCommandPreview
  if not saved or command~=saved.command or action~=saved.native or command.addActionsFunction~=saved.resolver
   or command.args~=saved.args or command.toolkitQueueCommand~=saved.record then return false end
 end
 local group=action and action.queueList and action.queueList[1]
 return before and action.srcContainer==before.source and action.destContainer==before.destination
  and action.item==before.item and action.queueList==before.groups and #action.queueList==1
  and group==before.group and group.items==before.items and #group.items==1 and group.items[1]==before.member
  and group.time==before.time and group.type==before.kind
end
assert(Toolkit.ActionQueueLifecycle.registerObserver('fixture.craft-ui-pickup' ,{
 started=function(action)
  config.mergedFixture.started(action)
  config.outputFixture.event(moveRun,action,'start')
  config.routedOutputFixture.event(moveRun,action,'start')
  config.placedMoveFixture.started(moveRun,action)
  config.worldMoveFixture.started(moveRun,action)
  BatchCancel.started(action)
  config.waitingBatchFixture.started(moveRun,action,tail)
  if BatchCancel.worldPickup(case())then config.worldPickupFixture.started(action)end
  config.keepReturnFixture.event(action,'starts')
  config.pendingReturnFixture.event(action,'starts')
  config.channelFixture.started(moveRun,action,state,ids,preparationMembers)
  if volumeCase()and moveRun.reading and moveRun.reading.volume then
   observeVolumePosition(action)
   local proof=moveRun.reading.volume;local role
   if action==moveRun.volumeApproach then
    role='approach';proof.approach.starts=proof.approach.starts+1
    proof.approach.sameAction=action.toolkitQueueCommand==moveRun.volumeApproachRecord
     and action.addActionsFunction==moveRun.volumeApproachResolver and action.args==moveRun.volumeApproachArgs
    proof.approach.sameToken=action.toolkitQueueOperation==moveRun.volumeToken
   end
   if action==moveRun.volume then
    role='volume';proof.starts=proof.starts+1
    proof.sameToken=action.toolkitQueueOperation==moveRun.volumeToken
    proof.sameAction=action.device==state.tv and action.deviceData==state.tv:getDeviceData()
     and action.secondaryItem==ids.volume.target and action.mode=='SetVolume'
   elseif preparationMembers and action==preparationMembers[1]then role='craft'
   elseif action.Type=='ISReadABook'and action~=moveRun.current and action.item and action.item:getID()==ids.book then role='reader'
   elseif action==moveRun.bookReturn then role='return'
   elseif action==moveRun.independent then role='tail'end
   if role then proof.order[#proof.order+1]=role end
  end
  if shelfCase()and moveRun.shelfProof then
   if Shelf.floorCase(case())and action.Type=='PZSurvivorToolkitReturnFloorBook'and action.item and action.item:getID()==ids.book then
    assert(not moveRun.floorPlacement or moveRun.floorPlacement==action,'duplicate exact floor-book placement')
    moveRun.floorPlacement=action;local proof=moveRun.shelfProof.floorReturn
    proof.placementStarts=proof.placementStarts+1
    proof.sameToken=action.toolkitQueueOperation==moveRun.current.toolkitQueueOperation
    proof.afterRead=moveRun.reading.resumed.performFinish==1
    proof.nativeOriginUnchanged=returnUnchanged()
    proof.originSame=action.sq==getCell():getGridSquare(ids.shelf.x,ids.shelf.y,ids.shelf.z)
    proof.sameSquare=Shelf.present(state.shelf,getPlayer())
   end
   if action==moveRun.bookReturn then
    local proof=moveRun.shelfProof
    proof.returnOriginalAtAdmission=returnUnchanged()and action.toolkitQueueOperation==moveRun.current.toolkitQueueOperation
    proof.returnAfterRead=moveRun.reading.resumed.performFinish==1
    if proof.floorReturn then proof.floorReturn.commandStarts=proof.floorReturn.commandStarts+1 end
    if proof.bagSource then proof.bagSource.wornAtReturn=Shelf.present(state.shelf,getPlayer())end
   elseif action==moveRun.independent then
    moveRun.shelfProof.independentStarts=moveRun.shelfProof.independentStarts+1
    moveRun.shelfProof.independentAfterRead=moveRun.reading.resumed.performFinish==1
   end
  end
  if beforeReading()and preparationMembers then
   for index,member in ipairs(preparationMembers)do
    if action==member then moveRun.reading.memberStarts[#moveRun.reading.memberStarts+1]=index end
   end
  end
  if not beforeReading()or not moveRun.reading or action.Type~='ISReadABook'
   or not action.item or action.item:getID()~=ids.book then return end
  if shelfCase()then canonicalShelfBook()end
  local proof=moveRun.reading
  if not moveRun.current or action==moveRun.current then
   moveRun.current=action;proof.original.starts=proof.original.starts+1
  else
   moveRun.resumed=action;proof.resumed.starts=proof.resumed.starts+1
   proof.original.nativeRemoved=not action.character:getCharacterActions():contains(moveRun.originalNative)
   proof.resumed.sameBook=action.item==moveRun.current.item
   proof.resumed.sameToken=action.toolkitQueueOperation==moveRun.current.toolkitQueueOperation
   proof.resumed.startPage=action.startPage
   proof.resumed.pages=state.book:getAlreadyReadPages()
   proof.resumed.characterPages=getPlayer():getAlreadyReadPages(state.book:getFullType())
   if shelfCase()then
    local shelfProof=moveRun.shelfProof
    shelfProof.returnOriginalAtResume=returnUnchanged()and moveRun.bookReturn.toolkitQueueOperation==moveRun.current.toolkitQueueOperation
    if shelfProof.bagSource then shelfProof.bagSource.wornAtResume=Shelf.present(state.shelf,getPlayer())end
    local view=Toolkit.ActionQueueSettlement.operationState(moveRun.current)
    for _,loan in ipairs(view and view.borrowings or{})do
     if loan.id==ids.book and loan.fullType=='Base.BookCarpentry1'and loan.state=='active'then shelfProof.borrowingObserved=true end
    end
   end
   proof.resumed.bodyCompleted=boundaries.perform==1 and #actions==1 and progress[1]==true
   tail=action
  end
 end,
 begin=function(action,nativePhase)
  config.waitingBatchFixture.event(moveRun,action,nativePhase,false)
  if config.mergedFixture.begin(action,nativePhase)then return true end
  if nativePhase=='perform'then config.pendingReturnFixture.event(action,'performBegin');config.keepReturnFixture.event(action,'performBegin')
  elseif nativePhase=='stop'then config.pendingReturnFixture.event(action,'stopBegin');config.keepReturnFixture.event(action,'stopBegin')end
  if volumeCase()and action==moveRun.volume and nativePhase=='perform'then
   local proof=moveRun.reading.volume;proof.performBegin=proof.performBegin+1
  end
  if nativePhase=='perform'then config.channelFixture.event(moveRun,action,'performBegin')end
  if beforeReading()and moveRun.reading then
   local record=action==moveRun.current and moveRun.reading.original or action==moveRun.resumed and moveRun.reading.resumed
   if record and nativePhase=='perform'then
    record.performBegin=record.performBegin+1;return true
   end
  end
  if nativePhase=='perform'then
   local shelf=shelfTransferSample(action,'begin');local firstPickup=BatchCancel.samplePickup(action,'begin')
   local moved=moveTransferSample(action,'begin');return pickupSample(action,'begin')or moved or shelf or firstPickup
  end
 end,
 finish=function(action,nativePhase,succeeded)
  config.mergedFixture.finished(action,nativePhase,succeeded)
  config.worldMoveFixture.finished(moveRun,action,nativePhase,succeeded)
  BatchCancel.finished(action,nativePhase,succeeded)
  config.waitingBatchFixture.event(moveRun,action,nativePhase,true,succeeded)
  if BatchCancel.worldPickup(case())then config.worldPickupFixture.finished(action,nativePhase,succeeded)end
  if nativePhase=='perform'then config.pendingReturnFixture.event(action,'performFinish',succeeded);config.keepReturnFixture.event(action,'performFinish',succeeded)
  elseif nativePhase=='stop'then config.pendingReturnFixture.event(action,'stopFinish',succeeded);config.keepReturnFixture.event(action,'stopFinish',succeeded)end
  if volumeCase()and action==moveRun.volume and nativePhase=='perform'then
   local proof=moveRun.reading.volume;proof.performFinish=proof.performFinish+1;proof.succeeded=proof.succeeded and succeeded==true
  end
  if nativePhase=='perform'then config.channelFixture.event(moveRun,action,'performFinish',succeeded)end
  if beforeReading()and moveRun.reading then
   local record=action==moveRun.current and moveRun.reading.original or action==moveRun.resumed and moveRun.reading.resumed
   if record and nativePhase=='perform'then
    record.performFinish=record.performFinish+1
    record.succeeded=record.succeeded and succeeded==true
   end
  end
  if nativePhase=='perform'then BatchCancel.samplePickup(action,'finish',succeeded);shelfTransferSample(action,'finish',succeeded);pickupSample(action,'finish',succeeded);moveTransferSample(action,'finish',succeeded)end
 end}), 'Neat pickup native observer unavailable')
local begin=Toolkit.ActionQueueLifecycle.begin
Toolkit.ActionQueueLifecycle.begin=function(action,nativePhase)
 local active=begin(action,nativePhase)
 for _,expected in ipairs(actions or {})do
  if action==expected and active and Toolkit.ActionQueueLifecycle.current(action.character)==action
   and boundaries[nativePhase]~=nil then boundaries[nativePhase]=boundaries[nativePhase]+1 end
 end
 return active
end
local defer=Toolkit.ActionQueueOperations.deferCompletion
Toolkit.ActionQueueOperations.deferCompletion=function(q,action)
 local result=defer(q,action)
 for _,expected in ipairs(actions or {})do if action==expected and result then localDeferrals=localDeferrals+1 end end
 return result
end
local function openUI(player,recipe)
 if case():match('^vanilla%-')then
  window=ISXuiSkin.build(XuiManager.GetDefaultSkin(),'HandcraftWindow',ISHandcraftWindow,20,20,900,600,player,nil,'InHandCraft')
  window:initialise();window:instantiate();window:addToUIManager()
  local panel=assert(window.handCraftPanel);logic=panel.logic;owner=assert(panel.recipePanel.craftControl)
  assert(getmetatable(owner)==ISWidgetHandCraftControl,'vanilla control replaced')
  callbackClass='ISWidgetHandCraftControl'
 elseif case():match('^neat%-')then
  ISEntityUI.OpenHandcraftWindow(player,nil,'InHandCraft',true,recipe)
  window=assert(ISEntityUI.GetWindowInstance(player:getPlayerNum(),'HandcraftWindow'))
  local panel=assert(window.HandCraftPanel or window.handCraftPanel)
  logic=panel.logic;owner=assert(panel.craftActionPanel)
  assert(getmetatable(owner)==NC_CraftActionPanel,'Neat control replaced');callbackClass='NC_CraftActionPanel'
  if neatStock then
   owner:setOutputDestination('inventory')
   local proof=require 'PZSurvivorToolkit/SourceProof'
   local prefix='media/lua/client/Neat_Crafting/'
   assert(proof.matches(prefix..'NC_CraftActionPanel.lua',4110353009,'Neat_Crafting',true)
      and proof.matches(prefix..'NC_VanillaInputTransfer.lua',2310616250,'Neat_Crafting',true)
      and proof.matches(prefix..'NC_BatchInputSelection.lua',2354531807,'Neat_Crafting',true)
      and proof.matches(prefix..'NC_InputUseFilter.lua',3553695535,'Neat_Crafting',true),'Neat stock sources differ')
   assert(not getActivatedMods():contains('P4TidyUpMeister')and not neatTransfers.isDirectCraftEnabled(),
    'Neat stock control requires vanilla-style transfers without P4')
   if ids.placement then
    assert(proof.matches(prefix..'NC_ReturnToPlace.lua',1726696580,'Neat_Crafting',true)
      and proof.closure(NC_ReturnToPlace.capturePlacedWorldOrigin,'NC_ReturnToPlace.lua'),'Neat placement capture source differs')
    if not Placement.waitingCase(case())and not Placement.keptCase(case())then
     assert(proof.matches('media/lua/shared/Neat_Crafting/NC_ReturnPlacedItemAction.lua',1912816228,'Neat_Crafting',true),
      'Neat return placement source differs')
     assert(proof.closure(NC_ReturnToPlace.onContextReturn,'NC_ReturnToPlace.lua')
       and proof.closure(NC_ReturnPlacedItemAction.complete,'NC_ReturnPlacedItemAction.lua'),'Neat placement implementation changed')
    end
   end
  end
 else
  window=PJCK_Window:new(20,20,900,600,player);window:initialise();window:instantiate();window:addToUIManager()
  window:switchToPanel('craft')
  local panel=assert(window.HandCraftPanel);logic=panel.logic;owner=assert(panel.craftActionPanel)
  assert(getmetatable(owner)==PJCK_CraftActionPanel,'Project Cook control replaced');callbackClass='PJCK_CraftActionPanel'
 end
 logic:setContainers(state.containers);logic:setRecipe(recipe);logic:setManualSelectInputs(not automatic());logic:clearManualInputs()
 if automatic()then return end
 for index=0,recipe:getInputs():size()-1 do
  local input=recipe:getInputs():get(index);local items=ArrayList.new()
  if config.mergedFixture.isCase(case())then require('QueueNeatMergedFixture').selectInput(index,ids,state.root,items)
  elseif ids.fluidInput and index==3 then items:add(assert(state.root:getItemById(ids.fluidInput.id)))
  elseif index==0 then for i,id in ipairs(ids.materials)do if not BatchCancel.all(case())or i==1 then items:add(assert(state.root:getItemById(id)))end end
  else
   local id=ids.toolMeta[index].id
   if ids.returnSources then
    items:add(assert(require('QueueNeatPendingSources').source(player,ids.returnSources,index)):getItemById(id))
   elseif ids.worldSources then
    local source=assert(require('QueueNeatWorldSource').fixed(ids.worldSources[index],player))
    local item=source:getItemById(id)
    assert(item,'selected world tool absent from its original source')
    items:add(item)
   else
    items:add(assert(ids.placement and id==ids.placement.id and state.placed or state.root:getItemById(id)))
   end
  end
  if not config.keepPickerFixture or index~=1 then
   assert(logic:setManualInputsFor(input,items),'UI explicit input selection rejected')
  end
 end
 if config.keepPickerFixture then
  local panel=assert(owner.HandCraftPanel)
  local keep=assert(state.root:getItemById(ids.toolMeta[1].id))
  config.keepPicker=config.keepPickerFixture.select(panel,recipe:getInputs():get(1),keep)
 end
end
local function callbackSnapshot(action)
 return {action.onStartFunc,action.onStartTarget,action.onCompleteFunc,action.onCompleteTarget,
  action.onCancelFunc,action.onCancelTarget}
end
local function stockCallbacks(action)
 return action.onStartFunc==owner.onHandcraftActionStart and action.onStartTarget==owner
  and action.onCompleteFunc==owner.onHandcraftActionComplete and action.onCompleteTarget==owner
  and action.onCancelFunc==owner.onHandcraftActionCancelled and action.onCancelTarget==owner
end
local function snapshotCallbacks()
 callbacks={}
 for i,action in ipairs(actions)do
  assert(action:getDuration()==150 and not action.character:isTimedActionInstant(),'UI native duration changed')
  assert(Toolkit.ActionQueueCraft.supports(action),'UI craft callback owner unsupported: '..case())
  callbacks[i]=callbackSnapshot(action)
  if context()then
   logic=action.onCompleteTarget;assert(action.onCompleteFunc==ISInventoryPaneContextMenu.OnNewCraftComplete,'context callback replaced')
  else
   assert(action.onStartTarget==owner and action.onCompleteTarget==owner and action.onCancelTarget==owner,'UI callback target differs')
  end
 end
end
local function captureMaterialIds()
 local result={}
 local recipe=actions[1].craftRecipe
 local materialIndex=recipe:getIndexForIO(recipe:getInputs():get(0))
 local expected={};for _,id in ipairs(ids.materials)do expected[id]=true end
 for i,action in ipairs(actions)do
  local selected=assert(action.manualInputs[materialIndex]);local selectedIds={}
  assert(selected:size()==2,'UI craft did not retain the full shared material pool')
  for index=0,selected:size()-1 do
   local item=selected:get(index);assert(item:getFullType()=='Base.Plank'and expected[item:getID()],'UI shared pool selected another material')
   assert(not selectedIds[item:getID()],'UI shared pool contains duplicate material identity');selectedIds[item:getID()]=true
  end
  result[i]=sorted(selectedIds)
 end
 return result
end
local function reader(player,book,remaining,allPreparation)
 local pages=book:getNumberOfPages()-(remaining or 1)
 book:setAlreadyReadPages(pages);player:setAlreadyReadPages(book:getFullType(),pages)
 local action=ISReadABook:new(player,book)
 assert(action.minutesPerPage==2.0 and action.maxTime>1,'UI reader duration changed')
 if allPreparation then BatchCancel.enqueueReader(action)else ISTimedActionQueue.add(action)end
 return action
end
local function enqueueReader(player)
 tail=reader(player,state.book,nil,BatchCancel.before(case()))
end
local function enqueue(player)
 if sandwich()then
  sandwichRun=sandwichRun or Sandwich.start(player,state,ids,enabled)
  if not sandwichRun.dispatched then Sandwich.continueStart(sandwichRun)end
  Sandwich.observe(sandwichRun)
  return sandwichRun.dispatched==true
 end
 if evolved()then
  evolvedRun=evolvedRun or Evolved.start(player,state,ids,enabled,config.options and config.options.cook_native_effects_only==true)
  if not evolvedRun.dispatched then Evolved.continueStart(evolvedRun)end
  return evolvedRun.dispatched==true
 end
 local recipe=assert(getScriptManager():getCraftRecipe(config.mergedFixture.isCase(case())and require('QueueNeatMergedFixture').recipe(case())or BatchCancel.all(case())and 'QueueBorrowedToolsAll'or require('QueueNeatFluidFixture').isCase(case())and 'QueueBorrowedToolsFluid'or 'QueueBorrowedTools'))
 if context()then
  callbackClass='context'
  local menu=ISContextMenu.get(player:getPlayerNum(),20,20)
  menu:addOption(recipe:getTranslationName(),state.root:getItemById(ids.materials[1]),
   ISInventoryPaneContextMenu.OnNewCraft,recipe,player:getPlayerNum(),false)
  menu.mouseOver=1;menu:onJoypadDown(Joypad.AButton)
 else
  if not window then openUI(player,recipe);return false end
  logic:canPerformCurrentRecipe()
  if not logic:canPerformCurrentRecipe()then return false end
  if moveCase()then
   if not moveRun.current then
    if beforeReading()then
     moveRun.reading={memberStarts={},original={starts=0,performBegin=0,performFinish=0,succeeded=true},
      resumed={starts=0,performBegin=0,performFinish=0,succeeded=true,nativeProgress=false}}
     if shelfCase()then
      local sourceProof=require 'PZSurvivorToolkit/SourceProof'
      local producer,readProducer=ISInventoryPaneContextMenu.onLiteratureItems,ISInventoryPaneContextMenu.readItem
      assert(sourceProof.closure(producer,'ISInventoryPaneContextMenu.lua')and sourceProof.closure(readProducer,'ActionQueueOperations.lua'),
       'shelf native literature producer source changed')
      moveRun.literatureProducer,moveRun.readProducer=producer,readProducer
      local proof={producer='ISInventoryPaneContextMenu.onLiteratureItems/readItem',sourceBound=true,pickup={begin=0,finish=0,succeeded=true},
       putback={begin=0,finish=0,succeeded=true},returnOriginalAtAdmission=false,returnAfterRead=false,independentStarts=0,intervention=false}
      moveRun.shelfProof=proof;moveRun.reading.shelf=proof
      if Shelf.floorCase(case())then
       proof.floorReturn={commandStarts=0,placementStarts=0}
      end
      if Shelf.bagCase(case())then
       assert(Shelf.present(state.shelf,player),'native literature source lost exact carried bag ancestry')
       proof.bagSource={id=state.shelf:getID(),location=ids.shelf.location,wornAtStart=true}
       if ids.shelf.outerBag then proof.bagSource.outerId=ids.shelf.outerBag end
      end
      state.book:setAlreadyReadPages(ids.reading.initialPages);player:setAlreadyReadPages(state.book:getFullType(),ids.reading.initialPages)
      ISInventoryPaneContextMenu.onLiteratureItems({state.book},player:getPlayerNum())
      for _,action in ipairs(queue().queue)do
       if action.Type=='ISReadABook'and action.item==state.book then moveRun.current=action
       elseif Shelf.floorCase(case())and Toolkit.ActionQueueFloorReturn.originalReturn(action)then
        assert(not moveRun.bookReturn,'duplicate floor return command');moveRun.bookReturn=action
       elseif action.Type=='ISInventoryTransferAction'and action.item==state.book then
        if action.destContainer==state.root then moveRun.bookPickup=action
        elseif action.srcContainer==state.root and action.destContainer==Shelf.container(state.shelf)then moveRun.bookReturn=action end
       end
      end
      assert(moveRun.current and moveRun.bookPickup and moveRun.bookReturn,'native shelf producer omitted exact pickup/read/return')
      assert(moveRun.bookPickup.srcContainer==Shelf.container(state.shelf)and moveRun.bookPickup.destContainer==state.root,
       'native borrowed book pickup source changed')
      assert(moveRun.current.minutesPerPage==2.0 and moveRun.current.maxTime>1,'native shelf reader duration changed')
      local command=moveRun.bookReturn;local action=Toolkit.ActionQueueFloorReturn.originalReturn(command)or command
      local group=assert(action.queueList[1])
      assert(#action.queueList==1 and #group.items==1 and group.items[1]==state.book,'native shelf return is not singleton')
      moveRun.returnStructure={groups=action.queueList,group=group,items=group.items,time=group.time,kind=group.type,
       source=action.srcContainer,destination=action.destContainer}
      moveRun.readerQueuedAt=getTimestampMs()
     else moveRun.current=reader(player,state.book,12)end
     tail=moveRun.current
    else moveRun.current=reader(player,assert(state.root:getItemById(ids.activeBook)))end
    return false
   end
   if shelfCase()then shelfReadiness(player)end
   if queue().current~=moveRun.current or not moveRun.current:isStarted()or moveRun.current:getJobDelta()<=0 then return false end
   if beforeReading()then
    local pages=state.book:getAlreadyReadPages()
    if pages<=ids.reading.initialPages or player:getAlreadyReadPages(state.book:getFullType())~=pages
     or moveRun.current:getJobDelta()<=ids.reading.initialPages/ids.reading.total then return false end
    assert(pages<ids.reading.total,'Neat promotion missed the unfinished native reader checkpoint')
    if shelfCase()then
     assert(moveRun.current.item==state.book,'native shelf reader did not bind the exact canonical root replica')
     sealShelfReturn();moveRun.shelfProof.canonicalRootBeforeMove=true
    end
    if isClient()then
     moveRun.originalAck=Toolkit.ActionQueueAcknowledgements.capture(moveRun.current)
     if not moveRun.originalAck or Toolkit.ActionQueueAcknowledgements.observe(moveRun.current,moveRun.originalAck)~='started'then return false end
     local receipt=moveRun.originalAck
     moveRun.reading.original.ack={kind=receipt.kind,transaction=receipt.transaction,token=receipt.token,started=true}
    end
   end
   if volumeCase()and not moveRun.volume then
    require 'RadioCom/RadioWindowModules/RWMMergedTV'
    assert(Toolkit.ActionQueueOperations.installVolumeProducer(),'native RWM volume producer unavailable')
    local proof=require 'PZSurvivorToolkit/SourceProof'
    assert(proof.closure(RWMVolume.onVolumeChange,'ActionQueueOperations.lua')and proof.closure(ISRadioAction.new,'ISRadioAction.lua'),
     'native volume producer/constructor source changed')
    moveRun.volumeProducer=RWMVolume.onVolumeChange
    local widget=RWMMergedTV:new(-1000,-1000,300,100);widget:initialise();widget:instantiate()
    assert(widget:readFromObject(player,state.tv,state.tv:getDeviceData(),'IsoObject'))
    local before=#queue().queue
    widget.volumeBar.onVolumeChange(widget,ids.volume.target*widget.volumeBar:getVolumeSteps())
    for _,action in ipairs(queue().queue)do
     if action.Type=='ISRadioAction'and action.device==state.tv and action.mode=='SetVolume'then
      assert(not moveRun.volume,'duplicate native volume operation');moveRun.volume=action
     end
    end
    local action=assert(moveRun.volume,'native volume producer did not enqueue SetVolume')
    local q=queue();local approach=q.queue[before+1]
    assert(#q.queue==before+2 and q.queue[before+2]==action and approach.Type=='ISQueueActionsAction'
     and approach.toolkitQueueApproach==true and Toolkit.ActionQueueApproach.isAction(approach)
     and proof.closure(ISQueueActionsAction.new,'ISQueueActionsAction.lua')
     and proof.closure(approach.addActionsFunction,'ActionQueueApproach.lua')
     and proof.closure(approach.start,'ActionQueueOperations.lua')
     and approach.toolkitQueueOperation==action.toolkitQueueOperation and not approach.action and not approach:isStarted(),
     'native volume producer did not append the exact pending owned approach/volume pair')
    moveRun.volumeApproach=approach;moveRun.volumeApproachRecord=approach.toolkitQueueCommand
    moveRun.volumeApproachResolver=approach.addActionsFunction;moveRun.volumeApproachArgs=approach.args
    moveRun.volumeSquare=player:getSquare()
    local here,target=moveRun.volumeSquare,state.tv:getSquare()
    assert(here:getZ()==target:getZ()and math.abs(here:getX()-target:getX())+math.abs(here:getY()-target:getY())==1,
     'native volume fixture is not already adjacent to the TV')
    assert(action.deviceData==state.tv:getDeviceData()and action.secondaryItem==ids.volume.target and action.maxTime==30
     and not action.action and not action:isStarted()and state.tv:getDeviceData():getDeviceVolume()==ids.volume.initial,
     'native volume admission identity/duration/effect changed')
    moveRun.volumeToken=assert(action.toolkitQueueOperation,'native volume operation token absent')
    moveRun.reading.volume={producer='RWMVolume.onVolumeChange',sourceBound=true,nativeDuration=30,
     pendingAtMove=true,starts=0,performBegin=0,performFinish=0,succeeded=true,order={},sameTile=true,walkingStarts=0,
     approach={sourceBound=true,pendingAtMove=true,originalIndex=before+1,volumeIndex=before+2,starts=0}}
   end
   if ids.channel and not moveRun.channel then config.channelFixture.enqueue(moveRun,player,state,ids)end
   if config.outputFixture.moveCase(case())then config.outputRun=moveRun;config.outputFixture.select(moveRun,player,ids,owner)
   elseif config.routedOutputFixture.isCase(case())then config.routedOutputRun=moveRun;config.routedOutputFixture.select(moveRun,player,ids,owner)
   else assert(not owner.outputDestination or owner.outputDestination.mode=='inventory','Neat moving output destination differs')end
  end
  if config.routedOutputFixture.cancelCase(case())then
   config.routedOutputRun={};config.routedOutputFixture.select(config.routedOutputRun,player,ids,owner)
  end
  if config.outputFixture.pickupCase(case())then
   config.outputRun={};config.outputFixture.select(config.outputRun,player,ids,owner)
  end
  if waitingCase()then
   if not tail then enqueueReader(player);return false end
   if queue().current~=tail or not tail:isStarted()or tail:getJobDelta()<=0 then return false end
   if outputBagCase()then
    local bag=assert(state.root:getItemById(ids.bags[1]))
    assert(player:getWornItem(bag:canBeEquipped())==bag,'Neat output bag is not the exact worn source')
    owner:setOutputDestination('bag',bag:getID(),bag:getFullType())
    assert(owner.outputDestination.mode=='bag'and owner.outputDestination.bagId==bag:getID()
     and owner.outputDestination.bagType==bag:getFullType(),'Neat waiting output bag selection differs')
   else assert(not owner.outputDestination or owner.outputDestination.mode=='inventory','Neat waiting output destination differs')end
   print('[CRAFT_UI_TEST] WAITING_READER progress='..tostring(tail:getJobDelta()))
  end
  local requested=config.mergedFixture.isCase(case())and 3 or #ids.materials
  if config.waitingBatchFixture.isCase(case())then config.waitingBatchFixture.prepare(moveRun,owner,logic,ids,state,recipe)
  elseif config.mergedFixture.isCase(case())then config.mergedFixture.prepareAll(owner,logic,ids)
  elseif BatchCancel.all(case())then BatchCancel.prepareAll(owner,logic,ids)end
  assert((BatchCancel.all(case())and owner:getMaxCraftCount(true)or logic:getPossibleCraftCount(true))>=requested,'UI batch has insufficient real inputs')
  if case():match('^vanilla%-')then
   owner:setCraftQuantity(2);if not owner.buttonCraft.enable then return false end;owner.buttonCraft:forceClick()
  else
   owner.quantityInput:setText(tostring(requested));if not owner.craftButton.enable then return false end
    if config.keepReturnFixture.isCase(case())then config.keepReturnFixture.start(player,state,ids,owner)end
    if ids.returnSources then
     local sources=require 'QueueNeatPendingSources'
     if not sources.place(player,ids.returnSources)then return false end
     sources.exposeNestedSource(player,ids.returnSources)
    end
    if config.pendingReturnFixture.isCase(case())then config.pendingReturnFixture.start(player,state,ids,owner)end
   if ids.fluidInput then state.fluidRecipe=require('QueueNeatFluidFixture').prove(recipe,logic,ids.fluidInput)end
   owner.craftButton:forceClick()
   if config.pendingReturnFixture.isCase(case())then enqueueReader(player);config.pendingReturnFixture.reader(tail)end
  end
 end
 actions={}
 if neatStock then
  local batch=owner.progressiveCraftBatch
  assert(batch and batch.useVanillaTransfers==true and batch.allCompatible==BatchCancel.all(case()) and owner.craftTimes==(config.mergedFixture.isCase(case())and 3 or #ids.materials),
   'Neat control did not start the requested vanilla-transfer batch mode')
  if config.keepPicker then config.keepPickerFixture.capture(config.keepPicker,owner,batch)end
  stockRecipe,stockReturnSeen,callbacks=recipe,false,{}
  if config.mergedFixture.isCase(case())then config.mergedFixture.dispatched(owner,logic,ids,state,recipe);return true end
  if preparationCase()then
   assert(enabled,'Neat preparation edit requires Toolkit')
   preparationPickups={};pickupTrace={};preparationMembers={}
   for _,action in ipairs(queue().queue)do
    if waitingPreparation()and action~=tail and action~=moveRun.current and action~=moveRun.bookReturn and action~=moveRun.volume and action~=moveRun.volumeApproach and action~=moveRun.channel and action~=moveRun.power then
     assert(not action.action and not action.started and not action:isStarted(),'Neat waiting member allocated during dispatch')
     preparationMembers[#preparationMembers+1]=action
    end
    if action.Type=='ISInventoryTransferAction'and action~=moveRun.bookReturn and action~=moveRun.volume and action~=moveRun.volumeApproach and action~=moveRun.channel and action~=moveRun.power then
     if pickupCase()and not pickupAction and (not BatchCancel.laterPickup(case())or action.item:getID()==ids.toolMeta[2].id)then pickupAction=action end
     preparationToken=preparationToken or action.toolkitQueueOperation
     assert(preparationToken and action.toolkitQueueOperation==preparationToken,'Neat preparation pickups split operation')
    elseif action.Type=='NC_InputTransferWait'then
     assert(preparationToken and action.toolkitQueueOperation==preparationToken,'Neat preparation wait split operation')
    end
   end
   assert(preparationToken,'Neat preparation operation absent before first craft')
   if BatchCancel.laterPickup(case())then BatchCancel.capturePickups(queue(),ids,state)end
   if BatchCancel.worldPickup(case())then config.worldPickupFixture.capture(queue(),ids,state)end
   if shelfCase()then
    ISInventoryPaneContextMenu.onLiteratureItems({assert(state.root:getItemById(ids.shelf.tail))},player:getPlayerNum())
    for _,action in ipairs(queue().queue)do if action.Type=='ISReadABook'and action.item:getID()==ids.shelf.tail then moveRun.independent=action end end
    assert(moveRun.independent and moveRun.independent.toolkitQueueOperation~=preparationToken
     and moveRun.independent.toolkitQueueOperation~=tail.toolkitQueueOperation,'shelf independent tail operation missing')
   end
   -- Stock appends subsequent iterations; add the later-case reader only after the second is current.
   if not waitingCase()and not beforeReading()and not BatchCancel.later(case())then enqueueReader(player)end
   assert(BatchCancel.later(case())or tail.toolkitQueueOperation~=preparationToken,'Neat preparation reader joined craft operation')
   if moveCase()then
    moveRun.transfers={}
    local inputs={}
    for _,meta in ipairs(ids.toolMeta)do inputs[#inputs+1]=meta end
    if ids.fluidInput then inputs[#inputs+1]=ids.fluidInput end
    for _,meta in ipairs(inputs)do
     local original
     for _,member in ipairs(preparationMembers)do
      if member.Type=='ISInventoryTransferAction'and member.item:getID()==meta.id then original=member end
     end
     assert(original,'Neat moving original pickup absent')
     moveRun.transfers[#moveRun.transfers+1]={id=meta.id,action=original,
      pickup={begin=0,finish=0,succeeded=true,original=true},putback={begin=0,finish=0,succeeded=true}}
    end
   end
  end
  return true
 end
 for _,action in ipairs(queue().queue)do
  if action.Type=='ISHandcraftAction'and action.craftRecipe==recipe then actions[#actions+1]=action end
 end
 assert(#actions==#ids.materials,'UI did not enqueue requested craft count: '..case()..' '..#actions)
 snapshotCallbacks()
 if pool()then
  manualMaterialIds=captureMaterialIds()
 end
 if automatic()then
  assert(not logic:isManualSelectInputs(),'automatic UI switched to manual selection')
  for _,action in ipairs(actions)do assert(not action.manualInputs,'automatic action has pinned manual inputs')end
 end
 enqueueReader(player)
 if enabled then
  for _,action in ipairs(actions)do assert(action.toolkitQueueOperation==actions[1].toolkitQueueOperation,'UI batch split into different operations')end
  assert(tail.toolkitQueueOperation~=actions[1].toolkitQueueOperation,'UI reader not independent')
 end
 return true
end
local function observe()
 if config.mergedFixture.isCase(case())then config.mergedFixture.observe(queue());return end
 if sandwich()then Sandwich.observe(sandwichRun);return end
 if evolved()then Evolved.observe(evolvedRun);return end
 local current=queue().current
 if Placement.waitingCase(case())then
  assert(not current or current==tail,'Neat waiting placed tool started a native preparation or return')
 end
 BatchCancel.observe(queue(),stockRecipe)
 config.waitingBatchFixture.observe(moveRun,current,preparationToken,tail)
 if beforeReading()and moveRun.reading then
  if moveRun.originalAck then moveRun.reading.original.outcome=Toolkit.ActionQueueAcknowledgements.observe(moveRun.current,moveRun.originalAck)end
  if moveRun.resumed and current==moveRun.resumed and moveRun.resumed:isStarted()then
   if moveRun.resumed:getJobDelta()>moveRun.resumed.startPage/ids.reading.total then
    moveRun.reading.resumed.nativeProgress=true
    if shelfCase()and ids.shelf.variant~='normal'and not moveRun.shelfRequested then
     moveRun.shelfRequested=true;request('BlockShelf')
    end
   end
   if shelfCase()and moveRun.shelfProof.intervention then
    local proof=moveRun.shelfProof;local variant=ids.shelf.variant
    if variant~='normal'and not proof.interventionObserved then
     local present=Shelf.present(state.shelf,getPlayer());local room=present and Shelf.container(state.shelf):hasRoomFor(getPlayer(),state.book)
     if variant=='unavailable'and not present and not room then
      proof.interventionObserved=true;proof.interventionWhileReading=queue().current==moveRun.resumed and moveRun.resumed:isStarted()
     end
    end
   end
   if isClient()and not moveRun.resumedAck then
    local receipt=Toolkit.ActionQueueAcknowledgements.capture(moveRun.resumed)
    if receipt and Toolkit.ActionQueueAcknowledgements.observe(moveRun.resumed,receipt)=='started'then
     moveRun.resumedAck=receipt
     moveRun.reading.resumed.ack={kind=receipt.kind,transaction=receipt.transaction,token=receipt.token,started=true}
    end
   end
  end
  if moveRun.resumedAck then moveRun.reading.resumed.outcome=Toolkit.ActionQueueAcknowledgements.observe(moveRun.resumed,moveRun.resumedAck)end
 end
 if moveCase()and current==moveRun.current and moveRun.current:isStarted()and moveRun.current:getJobDelta()>0 then moveRun.currentProgress=true end
 if neatStock then
  stockReturnSeen=stockReturnSeen or neatTransfers.isReturningInputs(getPlayer())==true
  if current and current.Type=='ISHandcraftAction' and current.craftRecipe==stockRecipe
   and current~=actions[#actions]then
   assert(stockCallbacks(current)and current:getDuration()==150 and not current.character:isTimedActionInstant(),
    'Neat stock callbacks or duration differ')
   if preparationComplete()or bodyCase()or moveCase()or BatchCancel.after(case())then
    assert(preparation and current.toolkitQueueOperation==preparationToken,'Neat body escaped observed preparation group')
    preparation.bodyToken=tokenRef(current.toolkitQueueOperation)
   end
   actions[#actions+1]=current;callbacks[#callbacks+1]=callbackSnapshot(current)
  end
 end
 if pool()then
  secondAllocated=secondAllocated or actions[2].action~=nil
  secondStarted=secondStarted or actions[2].craftStarted==true or actions[2]:isStarted()==true
 end
 for i,action in ipairs(actions)do
  if current==action and action:isStarted()and action:getJobDelta()>0 then
   if config.keepPicker and not progress[i]then config.keepPickerFixture.observe(config.keepPicker,action)end
   progress[i]=true
  end
 end
 if current and current.Type=='ISInventoryTransferAction'and current:isStarted()and current:getJobDelta()>0 then
  if ids.materialSource and current.item:getID()==ids.materialSource.id and current.destContainer==state.root then
   picked[ids.materialSource.id]=true;preparationPickups[ids.materialSource.id]=tokenRef(current.toolkitQueueOperation)
  end
  if ids.fluidInput and current.item:getID()==ids.fluidInput.id and current.destContainer==state.root then
   assert(current.toolkitQueueOperation==preparationToken,'Neat fluid pickup operation changed')
   preparationPickups[ids.fluidInput.id]=tokenRef(current.toolkitQueueOperation)
  end
  local items=current.queueList and current.queueList[1]and current.queueList[1].items or {current.item}
  for _,item in ipairs(items)do for _,meta in ipairs(ids.toolMeta)do
   if item:getID()==meta.id then
    if current.destContainer==state.root then
     picked[meta.id]=true
     if preparationCase()then
      assert(current.toolkitQueueOperation==preparationToken,'Neat pickup operation changed')
      preparationPickups[meta.id]=tokenRef(current.toolkitQueueOperation)
     end
    end
    if current.srcContainer==state.root then returned[meta.id]=true end
   end
  end end
 end
 if ids.placement and current and current.Type=='NC_ReturnPlacedItemAction' then
  assert(current.item:getID()==ids.placement.id and getmetatable(current)==NC_ReturnPlacedItemAction
    and (not placementAction or placementAction==current
     or config.keepReturnFixture.isPlacedRedispatch(placementAction,current)),'unexpected Neat placement action')
  placementAction=current
  if current:isStarted()and current:getJobDelta()>0 then
   placementProgress=true;returned[ids.placement.id]=true
  end
 end
 if tail and current==tail and tail:isStarted()and tail:getJobDelta()>0 and returnsBeforeRead==nil
  and (not beforeReading()or tail==moveRun.resumed)then
  tailProgress=true;returnsBeforeRead=true
  if preparationComplete()or moveCase()then
   local body=actions[1];local queued=false
   for _,action in ipairs(queue().queue)do if action==body then queued=true end end
   preparation.bodyBeforeRead=#actions==(config.waitingBatchFixture.isCase(case())and #ids.materials or 1)and progress[1]==true and not queued
  end
  for i,meta in ipairs(ids.toolMeta)do
   local bag=state.root:getItemById(ids.bags[i]);local tool=bag and bag:getItemContainer():getItemById(meta.id)
   if ids.placement and meta.id==ids.placement.id then tool=Placement.find(ids.placement.pose,meta.id)end
   if not tool then returnsBeforeRead=false end
  end
 end
end
local function keepShelfReturn()
 if not shelfCase()or ids.shelf.variant=='normal'then return true end
 local proof=moveRun.shelfProof
 if proof.keep then return true end
 local execution=Toolkit.ActionQueueExecution;local entries=execution.blockedReturns(getPlayer());local entry
 for _,value in ipairs(entries)do
  if value.itemId==ids.book and value.itemType=='Base.BookCarpentry1'then assert(not entry,'duplicate exact shelf blocked return');entry=value end
 end
 if not entry then return false end
 assert(entry.state=='blocked'and (ids.shelf.variant=='unavailable'and entry.reason=='pre-admission'
  or ids.shelf.variant=='full'and(entry.reason=='admission'or entry.reason=='server'or entry.reason=='unmoved')),
  'shelf native return lacks its correlated physical refusal')
 local book=assert(state.root:getItemById(ids.book));local independent=assert(state.root:getItemById(ids.shelf.tail))
 assert(book:getContainer()==state.root and independent:getAlreadyReadPages()==independent:getNumberOfPages()
  and proof.independentStarts==1,'shelf Keep preceded the independent tail or lost its exact book')
 proof.blocked=entry
 Toolkit.ActionQueuePanel.refresh()
 local windows=UIManager.getUI();local panel
 for i=0,windows:size()-1 do local element=windows:get(i);local value=element and element.getTable and element:getTable()
  if type(value)=='table'and getmetatable(value)==Toolkit.ActionQueuePanel and value.queue==queue()and value:getIsVisible()then panel=value;break end
 end
 assert(panel,'shelf blocked return did not retain its actual queue window');panel:update()
 local button=assert(panel.keepReturnButton);assert(button:getIsVisible(),'shelf Keep footer missing')
 local info=assert(execution.blockedReturnInfo(getPlayer()))
 for i=1,info.count do
  local selected=panel.returnEntries and panel.returnEntries[panel.returnIndex or 1]
  if selected and selected.id==entry.id then break end
  panel:nextFailedReturn()
 end
 assert(panel.returnEntries[panel.returnIndex or 1].id==entry.id,'shelf Keep selected another debt')
 local keep={source='ActionQueuePanel.KeepReturn',visible=panel:getIsVisible()and button:getIsVisible(),
  tailCompletedBeforeKeep=true,activeDebtBefore=Toolkit.ActionQueueSettlement.hasActiveBlockedReturn(getPlayer()),
  returnNativeAllocated=moveRun.bookReturn.action~=nil,returnAdmissionObserved=proof.returnOriginalAtAdmission==true,
  transaction=moveRun.bookReturn.transactionId}
 button:onMouseDown(1,1);keep.pressCaptured=button.returnId==entry.id
 panel:keepFailedReturn(button)
 local after=execution.blockedReturnInfo(getPlayer());keep.cleared=not after or after.count==0
 keep.activeDebtAfter=Toolkit.ActionQueueSettlement.hasActiveBlockedReturn(getPlayer())
 keep.bookRetained=state.root:getItemById(ids.book)==book and book:getContainer()==state.root
 assert(keep.pressCaptured and keep.cleared and keep.bookRetained and not keep.activeDebtAfter,'shelf Keep did not clear exact carried debt')
 proof.keep=keep;return true
end
local function finishMovePreparation()
 if beforeReading()then
  if shelfCase()then
   assert(ISInventoryPaneContextMenu.onLiteratureItems==moveRun.literatureProducer and ISInventoryPaneContextMenu.readItem==moveRun.readProducer,
    'shelf native literature producer changed during execution')
   local proof=moveRun.shelfProof;local view=Toolkit.ActionQueueSettlement.operationState(moveRun.current)
   local settled=true
   for _,loan in ipairs(view and view.borrowings or{})do
    if loan.id==ids.book then settled=settled and(loan.state=='completed'or loan.state=='waived')end
   end
   proof.debtAbsent=settled;proof.borrowingObserved=proof.borrowingObserved==true
   if Shelf.floorCase(case())then proof.borrowingObserved=nil end
   proof.readerCancelled=moveRun.current.toolkitQueueOperation.toolkitCancelled==true
   proof.returnRetired=true
   for _,action in ipairs(queue().queue)do if action==moveRun.bookReturn then proof.returnRetired=false end end
  end
  if volumeCase()then
   observeVolumePosition()
   local proof=moveRun.reading.volume
   proof.producerUnchanged=RWMVolume.onVolumeChange==moveRun.volumeProducer
   proof.observedVolume=state.tv:getDeviceData():getDeviceVolume()
   proof.powered=state.tv:getDeviceData():getIsTurnedOn()
  end
  config.channelFixture.finalize(moveRun,state)
  preparation.reading=moveRun.reading
 else preparation.currentProgress=moveRun.currentProgress==true end
 if config.placedMoveFixture.isCase(case())then preparation.placedTool.position=config.placedMoveFixture.position(moveRun,getPlayer())end
 if config.worldMoveFixture.isCase(case())then preparation.worldInput.after=config.worldMoveFixture.finish(moveRun,getPlayer(),ids)end
 preparation.pickupTokens={};preparation.nativeTransfers={}
 for _,id in ipairs(sorted(preparationPickups))do
  preparation.pickupTokens[#preparation.pickupTokens+1]={id=id,token=preparationPickups[id]}
 end
 for _,entry in ipairs(moveRun.transfers)do
  preparation.nativeTransfers[#preparation.nativeTransfers+1]={id=entry.id,pickup=entry.pickup,putback=entry.putback}
 end
 if config.waitingBatchFixture.isCase(case())then preparation.batch=config.waitingBatchFixture.finish(moveRun,tokenRef)end
 preparation.panelCleared=owner.progressiveCraftBatch==nil and not logic:isCraftActionInProgress()
  and (owner.craftTimes or 0)==0 and owner.ncPendingTransferIds==nil
  and owner.ncIterationInputs==nil and owner.ncCurrentCraftConsumableIds==nil and #(owner.ncReturnEntries or {})==0
 assert(preparation.panelCleared,'Neat moved owner retained stale preparation state')
 moveRun.finalized=true
end
local function moveWaiting()
 if preparation then
  if not moveRun.finalized and #queue().queue==0 and not getPlayer():hasTimedActions()
   and not owner.progressiveCraftBatch and not neatTransfers.isReturningInputs(getPlayer())then
   if not keepShelfReturn()then return end
   finishMovePreparation()
  end
  return
 end
 if beforeReading()then
  local q=queue();local original=moveRun.current
  assert(q.current==original and q.queue[1]==original and original.action and original:isStarted(),
   'Neat promotion lost the active native reader')
  assert(#q.queue==#preparationMembers+(shelfCase()and 3 or 1)+(volumeCase()and 2 or ids.channel and (moveRun.power and 2 or 1)or 0),'Neat promotion initial queue shape differs')
  if shelfCase()then
   assert(q.queue[2]==moveRun.bookReturn and q.queue[#q.queue]==moveRun.independent
    and moveRun.bookReturn.toolkitQueueOperation==original.toolkitQueueOperation
    and not moveRun.bookReturn.action and not moveRun.bookReturn:isStarted()and returnUnchanged(),
    'shelf native return or independent tail changed before promotion')
   moveRun.shelfProof.returnOriginalAtMove=true
   if moveRun.shelfProof.bagSource then moveRun.shelfProof.bagSource.wornAtMove=Shelf.present(state.shelf,getPlayer())end
  end
  local members,wait={},nil
  for index,action in ipairs(preparationMembers)do
   assert(q.queue[index+(shelfCase()and 2 or 1)+(volumeCase()and 2 or ids.channel and (moveRun.power and 2 or 1)or 0)]==action and action.toolkitQueueOperation==preparationToken
    and not action.action and not action.started and not action:isStarted(),'Neat promotion preparation is no longer fully waiting')
   local member={member=index,kind=action.Type,token=tokenRef(action.toolkitQueueOperation),allocated=false,started=false}
   if action.Type=='ISInventoryTransferAction'then member.id=action.item:getID()
   elseif action.Type=='NC_InputTransferWait'then wait=action
   else assert(action.Type=='ISQueueActionsAction','unexpected Neat promotion preparation member')end
   members[#members+1]=member
  end
  assert(wait and #actions==0 and #sorted(picked)==0 and #sorted(returned)==0,'Neat promotion produced premature effects')
  if volumeCase()then
   assert(q.queue[3]==moveRun.volumeApproach and q.queue[4]==moveRun.volume
    and Toolkit.ActionQueueApproach.isAction(moveRun.volumeApproach)
    and moveRun.volumeApproach.toolkitQueueOperation==moveRun.volumeToken
    and not moveRun.volumeApproach.action and not moveRun.volumeApproach:isStarted()
    and not moveRun.volume.action and not moveRun.volume:isStarted()
    and moveRun.volume.toolkitQueueOperation~=preparationToken
    and moveRun.volume.toolkitQueueOperation~=original.toolkitQueueOperation
    and moveRun.volume.toolkitQueueOperation~=moveRun.independent.toolkitQueueOperation,
    'native volume operation lost pending identity/independence before move')
  end
  config.channelFixture.beforeMove(moveRun,q,preparationToken)
  local lower=shelfCase()and ids.shelf.variant=='normal'and isClient()
  local observed=Toolkit.ActionQueuePolicy.observeActiveEdit(q,{kind='move',action=lower and original or wait,target=lower and wait or original,after=lower==true})
  local checkpoint=assert(observed.checkpoint,'Neat promotion has no native read checkpoint')
  assert(observed.status=='observed'and checkpoint.stage=='before-stop'
   and checkpoint.id==ids.book and checkpoint.pages>ids.reading.initialPages and checkpoint.pages<ids.reading.total,
   'Neat promotion checkpoint is not paid unfinished native reading')
  moveRun.reading.checkpoint={id=checkpoint.id,fullType=checkpoint.fullType,stage=checkpoint.stage,
   pages=checkpoint.pages,total=checkpoint.total,characterPages=getPlayer():getAlreadyReadPages(state.book:getFullType()),
   delta=original:getJobDelta(),policyObserved=true}
  assert(original.toolkitQueueOperation and original.toolkitQueueOperation~=preparationToken,'Neat promotion joined reader and craft')
  preparation={groupToken=tokenRef(preparationToken),waitToken=tokenRef(wait.toolkitQueueOperation),
   tailToken=tokenRef(original.toolkitQueueOperation),pendingMembers=members,bodyAbsent=true,outputMode='inventory'}
  moveRun.originalNative=original.action
  local allowed,reason=Toolkit.ActionQueue.move(q,lower and original or wait,lower and wait or original,lower==true)
  if not allowed then
   local decision=Toolkit.ActionQueuePolicy.evaluateMove(q,lower and original or wait,lower and wait or original,lower==true)
   local weight,extra=Toolkit.ActionQueueWeights.capacity(state.root,getPlayer())
   print('[CRAFT_UI_TEST] MOVE_DENIED '..JSON.encode({case=case(),reason=reason or false,
    blockerType=decision.blocker and decision.blocker.Type or false,capacityWeight=weight or false,capacityExtra=extra or false,
    nativeWeight=state.root:getCapacityWeight(),effectiveCapacity=state.root:getEffectiveCapacity(getPlayer())}))
  end
  assert(allowed,'Neat pending craft promotion denied: '..tostring(reason))
  if shelfCase()then
   assert(returnUnchanged()and moveRun.bookReturn.toolkitQueueOperation==original.toolkitQueueOperation,
    'shelf original native return changed during promotion')
  end
  moveRun.reading.original.stopRequested=q.toolkitCancel==original and q.toolkitStopIntent~=nil
   and q.toolkitStopIntent.reason=='preempt'
  preparation.move={after=lower==true,allowed=allowed,originalCurrent=true,bodyAbsent=true,unpaid=true}
  print('[CRAFT_UI_TEST] BEFORE_READING_MOVE '..JSON.encode(preparation))
  return
 end
 local q=queue();local native=assert(moveRun.current.action,'Neat moving current has no native action')
 assert(q.current==moveRun.current and moveRun.current:isStarted()and moveRun.current:getJobDelta()>0,
  'Neat moving missed the independent current reader')
 assert(#q.queue==#preparationMembers+2 and q.queue[1]==moveRun.current and q.queue[#q.queue]==tail,
  'Neat moving initial queue shape differs')
 assert(not tail.action and not tail.started and not tail:isStarted(),'Neat moving reader is not pending')
 local members,wait={},nil
 for index,action in ipairs(preparationMembers)do
  assert(q.queue[index+1]==action and action.toolkitQueueOperation==preparationToken,
   'Neat moving exact original preparation changed')
  local member={member=index,kind=action.Type,token=tokenRef(action.toolkitQueueOperation),
   allocated=action.action~=nil,started=action.started==true or action:isStarted()==true}
  assert(not member.allocated and not member.started,'Neat moving preparation already started')
  if action.Type=='ISInventoryTransferAction'then member.id=action.item:getID()
  elseif action.Type=='NC_InputTransferWait'then wait=action
  else assert(action.Type=='ISQueueActionsAction','unexpected Neat moving preparation member')end
  members[#members+1]=member
 end
 assert(wait and #actions==0 and #sorted(picked)==0 and #sorted(returned)==0,'Neat moving produced premature effects')
 local currentToken,tailToken=moveRun.current.toolkitQueueOperation,tail.toolkitQueueOperation
 assert(currentToken and tailToken and currentToken~=tailToken and currentToken~=preparationToken
  and tailToken~=preparationToken,'Neat moving independent operations joined')
 preparation={groupToken=tokenRef(preparationToken),waitToken=tokenRef(wait.toolkitQueueOperation),
  tailToken=tokenRef(tailToken),currentToken=tokenRef(currentToken),pendingMembers=members,moves={},
  bodyAbsent=true,outputMode=config.outputFixture.moveCase(case())and'bag'or config.routedOutputFixture.isCase(case())and ids.outputRouting.mode or'inventory'}
 if config.outputFixture.moveCase(case())then preparation.outputBag=config.outputFixture.unpaid(moveRun,getPlayer(),ids)end
 if config.routedOutputFixture.isCase(case())then preparation.outputRouting=config.routedOutputFixture.unpaid(moveRun,getPlayer(),ids)end
 if config.placedMoveFixture.isCase(case())then preparation.placedTool={before=config.placedMoveFixture.unpaid(moveRun,getPlayer(),ids)}end
 if config.worldMoveFixture.isCase(case())then preparation.worldInput={before=config.worldMoveFixture.unpaid(moveRun,getPlayer(),ids,preparationMembers,owner)}end
 if ids.fluidInput then
  preparation.fluidInput={recipe=assert(state.fluidRecipe),before=assert(require('QueueNeatFluidFixture').verify(getPlayer(),ids.fluidInput))}
 end
 for _,after in ipairs({true,false})do
  local allowed,reason=Toolkit.ActionQueue.move(q,wait,tail,after)
  if not allowed then
   local decision=Toolkit.ActionQueuePolicy.evaluateMove(q,wait,tail,after)
   local contract,source=Toolkit.ActionQueueDefinitions.inspect(wait,{movePlanning=true})
   error(tostring(reason)..' blocker='..tostring(decision.blocker and decision.blocker.Type)
    ..' waitSource='..tostring(source)..' waitingOrder='..tostring(contract and contract.waitingOrder))
  end
  assert(q.current==moveRun.current and q.queue[1]==moveRun.current and moveRun.current.action==native
   and moveRun.current.toolkitQueueOperation==currentToken and moveRun.current:isStarted(),
   'Neat moving replaced or interrupted the unrelated current')
  assert(#q.queue==#preparationMembers+2 and q.queue[after and 2 or #q.queue]==tail
   and tail.toolkitQueueOperation==tailToken and not tail.action and not tail.started and not tail:isStarted(),
   'Neat moving allocated or replaced the independent waiting reader')
  local order={}
  for index,action in ipairs(preparationMembers)do
   assert(q.queue[index+(after and 2 or 1)]==action and action.toolkitQueueOperation==preparationToken
    and not action.action and not action.started and not action:isStarted(),
    'Neat moving split, replaced, started or reordered an original preparation member')
   order[#order+1]=index
  end
  for i,meta in ipairs(ids.toolMeta)do
   if config.placedMoveFixture.isCase(case())and meta.id==ids.placement.id then
    config.placedMoveFixture.unpaid(moveRun,getPlayer(),ids)
   elseif config.worldMoveFixture.isCase(case())then config.worldMoveFixture.unpaid(moveRun,getPlayer(),ids,preparationMembers,owner)
   else
    local bag=assert(state.root:getItemById(ids.bags[i]));local item=bag:getItemContainer():getItemById(meta.id)
    assert(item and item:getContainer()==bag:getItemContainer(),'Neat moving debited an unpaid pickup')
   end
  end
  assert(#actions==0,'Neat moving allocated a body')
  preparation.moves[#preparation.moves+1]={after=after,allowed=allowed,memberOrder=order,
   currentSame=true,currentNativeSame=true,currentStarted=true,currentProgress=moveRun.current:getJobDelta(),
   readerPending=true,bodyAbsent=true,unpaid=true,groupToken=tokenRef(preparationToken)}
  if config.outputFixture.moveCase(case())then preparation.moves[#preparation.moves].outputBag=config.outputFixture.unpaid(moveRun,getPlayer(),ids)end
  if config.routedOutputFixture.isCase(case())then preparation.moves[#preparation.moves].outputRouting=config.routedOutputFixture.unpaid(moveRun,getPlayer(),ids)end
  if config.placedMoveFixture.isCase(case())then preparation.moves[#preparation.moves].placedTool=config.placedMoveFixture.unpaid(moveRun,getPlayer(),ids)end
  if config.worldMoveFixture.isCase(case())then preparation.moves[#preparation.moves].worldInput=config.worldMoveFixture.unpaid(moveRun,getPlayer(),ids,preparationMembers,owner)end
  if ids.fluidInput then
   preparation.moves[#preparation.moves].fluidInput=require('QueueNeatFluidFixture').unpaid(getPlayer(),ids)
  end
 end
 print('[CRAFT_UI_TEST] WAITING_MOVE '..JSON.encode(preparation))
end
local function intervene()
 if config.mergedFixture.isCase(case())then
  tail=config.mergedFixture.intervene(queue(),function()return reader(getPlayer(),state.book)end)or tail;return
 end
 if config.pendingReturnFixture.isCase(case())then config.pendingReturnFixture.tick(queue(),actions,boundaries);return end
 if config.keepReturnFixture.isCase(case())then tail=config.keepReturnFixture.tick(queue(),actions,boundaries)or tail;return end
 if moveCase()then moveWaiting();return end
 if waitingCase()then
  if interrupted then return end
  assert(queue().current==tail and tail:isStarted()and tail:getJobDelta()>0,
   'Neat waiting cancellation missed already started independent reader')
  local members,wait={},nil
  assert(#queue().queue==#preparationMembers+1 and queue().queue[1]==tail,'Neat waiting queue shape changed')
  for index,action in ipairs(preparationMembers)do
   assert(queue().queue[index+1]==action and action.toolkitQueueOperation==preparationToken,
    'Neat waiting exact preparation member changed')
   local member={kind=action.Type,token=tokenRef(action.toolkitQueueOperation),
    allocated=action.action~=nil,started=action.started==true or action:isStarted()==true}
   assert(not member.allocated and not member.started,'Neat waiting member already allocated or started')
   if action.Type=='ISInventoryTransferAction'then member.id=action.item:getID()
   elseif action.Type=='NC_InputTransferWait'then wait=action
   else assert(action.Type=='ISQueueActionsAction','unexpected Neat waiting native preparation member')end
   members[#members+1]=member
  end
  assert(wait and #actions==0 and #sorted(picked)==0 and #sorted(returned)==0,'Neat waiting preparation produced effects')
  for i,meta in ipairs(ids.toolMeta)do
   if ids.placement and ids.placement.id==meta.id then
    assert(Placement.waitingSnapshot(getPlayer(),ids.placement),'Neat waiting placed tool moved before cancellation')
   else
    local bag=assert(state.root:getItemById(ids.bags[i]));local item=bag:getItemContainer():getItemById(meta.id)
    assert(item and item:getContainer()==bag:getItemContainer(),'Neat waiting tool moved before cancellation')
   end
  end
  preparation={groupToken=tokenRef(preparationToken),waitToken=tokenRef(wait.toolkitQueueOperation),
   tailToken=tokenRef(tail.toolkitQueueOperation),completedPickupIds={},pendingMembers=members,
   readerCurrent=true,readerStarted=true,readerProgress=tail:getJobDelta(),bodyAbsent=true,outputMode=outputBagCase()and'bag'or'inventory'}
  if outputBagCase()then
   local bag=assert(state.root:getItemById(ids.bags[1]));local selection=owner.outputDestination
   assert(owner._ncOutputCapture==nil and owner._ncOutputPending==nil,'Neat waiting output router already allocated work')
   preparation.outputBag={id=bag:getID(),kind=bag:getFullType(),worn=getPlayer():getWornItem(bag:canBeEquipped())==bag,
    captureAbsent=true,pendingAbsent=true,selectionRetained=false}
   assert(selection.mode=='bag'and selection.bagId==bag:getID()and selection.bagType==bag:getFullType(),'Neat output selection changed before cancel')
  end
  local allowed,reason
  local readerNative=tail.action
  if BatchCancel.before(case())then preparation.all=BatchCancel.preparationProof()end
  if ids.fluidInput then
   preparation.fluidInput={recipe=assert(state.fluidRecipe),before=assert(require('QueueNeatFluidFixture').verify(getPlayer(),ids.fluidInput))}
  end
  if Placement.waitingCase(case())then
   assert(not placementAction,'Neat waiting placed tool allocated a native return')
   preparation.placedTool={before=assert(Placement.waitingSnapshot(getPlayer(),ids.placement))}
  end
  if BatchCancel.waiting(case())or outputBagCase()or ids.fluidInput or Placement.waitingCase(case())then
   preparation.operationClick=BatchCancel.click(queue(),preparationToken);allowed=true
  else allowed,reason=Toolkit.ActionQueue.cancelOperation(queue(),wait)end
  assert(allowed,reason);preparation.cancelAllowed=allowed;interrupted=true
  if Placement.waitingCase(case())then
   preparation.placedTool.after=assert(Placement.waitingSnapshot(getPlayer(),ids.placement))
  end
  if ids.fluidInput then preparation.fluidInput.after=assert(require('QueueNeatFluidFixture').verify(getPlayer(),ids.fluidInput))end
  if outputBagCase()then
   local selected=owner.outputDestination;local proof=preparation.outputBag
   proof.selectionRetained=selected.mode=='bag'and selected.bagId==proof.id and selected.bagType==proof.kind
   proof.captureAbsent=proof.captureAbsent and owner._ncOutputCapture==nil
   proof.pendingAbsent=proof.pendingAbsent and owner._ncOutputPending==nil
   assert(proof.selectionRetained and proof.captureAbsent and proof.pendingAbsent,'Neat waiting cancellation changed output preference or retained router work')
  end
  assert(queue().current==tail and tail.action==readerNative and #queue().queue==1 and queue().queue[1]==tail,
   'Neat waiting cancellation removed or replaced the independent reader')
  print('[CRAFT_UI_TEST] WAITING_CANCEL '..JSON.encode(preparation))
  return
 end
 if pickupCase()then
  if interrupted then return end
  local current=queue().current
  if current~=pickupAction or not current:isStarted()or current:getJobDelta()<=0 then return end
  local transaction=current.transactionId or 0
  if isClient()and (transaction==0 or isItemTransactionDone(transaction)or isItemTransactionRejected(transaction))then return end
  if config.outputFixture.pickupCase(case())or require('QueueNeatFluidFixture').pickupCase(case())then
   local group=current.queueList and current.queueList[1]
   assert(current.action and current==queue().queue[1]and group and #current.queueList==1
    and #group.items==1 and group.items[1]==current.item,'Neat ancillary pickup edit requires the original native singleton')
  end
  if BatchCancel.worldPickup(case())then
   assert(#actions==0,'world pickup cancellation allocated the first craft')
   preparation,config.allPreparationWait=config.worldPickupFixture.cancel(queue(),current,ids,state,tail,tokenRef,
    BatchCancel.click,BatchCancel.preparationProof(),pickupTrace)
   interruptionProgress=current:getJobDelta();interrupted=true
   return
  end
  local id=current.item:getID();local sourceBag
  if BatchCancel.laterPickup(case())then
   sourceBag=ids.bags[2]
  elseif BatchCancel.before(case())then
   local origin=assert(ids.materialSource);local bag=assert(state.root:getItemById(origin.bag))
   assert(id==origin.id and id==ids.materials[1]and current.srcContainer==bag:getItemContainer()
    and current.destContainer==state.root and current.item:getContainer()==current.srcContainer
    and bag:getItemContainer():getItemById(id)==current.item
    and getPlayer():getWornItem(bag:canBeEquipped())==bag,'ALL selected ingredient missed exact unpaid worn source')
   sourceBag=origin.bag
   for _,meta in ipairs(ids.toolMeta)do
    local tool=assert(state.root:getItemById(meta.id));assert(tool:getContainer()==state.root,'ALL pickup borrowed a keep-tool')
   end
  else
   for i,meta in ipairs(ids.toolMeta)do
    local bag=assert(state.root:getItemById(ids.bags[i]));local item=bag:getItemContainer():getItemById(meta.id)
    assert(item and item:getContainer()==bag:getItemContainer(),'Neat pickup edit missed physically unpaid gate')
    if meta.id==id then sourceBag=ids.bags[i]end
   end
  end
  assert(sourceBag and #actions==0,'Neat first pickup identity/body differs')
  local wait
  for _,action in ipairs(queue().queue)do
   if action.Type=='NC_InputTransferWait'then wait=action end
   assert(action.Type~='ISHandcraftAction','Neat pickup edit missed pre-body gate')
  end
  assert(wait and wait.toolkitQueueOperation==preparationToken,'Neat pending wait escaped pickup operation')
  interruptionProgress=current:getJobDelta()
  preparation={groupToken=tokenRef(preparationToken),pickupTokens={{id=id,token=tokenRef(current.toolkitQueueOperation)}},
   waitToken=tokenRef(wait.toolkitQueueOperation),tailToken=tokenRef(tail.toolkitQueueOperation),
   completedPickupIds={},pickupId=id,sourceBag=sourceBag,physicallyUnpaid=true,bodyAbsent=true,
   transactionAtCancel=transaction,nativeTrace=pickupTrace}
  if config.outputFixture.pickupCase(case())then
   preparation.outputBag=config.outputFixture.unpaid(config.outputRun,getPlayer(),ids)
  end
  if require('QueueNeatFluidFixture').pickupCase(case())then
   preparation.fluidInput={recipe=assert(state.fluidRecipe),before=assert(require('QueueNeatFluidFixture').verify(getPlayer(),ids.fluidInput))}
  end
  local allowed,reason
  if BatchCancel.before(case())then
   local q=queue();local group=current.queueList and current.queueList[1]
   assert(group and #current.queueList==1 and #group.items==1 and group.items[1]==current.item
    and q.queue[1]==current and q.queue[2]==wait and q.queue[3]==tail and #q.queue==3
    and not wait.action and not wait:isStarted()and not tail.action and not tail:isStarted(),
    'ALL singleton ingredient transfer was merged or lost its ready barrier/original tail')
   local native=current.action;local originalItem=current.item
   if BatchCancel.laterPickup(case())then
    preparation.firstPickup=BatchCancel.laterPickupProof(q,current,ids,state,tokenRef)
    preparation.pickupTokens[#preparation.pickupTokens+1]={id=preparation.firstPickup.id,token=preparation.firstPickup.token}
    table.sort(preparation.pickupTokens,function(a,b)return a.id<b.id end)
   end
   preparation.all=BatchCancel.preparationProof()
   preparation.operationClick=BatchCancel.click(q,preparationToken);allowed=true
   preparation.singleton=true;preparation.readyBarrier=true;preparation.sourceWorn=not BatchCancel.laterPickup(case())
   if BatchCancel.laterPickup(case())then preparation.sourceHeld=true end
   preparation.nativeContinued=q.current==current and current.action==native and current:isStarted()
    and current.item==originalItem and current.transactionId==transaction and current.srcContainer==originalItem:getContainer()
   config.allPreparationWait=wait;preparation.waitRetired=false
   assert(preparation.nativeContinued and q.queue[2]==wait and not wait.action and not wait:isStarted()
    and (not BatchCancel.laterPickup(case())or BatchCancel.waitUnchanged(wait))
    and q.queue[#q.queue]==tail,
    'ALL pickup cancellation replaced transfer or removed original tail')
  else allowed,reason=Toolkit.ActionQueue.cancelOperation(queue(),current)end
  assert(allowed,reason);preparation.cancelAllowed=allowed;interrupted=true
  return
 end
 if preparationCase()and not ((bodyCase()or BatchCancel.after(case()))and preparation)then
  if interrupted or preparation then return end
  -- A real paid pickup must be visible at its exact endpoint before editing.
  -- Do not lengthen the one-tick wait or replace its native continuation.
  local completed={}
  for _,meta in ipairs(ids.toolMeta)do
   local tool=state.root:getItemById(meta.id)
   if tool and tool:getContainer()==state.root then completed[meta.id]=true end
  end
  if require('QueueNeatFluidFixture').bodyCase(case())then
   local carrier=state.root:getItemById(ids.fluidInput.id)
   if not carrier or carrier:getContainer()~=state.root then return end
   completed[carrier:getID()]=true
  end
  if #sorted(completed)~=#ids.toolMeta+(require('QueueNeatFluidFixture').bodyCase(case())and 1 or 0)then return end
  local wait
  for _,action in ipairs(queue().queue)do
   assert(action.Type~='ISHandcraftAction','Neat preparation edit missed pre-craft gate')
   if action.Type=='NC_InputTransferWait'then wait=action end
  end
  if not wait then return end
  local current=queue().current
  if current and current~=wait then return end
  assert(wait.toolkitQueueOperation==preparationToken,'Neat wait operation changed')
  local pickupTokens={}
  for _,id in ipairs(sorted(completed))do
   assert(preparationPickups[id],'Neat completed pickup has no native progress witness')
   pickupTokens[#pickupTokens+1]={id=id,token=preparationPickups[id]}
  end
  preparation={groupToken=tokenRef(preparationToken),pickupTokens=pickupTokens,
   waitToken=tokenRef(wait.toolkitQueueOperation),tailToken=tail and tokenRef(tail.toolkitQueueOperation)or nil,
   completedPickupIds=sorted(completed),waitCurrent=current==wait,waitType=wait.Type,bodyAbsent=#actions==0}
  if preparationComplete()or bodyCase()or BatchCancel.after(case())then return end
  local allowed,reason,decision=Toolkit.ActionQueue.cancelOperation(queue(),wait)
  if not allowed then
   local waitContract, binding = Toolkit.ActionQueueDefinitions.inspect(wait)
   local blocked = decision and decision.blocker
   error(tostring(reason)..' blocker='..tostring(blocked and blocked.Type)
    ..' wait='..tostring(binding)..' contract='..tostring(waitContract ~= nil)
    ..' progressive='..tostring(Toolkit.ActionQueueCompat.isInstalled('Neat_Crafting_Progressive')))
  end
  preparation.cancelAllowed=allowed;interrupted=true
  return
 end
 if not failure()then return end
 local first=actions[1]
 if BatchCancel.later(case())then
  if #actions==1 and queue().current==first and first:isStarted()and first:getJobDelta()>0 then
   BatchCancel.trackFirst(queue(),first,ids,state,owner)
  end
  first=actions[2]
  if first and queue().current==first and not tail then
   enqueueReader(getPlayer());preparation.tailToken=tokenRef(tail.toolkitQueueOperation)
  end
 end
 if not first then return end
 if not interrupted and queue().current==first and first.craftStarted==true and first:isStarted()and first:getJobDelta()>0 then
  local ack=config.kind=='mp'and Toolkit.ActionQueueAcknowledgements.capture(first)
  if config.kind=='sp'or ack and Toolkit.ActionQueueAcknowledgements.state(first,ack)=='started'then
   interruptionProgress=first:getJobDelta();assert(interruptionProgress<=0.25,'UI active intervention missed early native progress')
   interrupted=true
   if pool()then
    assert(actions[2].action==nil and actions[2].craftStarted==false,'UI second craft allocated before pool-removal request')
    poolPhaseProof={secondAllocatedAtRequest=false,observedBeforeSecondAllocation=false}
    request('RemovePool')
   elseif enabled then
    if BatchCancel.after(case())then
     if BatchCancel.later(case())then
      preparation.batch=BatchCancel.cancelLater(queue(),first,ids,state,tail,owner,config.kind)
     else preparation.batch=BatchCancel.cancelFirst(queue(),first,ids,state,tail,owner)end
     preparation.cancelAllowed=true
     return
    end
    if bodyCase()then
     local expected={};for _,id in ipairs(ids.materials)do expected[id]=true end
     for _,meta in ipairs(ids.toolMeta)do expected[meta.id]=true end
     if require('QueueNeatFluidFixture').bodyCase(case())then
      expected[ids.fluidInput.id]=true
      preparation.fluidInput=require('QueueNeatFluidFixture').bodyProof(first,ids.fluidInput)
     end
     local applied={}
     assert(first.items,'Neat body has no real canonical input allocation')
     for index=0,first.items:size()-1 do
      local item=first.items:get(index)
      assert(item and expected[item:getID()]and item:getContainer()==state.root
       and state.root:getItemById(item:getID())==item,'Neat body input is not the canonical exact root item')
      applied[item:getID()]=true
     end
     local actual,wanted=sorted(applied),sorted(expected)
     assert(#actual==#wanted,'Neat body input allocation differs')
     for index,id in ipairs(wanted)do assert(actual[index]==id,'Neat body canonical input identity differs')end
     assert(preparation.bodyToken==tokenRef(first.toolkitQueueOperation),'Neat body group differs before cancellation')
     preparation.bodyInputIds=actual;preparation.canonicalInputsAtRoot=true
    end
    if config.routedOutputFixture.cancelCase(case())then
     local capture=assert(owner._ncOutputCapture,'routed native body has no output capture')
     local decision=Toolkit.ActionQueuePolicy.evaluateCancel(queue(),first,true)
     assert(capture.recipe==first.craftRecipe and capture.selection.mode==ids.outputRouting.mode
      and not owner._ncOutputPending and decision.allowed
      and (config.kind~='mp'or decision.mode=='stop-routed-craft'),'routed native body lacks its exact cancellation route')
     preparation.routedStop={mode=decision.mode,captureOwned=true}
    end
    local allowed,reason=Toolkit.ActionQueue.cancelOperation(queue(),first);assert(allowed,reason)
    if bodyCase()then preparation.cancelAllowed=allowed end
   else first:forceStop()end
  end
 end
 if pool()and interrupted and not poolPhaseProof.observedBeforeSecondAllocation then
  assert(actions[2].action==nil and actions[2].craftStarted==false,'UI second craft allocated before pool removal was observed')
  local absent=removal~=nil
  for _,id in ipairs(ids.materials)do if state.root:getItemById(id)then absent=false end end
  if absent and Fixture.sparePresent(getPlayer(),removal.introducedSpare)then
   manualMaterialIdsAfterRemoval=captureMaterialIds()
   poolPhaseProof.secondAllocatedAtRemoval=false;poolPhaseProof.observedBeforeSecondAllocation=true
  end
 end
end
local function advance(retain)
 previousCleanupIds=retain and {} or (ids.shelf and ids.shelf.variant=='normal'and not ids.shelf.bag and {}or {authority.bookId})
 if ids.shelf then previousCleanupIds[#previousCleanupIds+1]=ids.shelf.tail end
 if not retain then for _,id in ipairs(authority.outputIds)do previousCleanupIds[#previousCleanupIds+1]=id end end
 previousBagIds=ids.bags
 local bags={}
 for _,id in ipairs(previousBagIds)do
  if not retain then previousCleanupIds[#previousCleanupIds+1]=id end;bags[#bags+1]=assert(state.root:getItemById(id))
 end
 ISInventoryPaneContextMenu.onUnEquip(bags,getPlayer():getPlayerNum())
 for _,id in ipairs(not retain and authority.materialIds or {})do previousCleanupIds[#previousCleanupIds+1]=id end
 if not retain and authority.activeBookId then previousCleanupIds[#previousCleanupIds+1]=authority.activeBookId end
 if ids.fluidInput then previousCleanupIds[#previousCleanupIds+1]=ids.fluidInput.id end
 if authority.introducedSpare then previousCleanupIds[#previousCleanupIds+1]=authority.introducedSpare.id end
 for _,resource in ipairs(not retain and authority.resources or {})do
  previousCleanupIds[#previousCleanupIds+1]=resource.id
 end
 previousAuthority=authorityState
 step=step+1;phase='unequip';since=getTimestampMs()
 ids,state,authorityState,authority,window,owner,logic,tail,actions=nil,nil,nil,nil,nil,nil,nil,nil,nil
 progress,picked,returned,boundaries={},{},{},{perform=0,complete=0}
 returnsBeforeRead,localDeferrals,idle=nil,0,0
 interrupted,interruptionProgress=nil,nil
 removal,poolPhaseProof,manualMaterialIds,manualMaterialIdsAfterRemoval=nil,nil,nil,nil
 secondAllocated,secondStarted=false,false
 outcomeTrace={};tailProgress=false;evolvedRun=nil;BatchCancel.reset();config.mergedFixture.reset();config.keepReturnFixture.reset();config.pendingReturnFixture.reset()
 stockRecipe,stockReturnSeen=nil,nil
 config.keepPicker=nil
 preparation,preparationToken,preparationPickups,preparationMembers=nil,nil,nil,nil
 pickupAction,pickupTrace=nil,nil;config.allPreparationWait=nil;config.worldPickupFixture.reset()
 moveRun={}
 preparationTokenRefs={}
 placementAction,placementProgress,placementBlocked,placementCleared,placementManual,placementIdleAt=nil,nil,nil,nil,nil,nil
end
local function finish()
 if config.mergedFixture.isCase(case())then
  assert(step==#config.cases or require('QueueNeatMergedFixture').laterInputReady(case()),
   'merged fixture must be the final ordered case')
  emit(config.mergedFixture.finish(authority))
  if window then window:setVisible(false);window:removeFromUIManager()end
  if step<#config.cases then advance(false);return end
  emit({event='complete',cases=config.cases,expected=#config.cases,performed=#config.cases,failed=failed,skipped=0})
  print('[CRAFT_UI_TEST] COMPLETE');done=true;return
 end
 if sandwich()then
  local value,reason=Sandwich.finish(sandwichRun,authority)
  if reason then failed=failed+1 end;emit(value)
  if step==#config.cases then
   emit({event='complete',cases=config.cases,expected=#config.cases,performed=#config.cases,failed=failed,skipped=0})
   print('[CRAFT_UI_TEST] COMPLETE actor=client2');done=true
  else
   step=step+1;since=getTimestampMs();phase='prepare';idle=0
   ids,state,authorityState,authority,sandwichRun,actorStarted=nil,nil,nil,nil,nil,nil
  end
  return
 end
 if evolved()then
  local value,reason=Evolved.finish(evolvedRun,authority)
  if reason then failed=failed+1 end;emit(value)
  if step<#config.cases then advance(true);return end
  emit({event='complete',cases=config.cases,expected=#config.cases,performed=#config.cases,failed=failed,skipped=0})
  print('[CRAFT_UI_TEST] COMPLETE');done=true;return
 end
 local unchanged,safe=true,true
 for i,action in ipairs(actions)do
  local now=callbackSnapshot(action)
  for n=1,6 do if now[n]~=callbacks[i][n]then unchanged=false end end
  safe=safe and (neatStock and stockCallbacks(action) or not neatStock and Toolkit.ActionQueueCraft.callbacksSafe(action))
 end
 local ownerIdle=not logic:isCraftActionInProgress();local remaining=owner and owner.craftTimes or 0
 local reason=(not ownerIdle or remaining>0)and 'owner-still-busy'or not authority.tailRead and 'native-independent-tail-not-preserved'
  or not returnsBeforeRead and not (neatStock and failure()or config.keepReturnFixture.isCase(case())or config.pendingReturnFixture.isCase(case())or preparationComplete()or config.waitingBatchFixture.isCase(case())or case()=='neat-move-waiting'or case()=='neat-move-waiting-fluid'or config.outputFixture.moveCase(case())or config.routedOutputFixture.isCase(case())or config.placedMoveFixture.isCase(case())or config.worldMoveFixture.isCase(case())or (case():match('^neat%-before%-reading')~=nil)) and 'native-returns-not-before-tail'or nil
 if pool()then
  if secondAllocated or secondStarted then reason='native-second-craft-allocated'
  elseif authority.outputs~=1 or #authority.outputPlankCounts~=1 or authority.outputPlankCounts[1]~=1 then reason='native-retained-input-effect-differs'end
 end
 local value={event='case',id=case(),status=reason and 'failed'or 'passed',reason=reason,
  requested=#ids.materials,actions=#actions,progressIds=sorted(progress),callbackClass=callbackClass,
  callbacksUnchanged=unchanged,callbackSafe=safe,nativeDuration=150,localDeferrals=localDeferrals,
  sharedPerformCount=boundaries.perform,sharedCompleteCount=boundaries.complete,
  ownerIdle=ownerIdle,remaining=remaining,pickupIds=sorted(picked),returnIds=sorted(returned),returnsBeforeRead=returnsBeforeRead==true}
 if preparationComplete()or config.waitingBatchFixture.isCase(case())or case()=='neat-move-waiting'or case()=='neat-move-waiting-fluid'or config.outputFixture.moveCase(case())or config.routedOutputFixture.isCase(case())or config.placedMoveFixture.isCase(case())or config.worldMoveFixture.isCase(case())or (case():match('^neat%-before%-reading')~=nil)then
  assert(preparation and preparation.bodyToken and progress[1],'Neat preparation/body success gate absent')
  preparation.panelCleared=owner.progressiveCraftBatch==nil and not logic:isCraftActionInProgress()and (owner.craftTimes or 0)==0
  value.preparation=preparation;value.tailProgress=tailProgress
  value.tokenCancelled=preparationToken.toolkitCancelled==true
 end
 if config.keepReturnFixture.isCase(case())then
  value[config.keepReturnFixture.isMoveCase(case())and'activeReturnMove'or'keepReturn']=config.keepReturnFixture.finish();value.tailProgress=tailProgress
 end
 if config.pendingReturnFixture.isCase(case())then value.pendingReturns=config.pendingReturnFixture.finish();value.tailProgress=tailProgress end
 if neatStock then
  value.stock={p4Absent=true,progressive=true,direct=false,all=config.batchCancel.all(case()),returnWorker=stockReturnSeen}
  value.keepPicker=config.keepPicker
  if ids.placement then
   if Placement.retainedCase(case(),getPlayer(),ids.placement)then
    assert(Placement.activeKeptCase(case())or not placementProgress,'Neat kept placed tool ran a native return')
    value.placementClient=assert(Placement.keptSnapshot(getPlayer(),ids.placement,true))
   elseif Placement.waitingCase(case())then
    assert(not placementProgress and not stockReturnSeen,'Neat waiting placed tool ran a native return')
    value.placementClient=assert(Placement.waitingSnapshot(getPlayer(),ids.placement))
   else
    local owned=Placement.find(ids.placement.pose,ids.placement.id)
    local pose=Placement.pose(owned)
    value.placementClient={id=ids.placement.id,pose=pose,renderOffsets=Placement.recalculate(owned),
     rootAbsent=state.root:getItemById(ids.placement.id)==nil,actionProgress=placementProgress==true,
     blocked=placementBlocked,manual=placementManual==true}
   end
  end
 end
 if failure()then
  assert(interrupted and (preparationCase()or progress[1]),'UI cancellation gate was not reached')
  value.interrupted=true;value.interruptionProgress=interruptionProgress;value.outcomeTrace=outcomeTrace
  value.playerId=ids.playerId;value.tailProgress=tailProgress
  local token=preparationCase()and preparationToken or actions[1].toolkitQueueOperation
  value.tokenCancelled=token and token.toolkitCancelled==true or false
  if preparationCase()then
   preparation.panelCleared=owner.progressiveCraftBatch==nil and owner.ncPendingTransferIds==nil
    and owner.ncIterationInputs==nil and owner.ncCurrentCraftConsumableIds==nil
    and #(owner.ncReturnEntries or {})==0 and not logic:isCraftActionInProgress()and (owner.craftTimes or 0)==0
   if case()=='neat-cancel-waiting-output-bag'then
    local proof=preparation.outputBag;local selected=owner.outputDestination
    local bag=assert(state.root:getItemById(proof.id))
    proof.worn=proof.worn and getPlayer():getWornItem(bag:canBeEquipped())==bag
    proof.selectionRetained=proof.selectionRetained and selected.mode=='bag'and selected.bagId==proof.id and selected.bagType==proof.kind
    proof.captureAbsent=proof.captureAbsent and owner._ncOutputCapture==nil
    proof.pendingAbsent=proof.pendingAbsent and owner._ncOutputPending==nil
   end
   if pickupCase()then
    if config.outputFixture.pickupCase(case())then
     preparation.outputBagAfter=config.outputFixture.unpaid(config.outputRun,getPlayer(),ids)
    end
    if require('QueueNeatFluidFixture').pickupCase(case())then
     preparation.fluidInput.after=assert(require('QueueNeatFluidFixture').verify(getPlayer(),ids.fluidInput))
    end
    if config.batchCancel.worldPickup(case())then config.worldPickupFixture.finish(ISTimedActionQueue.getTimedActionQueue(getPlayer()))end
    local item=state.root:getItemById(preparation.pickupId)
    if item and item:getContainer()==state.root then preparation.completedPickupIds={preparation.pickupId}end
    if config.batchCancel.laterPickup(case())then
     preparation.completedPickupIds={}
     for _,meta in ipairs(ids.toolMeta)do
      local exact=assert(state.root:getItemById(meta.id))
      assert(exact:getContainer()==state.root,'ALL later pickup exact tool did not settle at root')
      preparation.completedPickupIds[#preparation.completedPickupIds+1]=meta.id
     end
     table.sort(preparation.completedPickupIds)
    end
    if config.batchCancel.before(case())then
     preparation.waitRetired=true
     for _,action in ipairs(ISTimedActionQueue.getTimedActionQueue(getPlayer()).queue)do
      if action==config.allPreparationWait then preparation.waitRetired=false end
     end
     assert(preparation.waitRetired,'ALL original waiting preparation did not retire after native pickup')
    end
   end
   if require('QueueNeatFluidFixture').bodyCase(case())then
    local terminal=config.kind=='mp'and outcomeTrace[2]and outcomeTrace[2].state or 'canceled'
    assert(terminal=='canceled'or terminal=='completed','body fluid has no exact terminal receipt')
    assert(authority.bodyOutcome==terminal,'body fluid authority effect differs from native terminal')
    preparation.fluidInput.terminal=terminal
    preparation.fluidInput.returned=authority.bodyReturned
    preparation.fluidInput.after=assert(require('QueueNeatFluidFixture').bodySnapshot(getPlayer(),ids.fluidInput,terminal=='completed',authority.bodyReturned))
   end
   value.preparation=preparation
   if config.batchCancel.after(case())then
    assert(stockReturnSeen and #actions==(config.batchCancel.later(case())and 2 or 1),'Neat batch cancellation lost stock returns or started second body')
   elseif require('QueueNeatFluidFixture').bodyCase(case())and authority.bodyReturned then
    assert(stockReturnSeen and #actions==1,'completed fluid body lost its original native returns or replayed')
   else assert(not stockReturnSeen and #actions==((case()=='neat-cancel-body'or config.routedOutputFixture.cancelCase(case())or require('QueueNeatFluidFixture').bodyCase(case()))and 1 or 0),'Neat cancellation started unexpected body or automatic returns')end
  end
  if pool()then
   assert(poolPhaseProof.observedBeforeSecondAllocation,'UI shared-pool prestart removal gate was not reached')
   value.poolPhaseProof=poolPhaseProof;value.manualMaterialIds=manualMaterialIds
   value.manualMaterialIdsAfterRemoval=manualMaterialIdsAfterRemoval
   value.secondAllocated=secondAllocated;value.secondStarted=secondStarted
  end
 end
 if automatic()then
  value.manualSelect=owner.logic:isManualSelectInputs();value.manualInputTypes={};value.automaticToolIds={}
  for _,action in ipairs(actions)do
   value.manualInputTypes[#value.manualInputTypes+1]=type(action.manualInputs)
   local tools={}
   assert(action.items,'automatic craft has no native input allocation')
   for i=0,action.items:size()-1 do
    local item=action.items:get(i)
    if item:getFullType()=='Base.Hammer'or item:getFullType()=='Base.Saw'then tools[item:getID()]=true end
   end
   value.automaticToolIds[#value.automaticToolIds+1]=sorted(tools)
  end
 end
 if ids.fluidInput then
  local fluid=require('QueueNeatFluidFixture')
  value.fluidClient=assert(fluid.bodyCase(case())and fluid.bodySnapshot(getPlayer(),ids.fluidInput,authority.bodyOutcome=='completed',authority.bodyReturned)
   or (fluid.moveCase(case())and fluid.completed or fluid.verify)(getPlayer(),ids.fluidInput))
 end
 if config.outputFixture.moveCase(case())then value.outputBagClient=config.outputFixture.finish(config.outputRun,getPlayer(),ids,authority.outputIds)end
 if config.routedOutputFixture.isCase(case())or config.routedOutputFixture.cancelCase(case())then value.outputRoutingClient=config.routedOutputFixture.finish(config.routedOutputRun,getPlayer(),ids,authority.outputIds)end
 for key,entry in pairs(authority)do if key~='case'then value[key]=entry end end
 if reason then failed=failed+1 end;emit(value)
 if window then window:setVisible(false);window:removeFromUIManager()end
 if step==#config.cases then
  emit({event='complete',cases=config.cases,expected=#config.cases,performed=#config.cases,failed=failed,skipped=0})
  print('[CRAFT_UI_TEST] COMPLETE');done=true;return
 end
 advance(false)
end
Events.OnPlayerUpdate.Add(function(player)
 if started and player==getPlayer()then idle=#queue().queue==0 and not player:hasTimedActions()and idle+1 or 0 end
end)
local function recoverPlacement(player)
 local spec=ids.placement
 if not placementBlocked then
  local blocked=Placement.blocked(player,spec)
  if not blocked then return end
  local item=state.root:getItemById(spec.id)
  assert(stockReturnSeen and not placementAction and Placement.matches(NC_ReturnToPlace.getSavedOrigin(item),spec.pose),
   'Neat automatic refusal lost placement or enqueued a drop')
  placementBlocked=blocked
  request('ClearPlacementBlocker')
  return
 end
 if not placementCleared or Placement.find(spec.pose,spec.ballast) then return end
 assert(placementCleared.id==spec.id and placementCleared.ballast==spec.ballast,'wrong Neat blocker receipt')
 local item=assert(state.root:getItemById(spec.id))
 local index=player:getPlayerNum()
 local menu=ISContextMenu.get(index,20,20)
 NC_ReturnToPlace.onFillInventoryObjectContextMenu(index,menu,{item})
 local option=assert(menu:getOptionFromName(getText('UI_NC_ReturnToOriginalPlace')),'stock Neat recovery is absent')
 assert(option.onSelect==NC_ReturnToPlace.onContextReturn and option.target==item,'Neat recovery targeted another item')
 menu:setVisible(true);menu.mouseOver=option.id;menu:onMouseUp(0,0)
 assert(#queue().queue>0,'stock Neat recovery did not dispatch')
 placementManual=true
end
require('QueuePreflight').onGameStart(Events,function()
 started=true;since=getTimestampMs();localDeferrals=0;getCore():setOptionPauseOnFocusloss(false)
 if not isClient()then getPlayer():setGhostMode(true)end
 if SurvivalGuide and SurvivalGuide.instance then SurvivalGuide.instance:setVisible(false)end
end)
require('QueuePreflight').onTick(Events,function()
 if not started or done or not isIngameState()then return end
 local ok,problem=pcall(function()
  assert(getTimestampMs()-since<(joined and 360000 or 180000),'UI craft deadline: '..phase)
  local player=getPlayer()
  if not player or player:isDead()or not player:getSquare()then return end
  if config.kind=='mp'and(not isClient()or player:getOnlineID()<0)then return end
  if joined then
   assert(player:getUsername()==actor or player:getUsername()=='client1','joined fixture local identity differs')
   if player:getUsername()~=actor then observerTick(player);return end
  end
  if phase=='unequip'then
   if #queue().queue>0 or player:hasTimedActions()or idle<10 then return end
   for _,id in ipairs(previousBagIds)do
    local bag=assert(player:getInventory():getItemById(id))
    assert(not player:isEquipped(bag),'UI previous source bag remains equipped')
   end
   phase='prepare';return
  end
  if phase=='prepare'then
   assert(Toolkit.Settings.actionQueue()==enabled,'UI queue option differs')
   if step==1 then emit({event='setup',cases=config.cases,expected=#config.cases,queueEnabled=enabled,nativeDurations=true})end
   request('Prepare');phase='ready';return
  end
  if phase=='ready'then
   if not ids then return end
   for _,id in ipairs(previousCleanupIds)do if player:getInventory():getItemById(id)then return end end
   previousCleanupIds={}
   state=state or Fixture.resolve(player,ids)
   if not state or not state.containers then return end
   if sandwich()then phase='ui';return end
   if bodyCase()or waitingPreparation()then equipAttempts=0;equipRetryAt=0;idle=0;phase='equip';return end
   ISInventoryPaneContextMenu.onWearItems({state.root:getItemById(ids.bags[1])},player:getPlayerNum())
   ISInventoryPaneContextMenu.OnSecondWeapon({state.root:getItemById(ids.bags[2])},player:getPlayerNum())
   phase='equip';return
  end
  if phase=='equip'then
   if #queue().queue>0 or player:hasTimedActions()or idle<10 then return end
   if bodyCase()or waitingPreparation()then
    if not equipBodySources(player)then return end
   else refreshSources(player)end
   if waitingPreparation()then print('[CRAFT_UI_TEST] WAITING_READY worn=true held=true sources=true')end
   phase='ui';return
  end
  if phase=='ui'then
   if joined and not actorStarted then return end
   if not enqueue(player)then return end
   phase='running';since=getTimestampMs();return
  end
  if phase=='running'then
   observeVolumePosition()
   observe();intervene()
   if config.mergedFixture.isCase(case())and not config.mergedFixture.ready()then return end
   if idle>=10 and #queue().queue==0 and not player:hasTimedActions()then
    if moveCase()and not moveRun.finalized then return end
    if (preparationComplete()or moveCase()or BatchCancel.after(case())or config.keepReturnFixture.isCase(case())or config.pendingReturnFixture.isCase(case()))and (owner.progressiveCraftBatch or (owner.craftTimes or 0)>0
      or neatTransfers.isReturningInputs(player))then return end
    if neatStock and not tail then
     if owner.progressiveCraftBatch or (owner.craftTimes or 0)>0 or neatTransfers.isReturningInputs(player)then return end
     assert(#actions==(config.keepReturnFixture.isCase(case())and 1 or failure()and 1 or 2),'Neat stock batch action count differs')
     if ids.placement then
      if ids.placement.ballast and not placementManual then recoverPlacement(player);return end
      local item=Placement.find(ids.placement.pose,ids.placement.id)
      placementIdleAt=placementIdleAt or getTimestampMs()
      local synchronized=placementProgress and Placement.matches(Placement.pose(item),ids.placement.pose)
        and not state.root:getItemById(ids.placement.id)
      -- Record a stable replication mismatch in both views instead of timing out before the evidence is emitted.
      if not synchronized and getTimestampMs()-placementIdleAt<2500 then return end
     end
     enqueueReader(player);idle=0;return
    end
    if failure()and (not preparationCase()or bodyCase()or BatchCancel.after(case()))and config.kind=='mp'then
     if #outcomeTrace<(BatchCancel.later(case())and 4 or 2)then return end
     assert(#outcomeTrace==(BatchCancel.later(case())and 4 or 2) and outcomeTrace[1].state=='started','UI native State lifecycle differs')
    end
    request('Verify');phase='receipt'
   end
  elseif phase=='receipt'and authority then
   if ids.shelf and ids.shelf.floor then
    moveRun.floorReceiptAt=moveRun.floorReceiptAt or getTimestampMs()
    local endpoint=Shelf.floorEndpoint(player,ids)
    if(endpoint.bookId~=ids.book or endpoint.worldCount~=1 or endpoint.rootCount~=0 or not endpoint.sameSquare)
     and getTimestampMs()-moveRun.floorReceiptAt<2500 then return end
    moveRun.shelfProof.clientEndpoint=endpoint
   end
   if ids.shelf and ids.shelf.bag then
    moveRun.bagReceiptAt=moveRun.bagReceiptAt or getTimestampMs()
    local endpoint=Fixture.wornBookEndpoint(player,ids)
    local matches=endpoint.bookCount==1 and endpoint.sourceBagId==ids.shelf.bag
      and endpoint.sourceWorn and endpoint.sourceCount==1 and endpoint.rootCount==0
      and(not ids.shelf.outerBag or endpoint.outerBagId==ids.shelf.outerBag and endpoint.sourceNested)
    if not matches and getTimestampMs()-moveRun.bagReceiptAt<2500 then return end
    moveRun.shelfProof.clientEndpoint=endpoint
   end
   finish()
  end
 end)
 if not ok then print('[QUEUE_TEST] FAIL craft UI '..tostring(problem));done=true end
end)
