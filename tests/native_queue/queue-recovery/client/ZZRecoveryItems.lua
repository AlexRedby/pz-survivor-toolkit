local config = require 'QueueTestSelection'
local Fixture = require 'QueueRecoveryItems'
local case = config.cases[1]
if not Fixture.isItemCase(case) then return end
local craft=case=='untouched-handcraft'
local InventoryMenu=Fixture.inventoryMenu(case) and require 'QueueRecoveryInventoryMenu' or nil
local expected=craft and {'active','craft','tail'} or {'active','food','drink','tail'}
local loss=Fixture.inventoryLoss(case)
local expectedRecovery=loss and {'active','tail'} or expected

require 'TimedActions/ISEatFoodAction'
require 'TimedActions/ISDrinkFluidAction'
require 'TimedActions/ISReadABook'
require 'Entity/TimedActions/ISHandcraftAction'
local Placement = require 'QueueEnergyPlacement'
local JSON = require 'QueueHealthEvents'
local Recovery = PZSurvivorToolkit.ActionQueueRecovery
local native = config.mode=='native'
local started,ready,done,phase=false,false,false,'prepare'
local since,placing,placed,authority,ids,state,baseline,verified,quiet
local original,restored,seen,order,stale,startProgress={},{},{},{},{},nil
local recovery,menuBinding,menuReceipt,ownerCleanup
local recoveryCrafts=0
local freshBinding,freshReceipt,freshStarts
local lifecycle=PZSurvivorToolkit.ActionQueueLifecycle

local function raw(name,value)
 print('[QUEUE_RECOVERY] '..name..' '..JSON.encode(value))
end

local function emit(row)
 row.suite,row.kind,row.mode,row.actor='queue-recovery',config.kind,config.mode,'client1'
 JSON.emit(row)
end

local function fail(reason)
 if done then return end
 emit({event='case',id=case,status='failed',phase=phase,reason=tostring(reason),ids=ids,order=order,
   recovery=recovery,localSnapshot=state and Fixture.snapshot(state) or false})
 print('[QUEUE_TEST] FAIL queue-recovery '..tostring(reason))
 done=true
end

local function queue()
 return ISTimedActionQueue.getTimedActionQueue(getPlayer())
end

local function idle()
 return #queue().queue==0 and not getPlayer():hasTimedActions()
end

local function request(command)
 if isClient() then
  sendClientCommand('QueueRecoveryTest',command,{case=case,placement=placed.target,clientPlacement=placed})
 elseif command=='Prepare' then
  authority=Fixture.prepare(getPlayer(),case,config.mode,placed.target,placed)
  ids=authority.ids
  raw('PREPARED',ids)
 elseif command=='Baseline' then
  baseline=assert(Fixture.baseline(authority),'native cancellation changed an untouched item')
  raw('BASELINE',baseline)
 else
  verified=assert(Fixture.verify(authority))
  raw('VERIFIED',verified)
 end
end

Events.OnServerCommand.Add(function(module,command,args)
 if done or module~='QueueRecoveryTest' then return end
 if command=='Failed' then fail(args.error) end
 if args.case~=case then return end
 if command=='Prepared' then ids=args
 elseif command=='Baselined' then baseline=args
 elseif command=='Verified' then
  if Fixture.observedDrink then state.drinkDebit=args.drinkDebit;verified=args.snapshot
  else verified=args end
 end
end)

local types = {active='ISEatFoodAction', food='ISEatFoodAction', drink='ISDrinkFluidAction', tail='ISReadABook', craft='ISHandcraftAction'}

local function actionItem(action)
 if action.Type=='ISHandcraftAction' and action.manualInputs then
  local recipe=action.craftRecipe
  local index=recipe:getIndexForIO(recipe:getInputs():get(0))
  local selected=action.manualInputs[index]
  return selected and selected:get(0)
 end
 return action.item
end

local function identify(action)
 if not action then return end
 local item=actionItem(action)
 if not item then return end
 local id=item:getID()
 for name,spec in pairs(ids.items) do
  if id==spec.id and action.Type==types[name] then return name end
 end
end

local function admission(name,action,result)
 local old=assert(original[name])
 assert(name~='active' and not restored[name],'started body replayed or untouched body added twice')
 assert(result and result:indexOf(action)>0 and action~=old and action.toolkitQueueOperation
     and action.toolkitQueueOperation~=old.toolkitQueueOperation,'restored native body retained original action/operation')
 assert(name=='tail' or name=='craft' or action.percentage==Fixture.portion,'restored portion changed')
 restored[name]=action
end

-- The menu checks the installed queue entry point. Leave it intact and
-- inspect each command's insertion boundary below, including empty expansion.
if not InventoryMenu then
 local add=ISTimedActionQueue.add
 ISTimedActionQueue.add=function(action)
  local name=state and action.character==getPlayer() and phase=='restore' and identify(action)
  local result=add(action)
  if name then admission(name,action,result) end
  return result
 end
end

local function progress()
 local action=queue().current
 local name=identify(action)
 if not name or seen[action] or not action:isStarted() or action:getJobDelta()<=0 then return end
 assert(phase=='active' and name=='active' or phase=='restore' and restored[name]==action,
     'an original untouched body started outside Restore')
 seen[action]=true
 order[#order+1]={name=name,id=actionItem(action):getID(),type=action.Type,
     portion=action.percentage or false,duration=action.maxTime,progress=true}
end

local function enqueue(player)
 local root=player:getInventory()
 for _,name in ipairs(expected) do
  local item=assert(root:getItemById(ids.items[name].id))
  local class=_G[types[name]]
  local action
  if name=='craft' and InventoryMenu then
   action,menuBinding,menuReceipt=InventoryMenu.open(player,queue(),item,original.active,not native)
  elseif name=='craft' then
   local recipe=assert(getScriptManager():getCraftRecipe('CraftSheetRope'))
   local index=recipe:getIndexForIO(recipe:getInputs():get(0))
   local containers,materials=ArrayList.new(),ArrayList.new()
   containers:add(root);materials:add(item)
   action=class:new(player,recipe,containers,nil,nil,{[index]=materials},nil,nil,1,0)
  elseif name=='tail' then action=class:new(player,item)
  else action=class:new(player,item,Fixture.portion) end
  if name~='craft' or not InventoryMenu then assert(ISTimedActionQueue.add(action)) end
  original[name]=action
 end
 if InventoryMenu then
  local q,bounds=queue(),PZSurvivorToolkit.ActionQueueOperations.bounds
  for index,name in ipairs(expected) do
   local first,last=bounds(q,original[name])
   assert(q.queue[index]==original[name] and first==index and last==index,'menu row or reader shares a group')
  end
  menuReceipt.independentTail=true
  raw('MENU_PENDING',menuReceipt)
 end
 phase='active'
end

local function loseSheet(boundary)
 local receipt,localLoss=Fixture.loseSheet(state,boundary,authority)
 raw('CLIENT_SHEET_LOST',receipt)
 if isClient() then sendClientCommand('QueueRecoveryTest','LoseSheet',{case=case,boundary=boundary})
 else raw('AUTHORITY_SHEET_LOST',assert(localLoss)) end
end

if InventoryMenu then
 assert(lifecycle.registerObserver('fixture-inventory-handcraft-recovery',{
  started=function(command)
   if phase~='restore' or command.character~=getPlayer() then return end
   if command.Type=='ISHandcraftAction' then
    freshStarts=(freshStarts or 0)+1
    return
   end
   local deferred=command.toolkitQueueCommand
   if not deferred then return end
   local kind=deferred.snapshot.kind
   if kind~='inventory-handcraft' and kind~='read' then return end
   local finish=command.endAddingActions
   -- Observe just this deferred command after expansion and before its native
   -- completion advances the queue. Restore the instance method immediately.
   command.endAddingActions=function(action)
    command.endAddingActions=nil
    local ok,reason=pcall(function()
     local q=queue()
     assert(action==command and q.current==command and q.queue[1]==command,'wrong expansion owner')
     if kind=='inventory-handcraft' and loss=='before-rebind' then
      assert(command._numAddedActions==0 and not restored.craft and #q.queue==2 and #deferred.args==1,
       'missing material still allocated a fresh craft body')
      return
     end
     local name=kind=='read' and 'tail' or 'craft'
     local body=q.queue[2]
     assert(command._numAddedActions==1 and identify(body)==name and body.character==getPlayer()
       and body.toolkitQueueOperation==command.toolkitQueueOperation,'unexpected command expansion')
     admission(name,body,q)
     if name=='tail' then return end
     recoveryCrafts=recoveryCrafts+1
     local sheet=assert(command.character:getInventory():getItemById(ids.items.craft.id))
     assert(not freshBinding and recoveryCrafts==1,'inventory craft recovery repeated')
     freshBinding,freshReceipt=InventoryMenu.rebound(q,command,menuBinding,body,sheet)
     raw('MENU_REBOUND',freshReceipt)
     if loss=='before-allocation' then loseSheet(loss) end
    end)
    if not ok then fail(reason) end
    return finish(action)
   end
  end,
 }))
end

local function recover(player)
 local before=assert(Fixture.baseline(state))
 if not Fixture.same(before,baseline) then return end
 if native then
  assert(not Recovery.info(player) and not Recovery.preview(player),'queue-off saved recovery history')
  recovery={available=false,restored=false,historyAbsent=true}
 else
  local info=assert(Recovery.info(player),'empty recovery history after cancellation')
  local preview=assert(Recovery.preview(player))
  assert(info.count==#expected-1 and info.skipped==1 and info.reason=='started_operation' and preview.available,
      'untouched item remainder unavailable '..JSON.encode(preview))
  assert(Fixture.same(before,Fixture.snapshot(state)),'previews mutated item state')
  if loss=='before-rebind' then loseSheet(loss) end
  phase='restore'
  assert(Recovery.restore(player,info.id),'public recovery failed')
  recovery={available=true,restored=true,historyAbsent=not Recovery.info(player),duplicateRejected=not Recovery.restore(player,info.id),
      skipped=info.skipped,count=info.count}
  assert(recovery.historyAbsent and recovery.duplicateRejected,'one-shot recovery snapshot survived')
 end
 phase='restore'
end

local function menuPlacement(value)
 for x=value.x-2,value.x+2 do
  for y=value.y-2,value.y+2 do
   local tile=getCell():getGridSquare(x,y,value.z)
   if not tile or not tile:getFloor() or tile:getRoom() or tile:getObjects():size()~=1
       or tile:isVehicleIntersecting() then return false end
  end
 end
 return true
end

require('QueuePreflight').onGameStart(Events,function()started=true;since=getTimestampMs()end)
require('QueuePreflight').onTick(Events,function()
 if not started or done then return end
 local ok,reason=pcall(function()
  local player=getPlayer()
  if not isIngameState() or not player or not player:getSquare() then return end
  if not ready then
   if isClient()~=(config.kind=='mp') or isClient() and (player:getOnlineID()<0 or player:getUsername()~='client1') then return end
   PZAPI.ModOptions:getOptions('PZSurvivorToolkit'):getOption('ActionQueue'):setValue(not native)
   assert(PZSurvivorToolkit.Settings.actionQueue()==not native and not player:isTimedActionInstant())
   player:setGodMod(true);player:setGhostMode(true);player:setAutoDrink(false)
   getCore():setOptionAutoDrink(false);getCore():setOptionPauseOnFocusloss(false)
   if SurvivalGuide and SurvivalGuide.instance then SurvivalGuide.instance:setVisible(false) end
   ready=true
   emit({event='setup',cases=config.cases,queueEnabled=not native,nativeDurations=true})
  end
  assert(getTimestampMs()-since<155000,'consumable recovery timed out during '..phase)
  if phase=='prepare' then
   assert(idle())
   placing=placing or Placement.begin(player,Placement.choose(player,InventoryMenu and menuPlacement or nil))
   placed=Placement.poll(placing)
   if not placed then return end
   raw('CLIENT_PLACEMENT',{case=case,proof=placed})
   phase='prepared'
   request('Prepare')
  elseif phase=='prepared' and ids then
   state=Fixture.resolve(player,ids)
   if not state or player:tooDarkToRead() then return end
   player:getStats():set(CharacterStat.HUNGER,.8);player:getStats():set(CharacterStat.THIRST,.8)
   player:getBodyDamage():setHealthFromFoodTimer(0);player:getMoodles():Update()
   enqueue(player)
  elseif phase=='active' then
   progress()
   local active=original.active
   if queue().current~=active or not seen[active] or active:getJobDelta()<.2 then return end
   assert(#queue().queue==#expected,'original queue lost a waiting body')
   for i=2,#expected do assert(not original[expected[i]].action,'waiting body received a Java action') end
   stale=assert(active.action);startProgress=active:getJobDelta()
   assert(startProgress<.9,'active food left the audited stop window')
   ISTimedActionQueue.clear(player)
   assert(#queue().queue==0,'native clear left a waiting action')
   if InventoryMenu then
    ownerCleanup=InventoryMenu.cleaned(menuBinding,queue())
    raw('MENU_OWNER_CLEANED',ownerCleanup)
   end
   phase='draining'
  elseif phase=='draining' then
   if not idle() or player:getCharacterActions():contains(stale) or player:isPlayerMoving() then return end
   quiet=quiet or getTimestampMs()
   if getTimestampMs()-quiet<1000 then return end
   phase='baseline';quiet=nil
   request('Baseline')
  elseif phase=='baseline' and baseline then recover(player)
  elseif phase=='restore' then
   progress()
   if not idle() then quiet=nil;return end
   if not Fixture.observedDrink and not Fixture.verify(state) then return end
   quiet=quiet or getTimestampMs()
   if getTimestampMs()-quiet<1000 then return end
   phase='verify'
   request('Verify')
  elseif phase=='verify' and verified then
   local observed=Fixture.verify(state)
   if not observed and Fixture.observedDrink then return end
   assert(observed,'final recovery snapshot differs')
   assert(Fixture.same(observed,verified),'client and authority final consumption differ')
   assert(#order==(native and 1 or #expectedRecovery),'wrong number of native action starts')
   for i,row in ipairs(order) do assert(row.name==expectedRecovery[i],'native start order differs') end
   local menu
   if InventoryMenu then
    assert(Fixture.same(ownerCleanup,InventoryMenu.cleaned(menuBinding,queue())),'original owner returned during recovery')
    local shouldRebind=not native and loss~='before-rebind'
    local shouldStart=shouldRebind and not loss
    assert(recoveryCrafts==(shouldRebind and 1 or 0) and (freshStarts or 0)==(shouldStart and 1 or 0),
     'unexpected native inventory craft entry or allocation count')
    local fresh
    if shouldRebind then
     fresh=InventoryMenu.finished(assert(freshBinding),queue(),player,shouldStart,freshStarts==1)
     raw('MENU_FRESH_CLEANED',fresh)
    end
    menu={pending=menuReceipt,cleanup=ownerCleanup,recoveryCrafts=recoveryCrafts,rebound=freshReceipt or false,
     freshCleanup=fresh or false,loss=state.loss or false}
   end
   emit({event='case',id=case,status='passed',ids=ids,clientPlacement=placed,baseline=state.baseline,
       client=observed,server=verified,order=order,recovery=recovery,inventoryMenu=menu,drinkDebit=state.drinkDebit,
       cancellation={nativeProgress=startProgress,drained=not player:getCharacterActions():contains(stale),
           entrypoint='ISTimedActionQueue.clear'},queueIdle=idle()})
   emit({event='complete',cases=config.cases,performed=1,failed=0,skipped=0})
   raw('COMPLETE',{cases=config.cases})
   done=true
  end
 end)
 if not ok then fail(reason) end
end)
