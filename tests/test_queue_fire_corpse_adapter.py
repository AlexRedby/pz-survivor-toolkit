"""Reject cleanup earned by debit alone, and preserve native early-stop semantics."""
import copy
import json
from pathlib import Path
import sys
import tempfile
import unittest

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / 'tools'))
from queue_checks.adapters import fire, fire_corpse as C
from queue_checks.adapters.razor_restoration import MODS
from tests.test_queue_fire_adapter import trial_placement


def evidence(case, kind='sp'):
    last, stop, no_fire = case == 'corpse-burn-last-starter', case == 'corpse-burn-stop', case == 'corpse-burn-no-fire'
    prep = dict(case=case, trial=1, actionType='ISBurnCorpseAction', nativeDuration=110, editor=not last, corpse=200,
                petrolDebit=.1, resources=[])
    for n, (role, name) in enumerate(C.ROLES):
        prep[role] = 100+n
        prep['resources'].append(dict(role=role, kind=name, id=100+n, condition=100,
            initialUses=(1 if last else 2) if role == 'starter' else 0, initialAmount=2 if role == 'petrol' else 0))
    def snap(stage):
        before, paid = stage == 'before', stage != 'before' and not stop
        restore = paid and not no_fire and stage != 'effect'
        value = dict(corpse=200, resources=[], fire=dict(objects=[3] if paid and not no_fire else [], water=no_fire), bagWorn=True,
                     primary=prep['oldPrimary'] if before or restore else False if paid and last else prep['starter'],
                     secondary=prep['oldSecondary'] if before or restore else prep['petrol'],
                     tailRead=stage == 'after' and not stop)
        for entry in prep['resources']:
            role = entry['role'];spent = paid and last and role == 'starter'
            value['resources'].append(dict(id=entry['id'], kind=entry['kind'], count=0 if spent else 1,
                location='absent' if spent else 'bag' if role in ('starter', 'petrol') and (before or restore) else 'root',
                condition=False if spent else 100, uses=entry['initialUses'] - int(paid and role == 'starter'),
                amount=entry['initialAmount'] - (.1 if paid and role == 'petrol' else 0)))
        return value
    prep['baseline'] = snap('before')
    restores, returns = (0, 0) if stop or no_fire else (2, 1 if last else 2)
    result = dict(id=case, trial=1, status='passed', actionType='ISBurnCorpseAction', nativeDuration=110, editor=not last,
                  noP4=True, noWalk=True, bodyProgress=True, tailProgress=not stop, authorityVerified=True,
                  pickupCount=2, equipCount=2, restoreCount=restores, returnCount=returns,
                  before=snap('before'), after=snap('after'), tailSnapshot=False if stop else snap('tail'),
                  stopDelta=.01 if stop else False, stopSnapshot=snap('tail') if stop else False,
                  menu=dict(exact=True, javaBuilder=True, source='client/PZSurvivorToolkit/ActionQueueCorpseRestoration.lua', corpse=200, getUp=True),
                  bodyEffect=snap('effect') if kind == 'sp' and not stop else False,
                  authorityCompletion=False, boundaries=[] if stop else [dict(phase=phase, succeeded=True)
                    for phase in (['perform'] if kind == 'mp' else ['perform', 'complete'])])
    if kind == 'mp' and not stop:
        result['authorityCompletion'] = dict(transaction=1, kind='ISBurnCorpseAction', token='12345678-1234-1234-1234-123456789abc',
            completed=True, nativeRemoved=True, petrolOutcome='unavailable' if no_fire else 'completed')
    receipt = dict(case=case, trial=1, before=snap('before'), after=snap('after'), authority=True)
    diagnostic = '[FIRE_TEST] CORPSE_DIAG ' + json.dumps(dict(case=case, trial=1, restoreCount=restores, returnCount=returns))
    selection = dict(kind=kind, mode='toolkit', cases=[case], mods=list(MODS), options={'mp_host': kind == 'mp'})
    return selection, result, [prep], [receipt], diagnostic, ''


def verify(args):
    return C.verify_case(args[1]['id'], *args)[0]


class CorpseVerifierTests(unittest.TestCase):
    def test_native_success_final_starter_stop_and_no_fire_profiles(self):
        for case in C.CASES:
            for kind in ('sp', 'mp'):
                with self.subTest(case=case, kind=kind):
                    args = evidence(case, kind)
                    C.validate(args[0]);self.assertEqual(verify(args), [])

    def test_native_no_fire_still_debits_without_earning_cleanup(self):
        for mutation in ('unpaid-petrol', 'unpaid-starter', 'return', 'grips', 'fire', 'authority-outcome'):
            args = list(evidence('corpse-burn-no-fire', 'mp'));result = args[1]
            if mutation == 'unpaid-petrol': result['after']['resources'][2]['amount'] = 2
            elif mutation == 'unpaid-starter': result['after']['resources'][1]['uses'] = 2
            elif mutation == 'return': result['after']['resources'][2]['location'] = 'bag'
            elif mutation == 'grips': result['after']['primary'] = args[2][0]['oldPrimary']
            elif mutation == 'fire': result['after']['fire']['objects'] = [3]
            else: result['authorityCompletion']['petrolOutcome'] = 'completed'
            with self.subTest(mutation=mutation): self.assertTrue(verify(args))

    def test_exact_native_fire_last_starter_and_stop_boundaries(self):
        for case, mutation in [('corpse-burn', 'no-fire'), ('corpse-burn', 'duplicate-fire'),
                               ('corpse-burn', 'missing-receipt'), ('corpse-burn', 'tail-before-return'),
                               ('corpse-burn-last-starter', 'recreated'), ('corpse-burn-last-starter', 'extra-return'),
                               ('corpse-burn-stop', 'debit'), ('corpse-burn-stop', 'restore'), ('corpse-burn-stop', 'read')]:
            args = list(evidence(case, 'mp'));result = args[1]
            if mutation == 'no-fire': result['after']['fire']['objects'].clear()
            elif mutation == 'duplicate-fire': result['after']['fire']['objects'].append(4)
            elif mutation == 'missing-receipt': result['authorityCompletion'] = False
            elif mutation == 'tail-before-return': result['tailSnapshot']['resources'][2]['location'] = 'root'
            elif mutation == 'recreated': result['after']['resources'][1]['count'] = 1
            elif mutation == 'extra-return': result['returnCount'] = 2
            elif mutation == 'debit': result['stopSnapshot']['resources'][2]['amount'] = 1.9
            elif mutation == 'restore': result['restoreCount'] = 2
            else: result['tailProgress'] = True
            with self.subTest(case=case, mutation=mutation): self.assertTrue(verify(args))

    def test_full_fire_report_binds_corpse_diagnostics_and_placement(self):
        for case in C.CASES:
            for kind in ('sp', 'mp'):
                selection, result, preps, receipts, diagnostic, _ = evidence(case, kind)
                selection.update(suite='fire', clients=1, languages=['EN'])
                target = dict(x=19, y=30, z=0);preps[0].update(placement=target, x=20, y=30, z=0)
                local, remote, admission = trial_placement(case, 1, target, kind)
                client, server = [], []
                def emit(marker, row, authority=False):
                    (server if authority and kind == 'mp' else client).append(marker + json.dumps(row))
                context = dict(suite='fire', kind=kind, mode='toolkit', actor='client1')
                emit('[QUEUE_CHECK] ', dict(context, event='setup', cases=[case], expected=1, queueEnabled=True, nativeDurations=True))
                emit('[FIRE_TEST] CLIENT_PLACEMENT ', local);emit('[FIRE_TEST] AUTHORITY_PLACEMENT ', remote, True)
                emit('[FIRE_TEST] PREPARED ', preps[0], True);emit('[FIRE_TEST] ADMITTED ', admission)
                emit('[FIRE_TEST] AUTHORITY ', receipts[0], True);client.append(diagnostic)
                emit('[QUEUE_CHECK] ', dict(result, **context, event='case'))
                emit('[QUEUE_CHECK] ', dict(context, event='complete', cases=[case], expected=1, performed=1, failed=0, skipped=0))
                with self.subTest(case=case, kind=kind), tempfile.TemporaryDirectory() as tmp:
                    root = Path(tmp);(root/'client1-launch.log').write_text('\n'.join(client));(root/'server-launch.log').write_text('\n'.join(server))
                    self.assertEqual(fire.verify(root, selection, {})['issues'], [])

    def test_native_burn_can_remove_exact_corpse_while_cleanup_and_reader_finish(self):
        for kind in ('sp', 'mp'):
            args = list(evidence('corpse-burn', kind))
            args[1]['after']['corpse'] = False;args[3][0]['after']['corpse'] = False
            args[1]['tailSnapshot']['corpse'] = False
            self.assertEqual(verify(args), [])
            args[1]['tailSnapshot']['corpse'] = 999
            self.assertTrue(verify(args))
        for case in ('corpse-burn-stop', 'corpse-burn-no-fire'):
            args = list(evidence(case));args[1]['after']['corpse'] = False
            self.assertTrue(verify(args))

    def test_requires_full_pack_without_p4_and_menu_host(self):
        selection = evidence('corpse-burn')[0]
        for profile in (dict(selection, mode='native'), dict(selection, mods=MODS+['P4TidyUpMeister']), dict(selection, kind='mp', options={})):
            with self.assertRaises(ValueError): C.validate(profile)
