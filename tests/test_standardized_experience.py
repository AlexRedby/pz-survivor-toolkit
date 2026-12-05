"""Receipt rejection checks; synthetic records are never native coverage."""
import json
from pathlib import Path
import tempfile
import unittest

from tools.queue_checks.adapters import standardized_experience as suite


class StandardizedExperienceReceipts(unittest.TestCase):
    def scene(self):
        return dict(sandbox=dict(suite.TARGET_SANDBOX), nativeEnabled=True, debug=False, preexisting=0, radius=32,
                    placement=dict(producer='ISWalkToTimedAction', distance=10, fromX=0, fromY=0, x=10, y=0))

    def test_target_sandbox_override_is_exactly_scoped_and_anchor_checked(self):
        startup = Path('tests/native_queue/startup/client/ZZStartup.lua').read_text()
        selected = dict(suite='standardized-experience', kind='sp', cases=['aiming-shot'])
        changed = suite._sp_startup_text(startup, selected)
        self.assertIn('ZombieConfig.PopulationMultiplier', changed)
        self.assertIn('ZombieConfig.PopulationStartMultiplier', changed)
        self.assertNotEqual(startup, changed)
        for selection in (dict(selected, suite='startup'), dict(selected, kind='mp'),
                          dict(selected, cases=['reload']), dict(selected, cases=['defaults', 'movement'])):
            self.assertEqual(startup, suite._sp_startup_text(startup, selection))
        for source in ('', startup + startup):
            with self.assertRaises(ValueError):
                suite._sp_startup_text(source, selected)

    def movement(self):
        return {'passed': True, 'producer': 'ISWalkToTimedAction', 'distance': 9,
                'movingMs': 16000, 'stationaryMs': 12000, 'weight': 10, 'maxWeight': 12,
                'delta': {'strength': 1, 'lightfoot': 5}}

    def test_host_reward_bank_keeps_the_existing_short_selection(self):
        selection = dict(suite='standardized-experience', kind='mp', mode='toolkit',
                         clients=2, languages=['EN', 'RU'], mods=suite.MODS, options={'mp_host': True})
        for cases in (suite.HOST_BASE_CASES, suite.CASES, ['defaults', 'movement', 'reload']):
            suite.validate(dict(selection, cases=cases))
        self.assertTrue(suite._target_scene(dict(selection, cases=suite.CASES)))
        self.assertFalse(suite._target_scene(dict(selection, cases=['defaults', 'movement', 'reload'])))
        for cases in (['locomotion'], ['defaults', 'movement', 'reload', 'locomotion']):
            with self.assertRaises(ValueError):
                suite.validate(dict(selection, cases=cases))

    def test_reward_requires_the_exact_independent_server_receipt(self):
        actor_id = 4
        row = dict(actor='client2', id=actor_id, case='aiming-shot', phase=1,
                   targetId=8, damage=20, reward=3, nativeHitEvent=True)
        observations = {'client2': {'aiming-shot': {'actions': [{'authority': row}]}}}
        authority = {'client2': {'id': actor_id}}

        def line(receipt):
            return '[STEX_TEST] REWARD_AUTHORITY ' + json.dumps(receipt) + '\n'

        suite._reward_receipts(observations, authority, line(row))
        for server in ('', line(row) * 2, line(dict(row, targetId=9)), line(dict(row, actor='client1'))):
            with self.assertRaises(AssertionError):
                suite._reward_receipts(observations, authority, server)

    def record(self, case, row):
        return '[STEX_TEST] RESULT ' + case + ' ' + json.dumps(row) + '\n'

    def test_stationary_or_teleport_observation_cannot_replace_native_movement(self):
        for field, value in [('distance', 0), ('movingMs', 0), ('stationaryMs', 0),
                             ('producer', 'teleport'), ('weight', 0), ('delta', {'strength': 0, 'lightfoot': 5})]:
            with self.subTest(field=field):
                row = self.movement()
                row[field] = value
                with self.assertRaises(AssertionError):
                    suite._observation(self.record('movement', row), 'movement', False)

    def test_duplicate_or_missing_movement_receipt_is_rejected(self):
        receipt = self.record('movement', self.movement())
        for text in ('', receipt + receipt):
            with self.assertRaises(ValueError):
                suite._observation(text, 'movement', False)

    def test_reload_native_reward_cannot_satisfy_replacement_ceiling(self):
        actions = [dict(level=0 if index < 3 else 6, magazine=index % 3 == 1,
                        kind=('gun', 'magazine', 'insert')[index % 3], rounds=5,
                        reward=(1 if index % 3 == 2 else 5) if index < 3 else .25) for index in range(6)]
        actions[2]['rewards'] = [0] * 11 + [1]
        actions[5]['rewards'] = [0] * 11 + [.25]
        row = dict(passed=True, actions=actions, randomness='fixture leaves native RNG unchanged')
        suite._observation(self.record('reload', row), 'reload', False)
        actions[5].update(rewards=[0] * 12, reward=0)
        with self.assertRaises(AssertionError):
            suite._observation(self.record('reload', row), 'reload', False)
        actions[5].update(rewards=[0] * 11 + [.25], reward=.25)
        actions[3]['reward'] = 5
        with self.assertRaises(AssertionError):
            suite._observation(self.record('reload', row), 'reload', False)

    def test_client_pass_without_server_or_settings_receipts_is_rejected(self):
        defaults = dict(passed=True, enabled=['Fitness', 'Aiming', 'Lightfoot', 'Nimble', 'Reloading', 'Sneak', 'Sprinting'],
                        sandboxDefaults={str(i): True for i in range(8)}, authority=True, spOptionsAbsent=True)
        movement = dict(self.movement(), authority=True)
        text = self.record('defaults', defaults) + self.record('movement', movement) + '[STEX_TEST] COMPLETE\n'
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            for role in ('client1', 'client2'):
                (root / (role + '-launch.log')).write_text(text)
            (root / 'server-launch.log').write_text('')
            result = suite.verify(root, {'kind': 'mp', 'cases': ['defaults', 'movement']}, {})
            self.assertTrue(result['issues'])
            self.assertIn('Missing or inconsistent server movement/defaults receipts', result['issues'])

    def test_xp_alone_cannot_satisfy_real_shot_coverage(self):
        actions = [dict(level=level, spent=1, damage=.4, reward=3, nativeHitEvent=True) for level in (4, 6)]
        row = dict(passed=True, projectile=True, finiteAmmo=True, cleanup=True, actions=actions, scene=self.scene())
        suite._observation(self.record('aiming-shot', row), 'aiming-shot', False)
        for field, value in [('spent', 0), ('damage', 0), ('nativeHitEvent', False)]:
            with self.subTest(field=field):
                previous = actions[0][field]
                actions[0][field] = value
                with self.assertRaises(AssertionError):
                    suite._observation(self.record('aiming-shot', row), 'aiming-shot', False)
                actions[0][field] = previous

    def test_locomotion_needs_each_actual_condition_and_reward(self):
        phases = [dict(phase=index + 1, movingMs=14000, distance=9, legs=4,
                       delta=dict(fitness=1, sprinting=5, nimble=10, sneak=5)) for index in range(3)]
        row = dict(passed=True, nativeZombie=True, cleanup=True, phases=phases, inputReleased=True, scene=self.scene(),
                   producer='logical GameKeyboard movement; native running/aiming/sneaking conditions')
        suite._observation(self.record('locomotion', row), 'locomotion', False)
        phases[2]['delta']['sneak'] = 0
        with self.assertRaises(AssertionError):
            suite._observation(self.record('locomotion', row), 'locomotion', False)
        phases[2]['delta']['sneak'] = 5
        phases[1]['movingMs'] = 0
        with self.assertRaises(AssertionError):
            suite._observation(self.record('locomotion', row), 'locomotion', False)


if __name__ == '__main__':
    unittest.main()
