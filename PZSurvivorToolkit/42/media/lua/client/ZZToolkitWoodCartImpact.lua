if isServer() and not isClient() or not getActivatedMods():contains("SaucedCarts") then return end
local instantDrop = require "SaucedCarts/CartState/InstantDrop"
-- Kahlua ignores weak table modes; retire actor references at their actual lifetime boundary.
local impacts = {}
local sessionClosed = false
local function currentPlayer(player)
    return not sessionClosed and player:isLocalPlayer() and not player:isNpc() and not player:isDead()
        and getSpecificPlayer(player:getPlayerNum()) == player
end
local function resetSession()
    sessionClosed = true
    impacts = {}
end
Events.OnPlayerDeath.Add(function(player) impacts[player] = nil end)
Events.OnCreatePlayer.Add(function(playerNum, player)
    for previous in pairs(impacts) do
        if previous:getPlayerNum() == playerNum and previous ~= player then impacts[previous] = nil end
    end
end)
Events.OnMainMenuEnter.Add(resetSession)
Events.OnDisconnect.Add(resetSession)
if Events.OnGameExit then Events.OnGameExit.Add(resetSession) end
Events.OnGameStart.Add(function() sessionClosed = false end)

Events.OnTick.Add(function()
    for player in pairs(impacts) do
        if not currentPlayer(player) then impacts[player] = nil end
    end
    if not isClient() and toolkitWoodCartImpactTick then pcall(toolkitWoodCartImpactTick) end
end)

Events.OnAIStateChange.Add(function(player, state)
    if not player or not instanceof(player, "IsoPlayer") then return end
    if not currentPlayer(player) then impacts[player] = nil; return end
    if state ~= player:getCurrentState() then return end
    local name = state and player:getCurrentStateName()
    if name ~= "CollideWithWallState" then
        if name ~= "PlayerGetUpState" then impacts[player] = nil end
        return
    end
    if impacts[player] then return end
    impacts[player] = true
    local cart, inventory = player:getPrimaryHandItem(), player:getInventory()
    if player:isDead() or not player:getCurrentSquare() or not cart
        or (cart:getFullType() ~= "SaucedWheelbarrow.WheelbarrowWood"
            and cart:getFullType() ~= "SaucedWheelbarrow.WheelbarrowMetal")
        or player:getSecondaryHandItem() ~= cart or cart:getWorldItem()
        or cart:getContainer() ~= inventory or not inventory:contains(cart) then return end

    local singleplayer = not isClient()
    local dropEnd = singleplayer and toolkitWoodCartDropBegin and toolkitWoodCartDropEnd
    if dropEnd then
        -- Emergency release must survive an unavailable presentation placement.
        pcall(function()
            local pose
            if toolkitWoodCartImpactPose then
                local captured, actual = pcall(toolkitWoodCartImpactPose, player, cart)
                if captured then pose = actual end
            end
            if not pose and toolkitWoodCartDropPose then pose = toolkitWoodCartDropPose(player, cart) end
            if pose then toolkitWoodCartDropBegin(player, cart, pose.x, pose.y, pose.z, pose.rotation) end
        end)
    end
    local ok, result = pcall(instantDrop.handle, player, cart)
    local cleaned, cleanupError = true
    if dropEnd then cleaned, cleanupError = pcall(dropEnd) end
    -- Ownership has already changed; the bridge may settle only that exact successful world drop.
    if singleplayer and toolkitWoodCartImpactFinish then
        pcall(toolkitWoodCartImpactFinish, player, cart)
    end
    if not ok then error(result, 0) end
    if not cleaned then error(cleanupError, 0) end
end)
