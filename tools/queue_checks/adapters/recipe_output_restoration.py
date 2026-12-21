"""Batched native recipe placement, exact consumption and concurrent result ownership."""
from pathlib import Path
import shutil
from .. import receipts
from .razor_restoration import MODS, audit_bridge

SUITE = 'recipe-output-restoration'
PREFIX = '[RECIPE_OUTPUT_RESTORATION] '
CASES = ['open-on', 'open-off', 'jar-on', 'jar-off', 'unpack-on', 'unpack-off',
         'dismantle-on', 'dismantle-off', 'dismantle-tools-separate', 'mixed-dismantle', 'open-eat', 'open-eatsmart', 'world-open-reachable', 'world-open-lost-reach', 'world-unpack-cancel-one', 'floor-open-reachable', 'floor-unpack-reachable', 'floor-open-lost-reach', 'can-water-opener', 'can-mystery-opener', 'can-dented-opener',
         'can-water-knife', 'can-dented-knife', 'can-labeled-knife', 'can-mystery-knife', 'can-mystery-off']


def definitions():
    return {SUITE: dict(status='ready', clients=1, default_mods=list(MODS), cases=[
        dict(id=case, kinds=['sp'] if case in ('world-unpack-cancel-one','can-mystery-knife') else ['mp']if case=='can-mystery-off'else ['sp', 'mp'], languages=['EN'], modes=['toolkit'],
             producer='fixture', capability='effect') for case in CASES])}


def validate(selection):
    cases, options = selection.get('cases'), selection.get('options', {})
    if type(cases)is list and 'can-mystery-off'in cases and selection.get('kind')!='mp':
        raise ValueError('The native mystery no-return control is scoped to menu Host')
    if type(cases)is list and 'can-mystery-knife'in cases and selection.get('kind')!='sp':
        raise ValueError('The additional stock mystery-knife recipe regression is scoped to SP')
    if (type(cases) is list and 'world-unpack-cancel-one' in cases
            and (selection.get('kind')!='sp' or options.get('queue_editor_enabled',True) is not True)):
        raise ValueError('One pending world return cancellation requires SP and the enabled editor')
    if (type(cases) is not list or not cases or cases != [case for case in CASES if case in cases]
            or selection.get('kind') not in ('sp', 'mp') or selection.get('mode') != 'toolkit'
            or type(selection.get('clients')) is not int or selection['clients'] != 1
            or selection.get('languages') != ['EN'] or selection.get('mods') != MODS
            or type(options.get('queue_editor_enabled', True)) is not bool
            or options.get('world_template') or options.get('seed_run')
            or selection['kind'] == 'mp' and options.get('mp_host') is not True):
        raise ValueError('Recipe outputs require ordered fresh SP/menu Host cases, selected pack without P4 and a boolean editor setting')


def sources(project, selection):
    root = Path(project) / 'tests/native_queue'
    return [*sorted((root / SUITE).rglob('*.lua')), *sorted((root / SUITE).rglob('*.txt')),
            *sorted((root / 'startup').rglob('*.lua')), root / 'health/shared/QueueHealthEvents.lua',
            root / 'support/QueueEnergyPlacement.lua', Path(__file__), *verifier_sources(project, selection)]


def stage(project, output, game, jdk, selection, locations, runtime):
    validate(selection)
    audit_bridge(locations)
    root = Path(project) / 'tests/native_queue'
    for role in runtime['roles'].values():
        layer = Path(role['cache']) / 'mods/ActionQueueTest/42'
        lua = layer / 'media/lua'
        for relative in ['startup/client/ZZStartup.lua', 'startup/server/ZZStartupServer.lua',
                         'health/shared/QueueHealthEvents.lua']:
            source = root / relative
            shutil.copy2(source, lua / source.parent.name / source.name)
        scripts = layer / 'media/scripts'
        scripts.mkdir(parents=True, exist_ok=True)
        shutil.copy2(root / SUITE / 'recipes.txt', scripts / 'r08-recipes.txt')
    runtime.setdefault('fixture', {}).update(server_ready='[STARTUP_TEST] SERVER_READY',
        failure_markers=['[QUEUE_TEST] FAIL recipe-output-restoration'], sandbox={'Zombies': 6, 'MinutesPerPage': 2.0})


def complete(selection, role, text):
    try:
        return role == 'client1' and receipts.records(text, PREFIX, 'COMPLETE') == [dict(cases=selection['cases'])]
    except (ValueError, TypeError):
        return False


def verifier_sources(project, selection):
    return [Path(__file__).with_name('recipe_output_restoration_verifier.py'), Path(receipts.__file__),
            Path(project) / 'tests/test_queue_recipe_output_restoration.py',
            Path(__file__).with_name('recipe_can_openings_verifier.py'),Path(project) / 'tests/test_queue_recipe_can_openings.py']


def verify(root, selection, catalog):
    from ..provenance import run_verifier
    return run_verifier(Path(__file__).with_name('recipe_output_restoration_verifier.py'), __package__, root, selection, catalog)
