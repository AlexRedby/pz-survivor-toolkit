local Snapshots = require "PZSurvivorToolkit/SettingsSnapshots"
local TextFile = require "PZSurvivorToolkit/TextFile"
local Storage = {}
local legacy = "PZSurvivorToolkit_ContextMenus.ini"
local MAGIC, LIMIT, MAX_LINE = "PZST_CONTEXT", 20000000, 8192

local function parse(values, slot)
    if #values == 0 then return end
    local version = values[1]:match("^" .. MAGIC .. "|([^|]+)")
    if version and version ~= "1" and version ~= "2" then error("Unsupported context menu profile snapshot version") end
    local generation, count = values[1]:match("^" .. MAGIC .. "|[12]|(%d+)|(%d+)$")
    generation, count = tonumber(generation), tonumber(count)
    if not count or count + 2 ~= #values or not Snapshots.sealed(values, generation, LIMIT) then return end
    local lines = {}
    for index = 2, #values - 1 do lines[#lines + 1] = values[index] end
    return {lines = lines, version = tonumber(version), generation = generation, slot = slot}
end

local store = {
    files = {"PZSurvivorToolkit_ContextMenus_a.txt", "PZSurvivorToolkit_ContextMenus_b.txt"},
    limit = LIMIT,
    maxLine = MAX_LINE,
    parse = parse,
    conflict = "Conflicting context menu profile snapshots",
    corrupt = "No valid context menu profile snapshot; files retained",
    invalidText = "Invalid context menu profile text or storage limit",
    tooLarge = "Context menu profile exceeds storage limit",
    verificationFailed = "Context menu profile verification failed",
}

function Storage.load()
    local chosen = Snapshots.load(store)
    if chosen then return chosen end
    -- The untouched legacy file is the prior snapshot when the first migration write is interrupted.
    -- Legacy parsing skips oversized records so valid later preferences survive.
    return {lines = TextFile.readLines(legacy, LIMIT), version = 1, generation = 0, slot = 2}
end

function Storage.save(previous, lines, version)
    version = version or 1
    if version ~= 1 and version ~= 2 then error("Unsupported context menu profile snapshot version") end
    local current = Storage.load()
    if type(previous) ~= "table" or current.generation ~= previous.generation
        or current.slot ~= previous.slot or not Snapshots.sameLines(current.lines, previous.lines) then
        error("Context menu profile changed; reload required")
    end
    local generation = Snapshots.nextGeneration(current, "Context menu profile sequence exhausted")
    if type(lines) ~= "table" then error("Invalid context menu profile records") end
    local count, size = 0, 0
    for index, line in pairs(lines) do
        if type(index) ~= "number" or index < 1 or index > #lines or index ~= math.floor(index)
            or type(line) ~= "string" or #line > MAX_LINE or line:find("[\r\n]") then
            error("Invalid context menu profile record")
        end
        count, size = count + 1, size + #line + 1
        if size > LIMIT then error(store.tooLarge) end
    end
    if count ~= #lines then error("Sparse context menu profile records") end
    local body = {string.format("%s|%d|%d|%d", MAGIC, version, generation, count)}
    for _, line in ipairs(lines) do body[#body + 1] = line end
    return Snapshots.save(store, current, generation, body)
end

return Storage
