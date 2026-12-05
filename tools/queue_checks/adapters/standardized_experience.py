"""Bounded native Standardized Experience qualification with explicit coverage limits."""
import json
import math
import re
import shutil
import sys
from pathlib import Path

from ..mod_selection import metadata, mod_ids
from .. import preparation_process

CASES = ['defaults', 'movement', 'locomotion', 'aiming-shot', 'reload']
HOST_CASES = ['defaults', 'movement']
TARGET_SANDBOX = {'Zombies': 5, 'ZombieConfig.PopulationMultiplier': 0.0,
                  'ZombieConfig.PopulationStartMultiplier': 0.0}
MODS = mod_ids(metadata(Path(__file__).resolve().parents[3] / 'SurvivorQoL-selected.ini')['Mods'])


def definitions():
    return {'standardized-experience': {'status': 'ready', 'clients': 2,
        'default_mods': MODS, 'cases': [dict(id=case, producer='fixture', capability='effect',
        kinds=['sp', 'mp'] if case in HOST_CASES else ['sp'], languages=['EN', 'RU'], modes=['toolkit']) for case in CASES]}}


def validate(selection):
    kind = selection.get('kind')
    cases = selection.get('cases')
    supported = CASES if kind == 'sp' else HOST_CASES
    valid_cases = (isinstance(cases, list) and bool(cases)
                   and cases == [case for case in supported if case in cases]
                   and (kind == 'sp' or cases == HOST_CASES))
    if (not valid_cases or kind not in ('sp', 'mp')
            or selection.get('clients', 2 if kind == 'mp' else 1) != (2 if kind == 'mp' else 1)
            or selection.get('languages') != (['EN', 'RU'] if kind == 'mp' else ['EN'])
            or selection.get('mode') != 'toolkit' or selection.get('mods') != MODS
            or selection.get('options', {}).get('world_template')
            or kind == 'mp' and selection.get('options', {}).get('mp_host') is not True):
        raise ValueError('Standardized Experience requires fresh full-pack SP or two-client EN/RU menu Host')


def sources(project, selection):
    root = Path(project) / 'tests/native_queue'
    return [*sorted(path for path in (root / 'standardized-experience').rglob('*') if path.suffix in ('.lua', '.java')),
            root / 'standardized-experience/check_input.py',
            root / 'startup/client/ZZStartup.lua', root / 'health/shared/QueueHealthEvents.lua']


def _target_scene(selection):
    return (selection.get('suite') == 'standardized-experience' and selection.get('kind') == 'sp'
            and bool({'locomotion', 'aiming-shot'} & set(selection.get('cases', []))))


def _sp_startup_text(text, selection):
    if not _target_scene(selection):
        return text
    anchor = "  getSandboxOptions():getOptionByName('Zombies'):setValue(6);getSandboxOptions():toLua()"
    if text.count(anchor) != 1:
        raise ValueError('Native SP sandbox initialization changed; refusing target-scene override')
    from ..native import _lua
    replacement = "  local targetSceneVars=" + _lua(TARGET_SANDBOX) + "\n"
    replacement += "  for name,value in pairs(targetSceneVars)do local option=assert(getSandboxOptions():getOptionByName(name),'native target sandbox option missing '..name);option:setValue(value)end\n"
    replacement += "  getSandboxOptions():toLua()"
    return text.replace(anchor, replacement)


def stage(project, output, game, jdk, selection, locations, runtime):
    from ..native import _lua
    validate(selection)
    root = Path(project) / 'tests/native_queue'
    source = locations['STEXPERIENCE_B42'] / '42/media'
    input_required = _target_scene(selection)
    input_jar = None
    if input_required:
        input_jar = Path(output) / 'stexperience-input/StandardizedExperienceInput.jar'
        checked = preparation_process.run([sys.executable, str(root / 'standardized-experience/check_input.py'),
            '--game', str(game), '--jdk', str(jdk), '--jar', str(input_jar)],
            check=False, capture_output=True, text=True, timeout=120)
        (Path(output) / 'stexperience-input-checks.log').write_text(checked.stdout + checked.stderr)
        if checked.returncode or checked.stdout.count('STEX_INPUT_WOVEN_PASS ') != 1 or not input_jar.is_file():
            raise ValueError('Native input weaving self-check failed; see stexperience-input-checks.log')
        runtime.setdefault('fixture', {})['mods'] = ['StandardizedExperienceInput']
    defaults = {}
    for name, body in re.findall(r'option STEXPERIENCE_B42\.(\w+)\s*\{(.*?)\}',
                                  (source / 'sandbox-options.txt').read_text(), re.S):
        value = re.search(r'default\s*=\s*([^,]+)', body)[1].strip()
        defaults[name] = value == 'true' if value in ('true', 'false') else float(value)
    assert len([key for key, value in defaults.items() if key.endswith('Enabled') and value is True]) == 7
    sp_defaults = {}
    for path in sorted((source / 'lua/shared').glob('ST_*_ModOptions.lua')):
        module = path.name.removeprefix('ST_').removesuffix('_ModOptions.lua')
        text = path.read_text()
        sp_defaults[module] = {
            name: int(index) for name, index in re.findall(
                r'name\s*=\s*"([^"]+)".*?defaultItem\s*=\s*(\d+)', text, re.S)}
    for role in runtime['roles'].values():
        cache = Path(role['cache'])
        lua = cache / 'mods/ActionQueueTest/42/media/lua'
        if input_jar:
            mod = cache / 'mods/StandardizedExperienceInput/42'
            (mod / 'media/java').mkdir(parents=True)
            (mod / 'mod.info').write_text('name=Disposable Standardized Experience input\nid=StandardizedExperienceInput\n'
                'versionMin=42.22\nrequire=\\ZombieBuddy\nZBVersionMin=2.3.4\n'
                'javaPkgName=net.alexredby.stexperienceinput\njavaJarFile=media/java/StandardizedExperienceInput.jar\n')
            shutil.copy2(input_jar, mod / 'media/java/StandardizedExperienceInput.jar')
            (cache / 'stexperience-input-stand.txt').write_text('disposable-standardized-experience-input\n')
            options = cache / 'options.ini'
            options.write_text(options.read_text() + 'toggleToRun=false\ntoggleToSprint=false\n'
                               'toggleToAim=false\ndblTapJogToSprint=false\npanCameraWhileAiming=false\n')
        shutil.copy2(root / 'startup/client/ZZStartup.lua', lua / 'client/ZZStartup.lua')
        startup = lua / 'client/ZZStartup.lua'
        startup.write_text(_sp_startup_text(startup.read_text(), selection))
        shutil.copy2(root / 'health/shared/QueueHealthEvents.lua', lua / 'shared/QueueHealthEvents.lua')
        (lua / 'shared/STExperienceDefaults.lua').write_text('return ' + _lua(defaults) + '\n')
        (lua / 'shared/STExperienceSPDefaults.lua').write_text('return ' + _lua(sp_defaults) + '\n')
    runtime.setdefault('fixture', {}).update(server_ready='[STEX_TEST] SERVER_READY',
        sandbox=dict(TARGET_SANDBOX) if input_required else {'Zombies': 6})


def complete(selection, role, text):
    return role.startswith('client') and text.count('[STEX_TEST] COMPLETE') == 1


def _observation(text, case, multiplayer):
    rows = re.findall(r'\[STEX_TEST\] RESULT ' + case + r' ([^\r\n]+)', text)
    if len(rows) != 1:
        raise ValueError('missing or duplicated case observation')
    row = json.loads(rows[0])
    assert row['passed'] is True, 'case assertion did not pass'
    if case in ('locomotion', 'aiming-shot'):
        scene = row['scene']
        assert scene['sandbox'] == TARGET_SANDBOX and scene['nativeEnabled'] is True
        assert scene['debug'] is False and scene['preexisting'] == 0 and scene['radius'] == 32
        placement = scene['placement']
        assert placement['producer'] == 'ISWalkToTimedAction'
        assert placement['distance'] >= math.hypot(placement['x'] - placement['fromX'], placement['y'] - placement['fromY']) - .01
    if case == 'defaults':
        assert row['enabled'] == ['Fitness', 'Aiming', 'Lightfoot', 'Nimble', 'Reloading', 'Sneak', 'Sprinting']
        assert len(row['sandboxDefaults']) > 7
        if multiplayer:
            assert row['authority'] is True and row['spOptionsAbsent'] is True
        else:
            assert len(row['spDefaults']) == 7
    elif case == 'movement':
        assert row['producer'] == 'ISWalkToTimedAction'
        assert row['distance'] >= 8 and row['movingMs'] >= 14000 and row['stationaryMs'] >= 12000
        assert row['weight'] > row['maxWeight'] * .5
        assert row['delta']['strength'] >= 1 and row['delta']['lightfoot'] >= 5
        if multiplayer:
            assert row['authority'] is True
    elif case == 'reload':
        assert len(row['actions']) == 6
        for index, action in enumerate(row['actions']):
            assert action['level'] == (0 if index < 3 else 6)
            assert action['kind'] == ('gun', 'magazine', 'insert')[index % 3]
            assert action['magazine'] is (index % 3 == 1)
            assert type(action['rounds']) is int and action['rounds'] > 0
            reward_limit = 1 if index < 3 else .25
            if action['kind'] == 'insert':
                rewards = action['rewards']
                assert len(rewards) == 12 and any(abs(value - reward_limit) < .001 for value in rewards)
                assert all(abs(value) < .001 or abs(value - reward_limit) < .001 for value in rewards)
                assert abs(action['reward'] - sum(rewards)) < .001
            else:
                assert 0 <= action['reward'] <= action['rounds'] * reward_limit + .001
        assert row['actions'][0]['reward'] == row['actions'][0]['rounds']
        assert row['randomness'] == 'fixture leaves native RNG unchanged'
    elif case == 'locomotion':
        assert len(row['phases']) == 3 and row['nativeZombie'] is True and row['cleanup'] is True
        assert row['inputReleased'] is True
        assert row['producer'] == 'logical GameKeyboard movement; native running/aiming/sneaking conditions'
        for index, action in enumerate(row['phases']):
            assert action['phase'] == index + 1 and action['movingMs'] >= 14000 and action['distance'] >= 8
            assert action['legs'] >= 4
        assert row['phases'][0]['delta']['fitness'] >= 1 and row['phases'][0]['delta']['sprinting'] >= 5
        assert row['phases'][1]['delta']['nimble'] >= 10 and row['phases'][2]['delta']['sneak'] >= 5
    elif case == 'aiming-shot':
        assert row['projectile'] is True and row['finiteAmmo'] is True and row['cleanup'] is True
        assert len(row['actions']) == 2
        for index, action in enumerate(row['actions']):
            assert action['level'] == (4 if index == 0 else 6)
            assert action['spent'] == 1 and action['damage'] > 0 and abs(action['reward'] - 3) < .001
            assert action['nativeHitEvent'] is True
    return row


def verify(root, selection, catalog):
    root = Path(root)
    multiplayer = selection['kind'] == 'mp'
    roles = ['client1', 'client2'] if multiplayer else ['client1']
    issues, outcomes, observations = [], [], {}
    authority = {}
    for role in roles:
        text = (root / (role + '-launch.log')).read_text(errors='replace')
        observations[role] = {}
        for case in selection['cases']:
            try:
                row = _observation(text, case, multiplayer)
                observations[role][case] = row
                problem = ''
            except (ValueError, KeyError, TypeError, AssertionError) as error:
                problem = role + ' ' + case + ': ' + str(error)
                issues.append(problem)
            outcomes.append(dict(actor=role, case=case, status='failed' if problem else 'passed', reason=problem))
        if text.count('[STEX_TEST] COMPLETE') != 1 or '[QUEUE_TEST] FAIL ' in text:
            issues.append(role + ': missing completion or native fixture failure')
        if multiplayer:
            rows = re.findall(r'\[STEX_TEST\] AUTHORITY ([^\r\n]+)', text)
            try:
                assert len(rows) == 1, 'missing authority receipt'
                authority[role] = json.loads(rows[0])
                assert authority[role]['actor'] == role and authority[role]['id'] >= 0
                assert authority[role]['delta'] == observations[role]['movement']['delta']
                assert authority[role]['defaults'] == observations[role]['defaults']['sandboxDefaults']
            except (ValueError, KeyError, AssertionError) as error:
                issues.append(role + ': ' + str(error))
    if multiplayer:
        server = (root / 'server-launch.log').read_text(errors='replace')
        rows = [json.loads(row) for row in re.findall(r'\[STEX_TEST\] AUTHORITY ([^\r\n]+)', server)]
        if len(rows) != 2 or {row['actor']: row for row in rows} != authority:
            issues.append('Missing or inconsistent server movement/defaults receipts')
        if len(authority) == 2 and authority['client1']['id'] == authority['client2']['id']:
            issues.append('Host actor identities overlap')
        client = (root / 'client1-launch.log').read_text(errors='replace')
        menu = re.findall(r'\[STEX_TEST\] HOST_SETTINGS ([^\r\n]+)', client)
        if len(menu) != 1 or json.loads(menu[0]).get('values') != authority.get('client1', {}).get('defaults'):
            issues.append('Missing Host settings panel save/reopen agreement')
    return dict(issues=issues, outcomes=outcomes, evidence={'observations': observations, 'limits': [
        'Base movement covers actual native overweight sneak walking, stationary controls, Strength and Lightfoot.',
        'SP locomotion separately requires running/Fitness/Sprinting, aiming/Nimble and real visible unchasing zombie/Sneak rewards.',
        'SP reload covers actual queued direct-gun, loose-magazine and insertion actions below and above level 5.',
        'Actual Aiming shots are a separate SP case with ammo, owned-target damage and XP witnesses.',
        'Host running/Nimble/Sneak, firearm/reload rewards and world reload remain separate gates.']})
