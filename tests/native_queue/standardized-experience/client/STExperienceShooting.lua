local M={}
local function ammo(gun)return gun:getCurrentAmmoCount()+(gun:isRoundChambered()and 1 or 0)end
local function phase(s,number)
    s.phase=number;s.attempts=0;s.since=getTimestampMs();s.last=s.since;s.pending=false
    local level=number==1 and 4 or 6
    s.player:getXp():setXPToLevel(Perks.Aiming,level);s.player:setPerkLevelDebug(Perks.Aiming,level)
    assert(s.player:getPerkLevel(Perks.Aiming)==level,'native Aiming threshold setup differs')
    s.gun=assert(s.player:getInventory():AddItem('Base.Pistol'))
    assert(s.gun:getMaxRange(s.player)<20,'firearm range exceeds the isolated scene envelope')
    s.gun:setCurrentAmmoCount(s.gun:getMaxAmmo());s.gun:setRoundChambered(true);s.gun:setContainsClip(true)
    s.player:setPrimaryHandItem(s.gun);s.player:setSecondaryHandItem(nil)
    stexFixtureInput(0,0,false)
    s.scene=require('STExperienceScene').verify()
    local square=require('STExperienceLocomotion').targetSquare(s.player:getSquare(),4)
    local zombies=assert(addZombiesInOutfit(square:getX(),square:getY(),square:getZ(),1,'Generic01',50))
    assert(zombies:size()==1,'native firearm target creation failed')
    s.zombie=zombies:get(0);s.zombie:setUseless(true);s.zombie:setNoTeeth(true);s.zombie:setTarget(nil);s.zombie:setHealth(100)
    require('STExperienceScene').owned(s.zombie)
    s.player:setAttackTargetSquare(s.zombie:getSquare())
    stexFixtureInput(0,0,true)
    stexFixtureAim(s.zombie:getX(),s.zombie:getY(),s.zombie:getZ()+.5)
    print('[STEX_TEST] SHOOT_BEGIN level='..level)
end
function M.begin(player)
    assert(not player:isUnlimitedAmmo(),'native shooting requires finite ammo')
    assert(type(stexFixtureInput)=='function','declared logical native input producer missing')
    assert(player:getXp():getPerkBoost(Perks.Aiming)==0 and player:getXp():getMultiplier(Perks.Aiming)<=1,
        'exact Aiming reward check requires the fresh unboosted actor')
    local s={player=player,rows={}}
    s.ui={}
    for _,page in ipairs({getPlayerInventory(player:getPlayerNum()),getPlayerLoot(player:getPlayerNum())})do
        s.ui[#s.ui+1]={page=page,visible=page:getIsVisible()}
        if page:getIsVisible()then page:close()end
    end
    s.observer=function(owner,weapon,object,damage,hits)
        if owner==s.player and weapon==s.gun and object==s.zombie then
            s.hit={hits=hits,damage=damage,at=getTimestampMs()}
        end
    end
    Events.OnWeaponHitXp.Add(s.observer)
    s.staging=require('STExperienceLocomotion').stage(player);return s
end
local function cleanup(s)
    stexFixtureInput(-1,0,false)
    s.player:setAttackTargetSquare(nil)
    s.player:setPrimaryHandItem(nil);s.player:setSecondaryHandItem(nil)
    s.zombie:removeFromWorld();s.zombie:removeFromSquare()
    assert(not getCell():getZombieList():contains(s.zombie),'native firearm target cleanup failed')
end
function M.update(s)
    local time=getTimestampMs();local p=s.player
    if s.staging then
        if not require('STExperienceLocomotion').stageUpdate(s.staging)then return end
        s.placement=s.staging.scene.placement;s.staging=nil;phase(s,1);return
    end
    if s.between then
        assert(time-s.between<5000,'native perception did not clear the removed owned target')
        if p:getStats():getNumVisibleZombies()>0 then return end
        s.between=nil;phase(s,2);return
    end
    assert(time-s.since<60000,'native firing/hit deadline phase='..s.phase..' attempts='..s.attempts
        ..' ammo='..ammo(s.gun)..' health='..s.zombie:getHealth()..' attacking='..tostring(p:isAttackStarted())
        ..' aiming='..tostring(p:isAiming())..' aimControl='..tostring(p:isAimControlActive()))
    assert(not s.zombie:isDead(),'prepared target unexpectedly died')
    require('STExperienceScene').owned(s.zombie)
    assert(stexFixtureInputActive(),'owned logical aim input lost')
    if s.pending then
        if time-s.last<2400 or p:isAttackStarted()then return end
        local spent=s.before.ammo-ammo(s.gun)
        local damage=s.before.health-s.zombie:getHealth()
        local reward=p:getXp():getXP(Perks.Aiming)-s.before.xp
        print('[STEX_TEST] SHOOT_ATTEMPT '..require('QueueHealthEvents').encode({phase=s.phase,attempt=s.attempts,
            spent=spent,damage=damage,reward=reward}))
        assert(spent==0 or spent==1,'native firearm ammo consumption differs')
        if damage>0 then
            assert(spent==1 and math.abs(reward-3)<.001 and s.hit and s.hit.at>=s.last
                and s.hit.hits==1,'native target hit/ammo/default XP disagree')
            s.rows[#s.rows+1]={level=s.phase==1 and 4 or 6,attempts=s.attempts,spent=spent,damage=damage,reward=reward,
                targetType='IsoZombie',nativeHitEvent=true,producer='IsoPlayer.DoAttack; native combat/animation/projectile hit'}
            cleanup(s)
            if s.phase==1 then s.between=time
            else
                Events.OnWeaponHitXp.Remove(s.observer)
                for _,entry in ipairs(s.ui)do entry.page:setVisible(entry.visible)end
                s.scene.placement=s.placement
                return{actions=s.rows,projectile=true,finiteAmmo=true,cleanup=true,scene=s.scene}
            end
            return
        end
        assert(reward==0,'native reward arrived without damage to the owned target')
        assert(s.attempts<10,'native aim/shoot did not hit the prepared target')
        s.pending=false;s.last=time
    elseif time-s.last>=2200 then
        if not p:isAiming()or not p:isAimControlActive()then return end
        assert(ammo(s.gun)>0,'prepared firearm ran out of ammo')
        s.before={ammo=ammo(s.gun),health=s.zombie:getHealth(),xp=p:getXp():getXP(Perks.Aiming)}
        s.hit=nil
        s.attempts=s.attempts+1;s.pending=true;s.last=time
        p:DoAttack(1)
    end
end
return M
