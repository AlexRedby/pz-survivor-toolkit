local selection=require('QueueTestSelection')
if selection.kind~='mp' then return end
require 'TimedActions/WalkToTimedAction'
local started,done,state=false,false,'seed'
local player,initial,since,previous,origin,destination
local movingMs,distance,legs=0,0,0
local expected=require('STExperienceDefaults')
local function xp()return{strength=player:getXp():getXP(Perks.Strength),lightfoot=player:getXp():getXP(Perks.Lightfoot)}end
local function idle()return #ISTimedActionQueue.getTimedActionQueue(player).queue==0 end
local function log(case,row)row.passed=true;print('[STEX_TEST] RESULT '..case..' '..require('QueueHealthEvents').encode(row))end
local function defaults()
    local values={}
    for key,value in pairs(expected)do
        assert(SandboxVars.STEXPERIENCE_B42[key]==value,'client sandbox variable differs '..key)
        local actual=getSandboxOptions():getOptionByName('STEXPERIENCE_B42.'..key):getValue()
        assert(actual==value,'client sandbox option differs '..key)
        values[key]=actual
    end
    for _,name in ipairs({'Fitness','Aiming','Lightfoot','Nimble','Reloading','Sneak','Sprinting'})do
        assert(require('ST_'..name..'_ModOptions').TickBoxEnabled==nil,'SP-only options registered on joining client')
    end
    return values
end
local function walk()
    local action=ISWalkToTimedAction:new(player,legs%2==0 and destination or origin)
    assert(action.maxTime==-1,'native path duration changed')
    ISTimedActionQueue.add(action);legs=legs+1
end
Events.OnServerCommand.Add(function(module,command,args)
    if module~='STExperienceTest' or done then return end
    local ok,problem=pcall(function()
        if command=='Failed'then error(args.error)end
        if command=='Seeded'then
            assert(state=='seed-wait','unexpected seed response')
            assert(type(args.ids)=='table'and type(args.baseline)=='table','seed data absent')
            initial=args.baseline;state='replica';since=getTimestampMs()
        elseif command=='Accepted'then
            assert(state=='authority-wait','unexpected authority receipt')
            local values=defaults()
            assert(args.delta.strength>=1 and args.delta.lightfoot>=5,'authority movement rewards absent')
            print('[STEX_TEST] AUTHORITY '..require('QueueHealthEvents').encode(args))
            log('defaults',{enabled={'Fitness','Aiming','Lightfoot','Nimble','Reloading','Sneak','Sprinting'},
                sandboxDefaults=values,authority=true,spOptionsAbsent=true})
            log('movement',{producer='ISWalkToTimedAction',distance=distance,movingMs=movingMs,legs=legs,
                stationaryMs=12000,delta=args.delta,weight=player:getInventoryWeight(),maxWeight=player:getMaxWeight(),authority=true})
            done=true;print('[STEX_TEST] COMPLETE')
        end
    end)
    if not ok then done=true;print('[QUEUE_TEST] FAIL standardized-experience host '..tostring(problem))end
end)
require('QueuePreflight').onGameStart(Events,function()started=true end)
require('QueuePreflight').onTick(Events,function()
    if not started or done or not isIngameState()then return end
    local ok,problem=pcall(function()
        player=player or getPlayer()
        if not player or not player:getSquare()or player:getOnlineID()<0 then return end
        assert(not player:isDead(),'Host actor died')
        local time=getTimestampMs()
        if state=='seed'then
            defaults();state='seed-wait';since=time
            sendClientCommand('STExperienceTest','Seed',{defaults=expected})
        elseif state=='seed-wait'then assert(time-since<30000,'seed authority deadline')
        elseif state=='replica'then
            assert(time-since<30000,'inventory replication deadline')
            if player:getInventoryWeight()<=player:getMaxWeight()*.5 then return end
            player:setSneaking(true);initial=xp();since=time;state='stationary'
        elseif state=='stationary'then
            assert(not player:isPlayerMoving(),'stationary actor moved')
            if time-since<12000 then return end
            local current=xp()
            assert(current.strength==initial.strength and current.lightfoot==initial.lightfoot,'stationary movement XP paid')
            origin=player:getSquare()
            destination=require('STExperienceWalk').destination(origin)
            initial=xp();since=time;previous={t=time,x=player:getX(),y=player:getY()};state='moving';walk()
        elseif state=='moving'then
            local step=math.sqrt((player:getX()-previous.x)^2+(player:getY()-previous.y)^2)
            assert(step<1.5,'Host movement jump')
            distance=distance+step
            if player:isPlayerMoving()and player:isSneaking()then movingMs=movingMs+time-previous.t end
            previous={t=time,x=player:getX(),y=player:getY()}
            assert(time-since<120000,'Host movement reward deadline')
            local current=xp()
            if movingMs>=16000 and distance>=8 and current.strength-initial.strength>=1 and current.lightfoot-initial.lightfoot>=5 and idle()then
                player:setSneaking(false);state='authority-wait';since=time
                sendClientCommand('STExperienceTest','Complete',{movingMs=movingMs,distance=distance,
                    delta={strength=current.strength-initial.strength,lightfoot=current.lightfoot-initial.lightfoot}})
            elseif idle()then walk()end
        elseif state=='authority-wait'then assert(time-since<30000,'authority movement receipt deadline')end
    end)
    if not ok then done=true;print('[QUEUE_TEST] FAIL standardized-experience host '..tostring(problem))end
end)
