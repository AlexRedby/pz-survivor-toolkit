if isClient() then return end

local Sessions = {}
local sessions = {}

local function current(slot, server)
    if server then return getPlayerByOnlineID(slot) end
    if slot >= 0 and slot < getNumActivePlayers() then return getSpecificPlayer(slot) end
end

local function prune()
    local server = isServer()
    local stale
    for slot, session in pairs(sessions) do
        if session.server ~= server or current(slot, server) ~= session.actor then
            stale = stale or {}
            stale[#stale + 1] = slot
        end
    end
    if stale then for _, slot in ipairs(stale) do sessions[slot] = nil end end
end

function Sessions.claim(actor, channel, request)
    -- Native commands resolve their actor from the sending connection. Recheck
    -- membership here too: a late command cannot revive a retired actor session.
    local server = isServer()
    local slot = server and actor:getOnlineID() or actor:getPlayerNum()
    local live = current(slot, server)
    local session = sessions[slot]
    if session and (session.server ~= server or session.actor ~= live) then
        sessions[slot], session = nil, nil
    end
    if live ~= actor then return false, "unavailable actor" end
    if not session then
        session = {actor=actor, server=server, requests={}}
        sessions[slot] = session
    end
    if request <= (session.requests[channel] or 0) then return false, "replayed request" end
    session.requests[channel] = request
    return true
end

local function reset() sessions = {} end
-- Kahlua does not collect weak keys. Keep only the actors currently owned by
-- the game, including while paused, and clear the last world on menu entry.
Events.OnTickEvenPaused.Add(prune)
Events.OnMainMenuEnter.Add(reset)
Events.OnInitGlobalModData.Add(reset)

return Sessions
