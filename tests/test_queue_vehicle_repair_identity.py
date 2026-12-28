import tempfile
import unittest
from pathlib import Path

from tools.queue_checks.adapters import vehicle_part_restoration as adapter


class RepairIdentityTests(unittest.TestCase):
    def test_isolated_capture_cannot_supply_a_restoration_pass(self):
        case = adapter.REPAIR_IDENTITY
        spec = next(c for c in adapter.definitions()[adapter.SUITE]['cases'] if c['id'] == case)
        self.assertEqual(spec['capability'], 'capture')
        for mode in ('native', 'toolkit'):
            selection = dict(cases=[case], kind='mp', clients=1, mode=mode, languages=['EN'],
                             mods=adapter.MODS, options={'mp_host': True})
            adapter.validate(selection)
            with self.assertRaises(ValueError):
                adapter.validate(dict(selection, cases=['install-bag', case]))
            with tempfile.TemporaryDirectory() as tmp:
                for role in ('client1', 'server'):
                    (Path(tmp) / (role + '-launch.log')).write_text('')
                report = adapter.verify(tmp, selection, {})
                self.assertEqual(report['outcomes'][0]['status'], 'failed')
                self.assertTrue(report['issues'])
