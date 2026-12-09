if isServer() and not isClient() or not getActivatedMods():contains("SaucedCarts") then return end
require "SaucedCarts/Core"
require "TimedActions/WalkToTimedAction"
require "TimedActions/WalkToTimedActionF"
require "Vehicles/TimedActions/ISPathFindAction"

-- Host loads client Lua at the menu, before isClient() becomes true.
if addVariableToSyncList then
    addVariableToSyncList("ToolkitCartPose")
    addVariableToSyncList("ToolkitCartActionPose")
end

local pathActions = {}
for _, class in ipairs({ISWalkToTimedAction, ISWalkToTimedActionF, ISPathFindAction}) do
    pathActions[class.Type] = {class = class, start = class.start, update = class.update,
        stop = class.stop, perform = class.perform, isValid = class.isValid}
end

local function nativePathAction(action)
    if not action or not instanceof(action, "LuaTimedActionNew") then return false end
    local known = pathActions[action:getMetaType()]
    local object = action:getTable()
    if not known or not object or getmetatable(object) ~= known.class then return false end
    for _, name in ipairs({"start", "update", "stop", "perform", "isValid"}) do
        if object[name] ~= known[name] then return false end
    end
    return true
end

local states, blocked, peers = {}, {}, {}
local localActors, remoteVisuals = {}, {}
local sessionClosed = false
local ticks, remoteSweep = 0, 0
local serial = 0
local protocol = "PZSTCartMotion"
local command = "MovementV1"

-- A peer may have the Lua mod but no compatible Java patches. Ask before changing
-- local controls, since a connected owner uses the server's movement speed.
local function requestSupport(player)
    if not isClient() or player:getOnlineID() == -1
        or not toolkitCartMotionSupported or not toolkitCartMotionSupported(true) then return end
    local peer = peers[player]
    if not peer then
        serial = serial + 1
        peer = {serial = serial}
        peers[player] = peer
    end
    local now = getTimestampMs()
    if peer.supported ~= nil or peer.sent and now - peer.sent < 3000 then return end
    peer.sent = now
    sendClientCommand(player, protocol, command, {serial = peer.serial})
end

Events.OnServerCommand.Add(function(module, name, args)
    if module ~= protocol or name ~= command or not isClient() or type(args) ~= "table"
        or type(args.supported) ~= "boolean" then return end
    for player, peer in pairs(peers) do
        if peer.serial == args.serial and player:isLocalPlayer() and player:getOnlineID() == args.actor then
            peer.supported = args.supported
            return
        end
    end
end)

local function motionReady(player)
    if not player:isLocalPlayer() then
        return isClient() and toolkitCartRemoteMotionReady and toolkitCartRemoteMotionReady(player)
    end
    local networked = isClient()
    return toolkitCartMotionSupported and toolkitCartMotionSupported(networked)
        and (not networked or peers[player] and peers[player].supported == true)
end

local function wheelbarrow(item)
    local kind = item and item:getFullType()
    return kind == "SaucedWheelbarrow.WheelbarrowWood" or kind == "SaucedWheelbarrow.WheelbarrowMetal"
end

local function setVisual(player, enabled, cart)
    player:setVariable("ToolkitCartMotion", enabled)
    -- Derive this locally for owners and observers; it is not another network variable.
    player:setVariable("ToolkitCartWoodPivot", enabled and wheelbarrow(cart))
    remoteVisuals[player] = enabled and not player:isLocalPlayer() and remoteSweep or nil
end

local function running(player)
    return player:isRunning() or player:isSprinting()
end

local function restore(player)
    local state = states[player]
    if state then
        -- getTurnDelta reports a different field during running/sprinting.
        if running(player) then state.pending = true; return end
        if math.abs(player:getTurnDelta() - state.applied) < 0.00001 then
            player:setTurnDelta(state.base)
        else
            blocked[player] = state.cart
        end
        states[player] = nil
    end
end

local function retire(player)
    -- A terminal actor will not get a reliable walking update. The running
    -- getter cannot check ownership of the walking rate, so leave it alone.
    if states[player] and not running(player) then restore(player) end
    states[player], blocked[player], peers[player] = nil, nil, nil
    setVisual(player, false)
end

local function bindLocalActor(slot, player)
    local previous = localActors[slot]
    if previous and previous ~= player then retire(previous) end
    localActors[slot] = player
end

local function localActorReady(player)
    local slot = player:getPlayerNum()
    if player:isDead() or getSpecificPlayer(slot) ~= player then
        if localActors[slot] == player then bindLocalActor(slot, nil) end
        return false
    end
    if localActors[slot] ~= player then bindLocalActor(slot, player) end
    return true
end

local function heldCart(player, finishingAction, stopped)
    local item = player:getPrimaryHandItem()
    if not item or player:getSecondaryHandItem() ~= item or not instanceof(item, "InventoryContainer")
        or not SaucedCarts.safeIsCart(item) or item:getWorldItem() or item:getContainer() ~= player:getInventory()
        or player:isDead() or player:isAiming() or player:isSneaking() or player:getVehicle()
        or math.abs(player:getVariableFloat("WalkInjury", 0)) >= 0.15
            and not (toolkitCartInjurySupported and toolkitCartInjurySupported(player)) then return end
    local actions = player:getCharacterActions()
    -- Native complete/stop callbacks run before removing their exact action from the stack.
    if actions:size() > 0 and not (actions:size() == 1 and player:isLocalPlayer()
        and wheelbarrow(item) and nativePathAction(actions:get(0)))
        and not (finishingAction and actions:size() == 1
        and actions:get(0) == finishingAction and (finishingAction:finished()
            or stopped == true and not player:getVariableBoolean("IsPerformingAnAction"))) then return end
    return item
end

local function refreshRemoteModel(player, cart)
    if not cart or not isClient() or isServer() or player:isLocalPlayer()
        or player:getCharacterActions():size() ~= 0 or player:getVariableBoolean("IsPerformingAnAction")
        or player:getVariableBoolean("ToolkitWoodCartAction") then return end
    local kind = cart:getFullType()
    if kind ~= "SaucedCarts.ShoppingCart" and kind ~= "SaucedWheelbarrow.WheelbarrowWood"
        and kind ~= "SaucedWheelbarrow.WheelbarrowMetal" then return end
    if not SaucedCarts.getCartData or not SaucedCarts.calculateFillState
        or not SaucedCarts.buildCartModelName or not SaucedCarts.updateCartVisual then return end
    local data = SaucedCarts.getCartData(cart)
    if not data or not data.visualModels then return end
    local inventory = cart:getInventory()
    local capacity, weight = inventory:getEffectiveCapacity(player), inventory:getCapacityWeight()
    if type(capacity) ~= "number" or capacity ~= capacity or capacity <= 0 or capacity == math.huge
        or type(weight) ~= "number" or weight ~= weight or weight < 0 or weight == math.huge then return end
    local expected = SaucedCarts.buildCartModelName(cart, SaucedCarts.calculateFillState(cart, player))
    if type(expected) ~= "string" or expected == "" then return end
    local scripts = getScriptManager()
    local wanted = scripts:getModelScript(expected)
    local current = cart:getStaticModel()
    local actual = type(current) == "string" and scripts:getModelScript(current) or nil
    -- Native replication can update cargo/ModData while retaining the previous fill model.
    if wanted and actual ~= wanted then SaucedCarts.updateCartVisual(cart, player, true) end
end

local function refreshVisual(player, finishingAction, stopped)
    local cart = heldCart(player, finishingAction, stopped)
    local enabled = cart ~= nil and motionReady(player) == true
    setVisual(player, enabled, cart)
    refreshRemoteModel(player, cart)
    return enabled and cart or nil
end

function ToolkitCartRefreshVisual(player, finishingAction, stopped)
    if sessionClosed then return end
    if player:isLocalPlayer() then
        if not localActorReady(player) then return end
    elseif not isClient() or getPlayerByOnlineID(player:getOnlineID()) ~= player then
        setVisual(player, false)
        return
    end
    return refreshVisual(player, finishingAction, stopped)
end

local function update(player)
    if sessionClosed then return end
    if not player:isLocalPlayer() then ToolkitCartRefreshVisual(player); return end
    if not localActorReady(player) then return end
    requestSupport(player)
    local cart = refreshVisual(player)
    if blocked[player] and (player:getPrimaryHandItem() ~= blocked[player] or player:getSecondaryHandItem() ~= blocked[player]) then
        blocked[player] = nil
    end
    if states[player] and states[player].pending and not running(player) then
        restore(player)
        return
    end
    if not cart then
        restore(player)
        return
    end
    if running(player) or blocked[player] then
        restore(player)
        return
    end
    local state = states[player]
    if state and state.cart ~= cart then restore(player); state = nil end
    local current = player:getTurnDelta()
    if state and math.abs(current - state.applied) >= 0.00001 then
        -- A different controller took ownership; leave its setting alone until release.
        states[player], blocked[player] = nil, cart
        return
    end
    if not state then
        if current <= 0 then return end
        state = {cart = cart, base = current, applied = current}
        states[player] = state
    end
    local inventory = cart:getInventory()
    local capacity = inventory:getEffectiveCapacity(player)
    local load = capacity > 0 and math.min(1, math.max(0, inventory:getCapacityWeight() / capacity)) or 0
    local target = state.base * (0.90 - 0.20 * load)
    local dt = math.max(0, math.min(0.1, getGameTime():getRealworldSecondsSinceLastUpdate()))
    state.applied = state.applied + (target - state.applied) * (1 - math.exp(-dt / 0.18))
    player:setTurnDelta(state.applied)
end

Events.OnPlayerUpdate.Add(update)
Events.OnPlayerDeath.Add(function(player)
    local slot = player:isLocalPlayer() and player:getPlayerNum()
    if slot and localActors[slot] == player then localActors[slot] = nil end
    retire(player)
end)
Events.OnCreatePlayer.Add(function(slot, player)
    if not sessionClosed then bindLocalActor(slot, player) end
end)
local function closeSession()
    sessionClosed = true
    for _, player in pairs(localActors) do retire(player) end
    for player in pairs(remoteVisuals) do setVisual(player, false) end
    localActors = {}
    ticks, remoteSweep = 0, 0
end
Events.OnMainMenuEnter.Add(closeSession)
Events.OnDisconnect.Add(closeSession)
if Events.OnGameExit then Events.OnGameExit.Add(closeSession) end
Events.OnGameStart.Add(function() sessionClosed = false end)

Events.OnTick.Add(function()
    if sessionClosed then return end
    ticks = ticks + 1
    if ticks % 10 ~= 0 then return end
    for slot, player in pairs(localActors) do
        if player:isDead() or getSpecificPlayer(slot) ~= player then bindLocalActor(slot, nil) end
    end
    if not isClient() then return end
    -- Remote avatars can skip OnPlayerUpdate; visit the live roster and retire
    -- visuals that were not refreshed in this pass.
    local players = getOnlinePlayers()
    if not players then return end
    remoteSweep = remoteSweep + 1
    for i = 0, players:size() - 1 do
        local player = players:get(i)
        if not player:isLocalPlayer() then refreshVisual(player) end
    end
    for player, lastSeen in pairs(remoteVisuals) do
        if lastSeen ~= remoteSweep then setVisual(player, false) end
    end
end)
