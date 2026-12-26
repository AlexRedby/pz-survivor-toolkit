-- WorldScrap owns the loan. Producers identify the input and grip while
-- each native body still proves its own paid result.
local Toolkit=PZSurvivorToolkit
local Preparation={}

function Preparation.hand(actor,primary)
    if primary then return actor:getPrimaryHandItem() end
    return actor:getSecondaryHandItem()
end

-- A queued equip can be skipped only if the other hand also matches.
function Preparation.hasExactGrip(actor,item,primary,bothHands)
    return Preparation.hand(actor,primary)==item and (Preparation.hand(actor,not primary)==item)==bothHands
end

-- Bind the request after the native constructor has normalized its grip.
-- The producer still owns item identity: Equip can refresh a Host replica,
-- and a hotbar can change its visible attachments during a valid action.
function Preparation.bindEquipmentRequest(action)
    local kind,primary,twoHands=action.Type,action.primary,action.twoHands
    local fromHotbar,hotbar=action.fromHotbar,action.hotbar
    local alwaysTurnOn,reason=action.alwaysTurnOn,action.reason
    return function(row)
        if row~=action or row.Type~=kind or row.fromHotbar~=fromHotbar
            or row.primary~=primary or row.twoHands~=twoHands then return false end
        if kind=='ISEquipWeaponAction'then return row.hotbar==hotbar and row.alwaysTurnOn==alwaysTurnOn end
        if kind=='ISUnequipAction'then return row.hotbar==hotbar and row.reason==reason end
        return kind=='ISWearClothing'
    end
end

-- Use the observed slots, never an item's ability to use two hands.
function Preparation.sharedGrip(hands)
    return hands.primary and hands.secondary and hands.primary.item == hands.secondary.item or false
end

-- A shared grip is superseded by either hand. Zero means no requests yet,
-- while nil means the menu observer cannot prove the player's intent.
function Preparation.handRevision(actor,primary,both)
    local intent=Toolkit.ActionQueueTidyIntent
    if both then return intent.handRequestRevision(actor,true) end
    if primary then return intent.handRequestRevision(actor,false) end
    return intent.secondaryRequestRevision(actor)
end

local function reference(item)
    return {item=item,id=item:getID(),kind=item:getFullType()}
end

Preparation.reference=reference

-- Keep an empty slot distinct from a saved item that can no longer be found.
function Preparation.optionalReference(item)
    return item and reference(item) or false
end

-- These menus select both inputs before queuing either transfer.
function Preparation.fromSource(item)
    local saved=reference(item)
    saved.source=item:getContainer()
    return saved
end

-- Comparing a selection or an empty slot does not authorize an equip.
-- Action fields can also hold non-item values.
local function sameSelection(item,saved)
    if not item or not saved then return not item and not saved end
    return (type(item)=='table' or type(item)=='userdata')
        and item:getID()==saved.id and item:getFullType()==saved.kind
end
Preparation.sameSelection=sameSelection

-- Only a Host client can receive a new object for the same inventory item.
local function matches(item,saved)
    return item and sameSelection(item,saved) and (isClient() or item==saved.item)
end
Preparation.matches=matches

-- Resolve a selected item through its original bag, including every parent.
-- Stale handles can keep pointing into an inventory after replacement.
local function carriedItem(actor,root,saved,policy)
    local source=saved.source
    local item=source and source:getItemWithID(saved.id)
    if not matches(item,saved) or item:getWorldItem() or item:getContainer()~=source then return end
    if source==root then return item end
    if not policy.isCarriedContainer(source,actor) then return end
    -- A bag with an item filter can still contain the selected tool.
    -- getItemWithID limits each lookup to direct members of that parent.
    local seen={}
    while source~=root do
        if seen[source] then return end
        seen[source]=true
        local bag=source:getContainingItem()
        if not instanceof(bag,'InventoryContainer') or bag:getInventory()~=source then return end
        source=bag:getContainer()
        if not source or source:getItemWithID(bag:getID())~=bag then return end
    end
    return item
end
Preparation.carriedItem=carriedItem

-- Unlike fuel batches, waiting repair and upgrade menus still pass their
-- original objects to the callback, even on Host.
function Preparation.atCarriedSource(actor,root,saved,policy)
    return saved.item~=nil and carriedItem(actor,root,saved,policy)==saved.item
end

-- A possible dependency can withhold a return, never authorize an equip.
local function referencesItem(value,saved)
    return value and instanceof(value,'InventoryItem') and sameSelection(value,saved)
end
Preparation.referencesItem=referencesItem

-- Manual choices bind the exact object in SP. A Host row can still hold
-- the previous replica after the inventory has received the current one.
function Preparation.referencesExactItem(value,saved)
    return value and (value==saved.item or isClient() and referencesItem(value,saved))
end

-- B42 Equip can clear the other hand even for a one-hand request.
-- A temporary shared grip is released by its owner. A separately held
-- mandatory two-hand item can be visible in just one slot during replication.
function Preparation.otherHandConflict(actor,primary,saved,item)
    local other=Preparation.hand(actor,not primary)
    if not other then return false end
    if Preparation.referencesExactItem(other,saved) or other:isForceDropHeavyItem()then return true end
    if other:isRequiresEquippedBothHands()then return other~=Preparation.hand(actor,primary)end
    if not instanceof(item,'HandWeapon')or not instanceof(other,'HandWeapon')then return false end
    local main=primary and item or other
    return main:getSwingAnim()=='Handgun'
end

-- A deferred gear command still consumes the original tool. Let the
-- producer see this dependency for returns, never as an earned equip.
local deferredGear = {}

-- Check the current selection even if the same row is still queued. A
-- callback that changes the queue during inspection invalidates this pass.
-- Each producer decides which fields and item identities count as a use.
function Preparation.pendingInput(episode,uses,saved,context)
    local queue=episode.queue
    local list=queue.queue
    local owner,count=list[1],#list
    for index=2,count do
        local pending=list[index]
        if not pending or uses(episode,pending,saved,context) then return true end
        local request=type(pending)=='table' and rawget(pending,deferredGear)
        if request and uses(episode,request,saved,context) or list[index]~=pending then return true end
    end
    return queue.queue~=list or list[1]~=owner or #list~=count
end

-- The producer already checked the item and both transfer endpoints.
-- Only its own trailing row may take responsibility for the return.
function Preparation.observeNativeReturn(episode,action)
    local order=episode.clientTool.nativeReturnOrder
    if not order or not episode.body or episode.trailingReturn
        or action.toolkitQueueOperation~=episode.body.toolkitQueueOperation then return false end
    if order=='after-cleanup' then
        -- The pump borrows one can at a time. A filled can may no longer fit
        -- in its bag. Replace only the matching batch transfer so Settlement
        -- can check capacity after the hand is free.
        local loan=episode.loans[1]
        if episode.deviceFuelBatch and loan and sameSelection(action.item,loan.item) and action.destContainer==loan.source then
            action.ignoreAction=true
            return true
        end
        if loan then loan.nativeReturn=true end
    end
    episode.trailingReturn=action
    return true
end

-- A return command can lose its queue while inspecting pending actions.
function Preparation.returnUnclaimed(episode,uses,saved)
    local queue=episode.queue
    return not Preparation.pendingInput(episode,uses,saved)
        and ISTimedActionQueue.queues[episode.actor]==queue and queue.character==episode.actor
        and queue.current==episode.cleanup and queue.queue[1]==episode.cleanup
end

-- A bag inside a reachable crate has its own inventory. Only the exact
-- direct source qualifies for these tool returns.
function Preparation.directWorldSource(source,actor)
    local adapters=Toolkit.ActionQueueItemEditAdapters
    local check=adapters and adapters.worldContainer
    if not source or type(check)~='function' then return end
    local chain=check(source,actor)
    if type(chain)=='table' and #chain==1 and chain[1]==source then return source:getParent() end
end

-- Menu selection may use the root or a carried bag. A queued pickup must
-- be an ordinary transfer from a carried container into that exact root.
function Preparation.isCarried(actor, item, inventory)
    if item:getWorldItem() then return false end
    local source=item:getContainer()
    return source==inventory or source and Toolkit.ActionQueuePolicy.isCarriedContainer(source,actor)
end

-- Policy hooks can reenter. Only accept the item and endpoints we inspected.
local function samePickup(action,item,source,inventory)
    return action.item==item and action.srcContainer==source and action.destContainer==inventory
end

local function isCarriedPickup(action,target,policy)
    local item,source,inventory=action.item,action.srcContainer,target.inventory
    return action.destContainer==inventory and policy.isOrdinaryTransfer(action)
        and policy.isCarriedContainer(source,target.actor) and samePickup(action,item,source,inventory)
end
function Preparation.isCarriedPickup(action,target)
    return isCarriedPickup(action,target,Toolkit.ActionQueuePolicy)
end

local function repeatsTransfer(action,source,inventory,policy)
    local item=action.item
    return action.srcContainer==source and action.destContainer==inventory
        and policy.isOrdinaryTransfer(action) and samePickup(action,item,source,inventory)
end

-- A native menu can request the same pickup directly and again via equipWeapon.
-- Fishing and paid tool menus record the selected item and its original source.
function Preparation.repeatsPickup(action,loans,inventory,policy)
    for _,loan in ipairs(loans) do
        if sameSelection(action.item,loan.item) and repeatsTransfer(action,loan.source,inventory,policy) then return true end
    end
    return false
end

-- Cleaning and vehicle fuel also require the original row in this operation.
-- Each menu decides which loan and item identity can qualify.
function Preparation.repeatsQueuedPickup(action,episode,loan,policy)
    if not repeatsTransfer(action,loan.source,episode.root,policy)
        or loan.action.toolkitQueueOperation~=action.toolkitQueueOperation then return false end
    -- The original transfer can be waiting inside its own slot check.
    -- A removed command or another check for this item is not a pickup.
    local check=loan.pickupCheck
    if not check then return episode.queue:indexOf(loan.action)>0 end
    return rawget(check,deferredGear)==loan.action and check.character==episode.actor
        and check.toolkitQueueOperation==action.toolkitQueueOperation
        and samePickup(loan.action,loan.item.item,loan.source,episode.root)
        and Toolkit.ActionQueueOperations.isCommand(check) and episode.queue:indexOf(check)>0
end

-- A menu, pickup, equip or body can reveal the tool first. Check eligibility
-- only when choosing it: the native body may spend its last use.
function Preparation.choose(target,item,eligible)
    if not item or not instanceof(item,'InventoryItem') then return false end
    if target.input then return matches(item,target.input) end
    if eligible and not eligible(target,item) then return false end
    target.input=reference(item)
    return true
end

-- A native result receipt names a new item, with no prior object to match.
-- getItemById can see inside bags, so also check direct membership.
function Preparation.createdInRoot(inventory,id,kind)
    local item=id and inventory:getItemById(id)
    if item and item:getContainer()==inventory and item:getFullType()==kind and item:getID()==id then return item end
end

local function inRoot(inventory,saved)
    local item=saved and inventory:getItemById(saved.id)
    if matches(item,saved) and item:getContainer()==inventory then return item end
end
Preparation.inRoot=inRoot

-- Run the decision at the original position, after the preceding native
-- complete. Only the original row can earn a pickup or an equipment effect.
local function defer(episode,action,command,satisfied)
    local actor,queue=episode.actor,episode.queue
    local ops,token=Toolkit.ActionQueueOperations,action.toolkitQueueOperation
    local check
    local function resolve()
        local list,generation=queue.queue,queue.toolkitOperationGeneration
        local function current()
            return ISTimedActionQueue.queues[actor]==queue and queue.character==actor
                and queue.queue==list and queue.current==check and list[1]==check
                and queue.toolkitOperationGeneration==generation and check.toolkitQueueOperation==token
                and check._isAddingActions and ops.isCommand(check)
        end
        if not current()or satisfied()then return end
        -- A lookup can reset the queue. Never reopen it with the old request.
        if current()then
            action.ignoreAction=false
            ISTimedActionQueue.add(action)
        end
    end
    check=command and command(episode,resolve)or ops.command(actor,resolve,{})
    check[deferredGear]=action
    episode.seen[check]=true
    ops.adopt(check,token)
    if not Toolkit.Settings.actionQueue()then
        episode.current=check
        if not Toolkit.ActionQueueSettlement.beginIndependentRestoration(episode,check)then
            episode.invalid=true
            return
        end
    end
    ISTimedActionQueue.add(check)
    action.ignoreAction=true
    return check
end

local function soleEntry(value)
    if type(value)~='table' or getmetatable(value)then return end
    for key in pairs(value)do if key~=1 then return end end
    return value[1]
end

-- A prior Grab can supply a pickup but earns no automatic return. A prior
-- Wear can also satisfy the later clothing request. Recheck each at its slot.
local function pendingGear(episode,saved,native,source)
    if not (episode.clientTool and episode.clientTool.checkQueuedGear)then return end
    for _,row in ipairs(episode.queue.queue)do
        local wear=row.Type=='ISWearClothing'
        if (wear or source and row.Type=='ISInventoryTransferAction') and not episode.seen[row]
            and Preparation.referencesExactItem(row.item,saved) and native(row,episode)
            and (wear or repeatsTransfer(row,source,episode.root,Toolkit.ActionQueuePolicy))then return true end
    end
end

-- Some menus stage inputs before naming the actual gear on their body.
-- Check eligibility at enqueue, then require the original, still queued
-- body to confirm the request before skipping a native step.
local function selectedGear(episode,saved,native)
    if not episode.gearRequest then return true end
    if not native then return episode.gearRequest(episode.target,saved)end
    local body=episode.body
    return not episode.invalid and body and episode.source() and native(body,episode)
        and episode.gearRequest(episode.target,saved,body) and episode.queue:indexOf(body)>1
end

-- A second transfer whose item has already arrived starts no Host
-- transaction. Never wait for that receipt or borrow the manual pickup.
function Preparation.deferPickup(episode,inventory,loan,native,command)
    local actor,policy=episode.actor,Toolkit.ActionQueuePolicy
    local action,saved,source=loan.action,loan.item,loan.source
    if loan.worldParent or loan.nativeReturn or source==inventory or not selectedGear(episode,saved)
        or not (Toolkit.ActionQueueTidyIntent.pendingGrip(actor,saved.item)
            or pendingGear(episode,saved,native,source))then return end
    local function ordinary()
        if not policy.isCarriedContainer(source,actor) or not policy.isOrdinaryTransfer(action)then return false end
        local group=soleEntry(action.queueList)
        return action.Type=='ISInventoryTransferAction' and not action.started and not action.action
            and not action.dontAdd and not action.allowMissingItems and action.transactionId==0
            and type(group)=='table' and not getmetatable(group) and soleEntry(group.items)==saved.item
            and samePickup(action,saved.item,source,inventory)
    end
    if not ordinary()then return end
    loan.pickupCheck=defer(episode,action,command,function()
        -- Source checks can reenter. Read the actual destination last.
        if not selectedGear(episode,saved,native) or not native(action,episode)
            or not ordinary() or actor:getInventory()~=inventory then return end
        local item=inRoot(inventory,saved)
        if not item or item:getWorldItem()then return end
        -- A skipped pickup has no return. A later real equip can still earn
        -- hand restoration independently of the player's earlier transfer.
        for index,candidate in ipairs(episode.loans)do
            if candidate==loan then table.remove(episode.loans,index);return true end
        end
    end)
end

local function deferredPickup(episode,item)
    for _,loan in ipairs(episode.loans)do
        if loan.pickupCheck and matches(item,loan.item)then return true end
    end
end

-- The Host inventory and worn slot can receive the same mask on different
-- ticks. A same-ID slot can veto a second Wear, never prove a paid result.
function Preparation.wornReplica(episode,item,saved)
    if not (episode.clientTool and episode.clientTool.checkQueuedGear and isClient()
        and item:IsClothing())then return false end
    local slot=item:getBodyLocation()
    return slot and slot~='' and matches(episode.actor:getWornItem(slot),saved)
end

-- Native Equip and Wear reject redundant work. A menu can see an existing
-- grip or a menu selection still in flight. Decide at the original queue slot,
-- after earlier native effects, independently of later restoration settings.
function Preparation.deferEquipment(episode,inventory,action,saved,native,command,attachmentReady)
    local actor=episode.actor
    if not selectedGear(episode,saved)then return end
    local arriving=action.item:getContainer()~=inventory
    if arriving and not deferredPickup(episode,action.item)then return end
    local wear=action.Type=='ISWearClothing'
    local primary,both=action.primary,action.twoHands==true
    local function satisfied(item)
        if wear then return actor:getWornItems():contains(item) or Preparation.wornReplica(episode,item,saved)end
        return Preparation.hasExactGrip(actor,item,primary,both)
    end
    if not satisfied(action.item)then
        if wear then
            if not arriving and not pendingGear(episode,saved,native)then return end
        elseif action.fromHotbar and not attachmentReady or action.alwaysTurnOn
            or not Toolkit.ActionQueueTidyIntent.pendingGrip(actor,action.item,primary,both)then return end
    end

    local unchanged=Preparation.bindEquipmentRequest(action)
    defer(episode,action,command,function()
        if not selectedGear(episode,saved,native) or not native(action,episode) or actor:getInventory()~=inventory
            or not matches(action.item,saved) or not unchanged(action)then return end
        local item=inRoot(inventory,saved)
        if not item or attachmentReady and not attachmentReady(item)or not satisfied(item)then return end
        -- A producer can retain a grip that was already present at this
        -- slot. This does not earn an equip or a return for the operation.
        if not wear and episode.existingGrips then episode.existingGrips[primary]=saved end
        return true
    end)
end

function Preparation.root(target)
    return inRoot(target.inventory,target.input)
end

-- A pending row may reference an old Host replica. At actual tool use,
-- the primary hand must hold the current member of the original inventory.
-- The producer decides whether this operation requires both hands.
function Preparation.heldPrimary(target,bothHands)
    local item=inRoot(target.inventory,target.input)
    local actor=target.actor
    if item and actor:getInventory()==target.inventory and actor:getPrimaryHandItem()==item
        and (not bothHands or actor:getSecondaryHandItem()==item) then return item end
end

function Preparation.currentVehiclePart(target)
    return target.object:getVehicle()==target.vehicle
        and target.vehicle:getPartById(target.partId)==target.object
end

-- The producer resolves the current work area using its own menu rules.
-- Neither the queued goal nor the original selection alone proves a match.
function Preparation.vehicleApproach(target,path,currentArea)
    if not currentArea or currentArea~=target.area then return false end
    local goal=path and path.goal
    return type(goal)=='table' and path.Type=='ISPathFindAction' and path.character==target.actor
        and not path.runActionsAfterFailing and goal[1]=='VehicleArea'
        and goal[2]==target.vehicle and goal[3]==currentArea
        and Toolkit.ActionQueuePolicy.matchesNative(path)
end

-- Only the original bag can supply each selected item. The second input
-- is either held in the secondary hand or worn, never interchangeable.
function Preparation.classifyPair(action,inventory,primary,other,slot)
    local kind=action.Type
    if kind=='ISWalkToTimedAction' or kind=='ISPathFindAction'
        or kind=='ISQueueActionsAction' and Toolkit.ActionQueueOperations.isCommand(action) then return 'ignore' end
    local selected=matches(action.item,primary) and primary or matches(action.item,other) and other
    if not selected then return end
    if kind=='ISInventoryTransferAction' then
        if action.srcContainer==selected.source and action.destContainer==inventory then return 'gear' end
    elseif kind=='ISWearClothing' and selected==other and slot=='worn' then
        return 'gear'
    elseif kind=='ISEquipWeaponAction' and (selected==primary or slot=='secondary')
        and action.primary==(selected==primary)
        and not action.twoHands and not action.fromHotbar and not action.alwaysTurnOn then
        return 'gear'
    end
end

local function oneHand(action)
    return action.primary==true and not action.twoHands
end

local function selected(target,item)
    return matches(item,target.input)
end

-- Some menus only choose an input while queuing the first gear step.
-- Never let a walk or an unrelated action make that choice.
local function classifyFixed(action,target,grip,choose)
    local kind=action.Type
    if kind=='ISWalkToTimedAction' or kind=='ISPathFindAction' or kind=='ISQueueActionsAction' then return 'ignore' end
    if kind~='ISInventoryTransferAction' and kind~='ISEquipWeaponAction' then return end
    local accept=choose or selected
    if not accept(target,action.item) then return end
    if kind=='ISInventoryTransferAction' then
        if not isCarriedPickup(action,target,PZSurvivorToolkit.ActionQueuePolicy) then return end
    else
        local validGrip=grip or oneHand
        if action.fromHotbar or action.alwaysTurnOn or not validGrip(action,target) then return end
    end
    return 'gear'
end

Preparation.classifyFixed=classifyFixed

-- Only menus that already support a moving target may follow a function.
function Preparation.classify(action,target,grip,choose)
    if action.Type=='ISWalkToTimedActionF' then return 'ignore' end
    return classifyFixed(action,target,grip,choose)
end

return Preparation
