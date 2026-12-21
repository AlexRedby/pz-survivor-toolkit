local Supplies = {milkLeftCase = 'animal-feed-carried-milk-left'}
local grainCase, milkCase = 'animal-feed-carried-grain', 'animal-feed-carried-milk'
local remainderCase = 'animal-feed-carried-remainder'
local seeds = {
    [grainCase] = {uses = 1, milk = 1, grainFirst = true},
    [milkCase] = {uses = 10, milk = .01, grainFirst = false},
    [remainderCase] = {uses = 7, milk = .01, grainFirst = true},
    [Supplies.milkLeftCase] = {uses = 7, milk = .17, grainFirst = true},
}

function Supplies.isCase(case)
    return seeds[case] ~= nil
end

function Supplies.seed(player, ids)
    local seed = assert(seeds[ids.case])
    local root = player:getInventory()
    local grain = assert(root:AddItem('Base.AnimalFeedBag'))
    grain:setCurrentUses(seed.uses)
    local bottle = assert(root:AddItem('Base.FeedingBottle'))
    local fluid = assert(bottle:getFluidContainer())
    fluid:Empty()
    fluid:addFluid(Fluid.AnimalMilk, seed.milk)
    assert(fluid:isPureFluid(Fluid.AnimalMilk))
    ids.grainId, ids.bottleId = grain:getID(), bottle:getID()
    ids.toolId = seed.grainFirst and ids.grainId or ids.bottleId
    ids.nextId = seed.grainFirst and ids.bottleId or ids.grainId
    ids.initialHunger, ids.initialThirst = .56, .56
    if isServer() then
        sendAddItemToContainer(root, grain)
        sendAddItemToContainer(root, bottle)
    end
end

function Supplies.ready(root, ids)
    return root:getItemWithID(ids.grainId) and root:getItemWithID(ids.bottleId)
end

function Supplies.snapshot(root, ids, holder, animal, exactStats)
    local grain = root:getItemById(ids.grainId)
    local bottle = assert(root:getItemById(ids.bottleId))
    assert(bottle:getFullType() == 'Base.FeedingBottle' and bottle:getContainer() == root)
    if grain then assert(grain:getFullType() == 'Base.AnimalFeedBag' and grain:getContainer() == root) end
    local sacks = root:getAllTypeRecurse('Base.EmptySandbag')
    for i = 0, sacks:size() - 1 do assert(sacks:get(i):getContainer() == root) end
    local empty = sacks:size() == 1 and sacks:get(0):getID() or 0
    local fluid = assert(bottle:getFluidContainer())
    local stats = animal and animal:getStats()
    -- Walk observations use hundredths. The milk-left outcome requires raw zeros.
    local function stat(key)
        if not stats then return false end
        local value = stats:get(key)
        if exactStats and ids.case == Supplies.milkLeftCase then return value end
        return math.floor(value * 100 + .5) / 100
    end
    return {case = ids.case, carrier = holder and holder:getID() or false,
        animal = animal and animal:getAnimalID() or false,
        bottle = bottle:getID(), milk = fluid:getAmount(), pure = not fluid:isEmpty() and fluid:isPureFluid(Fluid.AnimalMilk),
        grain = grain and grain:getID() or false, uses = grain and grain:getCurrentUses() or 0,
        empty = empty, outputs = sacks:size(), hunger = stat(CharacterStat.HUNGER), thirst = stat(CharacterStat.THIRST)}
end

function Supplies.firstPaid(ids, row)
    if ids.case == grainCase then
        return row.carrier and row.grain == false and row.outputs == 1
    end
    if ids.case == remainderCase or ids.case == Supplies.milkLeftCase then
        return row.carrier and row.grain == ids.grainId and row.uses == 1
    end
    return row.carrier and row.milk == 0
end

return Supplies
