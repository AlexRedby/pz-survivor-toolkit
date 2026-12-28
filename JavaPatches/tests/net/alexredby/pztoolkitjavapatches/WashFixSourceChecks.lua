-- Run the real WashFix menu producers and their on-complete callbacks in Kahlua.
-- A second transfer arrives after selection but before the selected transfer.
local function noop() end
require = noop
ISWorldObjectContextMenu = {}
Events = {OnFillWorldObjectContextMenu = {Add = noop}}
luautils = {walkAdj = function() return true end}
getGameVersion = function() return '42.23.0' end
instanceof = function() return false end

local function setCallback(action, callback, first, second, third)
    action.finish = function() callback(first, second, third) end
end
ISBaseTimedAction = {derive = function() return {} end,
    new = function() return {setOnComplete = setCallback} end}
ISInventoryTransferAction = {new = function(_, actor, item, source, destination)
    return {item = item, source = source, destination = destination,
        start = noop, setOnComplete = setCallback,
        setAllowMissingItems = function(self, allow) self.allowMissingItems = allow end}
end}

local function checkPickup(enqueue, bandage, reviewed, delayed, client)
    local bag, root, contents = {}, {}, {}
    local function item(id, container)
        return {getID = function() return id end, getFullType = function() return 'Base.Chosen' end,
            getContainer = function() return container end,
            getItemAfterCleaning = function() if bandage then return 'Base.Clean' end end}
    end
    local original, rival, arrived = item(11, bag), item(44, root), item(11, root)
    function root:getItems()
        return {size = function() return #contents end, get = function(_, index) return contents[index + 1] end}
    end
    function root:getItemWithID(id)
        for _, value in ipairs(contents) do if value:getID() == id then return value end end
    end
    function root:contains(value) return value and self:getItemWithID(value:getID()) == value end
    isClient = function() return client end
    local function zero() return 0 end
    local function square() return {getX = zero, getY = zero, getZ = zero} end
    local actor = {getInventory = function() return root end, getSquare = square}
    local sink = {getSquare = square}
    local queued, washed, returned = {}, nil, nil
    ISTimedActionQueue = {getTimedActionQueue = noop,
        add = function(action) table.insert(queued, action) end, addAfter = noop}
    ISWashClothing = {new = function(_, player, object, value, blood, dirt, noSoap, destination)
        assert(not washed and player == actor and object == sink)
        washed, returned = value, destination
        return {}
    end}

    enqueue(actor, sink, {}, {original})
    local pickup = queued[1]
    assert(#queued == 1 and pickup.item == original and pickup.source == bag and pickup.destination == root)
    assert(pickup.allowMissingItems == false, "pickup accepted missing inputs")
    pickup:start()
    contents[1] = rival
    if not delayed then contents[2] = arrived end
    pickup.finish()
    if not reviewed then
        assert(washed == rival, 'control did not reproduce the competing arrival')
        return
    end
    if delayed and bandage then
        assert(washed == (client and original or nil), 'unexpected bandage while replication is pending')
        return
    elseif delayed then
        assert(not washed and #queued == 2 and queued[2].finish, 'missing bounded inventory retry')
        contents[2] = arrived
        queued[2].finish()
    end
    assert(washed == arrived, 'wrong input or stale pre-transfer object')
    if bandage then
        assert(returned == bag and #queued == 1, 'clean result must use the original bag')
    else
        local back = queued[#queued]
        assert(back.item == arrived and back.source == root and back.destination == bag)
    end
end

return function(original, corrected, bandage)
    checkPickup(original, bandage, false, false, false)
    checkPickup(corrected, bandage, true, false, false)
    checkPickup(corrected, bandage, true, true, true)
    checkPickup(corrected, bandage, true, true, false)
end
