require 'TimedActions/ISWashYourself'
local B=require 'QueueWashingBodyFixture'
local JSON=require 'QueueHealthEvents'
local M={};local active
local T=PZSurvivorToolkit
local methods={'new','start','perform','complete','stop','getDuration','isValid','washPart','removeAllMakeup','removeMakeup','onCompleteFunc','onCompleteArgs'}
local function queue(run)return ISTimedActionQueue.getTimedActionQueue(run.player)end
local function soaps(list,soap)
 local r={shape='java-list',count=list:size(),items={},ownOnly=list:size()==1 and list:get(0)==soap}
 for i=0,list:size()-1 do local item=list:get(i);r.items[#r.items+1]={id=item:getID(),kind=item:getFullType(),uses=item:getCurrentUses()}end;return r
end
local function remember(run,action)
 local modern=run.ids and run.ids.bodySource=='WMI_WashYourself'
 if run.seen[action]or action.Type~=(modern and 'WMI_WashYourself'or 'ISWashYourself')or action.character~=run.player then return end
 local body=modern and WMI_WashYourself or ISWashYourself
 if modern then assert(getmetatable(action)==body,'foreign WashFix body class')end
 local contract,id=T.ActionQueueDefinitions.inspect(action)
 local row={kind=action.Type,actorId=action.character:getOnlineID(),duration=action:getDuration(),progress=false,behavior=id,sourceProof=contract~=nil,
  begin={perform=0,complete=0,stop=0},finish={perform=0,complete=0,stop=0},sharedFinish={perform=0,complete=0,stop=0},
  sinkMatches=action.sink==run.state.sink,soaps=soaps(action.soaps,run.state.soap),requiredWater=body.GetRequiredWater(run.player),requiredSoap=body.GetRequiredSoap(run.player),waterLimit=action.waterLimit}
 local saved={};for _,name in ipairs(methods)do saved[name]=action[name]end
 run.seen[action]={row=row,methods=saved};run.records[#run.records+1]=row
 if run.reset then run.lateSourceActions=run.lateSourceActions+1 end
end
assert(T.ActionQueueLifecycle.registerObserver('native-washing-body-fixture',{
 begin=function(action,phase)
  if not active then return end;remember(active,action);local entry=active.seen[action]
  if entry and entry.row.begin[phase]~=nil then entry.row.begin[phase]=entry.row.begin[phase]+1;return true end
 end,
 finish=function(action,phase,succeeded)
  if not active then return end;local entry=active.seen[action]
  if entry and entry.row.finish[phase]~=nil then
   entry.row.finish[phase]=entry.row.finish[phase]+1
   if T.ActionQueueLifecycle.current(action.character)==action then entry.row.sharedFinish[phase]=entry.row.sharedFinish[phase]+1 end
   if succeeded~=true then entry.row.failedBoundary=true end
  end
 end
}),'body lifecycle observer registration failed')
local defer=T.ActionQueueOperations.deferCompletion
T.ActionQueueOperations.deferCompletion=function(q,action)
 local result=defer(q,action);if result and active and active.seen[action]then active.localDeferrals=active.localDeferrals+1 end;return result
end
function M.observe(run)
 assert(B.isDry(),'native body dry-weather baseline changed')
 for _,action in ipairs(queue(run).queue)do
  if run.reset and run.seen[action]then run.lateSourceActions=run.lateSourceActions+1 end
  remember(run,action)
 end
 local current=queue(run).current
 for action,entry in pairs(run.seen)do
  if current==action and action:isStarted()and action:getJobDelta()>0 and not entry.row.progress then
   entry.row.progress=true
   if run.ids.bodySource=='WMI_WashYourself'or run.ids.case=='mixed-partial'then
    entry.row.durationModifier=action:adjustMaxTime(100)/100
    entry.row.nativeMaxTime=action.maxTime;entry.row.nativeTime=action.action:getTime()
   end
  end
 end
 if run.originalTail and current==run.originalTail and run.originalTail:isStarted()then run.originalTailStarted=true end
 local tail=run.freshTail or run.originalTail
 if tail and current==tail and tail:isStarted()and tail:getJobDelta()>0 then run.tailProgress=true end
end
function M.selectMenu(root,player,sink,soap)
 local selected,index,option;local visited={}
 local function walk(menu,depth)
  if depth>8 or visited[menu]then return end;visited[menu]=true
  for i,v in ipairs(menu.options)do
   if v.target==player and v.param1==sink and v.param3==root and v.param4==nil and v.param5==nil and v.param6==nil
    and type(v.onSelect)=='function'and not v.notAvailable and not v.isDisabled
    and v.param2 and v.param2.size and v.param2.get and v.param2:size()==1 and v.param2:get(0)==soap then
    assert(not selected,'ambiguous real Yourself menu');selected,index,option=menu,i,v
   end
   if v.subOption then walk(menu:getSubMenu(v.subOption),depth+1)end
  end
 end
 walk(root,0);return selected,index,option
end
local function read(run)
 local action=ISReadABook:new(run.player,run.state.book);assert(action.minutesPerPage==2 and action.maxTime>1 and not run.player:isTimedActionInstant(),'body reader native cost differs')
 run.admittingReader=action;ISTimedActionQueue.add(action);run.admittingReader=nil;return action
end
function M.track(player,state,ids,enabled)
 local run={body=true,player=player,state=state,ids=ids,enabled=enabled,seen={},records={},localDeferrals=0,tailIndependent=true,tailProgress=false,originalTailStarted=false,lateSourceActions=0,reset=false}
 active=run;return run
end
local function click(run,selected,index)
 selected:setVisible(true);selected.mouseOver=index;selected:onMouseUp(0,0)
 M.observe(run);assert(#run.records==1,'Yourself did not enqueue exactly one real native body action')
 run.originalTail=read(run)
 if run.enabled then
  local token=run.originalTail.toolkitQueueOperation;assert(type(token)=='table','body reader has no independent token')
  for action in pairs(run.seen)do assert(action.toolkitQueueOperation~=token,'body reader grouped with washing')end
 end
end
function M.start(player,state,ids,enabled)
 local run=M.track(player,state,ids,enabled)
 assert(#queue(run).queue==0 and not player:hasTimedActions(),'body start requires real idle')
 assert(T.Settings.actionQueue()==enabled and T.ActionQueueCompat.isInstalled('WashFix'),'body source/setting proof absent')
 assert(T.ActionQueueCompat.verifySources('WashFix'),'selected WashFix source differs')
 local proof=require 'PZSurvivorToolkit/SourceProof'
 assert(proof.matches('media/lua/shared/TimedActions/ISWashYourself.lua',1510864116,nil,true)
  and proof.matches('media/lua/shared/TimedActions/WMI_WashYourself.lua',3094612012,'WashFix',true),'body source differs')
 local menu=ISContextMenu.get(player:getPlayerNum(),20,20);WS.WMI_BuildWashMenu(menu,{state.sink},player,state.sink,menu)
 local selected,index,option=M.selectMenu(menu,player,state.sink,state.soap);assert(selected,'real WashFix Yourself menu missing')
 run.menu={method='WS.WMI_BuildWashMenu+ISContextMenu.onMouseUp',choice='yourself',exactArguments=true,callback=tostring(option.onSelect),
  actorMatches=true,sinkMatches=true,closeContextMatches=option.param3==menu,soapList=soaps(option.param2,state.soap)}
 if ids.bodySoapTransition then
  selected:setVisible(true)
  run.bodySoapMenuOption={menu=selected,index=index,option=option,callback=option.onSelect,soaps=option.param2}
  state.removedSoaps={menu=state.soap}
 else click(run,selected,index)end
 return run
end
function M.receiveSoap(run,receipt)
 assert(run and run.ids.bodySoapTransition and receipt.case==run.ids.case,'unexpected body soap receipt')
 local field=receipt.stage=='menu'and'bodySoapMenu'or'bodySoapRunning'
 assert(run.bodySoapRequested==receipt.stage and not run.state[field],'duplicate or reordered body soap receipt')
 run.state[field]=receipt
end
local function tickSoap(run,request)
 local Soap=require 'QueueWashingBodySoap'
 local state=run.state
 if run.bodySoapMenuOption then
  if not run.bodySoapRequested then
   run.bodySoapRequested='menu';request('ChangeBodySoap',{stage='menu',id=run.ids.soap.id})
  end
  if not Soap.observeChange(state,'menu',state.bodySoapMenu,state.removedSoaps.menu)then return false end
  local pending=run.bodySoapMenuOption
  assert(queue(run).current==nil and pending.menu.options[pending.index]==pending.option
   and pending.option.onSelect==pending.callback and pending.option.param2==pending.soaps
   and pending.soaps:size()==1 and pending.soaps:get(0)==state.removedSoaps.menu,
   'original Yourself menu lost its stale selection before the click')
  click(run,pending.menu,pending.index);run.bodySoapMenuOption=nil
  local issued=state.bodySoapMenu.issued
  for action in pairs(run.seen)do
   run.bodySoapAction=action;run.bodySoapList=Soap.actionList(action,state,issued[1],issued[2])
  end
  assert(run.bodySoapList:get(0)==state.root:getItemWithID(issued[1].id)
   and run.bodySoapList:get(1)==state.root:getItemWithID(issued[2].id),
   'client body captured detached soap after clicking the original menu')
  run.bodySoapReserve=run.bodySoapList:get(1)
  run.bodySoapClick={retainedMenuId=run.ids.soap.id,bodyIds={issued[1].id,issued[2].id},sameMenu=true}
 end
 if run.bodySoapActive then return true end
 local action=assert(run.bodySoapAction)
 if queue(run).current~=action or not action:isStarted()or action:getJobDelta()<=0 then
  assert(queue(run):indexOf(action)~=-1,'native body drained before active soap rotation was observed')
  return false
 end
 local progress=action:getJobDelta()
 assert(progress<1 and action.soaps==run.bodySoapList and not run.originalTail:isStarted(),
  'soap rotation missed the active body or waiting original reader')
 if run.bodySoapRequested~='running'then
  local removed=run.bodySoapList:get(0);state.removedSoaps.running=removed
  run.bodySoapRequested='running';run.bodySoapProgress=progress
  request('ChangeBodySoap',{stage='running',id=removed:getID(),action=not isClient() and action or nil})
 end
 if not Soap.observeChange(state,'running',state.bodySoapRunning,state.removedSoaps.running)then return false end
 assert(run.bodySoapList:get(0)==state.removedSoaps.running,'active body no longer retains the removed soap reference')
 run.bodySoapActive={progress=progress,requestProgress=run.bodySoapProgress,staleId=state.removedSoaps.running:getID(),
  originalTailWaiting=true}
 return true
end
function M.tick(run,request)
 M.observe(run)
 if run.ids.bodySoapTransition then return tickSoap(run,request)end
 if run.ids.case~='body-cancel'or run.reset then return end
 local current=queue(run).current
 if not current or current.Type~=(run.ids.bodySource or 'ISWashYourself')or not current:isStarted()or current:getJobDelta()<=0 then return end
 local progress=current:getJobDelta();assert(progress<.25,'body reset missed early native progress')
 assert(queue(run):indexOf(run.originalTail)~=-1 and not run.originalTail:isStarted(),'body old reader already ran')
 local generation=queue(run).toolkitOperationGeneration or 0;local token=current.toolkitQueueOperation;local oldTail=run.originalTail.toolkitQueueOperation
 run.resetting=true;ISTimedActionQueue.clear(run.player);run.resetting=false;run.reset=true;run.resetAt=getTimestampMs()
 run.resetProof={method='ISTimedActionQueue.clear',progress=progress,beforeGeneration=generation,afterGeneration=queue(run).toolkitOperationGeneration or 0,
  oldTailRemoved=queue(run):indexOf(run.originalTail)==-1}
 assert(run.resetProof.oldTailRemoved,'body native clear retained old reader')
 run.freshTail=read(run);run.resetProof.freshGeneration=queue(run).toolkitOperationGeneration or 0
 local fresh=run.freshTail.toolkitQueueOperation
 run.resetProof.freshIndependent=not run.enabled or type(fresh)=='table'and fresh~=token and fresh~=oldTail
end
function M.finish(run,authority,F)
 M.observe(run);local unchanged=true
 for action,entry in pairs(run.seen)do
  entry.row.methodsUnchanged=true
  for _,name in ipairs(methods)do if action[name]~=entry.methods[name]then unchanged=false;entry.row.methodsUnchanged=false end end
 end
 local row={event='case',id=run.ids.case,status='passed',menu=run.menu,records=run.records,sourceMethodsUnchanged=unchanged,nativeSourceVerified=true,
  localDeferrals=run.localDeferrals,tailProgress=run.tailProgress,tailIndependent=run.tailIndependent,originalTailStarted=run.originalTailStarted,
  reset=run.reset,resetProof=run.resetProof,bodySource=run.ids.bodySource,lateSourceActions=run.lateSourceActions,lateObservedMs=run.resetAt and getTimestampMs()-run.resetAt or 0,
  actualResources=assert(B.verify({player=run.player,root=run.state.root,case=run.ids.case,ids=run.ids,sink=run.state.sink,
   bodySoapMenu=run.state.bodySoapMenu,bodySoapRunning=run.state.bodySoapRunning,removedSoaps=run.state.removedSoaps,
   soapBodyAction=run.bodySoapAction,soapBodyList=run.bodySoapList,soapReserve=run.bodySoapReserve},F))}
 if run.ids.bodySoapTransition then
  row.bodySoapClick=assert(run.bodySoapClick);row.bodySoapActive=assert(run.bodySoapActive)
 end
 for k,v in pairs(authority)do if k~='case'then row[k]=v end end
 active=nil;return row
end
return M
