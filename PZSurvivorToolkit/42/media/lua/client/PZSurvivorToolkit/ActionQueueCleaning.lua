-- Blood and graffiti cleanup use the stock menu's chosen tool and fluid.
-- The queue owns the borrowed items and the terminal action receipt.
local Proof = require 'PZSurvivorToolkit/SourceProof'
local Preparation = require 'PZSurvivorToolkit/ActionQueueToolPreparation'
local ref, same, matches, inRoot = Preparation.reference, Preparation.sameSelection, Preparation.matches, Preparation.inRoot
local Cleaning = {}
local bindings = {}

local function applies(episode)
    return episode.mode == 'cleanBlood' or episode.mode == 'cleanGraffiti'
end
Cleaning.applies = applies

local function cleanerReady(mode, item)
    local fluid = item and item:getFluidContainer()
    if not fluid then return false end
    if mode == 'cleanBlood' then
        return fluid:getAmount() >= ZomboidGlobals.CleanBloodBleachAmount
            and (fluid:contains(Fluid.Bleach) or fluid:contains(Fluid.CleaningLiquid))
    end
    return fluid:getAmount() >= ZomboidGlobals.CleanGraffitiPetrolAmount and fluid:contains(Fluid.Petrol)
end

-- A cleaner already in hand may reach the body without a separate pickup.
function Cleaning.selectCleaner(action, episode)
    if applies(episode) and not episode.cleaner and cleanerReady(episode.mode, action.cleaner) then
        episode.cleaner = ref(action.cleaner)
    end
end

function Cleaning.matchesBody(action, episode)
    local target, binding = episode.target, episode.target.binding
    if not applies(episode) or not binding or bindings[action.Type] ~= binding
        or action.character ~= episode.actor or action.square ~= target.square
        or getmetatable(action) ~= binding.class or not binding.current()
        or not episode.cleaner or not matches(action.cleaner, episode.cleaner)
        or action.Type == 'ISCleanGraffiti' and action.object ~= target.object
        or action.onStartFunc or action.onCompleteFunc or action.onCancelFunc then return false end
    for _, key in ipairs(binding.methods) do
        if action[key] ~= binding.class[key] then return false end
    end
    return true
end

function Cleaning.preparation(action, episode, policy)
    local kind, item = action.Type, action.item
    if not item or kind == 'ISWearClothing' then return end
    local tool = item:hasTag(ItemTag.CLEAN_STAINS) and not item:isBroken()
    if tool then
        if episode.cleanTool and not same(item, episode.cleanTool) then return end
        episode.cleanTool = ref(item)
        if kind == 'ISEquipWeaponAction' then episode.cleanTwo = action.twoHands == true end
    elseif cleanerReady(episode.mode, item) then
        if episode.cleaner and not same(item, episode.cleaner) then return end
        episode.cleaner = ref(item)
    else
        return
    end
    if kind == 'ISEquipWeaponAction' then
        if (action.primary == true) ~= tool or action.fromHotbar or action.alwaysTurnOn
            or action.twoHands == true and (not tool or not instanceof(item, 'HandWeapon') or not item:isTwoHandWeapon()) then return end
    elseif kind == 'ISInventoryTransferAction' then
        -- equipWeapon may repeat a still-queued pickup for either item.
        for _, loan in ipairs(episode.loans) do
            if same(item, loan.item) and loan.source == action.srcContainer and action.destContainer == episode.root
                and loan.action.toolkitQueueOperation == action.toolkitQueueOperation
                and episode.queue:indexOf(loan.action) > 0 and policy.isOrdinaryTransfer(action) then return 'duplicate' end
        end
    end
    return 'gear'
end

local function heldTool(episode, tool)
    return episode.actor:getPrimaryHandItem() == tool
        and (not episode.cleanTwo or episode.actor:getSecondaryHandItem() == tool)
end

-- Native isValid can find a full bottle elsewhere. Only the selected bottle
-- and tool count at start and, in SP, immediately before native completion.
function Cleaning.observeInputs(action, episode)
    local tool = inRoot(episode.root, episode.cleanTool)
    episode.cleanerFunded = episode.source() and tool ~= nil
        and same(action.cleaner, episode.cleaner) and cleanerReady(episode.mode, action.cleaner)
        and action.cleaner:getContainer() == episode.root and heldTool(episode, tool)
    if episode.cleanerFunded then
        episode.cleanerAmount = action.cleaner:getFluidContainer():getAmount()
        episode.cleanTargetPresent = episode.mode == 'cleanBlood' and action.square:haveStains()
            or episode.mode == 'cleanGraffiti' and action.square:haveGraffiti()
                and action.square:getGraffitiObject() == episode.target.object
    end
end

-- Host can receive the final fluid debit before the target update and Done.
-- This evidence only preserves the wait for the authoritative terminal.
function Cleaning.lastDoseVisible(action, episode)
    if episode.cleanerFunded ~= true or not episode.cleanTargetPresent or not episode.cleanerAmount then return false end
    local cleaner = inRoot(episode.root, episode.cleaner)
    local tool = inRoot(episode.root, episode.cleanTool)
    if not cleaner or not tool or not heldTool(episode, tool) or tool:isBroken() then return false end
    local fluid = cleaner:getFluidContainer()
    local dose = episode.mode == 'cleanBlood' and ZomboidGlobals.CleanBloodBleachAmount or ZomboidGlobals.CleanGraffitiPetrolAmount
    local amount = fluid and fluid:getAmount()
    if not amount or amount >= dose or math.abs((episode.cleanerAmount - amount) - dose) > 0.000001 then return false end
    if episode.mode == 'cleanGraffiti' and action.square:haveGraffiti()
        and action.square:getGraffitiObject() ~= episode.target.object then return false end
    return not action:isValid()
end

-- Select in the same order as the stock producer. Graffiti selection accepts
-- a short petrol can, so check the dose on that can before a deferred click.
local function deferredCheck(mode, binding, canClean, petrol)
    local function selected(item)
        if mode == 'cleanBlood' then
            return item and item:hasComponent(ComponentType.FluidContainer) and cleanerReady(mode, item)
        end
        local fluid = item and item:getFluidContainer()
        return fluid and fluid:contains(petrol)
    end
    return function(target)
        return function(actor)
            local square = target.square
            if mode == 'cleanGraffiti' and square:getGraffitiObject() ~= target.object then return false end
            if not binding.current() or not canClean(actor, square) then return false end
            local item = actor:getSecondaryHandItem()
            if not selected(item) then item = actor:getInventory():getFirstEvalRecurse(selected) end
            return item ~= nil and cleanerReady(mode, item)
        end
    end
end

local function installMenu(mode, key, className, checksum, sources, available, dispatch)
    local menu, class = ISWorldObjectContextMenu, _G[className]
    if bindings[className] or not menu or not class then return end
    local callback, file = menu[key], className..'.lua'
    local canKey = mode == 'cleanBlood' and 'canCleanBlood' or 'canCleanGraffiti'
    local canClean = menu[canKey]
    if not Proof.closure(callback, 'ISWorldObjectContextMenu.lua') or not Proof.closure(canClean, 'ISWorldObjectContextMenu.lua')
        or not sources.world or not Proof.matches('media/lua/shared/TimedActions/'..file, checksum, nil, true) then return end
    local methods = {'new','isValid','waitToStart','update','start','stop','perform','complete','getDuration'}
    for _, name in ipairs(methods) do if not Proof.closure(class[name], file) then return end end
    local inventory = ISInventoryPaneContextMenu
    if not inventory or not Proof.closure(inventory.equipWeapon, 'ISInventoryPaneContextMenu.lua')
        or not Proof.closure(inventory.transferIfNeeded, 'ISInventoryPaneContextMenu.lua')
        or not sources.inventory then return end
    local fluids, globals = Fluid, ZomboidGlobals
    if not fluids or not globals then return end
    local bleach, liquid, petrol = fluids.Bleach, fluids.CleaningLiquid, fluids.Petrol
    local bloodDose, graffitiDose = globals.CleanBloodBleachAmount, globals.CleanGraffitiPetrolAmount
    if not bleach or not liquid or not petrol or type(bloodDose) ~= 'number' or type(graffitiDose) ~= 'number' then return end
    local binding = {callback=callback, class=class, methods=methods}
    local check = deferredCheck(mode, binding, canClean, petrol)
    local function selectClean(actor, square, ...)
        if not available(actor, square) or not binding.current() then return callback(actor, square, ...) end
        local object = mode == 'cleanGraffiti' and square:getGraffitiObject() or square
        local target = {object=object, square=square, binding=binding}
        return dispatch(actor, target, callback, mode, check, ...)
    end
    menu[key] = selectClean
    local watch = Proof.captureBindings({{owner=_G,keys={className,'ISWorldObjectContextMenu','ISInventoryPaneContextMenu',
            'Fluid','ZomboidGlobals','ComponentType'}},
        {owner=menu,keys={key,canKey,'transferIfNeeded'}}, {owner=class,keys=methods},
        {owner=inventory,keys={'equipWeapon','transferIfNeeded'}}})
    if not watch then menu[key] = callback; return end
    binding.current = function()
        return watch() and Fluid == fluids and ZomboidGlobals == globals and Fluid.Bleach == bleach
            and Fluid.CleaningLiquid == liquid and Fluid.Petrol == petrol
            and ZomboidGlobals.CleanBloodBleachAmount == bloodDose and ZomboidGlobals.CleanGraffitiPetrolAmount == graffitiDose
    end
    bindings[className] = binding
end

function Cleaning.install(checkSources, available, dispatch)
    if bindings.ISCleanBlood and bindings.ISCleanGraffiti then return end
    local sources = checkSources()
    installMenu('cleanBlood', 'doCleanBlood', 'ISCleanBlood', 3583094537, sources, available, dispatch)
    installMenu('cleanGraffiti', 'doCleanGraffiti', 'ISCleanGraffiti', 200950493, sources, available, dispatch)
end

return Cleaning
