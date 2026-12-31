local Proof=require 'PZSurvivorToolkit/SourceProof'
local Adapters=require 'PZSurvivorToolkit/ActionQueueRecoveryAdapters'
local Menu={}
local recipeType='Base.CraftSheetRope'

local function trackOwner(action,owner)
 local binding={action=action,owner=owner,token=action.toolkitQueueOperation or action,
  complete=action.onCompleteFunc,stops=0}
 owner:addEventListener('onStopCraft',function() binding.stops=binding.stops+1 end)
 return binding
end

local function selectedSheet(action,recipe,sheet)
 local slot=recipe:getIndexForIO(recipe:getInputs():get(0))
 local items=assert(action.manualInputs and action.manualInputs[slot],'missing manual Sheet selection')
 assert(items:size()==1 and items:get(0)==sheet and action.items:size()==1 and action.items:get(0)==sheet,
  'menu selected an unrelated Sheet')
 for index in pairs(action.manualInputs) do assert(index==slot,'unexpected second menu recipe input') end
end

local function lookup(root,recipe,item)
 local found,selected,index
 local function scan(menu)
  for i,option in ipairs(menu.options or {}) do
   if option.onSelect==ISInventoryPaneContextMenu.OnNewCraft and option.param1==recipe then
    assert(not found and option.target==item,'ambiguous or different Sheet in the real inventory menu')
    found,selected,index=option,menu,i
   end
   if option.subOption then scan(assert(menu:getSubMenu(option.subOption))) end
  end
 end
 scan(root)
 assert(found and not found.notAvailable and not found.isDisabled,'real inventory menu has no enabled SheetRope recipe')
 return found,selected,index
end

function Menu.open(player,queue,sheet,active,restoreAvailable)
 local owner=ISInventoryPaneContextMenu
 local builder,complete=owner.addNewCraftingDynamicalContextMenu,owner.OnNewCraftComplete
 local menuSource='ISInventoryPaneContextMenu.lua'
 assert(Proof.matches('media/lua/client/ISUI/'..menuSource,4171685530)
  and Proof.closure(builder,menuSource) and getFirstLineOfClosure(builder)==3861
  and Proof.closure(complete,menuSource) and getFirstLineOfClosure(complete)==3977,
  'selected CleanUI 42.23 inventory recipe menu or completion changed')
 local recipe=assert(getScriptManager():getCraftRecipe('CraftSheetRope'))
 local number,root=player:getPlayerNum(),player:getInventory()
 assert(recipe:getScriptObjectFullType()==recipeType and sheet:getContainer()==root
  and root:getItemById(sheet:getID())==sheet and not sheet:getWorldItem()
  and queue.current==active and #queue.queue==1,'menu requires exact root Sheet behind the active meal')
 local pane=getPlayerInventory(number)
 pane:refreshBackpacks();pane:setForceSelectedContainer(root)
 pane.inventoryPane:refreshContainer()
 local context=assert(owner.createMenu(number,true,{sheet},150,150,pane.inventoryPane),
  'CleanUI inventory context menu unavailable')
 local option,menu,index=lookup(context,recipe,sheet)
 assert(option.param2==number and option.param3==false and (not option.param4 or option.param4==0),
  'inventory context recipe parameters changed')
 local dispatch=menu.onMouseUp
 assert(dispatch==ISContextMenu.onMouseUp and Proof.matches('media/lua/client/ISUI/ISContextMenu.lua',4232654482)
  and (Proof.closure(dispatch,'ISContextMenu.lua') or Proof.closure(dispatch,'ActionQueueOperations.lua')),
  'inventory context dispatcher changed: '..tostring(getFilenameOfClosure(dispatch)))
 local producer=Proof.closure(option.onSelect,'TorchRefillReturn.lua') and 'TorchRefillReturn.lua' or menuSource
 assert(producer~='ISInventoryPaneContextMenu.lua' or Proof.closure(option.onSelect,menuSource)
  and getFirstLineOfClosure(option.onSelect)==3927,'unexpected menu recipe producer')
 local ok,reason=pcall(function()
  menu:setVisible(true);menu:prerender()
  local rendered,selected,position=lookup(context,recipe,sheet)
  assert(rendered==option and selected==menu,'recipe option changed during native layout')
  index=position;menu.mouseOver=index;menu:ensureVisible()
  local scrolling=menu:getScrollHeight()>menu:getScrollAreaHeight()
  local top=menu.padTopBottom+(scrolling and menu.scrollIndicatorHgt or 0)
  local y=top+(index-.5)*menu.itemHgt
  assert(menu.options[index]==option and menu:getIndexAt(5,y)==index
   and (not scrolling or y>=top-menu:getYScroll() and y<top+menu:getScrollAreaHeight()-menu:getYScroll()),
   'native click coordinates miss the enabled recipe row')
  menu:onMouseUp(5,y)
 end)
 context:hideAndChildren()
 assert(ok,reason)
 local action=assert(queue.queue[2],'real inventory menu did not enqueue a pending body')
 local logic=action.onCompleteTarget
 assert(#queue.queue==2 and queue.current==active and action.character==player
  and getmetatable(action)==ISHandcraftAction and action.craftRecipe==recipe
  and not action.action and not action.started and action.craftStarted==false
  and not action.isoObject and not action.craftBench and not action.logic
  and action.onCompleteFunc==complete and owner.OnNewCraftComplete==complete
  and not action.onStartFunc and not action.onCancelFunc and instanceof(logic,'HandcraftLogic')
  and logic:getPlayer()==player and logic:getRecipe()==recipe and not logic:getIsoObject()
  and logic:isCraftActionInProgress() and logic:getCraftActionTable()==action
  and logic:getContainers()==action.containers and action.containers:contains(root),
  'pending menu craft, exact active logical owner, expected root or callback differs')
 selectedSheet(action,recipe,sheet)
 assert(action.maxTime==recipe:getTime(player)*5 and action.maxTime>1,'menu lost native duration')
 local binding=trackOwner(action,logic)
 assert(not binding.token.toolkitCraftCancelledOwners,'menu owner was already retired')
 local recoverable,protection=Adapters.capture(action,false)
 if restoreAvailable then
  assert(recoverable and recoverable.kind=='inventory-handcraft' and recoverable.itemId==sheet:getID(),
   'real pending inventory craft unavailable for recovery '..tostring(protection)
    ..' producer='..producer..' queue='..tostring(getFilenameOfClosure(ISTimedActionQueue.add))
    ..' bound='..tostring(action.toolkitInventoryCraft~=nil))
 else
  assert(not recoverable and protection=='unsupported','queue-off menu craft unexpectedly captured')
 end
 return action,binding,{
  method='ISInventoryPaneContextMenu.createMenu+ISContextMenu.onMouseUp',
  cleanUI=true,builderLine=3861,completionLine=3977,producer=producer,
  actualSlot=index,recipe=recipeType,sheetId=sheet:getID(),nativeTime=action.maxTime,
  exactOwner=true,waiting=true,rootSelection=true,recovery=recoverable and recoverable.kind or protection,
 }
end

function Menu.cleaned(binding,queue)
 local logic,action=binding.owner,binding.action
 assert(action.onCompleteTarget==logic and action.onCompleteFunc==binding.complete
  and action.craftStarted==false and not action.action and queue:indexOf(action)<0
  and not logic:isCraftActionInProgress() and not logic:getCraftActionTable()
  and binding.token.toolkitCraftCancelledOwners and binding.token.toolkitCraftCancelledOwners[logic]==action
  and binding.stops==1,'native reset did not retire the original pending context logic once')
 return {oldOwnerInactive=true,oldOwnerSlotCleared=true,oldOwnerRetired=true,originalBodyUnallocated=true,stops=binding.stops}
end

function Menu.rebound(queue,command,old,action,sheet)
 local owner,recipe,player=assert(action.onCompleteTarget),action.craftRecipe,action.character
 assert(queue.current==command and queue.queue[1]==command and queue.queue[2]==action
  and queue.queue[3].toolkitQueueOperation~=command.toolkitQueueOperation
  and action.toolkitQueueOperation==command.toolkitQueueOperation and action.toolkitQueueOperation~=old.token
  and #queue.queue==3 and action~=old.action and owner~=old.owner and action.containers~=old.action.containers
  and action.onCompleteFunc==old.complete and not action.onStartFunc and not action.onCancelFunc
  and not action.action and not action.started and action.craftStarted==false and not action.logic
  and not action.isoObject and not action.craftBench and not action.force
  and not old.owner:getCraftActionTable() and not old.owner:isCraftActionInProgress() and old.stops==1
  and instanceof(owner,'HandcraftLogic') and owner:getPlayer()==player and owner:getRecipe()==recipe
  and owner:isCraftActionInProgress() and owner:getCraftActionTable()==action
  and action.containers==owner:getContainers() and action.containers:size()==1
  and action.containers:get(0)==player:getInventory() and not owner:getIsoObject()
  and action.maxTime==old.action.maxTime,'fresh owner, exact deferred admission or single root contract differs')
 selectedSheet(action,recipe,sheet)
 return trackOwner(action,owner),{sheetId=sheet:getID(),distinctOwner=true,distinctOperation=true,
  exactOwner=true,unallocated=true,independentTail=true,rootOnly=true,nativeTime=action.maxTime}
end

function Menu.finished(binding,queue,player,expectedStart,started)
 local action,owner=binding.action,binding.owner
 local cancelled=binding.token.toolkitCraftCancelledOwners
 assert(queue:indexOf(action)<0 and not owner:isCraftActionInProgress() and not owner:getCraftActionTable()
  and binding.stops==1 and started==expectedStart,'fresh inventory logic did not settle once')
 if expectedStart then
  assert(action.action and action.logic and action.logic~=owner and not player:getCharacterActions():contains(action.action)
   and not (cancelled and cancelled[owner]),'fresh inventory craft did not complete as the native body')
 else
  assert(not action.action and not action.logic and action.craftStarted==false and cancelled and cancelled[owner]==action,
   'lost material allocated or failed to clean the pending inventory craft')
 end
 return {inactive=true,slotCleared=true,stops=binding.stops,started=started,nativeLogicDistinct=expectedStart,
  cancelledBeforeAllocation=not expectedStart}
end

return Menu
