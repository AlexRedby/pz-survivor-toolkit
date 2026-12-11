-- Session-local, bounded first failures. Never retain callbacks, game objects or
-- arbitrary error values; even formatting/logging must not run their metamethods.
PZSurvivorToolkit = PZSurvivorToolkit or {}
local Diagnostics = {}
PZSurvivorToolkit.CompatibilityDiagnostics = Diagnostics
local kind, protectedCall, log = type, pcall, print
local sub, replace = string.sub, string.gsub
local records, seen = {}, {}
local limit = 64
local function token(value, maximum)
    if kind(value) ~= 'string' or value == '' then return end
    return (replace(sub(value, 1, maximum), '[^%w_.:-]', '_'))
end
function Diagnostics.failure(feature, phase, reason)
    feature, phase, reason = token(feature, 96), token(phase, 32), token(reason, 64)
    if not feature or not phase or not reason then return false end
    local key = feature .. '|' .. phase
    if seen[key] or #records >= limit then return false end
    seen[key] = true
    records[#records + 1] = {feature=feature, phase=phase, reason=reason}
    if kind(log) == 'function' then
        protectedCall(log, '[PZSurvivorToolkit] compatibility feature=' .. feature .. ' phase=' .. phase .. ' reason=' .. reason)
    end
    return true
end
function Diagnostics.snapshot()
    local result = {}
    for index, record in ipairs(records) do
        result[index] = {feature=record.feature, phase=record.phase, reason=record.reason}
    end
    return result
end
return Diagnostics
