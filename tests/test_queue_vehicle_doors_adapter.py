"""Passenger acceptance cannot reuse driver-only or incomplete layout evidence."""
from pathlib import Path
import sys
import tempfile
import unittest

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / 'tools'))
from queue_checks.adapters import vehicle_doors as adapter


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


if __name__ == '__main__':
    unittest.main()
