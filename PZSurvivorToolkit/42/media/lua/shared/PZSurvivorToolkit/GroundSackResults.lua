-- Stock ISShovelGround replaces an empty sack. Its local AddItem result is
-- reported by the native source patch after payment; a partial sack keeps its ID.
PZSurvivorToolkit = PZSurvivorToolkit or {}
local Results = {}
PZSurvivorToolkit.GroundSackResults = Results
-- One native body executes per local player. Later queued selections acquire
-- their slot only when dispatched. A cancelled body cannot grow this registry.
local active = setmetatable({}, {__mode='v'})
local observation = {}
local kinds = {['Base.Dirtbag']=true, ['Base.Gravelbag']=true, ['Base.Sandbag']=true}
local module = 'PZSurvivorToolkitGround'

function Results.watch(body)
    local slot = body.character:getPlayerNum()
    active[slot] = nil
    if not body.toolkitGroundResults or not kinds[body.newBag] or not body.emptyBag:hasTag(ItemTag.HOLD_DIRT) then return end
    local square = body.sandTile:getSquare()
    local ticket = {}
    ticket[observation] = {body=body, token=body.toolkitQueueOperation, actor=body.character, input=body.emptyBag:getID(), kind=body.newBag,
        x=square:getX(), y=square:getY(), z=square:getZ()}
    active[slot] = ticket[observation]
    return ticket
end

local function record(receipt, args)
    if type(args.output) ~= 'number' or args.output == -1 or args.output == receipt.input then return end
    if receipt.id and receipt.id ~= args.output then receipt.closed = true end
    receipt.id = args.output
end

function Results.created(body, item)
    if not kinds[body.newBag] or not item or item:getFullType() ~= body.newBag then return end
    local actor, input = body.character, body.emptyBag:getID()
    local server = isServer()
    local receipt
    if not server then
        receipt = active[actor:getPlayerNum()]
        if isClient() or not receipt or receipt.body ~= body then return end
    end
    local root = actor:getInventory()
    if root:getItemById(input) or root:getItemById(item:getID()) ~= item or item:getContainer() ~= root then return end
    if server then
        local square = body.sandTile:getSquare()
        sendServerCommand(actor, module, 'Filled', {actor=actor:getOnlineID(), input=input, output=item:getID(),
            kind=body.newBag, x=square:getX(), y=square:getY(), z=square:getZ()})
    else
        record(receipt, {output=item:getID()})
    end
end

if Events and Events.OnServerCommand then
    Events.OnServerCommand.Add(function(name, command, args)
        if name ~= module or command ~= 'Filled' or type(args) ~= 'table' or not isClient() then return end
        for _, receipt in pairs(active) do
            if not receipt.closed and receipt.actor:getOnlineID() == args.actor and receipt.input == args.input
                and receipt.kind == args.kind and receipt.x == args.x and receipt.y == args.y and receipt.z == args.z then
                record(receipt, args)
            end
        end
    end)
end

function Results.output(ticket)
    local receipt = ticket and ticket[observation]
    if not receipt or receipt.closed or not receipt.id then return end
    local root = receipt.actor:getInventory()
    if root:getItemById(receipt.input) then return end
    local item = root:getItemById(receipt.id)
    if item and item:getContainer() == root and item:getFullType() == receipt.kind then
        receipt.delivered = true
        return item
    end
end

-- Called only after authoritative completion; packet and inventory replication
-- can arrive independently. Missing evidence releases the rest of the queue.
function Results.pending(ticket)
    local receipt = ticket and ticket[observation]
    if not receipt or receipt.closed or receipt.delivered or not isClient() or Results.output(ticket) then return false end
    local now = getTimestampMs()
    receipt.deadline = receipt.deadline or now + 5000
    if now < receipt.deadline then return true end
    receipt.closed = true
    return false
end

function Results.inputMatches(ticket, actor, input, token)
    local receipt = ticket and ticket[observation]
    return receipt and not receipt.closed and not receipt.claimed and receipt.actor == actor and receipt.input == input
        and token ~= nil and receipt.token == token and receipt.body.toolkitQueueOperation == token
end

function Results.claim(ticket)
    local receipt = ticket and ticket[observation]
    if not receipt or receipt.closed or receipt.claimed then return false end
    receipt.claimed = true
    return true
end

return Results
