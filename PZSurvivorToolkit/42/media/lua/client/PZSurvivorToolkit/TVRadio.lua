require "PZSurvivorToolkit/Settings"
require "PZSurvivorToolkit/TVDeviceResolver"
local Identity = require "PZSurvivorToolkit/TVRadioIdentity"

local Toolkit = PZSurvivorToolkit
local TVRadio = {}
Toolkit.TVRadio = TVRadio

local function isVHS(item)
    return item:isRecordedMedia() and item:getMediaType() == 1
end

local function reachableContainers(player)
    -- Rebuild the native loot list: range, walls, vehicles, safehouses and locks.
    getPlayerLoot(player:getPlayerNum()):refreshBackpacks()
    return ISInventoryPaneContextMenu.getContainers(player)
end

local function hasUnlockedSource(player, item)
    local source = item:getContainer()
    return source and not source:getOutermostContainer():isLockedToCharacter(player)
end

local function availableTapes(player)
    local containers = reachableContainers(player)
    local tapes, seen = {}, {}
    for i = 0, containers:size() - 1 do
        local container = containers:get(i)
        local items = container:getAllEvalRecurse(isVHS, ArrayList.new())
        for j = 0, items:size() - 1 do
            local item = items:get(j)
            if not seen[item] and isVHS(item) and hasUnlockedSource(player, item) then
                seen[item] = true
                tapes[#tapes + 1] = item
            end
        end
    end
    return tapes
end

local function canInsertTape(player, item)
    local containers = reachableContainers(player)
    if not isVHS(item) or not hasUnlockedSource(player, item) then return false end
    for i = 0, containers:size() - 1 do
        if containers:get(i):contains(item, true) then return true end
    end
    return false
end

local function installVHS()
    local class = RWMMergedTV
    if not class or TVRadio.tvClass == class then return end
    TVRadio.tvClass = class
    local addMedia, addMediaAux, bumper, createChildren = class.addMedia, class.addMediaAux,
        class.onBumperContext, class.createChildren
    local drawTexture = class.drawTexture
    class.drawTexture = function(self, texture, x, y, a, r, g, b, ...)
        if texture == self.noSignal and a == 160 and r == 120 then
            return self:drawTextureScaled(texture, x, y, a, r, g, b, ...)
        end
        return drawTexture(self, texture, x, y, a, r, g, b, ...)
    end
    class.addMedia = function(self, ...)
        if not Toolkit.Settings.improveVHSControls() then return addMedia(self, ...) end
        if self.deviceData:hasMedia() then return self:removeMedia() end
        local playerNum = self.player:getPlayerNum()
        local choices = {}
        for _, item in ipairs(availableTapes(self.player)) do
            choices[#choices + 1] = {item = item, watched = item:hasBeenSeen(self.player), name = item:getDisplayName()}
        end
        if #choices == 0 then return end
        local menu = ISContextMenu.get(playerNum, self.slotVHS:getAbsoluteX(), self.slotVHS:getAbsoluteY())
        table.sort(choices, function(a, b)
            if a.watched ~= b.watched then return not a.watched end
            return a.name < b.name
        end)
        for _, choice in ipairs(choices) do
            local option = menu:addOption(choice.name, self, self.addMediaAux, choice.item)
            if choice.watched then option.iconTexture = getTexture("media/ui/Tick_Mark-10.png") end
        end
        menu.mouseOver = 1
        if JoypadState.players[playerNum + 1] then
            menu.origin = JoypadState.players[playerNum + 1].focus
            setJoypadFocus(playerNum, menu)
        end
    end
    class.onBumperContext = function(self, ...)
        if Toolkit.Settings.improveVHSControls() and not self.deviceData:hasMedia() then
            return self:addMedia()
        end
        return bumper(self, ...)
    end
    class.addMediaAux = function(self, item, ...)
        if not Toolkit.Settings.improveVHSControls() then return addMediaAux(self, item, ...) end
        if not item or not self.player or not self.deviceData or self.deviceData:hasMedia() then return end
        if canInsertTape(self.player, item) then return RWMMedia.addMediaAux(self, item) end
    end
    class.createChildren = function(self, ...)
        local result = createChildren(self, ...)
        local slot = self.slotVHS
        local mouseUp, prerender = slot.onMouseUp, slot.prerender
        local hoverColor, tooltip = slot.backgroundColorMouseOver, slot.tooltip
        -- Vanilla drag parsing handles individual items and expanded/collapsed stacks.
        slot.functionTarget, slot.mouseEnabled = self, true
        slot.onVerifyItem = function(panel, item) return not panel.deviceData:hasMedia() and isVHS(item) end
        slot.onItemDropped = function(panel, items) panel:addMediaAux(items[1]) end
        slot.onMouseUp = function(button, x, y)
            if Toolkit.Settings.improveVHSControls() and ISMouseDrag.dragging then
                button.pressed = false
                button.boxOccupied = self.deviceData:hasMedia()
                return ISItemDropBox.onMouseUp(button, x, y)
            end
            return mouseUp(button, x, y)
        end
        slot.prerender = function(button, ...)
            local enabled = Toolkit.Settings.improveVHSControls()
            button.tooltip = enabled and getText("UI_PZSurvivorToolkit_vhs_slot_tooltip") or tooltip
            button.backgroundColorMouseOver = hoverColor
            if enabled and ISMouseDrag.dragging then
                local valid = ISItemDropBox.hasValidItemInDrag(button)
                button.backgroundColorMouseOver = valid
                    and {r = 0.1, g = 0.45, b = 0.1, a = 0.7} or {r = 0.5, g = 0.1, b = 0.1, a = 0.7}
            end
            return prerender(button, ...)
        end
        return result
    end
end

local function updateCloseButton(window)
    local button = window.closeButton
    if not button then return end
    local keepOpen = Toolkit.Settings.keepMediaWindowOpen()
    button:setVisible(keepOpen)
    if keepOpen then
        button:setX(window:getWidth() - button:getWidth() - 3)
        button:setY(3)
        button:bringToTop()
    end
end

function TVRadio.settingsChanged()
    local class = TVRadio.windowClass
    if not class then return end
    for _, instances in ipairs({class.instances, class.instancesIso}) do
        for _, window in pairs(instances) do updateCloseButton(window) end
    end
end

local function install()
    if not getActivatedMods():contains("TVRadio_ReInvented") or not ISRadioWindow then return end
    installVHS()
    local class = ISRadioWindow
    if TVRadio.windowClass == class then return end
    TVRadio.windowClass = class
    local activate, prerender, outside, read, clear = class.activate, class.prerender,
        class.onMouseDownOutside, class.readFromObject, class.clear
    local resolver = Toolkit.TVDeviceResolver
    local identity = Identity and Identity.build(class, resolver)
    class.clear = function(self, ...)
        self._toolkitRadioBinding = nil
        return clear(self, ...)
    end
    class.readFromObject = function(self, player, device)
        self._toolkitRadioBinding = nil
        local fullType, binding, data = resolver.resolve(device)
        local result
        if identity and fullType then result = identity.read(self, fullType, player, device)
        else result = read(self, player, device) end
        -- Upstream read clears the old binding itself. Publish only after it succeeds
        -- and still owns the intended device; rejected/failed/reentrant reads stay uncached.
        if data and self.player == player and self.device == device and self.deviceData == data
            and self._toolkitRadioBinding == nil then
            self._toolkitRadioBinding = binding
        end
        return result
    end
    class.activate = function(...)
        local window = activate(...)
        if window then updateCloseButton(window) end
        return window
    end
    class.prerender = function(self, ...)
        local device, player, previous = self.device, self.player, self._toolkitRadioBinding
        local fullType, binding, data = resolver.resolve(device, previous)
        local result
        if identity and fullType then result = identity.render(self, fullType, ...)
        else result = prerender(self, ...) end
        if self._toolkitRadioBinding == previous then
            self._toolkitRadioBinding = data and self.device == device and self.player == player
                and self.deviceData == data and binding or nil
        end
        updateCloseButton(self)
        return result
    end
    class.onMouseDownOutside = function(self, ...)
        if Toolkit.Settings.keepMediaWindowOpen() then return end
        return outside(self, ...)
    end
end

-- Wrap the final upstream window class after loading.
Events.OnGameStart.Add(install)
