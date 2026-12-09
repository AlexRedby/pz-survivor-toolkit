local Native = {}

local function finish(menu, selected)
    local index = tonumber(menu.mouseOver)
    for index, option in ipairs(menu.options) do option.id = index end
    menu.numOptions = #menu.options + 1
    menu.mouseOver = index and index > 0 and math.min(index, #menu.options) or -1
    if selected then
        for index, option in ipairs(menu.options) do if option == selected then menu.mouseOver = index; break end end
    end
    menu:calcHeight()
    menu:setWidth(menu:calcWidth())
end

-- Native repair parents are created before mods filter the available recipes.
-- Inspect the completed source tree, before organization saves it for restoration.
function Native.removeEmptyRepairs(menu, repairLabel, visited)
    if visited[menu] ~= nil then return visited[menu] end
    visited[menu] = true
    local selected, changed, hasContent = menu.options[menu.mouseOver], false, false
    for index = #menu.options, 1, -1 do
        local option = menu.options[index]
        local child = option.subOption and menu:getSubMenu(option.subOption)
        local childHasContent = child and Native.removeEmptyRepairs(child, repairLabel, visited)
        local name = option.name
        local repair = type(name) == "string" and (name == repairLabel
            or name:sub(1, #repairLabel + 1) == repairLabel .. " ")
        if repair and not option.onSelect and not option.isDefaultOption and not option.isTitle
            and child and not childHasContent then
            child:hideAndChildren()
            if menu.subMenu == child then menu.subMenu = nil end
            table.remove(menu.options, index)
            if menu.optionPool then menu.optionPool[#menu.optionPool + 1] = option end
            if selected == option then selected, menu.mouseOver = nil, -1 end
            changed = true
        elseif not option.isDefaultOption and not option.isTitle then
            -- Disabled choices still explain their material and skill requirements.
            hasContent = true
        end
    end
    if changed then finish(menu, selected) end
    visited[menu] = hasContent
    return hasContent
end

local function removeAncestors(menu)
    local options = {}
    for _, option in ipairs(menu.options) do
        if option.isDefaultOption then
            if menu.optionPool then menu.optionPool[#menu.optionPool + 1] = option end
        else options[#options + 1] = option end
    end
    menu.options = options
    menu.addedDefaultOptions = false
end

local function refreshAncestors(menu, visited)
    if visited[menu] then return end
    visited[menu] = true
    local selected = menu.options[menu.mouseOver]
    removeAncestors(menu)
    finish(menu, selected)
    for _, option in ipairs(menu.options) do
        if option.subOption then
            local child = menu:getSubMenu(option.subOption)
            if child then refreshAncestors(child, visited) end
        end
    end
end

function Native.restore(root)
    local state = root.toolkitContextState
    if not state then return end
    for _, group in ipairs(state.groups) do group:hideAndChildren() end
    for _, row in ipairs(state.parentOrder) do row.child.parent = row.parent end
    local visited = {}
    for _, row in ipairs(state.parentOrder) do refreshAncestors(row.child, visited) end
    for node, original in pairs(state.nodes) do
        local selected = node.options[node.mouseOver]
        selected = state.anchorOptions[selected] or selected
        removeAncestors(node)
        node.options = original
        removeAncestors(node)
        finish(node, selected)
    end
    -- Native clear pools every option: borrowed action objects must only return to their original menu.
    for _, group in ipairs(state.groups) do
        for _, option in ipairs(group.options) do
            if not state.borrowed[option] and group.optionPool then group.optionPool[#group.optionPool + 1] = option end
        end
        group.options = {}
        group.numOptions = 1
        group.addedDefaultOptions = false
    end
    for anchor, owner in pairs(state.anchors) do
        if owner.optionPool then owner.optionPool[#owner.optionPool + 1] = anchor end
    end
    root.toolkitContextState = nil
end

local function copyMap(source)
    local result = {}
    for key, value in pairs(source) do result[key] = value end
    return result
end

local function copyRows(source)
    local result = {}
    for index, value in ipairs(source) do result[index] = value end
    return result
end

function Native.apply(root, plan)
    local state = {
        nodes = plan.originals, parentOrder = {}, groups = {}, anchors = {},
        borrowed = plan.borrowed, anchorOptions = copyMap(plan.anchorOptions),
    }
    -- Own rollback data before the first native allocation or menu mutation.
    root.toolkitContextState = state
    local anchors, menus, reparented = {}, {}, {}
    for _, node in ipairs(plan.order) do
        local menu = node.menu
        for _, descriptor in ipairs(node.groups) do
            local group = menu:getNew(menu)
            state.groups[#state.groups + 1] = group
            group.toolkitContextGroupMenu = true
            group.toolkitContextManual = descriptor.manual
            menus[descriptor] = group
            -- Native addOption checks duplicate names during the tutorial.
            local anchor = menu:addOption(descriptor.initialName or descriptor.name, nil, nil)
            state.anchors[anchor] = menu
            state.anchorOptions[anchor] = descriptor.source
            anchors[descriptor] = anchor
            anchor.toolkitContextGroup = true
            anchor.toolkitContextGroupId = descriptor.toolkitContextGroupId
            menu:addSubMenu(anchor, group)
            group.toolkitContextAnchor = anchor
            group.options = copyRows(descriptor.options)
            for _, child in ipairs(descriptor.children or {}) do
                if not reparented[child] then
                    reparented[child] = true
                    state.parentOrder[#state.parentOrder + 1] = {child = child, parent = child.parent}
                end
                child.parent = group
                refreshAncestors(child, {})
            end
        end
        if node.changed then
            local options = {}
            for index, row in ipairs(node.options) do options[index] = anchors[row] or row end
            removeAncestors(menu)
            menu.options = options
            for _, descriptor in ipairs(node.groups) do
                if descriptor.initialName then anchors[descriptor].name = descriptor.name end
                finish(menus[descriptor])
            end
            finish(menu, anchors[node.selected] or node.selected)
        end
    end
    return state
end

return Native
