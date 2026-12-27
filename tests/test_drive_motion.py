"""Check fixed sector comparisons and the unfiltered SP drive exposure."""
import json
import unittest

from tools.queue_checks.drive_motion import summarize_motion


def frames(positions, *, speeds=None, contacts=None, walls=None):
    return [dict(frame_id=80 + i, progress_tiles=position,
                 speed_kmh=speeds.get(i, 110) if speeds else 110,
                 contacts=contacts.get(i, 0) if contacts else 0,
                 wall_ns=walls.get(i, 10_000_000) if walls else 10_000_000)
            for i, position in enumerate(positions)]


def finish(position, *, speed=110, contacts=0):
    return dict(progress_tiles=position, speed_kmh=speed, contacts=contacts)


class DriveMotionTests(unittest.TestCase):
    def test_finish_anchored_sectors_keep_all_frames_including_long_ones(self):
        rows = frames([1, 9, 10, 20, 35, 38, 60, 67, 85, 95, 109], walls={3: 90_000_000})
        result = summarize_motion(rows, finish(111), 110)
        self.assertEqual(json.loads(json.dumps(result, allow_nan=False)), result)
        self.assertTrue(result['whole']['usable'])
        self.assertEqual(result['usable_sector_starts_tiles'], [10, 35, 60, 85])
        prefix = result['prefix']
        sectors = result['sectors']
        self.assertEqual([(sector['start_tiles'], sector['end_tiles']) for sector in sectors],
                         [(10, 35), (35, 60), (60, 85), (85, 110)])
        self.assertEqual((prefix['start_tiles'], prefix['end_tiles']), (0, 10))
        self.assertEqual((sectors[0]['first_frame_id'], sectors[0]['last_frame_id']), (82, 83))
        self.assertEqual(sectors[0]['max_ms'], 90)
        self.assertEqual(sectors[0]['over50_ms'], 1)
        for field in ('frame_count', 'total_wall_ns'):
            self.assertEqual(sum(window[field] for window in [prefix, *sectors]), result['whole'][field])

    def test_slow_terminal_contact_preserves_clean_sectors_and_slow_frame_cost(self):
        rows = frames([1, 15, 36, 61, 86, 109], speeds={5: 98}, walls={5: 100_000_000})
        result = summarize_motion(rows, finish(112, speed=94, contacts=1), 110)
        self.assertEqual(result['usable_sector_starts_tiles'], [10, 35, 60])
        self.assertFalse(result['whole']['usable'])
        tail = result['sectors'][-1]
        self.assertEqual(tail['exclusions'], ['below_speed_threshold', 'contact', 'sharp_speed_change'])
        self.assertEqual(tail['min_speed_kmh'], 94)
        self.assertEqual(tail['contacts'], 1)
        self.assertEqual(tail['slow_wall_ns'], 100_000_000)
        self.assertEqual(result['whole']['slow_frame_count'], 1)
        self.assertEqual(result['whole']['max_ms'], 100)
        self.assertEqual(result['terminal'], finish(112, speed=94, contacts=1))

    def test_contact_on_finish_tick_after_physics_crossed_the_line(self):
        rows = frames([1, 24, 26, 49])
        result = summarize_motion(rows, finish(50.5, contacts=1), 50, pending=finish(50.2))
        self.assertEqual(result['usable_sector_starts_tiles'], [0])
        self.assertIn('contact', result['sectors'][-1]['exclusions'])
        self.assertEqual(result['whole']['frame_count'], len(rows))

    def test_crossing_sample_affects_both_neighbours(self):
        rows = frames([1, 11, 34, 36, 59, 61, 84, 86, 109],
                      speeds={2: 104, 3: 99, 4: 104, 5: 109},
                      contacts={i: 1 for i in range(3, 9)})
        result = summarize_motion(rows, finish(112, contacts=1), 110)
        left, right, *later = result['sectors']
        self.assertIn('below_speed_threshold', left['exclusions'])
        self.assertIn('below_speed_threshold', right['exclusions'])
        self.assertTrue(all('contact' in sector['exclusions'] for sector in (left, right, *later)))
        self.assertEqual(left['last_frame_id'], 82)
        self.assertEqual(right['first_frame_id'], 83)

    def test_no_interpolation_through_unobserved_or_skipped_sectors(self):
        rows = frames([13, 30, 65, 75, 86, 109])
        result = summarize_motion(rows, finish(110), 110)
        self.assertEqual(result['usable_sector_starts_tiles'], [85])
        self.assertIn('missing_frames', result['prefix']['exclusions'])
        self.assertIn('unobserved_start', result['sectors'][0]['exclusions'])
        self.assertIn('missing_frames', result['sectors'][1]['exclusions'])
        self.assertIn('skipped_sector', result['sectors'][0]['exclusions'])
        self.assertIn('skipped_sector', result['sectors'][2]['exclusions'])
        self.assertFalse(result['whole']['usable'])

    def test_backtracking_and_frame_gaps_block_crossed_sectors(self):
        rows = frames([2, 12, 33, 38, 33, 42, 59, 61, 86, 109])
        for row in rows[7:]:
            row['frame_id'] += 1
        result = summarize_motion(rows, finish(111), 110)
        left, middle, right, last = result['sectors']
        self.assertIn('backtracking', left['exclusions'])
        self.assertIn('backtracking', middle['exclusions'])
        self.assertIn('frame_gap', middle['exclusions'])
        self.assertIn('frame_gap', right['exclusions'])
        self.assertTrue(last['usable'])
        self.assertFalse(result['whole']['usable'])

    def test_untimed_boundary_samples_protect_both_route_ends(self):
        rows = frames([1, 15, 26, 47])
        entry = finish(.4, speed=99)
        pending = finish(49, speed=98, contacts=1)
        result = summarize_motion(rows, finish(50, contacts=1), 50, entry=entry, pending=pending)
        first, last = result['sectors']
        self.assertIn('below_speed_threshold', first['exclusions'])
        self.assertIn('below_speed_threshold', last['exclusions'])
        self.assertIn('contact', last['exclusions'])
        self.assertFalse(result['whole']['usable'])
        self.assertEqual(result['whole']['frame_count'], 4)
        self.assertEqual(result['whole']['slow_frame_count'], 0)
        self.assertEqual(result['whole']['total_wall_ns'], 40_000_000)
        self.assertEqual(result['entry'], entry)
        self.assertEqual(result['pending'], pending)

    def test_untimed_start_and_crossing_cannot_replace_sector_frames(self):
        rows = frames([26, 47])
        result = summarize_motion(rows, finish(50), 50, entry=finish(.4), pending=finish(49))
        self.assertIn('missing_frames', result['sectors'][0]['exclusions'])
        self.assertEqual(result['usable_sector_starts_tiles'], [25])
        self.assertFalse(result['whole']['usable'])

    def test_equal_progress_and_thresholds_keep_stall_in_sector(self):
        rows = frames([1, 15, 15, 24], speeds={0: 100, 1: 105, 2: 100, 3: 105},
                      walls={2: 80_000_000})
        result = summarize_motion(rows, finish(25, speed=100), 25)
        self.assertIsNone(result['prefix'])
        self.assertTrue(result['whole']['usable'])
        self.assertEqual(result['sectors'][0]['min_speed_kmh'], 100)
        self.assertEqual(result['sectors'][0]['max_speed_delta_kmh'], 5)
        self.assertEqual(result['sectors'][0]['max_ms'], 80)


if __name__ == '__main__':
    unittest.main()
