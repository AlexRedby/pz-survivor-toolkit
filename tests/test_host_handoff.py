"""Checks for the optional cross-thread inference in a saved driving capture."""
from pathlib import Path
import sys
import unittest

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / 'tools'))
from queue_checks.adapters import host_handoff, host_pacing


class HandoffTests(unittest.TestCase):
    log = ('LOG  : General      f:0> version=42.23.0 bda9fe80f6 integrity=pending\n'
           '[HOST_DRIVE] CSV side=client path=case overflow=false\n'
           '[HOST_DRIVE] STAGES rows=10 cleanVisits=5 dropped=0')
    steps = [(0, 13), (13, 26), (26, 42), (64, 83)]
    stages = [('render', 1, 12), ('cell', 2, 6), ('ui_render', 7, 9),
              ('render', 14, 25), ('cell', 15, 19),
              ('render', 27, 39), ('cell', 28, 29),
              ('render', 65, 81), ('cell', 66, 70), ('ui_render', 71, 75)]

    def estimate(self, swaps, stages=None, log=None, *, omit_cycle=None):
        rows = [dict(channel='game', phase='2', start_ns=a, end_ns=b) for a, b in self.steps]
        rows.extend(dict(channel='game_interval', phase='2', start_ns=self.steps[i-1][1] if i else -2,
                         end_ns=b) for i, (a, b) in enumerate(self.steps) if i != omit_cycle)
        rows.extend(dict(channel='swap', phase='2', end_ns=end) for end in swaps)
        peaks = [dict(start_ns=a, end_ns=b) for a, b in zip(swaps, swaps[1:])]
        events = (dict(stage=name, start_ns=a, end_ns=b, cpu_ns=-1)
                  for name, a, b in (self.stages if stages is None else stages))
        spans = []
        host_pacing.replay_stage_costs(events, [], rows, render_spans=spans)
        return host_handoff.estimate(self.log if log is None else log, rows, spans, peaks)

    def test_fifo_edges_and_signed_change(self):
        # The second render finishes before the first swap. The third cannot
        # publish before that swap even though cell work has already finished.
        for shift in (0, 1):
            swaps = [3] * shift + [30, 60, 63, 140]
            result = self.estimate(swaps)
            self.assertEqual((result['status'], result['swap_index_offset']), ('inferred', shift))
            first, second, last = result['intervals']
            self.assertEqual(first['publication_ns'], [19, 25])
            self.assertEqual(first['publication_gap_ns'], [7, 16])
            self.assertEqual(second['publication_ns'], [30, 39])
            self.assertEqual(second['publication_to_swap_ns'], [24, 33])
            self.assertEqual(second['delay_change_ns'], [-17, -2])
            self.assertEqual(last['publication_gap_ns'], [36, 51])
            self.assertEqual(last['delay_change_ns'], [26, 41])
            self.assertEqual(last['game_start_ns'], 64)

    def test_bound_publication_by_observed_swap_and_skip_partial_edges(self):
        result = self.estimate([2, 3, 30, 60, 63, 77])
        self.assertEqual(result['swap_index_offset'], 2)
        self.assertEqual([r['end_ns'] for r in result['intervals']], [60, 63, 77])
        self.assertEqual(result['intervals'][-1]['publication_ns'], [75, 77])
        partial = self.estimate([30, 60, 63])
        self.assertEqual([r['end_ns'] for r in partial['intervals']], [60, 63])

    def test_no_guess_for_uncertain_or_inconsistent_order(self):
        self.assertEqual(self.estimate([15, 35, 63, 140])['reason'], 'ambiguous_order')
        self.assertEqual(self.estimate([30, 60, 63, 72])['reason'], 'inconsistent_order')

    def test_reject_unknown_build_and_unreliable_stages(self):
        swaps = [30, 60, 63, 140]
        self.assertEqual(self.estimate(swaps, log='42.23.0 mod loaded')['reason'], 'unverified_build')
        self.assertEqual(self.estimate(swaps, omit_cycle=1)['reason'], 'incomplete_clocks')
        overflow = self.log.replace('overflow=false', 'overflow=true')
        self.assertEqual(self.estimate(swaps, log=overflow)['reason'], 'incomplete_recording')
        dropped = self.log.replace('dropped=0', 'dropped=1')
        self.assertEqual(self.estimate(swaps, log=dropped)['reason'], 'incomplete_recording')
        for stages in (self.stages[1:], self.stages + [self.stages[0]],
                       self.stages + [('ui_render', 18, 22)], self.stages + [('cell', 23, 28)]):
            self.assertEqual(self.estimate(swaps, stages)['reason'], 'incomplete_render_stages')
