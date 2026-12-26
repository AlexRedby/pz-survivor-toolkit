-- Fill All and Add All use the stock one-can menu once per paid step.
-- Keep the original selection, but resolve the live item only at the head.
local Toolkit = PZSurvivorToolkit
local Proof = require 'PZSurvivorToolkit/SourceProof'
local Preparation = require 'PZSurvivorToolkit/ActionQueueToolPreparation'
local reference, matches = Preparation.reference, Preparation.matches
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
        local container = can:getContainer()
        local saved = reference(can)
        if not container or not policy.isCarriedContainer(container, actor) or ids[saved.id] then return end
        ids[saved.id] = true
        saved.source = container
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
        local can = saved.source:getItemById(saved.id)
        if matches(can, saved) and can:getContainer() == saved.source
            and batch.policy.isCarriedContainer(saved.source, actor) and batch.eligible(actor, object, can) then
            -- Pass the live Host replica to the native menu, retaining the selected identity and source.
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
            if queue.current ~= action or queue.queue[1] ~= action or not ops.isCommand(action)
                or action.toolkitQueueOperation.toolkitCancelled or actor:isDead() or actor:isAsleep()
                or getSpecificPlayer(batch.player) ~= actor or actor:getInventory() ~= batch.root or not enabled(actor)
                or batch.binding.current ~= batch.current or not batch.current()
                or object:getObjectIndex() < 0 or object:getSquare() ~= batch.square
                or previous and not settled(previous) then return end
            local target = nextTarget(batch)
            if not target then return end
            local episode = runCan(target, owner)
            if episode and batch.index < #batch.selected then stage(episode) end
        end, {}, {fields={toolkitWorldTarget=object, toolkitWorldOperation='device',
            toolkitActionLabel=getText(batch.binding.body == 'ISTakeFuel' and 'ContextMenu_FillAll' or 'ContextMenu_AddAll')}})
        ISTimedActionQueue.add(action)
    end
    return ops.run(stage)
end

return Batch
