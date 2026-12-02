"""Open-road night capture through the shared native lifecycle; no lighting replacements."""
from pathlib import Path
import json
import math
import os
import re
import shutil
import subprocess
from .. import preparation_process
import zipfile

MARKER = '[VEHICLE_LIGHTS] '
PHASES = ['off', 'original_low', 'original_high', 'low', 'high', 'reverse_low', 'reverse_high', 'restored', 'close_low', 'close_no_spill', 'off_after']
SCALES = ('0.75x', '1x', '1.4x', '2x')


def _dashboard_rows(text):
    return [(match, dict(re.findall(r'(\w+)=([^\s]+)', match.group(2))))
            for match in re.finditer(re.escape(MARKER) + r'DASHBOARD (\S+) ([^\n]*)', text)]


def definitions():
    return {'vehicle-lights': {'status': 'ready', 'clients': 1,
        'default_mods': ['ZombieBuddy', 'PZToolkitJavaPatches', 'PZSurvivorToolkit', 'NepHighBeams', 'ReverseDriveLights'],
        'cases': [{'id': 'road', 'producer': 'fixture', 'capability': 'capture',
                   'kinds': ['sp', 'mp'], 'languages': ['EN'], 'modes': ['toolkit']},
                  {'id': 'pickup-reload', 'producer': 'fixture', 'capability': 'capture',
                   'kinds': ['sp'], 'languages': ['EN'], 'modes': ['toolkit']}],
        'limits': ['dashboard+push+rocker combines sport and truck checks in one isolated road/video lifecycle.',
                   'The night, calendar and power sandbox differs from ordinary inventory and natural-age baselines; no cross-suite shared-session qualification.',
                   'One actual local driver; remote passengers and visual acceptance require separate evidence.']}}


def validate_selection(selection):
    required = set(definitions()['vehicle-lights']['default_mods'])
    if (selection['cases'] not in (['road'], ['pickup-reload']) or selection['kind'] not in ('sp', 'mp')
            or selection['mode'] != 'toolkit' or selection['clients'] != 1
            or selection['languages'] != ['EN'] or not required <= set(selection['mods'])
            or selection.get('options', {}).get('world_template')):
        raise ValueError('Vehicle lights requires one EN client, fresh SP/Host and both light mods')
    if selection['kind'] == 'mp' and not selection.get('options', {}).get('mp_host'):
        raise ValueError('Vehicle lights MP uses native menu Host')
    options = selection['options']
    for key in ('dashboard', 'origins', 'dashboard_compare', 'rotary', 'rocker', 'push', 'lamp_views', 'passenger_proof'):
        if key in options and type(options[key]) is not bool:
            raise ValueError('Vehicle lights ' + key + ' must be boolean')
    if selection['cases'] == ['pickup-reload']:
        if (selection['kind'] != 'sp' or not {'VanillaVehiclesAnimated', 'AnimatedVehiclePartsFix'} <= set(selection['mods'])
                or any(options.get(key) for key in ('mp_host', 'dashboard', 'origins', 'dashboard_compare',
                                                    'rotary', 'rocker', 'push', 'lamp_views', 'passenger_proof'))):
            raise ValueError('Pickup reload requires standalone SP with the VVA and Animated Vehicle Parts Fix models')
        return
    if options.get('lamp_views'):
        if not {'VanillaVehiclesAnimated', 'AnimatedVehiclePartsFix'} <= set(selection['mods']):
            raise ValueError('Lamp views require the selected VVA and Animated Vehicle Parts Fix models')
        if any(options.get(key) for key in ('dashboard', 'origins', 'dashboard_compare', 'rotary', 'rocker', 'push')):
            raise ValueError('Lamp views own the camera, vehicle sequence and forward/reverse inputs')
    if options.get('passenger_proof') and not (options.get('lamp_views') and selection['kind'] == 'mp' and 'RealisticDash' in selection['mods']):
        raise ValueError('Passenger door proof requires RealisticDash and the Host lamp views')
    if any(options.get(key) for key in ('rotary', 'rocker', 'push')):
        if not options.get('dashboard') or 'RealisticDash' not in selection['mods']:
            raise ValueError('Dashboard controls require dashboard=true and RealisticDash')
        if options.get('rotary') and options.get('push'):
            raise ValueError('Rotary and push use different initial vehicles; select a separate road lifecycle')
        if selection['kind'] == 'mp' and options.get('rotary') and options.get('rocker'):
            raise ValueError('Host rotary and rocker require different initial vehicles')
        if options.get('dashboard_compare'):
            raise ValueError('Dashboard controls require the installed integration, not the deferred comparison')
    for key in ('ffmpeg', 'ffprobe'):
        value = options.get(key)
        if not isinstance(value, (str, Path)) or not Path(value).is_absolute():
            raise ValueError('Vehicle lights needs an absolute executable ' + key)


def validate(selection):
    validate_selection(selection)
    if selection['cases'] == ['pickup-reload']:
        return
    for key in ('ffmpeg', 'ffprobe'):
        if not os.access(Path(selection['options'][key]), os.X_OK):
            raise ValueError('Vehicle lights needs an absolute executable ' + key)


def environment(selection, role, cache):
    if selection.get('suite') == 'vehicle-lights' and role == 'client1':
        return {'PZ_LIGHTS_TEST_CACHE': Path(cache)}
    return {}


def sources(project, selection):
    base = Path(project) / 'tests/native_queue'
    extra = ([base / 'vehicle-lights/PickupReloadProbe.java', Path(__file__).with_name('vehicle_pickup_reload.py')]
             if selection['cases'] == ['pickup-reload'] else [Path(selection['options'][key]) for key in ('ffmpeg', 'ffprobe')])
    return [*sorted((base / 'vehicle-lights').rglob('*.lua')), base / 'vehicle-lights/Main.java',
            *sorted((base / 'startup').rglob('*.lua')), *extra]


def stage_helper(project, output, game, jdk, runtime, extra_sources=()):
    classes = Path(output) / 'vehicle-lights-classes'; classes.mkdir()
    preparation_process.run([str(Path(jdk) / 'bin/javac'), '--release', '25', '-cp',
        os.pathsep.join(str(Path(game) / jar) for jar in ('projectzomboid.jar', 'ZombieBuddy.jar')),
        '-d', str(classes), str(Path(project) / 'tests/native_queue/vehicle-lights/Main.java'), *map(str, extra_sources)],
        check=True, capture_output=True, text=True, timeout=60)
    for settings in runtime['roles'].values():
        cache = Path(settings['cache'])
        helper = cache / 'mods/VehicleLightsFixture'; jar = helper / '42/media/java/VehicleLightsFixture.jar'
        jar.parent.mkdir(parents=True)
        with zipfile.ZipFile(jar, 'x', zipfile.ZIP_DEFLATED) as archive:
            for source in sorted(classes.rglob('*.class')):
                archive.write(source, source.relative_to(classes).as_posix())
        (helper / '42/mod.info').write_text('name=Disposable vehicle lighting fixture\nid=VehicleLightsFixture\n'
            'versionMin=42.21\nrequire=\\ZombieBuddy\njavaPkgName=net.alexredby.vehiclelightsfixture\n'
            'javaJarFile=media/java/VehicleLightsFixture.jar\n')


def stage(project, output, game, jdk, selection, locations, runtime):
    from ..native import _lua
    validate(selection)
    pickup = selection['cases'] == ['pickup-reload']
    probes = [Path(project) / 'tests/native_queue/vehicle-lights/PickupReloadProbe.java'] if pickup else []
    stage_helper(project, output, game, jdk, runtime, probes)
    for role, settings in runtime['roles'].items():
        cache = Path(settings['cache']); lua = cache / 'mods/ActionQueueTest/42/media/lua'
        for side, name in [('client', 'ZZStartup.lua'), ('server', 'ZZStartupServer.lua')]:
            text = (Path(project) / 'tests/native_queue/startup' / side / name).read_text()
            # Fresh test-only highway spawn, with grid power off; no live settings touched.
            text = text.replace('posX=10835,posY=10144', 'posX=10640,posY=10144')
            text = text.replace("getSandboxOptions():getOptionByName('Zombies'):setValue(6);", "getSandboxOptions():getOptionByName('ElecShutModifier'):setValue(0);getSandboxOptions():getOptionByName('NightDarkness'):setValue(1);getSandboxOptions():getOptionByName('StartTime'):setValue(8);getSandboxOptions():getOptionByName('StartYear'):setValue(1);getSandboxOptions():getOptionByName('StartMonth'):setValue(7);getSandboxOptions():getOptionByName('StartDay'):setValue(20);getSandboxOptions():getOptionByName('Zombies'):setValue(6);")
            (lua / side / name).write_text(text)
        (lua / 'shared/QueueLightsConfig.lua').write_text('return ' + _lua({
            'directory': str(cache / 'videos'), 'ffmpeg': selection['options'].get('ffmpeg', ''),
            'dashboard': selection['options'].get('dashboard', False),
            'origins': selection['options'].get('origins', False),
            'dashboardCompare': selection['options'].get('dashboard_compare', False),
            'lampViews': selection['options'].get('lamp_views', False),
            'passengerProof': selection['options'].get('passenger_proof', False),
            'rotary': selection['options'].get('rotary', False),
            'rocker': selection['options'].get('rocker', False),
            'push': selection['options'].get('push', False)}) + '\n')
        if role == 'client1':
            if pickup:
                (cache / 'pickup-reload-test.txt').write_text('pickup-reload\n')
            settings.setdefault('env', {}).update(
                {name: str(value) for name, value in environment(selection, role, cache).items()})
    if selection['kind'] == 'mp':
        ini = Path(output) / 'server/Server/queue-smoke.ini'
        ini.write_text(ini.read_text().replace('SpawnPoint=10835,10144,0', 'SpawnPoint=10640,10144,0'))
    runtime.setdefault('fixture', {}).update(mods=['VehicleLightsFixture'],
        server_ready='[STARTUP_TEST] SERVER_READY', failure_markers=[MARKER + 'FAIL ', '[ReverseDriveLights] error:'],
        sandbox={'ElecShutModifier': 0, 'NightDarkness': 1, 'StartTime': 8, 'StartYear': 1, 'StartMonth': 7, 'StartDay': 20})


def complete(selection, role, text):
    return role == 'client1' and text.count(MARKER + 'COMPLETE ' + selection['cases'][0]) == 1


def _lamp_view_issues(root, text, spawned):
    issues = []
    tag = re.escape(MARKER)
    views = re.findall(tag + r'LAMP_VIEW script=(\S+) face=(\w+) view=(\w+) facing=(true|false) popup=(\S+) id=(-?\d+) shot=(\S+) elapsedMs=(\d+) probe=(.+)', text)
    origins = re.findall(tag + r'LAMP_ORIGIN script=(\S+) model=(\S+) face=(\w+) view=(\w+) part=(\w+) active=true error=(\S+)', text)
    models = {'Base.SportsCar': 'VVA_Vehicles_Sport', 'Base.PickUpTruck': 'VVA_Vehicles_Pickup'}
    scenes = [(script, face) for script in models for face in ('front', 'rear')]
    expected = [(script, face, view) for script, face in scenes for view in ('lens', 'beam')]
    if [v[:3] for v in views] != expected:
        issues.append('Missing ordered VVA lamp face and beam views')
    expected_parts = [(script, face, view, 'Headlight' + ('Rear' if face == 'rear' else '') + side)
                      for script, face, view in expected for side in ('Left', 'Right')]
    if [(script, face, view, part) for script, _, face, view, part, _ in origins] != expected_parts:
        issues.append('Missing active lamp footprints for the recorded VVA views')
    for script, model, face, view, part, error in origins:
        try:
            distance = float(error)
        except ValueError:
            distance = math.nan
        if model.removesuffix('_nr') != models.get(script) or not (0 <= distance < 0.002):
            issues.append(f'Unqualified {script} {model} {part} {view} footprint: {error}')
    for script, face, view, facing, popup, identifier, shot, _, probe in views:
        if facing != 'true':
            issues.append(f'Camera does not expose {script} {face}')
        if script == 'Base.SportsCar' and face == 'front' and popup != 'Lights_open/open=true/playing=false/reverse=true/endpoint=true':
            issues.append(f'Raised front lamp pose unverified: {popup}')
        if (script, face) not in scenes:
            continue
        expected_id = dict(spawned).get(str(scenes.index((script, face)) + 1))
        filename = f'vehicle-lamps-{script.removeprefix("Base.")}_{face}_{view}.png'
        if identifier != expected_id or shot != filename or not (root / 'client1/Screenshots' / filename).is_file():
            issues.append('Missing owned lamp capture ' + filename)
        values = json.loads(probe)
        rear = face == 'rear'
        parts = [values['Headlight' + ('Rear' if rear else '') + side] for side in ('Left', 'Right')]
        if (not values['driver'] or not values['headlights'] or not all(p['active'] for p in parts)
                or rear and (values['transmission'] != 'R' or any(p['g'] != 1 or abs(p['distance'] - 12) > .01 for p in parts))):
            issues.append('Inactive forward or reversing light in ' + filename)
    return issues


def verify(root, selection, catalog):
    root = Path(root); text = (root / 'client1-launch.log').read_text(errors='replace')
    if selection['cases'] == ['pickup-reload']:
        from .vehicle_pickup_reload import verify_reload
        return verify_reload(root, text)
    phases = re.findall(re.escape(MARKER) + r'PHASE (\w+) elapsedMs=(\d+) probe=(.+)', text)
    issues = []
    lamp_views = selection['options'].get('lamp_views', False)
    if [row[0] for row in phases] != ([] if lamp_views else PHASES) or not complete(selection, 'client1', text) or MARKER + 'FAIL ' in text:
        issues.append('Missing ordered night road comparison or completion')
    if len(phases) == len(PHASES):
        for name, _, probe in phases:
            value = json.loads(probe)
            if not value['vehicle'] or not value['driver'] or value['battery'] <= 0:
                issues.append('No actual driver/battery at ' + name)
            high = name in ('high', 'original_high', 'reverse_high')
            front = value['HeadlightLeft']
            if abs(front['distance'] - (54 if high else 36)) > .01:
                issues.append('Front range differs at ' + name)
            rear = value['HeadlightRearLeft']; reversing = name.startswith('reverse_')
            if reversing and (value['transmission'] != 'R' or abs(rear['distance'] - 12) > .01 or abs(rear['intensity'] - .3) > .001 or rear['g'] != 1):
                issues.append('Native reverse gear/white beam absent at ' + name)
            if name == 'restored' and (value['transmission'] == 'R' or rear['distance'] != 3 or abs(rear['g'] - .2) > .001):
                issues.append('Rear light restoration absent')
    if not re.search(r'\[VEHICLE_LIGHTS\] ENV time=2(?:\.0+)? nightDarkness=1(?:\.0+)? ', text):
        issues.append('Missing live Pitch Black/time observation')
    if selection['options'].get('rotary'):
        clicks = re.findall(re.escape(MARKER) + r'ROTARY_CLICK (off|low|high) (off|low|high)', text)
        expected = [('off', 'low'), ('low', 'high'), ('high', 'off'), ('off', 'low'), ('low', 'high')]
        if selection['kind'] == 'sp':
            expected += [('off', 'low'), ('low', 'high'), ('high', 'off')] * 4
            for scale in ('0.75x', '1x', '1.4x', '2x'):
                for mode, angle in (('off', 0), ('low', 45), ('high', 90)):
                    if not re.search(re.escape(MARKER + 'DASHBOARD standard_scale_' + scale + '_' + mode)
                                     + r' .*family=standard .*scale=' + re.escape(scale)
                                     + r' .*angle=' + str(angle) + r'(?:\.0)?\s', text):
                        issues.append('Missing standard rotary position ' + scale + ' ' + mode)
        if clicks != expected:
            issues.append('Missing native ISImage rotary OFF/LOW/HIGH/OFF sequence')
    if selection['options'].get('push'):
        expected = [('off', 'low'), ('low', 'high'), ('high', 'off'), ('off', 'low'), ('low', 'high')]
        expected += [('off', 'low'), ('low', 'high'), ('high', 'off')] * len(SCALES)
        views = [(f'sport_scale_{scale}_{prefix}{mode}', scale, mode, pressed)
                 for scale in SCALES for mode in ('off', 'low', 'high')
                 for prefix, pressed in (('', 'false'), ('pressed_', 'true'))]
        dashboards = [(match.group(1), fields) for match, fields in _dashboard_rows(text)
                      if match.group(1).startswith('sport_scale_')]
        push_views = re.findall(re.escape(MARKER) + r'PUSH_VIEW (sport_scale_\S+) pressed=(true|false) ', text)
        if ([name for name, _ in dashboards] != [row[0] for row in views]
                or push_views != [(row[0], row[3]) for row in views]):
            issues.append('Missing ordered sport all-scale press/release views')
        for (name, fields), (expected_name, scale, mode, _) in zip(dashboards, views):
            if (name != expected_name or fields.get('mode') != mode or fields.get('family') != 'sport'
                    or fields.get('scale') != scale or fields.get('integration') != 'true'):
                issues.append('Sport capture actual mode/family/scale differs from label ' + name)
        if re.findall(re.escape(MARKER) + r'PUSH_CLICK (off|low|high) (off|low|high)', text) != expected:
            issues.append('Missing sport native click cycle')
    if selection['options'].get('rocker'):
        clicks = re.findall(re.escape(MARKER) + r'ROCKER_CLICK (off|low|high) (off|low|high)', text)
        if clicks != [('off', 'low'), ('low', 'high'), ('high', 'low'), ('low', 'off')]:
            issues.append('Missing truck ISImage upper/lower OFF/LOW/HIGH/LOW/OFF sequence')
        for scale in (('0.75x', '1x', '1.4x', '2x') if selection['kind'] == 'sp' or selection['options'].get('push') else ()):
            if not re.search(re.escape(MARKER) + r'DASHBOARD heavy_scale_' + re.escape(scale)
                             + r' .*family=heavy .*scale=' + re.escape(scale) + r' ', text):
                issues.append('Missing actual truck rocker scale ' + scale)
    requests = []
    if selection['kind'] == 'mp' and any(selection['options'].get(key) for key in ('push', 'rocker')):
        requests = re.findall(re.escape(MARKER) + r'POWER_REQUEST family=(sport|heavy) mode=(off|low|high) on=(true|false) id=(\d+) generation=(\d+) request=(\d+)', text)
        acknowledgements = re.findall(re.escape(MARKER) + r'POWER_ACK family=(sport|heavy) mode=(off|low|high) on=(true|false) id=(\d+) generation=(\d+) request=(\d+)', text)
        authority = (root / 'server-launch.log').read_text(errors='replace')
        server = re.findall(re.escape(MARKER) + r'POWER_ACK family=(sport|heavy) mode=(off|low|high) on=(true|false) id=(\d+) generation=(\d+) request=(\d+)', authority)
        if (not requests or requests != acknowledgements or requests != server
                or [int(row[5]) for row in requests] != list(range(1, len(requests) + 1))
                or any((row[2] == 'true') != (row[1] != 'off') for row in requests)):
            issues.append('Missing exact ordered vehicle/family/server power acknowledgements')
        for flag, family in (('push', 'sport'), ('rocker', 'heavy')):
            if selection['options'].get(flag) and {row[1] for row in requests if row[0] == family} != {'off', 'low', 'high'}:
                issues.append('Missing server headlight acknowledgement modes for ' + family)
        captures = [fields for _, fields in _dashboard_rows(text)
                    if ((fields.get('family') == 'sport' and selection['options'].get('push'))
                        or (fields.get('family') == 'heavy' and selection['options'].get('rocker')))]
        if [(row[0], row[1]) for row in requests] != [(row['family'], row.get('mode')) for row in captures]:
            issues.append('Missing ordered server power proof for each dashboard capture')
        active = None
        families = {1: 'sport' if selection['options'].get('push') else 'heavy', 2: 'heavy'}
        for line in text.splitlines():
            owned_match = re.search(re.escape(MARKER) + r'OWNED index=(\d+) id=(-?\d+)', line)
            if owned_match:
                active = owned_match.groups()
            power = re.search(re.escape(MARKER) + r'POWER_(REQUEST|ACK) family=(\w+) mode=\w+ on=\w+ id=(\d+) generation=(\d+) request=\d+', line)
            if power and (active != (power[4], power[3]) or families.get(int(power[4])) != power[2]):
                issues.append('Power proof outside its owned vehicle/family lifecycle')
            if MARKER + 'CLEANUP ' in line:
                active = None
    cleanup = re.findall(re.escape(MARKER) + r'CLEANUP index=(\d+) id=(-?\d+) queueDrained=true removed=true', text)
    spawned = re.findall(re.escape(MARKER) + r'OWNED index=(\d+) id=(-?\d+)', text)
    count = 3 if selection['kind'] == 'sp' and selection['options'].get('dashboard') else 2 if selection['options'].get('push') and selection['options'].get('rocker') else 1
    if lamp_views:
        count = 4
        issues.extend(_lamp_view_issues(root, text, spawned))
    lifecycle = re.findall(re.escape(MARKER) + r'(OWNED|CLEANUP) index=(\d+) id=(-?\d+)', text)
    if (len(spawned) != count or cleanup != spawned
            or [int(row[0]) for row in spawned] != list(range(1, count + 1))
            or lifecycle != [(event, index, identifier) for index, identifier in spawned for event in ('OWNED', 'CLEANUP')]):
        issues.append('Missing exact owned vehicle removal/queue-drain receipts')
    if (text.count(MARKER + 'RESTORED queueDrained=true settings=true') != 1
            or text.rfind(MARKER + 'RESTORED ') < text.rfind(MARKER + 'CLEANUP ')
            or text.rfind(MARKER + 'COMPLETE road') < text.rfind(MARKER + 'RESTORED ')):
        issues.append('Missing local fixture settings restoration')
    settlement_pattern = (r'POSITION_SETTLED stage=(initial|before|after|authority) generation=(\d+) '
                          r'stableMs=(\d+) samples=(\d+) observed=([-+\d.Ee]+),([-+\d.Ee]+),([-+\d.Ee]+)')
    settlements = re.findall(re.escape(MARKER) + settlement_pattern, text)
    if ([(row[0], row[1]) for row in settlements] != [('initial', '0'), ('before', str(count)), ('after', str(count))]
            or any(int(row[2]) < 750 or int(row[3]) < 15 for row in settlements)):
        issues.append('Missing ordered native position settlement before capture/restore and after acknowledgement')
    elif (any(abs(float(settlements[0][index]) - float(settlements[2][index])) >= .01 for index in (4, 5))
            or float(settlements[0][6]) != float(settlements[2][6])):
        issues.append('Settled actor differs from the original native baseline')
    if (text.count(MARKER + 'POSITION_RESTORE generation=') != 1
            or text.find(MARKER + 'POSITION_SETTLED stage=initial ') > text.find(MARKER + 'OWNED ')
            or text.find(MARKER + 'POSITION_SETTLED stage=before ') < text.rfind(MARKER + 'CLEANUP ')
            or text.find(MARKER + 'POSITION_RESTORE ') < text.find(MARKER + 'POSITION_SETTLED stage=before ')
            or text.find(MARKER + 'POSITION_SETTLED stage=after ') < text.find(MARKER + 'POSITION_RESTORE ')
            or text.find(MARKER + 'POSITION_SETTLED stage=after ') > text.find(MARKER + 'RESTORED ')):
        issues.append('Position settlement/restoration lifecycle is reordered')
    state_restored = MARKER + 'BASELINE_STATE_RESTORED generation=' + str(count) + ' settings=true orientation=true equipment=true'
    if (text.count(state_restored) != 1 or text.find(state_restored) < text.rfind(MARKER + 'CLEANUP ')
            or text.find(state_restored) > text.find(MARKER + 'POSITION_SETTLED stage=before ')):
        issues.append('Non-position baseline restoration must precede motion settlement and exact position restoration')
    if selection['kind'] == 'mp':
        authority = (root / 'server-launch.log').read_text(errors='replace')
        if selection['options'].get('passenger_proof'):
            identity = ' id=' + dict(spawned).get(str(count), 'missing') + ' generation=' + str(count)
            for log, marker in ((text, 'PASSENGER_WIDGET state=open' + identity + ' seat=1 '),
                                (authority, 'PASSENGER_AUTHORITY' + identity + ' seat=1 driverOpen=true passengerOpen=false '),
                                (text, 'PASSENGER_CLOSED' + identity + ' seat=1 driverOpen=true passengerOpen=false widget=true queueDrained=true authority=true'),
                                (authority, 'PASSENGER_AUTHORITY_RESTORED' + identity),
                                (text, 'PASSENGER_RESTORED' + identity + ' seat=0 queueDrained=true')):
                if log.count(MARKER + marker) != 1:
                    issues.append('Missing passenger door observation: ' + marker)
            def settled_pose(opened):
                return r'\S+/open=' + opened + r'/playing=false/reverse=(?:true|false)/endpoint=true/settled=true'
            for state in ('open', 'closed'):
                world = (re.escape(MARKER + 'PASSENGER_WORLD state=' + state + ' driverPose=')
                         + settled_pose('true') + ' passengerPose=' + settled_pose('true' if state == 'open' else 'false'))
                if len(re.findall(world, text)) != 1:
                    issues.append('Missing settled passenger and driver door poses: ' + state)
                if not (root / 'client1/Screenshots' / f'vehicle-lights-passenger_front_right_{state}.png').is_file():
                    issues.append('Missing passenger door screenshot: ' + state)
        if MARKER + 'FAIL ' in authority:
            issues.append('Authority vehicle lighting fixture quarantined')
        if re.findall(re.escape(MARKER) + r'REMOVED index=(\d+) id=(-?\d+)', authority) != cleanup:
            issues.append('Missing exact authoritative owned vehicle removal')
        if any(dict(spawned).get(row[4]) != row[3] for row in requests):
            issues.append('Power acknowledgement names a different owned vehicle generation')
        restored = re.findall(re.escape(MARKER) + r'BASELINE_RESTORED generation=(\d+) primaryID=(-?\d+) secondaryID=(-?\d+) position=true', text)
        authoritative_restore = re.findall(re.escape(MARKER) + r'BASELINE_RESTORED generation=(\d+) primaryID=(-?\d+) secondaryID=(-?\d+) position=true', authority)
        if (len(restored) != 1 or restored != authoritative_restore or restored[0][0] != str(count)
                or text.rfind(MARKER + 'BASELINE_RESTORED ') < text.rfind(MARKER + 'CLEANUP ')
                or text.rfind(MARKER + 'BASELINE_RESTORED ') > text.rfind(MARKER + 'RESTORED ')):
            issues.append('Missing authoritative original equipment/position restoration')
        authority_settlement = re.findall(re.escape(MARKER) + settlement_pattern, authority)
        if (len(authority_settlement) != 1 or authority_settlement[0][:2] != ('authority', str(count))
                or int(authority_settlement[0][2]) < 750 or int(authority_settlement[0][3]) < 15
                or authority.find(MARKER + 'POSITION_SETTLED stage=authority ') > authority.find(MARKER + 'BASELINE_RESTORED ')
                or text.find(MARKER + 'POSITION_SETTLED stage=after ') < text.find(MARKER + 'BASELINE_RESTORED ')):
            issues.append('Missing stable authority observation and post-ACK native observation')
    results = re.findall(re.escape(MARKER) + r'VIDEO_RESULT (.+)', text)
    record = json.loads(results[0]) if len(results) == 1 else {}
    if record.get('state') != 'completed' or record.get('error') or not record.get('frames'):
        issues.append('No completed presented-frame recording')
    elif not Path(record['file']).is_relative_to(root / 'client1/videos') or not Path(record['file']).is_file():
        issues.append('Recording escapes owned cache or is missing')
    return {'issues': issues, 'outcomes': [{'actor': 'client1', 'case': 'road',
        'status': 'failed' if issues else 'captured', 'reason': '; '.join(issues)}],
        'evidence': {'phases': [list(row) for row in phases], 'video': record,
        'position_settlements': [list(row) for row in settlements],
        'limits': ['Actual native reverse input; one local driver, no remote passenger sync acceptance.',
                   'Presented frames require visual review; configured ranges are not measured rendered distances.']}}
