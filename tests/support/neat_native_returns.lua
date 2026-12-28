-- Source-backed Neat ownership checks. Engine base actions, recipe allocation,
-- output routing, event delivery and inventory effects below are explicit doubles.
-- No Toolkit or P4 restoration module is loaded; this grants no queue-edit contract.
assert(P4TidyUpMeister==nil and P4RestoreAction==nil and PZSurvivorToolkit==nil)
local foreignReturnClosures={}
local function class(name)
 local c={Type=name};c.__index=c
 function c:derive(child)local t=class(child);return setmetatable(t,{__index=self})end
 function c:new(character)local t={character=character};return setmetatable(t,self)end
 return c
end
ISPanel=class('ISPanel');ISBaseTimedAction=class('ISBaseTimedAction')
ISBaseTimedAction.stop=function(self)self.stopped=true end
ISBaseTimedAction.perform=function(self)self.performed=true end
ISBaseTimedAction.forceCancel=function(self)self.forceCancelled=true end
function ISBaseTimedAction:beginAddingActions()self._isAddingActions=true;self._numAddedActions=0 end
function ISBaseTimedAction:endAddingActions()self._isAddingActions=nil;self._numAddedActions=nil end
ISInventoryTransferAction=ISBaseTimedAction:derive('ISInventoryTransferAction')
ISHandcraftAction=ISBaseTimedAction:derive('ISHandcraftAction')
ISDropWorldItemAction=class('ISDropWorldItemAction')
function ISDropWorldItemAction:derive(name)return setmetatable(class(name),self)end
function ISDropWorldItemAction:start()end
function ISDropWorldItemAction:update()end
ISDropWorldItemAction.stop=ISBaseTimedAction.stop
ISDropWorldItemAction.perform=ISBaseTimedAction.perform
function ISBaseTimedAction:forceStop()self.forceStopped=true end
ISDropWorldItemAction.forceStop=ISBaseTimedAction.forceStop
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
CharacterTrait={DISORGANIZED='disorganized'};ResourceType={Item='item',Fluid='fluid',Energy='energy'}
SandboxVars={NeatCrafting={CraftDirectFromAccessibleContainers=false}}
function instanceof(value,kind)return value and value.kind==kind end
local modules={
 ['Neat_Crafting/NC_CraftActionPanel']='client/Neat_Crafting/NC_CraftActionPanel.lua',
 ['Neat_Crafting/NC_VanillaInputTransfer']='client/Neat_Crafting/NC_VanillaInputTransfer.lua',
 ['Neat_Crafting/NC_ReturnToPlace']='client/Neat_Crafting/NC_ReturnToPlace.lua',
 ['Neat_Crafting/NC_ReturnPlacedItemAction']='shared/Neat_Crafting/NC_ReturnPlacedItemAction.lua'}
local loaded={}
local adapterProof,adapterToken
local transactionStates,nextTransaction={},0
local craftReceipts={}
function isClient()return neatFixtureClient==true end
function isItemTransactionDone(id)return transactionStates[id]=='completed'end
function isItemTransactionRejected(id)return transactionStates[id]=='rejected'end
function require(name)
 if neatAdapterBootstrap and name=='PZSurvivorToolkit/SourceProof'then return adapterProof end
 if neatAdapterBootstrap and name=='PZSurvivorToolkit/ActionQueueWeights'then
  return {capacity=function(c)return c.fixtureOccupied end,
   unequipped=function(item)return item:getUnequippedWeight()end,
   shiftedCapacity=function(load,extra)return load+extra end}
 end
 if neatAdapterBootstrap and name=='PZSurvivorToolkit/ActionQueueTransferOutcome'then
  return assert(loadstring(neatTransferOutcomeSource,'@ActionQueueTransferOutcome.lua'))()
 end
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
NC_InputUseFilter={repairZeroUseAssignments=function()end,requiresPositiveUses=function()return false end,
 contributes=function()return true end}
NC_RecipeAtHandBenefit={isRequiredForCraft=function()return false end,clearUnneededActionItem=function()end}
NC_BatchInputSelection={capture=function()return {}end,apply=function()return true end,
 hasExplicitKeep=function()return false end,applyKeep=function()return true end}
NC_ExtendedCraftCount={getPossibleCraftCount=function()return 1 end}
NC_BatchGameSpeed={track=function(panel)panel.tracked=true end,untrack=function(panel)panel.untracked=true end}
NC_OutputDestination={cancel=function(panel)
 panel.outputCancelled=true;panel.outputCancelCalls=(panel.outputCancelCalls or 0)+1
 end,beginCraft=function()end,
 afterCraft=function(panel,callback)panel.outputDone=true;callback()end}
-- Engine action construction and callbacks remain explicit doubles. The native
-- Neat start/transfer/barrier/registration/completion functions are not replaced.
ISEntityUI={HandcraftStartMultiple=function()error('ordinary single craft used batch construction')end}
function ISEntityUI.HandcraftStart(player,logic,force,queue)
 assert(force==false and queue==false)
 local scripts=logic:getRecipe():getInputs()
 for _,script in ipairs(scripts)do
  assert(script.selected and script.selected:size()==1 and script.selected:get(0)==script.item,
   'handcraft constructed before exact iteration inputs were restored')
  assert(script.item:getContainer()==player:getInventory(),'handcraft constructed before pickup')
 end
 logic.handcraftCreated=(logic.handcraftCreated or 0)+1
 local action=setmetatable({Type='ISHandcraftAction',character=player,logic=logic,craftRecipe=logic:getRecipe(),
  items=logic:getRecipeData():getAllInputItems(),craftStarted=false},ISHandcraftAction)
 if not action.setOnStart then
  function action:setOnStart(fn,panel)self.onStartFunc=fn;self.onStartTarget=panel end
  function action:setOnComplete(fn,panel)self.onCompleteFunc=fn;self.onCompleteTarget=panel end
  function action:setOnCancel(fn,panel)self.onCancelFunc=fn;self.onCancelTarget=panel end
 end
 return action
end
ISTimedActionQueue={queues={}}
function ISTimedActionQueue.getTimedActionQueue(player)return player.queue end
function ISTimedActionQueue.add(action)
 local q=action.character.queue.queue
 if neatAdapterBootstrap then
  local lifecycle=PZSurvivorToolkit.ActionQueueLifecycle
  local completing=lifecycle.current and lifecycle.current(action.character)
  action.toolkitQueueOperation=adapterToken or completing and completing.toolkitQueueOperation or {}
  local current=q[1]
  if current and current._isAddingActions then
   current._numAddedActions=current._numAddedActions+1
   table.insert(q,1+current._numAddedActions,action);return action
  end
  if completing and current==completing and current.Type~='ISHandcraftAction'
   and current.toolkitQueueOperation==action.toolkitQueueOperation then
   local last=1
   while q[last+1] and q[last+1].toolkitQueueOperation==current.toolkitQueueOperation do last=last+1 end
   table.insert(q,last+1,action);return action
  end
 end
 q[#q+1]=action;return action
end
function ISTimedActionQueue.clear(player)player.clears=player.clears+1;player.queue.queue={}end
ISInventoryTransferUtil={newInventoryTransferAction=function(player,item,source,destination)
 -- Explicit shared-approach double, inserted at the native constructor boundary.
 -- The production Approach adapter and its provenance are not qualified here.
 if player.fixtureApproach then
  ISTimedActionQueue.add(setmetatable({Type='ISQueueActionsAction',character=player,
   fixtureContainer=source,fixtureApproach=true},ISBaseTimedAction))
 end
 local a=setmetatable({Type='ISInventoryTransferAction',character=player,item=item,source=source,destination=destination,
  srcContainer=source,destContainer=destination,started=false,transactionId=0,
  queueList={{items={item},type=item:getFullType(),time=30}}},ISInventoryTransferAction)
 function a:stop()self.stopped=true;self.stopCalls=(self.stopCalls or 0)+1 end
 function a:setAllowMissingItems(value)self.allowMissing=value;self.allowMissingItems=value end
 function a:setOnComplete(fn,...)
  self.callback=fn;self.args={...}
  self.onCompleteFunc,self.onCompleteArgs=self.callback,self.args
 end
 return a
end}
luautils={haveToBeTransfered=function(player,item)return item:getContainer()~=player:getInventory()end,
 walkAdj=function()return false end,walkAdjAltTest=function()return false end}
if not neatAdapterBootstrap then require('Neat_Crafting/NC_CraftActionPanel')end
local function container(kind,id)
 local c={kind=kind,items={}}
 function c:getItemById(id)return self.items[id]end
 function c:getType()return self.kind end
 function c:isInCharacterInventory(player)return self==player:getInventory() or self.kind=='bag'end
 function c:getContainingItem()if id then return {getID=function()return id end}end end
 return c
end
local function worldShelf(square,index)
 local source=container('shelf')
 local shelf={slot=source,index=index,square=square}
 function source:getParent()return self.parent end
 function source:getSourceGrid()return self.parent.square end
 function shelf:getObjectIndex()return self.index end
 function shelf:getContainerIndex(container)return container==self.slot and 0 or -1 end
 function shelf:getContainerByIndex(slot)if slot==0 then return self.slot end end
 function shelf:getSquare()return self.square end
 source.parent=shelf;source.adjacent=true
 return source
end
local function item(id,c)
 local t={kind='InventoryItem',id=id,container=c,data={},rotation={1.1,2.2,3.3}}
 if c then c.items[id]=t end
 function t:getID()return self.id end;function t:getContainer()return self.container end
 function t:getFullType()return 'Base.Hammer'end;function t:getModData()return self.data end
 function t:getWorldItem()return self.world end;function t:getUnequippedWeight()return 1 end
 function t:getIsCraftingConsumed()return false end
 function t:getFluidContainer()return self.fluid end
 function t:setJobDelta(value)self.jobDelta=value end
 function t:getWorldXRotation()return self.rotation[1]end
 function t:getWorldYRotation()return self.rotation[2]end
 function t:getWorldZRotation()return self.rotation[3]end
 function t:setWorldXRotation(v)self.rotation[1]=v end
 function t:setWorldYRotation(v)self.rotation[2]=v end
 function t:setWorldZRotation(v)self.rotation[3]=v end
 return t
end
local function fixture(single,ordinary,options)
 options=options or {}
 local root,bag,floor=container('inventory'),container('bag',41),container('floor')
 local square={}
 function square:getX()return 100 end;function square:getY()return 200 end;function square:getZ()return 0 end
 function square:getTotalWeightOfItemsOnFloor()return 0 end
 function square:isAdjacentTo()return true end;function square:isBlockedTo()return false end
 local player={queue={queue={}},clears=0}
 ISTimedActionQueue.queues[player]=player.queue;player.queue.character=player
 function player.queue:indexOf(action)
  for i,v in ipairs(self.queue)do if v==action then return i end end;return -1
 end
 function player:getInventory()return root end;function player:hasTrait()return false end
 function player:getVehicle()end
 if options.placedWaiting then
  function player:getPlayerNum()return 0 end
  ISInventoryPage={GetFloorContainer=function()return floor end}
 end
 local independent
 if options.waiting then
  independent={Type='ISReadABook',character=player,toolkitQueueOperation={},started=true,action={}}
  player.queue.queue[1]=independent;player.queue.current=independent
 end
 player.fixtureApproach=options.approach
 function player:getCurrentSquare()return square end;function player:hasTimedActions()return #self.queue.queue>0 end
 getCell=function()return {getGridSquare=function(_,x,y,z)
  if x==100 and y==200 and z==0 then return square end
 end}end
 local bagTool,placed,consumed=item(1,bag),item(2,floor),item(3,bag)
 placed.world={getSquare=function()return square end,isIgnoreRemoveSandbox=function()return true end,
  isExtendedPlacement=function()return true end,getOffX=function()return .21 end,
  getOffY=function()return .32 end,getOffZ=function()return .43 end}
 if ordinary and not options.placedWaiting then floor.items[2]=nil;bag.items[2]=placed;placed.container=bag;placed.world=nil end
 if options.placedWaiting then
  function placed.world:getItem()return placed end
  square.worldObjects=list({placed.world})
  function square:getWorldObjects()return self.worldObjects end
 end
 local worldSources
 if options.worldInputs then
  worldSources={}
  for index, input in ipairs({bagTool,placed}) do
   local source=worldShelf(square,index)
   input.container.items[input.id]=nil;source.items[input.id]=input;input.container=source
   worldSources[index]=source
  end
  bag.items[consumed.id]=nil;root.items[consumed.id]=consumed;consumed.container=root
 end
 if options.rootInputs or options.onlyBorrowIngredient then
  local carried=options.rootInputs and {bagTool,placed,consumed} or {bagTool,placed}
  for _,input in ipairs(carried)do
   input.container.items[input.id]=nil;root.items[input.id]=input;input.container=root;input.world=nil
  end
 end
 -- An old world hint on a now-bag item must never override the true bag source.
 NC_ReturnToPlace.saveOrigin(bagTool,{x=999,y=999,z=0})
 local inputs=list({bagTool,placed,consumed});local scripts=list()
 if options.fluidMove then
  consumed.fluid={amount=0.5,matches=true,getAmount=function(self)return self.amount end,isMixture=function()return false end}
 end
 for _,input in ipairs(inputs)do
  local consume= input==consumed and options.consumeFromItem
  local nested=consume and {getResourceType=function()return consume end,
   getAmount=function()return 0.1 end,isFluidMatch=function(_,fluid)return fluid.matches end}
  scripts:add({getResourceType=function()return ResourceType.Item end,
   hasConsumeFromItem=function()return not not nested end,
   getConsumeFromItemScript=function()return nested end,item=input})
 end
 local recipe={getInputs=function()return scripts end,isCanBeDoneFromFloor=function()return false end,
  containsIO=function(_,script)return scripts:contains(script)end}
 local data={getAllInputItems=function()return inputs end,getAllPutBackInputItems=function()return inputs end,
  containsInputItem=function(_,allocation,member)return allocation:getAppliedItem()==member end,
  getDataForInputScript=function(_,script)return {getAppliedItemsCount=function()return 1 end,
   getAppliedItem=function()return script.item end}end}
 local logic={getRecipe=function()return recipe end,getRecipeData=function()return data end,
  getPlayer=function()return player end,
  isCraftActionInProgress=function()return false end,
  canPerformCurrentRecipe=function()return true end,setManualSelectInputs=function()end,clearManualInputs=function()end,
  setManualInputsFor=function(_,script,items)script.selected=items;return true end}
 if options.reselectRoot then
  function logic:refresh()
   local replacement=item(options.reselectRoot=='new-id' and 50 or bagTool.id,root)
   if options.reselectRoot~='stale-id'then inputs[1],scripts[1].item=replacement,replacement end
  end
 end
 local panel=setmetatable({player=player,logic=logic,craftTimes=1,progressiveCraftBatch={useVanillaTransfers=true},
  allCompatibleConsumables=options.allCompatible==true,outputDestination={mode=options.outputMode or 'inventory'},
  quantityInput={setText=function(self,text)self.text=text end},
  refreshAfterCraftBatch=function(self)self.refreshed=true end,updateCraftAction=function(self)self.updated=true end},NC_CraftActionPanel)
 if options.cancelFluidBody then
  for _,script in ipairs(scripts)do
   function script:isReplace()return false end
   function script:isApplyOnTick()return false end
   function script:isVariableAmount()return false end
   function script:getCreateToItemScript()end
  end
  function recipe:getOutputs()return list({{isApplyOnTick=function()return false end,
   isVariableAmount=function()return false end,isReplaceInput=function()return false end}})end
  consumed.fluid.kind='FluidContainer'
  function consumed.fluid:getOwner()return self.owner or consumed end
 end
 if options.fixedWaiting then
  function player:getVehicle()end
  function square:DistToProper()return self.fixtureDistance or 1 end
  for _,source in ipairs(worldSources)do function source:getVehiclePart()end end
  function PZSurvivorToolkit.ActionQueueItemEditAdapters.fixedStorage(source,actor)
   if actor==player and source.adjacent then return source:getParent(),source:getSourceGrid()end
  end
 end
 if options.routedBag then
  local outputBag=item(40,root)
  outputBag.kind='InventoryContainer'
  function outputBag:getFullType()return 'Base.Bag_Schoolbag'end
  function outputBag:getInventory()return bag end
  function root:getItemWithID(id)return self.items[id]end
  function player:getVehicle()end
  bag.fixtureWorn=true;bag.fixtureOccupied=5
  function bag:getEffectiveCapacity()return 10 end
  panel.outputDestination={mode='bag',bagId=outputBag.id,bagType=outputBag:getFullType()}
  function PZSurvivorToolkit.ActionQueueItemEditAdapters.directWornContainer(c,actor)
   return c==bag and actor==player and bag.fixtureWorn
  end
  local result={getItemType=function()return 'base:normal'end,getActualWeight=function()return 1 end,
   getCount=function()return 1 end}
  for _,name in ipairs({'getObsolete','hasComponents','getLuaCreate','getItemConfig','getItemConfigKey'})do
   result[name]=function()return false end
  end
  local output={getResourceType=function()return ResourceType.Item end,getIntAmount=function()return 1 end,
   getAmount=function()return 1 end,getPossibleResultItems=function()return list({result})end}
  for _,name in ipairs({'isVariableAmount','isApplyOnTick','isReplaceInput','hasFlag'})do output[name]=function()return false end end
  for _,script in ipairs(scripts)do
   function script:isReplace()return false end
   function script:getCreateToItemScript()end
  end
  OutputFlag={EquipSecondary='equip',SetActivated='activate'}
  function recipe:getOutputs()return list({output})end
 end
 if ordinary then panel.refreshAfterCraftBatch=nil;panel.updateCraftAction=nil end
 function logic:stopCraftAction(all)
  panel.stopAll=all==true;panel.stops=(panel.stops or 0)+1
  panel.stopModes=panel.stopModes or {};panel.stopModes[#panel.stopModes+1]=all==true
 end
 function logic:startCraftAction(action)self.startedAction=action end
 assert(not NC_VanillaInputTransfer.isDirectCraftEnabled(),'default progressive transfer was bypassed')
 if single then
  panel.craftTimes=nil;panel.progressiveCraftBatch=nil
  local quantity=options.quantity or 1
  panel:startHandcraft(false,quantity)
  assert(panel.progressiveCraftBatch and panel.progressiveCraftBatch.useVanillaTransfers
   and panel.progressiveCraftBatch.allCompatible==(options.allCompatible==true)
   and panel.craftTimes==quantity and panel.tracked,
   'ordinary single craft did not enter default progressive path')
 else assert(NC_VanillaInputTransfer.queueCurrentInputsThenReady(panel))end
 local first=independent and 2 or 1
 local transferCount=options.rootInputs and 0 or options.worldInputs and 2 or (options.onlyBorrowIngredient and 1 or 3)
 local memberCount=1+transferCount*(options.approach and 2 or 1)
 assert(#player.queue.queue==first+memberCount-1
  and #panel.ncReturnEntries==transferCount,'real transfer capture did not own preparation')
 if transferCount==3 then
 assert(not NC_ReturnToPlace.getSavedOrigin(bagTool),'stale placement displaced actual bag source')
 assert(panel.ncReturnEntries[1].originalContainer==bag and (placed.world and panel.ncReturnEntries[2].worldOrigin.x==100
  or not placed.world and panel.ncReturnEntries[2].originalContainer==bag),
  'return entries were not captured before actual pickup')
 end
 local f={root=root,bag=bag,floor=floor,square=square,player=player,panel=panel,
  bagTool=bagTool,placed=placed,consumed=consumed,scripts=scripts,transfers=player.queue.queue,worldSources=worldSources}
 if single then
  f.transfers={};f.members={};f.independent=independent
  for index=first,#player.queue.queue do
   local action=player.queue.queue[index];f.members[#f.members+1]=action
   if action.Type=='ISInventoryTransferAction'then f.transfers[#f.transfers+1]=action end
  end
  f.barrier=player.queue.queue[#player.queue.queue];return f
 end
 -- Execute only the modeled transfer effects. The barrier/craft stays unexecuted:
 -- these tests cannot establish stock UI allocation or recipe effects.
 for i=1,3 do
  local a=player.queue.queue[i];assert(a.Type=='ISInventoryTransferAction'and a.destination==root)
  a.source.items[a.item:getID()]=nil;root.items[a.item:getID()]=a.item;a.item.container=root;a.item.world=nil
 end
 assert(NC_VanillaInputTransfer.arePendingTransfersInMain(panel),'exact input IDs not picked up')
 local transfers=player.queue.queue;player.queue.queue={}
 f.transfers=transfers;return f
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
-- Reusable source-backed preparation for adapter tests. Call startSingle(),
-- pickup(f[, count]), then crossBarrier(f). Tests may inspect the panel and native
-- captured stop/callback objects without inventing progressive state themselves.
NeatNativeFixture={startSingle=function()return fixture(true)end,settle=settle}
NeatNativeFixture.startOrdinarySingle=function()return fixture(true,true)end
NeatNativeFixture.startWaitingSingle=function(approach,rootInputs)
 return fixture(true,true,{waiting=true,approach=approach,rootInputs=rootInputs})
end
function NeatNativeFixture.pickup(f,count)
 for _=1,count or #f.transfers do
  local action=table.remove(f.player.queue.queue,1)
  assert(action and action.Type=='ISInventoryTransferAction' and action.destination==f.root)
  effect(action);action.item.world=nil
 end
end
function NeatNativeFixture.crossBarrier(f)
 local barrier=f.player.queue.queue[1]
 assert(barrier==f.barrier and barrier.Type=='NC_InputTransferWait')
 barrier:perform()
 assert(table.remove(f.player.queue.queue,1)==barrier and barrier.performed)
 return f.player.queue.queue[1]
end
function NeatNativeFixture.installAdapter(source)
 assert(neatAdapterBootstrap and not NC_CraftActionPanel)
 -- Check the same physical files the adapter reads. Callback identity and
 -- the public runWith/beginAddingActions queue contract are modeled below.
 function getModFileReader(mod,path)return neatSourceReader(path,mod)end
 function getGameFilesInput(path)return neatSourceReader(path)end
 adapterProof={matches=neatProof.matches,closure=function(fn)return type(fn)=='function'and not foreignReturnClosures[fn]end}
 function adapterProof.captureBindings(watch)
  local records={}
  for _,entry in ipairs(watch)do
   for _,key in ipairs(entry.keys)do records[#records+1]={entry.owner,key,entry.owner[key]}end
  end
  return function()
   for _,entry in ipairs(records)do if entry[1][entry[2]]~=entry[3]then return false end end
   return true
  end
 end
 local behavior,observer,putBackBehavior
 local ticks={}
 Events.OnTick.Add=function(callback)ticks[#ticks+1]=callback end
 PZSurvivorToolkit={Settings={actionQueue=function()return true end},ActionQueuePolicy={
  addContainerResources=function(resources,c)
   assert(type(resources.targets)=='table'and type(resources.itemTypes)=='table','transfer resources need both maps')
   resources.containerOwners=resources.containerOwners or {};resources.containerOwners[c]=true
  end,
  isOrdinaryTransfer=function(action)
   return action.srcContainer and action.destContainer and action.srcContainer:getType()~='floor'
    and action.destContainer:getType()~='floor' and not action.fixtureUnsupportedTransfer
  end,
  matchesNeatTransferBinding=function(action,stop,placedPickup)
   return action.stop==stop and not action.fixtureChangedNativeBinding
    and (action.srcContainer:getType()~='floor' or placedPickup==true)
  end},
  ActionQueueCraft={matchesHandcraftBinding=function(action)return not action.fixtureChangedNativeBinding end},
  ActionQueueApproach={isContainer=function(action,source,actor)
   return action.fixtureApproach==true and not action.fixtureChangedApproach
    and action.fixtureContainer==source and action.character==actor
  end},
  ActionQueueLifecycle={registerObserver=function(name,value)
   assert(name=='toolkit.neat-reader-returns');observer=value;return true
  end},
  ActionQueueSettlement={observePlannedReturns=function()return true end},
  ActionQueueItemEditAdapters={registerSourceFactory=function(owner,key,value)return owner[key]==value end,
   worldContainer=function(storage)
    if storage.adjacent then return storage.fixtureNested and {storage,storage.fixtureNested} or {storage}end
   end},
  ActionQueueAcknowledgements={},ActionQueueDefinitions={registerBehavior=function(name,value)
   if name=='compat.neat-putback'then putBackBehavior=value
   else assert(name=='compat.neat-progressive-single');behavior=value end
  end},ActionQueueOperations={}}
 local operations=PZSurvivorToolkit.ActionQueueOperations
 function operations.runWith(token,fn,...)
  local previous=adapterToken;adapterToken=token
  local ok,result=pcall(fn,...);adapterToken=previous
  if not ok then error(result)end;return result
 end
 -- Same contiguous-token bounds and split-token refusal as the production API.
 function operations.bounds(queue,action)
  local index=queue:indexOf(action);if index==-1 then return end
  local token=action.toolkitQueueOperation;if not token then return index,index end
  local first,last=index,index
  while first>1 and queue.queue[first-1].toolkitQueueOperation==token do first=first-1 end
  while last<#queue.queue and queue.queue[last+1].toolkitQueueOperation==token do last=last+1 end
  for i,member in ipairs(queue.queue)do
   if (i<first or i>last)and member.toolkitQueueOperation==token then return end
  end
  return first,last
 end
 function operations.performNativeContinuation(action,fn,...)return fn(action,...)end
 local acknowledgements=PZSurvivorToolkit.ActionQueueAcknowledgements
 function acknowledgements.capture(action)
  local receipt=craftReceipts[action]
  local queue=action.character.queue
  if receipt and receipt.native==action.action and queue.current==action and queue.queue[1]==action then return receipt end
 end
 function acknowledgements.state(action,receipt)
  if acknowledgements.capture(action)==receipt then return receipt.state end
 end
 assert(loadstring(neatTransferObserversSource,'@ActionQueueTransfers.lua'))()
 local adapter=assert(loadstring(source,'@ActionQueueNeatCraft.lua'))()
 assert(adapter.install(),'adapter rejected the explicitly scoped behavior fixture')
 assert(behavior and observer and #ticks==2)
 return behavior,adapter,observer,ticks,putBackBehavior
end
function adapterBatchCancellation(source,client)
 neatFixtureClient=client
 local behavior,adapter=NeatNativeFixture.installAdapter(source)
 local toolkit=PZSurvivorToolkit
 toolkit.ActionQueueCraft.plainHandcraftResources=function(recipe)return recipe end
 toolkit.ActionQueuePolicy.editUnchanged=function(queue,snapshot)return queue.queue==snapshot end
 local waiting=fixture(true,true,{waiting=true,quantity=2})
 local w=waiting.player.queue
 assert(behavior.inspect(waiting.barrier).cancelOperation and behavior.inspect(waiting.barrier,{movePlanning=true}).waitingOrder)
 waiting.barrier.toolkitQueueOperation.toolkitCancelled=true
 for i=#w.queue,2,-1 do table.remove(w.queue,i):forceCancel()end
 assert(w.queue[1]==waiting.independent and #w.queue==1 and not waiting.panel.craftTimes)
 assert(waiting.bag.items[1]==waiting.bagTool and waiting.bag.items[2]==waiting.placed
  and waiting.bag.items[3]==waiting.consumed and not NC_VanillaInputTransfer.isReturningInputs(waiting.player),
  'waiting batch cancellation paid inputs or queued return work')

 local allWaiting=fixture(true,true,{waiting=true,quantity=3,allCompatible=true})
 local wait=allWaiting.barrier
 local allQueue=allWaiting.player.queue
 assert(behavior.inspect(wait).cancelOperation and behavior.inspect(wait,{movePlanning=true}).waitingOrder)
 local ids=allWaiting.panel.ncPendingTransferIds
 allWaiting.panel.ncPendingTransferIds={}
 assert(not behavior.inspect(wait).cancelOperation,'replacement preparation IDs retained ALL cancellation')
 allWaiting.panel.ncPendingTransferIds=ids
 local carried=allWaiting.bag.isInCharacterInventory
 allWaiting.bag.isInCharacterInventory=function()return false end
 assert(not behavior.inspect(wait).cancelOperation,'detached source retained ALL cancellation')
 allWaiting.bag.isInCharacterInventory=carried
 assert(behavior.inspect(wait).cancelOperation)
 wait.toolkitQueueOperation.toolkitCancelled=true
 for i=#allQueue.queue,2,-1 do table.remove(allQueue.queue,i):forceCancel()end
 assert(#allQueue.queue==1 and allQueue.current==allWaiting.independent and not allWaiting.panel.craftTimes
  and allWaiting.bag.items[1]==allWaiting.bagTool and allWaiting.bag.items[2]==allWaiting.placed
  and allWaiting.bag.items[3]==allWaiting.consumed and not allWaiting.panel.logic.handcraftCreated
  and not NC_VanillaInputTransfer.isReturningInputs(allWaiting.player),
  'waiting ALL cancellation touched inputs, created a craft or lost independent work')

 local f=fixture(true,true,{quantity=2})
 NeatNativeFixture.pickup(f)
 local queue=f.player.queue;queue.current=f.barrier
 local action=NeatNativeFixture.crossBarrier(f);queue.current=action
 local tail={Type='ISReadABook',character=f.player,toolkitQueueOperation={}}
 queue.queue[2]=tail
 local native={isStarted=function()return true end}
 action.action=native;action.craftStarted=true
 action.onStartFunc(action.onStartTarget,action)
 local receipt={native=native,state='started'};craftReceipts[action]=receipt
 assert(behavior.inspect(action).interrupt=='finish-step','first iteration did not offer to finish')
 local decision={allowed=true,first=1,last=1,snapshot=queue.queue}
 assert(not adapter.requestStopAfterCraft(queue,action,{allowed=true,first=1,last=1,snapshot={}}),
  'stale decision requested cancellation')
 assert(adapter.requestStopAfterCraft(queue,action,decision))
 assert(not adapter.requestStopAfterCraft(queue,action,decision) and behavior.inspect(action).finishRequested)
 assert(not action.toolkitQueueOperation.toolkitCancelled and queue.current==action and queue.queue[2]==tail
  and f.panel.craftTimes==2 and f.root.items[3]==f.consumed,'request prematurely touched active work')
 -- Model native recipe payment. Run the exact Neat completion callback;
 -- a positive lifecycle scope is the only permission to decline its next iteration.
 local remaining=item(4,f.root)
 local output=item(5,f.root)
 f.root.items[3]=nil;f.consumed.container=nil;receipt.state='completed'
 toolkit.ActionQueueLifecycle.current=function(actor)if actor==f.player then return action end end
 action.onCompleteFunc(action.onCompleteTarget)
 toolkit.ActionQueueLifecycle.current=function()end
 assert(not f.panel.craftTimes and not f.panel.progressiveCraftBatch and f.panel.logic.handcraftCreated==1
  and f.panel.stops==1 and not f.panel.stopAll and queue.queue[2]==tail and #queue.queue==2,
  'native completion lost the paid iteration or scheduled a second one')
 assert(f.root.items[4]==remaining and f.root.items[5]==output and not f.root.items[3])
 assert(NC_VanillaInputTransfer.isReturningInputs(f.player))
 assert(table.remove(queue.queue,1)==action and table.remove(queue.queue,1)==tail)
 queue.current=nil
 local returns=settle(f)
 assert(#returns==2 and f.bag.items[1]==f.bagTool and f.bag.items[2]==f.placed,
  'native early finish lost the original tool destinations')
 assert(f.root.items[4]==remaining and f.root.items[5]==output and #queue.queue==0)
end
function adapterLaterBatchCancellation(source,allCompatible,ordered)
 neatFixtureClient=true
 local behavior,adapter=NeatNativeFixture.installAdapter(source)
 local toolkit=PZSurvivorToolkit
 toolkit.ActionQueueCraft.plainHandcraftResources=function(recipe)return recipe end
 toolkit.ActionQueuePolicy.editUnchanged=function(queue,snapshot)return queue.queue==snapshot end
 local f=fixture(true,true,{quantity=3,allCompatible=allCompatible,waiting=ordered})
 local queue=f.player.queue
 if allCompatible and not ordered then
  assert(not behavior.inspect(f.barrier).cancelOperation,'ALL preparation without a live queue head gained an edit permission')
 end
 toolkit.ActionQueueLifecycle.current=function(actor)if actor==f.player then return queue.current end end
 if ordered then
  local move=behavior.inspect(f.barrier,{movePlanning=true})
  assert(move.waitingOnlyMove and move.movedBatchAnchor==f.barrier,'stock waiting batch lost its complete move scope')
  assert(adapter.keepMovedBatchPosition(queue,move.movedBatchAnchor))
  assert(table.remove(queue.queue,1)==f.independent);queue.current=nil
 end
 NeatNativeFixture.pickup(f)
 queue.current=f.barrier
 local first=NeatNativeFixture.crossBarrier(f);queue.current=first
 first.onStartFunc(first.onStartTarget,first)
 local token=first.toolkitQueueOperation
 local firstOutput=item(4,f.root)
 local secondInput=item(5,ordered and f.bag or f.root)
 local thirdInput=item(6,f.root)
 if allCompatible then
  function secondInput:getFullType()return 'Base.TreeBranch2'end
  function thirdInput:getFullType()return 'Base.TreeBranch2'end
  assert(f.panel.progressiveCraftBatch.selectedRemaining==0,'stock ALL did not exhaust the selected phase')
 end
 f.root.items[3]=nil;f.consumed.container=nil
 f.scripts[3].item=secondInput
 local applied=list({f.bagTool,f.placed,secondInput})
 f.panel.logic:getRecipeData().getAllInputItems=function()return applied end
 local earlier={Type='ISReadABook',character=f.player,toolkitQueueOperation={}}
 queue.queue[2]=earlier
 first.onCompleteFunc(f.panel)
 assert(f.panel.craftTimes==2 and f.panel.logic.handcraftCreated==1
  and queue.queue[ordered and 3 or 2]==earlier
  and queue.queue[ordered and 2 or 3].Type=='NC_InputTransferWait','stock resolver lost its queue position')
 table.remove(queue.queue,1);if not ordered then table.remove(queue.queue,1)end
 local resolve=queue.queue[1];queue.current=resolve;resolve:perform();table.remove(queue.queue,1)
 if ordered then
  local pickup=table.remove(queue.queue,1)
  assert(pickup.Type=='ISInventoryTransferAction' and pickup.item==secondInput
   and pickup.toolkitQueueOperation==token and queue.queue[2]==earlier,'later stock pickup lost its original queue scope')
  local ready=queue.queue[1];queue.current=ready;ready:perform();table.remove(queue.queue,1)
  assert(queue.queue[1].Type=='NC_InputTransferWait'and queue.queue[1]~=ready
   and queue.queue[1].toolkitQueueOperation==token and queue.queue[2]==earlier,
   'stock transfer confirmation retry fell behind independent reading')
  effect(pickup)
 end
 local ready=queue.queue[1];queue.current=ready;ready:perform();table.remove(queue.queue,1)
 if ordered then assert(queue.queue[2]==earlier,'later allocated craft fell behind the original reader')end
 local second=queue.queue[1];queue.current=second
 assert(second~=first and second.toolkitQueueOperation==token and second.items==applied
  and f.panel.logic.handcraftCreated==2,'later craft was not rebound to its concrete inputs')
 second.onStartFunc(second.onStartTarget,second)
 second.action={isStarted=function()return true end};second.craftStarted=true
 local receipt={native=second.action,state='started'};craftReceipts[second]=receipt
 assert(behavior.inspect(second).interrupt=='finish-step' and behavior.inspect(second).items[5]
  and not behavior.inspect(second).items[3],'later craft still describes the first allocation')
 if allCompatible then
  assert(behavior.inspect(second).itemTypes['Base.TreeBranch2'])
  local resolve=f.panel.onNCProgressiveResolveReady
  f.panel.onNCProgressiveResolveReady=function()end
  assert(not behavior.inspect(second),'replaced compatible selector kept cancellation authority')
  f.panel.onNCProgressiveResolveReady=resolve
  local carried=f.bag.isInCharacterInventory
  f.bag.isInCharacterInventory=function()return false end
  assert(not behavior.inspect(second).cancelOperation,'missing carried origin kept cancellation authority')
  f.bag.isInCharacterInventory=carried
 end
 second.items=list({f.bagTool,f.placed,thirdInput})
 assert(not behavior.inspect(second).cancelOperation,'admitted a substituted later input')
 second.items=applied
 local tail=ordered and earlier or {Type='ISReadABook',character=f.player,toolkitQueueOperation={}}
 queue.queue[2]=tail
 assert(adapter.requestStopAfterCraft(queue,second,{allowed=true,first=1,last=1,snapshot=queue.queue}))
 assert(not token.toolkitCancelled and f.root.items[5]==secondInput)
 local secondOutput=item(7,f.root)
 f.root.items[5]=nil;secondInput.container=nil;receipt.state='completed'
 second.onCompleteFunc(f.panel)
 assert(not f.panel.progressiveCraftBatch and not f.panel.craftTimes
  and f.panel.logic.handcraftCreated==2 and queue.queue[2]==tail and #queue.queue==2)
 assert(f.root.items[4]==firstOutput and f.root.items[7]==secondOutput and f.root.items[6]==thirdInput)
 assert(NC_VanillaInputTransfer.isReturningInputs(f.player))
 table.remove(queue.queue,1);assert(table.remove(queue.queue,1)==tail);queue.current=nil
 assert(#settle(f)==2 and f.bag.items[1]==f.bagTool and f.bag.items[2]==f.placed)
end
function adapterMergedPreparation(source,nativeMerge,client,finalGroup,multi,readyOutcome,world,ordered)
 neatFixtureClient=client
 assert(loadstring(nativeMerge,'@ISInventoryTransferAction.lua'))()
 table.wipe=function(value)for key in pairs(value)do value[key]=nil end end
 round=function(value)return value end
 local behavior,adapter,observer=NeatNativeFixture.installAdapter(source)
 local toolkit=PZSurvivorToolkit
 toolkit.ActionQueueCraft.plainHandcraftResources=function(recipe)return recipe end
 toolkit.ActionQueuePolicy.editUnchanged=function(queue,snapshot)return queue.queue==snapshot end
 local f=fixture(true,true,{quantity=3,allCompatible=true,waiting=ordered})
 local queue=f.player.queue
 toolkit.ActionQueueLifecycle.current=function(actor)if actor==f.player then return queue.current end end
 if ordered then
  local move=behavior.inspect(f.barrier,{movePlanning=true})
  assert(move.movedBatchAnchor==f.barrier and adapter.keepMovedBatchPosition(queue,f.barrier))
  assert(table.remove(queue.queue,1)==f.independent);queue.current=nil
 end
 NeatNativeFixture.pickup(f)
 queue.current=f.barrier
 local craft=NeatNativeFixture.crossBarrier(f);queue.current=craft
 craft.onStartFunc(craft.onStartTarget,craft)
 local token=craft.toolkitQueueOperation
 f.root.items[3]=nil;f.consumed.container=nil
 local output=item(4,f.root)
 local separate,mixed=world=='separate',world=='mixed'
 local storage=world and worldShelf(f.square,1)or f.bag
 local secondSource=(separate or mixed)and worldShelf(f.square,2)or storage
 local inputs={item(5,storage),item(6,separate and secondSource or storage),item(7,storage)}
 if multi then
  inputs[4]=item(8,storage)
  f.scripts:add({getResourceType=function()return ResourceType.Item end,hasConsumeFromItem=function()return false end})
 end
 if mixed then
  inputs[5]=item(9,secondSource)
  f.scripts:add({getResourceType=function()return ResourceType.Item end,hasConsumeFromItem=function()return false end})
 end
 for i,input in ipairs(inputs)do
  local lite=multi and (i==2 or i==4)
  function input:getFullType()
   if mixed and i==5 then return 'Base.Twine'end
   if separate then return ({'Base.TreeBranch2','Base.Nails','Base.Screws'})[i]end
   return lite and 'Base.Nails'or 'Base.TreeBranch2'
  end
  function input:getWeight()return lite and 0.02 or 1 end
  f.scripts[i].item=input
 end
 local applied=list(inputs)
 f.panel.logic:getRecipeData().getAllInputItems=function()return applied end
 local tail={Type='ISReadABook',character=f.player,toolkitQueueOperation={}}
 if ordered then queue.queue[2]=tail end
 craft.onCompleteFunc(f.panel)
 table.remove(queue.queue,1)
 if not ordered then queue.queue[2]=tail end
 local resolve=queue.queue[1];queue.current=resolve;resolve:perform();table.remove(queue.queue,1)
 local executor,wait=queue.queue[1],queue.queue[#inputs+1]
 local following=mixed and queue.queue[#inputs]
 assert(queue.queue[#inputs+2]==tail,'stock resolve failed to preserve the original queued reader')
 queue.current=executor
 assert(wait.Type=='NC_InputTransferWait'and wait.toolkitQueueOperation==token)
 for index,input in ipairs(inputs)do
  local action=queue.queue[index]
  assert(action.item==input)
  action.maxTime=30
 end
 local function finishLaterWait(finalTransfer)
  queue.current=wait;wait.action={}
  local function canCancelReady()
   local contract=behavior.inspect(wait)
   return contract and contract.cancelOperation and contract.preparationFinish and not contract.finishPickupGroup
  end
  if readyOutcome=='unproved-ready'then
   assert(not canCancelReady(),'delivery without successful native receipt admitted wait cancellation')
   return
  end
  assert(canCancelReady(),'paid late pickups did not qualify their original wait')
  local callback=wait.onCompleteFunc
  wait.onCompleteFunc=function()end
  assert(not canCancelReady(),'a replaced wait continuation retained cancellation')
  wait.onCompleteFunc=callback
  local paid=inputs[#inputs]
  f.root.items[paid.id]=nil
  assert(not canCancelReady(),'missing paid pickup retained wait cancellation')
  f.root.items[paid.id]=paid
  local getFullType=paid.getFullType
  paid.getFullType=function()return 'Base.Hammer'end
  assert(not canCancelReady(),'changed exact pickup type retained wait cancellation')
  paid.getFullType=getFullType
  local native=finalTransfer.action
  finalTransfer.action={}
  assert(not canCancelReady(),'replaced native singleton allocation retained wait cancellation')
  finalTransfer.action=native
  storage.adjacent=false;secondSource.adjacent=false
  assert(canCancelReady(),'location of former sources blocked the already paid wait')
  if readyOutcome=='cancel-ready'then
   queue.toolkitGroupCancel={action=wait,token=token}
   token.toolkitCancelled=true
  end
  wait:perform()
  assert(wait.performed and queue.queue[#queue.queue]==tail and f.root.items[4]==output,
   'late ready wait changed prior output or independent reading')
  for _,input in ipairs(inputs)do assert(f.root.items[input.id]==input,'late ready wait lost a paid input')end
  if readyOutcome=='cancel-ready'then
   assert(f.panel.logic.handcraftCreated==1 and #queue.queue==2 and f.panel.stopAll
    and not f.panel.craftTimes and not f.panel.ncPendingTransferIds
    and not NC_VanillaInputTransfer.isReturningInputs(f.player),'cancelled wait started new work or retained its panel batch')
  else
   assert(f.panel.logic.handcraftCreated==2,'observed later preparation altered native continuation')
  end
 end
 local function payGroup()
  local group=table.remove(executor.queueList,1)
  for _,member in ipairs(group.items)do
   executor.item=member
   effect(executor)
  end
 end
 if separate then
  local current,pending=queue.queue[2],queue.queue[3]
  local function start(action,id)
   queue.current=action
   action.action={isStarted=function()return true end};action.started=true;action.transactionId=client and id or 0
   action:checkQueueList()
   assert(#action.queueList==1 and #action.queueList[1].items==1,'stock merged distinct world sources')
  end
  local function pay(action)
   table.remove(action.queueList,1);effect(action)
   action.started=false;action.transactionId=0
  end
  local function allowed()
   local contract=behavior.inspect(current)
   local waiting=behavior.inspect(wait)
   return contract and contract.cancelOperation and contract.preparationFinish and not contract.finishPickupGroup
    and waiting and waiting.cancelWaiting
  end
  start(executor,1)
  transactionStates[1]='completed'
  assert(observer.begin(executor,'perform'),'separate later pickup missing native receipt')
  pay(executor);table.remove(queue.queue,1)
  start(current,2)
  assert(not allowed(),'paid endpoint without native perform receipt qualified cancellation')
  observer.finish(executor,'perform',true)
  assert(allowed(),'exact separate late pickup did not qualify')
  local ids=f.panel.ncPendingTransferIds
  ids[3]=ids[2]
  assert(not allowed(),'changed pending selection kept cancellation')
  ids[3]=inputs[3].id
  f.root.items[inputs[1].id]=nil
  assert(not allowed(),'missing paid prefix kept cancellation')
  f.root.items[inputs[1].id]=inputs[1]
  storage.parent.slot=nil
  assert(not allowed(),'detached pending shelf kept cancellation')
  storage.parent.slot=storage
  secondSource.parent.index=99
  assert(not allowed(),'changed active world source kept cancellation')
  secondSource.parent.index=2
  pending.action={}
  assert(not allowed(),'already allocated pending pickup kept cancellation')
  pending.action=nil
  if client then
   transactionStates[2]='rejected'
   assert(not allowed(),'rejected active Host pickup kept cancellation')
   transactionStates[2]=nil
  end
  assert(allowed())
  if readyOutcome and readyOutcome~='cancel'then
   transactionStates[2]='completed';assert(observer.begin(current,'perform'))
   pay(current);observer.finish(current,'perform',true);table.remove(queue.queue,1)
   start(pending,3);transactionStates[3]='completed';assert(observer.begin(pending,'perform'))
   pay(pending);observer.finish(pending,'perform',readyOutcome~='unproved-ready');table.remove(queue.queue,1)
   finishLaterWait(pending)
   return
  end
  queue.toolkitGroupCancel={action=current,token=token};token.toolkitCancelled=true
  pay(current)
  assert(table.remove(queue.queue,2)==pending);pending:forceCancel()
  assert(table.remove(queue.queue,2)==wait);wait:forceCancel()
  assert(table.remove(queue.queue,1)==current and queue.queue[1]==tail and #queue.queue==1
   and f.root.items[4]==output and f.root.items[5]==inputs[1]and f.root.items[6]==inputs[2]
   and storage.items[7]==inputs[3]and f.panel.logic.handcraftCreated==1 and not f.panel.craftTimes
   and not NC_VanillaInputTransfer.isReturningInputs(f.player),'separate cancellation changed paid effects or independent reading')
  return
 end
 local native={isStarted=function()return true end}
 executor.action=native;executor.started=true
 executor.transactionId=client and 1 or 0
 if client then
  executor:checkQueueList()
  transactionStates[1]='rejected'
  assert(not observer.begin(executor,'perform'),'Host refusal was treated as paid')
  transactionStates[1]='completed'
 end
 assert(observer.begin(executor,'perform'),'first original group was not observed')
 if not client then executor:checkQueueList()end
 local waitIndex=mixed and 3 or 2
 assert(#executor.queueList==3 and #queue.queue==waitIndex+1 and queue.queue[waitIndex]==wait
  and queue.queue[waitIndex+1]==tail and (not mixed or queue.queue[2]==following))
 payGroup()
 executor.item=executor.queueList[1].items[1];executor.transactionId=client and 2 or 0
 observer.finish(executor,'perform',true)
 local decision={allowed=true,first=1,last=waitIndex,mode='finish-neat-pickup-group',snapshot=queue.queue}
 local function canCancel()
  local contract=behavior.inspect(executor)
  return contract and contract.finishPickupGroup
 end
 local groups=executor.queueList
 if mixed and readyOutcome then
  for index=2,3 do
   if client then transactionStates[index]='completed'end
   assert(observer.begin(executor,'perform'))
   payGroup()
   if groups[1]then
    executor.item=groups[1].items[1];executor.transactionId=client and index+1 or 0
   else
    executor.started=false;executor.transactionId=0
   end
   observer.finish(executor,'perform',true)
  end
  assert(table.remove(queue.queue,1)==executor and queue.queue[1]==following and queue.queue[2]==wait)
  queue.current=following
  following.action=native;following.started=true;following.transactionId=client and 4 or 0
  local function canCancelSingleton()
   local contract=behavior.inspect(following)
   return contract and contract.cancelOperation and contract.preparationFinish and not contract.finishPickupGroup
  end
  assert(canCancelSingleton()and behavior.inspect(wait).cancelWaiting,'settled merged run did not qualify the next singleton')
  f.root.items[inputs[4].id]=nil
  assert(not canCancelSingleton(),'unsettled member of a merged group qualified the next singleton')
  f.root.items[inputs[4].id]=inputs[4]
  if client then transactionStates[4]='completed'end
  assert(observer.begin(following,'perform'))
  table.remove(following.queueList,1);effect(following)
  following.started=false;following.transactionId=0
  observer.finish(following,'perform',readyOutcome~='unproved-ready')
  table.remove(queue.queue,1)
  finishLaterWait(following)
  return
 end
 if readyOutcome then
  if client then transactionStates[2]='completed'end
  assert(observer.begin(executor,'perform'))
  payGroup()
  executor.item=groups[1].items[1];executor.transactionId=client and 3 or 0
  observer.finish(executor,'perform',true)
  assert(not behavior.inspect(wait).preparationFinish,'pending barrier was treated as active')
  if client then transactionStates[3]=readyOutcome=='rejected'and 'rejected'or 'completed'end
  local observed=observer.begin(executor,'perform')
  assert((observed==true)==(readyOutcome~='rejected'))
  payGroup()
  executor.started=false;executor.transactionId=0
  if observed then observer.finish(executor,'perform',readyOutcome~='failed')end
  table.remove(queue.queue,1);queue.current=wait;wait.action={}
  local function canCancelReady()
   local contract=behavior.inspect(wait)
   return contract and contract.cancelOperation and contract.preparationFinish and not contract.finishPickupGroup
  end
  if readyOutcome=='failed'or readyOutcome=='rejected'then
   assert(not canCancelReady(),'physical delivery without a paid receipt retained cancellation')
   return
  end
  assert(canCancelReady()and f.panel.queuedCraftActions[craft],'previous completed craft denied the local wait')
  if world then
   storage.adjacent=false
   assert(canCancelReady(),'unreachable former source blocked cancellation after final settlement')
   storage.adjacent=true
  end
  local callback=wait.onCompleteFunc
  wait.onCompleteFunc=function()end
  assert(not canCancelReady(),'replaced continuation retained cancellation')
  wait.onCompleteFunc=callback
  local last=inputs[multi and 3 or #inputs]
  f.root.items[last:getID()]=nil
  assert(not canCancelReady(),'missing paid pickup retained cancellation')
  f.root.items[last:getID()]=last
  assert(canCancelReady())
  if readyOutcome=='continue'then
   wait:perform()
   assert(wait.performed and f.panel.logic.handcraftCreated==2 and f.root.items[4]==output,
    'unchanged native continuation failed after observed final settlement')
   return
  end
  queue.toolkitGroupCancel={action=wait,token=token}
  token.toolkitCancelled=true
  wait:perform()
  assert(wait.performed and f.panel.logic.handcraftCreated==1 and f.root.items[4]==output
   and queue.queue[2]==tail and #queue.queue==2 and f.panel.stops==2 and f.panel.stopAll
   and not f.panel.craftTimes and not f.panel.ncPendingTransferIds
   and not NC_VanillaInputTransfer.isReturningInputs(f.player),
   'cancelling the continuation lost a paid effect, created a craft, or touched the reader')
  for _,input in ipairs(inputs)do
   assert(f.root.items[input:getID()]==input and not storage.items[input:getID()])
  end
  return
 end
 if finalGroup then
  if client then transactionStates[2]='completed'end
  assert(observer.begin(executor,'perform'))
  payGroup()
  executor.item=groups[1].items[1];executor.transactionId=client and 3 or 0
  observer.finish(executor,'perform',true)
  assert(canCancel() and adapter.commitPickupGroupCancellation(queue,executor,decision)
   and #groups==1 and groups[1].items[1]==inputs[3] and f.root.items[6]==inputs[2],
   'last internal transfer cannot cancel the following craft')
  return
 end
 local head,later=groups[1],groups[2]
 local payload=head.items
 assert(#payload==(multi and 2 or 1) and (not multi or payload[2]==inputs[4]),
  'native same-type grouping did not span a distinct pending producer item')
 assert(canCancel() and behavior.inspect(wait).cancelWaiting)
 if mixed then
  assert(behavior.inspect(following).cancelWaiting,'original separate suffix did not qualify group cancellation')
  decision.last=2
  assert(not adapter.commitPickupGroupCancellation(queue,executor,decision),'the commit accepted a truncated operation')
  decision.last=waitIndex
  following.action={}
  assert(not canCancel() and not adapter.commitPickupGroupCancellation(queue,executor,decision),'allocated separate suffix was accepted')
  following.action=nil
  secondSource.parent.slot=nil
  assert(not canCancel(),'detached separate suffix was accepted')
  secondSource.parent.slot=secondSource
 end
 if world then
  storage.parent.index=2
  assert(not canCancel() and not adapter.commitPickupGroupCancellation(queue,executor,decision),
   'changed world object index retained grouped pickup cancellation')
  storage.parent.index=1
  storage.parent.slot=nil
  assert(not canCancel() and not adapter.commitPickupGroupCancellation(queue,executor,decision),
   'changed world slot retained grouped pickup cancellation')
  storage.parent.slot=storage
  storage.adjacent=false
  assert(not canCancel() and not adapter.commitPickupGroupCancellation(queue,executor,decision),
   'lost world source retained grouped pickup cancellation')
  storage.adjacent=true
 end
 if multi then
  payload[2]=inputs[3]
  assert(not canCancel() and not adapter.commitPickupGroupCancellation(queue,executor,decision))
  payload[2]=inputs[4]
 end
 groups[1]={items=payload,type=head.type,time=head.time}
 assert(not canCancel() and not adapter.commitPickupGroupCancellation(queue,executor,decision))
 groups[1]=head
 groups[3]=later
 assert(not canCancel() and not adapter.commitPickupGroupCancellation(queue,executor,decision))
 groups[3]=nil
 inputs[1].container=storage
 assert(not canCancel() and not adapter.commitPickupGroupCancellation(queue,executor,decision))
 inputs[1].container=f.root
 if client then
  transactionStates[2]='completed'
  assert(not adapter.commitPickupGroupCancellation(queue,executor,decision))
  transactionStates[2]=nil
 end
 local snapshot=decision.snapshot;decision.snapshot={}
 assert(not adapter.commitPickupGroupCancellation(queue,executor,decision))
 decision.snapshot=snapshot
 assert(groups[1]==head and groups[2]==later,'failed admission changed native groups')
 assert(adapter.commitPickupGroupCancellation(queue,executor,decision)
  and executor.queueList==groups and #groups==1 and groups[1]==head and head.items==payload
  and executor.action==native and executor.item==inputs[2] and executor.transactionId==(client and 2 or 0))
 local stops=f.panel.stops
 token.toolkitCancelled=true
 payGroup()
 if mixed then
  assert(table.remove(queue.queue,2)==following and not following.action and secondSource.items[9]==inputs[5])
  following:forceCancel()
 end
 assert(table.remove(queue.queue,2)==wait);wait:forceCancel();table.remove(queue.queue,1)
 assert(queue.queue[1]==tail and #queue.queue==1 and f.root.items[4]==output
  and f.root.items[5]==inputs[1] and f.root.items[6]==inputs[2] and storage.items[7]==inputs[3]
  and (not multi or f.root.items[8]==inputs[4] and not storage.items[8])
  and f.panel.stops==stops+1 and f.panel.stopAll and not f.panel.craftTimes
  and not NC_VanillaInputTransfer.isReturningInputs(f.player))
end

function adapterStopMaterializedPutBack(source,defer,fixed)
 neatFixtureClient=false
 local _,adapter,_,ticks,behavior=NeatNativeFixture.installAdapter(source)
 local toolkit=PZSurvivorToolkit
 local f=fixture(true,true,fixed and {worldInputs=true,fixedWaiting=true})
 local queue=f.player.queue
 if fixed then
  function f.player:isEquipped()return false end
  function f.bagTool:isFavorite()return false end
  function f.root:isRemoveItemAllowed()return true end
  f.worldSources[1].hasRoomFor=function(self)return not self.full end
 else
  local bagItem=item(41,f.root)
  function bagItem:getItemContainer()return f.bag end
  function f.bag:getContainingItem()return bagItem end
 end
 NeatNativeFixture.pickup(f)
 queue.current=f.barrier
 local craft=NeatNativeFixture.crossBarrier(f);queue.current=craft
 craft.onStartFunc(craft.onStartTarget,craft)
 f.root.items[3]=nil;f.consumed.container=nil
 local output=item(4,f.root)
 craft.onCompleteFunc(f.panel)
 table.remove(queue.queue,1);queue.current=nil
 for _=1,3 do NC_VanillaInputTransfer.onReturnTick()end
 local job=assert(NC_VanillaInputTransfer.activeReturnJobs[f.player])
 local ret=assert(queue.queue[1]);queue.current=ret
 assert(job.pending.action==ret and ret.item==f.bagTool)
 local oldOrigin=assert(NC_ReturnToPlace.getSavedContainerOrigin(ret.item))
 ret.started=true;ret.action={isStarted=function()return true end,finished=function()return false end,
  isForceComplete=function()return false end}
 function ret:forceStop()self.forceStopped=true end
 local stop, stopEntered
 local originalStop=ret.stop
 toolkit.ActionQueueLifecycle.runStop=function(action, callback, ...)
  assert(action==ret and callback==originalStop and stop.validate(ret))
  stopEntered=true
  return callback(action,...)
 end
 toolkit.ActionQueueLifecycle.prepareStop=function(q,action,reason,scope,options)
  assert(q==queue and action==ret and reason=='cancel'and scope=='action'and options.guarded)
  if options.admit and not options.admit()then return false end
  stop=options;return true
 end
 toolkit.ActionQueueLifecycle.hasNativeStopBridge=function()return true end
 toolkit.ActionQueuePolicy.matchesTransferCompletionBinding=function(action,callback,wrapped,original)
  return action.onCompleteFunc==callback and not action.fixtureChangedNativeBinding
   and (not wrapped or action.stop==wrapped and original==originalStop)
 end
 toolkit.ActionQueuePolicy.editUnchanged=function(q,snapshot)return q.queue==snapshot end
 local decision={allowed=true,first=1,last=1,snapshot=queue.queue}
 assert(behavior.matches(ret))
 ret.fixtureChangedNativeBinding=true
 assert(not behavior.inspect(ret).cancelOperation)
 ret.fixtureChangedNativeBinding=nil
 neatFixtureClient=true;ret.transactionId=7
 assert(not behavior.inspect(ret).cancelOperation and not adapter.requestKeepPutBack(queue,ret,decision),
  'a sent return became a keep request')
 neatFixtureClient=false;ret.transactionId=0
 local tail={Type='ISReadABook',character=f.player,toolkitQueueOperation={}}
 local volume={Type='ISRadioAction',character=f.player,toolkitQueueOperation={}}
 local foreign={character=f.player,action={}}
 queue.queue[2]=tail
 assert(behavior.inspect(ret).interrupt=='audited-stop')
 if fixed then
  f.worldSources[1].full=true
  assert(not behavior.inspect(ret,{movePlanning=true}).deferPutBack,'full fixed destination remained movable')
  f.worldSources[1].full=false
  f.square.fixtureDistance=2
  assert(not behavior.inspect(ret).cancelOperation,'distant furniture kept the active edit contract')
  f.square.fixtureDistance=1
 end
 if defer then
  function f.player:isDead()return false end
  function f.player:isAsleep()return false end
  queue.queue[3]=volume
  toolkit.ActionQueuePolicy.evaluateMove=function(q,action,target,after)
   assert(q==queue and q.current==action and q.queue[1]==action and q.queue[2]==tail
    and #q.queue==3 and q.queue[3]==target and target==volume and after)
   return decision
  end
  decision.mode='defer-neat-putback'
  decision.allowed=false
  assert(not adapter.requestDeferPutBack(queue,ret,volume,true)
   and not ret.forceStopped and not stop and job.pending.action==ret,
   'failed final admission interrupted the native transfer')
  decision.allowed=true
  assert(behavior.inspect(ret,{movePlanning=true}).deferPutBack)
  neatFixtureClient=true;ret.transactionId=7
  assert(not adapter.requestDeferPutBack(queue,ret,volume,true))
  neatFixtureClient=false;ret.transactionId=0
  assert(adapter.requestDeferPutBack(queue,ret,volume,true))
  queue.queue[4]=foreign
  local token=tail.toolkitQueueOperation
  tail.toolkitQueueOperation={}
  assert(stop.validate(ret),'changing the tail invalidated the already requested native stop')
  tail.toolkitQueueOperation=token
 else
  assert(adapter.requestKeepPutBack(queue,ret,decision))
 end
 assert(ret.forceStopped and stop.validate(ret) and job.pending.action==ret,
  'request skipped the obligation before the stock transfer stopped')
 local previous=job.pending
 job.pending={entry=previous.entry,action=ret}
 assert(not stop.validate(ret),'replaced stock worker admission remained valid')
 job.pending=previous
 ret:stop();stop.cleanup(ret);stop.release(ret)
 assert(stopEntered and ret.stop==originalStop)
 local returnIndex=defer and 1 or 2
 assert(not job.pending and job.index==returnIndex and f.root.items[1]==f.bagTool
  and NC_ReturnToPlace.getSavedContainerOrigin(ret.item)==oldOrigin and queue.queue[2]==tail)
 table.remove(queue.queue,1);queue.current=tail;tail.action={}
 -- Stock normally abandons the job after 900 busy ticks. In this fixture
 -- ticks run in registration order, with the original worker before Toolkit.
 for _=1,defer and 905 or 4 do for _,callback in ipairs(ticks)do callback()end end
 assert(#queue.queue==(defer and 3 or 1) and queue.queue[1]==tail and job.index==returnIndex
  and NC_VanillaInputTransfer.activeReturnJobs[f.player]==job and not job.pending)
 table.remove(queue.queue,1)
 if defer then
  assert(queue.queue[1]==volume,'stop lost a captured pending action')
  queue.current=volume;volume.action={}
  for _=1,905 do for _,callback in ipairs(ticks)do callback()end end
  assert(NC_VanillaInputTransfer.activeReturnJobs[f.player]==job and job.busyTicks==0
   and job.index==returnIndex and not job.pending,'grace ended at the first crossed action')
  table.remove(queue.queue,1)
  assert(queue.queue[1]==foreign,'stop lost work queued after the gesture')
  queue.current=foreign
  for _,callback in ipairs(ticks)do callback()end
  assert(job.busyTicks==1,'unrelated work borrowed the captured tail grace')
  table.remove(queue.queue,1)
 end
 queue.current=nil
 local returns=settle(f)
 local first,second=f.bag,f.bag
 if fixed then first,second=f.worldSources[1],f.worldSources[2]end
 assert(#returns==(defer and 2 or 1) and second.items[2]==f.placed and f.root.items[4]==output)
 if defer then
  assert(returns[1]~=ret and returns[1].item==ret.item and returns[1].destContainer==ret.destContainer
   and first.items[1]==f.bagTool)
 else
  assert(f.root.items[1]==f.bagTool)
 end
end
function adapterStopMaterializedPlacement(source, hostOutcome, defer, unreviewedDrop)
 neatFixtureClient=false
 -- The full mod pack wraps both base callbacks while leaving stock stop intact.
 for _,name in ipairs({'isValid','complete'})do
  local original=ISDropWorldItemAction[name]
  local wrapper=function(self)return original(self)end
  ISDropWorldItemAction[name]=wrapper;foreignReturnClosures[wrapper]=true
 end
 local _,adapter,_,ticks,behavior=NeatNativeFixture.installAdapter(source)
 -- SaucedCarts installs its base constructor wrapper on game start.
 local originalNew=ISDropWorldItemAction.new
 ISDropWorldItemAction.new=function(...)return originalNew(...)end
 foreignReturnClosures[ISDropWorldItemAction.new]=true
 local toolkit=PZSurvivorToolkit
 local f=fixture(true,true,{placedWaiting=true})
 local queue=f.player.queue
 function f.player:isDead()return false end
 function f.player:isAsleep()return false end
 function f.player:getVehicle()return nil end
 function f.player:isEquipped()return false end
 function f.square:isBlockedTo()return self.blocked==true end
 function f.square:getTotalWeightOfItemsOnFloor()return self.floorWeight or 0 end
 NeatNativeFixture.pickup(f)
 queue.current=f.barrier
 local craft=NeatNativeFixture.crossBarrier(f);queue.current=craft
 craft.onStartFunc(craft.onStartTarget,craft)
 f.root.items[3]=nil;f.consumed.container=nil
 local output=item(10,f.root)
 craft.onCompleteFunc(f.panel)
 table.remove(queue.queue,1);queue.current=nil
 local job=assert(NC_VanillaInputTransfer.activeReturnJobs[f.player])
 table.insert(job.entries,1,table.remove(job.entries,2))
 for _=1,3 do NC_VanillaInputTransfer.onReturnTick()end
 local ret=assert(queue.queue[1]);queue.current=ret
 local saved=assert(NC_ReturnToPlace.getSavedOrigin(f.placed))
 assert(ret.Type=='NC_ReturnPlacedItemAction' and ret.item==f.placed and job.pending.action==ret)
 local finished=false
 ret.action={isStarted=function()return true end,finished=function()return finished end,
  isForceComplete=function()return false end}
 local stop
 toolkit.ActionQueueLifecycle.hasNativeStopBridge=function()return true end
 toolkit.ActionQueueLifecycle.prepareStop=function(q,action,reason,scope,options)
  assert(q==queue and action==ret and reason=='cancel' and scope=='action' and options.guarded)
  assert(not hostOutcome and not options.startedReceipt or options.startedReceipt == toolkit.ActionQueueAcknowledgements.capture(ret))
  if options.admit and not options.admit()then return false end
  stop=options;return true
 end
 toolkit.ActionQueueLifecycle.runStop=function(action,callback)
  assert(action==ret and callback==ISDropWorldItemAction.stop and stop.validate(ret))
  callback(action)
 end
 toolkit.ActionQueuePolicy.editUnchanged=function(q,snapshot)return q.queue==snapshot end
 local decision={allowed=true,first=1,last=1,snapshot=queue.queue}
 local function denied()return not behavior.inspect(ret).cancelOperation and not adapter.requestKeepPutBack(queue,ret,decision)end
 assert(behavior.matches(ret))
 if unreviewedDrop then
  assert(denied()and not behavior.inspect(ret,{movePlanning=true}).deferPutBack)
  return
 end
 assert(behavior.inspect(ret,{movePlanning=true}).deferPutBack)
 neatFixtureClient=true
 local receipt, receive, acknowledge
 if hostOutcome then
  function f.player:getPlayerNum()return 0 end
  function f.player:getOnlineID()return 7 end
  function getSpecificPlayer(index)if index==0 then return f.player end end
  ret.toolkitNativeTransaction=7;ret.toolkitNativeKind=ret.Type
  Events.OnServerCommand={Add=function(callback)receive=callback end}
  local originalRequire=require
  require=function(name)
   if name=='PZSurvivorToolkit/Settings'then return toolkit.Settings end
   if name=='TimedActions/ISTimedActionQueue'then return ISTimedActionQueue end
   return originalRequire(name)
  end
  assert(loadstring(neatAcknowledgementsSource,'@ActionQueueAcknowledgements.lua'))()
  require=originalRequire
  acknowledge=function(state,token)
   receive('PZSurvivorToolkitActions','State',{protocol=1,player=7,transaction=7,kind=ret.Type,
    token=token or '12345678-1234-1234-1234-000000000001',state=state})
  end
  assert(denied(),'Host placement without a sealed receipt gained authority')
  acknowledge('completed')
  assert(denied(),'terminal-only receipt admitted another stop')
  acknowledge('started')
  receipt=assert(toolkit.ActionQueueAcknowledgements.capture(ret))
  assert(receipt.state=='started'and toolkit.ActionQueueAcknowledgements.observe(ret,receipt)=='started')
 else
  receipt={kind=ret.Type,state='completed'}
  assert(denied(),'Host placement lost protection without a receipt')
  toolkit.ActionQueueAcknowledgements.capture=function(action)if action==ret then return receipt end end
  assert(denied(),'terminal receipt admitted another stop')
  receipt.state='started'
 end
 assert(behavior.inspect(ret).cancelOperation and behavior.inspect(ret,{movePlanning=true}).deferPutBack,
  'started Host placement must use the exact guarded stop before deferral')
 neatFixtureClient=hostOutcome~=nil
 finished=true;assert(denied(),'finished placement must remain protected');finished=false
 ret.complete=function()end;assert(denied(),'foreign completion must not gain stop authority');ret.complete=nil
 local offset=ret.xoffset
 ret.xoffset=offset+0.1;assert(denied(),'changed native destination must not gain stop authority');ret.xoffset=offset
 f.placed.world={};assert(denied(),'materialized placement must not be stopped');f.placed.world=nil
 local tail={Type='ISReadABook',character=f.player,toolkitQueueOperation={}}
 queue.queue[2]=tail
 if defer then
  local entry=job.pending.entry
  toolkit.ActionQueuePolicy.evaluateMove=function(q,action,target,after)
   assert(q==queue and action==ret and target==tail and after)
   return decision
  end
  decision.mode='defer-neat-putback'
  f.square.floorWeight=49
  assert(behavior.inspect(ret,{movePlanning=true}).deferPutBack,'a placement that fits exactly must remain movable')
  f.square.floorWeight=50
  assert(not behavior.inspect(ret,{movePlanning=true}).deferPutBack and behavior.inspect(ret).cancelOperation)
  assert(not adapter.requestDeferPutBack(queue,ret,tail,true) and not ret.forceStopped and not stop)
  f.square.floorWeight=nil;f.square.blocked=true
  assert(not behavior.inspect(ret,{movePlanning=true}).deferPutBack
   and not adapter.requestDeferPutBack(queue,ret,tail,true) and not ret.forceStopped)
  f.square.blocked=nil
  decision.allowed=false
  assert(not adapter.requestDeferPutBack(queue,ret,tail,true) and not ret.forceStopped and job.pending.action==ret)
  decision.allowed=true
  assert(adapter.requestDeferPutBack(queue,ret,tail,true) and ret.forceStopped and stop.validate(ret))
  saved.offX=offset+0.1;ret.xoffset=saved.offX
  assert(not stop.validate(ret),'changed placement and hint matched a stale stop')
  saved.offX=offset;ret.xoffset=offset
  ret:stop()
  if hostOutcome then
   for _=1,75 do NC_VanillaInputTransfer.onReturnTick()end
   assert(job.pending and job.pending.action==ret and job.index==1 and not queue.queue[2].action,
    'stock settled the pinned original row before its authoritative outcome')
   stop.cleanup(ret)
   assert(job.pending and job.pending.action==ret,'local stop earned Host redispatch')
   acknowledge('canceled','12345678-1234-1234-1234-000000000099')
   assert(toolkit.ActionQueueAcknowledgements.observe(ret,receipt)=='started','foreign cancellation settled the native episode')
   if hostOutcome=='completed'then assert(ret:complete())end
   if hostOutcome~='unknown'then acknowledge(hostOutcome)end
   local terminal=toolkit.ActionQueueAcknowledgements.observe(ret,receipt)
   assert(terminal==(hostOutcome=='unknown'and 'started'or hostOutcome))
   stop.cleanup(ret,hostOutcome=='unknown'and 'unknown'or terminal);stop.release(ret)
   if hostOutcome~='canceled'then
    assert(job.pending and job.pending.action==ret and job.index==1,
     'uncanceled Host placement earned deferral or advanced the stock cursor')
    table.remove(queue.queue,1);queue.current=tail
    for _=1,61 do NC_VanillaInputTransfer.onReturnTick()end
    assert(not job.pending and job.index==2,'stock owner did not settle the original placement')
    table.remove(queue.queue,1);queue.current=nil
    local returns=settle(f)
    assert(#returns==1 and returns[1].item==f.bagTool and f.bag.items[1]==f.bagTool,
     'uncanceled original placement was automatically replayed')
    assert((hostOutcome=='completed')==not not ret.item:getWorldItem())
    if hostOutcome~='completed'then
     assert(f.root.items[2]==ret.item and NC_ReturnToPlace.getSavedOrigin(ret.item)==saved)
    end
    assert(f.root.items[10]==output)
    return
   end
  else stop.cleanup(ret);stop.release(ret)end
  assert(not job.pending and job.index==1 and job.entries[1]==entry and queue.queue[2]==tail
   and f.root.items[2]==ret.item and not ret.item:getWorldItem() and NC_ReturnToPlace.getSavedOrigin(ret.item)==saved)
  table.remove(queue.queue,1);queue.current=tail;tail.action={}
  for _=1,905 do for _,callback in ipairs(ticks)do callback()end end
  assert(queue.queue[1]==tail and NC_VanillaInputTransfer.activeReturnJobs[f.player]==job
   and job.entries[1]==entry and not job.pending and job.busyTicks==0)
  table.remove(queue.queue,1);queue.current=nil
  f.square.floorWeight=defer=='full-after' and 50 or nil
  local returns=settle(f)
  assert(returns[#returns].item==f.bagTool and f.bag.items[1]==f.bagTool and f.root.items[10]==output)
  if f.square.floorWeight then
   assert(#returns==1 and f.root.items[2]==ret.item and not ret.item:getWorldItem()
    and NC_ReturnToPlace.getSavedOrigin(ret.item)==saved,'failed stock retry lost the manual placement')
  else
   local world=assert(ret.item:getWorldItem())
   local x,y,z=ret.item:getWorldXRotation(),ret.item:getWorldYRotation(),ret.item:getWorldZRotation()
   assert(#returns==2 and returns[1]~=ret and returns[1].item==ret.item and not f.root.items[2]
    and world.sq==ret.sq and world.x==saved.offX and world.y==saved.offY and world.z==saved.offZ
    and x==saved.rotX and y==saved.rotY and z==saved.rotZ
    and world.extended==saved.extendedPlacement and world.ignore==saved.ignoreRemoveSandbox)
  end
  return
 end
 assert(adapter.requestKeepPutBack(queue,ret,decision) and ret.forceStopped and stop.validate(ret))
 assert(job.pending.action==ret,'stock slot was skipped before the native stop')
 if hostOutcome=='completed'then
  assert(ret:complete())
  assert(not f.root.items[2] and f.placed:getWorldItem() and stop.validate(ret),
   'replicated world placement revoked the admitted native stop')
 end
 ret:stop()
 if hostOutcome then
  stop.cleanup(ret)
  assert(job.pending.action==ret,'local stop claimed a server outcome')
 end
 if hostOutcome and hostOutcome~='unknown'then acknowledge(hostOutcome)end
 stop.cleanup(ret,hostOutcome and(hostOutcome=='unknown'and 'unknown'or toolkit.ActionQueueAcknowledgements.observe(ret,receipt)));stop.release(ret)
 local kept=not hostOutcome or hostOutcome=='canceled'
 assert(ret.stopped and ret.stop==ISDropWorldItemAction.stop)
 assert(queue.queue[2]==tail and (kept and not job.pending and job.index==2
  or not kept and job.pending.action==ret and job.index==1))
 table.remove(queue.queue,1);queue.current=tail
 for _=1,61 do NC_VanillaInputTransfer.onReturnTick()end
 assert(queue.queue[1]==tail and not job.pending)
 table.remove(queue.queue,1);queue.current=nil
 local returns=settle(f)
 assert(#returns==1 and returns[1].item==f.bagTool and f.bag.items[1]==f.bagTool and f.root.items[10]==output)
 if hostOutcome=='completed'then
  assert(not f.root.items[2] and f.placed:getWorldItem())
 else
  assert(f.root.items[2]==f.placed and not f.placed:getWorldItem() and NC_ReturnToPlace.getSavedOrigin(f.placed)==saved)
 end
end

function adapterPendingPutBackEdits(source)
 neatFixtureClient=true
 local _,adapter=NeatNativeFixture.installAdapter(source)
 local function earnedReturn()
  local f=fixture(true,true)
  local queue=f.player.queue
  function f.player:isDead()return false end
  function f.player:isAsleep()return false end
  local bagItem=item(41,f.root)
  function bagItem:getItemContainer()return f.bag end
  function f.bag:getContainingItem()return bagItem end
  NeatNativeFixture.pickup(f)
  queue.current=f.barrier
  local craft=NeatNativeFixture.crossBarrier(f);queue.current=craft
  craft.onStartFunc(craft.onStartTarget,craft)
  f.root.items[3]=nil;f.consumed.container=nil
  f.output=item(10,f.root)
  craft.onCompleteFunc(f.panel)
  table.remove(queue.queue,1);queue.current=nil
  return f,assert(NC_VanillaInputTransfer.activeReturnJobs[f.player])
 end

 local f,job=earnedReturn()
 local actor,queue=f.player,f.player.queue
 local tail={Type='ISReadABook',character=actor,toolkitQueueOperation={}}
 queue.queue[1]=tail;queue.current=tail
 for _=1,4 do NC_VanillaInputTransfer.onReturnTick()end
 assert(not job.pending,'stock PutBack ran before the unrelated reader')
 local rows=adapter.pendingPutBack(actor)
 assert(#rows==2 and rows[1].item==f.bagTool and rows[2].item==f.placed and rows[1].entry~=rows[2].entry)
 local first,second=rows[1],rows[2]
 local hidden=table.remove(job.entries,3)
 table.insert(job.entries,2,hidden)
 rows=adapter.pendingPutBack(actor)
 assert(rows[1].segment~=rows[2].segment and not adapter.movePendingPutBack(actor,second,first,false),
  'cannot move across an unknown or unavailable return')
 table.remove(job.entries,2);job.entries[3]=hidden
 assert(adapter.movePendingPutBack(actor,second,first,false))
 assert(job.entries[1]==second.entry and job.entries[2]==first.entry and not job.pending and job.index==1)
 local original=assert(NC_ReturnToPlace.getSavedContainerOrigin(first.item))
 assert(adapter.keepPendingPutBack(actor,first) and not adapter.keepPendingPutBack(actor,first))
 assert(job.entries[1]==second.entry and job.entries[2]==hidden and queue.current==tail and f.root.items[1]==first.item)
 assert(NC_ReturnToPlace.getSavedContainerOrigin(first.item)==original)
 table.remove(queue.queue,1);queue.current=nil
 local transfers=settle(f)
 assert(#transfers==1 and transfers[1].item==second.item
  and f.bag.items[2]==f.placed and f.root.items[1]==f.bagTool and f.root.items[10]==f.output)

 local other,activeJob=earnedReturn()
 local initial=adapter.pendingPutBack(other.player)
 for _=1,3 do NC_VanillaInputTransfer.onReturnTick()end
 local pending=assert(activeJob.pending)
 local available=adapter.pendingPutBack(other.player)
 assert(pending.entry==initial[1].entry and #available==1 and available[1].entry==initial[2].entry)
 assert(not adapter.keepPendingPutBack(other.player,initial[1])
  and not adapter.movePendingPutBack(other.player,initial[2],initial[1],false))
 assert(adapter.keepPendingPutBack(other.player,available[1]) and activeJob.pending==pending and activeJob.index==1)
 table.remove(other.player.queue.queue,1);effect(pending.action)
 assert(#settle(other)==0 and other.bag.items[1]==other.bagTool and other.root.items[2]==other.placed)
end
function adapterExtendedPendingPutBack(source)
 neatFixtureClient=true
 local _,adapter,_,_,putBack=NeatNativeFixture.installAdapter(source)
 local f=fixture(true,true)
 local actor,root,queue=f.player,f.root,f.player.queue
 function actor:isDead()return false end
 function actor:isAsleep()return false end
 function actor:isEquipped()return false end
 function root:isRemoveItemAllowed()return true end
 local outer=container('bag')
 local outerItem=item(42,root)
 local innerItem=item(41,outer)
 function outerItem:getItemContainer()return outer end
 function innerItem:getItemContainer()return f.bag end
 function outer:getContainingItem()return outerItem end
 function f.bag:getContainingItem()return innerItem end
 local function capacityShape(c)
  function c:hasRoomFor()return not self.full end
  function c:getAcceptItemFunction()end
  function c:getOnlyAcceptCategory()end
  function c:isExistYet()return true end
  function c:getEffectiveCapacity()return self.limit or 10 end
  c.fixtureOccupied=0
 end
 capacityShape(f.bag);capacityShape(outer)
 PZSurvivorToolkit.ActionQueueItemEditAdapters.pendingCarriedContainer=function(dest,player)
  if dest==f.bag and player==actor and root.items[42]==outerItem and outer.items[41]==innerItem then
   return {},{[41]={item=innerItem,location=innerItem.container},[42]={item=outerItem,location=root}}
  end
 end

 local cargo=container('TruckBed');capacityShape(cargo)
 local vehicle={kind='BaseVehicle',square=f.square};local part={}
 function vehicle:getId()return 77 end
 function vehicle:getPartById(id)if id=='TruckBed'then return self.part end end
 function vehicle:isStopped()return not self.driving end
 function vehicle:isInArea(area,player)return area=='TruckBed'and player==actor and not self.away end
 function vehicle:canAccessContainer(index,player)return index==7 and player==actor and not self.locked end
 function vehicle:getCurrentSquare()return self.square end
 function part:getId()return 'TruckBed'end
 function part:getArea()return 'TruckBed'end
 function part:getIndex()return 7 end
 function part:getItemContainer()return cargo end
 function part:getVehicle()return vehicle end
 function cargo:getParent()return vehicle end
 function cargo:getVehiclePart()return part end
 function getVehicleById(id)if id==77 then return vehicle end end
 vehicle.part=part
 function f.square:getZ()return 0 end

 NeatNativeFixture.pickup(f)
 queue.current=f.barrier
 local craft=NeatNativeFixture.crossBarrier(f);queue.current=craft
 craft.onStartFunc(craft.onStartTarget,craft)
 f.root.items[3]=nil;f.consumed.container=nil
 f.output=item(10,root)
 craft.onCompleteFunc(f.panel)
 table.remove(queue.queue,1);queue.current=nil
 local job=assert(NC_VanillaInputTransfer.activeReturnJobs[actor])
 local nestedEntry,cargoEntry=job.entries[1],job.entries[2]
 cargoEntry.originalContainer=cargo
 NC_ReturnToPlace.saveContainerOrigin(f.placed,cargo)
 local tail={Type='ISReadABook',character=actor,toolkitQueueOperation={}}
 queue.queue[1]=tail;queue.current=tail
 local rows=assert(adapter.pendingPutBack(actor))
 local nested,cargoRow=rows[1],rows[2]
 assert(#rows==2 and nested.entry==nestedEntry and cargoRow.entry==cargoEntry and nested.segment==cargoRow.segment)
 vehicle.locked=true
 assert(#adapter.pendingPutBack(actor)==1 and not adapter.movePendingPutBack(actor,cargoRow,nested,false))
 vehicle.locked=nil;vehicle.driving=true
 assert(not adapter.keepPendingPutBack(actor,cargoRow))
 vehicle.driving=nil;vehicle.square={getZ=function()return 0 end}
 assert(not adapter.keepPendingPutBack(actor,cargoRow),'stale cargo square retained edit authority')
 vehicle.square=f.square;vehicle.part={}
 assert(not adapter.keepPendingPutBack(actor,cargoRow),'replaced cargo part retained edit authority')
 vehicle.part=part
 innerItem.container=container('bag')
 assert(not adapter.keepPendingPutBack(actor,nested),'changed nested ancestry retained edit authority')
 innerItem.container=outer

 assert(adapter.movePendingPutBack(actor,cargoRow,nested,false)
  and job.entries[1]==cargoEntry and job.entries[2]==nestedEntry and not job.pending and queue.current==tail)
 assert(adapter.movePendingPutBack(actor,nested,cargoRow,false))
 cargoEntry.originalContainer=outer
 NC_ReturnToPlace.saveContainerOrigin(f.placed,outer)
 local outerRow=assert(adapter.pendingPutBack(actor)[2])
 outer.limit=1.5
 assert(not adapter.movePendingPutBack(actor,outerRow,nested,false),
  'returns to a bag and a nested bag booked the same ancestor space')
 outer.limit=3
 assert(adapter.movePendingPutBack(actor,outerRow,nested,false),'shared ancestor with room should permit a move')
 local prefix=table.remove(job.entries,3)
 prefix.originalContainer=outer
 f.root.items[3]=f.consumed;f.consumed.container=f.root
 NC_ReturnToPlace.saveContainerOrigin(f.consumed,outer)
 table.insert(job.entries,1,prefix)
 rows=adapter.pendingPutBack(actor)
 outer.limit=2.5
 assert(not adapter.movePendingPutBack(actor,rows[3],rows[2],false),
  'the earlier return must keep its share of the same ancestor space')
 outer.limit=4
 assert(adapter.movePendingPutBack(actor,rows[3],rows[2],false))
 assert(adapter.movePendingPutBack(actor,rows[2],rows[3],false))
 assert(table.remove(job.entries,1)==prefix)
 f.root.items[3]=nil;f.consumed.container=nil
 cargoEntry.originalContainer=cargo;NC_ReturnToPlace.saveContainerOrigin(f.placed,cargo)

 rows=adapter.pendingPutBack(actor)
 assert(rows[1].entry==cargoEntry and rows[2].entry==nestedEntry)
 table.remove(queue.queue,1);queue.current=nil
 for _=1,3 do NC_VanillaInputTransfer.onReturnTick()end
 local pending=assert(job.pending)
 assert(pending.entry==cargoEntry and #adapter.pendingPutBack(actor)==1
  and not adapter.keepPendingPutBack(actor,rows[1]),'an allocated Host cargo transfer became editable')
 local action=pending.action
 queue.current=action;action.started=true
 action.action={isStarted=function()return true end,finished=function()return false end,isForceComplete=function()return false end}
 PZSurvivorToolkit.ActionQueueLifecycle.hasNativeStopBridge=function()return true end
 PZSurvivorToolkit.ActionQueuePolicy.matchesTransferCompletionBinding=function(candidate,callback)
  return candidate==action and candidate.onCompleteFunc==callback
 end
 assert(putBack.matches(action)and not putBack.inspect(action).cancelOperation,
  'a current ordinary Host transfer gained stop authority from a zero local transaction ID')
 neatFixtureClient=false
 assert(putBack.inspect(action).interrupt=='audited-stop','an exact unpaid SP cargo transfer lost its stop')
 vehicle.locked=true
 assert(not putBack.inspect(action).cancelOperation,'inaccessible active SP cargo retained edit authority')
 vehicle.locked=nil;neatFixtureClient=true;queue.current=nil
 local hint=assert(NC_ReturnToPlace.getSavedContainerOrigin(f.bagTool))
 assert(adapter.keepPendingPutBack(actor,rows[2]) and job.pending==pending and job.index==1)
 table.remove(queue.queue,1);effect(pending.action)
 assert(#settle(f)==0 and cargo.items[2]==f.placed and root.items[1]==f.bagTool
  and NC_ReturnToPlace.getSavedContainerOrigin(f.bagTool)==hint)
end

function adapterPendingPlacedPutBack(source)
 neatFixtureClient=true
 local _,adapter=NeatNativeFixture.installAdapter(source)
 local f=fixture(true,true,{placedWaiting=true})
 local actor,queue=f.player,f.player.queue
 function actor:isDead()return false end
 function actor:isAsleep()return false end
 local bagItem=item(41,f.root)
 function bagItem:getItemContainer()return f.bag end
 function f.bag:getContainingItem()return bagItem end
 NeatNativeFixture.pickup(f)
 queue.current=f.barrier
 local craft=NeatNativeFixture.crossBarrier(f);queue.current=craft
 craft.onStartFunc(craft.onStartTarget,craft)
 f.root.items[3]=nil;f.consumed.container=nil
 local output=item(10,f.root)
 craft.onCompleteFunc(f.panel)
 table.remove(queue.queue,1);queue.current=nil
 local job=assert(NC_VanillaInputTransfer.activeReturnJobs[actor])
 local tail={Type='ISReadABook',character=actor,toolkitQueueOperation={}}
 queue.queue[1]=tail;queue.current=tail
 for _=1,4 do NC_VanillaInputTransfer.onReturnTick()end
 function actor:getVehicle()return nil end
 function actor:isEquipped()return false end
 function f.root:isRemoveItemAllowed()return true end
 function f.bag:hasRoomFor()return not self.full end
 function f.bag:getAcceptItemFunction()return self.filter end
 function f.square:isBlockedTo()return self.blocked==true end
 function f.square:getTotalWeightOfItemsOnFloor()return self.full and 50 or 0 end
 local rows=assert(adapter.pendingPutBack(actor))
 assert(#rows==2 and rows[1].item==f.bagTool and not rows[1].placed
  and rows[2].item==f.placed and rows[2].placed and not job.pending,
  'placed and carried return rows must both be visible before stock admission')
 local row=rows[2]
 local saved=assert(NC_ReturnToPlace.getSavedOrigin(f.placed))
 assert(row.origin==row.entry.worldOrigin and saved==row.origin)
 assert(row.placed and row.movable,'stationary placed return is not available for movement')
 f.square.blocked=true
 assert(not adapter.movePendingPutBack(actor,row,rows[1],false)
  and not adapter.pendingPutBack(actor)[2].movable,'blocked placement must not reorder')
 f.square.blocked=nil
 f.square.full=true
 assert(not adapter.movePendingPutBack(actor,row,rows[1],false),'a full target square must not reorder')
 f.square.full=nil;f.bag.full=true
 assert(not adapter.movePendingPutBack(actor,row,rows[1],false),'a full carried bag must not be crossed')
 f.bag.full=nil;f.bag.filter=function()return true end
 assert(not adapter.movePendingPutBack(actor,row,rows[1],false),'a custom container callback must not be assumed independent')
 f.bag.filter=nil
 assert(adapter.movePendingPutBack(actor,row,rows[1],false)and job.entries[1]==row.entry)
 assert(adapter.movePendingPutBack(actor,rows[1],row,false)and job.entries[2]==row.entry)
 local third=job.entries[3]
 local originalDestination=third.originalContainer
 f.root.items[3]=f.consumed;f.consumed.container=f.root
 third.originalContainer=f.floor;third.worldOrigin=saved
 NC_ReturnToPlace.saveOrigin(f.consumed,saved)
 local extra=assert(adapter.pendingPutBack(actor)[3])
 assert(extra.placed and extra.movable)
 function f.square:getTotalWeightOfItemsOnFloor()return 49 end
 assert(not adapter.movePendingPutBack(actor,extra,row,false),
  'two placements cannot claim the same final unit of floor capacity')
 function f.square:getTotalWeightOfItemsOnFloor()return 48 end
 local prefix=job.entries[1]
 prefix.originalContainer=f.floor;prefix.worldOrigin=saved
 NC_ReturnToPlace.saveOrigin(f.bagTool,saved)
 assert(not adapter.movePendingPutBack(actor,extra,row,false),
  'the earlier return must keep its share of the same floor capacity')
 prefix.originalContainer=f.bag;prefix.worldOrigin=nil
 NC_ReturnToPlace.clearSavedOrigin(f.bagTool)
 assert(adapter.movePendingPutBack(actor,extra,row,false) and job.entries[2]==third,
  'two stationary placements that fit together should commute')
 local swapped=adapter.pendingPutBack(actor)
 assert(adapter.movePendingPutBack(actor,swapped[2],swapped[3],true) and job.entries[3]==third)
 function f.square:getTotalWeightOfItemsOnFloor()return 0 end
 third.originalContainer=originalDestination;third.worldOrigin=nil
 f.root.items[3]=nil;f.consumed.container=nil
 local replica={}
 for key,value in pairs(saved)do replica[key]=value end
 NC_ReturnToPlace.saveOrigin(f.placed,replica)
 assert(#adapter.pendingPutBack(actor)==2,'an equivalent copied Host placement hint lost its row')
 replica.offZ=replica.offZ+0.1
 assert(not adapter.keepPendingPutBack(actor,row),'a changed manual placement hint kept stale authority')
 replica.offZ=saved.offZ
 local replacement=item(f.placed:getID(),f.root)
 assert(not adapter.keepPendingPutBack(actor,row),'a replacement item inherited a pending Keep')
 f.root.items[replacement:getID()]=f.placed
 local originalEntry=table.remove(job.entries,2)
 table.insert(job.entries,1,originalEntry)
 job.pending={entry=originalEntry,action={character=actor}}
 assert(not adapter.keepPendingPutBack(actor,row),'stock had already materialized the placement')
 job.pending=nil
 assert(adapter.keepPendingPutBack(actor,row)and not adapter.keepPendingPutBack(actor,row),
  'the whole pending placement should be waived exactly once')
 assert(queue.current==tail and #queue.queue==1 and job.entries[1]==rows[1].entry
  and not f.panel.ncReturnEntryItems[f.placed:getID()] and f.root.items[2]==f.placed
  and NC_ReturnToPlace.getSavedOrigin(f.placed)==replica)
 table.remove(queue.queue,1);queue.current=nil
 local transfers=settle(f)
 assert(#transfers==1 and transfers[1].item==f.bagTool and f.bag.items[1]==f.bagTool
  and f.root.items[2]==f.placed and f.root.items[10]==output
  and NC_ReturnToPlace.getSavedOrigin(f.placed)==replica,
  'stock must finish only the remaining bag return and preserve manual placement')
end

function adapterShelfReturnDeferral(source)
 local _,adapter,observer,ticks=NeatNativeFixture.installAdapter(source)
 local f=NeatNativeFixture.startOrdinarySingle()
 local queue=f.player.queue
 function f.player:isDead()return false end
 local book=item(77,f.root)
 local reader={Type='ISReadABook',character=f.player,toolkitQueueOperation={},item=book,
  action={},isStarted=function()return true end}
 local returned={Type='ISInventoryTransferAction',character=f.player,
  toolkitQueueOperation=reader.toolkitQueueOperation,item=book,srcContainer=f.root,destContainer=f.bag}
 queue.queue[#queue.queue+1]=returned
 adapter.linkReader(reader,f.barrier,returned)
 table.insert(queue.queue,#queue.queue,reader)
 NeatNativeFixture.pickup(f)
 queue.current=f.barrier
 local craft=NeatNativeFixture.crossBarrier(f);queue.current=craft
 craft.onStartFunc(craft.onStartTarget,craft)
 f.root.items[3]=nil;f.consumed.container=nil
 assert(observer.begin(craft,'complete'),'craft did not claim its native return job')
 craft.onCompleteFunc(craft.onCompleteTarget)
 observer.finish(craft,'complete',true)
 local job=assert(NC_VanillaInputTransfer.activeReturnJobs[f.player])
 assert(table.remove(queue.queue,1)==craft)
 local tail={Type='other',character=f.player}
 queue.queue[#queue.queue+1]=tail
 local function tickFor(action,count)
  assert(queue.queue[1]==action)
  queue.current=action
  for _=1,count do for _,callback in ipairs(ticks)do callback()end end
 end
 tickFor(reader,1000)
 assert(job.busyTicks==0)
 assert(table.remove(queue.queue,1)==reader)
 returned.action={}
 tickFor(returned,1000)
 assert(job.busyTicks==0 and NC_VanillaInputTransfer.activeReturnJobs[f.player]==job,
  'attached native book return exhausted the stock PutBack budget')
 assert(table.remove(queue.queue,1)==returned)
 tickFor(tail,10)
 assert(job.busyTicks==10,'independent activity inherited the book return exemption')
 assert(table.remove(queue.queue,1)==tail)
 queue.current=nil
 local returns=settle(f)
 assert(#returns==2 and f.bag.items[1]==f.bagTool and f.bag.items[2]==f.placed)
end
-- Observe the Workshop stop itself. The loaded adapter and the proof cache
-- must both survive while the first transfer is released.
function adapterReleasesPickupStop(source)
 local behavior=NeatNativeFixture.installAdapter(source)
 local previous=adapterProof.closure
 adapterProof.closure=function(fn,name,lifetime)
  if name=='NC_VanillaInputTransfer.lua'then return neatProof.closure(fn,name,lifetime)end
  return previous(fn,name,lifetime)
 end
 local retired=setmetatable({},{__mode='v'})
 local function cancel()
  local f=NeatNativeFixture.startOrdinarySingle()
  local transfer=assert(f.transfers[1])
  assert(behavior.matches(transfer))
  retired.stop=transfer.stop
  -- Model the engine discarding the stopped chain.
  f.player.queue.queue={}
  transfer:stop()
  assert(transfer.stopCalls==1 and f.panel.stops==1 and f.panel.stopAll,
   'the native transfer and panel must each stop once')
 end
 cancel()
 collectgarbage('collect')
 assert(not retired.stop,'Workshop pickup stop outlived its queue')
end

function adapterSingleBehavior(source)
 local behavior=NeatNativeFixture.installAdapter(source)
 -- Late Quartermaster wrappers belong to the UI dispatch, not the action owner.
 local render, click=NC_CraftActionPanel.prerender,NC_CraftActionPanel.onCraftButtonClick
 NC_CraftActionPanel.prerender=function(self,...)return render(self,...)end
 NC_CraftActionPanel.onCraftButtonClick=function(self,...)return click(self,...)end
 local f=NeatNativeFixture.startOrdinarySingle()
 local token=f.barrier.toolkitQueueOperation
 assert(type(token)=='table')
 for _,action in ipairs(f.player.queue.queue)do
  assert(action.toolkitQueueOperation==token and behavior.matches(action),
   'ordinary single preparation was not bound to one token')
  local contract=assert(behavior.inspect(action),'ordinary single preparation was rejected')
  assert(not contract.cancelOperation and not contract.cancelWaiting and contract.callbacksSafe,
   'unpaid preparation must stay on the native path')
 end
 NeatNativeFixture.pickup(f)
 local tail={Type='ISReadABook',character=f.player,toolkitQueueOperation={}}
 f.player.queue.queue[#f.player.queue.queue+1]=tail;f.player.queue.current=f.barrier
 local contract=assert(behavior.inspect(f.barrier))
 assert(contract.interrupt=='audited-stop','paid pickup barrier was not interruptible')
 local craft=NeatNativeFixture.crossBarrier(f)
 assert(craft.Type=='ISHandcraftAction' and craft.toolkitQueueOperation==token
  and f.player.queue.queue[2]==tail,'continuation escaped its token or inserted after independent work')
 assert(behavior.matches(craft) and behavior.inspect(craft),'continuation craft was not enrolled')
 assert(not behavior.inspect(craft).cancelOperation,'unqualified handcraft cancellation was admitted')

 local stopped=NeatNativeFixture.startOrdinarySingle();NeatNativeFixture.pickup(stopped)
 stopped.player.queue.current=stopped.barrier
 assert(behavior.inspect(stopped.barrier).interrupt=='audited-stop')
 stopped.barrier:forceCancel();stopped.barrier:stop()
 assert(stopped.panel.stops==1 and stopped.panel.stopAll and stopped.panel.outputCancelCalls==1,
  'adapter cancellation failed native cleanup or called it twice')
 assert(stopped.panel.craftTimes==nil and stopped.panel.progressiveCraftBatch==nil
  and stopped.panel.ncPendingTransferIds==nil and #stopped.panel.ncReturnEntries==0)
 assert(stopped.root.items[1]==stopped.bagTool and stopped.root.items[2]==stopped.placed)
 stopped.barrier:perform()
 for _=1,10 do NC_VanillaInputTransfer.onReturnTick()end
 assert(not stopped.panel.logic.handcraftCreated and not NC_VanillaInputTransfer.isReturningInputs(stopped.player))
 assert(#stopped.player.queue.queue==1,'adapter cancellation created new actions')

 local changed=NeatNativeFixture.startOrdinarySingle()
 changed.barrier.onCompleteArgs[2]=true
 assert(not behavior.inspect(changed.barrier),'changed continuation arguments retained authority')
 changed.barrier.onCompleteArgs[2]=nil
 assert(behavior.inspect(changed.barrier),'restored callback arguments did not restore authority')
 NC_CraftActionPanel.onNCInputTransferCancelled=function()error('unreviewed cancellation')end
 assert(not behavior.inspect(changed.barrier),'changed native cancellation retained authority')
end
function adapterInitialReselection(source)
 local behavior=NeatNativeFixture.installAdapter(source)
 local exact=fixture(true,true,{waiting=true,rootInputs=true})
 assert(behavior.matches(exact.barrier),'unchanged native inputs lost pending ownership')
 for _,change in ipairs({'same-id','new-id','stale-id'})do
  local f=fixture(true,true,{waiting=true,rootInputs=true,reselectRoot=change})
  local selected=f.panel.ncIterationInputs[1].items[1]
  assert((selected.item==f.bagTool)==(change=='stale-id'),'native refresh had unexpected object selection')
  assert(f.root.items[selected.id]~=f.bagTool,'fixture lacked a distinct canonical object')
  assert(not behavior.matches(f.barrier),'changed initial root allocation gained pending ownership')
  -- The stock continuation consumes the current canonical item even when
  -- its earlier snapshot still names an old wrapper for the same ID.
  if change=='stale-id'then
   f.panel.logic.refresh=nil
   f.scripts[1].item=f.root.items[selected.id]
  end
  assert(table.remove(f.player.queue.queue,1)==f.independent)
  f.player.queue.current=f.barrier
  NeatNativeFixture.crossBarrier(f)
  assert(f.panel.logic.handcraftCreated==1,'unsupported allocation no longer follows the native continuation')
 end
end

function adapterWaitingCancelOnly(source,mode,letContinue,consume)
 local behavior=NeatNativeFixture.installAdapter(source)
 local f=fixture(true,true,{waiting=true,outputMode=mode,consumeFromItem=consume and ResourceType[consume]})
 local q,wait=f.player.queue,f.barrier
 if consume=='Energy'then
  assert(not behavior.matches(wait),'an unknown item resource must not enroll')
  return
 end
 local token=assert(wait.toolkitQueueOperation,'Neat did not queue the original barrier')
 local contract=assert(behavior.inspect(wait,{movePlanning=true}),'Neat did not enroll the untouched preparation')
 assert(contract.cancelOperation and contract.cancelWaiting and not contract.waitingOrder
  and not contract.interrupt and not contract.preparationFinish,
  'only the wholly waiting preparation can be canceled')
 local function denied()
  local seen=behavior.inspect(wait)
  return not seen or not seen.cancelOperation
 end
 f.panel._ncOutputPending={}
 assert(denied(),'a live output worker must protect its craft state')
 f.panel._ncOutputPending=nil
 f.panel._ncOutputCapture={}
 assert(denied(),'an existing output capture must protect its craft state')
 f.panel._ncOutputCapture=nil
 local firstPickup=f.transfers[1]
 assert(table.remove(q.queue,1)==f.independent)
 q.current=firstPickup
 assert(denied(),'preparation exposed cancellation after becoming current')
 table.insert(q.queue,1,f.independent)
 q.current=f.independent
 if letContinue then
  assert(table.remove(q.queue,1)==f.independent)
  NeatNativeFixture.pickup(f)
  q.current=wait
  local body=NeatNativeFixture.crossBarrier(f)
  assert(body.Type=='ISHandcraftAction' and behavior.matches(body)==(mode=='external'or mode=='ground')
   and body.onCompleteTarget==f.panel and body.onCompleteFunc==f.panel.onHandcraftActionComplete
   and f.panel.outputDestination.mode==mode,
   'continuing craft must retain its stock completion callback')
  return
 end
 token.toolkitCancelled=true
 for index=#f.members,1,-1 do
  local action=table.remove(q.queue,index+1)
  assert(action==f.members[index])
  action:forceCancel()
 end
 assert(q.current==f.independent and #q.queue==1 and q.queue[1]==f.independent
  and not f.panel.logic.handcraftCreated and not f.panel.craftTimes
  and not f.panel.progressiveCraftBatch and not f.panel.ncPendingTransferIds
  and f.panel.outputDestination.mode==mode and f.panel.outputCancelCalls==1
  and not NC_VanillaInputTransfer.isReturningInputs(f.player),
  'waiting cancellation lost independent work or scheduled new effects')
 assert(f.bag.items[1]==f.bagTool and f.bag.items[2]==f.placed and f.bag.items[3]==f.consumed
  and not next(f.root.items),'waiting cancellation moved an unpaid input')
end

function adapterRoutedReturnDeferral(source)
 local finishOutput
 NC_OutputDestination.beginCraft=function(panel,action)
  panel._ncOutputCapture={recipe=action.craftRecipe,selection=panel.outputDestination}
 end
 NC_OutputDestination.afterCraft=function(panel,callback)
  panel._ncOutputPending={panel=panel,capture=panel._ncOutputCapture}
  panel._ncOutputCapture=nil
  finishOutput=function()panel._ncOutputPending=nil;callback()end
 end
 local _,_,observer,ticks=NeatNativeFixture.installAdapter(source)
 local f=fixture(true,true,{waiting=true,outputMode='bag',routedBag=true})
 local queue=f.player.queue
 function f.player:isDead()return false end
 assert(table.remove(queue.queue,1)==f.independent);queue.current=nil
 local book=item(77,f.root)
 local reader={Type='ISReadABook',character=f.player,toolkitQueueOperation={},item=book,
  isStarted=function(self)return self.action~=nil end}
 local policy=PZSurvivorToolkit.ActionQueuePolicy
 policy.isIndependentSkillReader=function(action)return action==reader end
 queue.queue[#queue.queue+1]=reader
 NeatNativeFixture.pickup(f)
 queue.current=f.barrier
 local craft=NeatNativeFixture.crossBarrier(f);queue.current=craft
 assert(craft.Type=='ISHandcraftAction','routed craft body lost its original place ahead of the pending reader')
 craft.onStartFunc(craft.onStartTarget,craft)
 f.root.items[3]=nil;f.consumed.container=nil
 assert(observer.begin(craft,'complete'),'routed craft body was not enrolled by its stock preparation')
 craft.onCompleteFunc(f.panel)
 observer.finish(craft,'complete',true)
 assert(not NC_VanillaInputTransfer.activeReturnJobs[f.player] and f.panel._ncOutputPending)
 assert(table.remove(queue.queue,1)==craft and queue.queue[1]==reader)
 queue.current=reader;reader.action={}
 finishOutput()
 local job=assert(NC_VanillaInputTransfer.activeReturnJobs[f.player])
 for _=1,905 do for _,callback in ipairs(ticks)do callback()end end
 assert(job.busyTicks==0 and NC_VanillaInputTransfer.activeReturnJobs[f.player]==job,
  'pending native output caused PutBack to abandon the exact reader')
 local other={Type='ISReadABook',character=f.player,toolkitQueueOperation=reader.toolkitQueueOperation,action=reader.action}
 queue.queue[1]=other;queue.current=other
 for _,callback in ipairs(ticks)do callback()end
 assert(job.busyTicks==1,'another action inherited the exact reader exemption')
 table.remove(queue.queue,1);queue.current=nil
 local returns=settle(f)
 assert(#returns==2 and f.bag.items[1]==f.bagTool and f.bag.items[2]==f.placed)
end

function adapterWaitingRoutedBagMove(source)
 local behavior=NeatNativeFixture.installAdapter(source)
 local f=fixture(true,true,{waiting=true,outputMode='bag',routedBag=true})
 local wait=f.barrier
 PZSurvivorToolkit.ActionQueueCraft.plainHandcraftResources=function()
  return {outputTypes={['Base.WoodenStick2']=true}}
 end
 local function canMove()
  local seen=behavior.inspect(wait,{movePlanning=true})
  return seen and seen.waitingOrder and seen.waitingOnlyMove and seen.containerOwners[f.bag]
 end
 assert(canMove() and behavior.inspect(wait).cancelOperation,'exact worn output did not qualify')
 f.bag.fixtureOccupied=9.5
 assert(not canMove(),'a pending pickup was credited toward eventual output capacity')
 f.bag.fixtureOccupied=5;f.bag.fixtureWorn=false
 assert(not canMove(),'unequipped output bag retained admission')
 f.bag.fixtureWorn=true
 local selection=f.panel.outputDestination
 selection.bagId=41
 assert(not canMove(),'same-type fallback was treated as the original output bag')
 selection.bagId=40
 assert(canMove())
end

function adapterWaitingFluidMove(source)
 local behavior=NeatNativeFixture.installAdapter(source)
 local f=fixture(true,true,{waiting=true,consumeFromItem=ResourceType.Fluid,fluidMove=true})
 local wait=f.barrier
 local entry=f.panel.ncIterationInputs[3]
 local bottle=f.consumed
 local craft=PZSurvivorToolkit.ActionQueueCraft
 craft.plainHandcraftResources=function(recipe,fluids)
  assert(recipe==f.panel.logic:getRecipe()and fluids[entry.script]==entry.script:getConsumeFromItemScript())
  return {dynamicInputs={['Base.Disinfectant']=true}}
 end
 local function canMove()
  local seen=behavior.inspect(wait,{movePlanning=true})
  return seen and seen.waitingOrder and seen.waitingOnlyMove and seen.items[bottle.id]
 end
 assert(canMove() and behavior.inspect(wait).cancelOperation,'exact carried fluid lost the waiting contract')
 local snapshot=f.panel.ncIterationInputs
 f.panel.ncIterationInputs={}
 assert(not canMove(),'replaced native allocation retained move permission')
 f.panel.ncIterationInputs=snapshot
 local selected=entry.items[1]
 selected.id=f.bagTool.id
 assert(not canMove(),'same-type substitute acquired the fluid move contract')
 selected.id=bottle.id
 local fluid=bottle.fluid
 fluid.amount=0.05
 assert(not canMove(),'inadequate amount retained move permission')
 fluid.amount=0.5;fluid.matches=false
 assert(not canMove(),'wrong fluid retained move permission')
 fluid.matches=true;bottle.fluid={}
 assert(not canMove(),'replacement component inherited the fluid move contract')
 bottle.fluid=fluid
 assert(canMove())
 table.remove(f.player.queue.queue,1)
 f.player.queue.current=f.transfers[1]
 assert(not canMove(),'started transfer retained the waiting-only move contract')
end

function adapterWaitingFixedWorldMove(source)
 local behavior=NeatNativeFixture.installAdapter(source)
 local f=fixture(true,true,{waiting=true,approach=true,worldInputs=true,fixedWaiting=true})
 PZSurvivorToolkit.ActionQueueCraft.plainHandcraftResources=function()return {}end
 local function canMove()
  local seen=behavior.inspect(f.barrier,{movePlanning=true})
  return seen and seen.waitingOrder and seen.waitingOnlyMove
 end
 assert(canMove(),'exact nearby furniture pickup did not qualify')
 f.square.fixtureDistance=2
 assert(not canMove(),'a source requiring a route was treated as stationary')
 f.square.fixtureDistance=nil
 local source=f.worldSources[1]
 local parent=source.parent
 source.parent=f.worldSources[2].parent
 assert(not canMove(),'a replacement world owner retained the original move permission')
 source.parent=parent
 assert(canMove())
end

function adapterCancelStartedFluidBody(source,client)
 neatFixtureClient=client
 local behavior=NeatNativeFixture.installAdapter(source)
 PZSurvivorToolkit.ActionQueueCraft.plainHandcraftResources=function()return {}end
 local f=fixture(true,true,{consumeFromItem=ResourceType.Fluid,fluidMove=true,cancelFluidBody=true})
 local queue=f.player.queue
 NeatNativeFixture.pickup(f)
 queue.current=f.barrier
 local body=NeatNativeFixture.crossBarrier(f);queue.current=body
 local tail={Type='ISReadABook',character=f.player,toolkitQueueOperation={}}
 table.insert(queue.queue,tail)
 body.action={isStarted=function()return true end};body.craftStarted=true
 if client then craftReceipts[body]={native=body.action,state='started'}end
 local function canStop()
  local seen=behavior.inspect(body)
  return seen and seen.interrupt=='audited-stop' and seen.cancelOperation
 end
 assert(canStop(),'fluid body was not bound after native allocation with an empty starting queue')
 f.consumed.fluid.owner=f.bagTool
 assert(not canStop(),"another item's fluid component retained cancel authority")
 f.consumed.fluid.owner=nil
 assert(canStop())
 body.onCancelFunc(body.onCancelTarget)
 assert(f.root.items[f.consumed.id]==f.consumed and f.consumed.fluid.amount==0.5
  and queue.queue[2]==tail and not f.panel.craftTimes and not f.panel.progressiveCraftBatch
  and not NC_VanillaInputTransfer.isReturningInputs(f.player),
  'fluid body cancellation moved or spent a paid ingredient or lost the independent tail')
end

function adapterFinishSpecialPickup(source,mode,fluid,client)
 neatFixtureClient=client
 local behavior=NeatNativeFixture.installAdapter(source)
 local f=fixture(true,true,{waiting=true,approach=true,outputMode=mode,
  consumeFromItem=fluid and ResourceType.Fluid,fluidMove=fluid})
 local q,wait=f.player.queue,f.barrier
 local pickup=f.transfers[fluid and 3 or 1]
 while q.queue[1]~=pickup do
  local previous=table.remove(q.queue,1)
  if previous.Type=='ISInventoryTransferAction'then effect(previous)end
 end
 q.current=pickup;table.insert(q.queue,f.independent)
 pickup.action={isStarted=function()return true end};pickup.started=true
 pickup.transactionId=client and 31 or 0
 local token=wait.toolkitQueueOperation
 token.toolkitStarted=true
 local contract=assert(behavior.inspect(pickup))
 assert(contract.cancelOperation and contract.preparationFinish and not contract.interrupt)
 local request={action=pickup,token=token}
 q.toolkitGroupCancel=request;token.toolkitCancelled=true
 wait:forceCancel()
 assert(f.panel.craftTimes==1 and not f.panel.outputCancelCalls,'unsettled request cleared the special craft')
 effect(pickup);pickup.queueList={};pickup.transactionId=0
 request.settlement=true
 for i=#q.queue-1,2,-1 do table.remove(q.queue,i):forceCancel()end
 assert(#q.queue==2 and q.queue[1]==pickup and q.queue[2]==f.independent
  and f.panel.outputCancelCalls==1 and not f.panel.craftTimes and not f.panel.progressiveCraftBatch
  and not f.panel.logic.handcraftCreated and f.root.items[pickup.item.id]==pickup.item
  and (not fluid or pickup.item.fluid.amount==0.5)
  and not NC_VanillaInputTransfer.isReturningInputs(f.player),
  'settled special pickup lost paid inputs, cleanup or unrelated tail')
end

function adapterWaitingOnlyStockStop(source,mode,consumeFluid)
 local behavior=NeatNativeFixture.installAdapter(source)
 local f=fixture(true,true,{waiting=true,outputMode=mode,consumeFromItem=consumeFluid and ResourceType.Fluid})
 local q,wait=f.player.queue,f.barrier
 assert(behavior.inspect(wait).cancelOperation)
 assert(table.remove(q.queue,1)==f.independent)
 q.current=f.transfers[1]
 wait.toolkitQueueOperation.toolkitStarted=true
 -- The native pickup stop resets the queue before invoking its Neat callback.
 wait:forceCancel()
 assert(f.panel.craftTimes==1 and not f.panel.outputCancelCalls,
  'removing the pending barrier ran cleanup before the active pickup callback')
 q.current:stop()
 assert(f.panel.outputCancelCalls==1 and not f.panel.craftTimes and not f.panel.progressiveCraftBatch,
  'the stock pickup stop must own cleanup after preparation starts')
end

function adapterWaitingPlacedInput(source,letContinue)
 local behavior=NeatNativeFixture.installAdapter(source)
 local f=fixture(true,true,{waiting=true,approach=true,placedWaiting=true})
 local q,wait=f.player.queue,f.barrier
 local function canCancel()
  local seen=behavior.inspect(wait,{movePlanning=true})
  return seen and seen.cancelOperation and not seen.waitingOrder and not seen.interrupt
 end
 assert(canCancel(),'Neat did not enroll exact, untouched placed input cancellation')
 local craft=PZSurvivorToolkit.ActionQueueCraft
 local function canMove()
  craft.plainHandcraftResources=function()return {dynamicInputs={['Base.Hammer']=true}}end
  local seen=behavior.inspect(wait,{movePlanning=true})
  craft.plainHandcraftResources=nil
  return seen and seen.waitingOrder and seen.waitingOnlyMove and seen.items[f.placed.id]
 end
 assert(canMove(),'exact same-square placement was not eligible for a waiting-only move')
 local world=f.placed.world
 local pickup=f.transfers[2]
 local fakeWorld={}
 for key,value in pairs(world)do fakeWorld[key]=value end
 f.placed.world=fakeWorld;f.square.worldObjects=list({fakeWorld})
 assert(not canCancel() and not canMove(),'replacement world object inherited the original edit proof')
 f.placed.world=world;f.square.worldObjects=list({world})
 f.square.worldObjects=list({})
 assert(not canCancel(),'missing world object retained cancellation authority')
 f.square.worldObjects=list({world})
 local originalProjection=ISInventoryPage.GetFloorContainer
 ISInventoryPage.GetFloorContainer=function()return f.bag end
 assert(not canCancel(),'unrelated floor projection retained cancellation authority')
 ISInventoryPage.GetFloorContainer=originalProjection
 local originalFlags={world.isExtendedPlacement,world.isIgnoreRemoveSandbox}
 world.isExtendedPlacement=function()return false end;world.isIgnoreRemoveSandbox=world.isExtendedPlacement
 assert(not canCancel(),'an unplaced world object retained placement authority')
 world.isExtendedPlacement,world.isIgnoreRemoveSandbox=originalFlags[1],originalFlags[2]
 pickup.transactionId=69
 assert(not canCancel(),'submitted floor pickup retained waiting cancellation')
 pickup.transactionId=0
 pickup.fixtureChangedNativeBinding=true
 assert(not canCancel(),'foreign floor transfer binding retained cancellation authority')
 pickup.fixtureChangedNativeBinding=nil
 assert(canCancel())
 if letContinue then
  assert(table.remove(q.queue,1)==f.independent)
  for _,member in ipairs(f.members)do
   if member.Type=='ISQueueActionsAction'then assert(table.remove(q.queue,1)==member)
   elseif member.Type=='ISInventoryTransferAction'then NeatNativeFixture.pickup(f,1)end
  end
  q.current=wait
  local body=NeatNativeFixture.crossBarrier(f)
  assert(body.Type=='ISHandcraftAction' and not behavior.matches(body)
   and body.onCompleteTarget==f.panel and body.onCompleteFunc==f.panel.onHandcraftActionComplete,
   'placed-input craft must continue through its stock body and returns')
  return
 end
 wait.toolkitQueueOperation.toolkitCancelled=true
 for index=#f.members,1,-1 do
  local action=table.remove(q.queue,index+1)
  assert(action==f.members[index]);action:forceCancel()
 end
 assert(q.current==f.independent and #q.queue==1 and q.queue[1]==f.independent
  and f.panel.outputCancelCalls==1 and not f.panel.craftTimes and not f.panel.logic.handcraftCreated
  and f.floor.items[2]==f.placed and f.placed.world==world and f.square.worldObjects:contains(world)
  and f.placed.container==f.floor and f.bag.items[1]==f.bagTool and f.bag.items[3]==f.consumed
  and not next(f.root.items)and not NC_VanillaInputTransfer.isReturningInputs(f.player),
  'placed waiting cancellation changed the world item, borrowed inputs or current reader')
end

function adapterWaitingPreparationBehavior(source,withApproach,rootInputs)
 local behavior=NeatNativeFixture.installAdapter(source)
 -- The unchanged Neat entry point queues its actual transfer/wait sequence
 -- behind existing work. No pickup, native allocation or craft start is modeled.
 local f=NeatNativeFixture.startWaitingSingle(withApproach,rootInputs)
 local token=f.barrier.toolkitQueueOperation
 local tail={Type='ISReadABook',character=f.player,toolkitQueueOperation={}}
 f.player.queue.queue[#f.player.queue.queue+1]=tail
 local originalList=f.player.queue.queue
 local function allowed()
  for _,action in ipairs(f.members)do
   if action.Type~='ISQueueActionsAction'then
    local contract=assert(behavior.inspect(action),'untouched pending preparation lost its contract')
    assert(contract.cancelOperation and contract.cancelWaiting and contract.cancelAsOperation
     and contract.callbacksSafe and not contract.preparationFinish and not contract.interrupt,
     'pending preparation did not expose whole-operation-only cancellation')
    assert(contract.forceCancel==action.forceCancel,'pending cleanup authority did not match its enrolled member')
    assert(contract.items[1]and contract.items[2]and contract.items[3]and contract.itemTypes['Base.Hammer']
     and contract.containerOwners[rootInputs and f.root or f.bag]
     and contract.knownInputs==false and contract.unknownOutputs==true,
     'pending preparation lost conservative shared resource facts')
   end
  end
 end
 local function canMove()
  local contract=behavior.inspect(f.barrier,{movePlanning=true})
  return contract and contract.waitingOrder
 end
 local craft=PZSurvivorToolkit.ActionQueueCraft
 local inspected=0
 craft.plainHandcraftResources=function()
  inspected=inspected+1
  return {dynamicInputs={['Base.Plank']=true},outputTypes={['Base.TestOutput']=true}}
 end
 assert(behavior.inspect(f.barrier).waitingOrder==false and inspected==0,
  'non-move inspection scanned future recipe effects')
 local moving={movePlanning=true}
 for _,action in ipairs(f.members)do
  if action.Type~='ISQueueActionsAction'then
   local contract=assert(behavior.inspect(action,moving))
   assert(contract.waitingOrder and contract.dynamicInputs['Base.Plank'] and contract.unknownOutputs,
    'exact waiting member did not expose a move-only footprint')
  end
 end
 assert(inspected==1,'one move decision re-scanned the same recipe')
 local qualifier=craft.plainHandcraftResources
 craft.plainHandcraftResources=function()return nil end
 assert(not canMove(),'unsupported recipe acquired waiting move permission')
 craft.plainHandcraftResources=qualifier
 if not rootInputs then
  local original=f.bag.isInCharacterInventory
  f.bag.isInCharacterInventory=function()return false end
  assert(not canMove() and behavior.inspect(f.barrier).cancelOperation,
   'noncarried prep must retain cancellation without moving')
  f.bag.isInCharacterInventory=original
 end
 local function denied(message)
  assert(not canMove(),message..' / move')
  for _,action in ipairs(f.members)do
   if action.Type~='ISQueueActionsAction'then
    local contract=behavior.inspect(action)
    assert(not contract or not contract.cancelOperation,message)
   end
  end
 end
 allowed()
 assert(f.player.queue.current==f.independent and originalList[1]==f.independent
  and not f.panel.logic.handcraftCreated and not next(f.panel.queuedCraftActions),
  'pending fixture started a craft or replaced independent work')
 for _,member in ipairs(f.members)do
  for _,field in ipairs({'action','started','_isAddingActions'})do
   local original=member[field];member[field]=field=='action'and {}or true
   denied('allocated, started or expanding pending member retained cancellation: '..field)
   member[field]=original
  end
  local original=member.forceCancel;member.forceCancel=function()end
  denied('changed pending forceCancel retained operation authority');member.forceCancel=original
 end
 token.toolkitStarted=true;denied('started producer token retained all-waiting permission');token.toolkitStarted=nil
 f.player.queue.current=nil;denied('missing exact independent current retained waiting permission')
 f.player.queue.current=f.independent
 f.independent.toolkitQueueOperation=token;denied('same-operation current retained all-waiting permission')
 f.independent.toolkitQueueOperation={}
 local originalLogic=f.panel.logic;f.panel.logic={}
 denied('replaced panel logic retained cleanup ownership');f.panel.logic=originalLogic
 local originalArgs=f.barrier.onCompleteArgs;f.barrier.onCompleteArgs={f.panel,true}
 denied('changed pending continuation arguments retained cancellation');f.barrier.onCompleteArgs=originalArgs
 local originalStop=f.barrier.stop;f.barrier.stop=function()end
 denied('changed pending wait stop retained operation authority');f.barrier.stop=originalStop
 if f.transfers[1]then
  local pickup=f.transfers[1]
  local original=pickup.stop;pickup.stop=function()end
  denied('changed pending pickup stop retained whole-operation authority');pickup.stop=original
  pickup.queueList[1].items[2]=f.placed
  denied('merged pending transfer retained cancellation');pickup.queueList[1].items[2]=nil
  pickup.fixtureUnsupportedTransfer=true
  denied('unsupported pending pickup retained cancellation');pickup.fixtureUnsupportedTransfer=nil
  local source=pickup.item.container;pickup.item.container=f.root
  denied('moved pending input retained source ownership');pickup.item.container=source
 end
 if withApproach then
  local approach=f.members[1]
  approach.fixtureChangedApproach=true
  denied('changed approach retained pending operation authority');approach.fixtureChangedApproach=nil
  local source=approach.fixtureContainer;approach.fixtureContainer=f.root
  denied('different approach source retained operation authority');approach.fixtureContainer=source
 end
 local unknown={Type='UnknownPreparation',character=f.player,toolkitQueueOperation=token}
 table.insert(originalList,#originalList,unknown)
 denied('unknown same-token member retained operation authority');table.remove(originalList,#originalList-1)
 local member=table.remove(originalList,2)
 denied('missing original pending member retained operation authority');table.insert(originalList,2,member)
 originalList[#originalList+1]=f.barrier
 denied('split producer token retained operation authority');table.remove(originalList)
 local copy={};for index,action in ipairs(originalList)do copy[index]=action end
 f.player.queue.queue=copy;denied('replacement list retained stale waiting authority');f.player.queue.queue=originalList
 allowed()
 -- Match the shared editor's removal plus captured forceCancel ordering. This
 -- fixture does not load or qualify the production controller or native reset.
 local contracts={}
 for _,action in ipairs(f.members)do contracts[action]=behavior.inspect(action)end
 token.toolkitCancelled=true
 for index=#f.members,1,-1 do
  local action=table.remove(originalList,index+1)
  assert(action==f.members[index])
  local contract=contracts[action]
  if contract then contract.forceCancel(action)else action:forceCancel()end
 end
 f.barrier:forceCancel();f.barrier:stop()
 assert(f.panel.stops==1 and f.panel.stopAll and f.panel.outputCancelCalls==1 and f.panel.untracked,
  'pending operation did not clean native panel ownership exactly once')
 assert(f.panel.craftTimes==nil and f.panel.progressiveCraftBatch==nil and f.panel.queuedCraftActions==nil
  and f.panel.ncPendingTransferIds==nil and f.panel.ncIterationInputs==nil and #f.panel.ncReturnEntries==0)
 local storage=rootInputs and f.root or f.bag
 assert(storage.items[1]==f.bagTool and storage.items[2]==f.placed and storage.items[3]==f.consumed
  and (rootInputs or not next(f.root.items)), 'pending cancellation moved or consumed untouched inputs')
 f.barrier:perform()
 for _=1,10 do NC_VanillaInputTransfer.onReturnTick()end
 assert(not f.panel.logic.handcraftCreated and not NC_VanillaInputTransfer.isReturningInputs(f.player)
  and #originalList==2 and originalList[1]==f.independent and originalList[2]==tail
  and f.player.queue.current==f.independent and not f.independent.forceCancelled and not tail.forceCancelled
  and f.player.clears==0,'pending cancellation disturbed independent work or scheduled craft/returns')
end
function adapterActivePickupBehavior(source,client,allCompatible)
 neatFixtureClient=client
 local behavior=NeatNativeFixture.installAdapter(source)
 PZSurvivorToolkit.ActionQueueCraft.plainHandcraftResources=function(recipe)return recipe end
 local f
 if allCompatible then
  f=fixture(true,true,{quantity=3,allCompatible=true,onlyBorrowIngredient=true})
 else
  f=NeatNativeFixture.startOrdinarySingle()
  -- Ordinary crafts can finish a later singleton once adjacent transfers are paid.
  NeatNativeFixture.pickup(f,2)
 end
 local current=f.transfers[allCompatible and 1 or 3];f.player.queue.current=current
 local native={started=true}
 function native:isStarted()return self.started end
 function native:finished()return false end
 function native:isForceComplete()return false end
 current.action=native;current.started=true
 nextTransaction=nextTransaction+1;current.transactionId=nextTransaction
 local token=current.toolkitQueueOperation
 local tail={Type='ISReadABook',character=f.player,toolkitQueueOperation={}}
 f.player.queue.queue[#f.player.queue.queue+1]=tail
 local function allowed()
  local contract=assert(behavior.inspect(current),'exact active pickup lost its contract')
  assert(contract.interrupt==nil and contract.preparationFinish and contract.cancelOperation,
   'exact active pickup was not admitted as native finish-step')
  local pending=assert(behavior.inspect(f.barrier),'owned pending preparation lost its contract')
  assert(pending.cancelOperation and pending.cancelWaiting,'qualified current did not admit its untouched suffix')
 end
 local function denied(message)
  for index=1,2 do
   local contract=behavior.inspect(f.player.queue.queue[index])
   assert(not contract or not contract.cancelOperation,message)
  end
 end
 allowed()
 current.started=false;denied('unstarted Lua transfer retained cancellation');current.started=true
 native.started=false;denied('unstarted native allocation retained cancellation');native.started=true
 current.action=nil;denied('missing allocation retained cancellation');current.action=native
 current.queueList[2]=current.queueList[1]
 denied('merged native transfer groups retained cancellation');current.queueList[2]=nil
 current.queueList[1].items[2]=f.bagTool
 denied('mixed native transfer items retained cancellation');current.queueList[1].items[2]=nil
 current.queueList[1].items[1]=f.bagTool
 denied('different native transfer item retained cancellation');current.queueList[1].items[1]=current.item
 current.allowMissingItems=true;denied('allow-missing transfer retained cancellation');current.allowMissingItems=nil
 current.fixtureChangedNativeBinding=true;denied('changed native transfer binding retained cancellation')
 current.fixtureChangedNativeBinding=nil
 local copied=setmetatable({},getmetatable(current))
 for key,value in pairs(current)do copied[key]=value end
 f.player.queue.queue[1]=copied;f.player.queue.current=copied
 assert(not behavior.matches(copied) and not behavior.inspect(copied),'copied action inherited an enrollment receipt')
 f.player.queue.queue[1]=current;f.player.queue.current=current
 local originalList=f.player.queue.queue
 f.player.queue.queue={current,f.barrier,tail}
 assert(not behavior.inspect(current),'replaced queue list retained a stale batch receipt')
 f.player.queue.queue=originalList
 current.fixtureUnsupportedTransfer=true
 denied('nonordinary current pickup retained operation cancellation');current.fixtureUnsupportedTransfer=nil
 local originalArgs=f.barrier.onCompleteArgs;f.barrier.onCompleteArgs={f.panel,true}
 denied('changed suffix wait retained finish-step');f.barrier.onCompleteArgs=originalArgs
 local originalSource=current.srcContainer;current.srcContainer=f.root
 denied('stale pickup source retained operation cancellation');current.srcContainer=originalSource
 f.barrier.started=true;denied('started suffix wait retained finish-step');f.barrier.started=nil
 f.barrier.action={};denied('allocated suffix wait retained finish-step');f.barrier.action=nil
 local stop=f.barrier.stop;f.barrier.stop=function()end
 denied('changed suffix stop retained finish-step');f.barrier.stop=stop
 table.insert(f.player.queue.queue,2,f.transfers[2] or current)
 denied('adjacent native transfer retained finish-step');table.remove(f.player.queue.queue,2)
 if allCompatible then
  local late=fixture(true,true,{quantity=3,allCompatible=true})
  NeatNativeFixture.pickup(late,2)
  local latePickup=late.transfers[3]
  late.player.queue.current=latePickup;latePickup.action=native;latePickup.started=true
  latePickup.transactionId=current.transactionId
  assert(not behavior.inspect(latePickup).cancelOperation and not behavior.inspect(late.barrier).cancelOperation,
   'late ALL pickup acquired cancellation without native prefix receipts')
 end
 table.insert(f.player.queue.queue,3,f.barrier)
 denied('duplicate same-token wait retained finish-step');table.remove(f.player.queue.queue,3)
 if client then
  local id=current.transactionId;current.transactionId=0
  denied('missing Host transaction retained cancellation');current.transactionId=id
  transactionStates[id]='completed';denied('already-completed Host transaction retained new cancellation')
  transactionStates[id]='rejected';denied('rejected Host transaction retained cancellation');transactionStates[id]=nil
 end
 allowed()
 -- Model the production finish-step sequence: accept the exact current step,
 -- invalidate its operation, finish its paid native transfer, then remove only
 -- the untouched suffix. Production Policy/Lifecycle/Settlement are not loaded.
 f.player.queue.toolkitGroupCancel={action=current,token=token};token.toolkitCancelled=true
 assert(not behavior.inspect(current),'invalidated producer retained a new edit permission')
 effect(current);transactionStates[current.transactionId]='completed'
 table.remove(f.player.queue.queue,2):forceCancel()
 assert(f.panel.stops==1 and f.panel.stopAll and f.panel.outputCancelCalls==1,
  'suffix wait did not reset the native panel exactly once')
 assert(f.root.items[1]==f.bagTool and f.root.items[2]==f.placed and f.root.items[3]==f.consumed,
  'finish-step lost already-paid pickup effects')
 assert(f.panel.progressiveCraftBatch==nil and f.panel.ncPendingTransferIds==nil and #f.panel.ncReturnEntries==0)
 assert(table.remove(f.player.queue.queue,1)==current and f.player.queue.queue[1]==tail)
 f.player.queue.current=tail;f.barrier:perform()
 for _=1,10 do NC_VanillaInputTransfer.onReturnTick()end
 assert(not f.panel.logic.handcraftCreated and not NC_VanillaInputTransfer.isReturningInputs(f.player)
  and #f.player.queue.queue==1,'finished pickup created craft/returns or disturbed independent work')
end
function adapterAllWorldPickup(source,client,approach)
 neatFixtureClient=client
 local behavior=NeatNativeFixture.installAdapter(source)
 PZSurvivorToolkit.ActionQueueCraft.plainHandcraftResources=function(recipe)return recipe end
 local f=fixture(true,true,{quantity=3,allCompatible=true,worldInputs=true,approach=approach})
 local first,second=f.transfers[1],f.transfers[2]
 local sourceA,sourceB=f.worldSources[1],f.worldSources[2]
 local queue=f.player.queue
 if approach then assert(table.remove(queue.queue,1)==f.members[1])end
 queue.current=first
 first.action={isStarted=function()return true end};first.started=true;first.transactionId=client and 1 or 0
 local tail={Type='ISReadABook',character=f.player,toolkitQueueOperation={}}
 queue.queue[#queue.queue+1]=tail
 local function allowed()
  local current=behavior.inspect(first)
  local waiting=behavior.inspect(f.barrier)
  return current and current.preparationFinish and current.cancelOperation and waiting and waiting.cancelWaiting
 end
 assert(allowed(),'separate exact world pickup lost native finish permission')
 sourceA.adjacent=false
 assert(not allowed(),'active source no longer adjacent')
 sourceA.adjacent=true
 local playerSquare=f.player.getCurrentSquare
 f.player.getCurrentSquare=function()return {canReachTo=function()return false end}end
 assert(not allowed(),'source behind an unreachable square retained permission')
 f.player.getCurrentSquare=playerSquare
 sourceB.adjacent=false
 assert(not allowed(),'pending source no longer adjacent')
 sourceB.adjacent=true
 sourceA.parent.index=99
 assert(not allowed(),'object index was moved from native world endpoint')
 sourceA.parent.index=1
 sourceA.parent.slot=sourceB
 assert(not allowed(),'world parent slot was changed')
 sourceA.parent.slot=sourceA
 sourceB.fixtureNested=sourceA
 assert(not allowed(),'a nested pending world bag was treated as direct storage')
 sourceB.fixtureNested=nil
 local exact=sourceB.items[second.item.id]
 sourceB.items[second.item.id]=item(second.item.id,sourceB)
 assert(not allowed(),'replacement object with the original ID retained permission')
 sourceB.items[second.item.id]=exact
 first.queueList[1].items[2]=second.item
 assert(not allowed(),'changed native payload retained permission')
 first.queueList[1].items[2]=nil
 if client then
  transactionStates[1]='rejected'
  assert(not allowed(),'rejected world transaction retained permission')
  transactionStates[1]=nil
 end
 if approach then
  local pendingApproach=queue.queue[2]
  pendingApproach.fixtureChangedApproach=true
  assert(not allowed(),'replaced pending approach retained permission')
  pendingApproach.fixtureChangedApproach=nil
 end
 assert(allowed())
 local token=first.toolkitQueueOperation
 queue.toolkitGroupCancel={action=first,token=token};token.toolkitCancelled=true
 effect(first)
 local remaining=table.remove(queue.queue,2)
 if approach then remaining:forceCancel();remaining=table.remove(queue.queue,2)end
 assert(remaining==second);remaining:forceCancel()
 assert(table.remove(queue.queue,2)==f.barrier);f.barrier:forceCancel()
 assert(table.remove(queue.queue,1)==first and queue.queue[1]==tail and #queue.queue==1
  and f.root.items[first.item.id]==first.item and sourceB.items[second.item.id]==second.item
  and not f.panel.craftTimes and not f.panel.logic.handcraftCreated
  and not NC_VanillaInputTransfer.isReturningInputs(f.player),'world pickup cancellation changed a native endpoint or tail')
end
function adapterAllPaidPreparation(source,client)
 neatFixtureClient=client
 local behavior,_,observer=NeatNativeFixture.installAdapter(source)
 PZSurvivorToolkit.ActionQueueCraft.plainHandcraftResources=function(recipe)return recipe end
 local f=fixture(true,true,{quantity=3,allCompatible=true})
 local queue=f.player.queue
 local native={isStarted=function()return true end}
 local current=f.transfers[3]
 current.action={isStarted=native.isStarted};current.started=true
 nextTransaction=nextTransaction+1;current.transactionId=nextTransaction
 local function canCancel()
  local contract=behavior.inspect(current)
  return contract and contract.cancelOperation
 end
 for i=1,2 do
  local pickup=f.transfers[i]
  queue.current=pickup;pickup.action=native;pickup.started=true
  nextTransaction=nextTransaction+1;pickup.transactionId=nextTransaction
  if client then
   transactionStates[nextTransaction]='rejected'
   assert(not observer.begin(pickup,'perform'),'Host refusal produced a pickup observation')
   transactionStates[nextTransaction]='completed'
  end
  assert(observer.begin(pickup,'perform'),'native singleton completion was not observed')
  effect(pickup)
  pickup.started=false;pickup.transactionId=0;pickup.queueList={}
  assert(table.remove(queue.queue,1)==pickup)
  if i==2 then
   queue.current=current
   assert(not canCancel(),'physical item arrival alone admitted a late cancellation')
  end
  observer.finish(pickup,'perform',true)
 end
 assert(canCancel() and behavior.inspect(f.barrier).cancelWaiting,
  'completed original prefix did not admit the later separate pickup')
 f.placed.container=f.bag
 assert(not canCancel(),'an earlier pickup no longer at its paid endpoint retained permission')
 f.placed.container=f.root
 local earlier=f.transfers[1]
 local stop=earlier.stop;earlier.stop=function()end
 assert(not canCancel(),'substituted earlier callback retained permission')
 earlier.stop=stop
 assert(canCancel(),'unchanged paid prefix lost its cancellation permission')
end

function adapterActiveCraftBehavior(source,nativeSource,client)
 neatFixtureClient=client
 -- Execute the hash-pinned game's unchanged stop(), including its native
 -- onCancel then onComplete order. Action construction/start and authority
 -- receipts remain explicit doubles; no production controller is loaded.
 assert(loadstring(nativeSource,'@ISHandcraftAction.lua'))()
 local behavior=NeatNativeFixture.installAdapter(source)
 local f=NeatNativeFixture.startOrdinarySingle();NeatNativeFixture.pickup(f)
 f.player.queue.current=f.barrier
 local action=NeatNativeFixture.crossBarrier(f)
 local tail={Type='ISReadABook',character=f.player,toolkitQueueOperation={}}
 f.player.queue.queue[#f.player.queue.queue+1]=tail;f.player.queue.current=action
 local function denied(message)
  local contract=behavior.inspect(action)
  assert(not contract or not contract.cancelOperation,message)
 end
 denied('waiting craft gained active cancellation before native start')
 local native={started=true}
 function native:isStarted()return self.started end
 function native:finished()return false end
 function native:isForceComplete()return false end
 action.action=native;action.craftStarted=true
 -- Native start owns an action logic distinct from the UI panel logic.
 action.logic={getPlayer=function()return f.player end,getRecipe=function()return action.craftRecipe end,
  getRecipeData=function()return f.panel.logic:getRecipeData()end}
 action.onStartFunc(action.onStartTarget,action)
 assert(f.panel.logic.startedAction==action)
 local receipt={native=native,state='started'};craftReceipts[action]=receipt
 local function allowed()
  local contract=assert(behavior.inspect(action),'started ordinary craft lost its active contract')
  assert(contract.cancelOperation and contract.interrupt=='audited-stop' and contract.callbacksSafe,
   'paid started ordinary craft was not eligible for native stop')
 end
 allowed()
 action.craftStarted=false;denied('craft without native start marker retained cancellation');action.craftStarted=true
 native.started=false;denied('unstarted native craft retained cancellation');native.started=true
 action.action=nil;denied('craft with no native allocation retained cancellation');action.action=native
 action.fixtureChangedNativeBinding=true;denied('unsupported native binding retained active cancellation')
 action.fixtureChangedNativeBinding=nil
 action.force=true;denied('forced craft retained ordinary stop authority');action.force=nil
 action.recipeItem=f.bagTool;denied('recipe-at-hand craft retained ordinary stop authority');action.recipeItem=nil
 for _,name in ipairs({'onStartFunc','onCancelFunc','onCompleteFunc','onStartTarget','onCancelTarget','onCompleteTarget'})do
  local original=action[name];action[name]=name:find('Func')and function()end or {}
  denied('changed craft callback/target retained cancellation: '..name);action[name]=original
 end
 local recipe=action.craftRecipe;action.craftRecipe={}
 denied('different craft recipe retained cancellation');action.craftRecipe=recipe
 f.root.items[3]=nil;denied('lost paid material retained active craft cancellation');f.root.items[3]=f.consumed
 f.consumed.container=f.bag;denied('moved paid material retained active craft cancellation');f.consumed.container=f.root
 local consumed=f.consumed.getIsCraftingConsumed;f.consumed.getIsCraftingConsumed=function()return true end
 denied('already-consumed material retained active craft cancellation');f.consumed.getIsCraftingConsumed=consumed
 local inputs=action.items;action.items=list({f.bagTool,f.placed})
 denied('incomplete action input snapshot retained cancellation');action.items=inputs
 local data=action.logic.getRecipeData
 action.logic.getRecipeData=function()return {getAllInputItems=function()return list({f.bagTool,f.placed})end}end
 denied('lost live applied material retained cancellation');action.logic.getRecipeData=data
 f.player.queue.current=tail;denied('noncurrent craft retained active cancellation');f.player.queue.current=action
 local tailToken=tail.toolkitQueueOperation;tail.toolkitQueueOperation=action.toolkitQueueOperation
 denied('craft with a same-token suffix retained singleton stop authority');tail.toolkitQueueOperation=tailToken
 local copied=setmetatable({},getmetatable(action))
 for key,value in pairs(action)do copied[key]=value end
 assert(not behavior.matches(copied) and not behavior.inspect(copied),'copied craft inherited its enrollment receipt')
 if client then
  craftReceipts[action]=nil;denied('Host craft without Started authority retained cancellation');craftReceipts[action]=receipt
  receipt.state='completed';denied('completed Host craft retained new stop permission');receipt.state='started'
  receipt.native={};denied('stale Host allocation receipt retained cancellation');receipt.native=native
 end
 allowed()
 local token=action.toolkitQueueOperation
 f.player.queue.toolkitGroupCancel={action=action,token=token};token.toolkitCancelled=true
 action:stop()
 assert(action.stopped and f.panel.outputCancelCalls==1,'native onCancel did not execute exactly once')
 assert(f.panel.stops==2 and f.panel.stopModes[1]==true and f.panel.stopModes[2]==false and f.panel.outputDone,
  'native stop lost cancel-then-complete callback order')
 assert(f.panel.craftTimes==nil and f.panel.progressiveCraftBatch==nil and f.panel.queuedCraftActions==nil
  and f.panel.ncPendingTransferIds==nil and #f.panel.ncReturnEntries==0)
 assert(f.root.items[1]==f.bagTool and f.root.items[2]==f.placed and f.root.items[3]==f.consumed,
  'native craft cancellation lost paid inputs or ran recipe effects')
 assert(table.remove(f.player.queue.queue,1)==action and f.player.queue.queue[1]==tail)
 f.player.queue.current=tail
 for _=1,10 do NC_VanillaInputTransfer.onReturnTick()end
 assert(not NC_VanillaInputTransfer.isReturningInputs(f.player) and #f.player.queue.queue==1,
  'active craft cancellation queued returns or disturbed independent work')
end
function stockSmartStoreFallback(source,unavailable)
 local router=assert(loadstring(source,'@NC_OutputDestination.lua'))()
 local root=container('inventory')
 local shelf=container('shelf')
 function root:getItems()
  local values=list()
  for _,value in pairs(self.items)do values:add(value)end
  return values
 end
 function shelf:getParent()return self end
 function shelf:getItems()return list()end
 function shelf:hasRoomFor()return self.available end
 function shelf:isItemAllowed()return true end
 local actor={getInventory=function()return root end}
 local nearby=list({shelf})
 ISInventoryPaneContextMenu={getContainers=function()return nearby end}
 local queued=0
 ISInventoryTransferUtil.newInventoryTransferAction=function()
  queued=queued+1;error('unavailable Smart Store queued an output transfer')
 end
 local panel={player=actor,craftTimes=1,outputDestination={mode='external'}}
 local resultScript={}
 local recipe={
  getOutputs=function()return list({{getResourceType=function()return ResourceType.Item end,
   getIntAmount=function()return 1 end}})end,
  canOutputItem=function(_,script)return script==resultScript end,
 }
 local original=item(1,root)
 function original:getScriptItem()return resultScript end
 shelf.available=true
 router.beginCraft(panel,{craftRecipe=recipe})
 assert(panel._ncOutputCapture.seen[original.id])
 local fresh=item(2,root)
 function fresh:getScriptItem()return resultScript end
 local finished=0
 router.afterCraft(panel,function()
  finished=finished+1;panel.craftTimes=nil
 end)
 assert(panel._ncOutputPending,'routed completion did not wait for stock delivery')
 if unavailable=='full'then shelf.available=false else nearby=list()end
 for _=1,15 do router.onTick()end
 assert(finished==1 and queued==0 and not panel._ncOutputPending and not panel._ncOutputCapture
  and root:getItemById(original.id)==original and root:getItemById(fresh.id)==fresh
  and fresh:getContainer()==root and #shelf:getItems()==0,
  'stock fallback lost or transferred a native output or pre-existing item')
end

function adapterRoutedCraftStop(source,nativeSource,lifecycleSource,diagnosticsSource,mode,outcome)
 neatFixtureClient=true
 assert(loadstring(nativeSource,'@ISHandcraftAction.lua'))()
 NC_OutputDestination.beginCraft=function(panel,action)
  panel._ncOutputCapture={recipe=action.craftRecipe,selection={mode=panel.outputDestination.mode}}
 end
 NC_OutputDestination.cancel=function(panel)
  panel.outputCancelCalls=(panel.outputCancelCalls or 0)+1
  panel._ncOutputCapture,panel._ncOutputPending=nil,nil
 end
 local route
 NC_OutputDestination.afterCraft=function(panel,continuation)
  assert(not route,'stock output callback dispatched twice')
  route={panel=panel,capture=assert(panel._ncOutputCapture),continuation=continuation}
  panel._ncOutputCapture,panel._ncOutputPending=nil,route
 end
 local behavior,adapter,observer=NeatNativeFixture.installAdapter(source)
 local f=fixture(true,true,{waiting=true,outputMode=mode})
 local q,toolkit=f.player.queue,PZSurvivorToolkit
 assert(table.remove(q.queue,1)==f.independent);q.current=nil
 NeatNativeFixture.pickup(f);q.current=f.barrier
 local body=NeatNativeFixture.crossBarrier(f);q.current=body
 local tail={Type='ISReadABook',character=f.player,toolkitQueueOperation={},item=item(77,f.root)}
 q.queue[2]=tail
 local native={isStarted=function()return true end}
 body.action,body.craftStarted=native,true
 body.onStartFunc(body.onStartTarget,body)
 local capture=assert(f.panel._ncOutputCapture)
 local receipt={native=native,state='started'}
 craftReceipts[body]=receipt
 local now,allocated=0,true
 function getTimestampMs()return now end
 function f.player:getPlayerNum()return 0 end
 function f.player:isLocalPlayer()return true end
 function f.player:isDead()return false end
 function f.player:isAsleep()return false end
 function f.player:isPlayerMoving()return false end
 function f.player:pressedMovement()return false end
 function f.player:pressedCancelAction()return false end
 function f.player:getCharacterActions()
  return {contains=function(_,action)return action==native and allocated end}
 end
 function getSpecificPlayer(id)if id==0 then return f.player end end
 ISQueueActionsAction={}
 toolkit.ActionQueue={}
 toolkit.ActionQueueOperations.adoptCommandLifecycle=function()end
 toolkit.ActionQueuePolicy.editUnchanged=function(queue,snapshot)return queue.queue==snapshot end
 toolkit.ActionQueuePolicy.isIndependentSkillReader=function(action)return action==tail end
 local requireOriginal=require
 require=function(name)
  if name=='TimedActions/ISQueueActionsAction' or name=='PZSurvivorToolkit/ActionQueueOperations'then return end
  if name=='PZSurvivorToolkit/CompatibilityDiagnostics'then
   return assert(loadstring(diagnosticsSource,'@CompatibilityDiagnostics.lua'))()
  end
  if name=='PZSurvivorToolkit/ActionQueueTransfers'then return toolkit.ActionQueueTransfers end
  return requireOriginal(name)
 end
 local lifecycle=assert(loadstring(lifecycleSource,'@ActionQueueLifecycle.lua'))()
 require=requireOriginal
 assert(lifecycle.registerObserver('test-production-adapter',observer))
 local baseStop=ISBaseTimedAction.stop
 ISBaseTimedAction.stop=function(action)
  assert(lifecycle.deferStop(q,action),'guard did not hold the native Base.stop reset')
  baseStop(action)
 end
 assert(lifecycle.bindStopBridge(baseStop,ISBaseTimedAction.stop))
 local function cancelAllowed()
  local contract=behavior.inspect(body)
  return contract and contract.routedStop and contract.cancelOperation
 end
 local decision={allowed=true,first=1,last=1,snapshot=q.queue}
 receipt.state='completed'
 assert(not cancelAllowed() and not adapter.requestRoutedCraftStop(q,body,decision),
  'terminal receipt was admitted as a new stop')
 receipt.state='started'
 assert(cancelAllowed() and adapter.requestRoutedCraftStop(q,body,decision))
 assert(body.forceStopped and not adapter.requestRoutedCraftStop(q,body,decision))
 if outcome=='native-completed'then
  assert(observer.begin(body,'perform'))
  f.root.items[3]=nil;f.consumed.container=nil
  body.onCompleteFunc(body.onCompleteTarget)
  observer.finish(body,'perform',true)
  q.toolkitOutcomeWait.localCompleted=true
  receipt.state='completed'
 else
  body:stop()
  assert(body.stopped and not f.panel.stops and not route and f.panel._ncOutputCapture==capture,
   'local native stop cleared the stock router before the receipt')
  allocated=false
  assert(lifecycle.pollStopOutcome(q,body)=='waiting')
  if outcome=='unknown'then now=31000 else receipt.state=outcome end
  if outcome=='completed'then f.root.items[3]=nil;f.consumed.container=nil end
 end
 allocated=false
 assert(lifecycle.pollStopOutcome(q,body)==(outcome=='native-completed'and 'completed'or outcome))
 local valid,cleanup=lifecycle.takeStopCleanup(q,body)
 assert(valid and cleanup);cleanup(body);cleanup(body)
 assert(body.stop==ISHandcraftAction.stop and body.onCancelFunc==f.panel.onHandcraftActionCancelled
  and body.onCompleteFunc==f.panel.onHandcraftActionComplete and q.queue[2]==tail
  and not body.toolkitQueueOperation.toolkitCancelled)
 if outcome=='completed'or outcome=='native-completed'then
  assert(route and route.capture==capture and route.capture.selection.mode==mode
   and f.panel.stops==1 and not f.panel.stopAll and not f.panel.outputCancelCalls)
  f.panel._ncOutputPending=nil;route.continuation()
  assert(NC_VanillaInputTransfer.isReturningInputs(f.player))
 else
  assert(not route and f.panel.stops==1 and f.panel.stopAll and f.panel.outputCancelCalls==1
   and not f.panel.craftTimes and not f.panel._ncOutputCapture and not NC_VanillaInputTransfer.isReturningInputs(f.player))
  assert(f.root.items[3]==f.consumed)
 end
end

function singleCraftBarrier()
 local f=NeatNativeFixture.startSingle()
 assert(not f.panel.logic.handcraftCreated and not next(f.panel.queuedCraftActions),
  'startHandcraft created an action before the transfers')
 NeatNativeFixture.pickup(f)
 assert(not f.panel.logic.handcraftCreated and not next(f.panel.queuedCraftActions),
  'pickup created an action before the native barrier')
 assert(#f.player.queue.queue==1 and f.player.queue.queue[1]==f.barrier)
 local action=NeatNativeFixture.crossBarrier(f)
 assert(action and action.Type=='ISHandcraftAction' and f.panel.logic.handcraftCreated==1)
 assert(f.panel.queuedCraftActions[action] and action.onCancelFunc==f.panel.onHandcraftActionCancelled
  and action.onCompleteFunc==f.panel.onHandcraftActionComplete and action.onStartFunc==f.panel.onHandcraftActionStart,
  'native action registration lost panel callbacks')
 assert(not f.panel.ncPendingTransferIds and not f.panel.ncIterationInputs)
 assert(not NC_VanillaInputTransfer.isReturningInputs(f.player),'returns began before craft completion')
end
function singleTransferStop()
 local f=NeatNativeFixture.startSingle();NeatNativeFixture.pickup(f)
 -- Model the engine discarding the stopped chain, leaving independent work.
 local tail={Type='ISReadABook'};f.player.queue.queue={tail}
 f.transfers[3]:stop()
 assert(f.transfers[3].stopped and f.transfers[3].stopCalls==1,'base transfer stop not called exactly once')
 assert(f.panel.stops==1 and f.panel.stopAll and f.panel.outputCancelCalls==1,
  'native cancellation callback did not run exactly once')
 assert(f.panel.craftTimes==nil and f.panel.progressiveCraftBatch==nil and f.panel.queuedCraftActions==nil
  and f.panel.currentCraftQuantity==1 and f.panel.quantityInput.text=='1' and f.panel.untracked,
  'native cancellation retained single-craft panel state')
 assert(not f.panel.ncPendingTransferIds and not f.panel.ncIterationInputs and #f.panel.ncReturnEntries==0)
 assert(f.root.items[1]==f.bagTool and f.root.items[2]==f.placed and f.root.items[3]==f.consumed,
  'native cancellation changed already-paid pickup effects')
 assert(NC_ReturnToPlace.getSavedOrigin(f.placed) and NC_ReturnToPlace.getSavedContainerOrigin(f.bagTool),
  'native cancellation lost manual recovery provenance')
 -- A stale continuation must not resurrect the action or schedule returns.
 f.barrier:perform()
 for _=1,10 do NC_VanillaInputTransfer.onReturnTick()end
 assert(not f.panel.logic.handcraftCreated and not NC_VanillaInputTransfer.isReturningInputs(f.player))
 assert(#f.player.queue.queue==1 and f.player.queue.queue[1]==tail and f.player.clears==0,
  'native cancellation started returns or disturbed independent work')
end
function singleCraftCompletion()
 local f=NeatNativeFixture.startSingle();NeatNativeFixture.pickup(f)
 local action=NeatNativeFixture.crossBarrier(f)
 action.onStartFunc(action.onStartTarget,action)
 assert(f.panel.logic.startedAction==action)
 -- Recipe effects remain modeled: the consumed ID disappears before the real
 -- Neat completion callback schedules native returns for surviving exact IDs.
 f.root.items[3]=nil;f.consumed.container=nil
 assert(table.remove(f.player.queue.queue,1)==action)
 action.onCompleteFunc(action.onCompleteTarget)
 assert(f.panel.stops==1 and not f.panel.stopAll and f.panel.outputDone and f.panel.untracked
  and f.panel.craftTimes==nil and f.panel.progressiveCraftBatch==nil and f.panel.queuedCraftActions==nil)
 local actions=settle(f)
 assert(#actions==2 and actions[1].item==f.bagTool and actions[2].item==f.placed,
  'single completion did not return only surviving exact native inputs')
 assert(f.bag.items[1]==f.bagTool and f.placed.world and not f.root.items[3] and f.player.clears==0)
 NC_VanillaInputTransfer.onReturnTick();assert(#f.player.queue.queue==0,'single completion repeated cleanup')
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
function placementRejection()
 local f=fixture()
 local origin=assert(NC_ReturnToPlace.getSavedOrigin(f.placed))
 local ok,action=NC_ReturnToPlace.queueReturn(f.player,f.placed,origin,true)
 assert(ok and action:isValid(),'expected a prepared native placement')
 local complete=ISDropWorldItemAction.complete
 local staleWorld={syncExtendedPlacement=function(self)self.synced=true end}
 f.placed.world=staleWorld
 ISDropWorldItemAction.complete=function()return false end
 assert(action:complete()==false,'explicit native rejection was swallowed')
 assert(f.root.items[f.placed:getID()]==f.placed and f.placed.world==staleWorld and not staleWorld.synced
  and NC_ReturnToPlace.getSavedOrigin(f.placed)==origin,'rejected placement lost its item or recovery hint')
 f.placed.world=nil
 ISDropWorldItemAction.complete=function(self)complete(self)end
 assert(action:complete()==nil and f.placed.world and f.placed.world.synced
  and not f.root.items[f.placed:getID()] and not f.placed.data.NeatCraftingReturnToPlace,
  'legacy nil completion lost precise placement')
 ISDropWorldItemAction.complete=complete
end
