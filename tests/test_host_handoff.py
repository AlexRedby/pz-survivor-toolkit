"""Checks for the optional cross-thread inference in a saved driving capture."""
from pathlib import Path
import sys
import unittest

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / 'tools'))
import compare_host_drives as compare
from queue_checks.adapters import host_driving, host_handoff, host_pacing


class HandoffTests(unittest.TestCase):
    log = ('LOG  : General      f:0> version=42.23.0 bda9fe80f6 integrity=pending\n'
           '[HOST_DRIVE] CSV side=client path=case overflow=false\n'
           '[HOST_DRIVE] STAGES rows=10 cleanVisits=5 dropped=0')
    steps = [(0, 13), (13, 26), (26, 42), (64, 83)]
    stages = [('render', 1, 12), ('cell', 2, 6), ('ui_render', 7, 9),
              ('render', 14, 25), ('cell', 15, 19),
              ('render', 27, 39), ('cell', 28, 29),
              ('render', 65, 81), ('cell', 66, 70), ('ui_render', 71, 75)]

    def estimate(self, swaps, stages=None, log=None, *, omit_cycle=None, bakes=(), cell_cpu=None,
                 peak_order=None, clocks=None, braking=None):
        rows = [dict(channel='game', phase='2', start_ns=a, end_ns=b) for a, b in self.steps]
        if clocks is not None:
            for row, (before, after) in zip(rows, clocks, strict=True):
                row.update(cpu_start_ns=before, cpu_end_ns=after)
        if braking is not None:
            rows.append(dict(channel='game', phase='3', start_ns=braking, end_ns=braking + 1))
        rows.extend(dict(channel='game_interval', phase='2', start_ns=self.steps[i-1][1] if i else -2,
                         end_ns=b) for i, (a, b) in enumerate(self.steps) if i != omit_cycle)
        rows.extend(dict(channel='swap', phase='2', end_ns=end) for end in swaps)
        peaks = [dict(start_ns=a, end_ns=b) for a, b in zip(swaps, swaps[1:])]
        events = (dict(stage=name, start_ns=a, end_ns=b, cpu_ns=-1)
                  for name, a, b in (self.stages if stages is None else stages))
        spans, levels = [], [] if bakes is not None else None
        host_pacing.replay_stage_costs([*events, *(bakes or ())], [], rows, render_spans=spans, bakes=levels)
        log = self.log if log is None else log
        if peak_order is not None:
            selected = [peaks[i] for i in peak_order]
            windows = [dict(p, from_tiles=50) for p in peaks]
            return compare._replay_handoff(log, rows, spans, selected, windows, levels, cell_cpu)
        return host_handoff.estimate(log, rows, spans, peaks, bakes=levels, cell_cpu=cell_cpu)

    def test_bursts_belong_to_the_submitted_step_even_before_the_swap(self):
        rows = [dict(channel='game', phase='2', start_ns=a, end_ns=b, cpu_start_ns=a, cpu_end_ns=b)
                for a, b in self.steps]
        packet = dict(stage='zombie_packet', start_ns=13, end_ns=21, cpu_ns=7)
        fresh = dict(stage='zombie_fresh', start_ns=14, end_ns=17, cpu_ns=3, allocated_bytes=50)
        reuse = dict(stage='zombie_reuse', start_ns=18, end_ns=20, cpu_ns=2)
        chunk = dict(stage='chunk', start_ns=28, end_ns=31, cpu_ns=2)
        stages = [packet, fresh, reuse, chunk]
        evidence = dict(peak_frame_cpu=host_driving._driving_bursts(rows, stages),
                        driving_stages={s['stage']: 1 for s in stages}, stage_rows=10)

        def attach(events=stages, **changes):
            report = self.estimate([30, 60, 63, 140], cell_cpu={(15, 19): 3, (28, 29): -1})
            compare._submitted_work(report, self.log, rows, events, dict(evidence, **changes))
            return report

        good = attach()
        self.assertEqual(good['burst_status'], 'complete')
        self.assertEqual([i['frame_cell_cpu_ns'] for i in good['intervals']], [3, None, None])
        first, second, empty = [i['frame_bursts'] for i in good['intervals']]
        self.assertLess(first['end_ns'], good['intervals'][0]['start_ns'])
        self.assertEqual((first['fresh'], first['fresh_allocated_bytes'], first['reuse']), (1, 50, 1))
        self.assertEqual((first['packet_cpu_ns'], first['other_packet_cpu_ns'], first['chunks']), (7, 2, 0))
        self.assertEqual((second['chunk_cpu_ns'], second['packets']), (2, 0))
        self.assertEqual((empty['chunk_cpu_ns'], empty['packet_cpu_ns']), (0, 0))
        for bad in (attach(peak_frame_cpu=None), attach(stage_rows=11), attach(stages[1:]),
                    attach([dict(packet, cpu_ns=-1), *stages[1:]]),
                    attach([packet, fresh, reuse, dict(chunk, end_ns=65)]),
                    attach([packet, dict(fresh, allocated_bytes=51), reuse, chunk])):
            self.assertEqual(bad['status'], 'inferred')
            self.assertNotEqual(bad['burst_status'], 'complete')
            self.assertFalse(any('frame_bursts' in i for i in bad['intervals']))

    def test_submitted_levels_are_distinct_from_work_in_the_same_swap_interval(self):
        # Game two builds before S0. Game three also starts before S0 and finishes after it.
        def bake(start, z, lo, hi, flag, x=10):
            return dict(stage='bake', start_ns=start, end_ns=start + 1, cpu_ns=1,
                        chunk_x=x, chunk_y=7, level=z, fbo_bottom=lo, fbo_top=hi, dirty_mask=flag)
        rows = [bake(15, -2, -2, -1, 32), bake(16, -1, -2, -1, 32),
                bake(17, 0, 0, 0, 1024), bake(18, 1, 1, 1, 1024 | 512, x=11),
                bake(31, 0, 0, 0, '')]
        stages = [('cell', 30, 35) if v == ('cell', 28, 29) else v for v in self.stages]
        for extra in ([], [3]):
            result = self.estimate(extra + [30, 60, 63, 140], stages, bakes=rows,
                                   clocks=[(0, 10), (10, 20), (21, 31), (32, 46)], cell_cpu={(15, 19): 4})
            first, second, last = [p['frame_bakes'] for p in result['intervals']]
            counts = dict(create=1, lighting_only=1, redraw_only=1, other=0, unknown=0)
            self.assertEqual(first.pop('in_swap_cpu_ns')['all'], [0, 0])
            self.assertEqual(first, dict(status='complete', levels=4, groups=3, cpu_ns=4,
                                         by_flag=counts, cpu_by_flag_ns=dict(counts, lighting_only=2)))
            self.assertEqual(second['by_flag']['unknown'], 1)
            self.assertEqual(last['groups'], 0)

    def test_invalid_groups_do_not_erase_the_frame_clocks(self):
        base = dict(stage='bake', start_ns=15, end_ns=16, chunk_x=8, chunk_y=2,
                    level=0, fbo_bottom=0, fbo_top=1, dirty_mask=32, cpu_ns=-1)
        top = dict(base, start_ns=16, end_ns=17, level=1)
        cases = [[base], [top], [base, dict(top, chunk_y=1)],
                 [dict(base, level=1, fbo_bottom=1, fbo_top=2), dict(top, level=2, fbo_bottom=1, fbo_top=2)],
                 [dict(base, fbo_top=0), dict(top, fbo_bottom=1)],
                 [dict(base, start_ns=14), top], [dict(base, chunk_x=''), top]]
        for rows in cases:
            result = self.estimate([30, 60, 63, 140], bakes=rows)
            self.assertEqual(result['status'], 'inferred')
            first, second, _ = result['intervals']
            self.assertEqual(first['frame_bakes']['status'], 'unavailable')
            self.assertEqual(second['frame_bakes']['status'], 'complete')
        valid = self.estimate([30, 60, 63, 140], bakes=[base, dict(top, dirty_mask=1024)])
        info = valid['intervals'][0]['frame_bakes']
        self.assertIsNone(info['cpu_ns'])
        self.assertEqual(info['by_flag']['other'], 1)
        self.assertIsNone(info['cpu_by_flag_ns']['other'])

    def test_missing_columns_and_partly_known_flags(self):
        def frame(rows):
            result = self.estimate([30, 60, 63, 140], bakes=rows)
            return result['intervals'][0]['frame_bakes']

        self.assertEqual(frame(None)['status'], 'unavailable')
        self.assertEqual(frame([])['groups'], 0)
        base = dict(stage='bake', start_ns=15, end_ns=16, chunk_x=8, chunk_y=2,
                    level=0, fbo_bottom=0, fbo_top=1, dirty_mask=32)
        top = dict(base, start_ns=16, end_ns=17, level=1)
        marker = -(1 << 63)
        extra = dict(top, start_ns=17, end_ns=18, chunk_x=9, fbo_bottom=1, cpu_ns=1)
        for mask, label in ((marker | 512, 'create'), (marker | 32, 'unknown'), ('', 'unknown')):
            group = frame([base, dict(top, dirty_mask=mask), extra])
            self.assertEqual(group['by_flag'][label], 1)
            self.assertIsNone(group['cpu_ns'])
            self.assertIsNone(group['cpu_by_flag_ns'][label])
            self.assertEqual(group['cpu_by_flag_ns']['lighting_only'], 1)

    def test_sustained_levels_match_route_mix_and_pool_all_level_calls(self):
        # The first sector has two reference steps per delayed step, the second one per two.
        # The third has no reference. Its extra levels must not bias either matched band.
        windows, steps = [], []
        games = [dict(phase='2', channel='game', start_ns=-1, end_ns=0)]

        def add(sector, ms, count, cpu_us):
            end = (windows[-1]['end_ns'] if windows else 0) + ms * 1_000_000
            window = dict(start_ns=end - ms * 1_000_000, end_ns=end, from_tiles=sector)
            windows.append(window)
            cpu = cpu_us * 1000
            levels = dict(status='complete', levels=count, cpu_ns=cpu, cpu_by_flag_ns={'create': cpu},
                          in_swap_cpu_ns={'all': [cpu // 2, cpu]})
            start = window['start_ns']
            steps.append(dict(window, frame_cell_cpu_ns=cpu, frame_bakes=levels, game_start_ns=start,
                              previous_game_start_ns=games[-1]['start_ns'], delay_change_ns=[0, 0],
                              producer_before_publication_ns=dict(
                                  wall=[cpu, 2 * cpu], cpu=[cpu, cpu], off_cpu=[0, cpu]),
                              swap_before_publication_ns=[cpu, 2 * cpu],
                              swap_after_publication_ns=[end - start - 2 * cpu, end - start - cpu]))
            games.append(dict(phase='2', channel='game', start_ns=start, end_ns=end,
                              cpu_start_ns=start, cpu_end_ns=start + cpu))

        add(50, 33, 0, 0)
        add(50, 15, 2, 200)
        add(50, 50, 4, 800)
        add(100, 25, 4, 400)
        add(100, 34, 1, 100)
        add(100, 44, 1, 100)
        add(150, 37, 80, 8000)
        add(150, 51, 60, 6000)
        report = compare._sustained_levels(dict(status='inferred', intervals=steps), windows, games)
        self.assertEqual(report['up_to_33_ms']['levels_per_step'], 2)
        medium = report['over_33_to_50_ms']
        self.assertEqual((medium['steps'], medium['matched']['steps']), (4, 3))
        self.assertEqual(medium['matched']['levels_per_step'], 2)
        self.assertAlmostEqual(medium['matched']['cpu_us_per_level'], 1000 / 6)
        reference = medium['matched_reference']
        self.assertEqual(reference['levels_per_step'], 3)
        self.assertAlmostEqual(reference['cpu_ms_per_step_by_flag']['create'], .3)
        self.assertEqual(reference['in_swap_cpu_ms_per_step']['all'], [.15, .3])
        self.assertEqual(reference['cpu_us_per_level'], 100)
        self.assertAlmostEqual(reference['timing_ms']['swap'], (24 + 2 * 25) / 3)
        self.assertAlmostEqual(reference['timing_ms']['game_cpu'], .3)
        producer = compare._sustained_producer(dict(intervals=steps), windows)
        band = producer['over_33_to_50_ms']
        self.assertAlmostEqual(band['matched_reference']['timing_ms']['off_cpu'][1], .3)
        self.assertAlmostEqual(band['matched']['timing_ms']['wall'][1], 2 / 3)
        self.assertAlmostEqual(reference['timing_ms']['cell_cpu_excluding_levels'], 0)
        self.assertAlmostEqual(reference['timing_ms']['swap_before_publication_min'], .3)
        self.assertAlmostEqual(reference['timing_ms']['swap_after_publication_min'], (24 + 2 * 25) / 3 - .6)
        self.assertAlmostEqual(medium['matched']['timing_ms']['swap_before_publication_max'], 2 / 3)
        self.assertEqual(report['over_50_ms'], dict(steps=1, matched=None, matched_reference=None))

    def test_matched_timing_keeps_signed_changes_and_the_immediate_predecessor(self):
        # The middle swap finishes just three units after the previous swap despite a
        # 16-unit game step. Its predecessor lies outside the selected road.
        cells = {(15, 19): 3, (28, 29): 3, (66, 70): 2}
        report = self.estimate([30, 60, 63, 140], cell_cpu=cells)
        steps = report['intervals'][1:]
        games = [dict(channel='game', phase='2', start_ns=a, end_ns=b, cpu_start_ns=a, cpu_end_ns=a + 10)
                 for a, b in self.steps]

        def summary(selected):
            handoff = dict(status='inferred', intervals=selected)
            return compare._sustained_levels(handoff, [dict(from_tiles=50)] * len(selected),
                                             games)['up_to_33_ms']

        timing = summary(steps[:1])['timing_ms']
        self.assertAlmostEqual(timing['swap_offset_change'] * 1e6, -13)
        self.assertAlmostEqual(timing['publication_to_swap_change_min'] * 1e6, -17)
        self.assertAlmostEqual(timing['publication_to_swap_change_max'] * 1e6, -2)
        timing = summary(steps)['timing_ms']
        self.assertAlmostEqual(timing['between_steps'] * 1e6, 11)
        self.assertAlmostEqual(timing['game_cpu_outside_cell'] * 1e6, 7.5)
        self.assertAlmostEqual(timing['swap'], sum(timing[k] for k in (
            'game_cpu', 'game_wall_minus_cpu', 'between_steps', 'swap_offset_change')))

        # A CPU read slightly after frameStep exit can exceed the wall delta.
        # Its signed residual must survive weighting. A read past the next step cannot.
        games[2]['cpu_end_ns'] = 43
        timing = summary(steps[:1])['timing_ms']
        self.assertAlmostEqual(timing['game_wall_minus_cpu'] * 1e6, -1)
        self.assertAlmostEqual(timing['max_cpu_overrun'] * 1e6, 1)
        games[2]['cpu_end_ns'] = 65
        self.assertIsNone(summary(steps[:1])['timing_ms'])
        games[2]['cpu_end_ns'] = 36

        # Invalid clocks on just one step must not silently change the comparison mix.
        for invalid in (-1, 65, 92):
            games[-1]['cpu_end_ns'] = invalid
            group = summary(steps)
            self.assertIsNone(group['timing_ms'])
            self.assertEqual((group['steps'], group['levels_per_step']), (2, 0))

        # A later phase supplies a clock boundary, never a step in the selected band.
        games[-1]['cpu_end_ns'] = 84
        self.assertIsNone(summary(steps)['timing_ms'])
        games.append(dict(phase='3', channel='game', start_ns=86, end_ns=90))
        bounded = summary(steps)
        self.assertEqual(bounded['steps'], 2)
        self.assertAlmostEqual(bounded['timing_ms']['max_cpu_overrun'] * 1e6, 1)

    def test_sustained_replay_preserves_peak_order_and_requires_a_working_probe(self):
        swaps = [30, 60, 63, 140]
        cells = {(15, 19): 3, (28, 29): 1, (66, 70): 1}
        intervals = self.estimate(swaps, cell_cpu=cells)['intervals']
        peaks, summary = self.estimate(swaps, cell_cpu=cells, peak_order=[2, 0])
        self.assertEqual(peaks['intervals'], [intervals[2], intervals[0]])
        self.assertEqual(summary['up_to_33_ms']['steps'], 3)
        unobserved = self.log.replace('cleanVisits=5', 'cleanVisits=0')
        replay, missing = self.estimate(swaps, cell_cpu=cells, peak_order=[2, 0], log=unobserved)
        self.assertEqual(replay, peaks)
        self.assertEqual(missing['reason'], 'missing_level_observations')

    def test_sustained_level_summary_never_drops_missing_or_invalid_steps(self):
        windows = [dict(from_tiles=50)] * 3

        def summary(**kwargs):
            result = self.estimate([30, 60, 63, 140], **kwargs)
            return compare._sustained_levels(result, windows)

        cells = {(15, 19): 3, (28, 29): 1, (66, 70): 1}
        base = summary(cell_cpu=cells)['up_to_33_ms']
        self.assertEqual(base['levels_per_step'], 0)
        self.assertIsNone(base['cpu_us_per_level'])
        self.assertEqual(summary(bakes=None)['reason'], 'missing_level_columns')
        self.assertEqual(summary()['reason'], 'inconsistent_or_missing_level_cpu')
        incomplete = self.estimate([30, 60, 63], cell_cpu=cells)
        self.assertEqual(compare._sustained_levels(incomplete, windows)['reason'],
                         'incomplete_sustained_handoff')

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

    def test_split_only_the_current_swap_at_the_scene_handoff(self):
        # The second scene was ready before the interval, the third straddles
        # its start, and the last was submitted wholly inside its interval.
        early, uncertain, inside = self.estimate([30, 35, 63, 140])['intervals']
        self.assertEqual(early['publication_to_swap_ns'], [10, 16])
        self.assertEqual(early['swap_before_publication_ns'], [0, 0])
        self.assertEqual(early['swap_after_publication_ns'], [5, 5])
        self.assertEqual(uncertain['swap_before_publication_ns'], [0, 4])
        self.assertEqual(uncertain['swap_after_publication_ns'], [24, 28])
        self.assertEqual(inside['swap_before_publication_ns'], [12, 18])
        self.assertEqual(inside['swap_after_publication_ns'], [59, 65])
        at_end = self.estimate([30, 60, 63, 75])['intervals'][-1]
        self.assertEqual(at_end['swap_before_publication_ns'], [12, 12])
        self.assertEqual(at_end['swap_after_publication_ns'], [0, 0])

    def test_producer_excludes_other_steps_and_allows_late_cpu_reads(self):
        # The last step starts one unit after the swap begins. Its CPU reads
        # can miss work at entry and include work after the wall exit.
        clocks = [(0, 10), (10, 20), (21, 31), (32, 46)]
        cells = {(15, 19): 3, (28, 29): 1, (66, 70): 1}

        def replay(braking=None):
            return self.estimate([30, 35, 63, 140], clocks=clocks, braking=braking,
                                 cell_cpu=cells, peak_order=[2, 0, 1])

        peaks, summary = replay(84)
        inside, early, uncertain = [i['producer_before_publication_ns'] for i in peaks['intervals']]
        self.assertEqual(inside, dict(wall=[11, 17], cpu=[5, 15], off_cpu=[0, 6]))
        self.assertEqual(early, dict(wall=[0, 0], cpu=[0, 0], off_cpu=[0, 0]))
        self.assertEqual(uncertain, dict(wall=[0, 4], cpu=[0, 4], off_cpu=[0, 4]))
        group = peaks['sustained_producer']['up_to_33_ms']
        self.assertAlmostEqual(group['timing_ms']['cpu'][0] * 1e6, 5 / 3)

        partial, levels = replay()
        self.assertIsNone(partial['intervals'][0]['producer_before_publication_ns'])
        self.assertIsNone(partial['sustained_producer']['up_to_33_ms']['timing_ms'])
        self.assertIsNone(levels['up_to_33_ms'].pop('in_swap_cpu_ms_per_step'))
        self.assertEqual(summary['up_to_33_ms'].pop('in_swap_cpu_ms_per_step')['all'], [0, 0])
        self.assertEqual(levels, summary)
        # A capture without level counters can still establish producer CPU.
        bare, missing = self.estimate([30, 35, 63, 140], clocks=clocks, braking=84,
                                      peak_order=[2], bakes=None)
        self.assertEqual(missing['reason'], 'missing_level_columns')
        self.assertEqual(bare['sustained_producer']['up_to_33_ms'], group)
        self.assertEqual(group['steps'], 3)

    def test_long_swap_clips_each_level_but_classifies_the_whole_buffer(self):
        ms = 1_000_000
        self.steps = [(a * ms, b * ms) for a, b in self.steps]
        self.stages = [(name, a * ms, b * ms) for name, a, b in self.stages]
        swaps = [v * ms for v in (30, 60, 67, 140)]
        cells = {(15 * ms, 19 * ms): ms, (28 * ms, 29 * ms): ms, (66 * ms, 70 * ms): 3_250_000}
        clocks = [(a * ms, b * ms) for a, b in [(0, 10), (10, 20), (21, 31), (32, 51)]]

        def level(z, a, b, cpu, mask):
            return dict(stage='bake', start_ns=a, end_ns=b, cpu_ns=cpu, chunk_x=8, chunk_y=2,
                        level=z, fbo_bottom=0 if z < 2 else 2, fbo_top=1 if z < 2 else 2, dirty_mask=mask)

        # The first layer ends before the swap, the second straddles it.
        # Their buffer was created. Only the final buffer is lighting-only.
        rows = [level(0, 66 * ms, 66_500_000, 500_000, 512),
                level(1, 66_500_000, 69 * ms, 2 * ms, 32),
                level(2, 69 * ms, 70 * ms, 750_000, 32)]

        def replay(events, log=self.log, counters=cells):
            # Leave the long swap out of the selected peaks.
            report, levels = self.estimate(swaps, bakes=events, cell_cpu=counters, log=log,
                                           peak_order=[1], clocks=clocks, braking=84 * ms)
            tail, = report['sustained_producer']['long_swaps']
            return tail['level_cpu_ns'], levels

        clipped, levels = replay(rows)
        # At most 0.5 ms of the second layer could precede this swap.
        # The last layer abuts its neighbors so both CPU reads are pinned.
        self.assertEqual(clipped['create'], [1_500_000, 2 * ms])
        self.assertEqual(clipped['lighting_only'], [750_000, 750_000])
        self.assertEqual(clipped['all'], [2_250_000, 2_750_000])
        long = levels['over_50_ms']
        self.assertEqual(long['matched']['cpu_ms_per_step'], 3.25)
        self.assertEqual(long['matched']['in_swap_cpu_ms_per_step']['all'], [2.25, 2.75])
        self.assertEqual(long['matched_reference']['in_swap_cpu_ms_per_step']['all'], [0, 0])

        self.assertEqual(replay([])[0]['all'], [0, 0])
        self.assertIsNone(replay([], self.log.replace('cleanVisits=5', 'cleanVisits=0'))[0])
        self.assertIsNone(replay(rows[1:])[0])
        self.assertIsNone(replay([dict(rows[0], cpu_ns=-1), *rows[1:]])[0])
        # A level's CPU cannot extend past the next body, even if the whole step fits.
        bad_clock = [dict(rows[0], cpu_ns=600_000), rows[1], dict(rows[2], cpu_ns=650_000)]
        bad_tail, bad_levels = replay(bad_clock)
        self.assertIsNone(bad_tail)
        self.assertIsNone(bad_levels['over_50_ms']['matched']['in_swap_cpu_ms_per_step'])
        self.assertIsNone(replay([], counters={(66 * ms, 70 * ms): 2 * ms})[0])
        for cpu in (3, 20):  # Below the level sum or above the enclosing game CPU.
            self.assertIsNone(replay(rows, counters={(66 * ms, 70 * ms): cpu * ms})[0])

    def test_long_swaps_cover_unmatched_sectors_and_clip_to_the_submitted_step(self):
        ms = 1_000_000

        def step(start, end, game, wall, cpu, off):
            bounds = dict(wall=wall, cpu=cpu, off_cpu=off)
            return dict(start_ns=start, end_ns=end, game_start_ns=game,
                        producer_before_publication_ns={k: [v * ms for v in pair] for k, pair in bounds.items()})

        steps = [step(0, 50 * ms, 0, (25, 30), (10, 20), (10, 15)),
                 step(50 * ms, 110 * ms, 40 * ms, (40, 42), (37, 42), (0, 3)),
                 step(110 * ms, 170 * ms, 115 * ms, (40, 45), (5, 10), (30, 40))]
        windows = [dict(start_ns=s['start_ns'], end_ns=s['end_ns'], from_tiles=n)
                   for s, n in zip(steps, (50, 100, 150), strict=True)]
        # First chunk predates the swap. One straddles the swap. The last call
        # at 111 ms belongs to a different step than the one submitted at 170.
        stages = dict(chunk=[(41 * ms, 45 * ms, 4 * ms), (48 * ms, 54 * ms, 5 * ms),
                             (57 * ms, 62 * ms, 4 * ms), (111 * ms, 114 * ms, 3 * ms)],
                      cell=[(70 * ms, 85 * ms, 14 * ms), (120 * ms, 140 * ms, -1)])
        report = compare._sustained_producer(dict(intervals=steps), windows, stages)
        self.assertIsNone(report['over_50_ms']['matched'])
        busy, stalled = report['long_swaps']
        self.assertEqual((busy['from_tiles'], busy['majority']), (100, 'cpu'))
        # The two overlapping chunks share this step's three ms off CPU only once.
        self.assertEqual(busy['chunk_cpu_ns'], [6 * ms, 8 * ms])
        self.assertEqual(busy['cell_cpu_ns'], [12 * ms, 14 * ms])
        self.assertEqual(stalled['majority'], 'off_cpu')
        self.assertEqual(stalled['chunk_cpu_ns'], [0, 0])
        self.assertIsNone(stalled['cell_cpu_ns'])

        partial = compare._sustained_producer(dict(intervals=steps[2:]), windows, stages)
        self.assertEqual(partial['reason'], 'incomplete_sustained_handoff')
        missing, present = partial['long_swaps']
        self.assertEqual(missing['majority'], 'missing_handoff')
        self.assertIsNone(missing['chunk_cpu_ns'])
        self.assertEqual(present, stalled)

    def test_long_swap_requires_strict_majorities_and_observed_stages(self):
        def replay(wall, cpu, off):
            bounds = None if wall is None else dict(wall=wall, cpu=cpu, off_cpu=off)
            step = dict(start_ns=0, end_ns=60_000_000, game_start_ns=0,
                        producer_before_publication_ns=bounds)
            return compare._sustained_producer(
                dict(intervals=[step]), [dict(start_ns=0, end_ns=60_000_000, from_tiles=100)])['long_swaps'][0]

        uncertain = replay([30_000_000, 32_000_000], [28_000_000, 32_000_000], [0, 2_000_000])
        self.assertEqual(uncertain['majority'], 'uncertain')
        self.assertIsNone(uncertain['chunk_cpu_ns'])
        self.assertEqual(replay([40, 42], [35, 40], [0, 5])['majority'], 'short_overlap')
        self.assertEqual(replay([40_000_000] * 2, [20_000_000] * 2, [20_000_000] * 2)['majority'], 'uncertain')
        self.assertEqual(replay(None, None, None)['majority'], 'missing_clocks')

    def test_producer_caps_cpu_and_idle_time_independently(self):
        # At most eight units of CPU since the previous exit, even with
        # skew. The clipped interval cannot be charged to another frame.
        previous = dict(end_ns=9, cpu_end_ns=20)
        game = dict(start_ns=10, end_ns=31, cpu_start_ns=21, cpu_end_ns=28)
        bounds = host_handoff._producer_bounds
        self.assertEqual(bounds(previous, game, 32, 13, (29, 30)),
                         dict(wall=[16, 17], cpu=[1, 8], off_cpu=[8, 15]))
        for prev in (-1, 3, 22):
            self.assertIsNone(bounds(dict(previous, cpu_end_ns=prev), game, 32, 13, (29, 30)))
        # A long gap after this step cannot cover an impossible entry jump.
        self.assertIsNone(bounds(previous, dict(game, cpu_start_ns=52, cpu_end_ns=58), 72, 13, (29, 30)))
        # A read at the next step boundary is still possible.
        self.assertEqual(bounds(previous, dict(game, cpu_end_ns=43), 32, 13, (29, 30))['off_cpu'], [0, 0])
        self.assertIsNone(bounds(dict(previous, end_ns=8), dict(game, cpu_end_ns=44), 32, 13, (29, 30)))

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
