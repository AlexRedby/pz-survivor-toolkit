-- LootSorter: item DisplayCategory list (built dynamically from loaded item scripts) + config.
local Categories = require "PZSurvivorToolkit/ItemCategories"
local ExactItems = require "PZSurvivorToolkit/QuartermasterItems"
LootSorter = LootSorter or {}

-- These caches live on the global LootSorter, which a hot reload does not clear: it redefines the
-- functions but leaves the previous load's data, so a change to what they hold would stay masked for
-- the rest of the session. A no-op at boot, one lazy rebuild per reload while developing.
LootSorter._cats = nil
LootSorter._catItems = nil
local itemCatalog

-- These vanilla fixtures lack the Hidden flag. Some other IDs containing "Debug"
-- are used by ordinary recipes, so only exclude reviewed full types.
local debugFixtures = {
    ["Base.DebugFluid"] = true,
    ["Base.Hat_SantaHatDebug"] = true,
    ["Base.TestDebugWater"] = true,
    ["Base.YardstickDEBUG"] = true,
}

-- Vanilla skips hidden/obsolete items wherever it enumerates them (forageSystem, ISItemsListViewer).
-- Fails open: an item that cannot answer stays listed, since hiding real ones is the worse failure.
function LootSorter.isListableScriptItem(scriptItem)
    local listable = true
    pcall(function()
        if scriptItem:isHidden() or scriptItem:getObsolete() then listable = false end
    end)
    return listable
end

-- Rule previews include hidden items: they may share a routable category with visible items and
-- change whether a tag covers that whole category. Only obsolete scripts are excluded here.
-- The picker owns the snapshot lifetime; reopening it reads the current loaded scripts again.
function LootSorter.getTagScriptItems()
    local items = getAllItems and getAllItems()
    local result = {}
    if items then
        for i = 0, items:size() - 1 do
            local script = items:get(i)
            if script and (not script.getObsolete or not script:getObsolete()) then result[#result + 1] = script end
        end
    end
    return result
end

-- Every inventory category declared by any loaded item (vanilla + whatever mods are installed),
-- deduped and alpha-sorted. Built lazily on first use and cached, so the picker always matches
-- the actual game/mods instead of a frozen snapshot. Provider reads preserve loot-safe scripts.
function LootSorter.getCategories()
    if LootSorter._cats then return LootSorter._cats end
    local set, list = {}, {}
    pcall(function()
        local items = getScriptManager():getAllItems()
        for i = 1, items:size() do
            local it = items:get(i - 1)
            local cat
            if LootSorter.isListableScriptItem(it) then pcall(function() cat = Categories.forScript(it) end) end
            if cat and cat ~= "" and not set[cat] then
                set[cat] = true
                list[#list + 1] = cat
            end
        end
    end)
    table.sort(list)
    if #list > 0 then LootSorter._cats = list end  -- cache only a good result; retry next open otherwise
    return list
end

-- PZ's Kahlua sandbox uses pairs for an emptiness check.
local function hasAny(t) for _ in pairs(t) do return true end; return false end

-- Labels are presentation only. Every listable script gets its own stable selection key.
local function readItemCatalog()
    local catalog = {names = {}, selectable = {}, fullTypes = {}, labels = {}, counts = {}}
    pcall(function()
        local items = getScriptManager():getAllItems()
        for i = 1, items:size() do
            local it = items:get(i - 1)
            local nm, fullType
            if LootSorter.isListableScriptItem(it) then
                pcall(function()
                    nm = it:getDisplayName()
                    fullType = it:getFullName()
                end)
            end
            if nm and nm ~= "" and fullType then
                -- Ambiguous old names have no unique icon/ID. Do not select an arbitrary variant.
                if catalog.fullTypes[nm] == nil then catalog.fullTypes[nm] = fullType
                elseif catalog.fullTypes[nm] ~= fullType then catalog.fullTypes[nm] = false end
                if not debugFixtures[fullType] then
                    local key = ExactItems.key(fullType)
                    if not catalog.selectable[key] then
                        catalog.selectable[key], catalog.labels[key] = true, nm
                        catalog.names[#catalog.names + 1] = key
                        catalog.counts[nm] = (catalog.counts[nm] or 0) + 1
                    end
                end
            end
        end
    end)
    table.sort(catalog.names, function(a, b)
        if catalog.labels[a] == catalog.labels[b] then return a < b end
        return catalog.labels[a] < catalog.labels[b]
    end)
    -- Cache a populated scan. Before the scripts load, retry on the next read.
    if hasAny(catalog.fullTypes) then itemCatalog = catalog end
    return catalog
end

-- Saved names may no longer be offered by any installed script. Keep checked rows editable.
function LootSorter.getItemNames(selected)
    local catalog = itemCatalog or readItemCatalog()
    if not selected then return catalog.names end
    local entries
    for name, checked in pairs(selected) do
        if checked and type(name) == "string" and name ~= "" and not catalog.selectable[name] then
            if not entries then
                entries = {}
                for i, visible in ipairs(catalog.names) do entries[i] = visible end
            end
            entries[#entries + 1] = name
        end
    end
    if entries then table.sort(entries, function(a, b)
        return LootSorter.getItemLabel(a) < LootSorter.getItemLabel(b)
    end) end
    return entries or catalog.names
end

-- Legacy labels are kept removable, without guessing which same-named script was intended.
function LootSorter.getItemFullType(key)
    return ExactItems.fullType(key) or (itemCatalog and itemCatalog.fullTypes[key]) or nil
end

function LootSorter.getItemLabel(key)
    local catalog = itemCatalog or readItemCatalog()
    local fullType = ExactItems.fullType(key)
    if not fullType then return getText("UI_PZST_QMLegacyItemName", key) end
    local name = catalog.labels[key] or LootSorter.getDisplayNameForFullType(fullType) or fullType
    if (catalog.counts[name] or 0) > 1 then return name .. " (" .. fullType .. ")" end
    return name
end

function LootSorter.getDisplayNameForFullType(fullType)
    if not fullType or fullType == "" then return nil end
    local name
    pcall(function()
        local scriptItem = getScriptManager():FindItem(fullType)
        if scriptItem then name = scriptItem:getDisplayName() end
    end)
    return name
end

-- The items belonging to one DisplayCategory: { {name=<display name>, fullType=<full type>}, ... },
-- alpha-sorted. Distinct full types remain separate even when translations share a label.
-- The whole map is built on first use and cached like the two lists above.
function LootSorter.getItemsInCategory(category)
    local byCategory = LootSorter._catItems
    if not byCategory then
        local seen = {}
        byCategory = {}
        pcall(function()
            local items = getScriptManager():getAllItems()
            for i = 1, items:size() do
                local it = items:get(i - 1)
                local cat, name, fullType
                if LootSorter.isListableScriptItem(it) then
                    pcall(function()
                        cat = Categories.forScript(it)
                        name = it:getDisplayName()
                        fullType = it:getFullName()
                    end)
                end
                if cat and cat ~= "" and name and name ~= "" and fullType and not debugFixtures[fullType] then
                    local key = cat .. "\0" .. fullType
                    if not seen[key] then
                        seen[key] = true
                        byCategory[cat] = byCategory[cat] or {}
                        table.insert(byCategory[cat], { name = name, fullType = fullType })
                    end
                end
            end
        end)
        for _, list in pairs(byCategory) do
            table.sort(list, function(a, b)
                if a.name == b.name then return a.fullType < b.fullType end
                return a.name < b.name
            end)
        end
        if hasAny(byCategory) then LootSorter._catItems = byCategory end   -- cache only a good result
    end
    return byCategory[category] or {}
end
