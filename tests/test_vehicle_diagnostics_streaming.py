import tempfile
import unittest
from pathlib import Path

from tools.queue_checks.adapters.vehicle_diagnostics import MARKER, _streaming


class VehicleStreamingTests(unittest.TestCase):
    def test_requires_both_replicas_to_reload_and_the_same_running_host_vehicle_to_persist(self):
        server = [
            'STREAM before sql=13 token=owner net=2 engine=true',
            'STREAM retained sql=13 token=owner net=2 bothAway=true chunkPresent=true dbLoaded=true engine=true',
            'STREAM reloaded sql=13 token=owner net=2 engine=true sameAuthority=true',
            'STREAM cleanup sql=13 token=owner bothRestored=true',
        ]
        with tempfile.TemporaryDirectory() as folder:
            root = Path(folder)
            def write(role, lines):
                (root / (role+'-launch.log')).write_text('\n'.join(MARKER + row for row in lines))
            write('server', server)
            for role in ('client1', 'client2'):
                write(role, [f'STREAM away role={role} token=owner squareAbsent=true vehicleAbsent=true',
                             f'STREAM return role={role} token=owner net=2 engine=true newInstance=true'])
            self.assertEqual(_streaming(root)[0], [])
            for previous, wrong in [('sql=13', 'sql=8'), ('dbLoaded=true', 'dbLoaded=false'),
                                    ('sameAuthority=true', 'sameAuthority=false'), ('engine=true', 'engine=false')]:
                corrupted = server.copy()
                index = 1 if previous.startswith('dbLoaded') else 2
                corrupted[index] = corrupted[index].replace(previous, wrong)
                write('server', corrupted)
                self.assertTrue(_streaming(root)[0], wrong)
            write('server', server)
            write('client2', ['STREAM return role=client2 token=owner net=2 engine=true newInstance=true'])
            self.assertTrue(_streaming(root)[0])
