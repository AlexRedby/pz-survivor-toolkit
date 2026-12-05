local F={}
local Toolkit=PZSurvivorToolkit
local Native=require 'QueueInventoryRepairFixture'
local function drink(s)
 local player=s.player
 player:getStats():set(CharacterStat.THIRST,.8)
 player:getMoodles():Update()
 if isClient()then syncPlayerStats(player,SyncPlayerStatsPacket.getBitMaskForStat(CharacterStat.THIRST))end
 ISInventoryPaneContextMenu.onDrinkFluid(assert(player:getInventory():getItemById(s.ids.tailId)),1,player)
end
function F.produce(s)
 local player=s.player;local index=player:getPlayerNum()
 if isClient() and s.mechanics==nil then
  s.mechanics=player:getPerkLevel(Perks.Mechanics)
  player:setPerkLevelDebug(Perks.Mechanics,4)
 end
 local item=assert(player:getInventory():getItemById(s.ids.inputId))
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
    menu:setVisible(true);menu.mouseOver=option.id;menu:onMouseUp(0,0)
    return {producer='CleanUI.addFixerSubOption/onFix',bodyType='ISFixAction',expectedBodyItemId=s.ids.inputId,
     tailQueued=s.ids.case=='repair-stop',fixingName=tostring(fixing:getName()),dose=fixer:getNumberOfUse()}
   end
  end
 end
 error('native repair recipe lacks DuctTape fixer')
end
function F.tick(s,e,q)
 local action=q.current
 if action and action.Type=='ISFixAction'and action.action and action:isStarted()and action:getJobDelta()>0 then
  s.action=action
  e.nativeDuration=action:getDuration()
  if isClient()then s.receipt=s.receipt or Toolkit.ActionQueueAcknowledgements.capture(action)end
  local state=s.receipt and Toolkit.ActionQueueAcknowledgements.observe(action,s.receipt)
  if s.ids.case=='repair-stop'and not e.interrupted and (not isClient()or state=='started')then
   e.interrupted=action:getJobDelta();e.atStop=Native.snapshot(s);action:forceStop()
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
 if e.interrupted and not s.fresh and #q.queue==0 and not s.player:hasTimedActions()then
  s.fresh=true;drink(s)
 end
end
function F.done(s)
 if s.mechanics~=nil then s.player:setPerkLevelDebug(Perks.Mechanics,s.mechanics);s.mechanics=nil end
end
return F
