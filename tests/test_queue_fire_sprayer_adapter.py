"""Exact sprayer replacement receipts must retain native equipment semantics."""
import copy
import json
from pathlib import Path
import sys
import tempfile
import unittest

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / 'tools'))
from queue_checks.adapters import fire_sprayer as S
from queue_checks.adapters.razor_restoration import MODS


def evidence(kind='sp'):
    case = S.CASES[0]
    prep = dict(case=case, trial=1, tool=101, selected=102, oldSecondary=103, book=104,
                x=20, y=30, z=0, existingOutputs={'99': True}, resources=[])
    for n, (role, name) in enumerate(S.ROLES):
        prep['resources'].append(dict(role=role, kind=name, id=prep[role], condition=1 if n == 0 else 100))
    def item(n, **kwargs):
        entry = prep['resources'][n]
        return dict(id=entry['id'], kind=entry['kind'], count=1, root=True, condition=entry['condition'],
                    amount=False, fluid=False, worn=False, **kwargs)
    active = item(0);active.update(amount=2, fluid='Water', worn=True)
    output = dict(active, id=105, kind='Base.KnapsackSprayer_Stowed')
    before = dict(input=active, outputs=[], back=101, backCanonical=True, primary=101, secondary=103,
                  selected=item(1), tailRead=False)
    tail = dict(before, input=False, outputs=[output], back=105, primary=102)
    after = dict(tail, tailRead=True)
    prep['baseline'] = copy.deepcopy(before)
    result = dict(id=case, trial=1, status='passed', actionType='ISEquipWeaponAction', nativeDuration=50,
                  explicitEquip=True, noP4=True, actionProgress=True, tailProgress=True, authorityVerified=True,
                  before=before, after=after, tailSnapshot=tail, bodyEffect=tail if kind == 'sp' else False,
                  boundaries=[dict(phase='perform', succeeded=True)] +
                    ([dict(phase='complete', succeeded=True)] if kind == 'sp' else []))
    receipt = dict(case=case, trial=1, before=copy.deepcopy(before), after=copy.deepcopy(after), authority=True)
    diagnostic = '[FIRE_TEST] SPRAYER_DIAG ' + json.dumps(dict(case=case, trial=1))
    selection = dict(kind=kind, mode='toolkit', cases=[case], mods=list(MODS), options={'mp_host': kind == 'mp'})
    return selection, result, [prep], [receipt], diagnostic, ''


def verify(args):
    return S.verify_case(S.CASES[0], *args)[0]


class FireSprayerVerifierTests(unittest.TestCase):
    def test_exact_native_replacement_and_host_authority(self):
        for kind in ('sp', 'mp'):
            args = evidence(kind)
            S.validate(args[0])
            with self.subTest(kind=kind): self.assertEqual(verify(args), [])

    def test_replacement_is_fresh_exact_stowed_type_with_transferred_fluid(self):
        for field, value in (('id', 101), ('id', 99), ('kind', 'Base.KnapsackSprayer'), ('amount', 1),
                             ('amount', float('nan')), ('amount', True), ('fluid', 'TaintedWater'),
                             ('count', 2), ('root', False), ('worn', False), ('condition', 0)):
            args = copy.deepcopy(evidence())
            args[1]['after']['outputs'][0][field] = value
            with self.subTest(field=field, value=value): self.assertTrue(verify(args))
        for mutation in ('missing', 'duplicate', 'input-survives'):
            args = copy.deepcopy(evidence())
            if mutation == 'missing': args[1]['after']['outputs'] = []
            elif mutation == 'duplicate': args[1]['after']['outputs'].append(dict(args[1]['after']['outputs'][0], id=999))
            else: args[1]['after']['input'] = args[1]['before']['input']
            with self.subTest(mutation=mutation): self.assertTrue(verify(args))

    def test_reader_requires_canonical_back_and_explicit_primary_intent(self):
        for scope in ('after', 'tailSnapshot', 'bodyEffect'):
            for field, value in (('back', 101), ('backCanonical', False), ('primary', 101), ('secondary', False)):
                args = copy.deepcopy(evidence())
                args[1][scope][field] = value
                with self.subTest(scope=scope, field=field): self.assertTrue(verify(args))
        args = copy.deepcopy(evidence('mp'))
        args[3][0]['after']['outputs'][0]['amount'] = 1
        self.assertTrue(verify(args))

    def test_foreign_p4_and_non_host_profiles_are_rejected(self):
        selection = evidence()[0]
        for profile in (dict(selection, mode='native'), dict(selection, mods=MODS + ['P4TidyUpMeister']),
                        dict(selection, kind='mp', options={})):
            with self.assertRaises(ValueError): S.validate(profile)

    def test_fire_report_binds_explicit_equip_to_placement_and_authority(self):
        from queue_checks.adapters import fire
        from tests.test_queue_fire_adapter import trial_placement
        for kind in ('sp', 'mp'):
            selection, result, preparations, receipts, diagnostic, _ = evidence(kind)
            selection.update(suite='fire', clients=1, languages=['EN'])
            target = dict(x=19, y=30, z=0);case = S.CASES[0]
            preparations[0]['placement'] = target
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
            emit('[FIRE_TEST] AUTHORITY ', receipts[0], True)
            client.append(diagnostic)
            emit('[QUEUE_CHECK] ', dict(result, **context, event='case'))
            emit('[QUEUE_CHECK] ', dict(context, event='complete', cases=[case], expected=1, performed=1, failed=0, skipped=0))
            client.append('[FIRE_TEST] COMPLETE')
            with self.subTest(kind=kind), tempfile.TemporaryDirectory() as tmp:
                root = Path(tmp)
                (root / 'client1-launch.log').write_text('\n'.join(client))
                (root / 'server-launch.log').write_text('\n'.join(server))
                self.assertEqual(fire.verify(root, selection, {})['issues'], [])
                (root / 'client1-launch.log').write_text('\n'.join(line for line in client if 'SPRAYER_DIAG' not in line))
                self.assertTrue(fire.verify(root, selection, {})['issues'])
