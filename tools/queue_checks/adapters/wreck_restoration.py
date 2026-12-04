"""Native wreck payment/removal and exact borrowed torch/mask restoration, without P4."""
from pathlib import Path
import shutil
from .. import receipts, placement
from .razor_restoration import MODS, audit_bridge

SUITE = 'wreck-restoration'
PREFIX = '[WRECK_RESTORATION] '
CASES = ['complete', 'force-stop', 'complete-editor-off']


def definitions():
    return {SUITE: dict(status='ready', clients=1, default_mods=list(MODS), cases=[
        dict(id=case, kinds=['sp', 'mp'], modes=['toolkit'], languages=['EN'],
             producer='fixture', capability='effect') for case in CASES])}


def validate(selection):
    cases = selection.get('cases')
    if (type(cases) is not list or not cases or cases != [c for c in CASES if c in cases]
            or selection.get('kind') not in ('sp', 'mp') or selection.get('mode') != 'toolkit'
            or type(selection.get('clients')) is not int or selection['clients'] != 1
            or selection.get('languages') != ['EN'] or selection.get('mods') != MODS
            or selection.get('options', {}).get('world_template')
            or selection['kind'] == 'mp' and selection.get('options', {}).get('mp_host') is not True):
        raise ValueError('Wreck restoration requires ordered fresh Toolkit SP/menu Host cases, one EN actor and selected pack without P4')


def verifier_sources(project, selection):
    return [Path(__file__).with_name('wreck_restoration_verifier.py'), Path(receipts.__file__), Path(placement.__file__)]


def sources(project, selection):
    root = Path(project) / 'tests/native_queue'
    return [*sorted((root / SUITE).rglob('*.lua')), *sorted((root / 'startup').rglob('*.lua')),
            root / 'support/QueueVehicleServiceLayout.lua', root / 'support/QueueEnergyPlacement.lua', root / 'support/QueuePreflight.lua',
            root / 'health/shared/QueueHealthEvents.lua', Path(__file__), Path(__file__).with_name('razor_restoration.py'),
            Path(__file__).with_name('tv_controls.py'), Path(__file__).parents[1] / 'mod_selection.py',
            *verifier_sources(project, selection)]


def stage(project, output, game, jdk, selection, locations, runtime):
    validate(selection)
    audit_bridge(locations)
    root = Path(project) / 'tests/native_queue'
    for role in runtime['roles'].values():
        lua = Path(role['cache']) / 'mods/ActionQueueTest/42/media/lua'
        shutil.copy2(root / 'support/QueueVehicleServiceLayout.lua', lua / 'shared')
        for relative in ('startup/client/ZZStartup.lua', 'startup/server/ZZStartupServer.lua',
                         'health/shared/QueueHealthEvents.lua'):
            source = root / relative
            shutil.copy2(source, lua / source.parent.name / source.name)
    runtime.setdefault('fixture', {}).update(server_ready='[STARTUP_TEST] SERVER_READY',
        failure_markers=['[QUEUE_TEST] FAIL wreck-restoration'], sandbox={'Zombies': 6, 'MinutesPerPage': 2.0})


def complete(selection, role, text):
    try:
        return role == 'client1' and receipts.records(text, PREFIX, 'COMPLETE') == [dict(cases=selection['cases'])]
    except (ValueError, TypeError):
        return False


def verify(root, selection, catalog):
    from ..provenance import run_verifier
    return run_verifier(Path(__file__).with_name('wreck_restoration_verifier.py'), __package__, root, selection, catalog)
