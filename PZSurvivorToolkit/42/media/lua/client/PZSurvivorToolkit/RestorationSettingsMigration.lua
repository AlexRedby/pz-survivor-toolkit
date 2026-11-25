local Migration = {}
local namespace = "PZSurvivorToolkit"
local specs = {
    {old = "UseContextMenu", id = "RestorationContextMenu", kind = "tickbox", default = true},
    {old = "ForceReequip", id = "ForceReequip", kind = "tickbox", default = false},
    {old = "RestoreOpeningOutputs", id = "RestoreOpeningOutputs", kind = "tickbox", default = false},
    {old = "RestoreDismantleOutputs", id = "RestoreDismantleOutputs", kind = "tickbox", default = false},
    {old = "DebugOutput", id = "RestorationDebugOutput", kind = "combobox", default = 1},
}

local function decode(kind, value)
    if kind == "tickbox" then
        if value == "true" then return true end
        if value == "false" then return false end
    elseif kind == "combobox" then
        local number = tonumber(value)
        if number == 1 or number == 2 or number == 3 then return number end
    end
end

local function savedValues(lines)
    local legacy, current = {}, {}
    for _, line in ipairs(lines) do
        -- Match the native split/last-valid-line rules, including ignored empty fields.
        local fields = {}
        for field in line:gmatch("[^|]+") do fields[#fields + 1] = field end
        for _, spec in ipairs(specs) do
            local old = fields[2] == "P4TidyUpMeister" and fields[3] == spec.old
            local own = fields[2] == namespace and fields[3] == spec.id
            if fields[1] == spec.kind and (old or own) then
                local value = decode(spec.kind, fields[4])
                if value ~= nil then (old and legacy or current)[spec.id] = value end
            end
        end
    end
    return legacy, current
end

function Migration.apply(options)
    local Storage = require "PZSurvivorToolkit/ModOptionsStorage"
    if not Storage.recover() then return false, "recovery" end
    local lines = Storage.readLines("ModOptions.ini")
    if not lines then return false, "options_read" end
    local legacy, current = savedValues(lines)
    local pending = false
    for _, spec in ipairs(specs) do
        if legacy[spec.id] ~= nil and current[spec.id] == nil then pending = true end
    end
    if not pending then return true, "unchanged" end
    local api = PZAPI and PZAPI.ModOptions
    if not api or api:getOptions(namespace) ~= options or type(api.load) ~= "function" then
        return false, "provider"
    end
    local handles = {}
    for _, spec in ipairs(specs) do
        local option = options:getOption(spec.id)
        if not option or option.type ~= spec.kind or type(option.setValue) ~= "function"
            or type(option.getValue) ~= "function" then return false, "option:" .. spec.id end
        handles[spec.id] = option
    end
    -- Boot precedes the main options panel's native load. Load every registered
    -- namespace and OtherOptions before any whole-file save, preserving absent mods.
    api:load()
    local expected = {}
    for _, spec in ipairs(specs) do
        local value = current[spec.id]
        if value == nil then value = legacy[spec.id] end
        if value == nil then value = spec.default end
        handles[spec.id]:setValue(value)
        expected[spec.kind .. "|" .. namespace .. "|" .. spec.id .. "|"] = tostring(value)
    end
    -- Presence of the saved Toolkit rows is the per-option migration decision.
    -- No marker can hide an incomplete save, and later Toolkit choices always win.
    if not Storage.save(expected) then return false, "options_save" end
    return true, "imported"
end

local installed
local function onBoot()
    local ok, applied, reason = pcall(Migration.apply, installed)
    if not ok or not applied then
        print("[PZSurvivorToolkit] Restoration settings not imported; retry next boot: "
            .. tostring(ok and reason or applied))
    end
end

function Migration.install(options)
    installed = options
    Events.OnGameBoot.Remove(onBoot)
    Events.OnGameBoot.Add(onBoot)
end

return Migration
