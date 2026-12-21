from pathlib import Path
import unittest

from lupa.lua51 import LuaRuntime


SHARED = Path(__file__).parent / 'native_queue/wring-clothing/shared'
FIXTURE = r'''
local List = {}
function List:size() return #self end
function List:get(index) return self[index + 1] end
function List:contains(value)
    for _, entry in ipairs(self) do if entry == value then return true end end
    return false
end
function List:remove(value)
    for index, entry in ipairs(self) do
        if entry == value then table.remove(self, index); return end
    end
    error('removal outside owning list')
end
local function list() return setmetatable({}, {__index = List}) end
local function container()
    local items = list()
    return {
        getItems = function() return items end,
        add = function(self, item) items[#items + 1] = item; item.owner = self end,
        Remove = function(_, item) items:remove(item); item.owner = nil end,
    }
end
local function item(id, kind, class, wetness)
    local contents = class == 'InventoryContainer' and container() or nil
    return {
        class = class,
        getID = function() return id end,
        getFullType = function() return kind end,
        getContainer = function(self) return self.owner end,
        getItemContainer = function() return contents end,
        getWorldItem = function(self) return self.world end,
        getBodyLocation = function() return 'base:socks' end,
        getWetness = function() return wetness end,
        getActualWeight = function() return .1 end,
    }
end
local function entry(item)
    return {getItem = function() return item end, getLocation = function() return 'base:socks' end}
end
local function square()
    return {
        objects = list(), special = list(), world = list(), attempts = 0,
        getObjects = function(self) return self.objects end,
        getSpecialObjects = function(self) return self.special end,
        getWorldObjects = function(self) return self.world end,
        transmitRemoveItemFromSquare = function(self, shelf)
            self.attempts = self.attempts + 1
            if not self.retainShelf then
                self.objects:remove(shelf)
                self.special:remove(shelf)
            end
        end,
    }
end

function instanceof(value, class) return value.class == class end
function getClassSimpleName() return 'ItemBodyLocation' end
function isServer() return false end

function fixture(kind, present)
    local root, floor, shelfTile = container(), square(), square()
    local starter = item(100, 'Base.Torch', 'DrainableComboItem')
    root:add(starter)
    local actor = {primary = starter, worn = list(), attached = list()}
    actor.attached[1] = entry(starter)
    function actor:getInventory() return root end
    function actor:getSquare() return floor end
    function actor:getWornItems() return self.worn end
    function actor:getAttachedItems() return self.attached end
    function actor:getPrimaryHandItem() return self.primary end
    function actor:getSecondaryHandItem() return self.secondary end
    local ids = {case = kind, mode = 'toolkit', items = {},
        origin = {x = 11, y = 20, z = 0}, source = {kind = kind, bag = false, world = false}}
    local s = {ids = ids, items = {}, player = actor, before = F.equipment(actor)}
    local f = {state = s, root = root, floor = floor, shelfTile = shelfTile}
    if kind == 'world' then
        local cell = {getGridSquare = function(_, x, y, z)
            if x == 11 and y == 19 and z == 0 then return shelfTile end
            if x == 11 and y == 20 and z == 0 then return floor end
        end}
        getCell = function() return cell end
        s.source = container()
        ids.source.world = {x = 11, y = 19, z = 0, index = 0}
        s.shelf = {class = 'IsoThumpable', getObjectIndex = function() return 0 end,
            getContainer = function() return s.source end, getSquare = function() return shelfTile end}
        if present then shelfTile.objects[1], shelfTile.special[1] = s.shelf, s.shelf end
    else
        s.bag = item(20, 'Base.Bag_Military', 'InventoryContainer')
        s.source, ids.source.bag = s.bag:getItemContainer(), s.bag:getID()
        f.payload = item(21, 'Base.Nails', 'ComboItem')
        s.source:add(f.payload)
        ids.capacityProfile = {bag = ids.source.bag, items = {{id = 21, type = 'Base.Nails'}}}
    end
    for index, name in ipairs(F.namesFor(ids)) do
        local wetness = name == 'cancelled' and 100 or 10
        local value = item(index, 'Base.Socks_Ankle', 'Clothing', wetness)
        local spec = F.nativeWetnessContract(value)
        spec.id, spec.type = index, value:getFullType()
        ids.items[name], s.items[name] = spec, value
        if present then root:add(value) end
    end
    return f
end

function leaveResidual(f, identity, where)
    local s = f.state
    local actual = ({garment = s.items.target, bag = s.bag, payload = f.payload})[identity]
    if where == 'world-pointer' then actual.world = {}; return end
    -- The replica can expose another handle for the same item ID.
    local value = item(actual:getID(), actual:getFullType(), actual.class)
    if where == 'inventory-nested' or where == 'world-nested' then
        local ordinaryBag = item(101, 'Base.Bag_Schoolbag', 'InventoryContainer')
        ordinaryBag:getItemContainer():add(value)
        if where == 'inventory-nested' then f.root:add(ordinaryBag)
        else f.floor.world[1] = entry(ordinaryBag) end
    elseif where == 'world' then f.floor.world[1] = entry(value)
    elseif where == 'hotbar' then s.player.attached[2] = entry(value)
    elseif where == 'worn' then
        value.owner = f.root
        s.player.worn[1] = entry(value)
    else s.player[where] = value end
end

function addForeignToSource(s)
    local foreign = item(200, 'Base.Socks_Ankle', 'Clothing', 10)
    s.source:add(foreign)
    return foreign
end
'''


class WringCleanupLuaTests(unittest.TestCase):
    def setUp(self):
        self.lua = LuaRuntime(unpack_returned_tuples=True)
        self.lua.execute("""
package.loaded.QueueEnergyPlacement = {}
package.loaded.QueuePreflightConfig = {token = 'cleanup-test'}
""")
        globals_ = self.lua.globals()
        globals_.F = self.lua.execute((SHARED / 'QueueWringClothing.lua').read_text(encoding='utf-8'))
        globals_.package.loaded.QueueWringClothing = globals_.F
        globals_.Cleanup = self.lua.execute((SHARED / 'QueueWringCleanup.lua').read_text(encoding='utf-8'))
        self.lua.execute(FIXTURE)

    def test_replica_observes_clear_actor_with_unrelated_equipment(self):
        self.lua.execute("""
local s = fixture('worn-bag', false).state
local proof = assert(Cleanup.observe(s, s.before, 3))
assert(proof.case == 'worn-bag' and proof.token == 'cleanup-test' and proof.ordinal == 3)
assert(proof.clothes.target == s.ids.items.target.id and proof.source.bag == s.ids.source.bag)
assert(proof.before == s.before and proof.after.primary.id == s.before.primary.id)
""")

    def test_replica_rejects_owned_id_in_inventory_world_or_equipment(self):
        locations = ('inventory-nested', 'world-nested', 'world', 'hotbar', 'primary', 'secondary', 'worn')
        for identity in ('garment', 'bag', 'payload'):
            for location in locations + (() if identity == 'payload' else ('world-pointer',)):
                with self.subTest(identity=identity, location=location):
                    self.lua.execute("""
local identity, where = ...
local f = fixture('worn-bag', false)
leaveResidual(f, identity, where)
assert(not Cleanup.observe(f.state, f.state.before, 3), 'residual owned ID was accepted')
""", identity, location)

    def test_replica_rejects_original_shelf_in_either_square_list(self):
        for membership in ('objects', 'special'):
            with self.subTest(membership=membership):
                self.lua.execute("""
local f = fixture('world', false)
local s = f.state
assert(Cleanup.observe(s, s.before, 3))
f.shelfTile[...][1] = s.shelf
assert(not Cleanup.observe(s, s.before, 3))
""", membership)

    def test_authority_refuses_foreign_item_before_disposal(self):
        self.lua.execute("""
local f = fixture('world', true)
local s = f.state
local foreign = addForeignToSource(s)
assert(F.verify(s), 'clothing gameplay preconditions must already pass')
local count = f.root:getItems():size()
local ok, problem = pcall(Cleanup.dispose, s, 3)
assert(not ok and problem:find('foreign item', 1, true))
assert(f.root:getItems():size() == count and f.shelfTile.attempts == 0)
assert(foreign:getContainer() == s.source and s.source:getItems():contains(foreign))
""")

    def test_authority_checks_physical_absence_and_never_resends_removal(self):
        for retain_shelf in (False, True):
            with self.subTest(retain_shelf=retain_shelf):
                self.lua.execute("""
local f = fixture('world', true)
local s = f.state
f.shelfTile.retainShelf = ...
assert(F.verify(s) and not Cleanup.observe(s, s.before, 3))
local ok, result = pcall(Cleanup.dispose, s, 3)
if f.shelfTile.retainShelf then
    assert(not ok and result:find('authority cleanup', 1, true))
    assert(f.shelfTile.objects:contains(s.shelf))
else
    assert(ok, result)
    assert(result.ordinal == 3 and result.before == s.before)
    assert(not f.shelfTile.objects:contains(s.shelf))
end
assert(f.root:getItems():size() == 1 and f.root:getItems():get(0) == s.player.primary)
assert(f.shelfTile.attempts == 1)
assert(not pcall(Cleanup.dispose, s, 3) and f.shelfTile.attempts == 1)
""", retain_shelf)

    def test_blocked_reads_only_settlement_debt_for_an_owned_id(self):
        self.lua.execute("""
local f = fixture('worn-bag', false)
local s = f.state
local debt = {{itemId = 999, state = 'revoked'}}
PZSurvivorToolkit = {ActionQueueSettlement = {
    blockedReturns = function(actor)
        assert(actor == s.player)
        return debt
    end,
}}
assert(Cleanup.blocked(s) == false)
for _, item in ipairs({s.items.target, s.bag, f.payload}) do
    local notice = {itemId = item:getID(), state = 'revoked'}
    debt[2] = notice
    assert(Cleanup.blocked(s) == true and debt[2] == notice)
end
""")
