import unittest
from pathlib import Path

from lupa.lua51 import LuaRuntime


class VvaParkingTests(unittest.TestCase):
    def test_observer_arms_only_after_projected_position_settles(self):
        lua = LuaRuntime(unpack_returned_tuples=True)
        lua.execute("""
            require = function() end
            now, y, sent = 0, 100, {}
            function getTimestampMs() return now end
            local player = {getUsername=function() return 'client2' end,
                            getVehicle=function() end, hasTimedActions=function() return false end}
            local function noOp() end
            for _, name in ipairs({'setX','setY','setZ','setLastX','setLastY','setNextX','setNextY'}) do
                player[name]=noOp
            end
            function getPlayer() return player end
            function getCell() return {addLamppost=noOp} end
            local channel={isEnableAdmin=noOp,getAdminValue=noOp,setAdminValue=noOp,setEnableAdmin=noOp}
            function getClimateManager() return {getClimateFloat=function() return channel end} end
            ClimateManager={FLOAT_AMBIENT=1,FLOAT_DAYLIGHT_STRENGTH=2,
                FLOAT_NIGHT_STRENGTH=3,FLOAT_FOG_INTENSITY=4,FLOAT_PRECIPITATION_INTENSITY=5}
            IsoLightSource={new=noOp}
            ISUIHandler={allUIVisible=false}
            lightsFixtureCamera=noOp
            Vector3f={new=function() return {x=noOp,y=noOp} end}
            ISTimedActionQueue = {getTimedActionQueue=function() return {queue={}} end}
            Events = {OnServerCommand={Add=function(f) receive=f end}}
            function sendClientCommand(module, command) table.insert(sent, command) end
            function vvaFixturePartPose() return 'ready=true playing=false' end
            car = {getX=function() return 100 end, getY=function() return y end, getZ=function() return 0 end,
                   getWorldPos=noOp,
                   getId=function() return 3 end, getCurrentSpeedKmHour=function() return 10 end,
                   getScript=function() return {getFullName=function() return 'Base.PickUpTruck' end} end}
        """)
        source = Path(__file__).resolve().parents[1] / 'tests/native_queue/vehicle-diagnostics/client/VehicleVvaViews.lua'
        lua.globals().views = lua.execute(source.read_text())
        lua.execute("""
            state = views.start(car, function() end)
            state.tick()
            now=1000; y=101; state.tick()
            now=2000; state.tick(); assert(#sent == 0)
            now=2300; state.tick(); state.tick(); assert(#sent == 1 and sent[1]=='ready')
            receive('VehicleVvaViews','phase',{id=3,index=1,part='DoorFrontLeft',open=true,phase='action'})
            state.tick(); state.tick(); assert(#sent == 2 and sent[2]=='observing')
            y=102; assert(not pcall(state.tick))
        """)
