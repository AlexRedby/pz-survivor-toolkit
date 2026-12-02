"""Remote animation acceptance cannot be supplied by driver or static pose logs."""
from pathlib import Path
import sys
import tempfile
import unittest
from lupa.lua51 import LuaRuntime

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / 'tools'))
from queue_checks.adapters import vehicle_vva_views as adapter

GEOMETRY = ('body:true:1:2,1,4;TireFrontLeft:true:1:1,1,1;TireFrontRight:true:1:1,1,1;'
            'TireRearLeft:true:1:1,1,1;TireRearRight:true:1:1,1,1;Windshield:true:1:1,1,0;'
            'wheels=4;windows=1;panels=')


class VvaViewsTests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.addCleanup(self.temp.cleanup)
        self.root = Path(self.temp.name)
        self.logs = {role: [] for role in ('client1', 'client2', 'server')}
        self.logs['server'].append('VVA_READY id=9 driver=0 peer=1 model=VVA_Vehicles_Pickup')
        for index, (part, opened) in enumerate(adapter.ACTIONS, 1):
            action = 'ISOpenVehicleDoor' if opened == 'true' else 'ISCloseVehicleDoor'
            self.logs['client1'].append(f'VVA_ACTION id=9 index={index} part={part} open={opened} native={action}')
            self.logs['server'].append(f'VVA_AUTHORITY id=9 index={index} part={part} open={opened} actor=0')
            self.logs['client2'].append(f'VVA_REMOTE id=9 index={index} part={part} open={opened} motion=true settled=true')
            for time in (.2, .4):
                self.logs['client2'].append(f'VVA_SAMPLE id=9 index={index} part={part} time={time} duration=1 playing=true ready=true transition=true')
            self.shot('client2', f'vehicle-vva-animation-{index}.png')
            self.shot('client2', f'vehicle-vva-settled-{index}.png')
        self.logs['server'] += ['VVA_STRIPPED id=9 parts=WindowFrontLeft,WindowFrontRight,EngineDoor,DoorFrontLeft,DoorFrontRight engine=true',
                                'VVA_HANDOFF id=9 driverSeated=false engine=true']
        for role in ('client1', 'client2'):
            self.logs[role].append(f'VVA_COMPLETE actor={role} id=9 driverSeated=false')
            for state in (('reload',) if role == 'client1' else ('before', 'after', 'reload')):
                for view in ('cabin', 'engine'):
                    shot = f'vehicle-vva-{state}-{view}.png'
                    removed = 'false' if state == 'before' else 'true'
                    panels = '5' if state == 'before' else '0'
                    self.logs[role].append(f'VVA_VIEW actor={role} id=9 state={state} view={view} removed={removed} '
                                          f'ambient=1 daylight=1 inspectionLights=true shot={shot} geometry={GEOMETRY}{panels}')
                    self.shot(role, shot)

    def shot(self, role, name):
        path = self.root / role / 'Screenshots' / name
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_bytes(b'capture')

    def verify(self):
        for role, lines in self.logs.items():
            (self.root / (role + '-launch.log')).write_text('\n'.join(adapter.MARKER + row for row in lines))
        return adapter.verify_views(self.root)

    def test_accepts_correlated_remote_tracks_and_both_reload_views(self):
        self.assertEqual(self.verify()['issues'], [])

    def test_rejects_reloaded_view_with_unrelated_network_id(self):
        self.logs['client2'] = [line.replace('id=9', 'id=28') if 'state=reload' in line else line
                                for line in self.logs['client2']]
        self.assertTrue(any('mesh geometry' in s for s in self.verify()['issues']))

    def test_static_pose_or_driver_samples_do_not_certify_remote_motion(self):
        for replacement in ('time=0.2', 'playing=false', 'id=10', 'transition=false'):
            original = list(self.logs['client2'])
            self.logs['client2'] = [line.replace('time=0.4', replacement) if 'VVA_SAMPLE' in line else line
                                    for line in original]
            self.assertTrue(any('did not progress' in s for s in self.verify()['issues']))
            self.logs['client2'] = original
        self.logs['client1'] += [line for line in self.logs['client2'] if 'VVA_SAMPLE' in line]
        self.logs['client2'] = [line for line in self.logs['client2'] if 'VVA_SAMPLE' not in line]
        self.assertTrue(any('did not progress' in s for s in self.verify()['issues']))

    def test_negative_animation_keeps_inspection_evidence(self):
        self.logs['client2'] = [line.replace('motion=true', 'motion=false') for line in self.logs['client2']]
        result = self.verify()
        self.assertTrue(result['issues'])
        self.assertTrue(result['evidence']['views']['client2'])
        self.assertFalse(any('inspection screenshot' in s for s in result['issues']))

    def test_missing_reload_mesh_and_retained_removed_panel_fail(self):
        self.logs['client1'] = [line.replace('Windshield:true', 'Windshield:false').replace('panels=0', 'panels=1')
                                if 'state=reload' in line else line for line in self.logs['client1']]
        self.assertTrue(any('mesh geometry' in s for s in self.verify()['issues']))

    def test_lua_modules_compile_and_observer_never_animates_parts(self):
        lua = LuaRuntime()
        for relative in ('client/VehicleVvaViews.lua', 'server/VehicleVvaViewsServer.lua'):
            source = (ROOT / 'tests/native_queue/vehicle-diagnostics' / relative).read_text()
            lua.execute('assert(loadstring(...))', source)
            self.assertNotIn(':playPartAnim(', source)


if __name__ == '__main__':
    unittest.main()
