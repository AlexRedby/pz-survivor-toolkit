local Proof = require 'PZSurvivorToolkit/SourceProof'
local Toolkit = PZSurvivorToolkit
local Lifecycle = Toolkit.ActionQueueLifecycle
local base = ISBaseTimedAction
local baseNew, baseStop = base.new, base.stop
local AnimalStops = {}
Toolkit.ActionQueueAnimalStops = AnimalStops
local function pack(...) return {n=select('#', ...), ...} end

-- Both actions can signal success through forceStop. Review the class and
-- the live native owner here. Each action must prove its own terminal event.
local trusted = Proof.matches('media/lua/shared/TimedActions/ISBaseTimedAction.lua', 3104185167, nil, true)
    and Proof.closure(baseNew, 'ISBaseTimedAction.lua') and Proof.closure(baseStop, 'ActionQueue.lua')

local function watch(name, resolve, pin, extra, install)
    local class = resolve()
    if not trusted or not pin or type(class) ~= 'table' or class.Type ~= name or type(install) ~= 'function' then return end
    local native, hooks, seen = {}, {}, {}
    for key, callback in pairs(class) do
        if type(callback) == 'function' then
            if not (key == 'derive' and callback == base.derive)
                and not Proof.closure(callback, name .. '.lua') then return end
            if seen[callback] then return end
            native[key], seen[callback] = callback, true
        end
    end
    for _, key in ipairs({'new','isValid','start','stop','forceStop','perform','complete','animEvent','getDuration'}) do
        if not native[key] then return end
    end
    for _, key in ipairs(extra) do if not native[key] then return end end

    local function unchanged(action)
        if ISBaseTimedAction ~= base or base.new ~= baseNew or base.stop ~= baseStop
            or resolve() ~= class or class.Type ~= name or getmetatable(action) ~= class or action.Type ~= name
            or action.onStartFunc or action.onCancelFunc or action.onCompleteFunc or action.onFailFunc
            or action.additionalTest or action.retriggerLastAction or action._isAddingActions then return false end
        for key, callback in pairs(native) do
            local expected = hooks[key] or callback
            if Proof.own(class, key) ~= expected or action[key] ~= expected then return false end
        end
        for key, callback in pairs(class) do
            if type(callback) == 'function' and not native[key] then return false end
        end
        return true
    end

    local function candidate(action)
        if not Toolkit.Settings.actionQueue() or not unchanged(action) or isServer() then return end
        local actor, animal = action.character, action.animal
        local queue = actor and ISTimedActionQueue.queues[actor]
        local current = action.action
        if not instanceof(actor, 'IsoPlayer') or not instanceof(animal, 'IsoAnimal')
            or not queue or queue.character ~= actor or queue.current ~= action or queue.queue[1] ~= action or not current
            or not actor:isLocalPlayer() or getSpecificPlayer(actor:getPlayerNum()) ~= actor
            or actor:isDead() or actor:isAsleep() or actor:pressedCancelAction() or actor:isPlayerMoving() or actor:pressedMovement(false)
            or queue.toolkitCancel or queue.toolkitStopIntent or queue.toolkitOutcomeWait or queue.toolkitGroupCancel or queue.toolkitResume
            or not actor:getCharacterActions():contains(current) or current:getTable() ~= action
            or not current:isStarted() or current:finished() or current:isForceComplete()
            or not actor:getSquare() or not animal:getSquare() or animal:getHealth() <= 0 or not native.isValid(action) then return end
        return queue, actor, animal, current
    end

    install(native, hooks, candidate, unchanged)
    for key, callback in pairs(hooks) do class[key] = callback end
end

local function pet(native, hooks, candidate, unchanged)
    local scope
    hooks.animEvent = function(action, event, parameter)
        local previous = scope
        local queue, actor, animal, current
        if event == 'pettingFinished' then queue, actor, animal, current = candidate(action) end
        scope = queue and {action=action, queue=queue, actor=actor, animal=animal, native=current} or nil
        local results = pack(pcall(native.animEvent, action, event, parameter))
        scope = previous
        if not results[1] then
            if queue then Lifecycle.invalidateStop(queue, action) end
            error(results[2], 0)
        end
        return unpack(results, 2, results.n)
    end
    hooks.forceStop = function(action, ...)
        local trigger = scope
        if trigger and trigger.action == action and not trigger.admitted then
            local queue, actor, animal, current = candidate(action)
            if queue == trigger.queue and actor == trigger.actor and animal == trigger.animal and current == trigger.native then
                trigger.admitted = Lifecycle.prepareStop(queue, action, 'native-animal-ended', 'action', {
                    guarded=true, pendingStart=true, validate=function()
                        return unchanged(action) and action.character == actor and action.animal == animal
                    end,
                })
            end
        end
        return native.forceStop(action, ...)
    end
    hooks.stop = function(action, ...)
        return Lifecycle.runStop(action, native.stop, ...)
    end
end

require 'TimedActions/Animals/ISPetAnimal'
watch('ISPetAnimal', function() return ISPetAnimal end,
    Proof.matches('media/lua/shared/TimedActions/Animals/ISPetAnimal.lua', 1009180100, nil, true), {}, pet)

require 'TimedActions/Animals/ISMilkAnimal'
watch('ISMilkAnimal', function() return ISMilkAnimal end,
    Proof.matches('media/lua/shared/TimedActions/Animals/ISMilkAnimal.lua', 3546415858, nil, true),
    {'milk','stress','update','stopSound'}, require 'PZSurvivorToolkit/ActionQueueMilking')

return AnimalStops
