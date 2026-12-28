local config=require 'QueueTestSelection'
if config.cases[1]~='world-food-replacement' then return end
require 'TimedActions/ISInventoryTransferAction'
require 'TimedActions/ISReadABook'
local F=require 'QueueFoodReplacementFixture'
local P=require 'QueueEnergyPlacement'
local enabled=config.mode=='toolkit'
local phase,started,done='prepare',false,false
local since,placing,placed,authority,scene,ids,setting,oldSetting
local anchor,oldNative,pickup,returning,tail,tailProgress
local replies={}
local function queue()return ISTimedActionQueue.getTimedActionQueue(getPlayer()) end
local function idle()return #queue().queue==0 and not getPlayer():hasTimedActions() end
local function request(name)
 if isClient() then sendClientCommand(F.module,name,{case=F.case,origin=placed.target});return end
 local value
 if name=='Prepare' then authority=F.prepare(getPlayer(),placed.target,placed);value=authority.ids
 elseif name=='Arm' then value=F.arm(authority)
 elseif name=='Pickup' then value=assert(F.pickup(authority))
 elseif name=='Verify' then value=assert(F.verify(authority))
 elseif name=='Cleanup' then value=F.cleanup(authority) end
 F.emit('AUTH_'..name:upper(),{value=value});replies[name]=value
end
Events.OnServerCommand.Add(function(module,name,args)
 if module~=F.module then return end
 if name=='Failed' then F.emit('FAIL',{error=args.error,phase=phase});done=true
 else replies[name]=args.value end
end)
local function transfer(item,source,destination)
 return ISInventoryTransferAction:new(getPlayer(),item,source,destination)
end
local function read(spec)
 local player=getPlayer()
 player:setAlreadyReadPages(spec.type,spec.pages)
 local item=assert(scene.root:getItemById(spec.id))
 assert(item:getAlreadyReadPages()==spec.pages)
 local action=ISReadABook:new(player,item)
 assert(ISTimedActionQueue.add(action))
 return action
end
local function pendingProbe()
 local queue=queue()
 local ice=assert(scene.storage:getItemById(ids.ice))
 local control=assert(scene.storage:getItemById(ids.control))
 local exact=transfer(ice,scene.storage,scene.root)
 local same=transfer(ice,scene.root,scene.storage)
 local ordinary=transfer(control,scene.storage,scene.root)
 for _,action in ipairs({exact,same,ordinary}) do assert(ISTimedActionQueue.add(action) and not action.action) end
 local before=F.snapshot(scene)
 local row={queueEnabled=enabled,ice=ice:getID(),control=control:getID(),waiting=#queue.queue==4,moveChecked=false,
    activeProgress=anchor:getJobDelta(),ordinaryBound=false,icePickupBound=false,iceReturnBound=false,sharedAllowed=false}
 assert(row.waiting and row.activeProgress>0)
 if enabled then
  local toolkit=PZSurvivorToolkit
  row.moveChecked=true
  row.ordinaryBound=toolkit.ActionQueueItemEditAdapters.transfer(ordinary)~=nil
  row.icePickupBound=toolkit.ActionQueueItemEditAdapters.transfer(exact)~=nil
  row.iceReturnBound=toolkit.ActionQueueItemEditAdapters.transfer(same)~=nil
  row.sharedAllowed=toolkit.ActionQueuePolicy.evaluateMove(queue,same,exact,false).allowed==true
  assert(row.ordinaryBound and not row.icePickupBound and not row.iceReturnBound and not row.sharedAllowed,
      'meltable world transfer received an exact edit proof')
 end
 local after=F.snapshot(scene)
 assert(before.ice==after.ice and before.controlLocation==after.controlLocation and not after.melted)
 F.emit('PENDING',row)
 oldNative=assert(anchor.action)
 getPlayer():StopAllActionQueueWalking()
end
require('QueuePreflight').onGameStart(Events,function()started=true;since=getTimestampMs()end)
require('QueuePreflight').onTick(Events,function()
 if not started or done then return end
 local ok,problem=pcall(function()
  local player=getPlayer()
  if not isIngameState() or not player or not player:getSquare() then return end
  if not setting then
   if isClient()~=(config.kind=='mp') or isClient() and (player:getUsername()~='client1' or player:getOnlineID()<0) then return end
   setting=PZAPI.ModOptions:getOptions('PZSurvivorToolkit'):getOption('ActionQueue')
   oldSetting=setting:getValue();setting:setValue(enabled)
   assert(PZSurvivorToolkit.Settings.actionQueue()==enabled and not player:isTimedActionInstant())
  end
  assert(getTimestampMs()-since<155000,'food replacement timeout '..phase)
  if phase=='prepare' then
   placing=placing or P.begin(player,P.choose(player));placed=P.poll(placing)
   if not placed then return end
   phase='prepared';request('Prepare')
  elseif phase=='prepared' and replies.Prepare then
   ids=replies.Prepare;scene=F.resolve(player,ids)
   if not scene or player:tooDarkToRead() then return end
   F.emit('PREPARE',{value=ids,placement=placed,initial=F.snapshot(scene)})
   anchor=read(ids.anchor);phase='probe'
  elseif phase=='probe' and queue().current==anchor and anchor:isStarted() and anchor:getJobDelta()>.05 then
   pendingProbe();phase='drain'
  elseif phase=='drain' and idle() and not player:getCharacterActions():contains(oldNative) then
   request('Arm');phase='armed'
  elseif phase=='armed' and replies.Arm then
   F.emit('ARM',{value=replies.Arm,drained=true})
   pickup=transfer(assert(scene.storage:getItemById(ids.control)),scene.storage,scene.root)
   assert(ISTimedActionQueue.add(pickup))
   tail=read(ids.tail)
   phase='pickup'
  elseif phase=='pickup' then
   if tail:isStarted() and tail:getJobDelta()>0 then tailProgress=true end
   local value=F.pickup(scene)
   if not value then return end
   F.emit('PICKUP',{value=value});request('Pickup');phase='return'
  elseif phase=='return' then
   if tail:isStarted() and tail:getJobDelta()>0 then tailProgress=true end
   if not replies.Pickup then return end
   returning=transfer(assert(scene.root:getItemById(ids.control)),scene.root,scene.storage)
   assert(ISTimedActionQueue.add(returning))
   phase='final'
  elseif phase=='final' then
   if tail:isStarted() and tail:getJobDelta()>0 then tailProgress=true end
   if not idle() then return end
   local value=F.verify(scene)
   if not value then return end
   assert(tailProgress and pickup.action and returning.action,'independent native tail or transfer did not run')
   F.emit('VERIFY',{value=value,tailProgress=true,queueIdle=true});request('Verify');phase='cleanup'
  elseif phase=='cleanup' and replies.Verify then
   local value=assert(F.verify(scene))
   assert(value.melted==replies.Verify.melted,'client and authority use different melted identities')
   request('Cleanup');phase='cleaned'
  elseif phase=='cleaned' and replies.Cleanup and F.cleaned(player,ids) then
   setting:setValue(oldSetting)
   F.emit('CLEANUP',{value=replies.Cleanup,optionRestored=setting:getValue()==oldSetting})
   F.complete();done=true
  end
 end)
 if not ok then
  if setting then setting:setValue(oldSetting) end
  F.emit('FAIL',{error=tostring(problem),phase=phase})
  done=true
 end
end)
