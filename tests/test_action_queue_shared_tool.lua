-- Keep the production SharedTool module alive while clearing the queue. Only
-- the test's outside observer gets Lua 5.1 weak values. Kahlua ignores __mode.
local root = ProjectRoot..'/PZSurvivorToolkit/42/media/lua/'
local queues = {}
local function yes() return true end
local env = setmetatable({
    ISTimedActionQueue = {queues=queues},
    PZSurvivorToolkit = {ActionQueueRazorProducer={owns=yes}, ActionQueueSettlement={earned=yes},
        ActionQueuePolicy={matchesNative=yes}},
    isClient = function() return false end,
    getFilenameOfClosure = NativeFilenameOfClosure or function(fn) return debug.getinfo(fn,'S').source end,
    setmetatable = function(value, meta)
        if meta and meta.__mode then return value end
        return setmetatable(value, meta)
    end,
}, {__index=_G})
local function loadModule(branch, name)
    return setfenv(assert(loadfile(root..branch..'/PZSurvivorToolkit/'..name..'.lua')), env)()
end
local proof = loadModule('shared', 'SourceProof')
local preparation = loadModule('client', 'ActionQueueToolPreparation')
env.require = function(name)
    if name == 'PZSurvivorToolkit/SourceProof' then return proof end
    if name == 'PZSurvivorToolkit/ActionQueueRowLink' then return loadModule('client', 'ActionQueueRowLink') end
    assert(name == 'PZSurvivorToolkit/ActionQueueToolPreparation')
    return preparation
end
local shared = loadModule('client', 'ActionQueueSharedTool')
local function copy(row)
    local result = {}
    for key, value in pairs(row) do result[key] = value end
    return result
end

local function retire(reset)
    local inventory, tool, actor = {}, {}, {}
    tool.getID = function() return 7 end
    tool.getFullType = function() return 'Base.Scissors' end
    tool.getContainer = function() return inventory end
    inventory.getItemById = function() return tool end
    actor.getPrimaryHandItem = function() return tool end
    actor.getInventory = function() return inventory end
    local first = {Type='ISTrimBeard', character=actor, item=tool, toolkitQueueOperation={}}
    local cleanup = {Type='ISQueueActionsAction', character=actor, toolkitQueueOperation=first.toolkitQueueOperation}
    local second = {Type='ISCutHair', character=actor, item=tool, hairStyle='Bald', maxTime=300, toolkitQueueOperation={}}
    local rows = {first, cleanup}
    local q = {current=first, queue=rows}
    function q:indexOf(row)
        for i, current in ipairs(rows) do if current == row then return i end end
    end
    queues[actor] = q
    shared.trackReturn({actor=actor, body=first, selection=preparation.reference(tool),
        loan={}, equipHandle={}, source=yes}, cleanup)
    rows[3] = second
    shared.trackUse({actor=actor, body=second, profile={body=second.Type, styleField='hairStyle'},
        style=second.hairStyle, source=yes})
    assert(shared.survivesCancel(q,first,cleanup,second), 'live loan lost its consumer')
    rows[3] = copy(second)
    assert(not shared.survivesCancel(q,first,cleanup,rows[3]), 'copied consumer claimed a loan')
    rows[3], rows[2] = second, copy(cleanup)
    assert(not shared.survivesCancel(q,first,rows[2],second), 'copied cleanup claimed a loan')
    rows[2] = cleanup
    if not reset then
        shared.beforeAdvance(q,first)
        assert(rows[2] == second and rows[3] == cleanup, 'live return did not follow its consumer')
        table.remove(rows,1)
        local impostor = copy(second)
        rows[1], q.current = impostor, impostor
        shared.interrupted(q,impostor)
        assert(rows[2] == cleanup, 'a copied stop link removed the real cleanup')
        rows[1], q.current = second, second
        shared.interrupted(q,second)
        assert(#rows == 1 and rows[1] == second, 'interrupted consumer lost its cleanup link')
    end
    queues[actor] = nil
    return setmetatable({first,cleanup,second,actor,tool,inventory}, {__mode='v'})
end
for _, reset in ipairs({false,true}) do
    local retired = retire(reset)
    collectgarbage('collect')
    collectgarbage('collect')
    assert(shared.beforeAdvance and not next(retired), 'SharedTool retained a retired grooming queue')
end
print('Shared grooming loans release retired rows even with strong module tables.')
