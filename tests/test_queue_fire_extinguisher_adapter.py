"""Extinguishing must prove its exact native effect before earning hand restore."""
import copy
import json
from pathlib import Path
import sys
import tempfile
import unittest

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / 'tools'))
from queue_checks.adapters import fire_extinguisher as E
from queue_checks.adapters.razor_restoration import MODS


def evidence(case, kind='sp', survives=True, stopped_depletion=False):
    stop, noop, last = case == 'extinguisher-stop', case == 'extinguisher-already-out', case == 'extinguisher-last-charge'
    spent = not stop and not noop
    initial = 1 if last else 3
    prep = dict(case=case, trial=1, editor=case != 'extinguisher-editor-off', actionType='ISPutOutFire', nativeDuration=50,
                tool=101, oldPrimary=102, oldSecondary=103, book=104, resources=[])
    later = case == 'extinguisher-later-primary'
    restored = spent and not later
    if later: prep['replacement'] = 105
    for role, name in E.roles(prep):
        prep['resources'].append(dict(role=role, kind=name, id=prep[role], condition=100,
                                      initialUses=initial if role == 'tool' else 0))
    def snap(uses, burning, primary, read=False, absent=False):
        rows = [dict(id=entry['id'], kind=entry['kind'], count=0 if absent and n == 0 else 1,
                     root=not (absent and n == 0), condition=False if absent and n == 0 else 100,
                     uses=uses if n == 0 else 0) for n, entry in enumerate(prep['resources'])]
        return dict(fire=dict(burning=burning, objects=int(burning)), resources=rows,
                    primary=primary, secondary=103, tailRead=read)
    before = snap(initial, True, 102)
    after = snap(initial-int(spent), stop, 105 if later else 102 if spent else 101, not stop, last and not survives)
    tail = snap(initial-int(spent), False, False if later else 102 if spent else 101, absent=last and not survives)
    prep['baseline'] = before
    receipt = dict(case=case, trial=1, before=before, after=after, authority=True, invalidated=noop)
    result = dict(id=case, trial=1, status='passed', actionType='ISPutOutFire', nativeDuration=50,
                  editor=prep['editor'], menu=True, cursor=True, noWalk=True, noP4=True, actionProgress=True,
                  tailProgress=not stop, restoreCount=int(restored), restoreBeforeTail=restored,
                  authorityVerified=True, before=before, after=after, toolSurvives=not (last and not survives),
                  stopDelta=.01 if stop else False, tailSnapshot=False if stop else tail,
                  boundaries=[dict(phase='stop', succeeded=True)] if stop or stopped_depletion else
                             [dict(phase='perform', succeeded=True)] + ([] if kind == 'mp' else [dict(phase='complete', succeeded=True)]),
                  bodyEffect=False if stop or kind == 'mp' else snap(initial-int(spent), False,
                         False if last and not survives else 101, absent=last and not survives),
                  authorityCompletion=False, invalidation=False)
    if spent and kind == 'mp':
        result['authorityCompletion'] = dict(transaction=1, kind='ISPutOutFire', token='12345678-1234-1234-1234-123456789abc',
                                              completed=True, nativeRemoved=True)
    if later:
        from tests.test_queue_fire_later_primary import attach_later_evidence
        attach_later_evidence(prep, result)
    authority = ''
    if noop:
        result['invalidation'] = dict(case=case, trial=1, before=snap(initial, True, 101),
                                    after=snap(initial, False, 101), authority=True)
        authority = '[FIRE_TEST] EXTINGUISH_INVALIDATED ' + json.dumps(result['invalidation'])
    client = '[FIRE_TEST] EXTINGUISH_DIAG ' + json.dumps(dict(case=case, trial=1, restoreCount=int(restored), toolSurvives=result['toolSurvives']))
    selection = dict(kind=kind, mode='toolkit', cases=[case], mods=list(MODS), options={'mp_host': kind == 'mp'})
    return selection, result, [prep], [receipt], client, authority


def verify(args):
    return E.verify_case(args[1]['id'], *args)[0]


class FireExtinguisherVerifierTests(unittest.TestCase):
    def test_exact_effect_stop_and_noop_profiles(self):
        for case in E.CASES:
            for kind in ('sp', 'mp'):
                with self.subTest(case=case, kind=kind):
                    args = evidence(case, kind)
                    E.validate(args[0])
                    self.assertEqual(verify(args), [])
        for kind in ('sp', 'mp'):
            with self.subTest(kind=kind, depleted=True):
                self.assertEqual(verify(evidence('extinguisher-last-charge', kind, survives=False)), [])
        self.assertEqual(verify(evidence('extinguisher-last-charge', 'mp', survives=False, stopped_depletion=True)), [])

    def test_done_or_return_without_exact_debit_and_fire_is_rejected(self):
        for mutation in ('wrong-id', 'nested-root', 'unspent', 'still-burning', 'changed-secondary', 'tail-before-restore', 'no-host-effect', 'native-still-present'):
            args = list(copy.deepcopy(evidence('extinguisher-live', 'mp')))
            result = args[1]
            if mutation == 'wrong-id': result['after']['resources'][0]['id'] = 999
            elif mutation == 'nested-root': result['after']['resources'][0]['root'] = False
            elif mutation == 'unspent': result['after']['resources'][0]['uses'] = 3
            elif mutation == 'still-burning': result['after']['fire']['burning'] = True
            elif mutation == 'changed-secondary': result['after']['secondary'] = 999
            elif mutation == 'tail-before-restore': result['tailSnapshot']['primary'] = 101
            elif mutation == 'no-host-effect': result['authorityCompletion'] = False
            elif mutation == 'native-still-present': result['authorityCompletion']['nativeRemoved'] = False
            with self.subTest(mutation=mutation): self.assertTrue(verify(args))

    def test_noop_and_stop_do_not_earn_a_restore(self):
        for case in ('extinguisher-stop', 'extinguisher-already-out'):
            args = list(evidence(case))
            args[1]['restoreCount'] = 1
            args[1]['restoreBeforeTail'] = True
            with self.subTest(case=case): self.assertTrue(verify(args))
        args = list(evidence('extinguisher-already-out', 'mp'))
        args[-1] = ''
        self.assertTrue(verify(args))

    def test_native_force_stop_without_a_lua_stop_callback(self):
        for kind in ('sp', 'mp'):
            args = evidence('extinguisher-stop', kind)
            args[1]['boundaries'] = []
            self.assertEqual(verify(args), [])
            args[1]['boundaries'] = [dict(phase='perform', succeeded=True)]
            self.assertTrue(verify(args))
        args = evidence('extinguisher-live')
        args[1]['boundaries'] = []
        self.assertTrue(verify(args))

    def test_depletion_stop_requires_positive_exact_authority_and_grip(self):
        for mutation in ('receipt', 'spent', 'grip'):
            args = list(evidence('extinguisher-last-charge', 'mp', survives=False, stopped_depletion=True))
            if mutation == 'receipt': args[1]['authorityCompletion'] = False
            elif mutation == 'spent': args[1]['after']['resources'][0]['uses'] = 1
            else: args[1]['tailSnapshot']['primary'] = False
            with self.subTest(mutation=mutation): self.assertTrue(verify(args))
        self.assertTrue(verify(evidence('extinguisher-live', 'mp', stopped_depletion=True)))

    def test_foreign_p4_and_non_host_profiles_are_rejected(self):
        selection = evidence('extinguisher-live')[0]
        for profile in (dict(selection, mode='native'), dict(selection, mods=MODS + ['P4TidyUpMeister']),
                        dict(selection, kind='mp', options={})):
            with self.assertRaises(ValueError): E.validate(profile)

    def test_full_fire_report_checks_extinguisher_placement_and_receipts(self):
        from queue_checks.adapters import fire
        from tests.test_queue_fire_adapter import trial_placement
        for case in E.CASES:
            for kind in ('sp', 'mp'):
                selection, result, preparations, receipts, diagnostic, invalidation = evidence(case, kind)
                selection.update(suite='fire', clients=1, languages=['EN'])
                target = dict(x=19, y=30, z=0)
                preparations[0].update(placement=target, x=20, y=30, z=0, objectIndex=1)
                local, remote, admission = trial_placement(case, 1, target, kind)
                client, server = [], []
                def emit(marker, row, authority=False):
                    (server if authority and kind == 'mp' else client).append(marker + json.dumps(row))
                context = dict(suite='fire', kind=kind, mode='toolkit', actor='client1')
                emit('[QUEUE_CHECK] ', dict(context, event='setup', cases=[case], expected=1, queueEnabled=True, nativeDurations=True))
                emit('[FIRE_TEST] CLIENT_PLACEMENT ', local)
                emit('[FIRE_TEST] AUTHORITY_PLACEMENT ', remote, True)
                emit('[FIRE_TEST] PREPARED ', preparations[0], True)
                emit('[FIRE_TEST] ADMITTED ', admission)
                if invalidation: (server if kind == 'mp' else client).append(invalidation)
                emit('[FIRE_TEST] AUTHORITY ', receipts[0], True)
                client.append(diagnostic)
                emit('[QUEUE_CHECK] ', dict(result, **context, event='case'))
                emit('[QUEUE_CHECK] ', dict(context, event='complete', cases=[case], expected=1, performed=1, failed=0, skipped=0))
                client.append('[FIRE_TEST] COMPLETE')
                with self.subTest(case=case, kind=kind), tempfile.TemporaryDirectory() as tmp:
                    root = Path(tmp)
                    (root / 'client1-launch.log').write_text('\n'.join(client))
                    (root / 'server-launch.log').write_text('\n'.join(server))
                    self.assertEqual(fire.verify(root, selection, {})['issues'], [])
