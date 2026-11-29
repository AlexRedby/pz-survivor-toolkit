"""Focused registration/receipt regressions; mock receipts do not prove live gameplay."""
import copy
import json
from pathlib import Path
import shutil
import subprocess
import tempfile
import unittest
from unittest.mock import patch
from tools.queue_checks import adapters
from tools.queue_checks.adapters import vro_engine_rebuild as A

ROOT = Path(__file__).resolve().parents[1]


def fixture(case='borrowed-wrench'):
    seed = dict(case=case, vehicleId=91, bagId=1, wrenchId=2, wrenchCondition=80,
                primaryId=3, secondaryId=4, level=1, duration=200, partIds=[5, 6, 7, 8, 9])
    before = dict(case=case, vehicleId=91, condition=90, quality=50, bagId=1, wrenchId=2,
                  wrenchType='Base.Wrench', wrenchCondition=80, wrenchSource='bag', bagWorn=True,
                  primary=3, secondary=4, hoodOpen=False,
                  parts=[dict(id=i, present=True, type='Base.EngineParts') for i in seed['partIds']])
    seed['baseline'] = before
    after = dict(before, condition=100, quality=100,
                 parts=[dict(id=i, present=False, type=False) for i in seed['partIds']])
    evidence = dict(case=case, editor=case == 'borrowed-wrench', noP4=True, menuCallback=True,
                    bodyProgress=True, borrowedAtStart=True, bodyPerformed=True,
                    nativeDuration=200, after=after, authority=after)
    return seed, after, evidence


class VROEngineRebuildTests(unittest.TestCase):
    def selection(self, kind='sp'):
        return dict(suite=A.SUITE, cases=list(A.CASES), kind=kind, mode='toolkit', clients=1,
                    languages=['EN'], mods=list(A.MODS), options={'mp_host': True} if kind == 'mp' else {})

    def test_registration_and_no_p4_topology(self):
        self.assertIs(adapters.get(A.SUITE), A)
        self.assertNotIn('P4TidyUpMeister', A.MODS)
        for kind in ('sp', 'mp'):
            A.validate(self.selection(kind))
        for change in (dict(mods=A.MODS + ['P4TidyUpMeister']), dict(clients=2), dict(cases=A.CASES[::-1]),
                       dict(options={'world_template': '/unaccepted'}), dict(kind='mp', options={})):
            with self.assertRaises(ValueError):
                A.validate(dict(self.selection(), **change))
        self.assertNotIn('shared_session', A.definitions()[A.SUITE])

    def test_stage_reuses_startup_and_declared_sandbox_key(self):
        with tempfile.TemporaryDirectory() as tmp, patch.object(A, 'audit_bridge'):
            cache = Path(tmp)
            for side in ('client', 'shared', 'server'):
                (cache / 'mods/ActionQueueTest/42/media/lua' / side).mkdir(parents=True)
            runtime = dict(roles={'client1': dict(cache=str(cache))})
            A.stage(ROOT, tmp, None, None, self.selection(), {}, runtime)
            self.assertIs(runtime['fixture']['sandbox']['VRO_EnableEngineRebuild'], True)
            self.assertNotIn('VRO_IsEngineRebuildEnabled', runtime['fixture']['sandbox'])
            self.assertTrue((cache / 'mods/ActionQueueTest/42/media/lua/client/ZZStartup.lua').is_file())
        self.assertTrue(all(path.is_file() for path in A.sources(ROOT, self.selection())))

    def test_receipts_reject_wrong_tool_origin_hands_effect_payment_and_native_proof(self):
        A.check(*fixture())
        A.check(*fixture(A.CASES[1]))
        for key, value in [('wrenchId', 99), ('bagId', 99), ('wrenchSource', 'root'), ('primary', 2),
                           ('condition', 90), ('quality', 50), ('wrenchCondition', 79), ('hoodOpen', True)]:
            seed, after, evidence = copy.deepcopy(fixture())
            after[key] = value
            with self.subTest(key=key), self.assertRaises(ValueError):
                A.check(seed, after, evidence)
        for key in ('menuCallback', 'noP4', 'bodyProgress', 'borrowedAtStart', 'bodyPerformed'):
            seed, after, evidence = copy.deepcopy(fixture());evidence[key] = False
            with self.subTest(key=key), self.assertRaises(ValueError):
                A.check(seed, after, evidence)
        seed, after, evidence = copy.deepcopy(fixture());after['parts'][0]['present'] = True
        with self.assertRaises(ValueError):
            A.check(seed, after, evidence)
        seed, after, evidence = copy.deepcopy(fixture());seed['partIds'][1] = seed['partIds'][0]
        with self.assertRaises(ValueError):
            A.check(seed, after, evidence)

    def test_ordered_bank_and_host_authority_receipts(self):
        for kind in ('sp', 'mp'):
            selected = self.selection(kind)
            client, server = [], []
            for case in A.CASES:
                seed, result, evidence = fixture(case)
                # Every phase receives fresh identities.
                if case == A.CASES[1]:
                    for row in (seed, seed['baseline'], result):
                        for key in ('bagId', 'wrenchId', 'primaryId', 'secondaryId', 'primary', 'secondary'):
                            if key in row: row[key] += 100
                    seed['partIds'] = [i + 100 for i in seed['partIds']]
                    for row in (seed['baseline'], result):
                        for item in row['parts']: item['id'] += 100
                client.append(A.PREFIX + 'EVIDENCE ' + json.dumps(evidence))
                for event, row in [('PREPARED', seed), ('AUTHORITY', result)]:
                    server.append(A.PREFIX + event + ' ' + json.dumps(row))
            client.append(A.PREFIX + 'COMPLETE ' + json.dumps(dict(cases=A.CASES)))
            if kind == 'sp': client = server + client
            with tempfile.TemporaryDirectory() as tmp:
                path = Path(tmp);(path / 'client1-launch.log').write_text('\n'.join(client))
                (path / 'server-launch.log').write_text('\n'.join(server))
                self.assertEqual([], A.verify(path, selected, {})['issues'])
                (path / 'client1-launch.log').write_text('\n'.join(client + client))
                self.assertTrue(A.verify(path, selected, {})['issues'])

    @unittest.skipUnless(shutil.which('luajit') or shutil.which('lua'), 'Lua runtime unavailable')
    def test_lua_validator_checks_exact_return_and_parts(self):
        seed, after, _ = fixture()
        def lua(value):
            if isinstance(value, dict): return '{' + ','.join('[' + lua(k) + ']=' + lua(v) for k, v in value.items()) + '}'
            if isinstance(value, list): return '{' + ','.join(map(lua, value)) + '}'
            if isinstance(value, bool): return str(value).lower()
            return json.dumps(value)
        module = ROOT / 'tests/native_queue/vro-engine-rebuild/shared/QueueVROEngineRebuild.lua'
        script = "function require()return {}end\nlocal F=dofile(" + json.dumps(str(module)) + ")\n"
        script += 'local ids,a=' + lua(seed) + ',' + lua(after) + '\n'
        script += "assert(F.valid(ids,a));a.wrenchSource='root';assert(not F.valid(ids,a));a.wrenchSource='bag';a.parts[1].present=true;assert(not F.valid(ids,a))"
        result = subprocess.run([shutil.which('luajit') or shutil.which('lua'), '-'], input=script, text=True, capture_output=True)
        self.assertEqual(0, result.returncode, result.stdout + result.stderr)
