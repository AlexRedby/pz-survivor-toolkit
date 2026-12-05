if not getActivatedMods():contains("RealisticDash") then return end
require "TimedActions/ISDeviceMediaAction"

PZSTVehicleRadioMediaAction = ISDeviceMediaAction:derive("PZSTVehicleRadioMediaAction")
local Action = PZSTVehicleRadioMediaAction

local function installedRadio(character, part)
    local vehicle = character and character:getVehicle()
    if not vehicle or not part or part:getVehicle() ~= vehicle or vehicle:getSeat(character) < 0
        or character:isDead() or vehicle:getPartById(part:getId()) ~= part then return end
    local item, device = part:getInventoryItem(), part:getDeviceData()
    if item and item:getFullType() == "Base.RadioRed" and device and device:getParent() == part
        and device:getMediaType() == 0 then return item, device end
end

function Action:currentDevice()
    local radio, device = installedRadio(self.character, self.part)
    if radio and radio:getID() == self.radioId then return device end
end

function Action:input(device)
    if device:hasMedia() then return end
    local root = self.character:getInventory()
    local item = root:getItemWithID(self.discId)
    if item and item:getContainer() == root and item:isRecordedMedia()
        and item:getMediaType() == device:getMediaType()
        and item:getRecordedMediaIndex() == self.mediaIndex then return item end
end

function Action:isValid()
    local device = self:currentDevice()
    if not device then return false end
    -- Server effects may arrive before the timed-action Done packet. Continue
    -- observing the same radio on the client until the native action ends.
    if isClient() then return true end
    if self.isRemove then return device:hasMedia() and device:getMediaIndex() == self.mediaIndex end
    return self:input(device) ~= nil
end

function Action:complete()
    if isClient() then return true end
    local device = self:currentDevice()
    if not device then return false end
    if self.isRemove then
        if not device:hasMedia() or device:getMediaIndex() ~= self.mediaIndex then return false end
        device:removeMediaItem(self.character:getInventory())
    else
        local item = self:input(device)
        if not item then return false end
        device:addMediaItem(item)
    end
    return true
end

function Action:new(character, part, radioId, isRemove, mediaIndex, discId)
    local action = ISBaseTimedAction.new(self, character)
    action.part = part
    action.radioId = radioId
    action.isRemove = isRemove
    action.mediaIndex = mediaIndex
    action.discId = discId
    action.stopOnWalk = false
    action.stopOnRun = true
    action.ignoreHandsWounds = true
    action.maxTime = action:getDuration()
    return action
end

function Action.fromMenu(character, part, disc)
    local radio, device = installedRadio(character, part)
    if not radio then return end
    if not disc then
        if device:hasMedia() then
            return Action:new(character, part, radio:getID(), true, device:getMediaIndex(), 0), true
        end
        return nil, true
    end
    local root = character:getInventory()
    if device:hasMedia() or disc:getContainer() ~= root or root:getItemWithID(disc:getID()) ~= disc
        or not disc:isRecordedMedia() or disc:getMediaType() ~= device:getMediaType() then return nil, true end
    return Action:new(character, part, radio:getID(), false, disc:getRecordedMediaIndex(), disc:getID()), true
end

return Action
