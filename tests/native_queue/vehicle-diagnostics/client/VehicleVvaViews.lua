require 'Vehicles/TimedActions/ISOpenVehicleDoor'
require 'Vehicles/TimedActions/ISCloseVehicleDoor'
require 'Vehicles/TimedActions/ISExitVehicle'
local M = {}
local module='VehicleVvaViews'
local panels={'WindowFrontLeft','WindowFrontRight','EngineDoor','DoorFrontLeft','DoorFrontRight'}
local function fields(text)
    local out={}
    for key,value in text:gmatch('(%w+)=([^ ]+)') do out[key]=value end
    return out
end
local function idle(player)
    return #ISTimedActionQueue.getTimedActionQueue(player).queue == 0 and not player:hasTimedActions()
end
local function position(vehicle, x, z)
    local p,pos=getPlayer(),Vector3f.new()
    vehicle:getWorldPos(x,0,z,pos)
    p:setX(pos:x());p:setY(pos:y());p:setZ(vehicle:getZ())
    p:setLastX(pos:x());p:setLastY(pos:y());p:setNextX(pos:x());p:setNextY(pos:y())
end
local function removed(vehicle)
    for _,id in ipairs(panels) do if vehicle:getPartById(id):getInventoryItem() then return false end end
    return true
end
local function hideInterface()
    local visible=ISUIHandler.allUIVisible
    if visible then ISUIHandler.toggleUI() end
    return function()
        if ISUIHandler.allUIVisible~=visible then ISUIHandler.toggleUI() end
    end
end
local function scene(vehicle)
    local cell,sources,climate=getCell(),{},{}
    for _,entry in ipairs({{ClimateManager.FLOAT_AMBIENT,1},{ClimateManager.FLOAT_DAYLIGHT_STRENGTH,1},
            {ClimateManager.FLOAT_NIGHT_STRENGTH,0},{ClimateManager.FLOAT_FOG_INTENSITY,0},
            {ClimateManager.FLOAT_PRECIPITATION_INTENSITY,0}}) do
        local value=getClimateManager():getClimateFloat(entry[1])
        climate[entry[1]]={enabled=value:isEnableAdmin(),value=value:getAdminValue()}
        value:setAdminValue(entry[2]);value:setEnableAdmin(true)
    end
    for _,offset in ipairs({{4,1},{1,4}}) do
        local light=IsoLightSource.new(math.floor(vehicle:getX())+offset[1],math.floor(vehicle:getY())+offset[2],
            math.floor(vehicle:getZ()),1,1,1,22)
        cell:addLamppost(light);table.insert(sources,light)
    end
    lightsFixtureCamera(0.65)
    return function()
        for _,light in ipairs(sources) do cell:removeLamppost(light) end
        for index,prior in pairs(climate) do
            local value=getClimateManager():getClimateFloat(index)
            value:setAdminValue(prior.value);value:setEnableAdmin(prior.enabled)
        end
        lightsFixtureRestore()
    end
end
-- This captures a reproducible view; mesh bounds/model presence are checked by
-- the verifier. Screenshots still need human inspection for visible deformation.
local function views(vehicle, log, label, mustBeRemoved)
    local player=getPlayer()
    local actor=player:getUsername()
    local restore=scene(vehicle)
    local state={index=1,since=getTimestampMs()}
    local specs={{name='cabin',x=-1.65,z=0},{name='engine',x=-1.65,z=2.25}}
    local showInterface=hideInterface()
    local function prepare()
        if not player:getVehicle() then position(vehicle,specs[state.index].x,specs[state.index].z) end
        state.since=getTimestampMs()
    end
    prepare()
    function state.tick()
        if state.done then return true end
        if getTimestampMs()-state.since < 1500 then return false end
        if mustBeRemoved and not removed(vehicle) then
            assert(getTimestampMs()-state.since < 12000, 'VVA removed physical panels did not replicate');return false
        end
        local spec=specs[state.index]
        local shot='vehicle-vva-'..label..'-'..spec.name..'.png'
        getCore():TakeFullScreenshot(shot)
        local c=getClimateManager()
        log('VVA_VIEW actor='..actor..' id='..vehicle:getId()..' state='..label..' view='..spec.name
            ..' removed='..tostring(removed(vehicle))..' ambient='..c:getAmbient()..' daylight='..c:getDayLightStrength()
            ..' inspectionLights=true shot='..shot..' geometry='..vvaFixtureGeometry(vehicle))
        state.index=state.index+1
        if specs[state.index] then prepare();return false end
        showInterface();restore();state.done=true;return true
    end
    return state
end
function M.reloadView(vehicle, log)
    assert(vehicle and vehicle:getScript():getFullName() == 'Base.PickUpTruck', 'VVA reload vehicle differs')
    return views(vehicle,log,'reload',true)
end
function M.start(vehicle, log)
    assert(vehicle and vehicle:getScript():getFullName() == 'Base.PickUpTruck', 'VVA requires exact generated pickup')
    local player=getPlayer()
    local actor=player:getUsername()
    assert(actor == 'client1' or actor == 'client2', 'VVA unexpected client')
    if actor == 'client1' then assert(vehicle:isDriver(player) and idle(player), 'VVA driver not idle')
    else assert(not player:getVehicle() and idle(player), 'VVA observer must be unseated') end
    local state={phase='parking',since=getTimestampMs(),index=0}
    local parkX,parkY,parkSince=vehicle:getX(),vehicle:getY(),getTimestampMs()
    local function send(command)
        sendClientCommand(module,command,{id=vehicle:getId(),index=state.index})
    end
    local function receive(source,command,args)
        if source ~= module or state.done then return end
        if args.id ~= vehicle:getId() then state.failure='VVA acknowledgement identity differs';return end
        if command == 'failed' then state.failure=args.reason;return end
        if command == 'act' and actor == 'client1' and state.phase == 'action' and args.index == state.index then
            state.armed=true;return
        end
        if command ~= 'phase' then state.failure='VVA unknown server response';return end
        if args.phase == 'action' then
            state.samples={};state.min=nil;state.max=nil;state.active=0;state.distinct=0;state.last=nil
            state.queued=false;state.exiting=false;state.pose=nil;state.shot=false;state.armed=false
            if actor=='client2' then
                if not state.restoreScene then
                    local restore,show=scene(vehicle),hideInterface()
                    state.restoreScene=function() show();restore() end
                end
                position(vehicle,-1.65,args.part=='EngineDoor' and 2.25 or 0)
            end
        elseif actor=='client2' and args.phase=='after' and state.restoreScene then
            state.restoreScene();state.restoreScene=nil
        end
        state.phase=args.phase;state.index=args.index;state.part=args.part;state.open=args.open
        state.since=getTimestampMs();state.sent=false;state.lastSend=nil
    end
    Events.OnServerCommand.Add(receive)
    function state.tick()
        assert(not state.failure,state.failure)
        if state.done then return true end
        assert(getTimestampMs()-state.since < 45000, 'VVA bounded phase timeout '..state.phase)
        -- The observer can still have the last driving speed after the brake
        -- was applied. Wait for this replica's world position to settle.
        local dx,dy=vehicle:getX()-parkX,vehicle:getY()-parkY
        if state.phase == 'parking' then
            if dx*dx+dy*dy > .01 then
                parkX,parkY,parkSince=vehicle:getX(),vehicle:getY(),getTimestampMs()
            elseif getTimestampMs()-parkSince >= 1250 then
                state.phase='waiting';state.since=getTimestampMs();send('ready')
            end
            return false
        end
        assert(dx*dx+dy*dy < .25, 'VVA parked vehicle changed position')
        if actor == 'client2' then
            assert(not player:getVehicle(), 'VVA observer must remain unseated')
            if (state.phase == 'before' or state.phase == 'after') and not state.sent then
                if not state.view then state.view=views(vehicle,log,state.phase,state.phase=='after') end
                if state.view.tick() and not state.sent then state.view=nil;state.sent=true;send(state.phase) end
            elseif state.phase == 'action' or state.phase == 'settling' then
                local probe=vvaFixturePartPose(vehicle,state.part,state.open)
                local sample=fields(probe)
                local time,duration=tonumber(sample.time),tonumber(sample.duration)
                if sample.ready == 'true' and sample.playing == 'true' and sample.transition == 'true'
                        and time and duration and time > 0 and time < duration then
                    state.active=state.active+1
                    if state.last ~= time then state.distinct=state.distinct+1 end
                    state.min=math.min(state.min or time,time);state.max=math.max(state.max or time,time);state.last=time
                    log('VVA_SAMPLE id='..vehicle:getId()..' index='..state.index..' part='..state.part..' '..probe)
                    local progress = sample.reverse == 'true' and 1 - time / duration or time / duration
                    if not state.shot and progress >= 0.5 then
                        state.shot=true;getCore():TakeFullScreenshot('vehicle-vva-animation-'..state.index..'.png')
                    end
                end
                state.pose=probe
                if state.phase == 'action' and not state.armed then
                    state.armed=true;send('observing')
                end
                if state.phase == 'settling' and getTimestampMs()-state.since >= 5000 and not state.sent then
                    local moving=state.distinct >= 2 and state.max-state.min > 0.001
                    local settled=sample.settled == 'true' and sample.open == tostring(state.open)
                    log('VVA_REMOTE id='..vehicle:getId()..' index='..state.index..' part='..state.part..' open='..tostring(state.open)
                        ..' active='..state.active..' distinct='..state.distinct..' min='..tostring(state.min or -1)..' max='..tostring(state.max or -1)
                        ..' motion='..tostring(moving)..' settled='..tostring(settled)..' pose='..probe)
                    getCore():TakeFullScreenshot('vehicle-vva-settled-'..state.index..'.png')
                    state.sent=true;send('actionObserved')
                end
            end
        elseif state.phase == 'action' and state.armed then
            if state.index == 3 and player:getVehicle() then
                if not state.exiting then
                    assert(idle(player),'VVA exit queue occupied')
                    ISTimedActionQueue.add(ISExitVehicle:new(player));state.exiting=true
                end
                return false
            end
            if not idle(player) then return false end
            if not state.queued then
                if state.index > 2 then
                    assert(not player:getVehicle(),'VVA hood actor still seated')
                    position(vehicle,0,3)
                end
                local part=assert(vehicle:getPartById(state.part))
                assert(part:getInventoryItem() and part:getDoor():isOpen() ~= state.open,'VVA native action initial state differs')
                local action=(state.open and ISOpenVehicleDoor or ISCloseVehicleDoor):new(player,vehicle,part)
                ISTimedActionQueue.add(action)
                state.queued=true
                log('VVA_ACTION id='..vehicle:getId()..' index='..state.index..' part='..state.part..' open='..tostring(state.open)..' native='..action.Type)
                return false
            end
            if vehicle:getPartById(state.part):getDoor():isOpen() == state.open
                    and (not state.lastSend or getTimestampMs()-state.lastSend >= 500) then
                state.lastSend=getTimestampMs();send('actionDone')
            end
        end
        if state.phase == 'complete' then
            assert(removed(vehicle),'VVA handoff panels present')
            log('VVA_COMPLETE actor='..actor..' id='..vehicle:getId()..' driverSeated='..tostring(vehicle:isDriver(player)))
            Events.OnServerCommand.Remove(receive);state.done=true;return true
        end
        return false
    end
    return state
end
return M
