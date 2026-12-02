-- Only fixture preparation/removal changes authority state here. Tested door
-- changes must arrive from the driver's native timed-action/network path.
local M = {}
local module = 'VehicleVvaViews'
local actions = {{part='DoorFrontLeft',open=true},{part='DoorFrontLeft',open=false},
                 {part='EngineDoor',open=true},{part='EngineDoor',open=false}}
local doors = {'EngineDoor','DoorFrontLeft','DoorFrontRight'}
-- Native mechanics requires removing the glass before removing its door.
local removed = {'WindowFrontLeft','WindowFrontRight','EngineDoor','DoorFrontLeft','DoorFrontRight'}
function M.install(options)
    local state = {ready={},phase='waiting',index=0}
    local log = options.log or function(text) print('[VEHICLE_DIAGNOSTICS] '..text) end
    local function owned(args)
        local v = assert(options.vehicle(), 'VVA owned vehicle missing')
        assert(v:getId() == args.id and v:getScript():getFullName() == 'Base.PickUpTruck', 'VVA vehicle identity differs')
        if state.parkX then
            assert((v:getX()-state.parkX)^2+(v:getY()-state.parkY)^2 < .25, 'VVA parked vehicle changed position')
        end
        return v
    end
    local function send(phase, extra)
        state.phase=phase;state.since=getTimestampMs()
        local args=extra or {};args.id=state.vehicle:getId();args.phase=phase;args.index=state.index
        for _,p in pairs(state.ready) do sendServerCommand(p,module,'phase',args) end
    end
    local function nextAction()
        state.index=state.index+1
        local action=actions[state.index]
        if action then send('action',{part=action.part,open=action.open})
        else
            assert(not state.ready.client1:getVehicle(), 'VVA driver must be outside for removal')
            for _,id in ipairs(removed) do
                local part=assert(state.vehicle:getPartById(id))
                local item=assert(part:getInventoryItem(), 'VVA physical panel already absent '..id)
                part:setInventoryItem(nil)
                local uninstall=part:getTable('uninstall')
                if uninstall and uninstall.complete then
                    VehicleUtils.callLua(uninstall.complete,state.vehicle,part,item)
                end
                state.vehicle:transmitPartItem(part)
            end
            state.vehicle:updatePartStats();state.vehicle:doDamageOverlay()
            log('VVA_STRIPPED id='..state.vehicle:getId()..' parts='..table.concat(removed,',')
                ..' engine='..tostring(state.vehicle:isEngineRunning()))
            send('after')
        end
    end
    Events.OnClientCommand.Add(function(source,command,player,args)
        if source ~= module or state.failed then return end
        local ok,err=pcall(function()
            local v=owned(args)
            local actor=player:getUsername()
            assert(actor == 'client1' or actor == 'client2', 'VVA unexpected actor')
            if command == 'ready' then
                assert(state.phase == 'waiting' and not state.ready[actor], 'VVA duplicate/late ready')
                state.ready[actor]=player;state.vehicle=v
                if not state.ready.client1 or not state.ready.client2 then return end
                state.parkX,state.parkY=v:getX(),v:getY()
                assert(v:isDriver(state.ready.client1) and not state.ready.client2:getVehicle(), 'VVA role occupancy differs')
                local peer=state.ready.client2
                assert((peer:getX()-v:getX())^2+(peer:getY()-v:getY())^2 < 225, 'VVA observer not near vehicle')
                for _,id in ipairs(doors) do
                    local part=assert(v:getPartById(id));assert(part:getInventoryItem() and part:getDoor(), 'VVA physical panel missing '..id)
                    part:getDoor():setLocked(false);part:getDoor():setOpen(false);v:transmitPartDoor(part)
                end
                log('VVA_READY id='..v:getId()..' driver='..state.ready.client1:getOnlineID()..' peer='..peer:getOnlineID()..' model='..v:getScript():getModel():getFile())
                send('before')
            elseif command == 'before' then
                assert(actor == 'client2' and state.phase == 'before', 'VVA premature before view')
                nextAction()
            elseif command == 'observing' then
                assert(actor == 'client2' and state.phase == 'action' and args.index == state.index, 'VVA observer not armed')
                sendServerCommand(state.ready.client1,module,'act',{id=v:getId(),index=state.index})
            elseif command == 'actionDone' then
                assert(actor == 'client1' and state.phase == 'action' and args.index == state.index, 'VVA action identity differs')
                local action=actions[state.index]
                local door=v:getPartById(action.part):getDoor()
                -- Packets can arrive before the dedicated timed-action completion.
                if door:isOpen() ~= action.open then return end
                assert(state.index <= 2 and v:isDriver(player) or state.index > 2 and not player:getVehicle(), 'VVA action actor occupancy differs')
                log('VVA_AUTHORITY id='..v:getId()..' index='..state.index..' part='..action.part..' open='..tostring(action.open)..' actor='..player:getOnlineID())
                send('settling',{part=action.part,open=action.open})
            elseif command == 'actionObserved' then
                assert(actor == 'client2' and state.phase == 'settling' and args.index == state.index, 'VVA observer phase differs')
                assert(not player:getVehicle(), 'VVA observer entered vehicle')
                nextAction()
            elseif command == 'after' then
                assert(actor == 'client2' and state.phase == 'after', 'VVA premature after view')
                for _,id in ipairs(removed) do assert(not v:getPartById(id):getInventoryItem(), 'VVA removed part returned') end
                log('VVA_HANDOFF id='..v:getId()..' driverSeated=false engine='..tostring(v:isEngineRunning()))
                send('complete')
            else error('VVA unknown command '..tostring(command)) end
        end)
        if not ok then
            state.failed=true;log('FAIL vva-server '..tostring(err))
            for _,p in pairs(state.ready) do sendServerCommand(p,module,'failed',{id=state.vehicle and state.vehicle:getId() or args.id,reason=tostring(err)}) end
        end
    end)
    return state
end
return M
