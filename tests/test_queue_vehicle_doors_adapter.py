"""Passenger acceptance cannot reuse driver-only or incomplete layout evidence."""
from pathlib import Path
import copy
import json
import sys
import tempfile
import unittest

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / 'tools'))
from queue_checks.adapters import vehicle_doors as adapter
from queue_checks.adapters import dashboard_radio_verifier as radio


class VehicleDoorPassengerAdapterTests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.addCleanup(self.temp.cleanup)
        self.root = Path(self.temp.name)
        self.selection = dict(cases=['close'], kind='sp', mode='toolkit', clients=1,
                              languages=['EN'], mods=['PZSurvivorToolkit', 'RealisticDash'],
                              options={'passenger_ui': True})
        self.log = self.root / 'client1-launch.log'
        self.log.write_text(''.join(adapter.MARKER + 'PASS ' + check + '\n'
                                   for check in adapter.passenger_checks())
                            + adapter.MARKER + 'COMPLETE passenger-ui\n')
        shots = self.root / 'client1/Screenshots'
        shots.mkdir(parents=True)
        for check in adapter.passenger_checks()[1:]:
            (shots / ('vehicle-doors-' + check + '.png')).write_bytes(b'capture')

    def verify(self):
        return adapter.verify(self.root, self.selection, {})

    def test_requires_real_passenger_dashboard_and_sp(self):
        adapter.validate(self.selection)
        for changes in ({'kind': 'mp'}, {'mods': ['PZSurvivorToolkit']},
                        {'options': {'passenger_ui': True, 'idle_ui': True}}):
            with self.subTest(changes=changes), self.assertRaises(ValueError):
                adapter.validate(dict(self.selection, **changes))

    def test_accepts_complete_distinct_layout_and_scale_evidence(self):
        self.assertEqual(self.verify()['issues'], [])
        original = self.log.read_text()
        for check in ('passenger_0.75x_retracted', 'passenger_2x_closed'):
            with self.subTest(check=check):
                self.log.write_text(original.replace(adapter.MARKER + 'PASS ' + check + '\n', ''))
                self.assertTrue(self.verify()['issues'])
        self.log.write_text(original + adapter.MARKER + 'COMPLETE passenger-ui\n')
        self.assertTrue(self.verify()['issues'])

    def test_requires_retained_settled_screenshots(self):
        (self.root / 'client1/Screenshots/vehicle-doors-passenger_1.4x_restored.png').unlink()
        self.assertTrue(self.verify()['issues'])

    def test_optional_video_cannot_finish_without_completed_recording(self):
        self.selection['options'].update(passenger_video=True, ffmpeg=sys.executable)
        adapter.validate(self.selection)
        self.assertTrue(self.verify()['issues'])
        self.log.write_text(self.log.read_text() + adapter.MARKER + 'VIDEO complete\n')
        self.assertEqual(self.verify()['issues'], [])


class DashboardRadioVerifierTests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.addCleanup(self.temp.cleanup)
        self.root = Path(self.temp.name)
        self.seed = dict(vehicleId=1, radioId=2, discId=3, index=4, name='Retail CD',
                         spareId=5, spareIndex=6, tailId=7, bagId=8)
        common = dict(vehicleId=1, radioId=2, occupied=True, spareId=5, spareIndex=6,
                      spareInBag=True, bagWorn=True)
        ready = dict(common, media=-1, hasMedia=False, originalPresent=True,
                     discs=[dict(id=3, index=4)], water=1)
        inserted = dict(common, media=4, hasMedia=True, originalPresent=False, discs=[], water=0)
        ejected = dict(common, media=-1, hasMedia=False, originalPresent=False,
                       discs=[dict(id=9, index=4)], water=0)
        self.states = [ready, inserted, inserted, ejected, ejected, inserted]

    def records(self, kind):
        displays = []
        for index in range(len(radio.PHASES)):
            cd = index in (1, 2)
            displays.append(dict(source='cd' if cd else 'radio', shared='cd' if cd else 'radio',
                                 cache='Retail CD' if index in (1, 2, 5) else False,
                                 powered=True, left='VOL 0', right='CD' if cd else '90.0',
                                 middle='CD PAUSED' if cd else '',
                                 loaded='Recording title' if index in (1, 2, 5) else False,
                                 peerCount=[1, 2, 2, 3, 3, 5][index] if kind == 'mp' else 0))
        rows = [('SEED', self.seed)]
        for phase, state, display in zip(radio.PHASES, self.states, displays):
            rows.extend([('AUTHORITY', dict(phase=phase, state=state)),
                         ('OWNER', dict(phase=phase, state=state)),
                         ('UI', dict(phase=phase, state=display))])
        for index, (phase, disc) in enumerate(zip(radio.PHASES[1:], [3, 0, 0, 9, 9])):
            rows.extend([('ACTION', dict(phase=phase, type='PZSTVehicleRadioMediaAction', radioId=2,
                                        index=4, discId=disc, remove=phase in ('eject', 'stop-eject'), duration=30)),
                         ('SUBMIT', dict(phase=phase, state=copy.deepcopy(displays[index]))),
                         ('ACTIVE', dict(phase=phase, progress=.2, state=copy.deepcopy(displays[index])))])
        rows.extend(('STOP', dict(phase=phase, progress=.2)) for phase in ('stop-eject', 'stop-insert'))
        rows.append(('MANUAL', dict(phase='manual-insert', state=copy.deepcopy(displays[4]))))
        if kind == 'mp':
            rows.extend(('PEER', dict(vehicleId=1, source=source)) for source in ('radio', 'cd', 'radio', 'cd', 'radio'))
        rows.append(('COMPLETE', dict(case=radio.RADIO_CASE)))
        return rows

    def verify(self, rows, kind='sp'):
        text = ''.join(radio.RADIO + event + ' ' + json.dumps(row) + '\n' for event, row in rows)
        (self.root / 'client1-launch.log').write_text(text)
        (self.root / 'server-launch.log').write_text(text)
        return radio.verify(self.root, dict(kind=kind), {})['issues']

    def test_accepts_local_and_host_returned_broadcast_evidence(self):
        for kind in ('sp', 'mp'):
            with self.subTest(kind=kind):
                self.assertEqual(self.verify(self.records(kind), kind), [])

    def test_rejects_premature_ui_and_cancelled_effects(self):
        for event, phase, key, value in [('SUBMIT', 'insert', 'cache', 'Retail CD'),
                                          ('ACTIVE', 'eject', 'shared', 'radio'),
                                          ('UI', 'stop-eject', 'cache', False),
                                          ('UI', 'stop-insert', 'source', 'cd'),
                                          ('UI', 'manual-insert', 'source', 'cd')]:
            with self.subTest(event=event, phase=phase, key=key):
                rows = self.records('sp')
                target = next(row for name, row in rows if name == event and row.get('phase') == phase)
                target['state'][key] = value
                self.assertTrue(self.verify(rows))

    def test_requires_exact_returned_broadcasts_and_both_active_cancellations(self):
        rows = self.records('mp')
        self.assertTrue(self.verify([(event, row) for event, row in rows if event != 'PEER'], 'mp'))
        rows = self.records('sp')
        self.assertTrue(self.verify([(event, row) for event, row in rows
                                     if event != 'STOP' or row['phase'] != 'stop-eject']))


if __name__ == '__main__':
    unittest.main()
