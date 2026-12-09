local Codec = require "PZSurvivorToolkit/QuartermasterPresetCodec"
local Snapshots = require "PZSurvivorToolkit/SettingsSnapshots"
local TextFile = require "PZSurvivorToolkit/TextFile"
local Storage = {}
local legacy = {"QuartermasterPresets.txt", "PZSTQuartermasterTagRules.txt"}
local MAGIC, LIMIT = "PZST_QM", 8000000

local function lines(text)
    local result = {}
    for line in (text:gsub("\n$", "") .. "\n"):gmatch("(.-)\n") do result[#result + 1] = line end
    return result
end

local function parse(values, slot)
    if #values == 0 then return end
    local version = values[1]:match("^" .. MAGIC .. "|([^|]+)|")
    if version and version ~= "1" then error("Unsupported Quartermaster snapshot version") end
    local generation, nativeCount, rulesCount = values[1]:match("^" .. MAGIC .. "|1|(%d+)|(%d+)|(%d+)$")
    generation, nativeCount, rulesCount = tonumber(generation), tonumber(nativeCount), tonumber(rulesCount)
    if not nativeCount or not rulesCount or nativeCount < 1 or rulesCount < 1
        or nativeCount + rulesCount + 2 ~= #values or not Snapshots.sealed(values, generation, LIMIT) then return end
    local native, rules = {}, {}
    for index = 2, #values - 1 do
        local section = index <= nativeCount + 1 and native or rules
        section[#section + 1] = values[index]
    end
    local nativeText, rulesText = table.concat(native, "\n"), table.concat(rules, "\n")
    local presets, nativeVersion = Codec.decode(nativeText)
    local tags, rulesVersion = Codec.decode(rulesText)
    if (nativeVersion ~= 2 and nativeVersion ~= 3) or (rulesVersion ~= 2 and rulesVersion ~= 3) then error("Invalid snapshot payload version") end
    return {native = presets, rules = tags, nativeVersion = nativeVersion, generation = generation, slot = slot}
end

local store = {
    files = {"PZSTQuartermasterPresets_a.txt", "PZSTQuartermasterPresets_b.txt"},
    limit = LIMIT,
    parse = parse,
    conflict = "Conflicting Quartermaster snapshots",
    corrupt = "No valid Quartermaster snapshot; existing files retained",
    invalidText = "Quartermaster presets exceed storage limit or contain invalid text",
    tooLarge = "Quartermaster presets exceed storage limit",
    verificationFailed = "Quartermaster snapshot verification failed",
}

function Storage.load()
    if isClient() or isServer() then error("Quartermaster file storage is single-player only") end
    local chosen, interrupted = Snapshots.load(store)
    if chosen then return chosen end
    -- A failed first write has no other slot yet; the untouched legacy pair is its prior snapshot.
    if interrupted then print("[PZSurvivorToolkit] Recovering Quartermaster presets from the retained legacy pair") end
    local native, version = Codec.decode(table.concat(TextFile.readLines(legacy[1], LIMIT), "\n"))
    return {native = native, nativeVersion = version,
        rules = Codec.decode(table.concat(TextFile.readLines(legacy[2], LIMIT), "\n")), generation = 0, slot = 2}
end

function Storage.save(previous, native, rules)
    local current = Storage.load()
    if current.generation ~= previous.generation or current.slot ~= previous.slot
        or current.nativeVersion ~= previous.nativeVersion
        or Codec.encode(current.native) ~= Codec.encode(previous.native)
        or Codec.encode(current.rules) ~= Codec.encode(previous.rules) then error("Quartermaster presets changed; reload required") end
    local generation = Snapshots.nextGeneration(current, "Quartermaster snapshot sequence exhausted")
    local nativeLines, rulesLines = lines(Codec.encode(native)), lines(Codec.encode(rules))
    local body = {MAGIC .. "|1|" .. generation .. "|" .. #nativeLines .. "|" .. #rulesLines}
    for _, line in ipairs(nativeLines) do body[#body + 1] = line end
    for _, line in ipairs(rulesLines) do body[#body + 1] = line end
    return Snapshots.save(store, current, generation, body)
end

return Storage
