-- Clothing effects of tool use. WorldScrap authenticates the native actions
-- and owns the cleanup commands, effect receipts and returns to storage.
local Toolkit = PZSurvivorToolkit
local Preparation = require 'PZSurvivorToolkit/ActionQueueToolPreparation'
local ref, same, inRoot = Preparation.optionalReference, Preparation.sameSelection, Preparation.inRoot
local Wear = {}

-- A temporary item such as a welding mask can displace other clothing.
-- Capture both outfits at the actual native wear, after earlier queue edits.
local function outfit(actor)
    local result, list = {}, actor:getWornItems()
    for index = 0, list:size() - 1 do
        local entry = list:get(index)
        result[entry:getLocation()] = ref(entry:getItem())
    end
    return result
end

function Wear.capture(episode, member, item)
    if item:getFullType() ~= 'Base.WeldingMask'
        and not (episode.clientTool and episode.clientTool.paid and item:IsClothing())
        or episode.actor:isEquipped(item) or Preparation.wornReplica(episode, item, member.item) then return end
    member.before = outfit(episode.actor)
    return {worn=member.before}
end

function Wear.observed(episode, member, item)
    if not episode.actor:getWornItems():contains(item) then return false end
    member.after = outfit(episode.actor)
    return true
end

local function sameOutfit(actor, snapshot)
    local current = outfit(actor)
    for slot, saved in pairs(snapshot) do
        if not same(current[slot] and current[slot].item, saved) then return false end
    end
    for slot in pairs(current) do
        if not snapshot[slot] then return false end
    end
    return true
end

-- Preserve a later native request for the temporary item or for clothing
-- in any slot occupied before or after it was worn.
local function laterWearChoice(episode, member, native)
    for _, action in ipairs(episode.queue.queue) do
        if (action.Type == 'ISWearClothing' or action.Type == 'ISUnequipAction')
            and action ~= member.action and action.toolkitQueueOperation ~= episode.token and native(action, episode) then
            local item = action.item
            if item and (same(item, member.item) or item:IsClothing()
                and (member.before[item:getBodyLocation()] or member.after[item:getBodyLocation()])) then
                return true
            end
        end
    end
    return false
end

-- A queued Wear can displace an item in another slot. A direct request
-- for the saved item takes priority regardless of the destination.
local itemChoices = {
    ISEquipWeaponAction=true, ISUnequipAction=true, ISWearClothing=true,
    ISInventoryTransferAction=true, ISDropWorldItemAction=true, ISAttachItemHotbar=true,
}

local function slotConflict(episode, slot, saved)
    local group = episode.actor:getBodyLocationGroup()
    for _, pending in ipairs(episode.queue.queue) do
        if pending.toolkitQueueOperation ~= episode.token then
            local item = pending.item
            if item and instanceof(item, 'InventoryItem') then
                if itemChoices[pending.Type] and same(item, saved) then return true end
                if pending.Type == 'ISWearClothing' then
                    local location = item:canBeEquipped()
                    if (not location or location == '') and item:IsClothing() then location = item:getBodyLocation() end
                    if not location or location == '' or location == slot or not group:getLocation(location)
                        or group:isExclusive(slot, location) ~= false then return true end
                end
            end
        end
    end
    return false
end

local function restoreDisplaced(episode, member, parent, slot, saved, cleanup)
    local actor = episode.actor
    local previous = inRoot(episode.root, saved)
    if not previous or actor:getWornItem(slot) then return end
    local wear = ISWearClothing:new(actor, previous, 50)
    local function canWear(value)
        return value == wear and cleanup.live(episode) and cleanup.native(value, episode)
            and value.item == inRoot(episode.root, saved) and not actor:getWornItem(slot)
            and Toolkit.ActionQueueClothing.clothingWornState(value, slot)
            and not slotConflict(episode, slot, saved)
            and not laterWearChoice(episode, member, cleanup.native)
    end
    if not canWear(wear) then return end
    cleanup.ownedChild(episode, parent, wear, canWear, function() return outfit(actor) end,
        function() return same(actor:getWornItem(slot), saved) end)
end

function Wear.removeTemporary(episode, member, parent, item, cleanup)
    local actor, settlement = episode.actor, Toolkit.ActionQueueSettlement
    if not member.after or laterWearChoice(episode, member, cleanup.native)
        or not sameOutfit(actor, member.after) then return end
    local action = ISUnequipAction:new(actor, item, 50)
    local function canRemove(value)
        return value == action and cleanup.live(episode) and cleanup.native(value, episode)
            and value.item == inRoot(episode.root, member.item) and sameOutfit(actor, member.after)
            and not laterWearChoice(episode, member, cleanup.native)
    end
    local effect = cleanup.equipmentReturn(episode, member, parent, action, canRemove,
        function() return outfit(actor) end, function() return not actor:getWornItems():contains(item) end)
    if not effect then return end
    cleanup.follow(episode, parent, function(continuation)
        if not cleanup.live(episode) or not settlement.earned(effect)
            or laterWearChoice(episode, member, cleanup.native) then return end
        for slot, saved in pairs(member.before) do
            if not same(member.after[slot] and member.after[slot].item, saved) then
                restoreDisplaced(episode, member, continuation, slot, saved, cleanup)
            end
        end
    end)
end

-- Wait for the actual removal or hand release. Recheck the item, original
-- slot and pending actions both when scheduling and when admitting the wear.
function Wear.restoreSlot(episode, member, parent, prerequisite, cleanup)
    local settlement = Toolkit.ActionQueueSettlement
    local actor, slot = episode.actor, member.wornSlot
    local item = inRoot(episode.root, member.item)
    if not item then return end
    cleanup.follow(episode, parent, function(continuation)
        local wear = ISWearClothing:new(actor, item)
        local function available()
            if not cleanup.live(episode) or not settlement.earned(prerequisite)
                or inRoot(episode.root, member.item) ~= item or slotConflict(episode, slot, member.item) then return false end
            if episode.clientTool and episode.clientTool.wornRemoval then
                local clothing = Toolkit.ActionQueueClothing
                local safe = clothing.ordinaryClothing(wear, true) == slot and clothing.clothingWornState(wear, slot)
                return safe and actor:getWornItem(slot) == nil
            end
            return episode.target.binding.mayRestoreWorn(wear, episode.target, item, slot)
        end
        if available() then
            cleanup.ownedChild(episode, continuation, wear, available, function() return {} end,
                function() return actor:getWornItem(slot) == item end)
        end
    end)
end

return Wear
