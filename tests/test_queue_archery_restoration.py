import copy
import json
from pathlib import Path
import tempfile
import unittest

from tools.queue_checks import report, scenarios
from tools.queue_checks.adapters import archery_restoration_verifier as archery
from tools.queue_checks.adapters import mod_tool_restoration as adapter
from tools.queue_checks.adapters.archery_restoration_verifier import freshness_errors, tracking_errors


def tracking(absent, **changes):
    return dict({
        'sharedTrackingAbsent': absent,
        'primaryObserved': True,
        'secondaryObserved': True,
        'scope': 'current-source-state-only',
        'status': 'partial',
        'effectComplete': False,
        'bowCertified': False,
    }, **changes)


def _fixture(case, *, host):
    arrow = dict(id=2, kind='WPANC.IronArrow', condition=3)
    baseline = dict(case=case, bowId=1, bowLocation='bag', ammo=0, serial=0, loadedMaterial='',
                    loadedCondition=0, hands=dict(primary=False, secondary=False), arrows=[arrow],
                    originalPresent=True, bagWorn=True, quiverWorn=True, water=1, spareId=3, spareCondition=5)
    seed = dict(case=case, host=host, bowId=1, arrowId=2, spareId=3, bagId=4, quiverId=5,
                choiceId=6, tailId=7, material='iron', baseline=baseline)
    body = 'WPANC_NockArrowAction'
    actions = [dict(type=kind, itemId=1, duration=duration) for kind, duration in
               [('ISInventoryTransferAction', -1 if host else 240), ('ISEquipWeaponAction', 50), (body, -1)]]
    producer = dict(case=case, editor=True, before=baseline, producer='WPANC.BowReloadUI/nock',
                    bodyType=body, expectedBodyItemId=1, material='iron', actions=actions,
                    bodyProgress=False, tailProgress=False, editorTicks=0, tailQueued=True,
                    tracking=dict(before=tracking(True)))
    row = dict(producer, bodyItemId=1, bodyDuration=-1, bodyProgress=True, tailProgress=True,
               editorTicks=5, armed=True, tracking=dict(before=tracking(True), active=tracking(False, choiceCertified=False)))
    equipped = dict(baseline, bowLocation='root', hands=dict(primary=1, secondary=False))
    if case == archery.NOCK:
        row['nocked'] = dict(equipped, ammo=1, serial=1, loadedMaterial='iron', loadedCondition=3,
                             arrows=[], originalPresent=False)
        row['choice'] = dict(equipped, serial=2, arrows=[dict(arrow, id=8)], originalPresent=False,
                             hands=dict(primary=False, secondary=6))
        row['tracking'].update(nocked=tracking(False, choiceCertified=False), settled=tracking(True))
        after = dict(row['choice'], water=0)
    else:
        row.update(atStop=equipped, interrupted=True,
                   reset=dict(beforeGeneration=0, afterGeneration=1, sameQueue=True, cleared=True))
        row['tracking']['settled'] = tracking(False)
        after = dict(equipped, water=0)
        if host:
            row['reset']['receiptRevoked'] = True
    if host:
        row['nockReceipt'] = dict(state='started', kind=body, generation=0, queueGeneration=0,
                                  current=True, queueMatches=True, nativeMatches=True)
    diagnostics = dict(snapshot=after, blocked=[], body=dict(type=body, native=True, started=True),
                       transfers=[dict(itemId=1, progress=True, performed=True, nativeRef='native',
                                       startedSourceCount=1, startedDestinationCount=0,
                                       finishSourceCount=0, finishDestinationCount=1)])
    authority = dict(after, authority=True)
    row.update(after=after, authority=authority, diagnostics=diagnostics)
    return seed, producer, dict(case=case, diagnostics=diagnostics), authority, row


def _write_logs(root, fixtures, *, host):
    def log(role, events):
        (root / f'{role}-launch.log').write_text(''.join(
            adapter.PREFIX + key + ' ' + json.dumps(value) + '\n' for key, value in events))

    owner, authority = [], []
    for seed, producer, settlement, result, row in fixtures:
        (authority if host else owner).extend([('PREPARED', seed), ('AUTHORITY', result)])
        owner.extend([('PRODUCER', producer), ('SETTLEMENT', settlement), ('EVIDENCE', row)])
    owner.append(('COMPLETE', dict(cases=[seed['case'] for seed, *_ in fixtures])))
    log('client1', owner)
    if host:
        log('server', authority)


class ArcheryRestorationEvidenceTests(unittest.TestCase):
    def test_native_choice_clears_the_shared_actor_entry_but_stop_retains_it(self):
        row = {'tracking': {'before': tracking(True), 'active': tracking(False, choiceCertified=False),
                            'nocked': tracking(False, choiceCertified=False), 'settled': tracking(True)}}
        self.assertEqual(tracking_errors(row, stopped=False), [])
        del row['tracking']['nocked']
        self.assertTrue(tracking_errors(row, stopped=True))
        row['tracking']['settled'] = tracking(False)
        self.assertEqual(tracking_errors(row, stopped=True), [])

    def test_required_facts_cover_both_callbacks_and_confer_no_certificate(self):
        row = {'tracking': {'before': tracking(True), 'settled': tracking(False)}}
        for change in ({'secondaryObserved': False}, {'sharedTrackingAbsent': 0}, {'effectComplete': True},
                       {'bowCertified': True}, {'choiceCertified': True}, {'status': 'observed'}):
            with self.subTest(change=change):
                row['tracking']['active'] = tracking(False, **dict({'choiceCertified': False}, **change))
                self.assertTrue(tracking_errors(row, stopped=True))

    def test_host_stop_requires_started_for_this_generation_and_revocation_after_reset(self):
        ids = {'host': True}
        started = {'state': 'started', 'kind': 'WPANC_NockArrowAction', 'generation': 1,
                   'queueGeneration': 1, 'current': True, 'queueMatches': True, 'nativeMatches': True}
        reset = {'beforeGeneration': 1, 'afterGeneration': 2, 'sameQueue': True, 'cleared': True,
                 'receiptRevoked': True}
        self.assertEqual(freshness_errors(ids, {'nockReceipt': started, 'reset': reset}, stopped=True), [])
        self.assertEqual(freshness_errors(ids, {'nockReceipt': started}, stopped=False), [])
        for change in ({'state': 'completed'}, {'queueGeneration': 0}, {'current': False},
                       {'queueMatches': False}, {'nativeMatches': False}):
            with self.subTest(change=change):
                row = {'nockReceipt': dict(started, **change), 'reset': reset}
                self.assertTrue(freshness_errors(ids, row, stopped=True))
        for change in ({'beforeGeneration': 0}, {'afterGeneration': 1}, {'sameQueue': False},
                       {'cleared': False}, {'receiptRevoked': False}):
            with self.subTest(change=change):
                row = {'nockReceipt': started, 'reset': dict(reset, **change)}
                self.assertTrue(freshness_errors(ids, row, stopped=True))

    def test_sp_stop_requires_a_queue_reset_without_an_acknowledgement(self):
        ids = {'host': False}
        row = {'reset': {'beforeGeneration': 0, 'afterGeneration': 1, 'sameQueue': True, 'cleared': True}}
        self.assertEqual(freshness_errors(ids, row, stopped=True), [])
        self.assertTrue(freshness_errors(ids, {}, stopped=True))
        row['reset']['receiptRevoked'] = True
        self.assertTrue(freshness_errors(ids, row, stopped=True))


    def test_scoped_scenarios_require_matching_completed_case_outcomes(self):
        suite = adapter.definitions()[adapter.SUITE]
        contract = 'iron-arrow-nock'
        catalog = {'suites': {adapter.SUITE: suite}}
        for kind in ('sp', 'mp'):
            host = kind == 'mp'
            selection = dict(suite=adapter.SUITE, kind=kind, mode='toolkit', cases=list(archery.CASES),
                             mods=adapter.MODS, clients=1)
            fixtures = [_fixture(case, host=host) for case in archery.CASES]
            with self.subTest(kind=kind), tempfile.TemporaryDirectory() as directory:
                root = Path(directory)
                _write_logs(root, fixtures, host=host)
                verified = adapter.verify(root, selection, catalog)
                self.assertEqual(verified['issues'], [])
                nock, stop = [result['outcome'] for result in verified['outcomes']]
                self.assertIs(nock['freshHostStartedVerified'], host)
                self.assertIs(stop['hostStartedRevokedVerified'], host)
                self.assertNotIn('selectedArrowNockedVerified', stop)
                self.assertNotIn('nativeQueueResetVerified', nock)

                coverage = [dict(result, suite=adapter.SUITE, kind=kind, mode='toolkit')
                            for result in verified['outcomes']]
                roles = ['server', 'client1'] if host else ['client1']
                recorded = dict(run=str(root), status='passed', selection=selection, coverage=coverage,
                                functional={'status': 'passed'}, provenance={'verified': True},
                                execution=dict(status='completed', processes={
                                    role: dict(pid=index, exit_code=0) for index, role in enumerate(roles, 1)}))
                checks = ('success-empty', 'cancel-active', 'server-authority') if host else ('success-empty', 'cancel-active')
                cases, _ = scenarios.select(suite, ','.join(checks), contract, kind, 'toolkit')
                self.assertEqual(cases, list(archery.CASES))

                def statuses():
                    return {row['scenario']: row['status'] for row in report.matrix(catalog, [recorded])['scenarios']
                            if row['action'] == contract and row['kind'] == kind and row['mode'] == 'toolkit'}

                for check in checks:
                    self.assertEqual(statuses()[check], 'passed')
                self.assertEqual(statuses()['return-items'], 'unimplemented')
                self.assertEqual(statuses()['restore-hands'], 'unimplemented')
                coverage[0]['outcome'].pop('replacementArrowInQuiverVerified')
                self.assertEqual(statuses()['success-empty'], 'missing-evidence')
                self.assertEqual(statuses()['cancel-active'], 'passed')

    def test_failed_or_uncorrelated_arm_effect_emits_no_scenario_outcome(self):
        selection = dict(suite=adapter.SUITE, kind='mp', mode='toolkit', cases=[archery.NOCK], clients=1)
        original = _fixture(archery.NOCK, host=True)
        for label, change in (
                ('wrong returned replica', lambda row: row['choice'].update(arrows=[dict(row['choice']['arrows'][0], id=9)])),
                ('stale Started', lambda row: row['nockReceipt'].update(queueGeneration=1)),
                ('unsettled bow pickup', lambda row: row['diagnostics']['transfers'][0].update(performed=False)),
                ('certified actor', lambda row: row['tracking']['settled'].update(bowCertified=True))):
            with self.subTest(label=label), tempfile.TemporaryDirectory() as directory:
                root = Path(directory)
                fixture = copy.deepcopy(original)
                change(fixture[-1])
                _write_logs(root, [fixture], host=True)
                verified = adapter.verify(root, selection, {})
                self.assertTrue(verified['issues'])
                self.assertEqual(verified['outcomes'][0]['status'], 'failed')
                self.assertNotIn('outcome', verified['outcomes'][0])

    def test_stop_requires_unchanged_original_arrow_before_and_after_reset(self):
        seed, _, _, _, row = _fixture(archery.STOP, host=False)
        selection = dict(kind='sp')
        self.assertEqual(archery.evidence_errors(seed, row, selection), [])
        self.assertTrue(archery.evidence_errors(seed, dict(row, atStop=dict(row['atStop'], ammo=1)), selection))
        self.assertTrue(archery.result_errors(seed, dict(row['after'], arrows=[], authority=True), authority=True))
