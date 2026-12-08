local Rules = require "PZSurvivorToolkit/ContextMenuRules"
local Duplicates = require "PZSurvivorToolkit/ContextMenuDuplicates"
local Layout = {}

local function action(option, pass, defaults, discover)
    if option.isDefaultOption or option.isTitle or option.toolkitContextGroup then return nil end
    local Organizer = pass.organizer
    local category, key = pass.classify(option)
    category = defaults and defaults[option] or pass.semanticDefaults[option] or category
    local label = tostring(option.name or option.text or "")
    if label == "" then return nil end
    key = key or "label:" .. label:gsub("%s*%(%d+%)$", "")
    if discover and pass.automatic and pass.discover then Organizer.record(pass.scope, key, label, category) end
    local override = not pass.automatic and Organizer.getOverride(key, pass.scope, pass.tagScopes) or nil
    return override or category, override ~= nil, key
end

local function sortActions(options, priorities)
    local changed, start = false, 1
    for boundary = 1, #options + 1 do
        if boundary > #options or options[boundary].isTitle then
            local slots, ordered = {}, {}
            for index = start, boundary - 1 do
                local option = options[index]
                if priorities[option] then
                    slots[#slots + 1] = index
                    ordered[#ordered + 1] = {option = option, index = index}
                end
            end
            table.sort(ordered, function(left, right)
                local a, b = priorities[left.option], priorities[right.option]
                return a < b or (a == b and left.index < right.index)
            end)
            for index, row in ipairs(ordered) do
                local slot = slots[index]
                changed = changed or options[slot] ~= row.option
                options[slot] = row.option
            end
            start = boundary + 1
        end
    end
    return changed
end

local function menuDefaults(root, pass)
    local Organizer = pass.organizer
    local defaults, roots, visited = {}, {}, {}
    for _, option in ipairs(root.options) do
        if Rules.cartCorpseRole(option) == "root" then
            defaults[option] = "root"
            local _, key = pass.classify(option)
            if not option.notAvailable and (pass.automatic or Organizer.getOverride(key, pass.scope, pass.tagScopes) ~= "hidden") then
                roots[#roots + 1] = option
            end
        end
    end
    if #roots == 0 then return defaults end
    local function children(menu)
        if visited[menu] then return end; visited[menu] = true
        for _, option in ipairs(menu.options) do
            if Rules.cartCorpseRole(option) == "nested" then
                for _, alternative in ipairs(roots) do
                    if option.target == alternative.target and option.param1 == alternative.param1 then defaults[option] = "hidden"; break end
                end
            end
            if option.subOption then
                local child = menu:getSubMenu(option.subOption)
                if child then children(child) end
            end
        end
    end
    children(root)
    return defaults
end

local function planNode(menu, pass, visited, selectorsOnly, context, parentKey)
    local plan, Organizer = pass.plan, pass.organizer
    if visited[menu] or not menu.options then return end
    visited[menu] = true
    local original, categories, explicit, counts, keys, priorities = {}, {}, {}, {}, {}, {}
    local changed, hasTitle, groupable, visibleCount = false, false, {}, 0
    local selected = menu.options[menu.mouseOver]
    for index, option in ipairs(menu.options) do
        if not option.isDefaultOption then
            original[#original + 1] = option
            plan.borrowed[option] = true
            hasTitle = hasTitle or option.isTitle
        end
    end
    plan.originals[menu] = original
    local candidates = {}
    for _, option in ipairs(original) do
        local _, manual = action(option, pass)
        if not menu.parent and not selectorsOnly and not manual and (not context or context == "inventory" or context == "loot")
            and Rules.isMore(menu, option, pass.classify) then
            local child = menu:getSubMenu(option.subOption)
            local rows = {}
            for _, row in ipairs(child.options) do
                if not row.isDefaultOption then
                    rows[#rows + 1] = row
                    candidates[#candidates + 1] = row
                    plan.borrowed[row] = true
                    plan.anchorOptions[row] = option
                    if selected == option then selected = row end
                end
            end
            plan.originals[child] = rows
            changed = true
        else candidates[#candidates + 1] = option end
    end
    local defaults = Rules.defaults(menu, candidates, context, function(option)
        return not option.notAvailable and action(option, pass) ~= "hidden"
    end, pass.classify)
    local unique, aliases = Duplicates.collect(candidates)
    for option, duplicate in pairs(aliases) do
        changed = true
        if selected == option then selected = duplicate end
    end
    for _, option in ipairs(unique) do
        local category, manual, key = action(option, pass, defaults, not menu.parent)
        keys[option] = key
        categories[option] = category
        explicit[option] = manual
        if category ~= "hidden" then visibleCount = visibleCount + 1 end
        groupable[option] = not menu.parent and Rules.canGroupAutomatically(menu, option, category, key, context)
        if category and category ~= "root" and category ~= "hidden" and (manual or groupable[option]) then
            counts[category] = (counts[category] or 0) + 1
        end
        -- Portion/recipe selectors already form coherent native submenus.
        if option.subOption then
            local child = menu:getSubMenu(option.subOption)
            if child then planNode(child, pass, visited,
                selectorsOnly or (category ~= nil and not Rules.isRecipeSearch(menu, option)) or Rules.isRecipeSelector(menu, option), context, "submenu:" .. key) end
        end
    end
    if context ~= "inventory" and context ~= "loot" then
        for _, option in ipairs(unique) do
            if categories[option] == "vehicle" then context = "vehicle"; break end
        end
    end
    context = context or "inventory"
    for _, option in ipairs(unique) do
        if not explicit[option] then priorities[option] = Rules.priority(categories[option], keys[option], context) end
    end
    local groups, orderedGroups, result = {}, {}, {}
    local hasMore = false
    for _, option in ipairs(unique) do
        hasMore = hasMore or (option.name == getText("ContextMenu_More") and categories[option] ~= "hidden")
    end
    for _, option in ipairs(unique) do
        local category = categories[option]
        if (not selectorsOnly or explicit[option] or pass.semanticDefaults[option] == "hidden") and category == "hidden" then
            changed = true
        elseif (not selectorsOnly or explicit[option]) and category and category ~= "root"
            and (explicit[option] or (groupable[option] and not hasTitle and visibleCount >= 5 and (counts[category] or 0) >= 2 and counts[category] < visibleCount)) then
            local group = groups[category]
            if not group then
                local label = category == "world" and not hasMore and (context == "inventory" or context == "loot")
                    and getText("ContextMenu_More") or Organizer.defaultGroupName(category)
                if not pass.automatic and Organizer.hasGroupName(category, pass.scope, pass.tagScopes) then label = Organizer.groupName(category, pass.scope, pass.tagScopes) end
                if not pass.automatic and Organizer.isCustomGroup(category) then label = Organizer.groupName(category, pass.scope, pass.tagScopes) end
                group = {name = label, toolkitContextGroup = true, toolkitContextGroupId = category, options = {},
                    source = plan.anchorOptions[option] or option}
                groups[category] = group
                orderedGroups[#orderedGroups + 1] = group
                result[#result + 1] = group
            end
            group.options[#group.options + 1] = option
            if explicit[option] then
                group.manual = true
                priorities[group] = nil
            elseif not group.manual and priorities[option] then
                priorities[group] = math.min(priorities[group] or math.huge, priorities[option])
            end
            if option.subOption then
                local child = menu:getSubMenu(option.subOption)
                if child then
                    group.children = group.children or {}
                    group.children[#group.children + 1] = child
                end
            end
            changed = true
        else
            result[#result + 1] = option
        end
    end
    if groups.equipment then
        local handsOnly = true
        for _, option in ipairs(groups.equipment.options) do
            local method = keys[option] and keys[option]:match("^callback:ISInventoryPaneContextMenu%.(.*)$")
            if method ~= "OnPrimaryWeapon" and method ~= "OnSecondWeapon" and method ~= "OnTwoHandsEquip" then handsOnly = false; break end
        end
        if handsOnly and (pass.automatic or not Organizer.hasGroupName("equipment", pass.scope, pass.tagScopes)) then
            groups.equipment.initialName = groups.equipment.name
            groups.equipment.name = getText("UI_PZSurvivorToolkit_context_take_in_hand")
        end
    end
    if not selectorsOnly then
        changed = sortActions(result, priorities) or changed
        for _, group in pairs(groups) do sortActions(group.options, priorities) end
    end
    if not pass.automatic then
        local function applyOrder(options, parent)
            local ranks = {}; for index, key in ipairs(Organizer.getOrder(pass.scope, parent, pass.tagScopes)) do ranks[key] = index end
            local any = false; for _ in pairs(ranks) do any = true; break end
            if not any then return false end
            local order = {}
            for index, option in ipairs(options) do
                local key = option.toolkitContextGroupId and "group:" .. option.toolkitContextGroupId or keys[option]
                order[option] = ranks[key] or (10000 + index)
            end
            return sortActions(options, order)
        end
        changed = applyOrder(result, parentKey or "root") or changed
        for id, group in pairs(groups) do applyOrder(group.options, id) end
    end
    local category = selected and categories[selected]
    local node = {menu = menu, options = result, groups = orderedGroups,
        changed = changed, selected = groups[category] or selected}
    plan.order[#plan.order + 1] = node
    plan.nodes[menu] = node
end

function Layout.snapshot(root, pass)
    local layout = {root = {}}
    local function rows(menu, options, parent)
        for _, option in ipairs(options) do
            if not option.isDefaultOption then
                local id = option.toolkitContextGroupId
                if option.isTitle then
                    layout[parent][#layout[parent] + 1] = {key = "title:" .. tostring(option.name), label = option.name, kind = "title", category = parent}
                elseif id then
                    layout[parent][#layout[parent] + 1] = {key = "group:" .. id, label = option.name, kind = "group", category = id}
                    layout[id] = {}
                    local child = option.subOption and menu:getSubMenu(option.subOption)
                    local node = child and pass.plan.nodes[child]
                    rows(child or menu, option.options or (node and node.options) or {}, id)
                else
                    local _, _, key = action(option, pass)
                    if key then
                        layout[parent][#layout[parent] + 1] = {key = key, label = option.name, kind = "action", category = parent}
                    end
                end
            end
        end
    end
    rows(root, pass.plan.nodes[root].options, "root")
    return layout
end

-- Decide layout changes before allocating groups or touching live option objects.
function Layout.plan(root, organizer, automatic, scope, tagScopes, discover)
    local pass = {
        organizer = organizer, automatic = automatic, scope = scope, tagScopes = tagScopes,
        discover = discover, classify = Rules.newClassifier(),
        plan = {originals = {}, borrowed = {}, anchorOptions = {}, order = {}, nodes = {}},
    }
    pass.semanticDefaults = menuDefaults(root, pass)
    planNode(root, pass, {}, false, root.toolkitContextKind, "root")
    return pass
end

return Layout
