-- Disposable catalogue persistence proof. Never creates missing world resources.
local Catalog = require 'ItemCatalog'
local Persistence = {version = 2}
local activeConfig, readyProof, quitFrames, quitting

local function verifying(config)
    return config.options and config.options.verify_browse == true
end

function Persistence.requireSaved(config, saved)
    if config.options and config.options.world_template then
        assert(saved and saved.complete and saved.version == Catalog.version,
            'Saved catalogue absent/incomplete; refusing template regeneration')
        if verifying(config) then
            assert(saved.persistenceVersion == Persistence.version,
                'Saved catalogue lacks frozen item identities; verify and export a fresh catalogue')
        end
    end
end

local function entries(container, allowMoveableAlias)
    local result, seen, aliases, representative = {}, {}, 0, nil
    local items = assert(container:getItems(), 'Catalogue crate contents absent')
    for i = 0, items:size() - 1 do
        local item = items:get(i)
        local fullType = assert(item:getScriptItem(), 'Catalogue item script definition absent'):getFullName()
        local runtimeType = item:getFullType()
        local moveable = instanceof(item, 'Moveable')
        local sprite = moveable and item:getWorldSprite() or nil
        if runtimeType ~= fullType then
            assert(allowMoveableAlias and moveable and sprite and sprite:find('%S')
                and runtimeType == item:getModule() .. '.' .. sprite
                and fullType:sub(1, #item:getModule() + 1) == item:getModule() .. '.',
                'Unexpected catalogue runtime type: source=' .. fullType .. ' runtime=' .. runtimeType
                    .. ' sprite=' .. tostring(sprite))
            aliases = aliases + 1
            representative = representative or {source = fullType, runtime = runtimeType, sprite = sprite}
        end
        assert(not seen[fullType], 'Duplicate catalogue item type: ' .. fullType)
        seen[fullType] = true
        result[#result + 1] = {fullType = fullType, id = tostring(item:getID()), moveable = moveable,
            worldSprite = sprite}
    end
    table.sort(result, function(a, b) return a.fullType < b.fullType end)
    return result, aliases, representative
end

function Persistence.captureCrate(record, crate, object)
    record.persistenceVersion = Persistence.version
    crate.frozenItems = entries(assert(object:getContainer(), 'Catalogue crate container absent'))
    assert(#crate.frozenItems > 0, 'Catalogue crate is empty')
end

local function physicalCrate(crate, number)
    local square = assert(getCell():getGridSquare(crate.x, crate.y, 7), 'Saved catalogue crate tile absent')
    local found
    local objects = square:getObjects()
    for i = 0, objects:size() - 1 do
        local object = objects:get(i)
        local data = object:getModData().PZSTItemCatalogCrate
        if data then
            assert(not found, 'Duplicate catalogue crate on saved tile')
            assert(data.number == number and data.name == crate.name, 'Saved catalogue crate identity changed')
            local modData = object:getModData()
            assert(modData.crate_customContainerName == crate.name
                and modData.container_0_customContainerName == crate.name, 'Saved catalogue crate name changed')
            found = object
        end
    end
    assert(found, 'Saved catalogue crate absent')
    return found
end

function Persistence.validate(record, allowMoveableAlias)
    assert(record.persistenceVersion == Persistence.version and record.complete, 'Catalogue frozen manifest incomplete')
    local seenTypes, seenIDs, itemCount, lines = {}, {}, 0, {}
    local aliases, representative = 0, nil
    for number, crate in ipairs(record.crates) do
        local object = physicalCrate(crate, number)
        local actual, crateAliases, crateRepresentative = entries(
            assert(object:getContainer(), 'Saved catalogue container absent'), allowMoveableAlias)
        aliases = aliases + crateAliases
        representative = representative or crateRepresentative
        local expected = assert(crate.frozenItems, 'Saved catalogue frozen items absent')
        assert(#actual == #expected, 'Saved catalogue crate item count changed')
        local expectedByType, expectedByID, actualByType, actualByID = {}, {}, {}, {}
        for _, item in ipairs(expected) do
            assert(not expectedByType[item.fullType] and not expectedByID[item.id], 'Duplicate frozen catalogue type or item identity')
            expectedByType[item.fullType], expectedByID[item.id] = item, item
        end
        for _, item in ipairs(actual) do
            assert(not actualByID[item.id], 'Duplicate catalogue type or item identity')
            actualByType[item.fullType], actualByID[item.id] = item, item
        end
        local mismatches = {}
        for _, item in ipairs(expected) do
            local sameType, sameID = actualByType[item.fullType], actualByID[item.id]
            if not sameType or sameType.id ~= item.id or sameType.moveable ~= item.moveable
                    or sameType.worldSprite ~= item.worldSprite then
                mismatches[#mismatches + 1] = 'expectedType=' .. item.fullType .. ' actualType='
                    .. tostring(sameID and sameID.fullType or sameType and sameType.fullType or '<missing>')
                    .. ' expectedID=' .. item.id .. ' actualID=' .. tostring(sameType and sameType.id or '<missing>')
                    .. ' typeAtExpectedID=' .. tostring(sameID and sameID.fullType or '<missing>')
                    .. ' expectedSprite=' .. tostring(item.worldSprite)
                    .. ' actualSprite=' .. tostring(sameType and sameType.worldSprite or '<missing>')
            end
        end
        assert(#mismatches == 0, 'Saved catalogue item identity/type changed: crate=' .. number
            .. ' ' .. table.concat(mismatches, '; '))
        lines[#lines + 1] = number .. '\t' .. crate.x .. '\t' .. crate.y .. '\t' .. crate.name .. '\n'
        for _, item in ipairs(actual) do
            assert(not seenTypes[item.fullType] and not seenIDs[item.id], 'Duplicate catalogue type or item identity')
            seenTypes[item.fullType], seenIDs[item.id] = true, true
            itemCount = itemCount + 1
            lines[#lines + 1] = item.fullType .. '\t' .. item.id .. '\t' .. tostring(item.moveable)
                .. '\t' .. tostring(item.worldSprite) .. '\n'
        end
    end
    assert(itemCount == record.items and #record.crates > 0, 'Saved catalogue total item count changed')
    -- Adler components stay exactly representable in both Kahlua and offline Lua.
    local a, b = 1, 0
    local text = table.concat(lines)
    for index = 1, #text do
        a = (a + string.byte(text, index)) % 65521
        b = (b + a) % 65521
    end
    return {items = itemCount, crates = #record.crates, digest = tostring(a) .. ':' .. tostring(b),
        aliases = aliases, representativeAlias = representative}
end

function Persistence.ready(config, record)
    activeConfig = config
    if record.persistenceVersion ~= Persistence.version and not verifying(config) then return end
    local evidence = Persistence.validate(record, config.options and config.options.world_template ~= nil)
    evidence.phase = config.options and config.options.world_template and 'reload' or 'seed'
    evidence.identityVerified, evidence.regenerated = true, false
    readyProof = evidence
    PZSTItemCatalogPersistenceVerification = {complete = true, evidence = evidence}
    print('[ITEM_CATALOG] PERSISTENCE {"phase":"' .. evidence.phase .. '","items":' .. evidence.items
        .. ',"crates":' .. evidence.crates .. ',"digest":"' .. evidence.digest
        .. '","aliases":' .. evidence.aliases .. ',"identityVerified":true,"regenerated":false}')
    if evidence.representativeAlias then
        local alias = evidence.representativeAlias
        print('[ITEM_CATALOG] MOVEABLE_ALIAS source=' .. alias.source .. ' runtime=' .. alias.runtime
            .. ' sprite=' .. alias.sprite)
    end
end

-- Use the game's normal save-and-exit path after every browse receipt is written.
require('QueuePreflight').onTick(Events, function()
    if quitting or not readyProof or not verifying(activeConfig) then return end
    if not PZSTItemCatalogBrowseVerification or not PZSTItemCatalogBrowseVerification.complete then return end
    quitFrames = (quitFrames or 0) + 1
    if quitFrames < 30 then return end
    local ok, problem = pcall(function()
        assert(not isClient() and not isServer() and getWorld():getWorld() == Catalog.world,
            'Refusing native quit outside the disposable single-player catalogue')
        assert(isIngameState(), 'Catalogue left gameplay before native quit')
        print('[ITEM_CATALOG] QUIT {"phase":"' .. readyProof.phase .. '","native":true}')
        MainScreen:quitToDesktop()
    end)
    quitting = true
    if not ok then print('[ITEM_CATALOG] FAIL ' .. tostring(problem)) end
end)

return Persistence
