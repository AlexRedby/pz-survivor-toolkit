"""Borrowed native VRO engine wrench and lightbar screwdriver, selected pack without P4."""
from pathlib import Path
import shutil
from .. import receipts
from .razor_restoration import MODS, audit_bridge

SUITE = 'vro-engine-rebuild'
PREFIX = '[VRO_ENGINE_REBUILD] '
CASES = ['borrowed-wrench', 'borrowed-wrench-editor-off',
         'borrowed-screwdriver-lightbar', 'borrowed-screwdriver-lightbar-editor-off']
EXTENDED = ['borrowed-heater', 'borrowed-heater-cancel-force', 'borrowed-generic-repair',
            'detached-salvage-kept-tools', 'borrowed-whole-salvage']
CASES += [case + suffix for case in EXTENDED for suffix in ('', '-editor-off')]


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
    if any(case == name or case == name + '-editor-off' for name in EXTENDED):
        return check_extended(seed, authority, evidence)
    lightbar = case.startswith('borrowed-screwdriver-lightbar')
    tool_type, part_id = ('Base.Screwdriver', 'lightbar') if lightbar else ('Base.Wrench', 'Engine')
    part_types = ['Base.ElectronicsScrap'] * 5 + ['Base.ElectricWire'] if lightbar else ['Base.EngineParts'] * (seed['level'] * 5)
    expected_ids = [seed[key] for key in ('bagId', 'toolId', 'primaryId', 'secondaryId')] + seed['partIds']
    if (case not in CASES or any(type(value) is not int for value in expected_ids)
            or len(set(expected_ids)) != len(expected_ids) or type(seed['level']) is not int
            or seed['level'] < (0 if lightbar else 1) or lightbar and seed['level'] > 5
            or seed['toolType'] != tool_type or seed['partId'] != part_id or seed['partTypes'] != part_types
            or len(seed['partIds']) != len(part_types) or seed['duration'] != (100 if lightbar else seed['level'] * 200)):
        raise ValueError('invalid exact repair inputs/duration')
    for row in (before, after):
        primary = False if lightbar and row is after else seed['primaryId']
        if (row['case'] != case or row['vehicleId'] != seed['vehicleId'] or row['bagId'] != seed['bagId']
                or row['partId'] != part_id or row['toolId'] != seed['toolId'] or row['toolType'] != tool_type
                or row['toolCondition'] != seed['toolCondition'] or row['toolSource'] != 'bag'
                or row['bagWorn'] is not True or type(row['primary']) is not type(primary) or row['primary'] != primary
                or row['originalPrimaryPresent'] is not True
                or row['secondary'] != seed['secondaryId'] or row['hoodOpen'] is not False):
            raise ValueError('exact tool/origin/native grip changed')
    if (before['condition'], before['quality'], after['condition'], after['quality']) != (90, 50, 100, 50 if lightbar else 100):
        raise ValueError('native repair/quality effect differs')
    if before['parts'] != [dict(id=value, present=True, type=full_type) for value, full_type in zip(seed['partIds'], part_types)]:
        raise ValueError('exact input repair parts missing')
    if after['parts'] != [dict(id=value, present=False, type=False) for value in seed['partIds']]:
        raise ValueError('exact owned repair parts were not consumed')
    if authority != after or evidence['authority'] != authority or evidence['case'] != case:
        raise ValueError('client/authority exact result differs')
    if lightbar and evidence.get('menu') != dict(partId=part_id, repairBlocks=1, targetCondition=100,
            requiredSkillLevel=seed['level'], requiredParts={'Base.ElectronicsScrap': 5, 'Base.ElectricWire': 1,
                                                          'Base.LightBulb': 0, 'Base.Amplifier': 0}):
        raise ValueError('native lightbar menu payment differs')
    if (evidence['editor'] is not (not case.endswith('-editor-off'))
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
            ids = {seed[key] for key in ('bagId', 'toolId', 'primaryId', 'secondaryId')} | set(seed['partIds'])
            if seed.get('maskId'): ids.add(seed['maskId'])
            if ids & owned:
                raise ValueError('owned rebuild item identity reused')
            owned.update(ids)
            case = seed['case'];evidence[case] = dict(seed=seed, authority=result, evidence=observation)
            outcomes.append(dict(actor='client1', case=case, status='passed', reason=''))
    except (OSError, KeyError, TypeError, ValueError) as error:
        issues.append(str(error))
        outcomes = [dict(actor='client1', case=case, status='failed', reason=str(error)) for case in selection['cases']]
    return dict(issues=issues, outcomes=outcomes, evidence=evidence)


def check_extended(seed, authority, evidence):
    case, before, after = seed['case'], seed['baseline'], evidence['after']
    base = case.removesuffix('-editor-off')
    cancel, craft, salvage = base == 'borrowed-heater-cancel-force', base == 'detached-salvage-kept-tools', base == 'borrowed-whole-salvage'
    expected_types = ['Base.NormalCarSeat1'] if craft else [] if salvage else ['Base.SheetMetal'] * 2 if base == 'borrowed-generic-repair' else ['Base.SmallSheetMetal'] * 3
    if seed['toolType'] != ('Base.Scissors' if craft else 'Base.BlowTorch') or seed['partTypes'] != expected_types or len(seed['partIds']) != len(expected_types):
        raise ValueError('extended VRO exact tool/material types differ')
    ids = [seed[key] for key in ('bagId', 'toolId', 'primaryId', 'secondaryId')] + seed['partIds']
    if seed.get('maskId'): ids.append(seed['maskId'])
    if (base not in EXTENDED or any(type(value) is not int for value in ids) or len(ids) != len(set(ids))
            or authority != after or evidence['authority'] != after or evidence['case'] != case
            or evidence['editor'] is not (not case.endswith('-editor-off'))
            or evidence['forceReequip'] is not False or evidence['cancelled'] is not cancel
            or evidence['bodyPerformed'] is not (not cancel)
            or evidence['bodyStopped'] is not cancel or cancel and evidence.get('nativeStopCleanup') is not True
            or evidence['constructorDuration'] != seed['duration'] or seed['duration'] <= 1
            or type(evidence['nativeDuration']) not in (int, float) or evidence['nativeDuration'] <= 1
            or any(evidence.get(key) is not True for key in ('noP4', 'menuCallback', 'bodyProgress', 'borrowedAtStart'))):
        raise ValueError('extended VRO identity/native progress or cancellation proof differs')
    for row in (before, after):
        if (row['case'] != case or row['vehicleId'] != seed['vehicleId'] or row['bagId'] != seed['bagId']
                or row['toolId'] != seed['toolId'] or row['toolType'] != seed['toolType']
                or row['bagWorn'] is not True or row['secondary'] != seed['secondaryId']
                or row['originalPrimaryPresent'] is not True
                or row['primary'] != (seed['primaryId'] if row is before or craft else seed['toolId'] if cancel else False)
                or type(row['primary']) is not type(seed['primaryId'] if row is before or craft else seed['toolId'] if cancel else False)):
            raise ValueError('extended VRO exact source/hand identity differs')
    if (before['toolSource'] != 'bag' or after['toolSource'] != ('root' if cancel else 'bag')
            or before['toolUses'] - after['toolUses'] != (0 if cancel or craft else 3 if base == 'borrowed-generic-repair' else 10)
            or after['toolCondition'] > before['toolCondition'] or not craft and after['toolCondition'] != before['toolCondition']):
        raise ValueError('extended VRO borrowed tool return/payment differs')
    if not craft:
        for row in (before, after):
            if (row['maskId'] != seed['maskId'] or row['maskType'] != 'Base.WeldingMask'
                    or row['maskSource'] != ('root' if cancel and row is after else 'bag')
                    or row['maskWorn'] is not (cancel and row is after)
                    or row['maskCondition'] != before['maskCondition']):
                raise ValueError('extended VRO welding mask return/cancel state differs')
    if before['parts'] != [dict(id=i, present=True, type=t) for i,t in zip(seed['partIds'], seed['partTypes'])]:
        raise ValueError('extended VRO exact initial material set differs')
    expected = before['parts'] if cancel else [dict(id=i, present=False, type=False) for i in seed['partIds']]
    if after['parts'] != expected:
        raise ValueError('extended VRO exact material debit differs')
    if salvage:
        old = {r['id']: r['fullType'] for r in before['ground']}
        new = {r['id']: r['fullType'] for r in after['ground']}
        if before['removed'] is not False or after['removed'] is not True or not old.items() <= new.items() or len(new) <= len(old):
            raise ValueError('native whole salvage removal/output differs')
    elif craft:
        if (before['removed'] is not False or after['removed'] is not False
                or evidence.get('nativePutBack') is not True or evidence.get('nativeReturnStarted') is not True or evidence.get('recipe') != 'Base.SalvageVehicleSeats'
                or type(after['outputs']) is not list):
            raise ValueError('native detached craft put-back/output proof differs')
    else:
        expected_condition = 40 if cancel else 76 if base == 'borrowed-generic-repair' else 74
        if (before['condition'] != 40 or after['condition'] != expected_condition
                or before['hbr'] != (0 if base == 'borrowed-generic-repair' else False)
                or after['hbr'] != (1 if base == 'borrowed-generic-repair' else False)
                or before['installedId'] != after['installedId']):
            raise ValueError('extended VRO exact native repair result differs')
    for name in ('Mechanics', 'MetalWelding') if not craft else ('Tailoring',):
        if cancel and before['xp'][name] != after['xp'][name] or not cancel and (not salvage or name == 'MetalWelding') and after['xp'][name] <= before['xp'][name]:
            raise ValueError('extended VRO XP payment differs')
