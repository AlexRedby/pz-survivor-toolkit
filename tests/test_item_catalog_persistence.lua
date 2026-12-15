local Catalog = dofile(ProjectRoot .. '/tests/native_queue/item-catalog/shared/ItemCatalog.lua')
local tick
Events = {OnTick = {Add = function(callback) tick = callback end}}
package.loaded.QueuePreflight = {onTick = function(events, callback) events.OnTick.Add(callback) end}
package.loaded.ItemCatalog = Catalog
local Persistence = dofile(ProjectRoot .. '/tests/native_queue/item-catalog/client/ItemCatalogPersistence.lua')
local function list(values)
    return {size = function() return #values end, get = function(_, index) return values[index + 1] end}
end
instanceof = function(value, class) return class == 'Moveable' and value.moveable == true end
local function item(fullType, id, scriptName, sprite, moveable)
    return {getFullType = function() return fullType end, getID = function() return id end,
        getScriptItem = function() return {getFullName = function() return scriptName or fullType end} end,
        getWorldSprite = function() return sprite end, getModule = function() return 'Base' end,
        moveable = moveable == true}
end
local objects, contents = {}, {item('Base.A', 43), item('Base.B', 44)}
local data = {PZSTItemCatalogCrate = {number = 1, name = '001 | Tools'},
    crate_customContainerName = '001 | Tools', container_0_customContainerName = '001 | Tools'}
local object = {getContainer = function() return {getItems = function() return list(contents) end} end,
    getModData = function() return data end}
objects[1] = object
getCell = function() return {getGridSquare = function(_, x, y, z)
    assert(x == 10 and y == 20 and z == 7)
    return {getObjects = function() return list(objects) end}
end} end
local record = {complete = true, version = Catalog.version, items = 2,
    crates = {{x = 10, y = 20, name = '001 | Tools'}}}
local config = {options = {verify_browse = true}}
local reload = {options = {verify_browse = true, world_template = '/sealed'}}
local function fails(callback, expected)
    local ok, reason = pcall(callback)
    assert(not ok and tostring(reason):find(expected, 1, true), tostring(reason))
end
fails(function() Persistence.requireSaved(reload, nil) end, 'refusing template regeneration')
fails(function() Persistence.requireSaved(reload, record) end, 'frozen item identities')
Persistence.requireSaved({options = {world_template = '/sealed'}}, record)
Persistence.captureCrate(record, record.crates[1], object)
Persistence.requireSaved(reload, record)
local original = Persistence.validate(record)
contents = {contents[2], contents[1]}
assert(Persistence.validate(record).digest == original.digest, 'Native collection ordering changed the frozen digest')
contents[1] = item('Base.B', 99)
fails(function() Persistence.validate(record) end, 'identity/type changed')
fails(function() Persistence.validate(record) end, 'expectedType=Base.B actualType=Base.B expectedID=44 actualID=99')
contents[1] = item('Base.B', 44)
contents[1] = item('Base.C', 44)
fails(function() Persistence.validate(record) end, 'expectedType=Base.B actualType=Base.C expectedID=44 actualID=<missing> typeAtExpectedID=Base.C')
contents[1] = item('Base.B', 44)
contents[2] = item('Base.B', 43)
fails(function() Persistence.validate(record) end, 'Duplicate catalogue item type')
contents[2] = item('Base.A', 43)
contents[3] = item('Mod.C', 45)
fails(function() Persistence.validate(record) end, 'item count changed')
contents[3] = nil
objects[2] = object
fails(function() Persistence.validate(record) end, 'Duplicate catalogue crate')
objects[2] = nil
data.PZSTItemCatalogCrate.number = 2
fails(function() Persistence.validate(record) end, 'crate identity changed')
data.PZSTItemCatalogCrate.number = 1
record.items = 3
fails(function() Persistence.validate(record) end, 'total item count changed')
record.items = 2
Persistence.ready(config, record)
assert(PZSTItemCatalogPersistenceVerification.evidence.phase == 'seed')
Persistence.ready(reload, record)
assert(PZSTItemCatalogPersistenceVerification.evidence.phase == 'reload'
    and PZSTItemCatalogPersistenceVerification.evidence.digest == original.digest)
local quitCalls = 0
MainScreen = {quitToDesktop = function() quitCalls = quitCalls + 1 end}
isClient = function() return false end
isServer = function() return false end
getWorld = function() return {getWorld = function() return Catalog.world end} end
isIngameState = function() return true end
for _ = 1, 40 do tick() end
assert(quitCalls == 0, 'Quit before browse completion')
PZSTItemCatalogBrowseVerification = {complete = true}
for _ = 1, 29 do tick() end
assert(quitCalls == 0, 'Quit before screenshots could settle')
tick(); tick()
assert(quitCalls == 1, 'Native quit was not called exactly once')
contents = {item('Base.PaintbrushCrafted', 397831297), item('Base.Paintbrush', 2108475429)}
Persistence.captureCrate(record, record.crates[1], object)
local brushDigest = Persistence.validate(record).digest
local frozen = record.crates[1].frozenItems
frozen[1], frozen[2] = frozen[2], frozen[1]
contents = {item('Base.Paintbrush', 2108475429), item('Base.PaintbrushCrafted', 397831297)}
assert(Persistence.validate(record).digest == brushDigest, 'High native IDs/prefix types changed after live/frozen reorder')
contents = {item('Base.Mov_Test', 43, nil, 'native_sprite_01', true), item('Base.A', 44)}
Persistence.captureCrate(record, record.crates[1], object)
assert(record.persistenceVersion == 2, 'Persistence schema was not updated')
local sourceDigest = Persistence.validate(record).digest
contents[1] = item('Base.native_sprite_01', 43, 'Base.Mov_Test', 'native_sprite_01', true)
fails(function() Persistence.validate(record) end, 'Unexpected catalogue runtime type')
local loaded = Persistence.validate(record, true)
assert(loaded.digest == sourceDigest and loaded.aliases == 1
    and loaded.representativeAlias.source == 'Base.Mov_Test', 'Native alias changed stable identity/digest')
contents[1] = item('Base.wrong_sprite', 43, 'Base.Mov_Test', 'wrong_sprite', true)
fails(function() Persistence.validate(record, true) end, 'expectedSprite=native_sprite_01 actualSprite=wrong_sprite')
contents[1] = item('Base.wrong_type', 43, 'Base.Mov_Test', 'native_sprite_01', true)
fails(function() Persistence.validate(record, true) end, 'Unexpected catalogue runtime type')
contents[1] = item('Other.native_sprite_01', 43, 'Base.Mov_Test', 'native_sprite_01', true)
fails(function() Persistence.validate(record, true) end, 'Unexpected catalogue runtime type')
contents[1] = item('Base.native_sprite_01', 43, 'Base.Mov_Test', 'native_sprite_01', false)
fails(function() Persistence.validate(record, true) end, 'Unexpected catalogue runtime type')
contents[1] = item('Base.native_sprite_01', 99, 'Base.Mov_Test', 'native_sprite_01', true)
fails(function() Persistence.validate(record, true) end, 'expectedID=43 actualID=99')
print('Item catalogue persistence passed: physical manifest, saved identities and normal quit gating.')
