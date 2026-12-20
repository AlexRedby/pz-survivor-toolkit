-- Run the stock haircut and firefighting producers through the shared queue.
-- Java clothing slots, world state and fluid storage are modeled here.
if not NativeActionRoot then
    if TestCoverage then TestCoverage('source-contract','skipped','Worn gear requires installed game Lua.') end
    return
end
local create, _, drive, modelClothing = assert(loadfile(ProjectRoot..'/tests/support/world_restoration.lua'))()
local originalContains = string.contains
string.contains = originalContains or function(value, part) return value:find(part, 1, true) ~= nil end

local function loadWear(env, native, nativeFunction)
    env.ISMoveableSpriteProps = {}
    nativeFunction('client/ISUI/ISInventoryPaneContextMenu.lua', 'ISInventoryPaneContextMenu.wearItem = function(')
end

-- In SP the next command initially waits for the preceding complete callback.
local function finishWork(f, body, stopAt)
    f.start(body)
    f.dispatch(body, 'perform')
    local cleanup = f.queue.current
    assert(cleanup and cleanup.Type == 'ISQueueActionsAction', 'missing cleanup after '..body.Type)
    assert(cleanup:waitToStart() and not cleanup:waitToStart(), 'unfinished cleanup after '..body.Type)
    drive(f, stopAt)
    assert(f.queue.current == stopAt, 'cleanup passed its expected stopping point')
end

-- A haircut removes the original headwear without borrowing a replacement.
-- A pending choice for an exclusive slot must still block its return.
for _, chooseHat in ipairs({false, true}) do
    local f = create(false, {p4=false, carried=true, razor=true, queue=true, beforeQueueLoad=loadWear})
    local e, p = f.env, f.player
    e.require('PZSurvivorToolkit/ActionQueueWorldScrap')
    e.require('PZSurvivorToolkit/ActionQueueGroomingRestoration')
    local slots = modelClothing(f)
    local full, hat = e.ItemBodyLocation.FULL_HAT, e.ItemBodyLocation.HAT
    local helmet = f.clothing(997, 'Base.Hat_CrashHelmetFULL', full)
    slots[full] = helmet
    p.getClothingItem_Head = function() return p:getWornItem(full) end
    p.getBodyLocationGroup = function()
        return {getLocation=function(_, slot) return slot == full or slot == hat end,
            isMultiItem=function() return false end, isExclusive=function(_, a, b) return a ~= b end}
    end
    e.ISCharacterScreen.onCutHair(p, 'Bald', 300)
    local body = f.queue.queue[2]
    assert(body and body.Type == 'ISCutHair', 'haircut did not queue its native hat removal first')
    drive(f, body)
    assert(not p:getWornItem(full), 'haircut still has its original helmet')
    local selected, explicit
    if chooseHat then
        selected = f.clothing(999, 'Base.Hat_BaseballCap', hat)
        e.ISInventoryPaneContextMenu.wearItem(selected, 0)
        explicit = f.queue.queue[#f.queue.queue]
        assert(explicit.Type == 'ISWearClothing' and explicit.item == selected, 'manual cap choice missing')
    end
    finishWork(f, body, explicit)
    assert(p:getHumanVisual():getHairModel() == 'Bald', 'haircut did not finish')
    if chooseHat then
        assert(not p:getWornItem(full), 'helmet restoration ignored the pending exclusive cap')
        drive(f)
        assert(p:getWornItem(hat) == selected, 'the native cap choice did not run')
    else
        assert(p:getWornItem(full) == helmet, 'haircut did not restore the original helmet')
    end
end

local function loadFire(e, native, nativeFunction)
    loadWear(e, native, nativeFunction)
    e.triggerEvent = function() end
    e.sendEquip = function() end
    e.convertToPZNetTable = function(t) return t end
    e.ComponentType = {FluidContainer='fluid'}
    e.ZomboidGlobals = {fireFightingFluidContainerMillilitresPerUse=100}
    e.IsoFlagType = {burning='burning'}
    e.PZMath = {clampFloat=function(n, low, high) return math.max(low, math.min(high, n)) end}
    nativeFunction('client/ISUI/ISWorldObjectContextMenu.lua', 'ISWorldObjectContextMenu.equip2 = function(')
    native('server/BuildingObjects/ISBuildingObject.lua')
    native('server/FireFighting/FireFighting.lua')
    native('server/FireFighting/ISExtinguishCursor.lua')
    native('shared/TimedActions/ISPutOutFire.lua')
end

-- Clothing wear can leave the same item in hand. Check the grip when the
-- canteen is put back, not just after the rest of the queue has run.
for _, occupied in ipairs({false, true}) do
    local f = create(false, {p4=false, carried=true, queue=true, beforeQueueLoad=loadFire})
    local e, p = f.env, f.player
    e.require('PZSurvivorToolkit/ActionQueueTidyIntent')
    e.require('PZSurvivorToolkit/ActionQueueWorldScrap')
    assert(e.require('PZSurvivorToolkit/ActionQueueExtinguisherRestoration').install(), 'firefighting producer unavailable')
    local slots, slot = modelClothing(f), e.ItemBodyLocation.SATCHEL
    local water = {amount=1.5, getFluidTypeString=function() return 'Water' end}
    water.getAmount = function(self) return self.amount end
    water.getPrimaryFluid = function(self) return self end
    water.adjustAmount = function(self, n) self.amount = n end
    local canteen = f.clothing(960, 'Base.CanteenCowboy', slot)
    canteen.getFluidContainer = function() return water end
    canteen.hasComponent = function(_, c) return c == e.ComponentType.FluidContainer end
    canteen.isWaterSource = function() return true end
    p.getJoypadBind = function() return -1 end
    p.getHumanVisual = function() return {getHairModel=function() return 'Short' end} end
    p.getBodyLocationGroup = function()
        return {getLocation=function(_, l) return l == slot end,
            isMultiItem=function() return false end, isExclusive=function() return false end}
    end
    local pen = f.tool(961, 'Base.Pen', f.inventory)
    p.primary, slots[slot] = pen, canteen
    local square = {lit=true, getX=function() return 0 end, getY=function() return 0 end, getZ=function() return 0 end,
        getMovingObjects=function() return f.list({}) end, has=function(self) return self.lit end,
        stopFire=function(self) self.lit=false end}
    e.getCell = function()
        return {getGridSquare=function(_, x, y, z) if x == 0 and y == 0 and z == 0 then return square end end}
    end
    local cursor = setmetatable({character=p, extinguisher=canteen}, {__index=e.ISExtinguishCursor})
    cursor:create(0, 0, 0)
    local body = f.queue.queue[2]
    assert(body and body.Type == 'ISPutOutFire', 'missing native firefighting action')
    drive(f, body)
    assert(p.primary == canteen and not slots[slot], 'canteen was not taken from the original slot')
    local replacement = occupied and f.clothing(969, 'Base.Bag_LeatherWaterBag', slot) or nil
    slots[slot] = replacement
    p.setWornItem = function(_, at, item)
        assert(not occupied and at == slot and p.primary == pen and item == canteen,
            'canteen restored before hand release or over another item')
        slots[at] = item
    end
    finishWork(f, body)
    assert(not square.lit and math.abs(water.amount - .5) < .00001, 'native firefighting effect or debit changed')
    assert(p.primary == pen and slots[slot] == (replacement or canteen), 'wrong hand or worn item after firefighting')
end

string.contains = originalContains
if TestCoverage then TestCoverage('source-contract','passed','Haircut and firefighting restore eligible worn gear and respect occupied or conflicting slots.') end
