"""Stock battery effects and exact borrowed screwdriver settlement."""
from pathlib import Path
import shutil
from .. import placement, receipts
from .razor_restoration import MODS, audit_bridge

SUITE = 'vehicle-part-restoration'
PREFIX = '[VEHICLE_PART_RESTORATION] '
CASES = ['uninstall-bag', 'install-bag', 'uninstall-ground', 'uninstall-nearby', 'install-failed-host']


def definitions():
    return {SUITE: dict(status='ready', clients=1, default_mods=list(MODS), cases=[
        dict(id=case, kinds=['mp'] if case == 'install-failed-host' else ['sp', 'mp'], modes=['toolkit'], languages=['EN'], producer='fixture', capability='effect')
        for case in CASES])}


def validate(selection):
    cases = selection.get('cases')
    if (not isinstance(cases, list) or not cases or any(case not in CASES for case in cases)
            or len(cases) != len(set(cases))
            or ('uninstall-bag' in cases and 'install-bag' in cases and cases[:2] != ['uninstall-bag', 'install-bag'])
            or selection.get('kind') not in ('sp', 'mp') or selection.get('mode') != 'toolkit'
            or 'install-failed-host' in cases and selection.get('kind') != 'mp'
            or selection.get('clients') != 1 or selection.get('languages') != ['EN'] or selection.get('mods') != MODS
            or selection.get('options', {}).get('world_template')
            or selection['kind'] == 'mp' and selection.get('options', {}).get('mp_host') is not True):
        raise ValueError('Vehicle part restoration requires ordered fresh SP/menu Host cases and the selected pack without P4')


def verifier_sources(project, selection):
    return [Path(project) / 'tests/test_queue_vehicle_part_restoration.py', Path(__file__).with_name('vehicle_part_restoration_verifier.py'), Path(placement.__file__), Path(receipts.__file__)]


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
    runtime.setdefault('fixture', {}).update(server_ready='[STARTUP_TEST] SERVER_READY',
        failure_markers=['[QUEUE_TEST] FAIL vehicle-part-restoration'], sandbox={'Zombies': 6, 'MinutesPerPage': 2.0})


def complete(selection, role, text):
    try:
        return role == 'client1' and receipts.records(text, PREFIX, 'COMPLETE') == [dict(cases=selection['cases'])]
    except (ValueError, TypeError):
        return False


def verify(root, selection, catalog):
    from ..provenance import run_verifier
    return run_verifier(Path(__file__).with_name('vehicle_part_restoration_verifier.py'), __package__, root, selection, catalog)
