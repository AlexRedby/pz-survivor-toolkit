-- Exercise the two native event handlers with distinct client and server objects.
local file = ProjectRoot..'/PZSurvivorToolkit/42/media/lua/shared/PZSurvivorToolkit/CarriedAnimalJoin.lua'
local function constant(value) return function() return value end end
local function actor(online)
    local animal = {getAnimalID=constant(31), getAnimalType=constant('hen'), getOnlineID=constant(online),
        isDead=constant(false), isExistInTheWorld=constant(false), getVehicle=constant(nil)}
    local root = {}
    local item = {getID=constant(71), getContainer=constant(root), getAnimal=constant(animal)}
    root.getItemWithID = function(_, id) if id==71 then return item end end
    return {getPlayerNum=constant(0), isLocalPlayer=constant(true), getInventory=constant(root), getPrimaryHandItem=constant(item), getSecondaryHandItem=constant(item),
        isDead=constant(false), getOnlineID=constant(5)}, item, animal
end

local function run(change)
    local player, item, animal = actor(12)
    local owner, _, live = actor(93)
    local now, calls, requests, replies = 100, 0, 0, 0
    local function loadSide(server)
        local env = setmetatable({Events={}, isServer=constant(server), isClient=constant(not server),
            instanceof=function(obj,kind)
                return obj and (kind=='AnimalInventoryItem' and obj.getAnimal~=nil or kind=='IsoAnimal' and obj.getAnimalID~=nil)
            end,
            getPlayerByOnlineID=function(id) if id==5 then return owner end end,
            getAnimal=function(id) if server and id==93 then return live end end,
            getMaxActivePlayers=constant(1), getSpecificPlayer=constant(player),
            getTimestampMs=function() return now end}, {__index=_G})
        for _, name in ipairs({'OnClientCommand','OnServerCommand','OnGameStart','OnMainMenuEnter'}) do
            env.Events[name] = {Add=function(handler) env[name]=handler end}
        end
        env.Events.OnTick = {Add=function(handler) env.poll=handler end,
            Remove=function(handler) assert(env.poll==handler);env.poll=nil end}
        env.require = function(name)
            assert(name=='PZSurvivorToolkit/CarriedAnimal')
            return setfenv(assert(loadfile(ProjectRoot..'/PZSurvivorToolkit/42/media/lua/shared/'..name..'.lua')),env)()
        end
        setfenv(assert(loadfile(file)),env)()
        return env
    end
    local server, client = loadSide(true), loadSide(false)
    local response
    client.toolkitRestoreCarriedAnimal = function(p, h, a, old, id)
        assert(p==player and h==item and a==animal and old==12 and id==93)
        calls=calls+1
        return true
    end
    client.sendClientCommand = function(p, module, command, args)
        requests=requests+1
        assert(p==player and not args.online)
        if change=='wrongKind' then args.kind='cow' end
        if change=='serverRegistry' then server.getAnimal=constant({}) end
        server.OnClientCommand(module,command,owner,args)
    end
    server.sendServerCommand = function(p, module, command, args)
        assert(p==owner and args.online==93)
        replies=replies+1
        response=function() client.OnServerCommand(module,command,args) end
    end
    if change=='alreadyRegistered' then client.getAnimal=constant(animal) end
    if change=='noPatch' then client.toolkitRestoreCarriedAnimal=nil end
    client.getPlayerByOnlineID=constant(nil)
    client.OnGameStart()
    assert(requests==0)
    now=20000 -- Loading or pausing before the first gameplay tick is not a stale reply.
    if change=='alreadyRegistered' or change=='noPatch' then assert(requests==0);return end
    client.poll()
    assert(requests==0, 'request sent before owner registration')
    client.getPlayerByOnlineID=constant(player)
    client.poll()
    client.poll()
    assert(requests==1)
    if change=='wrongKind' or change=='serverRegistry' then assert(replies==0);return end
    assert(replies==1)
    if change=='otherHand' then player.getSecondaryHandItem=constant(nil) end
    if change=='replacement' then client.getSpecificPlayer=constant((actor(12))) end
    if change=='late' then now=40000 end
    if change=='disconnect' then client.OnMainMenuEnter() end
    response()
    response()
    if client.poll then client.poll() end
    assert(not client.poll and calls==(change=='restored' and 1 or 0), change)
end
for _, change in ipairs({'restored','alreadyRegistered','noPatch','wrongKind','serverRegistry',
    'otherHand','replacement','late','disconnect'}) do run(change) end
print('Carried animal join command checks passed.')
