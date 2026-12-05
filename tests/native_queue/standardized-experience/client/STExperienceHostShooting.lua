require 'TimedActions/ISEquipWeaponAction'
local M={}
local Locomotion=require('STExperienceLocomotion')
local Scene=require('STExperienceScene')
local encode=require('QueueHealthEvents').encode
local function xp(player)return player:getXp():getXP(Perks.Aiming)end
local function ammo(gun)return gun:getCurrentAmmoCount()+(gun:isRoundChambered()and 1 or 0)end

local function start(s,phase)
    s.phase,s.state,s.attempts=phase,'target',0
    s.since=getTimestampMs()
    stexFixtureInput(0,0,false)
    s.scene=Scene.verify(s.host)
    local square=Locomotion.targetSquare(s.player:getSquare(),4)
    s.target=s.host.targetBegin('shoot',square,{phase=phase})
end

function M.begin(player,host)
    assert(not player:isUnlimitedAmmo(),'native Host shooting requires finite ammo')
    assert(player:getXp():getPerkBoost(Perks.Aiming)==0 and player:getXp():getMultiplier(Perks.Aiming)<=1,
        'exact Host Aiming reward requires a fresh unboosted actor')
    local s={player=player,host=host,rows={},ui={}}
    for _,page in ipairs({getPlayerInventory(player:getPlayerNum()),getPlayerLoot(player:getPlayerNum())})do
        s.ui[#s.ui+1]={page=page,visible=page:getIsVisible()}
        if page:getIsVisible()then page:close()end
    end
    s.staging=Locomotion.stage(player,host)
    return s
end

function M.cancel(s)
    stexFixtureInput(-1,0,false)
    s.player:setAttackTargetSquare(nil)
    for _,entry in ipairs(s.ui)do entry.page:setVisible(entry.visible)end
end

function M.update(s)
    local time,p=getTimestampMs(),s.player
    if s.staging then
        if not Locomotion.stageUpdate(s.staging)then return end
        s.placement=s.staging.scene.placement;s.staging=nil;start(s,1);return
    end
    assert(time-s.since<120000,'native Host shooting deadline '..s.state..' phase '..s.phase)
    if s.state=='target'then
        s.zombie=s.host.targetPoll(s.target)
        if not s.zombie or not s.zombie:getSquare()then return end
        local seed=s.target.receipt
        s.gun=p:getInventory():getItemById(seed.gunId)
        if not s.gun or p:getPerkLevel(Perks.Aiming)~=seed.level or math.abs(xp(p)-seed.baseline)>.001 then return end
        assert(s.gun:getMaxRange(p)<20,'firearm range exceeds the isolated Host lane')
        assert(ammo(s.gun)>0,'seeded native Host firearm lacks finite ammo')
        ISTimedActionQueue.add(ISEquipWeaponAction:new(p,s.gun,50,true,false))
        s.state='equip'
        return
    end
    if s.state=='cleanup'then
        if not s.host.targetRemoved(s.target)or p:getInventory():getItemById(s.gun:getID())
            or p:getStats():getNumVisibleZombies()>0 then return end
        if s.phase==1 then start(s,2);return end
        M.cancel(s)
        s.scene.placement=s.placement
        return {actions=s.rows,projectile=true,finiteAmmo=true,cleanup=true,scene=s.scene,authority=true}
    end
    assert(not s.zombie:isDead(),'prepared Host target unexpectedly died')
    Scene.owned(s.zombie)
    if s.state=='equip'then
        if p:getPrimaryHandItem()~=s.gun or #ISTimedActionQueue.getTimedActionQueue(p).queue>0 then return end
        p:setAttackTargetSquare(s.zombie:getSquare())
        stexFixtureInput(0,0,true)
        stexFixtureAim(s.zombie:getX(),s.zombie:getY(),s.zombie:getZ()+.5)
        s.last=time;s.state='ready'
    elseif s.state=='ready'then
        if time-s.last<2200 or not p:isAiming()or not p:isAimControlActive()then return end
        assert(ammo(s.gun)>0,'prepared Host firearm ran out of ammo')
        s.before={ammo=ammo(s.gun),health=s.zombie:getHealth(),xp=xp(p)}
        s.attempts=s.attempts+1;s.last=time;s.state='shot'
        p:DoAttack(1)
    elseif s.state=='shot'then
        if time-s.last<2600 or p:isAttackStarted()then return end
        local spent=s.before.ammo-ammo(s.gun)
        local damage=s.before.health-s.zombie:getHealth()
        local reward=xp(p)-s.before.xp
        print('[STEX_TEST] SHOOT_ATTEMPT '..encode({phase=s.phase,attempt=s.attempts,spent=spent,damage=damage,reward=reward}))
        assert(spent==0 or spent==1,'native Host firearm ammo consumption differs')
        if reward>0 or damage>0 then
            if math.abs(reward-3)>.001 then return end
            assert(spent==1,'native Host reward arrived without a spent round')
            -- Stop aiming, but keep the observation scope bound while waiting for the server hit.
            stexFixtureInput(0,0,false);p:setAttackTargetSquare(nil)
            s.spent,s.reward=spent,reward
            s.observe=s.host.request('ShootObserve',{targetToken=s.target.start,reward=reward})
            s.state='authority'
        else
            assert(s.attempts<10,'native Host aim/shoot did not hit the prepared target')
            s.last=time;s.state='ready'
        end
    elseif s.state=='authority'then
        local receipt=s.host.poll(s.observe)
        if not receipt then return end
        assert(receipt.targetId==s.zombie:getOnlineID()and receipt.damage>0 and receipt.nativeHitEvent,
            'Host server hit lacks the exact native target')
        s.rows[#s.rows+1]={level=receipt.level,attempts=s.attempts,spent=s.spent,damage=receipt.damage,reward=s.reward,
            targetType='IsoZombie',nativeHitEvent=true,targetId=receipt.targetId,authority=receipt,
            producer='IsoPlayer.DoAttack; native combat/animation/projectile hit'}
        stexFixtureInput(-1,0,false)
        s.host.targetRemove(s.target);s.state='cleanup'
    end
end
return M
