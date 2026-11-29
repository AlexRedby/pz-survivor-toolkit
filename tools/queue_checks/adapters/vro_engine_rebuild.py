"""Focused borrowed native VRO engine wrench, selected pack without P4."""
from pathlib import Path
import shutil
from .. import receipts
from .razor_restoration import MODS, audit_bridge

SUITE = 'vro-engine-rebuild'
PREFIX = '[VRO_ENGINE_REBUILD] '
CASES = ['borrowed-wrench', 'borrowed-wrench-editor-off']


def definitions():
    return {SUITE: dict(status='ready', clients=1, default_mods=list(MODS), cases=[
        dict(id=case, producer='fixture', capability='effect', kinds=['sp', 'mp'], modes=['toolkit'], languages=['EN'])
        for case in CASES], limits=[
            'Native VRO mechanics-menu callback; no physical pointer-input claim.',
            'Ordered editor-on/off cases share one fresh SP/menu-Host bank. Generic shared-session grouping is not qualified.',
            'Registration and offline checks do not establish live SP/menu-Host coverage.'])}


def validate(selection):
    cases = selection.get('cases')
    options = selection.get('options', {})
    if (not isinstance(cases, list) or not cases or cases != [case for case in CASES if case in cases]
            or selection.get('kind') not in ('sp', 'mp') or selection.get('mode') != 'toolkit'
            or selection.get('clients') != 1 or selection.get('languages') != ['EN']
            or selection.get('mods') != MODS or 'VehicleRepairOverhaul' not in MODS
            or options.get('queue_editor_enabled', True) is not True
            or options.get('world_template') or options.get('seed_run')
            or selection['kind'] == 'mp' and options.get('mp_host') is not True):
        raise ValueError('VRO rebuild requires ordered fresh one-client EN SP/menu Host cases and selected pack without P4')


def sources(project, selection):
    root = Path(project) / 'tests/native_queue'
    return [*sorted((root / SUITE).rglob('*.lua')), *sorted((root / 'startup').rglob('*.lua')),
            root / 'health/shared/QueueHealthEvents.lua', root / 'support/QueueEnergyPlacement.lua',
            root / 'support/QueuePreflight.lua', Path(__file__), Path(receipts.__file__)]


def stage(project, output, game, jdk, selection, locations, runtime):
    validate(selection)
    audit_bridge(locations)
    root = Path(project) / 'tests/native_queue'
    for role in runtime['roles'].values():
        lua = Path(role['cache']) / 'mods/ActionQueueTest/42/media/lua'
        for relative in ('startup/client/ZZStartup.lua', 'startup/server/ZZStartupServer.lua', 'health/shared/QueueHealthEvents.lua'):
            source = root / relative
            shutil.copy2(source, lua / source.parent.name / source.name)
    runtime.setdefault('fixture', {}).update(server_ready='[STARTUP_TEST] SERVER_READY',
        failure_markers=[PREFIX + 'FAIL '], sandbox={'Zombies': 6, 'VRO_EnableEngineRebuild': True})


def complete(selection, role, text):
    try:
        return role == 'client1' and receipts.records(text, PREFIX, 'COMPLETE') == [dict(cases=selection['cases'])]
    except (ValueError, TypeError):
        return False


def check(seed, authority, evidence):
    case, before, after = seed['case'], seed['baseline'], evidence['after']
    expected_ids = [seed[key] for key in ('bagId', 'wrenchId', 'primaryId', 'secondaryId')] + seed['partIds']
    if (any(type(value) is not int for value in expected_ids) or len(set(expected_ids)) != len(expected_ids)
            or type(seed['level']) is not int or seed['level'] <= 0
            or len(seed['partIds']) != seed['level'] * 5 or seed['duration'] != seed['level'] * 200):
        raise ValueError('invalid exact rebuild inputs/duration')
    for row in (before, after):
        if (row['case'] != case or row['vehicleId'] != seed['vehicleId'] or row['bagId'] != seed['bagId']
                or row['wrenchId'] != seed['wrenchId'] or row['wrenchType'] != 'Base.Wrench'
                or row['wrenchCondition'] != seed['wrenchCondition'] or row['wrenchSource'] != 'bag'
                or row['bagWorn'] is not True or row['primary'] != seed['primaryId']
                or row['secondary'] != seed['secondaryId'] or row['hoodOpen'] is not False):
            raise ValueError('exact wrench/origin/hands changed')
    if (before['condition'], before['quality'], after['condition'], after['quality']) != (90, 50, 100, 100):
        raise ValueError('native engine repair/quality effect differs')
    if before['parts'] != [dict(id=value, present=True, type='Base.EngineParts') for value in seed['partIds']]:
        raise ValueError('exact input engine parts missing')
    if after['parts'] != [dict(id=value, present=False, type=False) for value in seed['partIds']]:
        raise ValueError('exact owned engine parts were not consumed')
    if authority != after or evidence['authority'] != authority or evidence['case'] != case:
        raise ValueError('client/authority exact result differs')
    if (evidence['editor'] is not (case == 'borrowed-wrench')
            or evidence['nativeDuration'] != seed['duration'] or any(evidence.get(key) is not True for key in
                ('noP4', 'menuCallback', 'bodyProgress', 'borrowedAtStart', 'bodyPerformed'))):
        raise ValueError('native menu/progress/borrow/completion evidence missing')


def verify(root, selection, catalog):
    root = Path(root)
    issues, evidence, outcomes = [], {}, []
    try:
        client = (root / 'client1-launch.log').read_text(errors='replace')
        authority = (root / 'server-launch.log').read_text(errors='replace') if selection['kind'] == 'mp' else client
        seeds = receipts.records(authority, PREFIX, 'PREPARED')
        results = receipts.records(authority, PREFIX, 'AUTHORITY')
        observations = receipts.records(client, PREFIX, 'EVIDENCE')
        if (any([row.get('case') for row in rows] != selection['cases'] for rows in (seeds, results, observations))
                or not complete(selection, 'client1', client) or PREFIX + 'FAIL ' in client + authority):
            raise ValueError('incomplete/duplicate/out-of-order rebuild lifecycle')
        owned = set()
        for seed, result, observation in zip(seeds, results, observations):
            check(seed, result, observation)
            ids = {seed[key] for key in ('bagId', 'wrenchId', 'primaryId', 'secondaryId')} | set(seed['partIds'])
            if ids & owned:
                raise ValueError('owned rebuild item identity reused')
            owned.update(ids)
            case = seed['case'];evidence[case] = dict(seed=seed, authority=result, evidence=observation)
            outcomes.append(dict(actor='client1', case=case, status='passed', reason=''))
    except (OSError, KeyError, TypeError, ValueError) as error:
        issues.append(str(error))
        outcomes = [dict(actor='client1', case=case, status='failed', reason=str(error)) for case in selection['cases']]
    return dict(issues=issues, outcomes=outcomes, evidence=evidence)
