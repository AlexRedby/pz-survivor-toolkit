#!/usr/bin/env python3
"""Inspect one menu Host drive or align two drives without launching the game or modifying reports."""
import argparse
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
    pacing = host_pacing.summarize(rows, sectors)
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
    handoff = host_handoff.estimate(log, rows, spans, windows, bakes=bakes, cell_cpu=cells)
    _submitted_work(handoff, log, rows, bursts, client)
    return dict(source='exploratory reconstruction' if saved is None else 'replayed from recorded sectors',
                sustained_kmh=motion.FAST_KMH, threshold_ms=motion.LONG_NS / 1e6, slowdown=dip,
                sustained=pacing['sustained'], sustained_coverage=pacing['sustained_coverage'],
                slowest_sustained=windows, stage_costs=costs,
                render_handoff=handoff,
                game_step_medians=_step_medians(rows, sectors),
                note='Swap completion intervals only. Non-CPU minima use measured game-step overlaps. '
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
