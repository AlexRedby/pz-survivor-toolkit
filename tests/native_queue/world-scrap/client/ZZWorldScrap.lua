require 'ISUI/ISDisassembleMenu'
require 'PZSurvivorToolkit/ActionQueuePanel'
local F=require 'QueueWorldScrap';local P=require 'QueueEnergyPlacement';local J=require 'QueueHealthEvents';local config=require 'QueueTestSelection';local T=PZSurvivorToolkit
local phase,index,started,done,ready='prepare',1,false,false,false
local ids,state,authority,previous,receipt,placement,placing,proof,evidence,body,tail,quiet,lead
local since=getTimestampMs()
local function raw(n,v)print('[WORLD_SCRAP] '..n..' '..J.encode(v))end
local function q()return ISTimedActionQueue.getTimedActionQueue(getPlayer())end
local function empty()return #q().queue==0 and not getPlayer():hasTimedActions()end
local function request(command)
 local args={case=config.cases[index],placement=placement,proof=proof}
 if isClient()then sendClientCommand('WorldScrapTest',command,args)
 elseif command=='Prepare'then authority=F.prepare(getPlayer(),args.case,placement,proof,previous);previous=nil;ids=authority.ids;raw('PREPARED',ids)
 else receipt=F.verify(authority);if receipt then raw('AUTHORITY',receipt)end end
end
Events.OnServerCommand.Add(function(m,command,args)
 if m~='WorldScrapTest'or done then return end
 if command=='Failed'then print('[QUEUE_TEST] FAIL world-scrap '..tostring(args.error));done=true
 elseif command=='Prepared'then ids=args elseif command=='Verified'then receipt=args end
end)
local function dispatchMenu()
 local p=getPlayer();local object=assert(F.object(ids));local context=ISContextMenu.get(p:getPlayerNum(),40,40)
 ISDisassembleMenu.createMenu({object},context,p)
 local menu,option
 local function search(m)
  for _,o in ipairs(m.options)do if o.onSelect==ISDisassembleMenu.disassemble and o.param1 and o.param1.object==object then assert(not option);menu,option=m,o end
   if o.subOption then local sub=m:getSubMenu(o.subOption);if sub then search(sub)end end
  end
 end
 search(context);assert(option and not option.notAvailable,'stock context disassemble unavailable')
 evidence.menu=true
 phase='running';since=getTimestampMs()
 option.onSelect(option.target,option.param1,option.param2,option.param3,option.param4);context:hideAndChildren()
 for _,a in ipairs(q().queue)do evidence.actions[#evidence.actions+1]={type=a.Type,duration=a.maxTime,itemId=a.item and a.item:getID()or false};if a.Type=='ISMoveablesAction'and a.mode=='scrap'then assert(not body);body=a end end
 if ids.case=='held-success'then
  local deferred;for _,a in ipairs(q().queue)do if T.ActionQueueWorld.isCommand(a)then assert(not deferred);deferred=a end end
  assert(deferred and not body,'held selection did not defer behind reader');evidence.deferred=true
 else assert(body and body.object==object,'exact native scrap body missing')end
 ISInventoryPaneContextMenu.readItem(assert(F.find(p,ids.tailId)),p:getPlayerNum())
 for _,a in ipairs(q().queue)do if a.Type=='ISReadABook'and a.item:getID()==ids.tailId then tail=a end end
 assert(tail and(not body or tail.toolkitQueueOperation~=body.toolkitQueueOperation),'independent native tail missing')
 evidence.independentTail=true;raw('PRODUCER',{case=ids.case,actions=evidence.actions})
end
local function produce()
 local actor=getPlayer();for _,id in ipairs({ids.tailId,ids.leadId})do local book=assert(F.find(actor,id));actor:setAlreadyReadPages(book:getFullType(),book:getNumberOfPages()-1);book:setAlreadyReadPages(book:getNumberOfPages()-1)end
 evidence={case=ids.case,menu=false,noP4=true,bodyProgress=false,tailProgress=false,canceled=false,complete=false,actions={},boundaries={}}
 if ids.case~='held-success'then dispatchMenu();return end
 local p=getPlayer();ISInventoryPaneContextMenu.readItem(assert(F.find(p,ids.leadId)),p:getPlayerNum())
 for _,a in ipairs(q().queue)do if a.Type=='ISReadABook'and a.item:getID()==ids.leadId then lead=a end end
 assert(lead,'native leading reader missing');phase='leading';since=getTimestampMs()
end
assert(T.ActionQueueLifecycle.registerObserver('world-scrap-test',{
 begin=function(a,b)return true end,
 finish=function(a,b,ok)
  if phase=='running'and a==body then evidence.boundaries[#evidence.boundaries+1]={phase=b,succeeded=ok==true};if b=='complete'and ok then evidence.complete=true end end
 end
}))
require('QueuePreflight').onGameStart(Events,function()started=true;since=getTimestampMs()end)
Events.OnTick.Add(function()
 if not started or done then return end
 local ok,e=pcall(function()
  local p=getPlayer();if not p then return end
  if not ready then
   if isClient()~=(config.kind=='mp')or isClient()and(p:getOnlineID()<0 or p:getUsername()~='client1')then return end
   assert(not P4TidyUpMeister and not getActivatedMods():contains('P4TidyUpMeister'),'P4 must be absent');assert(not p:isTimedActionInstant(),'native durations required')
   PZAPI.ModOptions:getOptions('PZSurvivorToolkit'):getOption('ActionQueue'):setValue(true)
   p:setGodMod(true);p:setGhostMode(true);p:setAutoDrink(false);getCore():setOptionAutoDrink(false);getCore():setOptionPauseOnFocusloss(false)
   if SurvivalGuide and SurvivalGuide.instance then SurvivalGuide.instance:setVisible(false)end;ready=true
  end
  assert(getTimestampMs()-since<180000,'phase timeout '..phase)
  if phase=='prepare'then
   assert(empty());placement=placement or P.choose(p);placing=placing or P.beginCentered(p,placement);proof=P.poll(placing);if not proof then return end
   phase='prepared';since=getTimestampMs();request('Prepare')
  elseif phase=='prepared'and ids then state=state or F.resolve(p,ids);if state then produce()end
  elseif phase=='leading'then
   if q().current==lead and lead.action and lead:isStarted()and lead:getJobDelta()>0 then evidence.leadProgress=true;dispatchMenu()end
  elseif phase=='running'then
   if not body then for _,a in ipairs(q().queue)do if a.Type=='ISMoveablesAction'and a.mode=='scrap'then body=a;assert(body.object==F.object(ids),'deferred target differs');evidence.expanded=true end end end
   if q().current==body and body.action and body:isStarted()and body:getJobDelta()>0 then
    evidence.bodyProgress=true;evidence.duration=body.maxTime
    if ids.case=='active-cancel'and not evidence.canceled then
     local delta=body:getJobDelta();assert(delta<1 and F.object(ids)==body.object,'cancel after commit')
     local accepted,reason=T.ActionQueue.cancelOperation(q(),body);assert(accepted,'active cancel rejected '..tostring(reason));evidence.canceled=true;evidence.cancelDelta=delta
     local found=false;for _,a in ipairs(q().queue)do if a==tail then found=true end end;assert(found,'cancel removed tail')
    end
   end
   if q().current==tail and tail.action and tail:isStarted()and tail:getJobDelta()>0 then evidence.tailProgress=true end
   if not empty()then quiet=nil;return end;quiet=quiet or getTimestampMs();if getTimestampMs()-quiet<1200 then return end
   assert(evidence.bodyProgress and evidence.tailProgress,'native body/tail progress missing')
   evidence.after=F.snapshot(state);raw('IDLE',{case=ids.case,snapshot=evidence.after,boundaries=evidence.boundaries})
   phase='receipt';since=getTimestampMs();request('Verify')
  elseif phase=='receipt'then
   if not isClient()and not receipt then request('Verify')end
   if not receipt then return end;local final=F.verify(state);if not final then return end
   local copy={};for k,v in pairs(receipt)do if k~='authority'then copy[k]=v end end
   final.authority=nil;assert(F.same(final,copy),'authority and client differ')
   evidence.after=final;evidence.authority=receipt;raw('EVIDENCE',evidence)
   if not isClient()then previous=authority end
   index=index+1;if not config.cases[index]then raw('COMPLETE',{cases=config.cases});done=true;return end
   ids,state,authority,receipt,placement,placing,proof,evidence,body,tail,quiet,lead=nil,nil,nil,nil,nil,nil,nil,nil,nil,nil,nil
   phase='prepare';since=getTimestampMs()
  end
 end)
 if not ok then done=true;print('[QUEUE_TEST] FAIL world-scrap client '..tostring(e));raw('FAILED',{phase=phase,error=tostring(e),evidence=evidence or false,snapshot=state and F.snapshot(state)or false})end
end)
