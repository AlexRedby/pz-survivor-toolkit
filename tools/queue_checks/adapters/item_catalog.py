"""Native item catalogue inspection in a disposable SP profile."""
import json
from pathlib import Path
import re
import shutil

from .. import report


SUITE = 'item-catalog'
MARKER = '[ITEM_CATALOG] '
MODS = ['PZSurvivorToolkit']
READY = re.compile(r'^\[ITEM_CATALOG\] READY items=(\d+) crates=(\d+) skipped=(\d+)$')


def definitions():
    return {SUITE: {'status': 'ready', 'clients': 1,
                    'default_mods': list(MODS),
                    'cases': [{'id': 'browse', 'producer': 'fixture', 'capability': 'capture',
                               'kinds': ['sp'], 'languages': ['EN', 'RU'], 'modes': ['toolkit']}],
                    'limits': ['Default mode is manual. Checked browsing observes the copy callback payload.']}}


def validate(selection):
    options = selection.get('options', {})
    if (selection.get('suite') != SUITE or selection.get('cases') != ['browse']
            or selection.get('kind') != 'sp' or selection.get('mode') != 'toolkit'
            or selection.get('clients', 1) != 1
            or selection.get('languages') not in (['EN'], ['RU'])
            or not isinstance(selection.get('mods'), list) or not set(MODS) <= set(selection['mods'])
            or not isinstance(options, dict)
            or options.get('seed_run') or options.get('startup_connection') or options.get('mp_host')):
        raise ValueError('Item catalogue requires one EN/RU SP client, browse, and PZSurvivorToolkit')
    # world_template is intentionally allowed for same-suite sealed-world reuse.
    if type(options.get('verify_browse', False)) is not bool:
        raise ValueError('verify_browse must be a boolean')


def sources(project, selection):
    validate(selection)
    root = Path(project) / 'tests/native_queue'
    return [*sorted(path for path in (root / SUITE).rglob('*') if path.suffix in ('.lua', '.json') and path.is_file()),
            root / 'health/shared/QueueHealthEvents.lua']


def stage(project, output, game, jdk, selection, locations, runtime):
    validate(selection)
    roles = runtime.get('roles', {})
    if set(roles) != {'client1'}:
        raise ValueError('Item catalogue requires exactly one disposable client profile')
    shared = Path(roles['client1']['cache']) / 'mods/ActionQueueTest/42/media/lua/shared'
    shared.mkdir(parents=True, exist_ok=True)
    shutil.copy2(Path(project) / 'tests/native_queue/health/shared/QueueHealthEvents.lua', shared)
    fixture = runtime.setdefault('fixture', {})
    fixture['manual'] = True
    fixture['failure_markers'] = [MARKER + 'FAIL ']


def complete(selection, role, text):
    # Wait for the game to finish its normal exit, including the world save.
    return False


def receipt(text, name):
    prefix = MARKER + name + ' '
    entries = [line.partition(prefix)[2] for line in text.splitlines() if prefix in line]
    if len(entries) != 1:
        raise ValueError(f'Expected one {name} catalogue receipt')
    data = json.loads(entries[0])
    if not isinstance(data, dict):
        raise ValueError(f'Invalid {name} catalogue receipt')
    return data


def checked_evidence(text, counts, reload):
    browse = receipt(text, 'BROWSE_VERIFIED')
    saved = receipt(text, 'PERSISTENCE')
    quit_event = receipt(text, 'QUIT')
    phase = 'reload' if reload else 'seed'
    if (type(browse.get('connectedTiles')) is not int or browse['connectedTiles'] <= 0
            or type(browse.get('accessibleCrates')) is not int or browse['accessibleCrates'] != counts[1]
            or type(browse.get('walkedCrates')) is not int or browse['walkedCrates'] != min(3, counts[1])
            or any(browse.get(key) is not True for key in ('nativeWalk', 'nativeInventory', 'tagRows', 'copyMenu', 'copyCallback'))
            or browse.get('menuGesture') != 'ISContextMenu.onMouseUp' or browse.get('osClipboard') is not False
            or not isinstance(browse.get('itemFullType'), str) or not browse['itemFullType']
            or not isinstance(browse.get('crateCopy'), str) or not browse['crateCopy'].startswith(f'{counts[1]:03d} | ')
            or not isinstance(browse.get('itemTags'), list) or not browse['itemTags']
            or not all(isinstance(tag, str) and tag for tag in browse['itemTags'])):
        raise ValueError('Incomplete native catalogue browsing evidence')
    if (saved.get('phase') != phase or type(saved.get('items')) is not int or saved['items'] != counts[0]
            or type(saved.get('crates')) is not int or saved['crates'] != counts[1]
            or type(saved.get('aliases')) is not int or not 0 <= saved['aliases'] <= counts[0]
            or not reload and saved['aliases'] != 0
            or saved.get('identityVerified') is not True or saved.get('regenerated') is not False
            or not isinstance(saved.get('digest'), str) or not re.fullmatch(r'\d+:\d+', saved['digest'])):
        raise ValueError('Incomplete catalogue world identity evidence')
    if quit_event.get('phase') != phase or quit_event.get('native') is not True:
        raise ValueError('Missing native catalogue exit')
    return {'browse': browse, 'world': saved}


def verify(root, selection, catalog):
    root = Path(root)
    path = root / 'client1-launch.log'
    text = path.read_text(errors='replace') if path.is_file() else ''
    ready_lines = []
    lines = text.splitlines()
    for line in lines:
        offset = line.find(MARKER + 'READY')
        if offset >= 0:
            ready_lines.append(line[offset:])
    rows = [match for line in ready_lines if (match := READY.fullmatch(line))]
    issues = []
    if MARKER + 'FAIL ' in text:
        issues.append('Item catalogue fixture reported failure')
    if report.world_save_error(lines):
        issues.append('The game failed to save the catalogue during exit')
    if ' reason=native corpse initialization failed:' in text:
        issues.append('A catalogue item could not be prepared for saved-world use')
    if len(ready_lines) != 1 or len(rows) != 1:
        issues.append('Expected exactly one item catalogue READY receipt')
        counts = None
    else:
        counts = tuple(int(value) for value in rows[0].groups())
        if counts[0] <= 0 or counts[1] <= 0 or counts[2] < 0:
            issues.append('Item catalogue READY receipt has invalid counts')
    checked = selection.get('options', {}).get('verify_browse') is True
    evidence = {'manualReview': not checked, 'readyCounts': counts}
    if checked and not issues:
        try:
            evidence.update(checked_evidence(text, counts, bool(selection['options'].get('world_template'))))
        except ValueError as exc:
            issues.append(str(exc))
    if issues:
        status = 'failed'
    elif checked:
        status = 'passed'
    else:
        status = 'captured'
    outcome = {'manualReview': not checked, 'evidenceComplete': checked and not issues}
    if counts is not None:
        outcome.update(items=counts[0], crates=counts[1], skipped=counts[2])
    return {'issues': issues, 'evidence': evidence,
            'outcomes': [{'actor': 'client1', 'case': 'browse', 'status': status,
                          'reason': ('Native aisle, inventory, copy callback and saved identity checks'
                                     if checked else 'Manual item category inspection'),
                          'outcome': outcome}]}
