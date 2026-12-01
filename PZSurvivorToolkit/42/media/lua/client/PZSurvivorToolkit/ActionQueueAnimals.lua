require "PZSurvivorToolkit/ActionQueueOperations"
require "ISUI/Animal/ISAnimalContextMenu"

local Toolkit = PZSurvivorToolkit
local Animals = {}
Toolkit.ActionQueueAnimals = Animals
local producer, wrapper

-- Only this module's exact current bridge can expose the stock callback.
function Animals.original(candidate)
    if candidate == wrapper and AnimalContextMenu.onButcherAnimal == wrapper then return producer end
end

local function notBroken(item)
    return not item:isBroken()
end

Events.OnGameStart.Add(function()
    if wrapper and AnimalContextMenu.onButcherAnimal == wrapper then return end
    local butcher = AnimalContextMenu.onButcherAnimal
    local restoration = Toolkit.ActionQueueAnimalRestoration
    if restoration then butcher = restoration.original('onButcherAnimal', butcher) or butcher end
    producer = butcher
    local function dispatch(body, character, knife)
        local owner = Toolkit.ActionQueueAnimalRestoration
        if owner then return owner.butcher(butcher, body, character, knife) end
        return butcher(body, character, knife)
    end
    local function prepare(character, target)
        local body = target.body
        if character:isDead() or character:getVehicle() or not body:getSquare()
                or body:getStaticMovingObjectIndex() < 0 or not body:hasAnimalParts() then return end
        local knife = character:getInventory():getFirstTagEvalRecurse(ItemTag.BUTCHER_ANIMAL, notBroken)
        if knife then return dispatch(body, character, knife) end
    end
    wrapper = function(body, character, knife)
        if not Toolkit.Settings.actionQueue() then return dispatch(body, character, knife) end
        if not body or not character then return end
        return Toolkit.ActionQueueOperations.enqueue(character, prepare, {body = body},
            {fields = {toolkitWorldOperation = "butcher", body = body}})
    end
    AnimalContextMenu.onButcherAnimal = wrapper
end)
