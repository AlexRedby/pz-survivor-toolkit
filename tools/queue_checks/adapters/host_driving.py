"""One owned, populated menu-Host sports-car capture on the Muldraugh route."""
from bisect import bisect_right
from collections import Counter, defaultdict
from pathlib import Path
from statistics import median
import csv
import math
import uuid
import os
import re
import shutil
import sqlite3
import zipfile
from .. import preparation_process
from . import fridge_trial, host_costs, host_map_items, host_motion

MARKER = '[HOST_DRIVE] '
CASE = 'driving-muldraugh'


def validate(selection):
    fridge_trial.environment(selection, "client1")
    options = selection['options']
    host_motion.traffic(options)
    if type(options.get('map_item_probe', False)) is not bool or (
            options.get('map_item_probe') and not options.get('world_template')):
        raise ValueError('Map item diagnostics require a sealed driving restore')
    if type(options.get('cost_probe', False)) is not bool or (
            options.get('cost_probe') and not (options.get('grid_probe') and options.get('world_template'))):
        raise ValueError('Chunk and key costs require restored grid diagnostics')
    if type(options.get('grid_probe', False)) is not bool or (
            options.get('grid_probe') and not options.get('animal_trial')):
        raise ValueError('Grid diagnostics require an explicit actor trial')
    if 'zombie_slot_trial' in options and (
            options['zombie_slot_trial'] not in ('native', 'reserve') or not options.get('animal_trial')):
        raise ValueError('Zombie slot comparison requires a restored actor trial and native or reserve')
    if 'animal_trial' in options and (options['animal_trial'] not in ('lazy', 'prepare')
            or not options.get('world_template') or options.get('driving_seed')):
        raise ValueError('Animal trial requires a sealed driving restore and lazy or prepare')
    if type(options.get('animal_encounters', False)) is not bool or (
            options.get('animal_encounters') and not options.get('animal_trial')):
        raise ValueError('Controlled animal encounters require an explicit animal trial')
    if type(options.get('driving_seed', False)) is not bool:
        raise ValueError('driving_seed must be a boolean')
    if type(options.get('render_probe', False)) is not bool:
        raise ValueError('render_probe must be a boolean')
    if type(options.get('render_detail', False)) is not bool or (
            options.get('render_detail') and not options.get('render_probe')):
        raise ValueError('render_detail requires render_probe and boolean options')
    if options.get('driving_seed') and any(options.get(k) for k in ('world_template', 'lighting_probe', 'render_probe')):
        raise ValueError('Driving seed must be fresh and cannot enable capture probes')
    if type(selection['options'].get('lighting_probe', False)) is not bool:
        raise ValueError('lighting_probe must be a boolean')
    if (selection['cases'] != [CASE] or selection['kind'] != 'mp' or selection['mode'] != 'toolkit'
            or selection['clients'] != 1 or selection['languages'] != ['EN']
            or not {'ZombieBuddy', 'PZToolkitJavaPatches', 'PZSurvivorToolkit', 'Navigator'} <= set(selection['mods'])
            or not selection.get('resources', {}).get('exclusive')
            or selection['options'].get('mp_host') is not True):
        raise ValueError('Muldraugh pilot requires an exclusive one-client EN menu Host with Toolkit Java patches and Navigator')


def sources(project, selection):
    root = Path(project) / 'tests/native_queue'
    extra = _seed(selection)[2] if selection['options'].get('world_template') else []
    return [Path(fridge_trial.__file__), Path(host_costs.__file__), Path(host_map_items.__file__),
            Path(host_motion.__file__), *extra,
            *sorted((root / 'vehicle-diagnostics/host-driving').glob('*')),
            root / 'vehicle-lights/shared/VehicleLightsFixture.lua',
            root / 'optimizer-benchmark/java/ApproachClearance.java',
            root / 'optimizer-benchmark/ApproachLane.lua',
            *sorted((root / 'startup').rglob('*.lua')), Path(__file__),
            Path(__file__).with_name('vehicle_diagnostics_drive.py')]


def environment(selection, role, cache):
    env = {'PZ_HOST_DRIVE_CACHE': Path(cache)} if role in ('client1', 'server') else {}
    return {**env, **fridge_trial.environment(selection, role)}


def stage(project, output, game, jdk, selection, locations, runtime):
    validate(selection)
    project, output, game, jdk = map(Path, (project, output, game, jdk))
    from ..native import _lua
    expected = _seed(selection)[1] if selection['options'].get('world_template') else None
    config = dict(mode='restore' if expected else 'seed' if selection['options'].get('driving_seed') else 'fresh',
                  token=expected['token'] if expected else uuid.uuid4().hex, expected=expected or False,
                  traffic=host_motion.traffic(selection['options']))
    trial = selection['options'].get('animal_trial')
    if trial:
        config.update(animalTrial=True, encounters=selection['options'].get('animal_encounters', False))
    fixture = project / 'tests/native_queue/vehicle-diagnostics/host-driving'
    approach = project / 'tests/native_queue/optimizer-benchmark'
    classes = output / 'host-drive-classes'; classes.mkdir()
    preparation_process.run([str(jdk / 'bin/javac'), '--release', '25', '-cp',
        os.pathsep.join(str(game / jar) for jar in ('projectzomboid.jar', 'ZombieBuddy.jar')),
        '-d', str(classes), str(approach / 'java/ApproachClearance.java'), *map(str, sorted(fixture.glob('*.java')))],
        check=True, capture_output=True, text=True, timeout=60)
    server = output / 'server/Server'
    ini = server / 'queue-smoke.ini'
    text = ini.read_text()
    if text.count('SpawnPoint=10835,10144,0') != 1:
        raise ValueError('Generic Host spawn boundary changed')
    if expected:
        # A fresh Host generates its own ResetID. Reuse that ID from the
        # sealed client save so Host does not discard the restored cache.
        cache = Path(selection['options']['world_template']) / 'state/client1'
        if re.search(r'(?im)^\s*ResetID\s*=', text):
            raise ValueError('Unexpected independent Host ResetID')
        text = text.rstrip() + f"\nResetID={_reset_id(cache)}\n"
    ini.write_text(text.replace('SpawnPoint=10835,10144,0', 'SpawnPoint=10594,10650,0'))
    sandbox = server / 'queue-smoke_SandboxVars.lua'
    text = sandbox.read_text()
    if text.count('Zombies=6') != 1:
        raise ValueError('Generic Host zombie setting boundary changed')
    sandbox.write_text(text.replace('Zombies=6', 'Zombies=3'))
    for role, settings in runtime['roles'].items():
        cache = Path(settings['cache'])
        lua = cache / 'mods/ActionQueueTest/42/media/lua'
        for side, source in [('client', 'Client.lua'), ('server', 'Server.lua')]:
            shutil.copy2(fixture / source, lua / side / ('ZZHostDrive' + source))
            bootstrap = 'ZZStartup.lua' if side == 'client' else 'ZZStartupServer.lua'
            shutil.copy2(project / 'tests/native_queue/startup' / side / bootstrap, lua / side / bootstrap)
        shutil.copy2(project / 'tests/native_queue/vehicle-lights/shared/VehicleLightsFixture.lua', lua / 'shared')
        shutil.copy2(approach / 'ApproachLane.lua', lua / 'client/DrivingApproachLane.lua')
        (lua / 'shared/HostDrivingConfig.lua').write_text('return ' + _lua(config) + '\n')
        shutil.copy2(fixture / 'World.lua', lua / 'shared/HostDrivingWorld.lua')
        (cache / 'host-drive-owned.txt').write_text(CASE + '\n')
        probe = role == 'client1' and selection['options'].get('lighting_probe', False)
        render_probe = role == 'client1' and selection['options'].get('render_probe', False)
        detail = render_probe and selection['options'].get('render_detail', False)
        grid = role == 'client1' and selection['options'].get('grid_probe', False)
        slots = selection['options'].get('zombie_slot_trial') if role == 'client1' else None
        costs = grid and selection['options'].get('cost_probe', False)
        if costs:
            (cache / 'host-costs.txt').write_text(CASE)
        map_items = selection['options'].get('map_item_probe', False)
        if map_items:
            (cache / 'host-map-items.txt').write_text(CASE)
        if slots:
            (cache / 'host-zombie-slots.txt').write_text(slots)
        if grid:
            (cache / 'host-grid-probe.txt').write_text(CASE)
        if trial and role == 'client1':
            (cache / 'host-animal-trial.txt').write_text(trial)
        if detail:
            (cache / 'host-render-detail.txt').write_text(CASE + '\n')
        if render_probe:
            (cache / 'host-render-enabled.txt').write_text(CASE + '\n')
        if probe:
            (cache / 'host-lighting-enabled.txt').write_text(CASE + '\n')
        mod = cache / 'mods/HostDrivingFixture/42'
        jar = mod / 'media/java/HostDrivingFixture.jar'; jar.parent.mkdir(parents=True)
        with zipfile.ZipFile(jar, 'x', zipfile.ZIP_DEFLATED) as archive:
            for source in sorted(classes.rglob('*.class')):
                # Only package these probes for the opted-in client. The menu
                # Host child can still load that same JAR, so role and thread
                # checks in the Java fixture remain necessary.
                if role != 'client1' and source.name.startswith('HostDriveMotion$'):
                    continue
                if (not trial or role != 'client1') and source.name.startswith((
                        'HostDriveActors$', 'HostDriveStages$AnimalTiming', 'HostDriveStages$ZombieTiming')):
                    continue
                if not (slots or costs) and source.stem == 'HostDriveStages$ZombieTimingBindings':
                    continue
                if not map_items and source.name.startswith('HostMapItems$'):
                    continue
                if not costs and source.name.startswith('HostDriveCosts$'):
                    continue
                if not grid and source.name.startswith('HostDriveGrid$'):
                    continue
                if not detail and source.name.startswith('HostDriveDetail$'):
                    continue
                if not render_probe and source.stem in (
                        'HostDriveStages$UiCallback', 'HostDriveStages$CullZombies',
                        'HostDriveStages$Translucent', 'HostDriveStages$Floor', 'HostDriveStages$Fog'):
                    continue
                if source.name.startswith('HostDriveLighting$') and not probe:
                    continue
                archive.write(source, source.relative_to(classes).as_posix())
        (mod / 'mod.info').write_text('name=Disposable Host driving capture\nid=HostDrivingFixture\n'
            'versionMin=42.23\nrequire=\\ZombieBuddy\njavaPkgName=net.alexredby.hostdrivefixture\n'
            'javaJarFile=media/java/HostDrivingFixture.jar\n')
        settings.setdefault('env', {}).update({k: str(v) for k, v in environment(selection, role, cache).items()})
    # Suppress random vehicle generation only in an explicitly controlled disposable world.
    # VehicleLightsFixture still creates the real SportsCar by the native debug API.
    vehicles = dict(EnableVehicles=True, CarSpawnRate=1) if config['traffic'] == 'controlled' else {}
    runtime.setdefault('fixture', {}).update(mods=['HostDrivingFixture'],
        server_ready='[STARTUP_TEST] SERVER_READY', failure_markers=[MARKER + 'FAIL '],
        sandbox=dict(Zombies=3, ZombieRespawn=4, ZombieMigrate=True, ZombieConfig=dict(
            PopulationMultiplier=1.2, PopulationStartMultiplier=1.5, PopulationPeakMultiplier=2.0,
            PopulationPeakDay=28, RespawnHours=0, RespawnUnseenHours=0, RespawnMultiplier=0, RedistributeHours=12),
            **vehicles))


def complete(selection, role, text):
    terminals = re.findall(re.escape(MARKER) + r'(COMPLETE|PARTIAL) ' + CASE + r' client1( seed)?[ \t\r]*$', text, re.M)
    if selection['options'].get('driving_seed'):
        return role == 'client1' and terminals == [('COMPLETE', ' seed')]
    return role == 'client1' and len(terminals) == 1 and not terminals[0][1]


START = re.compile(re.escape(MARKER) + r'(SEED|RESTORED) token=([0-9a-f]{32}) sql=(\d+) x=(\S+) y=(\S+) z=(\S+) angle=(\S+) state=([0-9a-f]{64})')


def _start(text, event):
    rows = [r for r in START.findall(text) if r[0] == event]
    if len(rows) != 1:
        raise ValueError('Missing unique driving ' + event + ' witness')
    _, token, sql, x, y, z, angle, state = rows[0]
    result = dict(token=token, sql=int(sql), x=float(x), y=float(y), z=float(z), angle=float(angle), state=state)
    if result['sql'] < 1 or any(not math.isfinite(result[k]) for k in ('x', 'y', 'z', 'angle')):
        raise ValueError('Invalid driving start identity or pose')
    return result


def _reset_id(cache):
    identity = cache / 'Saves/Multiplayer/queue-smoke_player/serverid.dat'
    if identity.is_symlink() or identity.stat().st_size != 4:
        raise ValueError('Saved Host ResetID mismatch')
    result = int.from_bytes(identity.read_bytes(), 'big', signed=True)
    if result < 0:
        raise ValueError('Invalid Host ResetID')
    return result


def _check_saved_actor(cache, start):
    mp = cache / 'Saves/Multiplayer'
    ini = (cache / 'Server/queue-smoke.ini').read_text()
    if re.findall(r'^ResetID=(\d+)$', ini, re.M) != [str(_reset_id(cache))]:
        raise ValueError('Saved Host ResetID mismatch')
    database = mp / 'queue-smoke/players.db'
    if database.is_symlink() or not database.is_file():
        raise ValueError('Missing saved Host character database')
    connection = sqlite3.connect(database.resolve().as_uri() + '?mode=ro&immutable=1', uri=True)
    try:
        rows = connection.execute(
            "SELECT isDead, data FROM networkPlayers WHERE world='queue-smoke' "
            "AND username='client1' AND playerIndex=0").fetchall()
    finally:
        connection.close()
    if (len(rows) != 1 or rows[0][0] != 0 or not isinstance(rows[0][1], bytes)
            or b'HostDrivingSeedV1' not in rows[0][1] or start['token'].encode() not in rows[0][1]):
        raise ValueError('Missing living saved Host character with seed ownership')


def _seed(selection):
    from .. import report, worlds
    template = Path(selection['options']['world_template'])
    if not template.is_absolute() or template.is_symlink():
        raise ValueError('Driving restore requires an absolute sealed private template')
    world = report.read_json(template / 'world.json')
    seed = worlds.completed_source_run(world)
    if (world.get('source_suite') != 'vehicle-diagnostics' or world.get('source_cases') != [CASE]
            or world.get('mp_host') is not True or world.get('roles') != ['server', 'client1']
            or world.get('mods') != selection['mods'] or seed.is_symlink()):
        raise ValueError('Driving restore requires its original one-client Host seed')
    initial = report.read_json(seed / 'selection.json')
    if host_motion.traffic(initial['options']) != host_motion.traffic(selection['options']):
        raise ValueError('Host driving traffic profile differs from the sealed seed')
    value = report.read_json(seed / 'report.json')
    execution = report.read_json(seed / 'execution.json')
    runtime = report.read_json(seed / 'runtime.json')
    server = execution.get('processes', {}).get('server', {})
    if (initial.get('suite') != 'vehicle-diagnostics' or initial.get('cases') != [CASE]
            or initial.get('options', {}).get('driving_seed') is not True
            or initial.get('options', {}).get('world_template') or initial.get('mods') != selection['mods']
            or value.get('status') != 'passed' or value.get('functional', {}).get('status') != 'passed'
            or not value.get('provenance', {}).get('verified')
            or value.get('runtime', {}).get('status') not in ('clean', 'background-only')
            or execution.get('status') != 'completed' or not server.get('pid')
            or execution.get('host_save') != dict(pid=server['pid'], exit_code=0)
            or execution.get('host_cleanup', {}).get('remaining_pids') != []
            or runtime.get('host_cache') != str(seed / 'client1')
            or report.verify_manifest(seed, 'snapshot-hashes.json')):
        raise ValueError('Driving restore requires a completed clean verified private seed')
    # The immutable staged snapshot is checked, not mutable original mod paths:
    # candidate source bytes may deliberately differ from the seed build.
    game_hash = world.get('game_sha256')
    audit = report.audit_logs(seed, ('server', 'client1'), native_game_sha256=game_hash, hosted=True)
    if any(not row['available'] or row['microphone'] or row['fatal_count'] or row['unclassified_count'] for row in audit.values()):
        raise ValueError('Driving seed log audit is unsafe or stale')
    result = verify(seed, initial, {})
    if result['issues']:
        raise ValueError('Driving seed assertions incomplete: ' + '; '.join(result['issues']))
    expected = result['evidence']['start']
    paths = [seed / name for name in ('selection.json', 'runtime.json', 'report.json', 'execution.json',
        'source-manifest.json', 'snapshot-hashes.json', 'server-launch.log', 'client1-launch.log')]
    paths += [template / 'world.json']
    return seed, expected, paths

def _swap_pacing(rows):
    """Client swapBuffers completion intervals, not monitor presentation times."""
    threshold_ns = host_motion.LONG_NS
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
    slowest = [dict(start_ns=end - ns, end_ns=end, speed_kmh=speed, interval_ms=ns / 1e6,
                    frame_steps=[], inclusive_stages={})
               for ns, speed, end in sorted(fast, key=lambda sample: -sample[0])[:10]]
    for row in rows:
        if row['channel'] != 'game':
            continue
        a, b = int(row['start_ns']), int(row['end_ns'])
        for window, overlap in _overlaps(slowest, a, b):
            before, after = int(row['cpu_start_ns']), int(row['cpu_end_ns'])
            # Even a clipped frame has an observed full cost. Never prorate it.
            cpu = after - before if 0 <= before <= after else None
            window['frame_steps'].append(dict(start_ns=a, end_ns=b, overlap_ns=overlap, frame_cpu_ns=cpu))
    return dict(threshold_ms=threshold_ns / 1e6, fast_kmh=fast_kmh,
                driving=host_motion.describe_swaps([s[0] for s in samples]),
                fast=host_motion.describe_swaps([s[0] for s in fast]),
                slowest_fast=slowest)


def _overlaps(windows, start, end):
    """Same-JVM time overlap only. A swap can span several game frames and vice versa."""
    for window in windows:
        shared = min(end, window['end_ns']) - max(start, window['start_ns'])
        if shared > 0:
            yield window, shared


# Children such as bake and zombie_fresh are already inside their parents.
# These spans provide context, not a breakdown to sum or a frame-to-present mapping.
SWAP_STAGES = {'cell', 'bake', 'network', 'chunk', 'zombie_packet', 'zombie_fresh',
               'ui_update', 'ui_render', 'on_tick'}


def _stage_at_swaps(windows, row, start, end):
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


def _cycle_costs(rows):
    """Match interval ends to frameStep. Time between calls has no CPU observation."""
    games = {}
    intervals = []
    for row in rows:
        if row['phase'] != '2':
            continue
        if row['channel'] == 'game':
            end = int(row['end_ns'])
            if end in games:
                raise ValueError('duplicate frameStep end')
            games[end] = row
        elif row['channel'] == 'game_interval':
            intervals.append((int(row['start_ns']), int(row['end_ns'])))
    if not intervals or len(games) != len(intervals):
        raise ValueError('unpaired driving intervals')
    previous = None
    costs = []
    for start, end in intervals:
        if end not in games or (previous is not None and previous != start):
            raise ValueError('discontinuous driving intervals')
        game = games[end]
        before = int(game['start_ns'])
        cpu_start, cpu_end = int(game['cpu_start_ns']), int(game['cpu_end_ns'])
        speed = float(game['speed_kmh'])
        if not start <= before < end or not math.isfinite(speed):
            raise ValueError('invalid driving interval')
        cpu = None
        if (cpu_start, cpu_end) != (-1, -1):
            if cpu_start < 0 or cpu_end < cpu_start:
                raise ValueError('invalid frameStep CPU time')
            cpu = (cpu_end - cpu_start) / 1e6
        costs.append(dict(end_ns=end, speed_kmh=speed, interval_ms=(end - start) / 1e6,
                          before_frame_ms=(before - start) / 1e6, frame_cpu_ms=cpu,
                          frame_wall_minus_cpu_ms=None if cpu is None else (end - before) / 1e6 - cpu))
        previous = end
    return dict(cycles=len(costs), cpu_cycles=sum(c['frame_cpu_ms'] is not None for c in costs),
                longest=sorted(costs, key=lambda c: -c['interval_ms'])[:10])


BURST_STAGES = {'chunk', 'zombie_packet', 'zombie_fresh', 'zombie_reuse'}


def _driving_bursts(rows, stages):
    """Split packet CPU at creation boundaries on the same thread as chunk admission."""
    frames = [r for r in rows if r['channel'] == 'game' and r['phase'] == '2']
    starts = [int(r['start_ns']) for r in frames]
    ends = [int(r['end_ns']) for r in frames]
    if not frames or any(a >= b for a, b in zip(starts, ends)) or any(
            a < b for a, b in zip(starts[1:], ends)):
        raise ValueError('Missing or overlapping driving frames')
    if all(int(s['cpu_ns']) == -1 for s in stages):
        return None  # Thread CPU timing unavailable on this JVM.

    # The fixture writes stages in entry order. Nested callbacks and state
    # initialization already belong to fresh/reuse, never add them again.
    bursts = {}
    outer_end = None
    child_end = packet_left = 0
    packet = None
    for stage in stages:
        kind = stage['stage']
        a, b, cpu = (int(stage[k]) for k in ('start_ns', 'end_ns', 'cpu_ns'))
        if b <= starts[0] or a >= ends[-1]:
            continue
        i = bisect_right(starts, a) - 1
        if i < 0 or not a <= b <= ends[i] or cpu < 0:
            raise ValueError('Invalid or unowned burst timing')
        if kind in ('chunk', 'zombie_packet'):
            if outer_end is not None and a < outer_end:
                raise ValueError('Overlapping packet or chunk stages')
            outer_end, child_end = b, a
            packet = i if kind == 'zombie_packet' else None
            packet_left = cpu
        else:
            if packet != i or not child_end <= a <= b <= outer_end or cpu > packet_left:
                raise ValueError('Unpaired or inconsistent zombie creation')
            child_end = b
            packet_left -= cpu
        if i not in bursts:
            bursts[i] = Counter(), Counter()
        counts, costs = bursts[i]
        counts[kind] += 1
        costs[kind] += cpu
        if kind == 'zombie_fresh':
            # This counter measures allocation, not retained heap or GC time.
            allocated = int(stage.get('allocated_bytes', -1))
            if allocated >= 0:
                counts['measured_fresh'] += 1
                costs['fresh_bytes'] += allocated

    peaks = {}
    for i, (counts, costs) in bursts.items():
        before, after = (int(frames[i][k]) for k in ('cpu_start_ns', 'cpu_end_ns'))
        if before < 0 or costs['chunk'] + costs['zombie_packet'] > after - before:
            raise ValueError('Packet and chunk CPU exceed driving frame')
        for kind, field in (('zombie_packet', 'packet_cpu_ns'), ('chunk', 'chunk_cpu_ns')):
            if not counts[kind] or (kind in peaks and costs[kind] <= peaks[kind][field]):
                continue
            peaks[kind] = dict(
                start_ns=starts[i], end_ns=ends[i], frame_cpu_ns=after - before,
                packets=counts['zombie_packet'], packet_cpu_ns=costs['zombie_packet'],
                fresh=counts['zombie_fresh'], fresh_cpu_ns=costs['zombie_fresh'],
                fresh_allocated_bytes=(costs['fresh_bytes'] if counts['measured_fresh'] == counts['zombie_fresh']
                                       else None),
                reuse=counts['zombie_reuse'], reuse_cpu_ns=costs['zombie_reuse'],
                other_packet_cpu_ns=costs['zombie_packet'] - costs['zombie_fresh'] - costs['zombie_reuse'],
                chunks=counts['chunk'], chunk_cpu_ns=costs['chunk'])
    return peaks


def _capture_files(cache, side, log, rows, issues):
    """Check that the stages and flight recording survived the stop on this JVM."""
    path = cache / f'host-drive-{side}.jfr'
    # Structural check only. Attribution still requires reading the JFR events.
    size = path.stat().st_size if not path.is_symlink() and path.is_file() else 0
    offset = 0
    if size:
        with path.open('rb') as stream:
            while offset < size:
                header = stream.read(16)
                length = int.from_bytes(header[8:16], 'big')
                if header[:4] != b'FLR\0' or length <= 68 or length > size - offset:
                    break
                offset += length
                stream.seek(offset)
    observed = re.findall(re.escape(MARKER) + r'CALLBACKS observed=(\d+)', log)
    if side == 'client' and (len(observed) != 1 or int(observed[0]) == 0):
        issues.append('Missing client OnTick callback observations')
    if not size or offset != size:
        issues.append('Missing or truncated ' + side + ' Host JFR')
    if re.findall(re.escape(MARKER) + rf'CSV side={side} .*? overflow=(\w+)', log) != ['false']:
        issues.append('Missing or overflowed ' + side + ' Host timing buffer')

    result = dict(jfr_bytes=size)
    windows = []
    if side == 'client':
        try:
            result['swap_pacing'] = _swap_pacing(rows)
            windows = result['swap_pacing']['slowest_fast']
        except (KeyError, TypeError, ValueError) as exc:
            issues.append('Invalid client swap pacing: ' + str(exc))

    path = cache / f'host-stages-{side}.csv'
    counts = {}
    total = 0
    burst_stages = []
    ticks = [row for row in rows if row['channel'] == 'tick' and row['phase'] == '2']
    if ticks and path.is_file() and not path.is_symlink():
        start, end = int(ticks[0]['start_ns']), int(ticks[-1]['end_ns'])
        try:
            with path.open(newline='') as stream:
                for row in csv.DictReader(stream):
                    a, b = int(row['start_ns']), int(row['end_ns'])
                    if b < a or not row['stage']:
                        raise ValueError('Invalid stage')
                    total += 1
                    if windows and row['stage'] in SWAP_STAGES:
                        _stage_at_swaps(windows, row, a, b)
                    if side == 'client' and row['stage'] in BURST_STAGES:
                        burst_stages.append(row)
                    if a < end and b > start:
                        key = row['stage']
                        counts[key] = counts.get(key, 0) + 1
        except (KeyError, TypeError, ValueError, csv.Error):
            issues.append('Malformed ' + side + ' Host stage intervals')
    written = re.findall(re.escape(MARKER) + r'STAGES rows=(\d+) .*?dropped=(\d+)', log)
    # A road can have zero fills or zero expensive Lua calls.
    required = {'logic', 'on_tick', 'render', 'cell', 'chunk'} if side == 'client' else {'chunk'}
    if written != [(str(total), '0')] or not required.issubset(counts):
        issues.append('Missing or incomplete ' + side + ' Host driving stages')
    result.update(stage_rows=total, driving_stages=counts)
    if any(s['stage'] != 'chunk' for s in burst_stages):
        try:
            peaks = _driving_bursts(rows, burst_stages)
            if peaks:
                result['peak_frame_cpu'] = peaks
        except (KeyError, TypeError, ValueError) as exc:
            issues.append('Invalid client burst attribution: ' + str(exc))
    return result


TILE_PASSES = ('grid_stacks', 'visibility_checks', 'prepare_chunks', 'occlusion', 'lighting',
               'draw_tiles', 'exterior_walls', 'cutaways')


def _lua_source(row):
    """Match the outer and inner handlers without retaining a machine-specific path."""
    path = row['container'].replace('\\', '/')
    mod = path.rpartition('/mods/')[2].partition('/')[0] if '/mods/' in path else ''
    return mod, path.rsplit('/', 1)[-1], int(row['level']), row['caller']


def _exclusive_lua(groups):
    """Elapsed time includes waits, Java calls and probe cost. Only nested Lua frames are subtracted."""
    result = []
    for (phase, widget), callers in sorted(groups.items()):
        passes = {p for _, values in callers.values() for p in values}
        handlers = []
        by_mod = defaultdict(Counter)
        for (mod, source, line, fn), (calls, values) in callers.items():
            by_mod[mod].update(values)
            handlers.append(dict(mod=mod, source=source, first_line=line, function=fn, calls=calls,
                                 self_elapsed_ns=sum(values.values()),
                                 median_self_ns_per_active_pass=median(values[p] for p in passes)))
        # Count a missing handler as zero on a pass where the widget ran.
        # Rank by the typical contribution so a single long wait cannot dominate.
        handlers.sort(key=lambda h: (-h['median_self_ns_per_active_pass'], -h['self_elapsed_ns']))
        # An empty mod ID includes base files and unidentified Lua sources.
        totals = [dict(mod=mod, self_elapsed_ns=sum(values.values()),
                       median_self_ns_per_active_pass=median(values[p] for p in passes))
                  for mod, values in sorted(by_mod.items())]
        result.append(dict(phase=phase, widget=widget, active_passes=len(passes),
                           self_elapsed_ns=sum(h['self_elapsed_ns'] for h in handlers),
                           by_mod=totals, top_handlers=handlers[:10]))
    return result


def _render_detail(rows, start, end):
    """Check sibling tile passes and VM calls emitted in entry order inside sampled Lua spans."""
    cell = outer = ui = None
    stack = []
    tile_totals = {name: [0, 0] for name in TILE_PASSES}
    widgets = {}
    exclusive = {}
    imports = {}
    lookup_costs = {}
    last_tile_end = last_frame_start = -1
    for row in rows:
        kind = row['stage']
        if kind not in TILE_PASSES and kind not in ('cell', 'ui_render', 'ui_update', 'ui_lua', 'ui_frame', 'ui_require'):
            continue
        a, b, cost = (int(row[key]) for key in ('start_ns', 'end_ns', 'cpu_ns'))
        if b < a or (cost < 0 and (kind != 'ui_frame' or cost != -1)):
            raise ValueError('Bad detailed timing')
        if kind == 'cell':
            cell = (a, b)
            last_tile_end = a
        elif kind in TILE_PASSES:
            if not cell or a < last_tile_end or b > cell[1]:
                raise ValueError('Overlapping or unpaired tile pass')
            last_tile_end = b
            if start <= cell[0] and cell[1] <= end:
                tile_totals[kind][0] += 1
                tile_totals[kind][1] += cost
        elif kind in ('ui_update', 'ui_render'):
            ui = (a, b, kind, row['caller'])
            outer = None
        elif kind == 'ui_require':
            if not ui or a < ui[0] or b > ui[1]:
                raise ValueError('Options lookup outside a UI pass')
            if start <= ui[0] and ui[1] <= end:
                source = row['container'].replace('\\', '/').rsplit('/', 1)[-1] or 'unknown'
                imports[source] = imports.get(source, 0) + 1
                totals = lookup_costs.setdefault(source, dict(cpu_ns=0, elapsed_ns=0, max_elapsed_ns=0))
                totals['cpu_ns'] += cost
                totals['elapsed_ns'] += b - a
                totals['max_elapsed_ns'] = max(totals['max_elapsed_ns'], b - a)
        elif kind == 'ui_lua':
            if not ui or ui[3] != 'sample' or a < ui[0] or b > ui[1] or (outer and a < outer[1]):
                raise ValueError('Unpaired or overlapping detailed UI dispatch')
            outer = (a, b, row['widget'])
            stack.clear()
            last_frame_start = a
        else:
            if not outer or row['widget'] != outer[2] or a < last_frame_start or b > outer[1]:
                raise ValueError('Lua frame outside its dispatch')
            last_frame_start = a
            while stack and stack[-1][0] <= a:
                stack.pop()
            if stack and b > stack[-1][0]:
                raise ValueError('Crossing Lua frames')
            times = None
            if start <= ui[0] and ui[1] <= end:
                key = row['widget'].split('/')[0]
                widgets[key] = widgets.get(key, 0) + 1
                callers = exclusive.setdefault((ui[2], row['widget']), {})
                source = _lua_source(row)
                if source not in callers:
                    callers[source] = [0, Counter()]
                callers[source][0] += 1
                times = callers[source][1]
                # Entry order gives the direct parent. Subtract the full child
                # span exactly once, even for recursion or several siblings.
                times[ui[0]] += b - a
                if stack:
                    stack[-1][1][ui[0]] -= b - a
            stack.append((b, times))
    if not all(n for n, _ in tile_totals.values()) or not {'ISInventoryPage', 'ISVehicleDashboard'} <= widgets.keys():
        raise ValueError('Missing detailed tile passes or nested inventory/dashboard calls')
    return dict(lua_frames=widgets, exclusive_lua=_exclusive_lua(exclusive),
                bc_options_lookups=imports, bc_options_costs=lookup_costs, tile_passes={
        name: dict(calls=n, mean_cpu_ms=round(ns / n / 1e6, 6)) for name, (n, ns) in tile_totals.items()})


def _render_passes(stages, start, end):
    """Only outer Lua dispatches, within a single complete UI pass during movement."""
    passes = {name: dict(sample=0, reference=0, calls=0) for name in ('ui_render', 'ui_update')}
    cpu = {kind: dict(sample=0, reference=0) for kind in passes}
    callbacks = {kind: {} for kind in passes}
    parent = None
    last_end = None
    for row in stages:
        kind = row['stage']
        if kind not in passes and kind != 'ui_lua':
            continue
        a, b = int(row['start_ns']), int(row['end_ns'])
        cost = int(row['cpu_ns'])
        if b < a or cost < 0:
            raise ValueError('Missing UI CPU or reversed interval')
        if kind in passes:
            arm = row['caller']
            if arm not in ('sample', 'reference') or (parent and a < parent[1]):
                raise ValueError('Bad UI pass sampling or overlap')
            included = start <= a and b <= end
            parent = (a, b, kind, arm, included)
            last_end = a
            if included:
                passes[kind][arm] += 1
                cpu[kind][arm] += cost
        else:
            if not parent or parent[3] != 'sample' or a < last_end or b > parent[1]:
                raise ValueError('Unpaired or overlapping UI Lua callback')
            last_end = b
            if parent[4]:
                phase = parent[2]
                passes[phase]['calls'] += 1
                key = (*_lua_source(row), row['widget'])
                totals = callbacks[phase].setdefault(key, [0, 0])
                totals[0] += cost
                totals[1] += 1
    if not all(all(info.values()) for info in passes.values()):
        raise ValueError('Missing moving UI reference, sample or Lua callbacks')
    # Times for outer calls include previous wrappers and nested mod/vanilla work.
    # Average over all sampled passes, including those with no Lua calls.
    for phase, info in passes.items():
        info['mean_cpu_ms'] = {arm: round(ns / info[arm] / 1e6, 6) for arm, ns in cpu[phase].items()}
        ranked = sorted(callbacks[phase].items(), key=lambda entry: -entry[1][0])
        info['top_inclusive_callbacks'] = [
            dict(mod=mod, source=source, first_line=line, function=fn, widget=widget,
                 calls=count, cpu_ms_per_sampled_pass=round(ns / info['sample'] / 1e6, 6))
            for (mod, source, line, fn, widget), (ns, count) in ranked[:10]]
    return passes


LIGHTING_STRUCTURE = ('visible', 'class_objects', 'class_result', 'floor_call', 'floor_tile')
LIGHTING_COLORS = ('floor_rgba', 'floor_vertices', 'seam_vertices')


def _enough_color_events(signatures):
    # Build 42.23 renderFloor calls two floor setters and one seam setter
    # before each tile draw. Other draws can use the same setters, so these
    # per-level minima only reject insufficient data, never prove coverage.
    tiles = [int(row[0]) for row in signatures['floor_tile']]
    return any(tiles) and all(int(signatures['floor_vertices'][i][0]) >= 2 * draws and
                              int(signatures['seam_vertices'][i][0]) >= draws
                              for i, draws in enumerate(tiles))


def _compare_lighting(bakes, probes, intervals):
    """Compare complete redraws. Even a match covers only the observed inputs, not the output."""
    ends = [int(r['end_ns']) for r in intervals]
    if ends != sorted(ends) or any(int(r['start_ns']) >= int(r['end_ns']) for r in intervals):
        raise ValueError('Invalid game intervals')
    fast = {i for i, r in enumerate(intervals) if r['phase'] == '2' and float(r['speed_kmh']) >= 60}
    groups = {}
    for token, stage in bakes.items():
        key = tuple(int(stage[k]) for k in ('chunk_x', 'chunk_y', 'fbo_bottom', 'fbo_top'))
        start, end = int(stage['start_ns']), int(stage['end_ns'])
        i = bisect_right(ends, start)
        group = groups.setdefault((i, key), {})
        z = int(stage['level'])
        if (i not in fast or start < int(intervals[i]['start_ns']) or end > ends[i] or end < start
                or z in group or token not in probes):
            group[None] = None  # Invalidate this entire group and break its history.
        else:
            group[z] = (probes[token], int(stage['cpu_ns']))

    history = {}
    result = dict(fast_intervals=len(fast), pairs=0, visibility_changes=0, structure_matches=0,
                  color_event_changes_on_same_structure=0, insufficient_color_events=0, matched=0,
                  classification_changes_on_same_inputs=0, matched_bake_cpu_ns=0)
    streams = LIGHTING_STRUCTURE + LIGHTING_COLORS
    for (_, key), group in groups.items():
        previous = history.pop(key, None)
        lo, hi = key[-2:]
        if None in group or hi - lo not in (0, 1) or set(group) != set(range(lo, hi + 1)):
            continue
        levels = [group[z][0] for z in sorted(group)]
        identity = {tuple(r[k] for k in ('player', 'zoom_bits', 'chunk_identity', 'loaded_frame')) for r in levels}
        if len(identity) != 1 or len({r['frame'] for r in levels}) != 1:
            raise ValueError('Inconsistent levels of lighting group')
        signatures = {s: tuple((r[s + '_count'], r[s + '_a'], r[s + '_b']) for r in levels) for s in streams}
        history[key] = (identity, signatures)
        if previous is None or previous[0] != identity:
            continue
        before = previous[1]
        result['pairs'] += 1
        if before['visible'] != signatures['visible']:
            result['visibility_changes'] += 1
        elif before['class_objects'] == signatures['class_objects'] and before['class_result'] != signatures['class_result']:
            result['classification_changes_on_same_inputs'] += 1
        if any(before[k] != signatures[k] for k in LIGHTING_STRUCTURE):
            continue
        result['structure_matches'] += 1
        # Require both setters on drawn levels of both observations. Missing
        # events can themselves change the digest, so check coverage first.
        if not all(_enough_color_events(s) for s in (before, signatures)):
            result['insufficient_color_events'] += 1
            continue
        # Digests include event order relative to other observed calls.
        # A change does not necessarily mean a different final pixel.
        if any(before[k] != signatures[k] for k in LIGHTING_COLORS):
            result['color_event_changes_on_same_structure'] += 1
            continue
        result['matched'] += 1
        if any(cpu < 0 for _, cpu in group.values()):
            raise ValueError('Missing matched bake CPU time')
        result['matched_bake_cpu_ns'] += sum(cpu for _, cpu in group.values())
    if not result['pairs']:
        raise ValueError('No comparable high-speed lighting groups')
    return result


def _lighting(cache, log):
    """Reject missing hooks, truncated output and mismatched stage references."""
    headers = [line.partition(MARKER + 'LIGHTING ')[2] for line in log.splitlines() if MARKER + 'LIGHTING ' in line]
    if len(headers) != 1:
        raise ValueError('Missing unique observer summary')
    stats = {k: int(v) for k, v in (part.split('=', 1) for part in headers[0].split())}
    if any(stats[k] for k in ('limitedRows', 'errors', 'orphaned')) or not 0 < stats['rows'] == stats['eligible'] <= 50000:
        raise ValueError('Incomplete observer coverage')
    path = cache / 'host-lighting-client.csv'
    if path.is_symlink() or not path.is_file():
        raise ValueError('Missing observer CSV')
    with (cache / 'host-stages-client.csv').open(newline='') as stream:
        bakes = {i: row for i, row in enumerate(csv.DictReader(stream), 1) if row['stage'] == 'bake'}
    targets = {i: row for i, row in bakes.items() if int(row['dirty_mask']) == 32}
    probes = {}
    counters = {'visible': 'visibleHooks', 'class_result': 'classHooks', 'floor_call': 'floorHooks',
                'floor_tile': 'drawHooks', 'floor_vertices': 'vertexHooks', 'seam_vertices': 'seamHooks'}
    totals = dict.fromkeys(counters, 0)
    elapsed = rows = 0
    with path.open(newline='') as stream:
        for row in csv.DictReader(stream):
            rows += 1
            for key in ('frame', 'player', 'zoom_bits', 'chunk_identity', 'loaded_frame'):
                int(row[key])
            token = int(row['bake_token'])
            stage = targets.pop(token)
            probes[token] = row
            if (int(row['flags']) != 1 or int(row['observer_ns']) < 0
                    or any(row[k] != stage[k] for k in ('chunk_x', 'chunk_y', 'level', 'fbo_bottom', 'fbo_top'))):
                raise ValueError('Invalid lighting observation')
            elapsed += int(row['observer_ns'])
            # Class inputs and RGBA are logged by the result and draw hooks respectively.
            for name in LIGHTING_STRUCTURE + LIGHTING_COLORS:
                for suffix in ('_a', '_b'):
                    int(row[name + suffix])
                count = int(row[name + '_count'])
                if count < 0:
                    raise ValueError('Negative observer count')
                if name in counters:
                    totals[name] += count
            if sum(int(row[k + '_count']) for k in counters) > 16384:
                raise ValueError('Lighting event limit exceeded')
            if row['class_objects_count'] != row['class_result_count']:
                raise ValueError('Unpaired classification results')
            if row['floor_rgba_count'] != row['floor_tile_count']:
                raise ValueError('Unpaired floor color inputs')
    if (targets or rows != stats['rows'] or not 0 < elapsed == stats['observer_ns'] <= 2_000_000_000
            or not sum(totals.values()) == stats['events'] <= 8_000_000
            or any(totals[k] != stats[v] or totals[k] <= 0 for k, v in counters.items())):
        raise ValueError('Unmatched stages or missing lighting hooks')
    drive = cache / 'host-drive-client.csv'
    if drive.is_symlink() or not drive.is_file():
        raise ValueError('Missing game intervals')
    with drive.open(newline='') as stream:
        intervals = [r for r in csv.DictReader(stream) if r['channel'] == 'game_interval']
    stats['comparison'] = _compare_lighting(bakes, probes, intervals)
    return stats


def _grid_probe(root, selection, text, server_text):
    """Check that timed and reference events belong to the owning client chunk."""
    cache = root / 'client1'
    path = cache / 'grid.csv'
    requested = selection['options'].get('grid_probe')
    marker = MARKER + 'GRID '
    if marker in server_text or (not requested and (marker in text or path.exists())):
        raise ValueError('Grid diagnostics ran outside the selected client')
    if not requested:
        return None
    receipt = re.findall(re.escape(marker) + r'squares=(\d+) listeners=(\d+)\s*$', text, re.M)
    if len(receipt) != 1 or path.is_symlink() or not path.is_file():
        raise ValueError('Missing grid diagnostics')
    chunks = []
    load_ends = []
    chunk_cpu = native_cpu = event_wall = 0
    with (cache / 'host-stages-client.csv').open(newline='') as stream:
        for row in csv.DictReader(stream):
            if row['stage'] not in ('chunk', 'chunk_main_load'):
                continue
            start, end, cpu = (int(row[k]) for k in ('start_ns', 'end_ns', 'cpu_ns'))
            if end < start or cpu < 0:
                raise ValueError('Invalid chunk timing')
            if row['stage'] == 'chunk':
                if chunks and start < chunks[-1][1]:
                    raise ValueError('Overlapping chunk admissions')
                chunks.append((start, end, int(row['chunk_x']), int(row['chunk_y']), cpu))
                chunk_cpu += cpu
            else:
                # The current client calls loadInMainThread once, before the grid events.
                if (len(load_ends) + 1 != len(chunks) or not chunks[-1][0] <= start <= end <= chunks[-1][1]
                        or cpu > chunks[-1][4]):
                    raise ValueError('Orphaned or inconsistent native chunk load')
                load_ends.append(end)
                native_cpu += cpu
    if not chunks or len(load_ends) != len(chunks):
        raise ValueError('Missing native chunk load timings')
    starts = [c[0] for c in chunks]
    timed = reference = last_end = 0
    with path.open(newline='') as stream:
        reader = csv.DictReader(stream)
        listeners = (reader.fieldnames or [])[7:]
        if (not listeners or reader.fieldnames[:7] != ['start_ns', 'wall_ns', 'x', 'y', 'z', 'objects', 'mask']
                or any(not name.startswith(f'{i}_') for i, name in enumerate(listeners))):
            raise ValueError('Missing or ambiguous listener columns')
        totals = dict.fromkeys(listeners, 0)
        for row in reader:
            start, wall, x, y, objects, mask = (int(row[k]) for k in ('start_ns', 'wall_ns', 'x', 'y', 'objects', 'mask'))
            i = bisect_right(starts, start) - 1
            if (i < 0 or start < last_end or start < load_ends[i] or start + wall > chunks[i][1]
                    or (x // 8, y // 8) != chunks[i][2:4] or objects < 0 or None in row):
                raise ValueError('Invalid grid event placement')
            last_end = start + wall
            event_wall += wall
            times = [int(row[k]) for k in listeners]
            if (not -1 <= mask < 1 << len(times) or min(times) < 0 or sum(times) > wall
                    or any(t and (mask < 0 or not mask & (1 << j)) for j, t in enumerate(times))):
                raise ValueError('Invalid listener timing or mask')
            if mask == -1:
                reference += 1
            else:
                timed += 1
                for name, duration in zip(listeners, times):
                    totals[name] += duration
    if (not reference or not timed or not all(totals.values())
            or (timed + reference, len(listeners)) != tuple(map(int, receipt[0]))):
        raise ValueError('Incomplete grid diagnostics')
    return dict(native_loads=len(load_ends), chunk_cpu_ns=chunk_cpu, native_load_cpu_ns=native_cpu,
                grid_event_wall_ns=event_wall, timed_squares=timed, reference_squares=reference,
                sampled_listener_ns=totals)


def _encounter_packets(cache, cohorts):
    """Match first use by kind and route position. This does not identify a network entity."""
    # The server creates an animal six tiles ahead of the marker. It can move before
    # delivery. Require one direct init per kind near that square and a separate
    # forward travel window well short of the next marker (135+ tiles away).
    with (cache / 'host-drive-client.csv').open(newline='') as stream:
        motion = [(int(r['start_ns']), int(r['end_ns']), float(r['y'])) for r in csv.DictReader(stream)
                  if r['channel'] == 'game' and r['phase'] == '2']
    kinds = {kind for kind, *_ in cohorts}
    packets, seen = [], set()
    packet = None
    with (cache / 'host-stages-client.csv').open(newline='') as stream:
        for row in csv.DictReader(stream):
            if row['stage'] == 'animal_packet':
                packet = int(row['start_ns']), int(row['end_ns'])
            if row['stage'] != 'animal_init' or row['container'] not in kinds:
                continue
            kind = row['container']
            direct = int(row['queued']) == 1
            if kind not in seen and not direct:
                raise ValueError('Earlier client use of a controlled animal kind')
            if not direct:
                continue  # Subsequent init inside IsoAnimal.load.
            if not packet or not packet[0] <= int(row['start_ns']) <= int(row['end_ns']) <= packet[1]:
                raise ValueError('Unattributed animal initialization')
            positions = [y for a, b, y in motion if a <= packet[0] <= packet[1] <= b]
            if len(positions) != 1:
                raise ValueError('First animal packet outside motion')
            seen.add(kind)
            packets.append((kind, int(row['chunk_x']), int(row['chunk_y']), positions[0]))
    if [p[0] for p in packets] != [p[0] for p in cohorts]:
        raise ValueError('Missing or ambiguous first animal packets')
    for (_, x, y, car), (_, sx, sy, server_car) in zip(packets, cohorts):
        marker = int(sy) + 6
        if (abs(x - int(sx)) > 6 or abs(y - int(sy)) > 6 or not marker - 12 <= float(server_car) <= marker
                or not marker - 60 <= car <= float(server_car)):
            raise ValueError('First animal packet outside the controlled encounter')
    return packets


def _slot_trial(root, selection, text, server_text):
    """Match the treatment to fresh arrivals, never to pool reuse or the Host child."""
    mode = selection['options'].get('zombie_slot_trial')
    marker = MARKER + 'ZOMBIE_SLOTS '
    if marker in server_text or (not mode and marker in text):
        raise ValueError('Unexpected zombie slot trial')
    if not mode:
        return None
    found = re.findall(re.escape(marker) + r'mode=(\w+) created=(\d+) grown=(\d+)\s*$', text, re.M)
    if text.count(marker) != 1 or len(found) != 1 or found[0][0] != mode:
        raise ValueError('Missing or mismatched zombie slot trial')
    created, grown = map(int, found[0][1:])
    # The first fresh owner supplies both lengths. Do not mix partial
    # coverage into this comparison of whole groups on the selected pack.
    expected = 2 * (created - 1) if mode == 'reserve' else 0
    if created < 2 or grown != expected:
        raise ValueError('Invalid zombie slot reservation counts')
    path = root / 'client1/host-stages-client.csv'
    if path.is_symlink() or not path.is_file():
        raise ValueError('Missing owned zombie registration timings')
    with path.open(newline='') as stream:
        calls = 0
        pending = []
        for row in csv.DictReader(stream):
            kind = row['stage']
            if kind not in ('zombie_fresh', 'zombie_reuse', 'character_callbacks', 'zombie_callbacks'):
                continue
            a, b = int(row['start_ns']), int(row['end_ns'])
            if kind in ('zombie_fresh', 'zombie_reuse'):
                if pending:
                    raise ValueError('Incomplete zombie slot registration')
                if kind == 'zombie_fresh':
                    calls += 1
                    start, end = a, b
                    pending = ['zombie_callbacks', 'character_callbacks']
            else:
                if not pending or pending.pop() != kind or not start <= a <= b <= end:
                    raise ValueError('Zombie registration outside fresh creation')
                start = b
        if pending or calls != created:
            raise ValueError('Missing zombie slot registration evidence')
    return dict(mode=mode, created=created, reservations=grown)


def _animal_trial(root, selection, text, server_text):
    """Match both arms to real, nonempty client probes in a restored world."""
    options = selection['options']
    arm = options.get('animal_trial')
    entry = re.findall(re.escape(MARKER) + r'ANIMAL_ENTRY mode=(\w+) wall=(\d+) cpu=(\d+) bytes=(\d+) keys=([a-z,]+)\s*$', text, re.M)
    ready = re.findall(re.escape(MARKER) + r'ANIMAL_READY mode=(\w+) keys=([a-z,]+)\s*$', text, re.M)
    cohorts = re.findall(re.escape(MARKER) + r'COHORT kind=(\w+) x=(\d+) y=(\d+) car=([\d.]+)\s*$', server_text, re.M)
    actors = re.findall(re.escape(MARKER) + r'ACTORS seenPost=(\d+) seenEvent=(\d+) samples=(\d+)\s*$', text, re.M)
    path = root / 'client1/actors.csv'
    if any(MARKER + m in server_text for m in ('ANIMAL_ENTRY ', 'ANIMAL_READY ', 'ACTORS ')) or MARKER + 'COHORT ' in text:
        raise ValueError('Actor trial ran on the wrong side')
    if not arm:
        if path.exists() or MARKER + 'COHORT ' in server_text or any(
                MARKER + m in text for m in ('ANIMAL_ENTRY ', 'ANIMAL_READY ', 'ACTORS ')):
            raise ValueError('Unrequested actor experiment')
        return None
    if not options.get('world_template') or len(entry) != 1 or len(actors) != 1 or entry[0][0] != arm or ready != [(arm, entry[0][4])]:
        raise ValueError('Incomplete animal entry or actor evidence')
    _, wall, cpu, allocated, keys = entry[0]
    observed = keys.split(',')
    if observed != sorted(set(observed)) or '' in observed or int(wall) <= 0:
        raise ValueError('Invalid native animal definitions or timing')
    begin = text.find(MARKER + 'CLOCK side=client event=begin ')
    if not (text.index(MARKER + 'ANIMAL_ENTRY ') < text.index(MARKER + 'ANIMAL_READY ') < begin):
        raise ValueError('Entry preparation must precede capture')
    expected = [('hen', 10534), ('ewe', 10399), ('cow', 10259)] if options.get('animal_encounters') else []
    if [(kind, int(y)) for kind, x, y, car in cohorts] != expected:
        raise ValueError('Controlled animal exposure differs')
    packets = _encounter_packets(root / 'client1', cohorts) if expected else []
    if path.is_symlink() or not path.is_file():
        raise ValueError('Missing owned client actor timings')
    counts = dict(animation=0, event=0)
    detail = set()
    with path.open(newline='') as stream:
        for row in csv.DictReader(stream):
            flags = int(row['flags'])
            cost = int(row['wall'])
            children = [int(row[k]) for k in ('action', 'model', 'bones', 'callback')]
            if (not 0 <= flags <= 63 or min(children) < 0 or max(children) > cost
                    or int(row['calls']) < 0 or (flags & 32 and (flags & 30 or any(children[:3])))
                    or (not flags & 32 and (children[3] or int(row['calls'])))):
                raise ValueError('Invalid actor span')
            counts['event' if flags & 32 else 'animation'] += 1
            if flags & 1:
                if any(children) or int(row['calls']):
                    raise ValueError('Reference span contains detailed actor timings')
            elif flags & 32:
                if int(row['calls']) > 0 and row['source'] and children[3] > 0:
                    detail.add('callback')
            else:
                detail.update(k for k in ('action', 'model', 'bones') if int(row[k]) > 0)
    if detail != {'action', 'model', 'bones', 'callback'}:
        raise ValueError('Missing animation or OnZombieUpdate detail')
    post, events, samples = map(int, actors[0])
    if not all(counts.values()) or sum(counts.values()) != samples or counts['animation'] > post or counts['event'] > events:
        raise ValueError('Incomplete sampled actor workload')
    return dict(mode=arm, entry_wall_ns=int(wall), entry_cpu_ns=int(cpu), allocated_bytes=int(allocated),
                animation_keys=observed, controlled_encounters=[c[0] for c in cohorts], samples=counts,
                first_packets=packets)


def _check_drive_camera(text, sample_count):
    """Catch transient resizes and zoom exceptions even if the Lua tick continued."""
    marker = re.escape(MARKER)
    capture = text.partition(MARKER + 'CLOCK side=client event=begin ')[2]
    capture = capture.partition(MARKER + 'CLOCK side=client event=finish ')[0]
    if 'Screen resolution changed from ' in capture or 'Maximum zoom changed' in capture:
        raise ValueError('Host viewport or maximum zoom changed during capture')
    initial = re.findall(marker + r'BEGIN side=client [^\r\n]*? zoom=(\S+)', capture)
    zooms = re.findall(marker + r'SAMPLE t=\d+ phase=driving [^\r\n]*? zoom=(\S+)', text)
    if len(initial) != 1 or len(zooms) != sample_count or not zooms:
        raise ValueError('Missing Host driving zoom measurements')
    expected = float(initial[0])
    if not math.isfinite(expected) or expected <= 0 or any(
            not math.isclose(float(z), expected, rel_tol=0, abs_tol=.001) for z in zooms):
        raise ValueError('Inconsistent Host driving zoom')
    return expected


def verify(root, selection, catalog):
    root = Path(root)
    text = (root / 'client1-launch.log').read_text(errors='replace')
    server_text = (root / 'server-launch.log').read_text(errors='replace')
    issues, evidence = [], {'timing': {}, 'motion': {}, 'trace': {}}
    partial = MARKER + 'PARTIAL ' + CASE + ' client1' in text
    traffic = host_motion.traffic(selection['options'])
    # Old native snapshots predate route/traffic receipts. They cannot represent a short drive.
    route_recorded = (partial or 'driving_traffic' in selection['options']
                      or MARKER + 'TRAFFIC ' in text + server_text or MARKER + 'ROUTE ' in text)
    if route_recorded:
        try:
            host_motion.check_traffic(traffic, text, server_text)
            evidence['traffic'] = traffic
        except ValueError as exc:
            issues.append(str(exc))
    try:
        grid = _grid_probe(root, selection, text, server_text)
        if grid:
            evidence['grid_probe'] = grid
    except (OSError, ValueError, TypeError, KeyError, csv.Error) as exc:
        issues.append('Invalid Host grid probe: ' + str(exc))
    try:
        costs = host_costs.verify(root / 'client1', selection['options'], text, server_text)
        if costs:
            evidence['cost_probe'] = costs
    except (OSError, ValueError, TypeError, KeyError, csv.Error) as exc:
        issues.append('Invalid Host chunk or key costs: ' + str(exc))
    try:
        items = host_map_items.verify(root / 'client1', selection['options'], text, server_text)
        if items:
            evidence['map_items'] = items
    except (OSError, ValueError, TypeError, KeyError, csv.Error) as exc:
        issues.append('Invalid Host map item timings: ' + str(exc))
    try:
        slots = _slot_trial(root, selection, text, server_text)
        if slots:
            evidence['zombie_slot_trial'] = slots
        actor = _animal_trial(root, selection, text, server_text)
        if actor:
            evidence['animal_trial'] = actor
    except (OSError, ValueError, TypeError, KeyError, csv.Error) as exc:
        issues.append('Invalid Host actor trial: ' + str(exc))
    try:
        trial = fridge_trial.verify(root, selection, text, server_text)
        if trial:
            evidence['fridge_trial'] = trial
    except (ValueError, OSError) as exc:
        issues.append(str(exc))
    if not complete(selection, 'client1', text) or MARKER + 'FAIL ' in text + server_text:
        issues.append('Missing successful owned Host driving completion')
    if selection['options'].get('driving_seed'):
        try:
            evidence['start'] = _start(server_text, 'SEED')
            _check_saved_actor(root / 'client1', evidence['start'])
            if (MARKER + 'SEED_READY token=' + evidence['start']['token']) not in text:
                raise ValueError('Missing client seed ownership acknowledgement')
            if 'CLOCK side=' in text + server_text or MARKER + 'SAMPLE ' in text:
                raise ValueError('Seed unexpectedly started a driving capture')
        except (ValueError, KeyError, OSError, sqlite3.Error) as exc:
            issues.append(str(exc))
        return dict(issues=issues, evidence=evidence, outcomes=[dict(actor='client1', case=CASE,
            status='failed' if issues else 'passed', reason='; '.join(issues))])
    if selection['options'].get('world_template'):
        try:
            _, expected, _ = _seed(selection)
            restored = _start(server_text, 'RESTORED')
            template_cache = Path(selection['options']['world_template']) / 'state/client1'
            if ('server was reset, deleting Multiplayer/' in text
                    or _reset_id(root / 'client1') != _reset_id(template_cache)):
                raise ValueError('Host discarded the restored client cache')
            release = MARKER + 'DRIVER_RELEASED token=' + expected['token']
            if any(log.count(release) != 1 for log in (text, server_text)):
                raise ValueError('Missing confirmation that parked driver protection ended')
            if restored != expected or MARKER + 'RESTORE_READY token=' + expected['token'] not in text:
                raise ValueError('Restored driving identity/state differs from sealed seed')
            evidence['start'] = restored
        except (OSError, ValueError, KeyError, TypeError) as exc:
            issues.append(str(exc))
    samples = re.findall(re.escape(MARKER) + r'SAMPLE t=(\d+) phase=driving vehicle=(-?\d+) driver=(-?\d+) pos=([-+\d.eE]+),([-+\d.eE]+) speed=([-+\d.eE]+)', text)
    if samples:
        points = [(float(r[3]), float(r[4]), abs(float(r[5]))) for r in samples]
        distance = points[0][1] - points[-1][1]
        max_speed = max(p[2] for p in points)
        evidence['motion'] = dict(northbound_distance=distance, max_speed_kmh=max_speed,
            vehicle_ids=sorted({r[1] for r in samples}), driver_ids=sorted({r[2] for r in samples}))
        if (distance < (50 if partial else 450) or max_speed < 30 or len({r[1:3] for r in samples}) != 1
                or any(not math.isfinite(n) for row in points for n in row)):
            issues.append('Missing consistent sports-car moving workload')
    else:
        issues.append('Missing native driving samples')
    ready = re.findall(re.escape(MARKER) + r'NAVIGATOR ready=true t=(\d+) wait_ms=(\d+)', text)
    scenes = re.findall(re.escape(MARKER) + r'SCENE t=(\d+) phase=driving ([^\r\n]*)', text)
    try:
        evidence['motion']['zoom'] = _check_drive_camera(text, len(samples))
    except ValueError as exc:
        issues.append('Invalid Host zoom or viewport: ' + str(exc))
    # Scene and driver sample are emitted from the same tick, using the same clock.
    sample_times = {r[0] for r in samples}
    begin = re.search(re.escape(MARKER) + r'CLOCK side=client event=begin before_ns=\d+ wall_ms=(\d+)', text)
    if (len(ready) != 1 or not begin or not samples or not scenes
            or not int(ready[0][0]) <= int(begin[1]) <= int(samples[0][0])
            or int(ready[0][1]) < 2000
            or any(t not in sample_times or 'navigatorReady=true' not in row.split() for t, row in scenes)):
        issues.append('Missing sustained Navigator readiness before and during Host drive')
    else:
        evidence['navigator'] = dict(ready_ms=int(ready[0][0]), wait_ms=int(ready[0][1]), driving_scenes=len(scenes))
    if selection['options'].get('lighting_probe'):
        try:
            evidence['lighting'] = _lighting(root / 'client1', text)
        except (OSError, KeyError, TypeError, ValueError, csv.Error) as exc:
            issues.append('Invalid Host lighting probe: ' + str(exc))
    packet_points = {}
    for side, log in [('client', text), ('server', server_text)]:
        anchors = host_motion.clock_anchors(log, side)
        if [a[0] for a in anchors] != ['begin', 'phase-2', 'phase-3', 'phase-4', 'finish']:
            issues.append('Missing ordered ' + side + ' monotonic/wall anchors')
        path = root / 'client1' / ('host-drive-' + side + '.csv')
        rows = []
        if path.is_file() and not path.is_symlink():
            with path.open() as stream:
                rows = list(csv.DictReader(stream))
        stats = {}
        for channel in (('game', 'game_interval', 'world', 'swap', 'tick') if side == 'client' else ('world', 'tick')):
            intervals = [(int(r['end_ns']) - int(r['start_ns'])) / 1e6 for r in rows
                         if r['channel'] == channel and r['phase'] == '2']
            ordered = sorted(intervals)
            if len(intervals) < 10 or any(i < 0 for i in intervals):
                issues.append('Missing measured ' + side + ' ' + channel + ' timing boundaries')
            if ordered:
                stats[channel] = dict(p50_ms=ordered[len(ordered)//2], p99_ms=ordered[min(len(ordered)-1,int(len(ordered)*.99))], max_ms=max(ordered))
        evidence['timing'][side] = dict(path=str(path), channels=stats, clock_anchors=anchors)
        evidence['timing'][side].update(_capture_files(path.parent, side, log, rows, issues))
        if side == 'client':
            try:
                evidence['timing'][side]['cycle_costs'] = _cycle_costs(rows)
            except (KeyError, TypeError, ValueError) as exc:
                issues.append('Invalid client cycle costs: ' + str(exc))
        stages = evidence['timing'][side]['driving_stages']
        if ('chunk_main_load' in stages) != (side == 'client' and bool(selection['options'].get('grid_probe'))):
            issues.append('Missing or unrequested native grid probe on ' + side)
        # Earlier client traces timed the same callbacks without reserving
        # slots. Only the explicit receipt above identifies a slot trial.
        if side == 'server' and 'zombie_callbacks' in stages:
            issues.append('Unexpected server zombie registration probe')
        if side == 'client' and selection['options'].get('zombie_slot_trial') and 'zombie_callbacks' not in stages:
            issues.append('Missing client zombie registration probe')
        detail = selection['options'].get('render_detail') and side == 'client'
        if not detail and ({'ui_frame', 'ui_require', *TILE_PASSES} & stages.keys()):
            issues.append('Unrequested render detail on ' + side)
        if selection['options'].get('render_probe') and side == 'client':
            try:
                if not {'cull_zombies', 'translucent', 'floor'} <= stages.keys():
                    raise ValueError('Missing scene cull, translucent or floor passes')
                motion = [r for r in rows if r['channel'] == 'game_interval' and r['phase'] == '2']
                with (path.parent / 'host-stages-client.csv').open(newline='') as stream:
                    start, end = int(motion[0]['start_ns']), int(motion[-1]['end_ns'])
                    evidence['ui_passes'] = _render_passes(csv.DictReader(stream), start, end)
                    if detail:
                        stream.seek(0)
                        evidence['render_detail'] = _render_detail(csv.DictReader(stream), start, end)
            except (OSError, ValueError, KeyError, TypeError, IndexError, AttributeError, csv.Error) as exc:
                issues.append('Invalid Host render probe: ' + str(exc))
        elif {'ui_lua', 'cull_zombies', 'translucent', 'floor', 'fog'} & stages.keys():
            issues.append('Unrequested render probe on ' + side)
        trace = root / 'client1/Logs/PZToolkitVehicleTrace' / side / 'vehicle-sync.log'
        content = trace.read_text(errors='replace') if trace.is_file() and not trace.is_symlink() else ''
        sessions = re.findall(r'event=session state=(active|off)', content)
        if sessions != ['active', 'off']:
            issues.append('Missing acknowledged ' + side + ' vehicle trace activation and stop')
        events = sorted(set(re.findall(r'side=' + side + r' event=(\w+)', content)))
        expected = 'send' if side == 'client' else 'receiveServer'
        from .vehicle_diagnostics_drive import TRACE, PACKET
        accepted = []
        if samples:
            low, high = int(samples[0][0]), int(samples[-1][0])
            vehicle, driver = samples[0][1:3]
            if side == 'client' and route_recorded:
                try:
                    evidence['motion'].update(host_motion.route(
                        text, rows, content, vehicle, driver, partial=partial,
                        encounters=selection['options'].get('animal_encounters', False)))
                except (KeyError, ValueError, TypeError) as exc:
                    issues.append('Invalid Host route evidence: ' + str(exc))
            for match in TRACE.finditer(content):
                point = PACKET.search(match[12])
                if (match[2] == side and match[3] == expected and match[4] == vehicle
                        and match[6] == driver and match[7] == driver and point
                        and low <= int(match[1]) <= high
                        and (side == 'client' and match[5] == driver
                             or side == 'server' and 'allowed=true' in match[12].split())):
                    accepted.append((int(match[1]), float(point[1]), float(point[2])))
        packet_points[side] = accepted
        span = max((math.dist(a[1:], b[1:]) for a in accepted for b in accepted), default=0)
        if expected not in events or span < 50:
            issues.append('Missing moving owned and authorized ' + side + ' physics trace events')
        evidence['trace'][side] = dict(path=str(trace), events=events, moving_packet_span=span)
    paired = any(abs(a[0]-b[0]) <= 2500 and math.dist(a[1:], b[1:]) <= 3
                 for a in packet_points.get('client', []) for b in packet_points.get('server', []))
    if not paired:
        issues.append('Missing correlated client/server moving physics packets')
    evidence['limits'] = ['Single local menu Host; capture is instrumented and is not an FPS comparison.',
        'World-update scopes are inclusive; swap intervals are renderer endpoints, not presentation timestamps.',
        'Cross-process timing uses wall-clock brackets; each JVM monotonic clock is retained separately.',
        'Native population with respawn off and migration on.']
    if traffic == 'controlled':
        evidence['limits'].append('Controlled traffic disables random cars and associated road stories, '
                                  'including their extra zombies. Compare only with the same traffic profile.')
    if partial:
        evidence['limits'].append('Partial workload. Compare only matching distance windows before contact.')
    if route_recorded:
        evidence['limits'].append('The primary window requires high entry and mean speed and at least 95% '
                                  'whole-swap coverage. LocalCollide only detects observed collision authority. '
                                  'Use only matching sustained sectors for a high-speed comparison. '
                                  'Signal counts describe intervals with observations, not unique hits or applied forces.')
    if selection['options'].get('cost_probe'):
        evidence['limits'].append('Rebuild clocks are sampled elapsed time inside native loads. Key CPU is nested in zombie packets.')
    if selection['options'].get('map_item_probe'):
        evidence['limits'].append('Neighbour CPU is inside map parse and placement. Only unique item matches identify a producer.')
    if selection['options'].get('animal_trial'):
        evidence['limits'].append('Actor samples measure elapsed time. Model and bone spans can overlap.')
    if selection['options'].get('grid_probe'):
        evidence['limits'].append('LoadGridsquare listener times cover sampled squares across the capture. They are included in event wall time.')
    if selection['options'].get('animal_encounters'):
        evidence['limits'].append('Controlled 465-tile drive with server-added animals. First use is matched by kind and position, not entity ID.')
    return dict(issues=issues, evidence=evidence, outcomes=[dict(actor='client1', case=CASE,
        status='failed' if issues else 'captured', reason='; '.join(issues),
        outcome=dict(partialCoverage=partial, traffic=traffic))])
