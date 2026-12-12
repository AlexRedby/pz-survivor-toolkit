"""A captured Host run requires movement, timing and actual accepted vehicle packets."""
from pathlib import Path
import csv
import sys
import tempfile
import unittest
ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / 'tools'))
from queue_checks.adapters import host_driving as adapter

class HostDrivingTests(unittest.TestCase):
    def setUp(self):
        temporary = tempfile.TemporaryDirectory()
        self.addCleanup(temporary.cleanup)
        self.root = Path(temporary.name)
        self.selection = dict(cases=['driving-muldraugh'], kind='mp', mode='toolkit', clients=1,
            languages=['EN'], mods=['ZombieBuddy','PZToolkitJavaPatches','PZSurvivorToolkit','Navigator'],
            resources={'exclusive': True}, options={'mp_host': True})
        for side in ('client', 'server'):
            anchors = ''.join('[HOST_DRIVE] CLOCK side='+side+' event='+event+' before_ns=100 wall_ms=1000 after_ns=110 pid=42 thread=1\n'
                for event in ('begin','phase-2','phase-3','phase-4','finish'))
            if side == 'client':
                anchors += '[HOST_DRIVE] NAVIGATOR ready=true t=950 wait_ms=2500\n'
                anchors += '[HOST_DRIVE] SCENE t=1100 phase=driving visible=20 navigatorReady=true\n'
                anchors += ''.join('[HOST_DRIVE] SAMPLE t='+str(1000+i*100)+' phase=driving vehicle=7 driver=0 pos=10594,'+str(10650-i*50)+' speed=90\n' for i in range(11))
                anchors += '[HOST_DRIVE] COMPLETE driving-muldraugh client1\n'
            stages = ['logic', 'on_tick', 'render', 'cell', 'chunk'] if side == 'client' else ['chunk']
            if side == 'client': anchors += '[HOST_DRIVE] CALLBACKS observed=123\n'
            anchors += f'[HOST_DRIVE] CSV side={side} path=test overflow=false\n'
            anchors += f'[HOST_DRIVE] STAGES rows={len(stages)} afterBrakingOpen=1 cleanVisits=0 dropped=0\n'
            cache = self.root / 'client1'
            cache.mkdir(exist_ok=True)
            (cache / f'host-stages-{side}.csv').write_text('stage,start_ns,end_ns\n' +
                ''.join(f'{name},1000,2000\n' for name in stages))
            # Only the chunk framing is tested here.
            chunk = b'FLR\0' + bytes(4) + (80).to_bytes(8, 'big') + bytes(64)
            (cache / f'host-drive-{side}.jfr').write_bytes(chunk * 2)
            (self.root / ('client1-launch.log' if side=='client' else 'server-launch.log')).write_text(anchors)
            path = self.root / 'client1' / ('host-drive-'+side+'.csv');path.parent.mkdir(exist_ok=True)
            with path.open('w') as stream:
                writer = csv.writer(stream)
                writer.writerow('channel phase start_ns end_ns cpu_start_ns cpu_end_ns wall_ms x y speed_kmh'.split())
                for channel in (('game','game_interval','world','swap','tick') if side=='client' else ('world','tick')):
                    for i in range(15):writer.writerow([channel,2,i*1000,(i+1)*1000,0,500,1000,10594,10500,90])
            path = self.root / 'client1/Logs/PZToolkitVehicleTrace' / side / 'vehicle-sync.log'
            path.parent.mkdir(parents=True)
            event = 'send' if side=='client' else 'receiveServer'
            packets = ''.join('[VEHICLE_SYNC] t='+str(1000+i*100)+' side='+side+' event='+event+' vehicle=7 local=0 driver=0 owner=0 auth=Local pos=10594,'+str(10650-i*50)+',0 sample=10594,'+str(10650-i*50)+' allowed=true\n' for i in range(11))
            path.write_text('[VEHICLE_SYNC] t=999 event=session state=active\n'+packets+'[VEHICLE_SYNC] t=2100 event=session state=off\n')
    def verify(self): return adapter.verify(self.root,self.selection,{})
    def test_real_capture_shape_passes(self):
        adapter.validate(self.selection)
        self.assertEqual(self.verify()['issues'],[])
    def test_lighting_observer_is_opt_in(self):
        self.selection['options']['lighting_probe'] = 'false'
        with self.assertRaisesRegex(ValueError, 'boolean'):
            adapter.validate(self.selection)
        self.selection['options']['lighting_probe'] = True
        self.assertTrue(any('lighting probe' in i for i in self.verify()['issues']))

    def test_lighting_requires_complete_paired_observations(self):
        log = ('[HOST_DRIVE] LIGHTING rows=2 eligible=2 events=8 observer_ns=14 limitedRows=0 '
               'errors=0 orphaned=0 visibleHooks=2 classHooks=2 floorHooks=2 drawHooks=2\n')
        cache = self.root / 'client1'
        (cache / 'host-stages-client.csv').write_text(
            'stage,dirty_mask,chunk_x,chunk_y,level,fbo_bottom,fbo_top,start_ns,end_ns,cpu_ns\n'
            'bake,33,1,2,0,0,0,100,200,40\nbake,32,1,2,0,0,0,1100,1200,40\n'
            'bake,32,1,2,0,0,0,2100,2200,42\n')
        row = dict(frame=22, player=0, zoom_bits=1075838976, chunk_identity=45, loaded_frame=0,
                   bake_token=2, flags=1, observer_ns=7, chunk_x=1, chunk_y=2,
                   level=0, fbo_bottom=0, fbo_top=0)
        for key in ('visible', 'class_objects', 'class_result', 'floor_call', 'floor_tile'):
            row.update({key + suffix: 1 for suffix in ('_count', '_a', '_b')})

        def observe(**changes):
            with (cache / 'host-lighting-client.csv').open('w', newline='') as stream:
                writer = csv.DictWriter(stream, row.keys())
                writer.writeheader()
                writer.writerow(row)
                writer.writerow({**row, 'bake_token': 3, 'frame': 23, **changes})
            return adapter._lighting(cache, log)

        comparison = observe()['comparison']
        self.assertEqual((comparison['pairs'], comparison['matched'], comparison['matched_bake_cpu_ns']), (1, 1, 42))
        self.assertEqual(observe(visible_a=2)['comparison']['visibility_changes'], 1)
        self.assertEqual(observe(class_result_b=2)['comparison']['classification_changes_on_same_inputs'], 1)
        for change in (dict(loaded_frame=12), dict(chunk_identity=46), dict(zoom_bits=1)):
            with self.subTest(change=change), self.assertRaisesRegex(ValueError, 'No comparable'):
                observe(**change)
        for change in (dict(bake_token=1), dict(flags=5), dict(observer_ns=6), dict(chunk_identity=''),
                       dict(class_objects_count=2), dict(floor_tile_count=0), dict(level=1)):
            with self.subTest(change=change), self.assertRaises((ValueError, KeyError)):
                observe(**change)

    def test_inactive_callback_hook_fails(self):
        path = self.root / 'client1-launch.log'
        path.write_text(path.read_text().replace('observed=123', 'observed=0'))
        self.assertIn('Missing client OnTick callback observations', self.verify()['issues'])

    def test_truncated_server_recording_fails(self):
        path = self.root / 'client1/host-drive-server.jfr'
        path.write_bytes(path.read_bytes()[:-1])
        self.assertIn('Missing or truncated server Host JFR', self.verify()['issues'])

    def test_stages_outside_motion_do_not_count(self):
        path = self.root / 'client1/host-stages-client.csv'
        path.write_text(path.read_text().replace('render,1000,2000', 'render,15000,18000'))
        self.assertIn('Missing or incomplete client Host driving stages', self.verify()['issues'])

    def test_overflow_fails_even_with_enough_samples(self):
        path = self.root / 'server-launch.log'
        path.write_text(path.read_text().replace('overflow=false', 'overflow=true'))
        self.assertIn('Missing or overflowed server Host timing buffer', self.verify()['issues'])

    def test_missing_navigator_rejected_before_launch(self):
        with self.assertRaises(ValueError):
            adapter.validate(dict(self.selection, mods=[m for m in self.selection['mods'] if m != 'Navigator']))

    def test_route_requires_navigator_before_and_during_motion(self):
        path = self.root / 'client1-launch.log'
        original = path.read_text()
        for old, new in [('t=950', 't=1500'), ('SCENE t=1100', 'SCENE t=900'),
                         ('wall_ms=1000', 'wall_ms=940'), ('navigatorReady=true', ''),
                         ('navigatorReady=true', 'navigatorReady=false'), ('wait_ms=2500', 'wait_ms=50')]:
            with self.subTest(new=new):
                path.write_text(original.replace(old, new))
                self.assertIn('Missing sustained Navigator readiness before and during Host drive', self.verify()['issues'])

    def test_static_car_fails(self):
        path=self.root/'client1-launch.log';path.write_text(path.read_text().replace('pos=10594,10150','pos=10594,10650'))
        self.assertTrue(self.verify()['issues'])
    def test_foreign_server_vehicle_fails(self):
        path=self.root/'client1/Logs/PZToolkitVehicleTrace/server/vehicle-sync.log'
        path.write_text(path.read_text().replace('vehicle=7','vehicle=8'))
        self.assertTrue(self.verify()['issues'])
    def test_server_ticks_cannot_replace_world_updates(self):
        path=self.root/'client1/host-drive-server.csv'
        path.write_text(path.read_text().replace('world,','tick,'))
        self.assertTrue(self.verify()['issues'])
    def test_exclusive_required(self):
        with self.assertRaises(ValueError):adapter.validate(dict(self.selection,resources={}))

if __name__ == '__main__':unittest.main()
