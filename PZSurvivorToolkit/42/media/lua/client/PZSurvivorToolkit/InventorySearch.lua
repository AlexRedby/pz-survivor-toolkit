-- CleanUI owns search inputs and sort priority. Toolkit owns which physical
-- items remain visible, so a mixed stack's cached matchesSearch is insufficient.
local Search = {}

local function normalized(value)
    if value == nil then return nil end
    local text = tostring(value):lower()
    return text ~= "" and text or nil
end

local function presentationResolver()
    local mods = getActivatedMods and getActivatedMods()
    if not mods or not mods:contains("EURY_CONTAINERS") then return end
    local ok, category = pcall(require, "BetterContainers/Categorize/InventoryCategory")
    if ok and type(category) == "table" and type(category.get) == "function" then return category end
end

function Search.forPane(pane)
    local mode = pane.searchMode or "name"
    local name = mode ~= "category" and normalized(pane.searchText) or nil
    local category = mode ~= "name" and normalized(pane.searchCategoryText) or nil
    if name or category then
        return {name = name, category = category, player = name and getSpecificPlayer(pane.player) or nil,
            presentation = category and presentationResolver() or nil, nativeCategoryMatches = category and {} or nil}
    end
end

local function contains(value, query)
    local text = normalized(value)
    return text and string.find(text, query, 1, true) ~= nil
end

local function categoryMatches(query, category, resolver)
    if not category then return false end
    local matches = query.nativeCategoryMatches
    local nativeMatch = matches[category]
    if nativeMatch then return true end
    if nativeMatch == nil and contains(category, query.category) then
        matches[category] = true
        return true
    end
    -- Better Containers labels are live; only reuse native matches for this filter pass.
    if resolver and type(resolver.getDisplayName) == "function" then
        local named, label = pcall(resolver.getDisplayName, category)
        if named and contains(label, query.category) then return true end
    end
    if nativeMatch == nil then
        nativeMatch = contains(getText("IGUI_ItemCat_" .. category), query.category) == true
        matches[category] = nativeMatch
    end
    return nativeMatch
end

local function presentationMatches(query, item)
    local resolver = query.presentation
    if not resolver then return false end
    local ok, key = pcall(resolver.get, item)
    if not ok or key == nil or tostring(key) == "" then return false end
    return categoryMatches(query, key, resolver)
end

function Search.matches(query, item)
    if not query then return true end
    if query.name and not (contains(item:getName(query.player), query.name)
        or contains(item:getDisplayName(), query.name) or contains(item:getType(), query.name)) then return false end
    if query.category and not (presentationMatches(query, item)
        or categoryMatches(query, item:getDisplayCategory())
        or categoryMatches(query, item:getCategory())) then return false end
    return true
end

return Search
