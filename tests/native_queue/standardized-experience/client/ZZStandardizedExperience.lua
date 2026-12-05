local selection=require('QueueTestSelection')
if selection.kind~='sp' then return end
require 'TimedActions/WalkToTimedAction'
require 'TimedActions/ISReloadWeaponAction'
require 'TimedActions/ISLoadBulletsInMagazine'
require 'TimedActions/ISInsertMagazine'

local started, done, state = false, false, 'setup'
local player, since, previous, origin, destination, initial, target, phase
local distance, movingMs, legs = 0, 0, 0
local rows, insertRewards = {}, {}
local insertAttempts = 12
local loads={}
local locomotion
local shooting
local selected={};for _,case in ipairs(selection.cases)do selected[case]=true end
local function now() return getTimestampMs() end
local function xp(perk) return player:getXp():getXP(perk) end
local function idle() return #ISTimedActionQueue.getTimedActionQueue(player).queue == 0 end
local function log(case, data)
    data.passed = true
    print('[STEX_TEST] RESULT '..case..' '..require('QueueHealthEvents').encode(data))
end
local function snapshot() return {strength=xp(Perks.Strength),lightfoot=xp(Perks.Lightfoot)} end
local function delta(a,b) return {strength=b.strength-a.strength,lightfoot=b.lightfoot-a.lightfoot} end
local function goal()
    return require('STExperienceWalk').destination(origin)
end
local function walk()
    local action=ISWalkToTimedAction:new(player,legs%2==0 and destination or origin)
    assert(action.maxTime==-1,'native path duration changed')
    ISTimedActionQueue.add(action)
    legs=legs+1
end
local function beginReload(number)
    phase=number
    local level=number<=3 and 0 or 6
    player:getXp():setXPToLevel(Perks.Reloading,level)
    player:setPerkLevelDebug(Perks.Reloading,level)
    assert(player:getXp():getPerkBoost(Perks.Reloading)==0 and player:getXp():getMultiplier(Perks.Reloading)<=1,
        'reload ceiling check requires the fresh unboosted actor')
    local inventory=player:getInventory()
    local kind=({'gun','magazine','insert','gun','magazine','insert'})[number]
    local magazine=kind=='magazine'
    local count=level==0 and 5 or 20
    target=inventory:AddItem(magazine and 'Base.9mmClip' or kind=='insert'and'Base.Pistol'or'Base.Shotgun')
    assert(target,'reload target creation failed')
    target:setCurrentAmmoCount(0)
    if not magazine then
        player:setPrimaryHandItem(target)
        player:setSecondaryHandItem(target)
        target:setRoundChambered(true)
    end
    count=math.min(count,target:getMaxAmmo())
    local clip
    if kind=='insert'then
        clip=assert(inventory:AddItem('Base.9mmClip'));clip:setCurrentAmmoCount(5);count=5;target:setContainsClip(false)
    else
        for i=1,count do assert(inventory:AddItem(magazine and 'Base.Bullets9mm' or 'Base.ShotgunShells')) end
    end
    initial={xp=xp(Perks.Reloading),count=count,level=level,magazine=magazine,kind=kind,clip=clip}
    local action=kind=='insert'and ISInsertMagazine:new(player,target,clip)
        or magazine and ISLoadBulletsInMagazine:new(player,target,count)or ISReloadWeaponAction:new(player,target)
    ISTimedActionQueue.add(action)
    since=now()
    print('[STEX_TEST] RELOAD_BEGIN phase='..number..' level='..level..' rounds='..count)
end
local function finish()
    done=true;print('[STEX_TEST] COMPLETE')
end
local function afterShooting()
    if selected.reload then state='reload';beginReload(1)else finish()end
end
local function afterLocomotion()
    if selected['aiming-shot']then shooting=require('STExperienceShooting').begin(player);state='shooting'
    else afterShooting()end
end
local function afterMovement()
    for _,item in ipairs(loads)do player:getInventory():Remove(item)end
    if selected.locomotion then locomotion=require('STExperienceLocomotion').begin(player);state='locomotion'
    else afterLocomotion()end
end

require('QueuePreflight').onGameStart(Events,function() started=true end)
require('QueuePreflight').onTick(Events,function()
    if not started or done or not isIngameState() then return end
    local ok,problem=pcall(function()
        player=player or getPlayer()
        if not player or not player:getSquare() then return end
        assert(not player:isDead(),'actor died')
        local time=now()
        if state=='setup' then
            local expected=require('STExperienceDefaults')
            for key,value in pairs(expected) do
                assert(SandboxVars.STEXPERIENCE_B42[key]==value,'sandbox default mismatch '..key)
            end
            local enabled={}
            local spExpected=require('STExperienceSPDefaults')
            local function verifySP()
                for name,values in pairs(spExpected) do
                    local module=require('ST_'..name..'_ModOptions')
                    for option,index in pairs(values) do
                        local key=string.sub(option,1,8)=='ComboBox' and option or 'ComboBox'..option
                        assert(module[key]:getValue()==index,'SP default mismatch '..name..'.'..option)
                    end
                    assert(module.TickBoxEnabled:getValue()==true,'SP default disabled '..name)
                end
            end
            verifySP()
            for _,name in ipairs({'Fitness','Aiming','Lightfoot','Nimble','Reloading','Sneak','Sprinting'}) do
                local options=require('ST_'..name..'_ModOptions')
                assert(options.TickBoxEnabled:getValue()==true,'SP default disabled '..name)
                enabled[#enabled+1]=name
            end
            PZAPI.ModOptions:save()
            PZAPI.ModOptions:load()
            verifySP()
            if selected.defaults then
                log('defaults',{enabled=enabled,sandboxDefaults=expected,spDefaults=spExpected,persistence='native ModOptions save/load'})
            end
            if selected.movement then
                while player:getInventoryWeight()<=player:getMaxWeight()*.6 do
                    loads[#loads+1]=assert(player:getInventory():AddItem('Base.Log'))
                end
                player:setSneaking(true)
                initial=snapshot();since=time;state='stationary'
            else afterMovement()end
        elseif state=='stationary' then
            assert(not player:isPlayerMoving(),'stationary actor moved')
            if time-since<12000 then return end
            local change=delta(initial,snapshot())
            assert(change.strength==0 and change.lightfoot==0,'stationary movement XP paid')
            origin=player:getSquare();destination=goal()
            initial=snapshot();since=time;previous={t=time,x=player:getX(),y=player:getY()}
            state='moving';walk()
        elseif state=='moving' then
            local step=math.sqrt((player:getX()-previous.x)^2+(player:getY()-previous.y)^2)
            assert(step<1.5,'nonphysical movement jump')
            distance=distance+step
            if player:isPlayerMoving() and player:isSneaking() then movingMs=movingMs+time-previous.t end
            previous={t=time,x=player:getX(),y=player:getY()}
            assert(time-since<90000,'native movement failed to collect XP')
            local change=delta(initial,snapshot())
            if movingMs>=14000 and distance>=8 and change.strength>=1 and change.lightfoot>=5 and idle() then
                player:setSneaking(false)
                log('movement',{producer='ISWalkToTimedAction',distance=distance,movingMs=movingMs,legs=legs,
                    stationaryMs=12000,delta=change,weight=player:getInventoryWeight(),maxWeight=player:getMaxWeight()})
                afterMovement()
            elseif idle() then walk() end
        elseif state=='locomotion'then
            local result=require('STExperienceLocomotion').update(locomotion)
            if result then
                log('locomotion',result)
                afterLocomotion()
            end
        elseif state=='shooting'then
            local result=require('STExperienceShooting').update(shooting)
            if result then
                log('aiming-shot',result)
                afterShooting()
            end
        elseif state=='reload' then
            assert(time-since<120000,'native reload deadline')
            if not idle() then return end
            local loaded=target:getCurrentAmmoCount()
            assert(loaded==initial.count,'native reload round count mismatch')
            local reward=xp(Perks.Reloading)-initial.xp
            local units=initial.kind=='insert'and 1 or loaded
            local maximum=initial.level==0 and units or units*.25
            assert(reward>=0 and reward<=maximum+.001,'reload reward was not replaced')
            if initial.level==0 and initial.kind=='gun'then assert(reward==loaded,'low-level direct gun default reward mismatch') end
            if initial.kind=='insert'then
                assert(target:isContainsClip()and not player:getInventory():contains(initial.clip),'magazine was not physically inserted')
                assert(math.abs(reward)<.001 or math.abs(reward-maximum)<.001,'insertion grant differs')
                insertRewards[#insertRewards+1]=reward
            end
            player:setPrimaryHandItem(nil);player:setSecondaryHandItem(nil)
            if initial.kind=='insert'and #insertRewards<insertAttempts then
                beginReload(phase);return
            end
            local row={level=initial.level,magazine=initial.magazine,kind=initial.kind,rounds=loaded,reward=reward,maximum=maximum}
            if initial.kind=='insert'then
                row.rewards=insertRewards
                row.reward=0
                for _,value in ipairs(insertRewards)do row.reward=row.reward+value end
                assert(row.reward>=maximum-.001,'no positive native insertion reward in the fixed set of attempts')
                insertRewards={}
            end
            rows[#rows+1]=row
            if phase<6 then beginReload(phase+1) else
                log('reload',{actions=rows,randomness='fixture leaves native RNG unchanged'})
                finish()
            end
        end
    end)
    if not ok then
        if type(stexFixtureInput)=='function'then pcall(stexFixtureInput,-1,0,false)end
        done=true;print('[QUEUE_TEST] FAIL standardized-experience '..tostring(problem))
    end
end)
