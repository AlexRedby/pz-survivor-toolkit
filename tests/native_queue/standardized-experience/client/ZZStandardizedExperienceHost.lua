local selection=require('QueueTestSelection')
if selection.kind~='mp' then return end
require 'TimedActions/WalkToTimedAction'
local started,done,state=false,false,'seed'
local player,initial,since,previous,origin,destination
local movingMs,distance,legs=0,0,0
local expected=require('STExperienceDefaults')
local selected={};for _,case in ipairs(selection.cases)do selected[case]=true end
local modules={locomotion='STExperienceLocomotion',['aiming-shot']='STExperienceHostShooting',reload='STExperienceHostReload'}
local extended=selected.locomotion or selected['aiming-shot']or selected.reload
local host=extended and require('STExperienceHostClient')
local spawn=(selected.locomotion or selected['aiming-shot'])and require('STExperienceHostSpawn')
local loadIds,request,caseIndex,currentCase,currentModule,scenario
local logical,stopping,sampleAt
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
local function startLogicalWalk()
    local direction=player:getUsername()=='client1'and 1 or -1
    local x,y=player:getX(),player:getY()
    stexFixtureInput(0,0,false)
    assert(stexFixtureLane(x,y,player:getZ(),direction,0,6),'Host load-control lane blocked')
    logical={x=x,y=y,direction=direction,out=direction==1 and 7 or 5,back=direction==1 and 5 or 7,goingOut=true}
    stexFixtureInput(logical.out,0,false);legs=legs+1
end
local function nextLogicalLeg(time)
    local along=(player:getX()-logical.x)*logical.direction
    assert(along>-1 and along<6 and math.abs(player:getY()-logical.y)<1.5,'Host load-control actor left its lane')
    if logical.resume then
        if time<logical.resume then return end
        logical.resume=nil;logical.goingOut=not logical.goingOut
        stexFixtureInput(logical.goingOut and logical.out or logical.back,0,false);legs=legs+1
    elseif (logical.goingOut and along>=3)or(not logical.goingOut and along<=.6)then
        stexFixtureInput(0,0,false);logical.resume=time+600
    end
end
local function finishWalk(current,time)
    player:setSneaking(false);state='authority-wait';since=time
    sendClientCommand('STExperienceTest','Complete',{movingMs=movingMs,distance=distance,
        delta={strength=current.strength-initial.strength,lightfoot=current.lightfoot-initial.lightfoot}})
end
local function complete()
    done=true;print('[STEX_TEST] COMPLETE')
end
local function nextReward()
    caseIndex=(caseIndex or 2)+1
    currentCase=selection.cases[caseIndex]
    if not currentCase then
        request=host.request('FinishRewards');state='reward-complete';return
    end
    local name=assert(modules[currentCase],'unknown Host reward case')
    currentModule=require(name)
    scenario=currentModule.begin(player,host);state='reward'
end
local function fail(problem)
    if scenario and currentModule.cancel then pcall(currentModule.cancel,scenario)end
    if type(stexFixtureInput)=='function'then pcall(stexFixtureInput,-1,0,false)end
    done=true;print('[QUEUE_TEST] FAIL standardized-experience host '..tostring(problem))
end
Events.OnServerCommand.Add(function(module,command,args)
    if module~='STExperienceTest' or done then return end
    local ok,problem=pcall(function()
        if command=='Failed'then error(args.error)end
        if command=='Seeded'then
            assert(state=='seed-wait','unexpected seed response')
            assert(type(args.ids)=='table'and type(args.baseline)=='table','seed data absent')
            initial=args.baseline;loadIds=args.ids;state='replica';since=getTimestampMs()
        elseif command=='Accepted'then
            assert(state=='authority-wait','unexpected authority receipt')
            local values=defaults()
            assert(args.delta.strength>=1 and args.delta.lightfoot>=5,'authority movement rewards absent')
            print('[STEX_TEST] AUTHORITY '..require('QueueHealthEvents').encode(args))
            log('defaults',{enabled={'Fitness','Aiming','Lightfoot','Nimble','Reloading','Sneak','Sprinting'},
                sandboxDefaults=values,authority=true,spOptionsAbsent=true})
            log('movement',{producer=logical and 'logical GameKeyboard sneak walk' or 'ISWalkToTimedAction',
                distance=distance,movingMs=movingMs,legs=legs,
                stationaryMs=12000,delta=args.delta,weight=player:getInventoryWeight(),maxWeight=player:getMaxWeight(),authority=true})
            if extended then request=host.request('JoinRewards');state='reward-turn'else complete()end
        end
    end)
    if not ok then fail(problem)end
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
            if spawn then
                local square=player:getSquare()
                assert(square:getX()==spawn.x and square:getY()==spawn.y and square:getZ()==spawn.z,
                    'Host did not spawn at the isolated road')
            end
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
            initial=xp();since=time;sampleAt=time;previous={t=time,x=player:getX(),y=player:getY()};state='moving'
            if spawn then startLogicalWalk()else destination=require('STExperienceWalk').destination(origin);walk()end
        elseif state=='moving'then
            local step=math.sqrt((player:getX()-previous.x)^2+(player:getY()-previous.y)^2)
            assert(step<1.5,'Host movement jump')
            distance=distance+step
            if player:isPlayerMoving()and player:isSneaking()then movingMs=movingMs+time-previous.t end
            previous={t=time,x=player:getX(),y=player:getY()}
            local current=xp()
            local qualified=movingMs>=16000 and distance>=8 and current.strength-initial.strength>=1 and current.lightfoot-initial.lightfoot>=5
            if time-sampleAt>=10000 then
                sampleAt=time
                print(string.format('[STEX_TEST] WALK_SAMPLE x=%.2f y=%.2f distance=%.2f movingMs=%d legs=%d strength=%.2f lightfoot=%.2f',
                    player:getX(),player:getY(),distance,movingMs,legs,current.strength-initial.strength,current.lightfoot-initial.lightfoot))
            end
            assert(time-since<120000,'Host movement reward deadline')
            if logical then
                if stopping then
                    if time-stopping>=1000 and not player:isPlayerMoving()then finishWalk(current,time)end
                elseif qualified then stexFixtureInput(-1,0,false);stopping=time
                else nextLogicalLeg(time)end
            elseif qualified and idle()then finishWalk(current,time)
            elseif idle()then walk()end
        elseif state=='authority-wait'then assert(time-since<30000,'authority movement receipt deadline')
        elseif state=='reward-turn'then
            if not host.poll(request)then return end
            for _,id in ipairs(loadIds)do if player:getInventory():getItemById(id)then return end end
            nextReward()
        elseif state=='reward'then
            local result=currentModule.update(scenario)
            if result then log(currentCase,result);scenario=nil;nextReward()end
        elseif state=='reward-complete'then
            if host.poll(request)then complete()end
        end
    end)
    if not ok then fail(problem)end
end)
