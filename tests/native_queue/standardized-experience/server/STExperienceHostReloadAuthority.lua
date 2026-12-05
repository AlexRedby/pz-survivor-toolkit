-- Authority helper only: the Host driver owns RPC dispatch and retry deadlines.
local M={}
local kinds={'gun','magazine','insert','gun','magazine','insert'}
local function xp(player)return player:getXp():getXP(Perks.Reloading)end
local function same(a,b)return math.abs(a-b)<.001 end
local function active(player,args,state)
    local s=assert(state.reload,'missing authority reload seed')
    assert(s.player==player and args.phase==s.phase and args.attempt==s.attempt,'reload authority identity differs')
    return s
end
local function count(player,fullType)return player:getInventory():getNumberOfItem(fullType,false,true)end
function M.seed(player,args,state)
    assert(isServer()and not state.reload,'duplicate/non-authority reload seed')
    local phase,attempt=args.phase,args.attempt
    assert(type(phase)=='number'and phase%1==0 and kinds[phase],'invalid reload phase')
    local kind=kinds[phase]
    assert(type(attempt)=='number'and attempt%1==0 and attempt>=1 and attempt<=(kind=='insert'and 12 or 6),'invalid reload attempt')
    local previous=state.reloadPrevious
    assert((not previous and phase==1 and attempt==1)or(previous and
        ((phase==previous.phase and attempt==previous.attempt+1)or(phase==previous.phase+1 and attempt==1))),
        'reload phases were skipped or repeated')
    local inventory=player:getInventory()
    local level=phase<=3 and 0 or 6
    local experience=player:getXp()
    assert(experience:getPerkBoost(Perks.Reloading)==0 and experience:getMultiplier(Perks.Reloading)<=1,
        'reload ceiling requires fresh unboosted Host actor')
    experience:setXPToLevel(Perks.Reloading,level);player:setPerkLevelDebug(Perks.Reloading,level)
    stexFixtureSyncHostXP(player)
    local s={player=player,phase=phase,attempt=attempt,kind=kind,level=level,items={},ammo={},baseline=xp(player)}
    state.reload=s
    local function add(fullType)
        local item=assert(inventory:AddItem(fullType),'authority reload fixture item creation failed')
        s.items[#s.items+1]=item;return item
    end
    s.target=add(kind=='magazine'and'Base.9mmClip'or kind=='insert'and'Base.Pistol'or'Base.Shotgun')
    s.target:setCurrentAmmoCount(0)
    if kind~='magazine'then
        s.target:setRoundChambered(true);s.target:setSpentRoundChambered(false)
        s.target:setSpentRoundCount(0);s.target:setContainsClip(false);s.target:setJammed(false)
    end
    s.count=math.min(level==0 and 5 or 20,s.target:getMaxAmmo())
    if kind=='insert'then
        s.clip=add('Base.9mmClip');s.clip:setCurrentAmmoCount(5);s.count=5
        assert(s.target:getMagazineType()==s.clip:getFullType(),'native insertion magazine type differs')
    else
        s.ammoType=s.target:getAmmoType():getItemKey()
        assert(count(player,s.ammoType)==0,'foreign loose rounds would hide reload consumption')
        for index=1,s.count do s.ammo[#s.ammo+1]=add(s.ammoType)end
    end
    local ids,ammoIds={},{}
    for _,item in ipairs(s.items)do ids[#ids+1]=item:getID();sendAddItemToContainer(inventory,item)end
    for _,item in ipairs(s.ammo)do ammoIds[#ammoIds+1]=item:getID()end
    s.ids=ids
    return {phase=phase,attempt=attempt,kind=kind,level=level,count=s.count,baseline=s.baseline,
        targetId=s.target:getID(),clipId=s.clip and s.clip:getID()or false,ids=ids,ammoIds=ammoIds,
        ammoType=s.ammoType or false}
end
function M.inspect(player,args,state)
    local s=active(player,args,state)
    if s.receipt then return s.receipt end
    local inventory=player:getInventory()
    assert(inventory:getItemById(s.target:getID())==s.target,'authority reload target missing/replaced')
    local rounds=s.target:getCurrentAmmoCount()
    if rounds~=s.count then return end
    local clipAbsent=not s.clip or not inventory:containsID(s.clip:getID())
    local containsClip=s.kind=='insert'and s.target:isContainsClip()or false
    if not clipAbsent or(s.kind=='insert'and not containsClip)then return end
    local looseRemaining=0
    if s.ammoType then
        looseRemaining=count(player,s.ammoType)
        if looseRemaining~=0 then return end
        for _,item in ipairs(s.ammo)do assert(not inventory:containsID(item:getID()),'authority loaded ammo identity remains')end
    end
    assert(player:getPerkLevel(Perks.Reloading)==s.level,'authority reload level changed unexpectedly')
    local current=xp(player);local reward=current-s.baseline
    local maximum=s.level==0 and(s.kind=='insert'and 1 or rounds)or(s.kind=='insert'and .25 or rounds*.25)
    assert(reward>=0 and reward<=maximum+.001,'authority reload replacement reward exceeds default ceiling')
    if s.level==0 and s.kind=='gun'then assert(same(reward,maximum),'authority low-level gun default reward differs')end
    if s.kind=='insert'then assert(same(reward,0)or same(reward,maximum),'authority insertion reward differs')end
    assert(args.rounds==rounds,'Host reload client and authority ammo differ')
    if s.kind~='magazine'then
        assert(player:getPrimaryHandItem()==s.target,'authority firearm was not natively equipped')
        assert(s.target:isRoundChambered(),'reload fixture unexpectedly racked/removed chambered round')
    end
    local row={actor=player:getUsername(),id=player:getOnlineID(),case='reload',phase=s.phase,attempt=s.attempt,
        kind=s.kind,level=s.level,targetId=s.target:getID(),clipId=s.clip and s.clip:getID()or false,
        rounds=rounds,reward=reward,maximum=maximum,baseline=s.baseline,xp=current,
        looseRemaining=looseRemaining,consumed=#s.ammo,containsClip=containsClip,clipAbsent=clipAbsent,
        chambered=s.kind~='magazine'and s.target:isRoundChambered()or false}
    s.receipt=row
    print('[STEX_TEST] RELOAD_AUTHORITY '..require('QueueHealthEvents').encode(row))
    return row
end
function M.cleanup(player,args,state)
    local s=active(player,args,state)
    assert(s.receipt,'reload cleanup before authority inspection')
    local inventory=player:getInventory()
    for _,item in ipairs(s.items)do
        local found=inventory:getItemById(item:getID())
        assert(not found or found==item,'reload cleanup identity replaced')
        if found then
            player:removeFromHands(item);inventory:Remove(item);sendRemoveItemFromContainer(inventory,item)
        end
    end
    sendEquip(player)
    for _,id in ipairs(s.ids)do assert(not inventory:containsID(id),'authority reload cleanup item remains')end
    state.reloadPrevious={phase=s.phase,attempt=s.attempt};state.reload=nil
    return {phase=s.phase,attempt=s.attempt,ids=s.ids,cleanup=true}
end
return M
