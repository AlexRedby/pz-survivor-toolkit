local Rows = require "PZSurvivorToolkit/InventoryRows"
local Selection = {}
local installed = {}

local function hasSavedSelection(saved)
    for key, value in pairs(saved) do
        if key ~= "_cleanUISelectedGroups" then return true end
        for _ in pairs(value) do return true end
    end
    return false
end

local function forClass(class)
    if installed[class] then return installed[class] end
    local state = {}
    installed[class] = state
    local nativeRestore = class.restoreSelection
    class.restoreSelection = function(pane, saved)
        -- Filter the source rows first. Category splitting may remap group
        -- identities in the saved selection before pin priority moves rows.
        local filter = state.filter
        if filter then saved = filter(pane, saved) or saved end
        local groupsChanged = state.categories and state.categories(pane, saved)
        if state.prioritizePins then state.prioritizePins(pane) end
        local result = nativeRestore(pane, saved)
        if pane.mode == "details" then
            -- Publish from the final row order once, including empty selections.
            if filter and not hasSavedSelection(saved) then table.wipe(pane.selected)
            elseif filter or groupsChanged then Rows.restoreSelection(pane, saved) end
        end
        return result
    end
    return state
end

function Selection.setFilter(class, filter)
    forClass(class).filter = filter
end

function Selection.setCategories(class, prepare)
    forClass(class).categories = prepare
end

function Selection.setPinOrdering(class, prioritize)
    forClass(class).prioritizePins = prioritize
end

return Selection
