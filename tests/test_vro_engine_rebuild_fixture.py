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


def fixture(case='borrowed-wrench', offset=0):
    lightbar = case.startswith('borrowed-screwdriver-lightbar')
    part_types = ['Base.ElectronicsScrap'] * 5 + ['Base.ElectricWire'] if lightbar else ['Base.EngineParts'] * 5
    tool_type, part_id = ('Base.Screwdriver', 'lightbar') if lightbar else ('Base.Wrench', 'Engine')
    seed = dict(case=case, vehicleId=91, bagId=1 + offset, toolId=2 + offset, toolCondition=80,
                toolType=tool_type, partId=part_id, primaryId=3 + offset, secondaryId=4 + offset,
                level=1, duration=100 if lightbar else 200, partTypes=part_types,
                partIds=list(range(5 + offset, 5 + offset + len(part_types))))
    before = dict(case=case, vehicleId=91, partId=part_id, condition=90, quality=50,
                  bagId=seed['bagId'], toolId=seed['toolId'], toolType=tool_type, toolCondition=80,
                  toolSource='bag', bagWorn=True, primary=seed['primaryId'], secondary=seed['secondaryId'],
                  originalPrimaryPresent=True, hoodOpen=False,
                  parts=[dict(id=i, present=True, type=t) for i, t in zip(seed['partIds'], part_types)])
    seed['baseline'] = before
    after = dict(before, condition=100, quality=50 if lightbar else 100,
                 primary=False if lightbar else seed['primaryId'],
                 parts=[dict(id=i, present=False, type=False) for i in seed['partIds']])
    evidence = dict(case=case, editor=not case.endswith('-editor-off'), noP4=True, menuCallback=True,
                    bodyProgress=True, borrowedAtStart=True, bodyPerformed=True,
                    nativeDuration=seed['duration'], after=after, authority=after)
    if lightbar:
        evidence['menu'] = dict(partId=part_id, repairBlocks=1, targetCondition=100, requiredSkillLevel=1,
                               requiredParts={'Base.ElectronicsScrap': 5, 'Base.ElectricWire': 1,
                                              'Base.LightBulb': 0, 'Base.Amplifier': 0})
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
        for case in A.CASES[:4]:
            A.check(*fixture(case))
        for key, value in [('toolId', 99), ('bagId', 99), ('toolSource', 'root'), ('primary', 2),
                           ('condition', 90), ('quality', 50), ('toolCondition', 79), ('hoodOpen', True)]:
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
            for cases in [A.CASES[:4], *([case] for case in A.CASES[:4])]:
                selected = dict(self.selection(kind), cases=cases)
                A.validate(selected)
                client, server = [], []
                for index, case in enumerate(cases):
                    seed, result, evidence = fixture(case, index * 100)
                    client.append(A.PREFIX + 'EVIDENCE ' + json.dumps(evidence))
                    for event, row in [('PREPARED', seed), ('AUTHORITY', result)]:
                        server.append(A.PREFIX + event + ' ' + json.dumps(row))
                client.append(A.PREFIX + 'COMPLETE ' + json.dumps(dict(cases=cases)))
                if kind == 'sp': client = server + client
                with tempfile.TemporaryDirectory() as tmp:
                    path = Path(tmp);(path / 'client1-launch.log').write_text('\n'.join(client))
                    (path / 'server-launch.log').write_text('\n'.join(server))
                    self.assertEqual([], A.verify(path, selected, {})['issues'])
                    (path / 'client1-launch.log').write_text('\n'.join(client + client))
                    self.assertTrue(A.verify(path, selected, {})['issues'])

    def test_lightbar_requires_native_menu_payment_and_displaced_grip(self):
        for mutate in (
            lambda seed, after, evidence: after.update(primary=seed['primaryId']),
            lambda seed, after, evidence: after.update(originalPrimaryPresent=False),
            lambda seed, after, evidence: after['parts'][-1].update(present=True),
            lambda seed, after, evidence: seed['baseline']['parts'][-1].update(type='Base.ElectronicsScrap'),
            lambda seed, after, evidence: evidence['menu']['requiredParts'].update({'Base.ElectricWire': 0}),
            lambda seed, after, evidence: evidence['menu'].update(repairBlocks=2),
        ):
            seed, after, evidence = fixture(A.CASES[2])
            mutate(seed, after, evidence)
            with self.assertRaises(ValueError):
                A.check(seed, after, evidence)
        seed, after, evidence = fixture(A.CASES[2])
        authority = copy.deepcopy(after)
        authority['parts'][-1]['present'] = True
        with self.assertRaises(ValueError):
            A.check(seed, authority, evidence)

    @unittest.skipUnless(shutil.which('luajit') or shutil.which('lua'), 'Lua runtime unavailable')
    def test_lua_validator_checks_exact_return_and_parts(self):
        def lua(value):
            if isinstance(value, dict): return '{' + ','.join('[' + lua(k) + ']=' + lua(v) for k, v in value.items()) + '}'
            if isinstance(value, list): return '{' + ','.join(map(lua, value)) + '}'
            if isinstance(value, bool): return str(value).lower()
            return json.dumps(value)
        module = ROOT / 'tests/native_queue/vro-engine-rebuild/shared/QueueVROEngineRebuild.lua'
        for case in A.CASES[:4]:
            seed, after, _ = fixture(case)
            script = "function require()return {attach=function()end}end\nlocal F=dofile(" + json.dumps(str(module)) + ")\n"
            script += 'local ids,a=' + lua(seed) + ',' + lua(after) + '\n'
            script += "assert(F.valid(ids,a));a.toolSource='root';assert(not F.valid(ids,a));a.toolSource='bag';a.parts[1].present=true;assert(not F.valid(ids,a))"
            result = subprocess.run([shutil.which('luajit') or shutil.which('lua'), '-'], input=script, text=True, capture_output=True)
            self.assertEqual(0, result.returncode, result.stdout + result.stderr)
