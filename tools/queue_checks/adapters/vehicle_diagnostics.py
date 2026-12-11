"""Menu-Host diagnostics controls, correlated acknowledgements and real trace files."""
from pathlib import Path
import re
import shutil

MARKER = '[VEHICLE_DIAGNOSTICS] '
MODS = ['ZombieBuddy', 'PZToolkitJavaPatches', 'PZSurvivorToolkit']
CHECKS = ['initial-off', 'host-ack-active', 'native-driver-authority',
          'recording-survives-close', 'reopen-active', 'host-ack-off', 'reopen-off']
SHOTS = ['vehicle-diagnostics-active.png', 'vehicle-diagnostics-off.png']


def definitions():
    return {'vehicle-diagnostics': {'status': 'ready', 'clients': 1, 'default_mods': MODS,
        'cases': [{'id': 'driving-muldraugh', 'producer': 'fixture', 'capability': 'capture',
                   'kinds': ['mp'], 'languages': ['EN'], 'modes': ['toolkit']},
                  {'id': 'controls', 'producer': 'fixture', 'capability': 'effect',
                   'kinds': ['mp'], 'languages': ['EN', 'RU'], 'modes': ['toolkit']},
                  {'id': 'driving-vva', 'clients': 2, 'producer': 'fixture', 'capability': 'capture',
                   'kinds': ['mp'], 'languages': ['EN', 'RU'], 'modes': ['toolkit']}]}}


def environment(selection, role, cache):
    if selection['cases'] == ['driving-muldraugh']:
        from . import host_driving
        return host_driving.environment(selection, role, cache)
    if selection['cases'] == ['driving-vva'] and role in ('client1', 'client2'):
        return {'PZ_LIGHTS_TEST_CACHE': Path(cache)}
    return {}


def validate(selection):
    if selection['cases'] == ['driving-muldraugh']:
        from . import host_driving
        return host_driving.validate(selection)
    if selection['cases'] == ['driving-vva']:
        required = set(MODS) | {'VanillaVehiclesAnimated', 'AnimatedVehiclePartsFix'}
        if (selection['kind'] != 'mp' or selection['mode'] != 'toolkit' or selection['clients'] != 2
                or selection['languages'] != ['EN', 'RU'] or not required <= set(selection['mods'])
                or selection['options'].get('mp_host') is not True or selection['options'].get('world_template')):
            raise ValueError('Driving and VVA checks require a fresh two-client menu Host with the selected vehicle mods')
        return
    if (selection['cases'] != ['controls'] or selection['kind'] != 'mp'
            or selection['mode'] != 'toolkit' or selection['clients'] != 1
            or selection['languages'] not in (['EN'], ['RU'])
            or not set(MODS) <= set(selection['mods'])
            or selection.get('options', {}).get('mp_host') is not True
            or selection.get('options', {}).get('world_template')):
        raise ValueError('Vehicle diagnostics requires fresh menu Host, one client and Toolkit Java patches')


def sources(project, selection):
    if selection['cases'] == ['driving-muldraugh']:
        from . import host_driving
        return host_driving.sources(project, selection)
    base = Path(project) / 'tests/native_queue'
    inputs = sorted((base / 'vehicle-diagnostics').rglob('*.lua')) + sorted((base / 'startup').rglob('*.lua'))
    if selection['cases'] == ['driving-vva']:
        inputs += [base / 'vehicle-lights/Main.java', base / 'vehicle-lights/shared/VehicleLightsFixture.lua',
                   *sorted((base / 'vehicle-diagnostics').glob('*.java')),
                   Path(__file__).with_name('vehicle_lights.py'), Path(__file__).with_name('vehicle_diagnostics_drive.py'),
                   Path(__file__).with_name('vehicle_vva_views.py')]
    return inputs


def stage(project, output, game, jdk, selection, locations, runtime):
    if selection['cases'] == ['driving-muldraugh']:
        from . import host_driving
        return host_driving.stage(project, output, game, jdk, selection, locations, runtime)
    validate(selection)
    driving = selection['cases'] == ['driving-vva']
    fixtures = Path(project) / 'tests/native_queue'
    if driving:
        from .vehicle_lights import stage_helper
        stage_helper(project, output, game, jdk, runtime, sorted((fixtures / 'vehicle-diagnostics').glob('*.java')))
        ini = Path(output) / 'server/Server/queue-smoke.ini'
        ini.write_text(ini.read_text().replace('SpawnPoint=10835,10144,0', 'SpawnPoint=10640,10144,0'))
        runtime.setdefault('fixture', {})['mods'] = ['VehicleLightsFixture']
        for role in runtime['roles'].values():
            (Path(role['cache']) / 'vva-driving-test.txt').write_text('driving-vva\n')
    for role in runtime['roles']:
        target = Path(output) / role / 'mods/ActionQueueTest/42/media/lua'
        for side, name in [('client', 'ZZStartup.lua'), ('server', 'ZZStartupServer.lua')]:
            source = fixtures / 'startup' / side / name
            if driving:
                (target / side / name).write_text(source.read_text().replace('posX=10835,posY=10144', 'posX=10640,posY=10144'))
            else:
                shutil.copy2(source, target / side / name)
        if driving:
            shutil.copy2(fixtures / 'vehicle-lights/shared/VehicleLightsFixture.lua', target / 'shared')
            settings = runtime['roles'][role]
            settings.setdefault('env', {}).update({k: str(v) for k, v in environment(selection, role, settings['cache']).items()})
    runtime.setdefault('fixture', {}).update(server_ready='[STARTUP_TEST] SERVER_READY',
                                            failure_markers=[MARKER + 'FAIL '])


def complete(selection, role, text):
    if selection['cases'] == ['driving-muldraugh']:
        from . import host_driving
        return host_driving.complete(selection, role, text)
    if selection['cases'] == ['driving-vva']:
        return text.count(MARKER + 'COMPLETE driving-vva ' + role) == 1
    return role == 'client1' and len(re.findall(re.escape(MARKER) + r'COMPLETE controls\s*$', text, re.M)) == 1


def _streaming(root):
    server = (root / 'server-launch.log').read_text(errors='replace')
    issues, evidence = [], {}
    pattern = re.escape(MARKER) + r'STREAM (before|retained|reloaded|cleanup) sql=(\d+) token=(\S+) ([^\r\n]+)'
    rows = re.findall(pattern, server)
    if ([r[0] for r in rows] != ['before', 'retained', 'reloaded', 'cleanup']
            or len({(r[1], r[2]) for r in rows}) != 1):
        return ['Missing ordered client streaming, server retention and pickup cleanup'], evidence
    before, retained, returned, cleanup = [dict(re.findall(r'(\w+)=(\S+)', r[3])) for r in rows]
    net = before.get('net')
    if (not net or before.get('engine') != 'true'
            or retained != dict(net=net, bothAway='true', chunkPresent='true', dbLoaded='true', engine='true')
            or returned != dict(net=net, engine='true', sameAuthority='true')
            or cleanup.get('bothRestored') != 'true'):
        issues.append('Missing running Host authority while its clients stream the pickup')
    token = rows[0][2]
    evidence.update(token=token, sql_id=rows[0][1], original=before, reloaded=returned, departure=retained)
    for role in ('client1', 'client2'):
        log = (root / (role+'-launch.log')).read_text(errors='replace')
        away = MARKER + f'STREAM away role={role} token={token} squareAbsent=true vehicleAbsent=true'
        back = MARKER + f'STREAM return role={role} token={token} net={returned.get("net")} engine=true newInstance=true'
        if log.count(away) != 1 or log.count(back) != 1 or log.index(away) > log.index(back):
            issues.append('Missing fresh client vehicle after confirmed chunk absence on ' + role)
    return issues, evidence


def _driving_report(root, selection):
    from . import vehicle_diagnostics_drive, vehicle_vva_views
    issues, stream = _streaming(root)
    evidence = {'streaming': stream}
    for key, check in [('diagnostics', vehicle_diagnostics_drive.verify), ('visuals', vehicle_vva_views.verify_views)]:
        result = check(root)
        issues.extend(result['issues'])
        evidence[key] = result['evidence']
    for role in ('client1', 'client2'):
        text = (root / (role+'-launch.log')).read_text(errors='replace')
        if not complete(selection, role, text) or MARKER + 'FAIL ' in text:
            issues.append('Combined scenario incomplete on ' + role)
    return {'issues': issues, 'evidence': evidence, 'outcomes': [
        {'actor': role, 'case': 'driving-vva', 'status': 'failed' if issues else 'captured',
         'reason': '; '.join(issues)} for role in ('client1', 'client2')]}


def verify(root, selection, catalog):
    if selection['cases'] == ['driving-muldraugh']:
        from . import host_driving
        return host_driving.verify(root, selection, catalog)
    root = Path(root)
    if selection['cases'] == ['driving-vva']:
        return _driving_report(root, selection)
    text = (root / 'client1-launch.log').read_text(errors='replace')
    server = (root / 'server-launch.log').read_text(errors='replace')
    issues = []
    checks = re.findall(re.escape(MARKER) + r'PASS (\S+)', text)
    if checks != CHECKS or not complete(selection, 'client1', text) or MARKER + 'FAIL ' in text + server:
        issues.append('Missing ordered diagnostics controls assertions')
    spawns = re.findall(re.escape(MARKER) + r'SPAWN id=(-?\d+)', server)
    authority = re.findall(re.escape(MARKER) + r'AUTHORITY state=(active|off) id=(-?\d+) driver=(\d+)', server)
    vehicle = spawns[0] if len(spawns) == 1 else None
    if (vehicle is None or [row[0] for row in authority] != ['active', 'off']
            or any(row[1] != vehicle for row in authority)
            or len({row[2] for row in authority}) != 1):
        issues.append('Missing authoritative occupied vehicle active/off observations')
    paths, counts = {}, {}
    for side in ('client', 'server'):
        # A menu-Host child intentionally shares client1 cachedir; role directories separate logs.
        expected = root / 'client1/Logs/PZToolkitVehicleTrace' / side / 'vehicle-sync.log'
        recorded = re.findall(re.escape(MARKER + 'PATH ' + side + '=') + r'([^\r\n]+)', text)
        if recorded != [str(expected)]:
            issues.append('Incorrect isolated ' + side + ' trace path')
        paths[side] = str(expected)
        if not expected.is_file() or expected.is_symlink():
            issues.append('Missing ' + side + ' trace file'); continue
        trace = expected.read_text(errors='replace')
        sessions = re.findall(r'\[VEHICLE_SYNC\] t=\d+ event=session state=(active|off)', trace)
        samples = re.findall(r'\[VEHICLE_SYNC\] t=\d+ side=' + side
                             + r' event=(\w+) vehicle=(-?\d+) local=-?\d+ driver=(\d+) ', trace)
        counts[side] = len(samples)
        if sessions != ['active', 'off'] or not trace.rstrip().endswith('event=session state=off'):
            issues.append('Missing explicit ' + side + ' recording start/stop')
        driver = authority[0][2] if authority else None
        if not samples or any(row[1] != vehicle or row[2] != driver for row in samples):
            issues.append('Missing real occupied ' + side + ' vehicle samples')
    for name in SHOTS:
        if not (root / 'client1/Screenshots' / name).is_file():
            issues.append('Missing diagnostics screenshot: ' + name)
    return {'issues': issues, 'outcomes': [{'actor': 'client1', 'case': 'controls',
        'status': 'failed' if issues else 'passed', 'reason': '; '.join(issues)}],
        'evidence': {'checks': checks, 'trace_paths': paths, 'sample_counts': counts, 'screenshots': SHOTS,
            'limits': ['Native checkbox callbacks and seated Base.CarNormal on one macOS menu Host client; no physical mouse input or remote peer coverage.',
                       'Screenshots require visual inspection; rotation and guest authorization are covered separately by JVM/Lua checks.']}}
