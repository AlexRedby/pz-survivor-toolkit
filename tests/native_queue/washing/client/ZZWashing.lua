require 'PZSurvivorToolkit/ActionQueuePanel'
require 'TimedActions/ISReadABook'
require 'ISUI/WMI_WashingSubmenus'
local F=require 'QueueWashingFixture'
local function bodyCase(name)return name=='body-full'or name=='body-water-limited'or name=='body-cancel'end
local Body,Mixed,Bandages,BandageSources
local mixedCase=F.isMixed
local JSON=require 'QueueHealthEvents'
local config=require 'QueueTestSelection'
local T=PZSurvivorToolkit
local suiteEnabled=config.mode=='toolkit'
local enabled=suiteEnabled
local editorOption,editorOriginal
local phase,step,since,idle='prepare',1,0,0
local started,done=false,false
local ids,state,authorityState,authority,previousAuthority,previousBag,run
local methods={'new','begin','start','perform','complete','stop','getDuration','isValid','onCompleteFunc','onCompleteArgs'}
local function case()return config.cases[step]end
local function caseEditor()
 if not suiteEnabled then return false end
 for _,disabled in ipairs(config.options and config.options.washing_editor_off_cases or {})do
  if disabled==case()then return false end
 end
 return true
end
local function queue()return ISTimedActionQueue.getTimedActionQueue(getPlayer())end
local function emit(row)row.suite='washing';row.kind=config.kind;row.mode=config.mode;row.actor='client1';JSON.emit(row)end
local function request(command,args)
 args=args or {};args.case=case()
 if isClient()then sendClientCommand('WashingTest',command,args);return end
 if command=='Prepare'then
  authorityState=F.prepare(getPlayer(),case(),previousAuthority);previousAuthority=nil;ids=authorityState.ids
  if config.options and config.options.washing_body_soap_transition then ids.bodySoapTransition=true end
  print('[WASHING_TEST] PREPARED '..JSON.encode(ids))
 elseif command=='ChangeBodySoap'then
  local Soap=require 'QueueWashingBodySoap'
  if args.stage=='running'then Soap.observeStart(authorityState,args.action)end
  local receipt=Soap.change(authorityState,args.stage,args.id)
  print('[WASHING_TEST] BODY_SOAP_CHANGED '..JSON.encode(receipt));Body.receiveSoap(run,receipt)
 elseif command=='ChangeAllInventory'then
  run.inventoryChange=F.changeAllInventory(authorityState)
  print('[WASHING_TEST] INVENTORY_CHANGED '..JSON.encode(run.inventoryChange))
 elseif command=='LoseDestination'then
  run.destinationLoss=F.loseDestination(authorityState,args.id)
  print('[WASHING_TEST] DESTINATION_LOST '..JSON.encode(run.destinationLoss))
 elseif command=='RemoveSoap'then run.removalReceipt=F.removeSoap(authorityState,args.firstId,args.secondId)
 else authority=assert(F.verify(authorityState));print('[WASHING_TEST] VERIFIED '..JSON.encode(authority))end
end
Events.OnServerCommand.Add(function(module,command,value)
 if module~='WashingTest'then return end
 assert(command~='Failed',value.error)
 if command=='Prepared'then ids=value elseif command=='Verified'then authority=value
 elseif command=='BodySoapChanged'then Body.receiveSoap(run,value)
 elseif command=='AllInventoryChanged'then
  assert(run and run.pendingMenu and not run.inventoryChange and value.case==case(),'unexpected All inventory change receipt')
  run.inventoryChange=value
 elseif command=='ReplicaHeld'then
  assert(run and run.delayedReplica and not run.replicaHeld and value.case==case(),'unexpected held replica receipt')
  run.replicaHeld=value
 elseif command=='ReplicaReleased'then
  assert(run and run.replicaReleaseRequested and not run.replicaRelease and value.case==case(),'unexpected released replica receipt')
  run.replicaRelease=value
 elseif command=='DestinationLost'then
  assert(run and run.destinationLossProgress and not run.destinationLoss and value.case==case(),'unexpected WashFix destination loss receipt')
  run.destinationLoss=value
 elseif command=='SoapRemoved'then
  assert(run and run.removalRequested and not run.removalReceipt and value.case==case(),'unexpected soap removal receipt')
  run.removalReceipt=value
 end
end)
local function observeCleanTransfer(action)
 if not run or not run.bandage or action.Type~='ISInventoryTransferAction'or not action.item or action.character~=getPlayer()then return end
 local item=action.item;if item:getFullType()~=ids.bandage.afterType then return end
 if not run.multipleBandages then
  for _,known in ipairs(ids.bandage.baselineClean)do if known.id==item:getID()then return end end
 end
 if not run.cleanTransfers[action]then run.cleanTransfers[action]=true;run.newBandageTransfers=run.newBandageTransfers+1 end
end
-- addAfter and deferred add can insert directly. A rejected add has no
-- queue result, while addToQueue unconditionally inserts and returns nothing.
local function admitted(action)
 observeCleanTransfer(action)
 if not run or not (run.resetting or run.reset) or action.character~=getPlayer()then return end
 if rawequal(action,run.admittingReader)then return end
 run.lateSourceActions=run.lateSourceActions+1
end
local function afterAdd(action,...)
 if (...)then admitted(action)end
 return ...
end
local add,addAfter,addToQueue=ISTimedActionQueue.add,ISTimedActionQueue.addAfter,ISTimedActionQueue.addToQueue
ISTimedActionQueue.add=function(action,...)
 return afterAdd(action,add(action,...))
end
ISTimedActionQueue.addAfter=function(previous,action,...)
 return afterAdd(action,addAfter(previous,action,...))
end
ISTimedActionQueue.addToQueue=function(q,action,...)
 admitted(action)
 return addToQueue(q,action,...)
end
local function checkResetQueue()
 if not run or not run.reset or run.lateSourceActions>0 then return end
 for _,action in ipairs(queue().queue)do
  if not rawequal(action,run.freshTail)then run.lateSourceActions=run.lateSourceActions+1;return end
 end
end
local function remember(action)
 observeCleanTransfer(action)
 if not run or run.body or run.seen[action]or action==run.endpointTransfer then return end
 local item=action.item or action.Type=='WMI_WaitForInvUpdate'and action.wmiTransferAction and action.wmiTransferAction.item
 if not item then return end
 if action.Type~='ISWashClothing'and action.Type~='ISInventoryTransferAction'and action.Type~='WMI_WaitForInvUpdate'then return end
 local itemId=item:getID()
 local foreignWash=run.currentAll or run.multipleBandages and (action.Type=='ISWashClothing'or item:getFullType()=='Base.BandageDirty')
 if not run.allowed[itemId]and not foreignWash then return end
 local bandage=run.bandageInputs[itemId]
 local contract,id=T.ActionQueueDefinitions.inspect(action)
 local r={kind=action.Type,id=item:getID(),duration=action:getDuration(),progress=false,behavior=id,postReset=run.reset or run.resetting or false,
  sourceProof=contract~=nil,privateDeferrals=0,legacyBegin=0,legacyFinish=0,begin={perform=0,complete=0,stop=0},finish={perform=0,complete=0,stop=0}}
 if action.Type=='ISInventoryTransferAction'then
  r.pickup=action.destContainer==state.root;r.returned=action.srcContainer==state.root
  r.sourceType=action.srcContainer:getType();r.destinationType=action.destContainer:getType()
  if run.mixedPartial then
   r.endpointsMatch=action.srcContainer==state.source and action.destContainer==state.root
    or action.srcContainer==state.root and action.destContainer==state.source
  end
  if bandage and not (run.currentAll or run.mixed)then r.reviewedBandagePickup=BandageSources.reviewedBandagePickup(action,state,bandage)end
  if run.currentAll or run.mixed then
   r.endpointsMatch=action.srcContainer==state.source and action.destContainer==state.root
    or action.srcContainer==state.root and action.destContainer==state.source
   r.wmiSelectedId=action.wmiSelectedId
   r.allowMissingItems=action.allowMissingItems
   r.nativePickup=action.onCompleteFunc~=nil
  end
 elseif action.Type=='WMI_WaitForInvUpdate'then
  r.wmiSelectedId=action.wmiTransferAction.wmiSelectedId
 elseif action.Type=='ISWashClothing'then
  r.inputRoot=action.item:getContainer()==state.root and state.root:contains(action.item)
  r.bloodAmount=action.bloodAmount;r.dirtAmount=action.dirtAmount;r.noSoap=action.noSoap
  if bandage then r.afterType=item:getItemAfterCleaning();r.favorite=item:isFavorite();r.waterOverride=action.wmiWaterOverride;r.returnContainerMatches=action.wmiReturnContainer==state.source end
 end
 if ids.bandage and not contract and not (run.currentAll or run.mixed)then
  r.reviewedNativeFallback,r.fallbackOrigins,r.fallbackFacts=BandageSources.reviewedFallback(
   action,state,run.garmentInputs[itemId],bandage,run.bagPickups[itemId])
  if r.reviewedNativeFallback and r.fallbackFacts.bagPickup then run.bagPickups[itemId]=action end
 end
 local saved={};for _,name in ipairs(methods)do saved[name]=action[name]end
 run.seen[action]={row=r,methods=saved};run.records[#run.records+1]=r
 if r.postReset then run.lateSourceActions=run.lateSourceActions+1 end
end
-- A short Host pickup can finish between two OnTick samples. Before perform
-- retires the transaction, check both the exact member and the live duration.
-- Done by itself can also be true for a transaction that no longer exists.
local function completedPickup(action)
 if not run or not run.currentAll or not run.progression or not isClient()
  or action.Type~='ISInventoryTransferAction'or action.character~=getPlayer()
  or queue().current~=action or action.srcContainer~=state.source or action.destContainer~=state.root then return end
 remember(action)
 local entry=run.seen[action];local row=entry and entry.row
 if not row or row.progress or row.completedPickup or row.id~=action.wmiSelectedId then return end
 local group=action.queueList and action.queueList[1]
 local members=group and group.items
 local tx=action.transactionId
 if not members or #members~=1 or members[1]~=action.item or action.item:getID()~=row.id
  or type(tx)~='number'or tx==0 or isItemTransactionDone(tx)~=true or isItemTransactionRejected(tx)~=false then return end
 local duration=getItemTransactionDuration(tx)
 if not duration or duration<=1 then return end
 row.transactionDuration=duration
 row.completedPickup={id=row.id,transaction=tx,done=true,rejected=false}
 run.progression[#run.progression+1]={id=row.id,kind='pickup'}
 return true
end
assert(T.ActionQueueLifecycle.registerObserver('native-washing-fixture',{
 begin=function(action,nativePhase)
  local observeFinish=nativePhase=='perform'and completedPickup(action)
  if run and run.delayedReplica and action.Type=='WMI_WaitForInvUpdate'and action.character==getPlayer()and nativePhase=='perform'then
   remember(action)
   local transfer=action.wmiTransferAction;local held=run.replicaHeld
   local id=ids.garments[2].id
   if transfer and transfer.wmiSelectedId==id and not state.root:getItemById(id)and not state.source:getItemById(id)then
    run.replicaWaitCount=(run.replicaWaitCount or 0)+1
    local rival=held and state.root:getItemById(held.rival.id)
    if rival and not run.replicaGap and rival:getFullType()==held.selectedKind and rival:getContainer()==state.root then
     run.replicaGap={id=id,rivalId=rival:getID(),attempt=transfer.wmiRetryAttempt,waitCount=run.replicaWaitCount,
      selectedRootAbsent=true,selectedBagAbsent=true,rivalRoot=true,waitRecorded=run.seen[action]~=nil}
    end
   end
  end
  if not enabled then return observeFinish end
  remember(action);local entry=run and run.seen[action]
  if entry and run.bandage and entry.row.behavior=='compat.selected-chains'and nativePhase=='perform'then entry.row.legacyBegin=entry.row.legacyBegin+1 end
  if entry and entry.row.sourceProof and entry.row.behavior=='compat.wash-clothing'and entry.row.begin[nativePhase]~=nil then
   entry.row.begin[nativePhase]=entry.row.begin[nativePhase]+1
  end
  return observeFinish
 end,
 finish=function(action,nativePhase,succeeded)
  local entry=run and run.seen[action]
  if entry and entry.row.completedPickup and nativePhase=='perform'then entry.row.completedPickup.finished=succeeded==true end
  if not enabled then return end
  if entry and run.bandage and entry.row.behavior=='compat.selected-chains'and nativePhase=='perform'then entry.row.legacyFinish=entry.row.legacyFinish+1;if succeeded~=true then entry.row.failedBoundary=true end end
  if entry and entry.row.sourceProof and entry.row.behavior=='compat.wash-clothing'and entry.row.finish[nativePhase]~=nil then
   entry.row.finish[nativePhase]=entry.row.finish[nativePhase]+1
   if succeeded~=true then entry.row.failedBoundary=true end
  end
 end
}),'washing lifecycle observer registration failed')
local localDefer=T.ActionQueueOperations.deferCompletion
T.ActionQueueOperations.deferCompletion=function(q,action)
 local result=localDefer(q,action)
 if result and run and run.seen[action]then run.localDeferrals=run.localDeferrals+1;local row=run.seen[action].row;row.privateDeferrals=(row.privateDeferrals or 0)+1 end
 return result
end
-- Only the lost-soap case needs to hold between the real return and next pickup.
-- The local probe submits no network action and leaves both transfer callbacks intact.
local SoapRemovalWait
local function queueRemovalWait(action)
 if run.removalWait or case()~='borrowed-batch-lost'or action.item:getID()~=run.menu.inputIds[1] then return end
 local q=queue();local index=q:indexOf(action);local returning=q.queue[index+1];local nextPickup=q.queue[index+2]
 assert(index==1 and returning and returning.Type=='ISInventoryTransferAction'and returning.item==action.item
  and returning.srcContainer==state.root and returning.destContainer==state.source
  and nextPickup and nextPickup.Type=='ISInventoryTransferAction'and nextPickup.item:getID()==run.menu.inputIds[2]
  and nextPickup.srcContainer==state.source and nextPickup.destContainer==state.root,'no gap between native return and pickup')
 if not SoapRemovalWait then
  SoapRemovalWait=ISBaseTimedAction:derive('WashingTestSoapRemovalWait')
  function SoapRemovalWait:isValid()return run and run.removalWait==self end
  function SoapRemovalWait:waitToStart()return not run.removalObserved end
 end
 local wait=SoapRemovalWait:new(action.character);wait.maxTime=1
 run.removalWait=wait;table.insert(q.queue,index+2,wait)
end
local function serviceSoapRemoval()
 if not run.removalWait or queue().current~=run.removalWait then return end
 local firstId,secondId=run.menu.inputIds[1],run.menu.inputIds[2]
 if not run.removalRequested then
  assert(#run.progression==3 and run.progression[3].kind=='return'and run.progression[3].id==firstId,
   'soap removal began before native return or after the second pickup')
  run.removalRequested=true;request('RemoveSoap',{firstId=firstId,secondId=secondId})
 end
 local receipt=run.removalReceipt
 if receipt and not run.removalObserved and not state.root:getItemById(ids.soap.id)then
  assert(receipt.authorityAbsent and receipt.actorId==ids.actorId and receipt.id==ids.soap.id
   and receipt.firstId==firstId and receipt.secondId==secondId,'soap removal receipt identity differs')
  run.removalObserved={id=receipt.id,firstId=firstId,secondId=secondId,afterSteps=#run.progression}
 end
end
local function observe()
 if run.mixed then
  Body.observe(run.bodyRun)
  local body=run.bodyRun.records[1]
  if body and body.progress and not run.bodyProgressObserved then
   run.progression[#run.progression+1]={kind='body'};run.bodyProgressObserved=true
  end
 end
 for _,action in ipairs(queue().queue)do
  local previous=run.seen[action]
  if run.reset and previous and not previous.row.postReset and not previous.row.revivedAfterReset then
   previous.row.revivedAfterReset=true;run.lateSourceActions=run.lateSourceActions+1
  end
  remember(action)
 end
 local current=queue().current
 for action,entry in pairs(run.seen)do
  if current==action and action:isStarted()and action:getJobDelta()>0 then
   local r=entry.row
   if not r.progress and (run.progression or run.multipleBandages)then
    if r.kind=='ISWashClothing'then
     r.noSoap=action.noSoap;r.duration=action:getDuration();r.durationModifier=action:adjustMaxTime(100)/100
     r.nativeMaxTime=action.maxTime;r.nativeTime=action.action:getTime()
     if run.mixedPartial or run.currentAll then
      local soap=state.root:getItemById(ids.soap.id)
      r.soapAtStart={present=soap~=nil,ownRoot=soap~=nil and soap==state.soap and soap:getContainer()==state.root,
       id=soap and soap:getID(),uses=soap and soap:getCurrentUses()or 0}
      r.inputRoot=action.item:getContainer()==state.root and state.root:contains(action.item)
      r.sinkMatches=action.sink==state.sink
     end
     if run.progression then run.progression[#run.progression+1]={id=r.id,kind='wash'}end
     queueRemovalWait(action)
    elseif run.progression and r.kind=='ISInventoryTransferAction'then
     run.progression[#run.progression+1]={id=r.id,kind=r.pickup and 'pickup'or 'return'}
    end
   end
   r.progress=true
   if action.Type=='ISInventoryTransferAction'and isClient()and action.transactionId and action.transactionId~=0 then
    local duration=getItemTransactionDuration(action.transactionId)
    if duration>1 then entry.row.transactionDuration=duration end
   end
  end
 end
 if run.originalTail and current==run.originalTail and run.originalTail:isStarted()then run.originalTailStarted=true end
 local tail=run.freshTail or run.originalTail
 if tail and current==tail and tail:isStarted()and tail:getJobDelta()>0 then
  local firstProgress=not run.tailProgress
  run.tailProgress=true
  if run.multipleBandages and firstProgress then
   local result,why=Bandages.multipleResult(getPlayer(),ids)
   run.bandagesBeforeReader=result~=nil
   run.bandageBoundaryError=why
  end
  if not run.returnsBeforeRead and not F.isCancel(case())and(not run.mixedPartial or firstProgress)then
   local returned=true
   for _,meta in ipairs(ids.garments)do
    local expected=run.currentAll and (meta.initialEndpoint=='root'or run.inventoryChange and run.inventoryChange.movedId==meta.id)and state.root or state.source
    local item=state.root:getItemById(meta.id)
    if not item or item:getContainer()~=expected then returned=false end
   end
   run.returnsBeforeRead=returned
  end
 end
end
local function serviceDestinationLoss()
 if case()~='all-bandage-lost-destination'then return end
 local current=queue().current
 if not run.destinationLossProgress and current and current.Type=='ISWashClothing'and current.item:getID()==ids.bandage.id
  and current:isStarted()and current:getJobDelta()>0 then
  local progress=current:getJobDelta()
  assert(progress<.25 and current.wmiReturnContainer==state.source and current.item:getContainer()==state.root,
   'destination loss missed the original active transforming wash')
  run.destinationLossProgress=progress;request('LoseDestination',{id=ids.bandage.id})
 end
 if not run.destinationLossObserved and F.observeDestinationLoss(state,run.destinationLoss)then run.destinationLossObserved=true end
end

local function soapList(value)
 local entries,shape={},type(value)
 if (type(value)=='table'or type(value)=='userdata')and value.size and value.get then
  shape='java-list';for i=0,value:size()-1 do entries[#entries+1]=value:get(i)end
 elseif type(value)=='table'then shape='lua-table';for _,item in ipairs(value)do entries[#entries+1]=item end end
 local ownOnly=state.soap and #entries==1 and entries[1]==state.soap or not state.soap and #entries==0
 local r={shape=shape,count=#entries,items={},ownOnly=ownOnly}
 for i,item in ipairs(entries)do
  if i>16 then r.truncated=true;break end
  if instanceof(item,'InventoryItem')then r.items[#r.items+1]={id=item:getID(),kind=item:getFullType(),uses=item:getCurrentUses()}
  else r.items[#r.items+1]={type=type(item)}end
 end
 return r
end
local function menuOption(root,wanted)
 local selected,selectedIndex,selectedOption,selectedSoap
 local tree={case=case(),rows={},truncated=false};local visited={}
 local function walk(menu,path,depth)
  if visited[menu]then return end;visited[menu]=true
  if depth>8 then tree.truncated=true;return end
  for index,option in ipairs(menu.options)do
   if #tree.rows>=64 then tree.truncated=true;return end
   local list=option.param3;local soaps=soapList(option.param2)
   local r={path=path..'/'..tostring(option.name),index=index,callback=tostring(option.onSelect),targetIsActor=option.target==getPlayer(),
    sinkIsDeclared=option.param1==state.sink,soapList=soaps,washListType=type(list),washItems={},arg4Nil=option.param4==nil,
    noSoapType=type(option.param5),noSoap=tostring(option.param5),available=not option.notAvailable and not option.isDisabled}
   local exact=r.targetIsActor and r.sinkIsDeclared and type(list)=='table'and #list==#ids.garments
    and r.arg4Nil and option.param5==F.noSoap(case())and r.available and soaps.ownOnly and type(option.onSelect)=='function'
   if type(list)=='table'then
    local seen={};local count=0
    for key in pairs(list)do if type(key)~='number'or key%1~=0 or key<1 or key>#list then exact=false end;count=count+1 end
    if count~=#list then exact=false end
    for _,item in ipairs(list)do
     if instanceof(item,'InventoryItem')then
      r.washItems[#r.washItems+1]={id=item:getID(),kind=item:getFullType(),inDeclaredBag=item:getContainer()==state.source}
      if not instanceof(item,'Clothing')or not wanted[item:getID()]or seen[item:getID()]or item:getContainer()~=state.source then exact=false end
      seen[item:getID()]=true
     else exact=false;r.washItems[#r.washItems+1]={type=type(item)}end
    end
   end
   r.matches=exact;tree.rows[#tree.rows+1]=r
   if exact and not selected then selected,selectedIndex,selectedOption,selectedSoap=menu,index,option,soaps end
   if option.subOption then walk(menu:getSubMenu(option.subOption),r.path,depth+1)end
  end
 end
 walk(root,'WashFix',0)
 return selected,selectedIndex,selectedOption,tree,selectedSoap
end
local function readTail(player)
 local tail=ISReadABook:new(player,state.book)
 assert(tail.minutesPerPage==2.0 and tail.maxTime>1 and not player:isTimedActionInstant(),'native reader cost changed')
 run.admittingReader=tail;ISTimedActionQueue.add(tail);run.admittingReader=nil;return tail
end
local function dispatchSelection(selected,index,player)
 selected:setVisible(true);selected.mouseOver=index;selected:onMouseUp(0,0)
 observe();if run.mixed then
  Body.observe(run.bodyRun)
  local nativeBody=queue().queue[#queue().queue]
  assert(nativeBody and nativeBody.Type=='WMI_WashYourself'and #run.bodyRun.records==1,'current WashFix All did not append the single native body wash')
 end
 run.originalTail=readTail(player)
 if run.mixed then run.bodyRun.originalTail=run.originalTail end
 local token=run.originalTail.toolkitQueueOperation
 run.tailIndependent=true
 if enabled then
  assert(type(token)=='table','original reader has no independent operation')
  for action in pairs(run.seen)do assert(action.toolkitQueueOperation~=token,'original reader grouped with washing')end
  if run.mixed then for action in pairs(run.bodyRun.seen)do assert(action.toolkitQueueOperation~=token,'mixed body grouped with original reader')end end
 end
end
local function dispatch(player)

 assert(#queue().queue==0 and not player:hasTimedActions(),'washing menu did not start from native idle')
 local carts=T.ActionQueueCarts;local cartsReady,cartsReason,transferConstructor
 if carts and carts.status then cartsReady,cartsReason=carts.status()end
 if carts and carts.isTransferConstructor then transferConstructor=carts.isTransferConstructor(ISInventoryTransferAction.new)end
 print('[WASHING_TEST] PREFLIGHT '..JSON.encode({case=case(),queueEnabled=T.Settings.actionQueue(),
  washSourceVerified=T.ActionQueueCompat.isInstalled('WashFix'),
  cartsPresent=carts~=nil,cartsReady=cartsReady,cartsReason=cartsReason,transferConstructor=transferConstructor}))
 assert(T.Settings.actionQueue()==enabled and T.ActionQueueCompat.isInstalled('WashFix'),'washing source/setting proof missing')
 assert(player:getClothingItem_Back()==state.bag,'washing bag is not genuinely worn')
 run={seen={},records={},allowed={},bandageInputs={},garmentInputs={},bagPickups={},
  localDeferrals=0,lateSourceActions=0,tailProgress=false,returnsBeforeRead=false,
  originalTailStarted=false,reset=false}
 F.checkSources(case(),run)
 run.currentAll=F.isAll(case());run.delayedReplica=F.isDelayedReplica(case())
 run.mixedPartial=case()=='mixed-partial'
 run.multipleBandages=case()=='bandage-multiple'
 if F.isBatch(case())or mixedCase(case())or run.currentAll then run.progression={}end
 for _,meta in ipairs(ids.garments)do run.allowed[meta.id]=true;run.garmentInputs[meta.id]=meta end
 if ids.bandage then
  Bandages=Bandages or require 'QueueWashingBandageFixture'
  BandageSources=BandageSources or require 'QueueWashingBandage'
  for _,input in ipairs(Bandages.inputs(ids.bandage))do run.allowed[input.id]=true;run.bandageInputs[input.id]=input end
 end
 if mixedCase(case())then
  run.mixed=true;run.bandage=ids.bandage~=nil;run.cleanTransfers={};run.newBandageTransfers=0;Body=Body or require 'QueueWashingBody';Mixed=Mixed or require 'QueueWashingMixed'
  assert(T.ActionQueueCompat.verifySources('WashFix'),'mixed selected mod source differs')
  assert(require('PZSurvivorToolkit/SourceProof').matches('media/lua/shared/TimedActions/ISWashYourself.lua',1510864116,nil,true),'mixed native body source differs')
  if run.bandage then assert(require('PZSurvivorToolkit/SourceProof').matches('media/lua/shared/TimedActions/ISWashClothing.lua',2927023541,nil,true),'native transformation source differs')end
  run.bodyRun=Body.track(player,state,ids,enabled)
 end
 if run.currentAll then
  Mixed=Mixed or require 'QueueWashingMixed'
  assert(T.ActionQueueCompat.verifySources('WashFix')and WMI_WashYourself.GetRequiredWater(player)==0,'current All sources or clean body baseline differ')
  run.bandage=ids.bandage~=nil;run.cleanTransfers={};run.newBandageTransfers=0
 end
 local menu=ISContextMenu.get(player:getPlayerNum(),20,20)
 WS.WMI_BuildWashMenu(menu,{state.sink},player,state.sink,menu)
 local selected,index,option,tree,soaps
 if run.currentAll then
  selected,index,option=Mixed.selectCurrentAll(menu,player,state,ids,false);tree={case=case(),currentAll=true};soaps=option and soapList(option.param2)
 elseif run.mixed then
  selected,index,option=Mixed.selectCurrentAll(menu,player,state,ids,true);tree={case=case(),mixed=true};soaps=option and soapList(option.param2)
 else selected,index,option,tree,soaps=menuOption(menu,run.allowed)end
 print('[WASHING_TEST] MENU_TREE '..JSON.encode(tree))
 assert(selected,'real flat WashFix clothing menu option missing; expectedNoSoap='..tostring(F.noSoap(case()))..' tree='..JSON.encode(tree))
 local selectedNoSoap=option.param5;if run.mixed or run.currentAll then selectedNoSoap=option.param4 end
 run.menu={method='WS.WMI_BuildWashMenu+ISContextMenu.onMouseUp',callback=tostring(option.onSelect),
  exactArguments=true,noSoap=selectedNoSoap,requested=#ids.garments,bagWorn=true,inputIds={},
  soapId=state.soap and state.soap:getID(),soapUses=state.soap and state.soap:getCurrentUses()or 0,soapList=soaps,
  choice=run.currentAll and 'all'or run.mixed and 'mixed-all'or F.noSoap(case())and 'bag-aggregate'or 'bag-individual'}
 if run.currentAll then
  run.menu.washYourself=option.param3.washYourself;run.menu.cleanBandages=#option.param3.bandageItems>0
  run.menu.endpointsAtBuild={}
  for _,item in ipairs(option.param3.regularItems)do
   run.menu.endpointsAtBuild[#run.menu.endpointsAtBuild+1]={id=item:getID(),endpoint=item:getContainer()==state.root and 'root'or 'bag'}
  end
 elseif run.mixed then run.menu.washYourself=option.param3.washYourself;run.menu.cleanBandages=#option.param3.bandageItems>0 end
 if run.bandage then
  local dirty=option.param3.bandageItems;local selectedIds={}
  run.menu.bandageInputIds={}
  assert(#dirty==#Bandages.inputs(ids.bandage),'real All bandage collection size differs')
  for _,item in ipairs(dirty)do
   local id=item:getID();local input=run.bandageInputs[id]
   assert(input and not selectedIds[id] and item:getFullType()==input.kind and item:getContainer()==state.source,'real All bandage selection differs')
   selectedIds[id]=true;run.menu.bandageInputIds[#run.menu.bandageInputIds+1]=id
  end
  run.menu.bandageWater=WMI_Clean.getWaterPerItem();assert(run.menu.bandageWater==ids.bandage.waterOverride,'authority/client bandage water config differs')
 end
 for _,item in ipairs((run.mixed or run.currentAll)and option.param3.regularItems or option.param3)do run.menu.inputIds[#run.menu.inputIds+1]=item:getID()end
 if case()=='all-changed-endpoint'or case()=='all-bandage-capacity'then
  run.pendingMenu={menu=selected,index=index,option=option}
  if case()=='all-changed-endpoint'then
   local item=assert(state.source:getItemById(ids.garments[2].id))
   assert(option.param3.regularItems[2]==item,'All menu did not capture the item being transferred')
   -- The native transfer can replace its item with the new Host replica.
   -- WashFix plans from the handle that was captured by the menu.
   run.pendingMenu.captured=item
   run.endpointTransfer=ISInventoryTransferAction:new(player,item,state.source,state.root)
   ISTimedActionQueue.add(run.endpointTransfer)
  else request('ChangeAllInventory')end
  return
 end
 dispatchSelection(selected,index,player)
end
local function resetWashing(player,current,proof)
 assert(queue():indexOf(run.originalTail)~=-1 and not run.originalTail:isStarted(),'original reader was not waiting at reset')
 local generation=queue().toolkitOperationGeneration or 0
 local oldToken,oldTailToken=current.toolkitQueueOperation,run.originalTail.toolkitQueueOperation
 run.resetting=true;ISTimedActionQueue.clear(player);run.resetting=false
 run.reset=true;run.resetAt=getTimestampMs();run.resetProof=proof
 proof.method='ISTimedActionQueue.clear';proof.beforeGeneration=generation;proof.afterGeneration=queue().toolkitOperationGeneration or 0
 proof.oldTailRemoved=queue():indexOf(run.originalTail)==-1
 assert(proof.oldTailRemoved,'native clear retained the old reader')
 run.freshTail=readTail(player);proof.freshGeneration=queue().toolkitOperationGeneration or 0
 local fresh=run.freshTail.toolkitQueueOperation
 proof.freshIndependent=not enabled or type(fresh)=='table'and fresh~=oldToken and fresh~=oldTailToken
end
local function cancelAfterPickup(player)
 if not (F.isCancel(case())or F.isAllReset(case()))or run.reset then return end
 local bandageReset=case()=='all-bandage-reset'
 local resetId=bandageReset and run.menu.bandageInputIds[2]or ids.garments[F.isAllReset(case())and 2 or 1].id
 local current=queue().current
 if not current or current.Type~='ISWashClothing'or not current:isStarted()or current:getJobDelta()<=0 or current.item:getID()~=resetId then return end
 local progress=current:getJobDelta();assert(progress<.25,'native washing cancellation missed early progress')
 local item=assert(state.root:getItemById(resetId));assert(item==current.item and item:getContainer()==state.root,'wash cancellation preceded real pickup')
 assert(queue():indexOf(run.originalTail)~=-1 and not run.originalTail:isStarted(),'original reader was not waiting at reset')
 local paid
 if F.isAllReset(case())then
  local first=ids.garments[1];local cleaned=assert(state.root:getItemById(first.id))
  local bandageCost=bandageReset and ids.bandage.waterOverride or 0
  if cleaned:getContainer()~=state.root or cleaned:getBloodLevel()~=0 or cleaned:getDirtiness()~=0
   or state.soap:getCurrentUses()~=ids.soap.uses-first.requiredSoap
   or math.abs(state.sink:getFluidAmount()-(ids.sink.amount-first.requiredWater-bandageCost))>.00001 then return end
  paid={id=first.id,soapUses=state.soap:getCurrentUses(),waterAmount=state.sink:getFluidAmount()}
  if bandageReset then
   local result=Bandages.snapshot(player,ids)
   local consumedId=run.menu.bandageInputIds[1]
   local output=result.created[1]
   if #result.created~=1 or state.root:getItemById(consumedId)or output.sourceCount~=1
    or output.totalCount~=1 or output.favorite~=run.bandageInputs[consumedId].favorite then return end
   paid.consumedBandageId=consumedId;paid.cleanBandageId=output.id
  end
 end
 resetWashing(player,current,{id=item:getID(),rootObserved=true,progress=progress,paid=paid})
end
local function serviceDelayedReplica(player)
 if not run.delayedReplica then return end
 local gap=run.replicaGap
 if gap and not run.replicaReleaseRequested then
  local current=queue().current or queue().queue[1]
  if not current then return end
  assert(current.Type=='WMI_WaitForInvUpdate'and current.wmiTransferAction.wmiSelectedId==gap.id
   and not state.root:getItemById(gap.id),'release missed native retry with the exact replica absent')
  local reset=case()=='all-delayed-replica-reset'
  if reset then resetWashing(player,current,{id=gap.id,waitingForReplica=true})end
  run.replicaReleaseRequested=true;request('ReleaseReplica',{id=gap.id,rivalId=gap.rivalId,reset=reset})
 end
 if run.replicaRelease and not run.replicaArrived then
  local item=state.root:getItemById(run.replicaRelease.selectedId)
  if item and item:getContainer()==state.root and not state.source:getItemById(item:getID())then
   run.replicaArrived={id=item:getID(),root=true,sourceAbsent=true,afterReset=run.reset}
  end
 end
end
local function advance()
 if step==#config.cases then
  emit({event='complete',cases=config.cases,expected=#config.cases,performed=#config.cases,failed=0,skipped=0})
  editorOption:setValue(editorOriginal)
  print('[WASHING_TEST] COMPLETE');done=true;return
 end
 run=nil
 previousAuthority=authorityState;previousBag=state.bag and state.root:getItemById(state.bag:getID())
 if previousBag then ISInventoryPaneContextMenu.onUnEquip({previousBag},getPlayer():getPlayerNum())end
 step=step+1;phase=previousBag and 'unequip'or 'prepare';since=getTimestampMs();idle=0
 ids,state,authorityState,authority=nil,nil,nil,nil
end
local function finish()
 if run.body then
  local body=Body.finish(run,authority,F);body.editor=T.Settings.actionQueue();body.p4Absent=run.p4Absent
  emit(body);advance();return
 end
 observe();local unchanged=true;local waits=0
 for action,entry in pairs(run.seen)do
  if entry.row.kind=='WMI_WaitForInvUpdate'then waits=waits+1 end
  if enabled and action.toolkitQueueOperation==run.originalTail.toolkitQueueOperation then run.tailIndependent=false end
  entry.row.methodsUnchanged=true
  for _,name in ipairs(methods)do if action[name]~=entry.methods[name]then unchanged=false;entry.row.methodsUnchanged=false end end
 end
 local row={event='case',id=case(),status='passed',editor=T.Settings.actionQueue(),p4Absent=run.p4Absent,waterRuleVerified=run.waterRuleVerified,menu=run.menu,sourceMethodsUnchanged=unchanged,records=run.records,tailIndependent=run.tailIndependent,
  localDeferrals=run.localDeferrals,tailProgress=run.tailProgress,returnsBeforeRead=run.returnsBeforeRead,
  originalTailStarted=run.originalTailStarted,reset=run.reset,resetProof=run.resetProof,lateSourceActions=run.lateSourceActions,
  lateObservedMs=run.resetAt and getTimestampMs()-run.resetAt or 0,waitsObserved=waits}
 row.progression=run.progression;row.removalObserved=run.removalObserved
 row.washFixAllSourceVerified=run.washFixAllSourceVerified
 if run.currentAll then
  row.inventoryChangeObserved=run.inventoryChange;row.endpointTransfer=run.endpointTransferEvidence
  row.destinationLossObserved=run.destinationLossObserved;row.destinationLossProgress=run.destinationLossProgress
  row.replicaGap=run.replicaGap;row.replicaArrived=run.replicaArrived;row.replicaWaitCount=run.replicaWaitCount
 end
 if run.mixed then row.bodyEvidence=Body.finish(run.bodyRun,authority,F);row.mixed=true end
 if run.bandage then row.bandageMode=true;row.newBandageTransfers=run.newBandageTransfers end
 if run.multipleBandages then row.bandagesBeforeReader=run.bandagesBeforeReader;row.bandageBoundaryError=run.bandageBoundaryError end
 row.actualResources=assert(F.verify({player=getPlayer(),root=state.root,sink=state.sink,soap=state.soap,case=case(),ids=ids,bag=state.bag,inventoryChange=state.inventoryChange,destinationLoss=state.destinationLoss,replicaHeld=run.replicaHeld,replicaRelease=run.replicaRelease,bandageCompetition=authority.bandageCompetition}))
 for k,v in pairs(authority)do if k~='case'then row[k]=v end end
 emit(row)
 advance()
end
require('QueuePreflight').onGameStart(Events,function()
 assert(not getActivatedMods():contains('P4TidyUpMeister'),'washing requires P4 absent')
 editorOption=PZAPI.ModOptions:getOptions('PZSurvivorToolkit'):getOption('ActionQueue')
 editorOriginal=editorOption:getValue()
 started=true;since=getTimestampMs();getCore():setOptionPauseOnFocusloss(false)
 if not isClient()then getPlayer():setGhostMode(true)end
end)
Events.OnPlayerUpdate.Add(function(player)
 if started and player==getPlayer()then idle=#queue().queue==0 and not player:hasTimedActions()and idle+1 or 0 end
end)
require('QueuePreflight').onTick(Events,function()
 if not started or done or not isIngameState()then return end
 local ok,problem=pcall(function()
  assert(getTimestampMs()-since<180000,'washing native deadline: '..phase)
  local player=getPlayer();if not player or player:isDead()or not player:getSquare()then return end
  if config.kind=='mp'and(not isClient()or player:getOnlineID()<0)then return end
  checkResetQueue()
  if phase=='unequip'then
   if idle<10 or #queue().queue>0 or player:hasTimedActions()then return end
   assert(not player:isEquipped(previousBag));previousBag=nil;phase='prepare';return
  elseif phase=='prepare'then
   enabled=caseEditor();editorOption:setValue(enabled)
   if step==1 then emit({event='setup',cases=config.cases,expected=#config.cases,queueEnabled=suiteEnabled,nativeDurations=true})end
   request('Prepare');phase='ready';return
  elseif phase=='ready'then
   if not ids then return end;state=state or F.resolve(player,ids);if not state then return end
   if not bodyCase(case())then ISInventoryPaneContextMenu.onWearItems({state.bag},player:getPlayerNum())end
   phase='equip';return
  elseif phase=='equip'then
   if idle<10 or #queue().queue>0 or player:hasTimedActions()then return end
   if bodyCase(case())then Body=Body or require 'QueueWashingBody';run=Body.start(player,state,ids,enabled);F.checkSources(case(),run)else dispatch(player)end
   phase=run.pendingMenu and 'menu-change'or 'running';since=getTimestampMs();idle=0;return
  elseif phase=='menu-change'then
   if run.endpointTransfer and not run.endpointChangeRequested then
    local transfer=run.endpointTransfer
    if queue().current==transfer and transfer:isStarted()and transfer:getJobDelta()>0 then
     run.endpointTransferEvidence={id=transfer.item:getID(),progress=true,fromBag=transfer.srcContainer==state.source,toRoot=transfer.destContainer==state.root}
     if isClient()and transfer.transactionId and transfer.transactionId~=0 then
      run.endpointTransferEvidence.transactionDuration=getItemTransactionDuration(transfer.transactionId)
     end
    end
    if idle<10 then return end
    assert(run.endpointTransferEvidence and run.endpointTransferEvidence.id==ids.garments[2].id,
     'original transfer did not progress for the selected item')
    run.endpointChangeRequested=true;request('ChangeAllInventory')
   end
   if not F.observeAllInventory(state,run.inventoryChange)then return end
   local pending=run.pendingMenu;assert(pending.menu.options[pending.index]==pending.option,'original All menu no longer live')
   if run.endpointTransfer then
    local captured,id=pending.captured,ids.garments[2].id
    local item=state.root:getItemById(id)
    assert(pending.option.param3.regularItems[2]==captured and captured:getID()==id
     and item and item:getContainer()==state.root and item:getFullType()==captured:getFullType()
     and not state.source:getItemById(id),'selected item or original All menu changed before dispatch')
    local sameReference,detached=item==captured,captured:getContainer()==nil
    assert(sameReference~=detached,'the old menu reference is still attached to an unexpected endpoint')
    run.endpointTransferEvidence.menuReferenceHeld=true
    run.endpointTransferEvidence.sameReference=sameReference
    run.endpointTransferEvidence.capturedDetached=detached
   end
   run.pendingMenu=nil;dispatchSelection(pending.menu,pending.index,player);phase='running';idle=0;return
  elseif phase=='running'then
   if run.body then
    if Body.tick(run,request)==false then return end
   else
    observe();serviceSoapRemoval();serviceDestinationLoss();serviceDelayedReplica(player)
    if not run.mixed then cancelAfterPickup(player)end
   end
   if idle>=10 and #queue().queue==0 and not player:hasTimedActions()then
    assert(not(F.isCancel(case())or F.isAllReset(case())or case()=='body-cancel')or run.reset,'washing reset was never exercised')
    if run.resetAt and getTimestampMs()-run.resetAt<3000 then return end
    if case()=='all-bandage-lost-destination'and not run.destinationLossObserved then return end
    if run.delayedReplica and not run.replicaArrived then return end
    request('Verify');phase='receipt';return
   end
  elseif phase=='receipt'and authority then finish()end
 end)
 if not ok then editorOption:setValue(editorOriginal);print('[QUEUE_TEST] FAIL washing '..tostring(problem));done=true end
end)
