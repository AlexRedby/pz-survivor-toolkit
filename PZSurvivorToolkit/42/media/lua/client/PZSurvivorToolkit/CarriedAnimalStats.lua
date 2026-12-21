-- AnimalCommand replays what is left in the item. A short milk remainder
-- can give the owner fewer sips. Use the actual packet result and the two
-- matching server receipts. Never run the meal a second time.
local held = require 'PZSurvivorToolkit/CarriedAnimal'
local Stats = {}

local function valid(value)
    return type(value) == 'number' and value >= 0 and value <= 1
end

local function meal(row)
    return type(row) == 'table' and not getmetatable(row)
        and valid(row.hunger) and valid(row.thirst)
end

local function available(food, kind, animal)
    if kind == 'Base.AnimalFeedBag' then
        return instanceof(food, 'DrainableComboItem') and food:isAnimalFeed() and food:getCurrentUses() > 0
    end
    if kind == 'Base.FeedingBottle' then
        local fluid = food:getFluidContainer()
        if not fluid or fluid:getAmount() <= 0 then return end
        if fluid:isPureFluid(Fluid.AnimalMilk) then return true end
        local breed = animal:getBreed()
        local milk = breed and breed:getMilkType()
        local specific = milk and milk ~= '' and Fluid.Get(milk)
        return specific and fluid:isPureFluid(specific)
    end
end

-- The native action can leave the queue and lose its food reference before
-- the completion message arrives. Keep the live holder and immutable IDs.
function Stats.capture(action, before)
    if not meal(before) or not ISFeedAnimalFromHand or getmetatable(action) ~= ISFeedAnimalFromHand then return end
    local actor, food = action.character, action.food
    local holder, animal = held(actor)
    if not holder or animal ~= action.animal or not food then return end
    local root = actor:getInventory()
    local carrier, animalID, online = holder:getID(), animal:getAnimalID(), animal:getOnlineID()
    local tool, kind = food:getID(), food:getFullType()
    local function matches(row)
        return row.carrier == carrier and row.animal == animalID and row.online == online
            and row.tool == tool and row.kind == kind
    end
    if not matches(before) or online == -1 or getAnimal(online) ~= animal
        or food:getContainer() ~= root or root:getItemWithID(tool) ~= food or not available(food, kind, animal) then return end
    local hunger, thirst = before.hunger, before.thirst
    local milk, replay = before.milk, rawget(action, 'toolkitMilkPlayback')
    if milk ~= nil and (kind ~= 'Base.FeedingBottle' or not valid(milk)
        or milk <= 0 or food:getFluidContainer():getAmount() ~= milk) then return end
    local stats = animal:getStats()
    if stats:get(CharacterStat.HUNGER) ~= hunger or stats:get(CharacterStat.THIRST) ~= thirst then return end
    return function(after)
        if not meal(after) or not matches(after) or after.hunger > hunger or after.thirst > thirst then return end
        if kind == 'Base.AnimalFeedBag' and after.thirst ~= thirst then return end
        -- A queued bottle still works when an earlier meal left only thirst.
        if after.hunger == hunger and after.thirst == thirst then return end
        local now, target = held(actor)
        if now ~= holder or target ~= animal or actor:getInventory() ~= root
            or holder:getID() ~= carrier or animal:getAnimalID() ~= animalID
            or animal:getOnlineID() ~= online or getAnimal(online) ~= animal then return end
        local h, t = stats:get(CharacterStat.HUNGER), stats:get(CharacterStat.THIRST)
        if after.milk ~= nil then
            -- A partial bottle runs native client code with its own random sip sizes.
            -- Only that packet can explain a value between the two server samples.
            if not milk or not valid(after.milk) or after.milk <= 0 or after.milk >= milk
                or food:getContainer() ~= root or root:getItemWithID(tool) ~= food
                or type(replay) ~= 'table' or getmetatable(replay)
                or replay.actor ~= actor or replay.holder ~= holder or replay.animal ~= animal
                or replay.milk ~= after.milk or replay.beforeHunger ~= hunger or replay.beforeThirst ~= thirst
                or replay.hunger ~= h or replay.thirst ~= t then return end
        elseif h ~= hunger and h ~= after.hunger or t ~= thirst and t ~= after.thirst then
            -- A different value on either axis supersedes a depletion receipt.
            return
        end
        if h ~= after.hunger then stats:set(CharacterStat.HUNGER, after.hunger) end
        if t ~= after.thirst then stats:set(CharacterStat.THIRST, after.thirst) end
    end
end

return Stats
