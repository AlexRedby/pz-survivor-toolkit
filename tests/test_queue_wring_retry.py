"""An explicit retry can skip only an independently closed, sealed prefix."""
import copy
import unittest
from unittest.mock import Mock

from tests import test_queue_report as reports
from tests.test_queue_wring_cleanup import TOKEN, a, closed_case, event, fixtures, raw, stage
from queue_checks import provenance, report, runner
from queue_checks.adapters import wring_clothing_retry as retry
from queue_checks.case_stages import CaseStages


class WringRetryTests(unittest.TestCase):
    def setUp(self):
        self.fixture = reports.QueueReportTests()
        self.fixture.setUp()
        self.addCleanup(self.fixture.doCleanups)
        self.root = self.fixture.fixture()
        self.output = self.root.with_name('another')
        self.selection, self.lines, _ = closed_case(next_case=retry.CASE)
        self.selection['cases'].append('world')
        self.selection.update(mods=a.MODS, languages=['EN'], expected_checks=5, window_size=[1600, 900],
                              options={}, ports_auto=True, ports=[10100, 10101])
        self.lines[1] = event(dict(suite='wring-clothing', event='setup', cases=self.selection['cases'],
                                   queueEnabled=True, adapterInstalled=True, nativeDurations=True))
        self.runtime = dict(project=str(self.fixture.base), jdk='fixture-jdk', game_version='42.23.0', kind='sp',
                            game=str(self.fixture.base / 'game'), fixture=dict(case_stages=dict(version=1),
                            preflight=dict(token=TOKEN)))
        self.catalog = dict(suites=a.definitions())
        self.inputs = dict(selection=dict(self.selection, ports='<automatic-endpoint>'), mods={}, sources={},
                           settings={'client1/options.ini': 'voice=false'}, game_inputs={})
        self.sources = report.read_json(self.root / 'source-manifest.json')
        prepared = fixtures.evidence('sp', 'toolkit', retry.CASE)
        ids = prepared[2]
        ids.update(ordinal=2, token=TOKEN)
        for name, spec in ids['items'].items():
            spec['id'] += 100
            prepared[0]['authorityBaseline']['items'][name]['id'] = spec['id']
        self.lines[:0] = ['[QUEUE_TEST] ' + marker for marker in ('VOICE_DISABLED', 'DISPLAY_READY',
            'PREFLIGHT_COMPLETE', 'TRUE_SP', 'WINDOW_SIZE width=1600 height=900')]
        self.lines.extend([
            raw('CLIENT_PLACEMENT', dict(case=retry.CASE, proof=prepared[0]['clientPlacement'])),
            raw('PREPARED', ids), raw('WEAR_BASELINE', prepared[0]['authorityBaseline']),
            stage(retry.CASE, 'gameplay'),
            raw('FAILED_STATE', dict(phase='swap-front', reason=retry.REASON, state=dict(case=retry.CASE))),
            event(dict(event='case', suite='wring-clothing', id=retry.CASE, phase='swap-front', reason=retry.REASON,
                       actor='client1', kind='sp', mode='toolkit', verdict=retry.VERDICT, status='failed')),
            stage(retry.CASE, 'gameplay', 'failed', reason=retry.REASON)])
        self.execution = report.read_json(self.root / 'execution.json')
        self.execution.update(status='failed', error=retry.REASON, interrupted=False, peer_disconnected=False,
                              desktop=dict(incidents=[]), preflight=dict(required_roles=['client1'], released=True,
                              setup_released=True, ready=dict(client1=dict(line=1)), setup_started=dict(client1=dict(line=2)),
                              fixture_setup=dict(client1=dict(line=3))))
        self.retry = retry.Retry(self.root, self.catalog)

    def live_check(self, tracker, text, *, pending=False, process=None, guard=None, window_error=None):
        window = Mock(side_effect=window_error)
        runner._live_stages(tracker, {'client1': text}, self.execution,
                            Mock(**{'pending.return_value': pending}),
                            {'client1': Mock(**{'poll.return_value': process})},
                            Mock(**{'poll.return_value': guard}), window)

    def seal(self, live=True):
        text = '\n'.join(self.lines) + '\n'
        (self.root / 'client1-launch.log').write_text(text)
        with self.assertRaisesRegex(RuntimeError, retry.REASON):
            tracker = CaseStages(self.runtime, self.selection)
            if live:
                self.live_check(tracker, text)
            else:
                tracker.check({'client1': text}, self.execution, final=True)
        for name, value in [('selection', self.selection), ('runtime', self.runtime), ('execution', self.execution),
                            ('settings-fingerprint', dict(sha256='b' * 64, inputs=self.inputs))]:
            report.write_json(self.root / (name + '.json'), value)
        roles = self.root / provenance.SOURCE_ROLES
        report.write_json(roles, dict(schema_version=1, project=str(self.fixture.base), runtime=self.sources, verifier={}))
        self.fixture.freeze(self.root)
        hashes = report.read_json(self.root / 'snapshot-hashes.json')
        hashes[roles.name] = provenance.digest(roles)
        report.write_json(self.root / 'snapshot-hashes.json', hashes)
        provenance.seal_execution(self.root)

    def test_only_the_failed_case_and_suffix_are_prepared_with_unchanged_inputs(self):
        self.seal()
        # A stale saved report cannot turn any failed bank into a pass.
        report.write_json(self.root / 'report.json', {'status': 'passed'})
        original = provenance.observation_files(self.root)
        selection = self.retry.select(dict(self.selection, ports=[20100, 20101]), self.output)
        self.assertEqual(['wear-swap', 'world'], selection['cases'])
        self.assertEqual(4, selection['expected_checks'])
        inputs = copy.deepcopy(self.inputs)
        inputs['selection'].update(cases=selection['cases'], expected_checks=4)
        receipt = self.retry.confirm(self.runtime, self.sources, inputs)
        self.assertEqual(['root'], receipt['verified_prefix'])
        self.assertEqual('failed', report.build_report(self.root, self.catalog)['status'])
        self.assertEqual(original, provenance.observation_files(self.root))
        for key in ('settings', 'sources', 'mods', 'game_inputs'):
            with self.subTest(key=key), self.assertRaises(ValueError):
                self.retry.confirm(self.runtime, self.sources, dict(inputs, **{key: {'changed': 1}}))
        with self.assertRaises(ValueError):
            self.retry.confirm(self.runtime, {}, inputs)
        with self.assertRaises(ValueError):
            self.retry.confirm(dict(self.runtime, jdk='other'), self.sources, inputs)
        original_settings = (self.root / 'settings-fingerprint.json').read_bytes()
        (self.root / 'settings-fingerprint.json').write_text('{}')
        with self.assertRaises(ValueError):
            self.retry.confirm(self.runtime, self.sources, inputs)
        (self.root / 'settings-fingerprint.json').write_bytes(original_settings)
        (self.root / 'client1-launch.log').write_text('changed')
        with self.assertRaises(ValueError):
            self.retry.confirm(self.runtime, self.sources, inputs)
        with self.assertRaises(ValueError):
            self.retry.select(self.selection, self.output)

    def test_unrelated_or_changed_selections_cannot_inherit_evidence(self):
        self.seal()
        for change in (dict(mode='native'), dict(ports_auto=False), dict(cases=['wear-swap', 'world'], expected_checks=4),
                       dict(options={'profile_capacity': True}), dict(kind='mp'), dict(mods=self.selection['mods'][1:])):
            with self.subTest(keys=change.keys()), self.assertRaises(ValueError):
                self.retry.select(dict(self.selection, **change), self.output)
        with self.assertRaises(ValueError):
            self.retry.select(self.selection, self.root / 'retry')
        self.fixture.source.write_text('changed')
        with self.assertRaises(ValueError):
            self.retry.select(self.selection, self.output)

    def test_classified_failure_cannot_override_a_lost_window_or_process(self):
        tracker = CaseStages(self.runtime, self.selection)
        text = '\n'.join(self.lines) + '\n'
        for change in (dict(process=0), dict(guard=1), dict(pending=True),
                       dict(window_error=RuntimeError('window escaped'))):
            with self.subTest(change=change):
                with self.assertRaises(RuntimeError):
                    self.live_check(tracker, text, **change)
                self.assertNotIn('gameplay_failure', self.execution)
        self.live_check(tracker, text[:-1])
        self.assertNotIn('gameplay_failure', self.execution)

    def test_conflicting_failures_or_receipts_outside_their_live_stage_invalidate_retry(self):
        receipts = CaseStages(self.runtime, self.selection)
        def verify(lines, server=''):
            text = '\n'.join(lines) + '\n'
            with self.assertRaises(RuntimeError):
                receipts.check({'client1': text}, self.execution, final=True)
            rows = self.execution['case_stages']['receipts']['client1']
            retry._failure_window(self.selection, {'client1': text, 'server': server}, rows)

        verify(self.lines)
        for extra in ('[QUEUE_TEST] FAIL wring-clothing another failure', self.lines[-3],
                      event(dict(suite='wring-clothing', event='error', reason='another error'))):
            with self.subTest(extra=extra):
                with self.assertRaises(ValueError):
                    verify(self.lines[:-3] + [extra] + self.lines[-3:])
                with self.assertRaises(ValueError):
                    verify(self.lines, extra)
        for index in (-7, -6, -5, -3, -2):
            lines = self.lines[:]
            item = lines.pop(index)
            lines.insert(-2 if index < -4 else -5, item)
            with self.subTest(index=index), self.assertRaises(ValueError):
                verify(lines)
        with self.assertRaises(ValueError):
            verify(self.lines[:-7] + self.lines[-6:])

    def test_host_authority_and_client_use_distinct_matching_placement_proofs(self):
        selection = dict(self.selection, kind='mp', options=dict(mp_host=True))
        prepared, _, ids, _ = fixtures.evidence('mp', 'toolkit', retry.CASE)
        local = [self.lines[-7], self.lines[-4], raw('HOST_WITNESS', dict(case=retry.CASE)),
                 self.lines[-3], self.lines[-2].replace('"sp"', '"mp"')]
        def verify():
            logs = dict(client1='\n'.join([''] + local), server='\n'.join([
                raw('PREPARED', ids), raw('WEAR_BASELINE', prepared['authorityBaseline'])]))
            retry._failure_window(selection, logs, [dict(line=n) for n in (1, 3, 7)])
        verify()
        prepared['authorityBaseline']['items']['displaced']['id'] += 1
        with self.assertRaises(ValueError):
            verify()
        prepared['authorityBaseline']['items']['displaced']['id'] -= 1
        ids['placementProof'] = prepared['clientPlacement']
        with self.assertRaises(ValueError):
            verify()

    def test_terminal_failure_seen_only_during_shutdown_is_not_a_live_verdict(self):
        self.seal(live=False)
        with self.assertRaises(ValueError):
            self.retry.select(self.selection, self.output)

    def test_changed_verdict_before_sealing_is_rejected(self):
        self.lines[-2] = self.lines[-2].replace(retry.VERDICT, 'timeout')
        self.seal()
        with self.assertRaises(ValueError):
            self.retry.select(self.selection, self.output)

    def test_infrastructure_incidents_and_blocked_debt_invalidate_reuse(self):
        self.seal()
        value = report.build_report(self.root, self.catalog)
        retry._check_execution(value, ['client1'])
        for mutate in (lambda r: r['execution']['desktop']['incidents'].append('foreign window'),
                       lambda r: r['execution']['preflight'].update(released=False),
                       lambda r: r['execution']['preflight']['setup_started']['client1'].update(line=True),
                       lambda r: r['execution']['preflight']['setup_started']['client1'].update(line=4),
                       lambda r: r['execution'].update(setup_failure={'kind': 'fixture-case-setup'}),
                       lambda r: r['execution'].update(cleanup_errors=['test']),
                       lambda r: r['execution'].update(interrupted=True),
                       lambda r: r['runtime'].update(status='unclassified-errors'),
                       lambda r: r['runtime'].update(microphone=True),
                       lambda r: r['provenance'].update(verified=False)):
            candidate = copy.deepcopy(value)
            mutate(candidate)
            with self.assertRaises(ValueError):
                retry._check_execution(candidate, ['client1'])
        hosted = copy.deepcopy(value)
        hosted['runtime']['roles'].update(server=dict(available=True))
        hosted['execution']['processes'].update(server=dict(pid=20, exit_code=0))
        for save in ({}, dict(pid=20, exit_code=1), dict(pid=21, exit_code=0)):
            hosted['execution']['host_save'] = save
            with self.subTest(save=save), self.assertRaisesRegex(ValueError, 'Host child'):
                retry._check_execution(hosted, ['client1', 'server'])
        hosted['execution']['host_save'] = dict(pid=20, exit_code=0)
        retry._check_execution(hosted, ['client1', 'server'])
        value['functional']['evidence']['completedPrefix']['boundaries'][0]['disposal']['blocked'] = True
        with self.assertRaisesRegex(ValueError, 'blocked return'):
            retry._prefix(value, self.runtime, {'client1': (self.root / 'client1-launch.log').read_text()})
