if isServer() or not getActivatedMods():contains("RealisticDash") then return end
local Action = require "ToolkitVehicleRadioMediaAction"
local Proof = require "PZSurvivorToolkit/SourceProof"

Events.OnGameStart.Add(function()
    local dash = ISVehicleDashboard
    local file = "Z_PatchVehicleDashboard_RadioPremium.lua"
    if not dash or not Proof.closure(dash._radioAddMediaAux, file)
        or not Proof.closure(dash._radioRemoveMedia, file)
        or not Proof.closure(dash._ydBroadcastRadioSource, file)
        or not Proof.matches("media/lua/client/Vehicles/ISUI/" .. file, 1905188358, "RealisticDash", true) then return end

    local add, remove = dash._radioAddMediaAux, dash._radioRemoveMedia
    function dash:_radioAddMediaAux(item)
        local part = self:_getVehicleRadioPart()
        if not item then return end
        local action, supported = Action.fromMenu(self.character, part, item)
        if not supported then return add(self, item) end
        if not action then return end
        self.__radioMediaNameCache = item:getDisplayName()
        self.__radioSource = "cd"
        self:_ydBroadcastRadioSource("cd")
        self.__radioCdPaused = false
        ISTimedActionQueue.add(action)
    end
    function dash:_radioRemoveMedia()
        local action, supported = Action.fromMenu(self.character, self:_getVehicleRadioPart())
        if not supported then return remove(self) end
        if not action then return end
        self.__radioMediaNameCache = nil
        ISTimedActionQueue.add(action)
        self.__radioSource = "radio"
        self:_ydBroadcastRadioSource("radio")
        self.__radioCdPaused = false
    end
end)
