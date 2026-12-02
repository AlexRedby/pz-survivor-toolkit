local Catalog = dofile(ProjectRoot .. '/tests/native_queue/item-catalog/shared/ItemCatalog.lua')
local function script(id, name, hidden, obsolete)
    return {getFullName = function() return id end, getDisplayName = function() return name end,
        isHidden = function() return hidden end, getObsolete = function() return obsolete end}
end
local source = {script('Base.A', 'Same'), script('Mod.B', 'Same'), script('Base.A', 'Same'),
    script('Base.Hidden', 'Hidden', true), script('Base.Old', 'Old', false, true)}
local rows, skipped = Catalog.list({size = function() return #source end, get = function(_, i) return source[i + 1] end})
assert(#rows == 2 and skipped == 2 and rows[1].fullType == 'Base.A' and rows[2].fullType == 'Mod.B',
    'Catalogue lost same-name variants, duplicated a full type or included hidden/obsolete scripts')
local groups = {A = {}, B = {{id = 'last'}}}
for i = 1, 161 do groups.A[i] = {id = i} end
local crates, width, height = Catalog.pack(groups, function(id) return id end)
assert(#crates == 4 and #crates[1].items == 80 and #crates[2].items == 80 and #crates[3].items == 1)
local seen, squares = {}, {}
local furniture = {getFullType = function() return 'Base.industry_01_1' end}
furniture.getScriptItem = function() return script('Base.Mov_ConcreteMixer', 'Concrete mixer') end
assert(Catalog.scriptType(furniture) == 'Base.Mov_ConcreteMixer')
furniture.getScriptItem = function() return nil end
assert(Catalog.scriptType(furniture) == 'Base.industry_01_1')
local originalFactory = instanceItem
local function nativeItem(kind, bytes, fails)
    local item = {bytes = bytes, initialized = 0}
    function item:isAnimalCorpse() return kind == 'animal' end
    function item:isHumanCorpse() return kind == 'human' end
    function item:getByteData() return self.bytes end
    function item:createAndStoreDefaultDeadBody(square)
        assert(square == nil, 'Catalogue corpse preparation placed a body in the world')
        self.initialized = self.initialized + 1
        if fails == 'throw' then error('native factory failed') end
        if fails == 'empty' then return {} end
        if fails then return nil end
        self.bytes = {}; return {}
    end
    return item
end
local itemFixtures = {['Base.Animal'] = nativeItem(), ['Mod.Pen'] = nativeItem(),
    ['Mod.CorpseAnimal'] = nativeItem('animal'), ['Mod.CorpseMale'] = nativeItem('human'),
    ['Mod.CorpseFemale'] = nativeItem('human'), ['Mod.ExistingCorpse'] = nativeItem('animal', {}),
    ['Mod.BrokenCorpse'] = nativeItem('animal', nil, true),
    ['Mod.ThrowingCorpse'] = nativeItem('human', nil, 'throw'),
    ['Mod.EmptyCorpse'] = nativeItem('animal', nil, 'empty')}
instanceItem = function(id) return itemFixtures[id] end
local crate = {isItemAllowed = function(_, item) return item == itemFixtures['Mod.Pen'] end}
local carrier, reason = Catalog.itemForCrate('Base.Animal', crate)
assert(not carrier and reason == 'native crate rejects item')
assert(Catalog.itemForCrate('Mod.Pen', crate) == itemFixtures['Mod.Pen'])
crate.isItemAllowed = function() return true end
for _, id in ipairs({'Mod.CorpseAnimal', 'Mod.CorpseMale', 'Mod.CorpseFemale'}) do
    local item = assert(Catalog.itemForCrate(id, crate))
    assert(item == itemFixtures[id] and item.initialized == 1 and item:getByteData(),
        'Catalogue accepted an uninitialized native corpse placeholder')
    assert(Catalog.itemForCrate(id, crate) == item and item.initialized == 1,
        'Catalogue regenerated already serialized corpse state')
end
local existing = itemFixtures['Mod.ExistingCorpse']; local originalBytes = existing.bytes
assert(Catalog.itemForCrate('Mod.ExistingCorpse', crate) == existing
    and existing.bytes == originalBytes and existing.initialized == 0,
    'Catalogue replaced native corpse byteData')
for _, id in ipairs({'Mod.BrokenCorpse', 'Mod.ThrowingCorpse', 'Mod.EmptyCorpse'}) do
    local missing, problem = Catalog.itemForCrate(id, crate)
    assert(not missing and problem:find('native corpse initialization failed', 1, true),
        'Catalogue accepted a corpse whose native initialization failed')
end
assert(itemFixtures['Mod.Pen'].initialized == 0, 'Catalogue initialized an ordinary item as a corpse')
instanceItem = originalFactory
for _, crate in ipairs(crates) do
    local tile = crate.dx .. ',' .. crate.dy
    assert(not squares[tile] and crate.dx > 1 and crate.dy > 1 and crate.dx < width - 1 and crate.dy < height - 1)
    squares[tile] = true
    for _, item in ipairs(crate.items) do assert(not seen[item.id]); seen[item.id] = true end
end
for i = 1, 161 do assert(seen[i]) end
assert(seen.last and crates[3].label == 'A (3/3)' and crates[4].label == 'B')
assert(Catalog.tsv('a\tb\nc\r') == 'a b c ')
local board, barrier = {}, false
for x = 0, 4 do for y = 0, 4 do
    local point = {x = x, y = y}
    function point:canStand() return true end
    function point:isFree() return not (self.x == 3 and self.y == 3) end
    function point:isBlockedTo(other) return barrier and (self.x < 2) ~= (other.x < 2) end
    board[x .. ',' .. y] = point
end end
local accessRecord = {minX = 0, minY = 0, width = 5, height = 5, crates = {{x = 3, y = 3, name = 'far'}}}
local function tile(x, y) return board[x .. ',' .. y] end
local access, connected = Catalog.access(accessRecord, 0, 0, tile)
assert(connected == 24 and access[1] and tile(access[1].x, access[1].y):isFree(false),
    'Catalogue connected native aisle lost a reachable crate')
barrier = true
local ok, problem = pcall(Catalog.access, accessRecord, 0, 0, tile)
assert(not ok and tostring(problem):find('no connected aisle', 1, true),
    'Catalogue accessibility accepted an isolated free aisle')
print('Item catalogue planning passed: full-type identity, playable filters, lossless crate pages and aisle bounds.')
