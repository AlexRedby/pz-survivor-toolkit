"""Measure the same road section even when an obstacle changes the rest of a Host drive."""
import math
import re

from .vehicle_diagnostics_drive import TRACE

FAST_KMH = 60
LONG_NS = 50_000_000
# Keep the original primary window fixed even when a different seed delays acceleration.
STEP = 50
START = STEP
PRIMARY_END = 200
# Both finishes (465 and 500) switch to braking before the crossing tick is recorded.
# Keep the approach to the finish in the route data, outside the common comparison grid.
LAST = 450
MIN_COVERAGE = .95
MARKER = '[HOST_DRIVE] '
# Per-tick presence, never a count of individual zombies, wheels or applied impulses.
SIGNALS = ('controller', 'gas', 'brake', 'braking_force', 'ahead_check', 'invalid_ahead',
           'character_contact', 'wheel_corpse', 'wheel_prone')
END = re.compile(re.escape(MARKER) + r'ROUTE reason=(distance|low_speed|time_limit) target=(\d+) '
                 r'progress=(\S+) speed=(\S+) elapsed_ms=(\d+) slow_ms=(\d+)')


def describe_swaps(lengths):
    if not lengths:
        return None
    ordered = sorted(lengths)
    total = sum(ordered)
    long_intervals = [ns for ns in ordered if ns > LONG_NS]
    duration = sum(long_intervals)
    excess = duration - len(long_intervals) * LONG_NS
    return dict(intervals=len(ordered), seconds=total / 1e9,
                # Use nearest ranks on complete intervals only.
                p50_ms=ordered[(len(ordered) - 1) // 2] / 1e6,
                p99_ms=ordered[(99 * len(ordered) - 1) // 100] / 1e6,
                max_ms=ordered[-1] / 1e6, long_count=len(long_intervals),
                long_total_ms=duration / 1e6, excess_ms=excess / 1e6,
                long_time_fraction=duration / total, excess_ms_per_second=1000 * excess / total)


def traffic(options):
    mode = options.get('driving_traffic', 'native')
    if mode not in ('native', 'controlled'):
        raise ValueError('driving_traffic must be native or controlled')
    return mode


def check_traffic(mode, client, server):
    """Match both live sandbox settings, including the seed that gets sealed for reuse."""
    for side, log in [('client', client), ('server', server)]:
        actual = re.findall(re.escape(MARKER) + r'TRAFFIC mode=(\w+) carSpawnRate=(\S+)', log)
        if len(actual) != 1 or actual[0][0] != mode or float(actual[0][1]) != (1 if mode == 'controlled' else 3):
            raise ValueError('Missing or inconsistent Host driving traffic profile on ' + side)


def clock_anchors(text, side):
    return re.findall(re.escape(MARKER) + r'CLOCK side=' + side
                      + r' event=(\S+) before_ns=(\d+) wall_ms=(\d+) after_ns=(\d+) pid=(\d+) thread=(\d+)', text)


def phase_bounds(text, rows):
    # Both transitions occur before sampling the tick in the new phase.
    phases = {a[0]: a for a in clock_anchors(text, 'client')}
    bounds = []
    for phase in ('2', '3'):
        anchor = phases.get('phase-' + phase)
        tick = next((r for r in rows if r['channel'] == 'tick' and r['phase'] == phase), None)
        if not (anchor and tick and
                int(tick['start_ns']) <= int(anchor[1]) <= int(anchor[3]) <= int(tick['end_ns'])):
            raise ValueError('Missing tick across Host phase ' + phase)
        bounds.append(int(anchor[2]))
    return bounds


def _first_contact(trace, vehicle, driver, low, high):
    # LocalCollide is evidence of collision authority, not proof of the particular contact pair.
    for event in TRACE.finditer(trace):
        if (event[2] != 'client' or event[4] == vehicle or event[5] != driver
                or not low <= int(event[1]) <= high):
            continue
        owns = event[7] == driver and event[8] == 'LocalCollide'
        taking = event[3] == 'owner' and f'nextOwner={driver} nextAuth=LocalCollide' in event[12]
        if owns or taking:
            return dict(wall_ms=int(event[1]), vehicle=event[4], x=float(event[9]), y=float(event[10]))
    return None


def _coverage(swaps, lo, hi):
    """Keep whole-swap quantiles separate from time spent in stalls crossing either edge."""
    durations = []
    edges = []
    long_ns = 0
    for a, b in swaps:
        overlap = min(b, hi) - max(a, lo)
        if overlap <= 0:
            continue
        if b - a > LONG_NS:
            long_ns += overlap
        if lo <= a and b <= hi:
            durations.append(b - a)
        else:
            edges.append(dict(start_ns=a, end_ns=b, overlap_ns=overlap))
    span = hi - lo
    fraction = sum(durations) / span
    covered = bool(swaps and swaps[0][0] <= lo and swaps[-1][1] >= hi)
    return dict(seconds=span / 1e9, swaps=describe_swaps(durations), edge_swaps=edges,
                edges_observed=covered, complete_fraction=fraction,
                long_overlap_ns=long_ns, long_overlap_fraction=long_ns / span if covered else None,
                coverage_ok=covered and fraction >= MIN_COVERAGE)


def _signal_ticks(flags):
    return {name: sum(bool(value & (1 << bit)) for value in flags)
            for bit, name in enumerate(SIGNALS)}


def _slowdown(ticks, flags, trace, vehicle, driver):
    """From the last fast reading to the deepest dip. Ignore initial acceleration."""
    fast = deepest = None
    for i, (_, _, speed, _) in enumerate(ticks):
        if speed >= FAST_KMH:
            fast = i
        elif fast is not None and (deepest is None or speed < ticks[deepest[1]][2]):
            deepest = fast, i
    if deepest is None:
        return None
    start, low = deepest
    a, begin, entry, from_ms = ticks[start]
    b, end, minimum, to_ms = ticks[low]
    dip = dict(from_tiles=begin, through_tiles=end, start_ns=a, end_ns=b,
               entry_kmh=entry, min_kmh=minimum, intervals=low - start,
               signal_ticks=_signal_ticks(flags[start + 1:low + 1]) if flags else None)
    # A previous vehicle may have affected route eligibility long before this dip.
    # Trace timestamps use the client wall clock, not the monotonic tick clock.
    if from_ms < to_ms and all(ticks[i - 1][3] <= ticks[i][3] for i in range(1, len(ticks))):
        dip['first_local_collide'] = _first_contact(trace, vehicle, driver, from_ms, to_ms)
    return dip


def sector_exclusions(sector):
    reasons = []
    if not sector['edges_observed']:
        reasons.append('missing_swap_coverage')
    if sector['contact']:
        reasons.append('vehicle_local_collide')
    if sector['min_kmh'] < FAST_KMH:
        reasons.append('below_speed_threshold')
    return reasons


def windows(rows, trace, vehicle, driver, origin_y, *, started_ms=None):
    """All complete swaps between actual tick crossings, never filtered by FPS or end speed."""
    ticks = []
    flags = []
    swaps = []
    for row in rows:
        if row['phase'] != '2' or row['channel'] not in ('tick', 'swap'):
            continue
        a, b = int(row['start_ns']), int(row['end_ns'])
        if b <= a:
            raise ValueError('Invalid driving interval')
        if row['channel'] == 'swap':
            if swaps and swaps[-1][1] != a:
                raise ValueError('Discontinuous driving swaps')
            swaps.append((a, b))
            continue
        speed, progress = float(row['speed_kmh']), origin_y - float(row['y'])
        if not math.isfinite(speed) or not math.isfinite(progress) or (ticks and ticks[-1][0] != a):
            raise ValueError('Invalid Host driving tick')
        ticks.append((b, progress, speed, int(row['wall_ms'])))
        if 'drive_flags' in row:
            # Pedals/force require a controller observation, invalidity an actual forward check.
            value = int(row['drive_flags'])
            if (not 0 <= value < (1 << len(SIGNALS)) or (value & 14 and not value & 1)
                    or (value & 32 and not value & 16)):
                raise ValueError('Invalid Host drive signals')
            flags.append(value)
    if not ticks or not swaps:
        raise ValueError('Missing Host route ticks or swaps')
    if flags and len(flags) != len(ticks):
        raise ValueError('Incomplete Host drive signals')
    low = ticks[0][3] if started_ms is None else started_ms
    contact = _first_contact(trace, vehicle, driver, low, ticks[-1][3])
    # Choose the first crossing of each checkpoint. A later reverse, stop or restart cannot
    # replace a slow section. Report other prefixes for comparing identical shorter/longer routes.
    marks = {}
    next_mark = START
    missed = None
    for i, (_, progress, _, _) in enumerate(ticks):
        if next_mark > LAST:
            break
        if progress >= next_mark:
            if progress >= next_mark + STEP or i == 0:
                missed = next_mark
                break
            marks[next_mark] = i
            next_mark += STEP
    # The first swap in phase 2 may start while parked.
    swaps = swaps[1:]

    def section(begin, end):
        start, last = marks[begin], marks[end]
        lo, first_y, entry_speed, _ = ticks[start]
        hi, last_y, exit_speed, wall = ticks[last]
        timing = _coverage(swaps, lo, hi)
        fast_ns = weighted = 0
        minimum = exit_speed
        for j in range(start, last):
            duration = ticks[j + 1][0] - ticks[j][0]
            speed = ticks[j][2]
            minimum = min(minimum, speed)
            weighted += speed * duration
            if speed >= FAST_KMH:
                fast_ns += duration
        mean = weighted / (hi - lo)
        touched = contact is not None and contact['wall_ms'] <= wall
        # Flags describe the interval ending at this tick, unlike the speed sampled at its start.
        if flags:
            timing['signal_ticks'] = _signal_ticks(flags[start + 1:last + 1])
        return dict(from_tiles=begin, through_tiles=end, start_ns=lo, end_ns=hi,
                    first_y=origin_y-first_y, last_y=origin_y-last_y, entry_kmh=entry_speed,
                    min_kmh=minimum, mean_kmh=mean, fast_fraction=fast_ns / (hi - lo),
                    contact=touched, **timing)

    result, sectors = [], []
    for end in marks:
        if end == START:
            continue
        prefix = section(START, end)
        prefix['eligible_fast'] = (prefix['coverage_ok'] and not prefix['contact']
                                   and min(prefix['entry_kmh'], prefix['mean_kmh']) >= FAST_KMH)
        result.append(prefix)
        # Select by the whole speed trace, never by frame duration. A long swap across
        # a boundary contributes exactly its overlap to each adjacent sector.
        sector = section(end - STEP, end)
        sector['steady'] = not sector_exclusions(sector)
        sectors.append(sector)
    primary = next((w for w in result if w['through_tiles'] == PRIMARY_END), None)
    return dict(primary_end_tiles=PRIMARY_END, primary_available=bool(primary and primary['eligible_fast']),
                first_local_collide=contact, missed_checkpoint=missed, windows=result, sectors=sectors,
                sustained_kmh=FAST_KMH, comparison_tiles=[START, LAST],
                slowdown=_slowdown(ticks, flags, trace, vehicle, driver),
                # Only intervals with both endpoints in the driving phase. The first
                # tick may still contain the parked controller's braking decision.
                drive_intervals=len(ticks) - 1, signal_ticks=_signal_ticks(flags[1:]) if flags else None)


def route(text, rows, trace, vehicle, driver, *, partial, encounters):
    ends = END.findall(text)
    starts = re.findall(re.escape(MARKER) + r'BEGIN side=client [^\r\n]*? y=(\S+)', text)
    if len(ends) != 1 or len(starts) != 1:
        raise ValueError('Missing unique Host driving route boundaries')
    reason, target, progress, speed, elapsed, slow = ends[0]
    target, progress, speed, origin = int(target), float(progress), float(speed), float(starts[0])
    if (target != (465 if encounters else 500) or not all(map(math.isfinite, (progress, speed, origin)))
            or int(elapsed) <= 0 or int(slow) > int(elapsed)
            or progress < 0 or speed < 0 or (reason == 'distance') != (progress >= target)
            or partial != (reason != 'distance' or speed < 30 or int(elapsed) >= 90000)
            or (reason == 'low_speed' and (speed >= 15 or int(slow) < 5000 or int(elapsed) - int(slow) <= 8000))
            or (reason == 'time_limit' and int(elapsed) < 90000)):
        raise ValueError('Inconsistent Host driving stop reason or distance')
    if partial and encounters:
        raise ValueError('Partial route cannot establish full animal exposure')
    # The client switches phases in OnTick before sampling the terminal pose.
    stop = next((r for r in rows if r['channel'] == 'tick' and r['phase'] == '3'), None)
    previous = next((r for r in reversed(rows) if r['channel'] == 'tick' and r['phase'] == '2'), None)
    if (not stop or not previous or int(stop['start_ns']) != int(previous['end_ns'])
            or not math.isclose(origin - float(stop['y']), progress, abs_tol=.01)
            or not math.isclose(abs(float(stop['speed_kmh'])), speed, abs_tol=.01)):
        raise ValueError('Missing or mismatched first braking tick')
    started_ms, _ = phase_bounds(text, rows)
    return dict(full_route=not partial, reached_target=reason == 'distance',
                end_reason=reason, target_tiles=target,
                end_progress_tiles=progress, end_speed_kmh=speed, elapsed_ms=int(elapsed),
                **windows(rows, trace, vehicle, driver, origin, started_ms=started_ms))
