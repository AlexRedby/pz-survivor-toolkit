-- Read the installed routing tables after startup. Do not construct actions or
-- run matches/inspect: those depend on an actual actor, operation and state.
local function source(callback)
    if type(getFilenameOfClosure) ~= 'function' then return false end
    local path = getFilenameOfClosure(callback)
    if type(path) ~= 'string' then return false end
    return path:gsub('\\', '/'):match('([^/]+%.lua)$') or false
end

local function capture(definitions)
    local rows, routed = {}, {}
    for action, ids in pairs(definitions.behaviorTypes) do
        for _, id in ipairs(ids) do
            assert(definitions.entries[id].behavior, 'orphan queue adapter')
            local types = routed[id] or {}
            assert(not types[action], 'duplicate queue adapter')
            types[action] = true
            routed[id] = types
        end
    end
    for id, entry in pairs(definitions.entries) do
        local behavior = entry.behavior
        if behavior then
            local types = {}
            for _, action in ipairs(behavior.types) do
                assert(routed[id][action], 'missing queue route')
                routed[id][action] = nil
                types[#types + 1] = action
            end
            for _ in pairs(routed[id]) do error('extra queue route') end
            table.sort(types)
            rows[#rows + 1] = {id=id, types=types, matches=source(behavior.matches), inspect=source(behavior.inspect)}
        end
    end
    table.sort(rows, function(a,b) return a.id < b.id end)
    local encode = require('QueueHealthEvents').encode
    for _, row in ipairs(rows) do print('[STARTUP_TEST] QUEUE_ADAPTER '..encode(row)) end
    print('[STARTUP_TEST] QUEUE_REGISTRY count='..#rows)
end

return {capture=capture}
