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


def summarize(rows, sectors=None, *, include_sustained_windows=False):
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
        if include_sustained_windows:
            # Offline replay only. Keep the saved pacing report small and unchanged.
            result['sustained_windows'] = []
            for duration, _, end in sustained:
                start = end - duration
                midpoint = (start + end) // 2
                sector = next(s for s in sectors if s['start_ns'] <= midpoint < s['end_ns'])
                result['sustained_windows'].append(dict(start_ns=start, end_ns=end,
                                                        from_tiles=sector['from_tiles']))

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
                # Legacy estimate ignores CPU read skew at step entry. Preserve it for
                # archive checks. Offline handoff replay bounds the submitted step separately.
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


# These are serial spans on the client game thread. Different names may nest.
_COST_STAGES = {'cell', 'bake', 'chunk', 'network', 'zombie_packet', 'zombie_fresh',
                'zombie_reuse', 'character_callbacks', 'zombie_callbacks'}


def _stage_cpu_min(window, next_start, calls):
    """Bound CPU in each game step without assigning its pauses to another step."""
    total = 0
    for step in window['frame_steps']:
        start, cpu = step['start_ns'], step['frame_cpu_ns']
        # Main.Frame reads CPU after each wall timestamp. The next frame's
        # start encloses both reads, including any gap after the current end.
        if cpu is None or start not in next_start:
            continue
        slack = next_start[start] - start - cpu
        if slack < 0:
            continue
        lo = max(start, window['start_ns'])
        hi = min(step['end_ns'], window['end_ns'])
        # Serial calls share the step's possible off-CPU time only once.
        covered = sum(max(0, min(b, hi) - max(a, lo)) for a, b in calls)
        total += max(0, covered - slack)
    return total


def _add_cost(group, name, start, end, overlap, cpu):
    cost = group.setdefault(name, dict(calls=0, clipped_calls=0, missing_cpu_calls=0,
                                       overlap_ns=0, cpu_max_ns=0, intervals=[]))
    cost['intervals'].append((start, end))
    cost['calls'] += 1
    cost['missing_cpu_calls'] += cpu < 0
    cost['clipped_calls'] += overlap < end - start
    cost['overlap_ns'] += overlap
    # Stage CPU reads enclose the wall interval. Even a complete call only
    # gives an upper estimate here. Missing clocks leave the full overlap.
    cost['cpu_max_ns'] += min(cpu, overlap) if cpu >= 0 else overlap


def _bake_flag(row):
    raw = row.get('dirty_mask')
    if raw in (None, ''):
        return 'unknown'
    mask = int(raw)
    # HostDriveStages preserves known bits alongside the unknown-bit marker.
    if mask & 512:  # FBORenderChunk.DIRTY_CREATE
        return 'create'
    if mask < 0:
        return 'unknown'
    return 'lighting_only' if mask == 32 else 'other'  # DIRTY_LIGHTING alone


def replay_stage_costs(stages, windows, timings, expected_counts=None, *, render_spans=None, bakes=None):
    """Populate original peaks for verification and keep extra CSV estimates separate."""
    starts = [int(row['start_ns']) for row in timings if row['channel'] == 'game']
    next_start = dict(zip(starts, starts[1:]))
    costs = [dict(start_ns=w['start_ns'], end_ns=w['end_ns'], inclusive={}, bake_flags={})
             for w in windows]
    # Match the capture's driving tick boundaries even for partial routes.
    counts = {}
    if expected_counts is not None:
        ticks = [row for row in timings if row['channel'] == 'tick' and row['phase'] == '2']
        if not ticks:
            raise ValueError('Missing driving ticks in Host replay')
        first, last = int(ticks[0]['start_ns']), int(ticks[-1]['end_ns'])
    last_end = {}
    count = 0
    for count, (row, a, b) in enumerate(timed_stages(stages, windows), 1):
        name = row['stage']
        if expected_counts is not None and a < last and b > first:
            counts[name] = counts.get(name, 0) + 1
        if render_spans is not None and name in ('render', 'cell', 'ui_render'):
            render_spans.append((name, a, b))
        if bakes is not None and name == 'bake':
            bakes.append((a, b, row))
        if name not in _COST_STAGES or not costs:
            continue
        if a < last_end.get(name, a):
            raise ValueError(f'Overlapping or unordered {name} calls in Host replay')
        last_end[name] = b
        for window, overlap in _overlaps(costs, a, b):
            cpu = int(row.get('cpu_ns', -1))
            _add_cost(window['inclusive'], name, a, b, overlap, cpu)
            if name == 'bake':
                _add_cost(window['bake_flags'], _bake_flag(row), a, b, overlap, cpu)
    if expected_counts is not None and counts != expected_counts:
        raise ValueError('Stage counts by kind differ from the original capture')
    for window, peak in zip(windows, costs):
        # Never add nested stages to their parents.
        for group in (peak['inclusive'], peak['bake_flags']):
            for cost in group.values():
                cost['cpu_min_ns'] = _stage_cpu_min(window, next_start, cost.pop('intervals'))
                if cost['cpu_min_ns'] > cost['cpu_max_ns']:
                    # Conflicting estimates. Keep the wall limit only.
                    cost.update(cpu_min_ns=0, cpu_max_ns=cost['overlap_ns'], clock_conflict=True)
    return count, costs
