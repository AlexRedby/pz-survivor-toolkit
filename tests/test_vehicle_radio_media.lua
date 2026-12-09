-- Completion/presentation contracts with modeled native completion and replication.
-- Executes the real Toolkit action and dashboard adapter. Native Java actions,
-- packets and the upstream dashboard renderer are explicit doubles here.
local root = ProjectRoot .. '/PZSurvivorToolkit/42/media/lua/'
local function fixture(options)
    options = options or {}
    local callbacks, queued, clock = {}, {}, 1000
    PZSurvivorToolkit = {}
    local function event(name)
        callbacks[name] = {}
        return {Add = function(fn) callbacks[name][#callbacks[name] + 1] = fn end}
    end
    Events = {OnGameStart = event('start'), OnPlayerUpdate = event('update'),
        OnMainMenuEnter = event('menu')}
    isServer = function() return false end
    isClient = function() return options.client == true end
    getActivatedMods = function() return {contains = function(_, id) return id == 'RealisticDash' end} end
    getTimestampMs = function() return clock end
    ISBaseTimedAction = {}
    ISBaseTimedAction.__index = ISBaseTimedAction
    function ISBaseTimedAction:derive()
        local class = {}; class.__index = class
        return setmetatable(class, {__index = self})
    end
    function ISBaseTimedAction:new(character) return setmetatable({character = character}, self) end
    function ISBaseTimedAction:getDuration() return 20 end
    function ISBaseTimedAction:perform() self.nativePerformed = (self.nativePerformed or 0) + 1 end
    function ISBaseTimedAction:stop() self.nativeStopped = (self.nativeStopped or 0) + 1 end
    ISDeviceMediaAction = ISBaseTimedAction:derive()
    ISTimedActionQueue = {add = function(action) queued[#queued + 1] = action end}

    local character = {getPlayerNum = function() return 0 end, isLocalPlayer = function() return true end,
        isDead = function(self) return self.dead == true end}
    getSpecificPlayer = function(number) if number == 0 then return character end end
    local inventory = {items = {}}
    inventory.getItemWithID = function(self, id) return self.items[id] end
    character.getInventory = function() return inventory end
    local vehicle = {getSeat = function() return 0 end}
    character.getVehicle = function(self) return self.vehicle end
    character.vehicle = vehicle
    local radio = {id = 41, getFullType = function(self) return self.fullType or 'Base.RadioRed' end,
        getID = function(self) return self.id end}
    local part = {item = radio, getVehicle = function() return vehicle end,
        getId = function() return 'Radio' end, getInventoryItem = function(self) return self.item end}
    vehicle.getPartById = function(self, id) if id == 'Radio' then return self.part end end
    vehicle.part = part
    local data = {media = false, index = -1,
        getParent = function() return part end, getMediaType = function() return 0 end,
        hasMedia = function(self) return self.media end, getMediaIndex = function(self) return self.index end,
        addMediaItem = function(self, item)
            self.media, self.index = true, item:getRecordedMediaIndex()
            inventory.items[item.id] = nil; item.container = nil
        end,
        removeMediaItem = function(self) self.media, self.index = false, -1 end,
        getMediaData = function() return {getTranslatedItemDisplayName = function() return 'Authoritative CD' end} end}
    part.data = data
    part.getDeviceData = function(self) return self.data end
    local disc = {id = 71, container = inventory, getID = function(self) return self.id end,
        getContainer = function(self) return self.container end, isRecordedMedia = function() return true end,
        getMediaType = function() return 0 end, getRecordedMediaIndex = function() return 17 end,
        getDisplayName = function() return 'Selected CD' end}
    inventory.items[disc.id] = disc
    local dash = {character = character, vehicle = vehicle, __radioSource = 'radio', __radioCdPaused = true,
        __radioMediaNameCache = 'Previous title', broadcasts = {}, sharedSource = 'radio'}
    local originalAdd, originalRemove, originalBroadcast, originalShared
    ISVehicleDashboard = {
        _getVehicleRadioPart = function() return vehicle.part end,
        _radioAddMediaAux = function(self, item) self.fallbackAdd = item end,
        _radioRemoveMedia = function(self) self.fallbackRemove = true end,
        _ydBroadcastRadioSource = function(self, source)
            self.broadcasts[#self.broadcasts + 1] = source; self.sharedSource = source
        end,
        _ydGetSharedRadioSource = function(self) return self.sharedSource end,
    }
    originalAdd, originalRemove = ISVehicleDashboard._radioAddMediaAux, ISVehicleDashboard._radioRemoveMedia
    originalBroadcast, originalShared = ISVehicleDashboard._ydBroadcastRadioSource, ISVehicleDashboard._ydGetSharedRadioSource
    setmetatable(dash, {__index = ISVehicleDashboard})
    -- Explicit proof double: verifies exact reviewed origin, path and checksum
    -- requested by this adapter; SourceProof itself has independent tests.
    local proof = {
        closure = function(fn, file)
            assert(file == 'Z_PatchVehicleDashboard_RadioPremium.lua')
            assert(fn == originalAdd or fn == originalRemove or fn == originalBroadcast or fn == originalShared)
            return not options.foreignCallback
        end,
        matches = function(path, checksum, mod, adler)
            assert(path == 'media/lua/client/Vehicles/ISUI/Z_PatchVehicleDashboard_RadioPremium.lua'
                and checksum == 1905188358 and mod == 'RealisticDash' and adler == true)
            return not options.changedSource
        end,
    }
    local action
    require = function(name)
        if name == 'TimedActions/ISDeviceMediaAction' then return ISDeviceMediaAction end
        if name == 'PZSurvivorToolkit/SourceProof' then return proof end
        if name == 'ToolkitVehicleRadioMediaAction' then
            if not action then action = dofile(root .. 'shared/ToolkitVehicleRadioMediaAction.lua') end
            return action
        end
        error('unexpected require ' .. name)
    end
    dofile(root .. 'client/ZZToolkitVehicleRadioMedia.lua')
    local function fire(name, ...)
        for _, fn in ipairs(callbacks[name]) do fn(...) end
    end
    fire('start')
    return {dash = dash, character = character, vehicle = vehicle, part = part, radio = radio, data = data,
        disc = disc, queued = queued, fire = fire,
        update = function() fire('update', character) end,
        advance = function(ms) clock = clock + ms end}
end
local function unchanged(s)
    assert(s.dash.__radioSource == 'radio' and s.dash.__radioCdPaused == true
        and s.dash.__radioMediaNameCache == 'Previous title' and #s.dash.broadcasts == 0,
        'queueing or waiting must preserve displayed source, title and pause state')
end
local function queueInsert(s)
    s.dash:_radioAddMediaAux(s.disc)
    local action = assert(s.queued[1], 'supported insertion must queue a native media action')
    unchanged(s)
    assert(action.part == s.part and action.radioId == s.radio.id and action.mediaIndex == 17)
    return action
end
local function replicateInsert(s, index)
    s.data.media, s.data.index = true, index or 17
end
local function inserted(s)
    assert(s.dash.__radioSource == 'cd' and s.dash.__radioCdPaused == false
        and s.dash.__radioMediaNameCache == 'Selected CD' and #s.dash.broadcasts == 1
        and s.dash.broadcasts[1] == 'cd', 'confirmed insertion must present the completed CD exactly once')
end

for _, mode in ipairs({'sp', 'host'}) do
    local client = mode == 'host'
    local s = fixture({client = client})
    local action = queueInsert(s)
    if client then replicateInsert(s) else assert(action:complete()) end
    unchanged(s)
    action:perform()
    assert(action.nativePerformed == 1, 'completion observer must delegate native perform')
    inserted(s)
    s.update(); s.update(); inserted(s)

    s.dash.__radioCdPaused = true
    s.dash:_radioRemoveMedia()
    local remove = assert(s.queued[2])
    assert(s.dash.__radioSource == 'cd' and s.dash.__radioMediaNameCache == 'Selected CD'
        and s.dash.__radioCdPaused and #s.dash.broadcasts == 1,
        'pending ejection must retain the current CD presentation')
    if client then s.data.media, s.data.index = false, -1 else assert(remove:complete()) end
    remove:perform()
    assert(remove.nativePerformed == 1 and s.dash.__radioSource == 'radio'
        and s.dash.__radioMediaNameCache == nil and s.dash.__radioCdPaused == false
        and #s.dash.broadcasts == 2 and s.dash.broadcasts[2] == 'radio',
        'confirmed ejection must clear the title and select radio only at completion')
end

do
    local s = fixture({client = true})
    local action = queueInsert(s)
    action:perform(); unchanged(s)
    s.update(); unchanged(s)
    s.advance(200); replicateInsert(s); s.update(); inserted(s)
    s.update(); inserted(s)
end

for _, mutation in ipairs({'index', 'radio', 'part', 'device', 'vehicle', 'dead', 'expired', 'menu'}) do
    local s = fixture({client = true})
    local action = queueInsert(s)
    action:perform(); unchanged(s)
    if mutation == 'index' then replicateInsert(s, 99)
    else
        replicateInsert(s)
        if mutation == 'radio' then s.radio.id = 42
        elseif mutation == 'part' then s.vehicle.part = {}
        elseif mutation == 'device' then
            local replacement = {}
            for key, value in pairs(s.data) do replacement[key] = value end
            s.part.data = replacement
        elseif mutation == 'vehicle' then s.character.vehicle = {}
        elseif mutation == 'dead' then s.character.dead = true
        elseif mutation == 'expired' then s.advance(5001)
        elseif mutation == 'menu' then s.fire('menu') end
    end
    s.update(); unchanged(s)
    if mutation == 'index' then
        replicateInsert(s); s.update(); unchanged(s)
    end
end

do
    local s = fixture({client = true})
    local action = queueInsert(s)
    action:stop()
    assert(action.nativeStopped == 1)
    replicateInsert(s); s.update(); unchanged(s)
end

for _, source in ipairs({'radio', 'cd'}) do
    local s = fixture({client = true})
    local action = queueInsert(s)
    s.dash.__radioSource = source
    s.dash:_ydBroadcastRadioSource(source)
    action:perform()
    replicateInsert(s); s.update()
    assert(s.dash.__radioSource == source and #s.dash.broadcasts == 1
        and s.dash.__radioCdPaused == true and s.dash.__radioMediaNameCache == 'Selected CD',
        'manual source choice during pending media must survive completion while its actual title updates')
end

do
    local s = fixture({client = true})
    replicateInsert(s)
    s.dash.__radioSource, s.dash.sharedSource = 'cd', 'cd'
    s.dash:_radioRemoveMedia()
    local action = assert(s.queued[1])
    assert(s.dash.__radioMediaNameCache == 'Previous title' and s.dash.__radioCdPaused == true
        and #s.dash.broadcasts == 0)
    action:perform(); s.update()
    assert(s.dash.__radioMediaNameCache == 'Previous title' and s.dash.__radioSource == 'cd'
        and #s.dash.broadcasts == 0, 'Host ejection completion must wait for the removal effect')
    s.dash:_ydBroadcastRadioSource('cd')
    s.data.media, s.data.index = false, -1
    s.update()
    assert(s.dash.__radioMediaNameCache == nil and s.dash.__radioSource == 'cd'
        and s.dash.__radioCdPaused == true and #s.dash.broadcasts == 1,
        'late ejection updates actual title without undoing a manual selection made during the wait')
end

do
    local s = fixture({client = true})
    local action = queueInsert(s)
    action:perform()
    s.dash.sharedSource = 'cd'
    replicateInsert(s); s.update()
    assert(s.dash.__radioSource == 'radio' and #s.dash.broadcasts == 0
        and s.dash.__radioMediaNameCache == 'Selected CD',
        'changed shared source suppresses a late automatic source broadcast while retaining the confirmed title')
end

do
    local s = fixture()
    s.radio.fullType = 'Other.Radio'
    s.dash:_radioAddMediaAux(s.disc); s.dash:_radioRemoveMedia()
    assert(s.dash.fallbackAdd == s.disc and s.dash.fallbackRemove and #s.queued == 0,
        'unsupported radio must retain upstream menu behavior')
end

for _, unsupported in ipairs({{changedSource = true}, {foreignCallback = true}}) do
    local s = fixture(unsupported)
    s.dash:_radioAddMediaAux(s.disc); s.dash:_radioRemoveMedia()
    assert(s.dash.fallbackAdd == s.disc and s.dash.fallbackRemove and #s.queued == 0,
        'unreviewed premium source or callback must retain upstream callbacks')
end
print('Vehicle radio completion contracts passed: deferred presentation, native completion, late state, cancellation, ownership and manual source choice.')
