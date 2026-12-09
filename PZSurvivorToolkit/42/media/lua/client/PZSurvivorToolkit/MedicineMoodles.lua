require "PZSurvivorToolkit/Settings"
if not getActivatedMods():contains("MoodleFramework") then return end
if getActivatedMods():contains("MedicineMoodlesB42") then
    if not PZSurvivorToolkit.medicineLegacyWarning then
        print("[PZSurvivorToolkit] MedicineMoodlesB42 is active; Toolkit medicine indicators are disabled to avoid duplicates.")
        PZSurvivorToolkit.medicineLegacyWarning = true
    end
    return
end
if PZSurvivorToolkit.MedicineMoodles then return end
require "MF_ISMoodle"
local Effects = require "PZSurvivorToolkit/MedicineEffects"
local Toolkit = PZSurvivorToolkit
local Medicine = {states = {}, sequence = 0, names = {}}
Toolkit.MedicineMoodles = Medicine
local presented = {}
local medicines = {
    Antibiotics = {50, "Base.Antibiotics"}, Antidepressants = {6600, "Base.PillsAntiDep"},
    BetaBlockers = {6600, "Base.PillsBeta"}, Painkillers = {5400, "Base.Pills"},
    SleepingTablets = {6600, "Base.PillsSleepingTablets"}, LemonGrass = {280, "Base.LemonGrass", "LemonGrassCooldown"},
}
local herbs = {BlackSage = {7, "Base.BlackSage"}, CommonMallow = {5, "Base.CommonMallow"}}

local function setup(moodle, name, spec)
    -- Zero is neutral; positive remaining pools are beneficial, negative values mark cooldown/waiting.
    moodle:setThresholds(-0.7, -0.4, -0.1, -0.000001, 0.000001, 0.1, 0.4, 0.7)
    moodle:setValue(0)
    local item = getScriptManager():getItem(spec[2])
    if item then
        for kind = 1, 2 do for level = 1, 4 do
            moodle:setTitle(kind, level, herbs[name]
                and getText("UI_PZSurvivorToolkit_medicine_" .. name) or item:getDisplayName())
            moodle:setPicture(kind, level, item:getNormalTexture())
        end end
    end
    moodle.toolkitMedicineSetup = true
end

local function updateMoodles(player, num, group, values)
    for name, spec in pairs(group) do
        local moodle = MF.getMoodle(Medicine.names[name], num)
        if not moodle or moodle.char ~= player then
            moodle = MF.ISMoodle:new(Medicine.names[name], player)
        end
        if not moodle.toolkitMedicineSetup then setup(moodle, name, spec) end
        local remaining = values and values[spec[3] or name]
        local value = type(remaining) == "number" and remaining / spec[1] or 0
        local shown, kind = value, 1
        if name == "Antidepressants" and value >= 1 then
            shown, kind = -0.05, 2
        elseif name == "LemonGrass" then
            shown, kind = -value, 2
        end
        if moodle:getValue() ~= shown then moodle:setValue(shown) end
        local level = values and moodle:getLevel() or 0
        if level > 0 then
            local description
            if name == "Antidepressants" and value >= 1 then
                description = getText("UI_PZSurvivorToolkit_medicine_pending")
            elseif name == "LemonGrass" then
                description = getText("UI_PZSurvivorToolkit_medicine_cooldown", round(value * 100))
            else
                description = getText("IGUI_RemainingPercent", round(value * 100))
                if name == "SleepingTablets" and value > 0 and values.SleepingIntensity > 0 then
                    description = getText("IGUI_climate_intensity") .. ": " .. round(values.SleepingIntensity / 0.1, 2)
                        .. " / " .. description
                end
            end
            if moodle:getDescription(kind, level) ~= description then
                moodle:setDescription(kind, level, description)
            end
        end
    end
end

local function poll(player, num, state, now)
    if not state then state = {player = player, lastPoll = -1000}; Medicine.states[num] = state end
    if now - state.lastPoll < 1000 or state.request and now - state.lastPoll < 5000 then return end
    Medicine.sequence = Medicine.sequence % 2147483647 + 1
    state.request, state.lastPoll = Medicine.sequence, now
    sendClientCommand(player, "PZSurvivorToolkitMedicine", "Read", {request = state.request})
end

local function update(player, creating)
    if not player or not player:isLocalPlayer() then return end
    local num, dead, multiplayer = player:getPlayerNum(), player:isDead(), isClient()
    local medicineEnabled, herbsEnabled = Toolkit.Settings.medicineMoodleSync(), Toolkit.Settings.medicineHerbs()
    medicineEnabled, herbsEnabled = not dead and medicineEnabled, not dead and herbsEnabled
    local active = medicineEnabled or herbsEnabled
    local state, values, now
    if multiplayer then
        state = Medicine.states[num]
        if state and (not active or state.player ~= player) then
            Medicine.states[num], state = nil, nil
        end
        if active then
            now = getTimestampMs()
            if state and state.values and now - state.receivedAt <= 10000 then values = state.values end
        end
    elseif active then
        values = Effects.capture(player)
    end

    local previous = presented[num]
    local initialize = creating or not previous or previous.player ~= player
    if initialize then
        previous = {player = player}
        presented[num] = previous
    end
    -- Initialize newly registered moodles and neutralize each group on disable.
    if initialize or medicineEnabled or previous.medicineEnabled then
        updateMoodles(player, num, medicines, medicineEnabled and values)
    end
    if initialize or herbsEnabled or previous.herbsEnabled then
        updateMoodles(player, num, herbs, herbsEnabled and values)
    end
    previous.medicineEnabled, previous.herbsEnabled = medicineEnabled, herbsEnabled
    if not creating and multiplayer and active then poll(player, num, state, now) end
end

local function register(group)
    for name in pairs(group) do
        Medicine.names[name] = "PZSurvivorToolkitMedicine" .. name
        MF.createMoodle(Medicine.names[name])
    end
end
register(medicines)
register(herbs)
Events.OnCreatePlayer.Add(function(num) update(getSpecificPlayer(num), true) end)
Events.OnPlayerUpdate.Add(function(player) update(player, false) end)

local function validValues(values, group)
    for name, spec in pairs(group) do
        local value = values[spec[3] or name]
        if not (spec[3] and (value == nil or value == false))
            and (type(value) ~= "number" or not (value >= 0 and value <= 1000000000)) then return false end
    end
    return true
end
Events.OnServerCommand.Add(function(module, command, values)
    if module ~= "PZSurvivorToolkitMedicine" or command ~= "State" or type(values) ~= "table"
        or not validValues(values, medicines) or not validValues(values, herbs) then return end
    if type(values.SleepingIntensity) ~= "number" or not (values.SleepingIntensity >= 0 and values.SleepingIntensity <= 1000000000) then return end
    for num, state in pairs(Medicine.states) do
        local player = getSpecificPlayer(num)
        if player == state.player and player:isLocalPlayer() and not player:isDead() and player:getOnlineID() == values.onlineID
            and state.request ~= nil and state.request == values.request then
            if Toolkit.Settings.medicineMoodleSync() or Toolkit.Settings.medicineHerbs() then
                state.values, state.receivedAt, state.request = values, getTimestampMs(), nil
            else
                Medicine.states[num] = nil
            end
            return
        end
    end
end)
Events.OnMainMenuEnter.Add(function() Medicine.states, presented = {}, {} end)
Events.OnPlayerDeath.Add(function(player)
    local num = player:getPlayerNum()
    local state = Medicine.states[num]
    if state and state.player == player then Medicine.states[num] = nil end
end)
