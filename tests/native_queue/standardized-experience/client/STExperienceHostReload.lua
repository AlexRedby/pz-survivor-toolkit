require 'TimedActions/ISEquipWeaponAction'
require 'TimedActions/ISReloadWeaponAction'
require 'TimedActions/ISLoadBulletsInMagazine'
require 'TimedActions/ISInsertMagazine'
local M={}
local function now()return getTimestampMs()end
local function xp(s)return s.player:getXp():getXP(Perks.Reloading)end
local function same(a,b)return math.abs(a-b)<.001 end
local function idle(s)return #ISTimedActionQueue.getTimedActionQueue(s.player).queue==0 end
local function request(s,command,args,stage)
    s.token=s.host.request(command,args);s.stage=stage;s.since=now()
end
local function seed(s)
    request(s,'ReloadSeed',{phase=s.phase,attempt=s.attempt},'seed')
end
function M.begin(player,host)
    assert(isClient()and idle({player=player}),'Host reload requires idle joining actor')
    local s={player=player,host=host,phase=1,attempt=1,actions={},receipts={}}
    seed(s);return s
end
local function aggregate(s,row)
    local action=s.action
    if not action then
        action={kind=row.kind,level=row.level,magazine=row.kind=='magazine',rounds=0,reward=0,maximum=0,
            attempts=0,authority={}}
        if row.kind=='insert'then action.rewards={}end
        s.action=action
    end
    action.attempts=action.attempts+1;action.reward=action.reward+row.reward;action.maximum=action.maximum+row.maximum
    -- Insertion keeps one magazine's physical count for SP receipt compatibility.
    action.rounds=row.kind=='insert'and row.rounds or action.rounds+row.rounds
    if action.rewards then action.rewards[#action.rewards+1]=row.reward end
    action.authority[#action.authority+1]=row;s.receipts[#s.receipts+1]=row
end
function M.update(s)
    assert(now()-s.since<(s.stage=='action'and 120000 or 30000),'Host reload '..s.stage..' deadline')
    local inventory=s.player:getInventory()
    if s.stage=='seed'then
        local row=s.host.poll(s.token)
        if not row then return end
        assert(row.phase==s.phase and row.attempt==s.attempt,'Host reload seed identity differs')
        s.seed=row;s.stage='replica';s.since=now()
    elseif s.stage=='replica'then
        local row=s.seed
        if s.player:getPerkLevel(Perks.Reloading)~=row.level or not same(xp(s),row.baseline)then return end
        for _,id in ipairs(row.ids)do if not inventory:containsID(id)then return end end
        local target=assert(inventory:getItemById(row.targetId))
        assert(target:getCurrentAmmoCount()==0,'Host seeded reload target is not empty')
        assert(s.player:getXp():getPerkBoost(Perks.Reloading)==0 and s.player:getXp():getMultiplier(Perks.Reloading)<=1,
            'Host reload replica is boosted')
        s.target=target;s.baseline=xp(s)
        local action
        if row.kind=='insert'then
            s.clip=assert(inventory:getItemById(row.clipId))
            assert(s.clip:getCurrentAmmoCount()==row.count and not target:isContainsClip(),'Host seeded insertion state differs')
            action=ISInsertMagazine:new(s.player,target,s.clip)
        elseif row.kind=='magazine'then action=ISLoadBulletsInMagazine:new(s.player,target,row.count)
        else action=ISReloadWeaponAction:new(s.player,target)end
        assert(action.maxTime==-1,'native reload duration changed')
        if row.kind~='magazine'then
            assert(target:isRoundChambered(),'Host seeded gun chamber state differs')
            ISTimedActionQueue.add(ISEquipWeaponAction:new(s.player,target,50,true,true))
        end
        ISTimedActionQueue.add(action);s.stage='action';s.since=now()
        print('[STEX_TEST] RELOAD_BEGIN phase='..s.phase..' attempt='..s.attempt..' level='..row.level..' rounds='..row.count)
    elseif s.stage=='action'then
        if not idle(s)then return end
        local row=s.seed;local rounds=s.target:getCurrentAmmoCount()
        -- Native queue completion and inventory/XP packets may be adjacent frames.
        if rounds~=row.count then return end
        if row.kind=='insert'then
            if not s.target:isContainsClip()or inventory:containsID(row.clipId)then return end
        else
            for _,id in ipairs(row.ammoIds)do if inventory:containsID(id)then return end end
            assert(inventory:getNumberOfItem(row.ammoType,false,true)==0,'Host reload loose rounds remain')
        end
        if row.kind~='magazine'then assert(s.target:isRoundChambered(),'Host reload chamber state changed')end
        local current=xp(s);local reward=current-s.baseline
        -- Request independent counters after the physical replication settles.
        -- An XP packet may follow the ammo packet; compare the retained receipt
        -- only once the replica catches up, without replacing native grants.
        request(s,'ReloadInspect',{phase=s.phase,attempt=s.attempt,rounds=rounds,xp=current,reward=reward},'inspect')
    elseif s.stage=='inspect'then
        local row=s.host.poll(s.token)
        if not row then return end
        assert(row.phase==s.phase and row.attempt==s.attempt and row.actor==s.player:getUsername()
            and row.id==s.player:getOnlineID(),'Host reload authority actor differs')
        assert(row.rounds==s.target:getCurrentAmmoCount(),'Host reload authority ammo receipt differs from replica')
        if not same(row.xp,xp(s))then return end
        assert(same(row.reward,xp(s)-s.baseline),'Host reload authority XP receipt differs from replica')
        aggregate(s,row)
        request(s,'ReloadCleanup',{phase=s.phase,attempt=s.attempt},'cleanup')
    elseif s.stage=='cleanup'then
        local row=s.host.poll(s.token)
        if not row then return end
        assert(row.cleanup and row.phase==s.phase and row.attempt==s.attempt,'Host reload cleanup receipt differs')
        for _,id in ipairs(row.ids)do if inventory:containsID(id)then return end end
        local action=s.action
        local retry=action.kind=='insert'and s.attempt<12
            or(action.kind~='insert'and action.reward<.001 and s.attempt<6)
        if retry then s.attempt=s.attempt+1;seed(s);return end
        assert(action.reward>0,'no positive native reload reward in bounded attempts')
        s.actions[#s.actions+1]=action;s.action=nil
        if s.phase<6 then s.phase=s.phase+1;s.attempt=1;seed(s);return end
        s.stage='done'
        return {actions=s.actions,authority=true,receipts=s.receipts,cleanup=true,
            randomness='fixture leaves native RNG unchanged'}
    elseif s.stage=='done'then error('Host reload updated after completion')end
end
return M
