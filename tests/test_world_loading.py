"""World-loading progress advances only on distinct owning-log milestones."""
import json
from pathlib import Path
import sys
import unittest
from unittest import mock

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / 'tools'))
from queue_checks.world_loading import WorldLoadingProgress


def native(message, *, channel='General', dated=False, server_time=False):
    prefix = '[02-12-26 02:15:39.292] ' if dated else ''
    suffix = '.' if dated else ''
    timing = ' st:172,522,988' if server_time else ''
    return f'{prefix}LOG  : {channel:<12} f:0{timing}> {message}{suffix}\n'


class WorldLoadingProgressTests(unittest.TestCase):
    def test_no_milestone_is_explicit_and_idle_starts_at_launch(self):
        progress = WorldLoadingProgress('client', 10)
        self.assertFalse(progress.observe('noise\n', 12))
        self.assertEqual(progress.evidence(20), dict(
            kind='client', phase=None, milestone_seen=False, started_at=10,
            last_progress_at=None, elapsed_seconds=10, idle_seconds=10, milestones=[]))
        json.dumps(progress.evidence(20))

    def test_client_order_matches_successful_and_failed_sp_host_logs(self):
        # Native B42.22.2 successful and failed SP/Host runs share these stages;
        # reaching GameLoadingState exit alone is not a readiness receipt.
        messages = (
            ('Loading Scripts', 'scripts-loading'),
            ('Loading Lua', 'lua-loading'),
            ('Loading models and animations', 'models-loading'),
            ('Game booting', 'game-booting'),
            ('STATE: exit zombie.gameStates.LoadingQueueState', 'loading-queue-exited'),
            ('IsoMetaGrid.Create: begin loading', 'map-loading'),
            ('LoadTileDefinitions start', 'tiles-loading'),
            ('LoadTileDefinitions end', 'tiles-loaded'),
            ('WorldDictionary.init() end', 'dictionary-loaded'),
            ('IsoMetaGrid.Create: finished loading in 3.503 seconds', 'map-loaded'),
            ('Pathfind init() end', 'pathfinding-loaded'),
            ('WorldStreamer.isBusy() loop start', 'world-streaming'),
            ('WorldStreamer.isBusy() loop end', 'world-streamed'),
            ('triggerEvent OnGameTimeLoaded', 'game-time-loaded'),
            ('bWaitForAssetLoadingToFinish2 end', 'assets-ready'),
            ('Bullet.initPhysicsMeshes() end', 'physics-ready'),
            ('STATE: exit zombie.gameStates.GameLoadingState', 'game-loading-exited'),
        )
        for dated in (False, True):
            with self.subTest(dated=dated):
                progress = WorldLoadingProgress('client', 100)
                for index, (message, phase) in enumerate(messages, 1):
                    self.assertTrue(progress.observe(native(message, dated=dated), 100 + index * 10))
                    self.assertEqual(progress.phase, phase)
                self.assertEqual(progress.evidence(275)['idle_seconds'], 5)

    def test_host_server_has_separate_milestones_and_end(self):
        progress = WorldLoadingProgress('server', 0)
        messages = (
            ('General', 'version=42.22.2 abc123 integrity=pending demo=false'),
            ('General', 'Loading networking libraries...'),
            ('Network', 'Initialising Server Systems...'),
            ('General', 'LOADING ASSETS: START'),
            ('General', 'LOADING ASSETS: FINISH'),
            ('Network', 'Loading world...'),
            ('General', 'Loading worldgen params'),
            ('General', 'IsoMetaGrid.Create: begin scanning directories'),
            ('General', 'IsoMetaGrid.Create: begin loading'),
            ('General', 'WorldDictionary.init() end'),
            ('General', 'IsoMetaGrid.Create: finished loading in 3.066 seconds'),
            ('General', 'Pathfind init() end'),
            ('General', 'WorldStreamer.isBusy() loop start'),
            ('General', 'WorldStreamer.isBusy() loop end'),
            ('Network', '*** SERVER STARTED ****'),
        )
        for now, (channel, message) in enumerate(messages, 1):
            self.assertTrue(progress.observe(native(message, channel=channel, server_time=True), now))
        self.assertEqual(progress.phase, 'server-started')
        self.assertFalse(progress.observe(native('STATE: exit zombie.gameStates.GameLoadingState'), 30))
        self.assertEqual(progress.evidence(35)['idle_seconds'], 20)

    def test_repeated_full_log_noisy_tail_and_old_milestones_do_not_renew_idle(self):
        progress = WorldLoadingProgress('client', 0)
        text = native('Loading Lua') + native('IsoMetaGrid.Create: begin loading')
        self.assertTrue(progress.observe(text, 20))
        for now in range(30, 100, 10):
            text += native('CellLoader.LoadCellBinaryChunk start')
            text += native('[a mod] still loading')
            text += native('Loading Lua')
            self.assertFalse(progress.observe(text, now))
        evidence = progress.evidence(100)
        self.assertEqual(evidence['phase'], 'map-loading')
        self.assertEqual(evidence['last_progress_at'], 20)
        self.assertEqual(evidence['idle_seconds'], 80)
        self.assertEqual([row['phase'] for row in evidence['milestones']], ['lua-loading', 'map-loading'])

    def test_forwarded_embedded_wrong_channel_and_partial_records_do_not_count(self):
        progress = WorldLoadingProgress('client', 0)
        for text in (
            'IsoMetaGrid.Create: begin loading\n',
            'prefix ' + native('IsoMetaGrid.Create: begin loading'),
            native('SERVER: IsoMetaGrid.Create: begin loading'),
            native('[CoopMaster] IsoMetaGrid.Create: begin loading', channel='Network'),
            native('IsoMetaGrid.Create: begin loading', channel='Lua'),
            native('IsoMetaGrid.Create: begin loading').rstrip('\n'),
            native('IsoMetaGrid.Create: begin loading and waiting'),
            native('*** SERVER STARTED ****', channel='Network'),
        ):
            with self.subTest(text=text):
                self.assertFalse(progress.observe(text, 10))
        self.assertIsNone(progress.phase)

    def test_dated_log_has_extra_period_and_client_server_time_can_be_zero(self):
        progress = WorldLoadingProgress('client', 1)
        line = native('Loading Lua', dated=True).replace('f:0>', 'f:0 st:0>')
        self.assertTrue(progress.observe(line.replace('\n', '\r\n'), 2))
        self.assertEqual(progress.phase, 'lua-loading')
        self.assertFalse(progress.observe(native('Loading Lua.'), 3))

    def test_batched_phases_use_observation_time_and_evidence_cannot_mutate_state(self):
        progress = WorldLoadingProgress('client', 5)
        self.assertTrue(progress.observe(native('Loading Lua') + native('Game booting'), 15))
        evidence = progress.evidence(20)
        self.assertEqual([row['observed_at'] for row in evidence['milestones']], [15, 15])
        evidence['milestones'][0]['phase'] = 'edited'
        self.assertEqual(progress.evidence(20)['milestones'][0]['phase'], 'lua-loading')
        self.assertEqual(progress.evidence(20)['elapsed_seconds'], 15)

    def test_accumulated_snapshots_scan_new_complete_lines_only(self):
        import queue_checks.world_loading as module
        progress = WorldLoadingProgress('client', 0)
        text = native('Loading Lua')
        with mock.patch.object(module, '_LINE', wraps=module._LINE) as scanner:
            self.assertTrue(progress.observe(text, 1))
            self.assertFalse(progress.observe(text, 2))
            partial = native('Game booting').rstrip('\n')
            self.assertFalse(progress.observe(text + partial, 3))
            self.assertEqual(scanner.fullmatch.call_count, 1)
            self.assertTrue(progress.observe(text + partial + '\n', 4))
            self.assertEqual(scanner.fullmatch.call_count, 2)
        self.assertEqual(progress.last_progress_at, 4)

    def test_truncation_or_same_size_replacement_preserves_monotonic_progress(self):
        progress = WorldLoadingProgress('client', 0)
        progress.observe(native('Loading Lua') + native('Game booting'), 1)
        self.assertFalse(progress.observe(native('Loading Lua'), 2))
        self.assertEqual(progress.evidence(3)['idle_seconds'], 2)
        self.assertTrue(progress.observe(native('WorldStreamer.isBusy() loop end'), 4))
        replacement = native('triggerEvent OnGameTimeLoaded')
        self.assertTrue(progress.observe(replacement, 5))
        self.assertFalse(progress.observe(replacement, 10))
        self.assertEqual(progress.evidence(11)['idle_seconds'], 6)

    def test_invalid_kind_is_rejected(self):
        with self.assertRaisesRegex(ValueError, 'server or client'):
            WorldLoadingProgress('host', 0)


if __name__ == '__main__':
    unittest.main()
