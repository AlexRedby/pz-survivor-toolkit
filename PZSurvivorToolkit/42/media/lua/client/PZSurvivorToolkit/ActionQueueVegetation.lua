-- Chopping and bush removal choose equipment from the live inventory.
-- The mowing cursor already owns its tool and radius when it is clicked.
local Proof = require 'PZSurvivorToolkit/SourceProof'
local Preparation = require 'PZSurvivorToolkit/ActionQueueToolPreparation'
local ref, same, matches = Preparation.optionalReference, Preparation.sameSelection, Preparation.matches
local Plants = {}
local cuts = {}
local scythe

function Plants.treePreparation(action, episode)
    local item, kind = action.item, action.Type
    if not item or not item:hasTag(ItemTag.CHOP_TREE) or episode.axe and episode.axe.item ~= item
        or kind == 'ISWearClothing'
        or kind == 'ISEquipWeaponAction' and (not action.primary or action.fromHotbar or action.alwaysTurnOn) then return end
    episode.axe = ref(item)
    return 'gear'
end

function Plants.selectHeldAxe(episode)
    if not episode.axe then episode.axe = ref(episode.actor:getPrimaryHandItem()) end
end

function Plants.scythePreparation(action, episode)
    if action.item ~= episode.target.tool.item then return end
    if action.Type == 'ISInventoryTransferAction' then return 'gear' end
    if action.Type == 'ISEquipWeaponAction' and action.primary and not action.fromHotbar and not action.alwaysTurnOn then
        return 'gear'
    end
end

local function originalMethods(action, class, methods)
    if getmetatable(action) ~= class or action.onStartFunc or action.onCompleteFunc or action.onCancelFunc then return false end
    for _, key in ipairs(methods) do
        if action[key] ~= class[key] then return false end
    end
    return true
end

function Plants.matchesScythe(action, episode)
    local target = episode.target
    return episode.mode == 'scythe' and action.character == episode.actor and action.sq == target.square
        and action.radius == target.radius and matches(action.item, target.tool)
        and originalMethods(action, ISScything, target.binding.methods) and target.binding.current()
end

function Plants.matchesCut(action, episode)
    local target, binding = episode.target, episode.target.binding
    if not binding or cuts[action.Type] ~= binding or action.character ~= episode.actor or not binding.current()
        or not originalMethods(action, binding.class, binding.methods) then return false end
    if action.Type == 'ISChopTreeAction' then return action.tree == target.object end
    return action.square == target.square and action.wallVine == target.wallVine
end

local function usedSelectedAxe(episode, body)
    return episode.axe and body.tree == episode.target.object and same(body.axe, episode.axe)
end
Plants.usedSelectedAxe = usedSelectedAxe

-- Damage is paid per swing. Stock complete() can return true on a standing
-- tree. On Host, removal only preserves the wait for the terminal receipt,
-- even when the last hit also broke the axe or exhausted the character.
function Plants.treeFelled(action, episode)
    return usedSelectedAxe(episode, action) and action.tree:getObjectIndex() == -1
end

function Plants.bushRemoved(action, episode)
    if action.weapon and action.weapon:getCondition() <= 0 then return false end
    if episode.target.wallVine then return not action:getWallVineObject(action.square) end
    return not action:getBushObject(action.square)
end

-- The approach dispatcher needs only the wrapper's identity. If the equip
-- binding changes, the wrapper still delegates to this native create.
function Plants.nativeScytheCreate(callback)
    if scythe and callback == scythe.wrapper and ISScytheGrassCursor == scythe.cursor
        and ISScytheGrassCursor.create == callback then return scythe.callback end
end

local function installScythe(available, dispatch)
    local cursor, body = ISScytheGrassCursor, ISScything
    if scythe or not cursor or not body then return end
    local callback = cursor.create
    if not Proof.closure(callback, 'ISScytheGrassCursor.lua')
        or not Proof.matches('media/lua/server/Animal/ISScytheGrassCursor.lua', 317150730, nil, true)
        or not Proof.matches('media/lua/shared/TimedActions/ISScything.lua', 3610638422, nil, true) then return end
    local methods = {'new','isValid','update','start','stop','stopSound','perform','complete','getDuration','getGrass'}
    for _, key in ipairs(methods) do if not Proof.closure(body[key], 'ISScything.lua') then return end end
    local function create(self, x, y, z, ...)
        local actor, item = self.character, self.scythe
        if getmetatable(self) ~= cursor or not available(actor) or not item
            or not item:hasTag(ItemTag.SCYTHE) or not scythe.current()
            or type(self.radius) ~= 'number' or self.radius % 1 ~= 0 or self.radius < 1 or self.radius > 3 then
            return callback(self, x, y, z, ...)
        end
        local square = getSquare(x, y, z)
        local target = {object=square, square=square, radius=self.radius, tool=ref(item), binding=scythe}
        return dispatch(actor, target, callback, self, x, y, z, ...)
    end
    cursor.create = create
    local current = Proof.captureBindings({{owner=_G,keys={'ISScytheGrassCursor','ISScything','getSquare'}},
        {owner=cursor,keys={'create'}}, {owner=body,keys=methods},
        {owner=ISInventoryPaneContextMenu,keys={'equipWeapon','transferIfNeeded'}}})
    if not current then cursor.create = callback; return end
    scythe = {cursor=cursor, wrapper=create, callback=callback, current=current, methods=methods}
end

local function treeTarget(tree)
    return {object=tree, square=tree:getSquare()}
end

local function selectedTree(target)
    return function()
        return target.object:getObjectIndex() >= 0 and target.object:getSquare() == target.square
            and target.square:getTree() == target.object
    end
end

local treeCut = {
    mode='tree', operation='chopTree', menuKey='doChopTree', className='ISChopTreeAction', checksum=861735673,
    methods={'new','isValid','waitToStart','update','start','stop','serverStart','animEvent','perform',
        'complete','useEndurance','getDuration'},
    targetFor=treeTarget, deferredCheck=selectedTree,
}

local function bushCut(class)
    local getVine, getBush = class.getWallVineObject, class.getBushObject
    local function targetFor(square, vine)
        if vine ~= nil and type(vine) ~= 'boolean' then return end
        local selector = vine and getVine or getBush
        return {object=selector(class, square), square=square, wallVine=vine}
    end
    -- A wall survives cutting and the engine may reuse a sprite instance.
    -- Check the parent sprite as well as the attachment on both levels.
    local function vineAt(square)
        local wall, index = getVine(class, square)
        if wall then
            local sprite = wall:getAttachedAnimSprite():get(index)
            return wall, sprite, sprite:getParentSprite()
        end
    end
    local function sameVine(square, wall, sprite, parent)
        local current, attachment, graphic = vineAt(square)
        return current == wall and attachment == sprite and graphic == parent
    end
    local function deferredCheck(target)
        local square = target.square
        if not target.wallVine then return function() return getBush(class, square) == target.object end end
        local function above() return getCell():getGridSquare(square:getX(), square:getY(), square:getZ() + 1) end
        local wall, sprite, parent = vineAt(square)
        local upper, upperSprite, upperParent = vineAt(above())
        return function()
            return sameVine(square, wall, sprite, parent) and sameVine(above(), upper, upperSprite, upperParent)
        end
    end
    return {
        mode='bush', operation='cutBush', menuKey='doRemovePlant', className='ISRemoveBush', checksum=1290504849,
        methods={'new','isValid','waitToStart','update','start','stop','serverStart','animEvent','getBushObject',
            'getWallVineObject','perform','complete','useEndurance','getDuration'},
        targetFor=targetFor, deferredCheck=deferredCheck,
    }
end

local function installCut(spec, matchesWorldMenu, available, dispatch)
    local name, key = spec.className, spec.menuKey
    local menu, class = ISWorldObjectContextMenu, _G[name]
    if cuts[name] or not menu or not class then return end
    local callback, file = menu[key], name..'.lua'
    if not Proof.closure(callback, 'ISWorldObjectContextMenu.lua')
        or not matchesWorldMenu()
        or not Proof.matches('media/lua/shared/TimedActions/'..file, spec.checksum, nil, true)
        or not Proof.closure(menu.equip, 'ISWorldObjectContextMenu.lua') then return end
    for _, method in ipairs(spec.methods) do if not Proof.closure(class[method], file) then return end end
    local binding = {callback=callback, class=class, methods=spec.methods}
    local function selectCut(actor, object, variant, ...)
        if not object or not available(actor) or not binding.current() then return callback(actor, object, variant, ...) end
        local target = spec.targetFor(object, variant)
        if not target then return callback(actor, object, variant, ...) end
        target.binding = binding
        return dispatch(actor, target, callback, spec, object, variant, ...)
    end
    menu[key] = selectCut
    binding.current = Proof.captureBindings({{owner=_G,keys={name,'ISWorldObjectContextMenu'}},
        {owner=menu,keys={key,'equip','transferIfNeeded'}}, {owner=class,keys=spec.methods}})
    if not binding.current then menu[key] = callback; return end
    cuts[name] = binding
end

function Plants.install(matchesWorldMenu, available, dispatchCut, dispatchScythe)
    installScythe(available, dispatchScythe)
    if ISRemoveBush and not cuts.ISRemoveBush then
        installCut(bushCut(ISRemoveBush), matchesWorldMenu, available, dispatchCut)
    end
    installCut(treeCut, matchesWorldMenu, available, dispatchCut)
end

return Plants
