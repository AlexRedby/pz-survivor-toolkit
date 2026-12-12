"""Native selected-mod medical/music and field tool restoration without P4."""
from pathlib import Path
import os
import shutil
import zipfile

from .. import preparation_process, receipts
from .razor_restoration import MODS, audit_bridge

SUITE = 'mod-tool-restoration'
PREFIX = '[MOD_TOOL_RESTORATION] '
CASES = ['medical-disinfect', 'medical-stitch', 'music-explicit-equip', 'music-manual-transfer', 'music-disassemble', 'towel-stop', 'towel-deplete', 'ground-fill', 'fishing-attach', 'fishing-food', 'fishing-remove', 'fishing-hook', 'fishing-line', 'fishing-cancel', 'farming-water', 'farming-water-control', 'farming-fertilize', 'farming-compost', 'farming-remove', 'farming-cure-mildew', 'farming-cure-flies', 'farming-dig', 'farming-add-compost', 'farming-compost-last-use', 'farming-water-cancel', 'farming-water-cancel-choice', 'upgrade-install', 'upgrade-remove', 'upgrade-remove-bulk', 'upgrade-install-stop-pickup-force', 'upgrade-install-stop-prep', 'upgrade-install-stop-body', 'upgrade-remove-bulk-stop-prep', 'upgrade-remove-bulk-stop-body', 'upgrade-remove-bulk-stop-second', 'firearm-eject', 'firearm-insert', 'firearm-rack', 'firearm-rack-eject-rack', 'firearm-reload', 'firearm-unload', 'firearm-radial-insert', 'firearm-smart-reload', 'firearm-insert-stop-prep', 'firearm-insert-stop-body', 'firearm-insert-stop-rack']


CASES += ['worksite-build', 'worksite-grass', 'worksite-plumbing', 'worksite-barricade', 'worksite-grave', 'worksite-ore', 'worksite-demolition', 'worksite-metal-control', 'worksite-metal']

CASES += ['animal-butcher', 'animal-shear', 'animal-shear-stress', 'animal-shear-stop', 'animal-feed', 'animal-water']
CASES += ['animal-hook-hide', 'animal-hook-head', 'animal-hook-meat', 'animal-hook-bleed', 'animal-hook-bleed-vessel', 'animal-hook-stop', 'animal-rake', 'animal-rake-stop']
CASES += ['animal-trough', 'animal-trough-stop', 'animal-hutch', 'animal-hutch-stop', 'animal-hutch-water-short', 'animal-hutch-cleaner-short']
CASES += ['animal-lure', 'animal-lure-stop']
CASES += ['animal-slaughter', 'animal-slaughter-stop', 'animal-slaughter-unarmed']
CASES += ['repair-complete', 'repair-deplete', 'repair-stop', 'repair-explicit', 'repair-world-complete', 'repair-world-removed', 'repair-floor-complete', 'repair-floor-full', 'repair-vro-world']

CASES += ['cart-repair', 'cart-flashlight', 'cart-repair-stop']

CASES += ['archery-nock', 'archery-nock-stop']

CASES += ['cut-scythe-stop', 'cut-tree-stop']
CASES += ['compost', 'animal-feed-carried']
# Both carried cases end with the animal in hand and need a fresh loadout.
REPEAT_CASE = 'animal-feed-carried-repeat'
PEER_CASE = 'animal-care-peers'

def definitions():
    return {SUITE: dict(status='ready', clients=1, default_mods=list(MODS), cases=[
        dict(id=case, kinds=['sp', 'mp'], languages=['EN'], modes=['toolkit'],
             producer='fixture', capability='effect') for case in CASES + [REPEAT_CASE]] + [
        dict(id=PEER_CASE, kinds=['mp'], clients=2, languages=['EN', 'RU'], modes=['toolkit'],
             producer='fixture', capability='effect')])}


def validate(selection):
    cases, options = selection.get('cases'), selection.get('options', {})
    peers = cases == [PEER_CASE]
    if (type(cases) is not list or not cases or (not peers and cases != [REPEAT_CASE]
            and cases != [case for case in CASES if case in cases])
            or selection.get('kind') not in (('mp',) if peers else ('sp', 'mp')) or selection.get('mode') != 'toolkit'
            or selection.get('clients') != (2 if peers else 1) or type(selection.get('clients')) is not int
            or selection.get('languages') != (['EN', 'RU'] if peers else ['EN']) or selection.get('mods') != MODS
            or peers and (not options.get('queue_editor_enabled', True) or options.get('legacy_force_reequip'))
            or type(options.get('queue_editor_enabled', True)) is not bool
            or type(options.get('upgrade_remove_pending', False)) is not bool
            or options.get('upgrade_remove_pending') and 'upgrade-remove' not in cases
            or type(options.get('upgrade_pending_edits', False)) is not bool
            or options.get('upgrade_pending_edits') and not {'upgrade-install', 'upgrade-remove'}.intersection(cases)
            or type(options.get('repair_pending_edits', False)) is not bool
            or options.get('repair_pending_edits') and 'repair-complete' not in cases
            or type(options.get('legacy_force_reequip', False)) is not bool
            or type(options.get('compost_confirmation_delay', False)) is not bool
            or options.get('compost_confirmation_delay') and (selection['kind'] != 'mp' or 'compost' not in cases)
            or options.get('world_template') or options.get('seed_run')
            or selection['kind'] == 'mp' and options.get('mp_host') is not True):
        raise ValueError('Mod tool restoration requires ordered fresh SP/menu Host cases, selected pack without P4 and a boolean editor setting')


def sources(project, selection):
    root = Path(project) / 'tests/native_queue'
    return [*sorted((root / SUITE).rglob('*.lua')), *sorted((root / 'startup').rglob('*.lua')),
            root / 'health/shared/QueueHealthEvents.lua', root / 'animal-fixes/shared/QueueAnimalFixSetup.lua',
            root / 'support/QueueEnergyPlacement.lua',
            root / 'support/QueuePreflight.lua', root / 'consumable-restoration/shared/QueueConsumableRestoration.lua', *([root / SUITE / 'java/Main.java'] if _towel_cases(selection) else []),
            Path(__file__), Path(__file__).with_name('razor_restoration.py'),
            Path(__file__).with_name('consumable_restoration.py'),
            *verifier_sources(project, selection)]


def _towel_cases(selection):
    return any(case in ('towel-stop', 'towel-deplete') for case in selection['cases'])


def _stage_towel_probe(project, output, game, jdk, runtime):
    name = 'FieldStopProbe'
    build = Path(output) / 'towel-stop-probe'
    classes = build / 'classes'
    classes.mkdir(parents=True)
    source = Path(project) / 'tests/native_queue' / SUITE / 'java/Main.java'
    classpath = os.pathsep.join(str(Path(game) / jar) for jar in ('projectzomboid.jar', 'ZombieBuddy.jar'))
    preparation_process.run([str(Path(jdk) / 'bin/javac'), '--release', '25', '-cp', classpath,
                             '-d', str(classes), str(source)], check=True, capture_output=True, text=True, timeout=60)
    jar = build / (name + '.jar')
    with zipfile.ZipFile(jar, 'x') as archive:
        for path in sorted(classes.rglob('*.class')):
            entry = zipfile.ZipInfo(path.relative_to(classes).as_posix())
            archive.writestr(entry, path.read_bytes(), compress_type=zipfile.ZIP_DEFLATED)
    runtime.setdefault('fixture', {}).setdefault('mods', []).append(name)
    for role in runtime['roles'].values():
        layer = Path(role['cache']) / 'mods' / name / '42'
        (layer / 'media/java').mkdir(parents=True)
        (layer / 'mod.info').write_text(f'name=Disposable towel stop observation\nid={name}\nversionMin=42.22\n'
                                       f'require=\\ZombieBuddy\njavaPkgName=net.alexredby.fieldstopprobe\n'
                                       f'javaJarFile=media/java/{jar.name}\n')
        shutil.copy2(jar, layer / 'media/java' / jar.name)


def stage(project, output, game, jdk, selection, locations, runtime):
    validate(selection)
    bridges = []
    if 'towel-deplete' in selection['cases']:
        bridges.extend(('DryTowelReceipt', 'DryTowelReceipt$NativeCopy', 'DryTowelReceipt$NativeReplacement'))
    if 'ground-fill' in selection['cases']:
        bridges.append('GroundSackSource')
    audit_bridge(locations, bridges)
    if _towel_cases(selection):
        _stage_towel_probe(project, output, game, jdk, runtime)
    root = Path(project) / 'tests/native_queue'
    for role in runtime['roles'].values():
        lua = Path(role['cache']) / 'mods/ActionQueueTest/42/media/lua'
        for relative in ['startup/client/ZZStartup.lua', 'startup/server/ZZStartupServer.lua',
                         'health/shared/QueueHealthEvents.lua','animal-fixes/shared/QueueAnimalFixSetup.lua',
                         'consumable-restoration/shared/QueueConsumableRestoration.lua']:
            source = root / relative
            shutil.copy2(source, lua / source.parent.name / source.name)
    runtime.setdefault('fixture', {}).update(server_ready='[STARTUP_TEST] SERVER_READY',
        failure_markers=['[QUEUE_TEST] FAIL mod-tool-restoration'], sandbox={'Zombies': 6, 'FirearmJamMultiplier': 0.0})


def complete(selection, role, text):
    try:
        roles = ('client1', 'client2') if selection['cases'] == [PEER_CASE] else ('client1',)
        return role in roles and receipts.records(text, PREFIX, 'COMPLETE') == [dict(cases=selection['cases'])]
    except (ValueError, TypeError):
        return False


def verifier_sources(project, selection):
    return [Path(__file__).with_name('mod_tool_restoration_verifier.py'), Path(receipts.__file__),
            Path(__file__).with_name('consumable_restoration_verifier.py'),
            Path(__file__).with_name('release_acceptance_verifier.py'),
            Path(project) / 'tests/test_queue_mod_tool_restoration.py',
            Path(project) / 'tests/test_queue_release_acceptance.py',
            Path(__file__).with_name('field_restoration_verifier.py'),
            Path(__file__).with_name('worksite_restoration_verifier.py'),
            Path(__file__).with_name('worksite_build_verifier.py'),
            Path(__file__).with_name('animal_restoration_verifier.py'),
            Path(__file__).with_name('hook_restoration_verifier.py'),
            Path(__file__).with_name('rake_restoration_verifier.py'),
            Path(__file__).with_name('trough_restoration_verifier.py'),
            Path(project) / 'tests/test_trough_restoration_receipts.py',
            Path(__file__).with_name('lure_restoration_verifier.py'),
            Path(project) / 'tests/test_lure_restoration_receipts.py',
            Path(__file__).with_name('slaughter_restoration_verifier.py'),
            Path(project) / 'tests/test_slaughter_restoration_receipts.py',
            Path(__file__).with_name('hutch_restoration_verifier.py'),
            Path(project) / 'tests/test_hutch_restoration_receipts.py',
            Path(project) / 'tests/test_hook_restoration_receipts.py',
            Path(project) / 'tests/test_rake_restoration_receipts.py',
            Path(project) / 'tests/test_worksite_build_receipts.py',
            Path(project) / 'tests/test_field_restoration_receipts.py',
            Path(__file__).with_name('fishing_restoration_verifier.py'),
            Path(project) / 'tests/test_fishing_restoration_receipts.py',
            Path(__file__).with_name('farming_restoration_verifier.py'),
            Path(__file__).with_name('archery_restoration_verifier.py'),
            Path(__file__).with_name('vegetation_stop_verifier.py'),
            Path(__file__).with_name('weapon_upgrade_restoration_verifier.py'),
            Path(__file__).with_name('weapon_upgrade_lifecycle_verifier.py'),
            Path(project) / 'tests/test_weapon_upgrade_lifecycle_receipts.py',
            Path(__file__).with_name('firearm_restoration_verifier.py'),
            Path(__file__).with_name('firearm_grouped_verifier.py'),
            Path(__file__).with_name('firearm_stop_verifier.py'),
            Path(project) / 'tests/test_firearm_stop_receipts.py',
            Path(project) / 'tests/test_firearm_restoration_receipts.py',
            Path(project) / 'tests/test_farming_restoration_receipts.py']


def verify(root, selection, catalog):
    from ..provenance import run_verifier
    return run_verifier(Path(__file__).with_name('mod_tool_restoration_verifier.py'), __package__, root, selection, catalog)


def mode_mod_options(selection):
    from .consumable_restoration import mode_mod_options as legacy_profile
    return legacy_profile(selection)
