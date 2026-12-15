require 'ISUI/ISWorldObjectContextMenu'
require 'TimedActions/ISRemoveBush'
require 'PZSurvivorToolkit/ActionQueuePanel'
local F=require 'QueueBushRestoration';local P=require 'QueueEnergyPlacement';local J=require 'QueueHealthEvents';local config=require 'QueueTestSelection';local T=PZSurvivorToolkit
local phase,index,since,started,done='prepare',1,getTimestampMs(),false,false
local ids,state,authority,previous,receipt,placement,placing,proof,evidence,tail,quiet,second
local bodies={}
local function raw(name,value)print('[BUSH_RESTORATION] '..name..' '..J.encode(value))end
local function q()return ISTimedActionQueue.getTimedActionQueue(getPlayer())end
local function empty()return #q().queue==0 and not getPlayer():hasTimedActions()end
local function request(command)
 local args={case=config.cases[index],placement=placement,proof=proof}
 if isClient()then sendClientCommand('BushRestorationTest',command,args)
 elseif command=='Prepare'then authority=F.prepare(getPlayer(),args.case,placement,proof,previous);previous=nil;ids=authority.ids;raw('PREPARED',ids)
 else receipt=F.verify(authority);if receipt then raw('AUTHORITY',receipt)end end
end
Events.OnServerCommand.Add(function(module,command,args)
 if module~='BushRestorationTest'or done then return end
 if command=='Failed'then print('[QUEUE_TEST] FAIL bush-restoration '..tostring(args.error));done=true
 elseif command=='Prepared'then ids=args elseif command=='Verified'then receipt=args end
end)
local function scan()
 for _,action in ipairs(q().queue)do if action.Type=='ISRemoveBush'then
  for n,target in ipairs(ids.targets)do if action.square==F.square(target)then
   assert(not bodies[n]or bodies[n]==action,'duplicate native bush action');bodies[n]=action
   if not evidence.bodies[n]then evidence.bodies[n]={target=n,duration=action.maxTime,progress=false,boundaries={}}end
  end end
 end end
end
local function submit(n)
 local target=ids.targets[n];assert(F.object(target),'native producer target absent')
 ISWorldObjectContextMenu.doRemovePlant(getPlayer(),F.square(target),false);scan();if n==1 then assert(bodies[n],'actual doRemovePlant omitted first native bush body')end
 evidence.producers[#evidence.producers+1]={target=n,source='ISWorldObjectContextMenu.doRemovePlant',deferred=bodies[n]==nil}
end
local function reader()
 ISInventoryPaneContextMenu.readItem(assert(F.find(getPlayer(),ids.bookId)),getPlayer():getPlayerNum())
 for _,action in ipairs(q().queue)do if action.Type=='ISReadABook'and action.item:getID()==ids.bookId then tail=action end end
 assert(tail,'native independent reader absent')
 local body=bodies[1];assert(not(body.toolkitQueueOperation and tail.toolkitQueueOperation and body.toolkitQueueOperation==tail.toolkitQueueOperation),'reader joined bush operation')
 evidence.independentTail=true
end
assert(T.ActionQueueLifecycle.registerObserver('bush-restoration-test',{
 begin=function()return true end,
 finish=function(action,boundary,ok)
  if phase~='running'then return end
  for n,body in pairs(bodies)do if body==action then local row=evidence.bodies[n];row.boundaries[#row.boundaries+1]={phase=boundary,succeeded=ok==true};if boundary=='complete'and ok then row.complete=true end end end
 end,
}))
require('QueuePreflight').onGameStart(Events,function()started=true;since=getTimestampMs()end)
require('QueuePreflight').onTick(Events,function()
 if not started or done then return end
 local ok,error=pcall(function()
  local p=getPlayer();if not p then return end
  assert(getTimestampMs()-since<180000,'phase timeout '..phase)
  if phase=='prepare'then
   if isClient()~=(config.kind=='mp')or isClient()and(p:getOnlineID()<0 or p:getUsername()~='client1')then return end
   assert(not P4TidyUpMeister and not getActivatedMods():contains('P4TidyUpMeister'),'P4 must be absent');assert(not p:isTimedActionInstant(),'native durations required')
   p:setGodMod(true);p:setGhostMode(true);p:setAutoDrink(false);getCore():setOptionAutoDrink(false);getCore():setOptionPauseOnFocusloss(false)
   if SurvivalGuide and SurvivalGuide.instance then SurvivalGuide.instance:setVisible(false)end
   assert(empty());placement=placement or P.choose(p);placing=placing or P.beginCentered(p,placement);proof=P.poll(placing);if not proof then return end
   phase='prepared';since=getTimestampMs();request('Prepare')
  elseif phase=='prepared'and ids then
   state=state or F.resolve(p,ids);if not state then return end
   PZAPI.ModOptions:getOptions('PZSurvivorToolkit'):getOption('ActionQueue'):setValue(ids.editor)
   local book=assert(F.find(p,ids.bookId));book:setAlreadyReadPages(book:getNumberOfPages()-1);p:setAlreadyReadPages(book:getFullType(),book:getNumberOfPages()-1)
   evidence={case=ids.case,editor=T.Settings.actionQueue()==true,noP4=true,bodies={},producers={},tailProgress=false,independentTail=false}
   phase='running';since=getTimestampMs();submit(1);if not ids.series then reader()end;raw('PRODUCER',{case=ids.case,producers=evidence.producers})
  elseif phase=='running'then
   scan()
   for n,body in pairs(bodies)do if q().current==body and body.action and body:isStarted()and body:getJobDelta()>0 then
    local row=evidence.bodies[n];local weapon=body.weapon;assert(weapon and weapon:getID()==ids.toolId and p:getPrimaryHandItem()==weapon,'native body used a different cutting tool')
    assert(p:getSecondaryHandItem()and p:getSecondaryHandItem():getID()==ids.oldSecondaryId,'bush producer changed unrelated secondary hand')
    row.progress=true;row.weaponId=weapon:getID();row.condition=weapon:getCondition();row.duration=body.maxTime
    if n==1 and ids.series and not second then
     second=true;evidence.seriesIssuedAfterProgress=body:getJobDelta();submit(2);assert(q().current==body,'second actual producer interrupted the first body');reader();raw('SERIES',{case=ids.case,producers=evidence.producers})
    end
   end end
   if tail and q().current==tail and tail.action and tail:isStarted()and tail:getJobDelta()>0 then evidence.tailProgress=true end
   if not empty()then quiet=nil;return end;quiet=quiet or getTimestampMs();if getTimestampMs()-quiet<1200 then return end
   for n=1,#ids.targets do assert(evidence.bodies[n]and evidence.bodies[n].progress,'native bush progress missing')end
   assert(evidence.tailProgress,'independent reader progress missing');raw('IDLE',{case=ids.case,snapshot=F.snapshot(state),bodies=evidence.bodies});phase='receipt';since=getTimestampMs();request('Verify')
  elseif phase=='receipt'then
   if not isClient()and not receipt then request('Verify')end;if not receipt then return end
   local final=F.verify(state);if not final then return end;local copy={};for k,v in pairs(receipt)do if k~='authority'then copy[k]=v end end;final.authority=nil
   if not F.same(final,copy)then assert(getTimestampMs()-since<5000,'final authority/client snapshot differs');return end
   evidence.after=final;evidence.authority=receipt;raw('EVIDENCE',evidence);if not isClient()then previous=authority end
   index=index+1;if not config.cases[index]then raw('COMPLETE',{cases=config.cases});done=true;return end
   ids,state,authority,receipt,placement,placing,proof,evidence,tail,quiet,second=nil,nil,nil,nil,nil,nil,nil,nil,nil,nil,nil;bodies={};phase='prepare';since=getTimestampMs()
  end
 end)
 if not ok then done=true;print('[QUEUE_TEST] FAIL bush-restoration '..tostring(error));raw('FAILED',{phase=phase,error=tostring(error),evidence=evidence or false,snapshot=state and F.snapshot(state)or false})end
end)
