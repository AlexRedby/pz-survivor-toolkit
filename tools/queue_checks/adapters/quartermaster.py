"""Native Quartermaster preset persistence and designated-container transfers."""
import os
from pathlib import Path
import re
import shutil

from .. import report, mod_inputs
from . import legacy_profile


SUITE = 'quartermaster-presets'
TRANSFER_SUITE = 'quartermaster-transfers'
MODS = ['PZSurvivorToolkit']
STORES = ('PZSTQuartermasterPresets_a.txt', 'PZSTQuartermasterPresets_b.txt')
LEGACY_STORES = ('QuartermasterPresets.txt', 'PZSTQuartermasterTagRules.txt')
MARKER = '[QM_PRESET] '
TRANSFER_MARKER = '[QM_TRANSFER] '


def definitions():
    return {suite: {'status': 'ready', 'clients': 1, 'default_mods': MODS,
            'cases': [{'id': case, 'producer': 'fixture', 'capability': 'effect',
                       'kinds': ['sp'], 'languages': ['EN', 'RU'], 'modes': modes}
                      for case in cases]}
            for suite, cases, modes in ((SUITE, ('seed', 'reload'), ['toolkit']),
                                        (TRANSFER_SUITE, ('manifest',), ['toolkit', 'native']))}


def validate(selection):
    spec = definitions()[selection['suite']]
    if (len(selection.get('cases', [])) != 1 or selection['cases'][0] not in [case['id'] for case in spec['cases']]
            or selection.get('kind') != 'sp' or selection.get('mode') not in spec['cases'][0]['modes']
            or type(selection.get('clients', 1)) is not int or selection.get('clients', 1) != 1
            or selection.get('languages') not in (['EN'], ['RU'])
            or not set(MODS) <= set(selection.get('mods', []))):
        raise ValueError('Quartermaster requires one supported SP case and one EN/RU client')
    options = selection.get('options', {})
    legacy = options.get('legacy_profile', False)
    if type(legacy) is not bool or legacy and selection['suite'] != SUITE:
        raise ValueError('legacy_profile is a boolean for the SP preset seed and reload pair')
    if options.get('world_template') or bool(options.get('seed_run')) != (selection['cases'] == ['reload']):
        raise ValueError('Quartermaster reload requires seed_run; both cases create a fresh world')


def _stores(cache, *, fresh=False):
    # B42.23 prefers per-mod files, falling back to Lua independently for each name.
    # Keep both copies so reload exercises the game's own lookup order.
    roots = (cache / 'Lua', cache / 'mod_storage' / MODS[0].lower())
    paths = [root / name for root in roots for name in STORES + LEGACY_STORES]
    if (any(path.is_symlink() or (path.exists() and not path.is_dir())
            for path in (cache, cache / 'mod_storage', *roots))
            or any(path.is_symlink() for path in paths)
            or any(path.exists() and not path.is_file() for path in paths)):
        raise ValueError('Quartermaster stores must be regular global store files')
    stores = {path.relative_to(cache): path for path in paths if path.is_file()}
    if fresh and stores:
        raise ValueError('Quartermaster reload requires a fresh cache')
    if not fresh and not any(path.name in STORES for path in stores):
        raise ValueError('Quartermaster seed must contain at least one snapshot store')
    return stores


def _seed(selection):
    value = selection['options']['seed_run']
    if not isinstance(value, str):
        raise ValueError('Quartermaster seed_run must be an absolute owned run directory')
    root = Path(value)
    if not root.is_absolute() or root.is_symlink():
        raise ValueError('Quartermaster seed_run must be an absolute owned run directory')
    root = root.resolve()
    initial = report.read_json(root / 'selection.json')
    runtime = report.read_json(root / 'runtime.json')
    if (initial.get('suite') != SUITE or initial.get('cases') != ['seed'] or initial.get('kind') != 'sp'
            or initial.get('mods') != selection['mods'] or initial.get('languages') != selection['languages']
            or initial.get('options', {}).get('legacy_profile', False) is not selection['options'].get('legacy_profile', False)
            or Path(runtime['roles']['client1']['cache']) != root / 'client1'):
        raise ValueError('Quartermaster seed must have matching mods/language and its own SP cache')
    fresh = report.build_report(root, {'suites': definitions()})
    if fresh['status'] != 'passed' or fresh['runtime']['status'] != 'clean':
        raise ValueError('Quartermaster seed needs fresh successful assertions, provenance and clean logs')
    process = fresh['execution']['processes']['client1']
    if type(process.get('exit_code')) is not int or type(process.get('pid')) is not int or process['pid'] <= 0:
        raise ValueError('Quartermaster seed process was not stopped')
    try:
        os.kill(process['pid'], 0)
    except ProcessLookupError:
        pass
    else:
        raise ValueError('Quartermaster seed process is still alive')
    return root, _stores(root / 'client1')


def sources(project, selection):
    paths = sorted((Path(project) / 'tests/native_queue' / selection['suite']).rglob('*.lua'))
    paths.append(Path(project) / 'tests/native_queue/startup/client/ZZStartup.lua')
    if selection.get('options', {}).get('legacy_profile'):
        paths.extend([Path(legacy_profile.__file__), Path(legacy_profile.craft_wishlist.__file__)])
    if selection['suite'] == TRANSFER_SUITE:
        from . import quartermaster_placement
        paths += [Path(project) / 'tests/native_queue/health/shared/QueueHealthEvents.lua',
                  Path(project) / 'tests/native_queue/support/QueueEnergyPlacement.lua',
                  Path(__file__).parents[1] / 'placement.py', Path(quartermaster_placement.__file__),
                  Path(project) / 'tests/test_queue_quartermaster.py',
                  Path(project) / 'tests/test_queue_placement.py',
                  Path(project) / 'tests/test_queue_quartermaster_placement.lua']
    if selection['cases'] == ['reload']:
        seed, stores = _seed(selection)
        paths.extend(stores.values())
        if selection['options'].get('legacy_profile'):
            paths.extend(legacy_profile.wishlist_sources(seed / 'client1'))
        paths += [seed / name for name in ('selection.json', 'runtime.json', 'execution.json', 'manifest.json',
                            'source-manifest.json', 'snapshot-hashes.json', 'client1-launch.log')]
    return paths


def stage(project, output, game, jdk, selection, locations, runtime):
    validate(selection)
    cache = Path(runtime['roles']['client1']['cache'])
    client = cache / 'mods/ActionQueueTest/42/media/lua/client'
    shutil.copy2(Path(project) / 'tests/native_queue/startup/client/ZZStartup.lua', client / 'ZZStartup.lua')
    marker = TRANSFER_MARKER if selection['suite'] == TRANSFER_SUITE else MARKER
    runtime.setdefault('fixture', {})['failure_markers'] = [marker + 'FAIL ']
    if selection['suite'] == TRANSFER_SUITE:
        shared = client.parent / 'shared'
        shared.mkdir(parents=True, exist_ok=True)
        shutil.copy2(Path(project) / 'tests/native_queue/health/shared/QueueHealthEvents.lua', shared)
    seed = None
    if selection['cases'] == ['reload']:
        seed, stores = _seed(selection)
        if Path(report.read_json(seed / 'runtime.json')['game']) != Path(game):
            raise ValueError('Quartermaster seed uses a different game')
        before = mod_inputs.manifest_files(report.read_json(seed / 'manifest.json'))
        if before != {identifier: mod_inputs.hashes(Path(path)) for identifier, path in locations.items()}:
            raise ValueError('Quartermaster seed uses different mod contents')
        _stores(cache, fresh=True)
        for relative, source in stores.items():
            target = cache / relative
            target.parent.mkdir(parents=True, exist_ok=True)
            with source.open('rb') as reader, target.open('xb') as writer:
                shutil.copyfileobj(reader, writer)
    if selection.get('options', {}).get('legacy_profile'):
        legacy_profile.stage(cache, seed / 'client1' if seed else None)


def complete(selection, role, text):
    marker = TRANSFER_MARKER if selection['suite'] == TRANSFER_SUITE else MARKER
    return role == 'client1' and len(re.findall(re.escape(marker) + 'COMPLETE case='
            + selection['cases'][0] + r'(?:\s|$)', text)) == 1


def verify(root, selection, catalog):
    if selection['suite'] == TRANSFER_SUITE:
        return _verify_transfers(Path(root), selection)
    root = Path(root)
    issues, generations, revisions, creators, stores = [], [], [], [], []
    try:
        text = (root / 'client1-launch.log').read_text(errors='replace')
        case = selection['cases'][0]
        if not complete(selection, 'client1', text) or MARKER + 'FAIL ' in text:
            raise ValueError('Missing successful Quartermaster preset completion')
        pattern = (re.escape(MARKER) + r'RULE index=([12]) gen=(\S+) rev=(\d+) '
                   r'creator=(nil|s(?:[0-9a-f]{4})*) mode=(all|any) resolved=true')
        matches = re.findall(pattern, text)
        if (len(matches) != 2 or [(index, mode) for index, _, _, _, mode in matches] != [('1', 'all'), ('2', 'any')]
                or any(revision != '2' for _, _, revision, _, _ in matches)):
            raise ValueError('Missing ordered native preset generation/rule/resolver assertions')
        generations = [generation for _, generation, _, _, _ in matches]
        revisions = [revision for _, _, revision, _, _ in matches]
        creators = [creator for _, _, _, creator, _ in matches]
        stores = _stores(root / 'client1')
        seed = None
        if case == 'reload':
            seed, previous_stores = _seed(selection)
            previous = (seed / 'client1-launch.log').read_text(errors='replace')
            if re.findall(pattern, previous) != matches:
                raise ValueError('Reload changed preset generations, revisions or creators')
            if (previous_stores.keys() != stores.keys()
                    or any(source.read_bytes() != stores[path].read_bytes() for path, source in previous_stores.items())):
                raise ValueError('Reload changed the persisted global store files')
        if selection.get('options', {}).get('legacy_profile'):
            legacy_profile.verify(root / 'client1', text, stores, seed / 'client1' if seed else None)
    except (OSError, ValueError, KeyError) as error:
        issues.append(str(error))
    return {'issues': issues, 'outcomes': [{'actor': 'client1', 'case': selection['cases'][0],
            'status': 'failed' if issues else 'passed', 'reason': '; '.join(issues)}],
            'evidence': {'generations': generations, 'revisions': revisions, 'creators': creators,
                         'stores': [path.as_posix() for path in stores],
                         'legacy_profile': selection.get('options', {}).get('legacy_profile', False) and not issues,
                         'limits': ['SP global stores in a fresh world; no Host or physical UI input coverage.']}}


def _verify_transfers(root, selection):
    from . import quartermaster_placement
    issues = []
    try:
        text = (root / 'client1-launch.log').read_text(errors='replace')
        expected = list(quartermaster_placement.OUTCOMES)
        if re.findall(re.escape(TRANSFER_MARKER) + r'([^\r\n]+)', text) != expected:
            raise ValueError('Missing, duplicate, reordered or incorrect native transfer outcomes')
        foreign = [path.read_text(errors='replace') for path in root.glob('*-launch.log')
                   if path.name != 'client1-launch.log']
        quartermaster_placement.validate(selection, text, foreign)
    except (OSError, ValueError) as error:
        issues.append(str(error))
    return {'issues': issues, 'outcomes': [{'actor': 'client1', 'case': 'manifest',
            'status': 'failed' if issues else 'passed', 'reason': '; '.join(issues)}],
            'evidence': {'limits': ['SP only; programmatic UI callbacks and native actions, no physical input or Host.']}}
