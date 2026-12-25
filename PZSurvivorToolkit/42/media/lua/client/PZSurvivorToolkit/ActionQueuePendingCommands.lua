-- One waiting row owns a reviewed native producer until it reaches the head.
-- The producer and Settlement still own preparation, payment and cleanup.
local Toolkit = PZSurvivorToolkit
local Proof = require 'PZSurvivorToolkit/SourceProof'
local Pending = {}
local RowLink = require 'PZSurvivorToolkit/ActionQueueRowLink'
local entries = RowLink.new()
local fromSource = RowLink.fromSource
local sources = {
    installWeaponUpgrade='ActionQueueWeaponUpgrades.lua',
    removeWeaponUpgrade='ActionQueueWeaponUpgrades.lua',
    inventoryRepair='ActionQueueInventoryRepair.lua',
}
local registered

function Pending.waitingQueue(actor)
    local queue=ISTimedActionQueue.queues[actor]
    local operations=Toolkit.ActionQueueOperations
    if Toolkit.Settings.actionQueue() and queue and #queue.queue>0
        and operations and operations.commandConstructionTrusted() then return queue end
end

-- Waiting commands read exact items and their carrying bags. Producers
-- supply late selectors, hand usage and output types separately.
function Pending.resources(policy, selections)
    local contract={knownInputs=true,items={},itemTypes={},targets={},
        deferred=true,cancelWaiting=true,waitingOrder=true}
    local sources={}
    for _,saved in ipairs(selections) do
        contract.items[saved.id],contract.itemTypes[saved.kind]=true,true
        local source=saved.source
        if source and not sources[source] then
            sources[source]=true
            policy.addContainerResources(contract,source)
        end
    end
    return contract
end

local function current(entry)
    local actor=entry.actor
    return Toolkit.ActionQueueOperations==entry.operations and entry.operations.isCommand==entry.isCommand
        and Toolkit.Settings.actionQueue() and Toolkit.Settings.automaticRestoration(actor)
        and getSpecificPlayer(actor:getPlayerNum())==actor and not actor:isDead() and not actor:isAsleep()
        and actor:getInventory()==entry.root and ISTimedActionQueue.queues[actor]==entry.queue
        and entry.current()
end

local function matches(entry,action)
    if action.character~=entry.actor or action.addActionsFunction~=entry.start or action.onFailFunc
        or action.additionalTest or action.additionalContext or action.retriggerLastAction or action.toolkitQueueLinked
        or not entry.isCommand(action) then return false end
    for key,value in pairs(entry.fields) do if action[key]~=value then return false end end
    return true
end

local function inspect(action)
    local entry=entries.get(action)
    if entry and not action.action and not action.started and not action._isAddingActions
        and entry.queue.current~=action and matches(entry,action) and current(entry) and entries.attached(action,entry) then
        return entry.inspect()
    end
end

function Pending.enqueue(queue, fields, eligible, resources, run, ready)
    local source=sources[fields.toolkitWorldOperation]
    if not source or not fromSource(eligible,source) or not fromSource(resources,source)
        or not fromSource(run,source) or ready~=nil and not fromSource(ready,source) then return false end
    local definitions,actor=Toolkit.ActionQueueDefinitions,queue.character
    local operations=Toolkit.ActionQueueOperations
    if not definitions or not actor or not operations.commandConstructionTrusted() then return false end
    local expand=operations.performNativeContinuation
    if not Proof.closure(expand,'ActionQueueOperations.lua') then return false end
    local entry={actor=actor,root=actor:getInventory(),queue=queue,operations=operations,isCommand=operations.isCommand,
        current=eligible,inspect=resources,fields=fields}
    if not current(entry) then return false end
    if not registered then
        definitions.registerBehavior('toolkit.pending-borrowed-command',{
            types={'ISQueueActionsAction'},
            matches=function(action) return entries.get(action)~=nil end,
            inspect=inspect,
        })
        registered=true
    end
    local function start(player)
        local action=queue.current
        if player~=actor or not action or action~=queue.queue[1]
            or not action._isAddingActions or action.addActionsFunction~=entry.start then return end
        if not entries.remove(action,entry) then return end
        local token=action.toolkitQueueOperation
        if not action.action or type(token)~='table' or token.toolkitCancelled or not matches(entry,action)
            or operations.performNativeContinuation~=expand or ISTimedActionQueue.queues[actor]~=queue then return end
        -- Keep the native insertion guard through the menu's own lookups.
        -- A producer can lose the queue even after its last eligibility check.
        expand(action,function()
            if not current(entry) then return end
            if ready and (not ready() or not current(entry)) then return end
            if ISTimedActionQueue.queues[actor]==queue and queue.character==actor
                and queue.current==action and queue.queue[1]==action and action._isAddingActions
                and action.toolkitQueueOperation==token and not token.toolkitCancelled
                and matches(entry,action) then run() end
        end)
    end
    entry.start=start
    operations.run(function()
        local action=operations.command(actor,start,{}, {fields=fields})
        entries.bind(action,entry)
        ISTimedActionQueue.add(action)
    end)
    return true
end

return Pending
