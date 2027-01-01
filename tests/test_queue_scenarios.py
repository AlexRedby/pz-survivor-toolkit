"""Scenario declarations cannot turn missing/native/unaudited evidence into passes."""
import argparse
import copy
import io
import json
from pathlib import Path
import sys
import tempfile
import unittest
from unittest.mock import patch

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / 'tools'))
import check_action_queue as cli
from queue_checks import report, scenarios
from queue_checks.adapters import equipment


class ScenarioTests(unittest.TestCase):
    def setUp(self):
        self.catalog = {'suites': copy.deepcopy(equipment.definitions())}
        self.suite = self.catalog['suites']['equipment']

    def recorded(self, cases=('hands-chain',), **fields):
        return {'run': '/tmp/scenario-unit-fixture', 'status': 'passed',
                'selection': {'suite': 'equipment', 'kind': 'sp', 'mode': 'toolkit', 'clients': 1,
                              'mods': ['PZSurvivorToolkit'], 'cases': list(cases)},
                'functional': {'status': 'passed'}, 'provenance': {'verified': True},
                'execution': {'status': 'completed', 'processes': {'client1': {'pid': 123, 'exit_code': 0}}},
                'coverage': [dict(suite='equipment', case=case, kind='sp', mode='toolkit',
                                  actor='client1', status='passed', outcome=fields.copy()) for case in cases]}

    def row(self, *reports, action='equip-hands', scenario='move-independent', mode='toolkit'):
        return next(row for row in report.matrix(self.catalog, reports)['scenarios']
                    if row['action'] == action and row['scenario'] == scenario and row['kind'] == 'sp' and row['mode'] == mode)

    def test_selection_is_canonical_deduplicated_and_native_control_uses_same_cases(self):
        for mode in ('native', 'toolkit'):
            cases, mods = scenarios.select(self.suite, 'cancel-waiting,move-independent,success-queued',
                                           'equip-hands', 'mp', mode)
            self.assertEqual(cases, ['hands-chain', 'waiting-cancel'])
            self.assertEqual(mods, [])
        self.assertEqual(scenarios.select(self.suite, 'restore-hands', 'tidy-hands', 'sp', 'toolkit'),
                         (['tidy-hands', 'tidy-empty-hands'], ['P4TidyUpMeister']))

    def test_requested_missing_and_inapplicable_scenarios_do_not_silently_run_subset(self):
        for scenario, actions, kind in [('success-empty', 'equip-hands', 'sp'),
                                        ('cancel-waiting', None, 'mp'), ('server-authority', 'equip-hands', 'sp'),
                                        ('success-queued,success-queued', 'equip-hands', 'sp'),
                                        ('typo', 'equip-hands', 'mp'), ('success-queued', 'typo', 'mp')]:
            with self.subTest(scenario=scenario, actions=actions), self.assertRaises(ValueError):
                scenarios.select(self.suite, scenario, actions, kind, 'toolkit')
        self.suite['scenario_actions']['equip-hands']['not_applicable'] = {'success-empty': 'Fixture requires preceding action'}
        with self.assertRaisesRegex(ValueError, 'Fixture requires'):
            scenarios.select(self.suite, 'success-empty', 'equip-hands', 'sp', 'toolkit')

    def test_gaps_control_and_missing_specific_outcome_are_distinct(self):
        self.assertEqual(self.row()['status'], 'not-run')
        self.assertEqual(self.row(scenario='success-empty')['status'], 'unimplemented')
        recorded = self.recorded(policyChecked=True)
        self.assertEqual(self.row(recorded)['status'], 'missing-evidence')
        self.assertEqual(self.row(recorded, mode='native')['status'], 'not-applicable')
        recorded['coverage'][0]['outcome']['independentMoveVerified'] = 1
        self.assertEqual(self.row(recorded)['status'], 'missing-evidence')
        recorded['coverage'][0]['outcome']['independentMoveVerified'] = True
        self.assertEqual(self.row(recorded)['status'], 'passed')

    def test_log_provenance_execution_and_partial_failures_survive_scenario_mapping(self):
        good = self.recorded(independentMoveVerified=True)
        for fault in ('runtime', 'review', 'provenance', 'execution', 'partial', 'actor', 'skipped'):
            bad = copy.deepcopy(good)
            if fault == 'runtime': bad['status'] = 'failed'
            elif fault == 'review': bad['status'] = 'needs-review'
            elif fault == 'provenance': bad['provenance']['verified'] = False
            elif fault == 'execution': bad['execution']['processes']['client1']['exit_code'] = 7
            elif fault == 'partial': bad['coverage'][0]['outcome']['partialCoverage'] = True
            elif fault == 'actor': bad['coverage'][0]['actor'] = 'client2'
            elif fault == 'skipped': bad['coverage'][0]['status'] = 'skipped'
            with self.subTest(fault=fault):
                self.assertNotEqual(self.row(bad)['status'], 'passed')
        self.assertEqual(self.row(good, self.recorded())['status'], 'missing-evidence')

    def test_restore_requires_mod_and_both_occupied_and_empty_hands(self):
        one = self.recorded(('tidy-hands',), restoreVerified=True)
        self.assertEqual(self.row(one, action='tidy-hands', scenario='restore-hands')['status'], 'not-run')
        one['selection']['mods'].append('P4TidyUpMeister')
        self.assertEqual(self.row(one, action='tidy-hands', scenario='restore-hands')['status'], 'not-run')
        both = self.recorded(('tidy-hands', 'tidy-empty-hands'), restoreVerified=True)
        both['selection']['mods'].append('P4TidyUpMeister')
        self.assertEqual(self.row(both, action='tidy-hands', scenario='restore-hands')['status'], 'passed')
        self.assertEqual(self.row(both, action='tidy-hands', scenario='restore-hands', mode='native')['status'], 'not-applicable')

    def test_invalid_contract_fails_and_unmapped_suite_is_visible(self):
        checks = self.suite['scenario_actions']['equip-hands']['checks']
        checks['success-empty'] = {'nonexistent-case': {'success': True}}
        with self.assertRaisesRegex(ValueError, 'known native cases'):
            report.matrix(self.catalog)
        del self.suite['scenario_actions']
        self.assertEqual(report.matrix(self.catalog)['scenarios'][0]['status'], 'unmapped')

    def test_opt_in_and_default_cannot_supply_each_others_evidence(self):
        actions = self.suite['scenario_actions']
        actions['variant'] = dict(actions['equip-hands'], option_flags={'different_input': True})
        actions['equip-hands']['option_flags'] = {'different_input': False}
        regular = self.recorded(independentMoveVerified=True)
        variant = self.recorded(independentMoveVerified=False)
        variant['selection']['options'] = {'different_input': True}
        self.assertEqual(self.row(regular, variant)['status'], 'passed')
        self.assertEqual(self.row(regular, action='variant')['status'], 'not-run')
        self.assertEqual(self.row(regular, variant, action='variant')['status'], 'missing-evidence')
        self.assertEqual(self.row(variant)['status'], 'not-run')
        for value in (1, 'true', None):
            variant['selection']['options']['different_input'] = value
            for name in ('variant', 'equip-hands'):
                self.assertEqual(self.row(variant, action=name)['status'], 'not-run')
        job = dict(id='alternate', suite='equipment', kind='sp', actions='variant', scenarios='move-independent')
        with self.assertRaisesRegex(ValueError, 'different_input'):
            cli.batch_selection({}, job, self.catalog, Path('/tmp/plan.json'), {})
        job['options'] = {'different_input': True}
        self.assertEqual(cli.batch_selection({}, job, self.catalog, Path('/tmp/plan.json'), {})['cases'], ['hands-chain'])
        actions['variant']['modes'] = ['native']
        self.assertEqual(self.row(regular, action='variant')['status'], 'not-applicable')
        with self.assertRaisesRegex(ValueError, 'no toolkit'):
            cli.batch_selection({}, job, self.catalog, Path('/tmp/plan.json'), {})
        actions['variant']['modes'] = ['unsupported']
        with self.assertRaisesRegex(ValueError, 'Scenario modes'):
            scenarios.validate(self.suite)
        del actions['variant']['modes']
        actions['variant']['option_flags'] = {'different_input': 1}
        with self.assertRaisesRegex(ValueError, 'option_flags'):
            scenarios.validate(self.suite)

    def test_variant_evidence_is_separate_from_default_and_other_values(self):
        actions = self.suite['scenario_actions']
        actions['equip-hands']['option_values'] = {'loss': None}
        for value in ('early', 'late'):
            actions[value] = dict(actions['equip-hands'], option_values={'loss': value})
        default = self.recorded(independentMoveVerified=True)
        early = self.recorded(independentMoveVerified=False)
        early['selection']['options'] = {'loss': 'early'}
        self.assertEqual(self.row(default, early)['status'], 'passed')
        self.assertEqual(self.row(default, early, action='early')['status'], 'missing-evidence')
        self.assertEqual(self.row(default, early, action='late')['status'], 'not-run')
        for value in (None, '', 1, False, 'unknown'):
            early['selection']['options']['loss'] = value
            for name in ('equip-hands', 'early', 'late'):
                self.assertEqual(self.row(early, action=name)['status'], 'not-run')
        for values in ({'loss': ''}, {'loss': True}, {'loss': []}, []):
            actions['early']['option_values'] = values
            with self.assertRaisesRegex(ValueError, 'option_values'):
                scenarios.validate(self.suite)
        actions['early'].update(option_values={'loss': None}, option_flags={'loss': False})
        with self.assertRaisesRegex(ValueError, 'option_values'):
            scenarios.validate(self.suite)

    def test_scenario_defaults_are_string_variants_only(self):
        for invalid in ([], {'': 'early'}, {'loss': ''}, {'loss': None}, {'loss': False}):
            self.suite['scenario_option_defaults'] = invalid
            with self.assertRaisesRegex(ValueError, 'scenario_option_defaults'):
                scenarios.validate(self.suite)
        self.suite['scenario_option_defaults'] = {'loss': 'early'}
        self.suite['scenario_actions']['equip-hands']['option_flags'] = {'loss': False}
        with self.assertRaisesRegex(ValueError, 'option_flags'):
            scenarios.validate(self.suite)

    def test_batch_scenario_selection_keeps_control_cases_and_rejects_ambiguous_options(self):
        base = dict(id='equipment', suite='equipment', kind='mp', actions='equip-hands',
                    scenarios='cancel-waiting,success-queued')
        plan = {'mods': 'selected', 'options': {'mp_host': True}}
        control = cli.batch_selection(plan, dict(base, mode='native'), self.catalog, Path('/tmp/plan.json'), {})
        current = cli.batch_selection(plan, dict(base, mode='toolkit'), self.catalog, Path('/tmp/plan.json'), {})
        self.assertEqual(control['cases'], current['cases'])
        self.assertEqual(current['cases'], ['hands-chain', 'waiting-cancel'])
        for invalid in (dict(base, case='hands-chain'), dict(base, actions='tidy-hands', scenarios='restore-hands', mods=['PZSurvivorToolkit']),
                        dict(base, scenarios=''), dict(base, scenarios=None)):
            with self.subTest(invalid=invalid), self.assertRaises(ValueError):
                cli.batch_selection(plan, invalid, self.catalog, Path('/tmp/plan.json'), {})

    def test_batch_desktop_mode_override_wins_without_changing_plan_options_by_default(self):
        job = dict(id='equipment', suite='equipment', case='hands-chain', kind='sp')
        plan = {'options': {'desktop_mode': 'aerospace'}}
        configured = cli.batch_selection(plan, job, self.catalog, Path('/tmp/plan.json'), {})
        overridden = cli.batch_selection(plan, job, self.catalog, Path('/tmp/plan.json'), {}, 'current')
        self.assertEqual(configured['options']['desktop_mode'], 'aerospace')
        self.assertEqual(overridden['options']['desktop_mode'], 'current')
        no_plan_mode = cli.batch_selection({}, job, self.catalog, Path('/tmp/plan.json'), {})
        self.assertNotIn('desktop_mode', no_plan_mode['options'])

    def test_prepare_cli_override_wins_and_absent_flag_preserves_json_policy(self):
        with tempfile.TemporaryDirectory() as tmp, patch('sys.stdout', io.StringIO()), \
                patch.object(cli.native, 'prepare') as prepare:
            config = Path(tmp) / 'options.json'
            config.write_text(json.dumps({'desktop_mode': 'aerospace'}))
            common = ['prepare', str(Path(tmp) / 'out'), '--suite', 'equipment', '--kind', 'sp',
                      '--cases', 'hands-chain', '--game', str(Path(tmp) / 'game'),
                      '--jdk', str(Path(tmp) / 'jdk'), '--config', str(config)]
            self.assertEqual(cli.main(common), 0)
            self.assertEqual(prepare.call_args.args[4]['options']['desktop_mode'], 'aerospace')
            prepare.reset_mock()
            self.assertEqual(cli.main(common + ['--desktop-mode', 'current']), 0)
            self.assertEqual(prepare.call_args.args[4]['options']['desktop_mode'], 'current')

    def test_batch_cli_override_is_included_in_every_dry_run_selection(self):
        with tempfile.TemporaryDirectory() as tmp, patch('sys.stdout', io.StringIO()) as output:
            plan = Path(tmp) / 'plan.json'
            plan.write_text(json.dumps({
                'game': '/game', 'jdk': '/jdk',
                'options': {'desktop_mode': 'aerospace'},
                'jobs': [{'id': 'one', 'suite': 'equipment', 'case': 'hands-chain', 'kind': 'sp'},
                         {'id': 'two', 'suite': 'equipment', 'case': 'hands-chain', 'kind': 'sp'}],
            }))
            self.assertEqual(cli.main(['batch', str(plan), str(Path(tmp) / 'out'), '--dry-run',
                                       '--desktop-mode', 'current']), 0)
            rows = json.loads(output.getvalue())['jobs']
            self.assertEqual([row['selection']['options']['desktop_mode'] for row in rows],
                             ['current', 'current'])

    def test_resume_does_not_accept_a_desktop_policy_mutation(self):
        with patch('sys.stderr', io.StringIO()), self.assertRaises(SystemExit) as raised:
            cli.main(['resume', '/tmp/prepared', '--desktop-mode', 'current'])
        self.assertEqual(raised.exception.code, 2)

    def test_shared_helper_is_staged_and_in_source_fingerprints(self):
        helper = ROOT / 'tests/native_queue/support/QueueScenarioChecks.lua'
        selection = dict(suite='equipment', cases=['hands-chain'], kind='sp', mode='toolkit',
                         clients=1, languages=['EN'], mods=['PZSurvivorToolkit'], options={})
        self.assertIn(helper, equipment.sources(ROOT, selection))
        with tempfile.TemporaryDirectory() as tmp:
            shared = Path(tmp) / 'client1/mods/ActionQueueTest/42/media/lua/shared'
            shared.mkdir(parents=True)
            equipment.stage(ROOT, tmp, None, None, selection, {}, {'roles': {'client1': {}}})
            self.assertEqual((shared / helper.name).read_bytes(), helper.read_bytes())

    def test_matrix_cli_filters_both_output_views_without_launching(self):
        with tempfile.TemporaryDirectory() as tmp, patch('sys.stdout', io.StringIO()), \
                patch.object(cli.native, 'prepare') as prepare, patch.object(cli.runner, 'run') as run:
            path = Path(tmp) / 'matrix.json'
            self.assertEqual(cli.main(['matrix', '--scenarios', '--suite', 'equipment', '--kind', 'mp',
                                       '--mode', 'toolkit', '--output', str(path)]), 0)
            value = json.loads(path.read_text())
            self.assertTrue(value['rows'])
            self.assertEqual(value['rows'], value['scenarios'])
            self.assertTrue(all(r['suite'] == 'equipment' and r['kind'] == 'mp' and r['mode'] == 'toolkit' for r in value['rows']))
            prepare.assert_not_called(); run.assert_not_called()
            self.assertEqual(cli.main(['matrix', '--scenarios', '--suite', 'startup', '--kind', 'mp',
                                       '--mode', 'toolkit', '--output', str(path)]), 0)
            self.assertEqual(json.loads(path.read_text())['rows'][0]['status'], 'unmapped')


if __name__ == '__main__':
    unittest.main()
