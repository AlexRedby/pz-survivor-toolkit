-- Kahlua ignores weak-table modes. Keep a link on the action that owns it
-- so the queue, actor and items can be collected even after a silent reset.
local RowLink = {}
local filename, raw, equal, call = getFilenameOfClosure, rawget, rawequal, pcall

-- Proof.closure caches its argument. A short-lived seal or producer can
-- capture an entire queue through its upvalues, so check it without caching.
local function fromSource(callback, source)
    if type(callback) ~= 'function' or type(filename) ~= 'function' or filename ~= getFilenameOfClosure then return false end
    local ok, path = call(filename, callback)
    return ok and type(path) == 'string' and path:match('([^/\\]+)$') == source
        and filename == getFilenameOfClosure
end
RowLink.fromSource = fromSource

function RowLink.new()
    local slot, nonce, owner = {}, {}, {}

    -- Use a fresh private record per row. Keep functions off the native
    -- action itself, and reject even an exact shallow copy of the action.
    local function bind(row, link)
        local ticket = {}
        ticket[slot] = function(key, candidate, proof)
            if equal(key, nonce) and equal(candidate, row) and equal(proof, ticket) then return link end
        end
        link[owner], link[slot], link[nonce] = row, ticket, ticket[slot]
        row[slot] = ticket
    end

    -- Recheck only identities after reentrant source or inventory lookups.
    local function attached(row, link)
        local ticket = link[slot]
        return ticket ~= nil and equal(link[owner], row) and equal(raw(row, slot), ticket)
            and getmetatable(ticket) == nil and equal(raw(ticket, slot), link[nonce])
    end

    local function get(row)
        local ticket = type(row) == 'table' and raw(row, slot)
        if type(ticket) ~= 'table' or getmetatable(ticket) ~= nil then return end
        local seal = raw(ticket, slot)
        if not fromSource(seal, 'ActionQueueRowLink.lua') or not equal(raw(row, slot), ticket)
            or getmetatable(ticket) ~= nil or not equal(raw(ticket, slot), seal) then return end
        local valid, link = call(seal, nonce, row, ticket)
        if valid and type(link) == 'table' and attached(row, link) then return link end
    end

    local function remove(row, link)
        if not attached(row, link) then return false end
        row[slot] = nil
        link[owner], link[slot], link[nonce] = nil, nil, nil
        return true
    end

    return {bind=bind, get=get, attached=attached, remove=remove}
end

return RowLink
