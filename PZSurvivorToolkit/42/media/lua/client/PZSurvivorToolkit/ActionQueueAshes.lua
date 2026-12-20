-- The menu passes a square to walkAdj, but the action removes a specific
-- object. Keep that object through the approach and the native tool pickup.
local Proof = require 'PZSurvivorToolkit/SourceProof'
local Preparation = require 'PZSurvivorToolkit/ActionQueueToolPreparation'
local ref, same, inRoot = Preparation.reference, Preparation.sameSelection, Preparation.inRoot
local Ashes = {}
local installed

local function usableTool(item)
    return item and item:hasTag(ItemTag.CLEAR_ASHES) and not item:isBroken()
end

local function selected(target)
    local square = target.square
    return target.object:getSquare() == square and target.object:getObjectIndex() >= 0
        and getCell():getGridSquare(square:getX(), square:getY(), square:getZ()) == square
end

function Ashes.approachObject(episode, actor, square, live)
    if episode and episode.mode == 'ashes' and episode.actor == actor and episode.target.square == square
        and episode.target.binding == installed and live(episode) then return episode.target.object end
end

function Ashes.preparation(action, episode)
    local item, kind = action.item, action.Type
    if not usableTool(item) or kind == 'ISWearClothing'
        or episode.ashTool and not same(item, episode.ashTool)
        or kind == 'ISEquipWeaponAction' and (not action.primary or action.twoHands or action.fromHotbar or action.alwaysTurnOn) then
        return
    end
    episode.ashTool = ref(item)
    return 'gear'
end

function Ashes.selectHeldTool(episode)
    if episode.ashTool then return end
    local item = episode.actor:getPrimaryHandItem()
    if usableTool(item) then episode.ashTool = ref(item) end
end

function Ashes.matchesBody(action, episode)
    local binding = episode.target.binding
    if episode.mode ~= 'ashes' or not binding or binding ~= installed or not binding.current()
        or action.character ~= episode.actor or action.ashes ~= episode.target.object or action.weapon ~= nil
        or getmetatable(action) ~= binding.class
        or action.onStartFunc or action.onCompleteFunc or action.onCancelFunc then return false end
    for _, key in ipairs(binding.methods) do
        if action[key] ~= binding.class[key] then return false end
    end
    return true
end

-- ISClearAshes does not set weapon. Its own isValid cannot detect a lost
-- tool or a replaced pile after the character has walked to the square.
function Ashes.admit(_, episode)
    local tool = inRoot(episode.root, episode.ashTool)
    return selected(episode.target) and tool and episode.actor:getPrimaryHandItem() == tool and usableTool(tool)
end

function Ashes.completed(action, episode)
    return action == episode.body and action.ashes == episode.target.object
        and not episode.target.square:getObjects():contains(episode.target.object)
end

function Ashes.deferredCheck(episode, owned, enabled)
    local actor, target = episode.actor, episode.target
    return function()
        if not owned(episode) or not selected(target) then return false end
        -- After opt-out the original click still uses the stock producer.
        -- Its menu tool check must hold without the optional restoration.
        return enabled(actor) or usableTool(actor:getPrimaryHandItem())
            or actor:getInventory():getFirstEvalRecurse(usableTool) ~= nil
    end
end

function Ashes.install(matchesWorldMenu, available, dispatch)
    local menu, class = ISWorldObjectContextMenu, ISClearAshes
    if installed or not menu or not class then return end
    local callback = menu.onClearAshes
    if not Proof.closure(callback, 'ISWorldObjectContextMenu.lua')
        or not Proof.closure(menu.equip, 'ISWorldObjectContextMenu.lua')
        or not matchesWorldMenu()
        or not Proof.matches('media/lua/shared/TimedActions/ISClearAshes.lua', 2904558265, nil, true) then return end
    local methods = {'new','isValid','waitToStart','update','start','stop','perform','complete','getDuration'}
    for _, name in ipairs(methods) do if not Proof.closure(class[name], 'ISClearAshes.lua') then return end end
    local binding = {callback=callback, class=class, methods=methods}
    local function selectAshes(worldobjects, player, ashes, ...)
        local actor = getSpecificPlayer(player)
        if not ashes or not available(actor) or not binding.current() then
            return callback(worldobjects, player, ashes, ...)
        end
        local target = {object=ashes, square=ashes:getSquare(), binding=binding}
        if not target.square or not selected(target) then return end
        return dispatch(actor, target, callback, worldobjects, player, ashes, ...)
    end
    menu.onClearAshes = selectAshes
    binding.current = Proof.captureBindings({{owner=_G,keys={'ISClearAshes','ISWorldObjectContextMenu','ItemTag','getCell'}},
        {owner=menu,keys={'onClearAshes','equip','transferIfNeeded'}}, {owner=class,keys=methods}})
    if not binding.current then menu.onClearAshes = callback; return end
    installed = binding
end

return Ashes
