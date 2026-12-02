if require('QueueTestSelection').cases[1] ~= 'driving-vva' then return end
local Road=require 'VehicleLightsFixture'
local M='VehicleDiagnosticsRoad'
local users,initial={},{}
local phase,flags,since='joining',{},nil
local v,sql,token,net,x,y
local away={x=10835,y=10144}
local departureState
local function log(s) print('[VEHICLE_DIAGNOSTICS] '..s) end
require('VehicleVvaViewsServer').install({vehicle=function() return Road.vehicle end,log=log})
local function set(nextPhase)
    phase=nextPhase;flags={};since=getTimestampMs()
    log('SERVER_STAGE '..phase)
end
local function send(p,cmd,args) sendServerCommand(p,M,cmd,args or {}) end
local function both(cmd,args)
    for _,p in pairs(users) do send(p,cmd,args) end
end
local function near(p,px,py,dist)
    return math.abs(p:getX()-px)<dist and math.abs(p:getY()-py)<dist and p:getZ()==0
end
local function receive(cmd,p,a)
    local role=p:getUsername()
    assert(role=='client1' or role=='client2','unexpected fixture user')
    if cmd=='join' then
        assert(phase=='joining' and not users[role] and not p:getVehicle(),'unexpected join')
        users[role]=p;initial[role]={x=p:getX(),y=p:getY()}
        if users.client1 and users.client2 then set('road');send(users.client1,'road') end
        return
    end
    assert(users[role]==p,'unknown fixture actor')
    if cmd=='spawn' then
        assert(phase=='road' and role=='client1' and near(p,a.x,a.y,70),'unexpected road')
        v=Road.prepare(p,a.x,a.y,a.dir,'Base.PickUpTruck')
        net=v:getId();sql=v:getSqlId()
        assert(sql>0,'missing persistent vehicle id')
        token='diag-'..sql..'-'..getTimestampMs()
        local engine=v:getPartById('Engine')
        engine:getModData().pzstVvaDrive=token
        v:transmitPartModData(engine)
        set('boarding');both('spawned',{id=net,x=v:getX(),y=v:getY(),token=token})
    elseif cmd=='seated' then
        assert(phase=='boarding' and role=='client1' and a.id==net)
        flags.seated=true
    elseif cmd=='stopped' then
        assert(phase=='drive' and role=='client1' and a.id==net and v:isDriver(p) and v:isEngineRunning())
        x=v:getX();y=v:getY()
        set('assemble');send(users.client2,'approach',{x=x+3,y=y+3})
    elseif cmd=='near' then
        assert(phase=='assemble' and role=='client2' and a.id==net);flags.near=true
    elseif cmd=='inspected' then
        assert(phase=='visuals' and a.id==net and not flags[role]);flags[role]=true
    elseif cmd=='away' then
        assert(phase=='depart' and not flags[role] and a.token==token);flags[role]=true
    elseif cmd=='reviewed' then
        assert(phase=='returning' and a.token==token and not flags[role]);flags[role]=true
    elseif cmd=='restored' then
        assert(phase=='cleanup' and a.token==token and not flags[role]);flags[role]=true
    else error('unknown driving command '..tostring(cmd)) end
end
local function tick()
    if phase=='joining' or phase=='done' or phase=='failed' then return end
    assert(getTimestampMs()-since<150000,'authority timeout '..phase)
    if phase=='boarding' and flags.seated and v:isDriver(users.client1) then
        v:tryStartEngine(true)
        set('starting')
    elseif phase=='starting' and v:isEngineRunning() then
        log('DRIVER_AUTH id='..net..' driver='..users.client1:getOnlineID())
        set('drive');send(users.client1,'drive')
    elseif phase=='assemble' and flags.near and near(users.client2,x,y,9) then
        set('visuals');both('visuals')
    elseif phase=='visuals' and flags.client1 and flags.client2 and not users.client1:getVehicle() then
        assert(not users.client2:getVehicle() and v:isEngineRunning(),'running unoccupied vehicle required before unload')
        assert(vvaDrivingInVehicleDb(v),'original vehicle absent from DB loaded set')
        x=v:getX();y=v:getY()
        assert(math.abs(away.x-x)>180,'departure is too close')
        log('STREAM before sql='..sql..' token='..token..' net='..net..' engine=true')
        set('depart');both('depart',{x=x,y=y,awayX=away.x,awayY=away.y,token=token})
        for _,p in pairs(users) do vvaDrivingPlace(p,away.x+.5,away.y+.5) end
    elseif phase=='depart' then
        local clientsAway=flags.client1 and flags.client2
        local authorityAway=near(users.client1,away.x,away.y,8) and near(users.client2,away.x,away.y,8)
        local chunkPresent=vvaDrivingChunkPresent(math.floor(x),math.floor(y))
        local inDb=vvaDrivingInVehicleDb(v)
        local observed='client1Ack='..tostring(flags.client1)..' client2Ack='..tostring(flags.client2)
            ..' authorityAway='..tostring(authorityAway)..' chunkPresent='..tostring(chunkPresent)
            ..' dbLoaded='..tostring(inDb)
        if observed~=departureState then
            log('STREAM_DEPART '..observed..' server1='..users.client1:getX()..','..users.client1:getY()
                ..' server2='..users.client2:getX()..','..users.client2:getY())
            departureState=observed
        end
        if not clientsAway or not authorityAway then return end
        -- A running engine keeps its server cell loaded through ImportantAreaManager.
        -- The two clients unload and obtain fresh replicas of this live authority.
        assert(chunkPresent and inDb and v:getSquare() and v:isEngineRunning()
            and v:getSqlId()==sql and v:getId()==net, 'running Host authority did not persist')
        log('STREAM retained sql='..sql..' token='..token..' net='..net..' bothAway=true chunkPresent=true dbLoaded=true engine=true')
        set('returning')
        for _,p in pairs(users) do vvaDrivingPlace(p,x+3,y+3) end
        both('returned',{id=net,token=token,x=x,y=y})
    elseif phase=='returning' and flags.client1 and flags.client2 then
        assert(v:isEngineRunning() and v:getSqlId()==sql and v:getId()==net and near(v,x,y,4)
            and v:getPartById('Engine'):getModData().pzstVvaDrive==token, 'running Host pickup changed on return')
        log('STREAM reloaded sql='..sql..' token='..token..' net='..net..' engine=true sameAuthority=true')
        Road.remove(v);v=nil
        set('cleanup')
        for role,p in pairs(users) do
            send(p,'cleanup',{id=net,token=token,x=initial[role].x,y=initial[role].y})
            vvaDrivingPlace(p,initial[role].x,initial[role].y)
        end
    elseif phase=='cleanup' and flags.client1 and flags.client2 then
        for role,p in pairs(users) do if not near(p,initial[role].x,initial[role].y,2) then return end end
        log('STREAM cleanup sql='..sql..' token='..token..' bothRestored=true')
        set('done');both('complete')
    end
end
local function guard(fn,...)
    if phase=='failed' then return end
    local ok,err=pcall(fn,...)
    if not ok then log('FAIL server '..phase..' '..tostring(err));phase='failed' end
end
Events.OnClientCommand.Add(function(module,cmd,p,a) if module==M then guard(receive,cmd,p,a) end end)
Events.OnTick.Add(function() guard(tick) end)
