-- B42.23 vehicle menus choose the first can. The native action owns the
-- remaining list and calls runAgain from perform for each usable can.
local Toolkit = PZSurvivorToolkit
local Proof = require 'PZSurvivorToolkit/SourceProof'
local Preparation = require 'PZSurvivorToolkit/ActionQueueToolPreparation'
local ref, matches = Preparation.optionalReference, Preparation.matches
local Fuel = {}
local verified = {}

local function isCan(kind)
    return kind == 'Base.PetrolCan' or kind == 'Base.JerryCan'
end

local function verifiedSources(className, classFile, take)
    if verified[className] == nil then
        verified[className] = Proof.matches('media/lua/client/Vehicles/ISUI/ISVehiclePartMenu.lua', 2036010437, nil, true)
            and Proof.matches('media/lua/shared/Vehicles/TimedActions/'..classFile, take and 2857617933 or 1714556416, nil, true)
    end
    return verified[className]
end

local function captureBatch(episode, list)
    local remaining = {}
    for _, can in ipairs(list) do
        local saved = ref(can)
        if remaining[saved.id] or not isCan(saved.kind) then return false end
        remaining[saved.id] = saved
    end
    remaining[episode.target.item:getID()] = nil
    episode.batch = {list=list, remaining=remaining}
    return true
end

-- Bind before the queue adapter replaces the radial or context entry.
function Fuel.bindMenu(callback, context, take, available, prepare, run)
    local className = take and 'ISTakeGasolineFromVehicle' or 'ISAddGasolineToVehicle'
    local classFile = className..'.lua'
    local menu, class = ISVehiclePartMenu, _G[className]
    local method = context and 'onAddFuelNew' or 'onAddGasoline'
    if take then method = context and 'onTakeFuelNew' or 'onTakeGasoline' end
    if not menu or not class or not Proof.closure(callback, 'ISVehiclePartMenu.lua')
        or callback ~= menu[method] or not Proof.closure(menu.toPlayerInventory, 'ISVehiclePartMenu.lua') then return callback end
    local methods = {'new','isValid','waitToStart','update','animEvent','serverStart','start','stop','perform',
        'runAgain','nextItem','complete','serverStop','getDuration'}
    for _, name in ipairs(methods) do
        if not Proof.closure(class[name], classFile) then return callback end
    end
    local menuKeys = {'toPlayerInventory', take and 'getGasCanNotFull' or 'getGasCanNotEmpty'}
    -- The B42.23 context menu delegates to the already installed radial entry.
    if take and context then menuKeys[3] = 'onTakeGasoline' end
    local current = Proof.captureBindings({{owner=_G,keys={'ISVehiclePartMenu',className,'ISInventoryPaneContextMenu'}},
        {owner=menu,keys=menuKeys}, {owner=class,keys=methods},
        {owner=ISInventoryPaneContextMenu,keys={'equipWeapon','transferIfNeeded'}}})
    if not current then return callback end
    local binding = {class=class, methods=methods, callback=callback, current=current, take=take}
    return function(first, part, list, item, playerNum)
        local actor = context and getSpecificPlayer(playerNum) or first
        if not available(actor) or not part or actor:getVehicle()
            or context and not item and (not list or #list < 2)
            or not verifiedSources(className, classFile, take) then return callback(first, part, list, item, playerNum) end
        local vehicle = part:getVehicle()
        local target = {object=vehicle, part=part, square=vehicle and vehicle:getSquare(),
            item=item or (context and list and list[1]), binding=binding}
        local ok, episode = pcall(prepare, actor, target, callback, 'refuel')
        if not ok or not episode or context and list and #list > 0 and not captureBatch(episode, list) then
            return callback(first, part, list, item, playerNum)
        end
        -- A single selection may share a pending inventory command. The
        -- batch owns the hose and its remaining cans across continuations.
        episode.checkQueuedTool = not episode.batch
        if take and not episode.batch then episode.existingGrips = {} end
        -- Retire the old editor generation before the approach takes its token.
        if not Toolkit.Settings.actionQueue() then Toolkit.ActionQueue.updateOperationState(episode.queue) end
        return Toolkit.ActionQueueOperations.run(run, episode, callback, first, part, list, item, playerNum)
    end
end

-- Both menus request a pickup before equipWeapon asks for it again.
-- Absorb only an exact repeat of the original, still queued transfer.
function Fuel.preparation(action, episode, policy)
    local kind, item = action.Type, action.item
    if kind ~= 'ISInventoryTransferAction' and kind ~= 'ISEquipWeaponAction' then return end
    local fullType = item and item:getFullType()
    local take = episode.target.binding.take
    local hose = take and fullType == 'Base.RubberHose' and item:hasTag(ItemTag.SIPHON_GAS)
    if hose then
        if not episode.can or episode.hose and episode.hose ~= item then return end
        episode.hose = item
    else
        if not isCan(fullType) or not item:getFluidContainer()
            or episode.can and episode.can ~= item or episode.target.item and episode.target.item ~= item then return end
        episode.can = item
    end
    if kind == 'ISEquipWeaponAction' then
        local primary = not take or hose == true
        if action.primary ~= primary or action.twoHands or action.fromHotbar or action.alwaysTurnOn then return end
    else
        local first = episode.loans[1]
        if first and first.action ~= action and first.action.item == item
            and Preparation.repeatsQueuedPickup(action, episode, first, policy) then return 'duplicate' end
    end
    return 'gear'
end

function Fuel.matchesBody(action, episode, continuing)
    local target = episode.target
    if episode.mode ~= 'refuel' or action.character ~= episode.actor or action.vehicle ~= target.object
        or action.part ~= target.part or action.item ~= episode.can or not action.item then return false end
    local fluid = action.item:getFluidContainer()
    -- A Host pickup replaces the queued can, but the client keeps its
    -- constructor's fluid reference. Accept only the same admitted action
    -- and the exact replacement now present in the player's inventory.
    if not fluid then return false end
    if action.fluidCont ~= fluid and not (continuing and isClient() and episode.body == action
        and action.fluidCont == episode.admittedFluid
        and Preparation.inRoot(episode.root, episode.admittedCan) == action.item) then return false end
    local binding = target.binding
    if (episode.batch and action.otherItems ~= episode.batch.list)
        or (not episode.batch and action.otherItems and #action.otherItems > 0)
        or getmetatable(action) ~= binding.class or action.Type ~= binding.class.Type
        or (binding.take and not episode.hose) or not binding.current()
        or action.onStartFunc or action.onCompleteFunc or action.onCancelFunc then return false end
    for _, key in ipairs(binding.methods) do
        local expected = key == 'runAgain' and episode.body == action and episode.continuation or binding.class[key]
        if action[key] ~= expected then return false end
    end
    return true
end

function Fuel.bindBody(episode, body, busy, currentBody, run)
    if isClient() then episode.admittedCan, episode.admittedFluid = ref(body.item), body.fluidCont end
    if not episode.batch or #episode.batch.list == 0 then return end
    -- Each child inserts its cleanup immediately after its own body. The
    -- original episode keeps the hose until the nested returns have finished.
    local original = episode.target.binding.class.runAgain
    local function continueFuel(self, item)
        local batch = episode.batch
        local saved = item and batch.remaining[item:getID()]
        if self ~= body or busy() or not saved or not matches(item, saved)
            or episode.invalid or episode.stopped or not currentBody(episode, body) then
            return original(self, item)
        end
        batch.remaining[saved.id] = nil
        local target = {object=body.vehicle, part=body.part, square=episode.target.square, item=item, binding=episode.target.binding}
        local child = {actor=episode.actor, root=episode.root, queue=episode.queue, target=target, source=episode.source,
            mode='refuel', batch=batch, restorationOwner=episode.restorationOwner or episode,
            previous=body, can=item, hose=episode.hose, loans={}, equipment={}, handles={}, seen={[body]=true}}
        return run(child, original, self, item)
    end
    episode.continuation = continueFuel
    body.runAgain = continueFuel
end

local function held(episode, primary, item)
    local saved = episode.existingGrips[primary]
    return saved and item and Preparation.inRoot(episode.root, saved) == item
        and Preparation.hasExactGrip(episode.actor, item, primary, false)
end

-- B42.23 decides whether to put each item away when the menu opens.
-- During perform it releases whatever now occupies that hand. Correct only
-- this single-can decision, without filtering the player's own Unequip.
function Fuel.beginPerform(episode, body, live)
    local grips, queue = episode.existingGrips, episode.queue
    if body ~= episode.body then return end
    if grips.depth then grips.depth = grips.depth + 1; return end
    if not (grips[true] or grips[false]) or not live(episode)
        or not Fuel.matchesBody(body, episode, true) then return end
    local primary = body.unequipPrimary == true and held(episode, true, episode.hose)
    local secondary = body.unequipSecondary == true and held(episode, false, body.item)
    local token, cleanup = episode.token, episode.cleanup
    if not (primary or secondary) or episode.invalid or episode.stopped or not token or token.toolkitCancelled
        or body.toolkitQueueOperation ~= token or not body.action or queue.current ~= body or queue.queue[1] ~= body
        or not cleanup or cleanup.toolkitQueueOperation ~= token or queue:indexOf(cleanup) < 2
        or not Toolkit.ActionQueueOperations.isCommand(cleanup) then return end
    grips.depth = 1
    if primary then grips.restorePrimary = true; body.unequipPrimary = false end
    if secondary then grips.restoreSecondary = true; body.unequipSecondary = false end
end

function Fuel.finishPerform(episode, body)
    local grips = episode.existingGrips
    if body ~= episode.body or not grips.depth then return end
    grips.depth = grips.depth - 1
    if grips.depth > 0 then return end
    if grips.restorePrimary then body.unequipPrimary = true end
    if grips.restoreSecondary then body.unequipSecondary = true end
    episode.existingGrips = nil
end

-- nil means this is not the native release. false is the secondary hand.
function Fuel.releaseHand(episode, body, item)
    if not episode.target.binding.take then return end
    if item == episode.hose then
        if body.unequipPrimary then return true end
    elseif body.unequipSecondary and item == body.item then return false end
end

return Fuel
