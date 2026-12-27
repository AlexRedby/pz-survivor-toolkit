"""Summarize motion evidence from a native SP full-throttle drive."""

from itertools import pairwise

SECTOR_TILES = 25
MINIMUM_SPEED_KMH = 100
MAXIMUM_SPEED_DELTA_KMH = 5
LONG_FRAME_NS = 50_000_000


def _frame_stats(rows):
    walls = sorted(row['wall_ns'] for row in rows)
    count = len(walls)
    slow = [row['wall_ns'] for row in rows if row['speed_kmh'] < MINIMUM_SPEED_KMH]
    return dict(
        first_frame_id=rows[0]['frame_id'] if rows else None,
        last_frame_id=rows[-1]['frame_id'] if rows else None,
        frame_count=count,
        total_wall_ns=sum(walls),
        p50_ms=walls[(count - 1) // 2] / 1e6 if walls else None,
        p99_ms=walls[(99 * count - 1) // 100] / 1e6 if walls else None,
        max_ms=walls[-1] / 1e6 if walls else None,
        over50_ms=sum(wall > LONG_FRAME_NS for wall in walls),
        slow_frame_count=len(slow),
        slow_wall_ns=sum(slow),
    )


def _transitions(observed, sectors):
    for before, after in pairwise(observed):
        a, b = before['progress_tiles'], after['progress_tiles']
        speed_delta = abs(after['speed_kmh'] - before['speed_kmh'])
        exclusions = set()
        if ('frame_id' in before and 'frame_id' in after
                and after['frame_id'] != before['frame_id'] + 1):
            exclusions.add('frame_gap')
        if b < a:
            exclusions.add('backtracking')
        if speed_delta > MAXIMUM_SPEED_DELTA_KMH:
            exclusions.add('sharp_speed_change')
        if b - a > SECTOR_TILES and any(a < start and end <= b for start, end in sectors):
            exclusions.add('skipped_sector')
        yield before, after, speed_delta, exclusions


def _window(rows, transitions, first_progress, start, end, *, whole=False, final=False):
    owned = [row for row in rows if start <= row['progress_tiles'] < end]
    # The first complete measured frame normally begins just after the origin.
    start_observed = start == 0 and 0 <= first_progress < end
    end_observed = False
    exclusions = set()
    evidence = list(rows if whole else owned)
    max_delta = None
    for before, after, speed_delta, edge_exclusions in transitions:
        a, b = before['progress_tiles'], after['progress_tiles']
        start_observed |= a < start <= b
        end_observed |= a < end <= b
        # An edge landing on a boundary informs both sides, but its frame
        # wall time is assigned only by frame-begin progress.
        # Physics can already have crossed the finish when the last partial
        # frame starts. Keep pending-to-terminal evidence on that last sector.
        if whole or (final or min(a, b) < end) and max(a, b) >= start:
            evidence.extend((before, after))
            exclusions.update(edge_exclusions)
            if max_delta is None or speed_delta > max_delta:
                max_delta = speed_delta
    if not owned:
        exclusions.add('missing_frames')
    if not start_observed:
        exclusions.add('unobserved_start')
    if not end_observed:
        exclusions.add('unobserved_finish')
    if start == 0 and first_progress < 0:
        exclusions.add('backtracking')
    min_speed = min((row['speed_kmh'] for row in evidence), default=None)
    contacts = max((row['contacts'] for row in evidence), default=None)
    if min_speed is not None and min_speed < MINIMUM_SPEED_KMH:
        exclusions.add('below_speed_threshold')
    if contacts:
        exclusions.add('contact')
    return dict(start_tiles=start, end_tiles=end, usable=not exclusions, exclusions=sorted(exclusions),
                min_speed_kmh=min_speed, max_speed_delta_kmh=max_delta, contacts=contacts,
                **_frame_stats(rows if whole else owned))


def summarize_motion(rows, terminal, distance, *, entry=None, pending=None):
    """Use validated phase-3 complete frames and optional untimed boundary samples.

    Compute comparison sectors backwards from the finish. Time each frame in
    just one half-open sector by frame-begin progress, while checking motion on
    both sides of crossings. Entry, pending-frame and finish samples carry
    motion evidence without timed frame costs. Frame gaps taint
    each sector they touch. Speed must stay at least 100 km/h, changing by at
    most 5 km/h per observed step. Stationary progress can expose a stall.
    Contacts are cumulative since launch, so later sectors remain exposed.
    """
    sample_keys = ('progress_tiles', 'speed_kmh', 'contacts')
    entry = {key: entry[key] for key in sample_keys} if entry is not None else None
    pending = {key: pending[key] for key in sample_keys} if pending is not None else None
    terminal = {key: terminal[key] for key in sample_keys}
    observed = [*rows]
    if entry is not None:
        observed.insert(0, entry)
    if pending is not None:
        observed.append(pending)
    observed.append(terminal)
    first_progress = observed[0]['progress_tiles']
    sector_count = int(distance // SECTOR_TILES)
    bounds = [distance - SECTOR_TILES * n for n in range(sector_count, -1, -1)]
    sector_bounds = list(pairwise(bounds))
    transitions = list(_transitions(observed, sector_bounds))
    prefix = _window(rows, transitions, first_progress, 0, bounds[0]) if bounds[0] else None
    sectors = [_window(rows, transitions, first_progress, start, end, final=end == distance)
               for start, end in sector_bounds]
    whole = _window(rows, transitions, first_progress, 0, distance, whole=True)
    if (prefix is not None and not prefix['usable']) or any(not sector['usable'] for sector in sectors):
        whole['exclusions'] = sorted(set(whole['exclusions']) | {'incomplete_or_unclean_window'})
        whole['usable'] = False
    return dict(distance_tiles=distance, sector_width_tiles=SECTOR_TILES,
                minimum_speed_kmh=MINIMUM_SPEED_KMH, maximum_speed_delta_kmh=MAXIMUM_SPEED_DELTA_KMH,
                entry=entry, pending=pending, terminal=terminal, whole=whole, prefix=prefix, sectors=sectors,
                usable_sector_starts_tiles=[sector['start_tiles'] for sector in sectors if sector['usable']])
