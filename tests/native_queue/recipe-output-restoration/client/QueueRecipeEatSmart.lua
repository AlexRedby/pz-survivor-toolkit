-- Drive the installed inventory menu and observe the native meal without replacing its callbacks.
local EatSmart = {}
local targetCalories, playerCalories, requestedPercentage = 1000, 944.75, 37
local stockPortions = {ContextMenu_Eat_All = 100, ContextMenu_Eat_Half = 50, ContextMenu_Eat_Quarter = 25}

local function selects(option, input)
    local items = ISInventoryPane.getActualItems(option.target)
    return #items == 1 and items[1] == input
end

function EatSmart.dispatch(player, input, bag, pane, recipe, evidence)
    assert(getActivatedMods():contains('EatSmartInt'), 'selected EatSmartInt required')
    assert(input:getFullType() == 'Base.CannedSardines' and input:getContainer() == bag:getItemContainer()
        and input:getCalories() == 150, 'original sealed Sardines or carried source differs')
    local playerNum = player:getPlayerNum()
    local options = assert(PZAPI.ModOptions:getOptions('EatSmart'))
    local values = {['1'] = false, ['2'] = false, ['4'] = false, ['5'] = false,
        ['6'] = true, ['7'] = targetCalories, ['8'] = false}
    local previous = {}
    for key, value in pairs(values) do
        local option = assert(options:getOption(key))
        previous[key] = option:getValue()
        option:setValue(value)
    end
    local nutrition = player:getNutrition()
    nutrition:setCalories(playerCalories)
    local menu
    local ok, reason = pcall(function()
        local create = ISInventoryPaneContextMenu.createMenu
        menu = assert(create(playerNum, true, {input}, 150, 150, pane), 'native Sardines context menu missing')
        local entry
        for _, option in ipairs(menu.options) do
            if option.name == getText('ContextMenu_OpenAndEat') and option.subOption and selects(option, input) then
                assert(not entry, 'duplicate native Open and Eat submenu')
                entry = option
            end
        end
        assert(entry and not entry.notAvailable and not entry.isDisabled, 'native Open and Eat submenu unavailable')
        local submenu = assert(menu:getSubMenu(entry.subOption))
        menu:displaySubMenu(submenu, entry)
        local stock, smart, smartIndex = {}, nil, nil
        local editor = PZSurvivorToolkit.Settings.actionQueue()
        local native = ISInventoryPaneContextMenu.onEatItems
        local stockCallback = editor and PZSurvivorToolkit.BulkFood.queueOne or native
        for i, option in ipairs(submenu.options) do
            for key, percent in pairs(stockPortions) do
                if option.name == getText(key) then
                    assert(option.onSelect == stockCallback and not option.ES_EatSmart and not option.notAvailable
                        and not option.isDisabled and selects(option, input) and option.param1 == percent / 100
                        and option.param2 == playerNum and option.param3 == recipe and option.param4 == percent
                        and (not editor or option.toolkitOriginalOnSelect == native), 'native portion identity changed')
                    stock[#stock + 1] = percent
                end
            end
            if option.ES_EatSmart then
                assert(not smart and option.onSelect and not option.notAvailable and not option.isDisabled
                    and option.param5 and option.param5.goalType == 'calories-custom', 'custom EatSmart goal unavailable or duplicated')
                smart, smartIndex = option, i
            end
        end
        table.sort(stock)
        assert(#stock == 3 and stock[1] == 25 and stock[2] == 50 and stock[3] == 100, 'native portions missing or duplicated')
        assert(smart and selects(smart, input) and smart.param2 == playerNum and smart.param3 == recipe,
            'EatSmart goal did not bind the exact can and native recipe')
        local fraction = (targetCalories - nutrition:getCalories()) / input:getCalories()
        local callbackSource = assert(getFilenameOfClosure(smart.onSelect))
        assert(callbackSource:match('ES_subMenuEat%.lua$') and math.abs(smart.param1 - fraction) < .00001
            and smart.param4 == requestedPercentage and math.floor(fraction * 100 + .5) == requestedPercentage,
            'actual EatSmart percentage or callback differs')
        evidence.eatSmartMenu = {entrypoint = 'ISInventoryPaneContextMenu.createMenu', source = getFilenameOfClosure(create),
            callbackSource = callbackSource, inputId = input:getID(), bagId = bag:getID(), portions = stock,
            stockCallback = editor and 'BulkFood.queueOne' or 'ISInventoryPaneContextMenu.onEatItems',
            playerCalories = nutrition:getCalories(), itemCalories = input:getCalories(), targetCalories = targetCalories,
            fraction = smart.param1, percentage = smart.param4, dispatch = 'ISContextMenu.onJoypadDown'}
        evidence.eatRequestedPercentage = smart.param4
        submenu.mouseOver = smartIndex
        submenu:onJoypadDown(Joypad.AButton)
    end)
    for key, value in pairs(previous) do options:getOption(key):setValue(value) end
    if menu then menu:hideAndChildren() end
    assert(ok, reason)
end

function EatSmart.install(current)
    assert(PZSurvivorToolkit.ActionQueueLifecycle.registerObserver('fixture-recipe-eatsmart', {
        started = function(action)
            local phase, ids, evidence = current()
            if phase ~= 'running' or not ids.eatSmart or action.character ~= getPlayer() or not action.item then return end
            if action.Type == 'ISEatFoodAction' then
                evidence.eatStarts[#evidence.eatStarts + 1] = {id = action.item:getID(), percentage = action.percentage}
            elseif action.Type == 'ISInventoryTransferAction' and action.item:getFullType() == ids.outputType then
                evidence.eatOutputTransfers[#evidence.eatOutputTransfers + 1] = action.item:getID()
            end
        end,
    }))
    Events.OnServerCommand.Add(function(module, command, args)
        local phase, ids, evidence = current()
        if phase == 'running' and ids.eatSmart and module == 'recipe' and command == 'openAndEat' then
            evidence.eatCommands[#evidence.eatCommands + 1] = {onlineID = args.onlineID, id = args.itemId,
                percentage = args.eatPercentage}
        end
    end)
end

function EatSmart.finish(body, evidence)
    if isClient() then return end
    local data = body.logic:getRecipeData()
    local consumed, created = data:getAllConsumedItems(), data:getAllCreatedItems()
    assert(consumed:size() == 1 and created:size() == 1, 'native EatSmart recipe receipt count differs')
    evidence.eatRecipeData = {inputId = consumed:get(0):getID(), outputId = created:get(0):getID(),
        outputType = created:get(0):getFullType(), percentage = data:getEatPercentage()}
end

return EatSmart
