local Proof=require 'PZSurvivorToolkit/SourceProof'
local Adapters=require 'PZSurvivorToolkit/ActionQueueRecoveryAdapters'
local Menu={}
local recipeType='Base.CraftSheetRope'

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

function Menu.open(player,queue,sheet,active)
 local owner=ISInventoryPaneContextMenu
 local builder,complete=owner.addNewCraftingDynamicalContextMenu,owner.OnNewCraftComplete
 local menuSource='ISInventoryPaneContextMenu.lua'
 assert(Proof.matches('media/lua/client/ISUI/'..menuSource,3617806727)
  and Proof.closure(builder,menuSource) and getFirstLineOfClosure(builder)==3830
  and Proof.closure(complete,menuSource) and getFirstLineOfClosure(complete)==3946,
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
 assert(option.param2==number and option.param3==false and (not option.param4 or option.param4==0)
  and Proof.closure(menu.onMouseUp,'ISContextMenu.lua'),'inventory context callback or dispatcher changed')
 local producer=Proof.closure(option.onSelect,'TorchRefillReturn.lua') and 'TorchRefillReturn.lua' or menuSource
 assert(producer~='ISInventoryPaneContextMenu.lua' or Proof.closure(option.onSelect,menuSource)
  and getFirstLineOfClosure(option.onSelect)==3896,'unexpected menu recipe producer')
 local ok,reason=pcall(function()
  menu:setVisible(true);menu:prerender()
  local rendered,selected,position=lookup(context,recipe,sheet)
  assert(rendered==option and selected==menu,'recipe option changed during native layout')
  index=position;menu.mouseOver=index;menu:ensureVisible()
  local scrolling=menu:getScrollHeight()>menu:getScrollAreaHeight()
  local y=menu.padTopBottom+(scrolling and menu.scrollIndicatorHgt or 0)
   +menu:getScrollAreaHeight()/2-menu:getYScroll()
  assert(menu.options[index]==option,'native click target shifted during layout')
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
 local slot=recipe:getIndexForIO(recipe:getInputs():get(0))
 local ids=assert(action.manualInputs and action.manualInputs[slot],'missing manual Sheet selection')
 assert(ids:size()==1 and ids:get(0)==sheet and action.items:size()==1 and action.items:get(0)==sheet
  and action.maxTime==recipe:getTime(player)*5 and action.maxTime>1,'menu consumed or selected an unrelated Sheet')
 for index in pairs(action.manualInputs) do assert(index==slot,'unexpected second menu recipe input') end
 local token=action.toolkitQueueOperation or action
 assert(not token.toolkitCraftCancelledOwners,'menu owner was already retired')
 local recoverable,protection=Adapters.capture(action,false)
 assert(not recoverable and protection=='unsupported','menu-owned craft unexpectedly qualified for recovery')
 return action,{action=action,owner=logic,token=token,complete=complete},{
  method='ISInventoryPaneContextMenu.createMenu+ISContextMenu.onMouseUp',
  cleanUI=true,builderLine=3830,completionLine=3946,producer=producer,
  actualSlot=index,recipe=recipeType,sheetId=sheet:getID(),nativeTime=action.maxTime,
  exactOwner=true,waiting=true,rootSelection=true,protectedReason=protection,
 }
end

function Menu.cleaned(binding,queue)
 local logic,action=binding.owner,binding.action
 assert(action.onCompleteTarget==logic and action.onCompleteFunc==binding.complete
  and action.craftStarted==false and not action.action and queue:indexOf(action)<0
  and not logic:isCraftActionInProgress() and not logic:getCraftActionTable()
  and binding.token.toolkitCraftCancelledOwners and binding.token.toolkitCraftCancelledOwners[logic]==true,
  'native reset did not retire the original pending context logic')
 return {oldOwnerInactive=true,oldOwnerSlotCleared=true,oldOwnerRetired=true,originalBodyUnallocated=true}
end

return Menu
