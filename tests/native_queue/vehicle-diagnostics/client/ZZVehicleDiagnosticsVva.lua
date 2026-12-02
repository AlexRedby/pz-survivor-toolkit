if require('QueueTestSelection').cases[1] ~= 'driving-vva' then return end
local Road=require 'VehicleLightsFixture'
local M='VehicleDiagnosticsRoad'
local phase,since='joining',nil
local role,logicalId,token,car,original,packet,step
local function log(s) print('[VEHICLE_DIAGNOSTICS] '..s) end
local function set(nextPhase)
    phase=nextPhase;since=getTimestampMs()
    log('CLIENT_STAGE '..phase)
end
local function request(cmd,args) sendClientCommand(M,cmd,args or {}) end
local function near(p,x,y,dist)
    return math.abs(p:getX()-x)<dist and math.abs(p:getY()-y)<dist and p:getZ()==0
end
local function receive(cmd,args)
    packet=args
    if cmd=='road' then
        assert(role=='client1' and phase=='waiting')
        set('road')
    elseif cmd=='spawned' then
        assert(phase=='waiting' or phase=='spawn')
        logicalId=args.id;token=args.token
        local p=getPlayer()
        p:teleportTo(args.x+3,args.y+3,0)
        set('locating')
    elseif cmd=='drive' then assert(role=='client1' and phase=='boarded');set('starting')
    elseif cmd=='approach' then
        assert(role=='client2' and phase=='observer')
        getPlayer():teleportTo(args.x,args.y,0);set('approach')
    elseif cmd=='visuals' then
        assert(phase=='stopped' or phase=='near')
        step=require('VehicleVvaViews').start(car,log);set('visuals')
    elseif cmd=='depart' then assert(phase=='inspected' and args.token==token);set('depart')
    elseif cmd=='returned' then
        assert(phase=='away' and args.token==token);logicalId=args.id;set('returning')
    elseif cmd=='cleanup' then assert(phase=='reviewed' and args.token==token);set('cleanup')
    elseif cmd=='complete' then
        assert(phase=='restored');set('done');log('COMPLETE driving-vva '..role)
    else error('unknown driving server event '..tostring(cmd)) end
end
local function tick()
    local p=getPlayer()
    if phase=='joining' then
        role=p:getUsername()
        assert(role=='client1' and isCoopHost() or role=='client2' and not isCoopHost(),'unexpected Host topology')
        if SurvivalGuide and SurvivalGuide.instance then SurvivalGuide.instance:onClose() end
        set('waiting');request('join')
    elseif phase=='road' then
        local x,y,dir=Road.position(p)
        set('spawn');request('spawn',{x=x,y=y,dir=dir})
    elseif phase=='locating' then
        car=getVehicleById(logicalId)
        if not car or not car:getSquare() then return end
        assert(car:getScript():getFullName()=='Base.PickUpTruck')
        original=car
        if role=='client1' then
            car:enter(0,p);car:setCharacterPosition(p,0,'inside');car:transmitCharacterPosition(0,'inside')
            triggerEvent('OnEnterVehicle',p);assert(car:isDriver(p),'fixture driver entry failed')
            set('boarded');request('seated',{id=logicalId})
        else set('observer') end
    elseif phase=='starting' and car:isEngineRunning() then
        step=require('VehicleDiagnosticsDrive').start(car,log);set('drive')
    elseif phase=='drive' and step() then
        step=nil;set('stopped');request('stopped',{id=logicalId})
    elseif phase=='approach' and near(p,packet.x,packet.y,3) and car:getSquare() then
        set('near');request('near',{id=logicalId})
    elseif phase=='visuals' and step.tick() then
        step=nil;set('inspected');request('inspected',{id=logicalId})
    elseif phase=='depart' then
        if near(p,packet.awayX,packet.awayY,8) and p:getSquare()
            and not getCell():getGridSquare(math.floor(packet.x),math.floor(packet.y),0)
            and not getVehicleById(logicalId) then
            log('STREAM away role='..role..' token='..token..' squareAbsent=true vehicleAbsent=true')
            set('away');request('away',{token=token})
        end
    elseif phase=='returning' then
        car=getVehicleById(logicalId)
        if not car or not car:getSquare() or not near(p,packet.x,packet.y,9) then return end
        if car:getPartById('Engine'):getModData().pzstVvaDrive~=token then return end
        assert(car~=original and car:getScript():getFullName()=='Base.PickUpTruck','client reused old replica')
        log('STREAM return role='..role..' token='..token..' net='..logicalId..' engine='..tostring(car:isEngineRunning())..' newInstance=true')
        step=require('VehicleVvaViews').reloadView(car,log);set('reloadView')
    elseif phase=='reloadView' and step.tick() then
        step=nil;set('reviewed');request('reviewed',{token=token})
    elseif phase=='cleanup' and not getVehicleById(logicalId) and near(p,packet.x,packet.y,2) then
        assert(not p:getVehicle() and not p:hasTimedActions(),'actor not idle at cleanup')
        set('restored');request('restored',{token=token})
    end
end
local function guard(fn,...)
    if phase=='failed' or phase=='done' then return end
    local ok,err=pcall(fn,...)
    if not ok then
        log('FAIL '..tostring(role)..' '..phase..' '..tostring(err));phase='failed'
        if role=='client1' then lightsFixtureInput(-1) end
    end
end
Events.OnServerCommand.Add(function(module,cmd,args) if module==M then guard(receive,cmd,args) end end)
require('QueuePreflight').onTick(Events,function()
    if not isIngameState() or not getPlayer() or not getPlayer():getSquare() and phase=='joining' then return end
    guard(function()
        assert(not since or getTimestampMs()-since<180000,'client timeout '..phase)
        tick()
    end)
end)
