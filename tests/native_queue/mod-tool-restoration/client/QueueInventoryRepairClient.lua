local F={}
local Toolkit=PZSurvivorToolkit
local Native=require 'QueueInventoryRepairFixture'
local Pending=require 'QueuePendingEditFixture'
local Common=require 'QueueRestorationInventory'
local pendingDepletion='repair-deplete-pending'
local function drink(s)
 local player=s.player
 player:getStats():set(CharacterStat.THIRST,.8)
 player:getMoodles():Update()
 if isClient()then syncPlayerStats(player,SyncPlayerStatsPacket.getBitMaskForStat(CharacterStat.THIRST))end
 ISInventoryPaneContextMenu.onDrinkFluid(assert(player:getInventory():getItemById(s.ids.tailId)),1,player)
end
local function selectFromLoot(s,item,index)
 local loot=assert(getPlayerLoot(index))
 loot:refreshBackpacks()
 local source=item:getContainer()
 local owner=ISInventoryPaneContextMenu
 assert(owner.getContainers(s.player):contains(source),'repair source missing from native loot')
 loot:selectButtonForContainer(source)
 assert(loot.inventory==source,'repair source is not selected in the native loot pane')
 local menu=assert(owner.createMenu(index,false,{item},20,20))
 local repairName=getText('ContextMenu_Repair')..' '..getItemNameFromFullType(item:getFullType())
 local vro=s.ids.case=='repair-vro-world'
 local fixerName=vro and ('2 '..getItemNameFromFullType('Base.DuctTape'))
  or ('1 '..getItemNameFromFullType('Base.ShotgunSawnoff'))
 local visited={}
 local function repairMenu(current)
  if not current or visited[current]then return end
  visited[current]=true
  for _,option in ipairs(current.options)do
   if option.subOption then
    local child=current:getSubMenu(option.subOption)
    if option.name==repairName then return child end
    local found=repairMenu(child)
    if found then return found end
   end
  end
 end
 local submenu=assert(repairMenu(menu),'native loot menu has no repair submenu')
 -- Other integrations can wrap the option; use the player-facing entry in
 -- the exact item's submenu and let the native body witness prove its ID.
 local option=assert(submenu:getOptionFromName(fixerName),'native repair submenu lacks the stock donor option')
 assert(option.onSelect and not option.notAvailable and not option.isDisabled,'native repair option unavailable')
 ISContextMenu.globalPlayerContext=submenu.player
 submenu:closeAll()
 option.onSelect(option.target,option.param1,option.param2,option.param3,option.param4,option.param5,
  option.param6,option.param7,option.param8,option.param9,option.param10)
 return {producer=vro and 'VRO.inventory/repair' or 'CleanUI.createMenu/repair',
  bodyType=vro and 'VRO_DoFixAction' or 'ISFixAction',expectedBodyItemId=s.ids.inputId,dose=vro and 2 or 1}
end
function F.produce(s,evidence)
 local player=s.player;local index=player:getPlayerNum()
 if isClient() and s.initialSkill==nil then
  s.perk=(s.ids.world or s.ids.floor) and s.ids.case~='repair-vro-world' and Perks.Aiming or Perks.Mechanics
  s.initialSkill=player:getPerkLevel(s.perk)
  player:setPerkLevelDebug(s.perk,(s.perk==Perks.Aiming or s.ids.case=='repair-vro-world') and 10 or 4)
 end
 local item=assert(Native.findTarget(s))
 if s.ids.world or s.ids.floor then return selectFromLoot(s,item,index)end
 local helper=CleanUI_FixingHelper
 local fixes=helper.getSafeFixes(item)
 local menu=ISContextMenu.get(index,20,20)
 local owner=ISInventoryPaneContextMenu
 for i=0,fixes:size()-1 do
  local fixing=fixes:get(i);local options=fixing:getFixers()
  for j=0,options:size()-1 do
   local fixer=options:get(j)
   if fixer:getFixerName()=='Base.DuctTape'and fixer:getNumberOfUse()==2 then
    assert(getFilenameOfClosure(owner.addFixerSubOption):match('ISInventoryPaneContextMenu.lua$'),'CleanUI option builder differs')
    local option=assert(owner.addFixerSubOption(item,index,fixing,i,fixer,j,menu,nil))
    assert(option.onSelect==owner.onFix and option.target==item and not option.notAvailable and not option.isDisabled,
     'CleanUI did not offer the exact inventory repair')
    local function selectAction()
     menu:setVisible(true);menu.mouseOver=option.id;menu:onMouseUp(0,0)
    end
    if s.ids.readers then
     local operations=Toolkit.ActionQueueOperations
     local afterMovedCancel
     if s.ids.case==pendingDepletion then
      assert(evidence.editor,'pending depletion requires the queue editor')
      local required=assert(fixing:getRequiredItems(player,fixer,item))
      assert(required:size()==1 and required:get(0):getID()==s.ids.tapeId,'native recipe selected the wrong depletion donor')
      afterMovedCancel=function()
       local before=assert(Native.snapshot(s))
       assert(Common.same(before,s.ids.baseline),'canceled repair changed the target, donor or unrelated inventory')
       return before
      end
     end
     evidence.pendingEdit=Pending.edit(player,s.ids.readers,evidence.editor,'inventoryRepair',function()
      operations.runWith({},selectAction)
     end,s.ids.tapeId,s.ids.spareId,afterMovedCancel)
     local before=Native.snapshot(s)
     assert(before.target.container=='bag'and before.target.condition==s.ids.baseline.target.condition
      and before.tape.container=='other'and before.tape.uses==s.ids.baseline.tape.uses,'pending repair paid a native effect')
     evidence.pendingEdit.target,evidence.pendingEdit.donor=s.ids.inputId,s.ids.tapeId
    else selectAction()end
    return {producer='CleanUI.addFixerSubOption/onFix',bodyType='ISFixAction',expectedBodyItemId=s.ids.inputId,
     tailQueued=s.ids.case=='repair-stop',fixingName=tostring(fixing:getName()),dose=fixer:getNumberOfUse()}
   end
  end
 end
 error('native repair recipe lacks DuctTape fixer')
end
function F.tick(s,e,q)
 local action=q.current
 local depletion=s.ids.case==pendingDepletion
 if s.ids.case=='repair-vro-world'and action then
  if action.Type=='VRO_DoFixAction' and action.action and action:isStarted()and action:getJobDelta()>0 then
   e.vroFixer=action.fixer.item
  elseif action.Type=='ISDrinkFluidAction'and not e.beforeTail then
   e.beforeTail=Native.snapshot(s)
  end
 end
 if action and action.Type=='PZSurvivorToolkitReturnFloorRepair' and action.action
  and action:isStarted() and action:getJobDelta()>0 then e.floorPlacement=action.item:getID() end
 if action and action.Type=='ISFixAction'and action.action and action:isStarted()and action:getJobDelta()>0 then
  if depletion then
   assert(not s.action or s.action==action,'pending depletion launched more than one native repair')
   e.atBody=e.atBody or assert(Native.snapshot(s))
  end
  s.action=action
  e.nativeDuration=action:getDuration()
  if s.ids.readers and not e.pendingEdit.readerAtBody then e.pendingEdit.readerAtBody=Pending.pages(s.player,s.ids.readers)end
  if isClient()then s.receipt=s.receipt or Toolkit.ActionQueueAcknowledgements.capture(action)end
  local state=s.receipt and Toolkit.ActionQueueAcknowledgements.observe(action,s.receipt)
  if s.ids.case=='repair-stop'and not e.interrupted and (not isClient()or state=='started')then
   e.interrupted=action:getJobDelta();e.atStop=Native.snapshot(s);action:forceStop()
  elseif s.ids.case=='repair-world-removed'and not e.removed and (not isClient()or state=='started')then
   if not s.removalRequested then
    s.removalRequested=true
    if isClient()then
     sendClientCommand('ModToolRestorationTest','RemoveRepairStorage',{case=s.ids.case})
    else
     assert(Native.removeStorage(s),'native removal did not clear the empty repair crate')
    end
   end
   local snapshot=Native.snapshot(s)
   if snapshot and not snapshot.worldPresent then e.removed={progress=action:getJobDelta(),snapshot=snapshot}end
  elseif s.ids.case=='repair-explicit'and not e.explicit then
   local root=s.player:getInventory()
   local target=assert(root:getItemById(s.ids.inputId))
   local dest=assert(root:getItemById(s.ids.otherBagId)):getItemContainer()
   assert(dest:hasRoomFor(s.player,target),'repair explicit target does not fit')
   ISInventoryPaneContextMenu.onMoveItemsTo({target},dest,s.player:getPlayerNum())
   e.explicit=target:getID()
  end
 end
 if s.receipt then e.nativeOutcome=Toolkit.ActionQueueAcknowledgements.observe(s.action,s.receipt)end
 if depletion and action and action.Type=='ISDrinkFluidAction'and action.item:getID()==s.ids.tailId and not e.beforeTail then
  e.beforeTail=assert(Native.snapshot(s))
  e.outcomeAtTail=e.nativeOutcome
 end
 if e.interrupted and not s.fresh and #q.queue==0 and not s.player:hasTimedActions()then
  s.fresh=true;drink(s)
 end
end
function F.done(s,evidence)
 if s.ids.readers then evidence.pendingEdit.readerPages=Pending.pages(s.player,s.ids.readers)end
 if s.initialSkill~=nil then s.player:setPerkLevelDebug(s.perk,s.initialSkill);s.initialSkill=nil end
end
return F
