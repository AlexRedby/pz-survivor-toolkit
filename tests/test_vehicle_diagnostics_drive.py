"""Reject stationary or uncorrelated recordings presented as native driving."""
from pathlib import Path
import sys
import tempfile
import unittest

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / 'tools'))
from queue_checks.adapters import vehicle_diagnostics_drive as drive


class DriveRecordingChecks(unittest.TestCase):
    def setUp(self):
        temporary = tempfile.TemporaryDirectory()
        self.addCleanup(temporary.cleanup)
        self.root = Path(temporary.name)
        positions = [(0, 0), (0, 0), (0, 0), (4, 0), (5, 0), (1, 0), (0, 0), (0, 0), (0, 0), (0, 0)]
        times = [1000, 1200, 1900, 6000, 7000, 11000, 12000, 12500, 13000, 14000]
        lines = []
        for event, pos, time in zip(drive.EVENTS, positions, times):
            speed = 5 if event in ('forward', 'reverse') else 0
            gear = 'R' if event in ('reverse', 'reverse-stopped') else '1'
            lines.append(drive.MARKER + f'DRIVE t={time} event={event} vehicle=41 driver=7 '
                         f'pos={pos[0]},{pos[1]} speed={speed} gear={gear}')
        for side in ('client', 'server'):
            path = self.trace(side)
            path.parent.mkdir(parents=True)
            lines.append(drive.MARKER + f'DRIVE_PATH {side}={path}')
            samples = [(2200, 0), (3500, 2), (5000, 3.5), (7500, 5), (9000, 3), (10500, 1.5)]
            trace = ['[VEHICLE_SYNC] t=1100 event=session state=active']
            for time, x in samples:
                prefix = f'[VEHICLE_SYNC] t={time} side={side} event='
                detail = f' vehicle=41 local={7 if side == "client" else -1} driver=7 owner=7 auth=Local pos={x},0,0 '
                trace.append(prefix + 'state' + detail)
                event = 'send' if side == 'client' else 'receiveServer'
                trace.append(prefix + event + detail + ('allowed=true ' if side == 'server' else '') + f'sample={x},0')
            trace.append('[VEHICLE_SYNC] t=12900 event=session state=off')
            path.write_text('\n'.join(trace) + '\n')
        (self.root / 'client1-launch.log').write_text('\n'.join(lines) + '\n')
        for name in drive.SHOTS:
            shot = self.root / 'client1/Screenshots' / name
            shot.parent.mkdir(parents=True, exist_ok=True)
            shot.touch()

    def trace(self, side):
        return self.root / 'client1/Logs/PZToolkitVehicleTrace' / side / 'vehicle-sync.log'

    def test_native_forward_and_reverse_correlate_with_authorized_packets(self):
        result = drive.verify(self.root)
        self.assertEqual(result['issues'], [])
        self.assertTrue(result['evidence']['packets']['reverse']['correlated'])

    def test_stationary_trace_cannot_pass_with_only_driver_markers(self):
        for side in ('client', 'server'):
            path = self.trace(side)
            import re
            path.write_text(re.sub(r'sample=[^\n]+', 'sample=0,0', path.read_text()))
        self.assertTrue(any('physics packets' in issue for issue in drive.verify(self.root)['issues']))

    def test_server_must_accept_packets_for_this_driver_and_vehicle(self):
        for before, after in [('allowed=true', 'allowed=false'), ('vehicle=41', 'vehicle=42'), ('owner=7', 'owner=8')]:
            with self.subTest(after=after):
                path = self.trace('server')
                original = path.read_text()
                path.write_text(original.replace(before, after))
                self.assertTrue(any('physics packets' in issue for issue in drive.verify(self.root)['issues']))
                path.write_text(original)

    def test_no_packets_after_recording_stop(self):
        path = self.trace('client')
        path.write_text(path.read_text() + '[VEHICLE_SYNC] t=13500 side=client event=state vehicle=41 '
                        'local=7 driver=7 owner=7 auth=Local pos=0,0,0\n')
        self.assertTrue(any('recording start/stop' in issue for issue in drive.verify(self.root)['issues']))

    def test_movement_packets_must_fall_inside_each_driving_leg(self):
        path = self.trace('server')
        path.write_text(path.read_text().replace('t=7500', 't=6100').replace('t=9000', 't=6200').replace('t=10500', 't=6300'))
        self.assertTrue(any('reverse client/server physics packets' in issue
                            for issue in drive.verify(self.root)['issues']))

    def test_incomplete_fixture_returns_actionable_issues(self):
        (self.root / 'client1-launch.log').write_text('')
        self.assertTrue(drive.verify(self.root)['issues'])


if __name__ == '__main__':
    unittest.main()
