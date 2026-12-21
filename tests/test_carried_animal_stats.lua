local luaRoot = ProjectRoot .. '/PZSurvivorToolkit/42/media/lua/'
local feedAction = 'ISFeedAnimalFromHand'
local bag, bottle = 'Base.AnimalFeedBag', 'Base.FeedingBottle'
local hunger, thirst = 'hunger', 'thirst'
local before, after = 0.56, 0.36
local function constant(value) return function() return value end end

local function fixture(kind)
    local f = {values = {[hunger] = before, [thirst] = before}, writes = {}, sideEffects = {}}
    local function forbidden(name)
        return function()
            f.sideEffects[#f.sideEffects + 1] = name
            error('receipt caused ' .. name)
        end
    end

    local stats = {
        get = function(_, stat) return f.values[stat] end,
        set = function(_, stat, value)
            f.writes[#f.writes + 1] = stat
            f.values[stat] = value
        end,
    }
    local inventory, items = {}, {}
    function inventory:getItemWithID(id) return items[id] end
    function inventory:contains(item) return items[item:getID()] == item end
    inventory.Remove = forbidden('inventory removal')
    inventory.AddItem = forbidden('inventory insertion')

    local animal = {class = 'IsoAnimal', online = 25, getAnimalID = constant(31), getStats = constant(stats),
        isDead = constant(false), isExistInTheWorld = constant(false), getVehicle = constant(nil),
        feedFromHand = forbidden('feeding'), setPosition = forbidden('animal movement'),
        setX = forbidden('animal movement'), setY = forbidden('animal movement'), setZ = forbidden('animal movement')}
    function animal:getOnlineID() return self.online end
    local holder = {class = 'AnimalInventoryItem', animal = animal, getID = constant(71), getContainer = constant(inventory)}
    function holder:getAnimal() return self.animal end
    local milk, sheepMilk = {}, {}
    f.breedMilk, f.fluid, f.breed = sheepMilk, milk, 'SheepMilk'
    function animal:getBreed() return {getMilkType = function() return f.breed end} end
    local fluid = kind == bottle and {isPureFluid = function(_, candidate) return candidate == f.fluid end,
        getAmount = constant(0.1), removeFluid = forbidden('fluid debit'), Empty = forbidden('fluid debit')} or nil
    local food = {class = kind == bag and 'DrainableComboItem' or 'InventoryItem', container = inventory,
        getID = constant(83), getFullType = constant(kind), getFluidContainer = constant(fluid),
        getCurrentUses = constant(1), isAnimalFeed = constant(kind == bag), Use = forbidden('food debit'),
        setCurrentUses = forbidden('food debit')}
    function food:getContainer() return self.container end
    items[holder:getID()], items[food:getID()] = holder, food

    local xp = {AddXP = forbidden('experience')}
    local actor = {class = 'IsoPlayer', primary = holder, secondary = holder,
        getPlayerNum = constant(0), getOnlineID = constant(5), isDead = constant(false),
        isLocalPlayer = constant(true), getInventory = constant(inventory), getXp = constant(xp),
        setPrimaryHandItem = forbidden('equipment change'), setSecondaryHandItem = forbidden('equipment change'),
        setBlockMovement = forbidden('movement change'), setX = forbidden('movement'), setY = forbidden('movement')}
    function actor:getPrimaryHandItem() return self.primary end
    function actor:getSecondaryHandItem() return self.secondary end
    local native = {}
    native.__index = native
    native.start, native.perform, native.complete = forbidden('native start'), forbidden('native perform'), forbidden('native complete')
    local action = setmetatable({Type = feedAction, character = actor, animal = animal, food = food,
        action = {}, toolkitNativeKind = feedAction, toolkitNativeTransaction = -126}, native)
    local queue = {character = actor, current = action, queue = {action}, toolkitOperationGeneration = 1}
    local players = {[0] = actor}
    local registry = {[animal.online] = animal}

    local env = setmetatable({
        PZSurvivorToolkit = {ActionQueueOperations = {}},
        ISFeedAnimalFromHand = native,
        ISTimedActionQueue = {queues = {[actor] = queue}, add = forbidden('queue edit')},
        Events = {OnServerCommand = {Add = function(callback) f.receive = callback end}},
        CharacterStat = {HUNGER = hunger, THIRST = thirst},
        Fluid = {AnimalMilk = milk, Get = function(name) if name == 'SheepMilk' then return sheepMilk end end},
        isClient = constant(true),
        isServer = constant(false),
        instanceof = function(obj, class) return obj and obj.class == class end,
        getSpecificPlayer = function(slot) return players[slot] end,
        getPlayerByOnlineID = function(id) if id == actor:getOnlineID() then return players[0] end end,
        getAnimal = function(id) return registry[id] end,
        sendClientCommand = forbidden('outgoing command'),
        sendServerCommand = forbidden('outgoing command'),
        addXp = forbidden('experience'),
    }, {__index = _G})
    local modules = {
        ['PZSurvivorToolkit/CarriedAnimal'] = 'shared',
        ['PZSurvivorToolkit/CarriedAnimalStats'] = 'client',
        ['PZSurvivorToolkit/ActionQueueAcknowledgements'] = 'client',
    }
    local loaded = {}
    env.require = function(name)
        if name == 'PZSurvivorToolkit/Settings' or name == 'TimedActions/ISTimedActionQueue'
            or name == 'TimedActions/Animals/ISFeedAnimalFromHand' then return end
        local side = assert(modules[name], name)
        if not loaded[name] then
            local path = luaRoot .. side .. '/' .. name .. '.lua'
            local chunk
            if NativeReadText then chunk = assert(loadstring(NativeReadText(path), '@' .. path))
            else chunk = assert(loadfile(path)) end
            loaded[name] = setfenv(chunk, env)()
        end
        return loaded[name]
    end
    f.acknowledgements = env.require('PZSurvivorToolkit/ActionQueueAcknowledgements')
    assert(type(f.receive) == 'function', 'no registered acknowledgement handler')

    f.actor, f.action, f.queue, f.holder, f.animal, f.food = actor, action, queue, holder, animal, food
    f.inventory, f.items, f.players, f.registry = inventory, items, players, registry
    return f
end

local token = '00000000-0000-0000-0000-000000000001'
local otherToken = '00000000-0000-0000-0000-000000000002'
local function receipt(f, state)
    return {protocol = 1, player = f.actor:getOnlineID(), transaction = -126, kind = feedAction, token = token,
        state = state, carriedMeal = {carrier = f.holder:getID(), animal = f.animal:getAnimalID(), online = 25,
            tool = f.food:getID(), kind = f.food:getFullType(), hunger = state == 'completed' and after or before,
            thirst = state == 'completed' and f.food:getFullType() == bottle and after or before}}
end

local function deliver(f, args) f.receive('PZSurvivorToolkitActions', 'State', args) end

local function assertStats(f, label, expectedHunger, expectedThirst, expectedWrites)
    assert(#f.sideEffects == 0, label .. ' caused ' .. table.concat(f.sideEffects, ', '))
    assert(math.abs(f.values[hunger] - expectedHunger) < 0.000001, label .. ' gave the wrong hunger')
    assert(math.abs(f.values[thirst] - expectedThirst) < 0.000001, label .. ' gave the wrong thirst')
    local seen = {}
    for _, stat in ipairs(f.writes) do
        assert(expectedWrites and expectedWrites[stat] and not seen[stat], label .. ' wrote an unexpected stat')
        seen[stat] = true
    end
    for stat, expected in pairs(expectedWrites or {}) do
        assert(not expected or seen[stat], label .. ' did not write ' .. stat)
    end
end

for _, kind in ipairs({bag, bottle}) do
    local f = fixture(kind)
    local started, completed = receipt(f, 'started'), receipt(f, 'completed')
    deliver(f, started)
    local captured = assert(f.acknowledgements.capture(f.action), 'native start did not bind the action')
    assertStats(f, kind .. ' start', before, before)
    local unrelated = receipt(f, 'completed')
    unrelated.token = otherToken
    deliver(f, unrelated)
    assert(f.acknowledgements.observe(f.action, captured) == 'started')
    assertStats(f, kind .. ' wrong token', before, before)

    -- Native Done and inventory sync can both precede the terminal receipt.
    if kind == bag then
        f.items[f.food:getID()], f.food.container, f.action.food = nil, nil, nil
    end
    f.queue.current, f.queue.queue = nil, {}
    deliver(f, completed)
    assert(f.acknowledgements.observe(f.action, captured) == 'completed')
    assertStats(f, kind .. ' completion', after, kind == bottle and after or before,
        {[hunger] = true, [thirst] = kind == bottle})
    if kind == bottle then
        assert(f.items[f.food:getID()] == f.food and f.food:getCurrentUses() == 1 and f.food:getFluidContainer():getAmount() == 0.1,
            'completion changed the source item on the client')
    end

    -- A later stat sync can restore the old values. Replaying a receipt must
    -- still leave them alone, even if its transaction matches a queued action.
    f.values[hunger], f.values[thirst], f.writes = before, before, {}
    f.queue.current, f.queue.queue = f.action, {f.action}
    deliver(f, started)
    deliver(f, completed)
    assertStats(f, kind .. ' replay', before, before)
end

local function rejected(label, change, stage)
    local f = fixture(bottle)
    local started, completed = receipt(f, 'started'), receipt(f, 'completed')
    if stage == 'started' then change(f, started) end
    deliver(f, started)
    assertStats(f, label .. ' before completion', before, before)
    if stage ~= 'started' then change(f, completed) end
    local originalHunger, originalThirst = f.values[hunger], f.values[thirst]
    deliver(f, completed)
    assertStats(f, label, originalHunger, originalThirst)
end

for _, stage in ipairs({'started', 'completed'}) do
    for _, field in ipairs({'carrier', 'animal', 'online', 'tool'}) do
        rejected(stage .. ' with wrong ' .. field, function(_, args) args.carriedMeal[field] = 900 end, stage)
    end
    rejected(stage .. ' with another food type', function(_, args) args.carriedMeal.kind = bag end, stage)
    rejected(stage .. ' without paid meal data', function(_, args) args.carriedMeal = nil end, stage)
    rejected(stage .. ' with nonnumeric hunger', function(_, args) args.carriedMeal.hunger = '0.36' end, stage)
    rejected(stage .. ' with nonfinite thirst', function(_, args) args.carriedMeal.thirst = 0 / 0 end, stage)
    rejected(stage .. ' with out-of-range thirst', function(_, args) args.carriedMeal.thirst = 1.1 end, stage)
end

do
    local f = fixture(bottle)
    deliver(f, receipt(f, 'completed'))
    assertStats(f, 'completion without start', before, before)
end
rejected('canceled receipt', function(_, args) args.state = 'canceled' end)
rejected('rejected receipt', function(_, args) args.state = 'rejected' end)
rejected('other player receipt', function(_, args) args.player = 6 end, 'started')
rejected('nonlocal queue owner', function(f) f.players[0] = nil end, 'started')
rejected('replaced local owner', function(f) f.players[0] = {} end)
rejected('changed operation generation', function(f) f.queue.toolkitOperationGeneration = 2 end)
rejected('replaced native action', function(f) f.action.action = {} end)
rejected('wrong native class', function(f) setmetatable(f.action, {}) end, 'started')
rejected('food outside root', function(f) f.food.container = {} end, 'started')
rejected('food absent from root', function(f) f.items[f.food:getID()] = nil end, 'started')
rejected('one hand lost at start', function(f) f.actor.secondary = nil end, 'started')
rejected('one hand lost before completion', function(f) f.actor.primary = nil end)
rejected('holder detached from root', function(f) f.items[f.holder:getID()] = nil end)
rejected('another action animal at start', function(f) f.action.animal = {} end, 'started')
rejected('replacement animal under the same IDs', function(f)
    local replacement = setmetatable({}, {__index = f.animal})
    f.holder.animal, f.action.animal, f.registry[25] = replacement, replacement, replacement
end)
rejected('online ID rebound to another animal', function(f) f.registry[25] = {} end)
rejected('animal online ID changed', function(f) f.animal.online = 26; f.registry[26] = f.animal end)
rejected('newer hunger', function(f) f.values[hunger] = 0.7 end)
rejected('newer thirst', function(f) f.values[thirst] = 0.7 end)

-- The bottle was queued while the animal was hungry. A previous meal has
-- since filled it, but stock feeding still relieves thirst.
for _, breedMilk in ipairs({false, true}) do
    local f = fixture(bottle)
    if breedMilk then f.fluid = f.breedMilk end
    local started, completed = receipt(f, 'started'), receipt(f, 'completed')
    f.values[hunger], started.carriedMeal.hunger, completed.carriedMeal.hunger = 0, 0, 0
    deliver(f, started)
    deliver(f, completed)
    assertStats(f, 'milk for thirst only', 0, after, {[thirst] = true})
end

rejected('different breed milk', function(f)
    f.breed, f.fluid = 'CowMilk', f.breedMilk
end, 'started')
rejected('thirst cannot increase', function(_, args) args.carriedMeal.thirst = .8 end)
rejected('hunger cannot increase', function(_, args) args.carriedMeal.hunger = .8 end)

-- Ordinary animal sync may have applied one or both authoritative values
-- before the receipt. Apply only the part still at its started value.
for _, alreadySynced in ipairs({false, true}) do
    local f = fixture(bottle)
    deliver(f, receipt(f, 'started'))
    f.values[hunger] = after
    if alreadySynced then f.values[thirst] = after end
    deliver(f, receipt(f, 'completed'))
    assertStats(f, 'ordinary sync before completion', after, after, {[thirst] = not alreadySynced})
end

-- The stock AnimalCommand replays the remaining milk. Its own random sip
-- can leave the owner thirstier than the server until the next animal sync.
local function partial(label, change, expect)
    local f = fixture(bottle)
    local started, completed = receipt(f, 'started'), receipt(f, 'completed')
    f.values[hunger], started.carriedMeal.hunger, completed.carriedMeal.hunger = 0, 0, 0
    started.carriedMeal.milk, completed.carriedMeal.milk, completed.carriedMeal.thirst = .1, .01, 0
    local replay = {}
    f.action.toolkitMilkPlayback = replay
    deliver(f, started)
    f.values[thirst] = after
    replay.actor, replay.holder, replay.animal = f.actor, f.holder, f.animal
    replay.beforeHunger, replay.beforeThirst = 0, before
    replay.hunger, replay.thirst, replay.milk = 0, after, .01
    if change then change(f, replay, completed.carriedMeal) end
    local h, t = f.values[hunger], f.values[thirst]
    f.queue.current, f.queue.queue, f.action.food = nil, {}, nil
    deliver(f, completed)
    assertStats(f, label, h, expect and 0 or t, expect and {[thirst] = true} or nil)
end
partial('confirmed partial milk replay', nil, true)
partial('newer thirst after native replay', function(f) f.values[thirst] = .34 end)
partial('unrelated hunger after native replay', function(f) f.values[hunger] = .1 end)
partial('different amount in the packet', function(_, r) r.milk = .02 end)
partial('already changed before packet', function(_, r) r.beforeThirst = .4 end)
partial('same bottle ID in a different hand', function(_, r) r.holder = {} end)
partial('another player replayed', function(_, r) r.actor = {} end)
partial('different animal replayed', function(_, r) r.animal = {} end)
partial('replaced bottle', function(f) f.items[f.food:getID()] = {} end)
partial('unpaid bottle', function(_, r, row) row.milk, r.milk = .1, .1 end)
partial('no playback evidence', function(f, r)
    f.values[thirst] = before
    for key in pairs(r) do r[key] = nil end
end)
partial('malformed remaining milk', function(_, _, row) row.milk = '0.01' end)

print('Carried animal stat receipt checks passed.')
