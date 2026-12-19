-- The pending module and SourceProof outlive a removed command. Use strong
-- tables in both modules, as in Kahlua, with only an outside Lua 5.1 probe.
local root = ProjectRoot..'/PZSurvivorToolkit/42/media/lua/'
local queues, behavior = {}
local function yes() return true end
local function named(source, file)
    return assert(loadstring(source, '@/fixture/'..file))()
end
local ops = {
    commandConstructionTrusted=yes, isCommand=yes,
    command=function(actor, run, _, options)
        local fields=options.fields
        return {character=actor, addActionsFunction=run, toolkitWorldOperation=fields.toolkitWorldOperation,
            item=fields.item, toolkitQueueOperation={}}
    end,
    run=function(fn) fn() end,
    performNativeContinuation=named('return function(_,run) run() end','ActionQueueOperations.lua')
}
local env = setmetatable({
    getFilenameOfClosure=NativeFilenameOfClosure or function(fn) return debug.getinfo(fn,'S').source end,
    setmetatable=function(value, meta)
        if meta and meta.__mode then return value end
        return setmetatable(value,meta)
    end,
    PZSurvivorToolkit={
        ActionQueueOperations=ops, Settings={actionQueue=yes,automaticRestoration=yes},
        ActionQueueDefinitions={registerBehavior=function(_,b) behavior=b end}
    },
    ISTimedActionQueue={queues=queues,add=function(row) table.insert(queues[row.character].queue,row) end},
    getSpecificPlayer=function() return next(queues) end
}, {__index=_G})
local function loadModule(branch, name)
    return setfenv(assert(loadfile(root..branch..'/PZSurvivorToolkit/'..name..'.lua')),env)()
end
local proof=loadModule('shared','SourceProof')
env.require=function(name)
    if name=='PZSurvivorToolkit/SourceProof' then return proof end
    assert(name=='PZSurvivorToolkit/ActionQueueRowLink')
    return loadModule('client','ActionQueueRowLink')
end
local pending=loadModule('client','ActionQueuePendingCommands')
local callbacks=named([[
    return function(item)
        return function() return item.live end, function() return item end,
            function() item.calls=item.calls+1 end, function() return item.ready end
    end
]], 'ActionQueueInventoryRepair.lua')

local function retire(start)
    local item, inventory = {calls=0,live=true,ready=true}, {}
    local actor={getInventory=function()return inventory end, getPlayerNum=function()return 0 end,
        isDead=function()return false end, isAsleep=function()return false end}
    local queue={character=actor, current={}, queue={}}
    queues[actor]=queue
    local fields={toolkitWorldOperation='inventoryRepair',item=item}
    local eligible, resources, run, ready=callbacks(item)
    assert(not pending.enqueue(queue,fields,eligible,resources,yes,ready) and #queue.queue==0,
        'an unrelated producer bypassed the command source check')
    assert(pending.enqueue(queue,fields,eligible,resources,run,ready))
    local row=queue.queue[1]
    assert(behavior.matches(row) and behavior.inspect(row)==item)
    local copied={}
    for key,value in pairs(row) do copied[key]=value end
    assert(not behavior.matches(copied) and not behavior.inspect(copied),'copied row acquired a waiting repair')
    if start then
        -- A copied command can carry the authentic start callback. It must
        -- neither execute nor consume the real row's single-use registration.
        queue.current, queue.queue[1], copied.action, copied._isAddingActions=copied, copied, {}, true
        copied.addActionsFunction(actor)
        queue.current, queue.queue[1]=nil,row
        assert(item.calls==0 and behavior.inspect(row)==item, 'copied start consumed the real command')
        queue.current, row.action, row._isAddingActions=row, {}, true
        row.addActionsFunction(actor)
        row.addActionsFunction(actor)
        assert(not behavior.matches(row) and item.calls==1, 'a command expanded more than once')
    end
    queue.current, queue.queue, queues[actor]=nil, {}, nil
    return setmetatable({item=item, row=row, actor=actor, queue=queue}, {__mode='v'})
end
for _,start in ipairs({false,true}) do
    local old=retire(start)
    collectgarbage('collect')
    collectgarbage('collect')
    assert(behavior.inspect and pending.enqueue and not next(old),
        'retired command or producer retained after '..(start and 'execution' or 'cancellation')..': '..tostring(next(old)))
end
print('Pending commands own exact rows and release their inputs on removal and completion.')
