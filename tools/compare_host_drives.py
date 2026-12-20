#!/usr/bin/env python3
"""Align sustained-speed sections from two menu Host captures. No game launch or report changes."""
import argparse
import csv
import json
from dataclasses import dataclass
from pathlib import Path
import re

from queue_checks.adapters import host_motion as motion

MAX_MEAN_DELTA_KMH = 5


@dataclass
class Capture:
    identity: tuple
    sectors: list
    source: str


def _reconstruct(root, evidence):
    """Older reports did not store sectors. Check the original swap summary before exploring raw data."""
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
    with (root / 'client1/host-drive-client.csv').open(newline='') as stream:
        rows = list(csv.DictReader(stream))
    started, ended = motion.phase_bounds(log, rows)
    # This legacy fixture recorded a single tick pose in the enclosing frameStep.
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
    return result['sectors']


def capture(root):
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
    sectors = e['motion'].get('sectors')
    if sectors is None:
        return Capture(identity, _reconstruct(root, e), 'exploratory reconstruction from original logs and CSV')
    return Capture(identity, sectors, 'reported')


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
    parser.add_argument('second', type=Path)
    args = parser.parse_args()
    try:
        if args.first.samefile(args.second):
            raise ValueError('Use two different run directories')
        print(json.dumps(compare(capture(args.first), capture(args.second)), indent=2, allow_nan=False))
    except (OSError, KeyError, ValueError, TypeError, csv.Error) as error:
        parser.error(str(error))
