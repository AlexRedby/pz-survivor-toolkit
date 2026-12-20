-- The cursor owns the clicked terrain. Stock code chooses the sack when
-- this click reaches its queue slot, after earlier fills and returns.
local Toolkit = PZSurvivorToolkit
local Proof = require 'PZSurvivorToolkit/SourceProof'
local Results = require 'PZSurvivorToolkit/GroundSackResults'
local Preparation = require 'PZSurvivorToolkit/ActionQueueToolPreparation'
local ref, same, inRoot = Preparation.reference, Preparation.sameSelection, Preparation.inRoot
local Ground = {}
local installed
local bags = {dirt='Base.Dirtbag', sand='Base.Sandbag', gravel='Base.Gravelbag'}

local function usableTool(item)
    return item and not item:isBroken() and item:hasTag(ItemTag.TAKE_DIRT)
end

local function selected(target)
    local square = target.square
    if target.object:getSquare() ~= square or target.object:getObjectIndex() < 0
        or getWorld():getCell():getGridSquare(square:getX(), square:getY(), square:getZ()) ~= square then return false end
    local kind, object = installed.cursor.GetDirtGravelSand(square)
    return kind == target.groundType and object == target.object
end

local function bagReady(item, fullType)
    if not item then return false end
    if item:hasTag(ItemTag.HOLD_DIRT) then
        return instanceof(item, 'InventoryContainer') and item:getInventory():isEmpty()
    end
    return item:getFullType() == fullType and item:getCurrentUsesFloat() + item:getUseDelta() <= 1
end

function Ground.preparation(action, episode)
    local item, kind = action.item, action.Type
    local tool = usableTool(item)
    if not item or kind == 'ISWearClothing' or not tool and not same(item, episode.groundBag)
        or tool and episode.groundTool and not same(item, episode.groundTool) then return end
    if kind == 'ISEquipWeaponAction' then
        if not tool or not action.primary or not action.twoHands or action.fromHotbar or action.alwaysTurnOn then return end
        episode.groundTwo = action.twoHands == true
    end
    if tool then episode.groundTool = ref(item) end
    return 'gear'
end

function Ground.matchesBody(action, episode)
    local target, binding = episode.target, episode.target.binding
    if episode.mode ~= 'ground' or not binding or binding ~= installed or not binding.current()
        or action.character ~= episode.actor or action.sandTile ~= target.object
        or action.newBag ~= bags[target.groundType] or action.newSprite ~= 'blends_natural_01_64'
        or not same(action.emptyBag, episode.groundBag) or getmetatable(action) ~= binding.class
        or action.onStartFunc or action.onCompleteFunc or action.onCancelFunc then return false end
    for _, key in ipairs(binding.methods) do
        if action[key] ~= binding.class[key] then return false end
    end
    return true
end

-- An already held shovel may produce no pickup or equip action.
function Ground.selectHeldTool(episode)
    if episode.groundTool then return end
    local tool = episode.actor:getPrimaryHandItem()
    if usableTool(tool) then episode.groundTool = ref(tool) end
end

local function heldTool(episode, tool)
    return usableTool(tool) and episode.actor:getPrimaryHandItem() == tool
        and (not episode.groundTwo or episode.actor:getSecondaryHandItem() == tool)
end

-- Stock isValid checks the sack and a sprite, but not the selected material,
-- terrain object or shovel. Do not start observing a replacement before admission.
function Ground.admit(action, episode)
    local tool, bag = inRoot(episode.root, episode.groundTool), inRoot(episode.root, episode.groundBag)
    if not selected(episode.target) or not heldTool(episode, tool) or not bagReady(bag, action.newBag) then return false end
    episode.groundTicket = Results.watch(action)
    return true
end

function Ground.observeInputs(action, episode)
    local tool, bag = inRoot(episode.root, episode.groundTool), inRoot(episode.root, episode.groundBag)
    episode.groundFunded = episode.source() and action == episode.body
        and same(action.emptyBag, episode.groundBag) and bagReady(bag, action.newBag)
        and selected(episode.target) and heldTool(episode, tool)
    if not episode.groundFunded then return end
    episode.groundEmpty = bag:hasTag(ItemTag.HOLD_DIRT)
    if not episode.groundEmpty then
        episode.groundAmount, episode.groundDose = bag:getCurrentUsesFloat(), bag:getUseDelta()
    end
end

-- A replicated fill may invalidate the client action before Host sends Done.
-- Preserve the wait only for a consumed empty sack or one exact added dose.
function Ground.effectVisible(action, episode)
    if episode.groundFunded ~= true or selected(episode.target) or action:isValid() then return false end
    if not heldTool(episode, inRoot(episode.root, episode.groundTool)) then return false end
    local bag = inRoot(episode.root, episode.groundBag)
    if episode.groundEmpty then return bag == nil end
    return bag ~= nil and episode.groundAmount ~= nil and episode.groundDose ~= nil
        and math.abs(bag:getCurrentUsesFloat() - episode.groundAmount - episode.groundDose) < 0.000001
end

function Ground.pending(episode)
    return episode.groundTicket and Results.pending(episode.groundTicket)
end

-- A partial sack keeps its ID. Only the exact replacement of an empty sack
-- can inherit its grip or its borrowed return.
function Ground.outputGrips(episode)
    local output = episode.groundTicket and Results.output(episode.groundTicket)
    if not output then return end
    local original = episode.groundBag
    for _, member in ipairs(episode.equipment) do
        if member.before and same(member.before.item, original) then member.before = ref(output) end
        if member.beforeOther and same(member.beforeOther.item, original) then member.beforeOther = ref(output) end
    end
end

function Ground.returnTicket(episode, loan)
    local ticket = episode.groundTicket
    if ticket and same(loan.item.item, episode.groundBag) and Results.output(ticket) then return ticket end
end

function Ground.selection(episode, owned, x, y, z, north, sprite)
    local target, actor = episode.target, episode.actor
    local binding, kind = target.binding, target.groundType
    local cursor, callback = binding.cursor, binding.callback
    local function ready()
        return owned(episode) and binding.current() and selected(target)
            and (usableTool(actor:getPrimaryHandItem()) or actor:getInventory():getFirstEvalRecurse(usableTool) ~= nil)
    end
    local function produce()
        if not ready() then return end
        local fullType, item = cursor.GetEmptyItem(actor, kind)
        if fullType ~= bags[kind] or not bagReady(item, fullType) then return end
        episode.groundBag = ref(item)
        -- Later cursor movement must not redirect this click to another material.
        local saved = {character=actor, groundType=kind, player=actor:getPlayerNum()}
        setmetatable(saved, cursor)
        return callback(saved, x, y, z, north, sprite)
    end
    return ready, produce
end

function Ground.nativeCreate(callback)
    if installed and callback == installed.wrapper and ISShovelGroundCursor == installed.cursor
        and ISShovelGroundCursor.create == callback then return installed.callback end
end

function Ground.install(matchesWorldMenu, available, dispatch)
    local cursor, class = ISShovelGroundCursor, ISShovelGround
    if installed or not cursor or not class then return end
    local callback = cursor.create
    if not Proof.matches('media/lua/server/BuildingObjects/ISShovelGroundCursor.lua', 3688313730, nil, true)
        or not Proof.matches('media/lua/shared/BuildingObjects/TimedActions/ISShovelGround.lua', 3322193552, nil, true)
        or not matchesWorldMenu()
        or not Proof.closure(ISWorldObjectContextMenu.equip, 'ISWorldObjectContextMenu.lua') then return end
    local methods = {'new','isValid','waitToStart','update','start','stop','perform','complete','getDuration','shovelGround'}
    local cursorMethods = {'create','getDirtGravelSand','getEmptyItem','GetDirtGravelSand','GetEmptyItem','GetEmptyItemCounts'}
    for _, name in ipairs(methods) do if not Proof.closure(class[name], 'ISShovelGround.lua') then return end end
    for _, name in ipairs(cursorMethods) do if not Proof.closure(cursor[name], 'ISShovelGroundCursor.lua') then return end end
    local binding = {callback=callback, class=class, cursor=cursor, methods=methods}
    local function selectGround(self, x, y, z, north, sprite)
        local actor = self.character
        if getmetatable(self) ~= cursor or not available(actor) or not binding.current()
            or not bags[self.groundType] then return callback(self, x, y, z, north, sprite) end
        local square = getWorld():getCell():getGridSquare(x, y, z)
        if not square then return end
        local kind, object = cursor.GetDirtGravelSand(square)
        if kind ~= self.groundType or not object then return end
        local target = {object=object, square=square, groundType=kind, binding=binding}
        return dispatch(actor, target, callback, self, x, y, z, north, sprite)
    end
    cursor.create = selectGround
    binding.wrapper = selectGround
    binding.current = Proof.captureBindings({{owner=_G,keys={'ISShovelGroundCursor','ISShovelGround','ISWorldObjectContextMenu',
            'ItemTag','getWorld'}}, {owner=cursor,keys=cursorMethods}, {owner=class,keys=methods},
        {owner=Toolkit,keys={'GroundSackResults','ActionQueueSettlement'}},
        {owner=Results,keys={'watch','output','pending','inputMatches','claim'}},
        {owner=Toolkit.ActionQueueSettlement,keys={'enqueueGroundSackReturn'}},
        {owner=ISWorldObjectContextMenu,keys={'equip','transferIfNeeded'}}})
    if not binding.current then cursor.create = callback; return end
    installed = binding
end

return Ground
