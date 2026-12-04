-- Source-backed Neat ownership checks. Engine base actions, recipe allocation,
-- output routing, event delivery and inventory effects below are explicit doubles.
-- No Toolkit or P4 restoration module is loaded; this grants no queue-edit contract.
assert(P4TidyUpMeister==nil and P4RestoreAction==nil and PZSurvivorToolkit==nil)
local function class(name)
 local c={Type=name};c.__index=c
 function c:derive(child)local t=class(child);return setmetatable(t,{__index=self})end
 function c:new(character)local t={character=character};return setmetatable(t,self)end
 return c
end
ISPanel=class('ISPanel');ISBaseTimedAction=class('ISBaseTimedAction')
ISBaseTimedAction.stop=function(self)self.stopped=true end
ISBaseTimedAction.perform=function(self)self.performed=true end
ISDropWorldItemAction=class('ISDropWorldItemAction')
function ISDropWorldItemAction:new(character,item,sq,xoffset,yoffset,zoffset,rotation,isMultiple)
 return setmetatable({character=character,item=item,sq=sq,xoffset=xoffset,yoffset=yoffset,
  zoffset=zoffset,rotation=rotation,isMultiple=isMultiple},self)
end
function ISDropWorldItemAction:isValid()return self.item:getContainer()==self.character:getInventory()end
function ISDropWorldItemAction:complete()
 self.character:getInventory().items[self.item:getID()]=nil;self.item.container=nil
 local w={sq=self.sq}
 function w:setOffX(v)self.x=v end;function w:setOffY(v)self.y=v end;function w:setOffZ(v)self.z=v end
 function w:setIgnoreRemoveSandbox(v)self.ignore=v end;function w:setExtendedPlacement(v)self.extended=v end
 function w:syncExtendedPlacement()self.synced=true end
 self.item.world=w;return true
end
Events={OnTick={Add=function()end,Remove=function()end},
 OnFillInventoryObjectContextMenu={Add=function()end,Remove=function()end}}
CharacterTrait={DISORGANIZED='disorganized'};ResourceType={Item='item'}
SandboxVars={NeatCrafting={CraftDirectFromAccessibleContainers=false}}
function instanceof(value,kind)return value and value.kind==kind end
local modules={
 ['Neat_Crafting/NC_CraftActionPanel']='client/Neat_Crafting/NC_CraftActionPanel.lua',
 ['Neat_Crafting/NC_VanillaInputTransfer']='client/Neat_Crafting/NC_VanillaInputTransfer.lua',
 ['Neat_Crafting/NC_ReturnToPlace']='client/Neat_Crafting/NC_ReturnToPlace.lua',
 ['Neat_Crafting/NC_ReturnPlacedItemAction']='shared/Neat_Crafting/NC_ReturnPlacedItemAction.lua'}
local loaded={}
function require(name)
 assert(not name:find('P4',1,true)and not name:find('PZSurvivorToolkit',1,true),'foreign restoration owner')
 if modules[name]and not loaded[name]then
  loaded[name]=true;local source=selectedSource(modules[name])
  loaded[name]=assert(loadstring(source,'@'..modules[name]))()or true
 end
 return loaded[name]or true
end
local function list(values)
 local t=values or {}
 function t:size()return #self end;function t:get(i)return self[i+1]end
 function t:add(v)self[#self+1]=v end
 function t:contains(v)for _,e in ipairs(self)do if e==v then return true end end;return false end
 return t
end
ArrayList={new=function()return list()end}
NC_InputUseFilter={repairZeroUseAssignments=function()end,requiresPositiveUses=function()return false end}
NC_RecipeAtHandBenefit={isRequiredForCraft=function()return false end}
NC_BatchGameSpeed={untrack=function(panel)panel.untracked=true end}
NC_OutputDestination={cancel=function(panel)panel.outputCancelled=true end,
 afterCraft=function(panel,callback)panel.outputDone=true;callback()end}
ISTimedActionQueue={}
function ISTimedActionQueue.getTimedActionQueue(player)return player.queue end
function ISTimedActionQueue.add(action)
 local q=action.character.queue.queue;q[#q+1]=action;return action
end
function ISTimedActionQueue.clear(player)player.clears=player.clears+1;player.queue.queue={}end
ISInventoryTransferUtil={newInventoryTransferAction=function(player,item,source,destination)
 local a={Type='ISInventoryTransferAction',character=player,item=item,source=source,destination=destination}
 function a:stop()self.stopped=true end
 function a:setAllowMissingItems(value)self.allowMissing=value end
 function a:setOnComplete(fn,...)self.callback=fn;self.args={...}end
 return a
end}
luautils={haveToBeTransfered=function(player,item)return item:getContainer()~=player:getInventory()end,
 walkAdj=function()return false end,walkAdjAltTest=function()return false end}
require('Neat_Crafting/NC_CraftActionPanel')
local function container(kind,id)
 local c={kind=kind,items={}}
 function c:getItemById(id)return self.items[id]end
 function c:getType()return self.kind end
 function c:getContainingItem()if id then return {getID=function()return id end}end end
 return c
end
local function item(id,c)
 local t={kind='InventoryItem',id=id,container=c,data={},rotation={1.1,2.2,3.3}}
 if c then c.items[id]=t end
 function t:getID()return self.id end;function t:getContainer()return self.container end
 function t:getFullType()return 'Base.Hammer'end;function t:getModData()return self.data end
 function t:getWorldItem()return self.world end;function t:getUnequippedWeight()return 1 end
 function t:getIsCraftingConsumed()return false end
 function t:getWorldXRotation()return self.rotation[1]end
 function t:getWorldYRotation()return self.rotation[2]end
 function t:getWorldZRotation()return self.rotation[3]end
 function t:setWorldXRotation(v)self.rotation[1]=v end
 function t:setWorldYRotation(v)self.rotation[2]=v end
 function t:setWorldZRotation(v)self.rotation[3]=v end
 return t
end
local function fixture()
 local root,bag,floor=container('inventory'),container('bag',41),container('floor')
 local square={}
 function square:getX()return 100 end;function square:getY()return 200 end;function square:getZ()return 0 end
 function square:getTotalWeightOfItemsOnFloor()return 0 end
 function square:isAdjacentTo()return true end;function square:isBlockedTo()return false end
 local player={queue={queue={}},clears=0}
 function player.queue:indexOf(action)
  for i,v in ipairs(self.queue)do if v==action then return i end end;return -1
 end
 function player:getInventory()return root end;function player:hasTrait()return false end
 function player:getCurrentSquare()return square end;function player:hasTimedActions()return #self.queue.queue>0 end
 getCell=function()return {getGridSquare=function(_,x,y,z)
  if x==100 and y==200 and z==0 then return square end
 end}end
 local bagTool,placed,consumed=item(1,bag),item(2,floor),item(3,bag)
 placed.world={getSquare=function()return square end,isIgnoreRemoveSandbox=function()return true end,
  isExtendedPlacement=function()return true end,getOffX=function()return .21 end,
  getOffY=function()return .32 end,getOffZ=function()return .43 end}
 -- An old world hint on a now-bag item must never override the true bag source.
 NC_ReturnToPlace.saveOrigin(bagTool,{x=999,y=999,z=0})
 local inputs=list({bagTool,placed,consumed});local scripts=list()
 for _,input in ipairs(inputs)do scripts:add({getResourceType=function()return ResourceType.Item end,item=input})end
 local recipe={getInputs=function()return scripts end,isCanBeDoneFromFloor=function()return false end,
  containsIO=function(_,script)return scripts:contains(script)end}
 local data={getAllInputItems=function()return inputs end,getAllPutBackInputItems=function()return inputs end,
  getDataForInputScript=function(_,script)return {getAppliedItemsCount=function()return 1 end,
   getAppliedItem=function()return script.item end}end}
 local logic={getRecipe=function()return recipe end,getRecipeData=function()return data end,
  canPerformCurrentRecipe=function()return true end,setManualSelectInputs=function()end,
  setManualInputsFor=function(_,script,items)script.selected=items;return true end}
 local panel=setmetatable({player=player,logic=logic,craftTimes=1,progressiveCraftBatch={useVanillaTransfers=true},
  refreshAfterCraftBatch=function(self)self.refreshed=true end,updateCraftAction=function(self)self.updated=true end},NC_CraftActionPanel)
 function logic:stopCraftAction(all)panel.stopAll=all==true;panel.stops=(panel.stops or 0)+1 end
 assert(not NC_VanillaInputTransfer.isDirectCraftEnabled(),'default progressive transfer was bypassed')
 assert(NC_VanillaInputTransfer.queueCurrentInputsThenReady(panel))
 assert(#player.queue.queue==4 and #panel.ncReturnEntries==3,'real transfer capture did not own preparation')
 assert(not NC_ReturnToPlace.getSavedOrigin(bagTool),'stale placement displaced actual bag source')
 assert(panel.ncReturnEntries[1].originalContainer==bag and panel.ncReturnEntries[2].worldOrigin.x==100,
  'return entries were not captured before actual pickup')
 -- Execute only the modeled transfer effects. The barrier/craft stays unexecuted:
 -- these tests cannot establish stock UI allocation or recipe effects.
 for i=1,3 do
  local a=player.queue.queue[i];assert(a.Type=='ISInventoryTransferAction'and a.destination==root)
  a.source.items[a.item:getID()]=nil;root.items[a.item:getID()]=a.item;a.item.container=root;a.item.world=nil
 end
 assert(NC_VanillaInputTransfer.arePendingTransfersInMain(panel),'exact input IDs not picked up')
 local transfers=player.queue.queue;player.queue.queue={}
 return {root=root,bag=bag,floor=floor,square=square,player=player,panel=panel,
  bagTool=bagTool,placed=placed,consumed=consumed,scripts=scripts,transfers=transfers}
end
local function effect(action)
 if action.Type=='ISInventoryTransferAction'then
  local id=action.item:getID();assert(action.source.items[id]==action.item)
  action.source.items[id]=nil;action.destination.items[id]=action.item;action.item.container=action.destination
  if action.callback then action.callback(unpack(action.args))end
 elseif action.Type=='NC_ReturnPlacedItemAction'then assert(action:isValid());assert(action:complete())
 else error('unexpected return action '..tostring(action.Type))end
end
local function settle(f)
 local actions={}
 for _=1,40 do
  NC_VanillaInputTransfer.onReturnTick()
  local action=table.remove(f.player.queue.queue,1)
  if action then actions[#actions+1]=action;effect(action)end
  if not NC_VanillaInputTransfer.isReturningInputs(f.player)then return actions end
 end
 error('native return worker did not settle')
end
function completionReturns()
 local f=fixture();f.root.items[3]=nil;f.consumed.container=nil
 -- Missing/consumed IDs are skipped; a same-type unrelated spare is untouched.
 local spare=item(33,f.root)
 f.panel.craftTimes=2
 f.panel.queueNextProgressiveCraft=function(self)self.nextIteration=true;return true end
 f.panel:onHandcraftActionComplete()
 assert(f.panel.nextIteration and f.panel.craftTimes==1 and not NC_VanillaInputTransfer.isReturningInputs(f.player),
  'reusable inputs returned before final iteration')
 assert(f.root.items[1]==f.bagTool and f.root.items[2]==f.placed)
 f.panel:onHandcraftActionComplete()
 assert(f.panel.outputDone and f.panel.stops==2 and not f.panel.stopAll and f.panel.refreshed)
 assert(NC_VanillaInputTransfer.isReturningInputs(f.player),'native completion did not own return job')
 local actions=settle(f)
 assert(#actions==2 and actions[1].item:getID()==1 and actions[2].item:getID()==2,'return IDs changed or duplicated')
 assert(f.bag.items[1]==f.bagTool and f.placed.world and f.root.items[33]==spare and not f.root.items[3])
 assert(f.player.clears==0 and #f.panel.ncReturnEntries==0,'automatic return cleared queue or retained entries')
 local world=f.placed.world
 assert(world.x==.21 and world.y==.32 and world.z==.43 and world.ignore and world.extended and world.synced)
 assert(f.placed.rotation[1]==1.1 and f.placed.rotation[2]==2.2 and f.placed.rotation[3]==3.3)
 assert(not f.placed.data.NeatCraftingReturnToPlace,'successful native return retained serialized recovery hint')
 NC_VanillaInputTransfer.onReturnTick();assert(#f.player.queue.queue==0,'return generated duplicate cleanup')
end
function explicitAbort()
 for _,method in ipairs({'onHandcraftActionCancelled','onNCInputTransferCancelled'})do
  local f=fixture()
  if method=='onNCInputTransferCancelled'then
   -- The actual captured native transfer's stop wrapper dispatches panel cleanup
   -- only after the base stop; inventory pickup effects have already happened.
   f.transfers[3]:stop();assert(f.transfers[3].stopped)
  else f.panel[method](f.panel)end
  assert(f.panel.stopAll and f.panel.outputCancelled and f.panel.stops==1)
  assert(f.panel.craftTimes==nil and f.panel.progressiveCraftBatch==nil and not f.panel.ncPendingTransferIds)
  assert(not NC_VanillaInputTransfer.isReturningInputs(f.player)and #f.player.queue.queue==0)
  assert(f.root.items[1]==f.bagTool and f.root.items[2]==f.placed and f.root.items[3]==f.consumed,
   'explicit stop restored or consumed picked-up inputs')
  assert(NC_ReturnToPlace.getSavedOrigin(f.placed)and NC_ReturnToPlace.getSavedContainerOrigin(f.bagTool),
   'abort lost manual recovery provenance')
  for _=1,10 do NC_VanillaInputTransfer.onReturnTick()end
  assert(#f.player.queue.queue==0,'abort started delayed automatic cleanup')
 end
end
function delayedAndUnavailable()
 local f=fixture();f.panel:onHandcraftActionComplete()
 local unrelated={Type='ISReadABook'};f.player.queue.queue={unrelated}
 for _=1,10 do NC_VanillaInputTransfer.onReturnTick()end
 assert(#f.player.queue.queue==1 and f.player.queue.queue[1]==unrelated and f.root.items[1]==f.bagTool,
  'return worker cut ahead of independent work')
 f.player.queue.queue={}
 -- Vanished original square must retain its hint rather than substituting a tile.
 getCell=function()return {getGridSquare=function()return nil end}end
 local actions=settle(f)
 assert(#actions==2 and actions[1].item:getID()==1 and actions[2].item:getID()==3)
 assert(f.root.items[2]==f.placed and NC_ReturnToPlace.getSavedOrigin(f.placed),
  'unavailable original placement moved item or lost recovery')
end
function placementFields()
 local f=fixture();local original=f.placed;local fresh=item(2,f.root)
 fresh.data={};local origin=assert(NC_ReturnToPlace.getSavedOrigin(original))
 local ok,action=NC_ReturnToPlace.queueReturn(f.player,original,origin,true)
 assert(ok and action.Type=='NC_ReturnPlacedItemAction'and action.item==fresh,'return did not resolve exact replacement ID')
 local reconstructed=NC_ReturnPlacedItemAction:new(action.character,action.item,action.sq,action.xoffset,
  action.yoffset,action.zoffset,action.rotation,action.isMultiple,action.ncRotX,action.ncRotY,
  action.ncIgnoreRemoveSandbox,action.ncExtendedPlacement,action.ncClearContainerOrigin)
 for _,field in ipairs({'character','item','sq','xoffset','yoffset','zoffset','rotation','isMultiple',
  'ncRotX','ncRotY','ncIgnoreRemoveSandbox','ncExtendedPlacement','ncClearContainerOrigin','isPlaceItem'})do
  assert(reconstructed[field]==action[field],'constructor field lost: '..field)
 end
 assert(reconstructed:isValid());assert(reconstructed:complete())
 assert(fresh.world and fresh.world.synced and not f.root.items[2]and not fresh.data.NeatCraftingReturnToPlace)
 assert(f.player.clears==0,'automatic replacement return cleared unrelated queue')
end
