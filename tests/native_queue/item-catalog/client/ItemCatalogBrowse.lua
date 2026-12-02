local Catalog = require 'ItemCatalog'
local Tags = require 'PZSurvivorToolkit/ItemTags'
local JSON = require 'QueueHealthEvents'
require 'TimedActions/WalkToTimedAction'
require 'TimedActions/ISTimedActionQueue'
require 'ISUI/ISInventoryPaneContextMenu'
require 'ISUI/ISWorldObjectContextMenu'

local Browse = {complete = false}
PZSTItemCatalogBrowseVerification = Browse
local run
local function emit(event, data) print('[ITEM_CATALOG] ' .. event .. ' ' .. JSON.encode(data)) end
local function objectFor(spec, z)
    local square = assert(getCell():getGridSquare(spec.x, spec.y, z), 'Catalogue crate square absent')
    for i = 0, square:getObjects():size() - 1 do
        local object = square:getObjects():get(i)
        if object:getModData().PZSTItemCatalogCrate then return object end
    end
    error('Catalogue crate absent: ' .. spec.name)
end
function Browse.start(config, record, z)
    if not (config.options and config.options.verify_browse) or run then return end
    local player = assert(getPlayer())
    local targets, connected = Catalog.access(record, math.floor(player:getX()), math.floor(player:getY()),
        function(x, y) return getCell():getGridSquare(x, y, z) end)
    local samples, seen = {}, {}
    for _, index in ipairs({1, math.ceil(#record.crates / 2), #record.crates}) do
        if not seen[index] then samples[#samples + 1] = index; seen[index] = true end
    end
    run = {record = record, z = z, targets = targets, samples = samples, cursor = 1,
        started = getTimestampMs(), phase = 'walk', walked = 0,
        evidence = {connectedTiles = connected, accessibleCrates = #record.crates, nativeWalk = true,
            nativeInventory = true, osClipboard = false, menuGesture = 'ISContextMenu.onMouseUp'}}
    emit('BROWSE', {phase = 'connected', connectedTiles = connected, accessibleCrates = #record.crates})
end
local function idle(player)
    return #ISTimedActionQueue.getTimedActionQueue(player).queue == 0 and not player:hasTimedActions()
end
local function choose(menu, name, depth)
    assert(depth < 8, 'Catalogue context menu nesting exceeded')
    menu:setVisible(true); menu:prerender()
    for i, option in ipairs(menu.options) do
        if option.name == name and option.onSelect then return menu, i, option end
    end
    for _, option in ipairs(menu.options) do
        if option.subOption then
            local child = menu:getSubMenu(option.subOption)
            menu:displaySubMenu(child, option)
            local selected, index, found = choose(child, name, depth + 1)
            if selected then return selected, index, found end
        end
    end
end
local function openInventory()
    local object = objectFor(run.record.crates[run.samples[#run.samples]], run.z)
    local container = assert(object:getContainer())
    local page = assert(getPlayerLoot(0)); page:setVisible(true); page:setPinned(); page:refreshBackpacks()
    page:selectButtonForContainer(container)
    assert(page.inventoryPane.inventory == container, 'Catalogue crate unavailable through native loot buttons')
    local pane = page.inventoryPane; pane:setVisible(true); pane:setMode('details'); pane:refreshContainer()
    run.object, run.pane, run.container, run.phase, run.frames = object, pane, container, 'inventory', 0
end
local function inventoryProof()
    local pane = run.pane
    local item, hit
    for row, data in pairs(pane.toolkitTagRows or {}) do
        local group = pane.items[row]
        if group and group.items and group.items[1] and data.drawnChips > 0 then
            item, hit = group.items[1], data; break
        end
    end
    assert(item and hit, 'Native catalogue inventory rendered no item tags')
    assert(item:getContainer() == run.container, 'Rendered catalogue item belongs to another container')
    local ids, labels = {}, {}
    for i, id in ipairs(Tags.forItem(item)) do ids[i], labels[i] = id, Tags.label(id) end
    assert(#ids > 0 and hit.description == table.concat(labels, ' <LINE> '), 'Native catalogue tag row differs from real item tags')
    run.item, run.tags = item, ids
    run.evidence.itemFullType, run.evidence.itemTags, run.evidence.tagRows = Catalog.scriptType(item), ids, true
    getCore():TakeFullScreenshot('item-catalog-inventory.png')
    run.phase, run.frames = 'open-menu', 0
end
local function openMenu(crate)
    local menu, label
    if crate then
        local square = run.object:getSquare()
        local x = isoToScreenX(0, square:getX() + .5, square:getY() + .5, square:getZ())
        local y = isoToScreenY(0, square:getX() + .5, square:getY() + .5, square:getZ())
        menu = ISWorldObjectContextMenu.createMenu(0, {run.object}, x, y, false)
        label = run.record.crates[run.samples[#run.samples]].name
    else
        menu = ISInventoryPaneContextMenu.createMenu(0, false, {run.item}, 150, 150, run.pane)
        label = getText('UI_PZST_ItemCatalogCopy')
    end
    assert(menu, 'Catalogue context menu absent: ' .. label)
    local selected, index, option = choose(menu, label, 0)
    assert(selected and not option.notAvailable and not option.isDisabled, 'Catalogue copy action absent or disabled')
    selected.mouseOver = index; selected:ensureVisible()
    run.menu, run.selected, run.index, run.option = menu, selected, index, option
    run.phase, run.frames = crate and 'crate-menu' or 'menu', 0
end
local function copyProof(crate)
    local selected, item = run.selected, run.item
    assert(selected.options[run.index] == run.option, 'Catalogue copy option changed before native dispatch')
    local original, copied, calls = Clipboard.setClipboard, nil, 0
    -- Test the real callback synchronously without replacing the user's OS clipboard.
    Clipboard.setClipboard = function(value) copied = value; calls = calls + 1 end
    local ok, problem = pcall(function()
        selected.mouseOver = run.index; selected:ensureVisible()
        local scroll = selected:getScrollHeight() > selected:getScrollAreaHeight()
        local y = selected.padTopBottom + (scroll and selected.scrollIndicatorHgt or 0)
            + selected:getScrollAreaHeight() / 2 - selected:getYScroll()
        selected:onMouseUp(5, y)
    end)
    Clipboard.setClipboard = original
    run.menu:hideAndChildren()
    assert(ok, problem)
    if crate then
        assert(calls == 1 and copied == run.record.crates[run.samples[#run.samples]].name, 'Catalogue crate copy did not match its saved name')
        run.evidence.crateCopy = copied
        emit('BROWSE_VERIFIED', run.evidence)
        Browse.complete = true
        return
    end
    local names = {}; for _, id in ipairs(run.tags) do names[#names + 1] = Tags.label(id) end
    local expected = item:getDisplayName() .. ' | ' .. Catalog.scriptType(item) .. ' | '
        .. (item:getDisplayCategory() or '') .. ' | ' .. table.concat(names, ', ')
    assert(calls == 1 and copied == expected, 'Catalogue copy callback did not receive the selected item details')
    run.evidence.copyMenu, run.evidence.copyCallback = true, true
    run.evidence.walkedCrates = run.walked
    run.phase, run.frames = 'open-crate-menu', 0
end
local function tick()
    assert(getTimestampMs() - run.started < 180000, 'Catalogue browse verification timed out')
    local player = assert(getPlayer())
    if run.phase == 'walk' then
        local index = run.samples[run.cursor]
        if not index then openInventory(); return end
        local point = run.targets[index]
        if not run.action then
            assert(idle(player), 'Catalogue native walking queue is not idle')
            run.action = ISWalkToTimedAction:new(player, assert(getCell():getGridSquare(point.x, point.y, run.z)))
            ISTimedActionQueue.add(run.action); return
        end
        assert(run.action.result ~= BehaviorResult.Failed, 'Catalogue native path failed')
        if not idle(player) then return end
        assert(run.action.result == BehaviorResult.Succeeded and math.floor(player:getX()) == point.x
            and math.floor(player:getY()) == point.y and player:getZ() == run.z, 'Catalogue native path missed aisle')
        run.walked, run.cursor, run.action = run.walked + 1, run.cursor + 1, nil
        emit('BROWSE', {phase = 'walked', crate = index, x = point.x, y = point.y})
    else
        run.frames = run.frames + 1
        if run.frames < 15 then return end
        if run.phase == 'inventory' then inventoryProof()
        elseif run.phase == 'open-menu' or run.phase == 'open-crate-menu' then openMenu(run.phase == 'open-crate-menu')
        elseif run.phase == 'menu' or run.phase == 'crate-menu' then
            local crate = run.phase == 'crate-menu'
            getCore():TakeFullScreenshot(crate and 'item-catalog-crate-menu.png' or 'item-catalog-copy-menu.png')
            run.phase, run.frames = crate and 'copy-crate' or 'copy', 0
        elseif run.phase == 'copy' or run.phase == 'copy-crate' then copyProof(run.phase == 'copy-crate')
        end
    end
end
require('QueuePreflight').onTick(Events, function()
    if not run or Browse.complete or Browse.failed or not isIngameState() then return end
    local ok, problem = pcall(tick)
    if not ok then
        Browse.failed = true
        if run.menu then run.menu:hideAndChildren() end
        emit('FAIL', {phase = 'browse', message = tostring(problem)})
    end
end)
return Browse
