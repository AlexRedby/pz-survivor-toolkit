local selectedEquipEdit=require 'QueueTestSelection'
if selectedEquipEdit.options and selectedEquipEdit.options.unload_missing_pending==true then
 require('QueueMagazineMissing').client(selectedEquipEdit);return
end
if selectedEquipEdit.cases[1]=='equip-edit'then require 'QueueEquipEditClient';return end
require 'PZSurvivorToolkit/ActionQueuePanel'
require 'PZSurvivorToolkit/BulkFirearms'
require 'ISUI/ISInventoryPaneContextMenu'
require 'TimedActions/ISUnloadBulletsFromMagazine'
require 'TimedActions/ISUnloadBulletsFromFirearm'
require 'TimedActions/ISEquipWeaponAction'
local Proof=require 'PZSurvivorToolkit/SourceProof'
local F=require 'QueueMagazineUnload'
local P=require 'QueueEnergyPlacement'
local JSON=require 'QueueHealthEvents'
local config=require 'QueueTestSelection'
local native=config.mode=='native'
local callbacks={};for _,name in ipairs({'isValid','start','update','isLocal','updateLoadingTime','initVars','serverStop','serverStart','getDuration','complete','animEvent','stop','perform','new'})do callbacks[name]=ISUnloadBulletsFromMagazine[name]end
local callbackClasses={ISUnloadBulletsFromMagazine=callbacks}
for _,class in ipairs({ISUnloadBulletsFromFirearm,ISEquipWeaponAction})do
 local methods={};for key in pairs(callbacks)do methods[key]=class[key]end;callbackClasses[class.Type]=methods
end
local phase,index='prepare',1
local state,authority,previous,ids,receipt,placement,arrival,proof,quiet
local started,ready,done=false,false,false
local previousRestoration
local tracks,commands,calls,preparations,bindings={}, {}, {}, {}, {}
local edits={cancelled=false,reordered=false,untouched=true}
local pendingBefore,pendingAfter,pendingOrder
local function inputName(name)return F.repeatInput[name]or name end
assert(PZSurvivorToolkit.ActionQueueLifecycle.registerObserver('magazine-unload-native-boundaries',F.lifecycleObserver(function()return tracks end,callbackClasses,bindings)))
local function now()return getTimestampMs()end
local since,waiting=now(),now();local waits={}
local function case()return config.cases[index]end
local function queue()return ISTimedActionQueue.getTimedActionQueue(getPlayer())end
local function empty()return #queue().queue==0 and not getPlayer():hasTimedActions()end
local function raw(event,value)print('[MAGAZINE_UNLOAD] '..event..' '..JSON.encode(value))end
local function emit(value)value.suite='magazine-unload';value.actor='client1';value.kind=config.kind;value.mode=config.mode;JSON.emit(value)end
local function diagnostic(reason,force)
 if not ids or not getPlayer()or not force and(waits[phase]or now()-waiting<2000)then return end
 waits[phase]=true;local ok,value=pcall(F.snapshot,{player=getPlayer(),ids=ids,items={}})
 raw(force and'FAILED_STATE'or'PREPARED_WAIT',{phase=phase,reason=reason,state=ok and value or tostring(value)})
end
local function fail(error)
 if done then return end;done=true;diagnostic(tostring(error),true)
 print('[QUEUE_TEST] FAIL magazine-unload '..tostring(error));emit({event='case',id=case(),status='failed',phase=phase,reason=tostring(error)})
end
local function request(command)
 local args={case=case()};if command=='Prepare'then args.placement=placement;args.clientPlacement=proof end
 if isClient()then sendClientCommand('MagazineUnloadTest',command,args);return end
 if command=='Prepare'then authority=F.prepare(getPlayer(),case(),config.mode,placement,proof,previous);previous=nil;ids=authority.ids;raw('PREPARED',ids)
 else receipt=assert(F.verify(authority));raw('VERIFIED',receipt)end
end
Events.OnServerCommand.Add(function(module,command,args)
 if done or module~='MagazineUnloadTest'then return end
 if command=='Failed'then fail(args.error)
 elseif args and args.case==case()then if command=='Prepared'then ids=args elseif command=='Verified'then receipt=args end end
end)
-- Compare the pure hand assignment with the same post-equip grip required by
-- the lifecycle verifier. This is a test probe, not an unload precondition.
local function checkGrip(player,action)
 local item=action.item
 local row={item=item,handWeapon=instanceof(item,'HandWeapon'),requiresBoth=item:isRequiresEquippedBothHands(),
  handgun=item:getSwingAnim()=='Handgun'}
 local resource=assert(PZSurvivorToolkit.ActionQueueHands.equipResource(player,{primary=false,secondary=false},
  row,action.twoHands and 'both'or 'primary'),'unsupported native shotgun assignment')
 local probe={domain='hands',key=player,facts={},requires={{field='primary',equal=item},{field='secondary',equal=item}},effects={}}
 local function step(key,data)
  return{action=key,edit={version=1,complete=true,capacity='unchanged',resources={data}}}
 end
 return step(action,resource),step(probe,probe)
end
-- Inspect both native constructors in one pass so mixed selections use the
-- same public producer call and preserve the original order of the rows.
local function producer(names,grips)
 local player=getPlayer();local add=ISTimedActionQueue.add;local emitted,rows={},{};local preparation
 local owned=case()=='bulk'
 for i,name in ipairs(names)do
  local source=inputName(name);local item=assert(state.items[source])
  local spec=ids.firearms[source]or ids.magazines[source]
  local expected=source=='front'and name~='front'and pendingBefore.magazines.front.loaded or spec.loaded
  assert(expected>0 and item:getCurrentAmmoCount()==expected and not player:isEquipped(item),'selection must still be loaded and unheld')
  rows[i]=item
 end
 ISTimedActionQueue.add=function(action)
  local equip=action.Type=='ISEquipWeaponAction'
  local position=#emitted+1
  local name=assert(names[position],'unexpected extra preparation or unload')
  local gun=ids.firearms[inputName(name)]~=nil
  local item=equip and action.item or action.gun or action.magazine
  assert(item==rows[position]and item:getContainer()==player:getInventory(),'producer retargeted or reordered an input')
  assert(gun and(equip or action.Type=='ISUnloadBulletsFromFirearm')or not gun and action.Type=='ISUnloadBulletsFromMagazine','unexpected producer action')
  local guard=F.ownStartGuard(action)
  if owned then
   assert(type(guard)=='function'and Proof.closure(guard,'BulkFirearms.lua'),'owned guard source differs')
   if equip then assert(Proof.closure(action.start,'BulkFirearms.lua'),'owned equip start source differs')
   else
    local bound,id
    if gun then bound,id=PZSurvivorToolkit.BulkFirearms.firearmUnloadBinding(action,preparation)
    else bound,id=PZSurvivorToolkit.BulkFirearms.magazineUnloadBinding(action,guard)end
    assert(action.toolkitIndependentBulk and bound and id==item:getID(),'unbound bulk unload')
   end
  else assert(not guard and not action.toolkitIndependentBulk,'direct action has owned guard')end
  bindings[action]={}
  for key,callback in pairs(callbackClasses[action.Type])do
   assert(equip and owned and key=='start'or action[key]==callback and _G[action.Type][key]==callback,'native callback changed '..key)
   bindings[action][key]=action[key]
  end
  if guard then bindings[action].isValidStart=guard end
  local row={name=equip and'equip-'..name or name,type=action.Type,item=item:getID(),duration=action.maxTime,
   callbacksUntouched=true,ownedBulkGuard=owned,lifecycle={}}
  if equip then
   assert(not preparation and action.maxTime==50 and action.maxTimeInit==50 and action.primary and action.twoHands,'native equip shape differs')
   preparation=action
   if not F.redundant[name]then
    local step,probe=checkGrip(player,action)
    grips[#grips+1]=step;grips[#grips+1]=probe
   end
   row.preparation=true;row.target=name;row.primary=action.primary;row.twoHands=action.twoHands;row.constructorHands=F.hands(player)
   preparations[#preparations+1]=row
  else
   if gun then
    assert(preparation and preparation.item==item,'missing matching preparation')
    assert(PZSurvivorToolkit.ActionQueueFirearms.looseAmmoOutput(item)=='Base.ShotgunShells','shotgun output differs')
    preparation=nil
   else assert(not preparation,'magazine interrupted a pending preparation')end
   assert(action.maxTime==-1 and action.ammoCountStart==nil,'native unload constructor differs')
   row.producer=owned and'BulkFirearms.unloadEntries + queueUnload'or gun and'native ISInventoryPaneContextMenu.onUnloadBulletsFromFirearm'
    or'native ISInventoryPaneContextMenu.onUnloadBulletsFromMagazine'
   row.constructorAmmo=item:getCurrentAmmoCount();row.constructorStartUnset=true;row.started=false;row.progress=false;row.partialCounts={}
   commands[#commands+1]=row;emitted[#emitted+1]=action
  end
  tracks[action]=row;return add(action)
 end
 local ok,error=pcall(function()
  if owned then
   local entries=PZSurvivorToolkit.BulkFirearms.unloadEntries(player,rows)
   assert(#entries==#names,'public bulk selection changed')
   for i,entry in ipairs(entries)do
    local kind=ids.firearms[inputName(names[i])]and'gun'or'magazine'
    assert(entry.item==rows[i]and entry.kind==kind,'public bulk entry differs')
   end
   assert(PZSurvivorToolkit.BulkFirearms.queueUnload(player,entries)==#names,'public bulk queue count differs')
   calls[#calls+1]={names=names,entries=#entries,queued=#emitted}
  else
   for i,item in ipairs(rows)do
    local before=#emitted
    if ids.firearms[inputName(names[i])]then ISInventoryPaneContextMenu.onUnloadBulletsFromFirearm(player,item)
    else ISInventoryPaneContextMenu.onUnloadBulletsFromMagazine(player,item)end
    calls[#calls+1]={names={names[i]},entries=1,queued=#emitted-before}
   end
  end
 end)
 ISTimedActionQueue.add=add;assert(ok,error);assert(#emitted==#names and not preparation,'producer shape differs')
 for i,action in ipairs(emitted)do
  assert(tracks[action].name==names[i],'native unload order differs')
  if owned and not native and action.gun then
   local q=queue()
   local policy=PZSurvivorToolkit.ActionQueuePolicy
   local facts,source=policy.inspect(action)
   assert(facts and source=='toolkit.bulk'and facts.requiredPreparation==q.queue[q:indexOf(action)-1]
    and facts.outputTypes and facts.outputTypes['Base.ShotgunShells']and facts.unknownOutputs and not facts.edit,
    'missing pending bulk firearm dependency '..tostring(source))
   assert(not policy.evaluateCancel(q,action,false).allowed and not policy.evaluateCancel(q,action,true).allowed,
    'pending firearm cancellation can strand the equip')
  end
 end
 return emitted
end
local function observe()
 for action,row in pairs(tracks)do
  if not row.preparation and queue().current==action and action:isStarted()then
   if not row.started then row.started=true;row.startedAt=now()end
   local magazine=getPlayer():getInventory():getItemById(row.item)
   assert(magazine and magazine:getFullType()==(action.gun and'Base.Shotgun'or'Base.9mmClip')and magazine:getContainer()==getPlayer():getInventory(),'active native magazine identity lost')
   local loaded=magazine:getCurrentAmmoCount()
   if loaded>0 and loaded<row.constructorAmmo then
    if action.gun and not row.progress and not native and case()=='bulk'then
     local policy=PZSurvivorToolkit.ActionQueuePolicy
     local facts=assert(policy.inspect(action),'running bulk unload lost its native owner')
     assert(facts.interrupt=='finish-step'and not facts.edit and not facts.outputTypes
      and not policy.stoppable(action),'partial firearm unload acquired replay or stop authority')
    end
    row.progress=true
    if row.partialCounts[#row.partialCounts]~=loaded then row.partialCounts[#row.partialCounts+1]=loaded end
   end
  end
 end
end
require('QueuePreflight').onGameStart(Events,function()started=true;since=now()end)
require('QueuePreflight').onTick(Events,function()
 if not started or done then return end
 local ok,error=pcall(function()
  local player=getPlayer();if not isIngameState()or not player or not player:getSquare()then return end
  if not ready then
   if isClient()~=(config.kind=='mp')or isClient()and(player:getOnlineID()<0 or player:getUsername()~='client1')then return end
   assert(F.noP4(),'P4 is loaded or selected during magazine unload')
   local options=PZAPI.ModOptions:getOptions('PZSurvivorToolkit');options:getOption('ActionQueue'):setValue(not native);options:getOption('BulkUnload'):setValue(true)
   assert(PZSurvivorToolkit.Settings.actionQueue()==not native and PZSurvivorToolkit.Settings.bulkUnload()and not player:isTimedActionInstant())
   local installed=assert(PZSurvivorToolkit.ActionQueueMagazine,'magazine adapter missing').install()
   raw('ADAPTER',{installed=installed,queueEnabled=not native});if not native then assert(installed,'full-pack magazine adapter binding differs')end
   getCore():setOptionPauseOnFocusloss(false);getCore():setOptionAutoDrink(false);player:setGodMod(true);player:setGhostMode(true);player:setAutoDrink(false)
   if SurvivalGuide and SurvivalGuide.instance then SurvivalGuide.instance:setVisible(false)end
   ready=true;since=now();emit({event='setup',cases=config.cases,queueEnabled=not native,nativeDurations=true,adapterInstalled=installed})
  end
  assert(now()-since<120000,'magazine fixture timeout '..phase);observe()
  if phase=='prepare'then
   assert(empty());if not arrival then placement=P.choose(player);arrival=P.beginCentered(player,placement)end
   proof=P.poll(arrival);if not proof then return end
   raw('CLIENT_PLACEMENT',{case=case(),proof=proof});phase='prepared';waiting=now();request('Prepare')
  elseif phase=='prepared'and ids then
   state=F.resolve(player,ids);if not state then diagnostic('exact root inputs/baseline not ready');return end
   -- Exercise the direct native callback without Toolkit's separate automatic
   -- firearm return. Bulk runs with the original character preference.
   if case()=='direct'then
    local data=player:getModData();previousRestoration=data.P4TidyUpMeister;data.P4TidyUpMeister={doNotReequip=true}
   end
   assert(PZSurvivorToolkit.Settings.automaticRestoration(player)==(case()=='bulk'),'unexpected automatic restoration setting')
   state.input=assert(F.baseline(state));state.front=producer({'front'})[1];phase='front'
  elseif phase=='front'and tracks[state.front].progress then
   assert(queue().current==state.front and player:getInventory():getItemById(ids.magazines.front.id):getCurrentAmmoCount()>0,'front unload must still be active')
   pendingBefore=F.snapshot(state)
   producer({'repeat-first'});producer({'repeat-second'})
   local actions=producer({'target','cancelled','tail'})
   if not native then
    assert(PZSurvivorToolkit.ActionQueue.cancelOperation(queue(),actions[2]),'pending magazine cancellation denied')
    tracks[actions[2]].cancelled=true;edits.cancelled=true
    assert(PZSurvivorToolkit.ActionQueue.move(queue(),actions[3],actions[1]),'independent pending magazine reorder denied')
    local first,last
    for i,action in ipairs(queue().queue)do if action==actions[3]then first=i elseif action==actions[1]then last=i end end
    assert(first and last and first<last,'magazine edit did not commit');edits.reordered=true
   end
   local grips={}
   if case()=='bulk'then
    -- A,A and A,magazine,A while all selected inputs are still loaded.
    producer({'gun-a'},grips)
    producer({'gun-again-a','between'},grips)
    producer({'gun-after-mag-a','gun-b'},grips)
   else producer({'gun-a','gun-b'},grips)end
   producer({'gun-repeat-a','gun-repeat-b'},grips)
   assert(PZSurvivorToolkit.ActionQueueEditModel.evaluate(grips).status=='allowed','projected shotgun grip differs')
   producer({'gun-tail'})
   pendingOrder={};for _,action in ipairs(queue().queue)do pendingOrder[#pendingOrder+1]=assert(tracks[action],'untracked pending producer action').name end
   pendingAfter=F.snapshot(state);edits.untouched=F.equal(pendingBefore,pendingAfter)
   assert(edits.untouched,'pending edits changed physical magazine/ammo state')
   if case()=='bulk'and config.options and config.options.unload_rebind then
    state.original=state.items['gun-a'];phase='withdraw';request('Withdraw')
   else phase='running'end
  elseif phase=='withdraw'then
   if not player:getInventory():getItemWithID(ids.firearms['gun-a'].id)then phase='restore';request('Restore')end
  elseif phase=='restore'then
   local id=ids.firearms['gun-a'].id
   local item=player:getInventory():getItemWithID(id)
   if not item then return end
   assert(item~=state.original and not player:isEquipped(item)and item:getCurrentAmmoCount()==ids.firearms['gun-a'].loaded,
    'Host did not replace the queued shotgun')
   local rebound={}
   for _,action in ipairs(queue().queue)do
    local row=tracks[action]
    if row and row.item==id then
     assert(not action.action and #row.lifecycle==0 and (action.gun or action.item)==item,'queued shotgun did not rebind before equip')
     if action.gun then
      local equip=action.toolkitFirearmUnloadGuard.preparation
      assert(not PZSurvivorToolkit.BulkFirearms.firearmUnloadBinding(action,equip),'Host refresh granted edit authority')
     end
     rebound[#rebound+1]=row.name
    end
   end
   raw('REPLICA',{case=case(),phase='Rebound',item=id,queued=rebound})
   phase='running'
  elseif phase=='running'and empty()then
   if not F.verify(state)then quiet=nil;diagnostic('native counts/output conservation not settled');return end
   quiet=quiet or now();if now()-quiet>=1000 then phase='verified';request('Verify')end
  elseif phase=='verified'and receipt then
   local client=assert(F.verify(state))
   for action,row in pairs(tracks)do
    if row.preparation and F.redundant[row.target]then
     assert(not action.action and not action.started and #row.lifecycle==0,'redundant equip entered native execution')
     row.skippedRedundant=true
    end
   end
   local automaticRestoration=PZSurvivorToolkit.Settings.automaticRestoration(player)
   assert(automaticRestoration==(case()=='bulk'),'automatic restoration setting changed during magazine unload')
   for _,row in ipairs(commands)do assert(row.cancelled and not row.started and not row.progress and #row.partialCounts==0
    or not row.cancelled and(row.type=='ISUnloadBulletsFromFirearm'and row.started or inputName(row.name)=='front'and row.name~='front'or row.started and row.progress and #row.partialCounts>0),'native start/partial/cancellation evidence missing')end
   for _,row in ipairs(commands)do
    if not row.cancelled then
     local finished=false
     for _,event in ipairs(row.lifecycle)do
      if event.event=='finish'and event.phase=='perform'and event.succeeded and event.nativeEpisode and event.nativeClass=='LuaTimedActionNew'
       and(not F.repeatInput[row.name]or event.startAmmo==0 and event.loaded==0)then finished=true end
     end
     assert(finished,'native perform/empty-start evidence missing '..row.name)
    end
   end
   emit({event='case',id=case(),status='passed',ids=ids,clientPlacement=proof,input=state.input,client=client,server=receipt,
    noP4=true,automaticRestoration=automaticRestoration,
    commands=commands,preparations=preparations,producerCalls=calls,pendingBefore=pendingBefore,pendingAfter=pendingAfter,pendingOrder=pendingOrder,edit=edits,queueIdle=true,settleMilliseconds=now()-quiet})
   if case()=='direct'then player:getModData().P4TidyUpMeister=previousRestoration;previousRestoration=nil end
   if not isClient()then previous=authority end
   index=index+1
   if not case()then emit({event='complete',cases=config.cases,performed=index-1,failed=0,skipped=0});raw('COMPLETE',{cases=config.cases});done=true;return end
   state,authority,ids,receipt,placement,arrival,proof,quiet=nil,nil,nil,nil,nil,nil,nil,nil
   tracks,commands,calls,preparations={}, {}, {}, {};for action in pairs(bindings)do bindings[action]=nil end;edits={cancelled=false,reordered=false,untouched=true};pendingBefore,pendingAfter=nil,nil
   phase='prepare';since=now();waiting=now();waits={}
  end
 end)
 if not ok then fail(error)end
end)
