local Test=require 'QueueFireIgnition'
local selection=require 'QueueTestSelection'
local JSON=require 'QueueHealthEvents'
local Tidy=require 'QueueFireTidy'
local P=require 'QueueEnergyPlacement'
require 'Camping/ISCampingMenu'
for _,name in ipairs({'ISLightFromLiterature','ISLightFromPetrol','ISLightFromKindle'}) do require('Camping/TimedActions/'..name) end
for _,name in ipairs({'ISBBQAddFuel','ISBBQLightFromLiterature','ISBBQLightFromPetrol','ISBBQLightFromKindle'}) do require('TimedActions/'..name) end
local Client,state,trials={},nil,{}
local priorTailFailure=false
local enabled=selection.mode=='toolkit'
local hasP4=false
for _,mod in ipairs(selection.mods) do if mod=='P4TidyUpMeister' then hasP4=true end end
local restoration=enabled and selection.options and selection.options.petrol_restoration==true
local function restoring()return restoration and state and Test.cases[state.case].mode=='petrol' and not Test.cases[state.case].stop end
local lifecycle=PZSurvivorToolkit.ActionQueueLifecycle
local begin,finish,flush=lifecycle.begin,lifecycle.finish,lifecycle.flush
local function observed(action)
 return state and action and (state.case=='kindle-retry' and action.Type=='ISLightFromKindle'
  or restoring() and selection.kind=='sp' and action.Type==Test.cases[state.case].class)
end
lifecycle.begin=function(action,phase)
 local active=begin(action,phase)
 if not observed(action) then return active end
 if not enabled and state.case=='kindle-retry' and PZSurvivorToolkit.ActionQueueFire.ownsDisabledKindling(action) then
  state.independentKindling=true
 end
 assert(active==(enabled or state.independentKindling==true),'wrong native ignition completion boundary mode')
 if not active then return active end
 local queue=ISTimedActionQueue.queues[action.character]
 assert(action.character==getPlayer() and queue and queue.current==action and queue.queue[1]==action
  and lifecycle.current(action.character)==action and action.action,'native ignition completion ownership missing')
 local record=state.completionActions[action]
 if phase=='perform' then
  assert(not record,'duplicate native ignition perform boundary')
  record={native=action.action};state.completionActions[action]=record
 else
  assert(phase=='complete' and selection.kind=='sp' and record and record.perform=='finished',
   'native ignition complete preceded perform or ran on the client')
 end
 assert(record.native==action.action and not record[phase],'duplicate or replaced native ignition completion phase')
 record[phase]='begun'
 return active
end
lifecycle.finish=function(action,phase,succeeded)
 finish(action,phase,succeeded)
 if not observed(action) or not (enabled or state.independentKindling) then return end
 local record=state.completionActions[action]
 assert(record and record[phase]=='begun' and succeeded,'native ignition completion phase did not finish once')
 record[phase]='finished';state.nativeCompletion[phase]=state.nativeCompletion[phase]+1
end
lifecycle.flush=function(queue)
 local action=queue.current
 local record=observed(action) and state.completionActions[action]
 local absent=record and not queue.character:getCharacterActions():contains(record.native)
 local tailStarted=record and state.tail:isStarted()
 local outcome,finished=flush(queue)
 if record and outcome=='completed' then
  assert(finished==action and not record.flushed and absent and record.perform=='finished'
   and (selection.kind=='mp' or record.complete=='finished'),'native ignition flushed before completion/removal or twice')
  assert(not tailStarted,'independent reader started before native ignition completion')
  record.flushed=true;state.nativeCompletion.flush=state.nativeCompletion.flush+1
 end
 return outcome,finished
end
local function completionSettled()
 if restoring() and selection.kind=='mp' then
  local ack=PZSurvivorToolkit.ActionQueueAcknowledgements
  local receipt=assert(state.petrolReceipt,'petrol native Started receipt absent')
  assert(ack.petrolOutcome(state.first,receipt)=='completed','petrol correlated authority completion absent')
  assert(not state.first.character:getCharacterActions():contains(receipt.native),'petrol native body remains before return')
  state.petrolAuthority={transaction=receipt.transaction,kind=receipt.kind,token=receipt.token,
   completed=true,petrolOutcome='completed',nativeRemoved=true}
  return
 end
 if state.case~='kindle-retry' and not restoring() then return end
 local count=(enabled or state.independentKindling) and state.attempts or 0
 assert(state.nativeCompletion.perform==count and state.nativeCompletion.complete==(selection.kind=='sp' and count or 0)
  and state.nativeCompletion.flush==count,'native ignition completion counts differ from real attempts')
 for _,record in pairs(state.completionActions) do assert(record.flushed,'native ignition completion did not settle before reader') end
end
function Client.response(command,value)
 if not state then return end
 assert(value.ok~=false,value.error)
 assert(value.case==state.case and value.trial==state.trial,'out-of-order ignition response')
 if command=='Prepared' then state.ids=value elseif command=='Verified' then state.receipt=value end
end
local function sorted(set)local result={};for id in pairs(set) do result[#result+1]=id end;table.sort(result);return result end
local function send(command)
 if selection.kind=='mp' then
  local args={case=state.case,trial=state.trial}
  if command=='Prepare' then args.target=state.placementTarget;args.clientPlacement=state.clientPlacement
  else args.tidyReturnIds=sorted(state.tidyReturns) end
  sendClientCommand('FireQueueTest',command,args)
 elseif command=='Prepare' then state.ids=Test.prepare(getPlayer(),state.case,state.placementTarget,state.clientPlacement,state.trial)
 else state.receipt=Test.verify(getPlayer(),state.case,sorted(state.tidyReturns)) end
end
local function change(phase)state.phase=phase;state.since=getTimestampMs()end
local function editorEnabled(case)
 if not enabled then return false end
 for _,disabled in ipairs(selection.options and selection.options.ignition_editor_off_cases or {}) do
  if case==disabled then return false end
 end
 return true
end
local function reset(case)
 trials[case]=(trials[case] or 0)+1
 state={case=case,trial=trials[case],since=getTimestampMs(),phase='prepare',pickup={},returns={},actions={},attempts=0,
  completionActions={},nativeCompletion={perform=0,complete=0,flush=0},
  expanded=false,actionProgress=false,tailProgress=false,returnedBeforeTail=false,retryBeforeReturns=true,tidyReturns={},petrolBeforeTail=false,petrolReturns={},returnActions={}}
 local option=PZAPI.ModOptions:getOptions('PZSurvivorToolkit'):getOption('ActionQueue')
 state.originalEditor=option:getValue();state.editor=editorEnabled(case);option:setValue(state.editor)
end
local function locate(player)
 local ids=state.ids;local square=getCell():getGridSquare(ids.x,ids.y,ids.z)
 if not square then return end
 local source,target
 for i=0,square:getObjects():size()-1 do
  local object=square:getObjects():get(i)
  if object:getObjectIndex()==ids.crateIndex and object:getSprite():getName()=='carpentry_01_16' then source=object:getContainer() end
  if Test.cases[state.case].bbq and object:getObjectIndex()==ids.objectIndex and instanceof(object,Test.cases[state.case].fireplace and 'IsoFireplace' or 'IsoBarbecue') then target=object end
 end
 if not Test.cases[state.case].bbq then target=CCampfireSystem.instance:getLuaObjectAt(ids.x,ids.y,ids.z) end
 if not source or not target then return end
 local items={}
 for _,entry in ipairs(ids.resources) do
  local item=(entry.source=='crate' and source or player:getInventory()):getItemById(entry.id)
  if not item or item:getFullType()~=entry.kind then return end
  items[entry.role]=item
 end
 state.source,state.target,state.items=source,target,items
 return true
end
local function enqueue(player)
 local spec=Test.cases[state.case];local items=state.items
 local class=_G[spec.class];assert(class,'native ignition class missing')
 if spec.mode=='fuel' then ISTimedActionQueue.queueActions(player,ISCampingMenu.onAddFuel,state.target,'Base.Log',class,0)
 elseif spec.mode=='literature' then ISTimedActionQueue.queueActions(player,ISCampingMenu.onLightFromLiterature,'Base.SheetPaper2',items.starter,state.target,class)
 elseif spec.mode=='petrol' then ISTimedActionQueue.queueActions(player,ISCampingMenu.onLightFromPetrol,items.starter,items.petrol,state.target,class)
 else ISTimedActionQueue.queueActions(player,ISCampingMenu.onLightFromKindle,items.plank,items.stick,state.target,class) end
 local book=assert(player:getInventory():getItemById(state.ids.book))
 book:setAlreadyReadPages(book:getNumberOfPages()-1);player:setAlreadyReadPages(book:getFullType(),book:getNumberOfPages()-1)
 state.tail=ISReadABook:new(player,book)
 assert(state.tail.minutesPerPage==2.0 and state.tail.maxTime>1,'native ignition reader duration changed')
 ISTimedActionQueue.add(state.tail)
 change('running')
end
local function snapshot(player)
 local resources={};local root=player:getInventory()
 for _,entry in ipairs(state.ids.resources) do
  local sourceItem=state.source:getItemById(entry.id);local rootItem=root:getItemById(entry.id)
  local item=sourceItem or rootItem
  local fluid=item and item:getFluidContainer()
  resources[#resources+1]={role=entry.role,id=entry.id,kind=item and item:getFullType() or entry.kind,
   sourceCount=sourceItem and 1 or 0,rootCount=rootItem and 1 or 0,
   condition=item and item:getCondition() or entry.condition,
   uses=item and instanceof(item,'DrainableComboItem') and item:getCurrentUses() or 0,
   amount=fluid and fluid:getAmount() or 0,consumed=item==nil}
 end
 return resources
end
local function restoreSettings(player)
 if state.settingsOverridden then player:getModData().P4TidyUpMeister=state.originalP4 end
 PZAPI.ModOptions:getOptions('PZSurvivorToolkit'):getOption('ActionQueue'):setValue(state.originalEditor)
end
local function recordTransfer(action,player)
 if action.Type~='ISInventoryTransferAction' or not action:isStarted() or action:getJobDelta()<=0 then return end
 local dest=action.srcContainer==state.source and action.destContainer==player:getInventory() and state.pickup
  or action.srcContainer==player:getInventory() and action.destContainer==state.source and state.returns
 if not dest then return end
 local items=action.queueList and action.queueList[1] and action.queueList[1].items or {action.item}
 for _,item in ipairs(items) do
  for _,entry in ipairs(state.ids.resources) do
   if item:getID()==entry.id then
    local restore=Tidy.restore(player,entry.id)
    if restoring() and entry.role=='petrol' and dest==state.returns and not state.returnActions[action] then
     state.returnActions[action]=true;completionSettled()
     local targetLit
     if Test.cases[state.case].bbq then targetLit=state.target:isLit()
     else
      local fire=state.target:getIsoObject()
      targetLit=fire and fire:getModData().isLit==true
     end
     local settlement=PZSurvivorToolkit.ActionQueueSettlement
     -- requiredStep covers this borrowed return during progress. The separate
     -- return cursor describes transaction attempts at the native perform boundary.
     local owned=settlement and settlement.requiredStep(action)
      and action.toolkitQueueOperation==state.first.toolkitQueueOperation
     local previous=state.petrolReturns[entry.id]
     state.petrolReturns[entry.id]={id=entry.id,nativeTransfer=getmetatable(action)==ISInventoryTransferAction,
      fromRoot=true,toSource=true,groupCleanup=owned==true,progress=true,
      afterIgnition=targetLit==true,beforeTail=not state.tail:isStarted(),transferCount=(previous and previous.transferCount or 0)+1}
     assert(targetLit and not state.tail:isStarted() and not restore and owned==true,
      'completion-owned petrol return differs '..JSON.encode(state.petrolReturns[entry.id]))
    end
    if not (entry.role=='petrol' and dest==state.returns and restore) then dest[entry.id]=true end
    if entry.role=='petrol' and dest==state.returns and not state.petrolReturnDiagnosed then
     state.petrolReturnDiagnosed=true
     local book=player:getInventory():getItemById(state.ids.book)
     print('[FIRE_TEST] PETROL_RETURN '..JSON.encode({case=state.case,trial=state.ids.trial,id=entry.id,
      groupCleanup=state.petrolReturns[entry.id]~=nil or action.toolkitQueueReturn~=nil,p4Planned=restore~=nil,p4Session=restore and tostring(restore.sessionId) or '',
      tokenCancelled=state.first and state.first.toolkitQueueOperation and state.first.toolkitQueueOperation.toolkitCancelled==true or false,
      tailProgress=state.tailProgress,readerFinished=book and book:getAlreadyReadPages()==book:getNumberOfPages() or false}))
    end
   end
  end
 end
end
local function observeTidy(player,q)
 local action=q.current
 if not action or getmetatable(action)~=ISInventoryTransferAction or not action:isStarted()
  or action:getJobDelta()<=0 or action.srcContainer~=player:getInventory() or action.destContainer~=state.source then return end
 local items=action.queueList and action.queueList[1] and action.queueList[1].items or {action.item}
 for _,item in ipairs(items) do for _,entry in ipairs(state.ids.resources) do
  if entry.role=='petrol' and item:getID()==entry.id then
   if restoring() then return end
   local restore=Tidy.restore(player,entry.id)
   assert(restore and not action.toolkitQueueReturn,'unproven petrol restore')
   local book=assert(player:getInventory():getItemById(state.ids.book))
   local read=book:getAlreadyReadPages()==book:getNumberOfPages()
   local cancelled=state.first.toolkitQueueOperation and state.first.toolkitQueueOperation.toolkitCancelled==true or false
   if enabled then assert(read and not cancelled and state.petrolBeforeTail,'petrol restored before completed reading') end
   local first=not state.tidyReturns[entry.id]
   state.tidyReturns[entry.id]={id=entry.id,sessionId=restore.sessionId,nativeTransfer=true,
    fromRoot=true,toSource=true,groupCleanup=false,progress=true,tailRead=read,tokenCancelled=cancelled}
   if first then print('[FIRE_TEST] TIDY_RETURN '..JSON.encode(state.tidyReturns[entry.id])) end
  end
 end end
end
function Client.tick(player,case)
 if not state then reset(case) end
 assert(state.case==case,'ignition client case changed')
 assert(PZSurvivorToolkit.Settings.actionQueue()==state.editor,'actual ignition editor option changed')
 assert(getTimestampMs()-state.since<300000,'ignition deadline '..state.phase)
 local spec=Test.cases[case]
 local nativeSPKindle=spec.bbq and spec.mode=='kindle' and not isClient()
 if state.phase=='prepare' then
  Tidy.install(hasP4)
  state.placementTarget=state.placementTarget or P.choose(player)
  state.placementState=state.placementState or P.beginCentered(player,state.placementTarget)
  state.clientPlacement=P.poll(state.placementState);if not state.clientPlacement then return end
  assert(P.atCentered(player,state.placementTarget),'ignition client left final centered placement')
  print('[FIRE_TEST] CLIENT_PLACEMENT '..JSON.encode({case=case,trial=state.trial,actor='client1',target=state.placementTarget,proof=state.clientPlacement}))
  if not hasP4 and spec.mode=='petrol' then
   local data=player:getModData()
   state.originalP4=data.P4TidyUpMeister;state.settingsOverridden=true
   local settings={}
   for key,value in pairs(data.P4TidyUpMeister or {}) do settings[key]=value end
   settings.doNotReequip=not restoration;data.P4TidyUpMeister=settings
  end
  Tidy.reset(player);send('Prepare');change('ready');return
 end
 if state.phase=='ready' then
  if not state.ids or not locate(player) then return end
  assert(state.ids.case==case and state.ids.trial==state.trial and state.ids.actionType==spec.class and state.ids.nativeDuration==spec.duration
   and state.ids.targetKind==(spec.fireplace and 'fireplace' or spec.bbq and 'bbq' or 'campfire'),'ignition preparation differs')
  change('positioned');return
 end
 if state.phase=='positioned' then
  local ids=state.ids;local target=P.target(ids.placement);local expected=P.target(state.placementTarget)
  assert(target.x==expected.x and target.y==expected.y and target.z==expected.z,'ignition prepared placement differs')
  assert(P.atCentered(player,target),'ignition client left centered placement before native admission')
  getPlayerInventory(player:getPlayerNum()):refreshBackpacks();getPlayerLoot(player:getPlayerNum()):refreshBackpacks()
  if not ISInventoryPaneContextMenu.getContainers(player):contains(state.source) then return end
  assert(not player:isTimedActionInstant(),'native ignition durations required')
  print('[FIRE_TEST] ADMITTED '..JSON.encode({case=case,trial=state.trial,actor='client1'}))
  enqueue(player);return
 end
 if state.phase=='running' then
  local q=ISTimedActionQueue.getTimedActionQueue(player)
  local tailIndex
  for i,action in ipairs(q.queue) do if action==state.tail then tailIndex=i end end
  for i,action in ipairs(q.queue) do
   if action.Type==spec.class then
    -- Campfire petrol getDuration reads maxTime, which native create adjusts for moodles.
    local duration=spec.class=='ISLightFromPetrol' and action.maxTimeInit or action:getDuration()
    assert(duration==spec.duration,'native ignition action duration changed')
    state.expanded=true
    if restoring() and selection.kind=='mp' and q.current==action then
     local receipt=PZSurvivorToolkit.ActionQueueAcknowledgements.capture(action)
     if receipt then
      assert(not state.petrolReceipt or state.petrolReceipt==receipt,'petrol native receipt changed')
      state.petrolReceipt=receipt
     end
    end
    if state.editor then assert(PZSurvivorToolkit.ActionQueueFire.supports(action),'ignition action not audited') end
    if enabled and not state.editor and spec.class=='ISLightFromKindle' then
     assert(not hasP4 and PZSurvivorToolkit.ActionQueueFire.ownsDisabledKindling(action),
      'editor-off campfire action lost its original native preparation')
    end
    if not state.first then state.first=action end
    if action~=state.first then
     local before=tailIndex and i<tailIndex
     for n,member in ipairs(q.queue) do
      if member.Type=='ISInventoryTransferAction' and member.destContainer==state.source and n<i then before=false end
     end
     for _ in pairs(state.returns) do before=false end
     state.retryBeforeReturns=state.retryBeforeReturns and before==true
     if enabled then
      local sameOperation=action.toolkitQueueOperation==state.first.toolkitQueueOperation
      local samePlank=action.plank:getID()==state.ids.resources[1].id
      local sameTarget=action.campfire==state.target
      if not (before and sameOperation and samePlank and sameTarget) then
       local pending={}
       for n,member in ipairs(q.queue) do
        pending[#pending+1]={index=n,type=member.Type,current=member==q.current,first=member==state.first,tail=member==state.tail,
         sameOperation=member.toolkitQueueOperation==state.first.toolkitQueueOperation,
         itemId=member.item and member.item:getID() or false,sourceRoot=member.srcContainer==player:getInventory(),
         destSource=member.destContainer==state.source,allowMissing=member.allowMissingItems==true}
       end
       print('[FIRE_TEST] RETRY_REJECTED '..JSON.encode({case=case,trial=state.ids.trial,index=i,tailIndex=tailIndex or false,
        before=before==true,sameOperation=sameOperation,samePlank=samePlank,sameTarget=sameTarget,
        returnIds=sorted(state.returns),queue=pending}))
      end
      assert(before and sameOperation and samePlank and sameTarget,'native Kindle retry escaped its operation/returns')
     end
    end
    if q.current==action and action:isStarted() and action:getJobDelta()>0 then
     state.actionProgress=true
     if not state.actions[action] then state.actions[action]=true;state.attempts=state.attempts+1 end
     if spec.stop and not state.stopDelta then
      local progress=action:getJobDelta()
      local targetLit=spec.bbq and state.target:isLit() or not spec.bbq and state.target.isLit
      assert(not targetLit and progress<.1,'ignition interruption missed the pre-effect boundary')
      assert(state.tail and not state.tail:isStarted(),'ignition reader started before interruption')
      state.stopDelta=progress
      action:forceStop()
      return
     end
    end
   end
  end
  local current=q.current
  if current then recordTransfer(current,player) end
  observeTidy(player,q)
  if current==state.tail and state.tail:isStarted() and state.tail:getJobDelta()>0 then
   completionSettled()
   local failedKindle = nativeSPKindle and not state.target:isLit()
    and not state.source:getItemById(state.items.stick:getID())
    and not player:getInventory():getItemById(state.items.stick:getID())
   state.failedKindle=failedKindle
   if not state.tailProgress then
    for _,entry in ipairs(state.ids.resources) do if entry.role=='petrol' then
     state.petrolBeforeTail=player:getInventory():getItemById(entry.id)~=nil
     print('[FIRE_TEST] TAIL_BOUNDARY '..JSON.encode({case=case,trial=state.ids.trial,id=entry.id,
      root=player:getInventory():getItemById(entry.id)~=nil,source=state.source:getItemById(entry.id)~=nil,
      tokenCancelled=state.first.toolkitQueueOperation and state.first.toolkitQueueOperation.toolkitCancelled==true or false}))
    end end
   end
   if enabled then
    if not failedKindle then assert(not (state.first.toolkitQueueOperation and state.first.toolkitQueueOperation.toolkitCancelled),'completed ignition was cancelled before reader') end
    for _,entry in ipairs(state.ids.resources) do
     if entry.role=='petrol' then
      if restoring() then assert(state.source:getItemById(entry.id) and not player:getInventory():getItemById(entry.id),
       'completed ignition did not return exact petrol before reader')
      else assert(player:getInventory():getItemById(entry.id),'completed ignition returned retained petrol before reader') end
     end
    end
   end
   state.tailProgress=true;local returned=true
   for _,entry in ipairs(state.ids.resources) do
    if entry.returnToSource then
     local exists=player:getInventory():getItemById(entry.id) or state.source:getItemById(entry.id)
     if exists and (not state.source:getItemById(entry.id) or not state.returns[entry.id]) then returned=false end
    end
   end
   state.returnedBeforeTail=returned
   if enabled and not failedKindle then assert(returned,'ignition reader preceded exact borrowed returns') end
  end
  if #q.queue>0 or player:hasTimedActions() then return end
  assert(state.expanded and state.actionProgress,'native ignition action progress absent')
  if nativeSPKindle and Test.requireLit(case) and not state.target:isLit() then
   local id=state.items.stick:getID()
   if not state.source:getItemById(id) and not player:getInventory():getItemById(id) then
    state.failedKindle=true
    assert(not state.tailProgress and #sorted(state.returns)==0,
     'interrupted native kindling unexpectedly ran later actions')
   end
  end
  completionSettled()
  for _,entry in ipairs(state.ids.resources) do
   if entry.source=='crate' then assert(state.pickup[entry.id],'native ignition pickup evidence absent '..entry.role) end
  end
  if enabled and not state.failedKindle and not spec.stop then assert(not (state.first.toolkitQueueOperation and state.first.toolkitQueueOperation.toolkitCancelled),'completed ignition operation was cancelled') end
  if spec.stop then
   assert(state.stopDelta and state.attempts==1 and not state.tailProgress,'ignition did not stop in its first attempt')
   for _,entry in ipairs(state.ids.resources) do
    assert(not state.returns[entry.id] and player:getInventory():getItemById(entry.id)
     and not state.source:getItemById(entry.id),'interrupted ignition returned or removed a borrowed tool')
   end
  end
  local locations={}
  for _,entry in ipairs(state.ids.resources) do
   locations[#locations+1]={id=entry.id,role=entry.role,source=state.source:getItemById(entry.id)~=nil,
    root=player:getInventory():getItemById(entry.id)~=nil}
  end
  print('[FIRE_TEST] BEFORE_DRAIN '..JSON.encode({case=case,trial=state.ids.trial,locations=locations,
   tokenCancelled=state.first.toolkitQueueOperation and state.first.toolkitQueueOperation.toolkitCancelled==true or false,
   returnIds=sorted(state.returns),tailProgress=state.tailProgress,returnedBeforeTail=state.returnedBeforeTail}))
  change('settling');return
 end
 if state.phase=='settling' then
  local q=ISTimedActionQueue.getTimedActionQueue(player)
  observeTidy(player,q)
  if #q.queue>0 or player:hasTimedActions() or Tidy.idleUpdates(player)<3 then return end
  for id in pairs(state.tidyReturns) do
   if not Tidy.restore(player,id).completed then return end
   assert(state.source:getItemById(id) and not player:getInventory():getItemById(id),'P4 transfer did not commit')
  end
  print('[FIRE_TEST] TIDY_SETTLED '..JSON.encode({case=case,trial=state.ids.trial,tidyReturnIds=sorted(state.tidyReturns)}))
  if spec.mode=='petrol' or spec.mode=='kindle' then state.clientResources=snapshot(player) end
  send('Verify');change('receipt');return
 end
 if state.phase=='receipt' then
  if not state.receipt then
   if selection.kind=='sp' then state.receipt=Test.verify(player,case,sorted(state.tidyReturns)) end
   return
  end
  local receipt=state.receipt
  assert(receipt.case==case and receipt.trial==state.ids.trial and receipt.bookId==state.ids.book and receipt.targetKind==state.ids.targetKind,'ignition authority identity differs')
  print('[FIRE_TEST] IGNITION_DIAG '..JSON.encode({case=case,trial=receipt.trial,attempts=state.attempts,retryBeforeReturns=state.retryBeforeReturns,
   pickupIds=sorted(state.pickup),returnIds=sorted(state.returns),tailProgress=state.tailProgress,returnedBeforeTail=state.returnedBeforeTail}))
  priorTailFailure=priorTailFailure or not receipt.tailRead
  local needsBrokenStick=enabled and not state.editor and spec.retry
  local retryMissing=spec.retry and (state.attempts<2 or needsBrokenStick and not receipt.resources[2].consumed)
  if retryMissing or Test.requireLit(case) and not receipt.lit then
   assert(receipt.trial<Test.trialLimit(case),'required native kindling outcome absent after valid trials')
   restoreSettings(player);reset(case);return
  end
  local reason
  if not enabled and not spec.stop then
   if priorTailFailure then reason='native-independent-tail-not-preserved'
   elseif not state.returnedBeforeTail then reason='native-returns-not-before-tail'
   elseif spec.retry and not state.retryBeforeReturns then reason='native-retry-not-before-returns' end
  end
  local result={event='case',id=case,status=reason and 'failed' or 'passed',reason=reason,trial=receipt.trial,
   editor=state.editor,
   actionType=spec.class,nativeDuration=spec.duration,attempts=state.attempts,expanded=state.expanded,actionProgress=state.actionProgress,
   pickupProgress=true,pickupIds=sorted(state.pickup),returnIds=sorted(state.returns),tailProgress=state.tailProgress,
   returnedBeforeTail=state.returnedBeforeTail,retryBeforeReturns=state.retryBeforeReturns,
   tokenCancelled=state.first.toolkitQueueOperation and state.first.toolkitQueueOperation.toolkitCancelled==true or false,
   tidyReturns={},petrolBeforeTail=state.petrolBeforeTail,petrolReturns={}}
  if spec.stop then result.stopDelta=state.stopDelta end
  if state.independentKindling then result.independentKindling=true end
  if case=='kindle-retry' or restoring() and selection.kind=='sp' then result.nativeCompletion=state.nativeCompletion end
  if restoring() and selection.kind=='mp' then result.petrolAuthority=assert(state.petrolAuthority) end
  for _,id in ipairs(sorted(state.petrolReturns)) do result.petrolReturns[#result.petrolReturns+1]=state.petrolReturns[id] end
  for _,id in ipairs(sorted(state.tidyReturns)) do result.tidyReturns[#result.tidyReturns+1]=state.tidyReturns[id] end
  for key,value in pairs(receipt) do if key~='case' then result[key]=value end end
  if spec.mode=='petrol' or spec.mode=='kindle' then result.resources=assert(state.clientResources,'ignition client resource snapshot absent') end
  restoreSettings(player)
  state=nil;priorTailFailure=false;return result
 end
end
return Client
