if isServer() or not getActivatedMods():contains("RealisticDash") then return end
local Action = require "ToolkitVehicleRadioMediaAction"
local Proof = require "PZSurvivorToolkit/SourceProof"
local MEDIA_SYNC_WAIT_MS = 5000
local awaiting = {}

local function source(panel)
    return panel:_ydGetSharedRadioSource() or panel.__radioSource or "radio"
end

local function observe(action, receipt, broadcast)
    local panel = receipt.panel
    local device = action:currentDevice()
    if not device or device ~= receipt.device or panel.vehicle ~= action.part:getVehicle()
        or panel.character ~= action.character then return true end
    if device:hasMedia() then
        if device:getMediaIndex() ~= action.mediaIndex then return true end
        if action.isRemove then return false end
    elseif not action.isRemove then
        return false
    end

    panel.__radioMediaNameCache = receipt.title
    if receipt.source == source(panel) and receipt.selection == panel.toolkitRadioSourceSelection then
        local target = action.isRemove and "radio" or "cd"
        panel.__radioSource, panel.__radioCdPaused = target, false
        broadcast(panel, target)
    end
    return true
end

Events.OnGameStart.Add(function()
    local dash = ISVehicleDashboard
    local file = "Z_PatchVehicleDashboard_RadioPremium.lua"
    if not dash or not Proof.closure(dash._radioAddMediaAux, file)
        or not Proof.closure(dash._radioRemoveMedia, file)
        or not Proof.closure(dash._ydBroadcastRadioSource, file)
        or not Proof.closure(dash._ydGetSharedRadioSource, file)
        or not Proof.matches("media/lua/client/Vehicles/ISUI/" .. file, 1905188358, "RealisticDash", true) then return end

    local add, remove = dash._radioAddMediaAux, dash._radioRemoveMedia
    local broadcast, perform = dash._ydBroadcastRadioSource, Action.perform
    function dash:_ydBroadcastRadioSource(value)
        -- Source changes outside this observer include native manual controls.
        if self.vehicle and (value == "radio" or value == "cd") then
            self.toolkitRadioSourceSelection = (self.toolkitRadioSourceSelection or 0) + 1
        end
        return broadcast(self, value)
    end
    local function enqueue(panel, action, title)
        -- Only fields named by Action.new are serialized by NetTimedAction.
        action.toolkitRadioReceipt = {panel=panel, device=action:currentDevice(), title=title, source=source(panel),
            selection=panel.toolkitRadioSourceSelection}
        ISTimedActionQueue.add(action)
    end
    function dash:_radioAddMediaAux(item)
        local part = self:_getVehicleRadioPart()
        if not item then return end
        local action, supported = Action.fromMenu(self.character, part, item)
        if not supported then return add(self, item) end
        if not action then return end
        enqueue(self, action, item:getDisplayName())
    end
    function dash:_radioRemoveMedia()
        local action, supported = Action.fromMenu(self.character, self:_getVehicleRadioPart())
        if not supported then return remove(self) end
        if not action then return end
        enqueue(self, action)
    end
    function Action:perform()
        local result = perform(self)
        local receipt = self.toolkitRadioReceipt
        if receipt then
            self.toolkitRadioReceipt = nil
            local slot = self.character:getPlayerNum()
            awaiting[slot] = nil
            if not observe(self, receipt, broadcast) then
                -- Host can deliver native completion before the device update.
                receipt.action, receipt.deadline = self, getTimestampMs() + MEDIA_SYNC_WAIT_MS
                awaiting[slot] = receipt
            end
        end
        return result
    end
    Events.OnPlayerUpdate.Add(function(player)
        if not player:isLocalPlayer() then return end
        local slot = player:getPlayerNum()
        local receipt = awaiting[slot]
        if receipt and (receipt.action.character ~= player or getTimestampMs() >= receipt.deadline
                or observe(receipt.action, receipt, broadcast)) then awaiting[slot] = nil end
    end)
end)
Events.OnMainMenuEnter.Add(function() awaiting = {} end)
