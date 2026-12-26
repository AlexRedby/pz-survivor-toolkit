-- Source-backed CleanUI producer -> PendingCommands -> real Policy/controller.
-- Inventory/FixingManager below are Java API doubles; no repair roll or network
-- result is inferred from this offline contract.
if not (NativeActionRoot and CleanUIRepairContextSource and CleanUIRepairActionSource and CleanUIRepairHelperSource)then
 if TestCoverage then TestCoverage('source-contract','skipped','Pending inventory repair needs game and reviewed CleanUI sources.')end
 return
end
local create=assert(loadfile(ProjectRoot..'/tests/support/borrowing_composition.lua'))()
local function fixture(client,options)
 options=options or {}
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
 -- clothing and glue used by the real queue and restoration callbacks.
 local target=f.garment(4101,f.source)
 target.condition=10;target.getCondition=function(self)return self.condition end
 target.getConditionMax=function()return 100 end;target.getHaveBeenRepaired=function(self)return self.repairs or 0 end
 local dose=options.last and 2 or 1
 local initial=options.last and dose or 5
 local glue=f.tool(4102,'Base.Glue',f.source);glue.class='DrainableComboItem';glue.uses=initial
 glue.getCurrentUses=function(self)return self.uses end
 glue.getReplaceOnDeplete=function()return options.replacement end
 glue.isKeepOnDeplete=function()return options.keep==true end
 glue.isDisappearOnUse=function()return options.remains~=true end
 local fixer={getFixerName=function()return 'Base.Glue'end,getNumberOfUse=function()return dose end}
 -- InventoryItem lookup includes the worn bag. Direct membership checks
 -- in the fixture still use getItemWithID.
 local direct=f.inventory.getItemWithID
 f.inventory.getItemById=function(self,id)return direct(self,id) or direct(f.source,id)end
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
 if options.native then
  local body
  for _,row in ipairs(q.queue)do
   if row.Type=='ISFixAction' then assert(not body);body=row end
  end
  assert(body and body.item==target and q.queue[1]==head and q.queue[2]==tail,
   'unsupported depletion must retain the immediate native producer')
  return
 end
 local pending=q.queue[#q.queue]
 assert(#q.queue==3 and pending.Type=='ISQueueActionsAction'and pending.toolkitWorldOperation=='inventoryRepair',
  'producer eagerly expanded repair instead of its deferred row')
 local contract=t.ActionQueuePolicy.inspect(pending)
 assert(contract and contract.deferred and contract.knownInputs and contract.cancelWaiting and contract.waitingOrder)
 assert(contract.containerOwners[f.source:getContainingItem():getID()],'missing repair bag dependency')
 assert(contract.dynamicInputs['Base.Glue']==dose and contract.items[target:getID()]and contract.items[glue:getID()])
 assert(target:getContainer()==f.source and glue:getContainer()==f.source and target.condition==10 and glue.uses==initial,
  'pending inspection transferred or consumed its repair inputs')
 return f,pending,head,tail,target,glue,fixing,recipes
end
for _,last in ipairs({false,true})do
 local f,pending,head,tail,target,glue=fixture(false,{last=last})
 local t,q=f.env.PZSurvivorToolkit,f.queue
 local moving=t.ActionQueuePolicy.evaluateMove(q,pending,tail)
 assert(moving.allowed,'independent book move refused: '..tostring(moving.reason)..'/'..tostring(moving.resource))
 assert(t.ActionQueue.move(q,pending,tail),'independent book could not cross deferred repair')
 assert(q.queue[1]==head and q.queue[2]==pending and q.queue[3]==tail)
 assert(t.ActionQueue.cancelOperation(q,pending),'waiting deferred repair could not be canceled')
 assert(#q.queue==2 and q.queue[1]==head and q.queue[2]==tail,'cancel removed independent book work')
 assert(target:getContainer()==f.source and glue:getContainer()==f.source and glue.uses==(last and 2 or 5),
  'waiting cancel created a native repair effect')
end
fixture(false,{native=true,last=true,replacement='Base.EmptyBottle'})
fixture(false,{native=true,last=true,keep=true})
fixture(true,{native=true,last=true,remains=true})
-- The exact donor and a second matching material are different dependencies.
-- The latter can still be selected by FixingManager when the repair completes.
local function checkDependency(kind,last)
 local f,row,head,tail,target,glue=fixture(last,{last=last})
 local e,q=f.env,f.queue
 local item=kind=='selected' and glue or f.tool(4194,kind,f.source)
 item.getFluidContainer=function()end
 local transfer=e.ISInventoryTransferAction:new(f.player,item,f.source,f.inventory)
 e.PZSurvivorToolkit.ActionQueueOperations.runWith({},e.ISTimedActionQueue.add,transfer)
 local policy=e.PZSurvivorToolkit.ActionQueuePolicy
 local decision=policy.evaluateCancel(q,row,true)
 assert(q.current==head and q.queue[2]==tail and q.queue[3]==row and q.queue[4]==transfer
  and target.condition==10 and glue.uses==(last and 2 or 5),'dependency inspection changed the pending work')
 if kind=='Base.DuctTape' then
  assert(decision.allowed,'unrelated supply blocked waiting repair cancellation: '..tostring(decision.reason))
 else
  local dependency=kind=='selected' and glue:getID() or kind
  assert(not decision.allowed and decision.blocker==transfer and decision.resource==dependency,
   'wrong repair dependency: '..kind..' / '..tostring(decision.reason)..' / '..tostring(decision.resource))
 end
end

for _,kind in ipairs({'selected','Base.Glue','Base.DuctTape'})do
 checkDependency(kind,false)
 checkDependency(kind,true)
end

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

-- Target and glue may travel in one merged transfer or separately.
local function transferInputs(f,client,destination)
 local q=f.queue
 local started
 for _=1,2 do
  local transfer=assert(q.current,'repair lost its queued transfers')
  assert(transfer.Type=='ISInventoryTransferAction' and transfer.destContainer==destination,
   'unexpected transfer during repair or return: '..tostring(transfer.Type))
  if transfer~=started then
   f.advance(1000)
   assert(not transfer:waitToStart())
   f.start(transfer)
   started=transfer
  end
  if client then f.deliver(transfer)end
  f.phase(transfer,'perform')
  if not client then f.phase(transfer,'complete')end
  -- A merged transfer retains its Java executor for the next transfer.
  if #transfer.queueList==0 then f.remove(transfer);q:tick()end
  if not q.current or q.current.Type~='ISInventoryTransferAction' then break end
 end
end

-- A valid expansion invokes the actual CleanUI producer exactly at the head,
-- ahead of the independent reader, without performing its native repair.
local function repairAndReturn(client,nextMaterial,last)
 local f,pending,head,tail,target,glue,fixing,recipes=fixture(client,{last=last})
 local initial,remaining=glue.uses,glue.uses-fixing:getFixers():get(0):getNumberOfUse()
 local e,t,q,root=f.env,f.env.PZSurvivorToolkit,f.queue,f.inventory
 reachCommand(f,pending,head,tail)
 local targetPickup,donorPickup,body
 for _,action in ipairs(q.queue)do
  if action.Type=='ISInventoryTransferAction'and action.item==target then assert(not targetPickup);targetPickup=action
  elseif action.Type=='ISInventoryTransferAction'and action.item==glue then assert(not donorPickup);donorPickup=action
  elseif action.Type=='ISFixAction'then assert(not body);body=action end
 end
 assert(targetPickup and donorPickup and body and body.item==target and q.queue[#q.queue]==tail,
  'head expansion lost or duplicated native preparation/body or the independent tail')
 assert(target:getContainer()==f.source and glue:getContainer()==f.source and target.condition==10 and glue.uses==initial,
  'command expansion predicted or paid a native effect')
 assert(t.ActionQueuePolicy.inspect(pending)==nil,'a consumed pending entry retained its waiting edit permission')
 local count=#q.queue
 pending.addActionsFunction(f.player)
 assert(#q.queue==count,'used pending producer replayed its native expansion')

 f.dispatch(pending,'perform')
 transferInputs(f,client,root)
 assert(q.current==body and target:getContainer()==root and glue:getContainer()==root,
  'repair body did not follow its actual pickups')
 local contains=root.contains
 root.contains=function(self,item)
  if type(item)=='string'then return item==glue:getFullType() and glue:getContainer()==self end
  return contains(self,item)
 end
 assert(body:isValid())
 local fixCalled
 e.FixingManager.fixItem=function(item,actor,recipe,fixer)
  assert(not fixCalled and item==target and actor==f.player and recipe==fixing and fixer==body.fixer)
  fixCalled=true
  item.condition,item.repairs=20,1
 end
 f.start(body)
 if client then
  body.toolkitNativeTransaction,body.toolkitNativeKind=110,body.Type
  f.acknowledge(body,'started')
  assert(body:complete())
 end
 f.dispatch(body,'perform')
 local cleanup=assert(q.current)
 assert(fixCalled and cleanup.Type=='ISQueueActionsAction' and cleanup~=pending and q.queue[#q.queue]==tail,
  'native repair did not advance to its restoration before the independent reader')
 assert(cleanup:waitToStart(),'restoration omitted its initial wait')
 if client then
  if last then root:DoRemoveItem(glue) else glue.uses=remaining end
  assert(cleanup:waitToStart(),'a visible Host repair released restoration before the terminal receipt')
  if last then root:AddItem(glue) else glue.uses=initial end
  f.acknowledge(body,'completed')
 end
 assert(cleanup:waitToStart(),'an improved target without a glue debit released restoration')
 glue.uses=remaining
 if last then
  assert(cleanup:waitToStart(),'an empty but still present donor counted as removed')
  root:DoRemoveItem(glue)
  f.source:AddItem(glue)
  assert(cleanup:waitToStart(),'a donor moved back to its bag counted as consumed')
  f.source:DoRemoveItem(glue)
 end
 target.condition,target.repairs=10,0
 assert(cleanup:waitToStart(),'a glue debit without a repair result released restoration')

 root:DoRemoveItem(target)
 local replica=f.garment(target:getID(),f.source)
 replica.condition,replica.repairs=20,1
 replica.getCondition,replica.getHaveBeenRepaired=target.getCondition,target.getHaveBeenRepaired
 assert(cleanup:waitToStart(),'a repaired item outside the original inventory released restoration')
 f.source:DoRemoveItem(replica)
 root:AddItem(replica)
 if not client then
  assert(cleanup:waitToStart(),'a different SP object with the same item ID and type released restoration')
  root:DoRemoveItem(replica)
  root:AddItem(target)
  target.condition,target.repairs=20,1
 end
 assert(not cleanup:waitToStart(),'the exact debit and matching repaired item did not release restoration')
 -- A later repair selects its material by type, even after an unrelated
 -- reader. Only the matching material must stay in the main inventory.
 local later
 if nextMaterial then
  local fixer={getFixerName=function()return nextMaterial end,getNumberOfUse=function()return 1 end}
  recipes[2]={getFixers=function()return f.list({fixer})end,getGlobalItem=function()end,
   getRequiredItem=fixing.getRequiredItem}
  later=assert(e.ISFixAction:new(f.player,f.garment(4103,root),1,0))
  t.ActionQueueOperations.runWith({},e.ISTimedActionQueue.add,later)
  assert(q.queue[#q.queue]==later)
 end
 f.start(cleanup)
 cleanup:update()
 f.dispatch(cleanup,'perform')
 transferInputs(f,client,f.source)
 local repaired=client and replica or target
 local expected=nextMaterial=='Base.Glue' and root or f.source
 if last then expected=nil end
 assert(q.current==tail and f.source:getItemById(target:getID())==repaired
  and glue:getContainer()==expected and glue.uses==remaining,
  'repair returned the wrong inputs before the reader: '..tostring(nextMaterial))
 assert(not later or q.queue[2]==later,'return removed the following repair')
end
for _,client in ipairs({false,true})do
 repairAndReturn(client)
 repairAndReturn(client,nil,true)
 repairAndReturn(client,'Base.Glue')
 repairAndReturn(client,'Base.DuctTape')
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
 'donor-id','lost-bag','target-replaced','donor-replaced','depleted-during-selection','command-changed'})do
 local replaced=change=='target-replaced' or change=='donor-replaced'
 local f,pending,head,tail,target,glue,fixing,recipes=fixture(replaced or change=='lost-bag')
 local e,t,q=f.env,f.env.PZSurvivorToolkit,f.queue
 assert(t.ActionQueue.move(q,pending,tail))
 if replaced then
  -- A stale Host handle can still name the bag, but the menu would pass
  -- that old handle to CleanUI even after the bag has received a replica.
  local old=change=='target-replaced' and target or glue
  f.source:DoRemoveItem(old)
  old.getContainer=function()return f.source end
  local replica=f.tool(old:getID(),old:getFullType(),f.source)
  replica.class=old.class
  assert(f.source:getItemById(old:getID())==replica)
 elseif change=='donor-depleted'then glue.uses=1
 elseif change=='target-repaired'then target.condition=100
 elseif change=='lost-bag'then
  local bag=f.source:getContainingItem()
  f.inventory:DoRemoveItem(bag)
  bag.getContainer=function()return f.inventory end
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
 if replaced or change=='donor-depleted'or change=='target-repaired'or change=='donor-id'or change=='lost-bag'then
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

-- A waiting full debit must not quietly acquire a different return or
-- output when the live item or recipe changes.
for _,change in ipairs({'spent','refilled','attached','replacement-at-admission'})do
 local options={last=true}
 local f,pending,head,tail,target,glue,fixing=fixture(true,options)
 local q,t=f.queue,f.env.PZSurvivorToolkit
 assert(t.ActionQueue.move(q,pending,tail))
 if change=='spent' then glue.uses=1
 elseif change=='refilled' then glue.uses=4
 elseif change=='attached' then glue.getAttachedSlot=function()return 0 end
 else
  fixing.getRequiredItems=function()
   options.replacement='Base.EmptyBottle'
   return f.list({glue})
  end
 end
 if change~='replacement-at-admission' then
  assert(not t.ActionQueuePolicy.inspect(pending),'stale final dose kept edit permissions: '..change)
 end
 f.remove(head);q:onCompleted(head);f.start(pending)
 f.dispatch(pending,'perform')
 assert(#q.queue==1 and q.current==tail and target:getContainer()==f.source and glue:getContainer()==f.source,
  'changed final dose expanded a pickup or lost the independent reader: '..change)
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
print('PASS deferred inventory repair: reviewed CleanUI install, actual pending move/cancel/start, paid restoration in SP and Host, invalid-input recheck, independent tail and private-entry authority')
