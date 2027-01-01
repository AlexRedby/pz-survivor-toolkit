#!/usr/bin/env python3
"""Inspect one menu Host drive or align two drives without launching the game or modifying reports."""
import argparse
from bisect import bisect_left
import csv
import json
from dataclasses import dataclass
from pathlib import Path
import re
from statistics import median

from queue_checks.adapters import host_driving, host_handoff, host_motion as motion, host_pacing

MAX_MEAN_DELTA_KMH = 5


@dataclass
class Capture:
    identity: tuple
    sectors: list
    source: str


def _timings(root):
    with (root / 'client1/host-drive-client.csv').open(newline='') as stream:
        return list(csv.DictReader(stream))


def _reconstruct(root, evidence, rows=None, *, log=None):
    """Check original report clocks and timings before using raw data, including older drives."""
    if log is None:
        log = (root / 'client1-launch.log').read_text(errors='replace')
    starts = re.findall(r'\[HOST_DRIVE\] BEGIN side=client vehicle=(-?\d+) driver=(-?\d+) x=\S+ y=(\S+)', log)
    if len(starts) != 1:
        raise ValueError('Missing unique client route start')
    vehicle, driver, y = starts[0]
    saved = evidence['motion']
    if (saved['vehicle_ids'] != [vehicle] or saved['driver_ids'] != [driver]
            or abs(float(y) - evidence['start']['y']) > .1):
        raise ValueError('Different starting vehicle, driver or position')
    recorded = evidence['timing']['client']
    if [list(a) for a in motion.clock_anchors(log, 'client')] != recorded['clock_anchors']:
        raise ValueError('Client log clocks differ from the original capture')
    if rows is None:
        rows = _timings(root)
    started, ended = motion.phase_bounds(log, rows)
    # The fixture records a single tick pose in the enclosing frameStep.
    # A swap distribution alone cannot identify the original speed samples.
    ticks, games = ([r for r in rows if r['phase'] == '2' and r['channel'] == channel]
                    for channel in ('tick', 'game'))
    if len(ticks) != len(games) or any(
            not int(g['start_ns']) <= int(t['end_ns']) <= int(g['end_ns'])
            or any(t[k] != g[k] for k in ('x', 'y', 'speed_kmh')) for t, g in zip(ticks, games)):
        raise ValueError('Driving ticks differ from their client frame samples')
    durations = [int(r['end_ns']) - int(r['start_ns']) for r in rows
                 if r['channel'] == 'swap' and r['phase'] == '2']
    if motion.describe_swaps(durations[1:]) != recorded['swap_pacing']['driving']:
        raise ValueError('Swap measurements differ from the original capture')
    path = root / 'client1/Logs/PZToolkitVehicleTrace/client/vehicle-sync.log'
    trace = path.read_text(errors='replace')
    session = re.findall(r'\[VEHICLE_SYNC\] t=(\d+) event=session state=(active|off)', trace)
    if ([s[1] for s in session] != ['active', 'off']
            or not int(session[0][0]) <= started < ended <= int(session[1][0])):
        raise ValueError('Vehicle trace does not span the original drive')
    result = motion.windows(rows, trace, vehicle, driver, float(y), started_ms=started)
    if 'windows' in saved:
        original = saved['windows']
        if len(original) != len(result['windows']) or any(
                any(after.get(key) != value for key, value in before.items())
                for before, after in zip(original, result['windows'])):
            raise ValueError('Road measurements differ from the original capture')
    return result


def _verified(root):
    r = json.loads((root / 'report.json').read_text())
    sel, data = r['selection'], r['functional']
    if (sel['cases'] != ['driving-muldraugh'] or not sel['options'].get('world_template')
            or r['status'] == 'failed' or r['execution']['status'] != 'completed'
            or data['status'] != 'captured' or data.get('issues') or r['runtime']['status'] != 'clean'
            or r['provenance']['verified'] is not True or r.get('execution_issues')):
        raise ValueError('Require clean verified captures restored from a saved Host start')
    e = data['evidence']
    traffic = motion.traffic(sel['options'])
    if (e.get('traffic', 'native') != traffic or not e['start'].get('token')
            or not r['window_size']['observed'].get('client1')):
        raise ValueError('Incomplete route identity or viewport')
    identity = (e['start'], traffic, e['motion']['zoom'], r['window_size']['observed'],
                r['window_size'].get('geometry'), sel['mods'], sel['options'].get('animal_encounters', False))
    if e['motion'].get('sustained_kmh', motion.FAST_KMH) != motion.FAST_KMH:
        raise ValueError('Different sustained speed threshold')
    return identity, e


def capture(root):
    identity, e = _verified(root)
    sectors = e['motion'].get('sectors')
    if sectors is None:
        return Capture(identity, _reconstruct(root, e)['sectors'],
                       'exploratory reconstruction from original logs and CSV')
    return Capture(identity, sectors, 'reported')


def _step_medians(rows, sectors):
    """Use ordered, non-overlapping games and sections already checked by the replay."""
    samples = [[] for _ in sectors]
    i = 0
    for row in rows:
        if row['channel'] != 'game' or row['phase'] != '2':
            continue
        a, b = int(row['start_ns']), int(row['end_ns'])
        while i < len(sectors) and sectors[i]['end_ns'] <= a:
            i += 1
        if i == len(sectors):
            break
        if a < sectors[i]['start_ns'] or b > sectors[i]['end_ns']:
            continue  # Never spread a boundary step's CPU time across sections.
        before, after = int(row['cpu_start_ns']), int(row['cpu_end_ns'])
        cpu = after - before if 0 <= before <= after else None
        samples[i].append((b - a, cpu))

    def ms(values):
        return median(values) / 1e6 if values else None

    result = []
    for sector, steps in zip(sectors, samples):
        known = [(wall, cpu) for wall, cpu in steps if cpu is not None]
        result.append(dict(from_tiles=sector['from_tiles'], through_tiles=sector['through_tiles'],
                           steady=sector['steady'], steps=len(steps), cpu_samples=len(known),
                           wall_ms=ms([wall for wall, _ in steps]),
                           cpu_ms=ms([cpu for _, cpu in known]),
                           non_cpu_ms=ms([max(0, wall - cpu) for wall, cpu in known])))
    return dict(sectors=result,
                note='Medians of whole game steps only. CPU and non-CPU use steps with valid '
                     'thread counters. Non-CPU is max(0, wall minus CPU) per step and can '
                     'include waits or preemption. Medians do not add. No change to motion selection.')


def _submitted_work(handoff, log, rows, stages, client):
    """Attach whole-step counters only after checking the recorder and both stored peaks."""
    if handoff['status'] != 'inferred':
        return
    expected = client.get('peak_frame_cpu')
    counts = client.get('driving_stages')
    required = {'chunk', 'zombie_packet'}
    if not (isinstance(expected, dict) and required <= expected.keys()
            and isinstance(counts, dict) and all(counts.get(k) for k in required)):
        handoff['burst_status'] = 'missing_burst_evidence'
        return
    receipts = re.findall(r'\[HOST_DRIVE\] STAGES rows=(\d+) .*?dropped=(\d+)', log)
    if receipts != [(str(client['stage_rows']), '0')]:
        handoff['burst_status'] = 'incomplete_recording'
        return
    try:
        submitted = host_driving.submitted_bursts(
            rows, stages, (item['game_start_ns'] for item in handoff['intervals']), expected)
    except (KeyError, TypeError, ValueError):
        handoff['burst_status'] = 'inconsistent_burst_evidence'
        return
    handoff['burst_status'] = 'complete'
    handoff['burst_note'] = ('Whole submitted game steps, including work before the swap interval. '
                             'Fresh, reuse and other packet CPU partition packet CPU. '
                             'Fresh bytes measure allocations during creation. '
                             'Cell CPU includes level work.')
    for item in handoff['intervals']:
        item['frame_bursts'] = submitted[item['game_start_ns']]


def _step_timing(step, games, next_start):
    """Use the immediate predecessor, even if it was outside the selected road or band."""
    start = step.get('game_start_ns')
    game = games.get(start)
    previous = games.get(step.get('previous_game_start_ns'))
    if game is None or previous is None:
        return None
    end, prior_end = int(game['end_ns']), int(previous['end_ns'])
    before, after = int(game.get('cpu_start_ns', -1)), int(game.get('cpu_end_ns', -1))
    cpu = after - before
    cell = step['frame_cell_cpu_ns']
    # The thread CPU read follows its wall timestamp. Even a valid delta can exceed
    # elapsed by a few microseconds. The next frameStep bounds the final read.
    if (prior_end > start or before < 0 or int(previous.get('cpu_end_ns', -1)) > before
            or not cell <= cpu <= next_start.get(start, end) - start):
        return None
    swap = step['end_ns'] - step['start_ns']
    # S[i] - S[i-1] = E[i] - E[i-1] + change in (S - E). E is frameStep exit,
    # not publication. The separately inferred publication bounds can differ.
    low, high = step['delay_change_ns']
    pre_min, pre_max = step['swap_before_publication_ns']
    post_min, post_max = step['swap_after_publication_ns']
    return dict(swap=swap, game_cpu=cpu, cell_cpu_excluding_levels=cell - step['frame_bakes']['cpu_ns'],
                game_cpu_outside_cell=cpu - cell, game_wall_minus_cpu=end - start - cpu,
                between_steps=start - prior_end, swap_offset_change=swap - (end - prior_end),
                publication_to_swap_change_min=low, publication_to_swap_change_max=high,
                swap_before_publication_min=pre_min, swap_before_publication_max=pre_max,
                swap_after_publication_min=post_min, swap_after_publication_max=post_max)


def _level_means(samples):
    """Weights standardize the reference steps, including steps with no level calls."""
    weight = sum(w for _, w in samples)
    levels = sum(r['levels'] * w for r, w in samples)
    cpu = sum(r['cpu_ns'] * w for r, w in samples)
    by_flag = {flag: sum(r['cpu_by_flag_ns'][flag] * w for r, w in samples) / weight / 1e6
               for flag in samples[0][0]['cpu_by_flag_ns']}
    in_swap = None
    if all(r.get('in_swap_cpu_ns') is not None for r, _ in samples):
        in_swap = {k: [sum(r['in_swap_cpu_ns'][k][i] * w for r, w in samples) / weight / 1e6
                       for i in (0, 1)] for k in samples[0][0]['in_swap_cpu_ns']}
    # Never average a smaller cohort just because a game clock was unavailable.
    timing = None
    if all(r['timing_ns'] is not None for r, _ in samples):
        timing = {k: sum(r['timing_ns'][k] * w for r, w in samples) / weight / 1e6
                  for k in samples[0][0]['timing_ns']}
        timing['max_cpu_overrun'] = max(0, -min(r['timing_ns']['game_wall_minus_cpu']
                                               for r, _ in samples)) / 1e6
    return dict(steps=len(samples), timing_ms=timing, levels_per_step=levels / weight,
                cpu_ms_per_step=cpu / weight / 1e6, in_swap_cpu_ms_per_step=in_swap,
                cpu_us_per_level=cpu / levels / 1e3 if levels else None, cpu_ms_per_step_by_flag=by_flag)


def _matched_bands(intervals, windows, samples, means):
    """Use all sustained steps and the same sector weights for each independent measurement."""
    sectors = {}
    for step, window, sample in zip(intervals, windows, samples, strict=True):
        duration = step['end_ns'] - step['start_ns']
        band = 2 if duration > motion.LONG_NS else 1 if duration > 33_000_000 else 0
        sectors.setdefault(window['from_tiles'], ([], [], []))[band].append(sample)

    def compare_band(index):
        slow, reference = [], []
        total = sum(len(groups[index]) for groups in sectors.values())
        for groups in sectors.values():
            base, delayed = groups[0], groups[index]
            if base and delayed:
                slow.extend((item, 1) for item in delayed)
                reference.extend((item, len(delayed) / len(base)) for item in base)
        return dict(steps=total, matched=means(slow) if slow else None,
                    matched_reference=means(reference) if slow else None)

    base = [(item, 1) for groups in sectors.values() for item in groups[0]]
    return dict(status='inferred', up_to_33_ms=means(base) if base else None,
                over_33_to_50_ms=compare_band(1), over_50_ms=compare_band(2),
                note='Complete sustained swaps. Each whole submitted step belongs to the sector '
                     'at the swap midpoint. Matched comparisons use only sectors containing both '
                     'bands and weight steps up to 33 ms to the delayed sector mix. Step counts '
                     'are unweighted. ')


def _producer_means(samples):
    # Missing clocks must not silently change the matched reference mix.
    timing = None
    if all(r is not None for r, _ in samples):
        weight = sum(w for _, w in samples)
        timing = {k: [sum(r[k][i] * w for r, w in samples) / weight / 1e6 for i in (0, 1)]
                  for k in ('wall', 'cpu', 'off_cpu')}
    return dict(steps=len(samples), timing_ms=timing)


def _long_swap(step, window, stages):
    """Retain the whole tail, including delays outside matched sectors or the peak list."""
    start, end = window['start_ns'], window['end_ns']
    bounds = step['producer_before_publication_ns'] if step is not None else None
    if step is None:
        majority = 'missing_handoff'
    elif bounds is None:
        majority = 'missing_clocks'
    elif 2 * bounds['wall'][1] <= end - start:
        majority = 'short_overlap'
    elif 2 * bounds['wall'][0] <= end - start:
        majority = 'uncertain'
    elif bounds['cpu'][0] > bounds['off_cpu'][1]:
        majority = 'cpu'
    elif bounds['off_cpu'][0] > bounds['cpu'][1]:
        majority = 'off_cpu'
    else:
        majority = 'uncertain'

    def stage_cpu(name):
        spans = stages.get(name)
        if bounds is None or not spans:
            return None
        left = max(start, step['game_start_ns'])
        early, late = (left + duration for duration in bounds['wall'])
        # Same-kind calls are ordered and disjoint, so only one can straddle left.
        first = max(0, bisect_left(spans, (left,)) - 1)
        covered = possible = 0
        for i in range(first, len(spans)):
            a, b, cpu = spans[i]
            if a >= late:
                break
            overlap = min(b, late) - max(a, left)
            if overlap <= 0:
                continue
            if cpu < 0:
                return None
            covered += max(0, min(b, early) - max(a, left))
            possible += min(cpu, overlap)
        return host_handoff.stage_cpu_bounds(covered, possible, bounds)

    return dict(start_ns=start, end_ns=end, from_tiles=window['from_tiles'], majority=majority,
                producer_ns=bounds, chunk_cpu_ns=stage_cpu('chunk'), cell_cpu_ns=stage_cpu('cell'),
                level_cpu_ns=step.get('frame_bakes', {}).get('in_swap_cpu_ns') if step else None)


def _sustained_producer(handoff, windows, stages=None):
    intervals = handoff['intervals']
    # FIFO can leave a phase-edge swap unpaired. Keep its place in the tail
    # without using a partial sample for the matched band averages.
    paired = {(s['start_ns'], s['end_ns']): s for s in intervals}
    long_swaps = []
    for window in windows:
        start, end = window['start_ns'], window['end_ns']
        if end - start > motion.LONG_NS:
            long_swaps.append(_long_swap(paired.get((start, end)), window, stages or {}))
    if len(intervals) != len(windows):
        return dict(status='unavailable', reason='incomplete_sustained_handoff', long_swaps=long_swaps)
    samples = [step['producer_before_publication_ns'] for step in intervals]
    result = _matched_bands(intervals, windows, samples, _producer_means)
    result['long_swaps'] = long_swaps
    result['note'] += ('timing_ms averages [min, max] for the part of this swap inside the submitted '
                       'step before publication. Missing clocks on any step give null. Game CPU '
                       'and time off CPU have independent bounds. Neither measures renderer idle time. '
                       'long_swaps covers every sustained swap over 50 ms. CPU or off-CPU majority '
                       'requires this part to span over half the swap and the indicated time to '
                       'dominate that part for all allowed clock values. Stage CPU ranges in ns '
                       'cover only this part and depend on clock resolution. level_cpu_ns is '
                       'included in cell_cpu_ns. Its all and per-flag ranges are independent. '
                       'Null means missing or conflicting evidence.')
    return result


def _sustained_levels(handoff, windows, rows=()):
    """Compare whole submitted steps at the same route mix. Never select by peak rank."""
    if handoff['status'] != 'inferred':
        return dict(status='unavailable', reason=handoff['reason'])
    intervals = handoff['intervals']
    if len(intervals) != len(windows):
        return dict(status='unavailable', reason='incomplete_sustained_handoff')

    # The handoff selects phase 2. A later phase may still bound its final CPU read.
    games = {int(r['start_ns']): r for r in rows if r['channel'] == 'game'}
    next_start = dict(zip(games, list(games)[1:]))
    samples = []
    for step in intervals:
        levels = step['frame_bakes']
        if levels['status'] != 'complete':
            return dict(status='unavailable', reason=levels['reason'])
        cell_cpu = step.get('frame_cell_cpu_ns')
        if levels['cpu_ns'] is None or cell_cpu is None or levels['cpu_ns'] > cell_cpu:
            return dict(status='unavailable', reason='inconsistent_or_missing_level_cpu')
        samples.append(dict(levels, timing_ns=_step_timing(step, games, next_start)))
    result = _matched_bands(intervals, windows, samples, _level_means)
    result['note'] += ('CPU per level pools all calls. Flags apply to complete '
                       'level groups. cpu_ms_per_step includes work before the swap. '
                       'in_swap_cpu_ms_per_step averages [min, max] for the part inside the swap '
                       'over the same steps at recorded clock resolution. Missing bounds give null. '
                       'Do not sum flag bounds or interpret CPU time as removable swap delay. '
                       'Timings include enabled probes. '
                       'timing_ms reports means for the same steps, or null for unusable clocks. '
                       'CPU reads follow wall timestamps. Keep the signed residual and report '
                       'the largest clock excess separately as max_cpu_overrun. '
                       'swap = game_cpu + game_wall_minus_cpu + between_steps + swap_offset_change. '
                       'swap_offset_change compares swap completion minus frameStep exit on '
                       'successive steps. Publication bounds use the earlier scene handoff. '
                       'swap_before_publication_min + swap_after_publication_max = swap, and '
                       'vice versa. The split locates the handoff within this interval. It does '
                       'not measure renderer idle time or the cost of drawing the scene. '
                       'Cell and level CPU are already included in game CPU.')
    return result


def _replay_handoff(log, rows, spans, peaks, sustained, bakes, cells, *, producer_stages=None):
    handoff = host_handoff.estimate(log, rows, spans, sustained, bakes=bakes, cell_cpu=cells)
    levels = _sustained_levels(handoff, sustained, rows)
    if handoff['status'] == 'inferred':
        handoff['sustained_producer'] = _sustained_producer(handoff, sustained, producer_stages)
        if host_handoff.missing_level_observations(log, bakes):
            levels = dict(status='unavailable', reason='missing_level_observations')
        # Keep the peak-only API, including its original ordering and completeness rules.
        by_end = {item['end_ns']: item for item in handoff['intervals']}
        handoff['intervals'] = [by_end[p['end_ns']] for p in peaks if p['end_ns'] in by_end]
        if not handoff['intervals']:
            handoff = dict(status='unavailable', reason='no_complete_pair', intervals=[])
    return handoff, levels


def diagnose(root):
    """Replay the actual intervals. A legacy top ten alone cannot recover the sustained peaks."""
    _, evidence = _verified(root)
    rows = _timings(root)
    log = (root / 'client1-launch.log').read_text(errors='replace')
    replayed = _reconstruct(root, evidence, rows, log=log)
    sectors = replayed['sectors']
    saved = evidence['motion'].get('sectors')
    if saved is not None and saved != sectors:
        raise ValueError('Sustained sectors differ from the original capture')
    dip = replayed['slowdown']
    if 'slowdown' in evidence['motion']:
        prior = evidence['motion']['slowdown']
        # Older archives can omit the collision signal.
        expected = dip.copy() if dip else None
        if expected and isinstance(prior, dict) and 'first_local_collide' not in prior:
            expected.pop('first_local_collide', None)
        if prior != expected:
            raise ValueError('Speed drop differs from the original capture')
    client = evidence['timing']['client']
    pacing = host_pacing.summarize(rows, sectors, include_sustained_windows=True)
    windows = pacing['slowest_sustained']
    spans, bursts, cells = [], [], {}

    def observe(stream):
        for row in stream:
            if row['stage'] in host_driving.BURST_STAGES:
                bursts.append(row)
            elif row['stage'] == 'cell':
                cells[int(row['start_ns']), int(row['end_ns'])] = int(row.get('cpu_ns') or -1)
            yield row

    with (root / 'client1/host-stages-client.csv').open(newline='') as stream:
        stages = csv.DictReader(stream)
        geometry = {'chunk_x', 'chunk_y', 'level', 'fbo_bottom', 'fbo_top'}
        bakes = [] if geometry.issubset(stages.fieldnames or ()) else None
        count, costs = host_pacing.replay_stage_costs(
            observe(stages), windows, rows, client.get('driving_stages'), render_spans=spans, bakes=bakes)
    if count != client['stage_rows']:
        raise ValueError('Stage count differs from the original capture')
    original = client['swap_pacing']
    if 'slowest_sustained' in original and windows != original['slowest_sustained']:
        raise ValueError('Sustained peaks differ from the original capture')
    # Only use hooks observed in the original drive. replay_stage_costs checked
    # their counts and rejected overlapping or unordered same-kind calls.
    counts = client.get('driving_stages') or {}
    producer_stages = {}
    if counts.get('cell'):
        producer_stages['cell'] = [(*span, cpu) for span, cpu in cells.items()]
    if counts.get('chunk'):
        producer_stages['chunk'] = [(int(r['start_ns']), int(r['end_ns']), int(r.get('cpu_ns') or -1))
                                    for r in bursts if r['stage'] == 'chunk']
    handoff, levels = _replay_handoff(log, rows, spans, windows, pacing['sustained_windows'], bakes, cells,
                                      producer_stages=producer_stages)
    _submitted_work(handoff, log, rows, bursts, client)
    return dict(source='exploratory reconstruction' if saved is None else 'replayed from recorded sectors',
                sustained_kmh=motion.FAST_KMH, threshold_ms=motion.LONG_NS / 1e6, slowdown=dip,
                sustained=pacing['sustained'], sustained_coverage=pacing['sustained_coverage'],
                slowest_sustained=windows, stage_costs=costs,
                render_handoff=handoff, sustained_levels=levels,
                game_step_medians=_step_medians(rows, sectors),
                note='Swap completion intervals only. The original frame_non_cpu_min_ns '
                     'uses whole step CPU over all overlaps and ignores CPU read skew. '
                     'Use the handoff bounds for the submitted step before publication. '
                     'Stage costs estimate game-thread CPU from the current CSV and adjacent frame '
                     'clocks. Gaps and missing counters widen the ranges. Clock resolution limits '
                     'short-call estimates. Nested costs overlap. Bake flags count level draws '
                     'within bake, not GPU allocations.')


def compare(first, second):
    def values(s):
        if not s:
            return dict(excluded=['missing_section'])
        reasons = motion.sector_exclusions(s)
        if not s['steady'] and not reasons:
            reasons.append('excluded_by_capture')
        return dict(mean_kmh=s['mean_kmh'], min_kmh=s['min_kmh'], seconds=s['seconds'],
                    tiles_per_second=(s['first_y'] - s['last_y']) / s['seconds'],
                    long_time_fraction=s['long_overlap_fraction'], signal_ticks=s.get('signal_ticks'),
                    excluded=reasons)

    if first.identity != second.identity:
        raise ValueError('Saved start, traffic, camera, viewport, mod order or animal exposure differ')
    left, right = [{s['from_tiles']: s for s in run.sectors} for run in (first, second)]
    matches = []
    skipped = []
    for mark in sorted(left.keys() | right.keys()):
        a, b = left.get(mark), right.get(mark)
        row = dict(from_tiles=mark, through_tiles=mark + motion.STEP, a=values(a), b=values(b))
        if any(s and s['through_tiles'] != row['through_tiles'] for s in (a, b)):
            raise ValueError('Different road section boundaries')
        if row['a']['excluded'] or row['b']['excluded']:
            skipped.append(row)
        elif abs(a['mean_kmh'] - b['mean_kmh']) > MAX_MEAN_DELTA_KMH:
            skipped.append(dict(row, excluded=['mean_speed_difference']))
        else:
            matches.append(row)
    return dict(sources=[first.source, second.source], comparison_tiles=[motion.START, motion.LAST],
                sustained_kmh=motion.FAST_KMH,
                max_mean_delta_kmh=MAX_MEAN_DELTA_KMH, matched_tiles=len(matches) * motion.STEP,
                matched=matches, skipped_from_tiles=[s['from_tiles'] for s in skipped], skipped=skipped,
                note='Motion alignment only. Inspect scene density, weather and instrumentation before inferring performance.')


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('first', type=Path)
    parser.add_argument('second', type=Path, nargs='?')
    args = parser.parse_args()
    try:
        if args.second is None:
            result = diagnose(args.first)
        else:
            if args.first.samefile(args.second):
                raise ValueError('Use two different run directories')
            result = compare(capture(args.first), capture(args.second))
        print(json.dumps(result, indent=2, allow_nan=False))
    except (OSError, KeyError, ValueError, TypeError, csv.Error) as error:
        parser.error(str(error))
