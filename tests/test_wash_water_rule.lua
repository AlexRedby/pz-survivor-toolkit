if not NativeActionRoot and not NativeWishlistWorkshopRoot then if TestCoverage then TestCoverage('source-contract','skipped','WMI water restoration SKIP (pass native and Workshop sources).')end; return end
assert(NativeActionRoot and NativeWishlistWorkshopRoot, 'WMI water restoration requires --game/--native-action-root and --wishlist-workshop-root')
local root = ProjectRoot .. '/PZSurvivorToolkit/42/media/lua/shared/'
local modRoot = NativeWishlistWorkshopRoot .. '/3460812542/mods/WashingMenusImproved/42.15/'
local stockRawget = rawget
-- PZ's KahluaTableImpl.rawget(Object) falls back to metatable.rawget for a
-- missing delegate key. Lua 5.1's rawget does not; model the native contract.
rawget = function(value, key)
    local found = stockRawget(value, key)
    if found ~= nil then return found end
    local parent = getmetatable(value)
    if parent then return rawget(parent, key) end
end
local function ownMember(value, key)
    for name, member in pairs(value) do if name == key then return member end end
end
local function read(path)
    if NativeReadText then return NativeReadText(path):gsub('\r', '') end
    local file = assert(io.open(path)); local value = file:read('*a'); file:close(); return value:gsub('\r', '')
end
local function reader(value)
    local cursor = 1
    return {close = function() end, readLine = function()
        if cursor > #value then return end
        local boundary = value:find('\n', cursor, true) or #value + 1
        local line = value:sub(cursor, boundary - 1); cursor = boundary + 1; return line
    end}
end
local function setup(options)
    options = options or {}
    local f = assert(loadfile(ProjectRoot .. '/tests/support/action_queue_native.lua'))()
    -- The general queue fixture eagerly sets each derived class's __index.
    -- Use actual native inheritance here: derive sets only the parent's index;
    -- the first base-action construction sets the wash class's own index.
    f.native('shared/ISBaseObject.lua')
    f.native('shared/TimedActions/ISBaseTimedAction.lua')
    f.native('shared/TimedActions/ISWashClothing.lua')
    if options.body then f.native('shared/TimedActions/ISWashYourself.lua') end
    local nativeComplete = ISWashClothing.complete
    getGameVersion = function() return '42.23.0' end
    isClient = function() return options.client or false end
    isServer = function() return options.server or false end
    getActivatedMods = function() return {contains = function(_, id) return id == 'WashFix' and not options.inactive end} end
    getFilenameOfClosure = NativeFilenameOfClosure or function(callback) return debug.getinfo(callback, 'S').source end
    getGameFilesInput = function(path)
        local source = read(NativeActionRoot .. '/' .. path:gsub('^media/lua/', ''))
        return reader(source .. (options.changedNative and '-- unreviewed\n' or ''))
    end
    getModFileReader = function(id, path)
        assert(id == 'WashFix'); return reader(read(modRoot .. path) .. (options.changedWMI and '-- unreviewed\n' or ''))
    end
    local loaded = {}
    local oldRequire = require
    require = function(module)
        if module == 'TimedActions/WMI_PatchWashClothing' or module == 'TimedActions/WMI_WashYourself' then
            if not loaded[module] then loaded[module] = true; assert(loadfile(modRoot .. 'media/lua/shared/' .. module .. '.lua'))() end
        elseif module == 'PZSurvivorToolkit/SourceProof' then
            if not loaded[module] then loaded[module] = assert(loadfile(root .. module .. '.lua'))() end
            return loaded[module]
        else return oldRequire(module) end
    end
    require 'TimedActions/WMI_PatchWashClothing'
    if options.body then require 'TimedActions/WMI_WashYourself' end
    if options.nativeDeriveShadow then ISBaseTimedAction.derive = ISBaseTimedAction.derive end
    if options.foreignBaseDerive then ISBaseTimedAction.derive = function() end end
    if options.foreignWashDerive then ISWashClothing.derive = function() end end
    if options.foreign then ISWashClothing[options.foreign] = function() return 'foreign', nil, 4 end end
    if options.foreignIndex then ISWashClothing.__index = {} end
    if options.foreignSuper then ISWashClothing.SuperType = {} end
    if options.foreignMetatable then setmetatable(ISWashClothing, {__index = ISBaseTimedAction}) end
    local before = ISWashClothing.complete
    local boundary = options.outputBoundary
    if boundary then
        local native = {file='ISWashClothing.lua',line=152}
        local wmi = {file='WMI_PatchWashClothing.lua',line=147}
        local caller = {}
        local class = getClassSimpleName
        getClassSimpleName = function(value)
            if value == boundary.sender then return 'LuaJavaInvoker' end
            return class(value)
        end
        getCurrentCoroutine = function() return boundary end
        getCallframeTop = function()
            return boundary.direct and 8 or boundary.reentrant and 9 or 2
        end
        getCoroutineCallframeStack = function(thread, index)
            assert(thread == boundary)
            return index == 0 and caller or index == 3 and native or index == 2 and wmi or nil
        end
        getFilenameOfCallframe = function(frame) return frame.file end
        getLineNumber = function(frame) return frame.line end
    end
    local rule
    if not options.unpatched then
        rule = assert(loadfile(root .. 'PZSurvivorToolkit/WashWaterRule.lua'))()
        local shared = require
        require = function(module)
            if module == 'PZSurvivorToolkit/WashWaterRule' then return rule end
            return shared(module)
        end
    end
    local startupIndex = ownMember(ISWashClothing, '__index')
    local inheritedIndex, inheritedDerive = rawget(ISWashClothing, '__index'), rawget(ISWashClothing, 'derive')
    local startupSafe, startupReason
    if rule then startupSafe, startupReason = rule.matchesComplete(ISWashClothing.complete) end
    local nativeWater = ISWashClothing.GetRequiredWater
    local actor, effects = f.player, {blood = 0, fields = 0, visuals = 0, hands = 0, water = 0}
    local item = {getItemAfterCleaning = function() end, getBloodLevel = function() return 0 end,
        setBloodLevel = function(_, value) assert(value == 0); effects.blood = effects.blood + 1 end}
    function item:getContainer()
        if not options.missing then return actor:getInventory() end
    end
    function actor:updateHandEquips() effects.hands = effects.hands + 1 end
    function actor:isPrimaryHandItem() return false end
    function actor:isSecondaryHandItem() return false end
    syncItemFields = function() effects.fields = effects.fields + 1 end
    syncVisuals = function() effects.visuals = effects.visuals + 1 end
    Math = {ceil = math.ceil}
    local failure = {}
    local square = {}
    local sink = {getSquare = function() if not options.sinkLost then return square end end,
        getFluidAmount = function() return options.available or 4 end}
    function sink:useFluid(amount)
        effects.water = effects.water + 1; effects.amount = amount
        if options.onWater then options.onWater() end
        if options.fail then error(failure, 0) end
    end
    local action
    if options.nativeConstructor then
        actor.inventory.getSoapList = function() return {size = function() return 0 end} end
        local instant = actor.isTimedActionInstant
        actor.isTimedActionInstant = function() return true end
        action = ISWashClothing:new(actor, sink, item, 0, 0, true, nil, 2)
        actor.isTimedActionInstant = instant
    else action = f.action(ISWashClothing, {item = item, sink = sink, noSoap = true, wmiWaterOverride = 2}) end
    if options.override == false then action.wmiWaterOverride = nil end
    return {action = action, rule = rule, before = before, water = nativeWater, native = nativeComplete,
        effects = effects, failure = failure, owner = ISWashClothing, startupIndex = startupIndex,
        startupSafe = startupSafe, startupReason = startupReason,
        inheritedIndex = inheritedIndex, inheritedDerive = inheritedDerive}
end
-- Run the real covered-parts loop. A selected bar may leave the actor's
-- inventory before complete(), even though the original list still holds it.
local function soapList(rows)
    return {class = 'List', size = function() return #rows end,
        isEmpty = function() return #rows == 0 end,
        get = function(_, i) return rows[i + 1] end,
        add = function(_, bar) rows[#rows + 1] = bar end,
        contains = function(_, bar)
            for _, value in ipairs(rows) do if value == bar then return true end end
            return false
        end}
end
local function bar(uses)
    return {class = 'DrainableComboItem', uses = uses,
        hasComponent = function() return false end, getCurrentUses = function(self) return self.uses end,
        UseAndSync = function(self) self.uses = self.uses - 1 end}
end
local function washBody(options)
    options.body = true
    local f = setup(options)
    local actor = f.action.character
    local moved, retained, fresh = bar(4), bar(4), bar(4)
    local captured = soapList({moved, retained})
    local current = captured
    function actor:getInventory() return self.inventory end
    function actor.inventory:getSoapList(existing, includeFluid)
        assert(existing == nil and includeFluid == false)
        return current
    end
    ArrayList = {new = function() return soapList({}) end}
    local blood, dirt = .8, .2
    local draws, charged, visuals, happiness, wore = 0, nil, 0, 0, 0
    BloodBodyPartType = {MAX = {index = function() return 1 end}, FromIndex = function() return 0 end}
    local visual = {getBlood = function() return blood end, getDirt = function() return dirt end,
        setBlood = function(_, _, value) blood = value end, setDirt = function(_, _, value) dirt = value end}
    function actor:getHumanVisual() return visual end
    function actor:getWornItem() wore = wore + 1 end
    function actor:getStats()
        return {remove = function(_, stat, amount) assert(stat == CharacterStat.UNHAPPINESS); happiness = happiness + amount end}
    end
    ItemBodyLocation = {MAKE_UP_FULL_FACE = 1, MAKE_UP_EYES = 2, MAKE_UP_EYES_SHADOW = 3, MAKE_UP_LIPS = 4}
    CharacterStat = {UNHAPPINESS = 1}
    local checkMakeup
    if options.server then
        local remove = ISWashYourself.removeMakeup
        local inventory, slot = actor:getInventory(), ItemBodyLocation.MAKE_UP_EYES
        actor.class, inventory.class = 'IsoPlayer', 'ItemContainer'
        local item = {class = 'Clothing', getID = function() return 7 end,
            getFullType = function() return 'Base.MakeUp_Crow' end, getBodyLocation = function() return slot end,
            getContainer = function(self) return self.container end, container = inventory}
        local worn, present, sent = item, item, 0
        function inventory:getParent() return actor end
        function inventory:getContainingItem() return nil end
        function inventory:getItems() return soapList({present}) end
        function inventory:getItemById(id) if id == 7 then return present end end
        function inventory:Remove(actual)
            assert(actual == item and present == item and worn == nil)
            present, item.container = nil, nil
            if options.lateSwap then WMI_WashYourself.complete = function() end end
        end
        function actor:getWornItem(location) if location == slot then return worn end end
        function actor:removeWornItem(actual) assert(actual == item and worn == item); worn = nil end
        sendRemoveItemFromContainer = function(container, actual)
            assert(container == inventory and actual == item and not present and not worn)
            sent = sent + 1
        end
        checkMakeup = function()
            if options.partial then
                assert(present == item and worn == item and sent == 0, 'partial wash removed makeup')
            else
                assert(not present and not worn, 'completed wash left makeup on the server')
                local expected = (options.lateSwap or options.foreignBody or options.foreignInstance) and 0 or 1
                assert(sent == expected, 'wrong number of WMI makeup notifications: ' .. tostring(sent))
            end
        end
        assert(loadfile(ProjectRoot..'/PZSurvivorToolkit/42/media/lua/server/PZSurvivorToolkit/WashMakeupSync.lua'))()
        assert(ISWashYourself.removeMakeup ~= remove, 'server makeup hook did not install')
    end
    sendHumanVisual = function(character) assert(character == actor); visuals = visuals + 1 end
    local sink = {getSquare = function() return true end, getFluidAmount = function() return 2 end,
        transmitModData = function() end, useFluid = function(_, amount) draws = draws + 1; charged = amount; return amount end}
    local water = options.partial and .5 or 1
    local action = WMI_WashYourself:new(actor, sink, water)
    if options.foreignBody then WMI_WashYourself.update = function() end end
    if options.foreignInstance then action.start = function() end end
    assert(action.soaps == captured and action.useSoap == true and action.maxTime > 1)
    current = soapList(options.allMoved and {fresh} or {fresh, retained})
    assert(action:complete() and action.soaps == captured and action.useSoap == true)
    assert(draws == 1 and charged == water and visuals == 1 and happiness == 2 * water)
    if options.partial then
        assert(blood > .39 and blood < .41 and dirt > .09 and dirt < .11 and wore == 0)
    else
        assert(blood < 1 / 255 and dirt < 1 / 255)
        if not checkMakeup then assert(wore == 4) end
    end
    if checkMakeup then checkMakeup() end
    if options.unpatched then
        assert(moved.uses == 3 and retained.uses == 4 and fresh.uses == 4, 'stock body completion no longer uses the moved bar')
    else
        assert(moved.uses == 4 and retained.uses == (options.allMoved and 4 or 3) and fresh.uses == 4,
            'body wash used moved/new soap or skipped the remaining captured bar')
    end
end

washBody({unpatched = true})
washBody({})
washBody({server = true, allMoved = true})
washBody({server = true, partial = true})
washBody({server = true, foreignBody = true})
washBody({server = true, foreignInstance = true})
washBody({server = true, lateSwap = true})

local function washWithSoap(options, stains, original, current)
    local f = setup(options)
    local action = f.action
    local item, snapshot = action.item, soapList(original)
    action.character:getInventory().getSoapList = function(_, list, fluids)
        assert(not list and fluids)
        return soapList(current)
    end
    action.noSoap, action.soaps = false, snapshot
    item.class = options.bag and 'InventoryContainer' or 'Clothing'
    item.getBloodClothingType = function() return item.class end
    item.getBlood = function(_, part) return part <= stains and .1 or 0 end
    item.getDirt = function() return .1 end
    local washed = {}
    item.setBlood = function(_, part, value) assert(value == 0); washed[part] = true end
    item.setDirt, item.setWetness, item.setDirtiness = function() end, function() end, function() end
    ComponentType = {FluidContainer = 'FluidContainer'}
    BloodClothingType = {getCoveredParts = function() return soapList({1, 2}) end}
    ArrayList = {new = function() return soapList({}) end}
    local expectedWater = action.wmiWaterOverride or f.water(item)
    local ok, result = pcall(action.complete, action)
    assert(washed[1] and washed[2] and f.effects.water == 1 and action.soaps == snapshot)
    assert(f.owner.GetRequiredWater == f.water and f.effects.amount == expectedWater)
    if options.fail then assert(not ok) else assert(ok and result) end
end

-- Exercise real WMI completion and the native transform. The container double
-- follows 42.23 AddItem: a duplicate returns the resident item; success moves
-- the same reference out of its old container.
local function transformBandage(unpatched, storage, server)
    local duringPayment
    local boundary = {}
    local f = setup({unpatched = unpatched, server = server, outputBoundary = boundary, onWater = function()
        if duringPayment then duringPayment() end
    end})
    local action = f.action
    local root = action.character:getInventory()
    local dirty = action.item
    local clean = {favorite = false, getFullType = function() return 'Base.Bandage' end,
        getID = function() return 21 end}
    local control = {getFullType = clean.getFullType, getID = function() return 11 end}
    local rival = {getFullType = clean.getFullType, getID = clean.getID}
    local items = {dirty, control}
    local added, removed = {}, {}
    dirty.container, control.container = root, root
    function dirty:getContainer() return self.container end
    function dirty:getItemAfterCleaning() return 'Base.Bandage' end
    function dirty:getFullType() return 'Base.BandageDirty' end
    function dirty:getID() return 1 end
    function dirty:isFavorite() return true end
    function clean:getContainer() return self.container end
    function clean:setFavorite(value) self.favorite = value end
    local returned, roomChecks, attempts = {}, 0, 0
    local dest = {}
    local bag = {getID = function() return 31 end, getItemContainer = function() return dest end}
    function dest:getContainingItem() if storage ~= 'detached' then return bag end end
    function dest:getItemById(id)
        if storage == 'duplicate' and rival:getID() == id then return rival end
        if returned[1] and returned[1]:getID() == id then return returned[1] end
    end
    dest.getItemWithID = dest.getItemById
    function dest:hasRoomFor(actor, item)
        assert(actor == action.character and item == clean and item:getContainer() == root)
        roomChecks = roomChecks + 1
        return storage ~= 'full'
    end
    function dest:AddItem(item)
        attempts = attempts + 1
        if storage == 'rejected' then return end
        local existing = self:getItemById(item:getID())
        if existing then return existing end
        if item.container then item.container:Remove(item) end
        item.container = self
        returned[#returned + 1] = item
        return item
    end
    function root:getItemById(id)
        assert(id == bag:getID())
        if storage == 'replaced' then return {getID = bag.getID} end
        if storage ~= 'removed' then return bag end
    end
    function root:getItems() return soapList(items) end
    function root:getItemWithID(id)
        for _, item in ipairs(items) do if item:getID() == id then return item end end
    end
    function root:Remove(item)
        for i, value in ipairs(items) do
            if value == item then table.remove(items, i); item.container = nil; return end
        end
        error('second removal of the same item')
    end
    function root:AddItem(kind)
        assert(kind == 'Base.Bandage')
        clean.container = self; items[#items + 1] = clean
        boundary.direct = true
        return clean
    end
    local quarantine = {}
    local late = {getFullType = clean.getFullType, getID = function() return 22 end,
        getContainer=clean.getContainer, favorite=true, container=root}
    local rebound = function() error('late replacement should not receive a Toolkit return') end
    duringPayment = function()
        if storage == 'ambiguous' then items[#items + 1] = late end
        if storage == 'late-removed' then storage = 'removed' end
        if storage == 'competing-result' then
            root:Remove(clean); clean.container = quarantine
            items[#items + 1] = late
            boundary.reentrant = true
            sendAddItemToContainer(root, late)
            boundary.reentrant = false
        elseif storage == 'nested-refusal' then
            local observer = sendAddItemToContainer
            assert(action:complete() == false and sendAddItemToContainer == observer,
                'nested refused transform lost the outer delegate')
        elseif storage == 'rebind' then
            sendAddItemToContainer = rebound
        elseif storage == 'payment-error' then
            error(f.failure, 0)
        end
    end
    boundary.sender = function(container, item)
        boundary.direct = false
        added[#added + 1] = {container, item}
    end
    sendAddItemToContainer = boundary.sender
    sendRemoveItemFromContainer = function(container, item) removed[#removed + 1] = {container, item} end
    action.wmiReturnContainer = dest
    if storage == 'replaced-input' then
        root:Remove(dirty)
        local replacement = {getID=dirty.getID, getFullType=dirty.getFullType, container=root}
        items[#items + 1] = replacement
        assert(action:complete() == false and replacement.container == root and root:getItemWithID(dirty:getID()) == replacement)
        assert(f.effects.water == 0 and #added == 0 and #removed == 0 and sendAddItemToContainer == boundary.sender)
        return
    end
    local completed, result = pcall(action.complete, action)
    if storage == 'payment-error' then
        assert(not completed and result == f.failure and sendAddItemToContainer == boundary.sender)
        assert(clean:getContainer() == root and #added == 1 and #removed == 1 and #returned == 0)
        return
    end
    assert(completed and result and clean.favorite and f.effects.water == 1 and f.effects.amount == 2)
    assert(sendAddItemToContainer == (storage == 'rebind' and rebound or boundary.sender))
    assert(items[1] == control and removed[1][1] == root and removed[1][2] == dirty)
    assert(added[1][1] == root and added[1][2] == clean and action.wmiReturnContainer == dest)
    if storage == 'competing-result' then
        assert(#returned == 0 and #added == 2 and #removed == 1 and added[2][2] == late)
        assert(clean:getContainer() == quarantine and late:getContainer() == root,
            'the reentrant new root item acquired the paid output’s return')
    elseif unpatched and storage == 'duplicate' then
        assert(#items == 1 and not clean:getContainer() and #returned == 0 and attempts == 1)
        assert(#added == 2 and #removed == 2, 'stock WMI no longer reports a rejected duplicate as delivered')
    elseif unpatched or storage == 'carried' or storage == 'nested-refusal' then
        assert(#items == 1 and #returned == 1 and returned[1] == clean and #added == 2 and #removed == 2)
        assert(removed[2][1] == root and removed[2][2] == clean and added[2][1] == dest and added[2][2] == clean)
        assert(clean:getContainer() == dest and attempts == 1 and roomChecks == (unpatched and 0 or 1))
    else
        assert(items[2] == clean and clean:getContainer() == root and #returned == 0 and #added == 1 and #removed == 1)
        assert(attempts == (storage == 'rejected' and 1 or 0))
        if storage == 'ambiguous' then assert(items[3] == late) end
    end
end

transformBandage(true, 'removed', false)
transformBandage(true, 'full', false)
transformBandage(true, 'duplicate', false)
for _, server in ipairs({false, true}) do
    for _, storage in ipairs({'carried', 'full', 'removed', 'detached', 'replaced', 'late-removed',
            'duplicate', 'rejected', 'ambiguous', 'competing-result', 'nested-refusal',
            'rebind', 'payment-error', 'replaced-input'}) do
        transformBandage(false, storage, server)
    end
end

local moved, spare, fresh = bar(4), bar(4), bar(4)
washWithSoap({unpatched = true, available = 10, override = false}, 1, {moved, spare}, {spare})
assert(moved.uses == 3 and spare.uses == 4, 'stock source no longer charges moved soap first')
for _, server in ipairs({false, true}) do
    local options = {server = server, available = 10, override = false}
    moved, spare = bar(4), bar(4)
    washWithSoap(options, 1, {moved, spare}, {fresh, spare})
    assert(moved.uses == 4 and spare.uses == 3 and fresh.uses == 4, 'wash used a moved or newly added bar')
    options.bag = true
    washWithSoap(options, 2, {moved}, {})
    assert(moved.uses == 4, 'washing an extra bag consumed the missing bar')
end
local last = bar(1)
washWithSoap({available = 10, override = false}, 0, {last}, {last})
assert(last.uses == 1, 'dirt without blood used soap')
washWithSoap({available = 10, override = false}, 2, {last}, {last})
assert(last.uses == 0, 'wash did not consume the last available dose')
local retained = bar(4)
washWithSoap({fail = true}, 2, {retained, moved}, {retained})
assert(moved.uses == 4 and retained.uses == 2, 'failed completion repeated payment or charged a missing bar')

local baseline = setup({unpatched = true, fail = true})
local ok, failure = pcall(baseline.action.complete, baseline.action)
assert(not ok and failure == baseline.failure and ISWashClothing.GetRequiredWater ~= baseline.water,
    'actual WMI/native sources no longer demonstrate the temporary water-rule leak: ok=' .. tostring(ok)
    .. ' errorIdentity=' .. tostring(failure == baseline.failure) .. ' errorType=' .. type(failure)
    .. ' waterRestored=' .. tostring(ISWashClothing.GetRequiredWater == baseline.water) .. ' error=' .. tostring(failure))
assert(ISWashClothing.GetRequiredWater(baseline.action.item) == 2)
print('Actual WMI/native completion failure reproduces the water-rule leak.')
local restoredDerive = setup()
-- Compat.loadSource temporarily observes derive, then restores the inherited
-- native callback by assigning it to the base's own slot.
ISBaseTimedAction.derive = ISBaseTimedAction.derive
local restored, restoredReason = restoredDerive.rule.matchesComplete(restoredDerive.owner.complete)
assert(restored and restoredReason == 'installed',
    'restoring the exact native inherited derive callback invalidated cleanup')
local preexistingDerive = setup({nativeDeriveShadow = true})
assert(preexistingDerive.startupSafe and preexistingDerive.rule.matchesComplete(preexistingDerive.owner.complete),
    'a prior native derive restoration prevented shared installation')
for _, mode in ipairs({{nativeConstructor = true}, {nativeConstructor = true, client = true}, {nativeConstructor = true, server = true}}) do
    local startup = setup(mode)
    assert(startup.startupIndex == nil and startup.startupSafe, 'shared startup rejected native pre-construction inheritance')
    assert(startup.inheritedIndex == ISBaseTimedAction and startup.inheritedDerive == ISBaseObject.derive,
        'fixture did not exercise Kahlua rawget metatable fallback before first construction')
    assert(ownMember(startup.owner, '__index') == startup.owner and startup.rule.matchesComplete(startup.owner.complete),
        'native first construction invalidated completion cleanup')
end
for _, mode in ipairs({{}, {client = true}, {server = true}}) do
    mode.fail, mode.unpatched = true, WashWaterRuleUnpatched
    local f = setup(mode)
    local savedNext = next; next = nil -- Stock Kahlua has pairs, but no global next.
    local completed, message = pcall(f.action.complete, f.action)
    next = savedNext
    assert(not completed and message == f.failure, 'original native failure object changed')
    assert(ISWashClothing.GetRequiredWater == f.water, 'failed WMI completion leaked its temporary water rule')
    assert(f.effects.blood == 1 and f.effects.fields == 1 and f.effects.visuals == 1 and f.effects.hands == 1
        and f.effects.water == 1 and f.effects.amount == 2, 'native effects replayed, skipped or changed')
    assert(f.rule.matchesComplete(f.owner.complete))
end
local success = setup({available = 2})
assert(success.action:complete() == true and ISWashClothing.GetRequiredWater == success.water and success.effects.water == 1 and success.effects.amount == 2)
local installed, installReason = success.rule.install()
local unchanged, unchangedReason = success.rule.unchanged()
assert(installed and unchanged and installReason == 'installed' and unchangedReason == 'installed')
local owned, ownedReason = success.rule.matchesComplete(function() end)
assert(not owned and ownedReason == 'completion-not-owned', 'foreign completion diagnostic changed')
-- 42.23 revalidates in complete, while WMI still owns its temporary rule.
for _, options in ipairs({{available = 1}, {missing = true, server = true}, {sinkLost = true}}) do
    local denied = setup(options)
    assert(denied.action:complete() == false and denied.owner.GetRequiredWater == denied.water,
        'refused completion changed the native result or left the override installed')
    for _, count in pairs(denied.effects) do assert(count == 0, 'refusal applied a wash effect') end
end
local ordinary = setup({override = false})
assert(ordinary.action:complete() == true and ordinary.effects.amount == 4 and ISWashClothing.GetRequiredWater == ordinary.water,
    'direct native water/completion result changed')
for _, options in ipairs({{inactive = true}, {changedWMI = true}, {changedNative = true}, {foreign = 'useSoap'}, {foreign = 'complete'},
    {foreignIndex = true}, {foreignSuper = true}, {foreignMetatable = true}, {foreignBaseDerive = true}, {foreignWashDerive = true}}) do
    local f = setup(options)
    assert(f.owner.complete == f.before and not f.rule.matchesComplete(f.before), 'unreviewed sources/methods received cleanup wrapper')
    local intact, reason = f.rule.unchanged()
    assert(not intact and reason == f.startupReason and type(reason) == 'string' and #reason <= 90,
        'installation refusal lost its bounded diagnostic reason')
end
local foreignBase = setup()
ISBaseTimedAction.derive = function() end
local intact, reason = foreignBase.rule.unchanged()
assert(not intact and reason == 'hierarchy:base-own-derive', 'foreign base derive callback received native alias proof')
local diagnostic = setup()
diagnostic.owner[string.rep('x', 300)] = function() end
local intact, reason = diagnostic.rule.unchanged()
assert(not intact and reason == 'method-added:' .. string.rep('x', 64), 'method diagnostic is not bounded')
for _, change in ipairs({
    function(f) f.owner.__index = {} end,
    function(f) f.owner.SuperType = {} end,
    function() ISBaseTimedAction.new = function() end end,
    function() ISBaseObject.derive = function() end end,
}) do
    local f = setup(); change(f)
    assert(not f.rule.matchesComplete(f.owner.complete), 'foreign live inheritance/construction retained cleanup proof')
end
local replaced = setup({fail = true})
replaced.owner.useSoap = function() return true end
local completed, message = pcall(replaced.action.complete, replaced.action)
assert(not completed and message == replaced.failure and replaced.owner.GetRequiredWater ~= replaced.water
    and not replaced.rule.matchesComplete(replaced.owner.complete), 'live replaced method lost the original fallback')
local foreignWater = function() return 9 end
local foreign = setup({fail = true, onWater = function() ISWashClothing.GetRequiredWater = foreignWater end})
completed, message = pcall(foreign.action.complete, foreign.action)
assert(not completed and message == foreign.failure and foreign.owner.GetRequiredWater == foreignWater,
    'cleanup overwrote a foreign replacement instead of the reviewed temporary rule')
local observed = setup({fail = true})
local nativePerform, observations = observed.action.perform, 0
observed.action.perform = function(self, ...) observations = observations + 1; return nativePerform(self, ...) end
completed, message = pcall(observed.action.complete, observed.action)
assert(not completed and message == observed.failure and observed.owner.GetRequiredWater == observed.water
    and observations == 0 and observed.effects.water == 1 and observed.effects.blood == 1
    and observed.effects.fields == 1 and observed.effects.visuals == 1 and observed.effects.hands == 1,
    'an observation-only perform wrapper bypassed completion cleanup or replayed native effects')
local instance = setup({fail = true})
local calls = 0
instance.action.complete = function() calls = calls + 1; error(instance.failure, 0) end
completed, message = pcall(instance.owner.complete, instance.action)
assert(not completed and message == instance.failure and calls == 0 and instance.owner.GetRequiredWater ~= instance.water
    and instance.effects.water == 1, 'foreign instance completion received source-owned cleanup instead of the original fallback')
local noOverride = setup({fail = true, override = false})
completed, message = pcall(noOverride.action.complete, noOverride.action)
assert(not completed and message == noOverride.failure and noOverride.owner.GetRequiredWater == noOverride.water,
    'ordinary native failure changed the class water rule')
local direct = setup({foreign = 'complete'})
local function pack(...) return {n = select('#', ...), ...} end
local result = pack(direct.action:complete())
assert(result.n == 3 and result[1] == 'foreign' and result[2] == nil and result[3] == 4,
    'fallback completion tuple changed')
rawget = stockRawget
TestWashWaterRulePassed = true
print('WMI water restoration tests passed.')
if TestCoverage then TestCoverage('source-contract','passed')end
