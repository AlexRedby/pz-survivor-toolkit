local C = require "PZSurvivorToolkit/TagCustomization"
local Access = require "PZSurvivorToolkit/ItemAccess"
local Client = {}
PZSurvivorToolkit.TagCustomizationClient = Client
local sequence = 0
local REQUEST_TIMEOUT_MS = 10000
local pending = {}
local nextRefreshAt = 0
local inWorld = true
local itemRevisionKey, worldSession = {}, {}
local function finish(callback, status, payload)
    if type(callback) == "function" then pcall(callback, status, payload) end
end
local function reject(callback, reason)
    finish(callback, "rejected", {status="rejected",reason=reason,revision=C.getRevision()})
end
local function complete(number, status, payload)
    local saved = pending[number]
    if not saved then return end
    pending[number] = nil
    finish(saved.callback, status, payload or {request=number,status=status,revision=C.getRevision()})
end
local function pendingFailure(saved, now)
    if not inWorld or not isClient() or getSpecificPlayer(saved.playerNum) ~= saved.actor or saved.actor:isDead() then
        return "session_changed"
    end
    if now >= saved.deadline then return "timeout" end
end
local function expireRequests()
    local outcomes, now
    for number, saved in pairs(pending) do
        now = now or getTimestampMs()
        local status = pendingFailure(saved, now)
        if status then
            outcomes = outcomes or {}
            outcomes[number] = status
        end
    end
    if not outcomes then return end
    local refresh = false
    for number, status in pairs(outcomes) do
        complete(number, status)
        if status == "timeout" then refresh = true end
    end
    if refresh then Client.refresh() end
end
C.onChange(function()
    for playerNum = 0, getNumActivePlayers() - 1 do
        for _, getter in pairs({getPlayerInventory, getPlayerLoot}) do
            if type(getter) == "function" then
                local page = getter(playerNum)
                if page and page.inventoryPane then page.inventoryPane:refreshContainer() end
            end
        end
    end
end)
local function request(playerNum, command, args, callback, baseRevision)
    local player = getSpecificPlayer(playerNum)
    if not inWorld or not player or player:isDead() or not C.synced() then return reject(callback, "not ready") end
    -- Never reuse numbers when a local slot or online ID is recycled.
    local number = sequence + 1
    if number > 2147483647 then return reject(callback, "request limit") end
    local revision = baseRevision == nil and C.getRevision() or baseRevision
    if not C.integer(revision) or revision < 0 then return reject(callback, "invalid revision") end
    sequence = number
    args.request, args.baseRevision = number, revision
    if isClient() then
        pending[number] = {callback=callback, actor=player, playerNum=playerNum, deadline=getTimestampMs()+REQUEST_TIMEOUT_MS}
        if not pcall(sendClientCommand, player, C.MODULE, command, args) then
            complete(number, "failed")
            return
        end
    else
        local authority = require "PZSurvivorToolkit/TagCustomizationAuthority"
        local status, payload = authority.applyRequest(player, command, args)
        finish(callback, status, payload)
    end
    return number
end
function Client.edit(playerNum, id, definition, callback, baseRevision)
    if id ~= nil and not C.isValidId(id) then return reject(callback, "invalid id") end
    id = C.canonicalId(id)
    if definition ~= false and not C.normalizeDefinition(definition, true) then return reject(callback, "invalid definition") end
    return request(playerNum, "Edit", {id=id,definition=C.copy(definition)}, callback, baseRevision)
end
function Client.assign(playerNum, items, scope, changes, reset, callback, baseRevision)
    if scope ~= "type" and scope ~= "item" or type(reset) ~= "boolean" then return reject(callback, "invalid scope") end
    local clean = C.normalizeChanges(changes)
    if not clean or type(items) ~= "table" then return reject(callback, "invalid changes or selection") end
    local player = getSpecificPlayer(playerNum)
    if not player or player:isDead() then return reject(callback, "not ready") end
    local locators, seen, count = {}, {}, 0
    for index in pairs(items) do
        count = count + 1
        if count > C.MAX_ITEMS or not C.integer(index, C.MAX_ITEMS) or index < 1 then return reject(callback, "selection limit") end
    end
    for index = 1, count do
        local item = items[index]
        if not item then return reject(callback, "sparse selection") end
        if not seen[item] then
            local ok, locator = pcall(Access.locate, item, player)
            if not ok or not Access.validLocator(locator) then return reject(callback, "item unavailable") end
            locators[#locators + 1], seen[item] = locator, true
        end
    end
    if #locators == 0 then return reject(callback, "empty selection") end
    return request(playerNum, "Assign", {scope=scope,items=locators,changes=clean,reset=reset}, callback, baseRevision)
end
function Client.onChange(fn) C.onChange(fn) end
local function refreshPlayer(player)
    pcall(sendClientCommand, player, C.MODULE, "Refresh", {})
end
function Client.refresh()
    if not inWorld then return end
    if not isClient() then C.changed({revision=C.getRevision()}); return end
    for playerNum = 0, getNumActivePlayers() - 1 do
        local player = getSpecificPlayer(playerNum)
        if player and not player:isDead() then refreshPlayer(player) end
    end
end
local function validRows(rows)
    if type(rows) ~= "table" then return end
    local out, count = {}, 0
    for index in pairs(rows) do
        count = count + 1
        if count > C.MAX_ITEMS or not C.integer(index, C.MAX_ITEMS) or index < 1 then return end
    end
    for index = 1, count do
        local row = rows[index]
        if type(row) ~= "table" or not Access.validLocator(row.locator) then return end
        for key in pairs(row) do if key ~= "locator" and key ~= "delta" then return end end
        local delta = C.normalizeChanges(row.delta, true)
        if not delta then return end
        out[index] = {locator=row.locator, delta=delta}
    end
    return out
end
local function applyDelta(item, delta, revision)
    local data = item:getModData()
    local metadata = getmetatable(data)
    local record = type(metadata) == "table" and metadata[itemRevisionKey]
    if record and record.session == worldSession and record.revision >= revision then return false end
    if not record then
        -- Native ModData serialization copies entries, so the metatable follows
        -- this live item without travelling in saves or item sync packets.
        local own = {}
        if type(metadata) == "table" then
            for key, value in pairs(metadata) do own[key] = value end
        end
        if not pcall(setmetatable, data, own) then return false end
        metadata = own
    end
    data[C.FIELD] = C.hasEntries(delta) and C.copy(delta) or nil
    metadata[itemRevisionKey] = {session=worldSession,revision=revision}
    return true
end
function Client.receive(command, args)
    if not inWorld or not isClient() or type(args) ~= "table" then return end
    if command == "Result" then
        if not C.integer(args.request) or (args.status ~= "accepted" and args.status ~= "conflict" and args.status ~= "rejected") then return end
        local saved = pending[args.request]
        if not saved then return end
        local failure = pendingFailure(saved, getTimestampMs())
        if failure then
            complete(args.request, failure)
            if failure == "timeout" then Client.refresh() end
        elseif args.owner == nil or saved.actor:getOnlineID() == args.owner then complete(args.request, args.status, args) end
        return
    end
    if command ~= "State" then return end
    local rows = validRows(args.items or {})
    if not rows or #rows > 0 and not C.integer(args.owner, 32767) then return end
    -- An older catalog can still carry the first State for a different loose world
    -- item. Per-item revisions keep that update without rolling back known edits.
    local catalogChanged, revision = C.receive(args.catalog, true)
    if revision == nil then return end
    local applied = {}
    for playerNum = 0, getNumActivePlayers() - 1 do
        local player = getSpecificPlayer(playerNum)
        if player then
            for _, row in ipairs(rows) do
                if not row.locator.inv or player:getOnlineID() == args.owner then
                    local ok, item = pcall(Access.resolve, player, row.locator)
                    if ok and item then
                        local located, exact = pcall(Access.sameLocation, item, player, row.locator)
                        if located and exact then
                            local written, changed = pcall(applyDelta, item, row.delta, revision)
                            if written and changed then applied[#applied + 1] = row end
                        end
                    end
                end
            end
        end
    end
    if catalogChanged or #applied > 0 then C.changed({revision=C.getRevision(),items=applied,owner=args.owner}) end
end
Events.OnServerCommand.Add(function(module, command, args)
    if module == C.MODULE then Client.receive(command, args) end
end)
Events.OnReceiveGlobalModData.Add(function(key, value)
    if inWorld and key == C.MODULE and isClient() then C.receive(value) end
end)
local function resetSession()
    nextRefreshAt = 0
    local previous = pending
    pending, worldSession = {}, {}
    C.resetReceived()
    for number, saved in pairs(previous) do
        finish(saved.callback, "session_changed", {request=number,status="session_changed",revision=C.getRevision()})
    end
end
local function leaveWorld()
    if not inWorld then return end
    inWorld = false
    resetSession()
end
Events.OnGameStart.Add(function()
    inWorld = false
    resetSession()
    inWorld = true
    Client.refresh()
end)
Events.OnCreatePlayer.Add(function()
    expireRequests()
    Client.refresh()
end)
if Events.OnDisconnect then Events.OnDisconnect.Add(leaveWorld) end
if Events.OnMainMenuEnter then Events.OnMainMenuEnter.Add(leaveWorld) end
if Events.OnGameExit then Events.OnGameExit.Add(leaveWorld) end
local pendingTick = Events.OnTickEvenPaused or Events.OnTick
pendingTick.Add(expireRequests)
-- Early create/start events can precede native player admission. Keep catalog
-- readiness independent of that one-shot event order, with one read per second.
Events.OnTick.Add(function()
    if not inWorld or not isClient() or C.synced() then return end
    local now = getTimestampMs()
    if now < nextRefreshAt then return end
    nextRefreshAt = now + 1000
    for playerNum = 0, getNumActivePlayers() - 1 do
        local player = getSpecificPlayer(playerNum)
        if player and not player:isDead() and player:getCurrentSquare() then
            refreshPlayer(player)
        end
    end
end)
return Client
