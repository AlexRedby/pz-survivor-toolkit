"""Bound render handoffs in recorded B42.23.0 menu Host drives, without new in-game probes."""
from bisect import bisect_left, bisect_right
import re


def _publications(games, spans):
    """Bracket the push inside EndFrameUI, after the cell and optional UI pass."""
    starts = [a for a, _ in games]
    passes = [{} for _ in games]
    for name, a, b in spans:
        if b <= starts[0] or a >= games[-1][1]:
            continue
        i = bisect_right(starts, a) - 1
        if i < 0 or not a < b <= games[i][1] or name in passes[i]:
            return None
        passes[i][name] = (a, b)

    bounds = []
    for frame in passes:
        if 'cell' not in frame or 'render' not in frame:
            return None
        start, end = frame['render']
        cell, done = frame['cell']
        ui, earliest = frame.get('ui_render', (done, done))
        if not start <= cell < done <= ui <= earliest <= end:
            return None
        bounds.append((earliest, end))
    return bounds, [frame['cell'] for frame in passes]


def _offset(bounds, swaps):
    # One state may be in postRender and one waiting. For game i and swap
    # j=i+k we need S[j-2] <= publication[i] <= S[j]. A swap strictly before
    # the earliest bound must precede j. A swap after the latest cannot be
    # j-2 or earlier. Don't assume unrecorded clocks at either phase edge.
    lower, upper = -len(bounds), len(swaps)
    for i, (a, b) in enumerate(bounds):
        first = bisect_left(swaps, a)
        after = bisect_right(swaps, b)
        if first:
            lower = max(lower, first - i)
        if after < len(swaps):
            upper = min(upper, after + 1 - i)
    return lower, upper


# HostDriveStages records the 15 known bits and sets Long.MIN_VALUE for any others.
_UNKNOWN = -(1 << 63)


def _group_flag(flags):
    if flags & 512:  # DIRTY_CREATE stays identifiable alongside unknown bits.
        return 'create'
    if flags < 0:
        return 'unknown'
    if flags == 32:
        return 'lighting_only'
    if flags == 1024:
        return 'redraw_only'
    return 'other'


def _sum_cpu(*values):
    return None if any(v is None or v < 0 for v in values) else sum(values)


def missing_level_observations(log, bakes):
    # A drive without dirty levels still needs evidence that the hook ran.
    return bakes == [] and not re.search(r'\[HOST_DRIVE\] STAGES .*?\bcleanVisits=[1-9]\d*\b', log)


def stage_cpu_bounds(covered, possible, producer, minimum=0):
    """Deduct the producer's off-CPU allowance once across all disjoint spans."""
    low = max(minimum, covered - producer['off_cpu'][1])
    high = min(possible, producer['cpu'][1])
    return [low, high] if low <= high else None


def _level_bounds(calls, labels, cell, swap_start, producer):
    """Bound CPU inside the level bodies of this swap, excluding gaps between calls."""
    covered = dict.fromkeys(labels, 0)
    minimum = dict.fromkeys(labels, 0)
    maximum = dict.fromkeys(labels, 0)
    earliest = cell[0]
    for i, (a, b, cpu, label) in enumerate(calls):
        # Both CPU reads surround the wall stamps and lie between neighboring
        # bodies (or cell boundaries). Subtract everything that could have
        # happened outside the overlap. Cell ends before scene publication.
        following = calls[i + 1][0] if i + 1 < len(calls) else cell[1]
        inside = max(0, b - max(a, swap_start))
        outside = following - earliest - inside
        covered[label] += inside
        minimum[label] += max(0, cpu - outside)
        maximum[label] += min(inside, cpu)
        # Disjoint CPU intervals cannot both spend the same gap.
        earliest = max(b, earliest + cpu)
        if earliest > following:
            return None

    for totals in (covered, minimum, maximum):
        totals['all'] = sum(totals.values())
    bounds = {k: stage_cpu_bounds(covered[k], maximum[k], producer, minimum[k]) for k in covered}
    return bounds if None not in bounds.values() else None


def _frame_bakes(game, cell, bakes, swap_start, producer, cell_cpu):
    """Count complete level groups from one frame, even when it started before this swap."""
    if bakes is None:
        return dict(status='unavailable', reason='missing_level_columns')
    start, end = game
    first = bisect_left(bakes, start, key=lambda row: row[0])
    stop = bisect_left(bakes, end, key=lambda row: row[0])
    invalid = dict(status='unavailable', reason='incomplete_bake_groups')
    if first and bakes[first - 1][1] > start:
        return invalid

    counts = dict(create=0, lighting_only=0, redraw_only=0, other=0, unknown=0)
    cpu_by_flag = dict.fromkeys(counts, 0)
    calls, group = [], []
    seen = set()
    pending = None
    flags = 0
    last = cell[0]
    for a, b, row in bakes[first:stop]:
        if not last <= a < b <= cell[1]:
            return invalid
        last = b
        try:
            x, y, z, low, high = (int(row[k]) for k in (
                'chunk_x', 'chunk_y', 'level', 'fbo_bottom', 'fbo_top'))
            mask = int(row.get('dirty_mask') or 0)
            if not (0 < mask < 1 << 15 or 0 <= mask - _UNKNOWN < 1 << 15):
                mask = _UNKNOWN
            elapsed = int(row.get('cpu_ns', -1))
        except (KeyError, TypeError, ValueError):
            return invalid
        # B42.23 FBORenderLevels partitions Z into pairs, clipped to the chunk.
        if not -32 <= low <= z <= high <= 31 or low // 2 != high // 2:
            return invalid
        key = (x, y, low // 2)
        if z == low:
            if pending is not None or key in seen:
                return invalid
            seen.add(key)
        elif pending != (key, z):
            return invalid
        flags |= mask
        group.append((a, b, elapsed))
        if z != high:
            pending = (key, high)
            continue
        pending = None
        label = _group_flag(flags)
        counts[label] += 1
        # A layer before the swap still contributes flags to its shared buffer.
        for begin, finish, cpu in group:
            cpu_by_flag[label] = _sum_cpu(cpu_by_flag[label], cpu)
            calls.append((begin, finish, cpu, label))
        group.clear()
        flags = 0
    if pending is not None:
        return invalid
    total = _sum_cpu(*cpu_by_flag.values())
    result = dict(status='complete', levels=stop - first, groups=len(seen), by_flag=counts,
                  cpu_ns=total, cpu_by_flag_ns=cpu_by_flag)
    if producer is not None and total is not None and cell_cpu is not None and total <= cell_cpu:
        bounds = _level_bounds(calls, counts, cell, swap_start, producer)
        if bounds is not None:
            result['in_swap_cpu_ns'] = bounds
    return result


def _producer_bounds(previous, game, next_start, swap_start, publication):
    """Bound CPU only where the submitted step overlaps this swap before publication."""
    if next_start is None:
        return None
    start, end = int(game['start_ns']), int(game['end_ns'])
    prior_end = int(previous['end_ns'])
    prior = int(previous.get('cpu_end_ns', -1))
    before, after = int(game.get('cpu_start_ns', -1)), int(game.get('cpu_end_ns', -1))
    if not (prior_end <= start < end <= next_start and 0 <= prior <= before <= after):
        return None

    # Both CPU reads follow their wall stamps. The previous exit read precedes
    # this step and the current exit read follows it, enclosing all CPU inside.
    # Conversely both current reads lie between this start and the next start.
    # The unspent portion of that larger interval bounds time off CPU here.
    cpu_cap = after - prior
    off_cap = next_start - start - (after - before)
    # Entry CPU is read before the cell pass, hence before even the earliest handoff.
    if (before - prior > publication[0] - prior_end
            or cpu_cap > next_start - prior_end or off_cap < 0):
        return None

    left = max(swap_start, start)
    low, high = (max(0, t - left) for t in publication)
    return dict(wall=[low, high], cpu=[max(0, low - off_cap), min(high, cpu_cap)],
                off_cpu=[max(0, low - cpu_cap), min(high, off_cap)])


def estimate(log, timings, spans, peaks, *, bakes=None, cell_cpu=None):
    """Use only the validated timing stream. Leave measured peaks and costs untouched."""
    def unavailable(reason):
        return dict(status='unavailable', reason=reason, intervals=[])

    if not peaks:
        return unavailable('no_sustained_peak')
    versions = set(re.findall(r'^LOG\s*:\s*General\s+f:0> version=(\S+ \S+)', log, re.M))
    if versions != {'42.23.0 bda9fe80f6'}:
        return unavailable('unverified_build')
    if (re.findall(r'\[HOST_DRIVE\] CSV side=client .*? overflow=(\w+)', log) != ['false']
            or re.findall(r'\[HOST_DRIVE\] STAGES rows=\d+ .*?dropped=(\d+)', log) != ['0']):
        return unavailable('incomplete_recording')
    games, cycles, swaps = [], [], []
    frame_rows, after_drive = [], None
    for row in timings:
        if row['phase'] == '2':
            if row['channel'] == 'game':
                games.append((int(row['start_ns']), int(row['end_ns'])))
                frame_rows.append(row)
            elif row['channel'] == 'game_interval':
                cycles.append((int(row['start_ns']), int(row['end_ns'])))
            elif row['channel'] == 'swap':
                swaps.append(int(row['end_ns']))
        elif games and after_drive is None and row['channel'] == 'game':
            # The first braking step can bound the final driving CPU read.
            after_drive = int(row['start_ns'])
    # summarize() has verified consecutive swaps and non-overlapping games.
    # A missing game between two intact swaps would still corrupt the offset.
    if not games or len(swaps) < 2 or len(games) != len(cycles) or any(
            not start <= a < b == end or (i and start != games[i - 1][1])
            for i, ((a, b), (start, end)) in enumerate(zip(games, cycles))):
        return unavailable('incomplete_clocks')
    frames = _publications(games, spans)
    if not frames:
        return unavailable('incomplete_render_stages')
    bounds, cells = frames
    k, upper = _offset(bounds, swaps)
    if k < upper:
        return unavailable('ambiguous_order')
    if k > upper or not 0 <= k <= 2 or not 0 <= len(games) + k - len(swaps) <= 2:
        return unavailable('inconsistent_order')

    def publication(j):
        a, b = bounds[j - k]
        return (max(a, swaps[j - 2]) if j >= 2 else a), min(b, swaps[j])

    intervals = []
    observed = bakes is not None and not missing_level_observations(log, bakes)
    for peak in peaks:
        start, end = peak['start_ns'], peak['end_ns']
        j = bisect_left(swaps, end)
        i = j - k
        if not (1 <= j < len(swaps) and swaps[j - 1] == start and swaps[j] == end
                and 1 <= i < len(bounds)):
            continue
        prev_lo, prev_hi = publication(j - 1)
        lo, hi = publication(j)
        gap_min, gap_max = lo - prev_hi, hi - prev_lo
        elapsed = end - start
        # A queued scene can already be ready at the previous swap. Split just
        # this interval, pairing the earliest publication with the longest tail.
        before = [max(0, lo - start), max(0, hi - start)]
        after = [elapsed - before[1], elapsed - before[0]]
        intervals.append(dict(start_ns=start, end_ns=end, game_start_ns=games[i][0],
                              previous_game_start_ns=games[i - 1][0],
                              publication_ns=[lo, hi], publication_gap_ns=[gap_min, gap_max],
                              publication_to_swap_ns=[end - hi, end - lo],
                              swap_before_publication_ns=before, swap_after_publication_ns=after,
                              delay_change_ns=[elapsed - gap_max, elapsed - gap_min]))
        next_start = games[i + 1][0] if i + 1 < len(games) else after_drive
        producer = _producer_bounds(frame_rows[i - 1], frame_rows[i], next_start, start, (lo, hi))
        step = intervals[-1]
        step['producer_before_publication_ns'] = producer
        # Inclusive of the level calls, even if they precede the swap interval.
        value = cell_cpu.get(cells[i], -1) if cell_cpu is not None else -1
        if cell_cpu is not None:
            step['frame_cell_cpu_ns'] = value if value >= 0 else None
        budget = None
        if observed and producer is not None and value >= 0:
            # Cell CPU reads lie inside the game CPU reads and enclose the cell
            # body. Its time off CPU cannot exceed that of the enclosing step.
            row = frame_rows[i]
            game_cpu = int(row['cpu_end_ns']) - int(row['cpu_start_ns'])
            off_cap = next_start - games[i][0] - game_cpu
            if cells[i][1] - cells[i][0] - off_cap <= value <= game_cpu:
                budget = value
        step['frame_bakes'] = _frame_bakes(games[i], cells[i], bakes, start, producer, budget)
    if not intervals:
        return unavailable('no_complete_pair')
    return dict(status='inferred', swap_index_offset=k, intervals=intervals,
                note='Assumes uninterrupted FIFO, one swap per game render, one ready slot. '
                     'Only complete pairs are listed. Ranges are [min, max]. Swap interval equals '
                     'publication gap plus the signed change in publication-to-swap delay. '
                     'swap_before_publication_ns and swap_after_publication_ns split only this '
                     'interval at the inferred scene handoff. Pair the minimum of one with the '
                     'maximum of the other. Both can include waits and other work. Neither '
                     'measures CPU or GPU cost alone. '
                     'producer_before_publication_ns intersects the first part with the submitted '
                     'game step. Wall, game-thread CPU and time off CPU have separate bounds '
                     'at clock resolution. Do not add their extrema or infer a wait cause. '
                     'Missing or inconsistent neighboring clocks give null. '
                     'Frame bakes cover the submitted game render. Groups count complete sets '
                     'of levels sharing chunk bounds. CPU time covers the level calls only. '
                     'When available, in_swap_cpu_ns bounds the part inside this swap. '
                     'The total (all) and flag ranges are independent. Estimates depend on '
                     'counter resolution and include probes running inside the calls.')
