require "PZSurvivorWishlist/Client"
local UIStyle = require "PZSurvivorToolkit/UIStyle"
require "ISUI/ISCollapsableWindow"
require "ISUI/ISScrollingListBox"
require "ISUI/ISComboBox"
require "ISUI/ISTextEntryBox"
require "ISUI/ISTextBox"
require "ISUI/ISTickBox"
require "ISUI/ISInventoryItem"
require "ISUI/ISButton"

local W = PZSurvivorWishlist
local UI = { windows = {} }
W.UI = UI
local FONT = UIFont.Small
local FH = getTextManager():getFontHeight(FONT)
local BH, RH = FH + 10, FH * 2 + 12
local Window = ISCollapsableWindow:derive("PZSWWindow")
local Catalog = ISCollapsableWindow:derive("PZSWCatalog")
local Sharing = ISCollapsableWindow:derive("PZSWSharing")

local function text(key, ...)
    return getText("UI_PZSW_" .. key, ...)
end

local function button(parent, x, y, width, label, callback)
    local control = ISButton:new(x, y, width, BH, label, parent, callback)
    control:initialise()
    control:instantiate()
    UIStyle.button(control)
    parent:addChild(control)
    return control
end

local function entry(parent, x, y, width, value)
    local control = ISTextEntryBox:new(value or "", x, y, width, BH)
    control:initialise()
    control:instantiate()
    parent:addChild(control)
    return control
end

local function listbox(parent, x, y, width, height)
    local control = ISScrollingListBox:new(x, y, width, height)
    control:initialise()
    control:instantiate()
    control.itemheight, control.font, control.drawBorder = RH, FONT, true
    control.selected = 0
    parent:addChild(control)
    return control
end

local function setupWindow(class, width, height, title, playerNum)
    local w = math.min(width, getCore():getScreenWidth() - 40)
    local h = math.min(height, getCore():getScreenHeight() - 60)
    local window = ISCollapsableWindow.new(class,
        (getCore():getScreenWidth() - w) / 2, (getCore():getScreenHeight() - h) / 2, w, h)
    window.playerNum = playerNum
    window:setTitle(title)
    window:setResizable(false)
    window:setWantKeyEvents(true)
    return window
end

local function show(window)
    window:initialise()
    window:addToUIManager()
    window:setVisible(true)
    window:bringToTop()
    return window
end

function UI.close(window)
    if window.catalogWindow then window.catalogWindow:close() end
    if window.shareWindow then window.shareWindow:close() end
    local combo = window.selector
    if combo and combo.expanded and combo.popup and combo.popup.parentCombo == combo then
        combo:hidePopup()
        combo.expanded = false
    end
    if window.search then window.search:unfocus() end
    if window.quantity then window.quantity:unfocus() end
    window:setVisible(false)
    -- The base close only hides windows; catalog instances must leave UIManager.
    window:removeFromUIManager()
end
Window.close, Catalog.close, Sharing.close = UI.close, UI.close, UI.close

local function escape(window, key)
    if key == Keyboard.KEY_ESCAPE then window:close(); return true end
    return false
end
Window.onKeyRelease, Catalog.onKeyRelease, Sharing.onKeyRelease = escape, escape, escape

UI.fit = UIStyle.fit

function UI.itemName(fullType)
    local script = getScriptManager():getItem(fullType)
    return script and script:getDisplayName() or fullType, script
end

local function drawItem(list, y, item)
    local row, h = item.item, list.itemheight
    if y + list:getYScroll() + h < 0 or y + list:getYScroll() >= list.height then return y + h end
    if list.selected == item.index then list:drawRect(0, y, list.width, h, 0.28, 0.25, 0.85, 0.75) end
    list:drawRectBorder(0, y, list.width, h, 0.2, 0.7, 0.7, 0.7)
    if row.script then ISInventoryItem.renderScriptItemIcon(list, row.script, 6, y + 5, 1, h - 10, h - 10) end
    local x, right = h + 2, list.width - 24
    local amount = row.amountText or ""
    local availableWidth = right - x - getTextManager():MeasureStringX(FONT, amount) - 10
    local shade = row.done and 0.55 or 0.95
    list:drawText(UI.fit(row.name, availableWidth), x, y + 4, shade, shade, shade, 1, FONT)
    list:drawTextRight(amount, right, y + 4, 0.4, 0.9, 0.8, 1, FONT)
    list:drawText(UI.fit(row.detail or row.fullType, right - x), x, y + FH + 6, 0.65, 0.65, 0.65, 1, FONT)
    return y + h
end

local function selectedRow(list)
    return list.items[list.selected] and list.items[list.selected].item
end

local function selectedEntry(window)
    local row = selectedRow(window.list)
    local list = W.Client.getList(window.playerNum, window.listId)
    local value = row and list and list.entries[row.fullType]
    if value then return row, list, value end
end

function Window:initialise()
    ISCollapsableWindow.initialise(self)
    local top = self:titleBarHeight() + 10
    self.selector = ISComboBox:new(10, top, self.width - 140, BH, self, function(target)
        local id = target.selector:getOptionData(target.selector.selected)
        W.Client.select(target.playerNum, id)
    end)
    self.selector:initialise()
    self:addChild(self.selector)
    self.shareButton = button(self, self.width - 120, top, 110, text("Share"), Window.share)
    self.list = listbox(self, 10, top + BH + 30, self.width - 20, self.height - top - BH * 3 - 68)
    self.list.doDrawItem = drawItem
    local y = self.list:getBottom() + 10
    local gap, width = 7, (self.width - 41) / 4
    self.addButton = button(self, 10, y, width, text("Add"), Window.catalog)
    self.amountButton = button(self, 10 + (width + gap), y, width, text("Amount"), Window.amount)
    self.doneButton = button(self, 10 + (width + gap) * 2, y, width, text("Done"), Window.done)
    self.removeButton = button(self, 10 + (width + gap) * 3, y, width, text("Remove"), Window.remove)
    self.footerY = y + BH + 8
    self.nextRefresh = 0
end

local function rebuildRows(window, state)
    local list, pane = W.Client.selected(window.playerNum), window.list
    local selected, scroll = selectedRow(pane), pane:getYScroll()
    window.listId = list and list.id
    local selector = window.selector
    selector:clear()
    for _, candidate in ipairs(state.lists) do
        local label = candidate.owner == state.username and text("Personal") or text("SharedBy", candidate.owner)
        selector:addOptionWithData(label, candidate.id)
        if candidate.id == state.selectedId then selector.selected = #selector.options end
    end
    pane:clear()
    pane.selected = 0
    if list then
        local rows = {}
        for fullType, value in pairs(list.entries) do
            local name, script = UI.itemName(value.vehicleTypes and value.vehicleTypes[1] or fullType)
            if value.vehicleTypes then
                local class = getText("IGUI_VehicleType_" .. value.vehicleClass)
                if not name:find(class, 1, true) then name = name .. " (" .. class .. ")" end
            end
            rows[#rows + 1] = { fullType = fullType, name = name, script = script, amount = value.amount,
                done = value.done, amountText = value.done and text("Completed") or tostring(value.amount),
                vehicleTypes = value.vehicleTypes,
                detailLabel = value.vehicleTypes and text("VehicleVariants") or fullType }
        end
        table.sort(rows, function(a, b)
            if a.done ~= b.done then return not a.done end
            if a.name ~= b.name then return a.name < b.name end
            return a.fullType < b.fullType
        end)
        for _, row in ipairs(rows) do
            pane:addItem(row.name, row)
            if selected and selected.fullType == row.fullType then pane.selected = #pane.items end
        end
    end
    pane:setYScroll(scroll)
    window.shareButton:setEnable(list ~= nil and list.owner == state.username)
    window.addButton:setEnable(list ~= nil)
end

function Window:refresh()
    if self.isCollapsed then
        self.refreshDeferred = true
        return
    end
    local state = W.Client.state(self.playerNum)
    local now = getTimestampMs()
    local changed = self.displayedState ~= state or self.generation ~= state.generation
    if not changed and not self.refreshDeferred and (#self.list.items == 0 or now < self.nextRefresh) then return end
    self.nextRefresh = now + 750
    self.refreshDeferred = nil
    if changed then
        rebuildRows(self, state)
        self.displayedState, self.generation = state, state.generation
    end
    local items = self.list.items
    if #items == 0 then return end
    local counts = W.Client.carried(self.playerNum)
    for _, item in ipairs(items) do
        local row = item.item
        row.detail = text("Carried", W.Client.carriedCount(counts, row.fullType, row)) .. "  |  " .. row.detailLabel
    end
end

function Window:uncollapse()
    local collapsed = self.isCollapsed
    ISCollapsableWindow.uncollapse(self)
    -- Native hover expansion can happen without a collapsed prerender in between.
    if collapsed and not self.isCollapsed then self.refreshDeferred = true end
end

function Window:prerender()
    self:refresh()
    ISCollapsableWindow.prerender(self)
    if self.isCollapsed then return end
    local row = selectedRow(self.list)
    self.amountButton:setEnable(row ~= nil)
    self.doneButton:setEnable(row ~= nil)
    self.removeButton:setEnable(row ~= nil)
    self.doneButton:setTitle(text(row and row.done and "Reopen" or "Done"))
    self:drawText(UI.fit(text("HighlightHint"), self.width - 20), 10, self.selector:getBottom() + 7, 0.7, 0.7, 0.7, 1, FONT)
    local state = W.Client.state(self.playerNum)
    local footer = state.error and text("Error_" .. state.error) or (state.pending and text("Saving") or text("ManualHint"))
    self:drawText(UI.fit(footer, self.width - 20), 10, self.footerY, state.error and 1 or 0.7, 0.65, 0.65, 1, FONT)
end

function Window:catalog()
    local list = W.Client.selected(self.playerNum)
    if not list then return end
    if self.catalogWindow then self.catalogWindow:close() end
    local window = setupWindow(Catalog, 600, 510, text("Catalog"), self.playerNum)
    window.listId = list.id
    self.catalogWindow = show(window)
end

function Window:share()
    local list = W.Client.selected(self.playerNum)
    if not list then return end
    if self.shareWindow then self.shareWindow:close() end
    local window = setupWindow(Sharing, 510, 410, text("Sharing"), self.playerNum)
    window.source, window.listId = list, list.id
    self.shareWindow = show(window)
end

function Window:done()
    local row, list, value = selectedEntry(self)
    if row and value.done == row.done then
        W.Client.edit(self.playerNum, "done", { listId = list.id, fullType = row.fullType, done = not row.done })
    end
end

function Window:remove()
    local row, list = selectedEntry(self)
    if row then W.Client.edit(self.playerNum, "remove", { listId = list.id, fullType = row.fullType }) end
end

function Window:amount()
    local row, list, value = selectedEntry(self)
    if not row then return end
    local dialog = ISTextBox:new(0, 0, 340, 180, text("AmountPrompt"), tostring(value.amount), self,
        function(target, clicked)
            if clicked.internal == "OK" then
                local current = W.Client.getList(target.playerNum, list.id)
                if not current or not current.entries[row.fullType] then return end
                W.Client.edit(target.playerNum, "set", { listId = list.id, fullType = row.fullType,
                    amount = tonumber(clicked.parent.entry:getInternalText()) })
            end
        end, self.playerNum)
    dialog:initialise()
    dialog:setOnlyNumbers(true)
    dialog:setValidateFunction(nil, function(_, value)
        local number = tonumber(value)
        return number ~= nil and number == math.floor(number) and number >= 1 and number <= 9999
    end)
    dialog:addToUIManager()
    dialog.entry:focus()
end

local catalogItems
function UI.catalog()
    if catalogItems then return catalogItems end
    catalogItems = {}
    local items = getAllItems()
    for i = 0, items:size() - 1 do
        local script = items:get(i)
        if not script:getObsolete() and not script:isHidden() then
            local name, fullType = script:getDisplayName(), script:getFullName()
            catalogItems[#catalogItems + 1] = { name = name, fullType = fullType, script = script,
                search = string.lower(name .. " " .. fullType) }
        end
    end
    table.sort(catalogItems, function(a, b)
        if a.name ~= b.name then return a.name < b.name end
        return a.fullType < b.fullType
    end)
    return catalogItems
end

function Catalog:initialise()
    ISCollapsableWindow.initialise(self)
    local top = self:titleBarHeight() + 10
    self.search = entry(self, 10, top, self.width - 20)
    self.search:setClearButton(true)
    self.search:setTooltip(text("SearchHint"))
    self.list = listbox(self, 10, top + BH + 10, self.width - 20, self.height - top - BH * 2 - 56)
    self.list.doDrawItem = drawItem
    local y = self.list:getBottom() + 10
    self.quantity = entry(self, 10, y, 70, "1")
    self.quantity:setOnlyNumbers(true)
    self.quantity:setTooltip(text("AmountPrompt"))
    self.addButton = button(self, 90, y, self.width - 100, text("AddTo", self.listId), Catalog.add)
    self.search:focus()
    self:filter()
end

function Catalog:filter()
    local query = string.lower(self.search:getInternalText())
    if query == self.query then return end
    self.query = query
    self.list:clear()
    self.list.selected = 0
    self.list:setYScroll(0)
    for _, row in ipairs(UI.catalog()) do
        if query == "" or row.search:find(query, 1, true) then self.list:addItem(row.name, row, row.fullType) end
    end
end

function Catalog:prerender()
    self:filter()
    ISCollapsableWindow.prerender(self)
    local n = tonumber(self.quantity:getInternalText())
    local valid = n and n == math.floor(n) and n >= 1 and n <= 9999
    local state = W.Client.state(self.playerNum)
    local row, list = selectedRow(self.list), W.Client.getList(self.playerNum, self.listId)
    local removing = row and list and list.entries[row.fullType] ~= nil
    self.actionType, self.removing = row and row.fullType, removing
    self.addButton:setTitle(text(removing and "RemoveFrom" or "AddTo", list and list.owner or self.listId))
    self.quantity:setEditable(not removing)
    self.addButton:setEnable(row ~= nil and list ~= nil and not state.pending and (removing or valid == true))
    local status = state.error and text("Error_" .. state.error)
        or (state.pending and text("Saving") or text("CatalogCount", #self.list.items))
    self:drawText(UI.fit(status, self.width - 20), 10, self.addButton:getBottom() + 7, 0.7, 0.7, 0.7, 1, FONT)
end

function Catalog:add()
    local row, list = selectedRow(self.list), W.Client.getList(self.playerNum, self.listId)
    if not row or not list or W.Client.state(self.playerNum).pending then return end
    if self.actionType ~= row.fullType or self.removing ~= (list.entries[row.fullType] ~= nil) then return end
    if self.removing then
        W.Client.edit(self.playerNum, "remove", { listId = self.listId, fullType = row.fullType })
    else
        W.Client.edit(self.playerNum, "addMany", { listId = self.listId,
            entries = { { fullType = row.fullType, amount = tonumber(self.quantity:getInternalText()) } } })
    end
end

function Sharing:initialise()
    ISCollapsableWindow.initialise(self)
    local top = self:titleBarHeight() + 10
    self.selector = ISComboBox:new(10, top, self.width - 120, BH, self)
    self.selector:initialise()
    self.selector:instantiate()
    self.selector:setEditable(true)
    self.selector.showPopup = function(control)
        -- A new search must not reuse a previously selected recipient.
        self:refreshPlayers()
        control:setFilterText(nil)
        if control.editor then control.editor:setText("") end
        ISComboBox.showPopup(control)
    end
    self:addChild(self.selector)
    self.addButton = button(self, self.width - 100, top, 90, text("Add"), Sharing.addMember)
    self.list = listbox(self, 10, top + BH + 10, self.width - 20, self.height - top - BH * 4 - 65)
    self.list.itemheight = BH
    local members = {}
    for username in pairs(self.source.members) do members[#members + 1] = username end
    table.sort(members)
    for _, username in ipairs(members) do self.list:addItem(username, username) end
    local y = self.list:getBottom() + 8
    self.removeButton = button(self, 10, y, 170, text("RemoveMember"), Sharing.removeMember)
    self.faction = ISTickBox:new(10, y + BH + 8, self.width - 20, BH, "", self, function() end)
    self.faction:initialise()
    self.faction:addOption(text("Faction"))
    self.faction:setSelected(1, self.source.faction ~= nil and self.source.faction ~= false)
    local player = getSpecificPlayer(self.playerNum)
    local faction = player and Faction.getPlayerFaction(player)
    self.faction.enable = faction ~= nil
    self:addChild(self.faction)
    self.saveButton = button(self, 10, self.faction:getBottom() + 8, self.width - 20, text("SaveSharing"), Sharing.save)
    self:refreshPlayers()
end

function Sharing:refreshPlayers()
    local excluded, names = {[self.source.owner] = true}, {}
    for _, row in ipairs(self.list.items) do excluded[row.item] = true end
    if isClient() then
        local players = getOnlinePlayers()
        for i = 0, players:size() - 1 do
            local username = players:get(i):getUsername()
            if username and username ~= "" and not excluded[username] then
                names[#names + 1] = username
                excluded[username] = true
            end
        end
    end
    table.sort(names)
    self.selector:clear()
    self.selector:addOption(text(#names == 0 and "NoOnlinePlayers" or "SelectPlayer"))
    for _, username in ipairs(names) do self.selector:addOptionWithData(username, username) end
    self.selector.selected = 1
    self.selector:setToolTipMap({defaultTooltip = text("UsernameHint")})
end

function Sharing:prerender()
    ISCollapsableWindow.prerender(self)
    self.addButton:setEnable(not self.selector.expanded and #self.list.items < 32
        and self.selector:getOptionData(self.selector.selected) ~= nil)
    self.removeButton:setEnable(self.list.items[self.list.selected] ~= nil)
end

function Sharing:addMember()
    local username = self.selector:getOptionData(self.selector.selected)
    if self.selector.expanded or not username or username == self.source.owner
        or #username > 64 or #self.list.items >= 32 then return end
    for _, row in ipairs(self.list.items) do if row.item == username then return end end
    local players = getOnlinePlayers()
    for i = 0, players:size() - 1 do
        if players:get(i):getUsername() == username then
            self.list:addItem(username, username)
            break
        end
    end
    self:refreshPlayers()
end

function Sharing:removeMember()
    local row = self.list.items[self.list.selected]
    if row then self.list:removeItem(row.text) end
    self:refreshPlayers()
end

function Sharing:save()
    local members = {}
    for _, row in ipairs(self.list.items) do members[#members + 1] = row.item end
    W.Client.edit(self.playerNum, "share", { listId = self.listId, members = members,
        faction = self.faction:isSelected(1) })
    self:close()
end

function UI.open(playerNum)
    playerNum = playerNum or 0
    W.Client.sync(playerNum)
    local window = UI.windows[playerNum]
    if not window then
        window = show(setupWindow(Window, 600, 470, text("Title"), playerNum))
        UI.windows[playerNum] = window
    else
        window.refreshDeferred = true
        window:addToUIManager()
        window:setVisible(true)
        window:bringToTop()
    end
    return window
end

function UI.toggle(playerNum)
    local window = UI.windows[playerNum]
    if window and window:getIsVisible() then window:close() else UI.open(playerNum) end
end

Events.OnMainMenuEnter.Add(function()
    for _, window in pairs(UI.windows) do
        window:close()
    end
    UI.windows, catalogItems = {}, nil
end)
return UI
