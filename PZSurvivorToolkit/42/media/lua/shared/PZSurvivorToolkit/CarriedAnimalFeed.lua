require 'TimedActions/Animals/ISFeedAnimalFromHand'
local held = require 'PZSurvivorToolkit/CarriedAnimal'
local Proof = require 'PZSurvivorToolkit/SourceProof'
local Native, Base = ISFeedAnimalFromHand, ISBaseTimedAction
PZSurvivorToolkitFeedFromBag = ISFeedAnimalFromHand:derive('PZSurvivorToolkitFeedFromBag')
local Feed = PZSurvivorToolkitFeedFromBag

-- The inventory menu lists food recursively. The stock body admits only an
-- item in the main inventory. Keep both hands on the animal and charge the
-- exact selected item in place, using the original completion on authority.
local methods = {'start', 'update', 'perform', 'stop', 'stopSound', 'forceStop', 'complete', 'getDuration'}
local stock = {}
for _, name in ipairs(methods) do stock[name] = Native[name] end
Feed.update, Feed.stopSound = stock.update, stock.stopSound

local verified
local function supported()
    if verified == nil then
        verified = Proof.matches('media/lua/shared/TimedActions/Animals/ISFeedAnimalFromHand.lua', 1504298650, nil, true)
        for _, name in ipairs(methods) do
            if not Proof.closure(stock[name], 'ISFeedAnimalFromHand.lua') then verified = false; break end
        end
    end
    if not verified or ISFeedAnimalFromHand ~= Native or PZSurvivorToolkitFeedFromBag ~= Feed then return false end
    for _, name in ipairs(methods) do if Native[name] ~= stock[name] then return false end end
    return true
end

local function produce(food)
    if not instanceof(food, 'Food') or food:getFluidContainer() or food:isAnimalFeed() then return end
    local kind = food:getFoodType()
    if kind == 'Fruits' or kind == 'Vegetables' then return kind end
end

local function solid(food)
    local kind = produce(food)
    if kind and food:getHungerChange() < 0 and not food:isRotten() and not food:isSpice() then return kind end
end

local function worn(actor, root, bag)
    return instanceof(bag, 'InventoryContainer') and bag:getContainer() == root
        and actor:isEquippedClothing(bag) and root:getItemWithID(bag:getID()) == bag
end

local function id(value)
    return type(value) == 'number' and value >= 0 and value <= 2147483647 and value % 1 == 0
end

-- NetTimedAction serializes the named arguments from fields with these names.
-- Host reconstructs the objects from the actor's own inventory. A zero bag ID
-- is the same food already transferred to the main inventory before begin.
function Feed:new(character, holderID, animalID, bagID, foodID, foodType)
    local action = Base.new(self, character)
    action.holderID, action.animalID = holderID, animalID
    action.bagID, action.foodID, action.foodType = bagID, foodID, foodType
    action.maxTime = 1
    if not instanceof(character, 'IsoPlayer') or not id(holderID) or not id(animalID) or not id(bagID) or not id(foodID)
        or type(foodType) ~= 'string' or not supported() then return action end
    local holder, animal = held(character)
    if not holder or holder:getID() ~= holderID or animal:getAnimalID() ~= animalID then return action end
    local root = character:getInventory()
    local bag = bagID ~= 0 and root:getItemWithID(bagID) or nil
    if bagID ~= 0 and not worn(character, root, bag) then return action end
    local source = bag and bag:getInventory() or root
    local food = source:getItemWithID(foodID)
    local kind = solid(food)
    if not kind or food:getContainer() ~= source or food:getFullType() ~= foodType then return action end
    -- B42 allocates a fresh diet list. Only ask once per local construction.
    local diet = animal:getEatTypePossibleFromHand()
    if not diet:contains(kind) and not diet:contains(foodType) then return action end
    action.holder, action.animal, action.food, action.kind = holder, animal, food, kind
    action.bag, action.source, action.root = bag, source, root
    action.maxTime = action:getDuration()
    return action
end

function Feed.selected(actor, animal, food, binding)
    local source = food:getContainer()
    if source == actor:getInventory() or not instanceof(food, 'Food') then return end
    local holder, carried = held(actor)
    if not holder or carried ~= animal then return end
    if not source then
        -- The open menu can outlive the selected food. Queuing a detached
        -- item would fail vanilla validation and clear unrelated actions.
        local gone = not food:getWorldItem() and produce(food) ~= nil and supported()
        return nil, gone
    end
    local bag = source:getContainingItem()
    if not instanceof(bag, 'InventoryContainer') then return end
    local action = Feed:new(actor, holder:getID(), animal:getAnimalID(), bag:getID(), food:getID(), food:getFullType())
    if action.bag == bag and action.food == food and action.source == source then
        action.binding = binding
        return action
    end
end

local function current(self)
    local actor, food = self.character, self.food
    if not food or not supported() or self.binding and not self.binding.current() then return false end
    local holder, animal = held(actor)
    if not holder or holder ~= self.holder or holder:getID() ~= self.holderID
        or animal ~= self.animal or animal:getAnimalID() ~= self.animalID
        or actor:getInventory() ~= self.root or food:getID() ~= self.foodID
        or not (animal:getStats():get(CharacterStat.HUNGER) > 0)
        or food:getFullType() ~= self.foodType or solid(food) ~= self.kind then return false end
    if self.bagID ~= 0 then
        if not worn(actor, self.root, self.bag) or self.bag:getID() ~= self.bagID
            or self.bag:getInventory() ~= self.source then return false end
    elseif self.source ~= self.root then return false end
    return food:getContainer() == self.source and self.source:getItemWithID(self.foodID) == food
end

function Feed:begin()
    if self.food and self.food:getContainer() == self.root then
        self.bag, self.bagID, self.source = nil, 0, self.root
    end
    if not current(self) then self.foodID, self.maxTime = -1, 1 end
    Base.begin(self)
end

function Feed:getDuration()
    if not self.food or self.foodID == -1 or not supported() then return 1 end
    return stock.getDuration(self)
end

-- A lost meal is an unpaid skip. Native stop/reject would discard the
-- unrelated queue tail. Only release the movement block and sound we began.
function Feed:isValid() return self.character and not self.character:isDead() end
function Feed:start()
    if current(self) then
        self.startedMeal = true
        stock.start(self)
    end
end
function Feed:perform()
    if self.startedMeal then return stock.perform(self) end
    return Base.perform(self)
end
function Feed:stop()
    if self.startedMeal then return stock.stop(self) end
    return Base.stop(self)
end
function Feed:forceStop()
    if self.startedMeal then return stock.forceStop(self) end
    return Base.forceStop(self)
end

-- NetTimedActionPacket accepts only the connection's own character before
-- serverStart. Bind that exact episode, then recheck its inventory at payoff.
function Feed:serverStart()
    if isServer() and self.netAction and current(self) then
        self.accepted, self.owner = self.netAction, self.character
    end
end

function Feed:complete()
    if isClient() or self.settled then return true end
    self.settled = true
    if isServer() and (not self.accepted or self.netAction ~= self.accepted or self.owner ~= self.character) then return true end
    if not current(self) then return true end
    return stock.complete(self)
end

return Feed
