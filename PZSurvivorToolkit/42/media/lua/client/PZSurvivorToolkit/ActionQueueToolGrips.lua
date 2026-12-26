-- Restore hand effects of a borrowed tool. WorldScrap verifies the original
-- preparation and owns each cleanup action and any subsequent bag return.
local Toolkit = PZSurvivorToolkit
local Preparation = require 'PZSurvivorToolkit/ActionQueueToolPreparation'
local hand, revision = Preparation.hand, Preparation.handRevision
local ref, same, inRoot = Preparation.optionalReference, Preparation.sameSelection, Preparation.inRoot
local otherHandConflict = Preparation.otherHandConflict
local Grips = {}

local function singleHandItem(episode, primary, saved)
    local item = inRoot(episode.root, saved)
    if item and not otherHandConflict(episode.actor, primary, saved, item) then return item end
end

-- A pending choice can block an old grip without requesting this tool.
-- Return the first applicable release or direct equip separately so we can
-- yield to a native unequip and avoid releasing a tool twice.
local function laterChoice(episode, member, native, skip)
    local found, release = false, nil
    for _, action in ipairs(episode.queue.queue) do
        -- A key press during a reload queues a separate action on the held
        -- gun without an Equip row. Keep its grip, never adopt its outcome.
        if episode.mode == 'firearm' and episode.target.body == 'ISReloadWeaponAction'
            and action ~= skip and action.character == episode.actor and action.toolkitQueueOperation ~= episode.token
            and (action.Type == 'ISRackFirearm' or action.Type == 'ISChamberRound')
            and Preparation.referencesExactItem(action.gun, member.item) then return action.gun end
        if action ~= skip and action ~= member.action and action.toolkitQueueOperation ~= episode.token
            and native(action, episode) then
            if action.Type == 'ISEquipWeaponAction' then
                -- An explicit grip still needs the borrowed tool at root even
                -- if a second pending selection will replace it afterwards.
                if same(action.item, member.item) then return action.item, not found and action or release end
                if action.twoHands or (action.primary == true) == member.primary or member.shared then
                    found = action.item
                end
            elseif action.Type == 'ISUnequipAction' and same(action.item, member.item) then
                found, release = true, release or action
            end
        end
    end
    return found, release
end
Grips.laterChoice = laterChoice

-- A consumed input can clear a temporary grip. Require the proven equip and
-- the exact paid native outcome before occupying that slot.
local function restoreSpent(episode, member, parent, cleanup)
    local actor, root = episode.actor, episode.root
    if not episode.paid or not member.prepared or member.shared or member.twoHands or not member.before
        or actor:getInventory():getItemWithIDRecursiv(member.item.id) then return end
    local spent = episode.paidSnapshot.spent
    -- Native inventory replacement can rewrite the Lua item references
    -- inside queued actions, including their restoration metadata.
    if episode.mode ~= 'farming' and (not spent or member.item.id ~= spent.id or member.item.kind ~= spent.kind
        or not isClient() and not same(member.item.item, spent)) then return end
    local current = hand(actor, member.primary)
    local replacement = episode.paidSnapshot.replacement
    if current and (current ~= replacement or current:getContainer() ~= root
        or root:getItemById(current:getID()) ~= current) then return end
    local previous = inRoot(root, member.before)
    if not previous then return end
    local equip = ISEquipWeaponAction:new(actor, previous, 50, member.primary, false)
    local function guard()
        return cleanup.live(episode) and episode.paid and hand(actor, member.primary) == current
            and (not current or current:getContainer() == root and root:getItemById(current:getID()) == current)
            and not laterChoice(episode, member, cleanup.native)
            and revision(actor, member.primary, false) == member.revision
            and singleHandItem(episode, member.primary, member.before) == previous
    end
    if guard() then
        cleanup.ownedChild(episode, parent, equip, guard, function() return {} end,
            function() return hand(actor, member.primary) == previous end)
    end
end

local function borrowedLoan(episode, item)
    for _, loan in ipairs(episode.loans) do
        if same(item, loan.item) then return loan end
    end
end

-- Free the borrowed two-hand grip before the player's native equip. Only
-- the slot left unclaimed by that equip can recover its old item.
local function keepTwoHandTool(episode, member, parent, requested, item, cleanup)
    local actor = episode.actor
    local function pending()
        local _, nextEquip = laterChoice(episode, member, cleanup.native)
        return nextEquip == requested and inRoot(episode.root, member.item) == item
    end
    local function borrowedGrip()
        return pending() and same(hand(actor, true), member.item) and same(hand(actor, false), member.item)
    end
    if not borrowedGrip() then return end
    local release = ISUnequipAction:new(actor, item, 50)
    local effect = cleanup.ownedChild(episode, parent, release, borrowedGrip, function() return {item=item} end,
        function() return not same(hand(actor, true), member.item) and not same(hand(actor, false), member.item) end)
    if not effect then return end
    local loan = borrowedLoan(episode, item)
    if loan then loan.keepFor = member end
    if requested.twoHands or member.shared then return end

    local primary = not requested.primary
    local saved, stamp = member.beforeOther, member.otherRevision
    if primary == member.primary then saved, stamp = member.before, member.revision end
    if stamp == nil or not saved or same(item, saved) then return end
    local other = {primary=primary, item=saved, action=member.action}
    local function available()
        return pending() and Toolkit.ActionQueueSettlement.earned(effect) and not hand(actor, primary)
            and revision(actor, primary, false) == stamp and not laterChoice(episode, other, cleanup.native, requested)
            and singleHandItem(episode, primary, saved)
    end
    cleanup.follow(episode, parent, function(resume)
        local prior = available()
        if not prior then return end
        local equip = ISEquipWeaponAction:new(actor, prior, 50, primary, false)
        cleanup.ownedChild(episode, resume, equip, function() return available() == prior end,
            function() return {item=prior} end, function() return same(hand(actor, primary), saved) end)
    end)
end

-- B42 rejects an already-satisfied equip and then drops the rest of the
-- queue. Release only our exact temporary grip for that pending request.
local function releaseForEquip(episode, member, parent, requested, item, cleanup)
    local actor = episode.actor
    if (requested.primary == true) ~= member.primary or requested.twoHands
        or same(hand(actor, not member.primary), member.item) then return end
    local function requestedGrip()
        local _, pending = laterChoice(episode, member, cleanup.native)
        return pending == requested and (requested.primary == true) == member.primary and not requested.twoHands
            and hand(actor, member.primary) == inRoot(episode.root, member.item)
            and not same(hand(actor, not member.primary), member.item)
    end
    local release = ISUnequipAction:new(actor, item, 50)
    if cleanup.ownedChild(episode, parent, release, requestedGrip, function() return {item=item} end,
        function() return not actor:isEquipped(item) end) then
        local loan = borrowedLoan(episode, item)
        if loan then loan.keepFor = member end
    end
end

-- A two-hand equip can displace two unrelated items. A single-hand equip
-- can also move its incoming item from the opposite hand. Check that hand
-- after the first cleanup and again when the native equip is admitted.
local function restoreOtherHand(episode, member, parent, item, effect, paidHostGrip, cleanup)
    local actor, primary = episode.actor, not member.primary
    local settlement = Toolkit.ActionQueueSettlement
    local function previousOtherHand()
        if not member.beforeOther or member.shared or member.otherRevision == nil then return end
        local choice = {primary=primary, item=member.item, action=member.action}
        if hand(actor, primary) or revision(actor, primary, false) ~= member.otherRevision
            or laterChoice(episode, choice, cleanup.native) then return end
        return singleHandItem(episode, primary, member.beforeOther)
    end
    cleanup.follow(episode, parent, function(nextGrip)
        local previous = previousOtherHand()
        if not previous then return end
        local function stillAvailable()
            local canonical = inRoot(episode.root, member.item)
            return cleanup.live(episode) and settlement.earned(effect) and (canonical == item or paidHostGrip and canonical)
                and previousOtherHand() == previous
                and (member.twoHands or same(hand(actor, member.primary), member.before))
        end
        if not stillAvailable() then return end
        local equip = ISEquipWeaponAction:new(actor, previous, 50, primary, false)
        cleanup.ownedChild(episode, nextGrip, equip, stillAvailable,
            function() return {previous=ref(hand(actor, primary))} end,
            function() return hand(actor, primary) == previous end)
    end)
end

function Grips.restore(episode, member, parent, item, cleanup)
    if not item then return restoreSpent(episode, member, parent, cleanup) end
    local actor = episode.actor
    local workTool = episode.clientTool and episode.clientTool.workTool
    local proxyMode = workTool or episode.mode == 'firearm' or episode.mode == 'tire' or episode.mode == 'vehiclePart'
    local paidHostGrip = isClient() and proxyMode and episode.paid
    local current = hand(actor, member.primary)
    -- Native magazine and chamber packets can replace the equipped proxy or
    -- clear the temporary grip. Only an earned equip and a paid rack allow an
    -- empty slot to re-enter restoration. Explicit later choices still win.
    local cleared = paidHostGrip and current == nil and episode.nativeChild ~= nil and not member.shared
    local function gripMatches(canonical)
        local held = hand(actor, member.primary)
        return canonical and (held == canonical or paidHostGrip and same(held, member.item) or cleared and not held)
    end
    if not member.prepared or not gripMatches(item) then return end
    local releaseOnly = episode.clientTool and episode.clientTool.equip
    if releaseOnly and episode.clientTool.paid and not borrowedLoan(episode, item) then return end

    local choice, requested = laterChoice(episode, member, cleanup.native)
    -- Move To queues its own native unequip while the tool is held. An
    -- earlier automatic release would make that row invalid in SP.
    if requested and requested.Type == 'ISUnequipAction' then return end
    if same(choice, member.item) then
        if workTool and member.twoHands and requested then
            keepTwoHandTool(episode, member, parent, requested, item, cleanup)
        elseif (proxyMode or releaseOnly) and requested then
            releaseForEquip(episode, member, parent, requested, item, cleanup)
        end
        return
    end

    if releaseOnly and not choice and revision(actor, member.primary, false) ~= member.revision then return end
    local restorePrevious = not releaseOnly and not choice
        and revision(actor, member.primary, member.shared) == member.revision
    local previous = restorePrevious and inRoot(episode.root, member.before)
    if (member.before and restorePrevious or cleared) and not previous then return end
    if member.shared and not restorePrevious then return end
    -- Restoring a shared grip and releasing just the extra grip of an
    -- originally held tool both require the other hand to be untouched.
    local needsBoth = member.shared or member.twoHands and same(item, member.before)
    local function compatibleGrip()
        if needsBoth then return same(hand(actor, not member.primary), member.afterOther) end
        return not otherHandConflict(actor, member.primary, member.before, previous)
    end
    if previous and not compatibleGrip() then
        if needsBoth or cleared then return end
        restorePrevious, previous = false, nil
    end
    local action = previous and ISEquipWeaponAction:new(actor, previous, 50, member.primary, member.shared)
        or ISUnequipAction:new(actor, item, 50)
    local function guard(value)
        if value ~= action or not cleanup.live(episode) or not cleanup.native(value, episode)
            or not gripMatches(inRoot(episode.root, member.item)) then return false end
        if previous then
            return inRoot(episode.root, member.before) == previous and value.item == previous
                and not laterChoice(episode, member, cleanup.native)
                and revision(actor, member.primary, member.shared) == member.revision and compatibleGrip()
        end
        if value.item ~= inRoot(episode.root, member.item) or actor:getWornItems():contains(value.item)
            or not member.twoHands and same(hand(actor, not member.primary), member.item) then return false end
        local pending, request = laterChoice(episode, member, cleanup.native)
        return not (request and request.Type == 'ISUnequipAction')
            and not same(pending, member.item) and (not releaseOnly or pending ~= false
            or revision(actor, member.primary, false) == member.revision)
    end
    local function captureGrip()
        local before = ref(hand(actor, member.primary))
        if paidHostGrip then return {previous=before} end
        return before
    end
    local effect = cleanup.equipmentReturn(episode, member, parent, action, guard, captureGrip,
        function() return same(hand(actor, member.primary), previous and member.before or false)
            and (not member.shared or same(hand(actor, not member.primary), member.before)) end)
    if member.beforeOther and not member.shared and effect and (member.twoHands or restorePrevious) then
        restoreOtherHand(episode, member, parent, item, effect, paidHostGrip, cleanup)
    end
    return effect
end

return Grips
