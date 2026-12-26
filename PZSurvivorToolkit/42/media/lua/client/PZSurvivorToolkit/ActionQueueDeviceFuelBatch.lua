-- Fill All and Add All use the stock one-can menu once per paid step.
-- Keep the original selection, but resolve the live item only at the head.
local Toolkit = PZSurvivorToolkit
local Proof = require 'PZSurvivorToolkit/SourceProof'
local Preparation = require 'PZSurvivorToolkit/ActionQueueToolPreparation'
local Batch = {}

function Batch.capture(source, actor, object, items, binding, player)
    local eligible, current = binding.batchEligible, binding.current
    local ops, policy = Toolkit.ActionQueueOperations, Toolkit.ActionQueuePolicy
    if not Proof.closure(eligible, source) or not Proof.closure(current, source)
        or not current() or binding.current ~= current
        or not ops.commandConstructionTrusted() then return end
    local root, square = actor:getInventory(), object:getSquare()
    local selected, ids = {}, {}
    for _, can in ipairs(items) do
        local saved = Preparation.fromSource(can)
        if not saved.source or not policy.isCarriedContainer(saved.source, actor) or ids[saved.id] then return end
        ids[saved.id] = true
        selected[#selected + 1] = saved
    end
    return {actor=actor, player=player, object=object, square=square, root=root, binding=binding,
        ops=ops, policy=policy, eligible=eligible, current=current, selected=selected, index=0}
end

local function nextTarget(batch)
    local actor, object = batch.actor, batch.object
    while batch.index < #batch.selected do
        batch.index = batch.index + 1
        local saved = batch.selected[batch.index]
        local can = Preparation.carriedItem(actor, batch.root, saved, batch.policy)
        if can and batch.eligible(actor, object, can) then
            return {actor=actor, object=object, square=batch.square, root=batch.root, item=can,
                id=saved.id, kind=saved.kind, source=saved.source, fluid=can:getFluidContainer()}
        end
    end
end

function Batch.run(batch, enabled, runCan, settled)
    local actor, object, ops = batch.actor, batch.object, batch.ops
    local queue = ISTimedActionQueue.getTimedActionQueue(actor)
    if not Toolkit.Settings.actionQueue() then Toolkit.ActionQueue.updateOperationState(queue) end
    -- Settlement needs a shared identity, without retaining the whole selection.
    local owner = {}
    local function stage(previous)
        local action
        action = ops.command(actor, function()
            local token, list, generation = action.toolkitQueueOperation, queue.queue, queue.toolkitOperationGeneration
            local function current()
                return token and not token.toolkitCancelled and action.toolkitQueueOperation == token
                    and ISTimedActionQueue.queues[actor] == queue and queue.character == actor
                    and queue.queue == list and queue.toolkitOperationGeneration == generation
                    and queue.current == action and list[1] == action and ops.isCommand(action)
            end
            if not current() or actor:isDead() or actor:isAsleep()
                or getSpecificPlayer(batch.player) ~= actor or actor:getInventory() ~= batch.root or not enabled(actor)
                or batch.binding.current ~= batch.current or not batch.current()
                or object:getObjectIndex() < 0 or object:getSquare() ~= batch.square
                or previous and not settled(previous) then return end
            local target = nextTarget(batch)
            if not target or not current() then return end
            -- Menu checks may reenter the queue. Recheck the exact can and
            -- command after the producer is bound, before it queues any work.
            local function ready()
                return actor:getInventory() == batch.root and object:getObjectIndex() >= 0
                    and object:getSquare() == batch.square and batch.binding.current == batch.current
                    and Preparation.atCarriedSource(actor, batch.root, target, batch.policy) and current()
            end
            local episode = runCan(target, owner, ready)
            if episode and batch.index < #batch.selected and current() then stage(episode) end
        end, {}, {fields={toolkitWorldTarget=object, toolkitWorldOperation='device',
            toolkitActionLabel=getText(batch.binding.body == 'ISTakeFuel' and 'ContextMenu_FillAll' or 'ContextMenu_AddAll')}})
        ISTimedActionQueue.add(action)
    end
    return ops.run(stage)
end

return Batch
