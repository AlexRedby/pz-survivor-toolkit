-- Source-backed CleanUI producer -> PendingCommands -> real Policy/controller.
-- Inventory/FixingManager below are Java API doubles; no repair roll or network
-- result is inferred from this offline contract.
if not (NativeActionRoot and CleanUIRepairContextSource and CleanUIRepairActionSource and CleanUIRepairHelperSource)then
 if TestCoverage then TestCoverage('source-contract','skipped','Pending inventory repair needs game and reviewed CleanUI sources.')end
 return
end
local create=assert(loadfile(ProjectRoot..'/tests/support/borrowing_composition.lua'))()
local function fixture(client)
 local sources={
  ['TimedActions/ISFixAction']={mod='CleanUI',path='media/lua/shared/TimedActions/ISFixAction.lua',source=CleanUIRepairActionSource},
  ['CleanUI/CleanUI_FixingHelper']={mod='CleanUI',path='media/lua/shared/CleanUI/CleanUI_FixingHelper.lua',source=CleanUIRepairHelperSource},
 }
 local f=create(client==true,{carried=true,activeMods={CleanUI=true},cleanUIContextSource=CleanUIRepairContextSource,
  externalSources=sources,beforeQueueLoad=function(e,native,nativeFunction)
   e.require('TimedActions/ISFixAction');e.require('CleanUI/CleanUI_FixingHelper')
   native('shared/Vehicles/TimedActions/ISFixVehiclePartAction.lua');native('shared/TimedActions/ISCraftAction.lua')
   native('shared/Entity/TimedActions/ISHandcraftAction.lua')
   local craft=assert(loadfile(ProjectRoot..'/PZSurvivorToolkit/42/media/lua/client/PZSurvivorToolkit/ActionQueueCraft.lua'))
   setfenv(craft,e)()
   e.ISMoveableSpriteProps={}
   nativeFunction('shared/Moveables/ISMoveableSpriteProps.lua','function ISMoveableSpriteProps:walkToAndEquip(')
   nativeFunction('client/ISUI/ISWorldObjectContextMenu.lua','function ISWorldObjectContextMenu.transferIfNeeded(')
   nativeFunction('client/ISUI/ISWorldObjectContextMenu.lua','ISWorldObjectContextMenu.equip = function(')
  end})
 local e,t=f.env,f.env.PZSurvivorToolkit
 -- Explicit Java object API doubles. The fixing catalog selects ordinary
 -- clothing and glue; the assertions cover queue admission, not recipe data.
 local target=f.garment(4101,f.source)
 target.condition=10;target.getCondition=function(self)return self.condition end
 target.getConditionMax=function()return 100 end;target.getHaveBeenRepaired=function()return 0 end
 local glue=f.tool(4102,'Base.Glue',f.source);glue.class='DrainableComboItem';glue.uses=5
 glue.getCurrentUses=function(self)return self.uses end
 local fixer={getFixerName=function()return 'Base.Glue'end,getNumberOfUse=function()return 1 end}
 local fixing={getFixers=function()return f.list({fixer})end,getGlobalItem=function()end,
  getRequiredItem=function()return f.list({'Base.Shirt_Denim'})end,
  getRequiredItems=function()return f.list({glue})end,countUses=function()return glue.uses end}
 local recipes={fixing}
 e.ArrayList.new=function()local values={};local result=f.list(values);result.add=function(_,value)values[#values+1]=value end;return result end
 e.ScriptManager={instance={getAllFixing=function()return f.list(recipes)end}}
 e.FixingManager={getFixes=function()return f.list(recipes)end,fixItem=function()error('pending command paid a repair')end}
 local world=e.require('PZSurvivorToolkit/ActionQueueWorldScrap')
 assert(world and t.ActionQueueApproach and t.ActionQueueItemEditAdapters,'fixture lacks actual source-owned consumers')
 local adapter=e.require('PZSurvivorToolkit/ActionQueueInventoryRepair')
 assert(adapter.install(),'reviewed InventoryRepair installation refused')
 local q,actor=f.queue,f.player
 e.SkillBook.Mechanics={perk='Mechanics',maxMultiplier1=3}
 local function reader(id)
  local book=f.book(id,f.inventory)
  book.getSkillTrained=function()return 'Mechanics'end;book.getLvlSkillTrained=function()return 1 end
  book.getFullType=function()return id==4110 and 'Base.BookMechanic1'or 'Base.BookCarpentry1'end
  return e.ISReadABook:new(actor,book)
 end
 local head,tail=reader(4110),reader(4111)
 t.ActionQueueOperations.runWith({},function()e.ISTimedActionQueue.add(head)end)
 t.ActionQueueOperations.runWith({},function()e.ISTimedActionQueue.add(tail)end)
 t.ActionQueueOperations.runWith({},function()e.ISInventoryPaneContextMenu.onFix(target,0,0,0,nil)end)
 local pending=q.queue[#q.queue]
 assert(#q.queue==3 and pending.Type=='ISQueueActionsAction'and pending.toolkitWorldOperation=='inventoryRepair',
  'producer eagerly expanded repair instead of its deferred row')
 local contract=t.ActionQueuePolicy.inspect(pending)
 assert(contract and contract.deferred and contract.knownInputs and contract.cancelWaiting and contract.waitingOrder)
 assert(contract.dynamicInputs['Base.Glue']==1 and contract.items[target:getID()]and contract.items[glue:getID()])
 assert(target:getContainer()==f.source and glue:getContainer()==f.source and target.condition==10 and glue.uses==5,
  'pending inspection transferred or consumed its repair inputs')
 return f,pending,head,tail,target,glue,fixing,recipes
end
local f,pending,head,tail,target,glue=fixture()
local t,q=f.env.PZSurvivorToolkit,f.queue
local moving=t.ActionQueuePolicy.evaluateMove(q,pending,tail)
assert(moving.allowed,'independent book move refused: '..tostring(moving.reason)..'/'..tostring(moving.resource))
assert(t.ActionQueue.move(q,pending,tail),'independent book could not cross deferred repair')
assert(q.queue[1]==head and q.queue[2]==pending and q.queue[3]==tail)
assert(t.ActionQueue.cancelOperation(q,pending),'waiting deferred repair could not be canceled')
assert(#q.queue==2 and q.queue[1]==head and q.queue[2]==tail,'cancel removed independent book work')
assert(target:getContainer()==f.source and glue.uses==5,'waiting cancel created a native repair effect')
-- The Java queue completion boundary is explicit: the completed reader's
-- native episode disappears, then the unchanged native/controller completion
-- selects the command. No book, command or Policy callback is substituted.
local function reachCommand(f,pending,head,tail)
 local t,q=f.env.PZSurvivorToolkit,f.queue
 assert(t.ActionQueue.move(q,pending,tail),'pending command lost its independent reader crossing')
 f.remove(head);q:onCompleted(head)
 assert(q.current==pending and q.queue[1]==pending and pending.action,'native queue did not admit its pending command')
 f.start(pending)
 assert(pending.action.forced and not pending._isAddingActions,'command did not close its real expansion')
end

-- A valid expansion invokes the actual CleanUI producer exactly at the head,
-- ahead of the independent reader, without performing its native repair.
for _,client in ipairs({false,true})do
 local f,pending,head,tail,target,glue=fixture(client)
 local e,t,q=f.env,f.env.PZSurvivorToolkit,f.queue
 reachCommand(f,pending,head,tail)
 local targetPickup,donorPickup,body
 for _,action in ipairs(q.queue)do
  if action.Type=='ISInventoryTransferAction'and action.item==target then assert(not targetPickup);targetPickup=action
  elseif action.Type=='ISInventoryTransferAction'and action.item==glue then assert(not donorPickup);donorPickup=action
  elseif action.Type=='ISFixAction'then assert(not body);body=action end
 end
 assert(targetPickup and donorPickup and body and body.item==target and q.queue[#q.queue]==tail,
  'head expansion lost or duplicated native preparation/body or the independent tail')
 assert(target:getContainer()==f.source and glue:getContainer()==f.source and target.condition==10 and glue.uses==5,
  'command expansion predicted or paid a native effect')
 assert(t.ActionQueuePolicy.inspect(pending)==nil,'a consumed pending entry retained its waiting edit permission')
 local count=#q.queue
 pending.addActionsFunction(f.player)
 assert(#q.queue==count,'used pending producer replayed its native expansion')
end

-- The recipe is queried at admission and again by the real CleanUI menu.
-- Neither callback may put the old command's children into a new queue.
for _,replaceAt in ipairs({1,2})do
 local f,pending,head,tail,target,glue,fixing=fixture()
 local e,t,q=f.env,f.env.PZSurvivorToolkit,f.queue
 assert(t.ActionQueue.move(q,pending,tail))
 f.remove(head);q:onCompleted(head);assert(q.current==pending)
 local getRequired,calls,replacement=fixing.getRequiredItems,0
 fixing.getRequiredItems=function(...)
  calls=calls+1
  if calls==replaceAt then
   e.ISTimedActionQueue.queues[f.player]=nil
   replacement=e.ISTimedActionQueue.getTimedActionQueue(f.player)
  end
  return getRequired(...)
 end
 f.start(pending)
 assert(replacement and replacement~=q and #replacement.queue==0,
  'old repair expanded into a replacement queue at recipe lookup '..replaceAt)
 assert(q.queue[#q.queue]==tail and not pending._isAddingActions and pending.action.forced)
 assert(target:getContainer()==f.source and glue:getContainer()==f.source)
end

-- Both the early eligibility lease and the final native recipe selection are
-- rechecked at the real start. Empty expansion completes without clearing tail.
for _,change in ipairs({'donor-depleted','target-repaired','recipe-replaced','donor-reselected',
 'donor-id','depleted-during-selection','command-changed'})do
 local f,pending,head,tail,target,glue,fixing,recipes=fixture()
 local e,t,q=f.env,f.env.PZSurvivorToolkit,f.queue
 assert(t.ActionQueue.move(q,pending,tail))
 if change=='donor-depleted'then glue.uses=1
 elseif change=='target-repaired'then target.condition=100
 elseif change=='donor-id'then
  -- The old inventory index still resolves the same object.
  glue.getID=function()return 4199 end
 elseif change=='depleted-during-selection'or change=='command-changed'then
  fixing.getRequiredItems=function()
   if change=='command-changed'then pending.item=glue else glue.uses=1 end
   return f.list({glue})
  end
 elseif change=='recipe-replaced'then
  local replacement={};for key,value in pairs(fixing)do replacement[key]=value end;recipes[1]=replacement
 elseif change=='donor-reselected'then
  local replacement=f.tool(4199,'Base.Glue',f.source)
  fixing.getRequiredItems=function()return f.list({replacement})end
 end
 if change=='donor-depleted'or change=='target-repaired'or change=='donor-id'then
  assert(t.ActionQueuePolicy.inspect(pending)==nil,'invalid eligibility retained a pending resource contract: '..change)
  assert(not t.ActionQueuePolicy.evaluateMove(q,pending,tail,true).allowed,'invalid pending entry gained a move permission: '..change)
 end
 f.remove(head);q:onCompleted(head);assert(q.current==pending)
 f.start(pending)
 assert(#q.queue==2 and q.queue[1]==pending and q.queue[2]==tail and pending.action.forced,
  'invalid start produced native repair work or discarded its independent reader: '..change)
 f.dispatch(pending,'perform')
 assert(q.current==tail and q.queue[1]==tail and #q.queue==1,'empty command completion lost independent work: '..change)
 assert(target:getContainer()==f.source and glue:getContainer()==f.source,'invalid command transferred repair inputs')
end

-- Copied public labels plus an authentic command factory still cannot mint a
-- private PendingCommands entry or inherit its cancel/move resource contract.
do
 local f,pending,head,tail,target=fixture()
 local e,t,q=f.env,f.env.PZSurvivorToolkit,f.queue
 local copied=t.ActionQueueOperations.command(f.player,pending.addActionsFunction,{},
  {fields={toolkitWorldOperation='inventoryRepair',item=target}})
 t.ActionQueueOperations.runWith({},e.ISTimedActionQueue.add,copied)
 assert(t.ActionQueuePolicy.inspect(copied)==nil,'public pending labels minted a resource contract')
 assert(not t.ActionQueuePolicy.evaluateMove(q,copied,tail).allowed,'unregistered command gained waiting movement')
 assert(not t.ActionQueue.cancelOperation(q,copied),'unregistered command gained pending cancellation')
 assert(q.queue[#q.queue]==copied and q.queue[1]==head,'refused edit mutated the real queue')
end
if TestCoverage then TestCoverage('source-contract','passed')end
print('PASS deferred inventory repair: reviewed CleanUI install, actual pending move/cancel/start, invalid-input recheck, independent tail and private-entry authority')
