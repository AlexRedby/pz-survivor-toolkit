-- Repeated world clicks can share a tool, a dose or a sack. Select again at
-- the queued click, after the previous operation has changed the inventory.
local Toolkit = PZSurvivorToolkit
local Ground = require 'PZSurvivorToolkit/ActionQueueShovelGround'
local groundSelection, selectGroundTool, admitGround = Ground.selection, Ground.selectHeldTool, Ground.admit
local Ashes = require 'PZSurvivorToolkit/ActionQueueAshes'
local deferredAshCheck, selectAshTool, admitAshes = Ashes.deferredCheck, Ashes.selectHeldTool, Ashes.admit
local cleaning = require('PZSurvivorToolkit/ActionQueueCleaning').applies
local Selection = {}

local function mark(token, family)
    if token then token[family] = true end
end

-- Keep the family keys private to the queue owner. A public operation label
-- names a command in the UI, but cannot make another click wait for it.
function Selection.new(context)
    local prepare, runEpisode = context.prepare, context.runEpisode
    local owned, live, enabled, native = context.owned, context.live, context.enabled, context.native
    local cuts, cleaners, ashes, ground = {}, {}, {}, {}
    local selection = {}

    -- The walk and equip may outlive the selected object. At the body's slot
    -- either submit that same native action or unwind only its preparation.
    local function gateBody(action, episode, operation, family, admit)
        local gate
        gate = Toolkit.ActionQueueOperations.command(episode.actor, function()
            if episode.queue.current ~= gate or episode.queue.queue[1] ~= gate or action.action
                or action.toolkitQueueOperation ~= gate.toolkitQueueOperation then return end
            if not owned(episode) or not native(action, episode) then return end
            if not admit(action, episode) then episode.skipped = true; return end
            action.ignoreAction = false
            ISTimedActionQueue.add(action)
        end, {}, {fields={toolkitWorldOperation=operation}})
        episode.bodyGate = gate
        Toolkit.ActionQueueOperations.adopt(gate, action.toolkitQueueOperation)
        ISTimedActionQueue.add(gate)
        mark(action.toolkitQueueOperation, family)
        action.ignoreAction = true
    end

    function selection.observeBody(action, episode)
        if episode.mode == 'ground' then
            selectGroundTool(episode)
            gateBody(action, episode, 'shovelGround', ground, admitGround)
        elseif episode.mode == 'ashes' then
            selectAshTool(episode)
            gateBody(action, episode, 'clearAshes', ashes, admitAshes)
        elseif cleaning(episode) then
            mark(action.toolkitQueueOperation, cleaners)
        end
    end

    -- Trees and bushes share a cutter. Wait for its return only when cleanup
    -- was scheduled. Fluid and sack selection can also depend on the body alone.
    function selection.cleanupQueued(episode)
        if episode.mode == 'tree' or episode.mode == 'bush' then mark(episode.token, cuts)
        elseif cleaning(episode) then mark(episode.token, cleaners)
        elseif episode.mode == 'ground' then mark(episode.token, ground) end
    end

    local function defer(episode, family, operation, makeCheck, callback, object, variant)
        local actor = episode.actor
        for _, action in ipairs(episode.queue.queue) do
            local token = action.toolkitQueueOperation
            if token and token[family] then
                local ready = makeCheck(episode.target)
                local command = Toolkit.ActionQueueOperations.command(actor, function()
                    if not ready(actor) then return end
                    if live(episode) then runEpisode(episode, callback, actor, object, variant)
                    else callback(actor, object, variant) end
                end, {}, {fields={toolkitWorldOperation=operation}})
                ISTimedActionQueue.add(command)
                -- The previous operation may be gone by the next click.
                mark(command.toolkitQueueOperation, family)
                return true
            end
        end
    end

    function selection.cut(actor, target, callback, spec, object, variant, ...)
        local ok, episode = pcall(prepare, actor, target, callback, spec.mode)
        if not ok or not episode then return callback(actor, object, variant, ...) end
        if defer(episode, cuts, spec.operation, spec.deferredCheck, callback, object, variant) then return end
        return Toolkit.ActionQueueOperations.run(runEpisode, episode, callback, actor, object, variant)
    end

    function selection.clean(actor, target, callback, mode, check, ...)
        local square = target.square
        local ok, episode = pcall(prepare, actor, target, callback, mode)
        if not ok or not episode then return callback(actor, square, ...) end
        if defer(episode, cleaners, mode, check, callback, square) then return end
        return Toolkit.ActionQueueOperations.run(runEpisode, episode, callback, actor, square, ...)
    end

    function selection.clearAshes(actor, target, callback, worldobjects, player, pile, ...)
        local ok, episode = pcall(prepare, actor, target, callback, 'ashes')
        if not ok or not episode then return callback(worldobjects, player, pile, ...) end
        local function produce() return callback(worldobjects, player, pile) end
        local function check() return deferredAshCheck(episode, owned, enabled) end
        if defer(episode, ashes, 'clearAshes', check, produce) then return end
        return Toolkit.ActionQueueOperations.run(runEpisode, episode, callback, worldobjects, player, pile, ...)
    end

    function selection.shovelGround(actor, target, callback, cursor, ...)
        local ok, episode = pcall(prepare, actor, target, callback, 'ground')
        if not ok or not episode then return callback(cursor, ...) end
        local ready, produce = groundSelection(episode, owned, ...)
        if defer(episode, ground, 'shovelGround', function() return ready end, produce) then return end
        return Toolkit.ActionQueueOperations.run(runEpisode, episode, produce)
    end

    return selection
end

return Selection
