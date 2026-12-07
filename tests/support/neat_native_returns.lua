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
ISBaseTimedAction.forceCancel=function(self)self.forceCancelled=true end
function ISBaseTimedAction:beginAddingActions()self._isAddingActions=true;self._numAddedActions=0 end
function ISBaseTimedAction:endAddingActions()self._isAddingActions=nil;self._numAddedActions=nil end
ISInventoryTransferAction=ISBaseTimedAction:derive('ISInventoryTransferAction')
ISHandcraftAction=ISBaseTimedAction:derive('ISHandcraftAction')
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
local adapterProof,adapterToken
local transactionStates,nextTransaction={},0
local craftReceipts={}
function isClient()return neatFixtureClient==true end
function isItemTransactionDone(id)return transactionStates[id]=='completed'end
function isItemTransactionRejected(id)return transactionStates[id]=='rejected'end
function require(name)
 if neatAdapterBootstrap and name=='PZSurvivorToolkit/SourceProof'then return adapterProof end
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
NC_RecipeAtHandBenefit={isRequiredForCraft=function()return false end,clearUnneededActionItem=function()end}
NC_BatchInputSelection={capture=function()return {}end,apply=function()return true end}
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
  action.toolkitQueueOperation=adapterToken or {}
  local current=q[1]
  if current and current._isAddingActions then
   current._numAddedActions=current._numAddedActions+1
   table.insert(q,1+current._numAddedActions,action);return action
  end
 end
 q[#q+1]=action;return action
end
function ISTimedActionQueue.clear(player)player.clears=player.clears+1;player.queue.queue={}end
ISInventoryTransferUtil={newInventoryTransferAction=function(player,item,source,destination)
 local a=setmetatable({Type='ISInventoryTransferAction',character=player,item=item,source=source,destination=destination,
  srcContainer=source,destContainer=destination,started=false,transactionId=0,
  queueList={{items={item},type=item:getFullType(),time=30}}},ISInventoryTransferAction)
 function a:stop()self.stopped=true;self.stopCalls=(self.stopCalls or 0)+1 end
 function a:setAllowMissingItems(value)self.allowMissing=value;self.allowMissingItems=value end
 function a:setOnComplete(fn,...)self.callback=fn;self.args={...}end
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
local function item(id,c)
 local t={kind='InventoryItem',id=id,container=c,data={},rotation={1.1,2.2,3.3}}
 if c then c.items[id]=t end
 function t:getID()return self.id end;function t:getContainer()return self.container end
 function t:getFullType()return 'Base.Hammer'end;function t:getModData()return self.data end
 function t:getWorldItem()return self.world end;function t:getUnequippedWeight()return 1 end
 function t:getIsCraftingConsumed()return false end
 function t:setJobDelta(value)self.jobDelta=value end
 function t:getWorldXRotation()return self.rotation[1]end
 function t:getWorldYRotation()return self.rotation[2]end
 function t:getWorldZRotation()return self.rotation[3]end
 function t:setWorldXRotation(v)self.rotation[1]=v end
 function t:setWorldYRotation(v)self.rotation[2]=v end
 function t:setWorldZRotation(v)self.rotation[3]=v end
 return t
end
local function fixture(single,ordinary)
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
 function player:getCurrentSquare()return square end;function player:hasTimedActions()return #self.queue.queue>0 end
 getCell=function()return {getGridSquare=function(_,x,y,z)
  if x==100 and y==200 and z==0 then return square end
 end}end
 local bagTool,placed,consumed=item(1,bag),item(2,floor),item(3,bag)
 placed.world={getSquare=function()return square end,isIgnoreRemoveSandbox=function()return true end,
  isExtendedPlacement=function()return true end,getOffX=function()return .21 end,
  getOffY=function()return .32 end,getOffZ=function()return .43 end}
 if ordinary then floor.items[2]=nil;bag.items[2]=placed;placed.container=bag;placed.world=nil end
 -- An old world hint on a now-bag item must never override the true bag source.
 NC_ReturnToPlace.saveOrigin(bagTool,{x=999,y=999,z=0})
 local inputs=list({bagTool,placed,consumed});local scripts=list()
 for _,input in ipairs(inputs)do scripts:add({getResourceType=function()return ResourceType.Item end,
  hasConsumeFromItem=function()return false end,item=input})end
 local recipe={getInputs=function()return scripts end,isCanBeDoneFromFloor=function()return false end,
  containsIO=function(_,script)return scripts:contains(script)end}
 local data={getAllInputItems=function()return inputs end,getAllPutBackInputItems=function()return inputs end,
  getDataForInputScript=function(_,script)return {getAppliedItemsCount=function()return 1 end,
   getAppliedItem=function()return script.item end}end}
 local logic={getRecipe=function()return recipe end,getRecipeData=function()return data end,
  getPlayer=function()return player end,
  isCraftActionInProgress=function()return false end,
  canPerformCurrentRecipe=function()return true end,setManualSelectInputs=function()end,
  setManualInputsFor=function(_,script,items)script.selected=items;return true end}
 local panel=setmetatable({player=player,logic=logic,craftTimes=1,progressiveCraftBatch={useVanillaTransfers=true},
  allCompatibleConsumables=false,outputDestination={mode='inventory'},
  quantityInput={setText=function(self,text)self.text=text end},
  refreshAfterCraftBatch=function(self)self.refreshed=true end,updateCraftAction=function(self)self.updated=true end},NC_CraftActionPanel)
 if ordinary then panel.refreshAfterCraftBatch=nil;panel.updateCraftAction=nil end
 function logic:stopCraftAction(all)
  panel.stopAll=all==true;panel.stops=(panel.stops or 0)+1
  panel.stopModes=panel.stopModes or {};panel.stopModes[#panel.stopModes+1]=all==true
 end
 function logic:startCraftAction(action)self.startedAction=action end
 assert(not NC_VanillaInputTransfer.isDirectCraftEnabled(),'default progressive transfer was bypassed')
 if single then
  panel.craftTimes=nil;panel.progressiveCraftBatch=nil
  panel:startHandcraft(false,1)
  assert(panel.progressiveCraftBatch and panel.progressiveCraftBatch.useVanillaTransfers
   and not panel.progressiveCraftBatch.allCompatible and panel.craftTimes==1 and panel.tracked,
   'ordinary single craft did not enter default progressive path')
 else assert(NC_VanillaInputTransfer.queueCurrentInputsThenReady(panel))end
 assert(#player.queue.queue==4 and #panel.ncReturnEntries==3,'real transfer capture did not own preparation')
 assert(not NC_ReturnToPlace.getSavedOrigin(bagTool),'stale placement displaced actual bag source')
 assert(panel.ncReturnEntries[1].originalContainer==bag and (ordinary and panel.ncReturnEntries[2].originalContainer==bag
  or not ordinary and panel.ncReturnEntries[2].worldOrigin.x==100),
  'return entries were not captured before actual pickup')
 local f={root=root,bag=bag,floor=floor,square=square,player=player,panel=panel,
  bagTool=bagTool,placed=placed,consumed=consumed,scripts=scripts,transfers=player.queue.queue}
 if single then
  f.transfers={player.queue.queue[1],player.queue.queue[2],player.queue.queue[3]}
  f.barrier=player.queue.queue[4];return f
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
 -- Deliberately scoped adapter-behavior doubles: these checks grant no source
 -- provenance. The native tests above still authenticate unchanged Neat files.
 -- Queue scope/insertion models the public runWith/beginAddingActions contract;
 -- it does not qualify the production controller or native reset lifecycle.
 adapterProof={matches=function()return true end,closure=function(fn)return type(fn)=='function'end}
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
 local behavior
 PZSurvivorToolkit={Settings={actionQueue=function()return true end},ActionQueuePolicy={
  addContainerResources=function(resources,c)resources.containerOwners=resources.containerOwners or {};resources.containerOwners[c]=true end,
  isOrdinaryTransfer=function(action)
   return action.srcContainer and action.destContainer and action.srcContainer:getType()~='floor'
    and action.destContainer:getType()~='floor' and not action.fixtureUnsupportedTransfer
  end,
  matchesNeatTransferBinding=function(action,stop)
   return action.stop==stop and not action.fixtureChangedNativeBinding
  end},
  ActionQueueCraft={matchesHandcraftBinding=function(action)return not action.fixtureChangedNativeBinding end},
  ActionQueueAcknowledgements={},ActionQueueDefinitions={registerBehavior=function(name,value)
   assert(name=='compat.neat-progressive-single');behavior=value
  end},ActionQueueOperations={}}
 local operations=PZSurvivorToolkit.ActionQueueOperations
 function operations.runWith(token,fn,...)
  local previous=adapterToken;adapterToken=token
  local ok,result=pcall(fn,...);adapterToken=previous
  if not ok then error(result)end;return result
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
 local adapter=assert(loadstring(source,'@ActionQueueNeatCraft.lua'))()
 assert(adapter.install(),'adapter rejected the explicitly scoped behavior fixture')
 assert(behavior);return behavior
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
function adapterActivePickupBehavior(source,client)
 neatFixtureClient=client
 local behavior=NeatNativeFixture.installAdapter(source)
 local f=NeatNativeFixture.startOrdinarySingle()
 -- Pay the earlier pickups; adjacent native transfer merging remains outside
 -- the positive slice. The last pickup has the actual native wait as suffix.
 NeatNativeFixture.pickup(f,2)
 local current=f.transfers[3];f.player.queue.current=current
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
 table.insert(f.player.queue.queue,2,f.transfers[2])
 denied('adjacent native transfer retained finish-step');table.remove(f.player.queue.queue,2)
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
