PZSurvivorToolkit = PZSurvivorToolkit or {}
local Toolkit = PZSurvivorToolkit

local function available(actor)
    return actor and getSpecificPlayer(actor:getPlayerNum()) == actor
        and P4TidyUpMeister == nil and Toolkit.Settings.restorationContextMenu()
end

local function setRestoration(actor, enabled)
    if not available(actor) then return end
    local data = actor:getModData()
    local state = data.P4TidyUpMeister
    if state ~= nil and type(state) ~= "table" then return end
    if Toolkit.Settings.automaticRestoration(actor) == enabled then return end
    if not state then
        state = {}
        data.P4TidyUpMeister = state
    end
    -- Keep the saved character preference readable in both mod configurations.
    state.doNotReequip = not enabled
    actor:transmitModData()
end

local function fill(playerNum, context, worldObjects, test)
    local actor = getSpecificPlayer(playerNum)
    if not available(actor) then return end
    local state = actor:getModData().P4TidyUpMeister
    if state ~= nil and type(state) ~= "table" then return end
    if test then return ISWorldObjectContextMenu.setTest() end
    local enabled = Toolkit.Settings.automaticRestoration(actor)
    local key = enabled and "UI_PZST_DisableRestoration" or "UI_PZST_EnableRestoration"
    context:addOption(getText(key), actor, setRestoration, not enabled)
end

Events.OnFillWorldObjectContextMenu.Add(fill)

-- Called only when a borrowed item reaches a terminal result. Formatting and
-- halo output stay outside the transfer and its acknowledgement bookkeeping.
function Toolkit.restorationFeedback(actor, key, fullType)
    local level = Toolkit.Settings.restorationDebugLevel()
    if level < 2 or P4TidyUpMeister ~= nil then return end
    print("[PZ Survivor Toolkit] " .. getText(key, fullType))
    if level == 3 and actor:isLocalPlayer() then
        HaloTextHelper.addText(actor, getText(key, getItemNameFromFullType(fullType)))
    end
end
