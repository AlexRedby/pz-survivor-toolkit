-- Real menu, ISDyeHair and clothing actions. Model the Java visual, fluid
-- and Host transaction boundary without replacing any queue callbacks.
if not NativeActionRoot then
    if TestCoverage then TestCoverage('source-contract','skipped','Dye restoration requires installed game Lua.') end
    return
end
local create, _, drive, modelClothing = assert(loadfile(ProjectRoot..'/tests/support/world_restoration.lua'))()
local originalContains = string.contains
string.contains = originalContains or function(value, part) return value:find(part, 1, true) ~= nil end

local function loadDye(e, native, nativeFunction)
    e.ISMoveableSpriteProps = {}
    if not CleanUIInventoryContextMenuSource then
        local menu = 'client/ISUI/ISInventoryPaneContextMenu.lua'
        nativeFunction(menu, 'ISInventoryPaneContextMenu.wearItem = function(')
        nativeFunction(menu, 'ISInventoryPaneContextMenu.onDyeHair = function(')
    end
    e.require('PZSurvivorToolkit/ActionQueueGroomingRestoration')
end

local function run(client, beard, change)
    local f = create(client, {p4=false, carried=true, razor=true, queue=true, beforeQueueLoad=loadDye,
        cleanUISelectorSource=CleanUIInventoryPaneSource, cleanUIContextSource=CleanUIInventoryContextMenuSource})
    f.client = client
    local e, p = f.env, f.player
    e.require('PZSurvivorToolkit/ActionQueueWorldScrap')
    local slots, locations = modelClothing(f), e.ItemBodyLocation
    local slot = beard and locations.MASK or locations.HAT
    local old = f.clothing(981, beard and 'Base.Hat_DustMask' or 'Base.Hat_BaseballCap', slot)
    slots[slot] = old
    p.getBodyLocationGroup = function()
        return {getLocation=function(_, at) return at == slot or at == locations.FULL_HAT end,
            isMultiItem=function() return false end, isExclusive=function(_, a, b) return a ~= b end}
    end
    local visual = p:getHumanVisual()
    visual.getHairColor = function(self) return self.hairColor end
    visual.setBeardColor = function(self, value) self.beardColor = value end
    visual.getBeardColor = function(self) return self.beardColor end
    e.ImmutableColor = {new=function(r,g,b)
        return {getRedFloat=function() return r end, getGreenFloat=function() return g end, getBlueFloat=function() return b end}
    end}
    local color = {getR=function() return .2 end, getG=function() return .4 end, getB=function() return .6 end}
    local function dye()
        local item = f.tool(982, 'Base.HairDyeCommon', f.inventory)
        local fluid = {amount=1, getColor=function() return color end,
            getAmount=function(self) return self.amount end, adjustAmount=function(self, n) self.amount=n end}
        item.getFluidContainer = function() return fluid end
        return item
    end
    local original = dye()
    local current = original
    e.sendItemStats = function(item) assert(item == current) end
    e.ISInventoryPaneContextMenu.onDyeHair(original,p,beard)
    local body = f.queue.queue[2]
    assert(body and body.Type == 'ISDyeHair' and body.hairDye == original)
    drive(f,body)
    assert(not slots[slot], 'native dye action did not remove the original item')
    if change == 'replica' then
        f.inventory:DoRemoveItem(original)
        current = dye()
        -- Host start rebinds by ID. In SP, model a foreign substitution instead.
        if not client then body.hairDye = current end
    end
    f.start(body)
    assert(body.hairDye == current)
    local helmet
    if change == 'helmet' then
        helmet = f.clothing(983, 'Base.Hat_CrashHelmetFULL', locations.FULL_HAT)
        slots[locations.FULL_HAT] = helmet
    end
    if client then
        body.toolkitNativeTransaction, body.toolkitNativeKind = 61, body.Type
        f.acknowledge(body,'started')
        assert(body:complete())
        f.acknowledge(body,'completed')
    end
    f.dispatch(body,'perform')
    local cleanup = assert(f.queue.current)
    assert(cleanup.Type == 'ISQueueActionsAction')
    assert(cleanup:waitToStart() and not cleanup:waitToStart(), 'dye outcome blocked cleanup')
    drive(f)
    assert(not f.queue.current and old:getContainer() == f.inventory)
    local applied = beard and visual:getBeardColor() or visual:getHairColor()
    assert(applied:getRedFloat() == .2 and applied:getGreenFloat() == .4 and applied:getBlueFloat() == .6)
    assert(current:getFluidContainer().amount == .5)
    if current ~= original then assert(original:getFluidContainer().amount == 1) end
    local restore = not helmet and (client or original == current)
    assert(slots[slot] == (restore and old or nil) and slots[locations.FULL_HAT] == helmet,
        'incorrect dye return: '..tostring(client)..'/'..tostring(beard)..'/'..tostring(change))
end
for _,client in ipairs({false,true}) do
    run(client,false)
    run(client,true)
    run(client,true,'replica')
    run(client,false,'helmet')
end
string.contains = originalContains
if TestCoverage then TestCoverage('source-contract','passed') end
