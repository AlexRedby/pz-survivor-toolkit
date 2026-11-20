-- A menu-Host placement may use only a pose read from an actual world item on
-- the server and an output subsequently produced by that actor's paid recipe.
require 'PZSurvivorToolkit'
if PZSurvivorToolkit.RecipeFloorAuthority then return PZSurvivorToolkit.RecipeFloorAuthority end
local Floor = {}
PZSurvivorToolkit.RecipeFloorAuthority = Floor
local slotsPerPlayer = 64
local players, serial = {}, 0

local function integer(value)
    return type(value) == 'number' and value % 1 == 0 and value >= -2147483648 and value <= 2147483647
end

local function within(value, low, high)
    return type(value) == 'number' and value >= low and value <= high
end

function Floor.reachable(actor, square)
    local here = actor and actor:getCurrentSquare()
    return here and square and not actor:isDead() and here:getZ() == square:getZ()
        and math.abs(here:getX() - square:getX()) <= 1 and math.abs(here:getY() - square:getY()) <= 1
        and getCell():getGridSquare(square:getX(), square:getY(), square:getZ()) == square
        and square:TreatAsSolidFloor() and not square:isSolid() and not square:isSolidTrans()
        and (here == square or here:canReachTo(square) and not here:isWindowTo(square)
            and here:HasStairs() == square:HasStairs()
            and (not here:HasStairs() or here:isSameStaircase(square:getX(), square:getY(), square:getZ())))
        and (not isClient() and not isServer() or SafeHouse.isSafehouseAllowLoot(square, actor))
end

function Floor.pose(actor, item, world)
    if not world or not item or item:getWorldItem() ~= world or world:getItem() ~= item then return end
    local sq = world:getSquare()
    if not Floor.reachable(actor, sq) or not sq:getWorldObjects():contains(world) then return end
    local x, y, z = world:getOffX(), world:getOffY(), world:getOffZ()
    local rx, ry, rz = item:getWorldXRotation(), item:getWorldYRotation(), item:getWorldZRotation()
    if not within(x, 0, 1) or not within(y, 0, 1) or not within(z, 0, 1)
        or not within(rx, -360, 360) or not within(ry, -360, 360) or not within(rz, -360, 360) then return end
    return {square=sq, x=sq:getX(), y=sq:getY(), z=sq:getZ(), offX=x, offY=y, offZ=z,
        rx=rx, ry=ry, rz=rz}
end

function Floor.watch(actor, item, world)
    if not isClient() or not world or not item then return end
    local square = world:getSquare()
    if not square then return end
    serial = serial % 2147483647 + 1
    sendClientCommand(actor, 'PZSurvivorToolkitRecipes', 'FloorSource',
        {floorWatch=serial, id=item:getID(), x=square:getX(), y=square:getY(), z=square:getZ()})
    return serial
end

local function slot(actor, ticket)
    if not integer(ticket) or ticket <= 0 then return end
    local bucket = players[actor]
    local row = bucket and bucket[ticket % slotsPerPlayer]
    if row and row.ticket == ticket then return row end
end

if isServer() and not getActivatedMods():contains('P4TidyUpMeister') then
    Events.OnClientCommand.Add(function(module, command, actor, args)
        if module ~= 'PZSurvivorToolkitRecipes' or command ~= 'FloorSource' or type(args) ~= 'table'
            or not integer(args.floorWatch) or args.floorWatch <= 0 or not integer(args.id)
            or not integer(args.x) or not integer(args.y) or not integer(args.z)
            or not actor or getPlayerByOnlineID(actor:getOnlineID()) ~= actor then return end
        local here = actor:getCurrentSquare()
        if not here or here:getZ() ~= args.z or math.abs(here:getX()-args.x) > 1 or math.abs(here:getY()-args.y) > 1 then return end
        local square = getCell():getGridSquare(args.x, args.y, args.z)
        if not Floor.reachable(actor, square) or slot(actor, args.floorWatch) then return end
        local objects = square:getWorldObjects()
        for i = 0, objects:size()-1 do
            local world = objects:get(i)
            local item = world:getItem()
            if item and item:getID() == args.id then
                local pose = Floor.pose(actor, item, world)
                if not pose then return end
                local bucket = players[actor]
                if not bucket then
                    for player in pairs(players) do
                        if player:isDead() or getPlayerByOnlineID(player:getOnlineID()) ~= player then players[player] = nil end
                    end
                    bucket = {}
                    players[actor] = bucket
                end
                bucket[args.floorWatch % slotsPerPlayer] = {ticket=args.floorWatch, id=args.id,
                    fullType=item:getFullType(), world=world, item=item, pose=pose}
                return
            end
        end
    end)
    Events.OnPlayerDeath.Add(function(actor) players[actor] = nil end)
end

-- Called when the normal recipe Watch proves the input is now in inventory.
function Floor.bind(actor, ticket, consumed)
    local row = slot(actor, ticket)
    if not row or not row.world or #consumed ~= 1 or consumed[1].id ~= row.id
        or consumed[1].fullType ~= row.fullType or row.pose.square:getWorldObjects():contains(row.world) then return end
    local root = actor:getInventory()
    local held = root:getItemWithID(row.id)
    if not held or held:getContainer() ~= root or held:getWorldItem() or held:getFullType() ~= row.fullType then return end
    local pose, world, item = row.pose, row.world, row.item
    if world:getSquare() and world:getSquare() ~= pose.square
        or world:getOffX() ~= pose.offX or world:getOffY() ~= pose.offY or world:getOffZ() ~= pose.offZ
        or item:getWorldXRotation() ~= pose.rx or item:getWorldYRotation() ~= pose.ry
        or item:getWorldZRotation() ~= pose.rz then return end
    row.world, row.item = nil, nil
    return row
end

function Floor.paid(actor, row, recipeData, lid)
    if not row or slot(actor, row.ticket) ~= row or row.outputs then return end
    local list, outputs = recipeData:getAllCreatedItems(), {}
    for i = 0, list:size()-1 do
        local item = list:get(i)
        outputs[item:getID()] = item
    end
    if lid then outputs[lid:getID()] = lid end
    row.outputs = outputs
    row.remaining = list:size() + (lid and 1 or 0)
    return row.ticket
end

-- The server checks the exact issued object again at commit. Dropping a lookalike
-- or repeating the request cannot consume another output's permission.
function Floor.claim(actor, item, square, consume, ticket)
    local row = slot(actor, ticket)
    if not row or not row.outputs or not item or row.pose.square ~= square then return end
    local id = item:getID()
    if row.outputs[id] ~= item or actor:getInventory():getItemWithID(id) ~= item
        or item:getContainer() ~= actor:getInventory() or item:getWorldItem() or not Floor.reachable(actor, square) then return end
    if consume then
        row.outputs[id] = nil
        row.remaining = row.remaining - 1
        if row.remaining == 0 then
            local bucket = players[actor]
            bucket[ticket % slotsPerPlayer] = nil
            for _ in pairs(bucket) do return row.pose end
            players[actor] = nil
        end
    end
    return row.pose
end

return Floor
