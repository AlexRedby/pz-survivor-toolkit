require 'PZSurvivorToolkit/ActionQueuePanel'
require 'ISUI/ISInventoryPaneContextMenu'
require 'TimedActions/ISWalkToTimedAction'
local F=require 'QueueFloorBook';local P=require 'QueueEnergyPlacement';local JSON=require 'QueueHealthEvents';local config=require 'QueueTestSelection'
local T=PZSurvivorToolkit;local enabled=not(config.options and config.options.queue_editor_enabled==false)
local phase,index,since='prepare',1,getTimestampMs();local started,done,ready
local state,authority,previous,ids,receipt,placing,placement,proof,quiet
local evidence,actions,tracks,order={},{},{},{}
local bindings={}
local menu,callbacks,waitingAt
local tokens,tokenCount={},0
local function tokenID(token)assert(token,'missing floor-book operation token');if not tokens[token]then tokenCount=tokenCount+1;tokens[token]=tokenCount end;return tokens[token]end
local function q()return ISTimedActionQueue.getTimedActionQueue(getPlayer())end
local function empty()return #q().queue==0 and not getPlayer():hasTimedActions()end
local function raw(marker,row)print('[FLOOR_BOOK] '..marker..' '..JSON.encode(row))end
local function editor(boundary)
 local option=PZAPI.ModOptions:getOptions('PZSurvivorToolkit'):getOption('ActionQueue'):getValue();local setting=T.Settings.actionQueue()
 assert(option==enabled and setting==enabled,'floor-book editor setting changed')
 if evidence.editor and boundary~='poll'then evidence.editor[#evidence.editor+1]={boundary=boundary,at=getTimestampMs(),option=option,setting=setting}end
end
local function unchanged()
 if menu~=ISInventoryPaneContextMenu.readItem then return false end
 for class,methods in pairs(callbacks)do for name,callback in pairs(methods)do if class[name]~=callback then return false end end end;return true
end
local function role(action)
 if action.Type=='ISReadABook'then return action.item:getID()==ids.items.front.id and'front'or'tail'end
 if action.Type=='ISWalkToTimedAction'then return'walk'end
 if action.item and action.item:getID()==ids.items.front.id then
  if action.Type=='ISInventoryTransferAction'then return action.destContainer==getPlayer():getInventory()and'pickup'or'returned'end
  if action.Type=='ISDropWorldItemAction'or action.Type=='PZSurvivorToolkitReturnFloorBook'then return'returned'end
 end
 if action.Type=='ISQueueActionsAction'then return'command'end
 error('unexpected floor-book action '..tostring(action.Type))
end
local function track(action)
 if tracks[action]then return tracks[action]end
 local name=role(action)
 if name~='command'then assert(not actions[name]or actions[name]==action,'duplicate floor-book action '..name);actions[name]=action end
 local row={role=name,type=action.Type,ref=tostring(action),token=tokenID(action.toolkitQueueOperation),itemId=action.item and action.item:getID()or false,duration=action.maxTime,allocated=false,started=false,progress=false,events={},native=false}
 bindings[action]={item=action.item,world=action.item and action.item:getWorldItem(),source=action.srcContainer,destination=action.destContainer,queue=q()}
 tracks[action]=row;order[#order+1]=row;raw('ACTION',{case=ids.case,action=row});return row
end
local function diagnostic(action,boundary,phase,succeeded)
 local row=track(action);local saved=bindings[action];local p=getPlayer();local root=p:getInventory()
 local front=root:getItemById(ids.items.front.id);local sq=getCell():getGridSquare(ids.placement.x,ids.placement.y,ids.placement.z)
 local world=F.world(ids.items.front);local floor=ISInventoryPage.GetFloorContainer(p:getPlayerNum())
 local current=action.item;local groupRows={};local groups=action.queueList
 if type(groups)=='table'then for _,group in ipairs(groups)do
  local members={};if type(group.items)=='table'then for _,member in ipairs(group.items)do members[#members+1]={id=member:getID(),type=member:getFullType(),original=member==saved.item,root=member==front}end end
  groupRows[#groupRows+1]={type=group.type or false,time=group.time or false,members=members}
 end end
 local nativeOK,native=pcall(T.ActionQueuePolicy.matchesNative,action)
 local startedOK,isStarted=pcall(function()return action:isStarted()end)
 local nativeReturn=T.ActionQueueFloorReturn and T.ActionQueueFloorReturn.originalReturn(action)
 local reach={present=nativeReturn~=nil}
 if nativeReturn and sq and front then
  reach.canDrop=nativeReturn:canDropOnFloor(sq);reach.floorRoom=nativeReturn:floorHasRoomFor(sq,front)
  reach.originItemId=nativeReturn.item and nativeReturn.item:getID()or false
 end
 local valid=false
 if action.Type=='PZSurvivorToolkitReturnFloorBook'then local ok,value=pcall(function()return action:isValid()end);valid=ok and value==true end
 local transaction=action.transactionId or 0
 local value={case=ids.case,boundary=boundary,phase=phase or false,succeeded=succeeded==true,at=getTimestampMs(),role=row.role,ref=row.ref,
  nativeRef=action.action and tostring(action.action)or false,started=startedOK and isStarted==true,matchesNative=nativeOK and native==true,
  actorSame=action.character==p,queueSame=ISTimedActionQueue.queues[p]==saved.queue,current=q().current==action,
  generation=q().toolkitOperationGeneration or 0,transaction=transaction,transactionDone=isClient()and transaction~=0 and isItemTransactionDone(transaction)or false,
  transactionRejected=isClient()and transaction~=0 and isItemTransactionRejected(transaction)or false,
  itemId=current and current:getID()or false,itemOriginal=current==saved.item,itemCanonical=current~=nil and current==front,
  rootPresent=front~=nil,originalWorldPresent=saved.world~=nil and sq:getWorldObjects():contains(saved.world),worldPresent=world~=nil,
  sourceSame=action.srcContainer==saved.source,destinationSame=action.destContainer==saved.destination,
  nativeFloorSame=saved.source==floor,groups=groupRows,reach=reach,placementValid=valid}
 raw('DIAGNOSTIC',value)
end
assert(T.ActionQueueLifecycle.registerObserver('fixture-floor-book',{
 started=function(action)
  if phase~='running'or action.character~=getPlayer()then return end
  local row=track(action);row.admittedAt=getTimestampMs();editor('native-admission');diagnostic(action,'started')
  raw('ADMITTED',{case=ids.case,role=row.role,ref=row.ref,at=row.admittedAt,snapshot=F.snapshot(state)or false})
  if row.role=='tail'then evidence.tailBoundary={at=getTimestampMs(),snapshot=assert(F.snapshot(state)),debts=T.ActionQueueSettlement.blockedReturns(getPlayer())};raw('TAIL_BOUNDARY',{case=ids.case,observation=evidence.tailBoundary})end
 end,
 begin=function(action,boundary)
  if phase~='running'or action.character~=getPlayer()then return end
  local row=track(action);row.allocated=true;row.native=tostring(action.action);diagnostic(action,'begin',boundary)
  row.events[#row.events+1]={boundary='begin',phase=boundary,at=getTimestampMs()};return true
 end,
 finish=function(action,boundary,succeeded)
  if phase~='running'or action.character~=getPlayer()then return end
  local row=track(action);diagnostic(action,'finish',boundary,succeeded);row.events[#row.events+1]={boundary='finish',phase=boundary,succeeded=succeeded==true,at=getTimestampMs()}
 end,
}))
local function request(command)
 if isClient()then sendClientCommand('FloorBookTest',command,{case=config.cases[index],target=placement,proof=proof})
 elseif command=='Prepare'then authority=F.prepare(getPlayer(),config.cases[index],placement,proof,previous);previous=nil;ids=authority.ids;raw('PREPARED',ids)
 else receipt=assert(F.verify(authority),'SP floor-book physical authority differs');raw('VERIFIED',receipt)end
end
Events.OnServerCommand.Add(function(module,command,args)
 if module~='FloorBookTest'or done then return end
 if command=='Failed'then done=true;print('[QUEUE_TEST] FAIL floor-book '..tostring(args.error))
 elseif args.case==config.cases[index]then if command=='Prepared'then ids=args elseif command=='Verified'then receipt=args end end
end)
local function produce()
 local p=getPlayer();assert(empty()and unchanged(),'floor-book native producer unavailable')
 getPlayerLoot(p:getPlayerNum()):refreshBackpacks()
 local front=assert(F.find(state,'front'));local floor=ISInventoryPage.GetFloorContainer(p:getPlayerNum())
 assert(front:getContainer()==floor and floor:contains(front)and front:getWorldItem(),'native floor loot association missing')
 evidence={producer='ISInventoryPaneContextMenu.readItem',before=assert(F.snapshot(state)),editor={},producerQueue={}}
 actions,tracks,order,bindings={},{},{},{};editor('before-producer');phase='running'
 ISInventoryPaneContextMenu.readItem(front,p:getPlayerNum())
 for _,action in ipairs(q().queue)do track(action)end
 assert(actions.pickup and actions.front,'native floor book menu failed to produce pickup and reader')
 assert(actions.pickup.srcContainer==floor and actions.pickup.destContainer==p:getInventory()and actions.pickup.item==front,'native exact floor pickup changed endpoints')
 for _,action in ipairs(q().queue)do local row=track(action);evidence.producerQueue[#evidence.producerQueue+1]={ref=row.ref,role=row.role,type=row.type,token=row.token}end
 if ids.case=='out-of-range'then
  local at=ids.escape;local square=assert(getCell():getGridSquare(at.x,at.y,at.z))
  local walk=ISWalkToTimedAction:new(p,square);ISTimedActionQueue.addAfter(actions.front,walk);track(walk)
  evidence.walk={source='ISWalkToTimedAction:new/addAfter',after=tracks[actions.front].ref,ref=tracks[walk].ref,target=P.target(at),duration=walk.maxTime}
 end
 ISInventoryPaneContextMenu.readItem(assert(F.find(state,'tail')),p:getPlayerNum())
 for _,action in ipairs(q().queue)do track(action)end
 assert(actions.tail and actions.tail.toolkitQueueOperation~=actions.front.toolkitQueueOperation,'native tail lost independent operation')
 evidence.frontRef=tracks[actions.front].ref;evidence.tailRef=tracks[actions.tail].ref
 editor('after-producer')
end
require('QueuePreflight').onGameStart(Events,function()started=true;since=getTimestampMs()end)
require('QueuePreflight').onTick(Events,function()
 if not started or done then return end
 local ok,error=pcall(function()
  local p=getPlayer();if not isIngameState()or not p or not p:getSquare()then return end
  if isClient()~=(config.kind=='mp')or isClient()and(p:getOnlineID()<0 or p:getUsername()~='client1')then return end
  assert(getTimestampMs()-since<150000,'floor-book timeout '..phase)
  if not ready then
   assert(not P4TidyUpMeister and not getActivatedMods():contains('P4TidyUpMeister'),'floor-book requires selected pack minus P4')
   assert(not p:isTimedActionInstant(),'floor-book requires native durations')
   PZAPI.ModOptions:getOptions('PZSurvivorToolkit'):getOption('ActionQueue'):setValue(enabled)
   p:setGodMod(true);p:setGhostMode(true);p:setAutoDrink(false);getCore():setOptionAutoDrink(false);getCore():setOptionPauseOnFocusloss(false)
   if SurvivalGuide and SurvivalGuide.instance then SurvivalGuide.instance:setVisible(false)end
   menu=ISInventoryPaneContextMenu.readItem;callbacks={}
   for _,class in ipairs({ISReadABook,ISInventoryTransferAction,ISWalkToTimedAction})do local methods={};for name,callback in pairs(class)do if type(callback)=='function'then methods[name]=callback end end;callbacks[class]=methods end
   ready=true
  end
  if authority and not isClient()then local borrowed=F.observeAuthority(authority);if borrowed then raw('BORROWED_AUTHORITY',{case=ids.case,observation=borrowed})end end
  editor('poll');assert(unchanged(),'floor-book native callbacks replaced')
  if phase=='prepare'then
   assert(empty());placement=placement or P.choose(p);placing=placing or P.beginCentered(p,placement);proof=P.poll(placing);if not proof then return end
   phase='prepared';request('Prepare')
  elseif phase=='prepared'and ids then state=F.resolve(p,ids);if state then produce()end
  elseif phase=='running'then
   for _,action in ipairs(q().queue)do track(action)end
   for action,row in pairs(tracks)do
    if action.action then
     row.allocated=true;local native=tostring(action.action);assert(row.native==false or row.native==native,'native allocation changed');row.native=native
     if q().current==action and action:isStarted()then
      row.started=true;row.startedAt=row.startedAt or getTimestampMs();local delta=action:getJobDelta();if delta>0 and delta<1 then row.progress=true end
      if row.role=='front'and row.progress and not evidence.borrowed then evidence.borrowed={at=getTimestampMs(),snapshot=assert(F.snapshot(state)),native=native,ref=row.ref};raw('BORROWED',{case=ids.case,observation=evidence.borrowed})end
     end
    end
   end
   if not empty()then return end
   assert(evidence.borrowed and tracks[actions.front].progress and tracks[actions.tail].progress,'native readers did not make genuine progress')
   if ids.case=='out-of-range'then assert(actions.walk and tracks[actions.walk].started,'native walk did not execute')end
   if not isClient()then state.borrowedAuthority=authority.borrowedAuthority end
   local result=F.verify(state);if not result then
    if not waitingAt or getTimestampMs()-waitingAt>2000 then waitingAt=getTimestampMs();raw('VERIFY_WAIT',{case=ids.case,snapshot=F.snapshot(state)or false,debts=T.ActionQueueSettlement.blockedReturns(p)})end
    return
   end
   quiet=quiet or getTimestampMs();if getTimestampMs()-quiet<500 then return end
   evidence.after=result;evidence.actions=order;evidence.queueIdle=true;evidence.callbacksUntouched=unchanged();evidence.debts=T.ActionQueueSettlement.blockedReturns(p);editor('after-completion')
   phase='verified';request('Verify')
  elseif phase=='verified'and receipt then
   if not isClient()then state.borrowedAuthority=authority.borrowedAuthority end
   local result=F.verify(state);if not result then
    if not waitingAt or getTimestampMs()-waitingAt>2000 then waitingAt=getTimestampMs();raw('VERIFY_WAIT',{case=ids.case,snapshot=F.snapshot(state)or false,debts=T.ActionQueueSettlement.blockedReturns(p)})end
    return
   end
   raw('CASE',{case=ids.case,ids=ids,client=result,server=receipt,evidence=evidence});raw('COMPLETE',{case=ids.case})
   if not isClient()then previous=authority end
   index=index+1;if not config.cases[index]then done=true;return end
   for _,debt in ipairs(T.ActionQueueSettlement.blockedReturns(p))do assert(T.ActionQueueExecution.keepReturn(p,debt.id),'test debt retirement rejected')end
   state,authority,ids,receipt,placing,placement,proof,quiet=nil,nil,nil,nil,nil,nil,nil,nil
   evidence,actions,tracks,order,bindings={},{},{},{},{};tokens,tokenCount,waitingAt={},0,nil;phase='prepare';since=getTimestampMs()
  end
 end)
 if not ok then done=true;if state then local snapOK,snap=pcall(F.snapshot,state);raw('FAILED',{phase=phase,snapshot=snapOK and snap or false,actions=order,debts=T.ActionQueueSettlement.blockedReturns(getPlayer())})end;print('[QUEUE_TEST] FAIL floor-book '..tostring(error))end
end)
