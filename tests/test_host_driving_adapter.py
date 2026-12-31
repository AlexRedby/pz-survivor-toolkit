"""A captured Host run requires movement, timing and actual accepted vehicle packets."""
from pathlib import Path
import csv
import sqlite3
import copy
from unittest.mock import patch
import sys
import tempfile
import unittest
ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / 'tools'))
from queue_checks.adapters import host_driving as adapter, host_pacing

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
                anchors = anchors.replace('[HOST_DRIVE] CLOCK side=client event=phase-2',
                    '[HOST_DRIVE] BEGIN side=client population=native zoom=2.5\n[HOST_DRIVE] CLOCK side=client event=phase-2')
                anchors += '[HOST_DRIVE] NAVIGATOR ready=true t=950 wait_ms=2500\n'
                anchors += '[HOST_DRIVE] SCENE t=1100 phase=driving visible=20 navigatorReady=true\n'
                anchors += ''.join('[HOST_DRIVE] SAMPLE t='+str(1000+i*100)+' phase=driving vehicle=7 driver=0 pos=10594,'+str(10650-i*50)+' speed=90 zoom=2.5\n' for i in range(11))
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
        result = self.verify()
        self.assertEqual(result['issues'], [])
        pacing = result['evidence']['timing']['client']['swap_pacing']
        self.assertEqual(pacing['driving']['intervals'], 14)
        self.assertEqual(pacing['fast']['long_count'], 0)
        self.assertEqual(len(pacing['slowest_fast']), 10)
        first = pacing['slowest_fast'][0]
        self.assertEqual(first['start_ns'], 1000)
        self.assertEqual(first['frame_steps'][0]['frame_cpu_ns'], 500)
        self.assertEqual(first['inclusive_stages']['cell'],
                         dict(overlap_ns=1000, full_calls=1, clipped_calls=0, full_cpu_ns=None))
        self.assertNotIn('swap_pacing', result['evidence']['timing']['server'])

    def record_route(self, *, partial=False, finish=65):
        self.selection['options']['driving_traffic'] = 'controlled'
        receipt = '[HOST_DRIVE] TRAFFIC mode=controlled carSpawnRate=1\n'
        server = self.root / 'server-launch.log'
        server.write_text(receipt + server.read_text())
        path = self.root / 'client1-launch.log'
        log = path.read_text().replace('side=client population=', 'side=client vehicle=7 driver=0 x=10594 y=10650 population=')
        log = log.replace('event=phase-3 before_ns=100 wall_ms=1000 after_ns=110',
                          'event=phase-3 before_ns=15100 wall_ms=1750 after_ns=15110')
        if partial:
            log = ''.join(line for line in log.splitlines(True)
                          if 'SAMPLE t=' not in line or int(line.split('SAMPLE t=')[1].split()[0]) <= 1500)
        if partial or finish < 30:
            log = log.replace('COMPLETE driving-', 'PARTIAL driving-')
        progress, speed, reason, slow = (255, .4, 'low_speed', 5000) if partial else (500, finish, 'distance', 0)
        end = (f'[HOST_DRIVE] ROUTE reason={reason} target=500 progress={progress} speed={speed} '
               f'elapsed_ms=30000 slow_ms={slow}\n')
        path.write_text(receipt + end + log)
        csv_path = self.root / 'client1/host-drive-client.csv'
        with csv_path.open() as stream:
            rows = list(csv.DictReader(stream))
        for channel in ('tick', 'game'):
            for i, row in enumerate(r for r in rows if r['channel'] == channel):
                row.update(y=str(10650 - min(20 * i, progress)), wall_ms=str(1000 + i * 50))
        rows.append(dict(row, channel='tick', phase='3', start_ns='15000', end_ns='16000', speed_kmh=speed, y=10650-progress))
        with csv_path.open('w') as stream:
            writer = csv.DictWriter(stream, fieldnames=rows[0])
            writer.writeheader()
            writer.writerows(rows)
        return path

    def test_legacy_reconstruction_rejects_missing_release_or_unrelated_speed_and_trace(self):
        import compare_host_drives as matching
        import json
        self.record_route(partial=True)
        evidence = json.loads(json.dumps(self.verify()['evidence']))
        evidence['start'] = dict(y=10650)
        original = evidence['motion'].pop('sectors')

        def load():
            return matching._reconstruct(self.root, evidence)['sectors']

        self.assertEqual(load(), original)
        path = self.root / 'client1/host-drive-client.csv'
        lines = path.read_text().splitlines(True)
        first = next(i for i, line in enumerate(lines) if line.startswith('tick,2,'))
        path.write_text(''.join(lines[:first] + lines[first+1:]))
        with self.assertRaisesRegex(ValueError, 'tick across Host phase 2'):
            load()
        sample = lines[first+6]
        path.write_text(''.join(lines).replace(sample, sample.replace(',90\n', ',9\n')))
        with self.assertRaisesRegex(ValueError, 'client frame samples'):
            load()
        path.write_text(''.join(lines))
        trace = self.root / 'client1/Logs/PZToolkitVehicleTrace/client/vehicle-sync.log'
        trace.write_text(trace.read_text().replace('t=999 event=session', 't=1001 event=session'))
        with self.assertRaisesRegex(ValueError, 'span the original drive'):
            load()

    def test_fast_finish_is_eligible_for_whole_route_analysis(self):
        self.record_route(finish=30)
        result = self.verify()
        self.assertEqual(result['issues'], [])
        self.assertTrue(result['evidence']['motion']['full_route'])
        self.assertFalse(result['outcomes'][0]['outcome']['partialCoverage'])

    def test_slow_finish_keeps_distance_but_only_qualifies_for_section_analysis(self):
        path = self.record_route(finish=26)
        result = self.verify()
        self.assertEqual(result['issues'], [])
        motion = result['evidence']['motion']
        self.assertTrue(motion['reached_target'])
        self.assertEqual((motion['full_route'], motion['end_speed_kmh']), (False, 26))
        self.assertTrue(motion['primary_available'])
        self.assertTrue(result['outcomes'][0]['outcome']['partialCoverage'])
        log = path.read_text()
        for changed in (log.replace('PARTIAL', 'COMPLETE'), log.replace('speed=26 elapsed', 'speed=24 elapsed')):
            path.write_text(changed)
            self.assertTrue(self.verify()['issues'])

    def test_blocked_drive_closes_both_traces_without_claiming_full_coverage(self):
        path = self.record_route(partial=True)
        result = self.verify()
        self.assertEqual(result['issues'], [])
        row = result['outcomes'][0]
        self.assertEqual(row['status'], 'captured')
        self.assertTrue(row['outcome']['partialCoverage'])
        self.assertFalse(result['evidence']['motion']['full_route'])
        from queue_checks import report
        summary = report.summary(dict(status='needs-review', execution=dict(status='completed'),
            functional=dict(result, clients={}, status='captured'), runtime=dict(roles={}, status='clean'),
            provenance=dict(verified=True, issues=[])))
        self.assertIn('Host drive partial, controlled traffic, low_speed at 255.0 tiles', summary)
        self.assertIn('primary section eligible', summary)
        log = path.read_text()
        self.assertTrue(adapter.complete(self.selection, 'client1', log))
        for changed in (log.replace('PARTIAL', 'COMPLETE'), log.replace('slow_ms=5000', 'slow_ms=4999'),
                        log.replace('reason=low_speed', 'reason=time_limit'), log.replace('ROUTE ', 'MISSING '),
                        log.replace('carSpawnRate=1', 'carSpawnRate=3'), log.replace('dropped=0', 'dropped=1'),
                        log + '[HOST_DRIVE] COMPLETE driving-muldraugh client1\n'):
            path.write_text(changed)
            self.assertTrue(self.verify()['issues'])
        path.write_text(log)
        (self.root / 'client1/host-drive-server.jfr').unlink()
        self.assertTrue(self.verify()['issues'])

    def test_fixed_section_includes_entire_slow_swap_and_detects_contact(self):
        from queue_checks.adapters import host_motion
        rows = []
        for i in range(13):
            for channel in ('tick', 'swap'):
                rows.append(dict(channel=channel, phase='2', y=1000-i*20, wall_ms=1000+i*100,
                                 start_ns=i*100_000_000, end_ns=(i+1)*100_000_000,
                                 speed_kmh=5 if i==7 else 70))
        trace = ('[VEHICLE_SYNC] t=1750 side=client event=owner vehicle=8 local=0 driver=-1 '
                 'owner=0 auth=LocalCollide pos=10,850,0 nextOwner=0\n')
        result = host_motion.windows(rows, trace, '7', '0', 1000)
        self.assertFalse(result['primary_available'])
        release = trace.replace('t=1750', 't=995')
        early = host_motion.windows(rows, release, '7', '0', 1000, started_ms=990)
        self.assertFalse(any(s['steady'] for s in early['sectors']))
        self.assertEqual(result['first_local_collide']['vehicle'], '8')
        self.assertEqual([w['contact'] for w in result['windows']], [False, True, True])
        window = result['windows'][-1]
        self.assertEqual((window['through_tiles'], window['swaps']['long_count']), (200, 7))
        self.assertAlmostEqual(window['fast_fraction'], 6/7)
        with self.assertRaises(ValueError):
            host_motion.windows(rows[:6]+rows[8:], trace, '7', '0', 1000)

    def test_long_edges_late_swaps_and_late_road_gaps(self):
        from queue_checks.adapters import host_motion
        # Tick crossings at 400 and 1100 ms. Only 100 ms are fully inside.
        ticks = [dict(channel='tick', phase='2', y=1000-i*20, wall_ms=1000+i*100, speed_kmh=70,
                      start_ns=i*100_000_000, end_ns=(i+1)*100_000_000) for i in range(13)]

        def measure(times):
            swaps = [dict(channel='swap', phase='2', start_ns=a*1_000_000, end_ns=b*1_000_000)
                     for a, b in zip(times, times[1:])]
            return host_motion.windows(ticks + swaps, '', '7', '0', 1000)

        result = measure([0, 100, 700, 800, 1200])
        self.assertFalse(result['primary_available'])
        w = result['windows'][-1]
        self.assertEqual([s['overlap_ns'] for s in w['edge_swaps']], [300_000_000, 300_000_000])
        self.assertEqual(w['long_overlap_fraction'], 1)
        self.assertAlmostEqual(w['complete_fraction'], 1/7)
        self.assertFalse(measure(range(400, 1200, 10))['primary_available'])
        self.assertFalse(measure(range(0, 1100, 10))['primary_available'])
        ticks[-1]['y'] = 698
        result = measure(range(0, 1200, 10))
        self.assertEqual(result['missed_checkpoint'], 250)
        self.assertTrue(result['primary_available'])
        ticks[6]['speed_kmh'] = 0
        ticks[7]['speed_kmh'] = 0
        result = measure(range(0, 1200, 10))
        self.assertFalse(result['primary_available'])
        self.assertEqual(result['windows'][-1]['swaps']['intervals'], 70)

    def test_late_acceleration_and_mid_sector_dips_do_not_discard_later_sectors(self):
        from queue_checks.adapters import host_motion
        ticks = [dict(channel='tick', phase='2', y=1000-i*10, wall_ms=1000+i*10,
                      speed_kmh=47 if i <= 5 else 70, start_ns=i*10_000_000, end_ns=(i+1)*10_000_000)
                 for i in range(31)]
        # One 140 ms stall runs from before 100 tiles to just before 250 tiles.
        times = [0, 10, 60, 100, 240, 260, 310]
        swaps = [dict(channel='swap', phase='2', start_ns=a*1_000_000, end_ns=b*1_000_000)
                 for a, b in zip(times, times[1:])]

        def measure(trace=''):
            return host_motion.windows(ticks + swaps, trace, '7', '0', 1000)

        data = measure()
        self.assertFalse(data['primary_available'])
        sectors = data['sectors']
        self.assertEqual([s['from_tiles'] for s in sectors if s['steady']], [100, 150, 200, 250])
        self.assertEqual([s['long_overlap_ns']//1_000_000 for s in sectors], [10, 50, 50, 30, 0])
        self.assertIsNone(sectors[1]['swaps'])
        self.assertEqual(sectors[1]['long_overlap_fraction'], 1)
        ticks[17]['speed_kmh'] = 59.99
        self.assertEqual([s['from_tiles'] for s in measure()['sectors'] if s['steady']], [100, 200, 250])
        ticks[17]['speed_kmh'] = -70
        self.assertFalse(measure()['sectors'][2]['steady'])
        trace = ('[VEHICLE_SYNC] t=1210 side=client event=owner vehicle=8 local=0 driver=-1 '
                 'owner=-1 auth=Server pos=10,790,0 nextOwner=0 nextAuth=LocalCollide\n')
        self.assertEqual([s['from_tiles'] for s in measure(trace)['sectors'] if s['steady']], [100])

    def test_control_and_contact_flags_belong_to_intervals_ending_at_the_tick(self):
        from queue_checks.adapters import host_motion
        rows = [dict(channel=kind, phase='2', y=1000-i*10, wall_ms=1000+i*10,
                     speed_kmh=70, start_ns=i*10, end_ns=(i+1)*10, drive_flags=0)
                for i in range(16) for kind in ('tick', 'swap')]
        rows[0]['drive_flags'] = 1 | 4 | 8  # Parked before phase 2 began
        rows[10]['drive_flags'] = 1 | 4 | 8
        rows[20]['drive_flags'] = 1 | 2 | 16 | 64 | 256
        rows[22]['drive_flags'] = 16 | 32 | 128

        def measure():
            return host_motion.windows(rows, '', '7', '0', 1000)

        data = measure()
        first, second = [s['signal_ticks'] for s in data['sectors']]
        self.assertEqual(data['signal_ticks']['brake'], 1)
        self.assertEqual(data['drive_intervals'], 15)
        self.assertIsNone(data['slowdown'])
        self.assertEqual({k for k, v in first.items() if v},
                         {'controller', 'gas', 'ahead_check', 'character_contact', 'wheel_prone'})
        self.assertEqual({k for k, v in second.items() if v}, {'ahead_check', 'invalid_ahead', 'wheel_corpse'})
        self.assertTrue(all(s['steady'] for s in data['sectors']))
        for invalid in (-1, 2, 32, 512):
            rows[20]['drive_flags'] = invalid
            with self.assertRaisesRegex(ValueError, 'signals'):
                measure()

    def test_deepest_slowdown_ignores_start_and_counts_only_the_fall(self):
        from queue_checks.adapters import host_motion
        speeds = (0, 15, 60, 39, 68, 61, 43, 9, 12, 65, 30)
        rows = [dict(channel=kind, phase='2', y=1000-i*10, wall_ms=1000+i*10,
                     speed_kmh=speed, start_ns=i*10, end_ns=(i+1)*10,
                     drive_flags=1 | 2 | 16 | 64 if i in (6, 7) else 1 | 4)
                for i, speed in enumerate(speeds) for kind in ('tick', 'swap')]
        dip = host_motion.windows(rows, '', '7', '0', 1000)['slowdown']
        self.assertEqual((dip['from_tiles'], dip['through_tiles'], dip['min_kmh']), (50, 70, 9))
        self.assertEqual(dip['intervals'], 2)
        self.assertEqual(dip['signal_ticks']['character_contact'], 2)
        self.assertEqual(dip['signal_ticks']['brake'], 0)
        for row in rows:
            del row['drive_flags']
        self.assertIsNone(host_motion.windows(rows, '', '7', '0', 1000)['slowdown']['signal_ticks'])
        self.assertIsNone(host_motion.windows(rows[:4], '', '7', '0', 1000)['slowdown'])

    def test_contact_during_speed_loss_is_separate_from_route_eligibility(self):
        from queue_checks.adapters import host_motion
        rows = [dict(channel=kind, phase='2', y=1000-i*20, wall_ms=1000+i*10,
                     speed_kmh=speed, start_ns=i*10, end_ns=(i+1)*10)
                for i, speed in enumerate((20, 70, 65, 12, 8, 15))
                for kind in ('tick', 'swap')]

        def owner(t, car, local=0):
            return (f'[VEHICLE_SYNC] t={t} side=client event=owner vehicle={car} local={local} driver=-1 '
                    'owner=-1 auth=Server pos=10,950,0 nextOwner=0 nextAuth=LocalCollide\n')

        earlier = owner(1019, 8) + owner(1021, 7) + owner(1022, 9, local=1)
        later = owner(1041, 11)
        no_signal = host_motion.windows(rows, earlier + later, '7', '0', 1000)
        self.assertIsNone(no_signal['slowdown']['first_local_collide'])
        trace = earlier + owner(1025, 10) + later
        motion = host_motion.windows(rows, trace, '7', '0', 1000)
        self.assertEqual(motion['first_local_collide']['vehicle'], '8')
        self.assertEqual(motion['slowdown']['first_local_collide'],
                         dict(wall_ms=1025, vehicle='10', x=10., y=950.))
        self.assertTrue(motion['sectors'])
        self.assertEqual(motion['sectors'], no_signal['sectors'])
        # Clock regression invalidates the association, but the monotonic speed data remain useful.
        rows[6]['wall_ms'] = 999
        dip = host_motion.windows(rows, trace, '7', '0', 1000)['slowdown']
        self.assertEqual(dip['min_kmh'], 8)
        self.assertNotIn('first_local_collide', dip)

    def test_only_match_common_sustained_sectors_of_verified_saved_drives(self):
        import compare_host_drives as matching
        import json
        self.record_route(partial=True)
        data = self.verify()
        self.assertEqual(data['issues'], [])
        data.update(status='captured')
        data['evidence']['start'] = dict(token='same-world')
        self.selection['options']['world_template'] = 'seed'
        report = dict(selection=self.selection, functional=data, status='needs-review',
                      execution=dict(status='completed'), runtime=dict(status='clean'),
                      provenance=dict(verified=True), window_size=dict(observed=dict(client1=[1600, 900])))
        path = self.root / 'report.json'

        def read():
            path.write_text(json.dumps(report))
            return matching.capture(self.root)

        first = read()
        parts = data['evidence']['motion']['sectors']
        parts[0]['min_kmh'] = 9  # Even a stale steady flag must not qualify this section.
        parts[1]['mean_kmh'] -= 6
        parts[-1]['long_overlap_fraction'] = 1
        result = matching.compare(first, read())
        self.assertEqual(result['skipped_from_tiles'], [50, 100])
        self.assertEqual(result['matched'][-1]['b']['long_time_fraction'], 1)
        self.assertEqual(result['skipped'][0]['b']['excluded'], ['below_speed_threshold'])
        self.assertEqual(result['skipped'][1]['excluded'], ['mean_speed_difference'])
        self.assertEqual(result['matched_tiles'], (len(parts) - 2) * 50)
        del parts[2:]
        result = matching.compare(first, read())
        self.assertEqual((result['matched_tiles'], result['matched']), (0, []))
        self.assertEqual(result['skipped'][-1]['b']['excluded'], ['missing_section'])
        data['evidence']['motion']['sustained_kmh'] = 40
        with self.assertRaisesRegex(ValueError, 'threshold'):
            read()
        data['evidence']['motion']['sustained_kmh'] = 60
        data['evidence']['start']['token'] = 'other-world'
        with self.assertRaisesRegex(ValueError, 'Saved start'):
            matching.compare(first, read())
        report['provenance']['verified'] = False
        with self.assertRaisesRegex(ValueError, 'verified'):
            read()

    def test_traffic_profile_is_explicit_and_must_match_seed(self):
        for invalid in (False, None, 'off'):
            with self.assertRaisesRegex(ValueError, 'driving_traffic'):
                adapter.validate(dict(self.selection, options=dict(mp_host=True, driving_traffic=invalid)))
        self.selection['options'].update(world_template=str(self.root), driving_traffic='controlled')
        world = dict(source_suite='vehicle-diagnostics', source_cases=['driving-muldraugh'], mp_host=True,
                     roles=['server','client1'], mods=self.selection['mods'])
        with patch('queue_checks.worlds.completed_source_run', return_value=self.root), \
             patch('queue_checks.report.read_json', side_effect=[world, dict(options={})]):
            with self.assertRaisesRegex(ValueError, 'traffic profile differs'):
                adapter._seed(self.selection)

    def test_viewport_must_hold_through_capture_even_if_restored(self):
        path = self.root / 'client1-launch.log'
        clean = path.read_text()
        resize = 'Screen resolution changed from 1600x900 to 1728x1020 fullScreen=false\n'
        path.write_text(resize + clean)
        self.assertEqual(self.verify()['issues'], [])
        phase = '[HOST_DRIVE] CLOCK side=client event=phase-2'
        for bad in (clean.replace(phase, resize + phase, 1),
                    clean.replace(phase, 'Maximum zoom changed\n' + phase, 1),
                    clean.replace('speed=90 zoom=2.5', 'speed=90 zoom=1', 1),
                    clean.replace('speed=90 zoom=2.5', 'speed=90', 1)):
            path.write_text(bad)
            result = self.verify()
            self.assertEqual(result['outcomes'][0]['status'], 'failed')
            self.assertTrue(any('zoom' in issue for issue in result['issues']))

    def test_swap_pacing_excludes_release_and_keeps_threshold_and_speed_boundaries(self):
        rows = []
        start = 0
        for ms, speed in [(500, 70), (50, 60), (51, 59), (80, 65), (19, 62)]:
            end = start + ms * 1_000_000
            rows.append(dict(channel='swap', phase='2', start_ns=start, end_ns=end, speed_kmh=speed))
            start = end
        result = host_pacing.summarize(rows)
        driving = result['driving']
        self.assertEqual((driving['intervals'], driving['long_count'], driving['long_total_ms'],
                          driving['excess_ms'], driving['p99_ms']), (4, 2, 131, 31, 80))
        self.assertAlmostEqual(driving['excess_ms_per_second'], 155)
        fast = result['fast']
        self.assertEqual((fast['intervals'], fast['long_count'], fast['long_total_ms']), (3, 1, 80))
        self.assertIsNone(host_pacing.summarize([dict(row, speed_kmh=40) for row in rows])['fast'])
        with self.assertRaisesRegex(ValueError, 'discontinuous'):
            host_pacing.summarize(rows[:2] + rows[3:])

    def test_sustained_swaps_join_touching_sectors_without_including_a_speed_dip(self):
        from queue_checks.adapters import host_motion
        ms = 1_000_000
        # First-crossing sections [20,60] and [60,100] are both sustained. The
        # next one dips and recovers before the long swap reports its end speed.
        rows = [dict(channel='tick', phase='2', start_ns=(t-10)*ms, end_ns=t*ms,
                     wall_ms=t, speed_kmh=35 if t == 110 else 65, y=1000-y)
                for t, y in [(10, 0), (20, 50), (30, 60), (40, 75), (50, 90), (60, 100),
                             (70, 120), (80, 130), (90, 140), (100, 150), (110, 160),
                             (120, 170), (130, 180), (140, 200)]]
        times = [0, 5, 25, 90, 175]
        rows.extend(dict(channel='swap', phase='2', start_ns=a*ms, end_ns=b*ms, speed_kmh=65)
                    for a, b in zip(times, times[1:]))
        sectors = host_motion.windows(rows, '', '7', '0', 1000)['sectors']
        result = host_pacing.summarize(rows, sectors)
        replay = host_pacing.summarize(rows, sectors, include_sustained_windows=True)
        self.assertEqual(replay.pop('sustained_windows'),
                         [dict(start_ns=25*ms, end_ns=90*ms, from_tiles=50)])
        self.assertEqual(result, replay)
        self.assertEqual(result['fast']['max_ms'], 85)
        self.assertEqual([w['interval_ms'] for w in result['slowest_sustained']], [65])
        self.assertEqual(result['sustained']['intervals'], 1)
        coverage = result['sustained_coverage']
        self.assertEqual(coverage['from_tiles'], [50, 100])
        self.assertEqual(coverage['long_overlap_ns'], 75*ms)
        self.assertEqual([e['overlap_ns'] for e in coverage['edge_swaps']], [5*ms, 10*ms])
        self.assertAlmostEqual(coverage['long_overlap_fraction'], 75/80)
        # One stale steady flag and no fully covered swap. Keep actual edge time.
        sectors[1]['min_kmh'] = 35
        part = host_pacing.summarize(rows, sectors)
        self.assertIsNone(part['sustained'])
        self.assertEqual(part['slowest_sustained'], [])
        self.assertEqual(part['sustained_coverage']['long_overlap_ns'], 35*ms)
        self.assertIsNone(host_pacing.summarize(rows, [])['sustained_coverage']['long_overlap_fraction'])

    def test_swap_cpu_bound_excludes_unsampled_gaps_unknown_steps_and_nested_world(self):
        rows = [dict(channel='swap', phase='2', start_ns=a, end_ns=b, speed_kmh=68)
                for a, b in [(0, 100), (100, 200)]]
        rows.extend(dict(channel=channel, phase='2', start_ns=a, end_ns=b,
                         cpu_start_ns=0, cpu_end_ns=cpu)
                    for channel, a, b, cpu in [('game', 90, 120, 12), ('world', 101, 114, 7),
                                               ('game', 125, 160, -1), ('game', 170, 230, 32)])
        peak = host_pacing.summarize(rows)['slowest_fast'][0]
        self.assertEqual(peak['frame_covered_ns'], 85)
        self.assertEqual(peak['frame_unknown_cpu_ns'], 35)
        self.assertEqual(peak['frame_non_cpu_min_ns'], 8)
        self.assertEqual(peak['inclusive_stages']['world']['full_cpu_ns'], 7)
        with self.assertRaisesRegex(ValueError, 'overlapping game frames'):
            host_pacing.summarize(rows + [rows[-1]])

    def test_section_medians_use_whole_steps_and_paired_cpu_counters(self):
        import compare_host_drives as matching

        def step(a, b, cpu):
            return dict(channel='game', phase='2', start_ns=a * 10**6, end_ns=b * 10**6,
                        cpu_start_ns=0, cpu_end_ns=cpu * 10**6)

        rows = [step(1, 11, 6), step(11, 31, 1), step(31, 41, 10), step(41, 71, 20),
                step(71, 90, -1), step(90, 101, -1), step(101, 200, -1), step(201, 301, 80)]
        sectors = [dict(start_ns=a * 10**6, end_ns=b * 10**6, steady=i == 1,
                        from_tiles=i * 50, through_tiles=(i + 1) * 50)
                   for i, (a, b) in enumerate([(11, 90), (90, 200), (200, 300)], 1)]
        first, missing, empty = matching._step_medians(rows, sectors)['sectors']
        self.assertEqual((first['steps'], first['cpu_samples']), (4, 3))
        self.assertEqual((first['wall_ms'], first['cpu_ms'], first['non_cpu_ms']), (19.5, 10, 10))
        self.assertEqual((missing['steps'], missing['wall_ms']), (2, 55))
        self.assertIsNone(missing['cpu_ms'])
        self.assertIsNone(missing['non_cpu_ms'])
        self.assertEqual(empty['steps'], 0)
        self.assertIsNone(empty['wall_ms'])

    def test_single_drive_replay_checks_route_and_stage_data_and_matches_report(self):
        import compare_host_drives as matching
        import json
        self.record_route(partial=True)
        data = self.verify()
        self.assertEqual(data['issues'], [])
        data.update(status='captured')
        data['evidence']['start'] = dict(token='same-world', y=10650)
        self.selection['options']['world_template'] = 'seed'
        report = dict(selection=self.selection, functional=data, status='needs-review',
                      execution=dict(status='completed'), runtime=dict(status='clean'),
                      provenance=dict(verified=True), window_size=dict(observed=dict(client1=[1600, 900])))
        path = self.root / 'report.json'
        path.write_text(json.dumps(report))
        pacing = data['evidence']['timing']['client']['swap_pacing']
        replay = matching.diagnose(self.root)
        self.assertEqual(replay['render_handoff']['status'], 'unavailable')
        self.assertEqual(replay['sustained_levels']['status'], 'unavailable')
        self.assertEqual(replay['slowdown'], data['evidence']['motion']['slowdown'])
        self.assertEqual([s['from_tiles'] for s in replay['game_step_medians']['sectors']],
                         [s['from_tiles'] for s in data['evidence']['motion']['sectors']])
        self.assertTrue(replay['slowest_sustained'])
        self.assertEqual([(x['start_ns'], x['end_ns']) for x in replay['stage_costs']],
                         [(x['start_ns'], x['end_ns']) for x in replay['slowest_sustained']])
        for key in ('sustained', 'sustained_coverage', 'slowest_sustained'):
            self.assertEqual(replay[key], pacing[key])
        self.assertEqual(path.read_text(), json.dumps(report))
        data['evidence']['motion']['slowdown'] = {'min_kmh': 5}
        path.write_text(json.dumps(report))
        with self.assertRaisesRegex(ValueError, 'Speed drop differs'):
            matching.diagnose(self.root)
        del data['evidence']['motion']['slowdown']
        data['evidence']['motion']['sectors'][0]['start_ns'] += 1
        path.write_text(json.dumps(report))
        with self.assertRaisesRegex(ValueError, 'Sustained sectors differ'):
            matching.diagnose(self.root)
        del data['evidence']['motion']['sectors'], pacing['slowest_sustained']
        path.write_text(json.dumps(report))
        self.assertEqual(matching.diagnose(self.root)['slowest_sustained'], replay['slowest_sustained'])
        stage_file = self.root / 'client1/host-stages-client.csv'
        original_csv = stage_file.read_text()
        stage_file.write_text(original_csv.replace('logic,', 'zombie_callbacks,', 1))
        with self.assertRaisesRegex(ValueError, 'Stage counts by kind'):
            matching.diagnose(self.root)
        stage_file.write_text(original_csv.splitlines()[0] + '\n')
        with self.assertRaisesRegex(ValueError, 'Stage count'):
            matching.diagnose(self.root)

    def test_swap_p99_uses_nearest_rank_for_complete_intervals(self):
        rows = [dict(channel='swap', phase='2', start_ns=i * 10_000_000,
                     end_ns=(i + 1) * 10_000_000, speed_kmh=70) for i in range(101)]
        rows[-1]['end_ns'] += 100_000_000
        result = host_pacing.summarize(rows)['driving']
        self.assertEqual((result['intervals'], result['p99_ms'], result['max_ms']), (100, 10, 110))
        self.assertAlmostEqual(result['long_time_fraction'], 0.1)

    def test_slow_swaps_share_frames_without_assigning_partial_cpu_or_summing_children(self):
        rows = [dict(channel='swap', phase='2', start_ns=a, end_ns=b, speed_kmh=v)
                for a, b, v in [(0, 100, 100), (100, 120, -60), (120, 150, 70), (150, 200, 59)]]
        rows.extend(dict(channel='game', phase='2', start_ns=a, end_ns=b,
                         cpu_start_ns=x, cpu_end_ns=y)
                    for a, b, x, y in [(95, 107, -1, -1), (109, 141, 2, 22), (150, 174, 3, 5)])
        windows = host_pacing.summarize(rows)['slowest_fast']
        self.assertEqual([w['start_ns'] for w in windows], [120, 100])
        self.assertEqual([[(r['overlap_ns'], r['frame_cpu_ns']) for r in w['frame_steps']] for w in windows],
                         [[(21, 20)], [(7, None), (11, 20)]])
        for stage, a, b, cpu in [('cell', 110, 140, 18), ('bake', 115, 120, 2),
                                  ('bake', 120, 121, 1), ('bake', 123, 130, -1), ('bake', 131, 135, 2)]:
            host_pacing.stage_at_swaps(windows, dict(stage=stage, cpu_ns=cpu), a, b)
        late, early = (w['inclusive_stages'] for w in windows)
        self.assertEqual(late['cell'], dict(overlap_ns=20, full_calls=0, clipped_calls=1, full_cpu_ns=None))
        self.assertEqual(early['cell']['overlap_ns'], 10)
        self.assertEqual(early['bake']['full_cpu_ns'], 2)
        self.assertEqual(late['bake'], dict(overlap_ns=12, full_calls=3, clipped_calls=0, full_cpu_ns=None))

    def test_replay_bounds_clip_serial_calls_without_combining_nested_stages(self):
        # CPU reads fit between consecutive frame starts, including the gap.
        timings = [dict(channel='game', start_ns=a, end_ns=b, cpu_start_ns=0, cpu_end_ns=c)
                   for a, b, c in [(119, 149, 29), (151, 160, -1)]]
        timings += [dict(channel='swap', phase='2', start_ns=a, end_ns=b, speed_kmh=70)
                    for a, b in [(80, 100), (100, 120), (120, 150)]]
        windows = host_pacing.summarize(timings)['slowest_fast']
        rows = [dict(stage=name, start_ns=a, end_ns=b, cpu_ns=cpu) for name, a, b, cpu in [
            ('zombie_fresh', 102, 144, 30), ('character_callbacks', 110, 140, 18),
            ('zombie_callbacks', 140, 144, 4), ('zombie_reuse', 144, 151, -1)]]
        count, (late, early) = host_pacing.replay_stage_costs(rows, windows, timings)
        self.assertEqual(count, len(rows))
        self.assertEqual(late['inclusive']['character_callbacks'],
                         dict(calls=1, clipped_calls=1, missing_cpu_calls=0, overlap_ns=20,
                              cpu_min_ns=17, cpu_max_ns=18))
        self.assertEqual(early['inclusive']['character_callbacks']['cpu_max_ns'], 10)
        self.assertEqual(early['inclusive']['character_callbacks']['cpu_min_ns'], 0)
        self.assertNotIn('zombie_callbacks', early['inclusive'])
        self.assertEqual(late['inclusive']['zombie_fresh']['cpu_max_ns'], 24)
        # Reuse has no CPU counter. Five units are in the step, three may
        # be off CPU and the gap contributes nothing to the lower bound.
        self.assertEqual(late['inclusive']['zombie_reuse']['cpu_min_ns'], 2)
        self.assertEqual(late['inclusive']['zombie_reuse']['cpu_max_ns'], 6)
        self.assertIsNone(windows[0]['inclusive_stages']['zombie_fresh']['full_cpu_ns'])
        with self.assertRaisesRegex(ValueError, 'Overlapping'):
            host_pacing.replay_stage_costs(rows + [rows[-1]], windows, timings)

    def test_replay_distinguishes_shared_bake_masks_and_missing_counters(self):
        window = dict(start_ns=100, end_ns=150, frame_steps=[], inclusive_stages={})
        flagged = -(1 << 63) | 512
        rows = [dict(stage='bake', start_ns=a, end_ns=b, cpu_ns=cpu, dirty_mask=mask)
                for a, b, cpu, mask in [(93, 104, 10, '1632'), (105, 110, 7, '32'),
                                        (115, 120, 2, '33'), (120, 125, 3, str(flagged))]]
        rows.append(dict(stage='bake', start_ns=125, end_ns=130))
        _, (cost,) = host_pacing.replay_stage_costs(rows, [window], [])
        flags = cost['bake_flags']
        self.assertEqual(flags['create'], dict(calls=2, clipped_calls=1, missing_cpu_calls=0, overlap_ns=9,
                                               cpu_min_ns=0, cpu_max_ns=7))
        self.assertEqual(flags['lighting_only']['cpu_max_ns'], 5)
        self.assertEqual(flags['other']['cpu_max_ns'], 2)
        self.assertEqual(flags['unknown']['cpu_max_ns'], 5)
        self.assertEqual(flags['unknown']['missing_cpu_calls'], 1)
        self.assertEqual(cost['inclusive']['bake']['cpu_max_ns'], 19)
        self.assertEqual(host_pacing.replay_stage_costs(rows, [], []), (len(rows), []))

    def test_replay_confines_pauses_to_the_step_containing_each_call(self):
        # The first step has at most one unit of slack. The second can stall
        # throughout its draw and the third has no usable CPU clock.
        timings = [dict(channel='game', start_ns=a, end_ns=b, cpu_start_ns=0, cpu_end_ns=cpu)
                   for a, b, cpu in [(90, 119, 29), (120, 145, 4), (150, 175, -1), (180, 190, 5)]]
        timings += [dict(channel='swap', phase='2', start_ns=a, end_ns=b, speed_kmh=70)
                    for a, b in [(85, 100), (100, 160)]]
        windows = host_pacing.summarize(timings)['slowest_fast']
        rows = [dict(stage='bake', start_ns=a, end_ns=b, cpu_ns=cpu, dirty_mask=mask)
                for a, b, cpu, mask in [(98, 107, 9, 512), (110, 117, 7, 512),
                                        (122, 130, 2, 32), (152, 162, -1, 32)]]
        _, (peak,) = host_pacing.replay_stage_costs(rows, windows, timings)
        self.assertEqual(peak['inclusive']['bake'],
                         dict(calls=4, clipped_calls=2, missing_cpu_calls=1, overlap_ns=30,
                              cpu_min_ns=13, cpu_max_ns=24))
        self.assertEqual(peak['bake_flags']['create']['cpu_min_ns'], 13)
        self.assertEqual(peak['bake_flags']['lighting_only']['cpu_min_ns'], 0)

    def test_replay_charges_frame_slack_once_and_falls_back_when_clocks_conflict(self):
        windows = [dict(start_ns=100, end_ns=140, inclusive_stages={}, frame_steps=[
            dict(start_ns=100, end_ns=140, frame_cpu_ns=38, overlap_ns=40)])]
        timings = [dict(channel='game', start_ns=t) for t in (100, 141)]
        events = [dict(stage='bake', start_ns=t, end_ns=t + 10, cpu_ns=10) for t in (102, 120)]
        events.append(dict(stage='cell', start_ns=100, end_ns=140, cpu_ns=19))
        _, (result,) = host_pacing.replay_stage_costs(events, windows, timings)
        self.assertEqual(result['inclusive']['bake']['cpu_min_ns'], 17)
        self.assertEqual(result['inclusive']['cell'],
                         dict(calls=1, clipped_calls=0, missing_cpu_calls=0, overlap_ns=40,
                              cpu_min_ns=0, cpu_max_ns=40, clock_conflict=True))


    def test_slow_cycle_retains_speed_dip_and_separates_time_outside_frame(self):
        rows = [dict(channel='game_interval', phase='2', start_ns='1000000', end_ns='9000000'),
                dict(channel='game', phase='2', start_ns='3000000', end_ns='9000000',
                     cpu_start_ns='4000000', cpu_end_ns='5000000', speed_kmh='22.5')]
        longest = adapter._cycle_costs(rows)['longest'][0]
        self.assertEqual((longest['speed_kmh'], longest['interval_ms'], longest['before_frame_ms'],
                          longest['frame_cpu_ms'], longest['frame_wall_minus_cpu_ms']), (22.5, 8, 2, 1, 5))
        rows[1].update(cpu_start_ns='-1', cpu_end_ns='-1')
        unknown = adapter._cycle_costs(rows)
        self.assertEqual(unknown['cpu_cycles'], 0)
        self.assertIsNone(unknown['longest'][0]['frame_wall_minus_cpu_ms'])
        rows[0]['end_ns'] = '9000010'
        with self.assertRaisesRegex(ValueError, 'discontinuous'):
            adapter._cycle_costs(rows)

    def test_packet_and_chunk_peaks_are_separate_and_creation_is_nested(self):
        cache = self.root / 'client1'
        path = cache / 'host-stages-client.csv'
        old = path.read_text().splitlines()[1:]
        extra = [
            'zombie_packet,100,400,210,2100', 'zombie_fresh,125,275,115,1000',
            'character_callbacks,150,180,25,550', 'zombie_reuse,280,380,70,100',
            'chunk,450,600,100,-1', 'zombie_packet,700,850,90,900',
            'zombie_fresh,715,790,65,800', 'chunk,2100,2600,405,-1',
        ]
        rows = extra[:-1] + [r + ',10,-1' for r in old] + extra[-1:]
        path.write_text('stage,start_ns,end_ns,cpu_ns,allocated_bytes\n' + '\n'.join(rows) + '\n')
        log = self.root / 'client1-launch.log'
        log.write_text(log.read_text().replace(f'STAGES rows={len(old)} ', f'STAGES rows={len(rows)} '))
        result = self.verify()
        self.assertEqual(result['issues'], [])
        peaks = result['evidence']['timing']['client']['peak_frame_cpu']
        packet, chunk = peaks['zombie_packet'], peaks['chunk']
        self.assertEqual((packet['packets'], packet['packet_cpu_ns'], packet['fresh'], packet['fresh_cpu_ns'],
                          packet['reuse_cpu_ns'], packet['other_packet_cpu_ns'], packet['chunk_cpu_ns']),
                         (2, 300, 2, 180, 70, 50, 100))
        self.assertEqual(packet['fresh_allocated_bytes'], 1800)
        self.assertEqual((chunk['start_ns'], chunk['chunk_cpu_ns'], chunk['packets']), (2000, 405, 0))

    def test_packet_costs_reject_wrong_parent_overlap_and_inconsistent_cpu(self):
        frame = dict(channel='game', phase='2', start_ns=20, end_ns=500, cpu_start_ns=100, cpu_end_ns=400)
        packet = dict(stage='zombie_packet', start_ns=50, end_ns=350, cpu_ns=150)
        fresh = dict(stage='zombie_fresh', start_ns=70, end_ns=230, cpu_ns=90)
        chunk = dict(stage='chunk', start_ns=360, end_ns=480, cpu_ns=100)
        self.assertIsNone(adapter._driving_bursts([frame], [dict(packet, cpu_ns=-1)]))
        incomplete = adapter._driving_bursts([frame], [packet, fresh])
        self.assertIsNone(incomplete['zombie_packet']['fresh_allocated_bytes'])
        for bad in ([fresh], [packet, dict(fresh, end_ns=370)], [packet, fresh, dict(fresh, cpu_ns=1)],
                    [packet, fresh, dict(fresh, start_ns=240, end_ns=320, cpu_ns=61)],
                    [packet, dict(chunk, start_ns=340)], [packet, dict(chunk, cpu_ns=151)],
                    [packet, dict(chunk, end_ns=510)], [dict(packet, start_ns=10), fresh]):
            with self.subTest(stages=bad), self.assertRaises(ValueError):
                adapter._driving_bursts([frame], bad)

    def test_slot_trial_needs_both_registration_phases_only_on_fresh_client_objects(self):
        cache = self.root / 'client1'
        path = cache / 'host-stages-client.csv'
        selection = dict(options=dict(zombie_slot_trial='reserve'))
        receipt = '[HOST_DRIVE] ZOMBIE_SLOTS mode=reserve created=2 grown=2\n'
        rows = ('stage,start_ns,end_ns\n'
                'zombie_fresh,100,200\ncharacter_callbacks,101,110\nzombie_callbacks,120,150\n'
                'zombie_reuse,210,220\n'
                'zombie_fresh,300,400\ncharacter_callbacks,310,360\nzombie_callbacks,370,380\n')
        path.write_text(rows)
        report = adapter._slot_trial(self.root, selection, receipt, '')
        self.assertEqual(report, dict(mode='reserve', created=2, reservations=2))
        baseline = receipt.replace('reserve', 'native').replace('grown=2', 'grown=0')
        self.assertEqual(adapter._slot_trial(self.root, dict(options=dict(zombie_slot_trial='native')),
                                            baseline, '')['reservations'], 0)
        for bad in ('', baseline, receipt + receipt, receipt.replace('grown=2', 'grown=0'),
                    receipt.replace('grown=2', 'grown=1'), receipt.replace('created=2', 'created=3')):
            with self.assertRaises(ValueError):
                adapter._slot_trial(self.root, selection, bad, '')
        with self.assertRaises(ValueError):
            adapter._slot_trial(self.root, selection, receipt, receipt)
        with self.assertRaises(ValueError):
            adapter._slot_trial(self.root, {'options': {}}, receipt, '')
        for bad in (rows.replace('370,380', '350,380'), rows.replace('370,380', '390,410'),
                    rows.replace('zombie_reuse,210,220', 'zombie_reuse,210,220\nzombie_callbacks,211,219'),
                    rows.replace('zombie_callbacks,120,150\n', '')):
            path.write_text(bad)
            with self.assertRaises(ValueError):
                adapter._slot_trial(self.root, selection, receipt, '')

    def seed_logs(self):
        token='a'*32
        witness='token='+token+' sql=42 x=10589 y=10648 z=0 angle=3.1415927410125732 state='+'b'*64
        (self.root/'server-launch.log').write_text('[HOST_DRIVE] SEED '+witness+'\n')
        (self.root/'client1-launch.log').write_text('[HOST_DRIVE] SEED_READY token='+token+'\n[HOST_DRIVE] COMPLETE driving-muldraugh client1 seed\n')
        self.selection['options']['driving_seed']=True
        mp = self.root / 'client1/Saves/Multiplayer'
        self.database = mp / 'queue-smoke/players.db'
        self.identity = mp / 'queue-smoke_player/serverid.dat'
        self.identity.parent.mkdir(parents=True)
        self.identity.write_bytes((123456).to_bytes(4, 'big'))
        server = self.root / 'client1/Server'
        server.mkdir(parents=True, exist_ok=True)
        (server/'queue-smoke.ini').write_text('ResetID=123456\n')
        self.database.parent.mkdir(parents=True)
        db = sqlite3.connect(self.database)
        try:
            db.execute('CREATE TABLE networkPlayers(world,username,playerIndex,isDead,data)')
            db.execute("INSERT INTO networkPlayers VALUES('queue-smoke','client1',0,0,?)",
                       (b'HostDrivingSeedV1' + token.encode(),))
            db.commit()
        finally:
            db.close()
        return witness

    def test_seed_refuses_dead_character_and_reset_client(self):
        self.seed_logs()
        db = sqlite3.connect(self.database)
        try:
            db.execute('UPDATE networkPlayers SET isDead=1')
            db.commit()
        finally:
            db.close()
        self.assertIn('living saved Host character', str(self.verify()['issues']))
        self.identity.write_bytes(b'other')
        self.assertIn('ResetID mismatch', str(self.verify()['issues']))

    def test_seed_requires_own_completion_and_witness_without_capture(self):
        self.seed_logs()
        adapter.validate(self.selection)
        result=self.verify()
        self.assertEqual(result['issues'], [])
        self.assertEqual(result['outcomes'][0]['status'], 'passed')
        self.assertFalse(adapter.complete(dict(self.selection,options={'mp_host':True}), 'client1', (self.root/'client1-launch.log').read_text()))
        path=self.root/'client1-launch.log'
        path.write_text(path.read_text()+'[HOST_DRIVE] CLOCK side=client event=begin\n')
        self.assertTrue(self.verify()['issues'])

    def test_seed_rejects_missing_or_duplicate_authority_witness(self):
        self.seed_logs()
        path=self.root/'server-launch.log'
        original=path.read_text()
        for text in ('', original+original, original.replace('sql=42','sql=0')):
            with self.subTest(text=text):
                path.write_text(text)
                self.assertTrue(self.verify()['issues'])

    def test_render_probe_requires_observed_and_reference_passes(self):
        for opts in ({'render_probe': 'false'}, {'render_probe': True, 'driving_seed': True}):
            selection = copy.deepcopy(self.selection)
            selection['options'].update(opts)
            with self.assertRaises(ValueError):
                adapter.validate(selection)
        self.selection['options']['render_probe'] = True
        adapter.validate(self.selection)
        self.assertIn('Invalid Host render probe', str(self.verify()['issues']))

    def test_render_probe_rejects_misattributed_lua_work(self):
        def span(stage, start, end, caller=''):
            return dict(stage=stage, start_ns=start, end_ns=end, cpu_ns=end-start, caller=caller,
                        container=r'fixture\mods\Example\client\Inventory.lua', level='12', widget='ISInventoryPage')
        rows = [span('ui_render', 10, 20, 'sample'), span('ui_lua', 11, 13),
                span('ui_lua', 14, 16), span('ui_render', 21, 30, 'reference'),
                span('ui_update', 30, 40, 'reference'), span('ui_update', 41, 50, 'sample'),
                span('ui_lua', 42, 48)]
        result = adapter._render_passes(rows + [span('ui_render', 51, 56, 'sample')], 0, 60)['ui_render']
        self.assertEqual((result['sample'], result['reference'], result['calls']), (2, 1, 2))
        self.assertAlmostEqual(result['mean_cpu_ms']['reference'], 0.000009)
        self.assertEqual(result['top_inclusive_callbacks'], [
            dict(mod='Example', source='Inventory.lua', first_line=12, function='', widget='ISInventoryPage',
                 calls=2, cpu_ms_per_sampled_pass=0.000002)])
        for bad in (rows[1:], rows[:-1], [*rows, span('ui_lua', 51, 53)],
                    rows[:4] + [span('ui_lua', 22, 23)] + rows[4:],
                    rows[:2] + [span('ui_lua', 12, 14)] + rows[2:],
                    [dict(rows[0], cpu_ns=-1), *rows[1:]]):
            with self.assertRaises(ValueError):
                adapter._render_passes(bad, 0, 60)
        with self.assertRaises(ValueError):
            adapter._render_passes(rows, 12, 60)

    def test_render_detail_requires_nested_frames_and_disjoint_tile_passes(self):
        for opts in ({'render_detail': True}, {'render_detail': 1, 'render_probe': True}):
            selection = copy.deepcopy(self.selection)
            selection['options'].update(opts)
            with self.assertRaises(ValueError):
                adapter.validate(selection)

        def span(stage, start, end, widget=''):
            return dict(stage=stage, start_ns=start, end_ns=end, cpu_ns=end-start, widget=widget,
                        container='media/lua/Panel.lua', level='12', caller='sample' if not widget else 'update')
        rows = [span('cell', 0, 25)]
        rows += [span(name, i*3, i*3+2) for i, name in enumerate(adapter.TILE_PASSES)]
        for i, label in enumerate(('ISInventoryPage/loot', 'ISVehicleDashboard')):
            a = 30 + 20*i
            rows += [span('ui_render' if i else 'ui_update', a-1, a+17),
                     span('ui_lua', a, a+16, label), span('ui_frame', a+1, a+14, label),
                     span('ui_frame', a+3, a+9, label)]
            if not i:
                rows.append(dict(span('ui_require', a+4, a+6), container='fixture/controls.lua'))
            rows.append(span('ui_frame', a+10, a+13, label))
        rows[-1]['cpu_ns'] = -1  # VM children use elapsed time and allocation only
        result = adapter._render_detail(rows, 0, 70)
        self.assertEqual(result['bc_options_costs']['controls.lua'], dict(cpu_ns=2, elapsed_ns=2, max_elapsed_ns=2))
        self.assertEqual(result['bc_options_lookups'], {'controls.lua': 1})
        self.assertEqual(result['lua_frames'], dict(ISInventoryPage=3, ISVehicleDashboard=3))
        for bad in (rows[1:], rows[:-4], rows[:1]+rows[2:],
                    [*rows[:2], span('lighting', 1, 4), *rows[2:]],
                    [*rows[:-1], dict(rows[-1], start_ns=57)],
                    [*rows[:-1], dict(rows[-1], cpu_ns=-2)],
                    [*rows, span('ui_require', 68, 69)],
                    [*rows[:-1], dict(rows[-1], end_ns=68)],
                    [*rows[:-1], dict(rows[-1], widget='ISInventoryPage/loot')]):
            with self.assertRaises(ValueError):
                adapter._render_detail(bad, 0, 70)

    def test_ui_exclusive_elapsed_accounts_for_recursion_and_absent_handlers(self):
        def span(stage, start, end, widget='ISVehicleDashboard', source='game/Base.lua', fn='update'):
            return dict(stage=stage, start_ns=start, end_ns=end, cpu_ns=-1 if stage == 'ui_frame' else 1,
                        widget=widget, container=source, level='7', caller=fn)

        rows = [span('cell', 0, 25)]
        rows += [span(name, i*3, i*3+2) for i, name in enumerate(adapter.TILE_PASSES)]
        rows += [span('ui_render', 30, 60, fn='sample'), span('ui_lua', 31, 59),
                 span('ui_frame', 32, 58, source=r'private\mods\A\client\Wrapper.lua'),
                 span('ui_frame', 33, 50), span('ui_frame', 36, 39),
                 span('ui_frame', 51, 56, source='mods2/mods/B/Helpers.lua'),
                 span('ui_render', 60, 80, fn='sample'), span('ui_lua', 62, 78), span('ui_frame', 63, 77),
                 span('ui_update', 80, 95, fn='sample'), span('ui_lua', 81, 93, 'ISInventoryPage/player'),
                 span('ui_frame', 82, 92, 'ISInventoryPage/player'),
                 span('ui_render', 95, 120, fn='sample'), span('ui_lua', 96, 110), span('ui_frame', 97, 108)]
        render, update = adapter._render_detail(rows, 0, 115)['exclusive_lua']
        self.assertEqual((render['phase'], render['widget'], render['active_passes'], render['self_elapsed_ns']),
                         ('ui_render', 'ISVehicleDashboard', 2, 40))
        self.assertEqual([(h['mod'], h['source'], h['calls'], h['self_elapsed_ns'], h['median_self_ns_per_active_pass'])
                          for h in render['top_handlers']],
                         [('', 'Base.lua', 3, 31, 15.5), ('B', 'Helpers.lua', 1, 5, 2.5), ('A', 'Wrapper.lua', 1, 4, 2)])
        self.assertEqual([(h['mod'], h['self_elapsed_ns']) for h in render['by_mod']],
                         [('', 31), ('A', 4), ('B', 5)])
        self.assertEqual((update['phase'], update['widget'], update['self_elapsed_ns']),
                         ('ui_update', 'ISInventoryPage/player', 10))
        for bad in (dict(rows[-3], caller='reference'), dict(rows[-3], end_ns=103)):
            with self.assertRaisesRegex(ValueError, 'dispatch'):
                adapter._render_detail(rows[:-3] + [bad] + rows[-2:], 0, 115)

    def test_seed_options_are_explicit_and_fresh(self):
        for options in ({'driving_seed':'true'}, {'driving_seed':True,'world_template':'/tmp/world'},
                        {'driving_seed':True,'lighting_probe':True}):
            selection=copy.deepcopy(self.selection)
            selection['options'].update(options)
            with self.assertRaises(ValueError): adapter.validate(selection)

    def test_restore_witness_matches_sealed_start_and_keeps_driving_gates(self):
        witness='token='+'a'*32+' sql=42 x=10589 y=10648 z=0 angle=3.1415927410125732 state='+'b'*64
        expected=adapter._start('[HOST_DRIVE] SEED '+witness,'SEED')
        self.selection['options']['world_template']='/tmp/private-driving-world'
        server=self.root/'server-launch.log'
        client=self.root/'client1-launch.log'
        server.write_text(server.read_text()+'[HOST_DRIVE] RESTORED '+witness+'\n')
        client.write_text(client.read_text()+'[HOST_DRIVE] RESTORE_READY token='+'a'*32+'\n')
        for path in (server,client):
            path.write_text(path.read_text()+'[HOST_DRIVE] DRIVER_RELEASED token='+'a'*32+'\n')
        with patch.object(adapter,'_seed',return_value=(self.root,expected,[])), patch.object(adapter, '_reset_id', return_value=123456):
            self.assertEqual(self.verify()['issues'], [])
            original=server.read_text()
            for old,new in [('DRIVER_RELEASED','missing'),('sql=42','sql=43'),('x=10589','x=10590'),('state='+'b'*64,'state='+'c'*64)]:
                server.write_text(original.replace(old,new))
                self.assertTrue(self.verify()['issues'])
            server.write_text(original)
            client.write_text(client.read_text().replace('navigatorReady=true','navigatorReady=false'))
            self.assertTrue(self.verify()['issues'])

    def test_restore_requires_a_real_sealed_seed(self):
        self.selection['options']['world_template']=str(self.root/'missing-template')
        with self.assertRaises((ValueError, OSError)): adapter._seed(self.selection)

    def test_lighting_observer_is_opt_in(self):
        self.selection['options']['lighting_probe'] = 'false'
        with self.assertRaisesRegex(ValueError, 'boolean'):
            adapter.validate(self.selection)
        self.selection['options']['lighting_probe'] = True
        self.assertTrue(any('lighting probe' in i for i in self.verify()['issues']))

    def test_lighting_requires_complete_paired_observations(self):
        log = ('[HOST_DRIVE] LIGHTING rows=2 eligible=2 events=14 observer_ns=14 limitedRows=0 '
               'errors=0 orphaned=0 visibleHooks=2 classHooks=2 floorHooks=2 drawHooks=2 vertexHooks=4 seamHooks=2\n')
        cache = self.root / 'client1'
        (cache / 'host-stages-client.csv').write_text(
            'stage,dirty_mask,chunk_x,chunk_y,level,fbo_bottom,fbo_top,start_ns,end_ns,cpu_ns\n'
            'bake,33,1,2,0,0,0,100,200,40\nbake,32,1,2,0,0,0,1100,1200,40\n'
            'bake,32,1,2,0,0,0,2100,2200,42\n')
        row = dict(frame=22, player=0, zoom_bits=1075838976, chunk_identity=45, loaded_frame=0,
                   bake_token=2, flags=1, observer_ns=7, chunk_x=1, chunk_y=2,
                   level=0, fbo_bottom=0, fbo_top=0)
        for key in ('visible', 'class_objects', 'class_result', 'floor_call', 'floor_tile',
                    'floor_rgba', 'floor_vertices', 'seam_vertices'):
            row.update({key + suffix: 1 for suffix in ('_count', '_a', '_b')})
        row['floor_vertices_count'] = 2

        def observe(**changes):
            with (cache / 'host-lighting-client.csv').open('w', newline='') as stream:
                writer = csv.DictWriter(stream, row.keys())
                writer.writeheader()
                writer.writerow(row)
                writer.writerow({**row, 'bake_token': 3, 'frame': 23, **changes})
            return adapter._lighting(cache, log)

        comparison = observe()['comparison']
        self.assertEqual((comparison['pairs'], comparison['matched'], comparison['matched_bake_cpu_ns']), (1, 1, 42))
        for stream in ('floor_rgba', 'floor_vertices', 'seam_vertices'):
            with self.subTest(stream=stream):
                changed = observe(**{stream + '_b': 2})['comparison']
                self.assertEqual((changed['structure_matches'], changed['color_event_changes_on_same_structure']), (1, 1))
                self.assertEqual((changed['matched'], changed['matched_bake_cpu_ns']), (0, 0))
        self.assertEqual(observe(visible_a=2)['comparison']['visibility_changes'], 1)
        self.assertEqual(observe(class_result_b=2)['comparison']['classification_changes_on_same_inputs'], 1)
        for change in (dict(loaded_frame=12), dict(chunk_identity=46), dict(zoom_bits=1)):
            with self.subTest(change=change), self.assertRaisesRegex(ValueError, 'No comparable'):
                observe(**change)
        for change in (dict(bake_token=1), dict(flags=5), dict(observer_ns=6), dict(chunk_identity=''),
                       dict(class_objects_count=2), dict(floor_tile_count=0), dict(level=1),
                       dict(floor_rgba_count=0), dict(floor_vertices_count=0), dict(seam_vertices_count=0)):
            with self.subTest(change=change), self.assertRaises((ValueError, KeyError)):
                observe(**change)

    @staticmethod
    def _lighting_probe(frame):
        probe = dict(player=0, zoom_bits=1, chunk_identity=1, loaded_frame=0, frame=frame)
        for k in adapter.LIGHTING_STRUCTURE + adapter.LIGHTING_COLORS:
            probe.update({k + suffix: 1 for suffix in ('_count', '_a', '_b')})
        probe['floor_vertices_count'] = 2
        return probe

    def test_lighting_history_follows_buffer_even_when_levels_are_clipped(self):
        intervals = [dict(phase='2', speed_kmh=60, start_ns=t, end_ns=t+100) for t in range(0, 400, 100)]

        def compare(sequence):
            bakes, probes = {}, {}
            for i, levels in enumerate(sequence):
                for j, (z, lo, hi, observed) in enumerate(levels):
                    start = i*100 + j*30 + 5
                    token = len(bakes)
                    bakes[token] = dict(start_ns=start, end_ns=start+20, cpu_ns=i+1,
                                        chunk_x=1, chunk_y=2, level=z, fbo_bottom=lo, fbo_top=hi)
                    if observed:
                        probes[token] = self._lighting_probe(i)
            return adapter._compare_lighting(bakes, probes, intervals)

        for base in (0, -2):
            low = [(base, base, base, True)]
            high = [(base+1, base+1, base+1, True)]
            full = [(z, base, base+1, True) for z in (base, base+1)]
            for middle in (high, low, full[:1], [(base, base, base, False)], low+high):
                with self.subTest(base=base, middle=middle):
                    result = compare([full, middle, full, full])
                    self.assertEqual((result['pairs'], result['matched'], result['matched_bake_cpu_ns']), (1, 1, 8))
            with self.assertRaisesRegex(ValueError, 'No comparable'):
                compare([low, high, low])

        # Another slot preserves history but disqualifies adjacency.
        basement = [(-1, -1, -1, True)]
        result = compare([basement, [(0, 0, 0, True)], basement, basement])
        self.assertEqual((result['matched'], result['matched_bake_cpu_ns']), (2, 7))
        self.assertEqual(result['adjacent_steps'], dict(pairs=1, matched=1, matched_bake_cpu_ns=4))
        with self.assertRaisesRegex(ValueError, 'Invalid lighting level range'):
            compare([[(-1, -1, 0, True)]])

        # A missing game interval must not make two observed steps adjacent.
        intervals[1]['start_ns'] += 1
        self.assertEqual(compare([basement, basement])['adjacent_steps']['pairs'], 0)

    def test_lighting_requires_color_coverage_across_shared_levels(self):
        intervals = [dict(phase='2', speed_kmh=60, start_ns=t, end_ns=t+100) for t in (0, 100)]
        bakes, probes = {}, {}
        for token in range(4):
            frame, z = divmod(token, 2)
            bakes[token] = dict(start_ns=token*50, end_ns=token*50+20, cpu_ns=10,
                                chunk_x=1, chunk_y=2, level=z, fbo_bottom=0, fbo_top=1)
            probes[token] = self._lighting_probe(frame)

        def compare():
            return adapter._compare_lighting(bakes, probes, intervals)

        self.assertEqual(compare()['matched_bake_cpu_ns'], 20)
        probes[3]['seam_vertices_a'] = 2
        changed = compare()
        self.assertEqual(changed['color_event_changes_on_same_structure'], 1)
        self.assertEqual(changed['adjacent_steps'], dict(pairs=1, matched=0, matched_bake_cpu_ns=0))
        probes[3]['seam_vertices_a'] = 1
        for token, key in ((1, 'seam_vertices_count'), (3, 'floor_vertices_count')):
            probes[token][key] -= 1
            partial = compare()
            self.assertEqual(partial['insufficient_color_events'], 1)
            self.assertEqual(partial['color_event_changes_on_same_structure'], 0)
            self.assertEqual(partial['matched'], 0)
            probes[token][key] += 1
        for token in (1, 3):
            probes[token].update(seam_vertices_count=0, floor_vertices_count=0)
        self.assertEqual(compare()['insufficient_color_events'], 1)
        self.assertEqual(compare()['matched_bake_cpu_ns'], 0)
        for probe in probes.values():
            for k in adapter.LIGHTING_COLORS + ('floor_tile',):
                probe[k + '_count'] = 0
        self.assertEqual(compare()['matched'], 0)
        del probes[2]  # The other level had a different dirty mask.
        with self.assertRaisesRegex(ValueError, 'No comparable'):
            compare()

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

class HostDrivingWorldTests(unittest.TestCase):
    def setUp(self):
        from lupa import LuaRuntime
        self.lua=LuaRuntime(unpack_returned_tuples=True)
        self.lua.execute("""
            config={token=string.rep('a',32),mode='restore'}
            package.preload.HostDrivingConfig=function() return config end
            store={}
            ModData={getOrCreate=function() return store end}
            vehicles={}
            function getCell() return {getVehicles=function() return {iterator=function()
                local i=0
                return {hasNext=function() return i<#vehicles end,
                        next=function() i=i+1;return vehicles[i] end}
            end} end} end
            function hostDriveVehicleState(v) return v.state end
            function car(sql,tag)
                local v={sql=sql,tag={HostDrivingSeedV1=tag},x=10589,y=10648,z=0,angle=3.1415927410125732,
                         state=string.rep('b',64),speed=0,engine=false}
                v.getSqlId=function() return v.sql end
                v.getModData=function() return v.tag end
                v.getX=function() return v.x end;v.getY=function() return v.y end;v.getZ=function() return v.z end
                v.getAngleZ=function() return v.angle end
                v.getScriptName=function() return 'Base.SportsCar' end
                v.getCurrentSpeedKmHour=function() return v.speed end
                v.isEngineRunning=function() return v.engine end
                v.getSquare=function() return {} end
                return v
            end
        """)
        self.lua.globals().world=self.lua.execute((ROOT/'tests/native_queue/vehicle-diagnostics/host-driving/World.lua').read_text())
        self.lua.execute("""
            original=car(42)
            record=world.seal(original)
            config.expected={}
            for k,v in pairs(record) do config.expected[k]=v end
            vehicles={original}
        """)

    def test_traffic_and_stop_boundaries(self):
        self.lua.execute("""
            config.traffic='controlled'
            SandboxVars={EnableVehicles=true,CarSpawnRate=1}
            world.checkTraffic()
            SandboxVars.CarSpawnRate=3
            assert(not pcall(world.checkTraffic))
            config.traffic='native'
            world.checkTraffic()
            local stop=world.stopReason
            assert(stop(500,500,26,31000)=='distance')
            assert(stop(465,465,9,27000,20000)=='distance')
            local reason,since=stop(20,500,1,8000)
            assert(not reason and not since)
            reason,since=stop(230,500,1,15000)
            assert(not reason and since==15000)
            assert(not stop(230,500,1,19999,since))
            assert(stop(230,500,1,20000,since)=='low_speed')
            reason,since=stop(232,500,15,19999,since)
            assert(not reason and not since)
            assert(not stop(234,500,1,21000,since))
            assert(stop(420,500,22,90000)=='time_limit')
        """)

    def test_parking_guard_only_clears_damage_before_go_when_role_declines_cheats(self):
        self.lua.execute("""
            local body={hp=90,injured=false,heals=0}
            function body:getOverallBodyHealth() return self.hp end
            function body:HasInjury() return self.injured end
            function body:RestoreToFullHealth()
                self.hp=100;self.injured=false;self.heals=self.heals+1
            end
            local player={getBodyDamage=function() return body end,
                isDead=function() return body.hp<=0 end,
                isGodMod=function() return false end, setGodMod=function() end,
                isGhostMode=function() return false end, setGhostMode=function() end}
            world.whileParked(player)
            world.whileParked(player)
            assert(body.hp==100 and body.heals==1)
            body.hp=0
            assert(not pcall(world.whileParked,player) and body.hp==0)
            body.hp=100;body.injured=true
            world.release(player)
            assert(not body.injured and body.heals==2)
            body.hp=90;body.injured=true
            world.whileParked(player)
            assert(not pcall(world.release,player))
            assert(body.hp==90 and body.injured and body.heals==2)
        """)

    def test_restore_uses_persistent_sql_and_tag_after_network_identity_change(self):
        self.lua.execute("""
            replica=car(42,config.token)
            replica.networkId=900
            vehicles={replica}
            local found,r=world.find()
            assert(found==replica and r.sql==42)
            vehicles={}
            assert(world.find()==nil) -- Wait for native loading; never create a replacement.
        """)

    def test_restore_rejects_pose_state_identity_and_duplicate_changes(self):
        for change in ("original.x=10590", "original.angle=0", "original.state=string.rep('c',64)",
                       "original.sql=43", "original.tag.HostDrivingSeedV1='foreign'",
                       "vehicles={original,car(42,config.token)}", "store.record.token='foreign'"):
            with self.subTest(change=change):
                self.setUp()
                self.lua.execute(change)
                self.assertFalse(self.lua.eval('function() return pcall(world.find) end')()[0])


class MapItemEvidence(unittest.TestCase):
    def setUp(self):
        temporary = tempfile.TemporaryDirectory()
        self.addCleanup(temporary.cleanup)
        self.cache = Path(temporary.name)
        self.header = 'stage\tparent\tstart_ns\tend_ns\tcpu_ns\tx\ty\tz\tkind\tid\ttype\n'
        item = '10\t20\t0\tIsoWorldInventoryObject\t42\tBase.Hammer\n'
        self.server = 'trashed\t0\t1\t2\t1\t' + item
        self.client = ('parse\t0\t100\t180\t50\t' + item
                       + 'neighbour\t1\t120\t130\t8\t10\t20\t0\t\t0\t\n'
                       + 'neighbour\t1\t140\t170\t20\t10\t20\t0\t\t0\t\n'
                       + 'process\t0\t181\t200\t10\t' + item)
        (self.cache / 'host-drive-client.csv').write_text('phase,channel,start_ns,end_ns,cpu_start_ns,cpu_end_ns\n2,game,90,220,10,110\n')
        (self.cache / 'host-stages-client.csv').write_text('stage,start_ns,end_ns,cpu_ns\nnetwork,95,210,65\n')

    def check(self, client, server):
        def write(side, rows, houses):
            (self.cache / f'host-map-{side}.tsv').write_text(self.header + rows)
            return f'[HOST_DRIVE] MAP_ITEMS rows={len(rows.splitlines())} errors=0 houses={houses}\n'
        return adapter.host_map_items.verify(self.cache, {'map_item_probe': True},
                                             write('client', client, 0), write('server', server, 1))

    def test_map_items_match_by_identity_and_count_nested_cpu_once(self):
        peak = self.check(self.client, self.server)['peak']
        self.assertEqual((peak['matched'], peak['trashed'], peak['roots'], peak['distinct_roots']), (1, 1, 2, 1))
        self.assertEqual((peak['parse_cpu_ns'], peak['parse_neighbour_ns'], peak['process_cpu_ns']), (50, 28, 10))
        self.assertEqual(self.check(self.client, self.server.replace('trashed', 'write'))['peak']['trashed'], 0)
        self.assertIsNone(self.check(self.client, self.server.replace('trashed', 'write'))['trash_peak'])
        self.assertEqual(self.check(self.client, self.server)['trash_peak']['trashed_neighbour_ns'], 28)
        self.assertIsNone(adapter.host_map_items.verify(self.cache, {}, '', ''))

    def test_map_items_reject_lost_evidence_and_unmatched_receipts(self):
        for bad in ('', self.server.replace('42', '43'), self.server.replace('Hammer', 'Book'),
                    self.server.replace('10\t20', '11\t20'), self.server + self.server.replace('1\t2', '3\t4')):
            with self.assertRaises(ValueError):
                self.check(self.client, bad)
        for bad in ('', self.client.replace('140', '129'), self.client.replace('8\t10', '48\t10'),
                    self.client.replace('neighbour\t1', 'neighbour\t2'), self.client.replace('181\t200', '181\t211'),
                    self.client.replace('200\t10', '200\t18'),
                    self.client.replace('0\t\t0\t\n', '0\t\t0\n'),
                    self.client.replace('0\t\t0\t\n', '0\t\t0\t\textra\n')):
            with self.assertRaises(ValueError):
                self.check(bad, self.server)

    def test_map_items_require_one_update_inside_one_game_frame(self):
        (self.cache / 'host-drive-client.csv').write_text(
            'phase,channel,start_ns,end_ns,cpu_start_ns,cpu_end_ns\n'
            '2,game,90,181,0,80\n2,game,181,220,80,150\n')
        with self.assertRaisesRegex(ValueError, 'outside driving frame'):
            self.check(self.client, self.server)
        (self.cache / 'host-stages-client.csv').write_text(
            'stage,start_ns,end_ns,cpu_ns\nnetwork,95,181,60\nnetwork,181,210,20\n')
        with self.assertRaisesRegex(ValueError, 'outside moving network update'):
            self.check(self.client, self.server)


class HostCostEvidence(unittest.TestCase):
    def setUp(self):
        cache = tempfile.TemporaryDirectory()
        self.addCleanup(cache.cleanup)
        self.root = Path(cache.name)
        self.stages = self.root / 'host-stages-client.csv'
        self.rebuilds = self.root / 'host-rebuilds.csv'
        self.timings = ('stage,start_ns,end_ns,cpu_ns\n'
                        'chunk_main_load,10,110,90\nchunk_main_load,120,220,90\nchunk_main_load,230,330,90\n'
                        'zombie_packet,350,490,120\nzombie_fresh,355,385,30\n'
                        'zombie_key_attempt,390,480,80\nzombie_key_check,400,470,60\n'
                        'zombie_nearest_building,405,455,40\n')
        self.stages.write_text(self.timings)
        self.rows = 'load,mode,scope,edges,calls,repeats,dirty_repeats,changed,dirty_after,first_ns,repeat_ns,clock_ns\n'
        for i in range(3):
            for scope in ('other', 'collision', 'path', 'vision'):
                stats = '0,0,0,0,0,0,0,0,0'
                if i and scope != 'other':
                    stats = '4,2,1,1,0,2,' + ('6,8,2' if i == 2 else '0,0,0')
                self.rows += f'{i},{i},{scope},{stats}\n'
        self.rebuilds.write_text(self.rows)

    def verify(self, receipt='[HOST_DRIVE] COSTS loads=3\n', server=''):
        return adapter.host_costs.verify(self.root, {'cost_probe': True}, receipt, server)

    def test_scopes_and_nested_key_cpu(self):
        result = self.verify()
        self.assertEqual((result['timed'], result['reference'], result['counted']), (1, 1, 1))
        self.assertEqual(result['timed_scopes']['path']['repeat_ns'], 8)
        self.assertEqual(result['counted_scopes']['path']['repeats'], 1)
        self.assertEqual(result['key_cpu_ns']['zombie_key_attempt'], 80)
        self.assertEqual(result['key_cpu_ns']['zombie_nearest_building'], 40)
        with self.assertRaises(ValueError):
            self.verify(server='[HOST_DRIVE] COSTS loads=3\n')
        with self.assertRaises(ValueError):
            adapter.host_costs.verify(self.root, {}, '', '')

    def test_reject_ambiguous_scopes_and_corrupt_controls(self):
        for rows in (self.rows.replace(',path,', ',vision,'), self.rows.replace('4,2,1', '4,1,2'),
                     self.rows.replace('6,8,2', '6,85,2'), self.rows.replace('1,1,path', '1,2,path'),
                     self.rows.replace('0,0,0,0,0,0,0,0,0', '1,0,0,0,0,0,0,0,0', 1),
                     self.rows.replace('1,1,path,4,2,1,1,0,2', '1,1,path,0,0,0,0,0,0'),
                     self.rows.rsplit(',', 1)[0]):
            self.rebuilds.write_text(rows)
            with self.assertRaises(ValueError):
                self.verify()

    def test_reject_key_search_from_closed_parent(self):
        # The timestamps fit the old check, but a new packet has begun.
        before, search = self.timings.split('zombie_nearest_building')
        self.stages.write_text(before + 'zombie_packet,500,600,80\n' + 'zombie_nearest_building' + search)
        with self.assertRaisesRegex(ValueError, 'outside zombie_key_check'):
            self.verify()

    def test_reject_overlapping_zombie_factory_and_key_costs(self):
        for text in (self.timings.replace('390,480', '380,480'), self.timings.replace('405,455', '405,475'),
                     self.timings.replace('405,455,40', '405,455,61'),
                     self.timings.replace('zombie_key_attempt', 'unrelated')):
            self.stages.write_text(text)
            with self.assertRaises(ValueError):
                self.verify()


class GridEvidence(unittest.TestCase):
    def setUp(self):
        cache = tempfile.TemporaryDirectory()
        self.addCleanup(cache.cleanup)
        self.root = Path(cache.name)
        self.path = self.root / 'client1/grid.csv'
        self.path.parent.mkdir()
        self.stages = self.path.with_name('host-stages-client.csv')
        self.stages.write_text('stage,start_ns,end_ns,chunk_x,chunk_y,cpu_ns\n'
                               'chunk,100,900,15,20,600\nchunk_main_load,105,200,0,0,90\n')
        self.rows = ('start_ns,wall_ns,x,y,z,objects,mask,0_listener.lua_10\n'
                     '250,100,120,160,1,7,1,75\n500,200,127,167,0,1,-1,0\n')
        self.path.write_text(self.rows)
        self.receipt = '[HOST_DRIVE] GRID squares=2 listeners=1\n'

    def verify(self, enabled=True, server=''):
        return adapter._grid_probe(self.root, dict(options=dict(grid_probe=enabled)), self.receipt, server)

    def test_grid_probe_requires_real_nested_measurements(self):
        result = self.verify()
        self.assertEqual((result['chunk_cpu_ns'], result['native_load_cpu_ns'], result['grid_event_wall_ns']),
                         (600, 90, 300))
        self.assertEqual(result['sampled_listener_ns'], {'0_listener.lua_10': 75})
        for before, after in [('250,100', '130,100'), ('127,167', '128,167'), ('1,75', '1,150'), ('-1,0', '-1,1'),
                              ('500,200', '330,200'), ('500,200', '810,200'), ('-1,0', '1,1')]:
            with self.subTest(change=after), self.assertRaises(ValueError):
                self.path.write_text(self.rows.replace(before, after))
                self.verify()
        self.path.write_text(self.rows)
        stages = self.stages.read_text()
        for changed in (stages.replace('105,200', '50,200'), stages.replace('0,0,90', '0,0,700'),
                        stages + 'chunk,950,980,15,21,10\n', stages + 'chunk_main_load,201,220,0,0,10\n'):
            with self.subTest(stages=changed), self.assertRaises(ValueError):
                self.stages.write_text(changed)
                self.verify()

    def test_grid_probe_is_client_only_and_opt_in(self):
        with self.assertRaises(ValueError):
            self.verify(False)
        with self.assertRaises(ValueError):
            self.verify(server=self.receipt)
        self.receipt = self.receipt.replace('squares=2', 'squares=3')
        with self.assertRaises(ValueError):
            self.verify()


class ActorEvidence(unittest.TestCase):
    def setUp(self):
        cache = tempfile.TemporaryDirectory()
        self.addCleanup(cache.cleanup)
        self.root = Path(cache.name)
        self.file = self.root / 'client1/actors.csv'
        self.file.parent.mkdir()
        self.file.write_text('start,wall,flags,model,bones,action,callback,calls,source\n'
                             '150,900,2,670,400,12,0,0,\n'
                             '2050,350,32,0,0,0,290,1,subscriber.lua\n')
        self.text = ('[HOST_DRIVE] ANIMAL_ENTRY mode=prepare wall=125 cpu=116 bytes=412 keys=cow,hen\n'
                     '[HOST_DRIVE] ANIMAL_READY mode=prepare keys=cow,hen\n'
                     '[HOST_DRIVE] CLOCK side=client event=begin before_ns=100\n'
                     '[HOST_DRIVE] ACTORS seenPost=5 seenEvent=12 samples=2\n')
        self.options = dict(mp_host=True,world_template='/sealed',animal_trial='prepare')
    def check(self, client, server=''):
        return adapter._animal_trial(self.root, dict(options=self.options), client, server)

    def test_controller_cannot_hide_missing_measurements_or_changed_definition_keys(self):
        self.assertEqual(self.check(self.text)['animation_keys'], ['cow','hen'])
        for bad in [self.text.replace('cow,hen','cow',1), self.text.replace('prepare','lazy'),
                    self.text.replace('samples=2','samples=3'), self.text.replace('ANIMAL_ENTRY','OTHER')]:
            with self.assertRaises(ValueError):
                self.check(bad)
        with self.assertRaises(ValueError):
            self.check(self.text,self.text)
        self.file.write_text(self.file.read_text().replace('900,2,670','900,2,960'))
        with self.assertRaises(ValueError):
            self.check(self.text)

    def test_exposure_requires_explicit_restore_and_expected_server_placement(self):
        self.options['animal_encounters'] = True
        with self.assertRaises(ValueError):
            self.check(self.text)
        server = ''.join(f'[HOST_DRIVE] COHORT kind={k} x=10580 y={y} car={y+6}\n'
                         for k,y in [('hen',10534), ('ewe',10399), ('cow',10259)])
        stages = self.file.with_name('host-stages-client.csv')
        stages.with_name('host-drive-client.csv').write_text(
            'channel,phase,start_ns,end_ns,y\ngame,2,100,200,10505\n'
            'game,2,300,400,10370\ngame,2,500,600,10232\n')
        rows = ('stage,container,chunk_x,chunk_y,start_ns,end_ns,queued\n'
                'animal_packet,,0,0,110,180,0\nanimal_init,hen,10582,10536,120,140,1\n'
                'animal_init,hen,10582,10536,150,155,2\n'
                'animal_packet,,0,0,315,380,0\nanimal_init,ewe,10580,10399,320,350,1\n'
                'animal_packet,,0,0,510,580,0\nanimal_init,cow,10580,10259,520,560,1\n')
        for bad in (rows.replace('ewe', 'rat'), rows.replace('10536', '10432'),
                    rows.replace('320,350', '392,410'), rows.replace('510,580', '490,580'),
                    rows.replace('120,140,1', '120,140,2'), rows + rows.split('\n')[-2]):
            stages.write_text(bad)
            with self.assertRaises(ValueError):
                self.check(self.text, server)
        stages.write_text(rows)
        self.assertEqual(self.check(self.text,server)['controlled_encounters'], ['hen','ewe','cow'])
        with self.assertRaises(ValueError):
            self.check(self.text,server.replace('cow','ewe'))
        with self.assertRaises(ValueError):
            self.check(self.text,server + server)

    def test_trial_and_synthetic_population_default_off(self):
        selection = dict(cases=['driving-muldraugh'],kind='mp',mode='toolkit',clients=1,
            languages=['EN'],mods=['ZombieBuddy','PZToolkitJavaPatches','PZSurvivorToolkit','Navigator'],
            resources={'exclusive':True},options=self.options)
        adapter.validate(selection)
        for change in (dict(world_template=None),dict(driving_seed=True),dict(animal_trial='invalid'),
                       dict(animal_trial=False), dict(animal_encounters='false'), dict(grid_probe='false'),
                       dict(zombie_slot_trial=True), dict(zombie_slot_trial='unknown'), dict(map_item_probe=1)):
            with self.assertRaises(ValueError):
                adapter.validate(dict(selection,options={**self.options,**change}))
        for mode in ('native', 'reserve'):
            adapter.validate(dict(selection, options={**self.options, 'zombie_slot_trial': mode}))
        adapter.validate(dict(selection, options={**self.options, 'map_item_probe': True}))
        adapter.validate(dict(selection, options={**self.options, 'cost_probe': True, 'grid_probe': True}))
        for opts in ({'cost_probe': True}, {'cost_probe': 1, 'grid_probe': True},
                     {'cost_probe': True, 'grid_probe': True, 'world_template': None}):
            with self.assertRaises(ValueError):
                adapter.validate(dict(selection, options={**self.options, **opts}))
        with self.assertRaises(ValueError):
            adapter.validate(dict(selection, options={'mp_host': True, 'map_item_probe': True}))
        self.options = {'mp_host':True}
        with self.assertRaises(ValueError):
            adapter.validate(dict(selection, options={**self.options, 'zombie_slot_trial': 'reserve'}))
        with self.assertRaises(ValueError):
            adapter.validate(dict(selection, options={**self.options, 'grid_probe': True}))
        with self.assertRaises(ValueError):
            self.check(self.text)
        self.file.unlink()
        self.assertIsNone(self.check(''))


if __name__ == '__main__':unittest.main()
