"""Native selected-mod medical/music and field tool restoration without P4."""
from pathlib import Path
import shutil

from .. import receipts
from .razor_restoration import MODS, audit_bridge

SUITE = 'mod-tool-restoration'
PREFIX = '[MOD_TOOL_RESTORATION] '
CASES = ['medical-disinfect', 'medical-stitch', 'music-disassemble', 'towel-stop', 'towel-deplete', 'ground-fill', 'fishing-attach', 'fishing-food', 'fishing-remove', 'fishing-hook', 'fishing-line', 'fishing-cancel', 'fishing-force-reequip', 'farming-water', 'farming-water-control', 'farming-fertilize', 'farming-compost', 'farming-remove', 'farming-cure-mildew', 'farming-cure-flies', 'farming-dig', 'farming-add-compost', 'farming-compost-last-use', 'farming-water-cancel', 'farming-water-cancel-force', 'farming-water-cancel-choice', 'upgrade-install', 'upgrade-remove', 'upgrade-remove-bulk', 'upgrade-install-stop-pickup-force', 'upgrade-install-stop-prep', 'upgrade-install-stop-prep-force', 'upgrade-install-stop-body', 'upgrade-install-stop-body-force', 'upgrade-remove-bulk-stop-prep', 'upgrade-remove-bulk-stop-prep-force', 'upgrade-remove-bulk-stop-body', 'upgrade-remove-bulk-stop-body-force', 'upgrade-remove-bulk-stop-second', 'upgrade-remove-bulk-stop-second-force', 'firearm-eject', 'firearm-insert', 'firearm-rack', 'firearm-rack-eject-rack', 'firearm-reload', 'firearm-unload', 'firearm-radial-insert', 'firearm-smart-reload', 'firearm-insert-stop-prep', 'firearm-insert-stop-prep-force', 'firearm-insert-stop-body', 'firearm-insert-stop-body-force', 'firearm-insert-stop-rack', 'firearm-insert-stop-rack-force']


CASES += ['worksite-build', 'worksite-grass', 'worksite-plumbing', 'worksite-barricade', 'worksite-grave', 'worksite-ore', 'worksite-demolition', 'worksite-metal-control', 'worksite-metal']


def definitions():
    return {SUITE: dict(status='ready', clients=1, default_mods=list(MODS), cases=[
        dict(id=case, kinds=['sp', 'mp'], languages=['EN'], modes=['toolkit'],
             producer='fixture', capability='effect') for case in CASES])}


def validate(selection):
    cases, options = selection.get('cases'), selection.get('options', {})
    if (type(cases) is not list or not cases or cases != [case for case in CASES if case in cases]
            or selection.get('kind') not in ('sp', 'mp') or selection.get('mode') != 'toolkit'
            or selection.get('clients') != 1 or type(selection.get('clients')) is not int
            or selection.get('languages') != ['EN'] or selection.get('mods') != MODS
            or type(options.get('queue_editor_enabled', True)) is not bool
            or options.get('world_template') or options.get('seed_run')
            or selection['kind'] == 'mp' and options.get('mp_host') is not True):
        raise ValueError('Mod tool restoration requires ordered fresh SP/menu Host cases, selected pack without P4 and a boolean editor setting')


def sources(project, selection):
    root = Path(project) / 'tests/native_queue'
    return [*sorted((root / SUITE).rglob('*.lua')), *sorted((root / 'startup').rglob('*.lua')),
            root / 'health/shared/QueueHealthEvents.lua', root / 'support/QueueEnergyPlacement.lua',
            root / 'support/QueuePreflight.lua', Path(__file__), Path(__file__).with_name('razor_restoration.py'),
            *verifier_sources(project, selection)]


def stage(project, output, game, jdk, selection, locations, runtime):
    validate(selection)
    bridges = []
    if 'towel-deplete' in selection['cases']:
        bridges.extend(('DryTowelReceipt', 'DryTowelReceipt$NativeCopy', 'DryTowelReceipt$NativeReplacement'))
    if 'ground-fill' in selection['cases']:
        bridges.append('GroundSackSource')
    audit_bridge(locations, bridges)
    root = Path(project) / 'tests/native_queue'
    for role in runtime['roles'].values():
        lua = Path(role['cache']) / 'mods/ActionQueueTest/42/media/lua'
        for relative in ['startup/client/ZZStartup.lua', 'startup/server/ZZStartupServer.lua',
                         'health/shared/QueueHealthEvents.lua']:
            source = root / relative
            shutil.copy2(source, lua / source.parent.name / source.name)
    runtime.setdefault('fixture', {}).update(server_ready='[STARTUP_TEST] SERVER_READY',
        failure_markers=['[QUEUE_TEST] FAIL mod-tool-restoration'], sandbox={'Zombies': 6, 'FirearmJamMultiplier': 0.0})


def complete(selection, role, text):
    try:
        return role == 'client1' and receipts.records(text, PREFIX, 'COMPLETE') == [dict(cases=selection['cases'])]
    except (ValueError, TypeError):
        return False


def verifier_sources(project, selection):
    return [Path(__file__).with_name('mod_tool_restoration_verifier.py'), Path(receipts.__file__),
            Path(project) / 'tests/test_queue_mod_tool_restoration.py',
            Path(__file__).with_name('field_restoration_verifier.py'),
            Path(__file__).with_name('worksite_restoration_verifier.py'),
            Path(__file__).with_name('worksite_build_verifier.py'),
            Path(project) / 'tests/test_worksite_build_receipts.py',
            Path(project) / 'tests/test_field_restoration_receipts.py',
            Path(__file__).with_name('fishing_restoration_verifier.py'),
            Path(project) / 'tests/test_fishing_restoration_receipts.py',
            Path(__file__).with_name('farming_restoration_verifier.py'),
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
