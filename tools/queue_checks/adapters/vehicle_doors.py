"""Native seated door control and authoritative Host completion."""
from pathlib import Path
import os
import subprocess
from .. import preparation_process, receipts
import zipfile
import re
import shutil

MARKER = '[VEHICLE_DOORS] '
RADIO = '[DASHBOARD_RADIO] '
RADIO_CASE = 'dashboard-radio-media'
IDLE_CHECKS = ['idle-sidebar-on-foot', 'idle-sidebar-settled', 'idle-sidebar-layout',
               'idle-sidebar-hidden', 'idle-sidebar-option', 'idle-sidebar-replacement', 'idle-sidebar-restored']
PASSENGER_SCALES = ['0.75x', '1x', '1.4x', '2x']


def passenger_checks():
    return ['passenger-seat'] + ['passenger_' + scale + '_' + state
        for scale in PASSENGER_SCALES for state in ('expanded', 'retracted', 'restored', 'closed')]


def definitions():
    return {'vehicle-doors': {'status': 'ready', 'clients': 1, 'default_mods': ['PZSurvivorToolkit'],
            'cases': [{'id': case, 'producer': 'fixture', 'capability': 'effect',
                       'kinds': ['sp', 'mp'], 'languages': ['EN', 'RU'], 'modes': ['toolkit']}
                      for case in ('close', RADIO_CASE)]}}


def validate(selection):
    if selection['cases'] == [RADIO_CASE]:
        from .razor_restoration import MODS
        options = selection.get('options', {})
        if (selection['mods'] != MODS or selection['kind'] not in ('sp', 'mp')
                or selection['mode'] != 'toolkit' or selection['clients'] != 1
                or selection['languages'] != ['EN'] or options.get('world_template')
                or selection['kind'] == 'mp' and options.get('mp_host') is not True):
            raise ValueError('Dashboard radio requires a fresh selected-pack SP or menu Host without P4')
        return
    for name in ('idle_ui', 'idle_ui_screenshot', 'passenger_ui', 'passenger_video'):
        if name in selection.get('options', {}) and type(selection['options'][name]) is not bool:
            raise ValueError('Vehicle doors option ' + name + ' must be boolean')
    if (selection['cases'] != ['close'] or selection['kind'] not in ('sp', 'mp')
            or selection['mode'] != 'toolkit' or selection['clients'] != 1
            or selection['languages'] not in (['EN'], ['RU'])
            or 'PZSurvivorToolkit' not in selection['mods']
            or selection.get('options', {}).get('world_template')):
        raise ValueError('Vehicle doors requires fresh SP/Host, one client and Toolkit')
    options = selection.get('options', {})
    if options.get('passenger_ui'):
        if selection['kind'] != 'sp' or 'RealisticDash' not in selection['mods'] or options.get('idle_ui'):
            raise ValueError('Passenger dashboard requires SP, RealisticDash and no idle_ui')
    if options.get('passenger_video'):
        ffmpeg = options.get('ffmpeg')
        if (not options.get('passenger_ui') or not isinstance(ffmpeg, (str, Path))
                or not Path(ffmpeg).is_absolute() or not os.access(ffmpeg, os.X_OK)):
            raise ValueError('Passenger video requires passenger_ui and an absolute executable ffmpeg')


def sources(project, selection):
    base = Path(project) / 'tests/native_queue'
    paths = sorted(path for path in (base / 'vehicle-doors').rglob('*') if path.suffix in ('.lua', '.java')) + sorted((base / 'startup').rglob('*.lua'))
    if selection['cases'] == [RADIO_CASE]:
        paths.append(base / 'health/shared/QueueHealthEvents.lua')
    if selection.get('options', {}).get('passenger_video'):
        paths.append(Path(selection['options']['ffmpeg']))
    return paths


def verifier_sources(project, selection):
    if selection['cases'] == [RADIO_CASE]:
        return [Path(__file__).with_name('dashboard_radio_verifier.py'), Path(receipts.__file__)]
    return []


def stage(project, output, game, jdk, selection, locations, runtime):
    validate(selection)
    for role in runtime['roles']:
        target = Path(output) / role / 'mods/ActionQueueTest/42/media/lua'
        for side, name in [('client', 'ZZStartup.lua'), ('server', 'ZZStartupServer.lua')]:
            shutil.copy2(Path(project) / 'tests/native_queue/startup' / side / name, target / side / name)
    if selection['cases'] == [RADIO_CASE]:
        for settings in runtime['roles'].values():
            target = Path(settings['cache']) / 'mods/ActionQueueTest/42/media/lua/shared'
            shutil.copy2(Path(project) / 'tests/native_queue/health/shared/QueueHealthEvents.lua', target)
        runtime.setdefault('fixture', {}).update(server_ready='[STARTUP_TEST] SERVER_READY',
                                                failure_markers=[RADIO + 'FAIL '])
        return
    if selection.get('options', {}).get('passenger_ui'):
        from ..native import _lua
        for role, settings in runtime['roles'].items():
            cache = Path(settings['cache'])
            config = {'video': selection['options'].get('passenger_video', False),
                      'output': str(cache / 'videos/passenger-ui'), 'ffmpeg': selection['options'].get('ffmpeg')}
            (cache / 'mods/ActionQueueTest/42/media/lua/shared/VehicleDoorPassengerConfig.lua').write_text('return ' + _lua(config) + '\n')
        runtime.setdefault('fixture', {}).update(failure_markers=[MARKER + 'FAIL '])
        return
    classes = Path(output) / 'radial-capture-classes'
    classes.mkdir()
    source = Path(project) / 'tests/native_queue/vehicle-doors/support/VehicleDoorRadialCapture.java'
    javac = Path(jdk) / 'bin' / ('javac.exe' if os.name == 'nt' else 'javac')
    preparation_process.run([str(javac), '--release', '25', '-cp', str(game / 'projectzomboid.jar'), '-d', str(classes), str(source)],
                   check=True, capture_output=True, text=True, timeout=60)
    jar = Path(output) / 'radial-capture.jar'
    with zipfile.ZipFile(jar, 'w') as archive:
        archive.writestr('META-INF/MANIFEST.MF', 'Manifest-Version: 1.0\nAgent-Class: net.alexredby.nativechecks.VehicleDoorRadialCapture\n\n')
        for path in classes.rglob('*.class'):
            archive.write(path, path.relative_to(classes).as_posix())
    runtime.setdefault('fixture', {})['attach'] = {'client1': [{
        'jar': str(jar), 'output': str(Path(output) / 'client1'),
        'classpath': str(classes) + os.pathsep + str(game / 'projectzomboid.jar'),
        'class': 'net.alexredby.nativechecks.VehicleDoorRadialCapture', 'ready': '[VEHICLE_DOORS] RADIAL_CAPTURE_READY'}]}
    runtime.setdefault('fixture', {}).update(server_ready='[STARTUP_TEST] SERVER_READY',
                                            failure_markers=[MARKER + 'FAIL '])


def complete(selection, role, text):
    if selection['cases'] == [RADIO_CASE]:
        return role == 'client1' and receipts.records(text, RADIO, 'COMPLETE') == [{'case': RADIO_CASE}]
    if selection.get('options', {}).get('passenger_ui'):
        return role == 'client1' and text.count(MARKER + 'COMPLETE passenger-ui') == 1
    if role != 'client1' or text.count(MARKER + 'COMPLETE close') != 1:
        return False
    if selection.get('options', {}).get('idle_ui'):
        before = text.split(MARKER + 'COMPLETE close', 1)[0]
        checks = re.findall(re.escape(MARKER) + r'PASS (\S+)', before)
        return checks[-len(IDLE_CHECKS):] == IDLE_CHECKS
    return True


def verify(root, selection, catalog):
    if selection['cases'] == [RADIO_CASE]:
        from ..provenance import run_verifier
        return run_verifier(Path(__file__).with_name('dashboard_radio_verifier.py'), __package__, root, selection, catalog)
    text = (Path(root) / 'client1-launch.log').read_text(errors='replace')
    checks = re.findall(re.escape(MARKER) + r'PASS (\S+)', text)
    if selection.get('options', {}).get('passenger_ui'):
        issues = [] if checks == passenger_checks() and complete(selection, 'client1', text) and MARKER + 'FAIL ' not in text else ['Missing ordered passenger dashboard assertions']
        for check in passenger_checks()[1:]:
            shot = Path(root) / 'client1/Screenshots' / ('vehicle-doors-' + check + '.png')
            if not shot.is_file() or not shot.stat().st_size:
                issues.append('Missing passenger dashboard screenshot ' + check)
        if selection['options'].get('passenger_video') and MARKER + 'VIDEO complete' not in text:
            issues.append('Missing completed passenger UI recording')
        return {'issues': issues, 'outcomes': [{'actor': 'client1', 'case': 'close',
                'status': 'failed' if issues else 'passed', 'reason': '; '.join(issues)}],
                'evidence': {'checks': checks, 'limits': [
                    'Stationary SP front passenger, installed RealisticDash sizes and expand/retract widget events.',
                    'Native UI bounds, point tests and visible-child/managed-root overlap checks; no physical mouse input.',
                    'Retracted passenger dashboard intentionally hides Close Door; toggle restores the live action.']}}
    expected = ['seated-open-door', 'native-radial', 'dashboard-button', 'native-action-once', 'closed-driver-only', 'authority']
    if selection.get('options', {}).get('idle_ui'):
        expected += IDLE_CHECKS
    issues = [] if checks == expected and complete(selection, 'client1', text) and MARKER + 'FAIL ' not in text else ['Missing ordered vehicle door assertions']
    source = (Path(root) / 'server-launch.log').read_text(errors='replace') if selection['kind'] == 'mp' else text
    if len(re.findall(re.escape(MARKER) + r'AUTHORITY closed-driver-only id=(-?\d+)', source)) != 1 or MARKER + 'FAIL ' in source:
        issues.append('Missing authoritative seated driver door completion')
    limits = ['Programmatic radial builder and dashboard callback, stationary driver; no physical input, moving-car or remote peer coverage.']
    if selection.get('options', {}).get('idle_ui'):
        limits.append('Idle sidebar qualification uses programmatic native vehicle exit and owned sidebar instance setters; no frame-time or physical-input claim.')
        if not re.search(re.escape(MARKER) + r'IDLE_SIDEBAR settled_ticks=60 sidebar_setter_writes=0\b', text):
            issues.append('Missing settled native sidebar write evidence')
    return {'issues': issues, 'outcomes': [{'actor': 'client1', 'case': 'close',
            'status': 'failed' if issues else 'passed', 'reason': '; '.join(issues)}],
            'evidence': {'checks': checks, 'limits': limits}}
