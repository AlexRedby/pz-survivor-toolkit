"""One owned, populated menu-Host sports-car capture on the Muldraugh route."""
from pathlib import Path
import csv
import math
import os
import re
import shutil
import zipfile
from .. import preparation_process

MARKER = '[HOST_DRIVE] '
CASE = 'driving-muldraugh'


def validate(selection):
    if (selection['cases'] != [CASE] or selection['kind'] != 'mp' or selection['mode'] != 'toolkit'
            or selection['clients'] != 1 or selection['languages'] != ['EN']
            or not {'ZombieBuddy', 'PZToolkitJavaPatches', 'PZSurvivorToolkit', 'Navigator'} <= set(selection['mods'])
            or not selection.get('resources', {}).get('exclusive')
            or selection['options'].get('mp_host') is not True or selection['options'].get('world_template')):
        raise ValueError('Muldraugh pilot requires a fresh exclusive one-client EN menu Host with Toolkit Java patches and Navigator')


def sources(project, selection):
    root = Path(project) / 'tests/native_queue'
    return [*sorted((root / 'vehicle-diagnostics/host-driving').glob('*')),
            root / 'vehicle-lights/shared/VehicleLightsFixture.lua',
            root / 'optimizer-benchmark/java/ApproachClearance.java',
            root / 'optimizer-benchmark/ApproachLane.lua',
            *sorted((root / 'startup').rglob('*.lua')), Path(__file__),
            Path(__file__).with_name('vehicle_diagnostics_drive.py')]


def environment(selection, role, cache):
    return {'PZ_HOST_DRIVE_CACHE': Path(cache)} if role in ('client1', 'server') else {}


def stage(project, output, game, jdk, selection, locations, runtime):
    validate(selection)
    project, output, game, jdk = map(Path, (project, output, game, jdk))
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
        (cache / 'host-drive-owned.txt').write_text(CASE + '\n')
        mod = cache / 'mods/HostDrivingFixture/42'
        jar = mod / 'media/java/HostDrivingFixture.jar'; jar.parent.mkdir(parents=True)
        with zipfile.ZipFile(jar, 'x', zipfile.ZIP_DEFLATED) as archive:
            for source in sorted(classes.rglob('*.class')):
                archive.write(source, source.relative_to(classes).as_posix())
        (mod / 'mod.info').write_text('name=Disposable Host driving capture\nid=HostDrivingFixture\n'
            'versionMin=42.22\nrequire=\\ZombieBuddy\njavaPkgName=net.alexredby.hostdrivefixture\n'
            'javaJarFile=media/java/HostDrivingFixture.jar\n')
        settings.setdefault('env', {}).update({k: str(v) for k, v in environment(selection, role, cache).items()})
    runtime.setdefault('fixture', {}).update(mods=['HostDrivingFixture'],
        server_ready='[STARTUP_TEST] SERVER_READY', failure_markers=[MARKER + 'FAIL '],
        sandbox=dict(Zombies=3, ZombieRespawn=4, ZombieMigrate=True, ZombieConfig=dict(
            PopulationMultiplier=1.2, PopulationStartMultiplier=1.5, PopulationPeakMultiplier=2.0,
            PopulationPeakDay=28, RespawnHours=0, RespawnUnseenHours=0, RespawnMultiplier=0, RedistributeHours=12)))


def complete(selection, role, text):
    return role == 'client1' and text.count(MARKER + 'COMPLETE ' + CASE + ' client1') == 1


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

    path = cache / f'host-stages-{side}.csv'
    counts = {}
    total = 0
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
    return dict(jfr_bytes=size, stage_rows=total, driving_stages=counts)


def verify(root, selection, catalog):
    root = Path(root)
    text = (root / 'client1-launch.log').read_text(errors='replace')
    server_text = (root / 'server-launch.log').read_text(errors='replace')
    issues, evidence = [], {'timing': {}, 'motion': {}, 'trace': {}}
    if not complete(selection, 'client1', text) or MARKER + 'FAIL ' in text + server_text:
        issues.append('Missing successful owned Host driving completion')
    samples = re.findall(re.escape(MARKER) + r'SAMPLE t=(\d+) phase=driving vehicle=(-?\d+) driver=(-?\d+) pos=([-+\d.eE]+),([-+\d.eE]+) speed=([-+\d.eE]+)', text)
    if samples:
        points = [(float(r[3]), float(r[4]), abs(float(r[5]))) for r in samples]
        distance = points[0][1] - points[-1][1]
        max_speed = max(p[2] for p in points)
        evidence['motion'] = dict(northbound_distance=distance, max_speed_kmh=max_speed,
            vehicle_ids=sorted({r[1] for r in samples}), driver_ids=sorted({r[2] for r in samples}))
        if (distance < 450 or max_speed < 30 or len({r[1:3] for r in samples}) != 1
                or any(not math.isfinite(n) for row in points for n in row)):
            issues.append('Missing consistent sports-car moving workload')
    else:
        issues.append('Missing native driving samples')
    ready = re.findall(re.escape(MARKER) + r'NAVIGATOR ready=true t=(\d+) wait_ms=(\d+)', text)
    scenes = re.findall(re.escape(MARKER) + r'SCENE t=(\d+) phase=driving ([^\r\n]*)', text)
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
    packet_points = {}
    for side, log in [('client', text), ('server', server_text)]:
        anchors = re.findall(re.escape(MARKER) + r'CLOCK side=' + side
            + r' event=(\S+) before_ns=(\d+) wall_ms=(\d+) after_ns=(\d+) pid=(\d+) thread=(\d+)', log)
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
        'Native Extinction population is enabled with respawn off and migration on; no zombies or traffic are spawned or removed for the route.']
    return dict(issues=issues, evidence=evidence, outcomes=[dict(actor='client1', case=CASE,
        status='failed' if issues else 'captured', reason='; '.join(issues))])
