-- The selected EatSmartInt release only installs timed-action debug wrappers
-- when its private, source-level logging switch is enabled. Exercise the real
-- public menu producer and callback before granting any wrapper adoption.
if not NativeActionRoot or not (EatSmartSource or NativeWishlistWorkshopRoot) then
    if TestCoverage then TestCoverage('source-contract','skipped','Food/EatSmart actual-source checks skipped (pass native and EatSmartInt source roots).')end; return
end
local function read(path)
    if NativeReadText then return NativeReadText(path):gsub('\r', '') end
    local file = assert(io.open(path)); local source = file:read('*a'); file:close(); return source:gsub('\r', '')
end
local sourcePath = EatSmartSource or NativeWishlistWorkshopRoot
    .. '/3456212729/mods/EatSmartInt/42.15/media/lua/client/ISUI/ES_subMenuEat.lua'
local source = read(sourcePath)
local Proof = assert(loadfile(ProjectRoot .. '/PZSurvivorToolkit/42/media/lua/shared/PZSurvivorToolkit/SourceProof.lua'))()
local lines, position = {}, 0
for line in (source:gsub('\n$', '') .. '\n'):gmatch('([^\n]*)\n') do lines[#lines + 1] = line end
assert(Proof.checksum({readLine = function() position = position + 1; return lines[position] end}, true) == 2834352006,
    'EatSmartInt source changed; review the private debug installer and menu callback before updating this pin')

local f = assert(loadfile(ProjectRoot .. '/tests/support/action_queue_native.lua'))()
f.native('shared/TimedActions/ISEatFoodAction.lua')
local nativeComplete, nativeServerStop = ISEatFoodAction.complete, ISEatFoodAction.serverStop
local calls, queued = {}, {}
local playerCalories = 0
local nutrition = {getCalories = function() return playerCalories end, getProteins = function() return 0 end,
    getWeight = function() return 80 end}
f.player.getStats = function() return {getHunger = function() return .1 end} end
f.player.getNutrition = function() return nutrition end
f.player.Eat = function(_, item, percentage, utensil)
    calls[#calls + 1] = {item = item, percentage = percentage, utensil = utensil}
end
f.player.inventory.contains = function(_, item) return item == queued[1].item end
local food = f.item('Base.Herb')
food.getBaseHunger = function() return -.4 end
food.getHungChange = function() return -.3 end
food.getHungerChange = food.getHungChange
food.getCalories = function() return 1000 end
food.getProteins = function() return 0 end
food.getActualWeight = function() return .3 end
food.getType = function() return 'Herb' end
food.getFullType = function() return 'Base.Herb' end
food.setBaseHunger = function() error('ordinary partially eaten food must not need repair') end
local rows = {food}
ISInventoryPane.getActualItems = function(value) return value end
ISInventoryPaneContextMenu.onEatItems = function(items, percentage, player, openingRecipe, eatPercentage)
    queued[#queued + 1] = {item = items[1], percentage = percentage, player = player,
        openingRecipe = openingRecipe, eatPercentage = eatPercentage}
end
ISInventoryPaneContextMenu.addToolTip = function() return {} end
local options = {['1'] = true, ['6'] = true, ['7'] = 500}
PZAPI = {ModOptions = {getOptions = function(_, id)
    assert(id == 'EatSmart')
    return {getOption = function(_, key) return {getValue = function() return options[key] or false end} end}
end}}
SandboxVars, Excrementum = {}, nil
-- Public debug state does not enable the private source-level logging switch.
EatSmart_Debug = {pendingById = {}, enabled = true, logging = true, debug = true}
require = function() end
assert(loadstring(source, '@' .. sourcePath))()
assert(ISEatFoodAction.complete == nativeComplete and ISEatFoodAction.serverStop == nativeServerStop,
    'loading the selected source must preserve native effects')
local menu = {options = {}, addOption = function(self, name, target, callback, ...)
    local option = {name = name, target = target, callback = callback, args = {n = select('#', ...), ...}}
    self.options[#self.options + 1] = option
    return option
end}
ES_subMenuEat(menu, rows, rows, 0, f.player)
assert(#menu.options == 2 and menu.options[1].ES_EatSmart and menu.options[2].ES_EatSmart,
    'actual menu must expose the enabled hunger and calories targets')
local function choose(option) option.callback(option.target, unpack(option.args, 1, option.args.n)) end
choose(menu.options[1])
assert(#queued == 1 and queued[1].item == food and math.abs(queued[1].percentage - .25) < .000001,
    'hunger target delegates the original-food fraction and exact item')
assert(queued[1].player == 0 and queued[1].openingRecipe == nil and queued[1].eatPercentage == 25,
    'native context callback arguments remain unchanged')
playerCalories = 250
choose(menu.options[2])
assert(#queued == 2 and queued[2].item == food and math.abs(queued[2].percentage - .1875) < .000001,
    'nutrition target re-reads nutrition at click time and converts remaining fraction to native original fraction')
assert(not EatSmart_Debug.hookedEatAction and next(EatSmart_Debug.pendingById) == nil
    and ISEatFoodAction.complete == nativeComplete and ISEatFoodAction.serverStop == nativeServerStop,
    'ordinary selected-pack callbacks must never install the private debug action wrappers')
local action = {item = food, character = f.player, percentage = .25, useUtensil = false,
    getJobDelta = function() return .5 end, eat = ISEatFoodAction.eat}
assert(ISEatFoodAction.complete(action) == true and #calls == 1
    and calls[1].item == food and calls[1].percentage == .25 and calls[1].utensil == false,
    'native completion delegates exactly one requested portion')
ISEatFoodAction.serverStop(action)
assert(#calls == 2 and calls[2].item == food and calls[2].percentage == .125,
    'native active interruption retains its progress-scaled portion')
print('Food/EatSmart compatibility: pinned actual menu callbacks, original partial fractions, click-time nutrition and unchanged native complete/serverStop passed.')

-- Run the stock Eat/Open and Eat producer and both mods' actual fill callbacks.
local stockPath = NativeActionRoot .. '/client/ISUI/ISInventoryPaneContextMenu.lua'
local stockEat = assert(read(stockPath):match('(%s+if tests%.isAllFood then.-\n    end)\n\n    if tests%.isAllPills'))
local addStockEat = assert(loadstring('return function(context, items, player, playerObj)\n'
    .. 'local tests = {isAllFood = true}\n' .. stockEat .. '\nend', '@' .. stockPath))()
local hookPath = sourcePath:gsub('[^/]+$', 'ES_IntegratedHook.lua')
local loadSmartHook = assert(loadstring(read(hookPath), '@' .. hookPath))
local nativeEat = ISInventoryPaneContextMenu.onEatItems
local player = f.player
MoodleType = {FOOD_EATEN = 'food-eaten'}
player.getMoodles = function() return {getMoodleLevel = function() return 0 end} end
ISInventoryPaneContextMenu.getContainers = function() return {} end
HandcraftLogic = {new = function()
    return {setContainers = function() end, setRecipeFromContextClick = function() end,
        canPerformCurrentRecipe = function() return true end}
end}

local openingName = 'OpenCannedFood'
local recipeBody = assert(read(NativeActionRoot .. '/../scripts/generated/recipes/recipes_cannedFood.txt')
    :match('craftRecipe%s+OpenCannedFood%s*(%b{})'))
local function list(values)
    return {size = function() return #values end, get = function(_, index) return values[index + 1] end}
end
local recipe = {getName = function() return openingName end,
    getScriptObjectFullType = function() return 'Base.' .. openingName end,
    getLoadedScriptBodies = function() return list({'pz-vanilla', 'craftRecipe ' .. openingName .. recipeBody}) end}
local unknownRecipe = {getName = function() return 'UnknownOpening' end}
getScriptManager = function() return {getCraftRecipe = function(_, name) return name == openingName and recipe or unknownRecipe end} end
local nativeOpening = function() end
RecipeCodeOnCreate = {openAndEat = nativeOpening}
getClassSimpleName = function(value) return value == nativeOpening and 'LuaJavaInvoker' or 'KahluaClosure' end
local packaged = f.project('PackagedFood')
assert(packaged.supports(recipe) and not packaged.supports(unknownRecipe))
local membership = f.project('InventoryMembership')
require = function(name) if name == 'PZSurvivorToolkit/InventoryMembership' then return membership end end
PZSurvivorToolkit.BulkActions.selectedItems = ISInventoryPane.getActualItems

local function menuDouble()
    local value = {options = {}}
    function value:addOption(name, target, onSelect, ...)
        local option = {name = name, target = target, onSelect = onSelect}
        for i = 1, select('#', ...) do option['param' .. i] = select(i, ...) end
        self.options[#self.options + 1] = option
        return option
    end
    function value:getSubMenu(child) return child end
    function value:addSubMenu(option, child) option.subOption = child end
    value.getNew = menuDouble
    return value
end

local function menuFood(kind, opening, hunger, calories)
    local item = f.item(kind)
    local script = {getOpeningRecipe = function() return opening end, isCantEat = function() return opening ~= nil end}
    item.getScriptItem = function() return script end
    item.getCategory = function() return 'Food' end
    item.getOpeningRecipe = script.getOpeningRecipe
    item.getBaseHunger = function() return hunger end
    item.getHungChange, item.getHungerChange = item.getBaseHunger, item.getBaseHunger
    item.getCalories = function() return calories end
    item.isFavorite = function() return false end
    item.getCustomMenuOption, item.getRequireInHandOrInventory = function() end, function() end
    return item
end

options['1'], options['7'], playerCalories = false, 1000, 937
local allowedPortions = {ContextMenu_Eat_All = 1, ContextMenu_Eat_Half = .5, ContextMenu_Eat_Quarter = .25}
local custom = function() end
local function checkMenus(order)
    local start, fill, enabled = {}, {}, false
    Events.OnGameStart.Add = function(fn) start[#start + 1] = fn end
    Events.OnFillInventoryObjectContextMenu = {Add = function(fn) fill[#fill + 1] = fn end}
    PZSurvivorToolkit.Settings.actionQueue = function() return enabled end
    if order == 'EatSmart first' then loadSmartHook() end
    local bulk = f.project('BulkFood')
    if order == 'Toolkit first' then loadSmartHook() end
    for _, fn in ipairs(start) do fn() end
    local handlerCount = #fill
    for _, fn in ipairs(start) do fn() end
    assert(#fill == handlerCount, 'a repeated OnGameStart must not register BulkFood twice')

    local function verify(queueEnabled, kind, opening, hunger, calories, expectedRecipe)
        enabled = queueEnabled
        local selected = {menuFood(kind, opening, hunger, calories), menuFood(kind, opening, hunger, calories)}
        player.inventory.getItems = function() return list(selected) end
        local parent = menuDouble()
        addStockEat(parent, selected, 0, player)
        local sub = assert(parent.options[1].subOption)
        sub:addOption('Another mod action', selected, custom, 1, 0, expectedRecipe, 100)
        for _, fn in ipairs(fill) do fn(0, parent, selected) end
        local shouldQueue = enabled and expectedRecipe ~= unknownRecipe
        local nativeRows, batchRows, smartGoal, customRow = 0, 0, nil, nil
        for _, option in ipairs(sub.options) do
            local portion = allowedPortions[option.name]
            if portion then
                nativeRows = nativeRows + 1
                assert(option.onSelect == (shouldQueue and bulk.queueOne or nativeEat))
                assert(option.target == selected and option.param1 == portion and option.param2 == 0
                    and option.param3 == expectedRecipe and option.param4 == portion * 100)
            elseif option.onSelect == bulk.queue then
                batchRows = batchRows + 1
                assert(option.param1[1] == selected[1] and option.param1[2] == selected[2])
            elseif option.ES_EatSmart then
                assert(not smartGoal, 'EatSmart must supply one goal')
                smartGoal = option
            elseif option.name == 'Another mod action' then
                customRow = option
            end
        end
        assert(nativeRows == 3 and batchRows == (shouldQueue and 3 or 0))
        assert(customRow and customRow.onSelect == custom)
        assert(ISInventoryPaneContextMenu.onEatItems == nativeEat)
        assert((smartGoal ~= nil) == (order ~= 'stock'), order .. ', ' .. kind
            .. ', queue ' .. (enabled and 'on' or 'off') .. ': EatSmart goal visibility changed')
        if smartGoal then
            local expectedFraction = 63 / calories
            smartGoal.onSelect(smartGoal.target, smartGoal.param1, smartGoal.param2, smartGoal.param3,
                smartGoal.param4, smartGoal.param5)
            local call = queued[#queued]
            assert(call.item == selected[1] and math.abs(call.percentage - expectedFraction) < .000001)
            assert(call.player == 0 and call.openingRecipe == expectedRecipe
                and call.eatPercentage == math.floor(expectedFraction * 100 + .5))
        end
    end

    for _, queueEnabled in ipairs({true, false}) do
        verify(queueEnabled, 'Base.Herb', nil, -.4, 1000, nil)
        verify(queueEnabled, 'Base.TinnedBeans', openingName, 0, 170, recipe)
        verify(queueEnabled, 'Mod.OtherCanned', 'UnknownOpening', 0, 170, unknownRecipe)
    end
end
for _, order in ipairs({'stock', 'Toolkit first', 'EatSmart first'}) do checkMenus(order) end
print('Food menus preserve stock options and selected EatSmart callbacks in both load orders.')
if TestCoverage then TestCoverage('source-contract','passed')end
