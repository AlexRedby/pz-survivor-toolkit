"""Cross-check both sides of the actual cooler lifecycle and reject partial evidence."""
import json
from pathlib import Path
import sys
import tempfile
import unittest
from unittest.mock import patch
import hashlib

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / 'tools'))
from queue_checks.adapters import fridge_sweep as adapter, fridge_trial


def log(role, token='fixture'):
    rows = []
    def add(event, **fields):
        rows.append(adapter.MARKER + event + ' ' + json.dumps(dict(role=role, token=token, **fields)))
    for i, step in enumerate(['armed', 'auto-off', 'on', 'off', 'repair', 'restored']):
        if step == 'auto-off' and role == 'server':
            add('RECEIVED', requests=1, empty=True)
        if step == 'repair' and role == 'client':
            add('AWAY', distance=21, cleared=True)
        off = step in ('auto-off', 'off', 'repair')
        add('STATE', step=step, index=1, sprite='appliances_refrigeration_01_40',
            empty=True, freezer='freezeroff' if off else 'freezer',
            kind='fridgeoff' if off else 'fridge', temperature=1 if off else .2,
            auto=i<2, powered=True, distance=1 if i else 21, requests=int(i>0),
            radius=0 if off else 2, active=not off, suppressed=off)
    add('COMPLETE')
    return '\n'.join(rows)


class FridgeSweepTests(unittest.TestCase):
    def test_only_client_compiles_reviewed_trial_and_both_roles_keep_stock(self):
        selection = dict(options=dict(fridge_trial='Optimized'),
                         mods=['ZombieBuddy', 'NicksTurnOffFridges', 'PZToolkitJavaPatches'])
        self.assertEqual(fridge_trial.environment(selection, 'server'), {})
        arm = 'Optimized'
        receipt = f"[FridgeTrial] verified arm={arm} sha256={fridge_trial.HASHES[arm]}"
        logs = receipt + '\n[TurnOffFridges/Light] loaded'
        with tempfile.TemporaryDirectory() as tmp, patch.dict(
                fridge_trial.HASHES, Control=hashlib.sha256(b'stock').hexdigest()):
            root = Path(tmp)
            for role in ('client1', 'server'):
                path = root / role / fridge_trial.TARGET
                path.parent.mkdir(parents=True)
                path.write_bytes(b'stock')
            self.assertEqual(fridge_trial.verify(root, selection, logs, '')['arm'], arm)
            for wrong, server in (('', ''), (logs, receipt), (logs + '\n[FridgeTrial] rejected', ''),
                                  (logs.replace(arm, 'Control'), ''), (logs + ' [TurnOffFridges/Light] sweep failed', '')):
                with self.assertRaises(ValueError):
                    fridge_trial.verify(root, selection, wrong, server)
            path.write_bytes(b'changed')
            with self.assertRaises(ValueError):
                fridge_trial.verify(root, selection, logs, '')
            with self.assertRaises(ValueError):
                fridge_trial.verify(root, {}, logs, '')

    def test_bad_evidence(self):
        for role, before, after in (
            ('server', 'RECEIVED ', 'OTHER '),
            ('client', '"empty": true', '"empty": false'),
            ('server', '"freezeroff"', '"freezer"'),
            ('server', '"requests": 1', '"requests": 0'),
            ('server', '"temperature": 1', '"temperature": 0.2'),
            ('client', '"distance": 21', '"distance": 15'),
            ('client', '"suppressed": true', '"suppressed": false'),
            ('client', '"active": true', '"active": false'),
            ('client', '"cleared": true', '"cleared": false'),
            ('client', 'AWAY ', 'OTHER '),
        ):
            with self.subTest(field=before), self.assertRaises(ValueError):
                adapter.check(log(role).replace(before, after), role)

    def test_pair_identity(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            (root/'client1-launch.log').write_text(log('client'))
            server = root/'server-launch.log'
            server.write_text(log('server'))
            self.assertEqual(adapter.verify(root, {}, {})['issues'], [])
            server.write_text(log('server', 'other'))
            self.assertTrue(adapter.verify(root, {}, {})['issues'])
