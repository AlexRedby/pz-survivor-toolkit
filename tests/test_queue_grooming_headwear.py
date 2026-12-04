"""Reject convincing but physically wrong headwear outcomes in native receipts."""
from copy import deepcopy
import json
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / 'tools'))
from queue_checks.adapters import grooming_headwear as adapter
from queue_checks.adapters import grooming_headwear_verifier as verifier


def placement_proof(mode):
    target = dict(x=100, y=100, z=0)
    actual = dict(x=100.5, y=100.5, z=0, square=target.copy(), currentSquare=target.copy())
    if mode == 'local':
        actual.update(queued=0, timed=False, moving=False, hasPath=False, deferredX=0, deferredY=0)
    return dict(mode=mode, target=target, actual=actual, teleports=int(mode == 'local'),
                centers=int(mode == 'local'), centered=True, stableMs=500,
                quietMs=500 if mode == 'local' else 0, elapsedMs=1100)


def evidence(case='haircut-complete', kind='sp'):
    operation, outcome = case.rsplit('-', 1)
    types = dict(old='Base.Hat_DustMask' if operation == 'dye-beard' else 'Base.Hat_BaseballCap',
                 new='Base.Hat_DustMask' if operation == 'dye-beard' else 'Base.Hat_BaseballCap',
                 scissors='Base.Scissors', book='Base.BookMechanic1')
    if operation != 'haircut':
        types['dye'] = 'Base.HairDyeCommon'
    items = {name: dict(id=i, type=value) for i, (name, value) in enumerate(types.items(), 1)}
    seed = dict(case=case, operation=operation, outcome=outcome, actor=1,
                items=items, location='base:mask' if operation == 'dye-beard' else 'base:hat',
                initialStyle='Fabian', targetStyle='CrewCut', dyeColor=dict(r=25, g=127, b=229),
                placement=dict(x=100, y=100, z=0), placementProof=placement_proof('replica' if kind == 'mp' else 'local'))
    before = dict(case=case, items={name: dict(spec, root=True, condition=10, favorite=True, count=1) for name, spec in items.items()},
                  worn=[dict(id=items['old']['id'], location=seed['location'])], oldWorn=True, newWorn=False, oldReference=True, newReference=True,
                  primary=items['scissors']['id'], secondary=False, hair='Fabian', nonAttached=False, beard='LongScruffy',
                  hairColor=dict(r=51, g=102, b=153), beardColor=dict(r=153, g=102, b=51),
                  dyeAmount=1 if operation != 'haircut' else False, pages=99, totalPages=100)
    seed['baseline'] = deepcopy(before)
    active = deepcopy(before);active.update(worn=[], oldWorn=False)
    final = deepcopy(before);final.update(oldWorn=outcome == 'complete', newWorn=outcome == 'conflict', pages=100)
    if outcome != 'complete':
        final['worn'] = [dict(id=items['new']['id'], location=seed['location'])] if outcome == 'conflict' else []
    if outcome != 'stop':
        if operation == 'haircut':
            final['hair'] = seed['targetStyle']
        else:
            final['dyeAmount'] = .5
            final['beardColor' if operation == 'dye-beard' else 'hairColor'] = deepcopy(seed['dyeColor'])
    action_type = 'ISCutHair' if operation == 'haircut' else 'ISDyeHair'
    duration = 300 if operation == 'haircut' else 120
    authority = dict(deepcopy(final), authority=True)
    row = dict(case=case, noP4=True, editor=True, independentTail=True, tailProgress=True,
               clientPlacement=placement_proof('local'), before=deepcopy(before), after=final, authority=authority,
               producer='ISCharacterScreen.onCutHair' if operation == 'haircut' else 'ISInventoryPaneContextMenu.onDyeHair',
               body=dict(type=action_type, admittedDuration=duration, effectiveDuration=duration, nativeDuration=duration,
                         sourceBound=True, progress=True, delta=.25, nativePresent=True, nativeRef='native-body', snapshot=deepcopy(active),
                         boundaries=[dict(phase='complete', succeeded=True)] if kind == 'sp' and outcome != 'stop' else []),
               unwantedReturn=False)
    if kind == 'mp':
        row['ack'] = dict(kind=action_type, transaction=-127, token='00000000-0000-0000-0000-000000000001',
                          state='canceled' if outcome == 'stop' else 'completed')
    if outcome == 'stop':
        row.update(stop=dict(source=action_type + '.forceStop', delta=.25, nativeRef='native-body', snapshot=deepcopy(active), current=True, nativePresent=True),
                   stopDequeued=True, stoppedIdle=deepcopy(active))
    if outcome == 'conflict':
        row.update(intent=dict(producer='ISInventoryPaneContextMenu.wearItem', itemId=items['new']['id'], location=seed['location'],
                               delta=.25, pending=True, snapshot=deepcopy(active)), choiceProgress=True)
    return seed, authority, row


class GroomingHeadwearTests(unittest.TestCase):
    def test_outcomes_are_supported_on_sp_and_menu_host_without_p4(self):
        self.assertNotIn('P4TidyUpMeister', adapter.MODS)
        for kind in ('sp', 'mp'):
            for case in adapter.CASES:
                with self.subTest(kind=kind, case=case):
                    self.assertEqual(verifier.check_case(*evidence(case, kind), kind), [])

    def test_same_type_wrong_identity_or_conflicting_choice_is_rejected(self):
        for case in adapter.CASES:
            seed, authority, row = evidence(case)
            row['after']['items']['old']['id'] = seed['items']['new']['id']
            authority['items']['old']['id'] = seed['items']['new']['id']
            self.assertTrue(verifier.check_case(seed, authority, row, 'sp'))
        for case in ('haircut-conflict', 'dye-hair-conflict', 'dye-beard-conflict'):
            for mutation in ('transient-return', 'wrong-pending-slot', 'pre-enqueued', 'missing-native-wear'):
                seed, authority, row = evidence(case)
                if mutation == 'transient-return': row['unwantedReturn'] = True
                elif mutation == 'wrong-pending-slot': row['intent']['location'] = 'base:back'
                elif mutation == 'pre-enqueued': row['intent']['delta'] = 0
                else: row['choiceProgress'] = False
                with self.subTest(case=case, mutation=mutation):
                    self.assertTrue(verifier.check_case(seed, authority, row, 'sp'))

    def test_stop_requires_paid_native_removal_dequeue_and_unchanged_appearance(self):
        for case in ('haircut-stop', 'dye-hair-stop', 'dye-beard-stop'):
            for mutation in ('before-native-removal', 'no-java', 'not-dequeued', 'returned-at-idle', 'completed-instead'):
                seed, authority, row = evidence(case)
                if mutation == 'before-native-removal': row['body']['snapshot']['oldWorn'] = True
                elif mutation == 'no-java': row['stop']['nativePresent'] = False
                elif mutation == 'not-dequeued': row['stopDequeued'] = False
                elif mutation == 'returned-at-idle': row['stoppedIdle']['oldWorn'] = True
                else: row['body']['boundaries'].append(dict(phase='complete', succeeded=True))
                with self.subTest(case=case, mutation=mutation):
                    self.assertTrue(verifier.check_case(seed, authority, row, 'sp'))

    def test_exact_native_dye_cost_color_and_unrelated_appearance_are_required(self):
        for case in ('dye-hair-complete', 'dye-beard-complete', 'dye-hair-stop', 'dye-beard-stop'):
            for field in ('dyeAmount', 'hairColor', 'beardColor'):
                seed, authority, row = evidence(case)
                row['after'][field] = .25 if field == 'dyeAmount' else dict(r=0, g=0, b=0)
                authority[field] = deepcopy(row['after'][field])
                with self.subTest(case=case, field=field):
                    self.assertTrue(verifier.check_case(seed, authority, row, 'sp'))

    def test_host_completion_requires_sealed_native_terminal_state(self):
        for case in adapter.CASES:
            for mutation in ('token', 'transaction', 'state'):
                seed, authority, row = evidence(case, 'mp')
                row['ack'][mutation] = {'token': 'invented', 'transaction': 0, 'state': 'started'}[mutation]
                with self.subTest(case=case, mutation=mutation):
                    self.assertTrue(verifier.check_case(seed, authority, row, 'mp'))

    def test_actual_native_duration_and_source_are_required(self):
        for field, value in (('sourceBound', False), ('effectiveDuration', 1), ('nativeDuration', 200), ('progress', False)):
            rows = evidence()
            rows[2]['body'][field] = value
            with self.subTest(field=field):
                self.assertTrue(verifier.check_case(*rows, 'sp'))

    def test_process_receipts_missing_or_duplicated_cannot_pass(self):
        for kind in ('sp', 'mp'):
            selection = dict(cases=['haircut-complete'], kind=kind)
            seed, authority, row = evidence(kind=kind)
            def record(event, data): return verifier.PREFIX + event + ' ' + json.dumps(data)
            a = [record('PREPARED', seed), record('AUTHORITY', authority)]
            c = [record('EVIDENCE', row), record('COMPLETE', dict(cases=selection['cases']))]
            with tempfile.TemporaryDirectory() as directory:
                root = Path(directory)
                if kind == 'mp': (root / 'server-launch.log').write_text('\n'.join(a))
                (root / 'client1-launch.log').write_text('\n'.join(c if kind == 'mp' else a + c))
                self.assertEqual(verifier.verify(root, selection, {})['issues'], [])
                (root / 'client1-launch.log').write_text('\n'.join((c if kind == 'mp' else a + c) + [record('EVIDENCE', row)]))
                self.assertTrue(verifier.verify(root, selection, {})['issues'])

    def test_selection_rejects_p4_saved_world_dedicated_host_and_duplicate_cases(self):
        selection = dict(cases=list(adapter.CASES), kind='mp', mode='toolkit', clients=1,
                         languages=['EN'], mods=list(adapter.MODS), options=dict(mp_host=True))
        adapter.validate(selection)
        for patch in (dict(mods=adapter.MODS + ['P4TidyUpMeister']), dict(clients=True), dict(options={}),
                      dict(options=dict(mp_host=True, world_template='old-world')), dict(cases=[adapter.CASES[0]] * 2)):
            with self.subTest(patch=patch), self.assertRaises(ValueError):
                adapter.validate(dict(selection, **patch))

    @unittest.skipUnless(shutil.which('luajit'), 'LuaJIT unavailable')
    def test_native_fixture_lua_syntax(self):
        for path in (ROOT / 'tests/native_queue/grooming-headwear').rglob('*.lua'):
            with tempfile.TemporaryDirectory() as directory:
                result = subprocess.run([shutil.which('luajit'), '-b', str(path), str(Path(directory) / 'fixture.luac')],
                                        capture_output=True, text=True)
                self.assertEqual(result.returncode, 0, str(path) + ': ' + result.stderr)


if __name__ == '__main__':
    unittest.main()
