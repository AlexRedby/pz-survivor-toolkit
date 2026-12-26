"""Stock single-can vehicle refuelling/siphoning, exact sources and original grip."""
from pathlib import Path
import shutil
from .. import receipts
from .razor_restoration import MODS, audit_bridge

SUITE = 'vehicle-fuel-restoration'
PREFIX = '[VEHICLE_FUEL_RESTORATION] '
CASES = ['radial-bag', 'context-bag', 'radial-held', 'context-held', 'radial-bag-editor-off', 'context-bag-editor-off',
         'siphon-radial-bag', 'siphon-context-bag', 'siphon-radial-held',
         'siphon-radial-bag-editor-off', 'siphon-context-bag-editor-off',
         'context-manual-can-editor-off', 'siphon-context-manual-secondary-editor-off',
         'siphon-context-manual-hose-editor-off', 'siphon-context-manual-primary-editor-off',
         'add-all-bag', 'take-all-bag', 'add-all-bag-editor-off', 'take-all-bag-editor-off',
         'station-editor-on', 'station-editor-off',
         'pump-can-bag', 'pump-can-bag-editor-off', 'pump-can-stop',
         'pump-can-residual', 'pump-can-residual-editor-off', 'pump-can-residual-native',
         'generator-can-bag', 'generator-can-bag-editor-off', 'generator-can-stop',
         'pump-fill-all-bag', 'pump-fill-all-bag-editor-off', 'pump-fill-all-stop', 'pump-fill-all-finite',
         'generator-add-all-bag', 'generator-add-all-bag-editor-off', 'generator-add-all-stop',
         'generator-add-all-capacity', 'pump-fill-all-tight-bag']


def definitions():
    return {SUITE: dict(status='ready', clients=1, default_mods=list(MODS), cases=[
        dict(id=case, kinds=['sp', 'mp'], modes=['toolkit'], languages=['EN'], producer='fixture', capability='effect')
        for case in CASES])}


def validate(selection):
    cases = selection.get('cases')
    if (not isinstance(cases, list) or not cases or cases != [c for c in CASES if c in cases]
            or selection.get('kind') not in ('sp', 'mp') or selection.get('mode') != 'toolkit'
            or selection.get('clients') != 1 or selection.get('languages') != ['EN'] or selection.get('mods') != MODS
            or selection.get('options', {}).get('world_template')
            or selection['kind'] == 'mp' and selection.get('options', {}).get('mp_host') is not True):
        raise ValueError('Vehicle fuel restoration requires ordered fresh SP/menu Host cases and the selected pack without P4')


def verifier_sources(project, selection):
    return [Path(__file__).with_name('vehicle_fuel_restoration_verifier.py'), Path(receipts.__file__)]


def sources(project, selection):
    root = Path(project) / 'tests/native_queue'
    return [*sorted((root / SUITE).rglob('*.lua')), *sorted((root / 'startup').rglob('*.lua')),
            root / 'support/QueueVehicleServiceLayout.lua', root / 'support/QueueEnergyPlacement.lua', root / 'support/QueuePreflight.lua',
            root / 'health/shared/QueueHealthEvents.lua', Path(__file__), *verifier_sources(project, selection)]


def stage(project, output, game, jdk, selection, locations, runtime):
    validate(selection)
    audit_bridge(locations)
    root = Path(project) / 'tests/native_queue'
    for role in runtime['roles'].values():
        lua = Path(role['cache']) / 'mods/ActionQueueTest/42/media/lua'
        shutil.copy2(root / 'support/QueueVehicleServiceLayout.lua', lua / 'shared')
        for relative in ('startup/client/ZZStartup.lua', 'startup/server/ZZStartupServer.lua', 'health/shared/QueueHealthEvents.lua'):
            source = root / relative
            shutil.copy2(source, lua / source.parent.name / source.name)
    sandbox = {'Zombies': 6, 'MinutesPerPage': 2.0}
    if any(case.startswith(('station-', 'pump-can-', 'pump-fill-all-')) for case in selection['cases']):
        sandbox.update(AllowExteriorGenerator=True, FuelStationGasInfinite=False)
    runtime.setdefault('fixture', {}).update(server_ready='[STARTUP_TEST] SERVER_READY',
        failure_markers=['[QUEUE_TEST] FAIL vehicle-fuel-restoration'], sandbox=sandbox)


def complete(selection, role, text):
    try:
        return role == 'client1' and receipts.records(text, PREFIX, 'COMPLETE') == [dict(cases=selection['cases'])]
    except (ValueError, TypeError):
        return False


def verify(root, selection, catalog):
    from ..provenance import run_verifier
    return run_verifier(Path(__file__).with_name('vehicle_fuel_restoration_verifier.py'), __package__, root, selection, catalog)
