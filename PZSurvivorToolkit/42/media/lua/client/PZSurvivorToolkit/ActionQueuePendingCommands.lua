-- One waiting row owns a reviewed native producer until it reaches the head.
-- The producer and Settlement still own preparation, payment and cleanup.
local Toolkit = PZSurvivorToolkit
local Proof = require 'PZSurvivorToolkit/SourceProof'
local Pending = {}
local entries = setmetatable({}, {__mode='k'})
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

local function current(entry)
    local actor=entry.actor
    return Toolkit.ActionQueueOperations==entry.operations and entry.operations.isCommand==entry.isCommand
        and Toolkit.Settings.actionQueue() and Toolkit.Settings.automaticRestoration(actor)
        and getSpecificPlayer(actor:getPlayerNum())==actor and not actor:isDead() and not actor:isAsleep()
        and actor:getInventory()==entry.root and ISTimedActionQueue.queues[actor]==entry.queue
        and entry.current()
end

local function inspect(action)
    local entry=entries[action]
    if not entry or action.character~=entry.actor or action.addActionsFunction~=entry.start
        or action.action or action.started or action._isAddingActions or action.onFailFunc
        or action.additionalTest or action.additionalContext or action.retriggerLastAction or action.toolkitQueueLinked
        or entry.queue.current==action or not entry.isCommand(action) then return end
    for key,value in pairs(entry.fields) do if action[key]~=value then return end end
    if current(entry) then return entry.inspect() end
end

function Pending.enqueue(queue, fields, eligible, resources, run)
    local source=sources[fields.toolkitWorldOperation]
    if not source or not Proof.closure(eligible,source) or not Proof.closure(resources,source)
        or not Proof.closure(run,source) then return false end
    local definitions,actor=Toolkit.ActionQueueDefinitions,queue.character
    local operations=Toolkit.ActionQueueOperations
    if not definitions or not actor or not operations.commandConstructionTrusted() then return false end
    local entry={actor=actor,root=actor:getInventory(),queue=queue,operations=operations,isCommand=operations.isCommand,
        current=eligible,inspect=resources,fields=fields}
    if not current(entry) then return false end
    if not registered then
        definitions.registerBehavior('toolkit.pending-borrowed-command',{
            types={'ISQueueActionsAction'},
            matches=function(action) return entries[action]~=nil end,
            inspect=inspect,
        })
        registered=true
    end
    local function start(player)
        local action=queue.current
        if player~=actor or not action or action~=queue.queue[1] or entries[action]~=entry
            or not action._isAddingActions or action.addActionsFunction~=entry.start then return end
        entries[action]=nil
        if current(entry) then run() end
    end
    entry.start=start
    operations.run(function()
        local action=operations.command(actor,start,{}, {fields=fields})
        entries[action]=entry
        ISTimedActionQueue.add(action)
    end)
    return true
end

return Pending
