"""Measure the same road section even when an obstacle changes the rest of a Host drive."""
import math
import re

from .vehicle_diagnostics_drive import TRACE

FAST_KMH = 60
LONG_NS = 50_000_000
# The car accelerates over the first 32 tiles. Keep the primary window fixed before inspecting frames.
START = 50
PRIMARY_END = 200
MIN_COVERAGE = .95
MARKER = '[HOST_DRIVE] '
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
    covered = swaps and swaps[0][0] <= lo and swaps[-1][1] >= hi
    return dict(seconds=span / 1e9, swaps=describe_swaps(durations), edge_swaps=edges,
                complete_fraction=fraction, long_overlap_fraction=long_ns / span,
                coverage_ok=bool(covered and fraction >= MIN_COVERAGE))


def windows(rows, trace, vehicle, driver, origin_y):
    """All complete swaps between actual tick crossings, never filtered by FPS or end speed."""
    ticks = []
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
        speed, progress = abs(float(row['speed_kmh'])), origin_y - float(row['y'])
        if not math.isfinite(speed) or not math.isfinite(progress) or (ticks and ticks[-1][0] != a):
            raise ValueError('Invalid Host driving tick')
        ticks.append((b, progress, speed, int(row['wall_ms'])))
    if not ticks or not swaps:
        raise ValueError('Missing Host route ticks or swaps')
    contact = _first_contact(trace, vehicle, driver, ticks[0][3], ticks[-1][3])
    # Choose the first crossing of each checkpoint. A later reverse, stop or restart cannot
    # replace a slow section. Report other prefixes for comparing identical shorter/longer routes.
    marks = {}
    next_mark = START
    missed = None
    for i, (_, progress, _, _) in enumerate(ticks):
        if progress >= next_mark:
            if progress >= next_mark + 50 or i == 0:
                missed = next_mark
                break
            marks[next_mark] = i
            next_mark += 50
    result = []
    for distance, last in marks.items():
        if distance == START:
            continue
        start = marks[START]
        lo, first_y, entry_speed, _ = ticks[start]
        hi, last_y, _, wall = ticks[last]
        # The first swap in phase 2 may start while parked. No filtering by end-of-frame speed.
        timing = _coverage(swaps[1:], lo, hi)
        fast_ns = weighted = 0
        for j in range(start, last):
            duration = ticks[j + 1][0] - ticks[j][0]
            speed = ticks[j][2]
            weighted += speed * duration
            if speed >= FAST_KMH:
                fast_ns += duration
        mean = weighted / (hi - lo)
        touched = contact is not None and contact['wall_ms'] <= wall
        eligible = timing['coverage_ok'] and not touched and min(entry_speed, mean) >= FAST_KMH
        result.append(dict(from_tiles=START, through_tiles=distance, start_ns=lo, end_ns=hi,
                           first_y=origin_y-first_y, last_y=origin_y-last_y, entry_kmh=entry_speed,
                           mean_kmh=mean, fast_fraction=fast_ns / (hi - lo), contact=touched,
                           eligible_fast=eligible, **timing))
    primary = next((w for w in result if w['through_tiles'] == PRIMARY_END), None)
    return dict(primary_end_tiles=PRIMARY_END, primary_available=bool(primary and primary['eligible_fast']),
                first_local_collide=contact, missed_checkpoint=missed, windows=result)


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
    return dict(full_route=not partial, reached_target=reason == 'distance',
                end_reason=reason, target_tiles=target,
                end_progress_tiles=progress, end_speed_kmh=speed, elapsed_ms=int(elapsed),
                **windows(rows, trace, vehicle, driver, origin))
