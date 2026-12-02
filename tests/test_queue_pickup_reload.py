"""A frozen render or an unstreamed vehicle cannot qualify the SP reload case."""
import json
from pathlib import Path
import tempfile
import unittest

from lupa.lua51 import LuaRuntime

from tools.queue_checks.adapters import vehicle_lights, vehicle_pickup_reload as reload

FIXTURE = Path(__file__).parent / 'native_queue/vehicle-lights'


def lighting_runtime():
    lua = LuaRuntime()
    lua.globals().fixture_api = lua.execute((FIXTURE / 'shared/VehicleLightsFixture.lua').read_text())
    lua.execute('''
    sources={};expired={}
    cell={getLamppostPositions=function()return {contains=function(self,source)return sources[source]==true end}end,
      addLamppost=function(self,source)sources[source]=true end,
      removeLamppost=function(self,source)expired[source]=true end}
    getCell=function()return cell end
    IsoLightSource={new=function(x,y,z)return {x=x,y=y,z=z}end}
    car={getX=function()return 4 end,getY=function()return 6 end,getZ=function()return 0 end,
      isEngineRunning=function()return true end,getHeadlightsOn=function()return true end,getDriver=function()return nil end}
    ''')
    return lua


class PickupReloadTests(unittest.TestCase):
    def setUp(self):
        temporary = tempfile.TemporaryDirectory()
        self.addCleanup(temporary.cleanup)
        self.root = Path(temporary.name)
        shots = self.root / 'client1/Screenshots'
        shots.mkdir(parents=True)
        self.rows = []
        def observe(label, stage, after=False):
            row = dict(sql=19, stage=stage, identity=True, dbLoaded=True, sameInstance=not after,
                       witnessedUnload=after, geometryReady=True, lampsReady=True, panels=[])
            self.rows.append(reload.MARKER + label + ' probe=' + json.dumps(row))
        self.rows.append(reload.MARKER + 'PICKUP_PARTS removed=WindowFrontLeft,DoorFrontLeft retained=WindowFrontRight,DoorFrontRight,EngineDoor open=DoorFrontRight,EngineDoor nativeUninstallCallback=true')
        observe('PICKUP_BASELINE sql=19', 'before')
        for state in ('before', 'after'):
            if state == 'after':
                observe('PICKUP_STREAM depart sql=19', 'depart')
                away = dict(sql=19, unloaded=True, squareAbsent=True, chunkAbsent=True, cellAbsent=True,
                            dbLoaded=False, witnessedUnload=True)
                self.rows.append(reload.MARKER + 'PICKUP_STREAM away sql=19 probe=' + json.dumps(away))
                observe('PICKUP_STREAM return sql=19', 'return', after=True)
            for view in reload.VIEWS:
                stage = state + '-' + view
                shot = 'vehicle-pickup-reload-' + stage + '.png'
                (shots / shot).touch()
                inspection = 'false' if view == 'beam' else 'true'
                observe(f'PICKUP_VIEW state={state} view={view} sql=19 inspectionLights={inspection} '
                        f'engine=true headlights=true unoccupied=true shot={shot}', stage, state == 'after')
        self.rows += [reload.MARKER + line for line in
                      ('PICKUP_RELOADED sql=19 engine=true headlights=true unoccupied=true logical=true',
                       'PICKUP_SCENARIO_RECORDED sql=19 verdict=external-verifier before=true after=true',
                       'RESTORED queueDrained=true settings=true ownedVehicleRemoved=true position=true', 'COMPLETE pickup-reload')]

    def test_requires_full_cycle_and_fresh_instance(self):
        text = '\n'.join(self.rows)
        self.assertEqual(reload.verify_reload(self.root, text)['issues'], [])
        incomplete = text.replace('"geometryReady": true', '"geometryReady": false', 1)
        self.assertIn('initial pickup models', ' '.join(reload.verify_reload(self.root, incomplete)['issues']))
        for old, new in (('"chunkAbsent": true', '"chunkAbsent": false'), ('"sameInstance": false', '"sameInstance": true'),
                         ('"sql": 19', '"sql": 7'), ('"geometryReady": true', '"geometryReady": false'),
                         ('"lampsReady": true', '"lampsReady": false'), ('inspectionLights=false', 'inspectionLights=true'),
                         ('"panels": []', '"panels": [{"part": "DoorFrontLeft", "ghost": true}]')):
            with self.subTest(field=old):
                self.assertTrue(reload.verify_reload(self.root, text.replace(old, new))['issues'])
        (self.root / 'client1/Screenshots/vehicle-pickup-reload-after-beam.png').unlink()
        self.assertTrue(reload.verify_reload(self.root, text)['issues'])

    def test_standalone_case_uses_screenshots_and_requires_vva(self):
        mods = vehicle_lights.definitions()['vehicle-lights']['default_mods'] + ['VanillaVehiclesAnimated', 'AnimatedVehiclePartsFix']
        selection = dict(cases=['pickup-reload'], kind='sp', mode='toolkit', clients=1, languages=['EN'], mods=mods, options={})
        vehicle_lights.validate(selection)
        with self.assertRaises(ValueError):
            vehicle_lights.validate(dict(selection, mods=mods[:-1]))
        with self.assertRaises(ValueError):
            vehicle_lights.validate(dict(selection, kind='mp', options={'mp_host': True}))

    def test_inspection_tracks_every_expired_source_until_native_removal(self):
        lua = lighting_runtime()
        lua.execute('''
        rig=fixture_api.newInspectionLights()
        assert(rig:ready(false) and not rig:ready(true))
        rig:set(car,true);assert(rig:ready(true))
        first=rig.active.sources
        rig:set(car,true);second=rig.active.sources
        assert(not rig:ready(true)) -- first view's sources still light the world
        rig:set(car,false)
        assert(not rig:ready(false)) -- keep both retired rigs, not just the last one
        for _,source in ipairs(second)do sources[source]=nil end
        assert(not rig:ready(false))
        for _,source in ipairs(first)do sources[source]=nil end
        assert(rig:ready(false) and #rig.retired==0)
        ''')

    def test_pickup_waits_for_removed_inspection_sources_and_fresh_render_frames(self):
        lua = lighting_runtime()
        lua.execute('''
        now=0;getTimestampMs=function()return now end
        package.preload.QueueTestSelection=function()return {kind='sp',cases={'pickup-reload'}}end
        package.preload.VehicleLightsFixture=function()return fixture_api end
        package.preload['Vehicles/TimedActions/ISOpenVehicleDoor']=function()return {}end
        package.preload['Vehicles/TimedActions/ISExitVehicle']=function()return {}end
        package.preload.QueuePreflight=function()return {
          onGameStart=function()end,onTick=function(events,fn)OnTick=fn end}end
        Events={OnPostUIDraw={Add=function()end}}
        isClient=function()return false end;isServer=isClient
        print=function()end
        function up(fn,name,value,set)
         for i=1,100 do local key,v=debug.getupvalue(fn,i);if not key then break end
          if key==name then if set then debug.setupvalue(fn,i,value)end;return v end
         end;error('missing '..name)
        end
        shots=0;getCore=function()return {TakeFullScreenshot=function()shots=shots+1 end}end
        pickupReloadRendered=function()return true end;pickupReloadReady=pickupReloadRendered
        pickupReloadObserve=function()return '{}' end
        ClimateManager={FLOAT_AMBIENT=1,FLOAT_DAYLIGHT_STRENGTH=2,FLOAT_NIGHT_STRENGTH=3,
          FLOAT_FOG_INTENSITY=4,FLOAT_PRECIPITATION_INTENSITY=5,FLOAT_CLOUD_INTENSITY=6}
        climate={};climateWrites=0
        getClimateManager=function()return {getClimateFloat=function(self,i)return {
          setAdminValue=function(self,v)climate[i]=v;climateWrites=climateWrites+1 end,setEnableAdmin=function()end}end}end
        getGameTime=function()return {setTimeOfDay=function(self,v)time=v end}end
        ''')
        lua.execute((FIXTURE / 'client/VehiclePickupReload.lua').read_text())
        lua.execute('''
        tick=up(OnTick,'tick');viewTick=up(tick,'viewTick')
        up(viewTick,'car',car,true);up(viewTick,'sql',19,true)
        up(viewTick,'panelChecks',function()return true end,true)
        prepare=up(tick,'prepareView');inspect=up(prepare,'inspection')
        up(tick,'night')()
        assert(time==2 and climate[1]==0 and climate[2]==0 and climate[3]==1)
        writes=climateWrites
        inspect(true);inspect(false)
        assert(climateWrites==writes) -- panel views never change global daylight
        up(viewTick,'view',{label='after',index=3,since=0,drawAfter=0},true)
        state=VehiclePickupReloadFixture
        now=10000;state.draws=1;assert(not viewTick({}) and shots==0)
        for source in pairs(expired)do sources[source]=nil end
        now=20000;assert(not viewTick({}) and shots==0) -- removal starts a new render observation
        now=22000;assert(not viewTick({}) and shots==0) -- time without fresh frames cannot pass
        state.draws=2;assert(not viewTick({}) and shots==0)
        state.draws=3;assert(viewTick({}) and shots==1)
        ''')
