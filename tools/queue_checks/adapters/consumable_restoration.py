"""Native consumption, emptied-vessel and exact compost replacement restoration."""
from pathlib import Path
import shutil

from .. import receipts
from .razor_restoration import MODS, audit_bridge

SUITE = 'consumable-restoration'
PREFIX = '[CONSUMABLE_RESTORATION] '
STOP_CASES = ['food-stop', 'fluid-empty-stop']
ROW_CANCEL_CASES = ['food-row-cancel', 'fluid-empty-row-cancel']
CASES = ['compost', 'food-partial', 'food-consumed', 'fluid-empty', *STOP_CASES, *ROW_CANCEL_CASES]
PRODUCERS = {'food-partial': 'ISInventoryPaneContextMenu.onEatItems',
             'food-consumed': 'ISInventoryPaneContextMenu.onEatItems',
             'fluid-empty': 'ISFluidContainerMenu.emptyFluidContainer',
             'compost': 'ISWorldObjectContextMenu.onGetCompost',
             'food-stop': 'ISInventoryPaneContextMenu.onEatItems',
             'fluid-empty-stop': 'ISFluidContainerMenu.emptyFluidContainer',
             'food-row-cancel': 'ISInventoryPaneContextMenu.onEatItems',
             'fluid-empty-row-cancel': 'ISFluidContainerMenu.emptyFluidContainer'}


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
            or (any(case in ROW_CANCEL_CASES for case in cases) and not options.get('queue_editor_enabled', True))
            or type(options.get('legacy_force_reequip', False)) is not bool
            or options.get('world_template') or options.get('seed_run')
            or selection['kind'] == 'mp' and options.get('mp_host') is not True):
        raise ValueError('Consumable restoration requires ordered fresh SP/menu Host cases, selected pack without P4 and a boolean editor setting')


def sources(project, selection):
    root = Path(project) / 'tests/native_queue'
    return [*sorted((root / SUITE).rglob('*.lua')), *sorted((root / 'startup').rglob('*.lua')),
            root / 'health/shared/QueueHealthEvents.lua', root / 'support/QueueEnergyPlacement.lua',
            Path(__file__), *verifier_sources(project, selection)]


def stage(project, output, game, jdk, selection, locations, runtime):
    validate(selection)
    audit_bridge(locations)
    root = Path(project) / 'tests/native_queue'
    for role in runtime['roles'].values():
        lua = Path(role['cache']) / 'mods/ActionQueueTest/42/media/lua'
        for relative in ['startup/client/ZZStartup.lua', 'startup/server/ZZStartupServer.lua',
                         'health/shared/QueueHealthEvents.lua']:
            source = root / relative
            shutil.copy2(source, lua / source.parent.name / source.name)
    runtime.setdefault('fixture', {}).update(server_ready='[STARTUP_TEST] SERVER_READY',
        failure_markers=['[QUEUE_TEST] FAIL consumable-restoration'], sandbox={'Zombies': 6})


def complete(selection, role, text):
    try:
        return role == 'client1' and receipts.records(text, PREFIX, 'COMPLETE') == [dict(cases=selection['cases'])]
    except (ValueError, TypeError):
        return False


def verifier_sources(project, selection):
    return [Path(__file__).with_name('consumable_restoration_verifier.py'), Path(receipts.__file__),
            Path(project) / 'tests/test_queue_consumable_restoration.py']


def verify(root, selection, catalog):
    from ..provenance import run_verifier
    return run_verifier(Path(__file__).with_name('consumable_restoration_verifier.py'), __package__, root, selection, catalog)


def mode_mod_options(selection):
    if selection.get('options', {}).get('legacy_force_reequip') is True:
        # The non-default context menu preference proves migration read the legacy profile.
        return ('tickbox|P4TidyUpMeister|UseContextMenu|false\n'
                'tickbox|P4TidyUpMeister|ForceReequip|true\n')
