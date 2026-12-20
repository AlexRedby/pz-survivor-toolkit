#!/usr/bin/env python3
"""Align sustained-speed sections from two menu Host captures. No game launch or report changes."""
import argparse
import csv
import json
from dataclasses import dataclass
from pathlib import Path
import re

from queue_checks.adapters import host_motion as motion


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
    with (root / 'client1/host-drive-client.csv').open(newline='') as stream:
        rows = list(csv.DictReader(stream))
    durations = [int(r['end_ns']) - int(r['start_ns']) for r in rows
                 if r['channel'] == 'swap' and r['phase'] == '2']
    if motion.describe_swaps(durations[1:]) != evidence['timing']['client']['swap_pacing']['driving']:
        raise ValueError('Swap measurements differ from the original capture')
    path = root / 'client1/Logs/PZToolkitVehicleTrace/client/vehicle-sync.log'
    trace = path.read_text(errors='replace')
    if 'event=session state=active' not in trace or 'event=session state=off' not in trace:
        raise ValueError('Missing complete vehicle trace')
    return motion.windows(rows, trace, vehicle, driver, float(y))['sectors']


def capture(root):
    r = json.loads((root / 'report.json').read_text())
    sel, data = r['selection'], r['functional']
    if (sel['cases'] != ['driving-muldraugh'] or not sel['options'].get('world_template')
            or r['status'] == 'failed' or r['execution']['status'] != 'completed'
            or data['status'] != 'captured' or r['runtime']['status'] != 'clean'
            or r['provenance']['verified'] is not True or r.get('execution_issues')):
        raise ValueError('Require clean verified captures restored from a saved Host start')
    e = data['evidence']
    traffic = motion.traffic(sel['options'])
    if (e.get('traffic', 'native') != traffic or not e['start'].get('token')
            or not r['window_size']['observed'].get('client1')):
        raise ValueError('Incomplete route identity or viewport')
    identity = (e['start'], traffic, e['motion']['zoom'], r['window_size']['observed'],
                r['window_size'].get('geometry'), sel['mods'], sel['options'].get('animal_encounters', False))
    sectors = e['motion'].get('sectors')
    if sectors is None:
        return Capture(identity, _reconstruct(root, e), 'exploratory reconstruction from original logs and CSV')
    return Capture(identity, sectors, 'reported')


def compare(first, second):
    def values(s):
        return dict(mean_kmh=s['mean_kmh'], min_kmh=s['min_kmh'], seconds=s['seconds'],
                    long_time_fraction=s['long_overlap_fraction'], signal_ticks=s.get('signal_ticks'))

    if first.identity != second.identity:
        raise ValueError('Saved start, traffic, camera, viewport, mod order or animal exposure differ')
    left, right = [{s['from_tiles']: s for s in run.sectors} for run in (first, second)]
    matches = []
    skipped = []
    for mark in sorted(left.keys() | right.keys()):
        a, b = left.get(mark), right.get(mark)
        if (not a or not b or not a['steady'] or not b['steady']
                or a['through_tiles'] != b['through_tiles'] or abs(a['mean_kmh'] - b['mean_kmh']) > 5):
            skipped.append(mark)
            continue
        matches.append(dict(from_tiles=mark, through_tiles=a['through_tiles'], a=values(a), b=values(b)))
    return dict(sources=[first.source, second.source], matched=matches, skipped_from_tiles=skipped,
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
