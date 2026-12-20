"""Link client swap completion intervals to measured game steps on the same monotonic clock."""
import math

from . import host_motion


def _sustained(samples, sectors):
    selected = [s for s in sectors if s['steady'] and not host_motion.sector_exclusions(s)]
    span = sum(s['end_ns'] - s['start_ns'] for s in selected)
    complete, edges = [], []
    long_ns = 0
    for ns, speed, end in samples:
        # A swap can cross several checkpoints. Admit it once if the whole interval
        # was sustained, even when neither adjacent sector contains it on its own.
        overlap = sum(shared for _, shared in _overlaps(selected, end - ns, end))
        if not overlap:
            continue
        if ns > host_motion.LONG_NS:
            long_ns += overlap
        if overlap == ns:
            complete.append((ns, speed, end))
        else:
            edges.append(dict(start_ns=end - ns, end_ns=end, overlap_ns=overlap))
    if (sum(s[0] for s in complete) + sum(e['overlap_ns'] for e in edges) != span
            or long_ns != sum(s['long_overlap_ns'] for s in selected)):
        raise ValueError('Swap coverage differs from sustained sectors')
    return complete, dict(from_tiles=[s['from_tiles'] for s in selected],
                          duration_ns=span, edge_swaps=edges, long_overlap_ns=long_ns,
                          long_overlap_fraction=long_ns / span if span else None)


def _slowest(samples):
    return [dict(start_ns=end - ns, end_ns=end, speed_kmh=speed, interval_ms=ns / 1e6,
                 frame_steps=[], frame_covered_ns=0, frame_unknown_cpu_ns=0,
                 frame_non_cpu_min_ns=0, inclusive_stages={})
            for ns, speed, end in sorted(samples, key=lambda sample: -sample[0])[:10]]


def peaks(pacing):
    return pacing['slowest_fast'] + pacing.get('slowest_sustained', [])


def summarize(rows, sectors=None):
    """Client swapBuffers completion intervals, not monitor presentation times."""
    fast_kmh = host_motion.FAST_KMH
    previous = None
    samples = []
    for row in rows:
        if row['channel'] != 'swap' or row['phase'] != '2':
            continue
        start, end = int(row['start_ns']), int(row['end_ns'])
        speed = float(row['speed_kmh'])
        if end <= start or not math.isfinite(speed):
            raise ValueError('invalid driving swap')
        if previous is not None:
            if previous != start:
                raise ValueError('discontinuous driving swaps')
            # Phase and last sampled speed are recorded at completion. The
            # first phase-2 swap can still include time parked before release.
            samples.append((end - start, abs(speed), end))
        previous = end
    if not samples:
        raise ValueError('missing complete driving swaps')

    fast = [sample for sample in samples if sample[1] >= fast_kmh]
    # Keep endpoint samples for comparison with historical reports. Never use
    # them as a fallback for a route with no sustained-speed observations.
    result = dict(threshold_ms=host_motion.LONG_NS / 1e6, fast_kmh=fast_kmh, fast_selection='end_speed',
                  driving=host_motion.describe_swaps([s[0] for s in samples]),
                  fast=host_motion.describe_swaps([s[0] for s in fast]), slowest_fast=_slowest(fast))
    if sectors is not None:
        sustained, coverage = _sustained(samples, sectors)
        result.update(sustained=host_motion.describe_swaps([s[0] for s in sustained]),
                      sustained_coverage=coverage, slowest_sustained=_slowest(sustained))

    windows = peaks(result)
    last_frame = None
    for row in rows:
        if row['channel'] not in ('game', 'world'):
            continue
        a, b = int(row['start_ns']), int(row['end_ns'])
        before, after = int(row['cpu_start_ns']), int(row['cpu_end_ns'])
        cpu = after - before if 0 <= before <= after else None
        if row['channel'] == 'world':
            stage_at_swaps(windows, dict(stage='world', cpu_ns=cpu if cpu is not None else -1), a, b)
            continue
        if a >= b or (last_frame is not None and a < last_frame):
            raise ValueError('Invalid or overlapping game frames')
        last_frame = b
        for window, overlap in _overlaps(windows, a, b):
            window['frame_steps'].append(dict(start_ns=a, end_ns=b, overlap_ns=overlap, frame_cpu_ns=cpu))
            window['frame_covered_ns'] += overlap
            if cpu is None:
                window['frame_unknown_cpu_ns'] += overlap
            else:
                # The full step's CPU time is an upper bound on CPU inside its
                # intersection. Never prorate, charge gaps or infer a wait cause.
                window['frame_non_cpu_min_ns'] += max(0, overlap - cpu)
    return result


def _overlaps(windows, start, end):
    """Same-JVM time overlap only. A swap can span several game frames and vice versa."""
    for window in windows:
        shared = min(end, window['end_ns']) - max(start, window['start_ns'])
        if shared > 0:
            yield window, shared


# Children such as bake and zombie_fresh are already inside their parents.
# These spans provide context, not a breakdown to sum or a frame-to-present mapping.
SWAP_STAGES = {'cell', 'bake', 'network', 'chunk', 'zombie_packet', 'zombie_fresh',
               'animal_packet', 'state_parse', 'find_dirs', 'ui_update', 'ui_render', 'on_tick'}


def timed_stages(stages, windows):
    for row in stages:
        start, end = int(row['start_ns']), int(row['end_ns'])
        if end < start or not row['stage']:
            raise ValueError('Invalid stage')
        if windows and row['stage'] in SWAP_STAGES:
            stage_at_swaps(windows, row, start, end)
        yield row, start, end


def stage_at_swaps(windows, row, start, end):
    for window, overlap in _overlaps(windows, start, end):
        stats = window['inclusive_stages'].setdefault(
            row['stage'], dict(overlap_ns=0, clipped_calls=0, full_calls=0, full_cpu_ns=None))
        stats['overlap_ns'] += overlap
        if overlap < end - start:
            stats['clipped_calls'] += 1
            continue
        cpu = int(row.get('cpu_ns', -1))
        if cpu < 0:
            stats['full_cpu_ns'] = None
        elif not stats['full_calls']:
            stats['full_cpu_ns'] = cpu
        elif stats['full_cpu_ns'] is not None:
            stats['full_cpu_ns'] += cpu
        stats['full_calls'] += 1
