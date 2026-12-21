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
    return bounds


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


def estimate(log, timings, spans, peaks):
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
    for row in timings:
        if row['phase'] == '2':
            if row['channel'] == 'game':
                games.append((int(row['start_ns']), int(row['end_ns'])))
            elif row['channel'] == 'game_interval':
                cycles.append((int(row['start_ns']), int(row['end_ns'])))
            elif row['channel'] == 'swap':
                swaps.append(int(row['end_ns']))
    # summarize() has verified consecutive swaps and non-overlapping games.
    # A missing game between two intact swaps would still corrupt the offset.
    if not games or len(swaps) < 2 or len(games) != len(cycles) or any(
            not start <= a < b == end or (i and start != games[i - 1][1])
            for i, ((a, b), (start, end)) in enumerate(zip(games, cycles))):
        return unavailable('incomplete_clocks')
    bounds = _publications(games, spans)
    if not bounds:
        return unavailable('incomplete_render_stages')
    k, upper = _offset(bounds, swaps)
    if k < upper:
        return unavailable('ambiguous_order')
    if k > upper or not 0 <= k <= 2 or not 0 <= len(games) + k - len(swaps) <= 2:
        return unavailable('inconsistent_order')

    def publication(j):
        a, b = bounds[j - k]
        return (max(a, swaps[j - 2]) if j >= 2 else a), min(b, swaps[j])

    intervals = []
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
        intervals.append(dict(start_ns=start, end_ns=end, game_start_ns=games[i][0],
                              previous_game_start_ns=games[i - 1][0],
                              publication_ns=[lo, hi], publication_gap_ns=[gap_min, gap_max],
                              publication_to_swap_ns=[end - hi, end - lo],
                              delay_change_ns=[elapsed - gap_max, elapsed - gap_min]))
    if not intervals:
        return unavailable('no_complete_pair')
    return dict(status='inferred', swap_index_offset=k, intervals=intervals,
                note='Assumes uninterrupted FIFO, one swap per game render, one ready slot. '
                     'Only complete pairs are listed. Ranges are [min, max]. Swap interval equals '
                     'publication gap plus the signed change in publication-to-swap delay. '
                     'Both terms can include waits. Neither measures CPU or GPU cost alone.')
