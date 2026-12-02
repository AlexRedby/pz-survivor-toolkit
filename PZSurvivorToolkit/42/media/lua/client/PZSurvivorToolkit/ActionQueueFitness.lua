require 'ISUI/ISFitnessUI'
require 'Definitions/FitnessExercises'
require 'TimedActions/ISFitnessAction'
require 'TimedActions/ISWearClothing'
require 'TimedActions/ISWaitWhileGettingUp'
require 'TimedActions/ISInventoryTransferUtil'
local Toolkit=PZSurvivorToolkit
local Fitness={}
Toolkit.ActionQueueFitness=Fitness
local Ops,Definitions=Toolkit.ActionQueueOperations,Toolkit.ActionQueueDefinitions
local Settlement=require 'PZSurvivorToolkit/ActionQueueSettlement'
local borrowedReturns=(require 'PZSurvivorToolkit/ActionQueueRestoration').borrowedReturns
local Proof=require 'PZSurvivorToolkit/SourceProof'
local Equipment=require 'PZSurvivorToolkit/FitnessEquipment'
Equipment.install(ISFitnessUI)
local records,nativeRecords={},{}
local activationEpisodes={}
local nativePanelScope,naturalStopScope
local observeNativeWorkout,discardNativeWorkout
local Lifecycle=Toolkit.ActionQueueLifecycle
local function pack(...) return {n=select("#",...),...} end
local native,classes,exercises={},{},{}
local class=ISFitnessAction
local ui=ISFitnessUI
local click=ui.onClick
local activate=ISInventoryPaneContextMenu.onActivateItem
local activationRequest, captureNativeActivation
local continuationOwner=Toolkit.ActionQueueNativeContinuation
local continuationCallback=continuationOwner and continuationOwner.isCallback
local function approvedContinuation(name,callback)
 return Toolkit.ActionQueueNativeContinuation==continuationOwner and continuationOwner
  and continuationOwner.isCallback==continuationCallback and type(continuationCallback)=='function'
  and continuationCallback(name,callback)==true
end
local cartDropOwner=Toolkit.ActionQueueCarts
local cartDropCallback=cartDropOwner and cartDropOwner.isDropCallback
local cartDropMatch=cartDropOwner and cartDropOwner.isNonCartDrop
local cartUnequipConstructor=cartDropOwner and cartDropOwner.isUnequipConstructor
local cartUnequipMatch=cartDropOwner and cartDropOwner.isNonCartUnequip
local function approvedUnequipConstructor(callback)
 return Toolkit.ActionQueueCarts==cartDropOwner and cartDropOwner
  and cartDropOwner.isUnequipConstructor==cartUnequipConstructor and cartDropOwner.isNonCartUnequip==cartUnequipMatch
  and type(cartUnequipConstructor)=='function' and cartUnequipConstructor(callback)
end
local function approvedUnequip(action)
 return approvedUnequipConstructor(ISUnequipAction.new) and type(cartUnequipMatch)=='function'
  and cartUnequipMatch(action)==true
end
local function approvedDrop(name,callback)
 return Toolkit.ActionQueueCarts==cartDropOwner and cartDropOwner
  and cartDropOwner.isDropCallback==cartDropCallback and cartDropOwner.isNonCartDrop==cartDropMatch
  and type(cartDropCallback)=='function' and cartDropCallback(name,callback)
end
local trusted=Proof.matches('media/lua/shared/TimedActions/ISFitnessAction.lua',1524582630)
 and Proof.matches('media/lua/client/ISUI/ISFitnessUI.lua',219506148)
 and Proof.matches('media/lua/shared/Definitions/FitnessExercises.lua',4259913378)
 and Proof.closure(click,'ISFitnessUI.lua')
 and Proof.closure(activate,'ISInventoryPaneContextMenu.lua')
for name,callback in pairs(class) do
 if type(callback)=='function' then
  native[name]=callback
  if name~='derive' then trusted=trusted and Proof.closure(callback,'ISFitnessAction.lua') end
 end
end
local childSources={ISEquipWeaponAction=2219994563,ISUnequipAction=1444506010,ISWearClothing=762204314,
 ISInventoryTransferAction=3080128616,ISWaitWhileGettingUp=1725489935,ISDropWorldItemAction=2862163534}
local function approvedChange(kind,name)
 local carts=Toolkit.ActionQueueCarts
 if kind=='ISWaitWhileGettingUp' and name=='perform' then
  return approvedContinuation(name,classes[kind].methods[name]) and approvedContinuation(name,ISWaitWhileGettingUp[name])
 end
 if kind=='ISDropWorldItemAction' then
  return approvedDrop(name,classes[kind].methods[name]) and approvedDrop(name,ISDropWorldItemAction[name])
 end
 if kind=='ISInventoryTransferAction' and name=='checkQueueList' then
  local intent=Toolkit.ActionQueueTransfers
  return intent and intent.isQueueObserver(classes[kind].methods[name],ISInventoryTransferAction[name])
 end
 if kind=='ISInventoryTransferAction' and (name=='new' or name=='perform' or name=='transferItem') then
  return carts and carts.isTransferConstructor(classes[kind].methods.new) and carts.isTransferConstructor(ISInventoryTransferAction.new)
 elseif kind=='ISUnequipAction' and (name=='new' or name=='complete') then
  return approvedUnequipConstructor(classes[kind].methods.new) and approvedUnequipConstructor(ISUnequipAction.new)
 end
 return false
end
for _,kind in ipairs({'ISFitnessAction','ISEquipWeaponAction','ISUnequipAction','ISWearClothing','ISInventoryTransferAction','ISWaitWhileGettingUp','ISDropWorldItemAction'}) do
 local owner=_G[kind];local methods={}
 if childSources[kind] then
  trusted=trusted and Proof.matches('media/lua/'..(kind=='ISInventoryTransferAction' and 'client' or 'shared')..'/TimedActions/'..kind..'.lua',childSources[kind])
 end
 for name,callback in pairs(owner) do
  if type(callback)=='function' then
   methods[name]=callback
   -- Transfers already have source-approved Better Containers, P4 and Manifest hooks in Policy.
   if kind~='ISFitnessAction' and kind~='ISInventoryTransferAction' and name~='derive' and not Proof.closure(callback,kind..'.lua') then
    local approved=kind=='ISUnequipAction' and (name=='new' or name=='complete') and approvedUnequipConstructor(owner.new)
     or kind=='ISDropWorldItemAction' and approvedDrop(name,callback)
     or kind=='ISWaitWhileGettingUp' and approvedContinuation(name,callback)
    trusted=trusted and approved==true
   end
  end
 end
 for _,name in ipairs({'new','isValid','isValidStart','waitToStart','start','update','stop','perform','complete','forceCancel','forceStop'}) do methods[name]=owner[name] end
 classes[kind]={owner=owner,methods=methods}
end
for kind,data in pairs(FitnessExercises.exercisesType) do
 local copy={};for key,value in pairs(data) do copy[key]=value end
 exercises[kind]={data=data,fields=copy}
end
local function enabled() return Toolkit.Settings.actionQueue() end
local function now() return getGameTime():getCalender():getTimeInMillis() end
local function workoutClock()
 local time=getGameTime();local hour=time:getTimeOfDay()
 -- Match native world age, retaining double precision even in old saves.
 return (time:getNightsSurvived()*24+(hour>=7 and hour-7 or hour+17))*3600000
end
-- SyncClock replaces timeOfDay on clients. Earn duration from the native
-- frame delta instead: IsoWorld increments frameNo before character updates.
-- A start/confirmation anchors the current frame; it never earns that frame.
local function startClock(record)
 record.elapsedMS=0;record.clockStartMS=workoutClock()
 record.clockWorld=getWorld();record.clockFrame=record.clockWorld:getFrameNo()
end
local function advanceClock(record)
 if record.stopRequested then return end
 local world=getWorld();local frame=world:getFrameNo()
 if world~=record.clockWorld then record.clockWorld=world;record.clockFrame=frame;return end
 if frame==record.clockFrame then return end
 record.clockFrame=frame
 local delta=getGameTime():getGameWorldSecondsSinceLastUpdate()*1000
 if delta>=0 and delta<math.huge then record.elapsedMS=record.elapsedMS+delta end
end
local function identity(item)
 if not item then return false end
 return {id=item:getID(),kind=item:getFullType(),active=item:canBeActivated() and item:isActivated() or false}
end
local function same(item,ref) return item and ref and item:getID()==ref.id and item:getFullType()==ref.kind end
local function find(container,ref)
 if not ref then return end
 local items=container:getItems()
 for i=0,items:size()-1 do
  local item=items:get(i)
  if same(item,ref) then return item end
  if instanceof(item,'InventoryContainer') then local found=find(item:getInventory(),ref);if found then return found end end
 end
end
local function first(container,kind)
 local items=container:getItems()
 for i=0,items:size()-1 do
  local item=items:get(i)
  if item:getFullType()==kind then return item end
  if instanceof(item,'InventoryContainer') then local found=first(item:getInventory(),kind);if found then return found end end
 end
end
local function root(player,ref)
 local item=find(player:getInventory(),ref)
 return item and item:getContainer()==player:getInventory() and item or nil
end
local function unchanged()
 if continuationOwner and not approvedContinuation('perform',ISWaitWhileGettingUp.perform) then return false end
 if (not Proof.closure(ISUnequipAction.new,'ISUnequipAction.lua') or not Proof.closure(ISUnequipAction.complete,'ISUnequipAction.lua'))
  and not approvedUnequipConstructor(ISUnequipAction.new) then return false end
 for _,name in ipairs({'new','isValid','complete'}) do
  if not Proof.closure(ISDropWorldItemAction[name],'ISDropWorldItemAction.lua')
   and not approvedDrop(name,ISDropWorldItemAction[name]) then return false end
 end
 if not trusted or ISFitnessAction~=class or ISFitnessUI~=ui or ui.onClick~=Fitness.onClick
  or ISInventoryPaneContextMenu.onActivateItem~=(activationRequest or activate) then return false end
 for kind,snapshot in pairs(classes) do
  if _G[kind]~=snapshot.owner then return false end
  for name,callback in pairs(snapshot.methods) do
   if snapshot.owner[name]~=callback and not approvedChange(kind,name) then return false end
  end
 end
 for kind,entry in pairs(exercises) do
  if FitnessExercises.exercisesType[kind]~=entry.data then return false end
  for key,value in pairs(entry.fields) do if entry.data[key]~=value then return false end end
  for key in pairs(entry.data) do if entry.fields[key]==nil then return false end end
 end
 return true
end
local function validNative(action)
 local record=nativeRecords[action]
 if not record or enabled() or not unchanged() or action.character~=record.saved.player
  or getmetatable(action)~=class or action.Type~=class.Type or action.exercise~=record.saved.exercise
  or action.timeToExe~=record.saved.minutes or action.exeData~=record.saved.data
  or action.exeDataType~=record.saved.exercise or action.fitness~=action.character:getFitness()
  or action.fitnessUI~=record.panel or action.onStartFunc or action.onCancelFunc or action.onCompleteFunc then return end
 for name,callback in pairs(classes.ISFitnessAction.methods) do if action[name]~=callback then return end end
 return record
end
local function nativeCanEnd(player)
 return not player:isDead() and not player:isAsleep() and not player:getVehicle()
  and not player:isClimbing() and not player:isAiming() and not player:isSittingOnFurniture()
  and not player:isPlayerMoving() and not player:pressedMovement(true) and not player:pressedMovement(false)
  and not player:pressedCancelAction()
end

local function validRecord(action)
 local record=records[action]
 if not record or action.character~=record.saved.player or not unchanged()
  or action.toolkitFitnessExercise~=record.saved.exercise or action.toolkitFitnessMinutes~=record.saved.minutes
  or action.toolkitFitnessStage~=record.stage then return end
 if action.Type=='ISQueueActionsAction' then
  if not Ops.isCommand(action) then return end
 elseif not classes[action.Type] or getmetatable(action)~=classes[action.Type].owner then return
 else
  local bulk=Toolkit.BulkActions
  local guarded=action.Type=='ISInventoryTransferAction' and bulk and bulk.isGuardedTransfer
   and bulk.isGuardedTransfer(action,classes[action.Type].methods.stop)
  for name,callback in pairs(classes[action.Type].methods) do
   if action[name]~=callback and not (name=='stop' and guarded) and (action[name]~=classes[action.Type].owner[name]
    or not approvedChange(action.Type,name)) then return end
  end
  if action.onStartFunc or action.onCancelFunc or action.retriggerLastAction or action.onFailFunc or action.additionalTest
   or action.onCompleteFunc and not (guarded and action.onCompleteFunc==action.toolkitQueueSafeOnComplete) then return end
  if action.Type=='ISUnequipAction' and (not Proof.closure(ISUnequipAction.new,'ISUnequipAction.lua')
   or not Proof.closure(ISUnequipAction.complete,'ISUnequipAction.lua')) and not approvedUnequip(action) then return end
  if action.Type=='ISDropWorldItemAction' and not Proof.closure(ISDropWorldItemAction.new,'ISDropWorldItemAction.lua')
   and (not cartDropMatch or not cartDropMatch(action)) then return end
  if record.item and not same(action.item,record.item) then return end
  if action.Type=='ISInventoryTransferAction' and not Toolkit.ActionQueuePolicy.matchesNative(action) then return end
  if action.Type=='ISFitnessAction' and (action.exercise~=record.saved.exercise or action.timeToExe~=record.saved.minutes
   or action.exeData~=record.saved.data or action.exeDataType~=record.saved.exercise) then return end
 end
 return record
end
function Fitness.isManaged(action) return validRecord(action)~=nil end
-- The inventory menu toggles immediately, outside the timed-action queue. Only
-- observe original hand items of a still-queued, source-owned Fitness episode;
-- native unequip/equip, depletion and our correction do not express user intent.
activationRequest=function(item,playerIndex,...)
 local player=getSpecificPlayer(playerIndex)
 local saved=player and activationEpisodes[player]
 local nativeRequest=captureNativeActivation and captureNativeActivation(player,item)
 local ref
 if saved and saved.before then
  -- Cheap no-episode / unrelated-item path. Native Kahlua does not collect weak
  -- keys, so this actor slot has explicit cleanup/menu/queue-pruning retirement.
  for _,candidate in pairs(saved.before.hands) do
   if candidate and same(item,candidate) then ref=candidate;break end
  end
 end
 if not ref and not nativeRequest then return activate(item,playerIndex,...) end
 local function current()
  local anchor=saved and saved.activationAnchor
  local record=anchor and records[anchor]
  local queue=player and ISTimedActionQueue.queues[player]
  return activationEpisodes[player]==saved and ref and unchanged()
   and root(player,ref)==item and item:canBeActivated() and record and record.saved==saved
   and validRecord(anchor) and queue and Ops.bounds(queue,anchor)
 end
 local observe=ref and current()
 local result=pack(activate(item,playerIndex,...))
 if nativeRequest then nativeRequest() end
 if observe and current() then
  saved.activationRequests=saved.activationRequests or {}
  saved.activationRequests[ref.id]=item:isActivated()
 end
 return unpack(result,1,result.n)
end
ISInventoryPaneContextMenu.onActivateItem=activationRequest
captureNativeActivation=Equipment.bindActivationCallback(activate,activationRequest)
local function tag(action,saved,stage)
 action.toolkitFitnessExercise,action.toolkitFitnessMinutes,action.toolkitFitnessStage=saved.exercise,saved.minutes,stage
 records[action]={saved=saved,stage=stage,item=action.item and identity(action.item)}
 return action
end
local function add(action,saved,stage)
 local queue=ISTimedActionQueue.queues[saved.player]
 local parent=queue and queue.current
 ISTimedActionQueue.add(tag(action,saved,stage))
 Settlement.track(action,stage=='preparation' and 'prepare' or stage=='cleanup' and 'cleanup' or 'body')
 if stage=='cleanup' and parent then Settlement.inheritCleanup(action,parent) end
 if action.Type=='ISEquipWeaponAction' then
  records[action].equipment={queue=ISTimedActionQueue.queues[saved.player],token=action.toolkitQueueOperation,
   primary=action.primary,twoHands=action.twoHands}
 end
 return action
end
local function command(player,callback,saved,stage)
 return tag(Ops.command(player,callback,saved),saved,stage)
end
local function available(player)
 return not player:isDead() and not player:getVehicle() and not player:isClimbing()
  and player:getMoodles():getMoodleLevel(MoodleType.ENDURANCE)<=ISFitnessUI.enduranceLevelThreshold
  and player:getMoodles():getMoodleLevel(MoodleType.HEAVY_LOAD)<=2
  and player:getMoodles():getMoodleLevel(MoodleType.PAIN)<=3
end
local function equipmentReady(saved)
 local player=saved.player
 if saved.item then
  local item=root(player,saved.item)
  if not item or not player:isHandItem(item) then return false end
  if saved.data.prop=='twohands' and (player:getPrimaryHandItem()~=item or player:getSecondaryHandItem()~=item) then return false end
 elseif player:getPrimaryHandItem() or player:getSecondaryHandItem() then return false end
 return true
end
local function startExercise(player,saved)
 if not enabled() or not unchanged() or saved.unavailable or not available(player) or not equipmentReady(saved)
  or not Equipment.stowed(player,saved.storage or {}) then return end
 local action=class:new(player,saved.exercise,saved.minutes,saved.data,saved.exercise)
 saved.action=action
 add(action,saved,'exercise')
 records[action].fitnessState=action.fitness:getCurrentExe()
end
local function allowAutomaticCleanup(player,saved)
 if saved.finished and Toolkit.Settings.personalRestoration(player) then return true end
 if activationEpisodes[player]==saved then activationEpisodes[player]=nil end
 return false
end
local function activation(player,saved)
 if not unchanged() then return end
 if not allowAutomaticCleanup(player,saved) then return end
 local seen={}
 for _,ref in pairs(saved.restoreHands or {}) do
  local item=root(player,ref)
  if item and not seen[item] and item:canBeActivated() then
   seen[item]=true
   local requested=saved.activationRequests and saved.activationRequests[ref.id]
   local active=ref.active
   if requested~=nil then active=requested end
   if item:isActivated()~=active then activate(item,player:getPlayerNum()) end
  end
 end
 if activationEpisodes[player]==saved then activationEpisodes[player]=nil end
end
-- A captured preparation is intent until its exact native effect earns the handle.
local function preparation(action,saved,kind,storage)
 add(action,saved,'preparation')
 if storage then records[action].storage=storage end
 local ref=identity(action.item)
 local mode={primary=action.primary,twoHands=action.twoHands,source=action.srcContainer,destination=action.destContainer,
  square=action.sq,x=action.xoffset,y=action.yoffset,z=action.zoffset,rotation=action.rotation,
  place=action.isPlaceItem,multiple=action.isMultiple}
 local entry={kind=kind,ref=ref,storage=storage}
 entry.handle=Settlement.observePreparation(action,{
  guard=function(value)
   return validRecord(value)~=nil and same(value.item,ref) and value.primary==mode.primary
    and value.twoHands==mode.twoHands and value.srcContainer==mode.source and value.destContainer==mode.destination
    and value.sq==mode.square and value.xoffset==mode.x and value.yoffset==mode.y and value.zoffset==mode.z
    and value.rotation==mode.rotation and value.isPlaceItem==mode.place and value.isMultiple==mode.multiple
  end,
  capture=function(value)
   local player=value.character;local item=root(player,ref)
   if kind=='pickup' then
    item=find(player:getInventory(),ref)
    return item and item:getContainer()==mode.source and {source=mode.source} or nil
   end
   if not item then return end
   if kind=='drop' then
    return player:getCurrentSquare()==mode.square and {square=mode.square} or nil
   end
   if kind=='unequip' then
    local before={primary=player:getPrimaryHandItem()==item,secondary=player:getSecondaryHandItem()==item,
     worn=player:getWornItems():contains(item)}
    local expectedPrimary=saved.before.hands.primary and same(item,saved.before.hands.primary) or false
    local expectedSecondary=saved.before.hands.secondary and same(item,saved.before.hands.secondary) or false
    local expectedWorn=false
    for _,bag in ipairs(saved.before.bags) do if same(item,bag) then expectedWorn=true end end
    if before.primary~=expectedPrimary or before.secondary~=expectedSecondary or before.worn~=expectedWorn then return end
    return (before.primary or before.secondary or before.worn) and before or nil
   end
   if mode.twoHands and player:getPrimaryHandItem()==item and player:getSecondaryHandItem()==item
    or not mode.twoHands and (mode.primary and player:getPrimaryHandItem() or player:getSecondaryHandItem())==item then return end
   if player:getPrimaryHandItem() or player:getSecondaryHandItem() then return end
   return {primary=mode.primary,twoHands=mode.twoHands}
  end,
  observed=function(value,before)
   local player=value.character;local item=root(player,ref)
   if kind=='drop' then
    return not item and Equipment.placed(ref,before.square)~=nil
   end
   if not item then return false end
   if kind=='pickup' then return item:getContainer()==mode.destination end
   if kind=='unequip' then
    return (not before.primary or player:getPrimaryHandItem()~=item)
     and (not before.secondary or player:getSecondaryHandItem()~=item)
     and (not before.worn or not player:getWornItems():contains(item))
   end
   return mode.twoHands and player:getPrimaryHandItem()==item and player:getSecondaryHandItem()==item
    or not mode.twoHands and (mode.primary and player:getPrimaryHandItem() or player:getSecondaryHandItem())==item
  end,
 })
 saved.preparations[#saved.preparations+1]=entry
 if entry.handle then saved.handles[#saved.handles+1]=entry.handle end
 return entry
end
local function restore(player,saved)
 if not saved.before or saved.restored or not unchanged() or player:isDead() then return end
 saved.restored=true
 if not allowAutomaticCleanup(player,saved) then return end
 local hands,bags,prop={}, {}, false
 for _,entry in ipairs(saved.preparations) do
  if Settlement.earned(entry.handle) then
   if entry.kind=='unequip' then
    for slot,ref in pairs(saved.before.hands) do if ref and entry.ref.id==ref.id and entry.ref.kind==ref.kind then hands[slot]=ref end end
    for _,ref in ipairs(saved.before.bags) do if entry.ref.id==ref.id and entry.ref.kind==ref.kind then bags[#bags+1]=ref end end
   elseif entry.kind=='equip' then prop=true end
  end
 end
 saved.restoreHands=hands
 local primary,secondary=root(player,hands.primary),root(player,hands.secondary)
 if prop then
  local item=root(player,saved.item)
  if item and player:isHandItem(item) and (item~=primary and item~=secondary
   or player:getPrimaryHandItem()==item and not primary or player:getSecondaryHandItem()==item and not secondary) then
   add(ISUnequipAction:new(player,item,50),saved,'cleanup')
  end
 end
 if primary then add(ISEquipWeaponAction:new(player,primary,50,true,primary==secondary),saved,'cleanup') end
 if secondary and secondary~=primary then add(ISEquipWeaponAction:new(player,secondary,50,false,false),saved,'cleanup') end
 for _,ref in ipairs(bags) do
  local item=root(player,ref)
  local wear=item and Equipment.rewear(player,item,ref)
  if wear then add(wear,saved,'cleanup') end
 end
 -- Native re-equipping may autoactivate an originally off item.
 if primary or secondary then saved.activationAnchor=add(command(player,activation,saved,'cleanup'),saved,'cleanup')
 elseif activationEpisodes[player]==saved then activationEpisodes[player]=nil end
 local borrowed={}
 for _,entry in ipairs(saved.preparations) do
  if entry.kind=='pickup' and Settlement.earned(entry.handle) then borrowed[#borrowed+1]=entry.handle end
 end
 borrowedReturns(borrowed,function(action)
  tag(action,saved,'cleanup');Settlement.track(action,'cleanup')
 end)
end
local function cleanup(player,saved)
 if not saved.before or saved.cleanupQueued or not unchanged() or player:isDead() then return end
 saved.cleanupQueued=true
 if not allowAutomaticCleanup(player,saved) then return end
 local storage={}
 for _,entry in ipairs(saved.preparations) do
  if entry.kind=='drop' and Settlement.earned(entry.handle) then storage[#storage+1]=entry.storage end
 end
 local parent=ISTimedActionQueue.queues[player].current
 Equipment.pickups(player,storage,function(action,ref)
  tag(action,saved,'cleanup');records[action].storage=ref
  action.toolkitQueueOperation=parent.toolkitQueueOperation
  -- Bind the earned native pickup before enqueue; unsupported cleanup may not
  -- run without its authoritative continuation gate.
  if Settlement.observeCleanupTransfer(action,parent) then ISTimedActionQueue.add(action) end
 end)
 add(command(player,restore,saved,'cleanup'),saved,'cleanup')
end
local function prepare(player,saved)
 if not enabled() or not unchanged() or not available(player) then return end
 local item=saved.item and find(player:getInventory(),saved.item)
 if saved.item and not item then return end
 local primary,secondary=player:getPrimaryHandItem(),player:getSecondaryHandItem()
 if primary and primary:isForceDropHeavyItem() or secondary and secondary:isForceDropHeavyItem() then return end
 saved.storage=Equipment.capture(player)
 local drops=Equipment.drops(player,saved.storage)
 if not drops then return end
 for _,drop in ipairs(drops) do
  if not Proof.closure(ISDropWorldItemAction.new,'ISDropWorldItemAction.lua')
   and (not cartDropMatch or not cartDropMatch(drop)) then return end
 end
 if player:isSitting() then add(ISWaitWhileGettingUp:new(player),saved,'preparation') end
 saved.before={hands={primary=identity(primary),secondary=identity(secondary)},bags={}}
 if primary and primary:canBeActivated() or secondary and secondary:canBeActivated() then activationEpisodes[player]=saved end
 saved.preparations,saved.handles={},{}
 if item and item:getContainer()~=player:getInventory() then
  -- Fetch the prop before removing its carrier's weight reduction or grounding it.
  preparation(ISInventoryTransferUtil.newInventoryTransferAction(player,item,item:getContainer(),player:getInventory()),saved,'pickup')
 end
 local seen={}
 local function unequip(value)
  if value and not seen[value] then seen[value]=true;preparation(ISUnequipAction:new(player,value,50),saved,'unequip') end
 end
 unequip(primary);unequip(secondary)
 local worn=player:getWornItems()
 for i=0,worn:size()-1 do
  local value=worn:get(i):getItem()
  if instanceof(value,'InventoryContainer') then
   local ref=identity(value);ref.slot=worn:get(i):getLocation()
   saved.before.bags[#saved.before.bags+1]=ref;unequip(value)
  end
 end
 for i,drop in ipairs(drops) do preparation(drop,saved,'drop',saved.storage[i]) end
 if item then
  preparation(ISEquipWeaponAction:new(player,item,50,true,saved.data.prop=='twohands'),saved,'equip')
 end
 add(command(player,startExercise,saved,'preparation'),saved,'preparation')
 local restoration=add(command(player,cleanup,saved,'cleanup'),saved,'cleanup')
 saved.activationAnchor=restoration
 Settlement.cleanupAfter(restoration,saved.handles)
end
local function interruptNative(record)
 record.finished=false;record.stopRequested=true
end
function Fitness.onClick(panel,button,...)
 if not enabled() or not unchanged() or not Settlement.preparationAvailable() then
  if button.internal=='CANCEL' then
   local queue=ISTimedActionQueue.queues[panel.player]
   local action=queue and queue.current
   local record=action and validNative(action)
   if record then interruptNative(record);Lifecycle.invalidateStop(queue,action) end
  end
  local previous=nativePanelScope
  if not enabled() and unchanged() and button.internal=='OK' then
   nativePanelScope={panel=panel,exercise=panel.selectedExe,minutes=tonumber(panel.exeTime:getInternalText()),data=panel.exeData}
  else nativePanelScope=nil end
  local result=pack(pcall(click,panel,button,...))
  local context=nativePanelScope
  nativePanelScope=previous
  if result[1] and context and context.action then
   local action=context.action
   local record=nativeRecords[action]
   if record and observeNativeWorkout then observeNativeWorkout(action,panel,function()
    return record.finished==true and not record.ownerLost and unchanged()
   end) end
  end
  if not result[1] then error(result[2],0) end
  return unpack(result,2,result.n)
 end
 if button.internal=='OK' then
  local data=exercises[panel.selectedExe]
  local minutes=tonumber(panel.exeTime:getInternalText())
  if not data or panel.exeData~=data.data or not minutes or minutes~=minutes or minutes<10 or minutes>60 then return end
  local item=data.data.item and first(panel.player:getInventory(),data.data.item)
  if data.data.item and not item then return end
  local saved={player=panel.player,exercise=panel.selectedExe,minutes=minutes,data=data.data,item=identity(item)}
  -- Leave the window out of the operation: its update/close must not own required cleanup.
  return Ops.run(function() return add(command(panel.player,prepare,saved,'request'),saved,'request') end)
 elseif button.internal=='CANCEL' then
  local queue=ISTimedActionQueue.getTimedActionQueue(panel.player)
  if Fitness.isManaged(queue.current) then return Toolkit.ActionQueue.cancelOperation(queue,queue.current) end
 end
 return click(panel,button,...)
end
ui.onClick=Fitness.onClick
observeNativeWorkout,discardNativeWorkout=Equipment.bindWorkoutObserver(Fitness.onClick)
local function preserve(action,pendingStart)
 local record=validRecord(action)
 if not record or action.Type~='ISFitnessAction' or not enabled() then return false end
 local player=action.character;local queue=ISTimedActionQueue.queues[player]
 if not queue or queue.current~=action or queue.queue[1]~=action or player:isDead()
  or player:isPlayerMoving() or player:pressedMovement(false) then return false end
 if queue.toolkitCancel==action then return true end
 if isClient() and not pendingStart and not Toolkit.ActionQueueAcknowledgements.capture(action) then return false end
 return Lifecycle.prepareStop(queue,action,'fitness-ended','action',{pendingStart=pendingStart})
end
function Fitness.canPreserveStop(action) return preserve(action) end
-- NetTimedAction uses the constructor parameter names as wire field keys.
class.new=function(self,character,exercise,timeToExe,exeData,exeDataType)
 local action=native.new(self,character,exercise,timeToExe,exeData,exeDataType)
 local owner,player,minutes,data,kind=self,character,timeToExe,exeData,exeDataType
 for _,record in pairs(nativeRecords) do if record.saved.player==player then record.ownerLost=true end end
 local context=nativePanelScope
 if context and owner==class and player==context.panel.player and exercise==context.exercise
  and minutes==context.minutes and data==context.data and kind==exercise
  and exercises[exercise] and exercises[exercise].data==data and unchanged()
  and type(minutes)=='number' and minutes>=10 and minutes<=60 then
  nativeRecords[action]={saved={player=player,exercise=exercise,minutes=minutes,data=data},panel=context.panel,
   fitnessState=action.fitness:getCurrentExe()}
  context.action=action
 end
 return action
end
-- Unknown constructors keep their own parameter-name wire schema untouched.
if not trusted then class.new=native.new end

class.stop=function(action,...)
 local record=validNative(action)
 -- Java input/engine stops bypass the Lua forceStop callback entirely.
 if record and not record.stopRequested then interruptNative(record) end
 return Lifecycle.runStop(action,native.stop,...)
end
class.start=function(action)
 local record=validRecord(action) or validNative(action)
 if record then
  action.startMS=now();action.endMS=action.startMS+action.timeToExe*60000
  record.started=true;startClock(record);record.confirmed=not isClient()
 end
 return native.start(action)
end
class.forceStop=function(action)
 local managed=validRecord(action)
 local record=managed or validNative(action)
 if record and not managed then
  record.finished=naturalStopScope==action and not record.stopRequested and nativeCanEnd(action.character)
   and action.character:getMoodles():getMoodleLevel(MoodleType.ENDURANCE)<=ISFitnessUI.enduranceLevelThreshold
 end
 if record and not managed and record.finished and Lifecycle.hasNativeStopBridge() then
  local queue=ISTimedActionQueue.queues[action.character]
  local cleanup,release,restorationValid=Equipment.deferRestoration(action,record.panel)
  if cleanup then
   local accepted=Lifecycle.prepareStop(queue,action,'native-fitness-ended','action',{pendingStart=true,guarded=true,
    cleanup=cleanup,release=release,validate=function()
     return validNative(action)==record and nativeCanEnd(action.character) and restorationValid()
    end})
   if not accepted then release() end
  end
 end
 if record then
  if managed then managed.saved.finished=naturalStopScope==action and not record.stopRequested end
  record.stopRequested=true
  if record.started and not record.stopClockMS then
   record.stopClockMS=record.clockStartMS+record.elapsedMS;record.stopTimestampMS=getTimestampMs()
  end
 end
 -- Stop native repetitions immediately. A late started/terminal receipt gates
 -- continuation, never the outgoing native stop request.
 if managed and preserve(action,true) then managed.stopping=isClient() end
 return native.forceStop(action)
end
class.update=function(action)
 local record=validRecord(action) or validNative(action)
 if record and record.started then advanceClock(record) end
 if record and record.started and not record.confirmed and not record.stopRequested
  and record.elapsedMS<record.saved.minutes*60000 then
  local receipt=Toolkit.ActionQueueAcknowledgements.capture(action)
  if receipt and Toolkit.ActionQueueAcknowledgements.state(action,receipt)=='started' then
   -- Client Lua start precedes the server request. Count a full workout from
   -- the exact confirmed start, once; late stop receipts must never restart it.
   record.confirmed=true;startClock(record)
   action.startMS=now();action.endMS=action.startMS+action.timeToExe*60000
  end
 end
 local result
 if record and record.started then
  -- Keep native input/endurance/metabolic checks, but let the continuous timer
  -- below own duration. A stale calendar sample must not preempt it either.
  local deadline=action.endMS;action.endMS=math.huge
  local ok,value=pcall(native.update,action)
  action.endMS=deadline
  if not ok then error(value,0) end
  result=value
 else result=native.update(action) end
 record=validRecord(action) or validNative(action)
 -- Only actual active frame deltas can reach the selected duration. Reads
 -- and synchronized world-clock corrections never advance this accumulator.
 if record and record.started and not record.stopRequested
  and record.elapsedMS>=record.saved.minutes*60000 then
  action.character:setVariable('ExerciseStarted',false)
  action.character:setVariable('ExerciseEnded',true)
  local previous=naturalStopScope
  naturalStopScope=action
  local ok,value=pcall(action.forceStop,action)
  naturalStopScope=previous
  if not ok then error(value,0) end
 end
 return result
end

local forceCancel=class.forceCancel
class.forceCancel=function(action)
 local record=validRecord(action)
 if record and not record.started and record.saved.action==action
  and action.fitness:getCurrentExe()==record.fitnessState then action.fitness:setCurrentExercise(nil) end
 return forceCancel(action)
end
classes.ISFitnessAction.methods.new=class.new
classes.ISFitnessAction.methods.stop=class.stop
classes.ISFitnessAction.methods.forceCancel=class.forceCancel
classes.ISFitnessAction.methods.start=class.start
classes.ISFitnessAction.methods.forceStop=class.forceStop
classes.ISFitnessAction.methods.update=class.update
function Fitness.canSkip(action)
 local record=validRecord(action)
 if not record or record.started or (action.action and action:isStarted()) then return false end
 if record.stage=='cleanup' and not Toolkit.Settings.personalRestoration(action.character) then
  return not action.action and not action.started
 end
 if record.storage then
  if action.Type=='ISDropWorldItemAction' then
   if not Equipment.canDrop(action.character,record.storage,action.sq) then record.saved.unavailable=true;return true end
  elseif action.Type=='ISInventoryTransferAction' then
   return not Equipment.canWear(action.character,record.storage)
    or Equipment.ground(action.character,record.storage)~=action.item
  end
 end
 if record.item and not find(action.character:getInventory(),record.item) then
  if record.stage~='cleanup' then record.saved.unavailable=true end
  return true
 end
 if action.Type=='ISFitnessAction' then return not available(action.character) or not equipmentReady(record.saved) end
 if action.Type=='ISUnequipAction' and not action.character:isHandItem(action.item)
  and not action.character:getWornItems():contains(action.item) then return true end
 return false
end
function Fitness.skipUnavailable(queue)
 local action=queue.queue[2]
 while action and Fitness.canSkip(action) do
  table.remove(queue.queue,2);action:forceCancel();action=queue.queue[2]
 end
end
local function contract(action)
 local record=validRecord(action);if not record then return end
 local saved=record.saved
 local result={items={},itemTypes={},targets={},knownInputs=true,hands=saved.before and saved.player or nil,cancelWaiting=record.stage~='cleanup',
  preparation=record.stage~='request',preparationFinish=true,deferred=action.Type=='ISQueueActionsAction',interrupt='finish-step'}
 if saved.item then result.items[saved.item.id]=true;result.itemTypes[saved.item.kind]=true end
 for _,ref in pairs(saved.before and saved.before.hands or {}) do if ref then result.items[ref.id]=true end end
 for _,ref in ipairs(saved.before and saved.before.bags or {}) do result.items[ref.id]=true end
 if action.Type=='ISFitnessAction' then
  result.forceCancel=class.forceCancel
  local receipt=Toolkit.ActionQueueAcknowledgements.capture(action)
  if not isClient() or receipt then result.interrupt='audited-stop' end
  if isClient() and action.action and not receipt then result.cancelOperation=false end
 end
 return result
end
-- The native matcher remains the sole owner of Equip. Its inspector may ask
-- this exact producer for the complete operation contract instead of applying
-- the unrelated generic pending-tail cancellation rule to an owned restoration.
local equipmentProof={policy=Toolkit.ActionQueuePolicy,native=Toolkit.ActionQueuePolicy.matchesNative,kind=type,queues=ISTimedActionQueue.queues,actor=getSpecificPlayer}
function Fitness.nativeEquipmentContract(action)
 if not equipmentProof.watch or not equipmentProof.watch() or equipmentProof.kind(action)~='table'
  or action.Type~='ISEquipWeaponAction' or not equipmentProof.native(action) then return end
 local record=validRecord(action)
 local mode=record and record.equipment
 local queue=mode and equipmentProof.queues[record.saved.player]
 if not mode or equipmentProof.kind(mode.token)~='table' or action.toolkitQueueOperation~=mode.token
  or not queue or queue~=mode.queue or queue.character~=record.saved.player
  or equipmentProof.actor(record.saved.player:getPlayerNum())~=record.saved.player
  or action.primary~=mode.primary or action.twoHands~=mode.twoHands
  or not Ops.bounds(queue,action) then return end
 return contract(action)
end
Definitions.registerBehavior('toolkit.fitness',{types={'ISQueueActionsAction','ISFitnessAction','ISWaitWhileGettingUp','ISWearClothing','ISDropWorldItemAction'},matches=Fitness.isManaged,inspect=contract})
-- The native matcher owns ordinary callbacks. Only this operation's exact
-- reviewed non-cart wrapper branch needs its own preparation/cleanup contract.
Definitions.registerBehavior('toolkit.fitness-cart-unequip',{types={'ISUnequipAction'},matches=function(action)
 return Fitness.isManaged(action) and approvedUnequip(action) and not Toolkit.ActionQueuePolicy.matchesNative(action)
end,inspect=contract})
local keys={squats='IGUI_Squats',pushups='IGUI_PushUps',situp='IGUI_SitUps',burpees='IGUI_Burpees',
 barbellcurl='IGUI_BarbellCurl',dumbbellpress='IGUI_DumbbellPress',bicepscurl='IGUI_BicepsCurl'}
local function timing(action,record)
 if not record or action.Type~='ISFitnessAction' or not record.started then return end
 local clock=record.clockStartMS+record.elapsedMS
 local elapsed=(record.confirmed or record.stopRequested) and math.max(0,math.min(record.saved.minutes,(clock-record.clockStartMS)/60000)) or 0
 return {elapsed=elapsed,total=record.saved.minutes,fraction=elapsed/record.saved.minutes,stopping=record.stopping==true,
  startMS=record.clockStartMS,endMS=record.clockStartMS+record.saved.minutes*60000,sampleMS=clock,confirmed=record.confirmed,
  stopMS=record.stopClockMS,stopTimestampMS=record.stopTimestampMS,source='active-native-frames',
  activeMS=record.elapsedMS,worldSampleMS=workoutClock()}
end
-- Timing observation does not imply managed ownership or edit permissions.
function Fitness.timing(action) return timing(action,validRecord(action) or validNative(action)) end
function Fitness.progress(action) return timing(action,validRecord(action)) end
function Fitness.describe(action)
 local record=validRecord(action)
 if not record or (action.Type~='ISQueueActionsAction' and action.Type~='ISFitnessAction') then return end
 local saved=record.saved;local progress=Fitness.progress(action)
 local role=record.stage=='cleanup' and 'return' or record.stage=='preparation' and 'preparation' or nil
 local title=role and getText('UI_PZSurvivorToolkit_queue_fitness_'..record.stage) or getText(keys[saved.exercise])
 local text
 if not role then
  text=progress and progress.stopping and getText('UI_PZSurvivorToolkit_queue_fitness_stopping')
   or progress and getText('UI_PZSurvivorToolkit_queue_fitness_progress',string.format('%.1f',progress.elapsed),saved.minutes)
   or getText('UI_PZSurvivorToolkit_queue_fitness_duration',saved.minutes)
 end
 return {id='toolkit.fitness',title=title,signature='fitness:'..saved.exercise,
  target=text,role=role,
  icon=function() return getItemTex(saved.data.item or 'Base.DumbBell') or getTexture('media/ui/Entity/Icon_Tools_48x48.png') end}
end
local function retireNative(action,record)
 -- The original constructor changes Fitness.currentExe before queuing get-up.
 -- If that exact unstarted request is discarded, release only its still-owned
 -- constructor state so native UI cleanup can run. A later constructor wins.
 if not record.started and not record.ownerLost and unchanged() and action.character==record.saved.player
  and getSpecificPlayer(record.saved.player:getPlayerNum())==record.saved.player
  and action.fitnessUI==record.panel and record.panel.currentExercice==record.saved.data.type
  and action.fitness:getCurrentExe()==record.fitnessState then action.fitness:setCurrentExercise(nil) end
 if discardNativeWorkout and (not record.finished or record.ownerLost) then discardNativeWorkout(action,record.panel) end
 nativeRecords[action]=nil
end
Events.OnTick.Add(function()
 -- Kahlua ignores weak tables; retain proofs through receipt waits and cleanup while queued.
 local queues
 for action,record in pairs(nativeRecords) do
  local queue=ISTimedActionQueue.queues[record.saved.player]
  if not queue then retireNative(action,record)
  else
   queues=queues or {}
   local group=queues[queue]
   if not group then group={pending={},remaining=0};queues[queue]=group end
   group.pending[action],group.remaining=true,group.remaining+1
  end
 end
 for action,record in pairs(records) do
  local queue=ISTimedActionQueue.queues[record.saved.player]
  if not queue then records[action]=nil
  else
   queues=queues or {}
   local group=queues[queue]
   if not group then group={pending={},remaining=0};queues[queue]=group end
   group.pending[action],group.remaining=true,group.remaining+1
  end
 end
 if queues then
  for queue,group in pairs(queues) do
   -- Stop after the last tracked member, rather than scanning an unrelated tail.
   for _,action in ipairs(queue.queue) do
    local deferred=action.Type=='ISWaitWhileGettingUp' and action.onCompleteArgs and action.onCompleteArgs.p1
    if nativeRecords[deferred] and group.pending[deferred] then
     group.pending[deferred],group.remaining=nil,group.remaining-1
     if group.remaining==0 then break end
    end
    if group.pending[action] then
     group.pending[action],group.remaining=nil,group.remaining-1
     if group.remaining==0 then break end
    end
   end
   for action in pairs(group.pending) do
    records[action]=nil
    if nativeRecords[action] then retireNative(action,nativeRecords[action]) end
   end
  end
 end
 for player,saved in pairs(activationEpisodes) do
  local record=saved.activationAnchor and records[saved.activationAnchor]
  if not record or record.saved~=saved then activationEpisodes[player]=nil end
 end
end)
if Events.OnMainMenuEnter then Events.OnMainMenuEnter.Add(function() records,nativeRecords,activationEpisodes={},{},{} end) end
equipmentProof.watch=Proof.captureBindings({
 {owner=_G,keys={'PZSurvivorToolkit','getSpecificPlayer','ISTimedActionQueue','type'}},
 {owner=Toolkit,keys={'ActionQueueFitness','ActionQueuePolicy','ActionQueueOperations'}},
 {owner=Fitness,exact=true},{owner=equipmentProof.policy,keys={'matchesNative'}},
 {owner=Ops,keys={'bounds'}},{owner=ISTimedActionQueue,keys={'queues'}},
})
return Fitness
