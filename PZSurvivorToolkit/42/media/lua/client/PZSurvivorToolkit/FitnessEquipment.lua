require 'TimedActions/ISDropWorldItemAction'
require 'TimedActions/ISInventoryTransferUtil'
require 'PZSurvivorToolkit/ActionQueueTransfers'

local Toolkit = PZSurvivorToolkit
local Equipment = {}
Toolkit.FitnessEquipment = Equipment
local Proof = require 'PZSurvivorToolkit/SourceProof'
local nativeRestoration, nativeWorkoutObserver, nativeWorkoutDiscard
local activationActors, activationReturns = {}, {}
local nativeActivate, activationCallback, activationOwner
local function activationLive(episode)
    local player = episode.player
    return activationActors[player] == episode and activationOwner and activationOwner() and activationCallback
        and ISInventoryPaneContextMenu.onActivateItem == activationCallback
        and not player:isDead() and getSpecificPlayer(player:getPlayerNum()) == player
        and ISTimedActionQueue.queues[player] == episode.queue
end

-- One source-owned inventory callback observes native UI episodes as well as
-- managed ones. This binding exports no item/equipment/queue permission.
function Equipment.bindActivationCallback(original, wrapper)
    if activationCallback or original ~= nativeActivate
        or not Proof.closure(wrapper, 'ActionQueueFitness.lua')
        or ISInventoryPaneContextMenu.onActivateItem ~= wrapper then return end
    activationCallback = wrapper
    return function(player, item)
        local episode = activationActors[player]
        if not episode or not activationLive(episode) then return end
        for _, ref in ipairs(episode.activation or {}) do
            if Equipment.root(player, ref) == item and player:isHandItem(item) then
                return function()
                    if activationActors[player] == episode and activationLive(episode)
                        and Equipment.root(player, ref) == item then ref.active = item:isActivated() end
                end
            end
        end
    end
end
local loanObserver
local panels, borrowed, episodes = {}, setmetatable({}, {__mode = "k"}), setmetatable({}, {__mode = "k"})

local function matches(item, ref)
    return item and item:getID() == ref.id and item:getFullType() == ref.kind
end

function Equipment.root(player, ref)
    local item = player:getInventory():getItemById(ref.id)
    if matches(item, ref) and item:getContainer() == player:getInventory() then return item end
end

function Equipment.capture(player)
    local result, seen = {}, {}
    local primary, secondary = player:getPrimaryHandItem(), player:getSecondaryHandItem()
    local function add(item, slot)
        if not instanceof(item, 'InventoryContainer') or item:getContainer() ~= player:getInventory()
            or item:isForceDropHeavyItem() then return end
        local ref = seen[item]
        if not ref then
            ref = {id = item:getID(), kind = item:getFullType(), primary = primary == item, secondary = secondary == item}
            seen[item], result[#result + 1] = ref, ref
        end
        if slot then ref.slot = slot end
    end
    local worn = player:getWornItems()
    for i = 0, worn:size() - 1 do
        local entry = worn:get(i)
        add(entry:getItem(), entry:getLocation())
    end
    add(primary); add(secondary)
    return result
end

function Equipment.refreshFloor(player)
    local loot = getPlayerLoot(player:getPlayerNum())
    if loot then loot:refreshBackpacks() end
end

-- Native placement/replication can precede refresh of the UI floor projection.
-- Confirm the exact real world object without changing that projection or gameplay.
function Equipment.placed(ref, square)
    if not square then return end
    local result
    local objects = square:getWorldObjects()
    for i = 0, objects:size() - 1 do
        local world = objects:get(i)
        local item = world:getItem()
        if matches(item, ref) then
            if result or world:getSquare() ~= square or item:getWorldItem() ~= world then return end
            result = item
        end
    end
    return result
end

function Equipment.ground(player, ref)
    local floor = ISInventoryPage.GetFloorContainer(player:getPlayerNum())
    local item = floor:getItemById(ref.id)
    if not matches(item, ref) or item:getContainer() ~= floor then return end
    local world = item:getWorldItem()
    local square, here = world and world:getSquare(), player:getCurrentSquare()
    if not square or not here or world:getItem() ~= item or not square:getWorldObjects():contains(world)
        or square:getZ() ~= here:getZ() or math.abs(square:getX() - here:getX()) > 1
        or math.abs(square:getY() - here:getY()) > 1
        or (square ~= here and square:isBlockedTo(here)) then return end
    return item
end

function Equipment.canWear(player, ref)
    return not ref.slot or not player:getWornItem(ref.slot)
        or matches(player:getWornItem(ref.slot), ref)
end

-- Keep the receipt on its action so queue clears release it without a global scan.
local wearReceipt = {}

function Equipment.rewear(player, item, ref)
    if not Toolkit.Settings.personalRestoration(player) or not ref.slot
        or not Equipment.canWear(player, ref) or player:getWornItems():contains(item) then return end
    local wear = ISWearClothing:new(player, item)
    wear[wearReceipt] = {action = wear, queue = ISTimedActionQueue.queues[player], item = item, ref = ref}
    return wear
end

-- SP advances the Lua queue from perform before complete writes the worn slot.
-- A paid Wear immediately ahead of our optional rewear already expresses a
-- newer choice for that slot. Let native completion decide its outcome.
local function choosingOtherBag(action, player, ref)
    local item = action.item
    return action.character == player and action.action and getmetatable(action) == ISWearClothing
        and not rawget(action, wearReceipt) and item and item:getID() ~= ref.id
        and instanceof(item, 'InventoryContainer') and item:canBeEquipped() == ref.slot
        and item:getContainer() == player:getInventory()
end

function Equipment.skipDisplacedWear(queue, finished)
    local list = queue.queue
    while queue.current == finished and list == queue.queue and list[1] == finished do
        local wear = list[2]
        local owned = wear and rawget(wear, wearReceipt)
        if not owned or owned.action ~= wear or owned.queue ~= queue or wear.character ~= queue.character or wear.item ~= owned.item
            or wear.action or wear.started then return end
        if Toolkit.Settings.personalRestoration(wear.character) and Equipment.canWear(wear.character, owned.ref)
            and not choosingOtherBag(finished, wear.character, owned.ref) then return end
        wear[wearReceipt] = nil
        table.remove(list, 2)
        wear:forceCancel()
    end
end

function Equipment.canDrop(player, ref, square)
    local item = Equipment.root(player, ref)
    return item ~= nil and square ~= nil and player:getCurrentSquare() == square
        and square:getTotalWeightOfItemsOnFloor() + item:getUnequippedWeight() <= 50
end

function Equipment.drops(player, refs)
    if #refs == 0 then return {} end
    local square = player:getCurrentSquare()
    if not square then return end
    local result, weight = {}, square:getTotalWeightOfItemsOnFloor()
    for _, ref in ipairs(refs) do
        local item = Equipment.root(player, ref)
        if not item then return end
        weight = weight + item:getUnequippedWeight()
        if weight > 50 then return end
        -- Native placement also handles favourite bags, without changing their flag.
        local drop = ISDropWorldItemAction:new(player, item, square, 0.5, 0.5, 0, 0, false)
        drop.isPlaceItem = true
        result[#result + 1] = drop
    end
    return result
end

function Equipment.pickups(player, refs, add)
    if #refs == 0 or not Toolkit.Settings.personalRestoration(player) then return end
    Equipment.refreshFloor(player)
    for _, ref in ipairs(refs) do
        local item = Equipment.canWear(player, ref) and Equipment.ground(player, ref)
        if item then
            local action = ISInventoryTransferUtil.newInventoryTransferAction(player, item, item:getContainer(), player:getInventory())
            action:setAllowMissingItems(true)
            add(action, ref)
        end
    end
end

local function carried(container, ref)
    local items = container:getItems()
    for i = 0, items:size() - 1 do
        local item = items:get(i)
        if matches(item, ref) or (instanceof(item, 'InventoryContainer') and carried(item:getInventory(), ref)) then return true end
    end
    return false
end

function Equipment.stowed(player, refs)
    for _, ref in ipairs(refs) do if carried(player:getInventory(), ref) then return false end end
    return true
end

-- Native UI preparation runs with queue editing disabled as well. A private
-- receipt records the actual selected pickup, never an enqueue-only item claim.
local function liveLoan(loan, action)
    local player, policy = loan.player, Toolkit.ActionQueuePolicy
    return not player:isDead() and getSpecificPlayer(player:getPlayerNum()) == player
        and ISTimedActionQueue.queues[player] == loan.queue and action.character == player
        and (loan.queue.toolkitOperationGeneration or 0) == loan.generation
        and action.srcContainer == loan.source and action.destContainer == player:getInventory()
        and Toolkit.ActionQueueTransfers == loan.transfers and loan.transfers.observeTransfers == loan.observe
        and policy == loan.policy and policy.matchesNative == loan.matchesNative and loan.matchesNative(action)
        and not action.onStartFunc and not action.onCompleteFunc and not action.onCancelFunc
end

local function observeLoans(transfers)
    local previous = ISInventoryTransferAction.checkQueueList
    local onMerged=function() end
    local canObserve=function(action) return borrowed[action]~=nil end
    local events={
        begin = function(action)
            local loan = borrowed[action]
            if not loan then return false end
            local groups = action.queueList
            local member = type(groups) == 'table' and #groups == 1
                and type(groups[1].items) == 'table' and #groups[1].items == 1 and groups[1].items[1]
            if loan.begun or not liveLoan(loan, action) or loan.queue.current ~= action
                or loan.queue.queue[1] ~= action or not matches(action.item, loan.item)
                or not matches(member, loan.item) or member ~= action.item
                    and not (isClient() and member == loan.member and member:getContainer() == nil
                        and Equipment.root(loan.player, loan.item) == action.item) then
                borrowed[action] = nil; return false
            end
            loan.begun = true
            if isClient() and (type(action.transactionId) ~= 'number' or action.transactionId == 0
                or not isItemTransactionDone(action.transactionId) or isItemTransactionRejected(action.transactionId)) then
                borrowed[action] = nil; return false
            end
            loan.proof = Toolkit.ActionQueueSettlement.captureEffect(action)
            return true
        end,
        finish = function(action, succeeded)
            local loan = borrowed[action]
            borrowed[action] = nil
            if not loan or not loan.begun or not loan.proof or not succeeded or not liveLoan(loan, action) then return end
            local item = Equipment.root(loan.player, loan.item)
            if item and not loan.source:containsID(loan.item.id)
                and Toolkit.ActionQueueSettlement.confirmEffect(loan.proof, true) then loan.earned = true end
        end,
    }
    transfers.observeTransfers(onMerged,canObserve,events,Equipment.transferListenerBinding)
    loanObserver={transfers=transfers,callback=onMerged,canObserve=canObserve,events=events}
    local replacement = ISInventoryTransferAction.checkQueueList
    local policy = Toolkit.ActionQueuePolicy
    return previous == replacement or policy and policy.adoptTransferQueueObserver
        and policy.adoptTransferQueueObserver(previous, replacement) == true
end

local function retire(handle)
    local episode = episodes[handle]
    episodes[handle] = nil
    if episode and not episode.activationPending and activationActors[episode.player] == episode then
        activationActors[episode.player] = nil
    end
    if episode and episode.loan then borrowed[episode.loan.action] = nil end
    return episode
end

local function currentEpisode(player, handle)
    local episode = episodes[handle]
    if not episode or player ~= episode.player then return end
    if player:isDead() or getSpecificPlayer(player:getPlayerNum()) ~= player
        or ISTimedActionQueue.queues[player] ~= episode.queue
        or (episode.queue.toolkitOperationGeneration or 0) ~= episode.cleanupGeneration then
        retire(handle); return
    end
    return episode
end

local function returnLoan(player, handle)
    local episode = currentEpisode(player, handle)
    if not episode then return end
    retire(handle)
    if not Toolkit.Settings.personalRestoration(player) then return end
    local loan = episode.loan
    if episode then episode.loan = nil end -- Each native borrowing episode has one cleanup opportunity.
    if not loan or loan.player ~= player or not loan.earned or ISTimedActionQueue.queues[player] ~= loan.queue
        or (loan.queue.toolkitOperationGeneration or 0) ~= episode.cleanupGeneration then return end
    local item, bag = Equipment.root(player, loan.item), Equipment.root(player, loan.bag)
    if not item or not bag or not bag:getInventory():hasRoomFor(player, item)
        or player:getPrimaryHandItem() == item or player:getSecondaryHandItem() == item then return end
    local action = ISInventoryTransferUtil.newInventoryTransferAction(player, item, player:getInventory(), bag:getInventory())
    if Toolkit.ActionQueueTransfers == loan.transfers and loan.transfers.observeTransfers == loan.observe
        and Toolkit.ActionQueuePolicy == loan.policy and loan.policy.matchesNative == loan.matchesNative
        and loan.matchesNative(action) then ISTimedActionQueue.add(action) end
end

local function restore(player, handle)
    local episode = currentEpisode(player, handle)
    if not episode or episode.restoring then return end
    if not Toolkit.Settings.personalRestoration(player) then retire(handle); return end
    episode.restoring = true
    local refs = episode.refs
    for _, ref in ipairs(refs) do
        local item = Equipment.root(player, ref)
        if item then
            local wear = Equipment.rewear(player, item, ref)
            if wear then ISTimedActionQueue.add(wear) end
            if ref.primary or ref.secondary then
                ISTimedActionQueue.add(ISEquipWeaponAction:new(player, item, 50, ref.primary, ref.primary and ref.secondary))
            end
        end
    end
    local loan = episode.loan
    if loan and (ISTimedActionQueue.queues[player] ~= loan.queue
        or (loan.queue.toolkitOperationGeneration or 0) ~= episode.cleanupGeneration) then
        borrowed[loan.action] = nil
        episode.loan, loan = nil, nil
    end
    local prop = loan and loan.earned and Equipment.root(player, loan.item)
    if prop and (loan.emptyPrimary and player:getPrimaryHandItem() == prop
        or loan.emptySecondary and player:getSecondaryHandItem() == prop) then
        local unequip = ISUnequipAction:new(player, prop, 50)
        if Toolkit.ActionQueuePolicy == loan.policy and loan.policy.matchesNative == loan.matchesNative
            and loan.matchesNative(unequip) then ISTimedActionQueue.add(unequip) end
    end
    -- A carrier may itself be the original hand item. Let its native equip
    -- finish before returning the prop, so no held item is moved by cleanup.
    if episode.loan then ISTimedActionQueue.add(Toolkit.ActionQueueOperations.command(player, returnLoan, handle))
    else retire(handle) end
end

local function releaseActivation(action, row)
    activationReturns[action] = nil
    local episode = row.episode
    episode.activationPending = (episode.activationPending or 1) - 1
    if episode.activationPending == 0 then
        episode.activationPending = nil
        if activationActors[episode.player] == episode then activationActors[episode.player] = nil end
    end
end
local function activationGuard(action, row)
    local episode, player, policy = row.episode, row.episode.player, Toolkit.ActionQueuePolicy
    local item = Equipment.root(player, row.ref)
    return activationLive(episode) and (episode.queue.toolkitOperationGeneration or 0) == row.generation
        and policy == row.policy and policy.matchesNative == row.matches and row.matches(action)
        and getmetatable(action) == ISEquipWeaponAction and action.character == player
        and (action.item == item or isClient() and matches(action.item, row.ref))
        and action.primary == row.primary and action.twoHands == row.twoHands
        and not action.fromHotbar and not action.alwaysTurnOn
        and not action.onStartFunc and not action.onCompleteFunc and not action.onCancelFunc
end
local function settleActivation(action, row)
    if not activationGuard(action, row) then releaseActivation(action, row); return end
    if not row.finished or not row.proof then return end
    local player, settlement = row.episode.player, Toolkit.ActionQueueSettlement
    local item = Equipment.root(player, row.ref)
    local held = item and (row.twoHands and player:getPrimaryHandItem() == item and player:getSecondaryHandItem() == item
        or not row.twoHands and (row.primary and player:getPrimaryHandItem() == item
            or not row.primary and player:getSecondaryHandItem() == item))
    local state = settlement.effectState(row.proof, held == true)
    if state == 'waiting' then return end
    if state == 'completed' and held and Toolkit.Settings.personalRestoration(player)
        and item:isActivated() ~= row.ref.active then
        -- The paid native Equip owns hand identity and its activation side effect.
        -- Native inventory power/sound/sync corrects only this exact kept Torch.
        nativeActivate(item, player:getPlayerNum())
    end
    releaseActivation(action, row)
end

local function restoreNativeHands(panel, episode, update)
    if activationActors[panel.player] ~= episode then return update(panel) end
    local before = {}; for _, action in ipairs(episode.queue.queue) do before[action] = true end
    update(panel)
    local policy = Toolkit.ActionQueuePolicy
    for _, action in ipairs(episode.queue.queue) do
        if not before[action] and getmetatable(action) == ISEquipWeaponAction
            and action.character == panel.player and policy.matchesNative(action) then
            for _, ref in ipairs(episode.activation or {}) do
                if Equipment.root(panel.player, ref) == action.item and not action.fromHotbar and not action.alwaysTurnOn then
                    local row = {episode = episode, ref = ref, primary = action.primary, twoHands = action.twoHands,
                        generation = episode.cleanupGeneration, policy = policy, matches = policy.matchesNative}
                    if activationGuard(action, row) then
                        activationReturns[action] = row
                        episode.activationPending = (episode.activationPending or 0) + 1
                    end
                end
            end
        end
    end
end

local function rememberTorch(activation, player, item)
    if item and item:getFullType() == 'Base.Torch' and item:canBeActivated()
        and item:getContainer() == player:getInventory() then
        activation[#activation + 1] = {id = item:getID(), kind = item:getFullType(), active = item:isActivated()}
    end
end

function Equipment.install(ui)
    local equip, update = ui.equipItems, ui.update
    if not Proof.matches('media/lua/client/ISUI/ISFitnessUI.lua', 219506148)
        or not Proof.closure(equip, 'ISFitnessUI.lua') or not Proof.closure(update, 'ISFitnessUI.lua') then return false end
    nativeActivate = ISInventoryPaneContextMenu.onActivateItem
    if not Proof.closure(nativeActivate, 'ISInventoryPaneContextMenu.lua') then return false end
    local lifecycle = Toolkit.ActionQueueLifecycle
    if not lifecycle or not lifecycle.registerObserver('fitness-native-activation:' .. tostring(Equipment), {
        begin = function(action, phase)
            local row = activationReturns[action]
            if not row then return false end
            -- Queue-off SP has no generic pending completion scope. Opt this
            -- exact paid return into complete observation too; otherwise Java
            -- cannot publish its successful finish and power remains unearned.
            if phase == 'complete' then return not isClient() and row.proof ~= nil and activationGuard(action, row) end
            if phase ~= 'perform' then return false end
            if row.proof or not activationGuard(action, row) or isClient() and (type(action.toolkitNativeTransaction) ~= 'number'
                or action.toolkitNativeTransaction <= 0 or action.toolkitNativeKind ~= 'ISEquipWeaponAction') then releaseActivation(action, row); return false end
            row.proof = Toolkit.ActionQueueSettlement.captureEffect(action)
            return true
        end,
        finish = function(action, phase, succeeded)
            local row = activationReturns[action]
            if not row then return end
            if not succeeded then releaseActivation(action, row); return end
            if phase == (isClient() and 'perform' or 'complete') then row.finished = true; settleActivation(action, row) end
        end,
    }) then return false end
    local updateHook
    local function ownsSnapshot(panel, episode)
        if panel.player ~= episode.player or panel.itemsToReequip ~= episode.items
            or panel.currentExercice ~= episode.exercise then return false end
        for key, item in pairs(episode.snapshot) do if episode.items[key] ~= item then return false end end
        for key, item in pairs(episode.items) do if episode.snapshot[key] ~= item then return false end end
        return true
    end
    local function discard(panel, handle, episode)
        if panels[panel] ~= handle or episodes[handle] ~= episode then return end
        panels[panel] = nil
        retire(handle)
        -- Relinquish this exact UI snapshot without issuing any equipment work.
        -- A later panel/snapshot, including another workout of the same kind, wins.
        if ownsSnapshot(panel, episode) then
            panel.itemsToReequip, panel.currentExercice = {}, nil
        end
    end
    nativeWorkoutObserver = function(action, panel, finished)
        local handle = panels[panel]
        local episode = handle and episodes[handle]
        -- P4 and unproved/delegating producers retain their existing UI behavior.
        -- Only this exact observed no-P4 native workout opts into completion-only cleanup.
        if P4TidyUpMeister ~= nil or getActivatedMods():contains('P4TidyUpMeister') then return end
        if not episode or episode.workout or action.character ~= episode.player or action.fitnessUI ~= panel
            or panel.currentExercice ~= action.exeData.type or type(finished) ~= 'function' then return end
        episode.workout, episode.finished = action, finished
    end
    nativeWorkoutDiscard = function(action, panel)
        local handle = panels[panel]
        local episode = handle and episodes[handle]
        if episode and episode.workout == action then discard(panel, handle, episode) end
    end

    local transfers, observe = Toolkit.ActionQueueTransfers, Toolkit.ActionQueueTransfers and Toolkit.ActionQueueTransfers.observeTransfers
    local observing
    local equipHook = function(panel)
        -- Repeated OK presses during native preparation must not enqueue a second
        -- placement for the same still-worn bag or overwrite its restoration state.
        for pending in pairs(panels) do if pending.player == panel.player then return false end end
        local refs = Equipment.capture(panel.player)
        local drops = Equipment.drops(panel.player, refs)
        if not drops then return false end
        local player, policy = panel.player, Toolkit.ActionQueuePolicy
        local queue = ISTimedActionQueue.getTimedActionQueue(player)
        local before = {}; for _, action in ipairs(queue.queue) do before[action] = true end
        local primary, secondary = player:getPrimaryHandItem(), player:getSecondaryHandItem()
        local activation = {}
        rememberTorch(activation, player, primary)
        if secondary ~= primary then rememberTorch(activation, player, secondary) end
        if not equip(panel) then return false end
        -- B42.21 clears this slot locally for primary/switch props; publish that
        -- already-applied native change using the game's own Equip packet.
        if isClient() and player:isLocalPlayer() and getSpecificPlayer(player:getPlayerNum()) == player
            and secondary ~= player:getSecondaryHandItem() then player:updateHandEquips() end
        do
            local snapshot = {}; for key, item in pairs(panel.itemsToReequip) do snapshot[key] = item end
            local handle, episode = {}, {player = player, queue = queue, refs = refs, activation = activation,
                items = panel.itemsToReequip, exercise = panel.exeData.type, snapshot = snapshot}
            episodes[handle], panels[panel] = episode, handle
            activationActors[player] = #activation > 0 and episode or nil
            if transfers and transfers == Toolkit.ActionQueueTransfers and transfers.observeTransfers == observe then
                if observing == nil then observing = observeLoans(transfers) == true end
                local selected
                for _, action in ipairs(observing and queue.queue or {}) do
                    if not before[action] and getmetatable(action) == ISInventoryTransferAction
                        and action.character == player and action.destContainer == player:getInventory()
                        and action.item and action.item:getFullType() == panel.exeData.item
                        and action.item:getContainer() == action.srcContainer and policy.matchesNative(action) then
                        for _, ref in ipairs(refs) do
                            local bag = Equipment.root(player, ref)
                            if bag and bag:getInventory() == action.srcContainer then
                                if selected then selected = false; break end
                                selected = {action = action, player = player, queue = queue, source = action.srcContainer,
                                    item = {id = action.item:getID(), kind = action.item:getFullType()}, member = action.item,
                                    bag = {id = ref.id, kind = ref.kind},
                                    emptyPrimary = primary == nil, emptySecondary = secondary == nil, transfers = transfers, observe = observe, policy = policy, matchesNative = policy.matchesNative, generation = queue.toolkitOperationGeneration or 0}
                            end
                        end
                        if selected == false then break end
                    end
                end
                if selected then episode.loan = selected; borrowed[selected.action] = selected end
            end
            for _, action in ipairs(drops) do ISTimedActionQueue.add(action) end
        end
        return true
    end
    updateHook = function(panel)
        local handle = panels[panel]
        local episode = handle and episodes[handle]
        local refs = episode and episode.refs
        -- A settled native terminal owns this exact restoration episode until
        -- its stop packet/receipt has finished; UI ticks cannot append it behind the tail.
        if episode and episode.hold then return end
        if refs and panel.currentExercice and not panel.player:getFitness():getCurrentExe() then
            if episode.workout and (not episode.finished() or episode.workout.fitnessUI ~= panel
                or not ownsSnapshot(panel, episode)
                or ISTimedActionQueue.queues[episode.player] ~= episode.queue
                or getSpecificPlayer(episode.player:getPlayerNum()) ~= episode.player) then
                discard(panel, handle, episode)
                return
            end
            panels[panel] = nil
            episode.cleanupGeneration = (ISTimedActionQueue.queues[panel.player].toolkitOperationGeneration or 0)
            -- Native UI still restores ordinary hand items. Storage is resolved by ID
            -- only after pickup, because Host may deliver a different item replica.
            for key, item in pairs(panel.itemsToReequip) do
                for _, ref in ipairs(refs) do if matches(item, ref) then panel.itemsToReequip[key] = nil; break end end
            end
            restoreNativeHands(panel, episode, update)
            if not Toolkit.Settings.personalRestoration(panel.player) then retire(handle); return end
            if #refs == 0 then retire(handle); return end
            if not panel.player:isDead() then
                Equipment.pickups(panel.player, refs, function(action) ISTimedActionQueue.add(action) end)
                ISTimedActionQueue.add(Toolkit.ActionQueueOperations.command(panel.player, restore, handle))
            end
            return
        end
        return update(panel)
    end
    nativeRestoration = function(action, panel)
        local handle = panels[panel]
        local episode = handle and episodes[handle]
        if not episode or episode.workout and (episode.workout ~= action or not episode.finished())
            or episode.player ~= action.character or episode.hold
            or panel.player ~= action.character or panel.currentExercice ~= action.exeData.type
            or ui.update ~= updateHook or ui.equipItems ~= equipHook then return end
        local exercise, items = panel.currentExercice, panel.itemsToReequip
        local snapshot = episode.workout and episode.snapshot or {}
        if not episode.workout then for key, item in pairs(items) do snapshot[key] = item end end
        local function ownsTerminal()
            if episode.workout then return ownsSnapshot(panel, episode) end
            if panel.player ~= episode.player or panel.currentExercice ~= exercise or panel.itemsToReequip ~= items then return false end
            for key, item in pairs(snapshot) do if items[key] ~= item then return false end end
            for key, item in pairs(items) do if snapshot[key] ~= item then return false end end
            return true
        end
        episode.hold = action
        local completed = false
        local function release()
            if episode.hold == action then episode.hold = nil end
            if not completed and episode.workout then discard(panel, handle, episode); return end
            if ISTimedActionQueue.queues[episode.player] ~= episode.queue
                or getSpecificPlayer(episode.player:getPlayerNum()) ~= episode.player then
                if panels[panel] ~= handle or episodes[handle] ~= episode then return end
                panels[panel] = nil
                retire(handle)
                if not ownsTerminal() then return end
                -- This detached panel no longer owns restoration into the new
                -- queue. Leave every real item where the native effects put it.
                panel.itemsToReequip, panel.currentExercice = {}, nil
            end
        end
        local function valid()
            if panels[panel] ~= handle or episodes[handle] ~= episode or episode.hold ~= action
                or ui.update ~= updateHook or ui.equipItems ~= equipHook or not ownsTerminal() then return false end
            return true
        end
        local function cleanup()
            if not valid() then release(); return end
            completed = true
            release()
            updateHook(panel)
        end
        return cleanup, release, valid
    end
    ui.equipItems, ui.update = equipHook, updateHook
    activationOwner = function() return ui.equipItems == equipHook and ui.update == updateHook end
    -- Native restoration normally depends on the window remaining open.
    Events.OnTick.Add(function()
        for action, row in pairs(activationReturns) do
            if not row.finished and not Toolkit.ActionQueueOperations.bounds(row.episode.queue, action) then releaseActivation(action, row)
            else settleActivation(action, row) end
        end
        for panel in pairs(panels) do
            if panel.player:isDead() or ui.update ~= updateHook or ui.equipItems ~= equipHook then retire(panels[panel]); panels[panel] = nil
            elseif panel.currentExercice then
                local loan = episodes[panels[panel]] and episodes[panels[panel]].loan
                if loan and loan.earned and not Equipment.root(panel.player, loan.item) then loan.earned = false end
                updateHook(panel)
            end
        end
    end)
    if Events.OnMainMenuEnter then Events.OnMainMenuEnter.Add(function() panels, borrowed, episodes = {}, setmetatable({}, {__mode = "k"}), setmetatable({}, {__mode = "k"}); activationActors, activationReturns = {}, {} end) end
    return true
end

-- Only the source-proven native UI producer has an episode in this registry.
-- The returned callbacks retain no public action-field capability.
local workoutObserverBound
function Equipment.bindWorkoutObserver(callback)
    if workoutObserverBound or not Proof.closure(callback, 'ActionQueueFitness.lua')
        or ISFitnessUI.onClick ~= callback then return end
    workoutObserverBound = true
    return nativeWorkoutObserver, nativeWorkoutDiscard
end

function Equipment.deferRestoration(action, panel)
    if nativeRestoration then return nativeRestoration(action, panel) end
end

function Equipment.transferListenerBinding(action,onMerged,canObserve,events)
    local kind,meta,equal=type,getmetatable,rawequal
    local observer,borrowedMap=loanObserver,borrowed
    if not observer or not equal(observer.callback,onMerged) or not equal(observer.canObserve,canObserve)
        or not equal(observer.events,events) or borrowedMap[action]~=nil or not Proof
        or kind(Proof.captureBindings)~="function" then return end
    local watch=Proof.captureBindings({
        {owner=borrowedMap,keys={action}}, {owner=observer,exact=true}, {owner=events,exact=true},
        {owner=Equipment,keys={"transferListenerBinding"}},
        {owner=Toolkit,keys={"FitnessEquipment","ActionQueueTransfers"}},
    })
    if not watch then return end
    return function()return equal(borrowed,borrowedMap) and equal(loanObserver,observer) and watch()end
end
local sourceAdapters=Toolkit.ActionQueueItemEditAdapters
if sourceAdapters and sourceAdapters.registerSourceFactory then
    sourceAdapters.registerSourceFactory(Equipment,"transferListenerBinding",Equipment.transferListenerBinding)
end

return Equipment
