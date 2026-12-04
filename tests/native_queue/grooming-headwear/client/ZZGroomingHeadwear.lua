require 'PZSurvivorToolkit/ActionQueuePanel'
require 'XpSystem/ISUI/ISCharacterScreen'
require 'ISUI/ISInventoryPaneContextMenu'
require 'TimedActions/ISCutHair'
require 'TimedActions/ISDyeHair'
local F=require 'QueueGroomingHeadwear';local P=require 'QueueEnergyPlacement';local J=require 'QueueHealthEvents';local config=require 'QueueTestSelection'
local Proof=require 'PZSurvivorToolkit/SourceProof';local Preflight=require 'QueuePreflight';local T=PZSurvivorToolkit
local phase,index,since,started,done='prepare',1,getTimestampMs(),false,false
local ids,state,authority,previous,receipt,placement,placing,proof,evidence,body,tail,quiet,ack,choice
local methods={};for _,class in ipairs({ISCutHair,ISDyeHair})do local rows={}
 for _,name in ipairs({'new','getDuration','isValid','start','stop','update','perform','complete','forceStop'})do rows[name]=class[name]end
 methods[class]=rows
end
Events.OnPreUIDraw.Add(function()
 if isIngameState()then return end
 local main=MainScreen and MainScreen.instance;local panel=main and main.charCreationMain
 if not panel or not panel.genderCombo or not main.desc or not main.avatar then return end
 if panel.genderCombo.selected~=2 or main.desc:isFemale()then
  assert(Proof.closure(panel.onGenderSelected,'CharacterCreationMain.lua'));panel.genderCombo.selected=2;panel:onGenderSelected(panel.genderCombo)
 end
end)
local function raw(name,value)print('[GROOMING_HEADWEAR] '..name..' '..J.encode(value))end
local function q()return ISTimedActionQueue.getTimedActionQueue(getPlayer())end
local function empty()return #q().queue==0 and not getPlayer():hasTimedActions()and getPlayer():getCharacterActions():isEmpty()end
local function request(command)
 local args={case=config.cases[index],placement=placement,proof=proof}
 if isClient()then sendClientCommand('GroomingHeadwearTest',command,args)
 elseif command=='Prepare'then authority=F.prepare(getPlayer(),args.case,placement,proof,previous);previous=nil;ids=authority.ids;raw('PREPARED',ids)
 else receipt=F.verify(authority);if receipt then raw('AUTHORITY',receipt)end end
end
Events.OnServerCommand.Add(function(module,command,args)
 if module=='PZSurvivorToolkitActions' and command=='State' and evidence and evidence.ack then
  local record=evidence.ack;local p=getPlayer()
  if p and args.player==p:getOnlineID() and args.kind==record.kind and args.transaction==record.transaction
   and args.token==record.token and (args.state=='canceled' or args.state=='completed' or args.state=='rejected') then
   -- A native queue clear can retire the local receipt lease before the
   -- server's matching terminal arrives. The fixture still seals that packet.
   assert(record.state=='started' or record.state==args.state,'conflicting native terminal')
   record.state=args.state
  end
  return
 end
 if module~='GroomingHeadwearTest'or done then return end
 if command=='Failed'then print('[QUEUE_TEST] FAIL grooming-headwear '..tostring(args.error));done=true
 elseif command=='Prepared'then ids=args elseif command=='Verified'then receipt=args end
end)
local function intact()
 local class=ids.operation=='haircut'and ISCutHair or ISDyeHair;local source=ids.operation=='haircut'and'ISCutHair.lua'or'ISDyeHair.lua'
 assert(getmetatable(body)==class,'native grooming class replaced')
 for name,callback in pairs(methods[class])do
  assert(body[name]==callback and class[name]==callback,'native grooming method replaced '..name)
  assert(Proof.closure(callback,name=='forceStop'and'ISBaseTimedAction.lua'or source),'native grooming source differs '..name)
 end
 for _,name in ipairs({'onStartFunc','onCancelFunc','onCompleteFunc','onFailFunc','additionalTest','additionalContext'})do assert(not body[name],'injected native grooming callback '..name)end
end
local function submit()
 local p=getPlayer();local kind=ids.operation=='haircut'and'ISCutHair'or'ISDyeHair'
 T.ActionQueueOperations.run(function()
  if ids.operation=='haircut'then ISCharacterScreen.onCutHair(p,ids.targetStyle,300)
  else ISInventoryPaneContextMenu.onDyeHair(assert(F.find(p,ids.items.dye.id)),p,ids.operation=='dye-beard')end
 end)
 for _,action in ipairs(q().queue)do
  if action.Type==kind then assert(not body,'duplicate native grooming body');body=action end
 end
 assert(body and not body.action,'actual native producer body absent or already allocated');intact()
 assert(body.maxTime==(ids.operation=='haircut'and 300 or 120),'native grooming duration changed at admission')
 assert(ids.operation~='haircut'or body.item==F.find(p,ids.items.scissors.id),'native menu selected foreign scissors')
 evidence.body={type=body.Type,admittedDuration=body.maxTime,sourceBound=true,boundaries={},progress=false}
 evidence.producer=ids.operation=='haircut'and'ISCharacterScreen.onCutHair'or'ISInventoryPaneContextMenu.onDyeHair'
 evidence.before=F.snapshot(state);raw('PRODUCER',{case=ids.case,producer=evidence.producer,snapshot=evidence.before})
end
local function reader()
 local p=getPlayer();local book=assert(F.find(p,ids.items.book.id))
 ISInventoryPaneContextMenu.readItem(book,p:getPlayerNum())
 for _,action in ipairs(q().queue)do if action.Type=='ISReadABook'and action.item==book then assert(not tail,'duplicate independent reader');tail=action end end
 assert(tail and not(body.toolkitQueueOperation and body.toolkitQueueOperation==tail.toolkitQueueOperation),'reader missing or joined grooming operation')
 evidence.independentTail=true
end
local function laterWear()
 local p=getPlayer();local item=assert(F.find(p,ids.items.new.id))
 ISInventoryPaneContextMenu.wearItem(item,p:getPlayerNum())
 for _,action in ipairs(q().queue)do if action.Type=='ISWearClothing'and action.item==item then assert(not choice,'duplicate explicit wear');choice=action end end
 assert(choice and not choice.action and q():indexOf(choice)>q():indexOf(body),'later native wear is not pending after body')
 evidence.intent={producer='ISInventoryPaneContextMenu.wearItem',itemId=item:getID(),location=ids.location,delta=body:getJobDelta(),pending=true,snapshot=F.snapshot(state)}
 raw('INTENT',{case=ids.case,intent=evidence.intent});reader()
end
assert(T.ActionQueueLifecycle.registerObserver('grooming-headwear-test',{
 begin=function()return true end,
 finish=function(action,boundary,ok)
  if not evidence then return end
  if action==body then evidence.body.boundaries[#evidence.body.boundaries+1]={phase=boundary,succeeded=ok==true}end
  if action.Type=='ISWearClothing'and action.item and action.item:getID()==ids.items.old.id and evidence.intent then evidence.unwantedReturn=true end
 end,
}))
Preflight.onGameStart(Events,function()started=true;since=getTimestampMs()end)
Preflight.onTick(Events,function()
 if not started or done then return end
 local ok,error=pcall(function()
  local p=getPlayer();if not p then return end
  assert(getTimestampMs()-since<180000,'phase timeout '..phase)
  if phase=='prepare'then
   if isClient()~=(config.kind=='mp')or isClient()and(p:getOnlineID()<0 or p:getUsername()~='client1')then return end
   assert(not P4TidyUpMeister and not getActivatedMods():contains('P4TidyUpMeister'),'P4 must be absent')
   assert(not p:isTimedActionInstant()and not getDebug(),'ordinary native grooming durations required')
   p:setGodMod(true);p:setGhostMode(true);p:setAutoDrink(false);getCore():setOptionAutoDrink(false);getCore():setOptionPauseOnFocusloss(false)
   if SurvivalGuide and SurvivalGuide.instance then SurvivalGuide.instance:setVisible(false)end
   assert(empty());placement=placement or P.choose(p);placing=placing or P.beginCentered(p,placement);proof=P.poll(placing);if not proof then return end
   phase='prepared';since=getTimestampMs();request('Prepare')
  elseif phase=='prepared'and ids then
   if not state then
    local actual
    state,actual=F.resolve(p,ids)
    if not state then
     if actual and not quiet and getTimestampMs()-since>3000 then
      raw('SETUP_ACTUAL',{case=ids.case,actual=actual});quiet=getTimestampMs()
     end
     return
    end
    quiet=nil
   end
   PZAPI.ModOptions:getOptions('PZSurvivorToolkit'):getOption('ActionQueue'):setValue(true)
   local book=assert(F.find(p,ids.items.book.id));p:setAlreadyReadPages(book:getFullType(),book:getAlreadyReadPages());p:setPerkLevelDebug(Perks.Mechanics,0)
   evidence={case=ids.case,noP4=true,editor=T.Settings.actionQueue()==true,clientPlacement=proof,body={},tailProgress=false,independentTail=false,unwantedReturn=false}
   phase='running';since=getTimestampMs();submit()
  elseif phase=='running'then
   intact()
   if evidence.intent and F.snapshot(state).oldWorn then evidence.unwantedReturn=true end
   if isClient()and not ack and q().current==body then ack=T.ActionQueueAcknowledgements.capture(body)
    if ack then assert(ack.state=='started','native Host capture was not started');evidence.ack={kind=ack.kind,transaction=ack.transaction,token=ack.token,state='started'}end
   end
   if ack then
    local outcome=T.ActionQueueAcknowledgements.observe(body,ack)
    if outcome and outcome~='started' then evidence.ack.state=outcome end
   end
   if q().current==body and body.action and body:isStarted()and body:getJobDelta()>0 then
    local row=evidence.body;local actual=assert(F.snapshot(state))
    assert(not actual.oldWorn and not actual.newWorn,'native producer did not remove exact headwear before body')
    assert(p:getCharacterActions():contains(body.action),'progressed body lacks its real Java action')
    if not row.progress then
     row.progress=true;row.delta=body:getJobDelta();row.snapshot=actual;row.nativePresent=true
     row.effectiveDuration=body.maxTime;row.nativeDuration=body:adjustMaxTime(row.admittedDuration)
     row.nativeRef=tostring(body.action)
    end
    if not evidence.control and(not isClient()or ack)then
     evidence.control=true
     if ids.outcome=='stop'then
      evidence.stop={source=body.Type..'.forceStop',delta=body:getJobDelta(),nativeRef=tostring(body.action),snapshot=actual,current=q().current==body,nativePresent=true}
      assert(evidence.stop.delta<1);body:forceStop();raw('STOP',{case=ids.case,control=evidence.stop})
     elseif ids.outcome=='conflict'then laterWear()
     else reader()end
    end
   end
   if choice and q().current==choice and choice.action and choice:isStarted()and choice:getJobDelta()>0 then evidence.choiceProgress=true end
   if tail and q().current==tail and tail.action and tail:isStarted()and tail:getJobDelta()>0 then evidence.tailProgress=true end
   if not empty()then quiet=nil;return end;quiet=quiet or getTimestampMs();if getTimestampMs()-quiet<1200 then return end
   assert(evidence.body.progress and evidence.control,'grooming never progressed')
   if ids.outcome=='stop'and not tail then
    evidence.stoppedIdle=F.snapshot(state);assert(not evidence.stoppedIdle.oldWorn and not evidence.stoppedIdle.newWorn,'forced stop returned headwear')
    evidence.stopDequeued=true;reader();quiet=nil;return
   end
   assert(evidence.tailProgress,'independent reader did not progress')
   if ack then assert(evidence.ack.state==(ids.outcome=='stop'and'canceled'or'completed'),'native Host terminal outcome differs')end
   raw('IDLE',{case=ids.case,snapshot=F.snapshot(state)});phase='receipt';since=getTimestampMs();request('Verify')
  elseif phase=='receipt'then
   if not isClient()and not receipt then request('Verify')end;if not receipt then return end
   local final=F.verify(state);if not final then return end;local copy={};for k,v in pairs(receipt)do if k~='authority'then copy[k]=v end end;final.authority=nil
   if not F.same(final,copy)then assert(getTimestampMs()-since<5000,'final headwear authority/client snapshot differs');return end
   evidence.after=final;evidence.authority=receipt;raw('EVIDENCE',evidence);if not isClient()then previous=authority end
   index=index+1;if not config.cases[index]then raw('COMPLETE',{cases=config.cases});done=true;return end
   ids,state,authority,receipt,placement,placing,proof,evidence,body,tail,quiet,ack,choice=nil,nil,nil,nil,nil,nil,nil,nil,nil,nil,nil,nil,nil
   phase='prepare';since=getTimestampMs()
  end
 end)
 if not ok then done=true;print('[QUEUE_TEST] FAIL grooming-headwear '..tostring(error));raw('FAILED',{phase=phase,error=tostring(error),evidence=evidence or false,snapshot=state and F.snapshot(state)or false})end
end)
