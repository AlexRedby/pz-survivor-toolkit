-- Deterministic paid-action interleaving; this does not claim drag/mouse input.
local C={}
local T
local clientInstalled,serverInstalled=false,false
local Proof=require 'PZSurvivorToolkit/SourceProof'
local rows={}
local config=require 'QueueTestSelection'
local function selected(id)return config.options and config.options.fitness_competing_worn_choice==true and id=='empty-restore'end
local function live(player,id)return player:getInventory():getItemById(id)end
local function row(state)
 if not state or not state.ids.wornChoice then return end
 local value=rows[state.player]
 if not value or value.id~=state.ids.wornChoice.id then
  value={id=state.ids.wornChoice.id,slot=assert(live(state.player,state.ids.wornChoice.id)):canBeEquipped(),original=state.ids.items.bag,autoWearStarted=false,serverCallbacks=0,serverOriginalCallbacks=0}
  rows[state.player]=value
 end
 return value
end
local function slot(player,value)local item=player:getWornItem(value.slot);return item and item:getID()or false end
function C.prepare(state)
 if not selected(state.case)then return end
 local item=assert(state.player:getInventory():AddItem('Base.Bag_Schoolbag'));item:setFavorite(true)
 state.items.choice=item;state.ids.wornChoice={id=item:getID(),kind=item:getFullType(),slot=tostring(item:canBeEquipped())}
 row(state)
 if isServer()then sendAddItemToContainer(state.player:getInventory(),item)end
end
function C.ready(state)
 local item=live(state.player,state.ids.wornChoice.id)
 return item and item:getFullType()=='Base.Bag_Schoolbag'and item:getContainer()==state.player:getInventory()and item:isFavorite()and not state.player:isEquipped(item)
end
function C.start(state,action,command)
 local value=row(state);if not value or not command or action.character~=state.player then return end
 value.state,value.command=state,command
 if not action.item then return end
 if action.Type=='ISWearClothing'and action.item:getID()==value.original and value.injected then value.autoWearStarted=true end
 if action.Type=='ISWearClothing'and action.item:getID()==value.id then
  assert(action==value.wear and getmetatable(action)==ISWearClothing,'competing Wear is not the actual inventory-menu output')
  value.started=true
 end
end
function C.schedule(state,action,command)
 local value=row(state)
 if not value or value.injected or state.player:getFitness():getCurrentExe() or not T.ActionQueueOperations.isCommand(action)
  or not (Proof.closure(action.addActionsFunction,'ActionQueueFitness.lua')or Proof.closure(action.addActionsFunction,'FitnessEquipment.lua'))then return end
 local queue=ISTimedActionQueue.getTimedActionQueue(state.player)
 local pending
 for _,member in ipairs(queue.queue)do
  if member.Type=='ISWearClothing'and member.item and member.item:getID()==value.original and not member.action and not member.started then pending=member end
 end
 if not pending then return end
 assert(queue.current==action and queue.queue[1]==action,'competing choice restoration anchor is not the actual completing head')
 value.injected=true;value.autoWearPending=true;value.restorePredecessor=getFilenameOfClosure(action.addActionsFunction)
 local request=ISQueueActionsAction:new(state.player,function(player)
  assert(player==state.player and slot(player,value)==false,'competing choice did not begin in the empty original slot')
  local chosen=assert(live(player,value.id));assert(chosen:getFullType()=='Base.Bag_Schoolbag'and chosen:getContainer()==player:getInventory())
  local before={};for _,member in ipairs(queue.queue)do before[member]=true end
  ISInventoryPaneContextMenu.onWearItems({chosen},player:getPlayerNum())
  for _,member in ipairs(queue.queue)do
   if not before[member]and member.Type=='ISWearClothing'and member.item==chosen then assert(not value.wear,'menu emitted repeated competing Wear');value.wear=member end
  end
  assert(value.wear and value.wear:getDuration()>1,'real inventory menu emitted no ordinary-duration competing Wear')
  value.menuDispatched=true;value.duration=value.wear:getDuration()
 end)
 assert(ISTimedActionQueue.addAfter(action,request),'native deterministic choice request was not queued after restoration predecessor')
 command.competingWornChoice=true
end
function C.installClient()
 if clientInstalled then return true end
 if not selected('empty-restore') or isServer()then return false end
 T=PZSurvivorToolkit
 assert(T and T.ActionQueueLifecycle and T.ActionQueuePolicy and T.ActionQueueSettlement,'Fitness client lifecycle is not initialized')
 assert(T.ActionQueueLifecycle.registerObserver('fitness-competing-worn-choice',{
  begin=function(action,phase)
   local value=rows[action.character]
   if value and value.state and phase=='perform'then C.schedule(value.state,action,value.command)end
   if not value or action~=value.wear then return false end
   if phase=='complete' then return not isClient() and value.proof~=nil end
   if phase~='perform' then return false end
   assert(not value.proof and getmetatable(action)==ISWearClothing and action.perform==ISWearClothing.perform
    and action.complete==ISWearClothing.complete,'competing native menu Wear source/replay differs')
   if isClient()then assert(type(action.toolkitNativeTransaction)=='number'and action.toolkitNativeTransaction>0 and action.toolkitNativeKind=='ISWearClothing','competing Wear lacks native Host transaction')end
   value.proof=T.ActionQueueSettlement.captureEffect(action);value.transaction=action.toolkitNativeTransaction or 0
   return true
  end,
  finish=function(action,phase,succeeded)
   local value=rows[action.character]
   if not value or action~=value.wear or phase~=(isClient()and 'perform'or 'complete')then return end
   value.completed=succeeded==true;value.finishSlot=slot(action.character,value)
  end,
 }))
 clientInstalled=true
 return true
end
function C.installServer()
 if serverInstalled then return true end
 if not selected('empty-restore')or not isServer()then return false end
 require 'TimedActions/ISWearClothing'
 local complete=assert(ISWearClothing.complete)
 ISWearClothing.complete=function(action,...)
  local result=complete(action,...);local value=rows[action.character]
  if value and action.item then
   if action.item:getID()==value.id then
    value.serverCallbacks=value.serverCallbacks+1;value.serverSucceeded=result==true;value.serverSlot=slot(action.character,value)
    value.serverDuration=action:getDuration()
   elseif action.item:getID()==value.original then value.serverOriginalCallbacks=value.serverOriginalCallbacks+1 end
  end
  return result
 end
 serverInstalled=true
 return true
end
function C.receipt(state)
 local value=row(state);if not value then return end
 local player=state.player;local item=live(player,value.id)
 local status=value.proof and T.ActionQueueSettlement.effectState(value.proof,slot(player,value)==value.id)or false
 return {id=value.id,kind=item and item:getFullType()or false,slot=tostring(value.slot),slotItem=slot(player,value),
  root=item and item:getContainer()==player:getInventory()or false,favorite=item and item:isFavorite()or false,
  autoWearPending=value.autoWearPending or false,autoWearStarted=value.autoWearStarted,menuDispatched=value.menuDispatched or false,
  started=value.started or false,completed=value.completed or false,effectState=status,transaction=value.transaction or 0,duration=value.duration or 0,
  serverCallbacks=value.serverCallbacks,serverSucceeded=value.serverSucceeded or false,serverSlot=value.serverSlot or false,
  serverOriginalCallbacks=value.serverOriginalCallbacks,serverDuration=value.serverDuration or 0}
end
function C.release(state)
 local value=row(state);if not value then return end
 local item=live(state.player,value.id)
 if item and state.player:isEquipped(item)then state.player:removeWornItem(item,false)end
 if isServer()then sendClothing(state.player,value.slot,state.player:getWornItem(value.slot))end
 rows[state.player]=nil
end
return C
