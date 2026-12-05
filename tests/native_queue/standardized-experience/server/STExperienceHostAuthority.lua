local M={}
local selection=require('QueueTestSelection')
local encode=require('QueueHealthEvents').encode
local actors,pending={},{}
local tracked={fitness=Perks.Fitness,sprinting=Perks.Sprinting,nimble=Perks.Nimble,sneak=Perks.Sneak}
local phaseKeys={{fitness=true,sprinting=true},{nimble=true},{sneak=true}}
local commands={}
local included={}
for _,case in ipairs(selection.cases)do included[case]=true end
local extended=included.locomotion or included['aiming-shot']or included.reload

function M.walkFinished(player,ids)
    if not extended then return end
    local actor=player:getUsername()
    actors[actor]={player=player,phase=1,token=0,loadIds=ids}
end

function commands.JoinRewards(state)
    if not actors.client1 or not actors.client2 then return end
    if state.player:getUsername()=='client2'and not actors.client1.finished then return end
    assert(not state.running,'duplicate reward participation')
    local inventory=state.player:getInventory()
    for _,id in ipairs(state.loadIds)do
        local item=assert(inventory:getItemById(id),'walking load missing from Host authority')
        inventory:Remove(item);sendRemoveItemFromContainer(inventory,item)
    end
    state.loadIds=nil
    state.running=true
    return {ready=true}
end
function commands.FinishRewards(state)
    assert(not state.target and not state.xp and not state.reload,'reward fixture left owned state behind')
    assert(not included.locomotion or state.phase==4,'locomotion phases missing')
    assert(not included['aiming-shot']or state.shotPhase==2,'Aiming phases missing')
    state.finished=true
    return {finished=true}
end

function commands.XPBaseline(state,args,request)
    assert(included.locomotion and args.case=='locomotion'and state.phase==args.phase
        and not state.xp,'unexpected locomotion baseline')
    local baseline={}
    for name,perk in pairs(tracked)do baseline[name]=state.player:getXp():getXP(perk)end
    state.xp={token=request.token,baseline=baseline,phase=args.phase}
    return {baseline=baseline}
end
function commands.XPFinish(state,args)
    local xp=assert(state.xp,'missing locomotion baseline')
    assert(args.baselineToken==xp.token,'foreign locomotion baseline')
    local evidence={}
    for name in pairs(phaseKeys[xp.phase])do
        local server=state.player:getXp():getXP(tracked[name])-xp.baseline[name]
        local client=assert(args.delta[name],'missing client locomotion XP')
        if math.abs(server-client)>.001 then return end
        evidence[name]=server
    end
    local row={actor=state.player:getUsername(),id=state.player:getOnlineID(),case='locomotion',phase=xp.phase,delta=evidence}
    state.phase=state.phase+1;state.xp=nil
    print('[STEX_TEST] REWARD_AUTHORITY '..encode(row))
    return row
end

local function equippedPistol(player,phase)
    local level=phase==1 and 4 or 6
    player:getXp():setXPToLevel(Perks.Aiming,level)
    player:setPerkLevelDebug(Perks.Aiming,level)
    stexFixtureSyncHostXP(player)
    local inventory=player:getInventory()
    local gun=assert(inventory:AddItem('Base.Pistol'),'native Host firearm seed absent')
    gun:setCurrentAmmoCount(gun:getMaxAmmo());gun:setRoundChambered(true);gun:setContainsClip(true)
    sendAddItemToContainer(inventory,gun)
    return gun,level,player:getXp():getXP(Perks.Aiming)
end

function commands.TargetStart(state,args,request)
    assert(not state.target,'overlapping Host target')
    local player=state.player
    local shoot=args.kind=='shoot'
    assert((shoot and included['aiming-shot']and (args.phase==1 or args.phase==2)
        and args.phase==(state.shotPhase or 0)+1)
        or (args.kind=='sneak'and included.locomotion and state.phase==3),'foreign Host target case')
    local square=assert(getCell():getGridSquare(args.x,args.y,args.z),'Host target square is unloaded')
    assert(args.z==player:getZ()and math.abs(args.x-player:getX())<=16 and math.abs(args.y-player:getY())<=16,
        'Host target outside the owned scene')
    local zombies=assert(addZombiesInOutfit(square:getX(),square:getY(),square:getZ(),1,'Generic01',50))
    assert(zombies:size()==1,'native Host target creation failed')
    local target=zombies:get(0)
    target:setUseless(true);target:setNoTeeth(true);target:setTarget(nil)
    -- Native zombie replication sends health as a signed short in thousandths.
    target:setHealth(20)
    local trackedTarget={token=request.token,zombie=target,targetId=target:getOnlineID(),phase=args.phase}
    assert(trackedTarget.targetId>=0,'server target lacks authoritative online identity')
    state.target=trackedTarget
    local receipt={targetId=trackedTarget.targetId}
    if shoot then
        local gun,level,baseline=equippedPistol(player,args.phase)
        trackedTarget.gun,trackedTarget.level,trackedTarget.baseline=gun,level,baseline
        receipt.gunId,receipt.level,receipt.baseline=gun:getID(),level,baseline
    end
    return receipt
end

function commands.ShootObserve(state,args)
    local target=assert(state.target,'no owned shot target')
    assert(target.gun and not target.recorded and args.targetToken==target.token,'foreign or repeated shot')
    local reward=state.player:getXp():getXP(Perks.Aiming)-target.baseline
    local hit=target.hit
    if not hit or math.abs(reward-args.reward)>.001 then return end
    assert(hit.damage>0 and hit.hits==1 and math.abs(reward-3)<.001,'native server Aiming grant differs')
    local row={actor=state.player:getUsername(),id=state.player:getOnlineID(),case='aiming-shot',
        phase=target.phase,level=target.level,targetId=target.targetId,reward=reward,
        nativeHitEvent=true,damage=hit.damage}
    target.recorded=true;state.shotPhase=target.phase
    print('[STEX_TEST] REWARD_AUTHORITY '..encode(row))
    return row
end

function commands.TargetRemove(state,args)
    local target=assert(state.target,'no owned target to remove')
    assert(target.token==args.targetToken,'foreign cleanup target')
    stexFixtureRemoveHostTarget(target.zombie)
    assert(not getCell():getZombieList():contains(target.zombie),'server target cleanup failed')
    if target.gun then
        local inventory=state.player:getInventory()
        local gun=inventory:getItemById(target.gun:getID())
        if gun then
            state.player:removeFromHands(gun)
            inventory:Remove(gun);sendRemoveItemFromContainer(inventory,gun)
        end
    end
    state.target=nil
    return {removed=true,targetId=target.targetId}
end

if included.reload then
    local reload=require('STExperienceHostReloadAuthority')
    commands.ReloadSeed=function(state,args)return reload.seed(state.player,args,state)end
    commands.ReloadInspect=function(state,args)return reload.inspect(state.player,args,state)end
    commands.ReloadCleanup=function(state,args)return reload.cleanup(state.player,args,state)end
end

local function reply(request,value,problem)
    sendServerCommand(request.player,'STExperienceRewards','Receipt',{token=request.token,value=value,error=problem})
end
local function settle(actor,request)
    local handler=commands[request.command]
    local state=actors[actor]
    local ok,row=pcall(function()
        assert(handler and state and state.player==request.player,'unexpected Host reward request')
        assert(request.command=='JoinRewards'or (state.running and not state.finished),'actor has no active reward turn')
        assert(request.command=='JoinRewards'or getTimestampMs()-request.sent<110000,'authority deadline '..request.command)
        return handler(state,request.args,request)
    end)
    if ok and not row then return end
    pending[actor]=nil
    if not ok then print('[QUEUE_TEST] FAIL standardized-experience authority '..tostring(row))end
    reply(request,ok and row or nil,not ok and tostring(row)or nil)
end

if extended then
    Events.OnWeaponHitXp.Add(function(player,weapon,object,damage,hits)
        local state=player and player.getUsername and actors[player:getUsername()]
        local target=state and state.target
        if target and target.zombie==object and target.gun and weapon and weapon:getID()==target.gun:getID()then
            target.hit={damage=damage,hits=hits}
        end
    end)
    Events.OnClientCommand.Add(function(module,command,player,args)
        if module~='STExperienceRewards'then return end
        local actor=player:getUsername()
        local state=actors[actor]
        if not state or pending[actor]or type(args.token)~='number'or args.token<=state.token then
            print('[QUEUE_TEST] FAIL standardized-experience invalid Host reward envelope')
            return
        end
        state.token=args.token
        local request={player=player,token=args.token,command=command,args=args.args,sent=getTimestampMs()}
        pending[actor]=request;settle(actor,request)
    end)
    Events.OnTick.Add(function()
        for actor,request in pairs(pending)do settle(actor,request)end
    end)
end
return M
