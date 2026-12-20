-- Observe borrowed gear at its native queue position. WorldScrap owns the
-- operation and its private markers. Settlement decides what earned cleanup.
local Toolkit = PZSurvivorToolkit
local Preparation = require 'PZSurvivorToolkit/ActionQueueToolPreparation'
local Wear = require 'PZSurvivorToolkit/ActionQueueToolWear'
local Cleaning = require 'PZSurvivorToolkit/ActionQueueCleaning'
local ref, same, inRoot = Preparation.optionalReference, Preparation.sameSelection, Preparation.inRoot
local hand, revision = Preparation.hand, Preparation.handRevision
local captureWear, observeWear = Wear.capture, Wear.observed
local cleaning = Cleaning.applies
local Gear = {}

local function register(episode, member, handle)
    if not handle then return end
    member.handle = handle
    episode.equipment[#episode.equipment + 1] = member
    episode.handles[#episode.handles + 1] = handle
end

-- The generic pending-equip projection intentionally excludes drainables.
-- The exact stock scrap torch has no activation, clothing, attachment or heavy
-- hand effects; only its native body owns fuel use. Read previous ordinary
-- grips through the existing helper without widening generic edit permission.
local function ordinaryTorch(episode,item)
    return item:getFullType()=='Base.BlowTorch' and getClassSimpleName(item)=='DrainableComboItem'
        and item:getContainer()==episode.root and item:getAttachedSlot()==-1
        and item:isRequiresEquippedBothHands()==false and item:isForceDropHeavyItem()==false
        and item:canBeActivated()==false and item:getWorldItem()==nil and item:getIsCraftingConsumed()==false
        and item:hasTag(ItemTag.REPLACE_PRIMARY)==false and item:hasTag(ItemTag.WEARABLE)==false
        and episode.actor:isEquippedClothing(item)==false
end

local function allowsTwoHands(episode, workTool)
    local mode = episode.mode
    return cleaning(episode) or mode == 'scythe' or mode == 'tree' or mode == 'ground'
        or mode == 'farming' or mode == 'vehiclePart' or workTool == true
        or mode == 'firearm' and episode.target.twoHands == true
end

-- These producers may displace the opposite hand even on a primary-only equip.
local function tracksBothGrips(mode, workTool)
    return workTool or mode == 'weaponUpgrade' or mode == 'firearm' or mode == 'tire' or mode == 'vehiclePart'
end

local function previousHands(episode, actor, item, twoHands, workTool)
    local mode = episode.mode
    if tracksBothGrips(mode, workTool) or mode == 'farming' then
        return Toolkit.ActionQueueEquip.restorationHands(actor)
            or Toolkit.ActionQueueRestoration.passiveHands(actor, episode.root)
    end
    if ordinaryTorch(episode, item) then return Toolkit.ActionQueueEquip.restorationHands(actor) end
    if cleaning(episode) then
        return Toolkit.ActionQueueEquip.restorationHands(actor, item, twoHands, nil, nil, inRoot(episode.root, episode.cleanTool))
    end
    if mode == 'ground' then
        return Toolkit.ActionQueueEquip.restorationHands(actor, item, twoHands, nil, nil, nil, episode.groundBag.item)
    end
    if mode == 'scythe' then return Toolkit.ActionQueueEquip.restorationHands(actor, item, twoHands, nil, true) end
    return Toolkit.ActionQueueEquip.restorationHands(actor, item, false)
end

local function captureGrip(episode, member, actor, item, workTool)
    if episode.clientTool and episode.clientTool.equip then
        -- These menus put away the tool without restoring a displaced grip.
        if actor:isEquipped(item) then return end
        member.revision = revision(actor, member.primary, false)
        if member.revision ~= nil then return {item=member.item} end
        return
    end
    local before = previousHands(episode, actor, item, member.twoHands, workTool)
    if not before then return end
    local previous, opposite = before.secondary, before.primary
    if member.primary then previous, opposite = before.primary, before.secondary end
    local mode = episode.mode
    local skipHeld = cleaning(episode) or mode == 'refuel'
    if skipHeld and previous and previous.item == item
        and (not member.twoHands or opposite and opposite.item == item) then return end

    local maySwitchHands = skipHeld or mode == 'scythe' or mode == 'tree' or mode == 'ashes'
        or mode == 'ground' or mode == 'farming'
    if member.twoHands or (maySwitchHands and opposite and opposite.item == item)
        or (member.primary and tracksBothGrips(mode, workTool)) then
        member.beforeOther = ref(opposite and opposite.item)
        member.otherRevision = revision(actor, not member.primary, false)
    end
    local binding = episode.target.binding
    if binding and binding.captureWorn and actor:isEquippedClothing(item) then
        member.wornSlot = binding.captureWorn(member.action, episode.target, item)
        if not member.wornSlot then return end
    end
    member.before = ref(previous and previous.item)
    member.shared = before.primary and before.secondary and before.primary.item == before.secondary.item or false
    member.revision = revision(actor, member.primary, member.shared)
    if member.revision == nil then return end
    return {hands=before}
end

local function observedGrip(member, actor, item)
    if hand(actor, member.primary) ~= item or member.twoHands and hand(actor, not member.primary) ~= item
        or member.wornSlot and actor:getWornItem(member.wornSlot) ~= nil then return false end
    member.afterOther = ref(hand(actor, not member.primary))
    member.prepared = true
    return true
end

-- Native complete rejects a redundant Equip or Wear. An earlier queued action
-- may still change the outfit or grip, so decide again at this action's turn.
local function deferSatisfied(episode, member, actor, workTool, native)
    local action, saved, mode = member.action, member.item, episode.mode
    local wear = member.kind == 'ISWearClothing'
    if wear then
        if not (episode.clientTool and episode.clientTool.paid) then return end
    elseif member.kind ~= 'ISEquipWeaponAction' or not (workTool or cleaning(episode)
        or mode == 'refuel' or mode == 'scythe' or mode == 'weaponUpgrade' or mode == 'vehiclePart') then
        return
    end
    local function satisfied(item)
        if wear then return actor:getWornItems():contains(item) end
        return hand(actor, member.primary) == item and (hand(actor, not member.primary) == item) == member.twoHands
    end
    if not satisfied(action.item) or action.item:getContainer() ~= episode.root then return end
    local check = Toolkit.ActionQueueOperations.command(actor, function()
        action.ignoreAction = false
        local canonical = inRoot(episode.root, saved)
        if not canonical or not satisfied(canonical) or not native(action, episode) then
            ISTimedActionQueue.add(action)
        end
    end, {})
    Toolkit.ActionQueueOperations.adopt(check, action.toolkitQueueOperation)
    if wear then episode.seen[check] = true end
    ISTimedActionQueue.add(check)
    action.ignoreAction = true
end

-- Keep the producer's guards private. The actor, kind and settlement service
-- come from the original enqueue, before a menu callback can reenter it.
function Gear.new(checks)
    local live, native = checks.live, checks.native

    local function observe(episode, action, actor, kind, settlement)
        local saved = ref(action.item)
        local workTool = episode.clientTool and episode.clientTool.workTool
        local member = {action=action, item=saved, primary=action.primary == true, kind=kind,
            twoHands=allowsTwoHands(episode, workTool) and action.twoHands == true}
        checks.mark(action, episode)
        local function guard(value)
            return value == action and live(episode) and native(value, episode) and same(value.item, saved)
                and (kind ~= 'ISEquipWeaponAction' or value.primary == member.primary
                    and (value.twoHands == true) == member.twoHands and not value.fromHotbar)
        end
        local function capture()
            local item = inRoot(episode.root, saved)
            if not item then return end
            if kind == 'ISWearClothing' then return captureWear(episode, member, item) end
            return captureGrip(episode, member, actor, item, workTool)
        end
        local function observed()
            local item = inRoot(episode.root, saved)
            if not item or not live(episode) then return false end
            if kind == 'ISWearClothing' then return observeWear(episode, member, item) end
            return observedGrip(member, actor, item)
        end
        settlement.rememberPreparation(action, Toolkit.ActionQueueDefinitions.inspect)
        local handle = settlement.observePreparation(action, {guard=guard, capture=capture, observed=observed})
        register(episode, member, handle)
        deferSatisfied(episode, member, actor, workTool, native)
    end

    -- Grooming removes existing headwear. Only an observed transition out
    -- of the original slot can earn a later return to that slot.
    local function observeRemoval(episode, action)
        local settlement, clothing = Toolkit.ActionQueueSettlement, Toolkit.ActionQueueClothing
        local actor, saved = episode.actor, ref(action.item)
        local slot = episode.target.binding.removalSlot(action, episode.target)
        if not slot or not saved then return end
        episode.current = action
        if not Toolkit.Settings.actionQueue() and not settlement.beginIndependentRestoration(episode, action) then return end
        local function guard(value)
            return value == action and not value.fromHotbar and live(episode) and native(value, episode) and same(value.item, saved)
        end
        local handle = settlement.observePreparation(action, {
            guard = guard,
            capture = function()
                local at, item = clothing.ordinaryClothing(action, true)
                if at ~= slot or actor:getPrimaryHandItem() == item or actor:getSecondaryHandItem() == item then return end
                local safe, wornItem = clothing.clothingWornState(action, slot)
                if safe and wornItem == item and item == inRoot(episode.root, saved) then return {} end
            end,
            observed = function()
                local item = inRoot(episode.root, saved)
                return item ~= nil and not actor:getWornItems():contains(item) and actor:getWornItem(slot) == nil
            end,
        })
        if handle then register(episode, {action=action, item=saved, kind=action.Type, wornSlot=slot}, handle) end
    end

    return {observe=observe, observeRemoval=observeRemoval}
end

return Gear
