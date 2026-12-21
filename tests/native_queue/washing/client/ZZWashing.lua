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
  print('[WASHING_TEST] PREPARED '..JSON.encode(ids))
 elseif command=='RemoveSoap'then run.removalReceipt=F.removeSoap(authorityState,args.firstId,args.secondId)
 else authority=assert(F.verify(authorityState));print('[WASHING_TEST] VERIFIED '..JSON.encode(authority))end
end
Events.OnServerCommand.Add(function(module,command,value)
 if module~='WashingTest'then return end
 assert(command~='Failed',value.error)
 if command=='Prepared'then ids=value elseif command=='Verified'then authority=value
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
 if not run or run.body or run.seen[action]then return end
 local item=action.item or action.Type=='WMI_WaitForInvUpdate'and action.wmiTransferAction and action.wmiTransferAction.item
 if not item then return end
 if action.Type~='ISWashClothing'and action.Type~='ISInventoryTransferAction'and action.Type~='WMI_WaitForInvUpdate'then return end
 local itemId=item:getID()
 local foreignWash=run.multipleBandages and (action.Type=='ISWashClothing'or item:getFullType()=='Base.BandageDirty')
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
  if bandage then r.reviewedBandagePickup=BandageSources.reviewedBandagePickup(action,state,bandage)end
 elseif action.Type=='ISWashClothing'then
  r.inputRoot=action.item:getContainer()==state.root and state.root:contains(action.item)
  r.bloodAmount=action.bloodAmount;r.dirtAmount=action.dirtAmount;r.noSoap=action.noSoap
  if bandage then r.afterType=item:getItemAfterCleaning();r.favorite=item:isFavorite();r.waterOverride=action.wmiWaterOverride;r.returnContainerMatches=action.wmiReturnContainer==state.source end
 end
 if ids.bandage and not contract then
  r.reviewedNativeFallback,r.fallbackOrigins,r.fallbackFacts=BandageSources.reviewedFallback(
   action,state,run.garmentInputs[itemId],bandage,run.bagPickups[itemId])
  if r.reviewedNativeFallback and r.fallbackFacts.bagPickup then run.bagPickups[itemId]=action end
 end
 local saved={};for _,name in ipairs(methods)do saved[name]=action[name]end
 run.seen[action]={row=r,methods=saved};run.records[#run.records+1]=r
 if r.postReset then run.lateSourceActions=run.lateSourceActions+1 end
end
assert(T.ActionQueueLifecycle.registerObserver('native-washing-fixture',{
 begin=function(action,nativePhase)
  if not enabled then return end
  remember(action);local entry=run and run.seen[action]
  if entry and run.bandage and entry.row.behavior=='compat.selected-chains'and nativePhase=='perform'then entry.row.legacyBegin=entry.row.legacyBegin+1 end
  if entry and entry.row.sourceProof and entry.row.behavior=='compat.wash-clothing'and entry.row.begin[nativePhase]~=nil then
   entry.row.begin[nativePhase]=entry.row.begin[nativePhase]+1
  end
 end,
 finish=function(action,nativePhase,succeeded)
  if not enabled then return end
  local entry=run and run.seen[action]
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
 if run.mixedPartial and #run.progression==0 then
  Body.observe(run.bodyRun)
  local body=run.bodyRun.records[1]
  if body and body.progress then run.progression[1]={kind='body'} end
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
     if run.mixedPartial then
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
   for _,meta in ipairs(ids.garments)do if state.source:getItemById(meta.id)==nil then returned=false end end
   run.returnsBeforeRead=returned
  end
 end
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
 run.mixedPartial=case()=='mixed-partial'
 run.multipleBandages=case()=='bandage-multiple'
 if F.isBatch(case())or run.mixedPartial then run.progression={}end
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
 local menu=ISContextMenu.get(player:getPlayerNum(),20,20)
 WS.WMI_BuildWashMenu(menu,{state.sink},player,state.sink,menu)
 local selected,index,option,tree,soaps
 if run.mixed then
  selected,index,option=Mixed.selectMenu(menu,player,state,ids);tree={case=case(),mixed=true};soaps=option and soapList(option.param2)
 else selected,index,option,tree,soaps=menuOption(menu,run.allowed)end
 print('[WASHING_TEST] MENU_TREE '..JSON.encode(tree))
 assert(selected,'real flat WashFix clothing menu option missing; expectedNoSoap='..tostring(F.noSoap(case()))..' tree='..JSON.encode(tree))
 local selectedNoSoap=option.param5;if run.mixed then selectedNoSoap=option.param4 end
 run.menu={method='WS.WMI_BuildWashMenu+ISContextMenu.onMouseUp',callback=tostring(option.onSelect),
  exactArguments=true,noSoap=selectedNoSoap,requested=#ids.garments,bagWorn=true,inputIds={},
  soapId=state.soap and state.soap:getID(),soapUses=state.soap and state.soap:getCurrentUses()or 0,soapList=soaps,
  choice=run.mixed and 'mixed-all'or F.noSoap(case())and 'bag-aggregate'or 'bag-individual'}
 if run.mixed then run.menu.washYourself=option.param3.washYourself;run.menu.cleanBandages=option.param3.cleanBandages end
 if run.bandage then
  local dirty=WMI_Clean.getAllDirtyItems(player);local selectedIds={}
  run.menu.bandageInputIds={}
  assert(#dirty==#Bandages.inputs(ids.bandage),'real All bandage collection size differs')
  for _,item in ipairs(dirty)do
   local id=item:getID();local input=run.bandageInputs[id]
   assert(input and not selectedIds[id] and item:getFullType()==input.kind and item:getContainer()==state.source,'real All bandage selection differs')
   selectedIds[id]=true;run.menu.bandageInputIds[#run.menu.bandageInputIds+1]=id
  end
  run.menu.bandageWater=WMI_Clean.getWaterPerItem();assert(run.menu.bandageWater==ids.bandage.waterOverride,'authority/client bandage water config differs')
 end
 for _,item in ipairs(run.mixed and option.param3.regularItems or option.param3)do run.menu.inputIds[#run.menu.inputIds+1]=item:getID()end
 selected:setVisible(true);selected.mouseOver=index;selected:onMouseUp(0,0)
 observe();if run.mixed then Body.observe(run.bodyRun);Mixed.assertBodyQueued(run.bodyRun)end;run.originalTail=readTail(player)
 if run.mixed then run.bodyRun.originalTail=run.originalTail end
 local token=run.originalTail.toolkitQueueOperation
 run.tailIndependent=true
 if enabled then
  assert(type(token)=='table','original reader has no independent operation')
  for action in pairs(run.seen)do assert(action.toolkitQueueOperation~=token,'original reader grouped with washing')end
  if run.mixed then for action in pairs(run.bodyRun.seen)do assert(action.toolkitQueueOperation~=token,'mixed body grouped with original reader')end end
 end
end
local function cancelAfterPickup(player)
 if not F.isCancel(case())or run.reset then return end
 local current=queue().current
 if not current or current.Type~='ISWashClothing'or not current:isStarted()or current:getJobDelta()<=0 then return end
 local progress=current:getJobDelta();assert(progress<.25,'native washing cancellation missed early progress')
 local item=assert(state.root:getItemById(ids.garments[1].id));assert(item==current.item and item:getContainer()==state.root,'wash cancellation preceded real pickup')
 assert(queue():indexOf(run.originalTail)~=-1 and not run.originalTail:isStarted(),'original reader was not waiting at reset')
 local generation=queue().toolkitOperationGeneration or 0;local oldToken=current.toolkitQueueOperation;local oldTailToken=run.originalTail.toolkitQueueOperation
 run.resetting=true;ISTimedActionQueue.clear(player);run.resetting=false
 run.reset=true;run.resetAt=getTimestampMs();run.resetProof={method='ISTimedActionQueue.clear',id=item:getID(),rootObserved=true,progress=progress,
  beforeGeneration=generation,afterGeneration=queue().toolkitOperationGeneration or 0,oldTailRemoved=queue():indexOf(run.originalTail)==-1}
 assert(run.resetProof.oldTailRemoved,'native clear retained the old reader')
 run.freshTail=readTail(player)
 run.resetProof.freshGeneration=queue().toolkitOperationGeneration or 0
 local freshToken=run.freshTail.toolkitQueueOperation
 run.resetProof.freshIndependent=not enabled or type(freshToken)=='table'and freshToken~=oldToken and freshToken~=oldTailToken
end
local function cancelAfterBody(player)
 if case()~='mixed-reset-after-body'and case()~='bandage-reset-after-body'or run.reset then return end
 Body.observe(run.bodyRun)
 local finished=false
 for action,entry in pairs(run.bodyRun.seen)do
  if queue().current==action then return end
  finished=entry.row.finish.perform==1
 end
 if not finished then return end
 for _,entry in pairs(run.seen)do if entry.row.kind=='ISWashClothing'and(entry.row.progress or entry.row.begin.perform>0 or entry.row.begin.complete>0)then error('mixed reset missed pre-clothing-wash boundary')end end
 local paid=Mixed.paidBody(player,state,ids);if not paid then return end
 assert(queue():indexOf(run.originalTail)~=-1 and not run.originalTail:isStarted(),'mixed old reader already ran')
 local generation=queue().toolkitOperationGeneration or 0;local oldTail=run.originalTail.toolkitQueueOperation
 run.resetting=true;ISTimedActionQueue.clear(player);run.resetting=false;run.reset=true;run.resetAt=getTimestampMs()
 run.resetProof={method='ISTimedActionQueue.clear',afterPaidBody=true,beforeClothesWash=true,paid=paid,
  beforeGeneration=generation,afterGeneration=queue().toolkitOperationGeneration or 0,oldTailRemoved=queue():indexOf(run.originalTail)==-1}
 if run.bandage then run.resetProof.beforeBandageWash=true end
 assert(run.resetProof.oldTailRemoved,'mixed clear retained old reader')
 run.freshTail=readTail(player);run.bodyRun.freshTail=run.freshTail;run.resetProof.freshGeneration=queue().toolkitOperationGeneration or 0
 local fresh=run.freshTail.toolkitQueueOperation
 run.resetProof.freshIndependent=not enabled or type(fresh)=='table'and fresh~=oldTail
 if enabled then
  for action in pairs(run.seen)do if action.toolkitQueueOperation==fresh then run.resetProof.freshIndependent=false end end
  for action in pairs(run.bodyRun.seen)do if action.toolkitQueueOperation==fresh then run.resetProof.freshIndependent=false end end
 end
end
local function advance()
 if step==#config.cases then
  emit({event='complete',cases=config.cases,expected=#config.cases,performed=#config.cases,failed=0,skipped=0})
  editorOption:setValue(editorOriginal)
  print('[WASHING_TEST] COMPLETE');done=true;return
 end
 run=nil
 previousAuthority=authorityState;previousBag=state.bag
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
 if run.mixed then row.bodyEvidence=Body.finish(run.bodyRun,authority,F);row.mixed=true end
 if run.bandage then row.bandageMode=true;row.newBandageTransfers=run.newBandageTransfers end
 if run.multipleBandages then row.bandagesBeforeReader=run.bandagesBeforeReader;row.bandageBoundaryError=run.bandageBoundaryError end
 row.actualResources=assert(F.verify({player=getPlayer(),root=state.root,sink=state.sink,soap=state.soap,case=case(),ids=ids}))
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
   phase='running';since=getTimestampMs();idle=0;return
  elseif phase=='running'then
   if run.body then Body.tick(run)else
    observe();serviceSoapRemoval()
    if run.mixed then Body.observe(run.bodyRun);cancelAfterBody(player)else cancelAfterPickup(player)end
   end
   if idle>=10 and #queue().queue==0 and not player:hasTimedActions()then
    assert(not(F.isCancel(case())or case()=='body-cancel'or case()=='mixed-reset-after-body'or case()=='bandage-reset-after-body')or run.reset,'washing reset was never exercised')
    if run.resetAt and getTimestampMs()-run.resetAt<3000 then return end
    request('Verify');phase='receipt';return
   end
  elseif phase=='receipt'and authority then finish()end
 end)
 if not ok then editorOption:setValue(editorOriginal);print('[QUEUE_TEST] FAIL washing '..tostring(problem));done=true end
end)
