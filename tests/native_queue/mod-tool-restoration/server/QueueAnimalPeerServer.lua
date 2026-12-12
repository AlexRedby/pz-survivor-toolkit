if not isServer() or require('QueueTestSelection').cases[1]~='animal-care-peers' then return end
-- One authoritative ewe, one active shear and a second player's approach.
local P=require 'QueueEnergyPlacement'
local F=require 'QueueAnimalRestoration'
local J=require 'QueueHealthEvents'
local module='AnimalCarePeers'
local players,placed,ready={},{},{}
local targets,ids,animal,food,initialWool,initialFood
local heldDuringPeer
local phase='join'
local function send(role,command,args)
    sendServerCommand(players[role],module,command,args or {})
end
local function fail(reason)
    phase='failed'
    print('[QUEUE_TEST] FAIL mod-tool-restoration peers '..tostring(reason))
end
local function equip(player,kind)
    local inventory=player:getInventory()
    local item=inventory:AddItem(kind)
    player:setPrimaryHandItem(item)
    sendAddItemToContainer(inventory,item)
    sendEquip(player)
    return item
end
local function prepare()
    ids={case='animal-shear-stop',placement=targets.client1}
    F.seedTarget(players.client1,ids)
    animal=assert(F.target(ids))
    food=equip(players.client2,'Base.Carrots')
    local shears=equip(players.client1,'Base.SheepShears')
    ids.shearId,ids.foodId=shears:getID(),food:getID()
    ids.owner,ids.peer=players.client1:getOnlineID(),players.client2:getOnlineID()
    assert(ids.owner~=ids.peer and ids.owner>=0 and ids.peer>=0)
    phase='ready'
    send('client1','Prepared',ids)
    send('client2','Prepared',ids)
end
local function receive(role,player,command,args)
    if command=='Join' then
        assert(phase=='join' and not players[role])
        players[role]=player
        if role=='client1' then
            local at=P.target(args.origin)
            targets={client1=at,client2={x=at.x-1,y=at.y+1,z=at.z}}
        end
        if players.client1 and players.client2 then
            phase='placing'
            for name in pairs(players)do send(name,'Place',targets[name]) end
        end
        return
    end
    assert(players[role]==player)
    if command=='Placed' then
        assert(phase=='placing' and not placed[role] and args.centered and args.teleports==1 and args.centers==1)
        placed[role]=P.observeCentered(player,targets[role])
        return
    end
    assert(ids and args.targetId==ids.targetId and F.target(ids)==animal)
    if command=='Ready' then
        assert(phase=='ready' and not ready[role])
        ready[role]=true
        if ready.client1 and ready.client2 then
            -- End the fixture's hold. Only native actions write it from here.
            animal:getBehavior():setBlockMovement(false)
            assert(not F.blocked(animal))
            phase='shear'
            send('client1','Shear')
        end
    elseif command=='Started' then
        assert(phase=='shear' and role=='client1' and F.blocked(animal),'missing authoritative shear hold')
        phase='approach'
        send('client2','Approach')
    elseif command=='Interrupted' then
        heldDuringPeer=F.blocked(animal)
        assert(phase=='approach' and role=='client2' and heldDuringPeer,'peer disturbed active shear')
        phase='stop'
        send('client1','Stop')
    elseif command=='Stopped' then
        assert(phase=='stop' and role=='client1')
        phase='settling'
    elseif command=='Observed' then
        local released=not F.blocked(animal)
        assert(phase=='observe' and role=='client2' and released)
        assert(food:getContainer()==player:getInventory() and food:getHungerChange()==initialFood)
        local result={targetId=ids.targetId,owner=ids.owner,peer=ids.peer,heldDuringPeer=heldDuringPeer,released=released,
            foodId=ids.foodId,shearId=ids.shearId,woolBefore=initialWool,woolAfter=animal:getData():getWoolQuantity()}
        print('[MOD_TOOL_RESTORATION] PEER_AUTHORITY '..J.encode(result))
        phase='done'
        for name in pairs(players)do send(name,'Complete') end
    else error('invalid animal peer request') end
end
Events.OnClientCommand.Add(function(name,command,player,args)
    if name~=module or phase=='failed' then return end
    local role=player:getUsername()
    if role~='client1' and role~='client2' then fail('unexpected actor');return end
    local ok,reason=pcall(receive,role,player,command,args)
    if not ok then fail(reason) end
end)
Events.OnTick.Add(function()
    if phase~='placing' and phase~='settling' then return end
    local ok,reason=pcall(function()
        if phase=='placing' then
            for role,arrival in pairs(placed)do
                if arrival~=true and P.poll(arrival) then placed[role]=true end
            end
            if placed.client1==true and placed.client2==true then
                prepare()
                initialWool,initialFood=animal:getData():getWoolQuantity(),food:getHungerChange()
            end
        elseif not F.blocked(animal) then
            phase='observe'
            send('client2','Observe')
        end
    end)
    if not ok then fail(reason) end
end)
