-- Use the inventory menu after every installed producer has run.
local Menu = {}
local function sameSelection(items, first, second)
    return type(items) == 'table' and items[1] == first and items[2] == second and #items == (second and 2 or 1)
end

function Menu.find(player, food, goal, editor, second, reserved)
    local options = assert(PZAPI.ModOptions:getOptions('EatSmart'))
    local enabled, target = options:getOption('2'), options:getOption('3')
    local oldEnabled, oldTarget = enabled:getValue(), target:getValue()
    enabled:setValue(true)
    target:setValue(goal)
    local number = player:getPlayerNum()
    local ok, root = pcall(ISInventoryPaneContextMenu.createMenu, number, true, {food, second}, 0, 0)
    enabled:setValue(oldEnabled)
    target:setValue(oldTarget)
    assert(ok and root, root or 'inventory menu missing')
    local hunger = player:getStats():get(CharacterStat.HUNGER)
    local fraction = (hunger - goal / 100) / -food:getBaseHunger()
    local Bulk = PZSurvivorToolkit.BulkFood
    local native = ISInventoryPaneContextMenu.onEatItems
    local expected = editor and Bulk.queueOne or native
    local found, selected, index, singleHalf, bulkHalf
    local servings, multiple, seen = {}, {}, {}
    local standardRows, selectedRows = 0, 0
    local function visit(menu)
        if seen[menu] then return end
        seen[menu] = true
        for i, option in ipairs(menu.options) do
            local callback = option.onSelect
            if option.ES_EatSmart and callback and not option.notAvailable and not option.param5
                and type(option.param1) == 'number' and math.abs(option.param1 - fraction) < .000001 then
                assert(not found, 'ambiguous EatSmart hunger option')
                found, selected, index = option, menu, i
            elseif callback == native or callback == Bulk.queueOne then
                local portion = option.param1
                -- BulkFood reserves an ID once the first native meal is queued.
                -- Its ordinary rows stay present but disabled on the next visit.
                assert(callback == expected and not servings[portion], 'duplicate or foreign standard serving')
                assert(sameSelection(option.target, food, second) and option.param2 == number
                    and not option.param3 and option.param4 == portion * 100, 'standard serving arguments changed')
                assert((option.notAvailable == true) == (editor and reserved == true),
                    'standard serving availability differs at goal ' .. tostring(goal))
                standardRows = standardRows + 1
                servings[portion] = menu
                if portion == .5 then singleHalf = i end
            elseif callback == Bulk.queue then
                local portion = option.param2
                assert(second and editor and option.target == player and not multiple[portion]
                    and not option.notAvailable and sameSelection(option.param1, food, second),
                    'duplicate or changed selected serving')
                selectedRows = selectedRows + 1
                multiple[portion] = menu
                if portion == .5 then bulkHalf = i end
            end
            if option.subOption then visit(assert(menu:getSubMenu(option.subOption))) end
        end
    end
    visit(root)
    assert(found and sameSelection(found.target, food, second) and found.param2 == number and not found.param3,
        'integrated EatSmart goal unavailable')
    assert(standardRows == 3 and servings[1] == selected and servings[.5] == selected
        and servings[.25] == selected, 'missing standard serving')
    if not second then return found, hunger, selected, index end
    if editor then
        assert(selectedRows == 3 and multiple[1] == selected and multiple[.5] == selected
            and multiple[.25] == selected, 'missing selected serving')
    end
    return selected, editor and bulkHalf or singleHalf, standardRows, selectedRows
end

function Menu.choose(menu, index)
    menu:setVisible(true)
    menu.mouseOver = index
    menu:onMouseUp(0, 0)
end

-- The bulk callback initially queues two commands. Each must later produce
-- exactly one native meal for its own item. Stock Half only takes the first.
function Menu.dispatch(player, items, editor, queue, evidence)
    local food, second = items.food, items.second
    local menu, index, standardRows, selectedRows = Menu.find(player, food, 15, editor, second)
    evidence.menuMethod = 'ISInventoryPaneContextMenu.createMenu+ISContextMenu.onMouseUp'
    evidence.standardRows, evidence.selectedRows = standardRows, selectedRows
    evidence.selectedIds, evidence.queuedIds = {food:getID(), second:getID()}, {}
    evidence.smartGoal, evidence.smartRows = 15, 1
    Menu.choose(menu, index)
    assert(#queue.queue == (editor and 3 or 2), 'selected meal count differs')
    for i = 2, #queue.queue do
        local row = queue.queue[i]
        assert((editor and PZSurvivorToolkit.BulkFood.isCommand(row) or not editor and row.Type == 'ISEatFoodAction')
            and row.item:getID() == evidence.selectedIds[i - 1], 'wrong selected input or command')
        evidence.queuedIds[i - 1] = row.item:getID()
    end
    assert(second:getHungChange() == second:getBaseHunger(), 'pending second food changed')
    return {}
end

function Menu.progress(player, current, seen, commands, evidence)
    if not current or current.Type ~= 'ISEatFoodAction' or seen[current]
        or not current:isStarted() or current:getJobDelta() <= 0 then return end
    local item, i = current.item, #commands + 1
    assert(current.character == player and item:getID() == evidence.queuedIds[i]
        and item:getContainer() == player:getInventory(), 'selected meal started for the wrong item')
    assert(not current.useUtensil and current.percentage == .5
        and item:getHungChange() == item:getBaseHunger(), 'selected half or initial food amount differs')
    -- ISBaseTimedAction.create adjusts the raw eating duration at begin.
    -- Observe Java's actual timer separately from the constructor cost.
    local duration, maximum = current:getDuration(), current.maxTime
    local expected, actual = current:adjustMaxTime(duration), current.action:getTime()
    assert(duration == 232 and math.abs(maximum - expected) < 1 and actual == math.floor(maximum),
        'selected meal timer differs: ' .. tostring(duration) .. '/' .. tostring(expected)
        .. '/' .. tostring(maximum) .. '/' .. tostring(actual))
    seen[current] = true
    commands[i] = {id = item:getID(), portion = current.percentage, baseHunger = item:getBaseHunger(),
        dispatchRemaining = item:getHungChange(), dispatchSource = 'root', menuDispatched = true,
        nativeDuration = duration, progress = true, cancelled = false, pickupObserved = false}
    evidence.order[i] = i
end

return Menu
