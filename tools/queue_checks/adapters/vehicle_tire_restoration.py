"""Stock tire pressure callbacks, worn pump source and a bare-handed control."""
from pathlib import Path
import shutil
from .. import placement, receipts
from .razor_restoration import MODS, audit_bridge

SUITE = 'vehicle-tire-restoration'
PREFIX = '[VEHICLE_TIRE_RESTORATION] '
CASES = ['inflate-bag', 'deflate-bare', 'inflate-stop-force-off', 'inflate-adjacent']
ADJACENT = 'inflate-adjacent'


def definitions():
    checks = {
        'repeat-same': {ADJACENT: {'sharedPumpVerified': True}},
        'return-items': {ADJACENT: {'pumpReturnVerified': True}},
        'move-dependent': {ADJACENT: {'protectedMoveVerified': True}},
        'server-authority': {ADJACENT: {'serverAuthorityVerified': True}},
    }
    return {SUITE: dict(status='ready', clients=1, default_mods=list(MODS),
        scenario_actions={'adjacent-tire-inflate': dict(mods=list(MODS), checks=checks, scope=(
            'Two stock mechanics-menu inflates share one borrowed pump across the exact '
            'mounted front tires of one vehicle. Toolkit rejects moving the pending second '
            'operation before the active first inflate and preserves the queued reader. '
            'Both runs verify pump return to the exact worn bag before the reader and Host '
            'verifies both pressures and item state independently.'))},
        cases=[dict(id=case, kinds=['sp', 'mp'], modes=['toolkit', 'native'] if case == ADJACENT else ['toolkit'],
                    languages=['EN'], producer='fixture', capability='effect') for case in CASES])}


def validate(selection):
    cases = selection.get('cases')
    mode, options = selection.get('mode'), selection.get('options', {})
    if (not isinstance(cases, list) or not cases or cases != [c for c in CASES if c in cases]
            or selection.get('kind') not in ('sp', 'mp') or mode not in ('toolkit', 'native')
            or selection.get('clients') != 1 or selection.get('languages') != ['EN'] or selection.get('mods') != MODS
            or type(options.get('queue_editor_enabled', True)) is not bool or options.get('world_template')
            or selection['kind'] == 'mp' and options.get('mp_host') is not True
            or mode == 'native' and (cases != [ADJACENT] or options.get('queue_editor_enabled', False))):
        raise ValueError('Vehicle tire restoration requires ordered fresh SP/menu Host cases and the selected pack without P4')


def mode_mod_options(selection):
    if selection['cases'] == [ADJACENT]:
        editor = selection['mode'] == 'toolkit' and selection.get('options', {}).get('queue_editor_enabled', True)
        return f'tickbox|PZSurvivorToolkit|ActionQueue|{str(editor).lower()}\n'


def verifier_sources(project, selection):
    return [Path(__file__).with_name('vehicle_tire_restoration_verifier.py'), Path(placement.__file__), Path(receipts.__file__)]


def sources(project, selection):
    root = Path(project) / 'tests/native_queue'
    return [*sorted((root / SUITE).rglob('*.lua')), *sorted((root / 'startup').rglob('*.lua')),
            root / 'support/QueueVehicleServiceLayout.lua', root / 'support/QueueEnergyPlacement.lua', root / 'support/QueuePreflight.lua',
            root / 'support/QueueScenarioChecks.lua',
            root / 'health/shared/QueueHealthEvents.lua', Path(__file__), *verifier_sources(project, selection)]


def stage(project, output, game, jdk, selection, locations, runtime):
    validate(selection)
    audit_bridge(locations)
    root = Path(project) / 'tests/native_queue'
    for role in runtime['roles'].values():
        lua = Path(role['cache']) / 'mods/ActionQueueTest/42/media/lua'
        for name in ('QueueVehicleServiceLayout.lua', 'QueueScenarioChecks.lua'):
            shutil.copy2(root / 'support' / name, lua / 'shared')
        for relative in ('startup/client/ZZStartup.lua', 'startup/server/ZZStartupServer.lua', 'health/shared/QueueHealthEvents.lua'):
            source = root / relative
            shutil.copy2(source, lua / source.parent.name / source.name)
    runtime.setdefault('fixture', {}).update(server_ready='[STARTUP_TEST] SERVER_READY',
        failure_markers=['[QUEUE_TEST] FAIL vehicle-tire-restoration'], sandbox={'Zombies': 6, 'MinutesPerPage': 2.0})


def complete(selection, role, text):
    try:
        return role == 'client1' and receipts.records(text, PREFIX, 'COMPLETE') == [dict(cases=selection['cases'])]
    except (ValueError, TypeError):
        return False


def verify(root, selection, catalog):
    from ..provenance import run_verifier
    return run_verifier(Path(__file__).with_name('vehicle_tire_restoration_verifier.py'), __package__, root, selection, catalog)
