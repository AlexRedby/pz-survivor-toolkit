local function stage(pane, name)
    if pane.refreshStages then pane.refreshStages[#pane.refreshStages + 1] = name end
end
local noop = function() end
local modules = {
    ['PZSurvivorToolkit/TagVisuals']={get=function() return {r=0.4,g=0.8,b=0.3,texture={}} end},
    ['PZSurvivorToolkit/InventoryCapacity']={drawIcon=noop},
    ['PZSurvivorToolkit/InventoryDetails']={draw=noop},
    ['PZSurvivorToolkit/InventoryIndicators']={drawIcon=noop},
    ['PZSurvivorToolkit/InventoryFreshness']={draw=noop},
    ['PZSurvivorToolkit/InventoryRetention']={draw=noop,invalidate=function(pane) stage(pane, 'retention') end},
    ['PZSurvivorWishlist/Inventory']={draw=noop,invalidate=function(pane) stage(pane, 'wishlist') end},
    ['PZSurvivorToolkit/InventoryPlantingTooltip']={install=noop},
    ['PZSurvivorToolkit/InventoryMediaTooltip']={install=noop},
    ['PZSurvivorToolkit/InventoryClothingTooltip']={install=noop},
    ['PZSurvivorToolkit/InventoryDetailOptions']={enableSort={getValue=function() return false end}},
    ['PZSurvivorToolkit/ItemCategoryRules']={forItem=function(value)
        return value.classifiedCategory or value:getDisplayCategory()
    end},
    ['PZSurvivorToolkit/LegacyItemCategories']={reset=noop},
    ['PZSurvivorToolkit/ItemRetention']={isRetained=function(item) return item.retained == true end},
}
local clientModules = {InventoryClasses=true, InventoryRows=true, InventorySearch=true, InventoryPresentation=true,
    InventoryDetailSort=true, InventoryCategoryGroups=true, InventoryOrder=true, InventorySelection=true}
local sharedModules = {ItemTags=true, ItemTagSchema=true, ItemCategories=true, InventorySelectionItems=true}
require = function(name)
    if modules[name] then return modules[name] end
    local short = name:match('^PZSurvivorToolkit/(.+)$')
    local directory = clientModules[short] and 'client' or sharedModules[short] and 'shared'
    if not directory then return end
    local module = dofile(ProjectRoot .. '/PZSurvivorToolkit/42/media/lua/' .. directory .. '/' .. name .. '.lua')
    modules[name] = module
    if short == 'InventoryDetailSort' then
        local refresh = module.refresh
        module.refresh = function(pane, ...)
            stage(pane, 'sort')
            return refresh(pane, ...)
        end
    elseif short == 'ItemCategories' then
        local prepare = module.prepareContainer
        module.prepareContainer = function(container)
            if container.pane then stage(container.pane, 'categories') end
            return prepare(container)
        end
    elseif short == 'InventoryCategoryGroups' then
        local split = module.split
        module.split = function(pane, ...)
            stage(pane, 'split')
            return split(pane, ...)
        end
    elseif short == 'InventoryOrder' then
        local prioritize = module.prioritize
        module.prioritize = function(pane, ...)
            if pane.recordOrdering then
                stage(pane, 'order')
                pane.orderPasses = (pane.orderPasses or 0) + 1
            end
            return prioritize(pane, ...)
        end
    elseif short == 'InventoryRows' then
        local restore = module.restoreSelection
        module.restoreSelection = function(pane, saved)
            if pane.recordPublication then stage(pane, 'publish') end
            return restore(pane, saved)
        end
    end
    return module
end
table.wipe = function(t) for k in pairs(t) do t[k] = nil end end
local starts, boots, creates, toggles = {}, {}, {}, {}
Events = {
    OnGameStart={Add=function(fn) starts[#starts + 1] = fn end},
    OnGameBoot={Add=function(fn) boots[#boots + 1] = fn end},
    OnCreatePlayer={Add=function(fn) creates[#creates + 1] = fn end},
}
CleanUI_RegisterInventoryUiToggleCallback = function(callback)
    toggles[#toggles + 1] = callback
    callback()
end
ISInventoryItem = {renderItemIcon=noop}
PZSurvivorToolkit = {Settings = {inventoryFilters = function() return true end}}
getTextOrNull = function() end
getText = function(key) return key end
ISMouseDrag = {}
local shift, ctrl = false, false
local playerInventory = {getType=function()return 'inventory'end}
getSpecificPlayer = function() return {nullifyAiming=function() end} end
getPlayerInventory = function() return {inventory=playerInventory} end
getPlayerLoot = getPlayerInventory
getCore = function() return {isTutorial=function() return false end, getGameMode=function() return 'Sandbox' end} end
CleanUI_getColumnDividerAtPoint = function() end
instanceof = function(value) return value and value.isItem == true end
isShiftKeyDown = function() return shift end
isCtrlKeyDown = function() return ctrl end
CleanUI_isInventoryPageLocked = function() return false end

-- Exact shared mouse branch, used without installed game sources. The optional
-- source arguments exercise the complete native/CleanUI methods instead.
local fallback = [=[
function ISInventoryPane:selectIndex(index)
    local listItem = self.items[index]
    if not listItem then return end
    self.selected[index] = listItem
end
function ISInventoryPane:onMouseMove(dx, dy)
    local x, y = self:getMouseX(), self:getMouseY()
    if self.draggingMarquis then
        local x2, y2 = self.draggingMarquisX, self.draggingMarquisY
        if x2 < x then x, x2 = x2, x end
        if y2 < y then y, y2 = y2, y end
        if x > self.column3 then return end
        local startY = math.floor((y-self.headerHgt) / self.itemHgt) + 1
        local endY = math.floor((y2-self.headerHgt) / self.itemHgt) + 1
        if startY < 1 then startY = 1 end
        self.selected = {}
        for i=startY,endY do self:selectIndex(i) end
    end
end
function ISInventoryPane:onMouseDown(x, y)
    self.downX, self.downY = x, y
    local row = self.items[self.mouseOverOption]
    if not row then return end
    if x < self.column2 and not instanceof(row, 'InventoryItem') then
        self.collapsed[row.name] = not self.collapsed[row.name]
        return
    end
    if not isShiftKeyDown() and not isCtrlKeyDown() and not self.selected[self.mouseOverOption] then self.selected = {} end
    self.selected[self.mouseOverOption] = row
    self.dragging = self.mouseOverOption
    self.draggingX, self.draggingY = x, y
    self.dragStarted = false
    ISMouseDrag.dragging, ISMouseDrag.draggingFocus = {}, self
end
function ISInventoryPane:onMouseUp(x, y)
    self.previousMouseUp = self.mouseOverOption
    if not isShiftKeyDown() and not isCtrlKeyDown() and x >= self.column2 and x == self.downX and y == self.downY
        and self.mouseOverOption ~= 0 and self.items[self.mouseOverOption] then
        self.selected = {}
        self:selectIndex(self.mouseOverOption)
    end
    self.dragging, ISMouseDrag.dragging, ISMouseDrag.draggingFocus = nil, nil, nil
    if x >= 0 and y >= 0 and x < self.column3 then
        self.mouseOverOption = math.floor((y-self.headerHgt)/self.itemHgt)+1
    end
    return true
end
function ISInventoryPane:onMouseDoubleClick(x, y)
    if self.previousMouseUp == self.mouseOverOption then
        local row = self.items[self.mouseOverOption]
        self:doContextualDblClick(row.items and row.items[2] or row)
        self.previousMouseUp = nil
    end
end
function ISInventoryPane:saveSelection(selected)
    for _, v in pairs(self.selected) do
        if instanceof(v, 'InventoryItem') then selected[v] = selected[v] or 'item'
        else selected[v.items[1]] = 'group' end
    end
    return selected
end
function ISInventoryPane:restoreSelection(selected)
    local row = 1
    for _, v in ipairs(self.itemslist) do
        local item = v.items[1]
        if selected[item] == 'group' then self.selected[row] = item end
        row = row + 1
        if not self.collapsed[v.name] then
            for j=2,#v.items do
                if selected[v.items[j]] then self.selected[row] = v.items[j] end
                row = row + 1
            end
        end
    end
end
function ISInventoryPane:renderdetails(doDragged)
    if doDragged == false then
        table.wipe(self.items)
        if self.inventory:isDrawDirty() then
            self:refreshContainer()
        end
    end
    local MOUSEX, MOUSEY = self:getMouseX(), self:getMouseY()
    for index in ipairs(self.items) do
        local y, xoff, yoff, doIt = index - 1, 0, 0, true
        local isDragging = false
        if self.dragging ~= nil and self.selected[y+1] ~= nil and self.dragStarted then
            xoff = MOUSEX - self.draggingX
            yoff = MOUSEY - self.draggingY
            if not doDragged then doIt = false else self:suspendStencil(); isDragging = true end
        elseif doDragged then doIt = false end
        local topOfItem = y * self.itemHgt
        if doIt then
            self:drawRect(1+xoff, (y*self.itemHgt)+self.headerHgt+yoff, self:getWidth()-1, self.itemHgt, 0.20, 1.0, 1.0, 1.0)
        end
    end
end
function ISInventoryPane:unused()
end
]=]

local function method(source, name)
    local begin = assert(source:find('function ISInventoryPane:' .. name .. '(', 1, true))
    local finish = source:find('\nfunction ISInventoryPane:', begin + 1, true) or #source + 1
    -- restoreSelection is followed by local anchor helpers in CleanUI.
    if name == 'restoreSelection' then
        finish = source:find('\nlocal function CleanUI_captureSelectionAnchor', begin, true) or finish
    end
    return source:sub(begin, finish - 1)
end

local function buildClass(source, enhanced)
    source = source:gsub('\r', '')
    -- CleanUI's vanilla-mode clone uses a distinct class/helper namespace.
    source = source:gsub('CleanUI_Vanilla_ISInventoryPane', 'ISInventoryPane'):gsub('CleanUI_Vanilla_', 'CleanUI_')
    local class = {MAX_ITEMS_IN_STACK_TO_RENDER = 50}
    local env = setmetatable({ISInventoryPane = class}, {__index = _G})
    local constant=source:match('ISInventoryPane%.MAX_ITEMS_IN_STACK_TO_RENDER%s*=%s*%d+')
    if constant then local loader=assert(loadstring(constant));setfenv(loader,env);loader()end
    env.CleanUI_getStackDisplayItem = function(group)
        return group and (group.cleanUIDisplayItem or group.firstItem or group.items[1])
    end
    env.CleanUI_getValidDblClickContainer = function(value) return value:getContainer() end
    env.CleanUI_getStackActualStartIndex = function(group)
        return group.cleanUILargeStackOptimized and 1 or 2
    end
    if source:find('local function CleanUI_reconcileRowPriorityAfterRefresh',1,true) then
        local categoryStart=assert(source:find('local function CleanUI_getCachedCategoryText',1,true))
        local categoryEnd=assert(source:find('local function CleanUI_getCachedTruncatedText',categoryStart,true))
        local searchStart=assert(source:find('local function CleanUI_normalizeSearchText',1,true))
        local searchEnd=assert(source:find('function ISInventoryPane:searchContainer',searchStart,true))
        local helpers='local CLEANUI_CATEGORY_TEXT_CACHE={}\n'..source:sub(categoryStart,categoryEnd-1)
            ..source:sub(searchStart,searchEnd-1)..'\nreturn CleanUI_reconcileRowPriorityAfterRefresh'
        local loader=assert(loadstring(helpers));setfenv(loader,env)
        env.CleanUI_reconcileRowPriorityAfterRefresh=loader()
    end
    for _,name in ipairs({'CleanUI_getStackDisplayItem','CleanUI_getStackActualStartIndex','CleanUI_getValidDblClickContainer'})do
        local first=source:find('local function '..name..'(',1,true)
        if first then
            local last=math.min(source:find('\nlocal function ',first+1,true)or #source+1,
                source:find('\nfunction ISInventoryPane:',first+1,true)or #source+1)
            local loader=assert(loadstring(source:sub(first,last-1)..'\nreturn '..name));setfenv(loader,env)
            env[name]=loader()
        end
    end
    for _, name in ipairs({'selectIndex', 'onMouseDown', 'onMouseUp', 'onMouseDoubleClick', 'onMouseMove', 'saveSelection', 'restoreSelection'}) do
        local chunk = assert(loadstring(method(source, name))); setfenv(chunk, env); chunk()
    end
    local move = class.onMouseMove
    class.onMouseMove = function(pane, ...)
        stage(pane, 'move')
        return move(pane, ...)
    end
    if source ~= fallback then
        local chunk = assert(loadstring(method(source, 'onMouseMoveOutside')))
        setfenv(chunk, env); chunk()
    else
        class.onMouseMoveOutside = class.onMouseMove
    end
    if enhanced and source == fallback then
        -- CleanUI 2.9.7 restores the group object, unlike native B42.21.
        function class:restoreSelection(saved)
            for row, group in ipairs(self.itemslist) do
                if saved[group.items[1]] == 'group' then self.selected[row] = group end
            end
        end
    end
    local restore = class.restoreSelection
    class.restoreSelection = function(pane, ...)
        stage(pane, 'restore')
        return restore(pane, ...)
    end
    local capture, restoreAnchor
    if enhanced then
        local begin = source:find('local function CleanUI_captureSelectionAnchor', 1, true)
        if begin then
            local finish = assert(source:find('\nfunction ISInventoryPane:refreshContainer', begin, true))
            local chunk = assert(loadstring(source:sub(begin, finish - 1)
                .. '\nreturn CleanUI_captureSelectionAnchor,CleanUI_restoreSelectionAnchor'))
            setfenv(chunk, env); capture, restoreAnchor = chunk()
        end
    end
    -- Keep the real refresh ordering while omitting item metadata and drawing.
    function class:refreshContainer()
        stage(self, 'native')
        if self.refreshStages and self.draggingMarquis then
            assert(self.toolkitPendingMarquee, 'native refresh ran before marquee preparation')
            assert(not self.toolkitFilterItems and not self.toolkitFilterSourceRows,
                'native refresh saw a stale filter snapshot')
        end
        local anchor = capture and capture(self)
        local saved = self:saveSelection({})
        table.wipe(self.selected)
        self.itemslist = {}
        for _, group in ipairs(self.groups) do self.itemslist[#self.itemslist + 1] = group end
        self:restoreSelection(saved)
        if restoreAnchor then restoreAnchor(self, anchor) end
        self.inventory:setDrawDirty(false)
        if self:isMouseOver() then self:onMouseMove(0, 0) end
        return 'refreshed'
    end
    local render = method(source, 'renderdetails')
    local branch = assert(render:match('(if doDragged == false then.-\n    end)'))
    local chunk = assert(loadstring('return function(self,doDragged) local needsWeightValues=false; '
        .. branch .. ' end'))
    setfenv(chunk, env)
    local renderRefresh = chunk()
    -- Execute the upstream drag-offset branch and draw call, recording its
    -- coordinates without mocking the formula that caused the drift.
    local dragBranch = render:match('(local isDragging = false.-)local topOfItem')
    local dragOffsets = ''
    if not dragBranch then
        dragBranch = assert(render:match('(if not hasActiveDrag or selectedRows%[y %+ 1%] == nil then.-\n%s*end)'))
        dragOffsets = assert(render:match('(local xoff = 0%s+local yoff = 0%s+if doDragged then.-\n%s*end)'))
    end
    local dragRect = assert(render:match('[\r\n]%s*(self:drawRect%(1%+xoff,[^\n]+)'))
    local dragChunk = assert(loadstring('return function(self) local doDragged=true; local hasActiveDrag=self.dragging~=nil and self.dragStarted; local selectedRows=self.selected; '
        .. 'local MOUSEX,MOUSEY=self:getMouseX(),self:getMouseY(); '
        .. 'for index in ipairs(self.items) do local y,xoff,yoff,doIt=index-1,0,0,true; '
        .. dragBranch .. '\n' .. dragOffsets .. '\n if doIt then ' .. dragRect .. ' end end end'))
    setfenv(dragChunk, env)
    local renderDrag = dragChunk()
    function class:renderdetails(doDragged)
        if doDragged then return renderDrag(self) end
        renderRefresh(self, doDragged)
        if not doDragged then
            table.wipe(self.items)
            for _, group in ipairs(self.itemslist) do
                if not (self.equippedCollapsed and group.equipped) then
                    self.items[#self.items + 1] = group
                    if not self.collapsed[group.name] then
                        local first = env.CleanUI_getStackActualStartIndex(group)
                        for i=first,math.min(#group.items, first + class.MAX_ITEMS_IN_STACK_TO_RENDER - 1) do
                            self.items[#self.items + 1] = group.items[i]
                        end
                    end
                end
            end
        end
    end
    function class:prerender() end
    function class:transferItemsByWeight() end
    return class, capture ~= nil
end

local native = buildClass(NativeInventoryPaneSource or fallback, false)
local enhanced, hasAnchor = buildClass(CleanUIInventoryPaneSource or fallback, true)
ISInventoryPane, CleanUI_Vanilla_ISInventoryPane, CleanUI_Clean_ISInventoryPane = native, native, enhanced
-- Production load order: the presentation entry point installs immediately;
-- filter/input/category hooks install at game start after mod class replacement.
require 'PZSurvivorToolkit/InventoryPresentation'
dofile(ProjectRoot .. '/PZSurvivorToolkit/42/media/lua/client/PZSurvivorToolkit/InventoryFilter.lua')
local filter = PZSurvivorToolkit.InventoryFilter
local beforeRefresh = filter.beforeRefresh
filter.beforeRefresh = function(pane, class)
    stage(pane, 'filter')
    return beforeRefresh(pane, class)
end
local refreshBeforeInteraction = {[native]=native.refreshContainer,[enhanced]=enhanced.refreshContainer}
dofile(ProjectRoot .. '/PZSurvivorToolkit/42/media/lua/client/PZSurvivorToolkit/InventoryInteraction.lua')
for class, refresh in pairs(refreshBeforeInteraction) do
    assert(class.refreshContainer == refresh, 'interaction toggle callback installed another refresh wrapper')
end
dofile(ProjectRoot .. '/PZSurvivorToolkit/42/media/lua/client/ToolkitItemCategories.lua')
for _, boot in ipairs(boots) do boot() end
local restoresAtBoot = {[native]=native.restoreSelection,[enhanced]=enhanced.restoreSelection}
for _, start in ipairs(starts) do start() end
for _, create in ipairs(creates) do create() end
for _, toggle in ipairs(toggles) do toggle() end
for class, refresh in pairs(refreshBeforeInteraction) do
    assert(class.refreshContainer == refresh, 'pane lifecycle installed an extra refresh wrapper')
    assert(class.restoreSelection == restoresAtBoot[class], 'filter install replaced the shared selection callback')
end

local function item(category)
    return {isItem=true, category=category or 'Tool', getContainer=function() return playerInventory end,
        getFullType=function(self) return 'Base.' .. self.category end,
        getDisplayCategory=function(self) return self.category end,
        setDisplayCategory=function(self, value) self.category=value end,
        getUnequippedWeight=function() return 1 end,getEquippedWeight=function() return 1 end}
end

local function pane(class)
    local a, b = item('Tool'), item('Food')
    local groups = {{name = 'a', cat = 'Tool', items = {a,a}}, {name = 'b', cat = 'Food', items = {b,b}}}
    local dirty = false
    local inventory = {isDrawDirty = function() return dirty end,
        setDrawDirty = function(_, value) dirty = value end}
    local hide = {setVisible = function() end}
    local p = setmetatable({player = 0, inventory = inventory, groups = groups, itemslist = groups,
        items = {groups[1],groups[2]}, selected = {groups[1],groups[2]}, collapsed = {a = true,b = true},
        mode = 'details', column2 = 20, column3 = 100, mouseOverOption = 0,
        draggedItems = {reset=function() end}, headerHgt = 0, itemHgt = 10,
        draggingMarquisX = 0, draggingMarquisY = 15,
        getMouseX = function() return 50 end, getMouseY = function() return 5 end,
        getYScroll = function() return 0 end, getHeight = function() return 1000 end,
        getWidth = function() return 100 end, suspendStencil = function() end,
        drawRect = function(self, x, y) self.preview[#self.preview + 1] = {x=x, y=y} end,
        setYScroll = function() end,
        isMouseOver = function() return true end, updateScrollbars = function() end,
        contextButton1 = hide, contextButton2 = hide, contextButton3 = hide}, {__index = class})
    inventory.pane = p
    inventory.getItems = function()
        local items, seen = {}, {}
        for _, group in ipairs(p.groups) do
            for _, value in ipairs(group.items) do
                if not seen[value] then items[#items + 1], seen[value] = value, true end
            end
        end
        return {size=function() return #items end,get=function(_, index) return items[index + 1] end}
    end
    return p
end

local failures = {}
local function check(name, fn)
    local ok, err = pcall(fn)
    if not ok then failures[#failures + 1] = name .. ': ' .. tostring(err) end
end
check('shared restore publishes selection once in final row order', function()
    local selection = require 'PZSurvivorToolkit/InventorySelection'
    local p = pane(native)
    local first, pinned = p.groups[1], p.groups[2]
    local child = pinned.items[2]
    p.collapsed[pinned.name] = false
    p.recordPublication, p.recordOrdering, p.refreshStages = true, true, {}
    local saved = {[child]='item'}
    local class = {restoreSelection=function(view, actual)
        stage(view, 'restore')
        assert(actual == saved and view.itemslist[1] == pinned)
        view.selected = {[1] = first}
        return 'native result'
    end}
    -- Install in a different order than execution, as on a late class toggle.
    selection.setPins(class, {
        displayPinnedItem=function() return true end,
        isFavourite=function(fullType) return fullType == child:getFullType() end,
    })
    local restore = class.restoreSelection
    selection.setCategorySplitter(class, function(view, actual)
        stage(view, 'split')
        assert(actual == saved, 'category splitting did not receive the remapped selection')
        return true
    end)
    selection.setFilter(class, function(view)
        stage(view, 'apply-filter')
        return saved
    end)
    assert(class.restoreSelection == restore, 'selection participants wrapped the callback again')
    assert(restore(p, {}) == 'native result')
    assert(p.selected[2] == child and not p.selected[1])
    assert(p.orderPasses == 1, 'shared restore repeated row priority')
    assert(table.concat(p.refreshStages, ',') == 'apply-filter,split,order,restore,publish')
    saved = {_cleanUISelectedGroups={}}
    p.refreshStages, p.orderPasses = {}, 0
    restore(p, {})
    assert(next(p.selected) == nil, 'empty CleanUI selection left a stale row')
    assert(p.orderPasses == 1, 'empty selection repeated row priority')
    assert(table.concat(p.refreshStages, ',') == 'apply-filter,split,order,restore')
end)
check('shared restore preserves native pin-only selection without a filter', function()
    local selection = require 'PZSurvivorToolkit/InventorySelection'
    local p = pane(native)
    local first, pinned = p.groups[1], p.groups[2]
    local selected = first.items[2]
    p.recordPublication, p.recordOrdering, p.refreshStages = true, true, {}
    local saved = {[selected]='group'}
    local nativeSelection = {[1]=first}
    local class = {restoreSelection=function(view, actual)
        stage(view, 'restore')
        assert(actual == saved and view.itemslist[1] == pinned)
        view.selected = nativeSelection
    end}
    selection.setCategorySplitter(class, function(view)
        stage(view, 'split')
        return false
    end)
    selection.setPins(class, {
        displayPinnedItem=function() return true end,
        isFavourite=function(fullType) return fullType == pinned.items[1]:getFullType() end,
    })
    class.restoreSelection(p, saved)
    assert(p.selected == nativeSelection, 'pin-only movement republished native selection')
    assert(p.orderPasses == 1 and table.concat(p.refreshStages, ',') == 'split,order,restore')

    -- Retained physical copies must publish against the final row order even
    -- when a filter has not been installed on this pane class.
    p.itemslist = {first, pinned}
    pinned.items[1].retained = true
    p.refreshStages, p.orderPasses = {}, 0
    class.restoreSelection(p, saved)
    assert(p.selected[2] == first, 'retention movement left selection on the previous row')
    assert(p.orderPasses == 1 and table.concat(p.refreshStages, ',') == 'split,order,restore,publish')
end)
for _, spec in ipairs({{name='native',class=native}, {name='CleanUI',class=enhanced}}) do
    check(spec.name .. ' refresh composition survives repeated lifecycle callbacks', function()
        local refresh, render, restore = spec.class.refreshContainer, spec.class.renderdetails, spec.class.restoreSelection
        for pass=1,2 do
            for _, callback in ipairs(toggles) do callback(pass == 1) end
            for _, start in ipairs(starts) do start() end
            for _, create in ipairs(creates) do create() end
        end
        assert(spec.class.refreshContainer == refresh, 'lifecycle callback rewrapped refresh')
        assert(spec.class.renderdetails == render and spec.class.restoreSelection == restore,
            'lifecycle callback rewrapped render or selection restoration')
        local function refreshTrace(dirty)
            local p = pane(spec.class)
            p.draggingMarquis, p.toolkitCategory = true, 'Tool'
            -- Recreated group tables and a populated stale row cache distinguish
            -- pre-refresh preparation from the empty-row mouse-handler fallback.
            for row, old in ipairs(p.groups) do
                p.groups[row] = {name=old.name, cat=old.cat, items=old.items}
            end
            p.refreshStages = {}
            p.toolkitFilterItems, p.toolkitFilterSourceRows = {}, {}
            if dirty then p.inventory:setDrawDirty(true)
            else assert(p:refreshContainer() == 'refreshed', 'refresh return value was lost') end
            p:renderdetails(false)
            assert(p.selected[1] == p.groups[1] and not p.selected[2],
                'composition lost the visible marquee selection')
            assert(#p.itemslist == 1 and #p.toolkitUnfilteredRows == 2,
                'filter did not see the complete category projection')
            assert(not p.toolkitPendingMarquee, 'render retained pending marquee replay')
            return table.concat(p.refreshStages, ',')
        end
        local expected = 'categories,filter,wishlist,retention,native,split,restore,sort,move'
        local direct, dirty = refreshTrace(false), refreshTrace(true)
        assert(direct == expected, 'direct refresh stages duplicated or reordered: ' .. direct)
        assert(dirty == expected, 'dirty render used a different refresh composition: ' .. dirty)
    end)
    check(spec.name .. ' marquee follows classified split and filtered rows', function()
        for _, dirty in ipairs({false, true}) do
            local p = pane(spec.class)
            local first, classified = item(), item()
            classified.classifiedCategory = 'Food'
            local stack = {name='mixed',cat='Tool',items={first,first,classified}}
            p.groups, p.itemslist, p.items, p.selected = {stack}, {stack}, {stack}, {stack}
            p.collapsed = {mixed=true}
            p.draggingMarquis = true
            local function refresh()
                if dirty then p.inventory:setDrawDirty(true) else p:refreshContainer() end
                p:renderdetails(false)
            end
            refresh()
            assert(classified:getDisplayCategory() == 'Food', 'classification did not precede grouping')
            assert(#p.itemslist == 2 and p.selected[1] == p.items[1] and p.selected[2] == p.items[2],
                'marquee did not follow classified category split rows')
            p.toolkitCategory = 'Food'
            refresh()
            assert(#p.itemslist == 1, 'filter did not run before marquee replay')
            assert(p.items[1].items[1] == classified and p.selected[1] == p.items[1] and not p.selected[2],
                'marquee selected the raw or hidden category group')
        end
    end)
    check(spec.name .. ' repeated group restoration', function()
            local p = pane(spec.class)
            p.isMouseOver = function() return false end
            p:refreshContainer(); p:refreshContainer()
            assert(p.selected[1] == p.groups[1] and p.selected[2] == p.groups[2], 'group selection lost its row semantics')
    end)
    local function clickPane()
        ISMouseDrag.dragging, ISMouseDrag.draggingFocus = nil, nil
        shift, ctrl = false, false
        local p = pane(spec.class)
        p.isMouseOver = function() return false end
        p.selected = {}
        p.doContextualDblClick = function(self, value) self.doubleClicked = value end
        local c = item()
        p.groups[3] = {name='c', cat='Tool', items={c,c}}
        p:renderdetails(false)
        p.mouseOverOption = 2
        return p
    end
    check(spec.name .. ' click survives row removal', function()
        local p = clickPane()
        local clicked = p.groups[2]
        p:onMouseDown(50, 15)
        table.remove(p.groups, 1)
        p.inventory:setDrawDirty(true)
        p:renderdetails(false)
        p:onMouseUp(50, 15)
        assert(p.selected[1] == clicked and not p.selected[2], 'mouse-up selected the replacement row')
        assert(p.previousMouseUp ~= p.mouseOverOption, 'shifted row still accepted as a double click')
        p:onMouseDoubleClick(50, 15); p:onMouseUp(50, 15)
        assert(not p.doubleClicked and p.selected[2] == p.groups[2] and not p.selected[1],
            'next rapid click after a shifted press was ignored or treated as a double click')
    end)
    check(spec.name .. ' consecutive clicks after transfer are not a double click', function()
        local p = clickPane()
        p:onMouseDown(50, 15); p:onMouseUp(50, 15)
        table.remove(p.groups, 1)
        p:refreshContainer(); p:renderdetails(false)
        p:onMouseDoubleClick(50, 15); p:onMouseUp(50, 15)
        assert(not p.doubleClicked, 'rapid click acted on replacement row as a double click')
        assert(p.selected[2] == p.groups[2] and not p.selected[1], 'replacement row did not receive an ordinary click')
    end)
    check(spec.name .. ' real double click after harmless refresh', function()
        local p = clickPane()
        p:onMouseDown(50, 15); p:onMouseUp(50, 15)
        local clicked = p.groups[2]
        p.groups[2] = {name=clicked.name, cat=clicked.cat, items=clicked.items}
        p:refreshContainer(); p:renderdetails(false)
        p:onMouseDoubleClick(50, 15)
        assert(p.doubleClicked == clicked.items[2], 'same group lost its native double-click action')
    end)
    check(spec.name .. ' click survives recreated groups', function()
        local p = clickPane()
        p:onMouseDown(50, 15)
        local clicked = p.groups[2]
        p.groups[2] = {name=clicked.name, cat=clicked.cat, items=clicked.items}
        p:refreshContainer(); p:renderdetails(false)
        p:onMouseUp(50, 15)
        assert(p.selected[2] == p.groups[2] and not p.selected[1], 'new group table lost the click')
    end)
    check(spec.name .. ' vanished click target', function()
        local p = clickPane()
        p:onMouseDown(50, 15)
        table.remove(p.groups, 2)
        p:refreshContainer(); p:renderdetails(false)
        p:onMouseUp(50, 15)
        assert(next(p.selected) == nil, 'vanished item selected a different item')
    end)
    check(spec.name .. ' click collapses existing multiselection', function()
        local p = clickPane()
        p.selected = {p.groups[1], p.groups[2], p.groups[3]}
        local clicked = p.groups[2]
        p:onMouseDown(50, 15)
        table.remove(p.groups, 1)
        p:refreshContainer(); p:renderdetails(false)
        p:onMouseUp(50, 15)
        assert(p.selected[1] == clicked and not p.selected[2], 'ordinary click failed to collapse selection')
    end)
    check(spec.name .. ' expanded child survives reorder', function()
        local p = clickPane()
        local first, clicked, last = item(), item(), item()
        local stack = {name='seeds', cat='Tool', items={first,first,clicked,last}}
        p.groups, p.itemslist, p.selected = {stack}, {stack}, {}
        p.collapsed.seeds = false
        p:renderdetails(false)
        p.mouseOverOption = 3
        p:onMouseDown(50, 25)
        stack.items = {clicked,clicked,first,last}
        p:refreshContainer(); p:renderdetails(false)
        p:onMouseUp(50, 25)
        assert(p.selected[2] == clicked and not p.selected[3], 'mouse-up selected the reordered child')
    end)
    check(spec.name .. ' moved pointer keeps native drag selection', function()
        local p = clickPane()
        local clicked = p.groups[2]
        p:onMouseDown(50, 15)
        p.dragStarted = true
        table.remove(p.groups, 1)
        p:refreshContainer(); p:renderdetails(false)
        local selected = p.selected
        p:onMouseUp(51, 15)
        assert(p.selected == selected and p.selected[1] ~= nil and not p.selected[2], 'drag release replaced selection')
    end)
    check(spec.name .. ' drag preview stays at pointer during earlier batch transfers', function()
        for _, scroll in ipairs({0, -17}) do
            local p = clickPane()
            p.collapsed.c = true
            for index=4,7 do
                local value = item()
                p.groups[index] = {name='row'..index, cat='Tool', items={value,value}}
                p.collapsed['row'..index] = true
            end
            p:refreshContainer(); p:renderdetails(false)
            local first, last = p.groups[5], p.groups[6]
            p.firstSelect, p.mouseOverOption = 5, 6
            p.selected = {[5]=first}
            shift = true
            p:onMouseDown(50, 55)
            shift = false
            assert(p.selected[5] == first and p.selected[6] == last, 'Shift range setup failed')
            p.dragStarted = true
            local mouseY = 95
            p.getYScroll = function() return scroll end
            p.getMouseY = function() return mouseY - scroll end
            local dragY, downY, payload = p.draggingY, p.downY, ISMouseDrag.dragging
            local function preview()
                p.preview = {}
                p:renderdetails(true)
                assert(p.draggingY == dragY and p.downY == downY, 'render changed persistent input coordinates')
                assert(ISMouseDrag.dragging == payload, 'render replaced drop payload')
                assert(#p.preview == 2, 'drag lost selected rows')
                return p.preview[1].y + scroll, p.preview[2].y + scroll
            end
            local top, bottom = preview()
            table.remove(p.groups, #p.groups)
            p:refreshContainer(); p:renderdetails(false)
            assert(preview() == top, 'removal below selection moved preview')
            for pass=1,3 do
                table.remove(p.groups, 1)
                p.inventory:setDrawDirty(true)
                p:renderdetails(false)
                assert(p.selected[5-pass] == first and p.selected[6-pass] == last, 'refresh changed selected identities')
                local nextTop, nextBottom = preview()
                assert(nextTop == top and nextBottom == bottom, 'earlier transfer moved drag preview upward')
            end
            mouseY = mouseY - 30
            local nextTop, nextBottom = preview()
            assert(nextTop == top - 30 and nextBottom == bottom - 30, 'preview stopped following pointer')
            p:onMouseUp(51, 95)
            p.mouseOverOption = 1
            p:onMouseDown(50, 5)
            p.dragStarted, p.preview = true, {}
            p:renderdetails(true)
            assert(p.preview[1].y + scroll == mouseY - 5, 'next drag reused the previous origin')
        end
    end)
    check(spec.name .. ' expanded child drag survives refresh before first preview', function()
        local p = clickPane()
        local a, b, c, d = item(), item(), item(), item()
        local stack = {name='stack', cat='Tool', items={a,a,b,c,d}}
        p.groups, p.itemslist, p.collapsed = {stack}, {stack}, {stack=false}
        p:renderdetails(false)
        p.selected, p.mouseOverOption = {[4]=c,[5]=d}, 5
        p:onMouseDown(50, 45)
        p.dragStarted = true
        p.getMouseY = function() return 75 end
        stack.items = {b,b,c,d}
        p:refreshContainer(); p:refreshContainer(); p:renderdetails(false)
        p.preview = {}
        p:renderdetails(true)
        assert(p.preview[1].y == 60 and p.preview[2].y == 70,
            'first preview used the refreshed rows as its origin')
        assert(p.selected[3] == c and p.selected[4] == d, 'expanded child selection changed')
        local drawRect, dragY = p.drawRect, p.draggingY
        p.drawRect = function() error('draw failure') end
        local ok, err = pcall(p.renderdetails, p, true)
        assert(not ok and tostring(err):find('draw failure', 1, true), 'render error swallowed')
        assert(p.draggingY == dragY, 'render failure leaked compensated input coordinates')
        p.drawRect = drawRect
        p.selected, p.preview = {}, {}
        p:renderdetails(true)
        assert(#p.preview == 0 and p.draggingY == dragY, 'empty selection retained preview')
    end)
    check(spec.name .. ' disjoint drag retains native spacing', function()
        local p = clickPane()
        p.collapsed.c = true
        local d = item()
        p.groups[4] = {name='d', cat='Tool', items={d,d}}
        p.collapsed.d = true
        p:refreshContainer(); p:renderdetails(false)
        p.selected, p.mouseOverOption = {[2]=p.groups[2],[4]=p.groups[4]}, 4
        p:onMouseDown(50, 35)
        p.dragStarted = true
        p.getMouseY = function() return 85 end
        p.preview = {}; p:renderdetails(true)
        local top, bottom = p.preview[1].y, p.preview[2].y
        assert(bottom - top == 20, 'disjoint preview compacted the selection')
        table.remove(p.groups, 3)
        p:refreshContainer(); p:renderdetails(false)
        p.preview = {}; p:renderdetails(true)
        assert(p.preview[1].y == top and p.preview[2].y == bottom - 10,
            'gap removal changed the top anchor or native row spacing')
    end)
    check(spec.name .. ' modifier release keeps selection', function()
        for _, modifier in ipairs({'shift', 'ctrl'}) do
            local p = clickPane()
            p:onMouseDown(50, 15)
            table.remove(p.groups, 1)
            p:refreshContainer(); p:renderdetails(false)
            local selected = p.selected
            shift, ctrl = modifier == 'shift', modifier == 'ctrl'
            p:onMouseUp(50, 15)
            assert(p.selected == selected, 'modifier release replaced selection')
        end
        shift, ctrl = false, false
    end)
    check(spec.name .. ' filtered page marquee', function()
        local p = pane(spec.class)
        p.draggingMarquis, p.toolkitCategory = true, 'Tool'
        p:refreshContainer()
        assert(p.selected[1] ~= nil, 'refresh erased restored selection before render')
        p:renderdetails(false)
        assert(p.selected[1] == p.groups[1] and not p.selected[2], 'marquee cleared or retained hidden rows')
    end)
    check(spec.name .. ' dirty render marquee', function()
        local p = pane(spec.class)
        p.draggingMarquis = true
        p.inventory:setDrawDirty(true)
        p:renderdetails(false)
        assert(p.selected[1] == p.groups[1] and p.selected[2] == p.groups[2], 'dirty render cleared marquee selection')
    end)
    check(spec.name .. ' dirty render fresh groups', function()
        local p = pane(spec.class)
        p.draggingMarquis = true
        -- refreshContainer recreates group tables even when physical items stay.
        for row, old in ipairs(p.groups) do
            p.groups[row] = {name=old.name, cat=old.cat, items=old.items}
        end
        p.inventory:setDrawDirty(true)
        p:renderdetails(false)
        assert(p.selected[1] == p.groups[1] and p.selected[2] == p.groups[2], 'marquee retained stale group references')
    end)
    check(spec.name .. ' outside marquee replay', function()
        local p = pane(spec.class)
        p.items, p.draggingMarquis = {}, true
        p:onMouseMoveOutside(0, 0)
        assert(p.selected[1] == p.groups[1], 'outside move erased selection before rows existed')
        p:renderdetails(false)
        assert(p.selected[1] == p.groups[1] and p.selected[2] == p.groups[2], 'outside marquee was not replayed')
    end)
    check(spec.name .. ' cancelled pending marquee', function()
        local p = pane(spec.class)
        p.items, p.draggingMarquis = {}, true
        p:onMouseMove(0, 0)
        p.draggingMarquis = false
        p.selected = {}
        p:renderdetails(false)
        assert(next(p.selected) == nil, 'released marquee was replayed')
    end)
    check(spec.name .. ' empty filter result', function()
        local p = pane(spec.class)
        p.draggingMarquis, p.toolkitCategory = true, 'Missing'
        p:refreshContainer(); p:renderdetails(false)
        assert(next(p.selected) == nil and #p.items == 0, 'empty filter retained selection')
    end)
    check(spec.name .. ' expanded stack row limit', function()
        local p = pane(spec.class)
        local expanded = {name='expanded', cat='Tool', items={}}
        for i=1,53 do expanded.items[i] = item() end
        local virtual = {name='virtual', cat='Food', items={item('Food'),item('Food')},
            cleanUILargeStackOptimized=true}
        virtual.cleanUIDisplayItem = virtual.items[1]
        p.groups, p.itemslist, p.items, p.selected = {expanded,virtual}, {expanded,virtual}, {}, {}
        p.collapsed, p.draggingMarquis, p.draggingMarquisY = {expanded=false, virtual=true}, true, 515
        p:refreshContainer(); p:renderdetails(false)
        assert(#p.items == 52 and p.items[52] == virtual, 'render fixture did not cap expanded rows')
        assert(p.selected[1] == expanded and p.selected[51] == expanded.items[51], 'expanded children missed replay')
        assert(p.selected[52] == virtual, 'virtual header shifted after capped expanded stack')
    end)
    check(spec.name .. ' saved selection uses rendered rows', function()
        local p = pane(spec.class)
        p.isMouseOver = function() return false end
        local head = item()
        local expanded = {name='wide', cat='Tool', items={head,head}}
        for index=2,60 do expanded.items[index+1] = item() end
        local last = item()
        local later = {name='later', cat='Tool', items={last,last}}
        local hiddenItem = item()
        local hidden = {name='equipped',cat='Tool',equipped=true,items={hiddenItem,hiddenItem}}
        p.groups = spec.class == enhanced and {hidden,expanded,later} or {expanded,later}
        p.itemslist,p.collapsed,p.selected = p.groups,{equipped=true,wide=false,later=false},{}
        p.equippedCollapsed = spec.class == enhanced
        p:renderdetails(false)
        local saved = {[last]='group',[expanded.items[4]]='item',[expanded.items[58]]='item'}
        if p.equippedCollapsed then saved[hiddenItem]='group' end
        p:restoreSelection(saved)
        for pass=1,2 do
            p:renderdetails(false)
            assert(p.selected[52]==later and p.items[52]==later,'group after clipped/hidden rows moved')
            assert(p.selected[4]==expanded.items[4] and p.items[4]==expanded.items[4],'physical child moved')
            local count=0
            for index,value in pairs(p.selected) do
                count=count+1;assert(p.items[index]==value,'selected row differs from rendered row')
            end
            assert(count==2,'hidden or clipped selections survived, or group became a child')
            p:refreshContainer()
        end
        p.groups={expanded};p:refreshContainer();p:renderdetails(false)
        assert(not p.selected[52] and p.selected[4]==expanded.items[4],'removed group retained selection')
    end)
end
if hasAnchor then
    check('CleanUI dirty render Shift anchor', function()
        local p = pane(enhanced)
        p.firstSelect = 2
        p.inventory:setDrawDirty(true)
        p:renderdetails(false)
        assert(p.firstSelect == 2, 'render cleared flat rows before capturing Shift-selection anchor')
    end)
end
assert(#failures == 0, table.concat(failures, '\n'))
print('Inventory interaction checks passed: single refresh owner, lifecycle composition, stable drag preview, click identity, category/filter marquee and Shift anchor.')
