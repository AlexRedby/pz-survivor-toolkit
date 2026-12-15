require "PZSurvivorToolkit/ActionQueueOperations"
require "TimedActions/ISQueueActionsAction"
require "ISUI/ISDisassembleMenu"
require "ISUI/ISBBQMenu"
require "TimedActions/ISWaitWhileGettingUp"
require "Moveables/ISMoveablesAction"
require "Vehicles/ISUI/ISVehiclePartMenu"
require "Vehicles/ISUI/ISVehicleMenu"
require "Vehicles/TimedActions/ISRemoveBurntVehicle"
require "PZSurvivorToolkit/SetStoveStateAction"

local Toolkit = PZSurvivorToolkit
local World = {}
Toolkit.ActionQueueWorld = World
local commandMarker = {}
local resumeMarker = {}
local Scrap = require "PZSurvivorToolkit/ActionQueueWorldScrap"
local function scrapDispatch(callback, ...)
    if Scrap then return Scrap.dispatch(callback, ...) end
    return callback(...)
end
local function scrapCursor(callback, ...)
    if Scrap then return Scrap.cursor(callback, ...) end
    return callback(...)
end
local nativeTryBuild
local moveableCreateProof, extinguisherCreate
local buildTokens = {}
local wreckMethods = {}
local lifecycle = {"new", "start", "stop", "perform", "complete", "isValid", "update", "forceCancel", "forceStop"}

local function commandOptions(snapshot, kind, name, fields)
    local action = fields or {}
    action.toolkitWorldCommand = commandMarker
    action.toolkitWorldOperation = kind
    action.toolkitWorldDismantle = kind == "dismantle"
    action.toolkitWorldTarget = snapshot.object
    action.toolkitWorldName = name
    if snapshot.item then
        action.craftRecipe = snapshot.item.craftRecipe
        action.toolkitWorldX, action.toolkitWorldY, action.toolkitWorldZ = snapshot.x, snapshot.y, snapshot.z
        action.toolkitWorldMinX, action.toolkitWorldMinY = snapshot.minX, snapshot.minY
        action.toolkitWorldWidth, action.toolkitWorldHeight, action.toolkitWorldLayers = snapshot.width, snapshot.height, snapshot.layers
    end
    return {fields = action}
end

local function command(character, callback, snapshot, kind, name)
    return Toolkit.ActionQueueOperations.command(character, callback, snapshot, commandOptions(snapshot, kind, name))
end

local function enqueue(character, callback, snapshot, kind, name, fields)
    return Toolkit.ActionQueueOperations.enqueue(character, callback, snapshot, commandOptions(snapshot, kind, name, fields))
end

function World.isDeferredAction(action)
    return action and action.Type == "ISQueueActionsAction" and action.toolkitWorldCommand == commandMarker
        -- shortcut: vehicle inputs are selected later; audit dependencies before enabling reorder/cancellation.
        and action.toolkitWorldOperation ~= "fuel" and action.toolkitWorldOperation ~= "wreck"
        and action.toolkitWorldOperation ~= "device"
        and Toolkit.ActionQueueOperations.isCommand(action)
end
World.isCommand = World.isDeferredAction

-- Shared approach recognizes this owned create wrapper without accepting a
-- foreign replacement or pretending the wrapper itself is a native closure.
function World.nativeMoveableCreate(callback)
    local proof=moveableCreateProof
    if proof and ISMoveableCursor==proof.class and callback==proof.wrapper
        and ISMoveableCursor.create==callback then return proof.original end
end

function World.nativeCursorCreate(callback)
    return World.nativeMoveableCreate(callback) or (Scrap and Scrap.nativeScytheCreate and Scrap.nativeScytheCreate(callback))
        or (Scrap and Scrap.nativeGroundCreate and Scrap.nativeGroundCreate(callback))
        or (extinguisherCreate and extinguisherCreate(callback))
        or (Toolkit.ActionQueueConstruction and Toolkit.ActionQueueConstruction.original(ISDestroyCursor,"create",callback))
end

local function pending(character)
    local queue = ISTimedActionQueue.queues[character]
    return Toolkit.Settings.actionQueue() and queue and #queue.queue > 0
end

local function defer(character, callback, snapshot)
    return enqueue(character, callback, snapshot, "dismantle", snapshot.moveProps.name)
end

local function canStartScrap(character, target)
    if not target.square:getObjects():contains(target.object) then return false end
    local result = target.moveProps:canScrapObject(character)
    -- Vanilla returns a status table even for an occupied or barricaded target.
    if type(result) == "table" then return result.canScrap end
    return result
end

local function nativeScrapFromCursor(character, target)
    if not canStartScrap(character, target) then return end
    if not ISMoveableDefinitions.cheat and not target.moveProps:walkToAndEquip(character, target.square, "scrap", target.origSpriteName) then return end
    if target.object:getProperties():has(IsoFlagType.solidfloor) then
        local adjacent = AdjacentFreeTileFinder.Find(target.square, character)
        if adjacent then ISTimedActionQueue.add(ISWalkToTimedAction:new(character, adjacent)) end
    end
    ISTimedActionQueue.add(ISMoveablesAction:new(character, target.square, "scrap", target.origSpriteName,
        target.object, target.direction, nil, target.cursor))
end

local function scrapFromCursor(character, target)
    return scrapDispatch(nativeScrapFromCursor, character, target)
end

-- shortcut: mod-specific cursor state needs its own adapter; only audited native placement types are deferred.
local legacyBuilds = {
    ISWoodenWall = true, ISWoodenDoor = true, ISWoodenDoorFrame = true, ISWoodenFloor = true,
    ISWoodenStairs = true, ISWoodenContainer = true, ISSimpleFurniture = true,
    ISDoubleTileFurniture = true, ISDoubleDoor = true, ISLightSource = true, ISCompost = true,
}

local function shallowCopy(source)
    local result = {}
    for key, value in pairs(source) do result[key] = value end
    return result
end

local function barricadeTarget(face, x, y, z)
    local facing = face:getFaceName()
    if facing == "s" then y = y + 1 elseif facing == "e" then x = x + 1 end
    local square = getCell():getGridSquare(x, y, z)
    if not square then return end
    local objects = square:getObjects()
    for i = objects:size() - 1, 0, -1 do
        local object = objects:get(i)
        local valid = instanceof(object, "IsoDoor") or instanceof(object, "IsoWindow") or instanceof(object, "IsoWindowFrame")
            or (instanceof(object, "IsoThumpable") and (object:isDoor() or object:isWindow()))
        if valid and object:getNorth() == (facing == "n" or facing == "s") then return object end
    end
end

local function buildSnapshot(cursor, x, y, z)
    -- Only Lua placement state is copied; inventory items, scripts and squares retain native identity.
    local item = shallowCopy(cursor)
    setmetatable(item, getmetatable(cursor, true))
    item.modData = shallowCopy(cursor.modData or {})
    item.spriteCache = shallowCopy(cursor.spriteCache or {})
    item.dragNilAfterPlace, item.blockAfterPlace, item.blockBuild = false, false, false
    if cursor.buildPanelLogic then
        local logic = BuildLogic.new(cursor.character or getSpecificPlayer(cursor.player), nil, nil)
        logic:setContainers(ISInventoryPaneContextMenu.getContainers(cursor.character or getSpecificPlayer(cursor.player)))
        logic:setRecipe(cursor.craftRecipe)
        logic:copyManualInputsFrom(cursor.buildPanelLogic)
        item.buildPanelLogic = logic
    end
    local face = item.Type == "ISBuildIsoEntity" and item:getFace()
    local width, height, layers = face and face:getWidth() or 1, face and face:getHeight() or 1, face and face:getzLayers() or 1
    local minX, minY = x, y
    if item.Type == "ISWoodenStairs" or item.Type == "ISDoubleTileFurniture" then
        local length = item.Type == "ISWoodenStairs" and 3 or 2
        if item.north then height, minY = length, y - length + 1 else width, minX = length, x - length + 1 end
        if item.Type == "ISWoodenStairs" then layers = 2 end
    elseif item.Type == "ISDoubleDoor" then
        if item.north then width = 4 else height, minY = 4, y - 3 end
    end
    local script = face and item.objectInfo:getScript()
    local barricade = script and script:getOnCreate() == "BuildRecipeCode.barricade.OnCreate"
    return {item = item, x = x, y = y, z = z, minX = minX, minY = minY, width = width, height = height, layers = layers,
        object = barricade and barricadeTarget(face, x, y, z) or nil, barricade = barricade}
end

local function trackBuild(action, snapshot)
    if not action then return end
    action.toolkitWorldResume = {marker = resumeMarker, owner = action, snapshot = snapshot, item = action.item,
        x = action.x, y = action.y, z = action.z, north = action.north, spriteName = action.spriteName,
        complete = action.onCompleteFunc, target = action.onCompleteTarget,
        cancel = action.onCancelFunc, cancelTarget = action.onCancelTarget}
    action.toolkitWorldOperation = "build"
    action.toolkitWorldTarget = snapshot.object
    action.toolkitWorldName = snapshot.item.name
    action.toolkitWorldX, action.toolkitWorldY, action.toolkitWorldZ = snapshot.x, snapshot.y, snapshot.z
    action.toolkitWorldMinX, action.toolkitWorldMinY = snapshot.minX, snapshot.minY
    action.toolkitWorldWidth, action.toolkitWorldHeight, action.toolkitWorldLayers = snapshot.width, snapshot.height, snapshot.layers
end

local function buildFromSnapshot(character, target)
    local snapshot = buildSnapshot(target.item, target.x, target.y, target.z)
    if target.barricade and snapshot.object ~= target.object then return end
    local item = snapshot.item
    local square = getCell():getGridSquare(target.x, target.y, target.z)
    if not square then return end
    item.containers = ISInventoryPaneContextMenu.getContainers(character)
    if item.buildPanelLogic then
        item.buildPanelLogic:setContainers(item.containers)
        item.buildPanelLogic:updateFloorContainer()
        if not character:isBuildCheat() and not ISBuildMenu.cheat
            and not item.buildPanelLogic:canPerformCurrentRecipe() then return end
    end
    item:getSprite()
    if not item:isValid(square, item.north) then return end
    local action = nativeTryBuild(item, target.x, target.y, target.z)
    if action and item.Type == "ISBuildIsoEntity" and item.objectInfo:getScript():getTimedActionOnIsValid() then
        action.onIsValid = item.objectInfo:getScript():getTimedActionOnIsValid()
    end
    trackBuild(action, snapshot)
    return action
end

function World.targetGone(action)
    if World.isApplianceAction and World.isApplianceAction(action) then
        local object = action.object or action.stove or action.mcwave
        return object and object:getObjectIndex() == -1
    end
    local saved = action and action.toolkitWorldResume
    return saved ~= nil and saved.marker == resumeMarker and saved.owner == action
        and action.Type == "ISMoveablesAction" and action.mode == "scrap"
        and action.object == saved.snapshot.object and action.square == saved.snapshot.square
        and action.moveProps == saved.snapshot.moveProps and not action:isValidObject()
end

function World.wreckTargetGone(action)
    local methods = wreckMethods[getmetatable(action)]
    if not Toolkit.Settings.actionQueue() or not methods or action.Type ~= "ISRemoveBurntVehicle"
        or action.toolkitWorldCommand ~= commandMarker
        or action.vehicle ~= action.toolkitWorldTarget or action.onStartFunc or action.onCompleteFunc
        or action.onCancelFunc then return false end
    for _, name in ipairs(lifecycle) do if action[name] ~= methods[name] then return false end end
    return action.vehicle and action.vehicle:isRemovedFromWorld()
end

local function ownedBuild(action, saved)
    return saved and saved.marker == resumeMarker and saved.owner == action and action.Type == "ISBuildAction"
        and action.item == saved.item and action.x == saved.x and action.y == saved.y and action.z == saved.z
        and action.north == saved.north and action.spriteName == saved.spriteName
        and action.onCompleteFunc == saved.complete and action.onCompleteTarget == saved.target
        and action.onCancelFunc == saved.cancel and action.onCancelTarget == saved.cancelTarget
        and (not saved.complete or saved.complete == ISBuildingObject.onActionComplete)
        and (not saved.cancel or saved.cancel == ISBuildingObject.onActionComplete)
end

local function currentBuild(action)
    local queue = action and ISTimedActionQueue.queues[action.character]
    return queue and queue.current == action and queue.queue[1] == action and action.started == true and action.action ~= nil
end

function World.canResume(action)
    local saved = action and action.toolkitWorldResume
    if not saved or saved.marker ~= resumeMarker or saved.owner ~= action then return false end
    if action.Type == "ISMoveablesAction" then
        return action.mode == "scrap" and action.object == saved.snapshot.object
            and action.square == saved.snapshot.square and action:isValidObject()
    end
    if not ownedBuild(action, saved) then return false end
    if isClient() then
        local ack = saved.server
        return currentBuild(action) and ack ~= nil and ack.transaction == action.transactionId
            and ack.state == "started", "move_world_transaction"
    end
    return true
end

function World.buildAcknowledgement(action)
    if isClient() and action.Type == "ISBuildAction" and World.canResume(action) then
        return action.toolkitWorldResume.server
    end
end

function World.buildState(action, acknowledgement)
    local saved = action and action.toolkitWorldResume
    if type(acknowledgement) == "table" and ownedBuild(action, saved) and acknowledgement == saved.server
        and acknowledgement.transaction == action.transactionId then return acknowledgement.state end
end

function World.resume(action, acknowledgement)
    if acknowledgement then
        local receipts = Toolkit.ActionQueueAcknowledgements
        if receipts and receipts.state(action, acknowledgement) == "canceled" then
            if action.Type == "ISMoveablesAction" then
                if not World.canResume(action) then return end
            elseif not ownedBuild(action, action.toolkitWorldResume) then return end
        elseif World.buildState(action, acknowledgement) ~= "canceled" then return end
    elseif not World.canResume(action) then return end
    local saved = action.toolkitWorldResume.snapshot
    if action.Type == "ISMoveablesAction" then
        return command(action.character, action.toolkitWorldResume.callback, shallowCopy(saved), "dismantle", saved.moveProps.name)
    end
    local snapshot = buildSnapshot(saved.item, saved.x, saved.y, saved.z)
    snapshot.object = saved.object
    return command(action.character, buildFromSnapshot, snapshot, "build", saved.item.name)
end

local function serverBuildState(module, commandName, args)
    if module ~= "PZSurvivorToolkitBuild" or commandName ~= "State" or not isClient() or type(args) ~= "table"
        or type(args.player) ~= "number" or type(args.transaction) ~= "number"
        or args.transaction < -128 or args.transaction > 127 or args.transaction % 1 ~= 0
        or type(args.token) ~= "string" or #args.token ~= 36
        or not args.token:match("^%x+%-%x+%-%x+%-%x+%-%x+$")
        or args.token:sub(9, 9) ~= "-" or args.token:sub(14, 14) ~= "-"
        or args.token:sub(19, 19) ~= "-" or args.token:sub(24, 24) ~= "-"
        or (args.state ~= "started" and args.state ~= "canceled" and args.state ~= "completed") then return end
    for character, queue in pairs(ISTimedActionQueue.queues) do
        if getSpecificPlayer(character:getPlayerNum()) == character and character:getOnlineID() == args.player then
            local action = queue.current
            local saved = action and action.toolkitWorldResume
            if not currentBuild(action) or not ownedBuild(action, saved) or action.transactionId ~= args.transaction then return end
            local ack = saved.server
            if args.state == "started" then
                local playerNum = character:getPlayerNum()
                local tokens = buildTokens[playerNum] or {}
                -- Server ACKs share native BuildAction's ordered channel; an old started cannot cross native Done/id reuse.
                if ack or tokens[args.transaction] == args.token then return end
                tokens[args.transaction] = args.token
                buildTokens[playerNum] = tokens
                saved.server = {transaction = args.transaction, token = args.token, state = "started"}
            elseif ack and ack.token == args.token and ack.transaction == args.transaction and ack.state == "started" then
                ack.state = args.state
            end
            return
        end
    end
end

Events.OnServerCommand.Add(serverBuildState)

local function containsSquare(build, square)
    if not square then return false end
    local x, y, z = square:getX(), square:getY(), square:getZ()
    local minX, minY = build.toolkitWorldMinX or build.toolkitWorldX, build.toolkitWorldMinY or build.toolkitWorldY
    return x >= minX and x < minX + (build.toolkitWorldWidth or 1)
        and y >= minY and y < minY + (build.toolkitWorldHeight or 1)
        and z >= build.toolkitWorldZ and z < build.toolkitWorldZ + (build.toolkitWorldLayers or 1)
end

local function intersectsObject(build, other)
    local targets = {other.toolkitWorldTarget, other.object, other.moveProps and other.moveProps.object,
        other.generator, other.charger, other.isoObject}
    for i = 1, 6 do
        local object = targets[i]
        if object and instanceof(object, "IsoObject") then
            if object == build.toolkitWorldTarget then return true end
            local square = object:getSquare()
            if containsSquare(build, square) then return true end
            local props = other.moveProps
            if square and props and props.object == object and props.getSpriteGridTopLeft and props.getMultiTileSquares then
                local x, y = props:getSpriteGridTopLeft(square:getX(), square:getY())
                local squares = props:getMultiTileSquares(x, y, square:getZ())
                for _, tile in ipairs(squares or {}) do if containsSquare(build, tile) then return true end end
            end
        end
    end
    return false
end

function World.sharesTarget(first, second)
    if not first or not second then return false end
    if first.toolkitWorldX == nil then
        return second.toolkitWorldX ~= nil and intersectsObject(second, first)
    end
    if second.toolkitWorldX == nil then return intersectsObject(first, second) end
    if first.toolkitWorldTarget and first.toolkitWorldTarget == second.toolkitWorldTarget then return true end
    local ax, ay = first.toolkitWorldMinX or first.toolkitWorldX, first.toolkitWorldMinY or first.toolkitWorldY
    local bx, by = second.toolkitWorldMinX or second.toolkitWorldX, second.toolkitWorldMinY or second.toolkitWorldY
    return ax < bx + (second.toolkitWorldWidth or 1) and bx < ax + (first.toolkitWorldWidth or 1)
        and ay < by + (second.toolkitWorldHeight or 1) and by < ay + (first.toolkitWorldHeight or 1)
        and first.toolkitWorldZ < second.toolkitWorldZ + (second.toolkitWorldLayers or 1)
        and second.toolkitWorldZ < first.toolkitWorldZ + (first.toolkitWorldLayers or 1)
end
if Toolkit.ActionQueuePolicy and Toolkit.ActionQueuePolicy.registerTargetChecker then
    Toolkit.ActionQueuePolicy.registerTargetChecker("world", World, World.sharesTarget)
end

-- The game loads the server-side cursor class after client Lua.
local installAppliances, installFuel, installWrecks, installDevices
local function install()
    if ISMoveableCursor.toolkitQueueInstalled then return end
    ISMoveableCursor.toolkitQueueInstalled = true
    if Scrap and Scrap.installPlants then Scrap.installPlants() end
    if Scrap and Scrap.installCleaning then Scrap.installCleaning() end
    if Scrap and Scrap.installAshes then Scrap.installAshes() end
    if Scrap and Scrap.installGround then Scrap.installGround() end
    if Scrap and Scrap.installMusicDisassembly then Scrap.installMusicDisassembly() end
    if Scrap and Scrap.installVROEngineRebuild then Scrap.installVROEngineRebuild() end
    if Scrap and Scrap.installVROLightbarRepair then Scrap.installVROLightbarRepair() end
    if Scrap and Scrap.installVROHeaterRepair then Scrap.installVROHeaterRepair() end
    if Scrap and Scrap.installVROVehicleSalvage then Scrap.installVROVehicleSalvage() end
    if VRO and VRO.DoFixAction then require('PZSurvivorToolkit/ActionQueueVRORepair').install() end
    if CleanUI_FixingHelper then require('PZSurvivorToolkit/ActionQueueInventoryRepair').install() end
    installAppliances()
    installFuel()
    if ISTakeFuel then require('PZSurvivorToolkit/ActionQueuePumpRestoration').install() end
    if ISExtinguishCursor and ISPutOutFire then
        local extinguisher=require('PZSurvivorToolkit/ActionQueueExtinguisherRestoration')
        if extinguisher and extinguisher.install() then extinguisherCreate=extinguisher.nativeCursorCreate end
    end
    if ISLightActions then require('PZSurvivorToolkit/ActionQueueLampRestoration').install() end
    if ISBurnCorpseAction then require('PZSurvivorToolkit/ActionQueueCorpseRestoration').install() end
    installWrecks()
    installDevices()
    nativeTryBuild = ISBuildingObject.tryBuild
    ISBuildingObject.tryBuild = function(cursor, x, y, z)
        local character = cursor.character or getSpecificPlayer(cursor.player)
        if not Toolkit.Settings.actionQueue() or cursor.skipBuildAction
            or (cursor.Type ~= "ISBuildIsoEntity" and not legacyBuilds[cursor.Type]) then
            return Toolkit.ActionQueueOperations.run(nativeTryBuild, cursor, x, y, z)
        end
        local snapshot = buildSnapshot(cursor, x, y, z)
        if not pending(character) then
            local action = Toolkit.ActionQueueOperations.run(nativeTryBuild, cursor, x, y, z)
            trackBuild(action, snapshot)
            return action
        end
        if cursor.dragNilAfterPlace then getCell():setDrag(nil, cursor.player) end
        return enqueue(character, buildFromSnapshot, snapshot, "build", cursor.name)
    end
    local disassemble, create = ISDisassembleMenu.disassemble, ISMoveableCursor.create
    local function scrapFromMenu(character, target)
        if not canStartScrap(character, target) then return end
        -- The menu resolves its object again by sprite. A new matching sprite
        -- on this square must not redirect the saved command to its neighbour.
        if target.moveProps:findOnSquare(target.square, target.moveProps.spriteName) ~= target.object then return end
        return scrapDispatch(disassemble, character, target)
    end
    local newMoveable = ISMoveablesAction.new
    ISMoveablesAction.new = function(self, character, square, mode, origSpriteName, object, direction, item, moveCursor)
        local action = newMoveable(self, character, square, mode, origSpriteName, object, direction, item, moveCursor)
        if Toolkit.Settings.actionQueue() and mode == "scrap" and action.moveProps then
            action.toolkitWorldResume = {marker = resumeMarker, owner = action, callback = moveCursor and scrapFromCursor or scrapFromMenu,
                snapshot = {moveProps = action.moveProps, square = square, object = object,
                    origSpriteName = origSpriteName, direction = direction, cursor = moveCursor}}
        end
        return action
    end
    if Toolkit.ActionQueuePolicy then
        Toolkit.ActionQueuePolicy.adoptMoveablesConstructor(newMoveable, ISMoveablesAction.new)
    end
    ISDisassembleMenu.disassemble = function(character, target)
        if not pending(character)
            or not target or not target.moveProps or not target.square or not target.object then
            return Toolkit.ActionQueueOperations.run(scrapDispatch, disassemble, character, target)
        end
        -- Native deferred expansion rechecks tools and movement after the preceding operation.
        local snapshot = {moveProps = target.moveProps, square = target.square, object = target.object}
        return defer(character, scrapFromMenu, snapshot)
    end

    local moveableCreate = function(cursor, x, y, z, north, sprite)
        if ISMoveableCursor.mode[cursor.player] ~= "scrap" or not pending(cursor.character)
            or cursor:cannotCreate(x, y, z) then
            return Toolkit.ActionQueueOperations.run(scrapCursor, create, cursor, x, y, z, north, sprite)
        end
        local props = cursor.currentMoveProps
        local object = props:findOnSquare(cursor.currentSquare, props.spriteName)
        if not object then return Toolkit.ActionQueueOperations.run(scrapCursor, create, cursor, x, y, z, north, sprite) end
        local target = {moveProps = props, square = cursor.currentSquare, object = object,
            origSpriteName = cursor.origSpriteName, direction = props:getFaceDirectionFromSpriteName(props.sprite:getName()), cursor = cursor}
        cursor.cursorFacing, cursor.joypadFacing, cursor.objectListCache = nil, nil, nil
        return defer(cursor.character, scrapFromCursor, target)
    end
    ISMoveableCursor.create = moveableCreate
    moveableCreateProof = {class = ISMoveableCursor, original = create, wrapper = moveableCreate}
end

local wreckCallback, wreckWrapper

function World.nativeWreckCallback(callback)
    return wreckCallback ~= nil and callback == wreckCallback and ISVehicleMenu.onRemoveBurntVehicle == wreckWrapper
end

local function runWreck(callback, character, vehicle)
    local restoration = require "PZSurvivorToolkit/ActionQueueWreckRestoration"
    if restoration then return restoration.run(callback, character, vehicle) end
    return callback(character, vehicle)
end

local function wreckFromSnapshot(character, target)
    local vehicle, inventory = target.object, character:getInventory()
    if vehicle:isRemovedFromWorld() or not vehicle:getSquare()
        or not inventory:containsEvalRecurse(function(item)
            return (item:hasTag(ItemTag.BLOW_TORCH) or item:getType() == "BlowTorch") and item:getCurrentUses() >= 10
        end)
        or not inventory:containsEvalRecurse(function(item)
            return item:hasTag(ItemTag.WELDING_MASK) or item:getType() == "WeldingMask"
        end) then return end
    runWreck(target.callback, character, vehicle)
    local queue = ISTimedActionQueue.getTimedActionQueue(character)
    for i = 2, queue.current._numAddedActions + 1 do
        local action = queue.queue[i]
        if wreckMethods[getmetatable(action)] and action.vehicle == vehicle and not action.action then
            action.toolkitWorldCommand, action.toolkitWorldTarget = commandMarker, vehicle
            action.toolkitWorldOperation = "wreck"
        end
    end
end

installWrecks = function()
    local callback = ISVehicleMenu and ISVehicleMenu.onRemoveBurntVehicle
    if not callback or not ISRemoveBurntVehicle then return end
    local methods = {}
    for _, name in ipairs(lifecycle) do methods[name] = ISRemoveBurntVehicle[name] end
    wreckMethods[ISRemoveBurntVehicle] = methods
    wreckCallback = callback
    wreckWrapper = function(character, vehicle)
        if not Toolkit.Settings.actionQueue() then return runWreck(callback, character, vehicle) end
        if not character or not vehicle then return end
        return enqueue(character, wreckFromSnapshot, {object = vehicle, callback = callback}, "wreck")
    end
    ISVehicleMenu.onRemoveBurntVehicle = wreckWrapper
end

local function fuelContainer(item, take)
    local fluid = item:getFluidContainer()
    if not fluid then return false end
    if take then return fluid:isEmpty() or fluid:contains(Fluid.Petrol) and fluid:getFreeCapacity() > 0 end
    return fluid:contains(Fluid.Petrol) and fluid:getAmount() > 0
end

local function fuelFromSnapshot(character, target)
    local part, vehicle = target.part, target.object
    if not vehicle:getSquare() or part:getVehicle() ~= vehicle or vehicle:getPartById(part:getId()) ~= part
        or vehicle:isEngineStarted() then return end
    if target.take then
        if part:getContainerContentAmount() <= 0 or character:hasFullInventory()
            or not character:getInventory():getFirstTagRecurse(ItemTag.SIPHON_GAS) then return end
    elseif part:getContainerContentAmount() >= part:getContainerCapacity() then return end
    if not target.ids then return target.callback(character, part) end
    local available = character:getInventory():getAllEvalRecurse(function(item)
        return fuelContainer(item, target.take)
    end)
    local byId, alternative = {}, nil
    for i = 0, available:size() - 1 do
        local item = available:get(i)
        byId[item:getID()] = item
        if target.fullType == item:getFullType() and not alternative then alternative = item end
    end
    local items = {}
    for _, id in ipairs(target.ids) do
        if byId[id] then items[#items + 1] = byId[id]; byId[id] = nil end
    end
    if target.fullType and #items == 0 and alternative then items[1] = alternative end
    local first = table.remove(items, 1)
    -- B42.23 uses a non-nil list to request hand cleanup after siphoning a batch.
    if target.take and target.fullType then items = nil end
    if first then target.callback(target.worldobjects, part, items, first, character:getPlayerNum()) end
end

installFuel = function()
    if not ISVehiclePartMenu then return end
    for _, entry in ipairs({{"onAddGasoline", false}, {"onTakeGasoline", true},
        {"onAddFuelNew", false, true}, {"onTakeFuelNew", true, true}}) do
        local callback, take, context = ISVehiclePartMenu[entry[1]], entry[2], entry[3]
        if callback and Scrap and Scrap.bindRefuel then callback=Scrap.bindRefuel(callback,context,take) end
        if callback then
            ISVehiclePartMenu[entry[1]] = function(a, part, list, item, playerNum)
                -- onTakeFuelNew now delegates to onTakeGasoline(player, part, can, remaining).
                -- The context callback already owns this selection, including in opt-out mode.
                if take and not context and (list ~= nil or item ~= nil) then
                    return callback(a, part, list, item)
                end
                if not Toolkit.Settings.actionQueue() then
                    if context then return callback(a, part, list, item, playerNum) end
                    return callback(a, part)
                end
                local character = context and getSpecificPlayer(playerNum) or a
                if not character or not part then return end
                local target = {object = part:getVehicle(), part = part, take = take, callback = callback}
                if context then
                    target.worldobjects = a
                    target.ids = {}
                    if item then
                        target.ids[1], target.fullType = item:getID(), item:getFullType()
                    else
                        for _, container in ipairs(list or {}) do target.ids[#target.ids + 1] = container:getID() end
                    end
                end
                if not target.object then return end
                return enqueue(character, fuelFromSnapshot, target, "fuel", nil, {toolkitFuelTake = take})
            end
        end
    end
end

Events.OnGameStart.Add(install)

local applianceMethods = {}

function World.isApplianceAction(action)
    local methods = applianceMethods[getmetatable(action)]
    if not methods or action.onStartFunc or action.onCompleteFunc or action.onCancelFunc then return false end
    for _, name in ipairs(lifecycle) do if action[name] ~= methods[name] then return false end end
    return true
end

local function applianceCommand(character, target)
    if target.object:getObjectIndex() == -1 or target.object:getSquare() ~= target.square then return end
    if target.owner and target.owner[target.method] ~= target.binding then return end
    if target.desired ~= nil then
        if target.desired and (not target.object:getContainer() or not target.object:getContainer():isPowered()) then return end
        if luautils.walkAdj(character, target.square) then
            ISTimedActionQueue.add(PZSurvivorToolkitSetStoveState:new(character, target.object, target.desired))
        end
        return
    end
    target.callback(unpack(target.args, 1, target.args.n or #target.args))
end

local function enqueueAppliance(character, object, callback, args, label, stove)
    local snapshot = {object = object, square = object:getSquare(), callback = callback, args = args}
    if stove and object.Activated then
        snapshot.desired = not object:Activated()
        label = snapshot.desired and "UI_PZSurvivorToolkit_queue_action_stove_on" or "UI_PZSurvivorToolkit_queue_action_stove_off"
    end
    local options = commandOptions(snapshot, "appliance", nil, {toolkitApplianceLabel = label})
    if stove then options.priority = "urgent" end
    return Toolkit.ActionQueueOperations.enqueue(character, applianceCommand, snapshot, options)
end

local applianceInstalled
installAppliances = function()
    if applianceInstalled then return end
    applianceInstalled = true
    for _, name in ipairs({"ISToggleStoveAction", "ISToggleClothingWasher", "ISToggleClothingDryer",
        "ISToggleComboWasherDryer", "ISSetComboWasherDryerMode", "ISOvenUITimedAction", "PZSurvivorToolkitSetStoveState"}) do
        local class = _G[name]
        if class then
            local methods = {}
            for _, method in ipairs(lifecycle) do methods[method] = class[method] end
            applianceMethods[class] = methods
        end
    end
    for _, entry in ipairs({
        {"onToggleStove", 3}, {"onToggleClothingWasher", 3}, {"onToggleClothingDryer", 3},
        {"onToggleComboWasherDryer", 1}, {"onSetComboWasherDryerMode", 1, "ContextMenu_ComboWasherDryer_SetModeWasher"},
        {"onMicrowaveSetting", 3, "ContextMenu_StoveSetting"}, {"onStoveSetting", 3, "ContextMenu_StoveSetting"},
    }) do
        local callback, playerArg, label = ISWorldObjectContextMenu[entry[1]], entry[2], entry[3]
        if callback then
            ISWorldObjectContextMenu[entry[1]] = function(a, object, c)
                local character = playerArg == 1 and a or getSpecificPlayer(c)
                if pending(character) and object and object:getSquare() then
                    local title = label
                    if playerArg == 1 and c == "dryer" then title = "ContextMenu_ComboWasherDryer_SetModeDryer" end
                    return enqueueAppliance(character, object, callback, {a, object, c}, title, entry[1] == "onToggleStove")
                end
                return callback(a, object, c)
            end
        end
    end
    local toggles = {Stove = "onToggleStove", ClothingWasher = "onToggleClothingWasher",
        ClothingDryer = "onToggleClothingDryer", CombinationWasherDryer = "onToggleComboWasherDryer"}
    for kind in pairs(toggles) do
        local class = _G["ISLootWindowObjectControlHandler_" .. kind .. "Toggle"]
        if class and class.perform then
            local perform = class.perform
            class.perform = function(handler)
                if not pending(handler.playerObj) or not handler.object or not handler.object:getSquare() then
                    return perform(handler)
                end
                local target = setmetatable(shallowCopy(handler), getmetatable(handler))
                return enqueueAppliance(handler.playerObj, handler.object, perform, {target}, nil, kind == "Stove")
            end
            local getControl = class.getControl
            if getControl then
                class.getControl = function(handler)
                    local control = getControl(handler)
                    -- CleanUI can cache the original callback before OnGameStart installs this adapter.
                    if control and control.target == handler and control.onclick == perform then
                        control.onclick = class.perform
                    end
                    return control
                end
            end
        end
    end
    for _, className in ipairs({"ISInventoryPage", "CleanUI_Vanilla_ISInventoryPage"}) do
        local class = _G[className]
        if class and class.toggleStove then
            local toggle = class.toggleStove
            class.toggleStove = function(page)
                local character = getSpecificPlayer(page.player)
                local object = page.inventoryPane.inventory:getParent()
                local callback = object and toggles[object:getObjectName()]
                if pending(character) and callback then
                    if UIManager.getSpeedControls() and UIManager.getSpeedControls():getCurrentGameSpeed() == 0 then return end
                    if callback == "onToggleComboWasherDryer" then
                        return ISWorldObjectContextMenu[callback](character, object)
                    end
                    return ISWorldObjectContextMenu[callback](nil, object, page.player)
                end
                return toggle(page)
            end
        end
    end
end

local function liveItem(character, original, id)
    local predicate = function(candidate) return candidate:getID() == id end
    local items = character:getInventory():getAllEvalRecurse(predicate)
    if not items:isEmpty() then return items:get(0) end
    local source = original:getContainer()
    if source then
        items = source:getAllEvalRecurse(predicate)
        if not items:isEmpty() then return items:get(0) end
    end
end

local function deviceCommand(character, target)
    if target.object:getObjectIndex() == -1 or target.object:getSquare() ~= target.square then return end
    if target.owner and target.owner[target.method] ~= target.binding then return end
    if target.selectedItem then
        local item
        if instanceof(target.selectedItem, "IsoWorldInventoryObject") then
            if target.selectedItem:getObjectIndex() == -1 or not target.selectedItem:getSquare() then return end
            item = target.selectedItem
        else item = liveItem(character, target.selectedItem, target.itemId) end
        if not item then return end
        target.args[target.itemArg] = item
    end
    target.callback(unpack(target.args, 1, target.args.n))
    if target.getUp then
        local queue = ISTimedActionQueue.getTimedActionQueue(character)
        ISTimedActionQueue.addAfter(queue.current, ISWaitWhileGettingUp:new(character))
    end
end

local function enqueueDevice(character, object, callback, args, owner, method, binding, getUp, itemArg)
    local item = itemArg and args[itemArg]
    local snapshot = {object = object, square = object:getSquare(), callback = callback, args = args,
        owner = owner, method = method, binding = binding, getUp = getUp, selectedItem = item, itemArg = itemArg,
        itemId = item and not instanceof(item, "IsoWorldInventoryObject") and item:getID() or nil}
    return enqueue(character, deviceCommand, snapshot, "device")
end

installDevices = function()
    if Toolkit.ActionQueueGenerators then Toolkit.ActionQueueGenerators.install() end
    for _, name in ipairs({"onExtinguish", "onRemovePropaneTank", "onToggle", "onInsertPropaneTank"}) do
        local callback = ISBBQMenu and ISBBQMenu[name]
        if callback then
            local binding
            binding = function(worldobjects, player, object, tank)
                local character = getSpecificPlayer(player)
                if pending(character) and object and object:getSquare() then
                    return enqueueDevice(character, object, callback, {worldobjects, player, object, tank, n = 4},
                        ISBBQMenu, name, binding, nil, name == "onInsertPropaneTank" and 4 or nil)
                end
                return callback(worldobjects, player, object, tank)
            end
            ISBBQMenu[name] = binding
        end
    end
    local handleCharger = ISWorldObjectContextMenu.handleCarBatteryCharger
    if handleCharger then
        local function bindOptions(context, object, character)
            for _, option in ipairs(context.options) do
                if option.subOption then bindOptions(context:getSubMenu(option.subOption), object, character) end
                if option.onSelect == context.onGetUpAndThen and option.param2 == object and option.param3 == character
                    and type(option.param1) == "function" then
                    local onSelect, callback = option.onSelect, option.param1
                    option.onSelect = function(menu, fn, target, player, battery)
                        if pending(player) and target and target:getSquare() then
                            return enqueueDevice(player, target, callback, {target, player, battery, n = 3},
                                nil, nil, nil, true, battery and 3)
                        end
                        return onSelect(menu, fn, target, player, battery)
                    end
                end
            end
        end
        ISWorldObjectContextMenu.handleCarBatteryCharger = function(test, context, worldobjects, character, inventory)
            local result = handleCharger(test, context, worldobjects, character, inventory)
            local object = ISWorldObjectContextMenu.fetchVars.carBatteryCharger
            if not test and object then bindOptions(context, object, character) end
            return result
        end
    end
    local picker = PJCK_CookerPicker
    if picker and picker.onStoveButtonClick then
        local callback = picker.onStoveButtonClick
        picker.onStoveButtonClick = function(panel)
            local cooker = panel.CookerPanel and panel.CookerPanel.selectedCooker
            local object = cooker and cooker:getParent()
            if pending(panel.player) and object and object:getSquare() and ISToggleStoveAction then
                if not panel.CookerPanel.isPowered or UIManager.getSpeedControls()
                    and UIManager.getSpeedControls():getCurrentGameSpeed() == 0 then return end
                return enqueueAppliance(panel.player, object, callback, {panel}, nil, true)
            end
            return callback(panel)
        end
    end
end
