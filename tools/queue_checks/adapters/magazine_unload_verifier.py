"""Read-only identity, native progress and ammo conservation gates for sealed receipts."""
import json
import math
from pathlib import Path
import re

from .. import provenance, report
from ..placement import validate as validate_placement
from .magazine_unload import AMMO, OTHER, CASES, LOADS, PREFIX, PRODUCERS, _raw, complete


LEGACY_BULK_FIXTURE = 'afb8e0bee5d18a229a91036412c923b953b06c4289518fd5026a3a8ccce33056'
ADJACENT_BULK_FIXTURE = 'b6bd0b83f2883decd8b4a3e07fc5f14ca94f837a9f94ee44417f57ebcf20d799'
CLIENT_FIXTURE_PATH = 'client1/mods/ActionQueueTest/42/media/lua/client/ZZMagazineUnload.lua'


def require(value, reason):
    if not value: raise ValueError(reason)


def integer(value, minimum=0):
    return type(value) is int and value >= minimum


def number(value):
    try: return type(value) in (int, float) and math.isfinite(value) and value >= 0
    except OverflowError: return False


def same_hands(actual, expected):
    return type(actual) is dict and set(actual) == set(expected) and all(
        type(actual[key]) is type(value) and actual[key] == value for key, value in expected.items())


def ammo_rows(rows, magazine_ids):
    require(type(rows) is list, 'ammo rows')
    result = {}
    for item in rows:
        require(type(item) is dict and set(item) == {'id', 'type', 'class', 'uses', 'factoryCount', 'root', 'path'}, 'ammo record fields')
        identifier = item['id']; kind = item['type']; path = item['path']
        require(integer(identifier) and identifier not in result and identifier not in magazine_ids, 'duplicate/aliased ammo identity')
        require(kind in (AMMO, OTHER) and item['class'] == 'ComboItem', 'plain ammo output type')
        require(integer(item['uses'], 1) and item['uses'] <= 1000000 and type(item['factoryCount']) is int
                and item['factoryCount'] == (5 if kind == AMMO else 6), 'actionable uses/factory count')
        require(type(item['root']) is bool and type(path) is list and all(integer(value) for value in path)
                and len(set(path)) == len(path) and identifier not in path and item['root'] is (not path), 'ammo source ancestry')
        result[identifier] = item
    require(list(result) == sorted(result), 'ammo receipt order')
    return result


def snapshot(value, ids, phase, editing, magazine_loads):
    require(type(value) is dict and set(value) == {'case', 'magazines', 'firearms', 'hands', 'units', 'ammo', 'looseUnits', 'loadedUnits', 'totalUnits'}
            and value['case'] == ids['case'] and set(value['magazines']) == set(magazine_loads), 'snapshot fields/case')
    loads = {}
    for name, initial_load in magazine_loads.items():
        item = value['magazines'][name]; spec = ids['magazines'][name]
        require(type(item) is dict and set(item) == set(spec) | {'present', 'actorCount', 'rootCount', 'equipped', 'favorite'}, 'magazine receipt fields')
        require(all(type(item[key]) is type(spec[key]) and item[key] == spec[key] for key in spec if key != 'loaded'), 'exact magazine identity/type/condition')
        require(item['present'] is True and type(item['actorCount']) is int and item['actorCount'] == 1
                and type(item['rootCount']) is int and item['rootCount'] == 1
                and item['equipped'] is False and item['favorite'] is False, 'exact unique root magazine source')
        loaded = item['loaded']; require(integer(loaded) and loaded <= spec['maxAmmo'], 'loaded count type/bounds')
        if phase == 'input': wanted = initial_load
        elif phase == 'pending': wanted = None if name == 'front' else initial_load
        else: wanted = initial_load if name == 'unrelated' or editing and name == 'cancelled' else 0
        require(0 < loaded < LOADS['front'] if wanted is None else loaded == wanted, 'native magazine count effect ' + name)
        loads[name] = loaded
    last_gun = ids['firearms']['gun-b']['id']
    expected_hands = dict(primary=last_gun, secondary=last_gun) if phase == 'final' else ids['hands']
    require(same_hands(value['hands'], expected_hands), 'native hand baseline or final two-handed shotgun B')
    require(type(value['firearms']) is dict and set(value['firearms']) == {'gun-a', 'gun-b'}, 'integral snapshot identities')
    for name, spec in ids['firearms'].items():
        item = value['firearms'][name]
        require(type(item) is dict and set(item) == set(spec) | {'present', 'actorCount', 'rootCount', 'favorite', 'jobDelta'}, 'integral snapshot fields')
        require(all(type(item[key]) is type(expected) and item[key] == expected for key, expected in spec.items() if key != 'loaded')
                and item['present'] is True and type(item['actorCount']) is int and item['actorCount'] == 1
                and type(item['rootCount']) is int and item['rootCount'] == 1 and item['favorite'] is False
                and type(item['loaded']) is int and item['loaded'] == (0 if phase == 'final' else spec['loaded'])
                and number(item['jobDelta']) and item['jobDelta'] == 0, 'integral identity/chamber/spent/source/jobDelta')
    all_ids = {spec['id'] for group in ('magazines', 'firearms') for spec in ids[group].values()}
    ammo = ammo_rows(value['ammo'], all_ids)
    loose = sum(item['uses'] for item in ammo.values()); loaded = sum(loads.values()) + sum(item['loaded'] for item in value['firearms'].values())
    units = {AMMO: sum(loads.values()), OTHER: sum(item['loaded'] for item in value['firearms'].values())}
    for item in ammo.values(): units[item['type']] += item['uses']
    require(type(value['units']) is dict and set(value['units']) == {AMMO, OTHER}
            and all(type(count) is int and value['units'][kind] == count for kind, count in units.items()), 'ammo-type physical conservation units')
    require(all(type(value[key]) is int for key in ('looseUnits', 'loadedUnits', 'totalUnits'))
            and value['looseUnits'] == loose and value['loadedUnits'] == loaded and value['totalUnits'] == loose + loaded,
            'physical loose-plus-loaded units')
    return ammo, loads


def preserved_and_outputs(current, baseline):
    require(all(current.get(identifier) == value for identifier, value in baseline.items()), 'baseline loose/unrelated ammo changed or lost')
    outputs = {identifier: value for identifier, value in current.items() if identifier not in baseline}
    require(all(value['type'] in (AMMO, OTHER) and value['class'] == 'ComboItem' and value['uses'] == 1
                and value['factoryCount'] == (5 if value['type'] == AMMO else 6) and value['root'] is True and value['path'] == [] for value in outputs.values()),
            'new output ID/type/actionable units/root source')
    return outputs


def check_case(row, selection, prepared, verified, *, bulk_fixture=None):
    try:
        ids = row['ids']; case = ids['case']; editing = selection['mode'] == 'toolkit'
        mixed = case == 'bulk' and bulk_fixture not in (LEGACY_BULK_FIXTURE, ADJACENT_BULK_FIXTURE)
        magazine_loads = dict(LOADS, between=2) if mixed else LOADS
        require(ids == prepared and case in CASES and ids['mode'] == selection['mode'] and row['server'] == verified, 'prepared/authority identity receipt')
        require(row['noP4'] is True and ids['noP4'] is True
                and row['automaticRestoration'] is (case == 'bulk'), 'P4 absence and character restoration setting')
        require(set(ids) == {'case', 'mode', 'origin', 'placementProof', 'magazines', 'seedAmmo', 'otherAmmo', 'initialAmmo', 'ammoUnit', 'firearms', 'hands', 'noP4'}
                and ids['ammoUnit'] == 'currentUses' and set(ids['magazines']) == set(magazine_loads), 'seed contract')
        validate_placement(row['clientPlacement'], ids['origin'], 'local', centered=True)
        validate_placement(ids['placementProof'], ids['origin'], 'replica' if selection['kind'] == 'mp' else 'local', centered=True)
        magazine_ids = []
        for name, spec in ids['magazines'].items():
            require(type(spec) is dict and set(spec) == {'id', 'type', 'class', 'loaded', 'maxAmmo', 'ammoType', 'factoryCount', 'condition'}, 'magazine seed fields')
            require(integer(spec['id']) and spec['type'] == 'Base.9mmClip' and spec['class'] == 'ComboItem'
                    and type(spec['loaded']) is int and spec['loaded'] == magazine_loads[name] and type(spec['maxAmmo']) is int and spec['maxAmmo'] == 15
                    and spec['ammoType'] == AMMO and type(spec['factoryCount']) is int and spec['factoryCount'] == 1
                    and type(spec['condition']) is int and spec['condition'] == 10, 'plain magazine factory/loaded input')
            magazine_ids.append(spec['id'])
        require(type(ids['hands']) is dict and ids['hands'] == dict(primary=False, secondary=False)
                and all(value is False for value in ids['hands'].values()) and set(ids['firearms']) == {'gun-a', 'gun-b'}, 'initial native hand/firearm seed')
        for name, spec in ids['firearms'].items():
            expected = dict(type='Base.Shotgun', loaded=2 if name == 'gun-a' else 1, maxAmmo=5, ammoType=OTHER, factoryCount=1, condition=10,
                            magazineType=False, containsClip=False, haveChamber=True, roundChambered=name == 'gun-a',
                            spentRoundChambered=False, spentRoundCount=0, **{'class': 'HandWeapon'})
            require(type(spec) is dict and set(spec) == set(expected) | {'id'} and integer(spec['id'])
                    and all(type(spec[key]) is type(value) and spec[key] == value for key, value in expected.items()), 'plain legal integral gun/chamber/spent seed')
            magazine_ids.append(spec['id'])
        require(len(set(magazine_ids)) == len(magazine_loads) + 2, 'aliased magazine IDs')
        baseline = ammo_rows(ids['initialAmmo'], set(magazine_ids))
        require(type(ids['seedAmmo']) is list and len(ids['seedAmmo']) == 2 and all(integer(value) for value in ids['seedAmmo'])
                and len(set(ids['seedAmmo'])) == 2 and integer(ids['otherAmmo']) and ids['otherAmmo'] not in ids['seedAmmo'], 'baseline ammo identities')
        for identifier, kind in [(value, AMMO) for value in ids['seedAmmo']] + [(ids['otherAmmo'], OTHER)]:
            require(identifier in baseline and baseline[identifier]['type'] == kind and baseline[identifier]['uses'] == 1
                    and baseline[identifier]['root'] is True and baseline[identifier]['path'] == [], 'seeded round/root identity')
        initial, _ = snapshot(row['input'], ids, 'input', editing, magazine_loads)
        require(initial == baseline and row['input']['ammo'] == ids['initialAmmo'], 'client initial baseline differs from authority')
        # Both tubes must end empty. An unchanged chamber never pays a loose shell.
        tube_decrement = sum(spec['loaded'] for spec in ids['firearms'].values())
        final_outputs = None
        for role in ('client', 'server'):
            ammo, loads = snapshot(row[role], ids, 'final', editing, magazine_loads); outputs = preserved_and_outputs(ammo, baseline)
            decrement = sum(magazine_loads[name] - loaded for name, loaded in loads.items())
            require(sum(value['uses'] for value in outputs.values() if value['type'] == AMMO) == decrement
                    and sum(value['uses'] for value in outputs.values() if value['type'] == OTHER) == tube_decrement
                    and row[role]['units'] == row['input']['units'] and row[role]['totalUnits'] == row['input']['totalUnits'], 'one actionable new round per native magazine or tube decrement')
            if final_outputs is not None: require(outputs == final_outputs, 'client/server output IDs differ')
            final_outputs = outputs
        require(row['client'] == row['server'], 'canonical client/server final state differs')
        require(row['pendingBefore'] == row['pendingAfter'], 'pending edit mutated physical effects')
        pending, _ = snapshot(row['pendingBefore'], ids, 'pending', editing, magazine_loads)
        pending_outputs = preserved_and_outputs(pending, baseline)
        require(all(value['type'] == AMMO for value in pending_outputs.values()) and len(pending_outputs) <= LOADS['front'] and all(final_outputs.get(identifier) == value for identifier, value in pending_outputs.items()), 'pending output was invented, replayed or lost')
        require(row['status'] == 'passed' and row['queueIdle'] is True and number(row['settleMilliseconds']) and row['settleMilliseconds'] >= 1000,
                'native completion/settle')
        require(row['edit'] == dict(cancelled=editing, reordered=editing, untouched=True)
                and all(type(value) is bool for value in row['edit'].values()), 'real pending edit effects')
        if mixed:
            later_calls = [['gun-a'], ['gun-again-a', 'between'], ['gun-after-mag-a', 'gun-b']]
        elif case == 'bulk' and bulk_fixture == ADJACENT_BULK_FIXTURE:
            later_calls = [['gun-a'], ['gun-again-a', 'gun-b']]
        else:
            later_calls = [['gun-a', 'gun-b']]
        later_calls += [['gun-repeat-a', 'gun-repeat-b'], ['gun-tail']]
        later_names = [name for batch in later_calls for name in batch]
        gun_sources = {'gun-a': 'gun-a', 'gun-again-a': 'gun-a', 'gun-after-mag-a': 'gun-a', 'gun-b': 'gun-b',
                       'gun-repeat-a': 'gun-a', 'gun-repeat-b': 'gun-b'}
        gun_names = [name for name in later_names if name in gun_sources]
        repeat_guns = {'gun-again-a', 'gun-after-mag-a', 'gun-repeat-a', 'gun-repeat-b'}
        skipped_equip = {name for name in ('gun-again-a', 'gun-after-mag-a') if name in gun_names}
        previous_gun = dict(zip(gun_names[1:], gun_names))
        completed_mag_units = sum(LOADS[name] for name in ('front', 'target', 'tail')) + (0 if editing else LOADS['cancelled'])
        names = ['front', 'repeat-first', 'repeat-second', 'target', 'cancelled', 'tail', *later_names]
        commands = row['commands']; require(type(commands) is list and [command['name'] for command in commands] == names, 'complete native producer sequence')
        executed = []; sequences = []; episodes = set(); repeat_ammo = {}; hand_events = {}; preparations = row['preparations']
        require(type(preparations) is list and [item['target'] for item in preparations] == gun_names, 'complete native gun equip prelude')
        for command in commands + preparations:
            name = command['name']; equip = command.get('preparation') is True; gun = name in gun_names or equip
            target = command['target'] if equip else name
            source = gun_sources[target] if gun else 'front' if name in ('repeat-first', 'repeat-second') else name
            repeat = not equip and (name in ('repeat-first', 'repeat-second') or name in repeat_guns)
            skipped = equip and target in skipped_equip
            cancelled = editing and name == 'cancelled'
            spec = ids['firearms' if gun else 'magazines'][source]
            constructor_ammo = row['pendingBefore']['magazines']['front']['loaded'] if repeat and not gun else spec['loaded']
            admitted_ammo = 0 if repeat or equip and target in repeat_guns else constructor_ammo
            require(command['type'] == ('ISEquipWeaponAction' if equip else 'ISUnloadBulletsFromFirearm' if gun else 'ISUnloadBulletsFromMagazine')
                    and integer(command['item']) and command['item'] == spec['id'] and type(command['duration']) is int
                    and command['duration'] == (50 if equip else -1)
                    and command['callbacksUntouched'] is True and command['ownedBulkGuard'] is (case == 'bulk')
                    and command.get('cancelled', False) is cancelled, 'native duration/callback/guard/input identity')
            require(command.get('skippedRedundant') is True if skipped else 'skippedRedundant' not in command,
                    'only queued repeats with shotgun A already held may skip redundant equip')
            if equip:
                require(name == 'equip-' + target and command['primary'] is True and command['twoHands'] is True
                        and command['constructorHands'] == ids['hands'], 'native protected equip constructor/hands')
            else:
                producer = PRODUCERS[case] if not gun or case == 'bulk' else 'native ISInventoryPaneContextMenu.onUnloadBulletsFromFirearm'
                require(command['producer'] == producer and type(command['constructorAmmo']) is int
                        and command['constructorAmmo'] == constructor_ammo and command['constructorStartUnset'] is True, 'native constructor positive pending input')
            partial = [] if equip else command['partialCounts']; events = command['lifecycle']
            require(type(partial) is list and type(events) is list, 'native partial/lifecycle samples')
            if skipped:
                require(not events and set(command) == {'name', 'target', 'preparation', 'type', 'item', 'duration',
                        'primary', 'twoHands', 'constructorHands', 'callbacksUntouched', 'ownedBulkGuard', 'lifecycle',
                        'skippedRedundant'}, 'skipped equip must have its constructor receipt and no native lifecycle')
                continue
            if cancelled:
                require(command['started'] is False and command['progress'] is False and not partial and not events and 'startedAt' not in command, 'cancelled magazine action started')
                continue
            if equip: pass
            elif repeat:
                require(type(command['started']) is bool and command['progress'] is False and not partial
                        and (number(command.get('startedAt')) if command['started'] else 'startedAt' not in command), 'empty repeats cannot claim partial progress')
            elif name == 'gun-a':
                require(command['started'] is True and number(command['startedAt']) and command['progress'] is True
                        and len(partial) == 1 and integer(partial[0]) and partial[0] == 1, 'natural shotgun A partial tube count')
            elif gun:
                require(command['started'] is True and number(command['startedAt']) and command['progress'] is False and not partial, 'natural integral start polling')
            else:
                require(command['started'] is True and command['progress'] is True and number(command['startedAt'])
                        and partial and all(integer(value, 1) and value < magazine_loads[source] for value in partial)
                        and all(a > b for a, b in zip(partial, partial[1:])), 'real native start/partial loaded-count progress')
            require(events and all(type(event) is dict and set(event) == {'sequence', 'event', 'phase', 'succeeded', 'nativeEpisode', 'nativeClass', 'loaded', 'startAmmo', 'ammo', 'firearm'} for event in events), 'typed Lifecycle boundary receipt')
            require(all(integer(event['sequence'], 1) and type(event['succeeded']) is bool and integer(event['loaded'])
                        and event['loaded'] <= constructor_ammo for event in events)
                    and all(a['sequence'] < b['sequence'] for a, b in zip(events, events[1:])), 'monotonic native observer sequence')
            sequences.extend(event['sequence'] for event in events)
            admissions = [event for event in events if event['event'] == 'admission']
            require(len(admissions) == 1 and admissions[0] == events[0] and admissions[0]['phase'] is False
                    and admissions[0]['succeeded'] is False and admissions[0]['nativeEpisode'] is False and admissions[0]['nativeClass'] is False
                    and admissions[0]['startAmmo'] is False and admissions[0]['loaded'] == admitted_ammo, 'actual admission count before native allocation')
            boundaries = events[1:]; native_ids = set()
            for event in boundaries:
                require(event['event'] in ('begin', 'finish') and event['phase'] in ('perform', 'complete')
                        and event['succeeded'] is (event['event'] == 'finish')
                        and integer(event['nativeEpisode'], 1) and event['nativeClass'] == 'LuaTimedActionNew'
                        and (event['startAmmo'] is False if equip else type(event['startAmmo']) is int and event['startAmmo'] == (0 if repeat else constructor_ammo))
                        and event['loaded'] == (admitted_ammo if equip else 0), 'successful native episode/start/finish boundary')
                native_ids.add(event['nativeEpisode'])
            require(len(native_ids) == 1 and not native_ids & episodes, 'native allocation episode reused or absent')
            episodes.update(native_ids)
            for phase in ('perform', 'complete'):
                pair = [event['event'] for event in boundaries if event['phase'] == phase]
                require(pair == ['begin', 'finish'] or phase == 'complete' and selection['kind'] == 'mp' and not pair, 'native perform/SP complete finish missing')
            for event in events:
                if repeat:
                    observed = ammo_rows(event['ammo'], set(magazine_ids)); outputs = preserved_and_outputs(observed, baseline)
                    paid_shells = spec['loaded'] if name in skipped_equip else tube_decrement if gun else 0
                    paid_mag_units = completed_mag_units if gun else LOADS['front']
                    if mixed and gun and name != 'gun-again-a':
                        paid_mag_units += magazine_loads['between']
                    require(sum(value['uses'] for value in outputs.values() if value['type'] == AMMO) == paid_mag_units
                            and sum(value['uses'] for value in outputs.values() if value['type'] == OTHER) == paid_shells
                            and all(final_outputs.get(identifier) == value for identifier, value in outputs.items()), 'empty-start output receipt differs from completed inputs')
                    require(observed == repeat_ammo.setdefault((paid_mag_units, paid_shells), observed), 'repeat native callback changed loose ammo')
                else: require(event['ammo'] is False, 'unexpected ordinary callback ammo witness')
            previous_hands = ids['hands']
            if target in previous_gun:
                previous_id = ids['firearms'][gun_sources[previous_gun[target]]]['id']
                previous_hands = dict(primary=previous_id, secondary=previous_id)
            target_hands = dict(primary=spec['id'], secondary=spec['id'])
            for event in events:
                firearm = event['firearm']
                if not gun and name != 'between':
                    require(firearm is False, 'unexpected magazine firearm receipt')
                    continue
                gun_spec = spec if gun else ids['firearms']['gun-a']
                require(type(firearm) is dict and set(firearm) == set(gun_spec) | {'jobDelta', 'hands'}
                        and all(type(firearm[key]) is type(value) and firearm[key] == value for key, value in gun_spec.items() if key != 'loaded')
                        and type(firearm['loaded']) is int and firearm['loaded'] == (event['loaded'] if gun else 0), 'native gun boundary identity/chamber/spent')
                hands = firearm['hands']; require(type(hands) is dict and set(hands) == {'primary', 'secondary'}, 'native gun hands receipt')
                delta = firearm['jobDelta']
                if name == 'between':
                    require(same_hands(hands, dict(primary=gun_spec['id'], secondary=gun_spec['id']))
                            and number(delta) and delta == 0, 'intervening magazine must preserve the unloaded shotgun A in both hands')
                    continue
                if name in skipped_equip:
                    require(same_hands(hands, target_hands), 'empty unload without equip must keep exact shotgun A in both hands')
                elif equip and event['event'] == 'admission':
                    require(same_hands(hands, previous_hands) and all(value != spec['id'] for value in hands.values()), 'protected equip admission previous hands/target')
                elif selection['kind'] == 'sp' and (equip or event['event'] == 'admission'):
                    # SP complete changes hands; enabled continuation waits for that native boundary.
                    handed_off = equip and event['event'] == 'finish' and event['phase'] == 'complete' or not equip and editing
                    wanted = target_hands if handed_off else previous_hands
                    require(same_hands(hands, wanted), 'SP native equip complete handoff/previous hands')
                elif not equip and event['event'] != 'admission':
                    require(same_hands(hands, target_hands), 'native unload boundary did not hold exact gun in both hands')
                else:
                    # Host complete runs on the server: the hand packet may precede or follow client perform.
                    require(same_hands(hands, previous_hands) or same_hands(hands, target_hands), 'Host native equip/admission hand transition')
                hand_events.setdefault(target, []).append((event['sequence'], same_hands(hands, target_hands)))
                if event['event'] == 'finish' and event['phase'] == 'perform':
                    require(number(delta) and delta == 0, 'native perform did not reset jobDelta')
                else:
                    require((number(delta) and delta == 0 or delta == 'nan') if repeat else number(delta) and delta <= 1, 'unexpected native jobDelta classification')
            executed.append((admissions[0]['sequence'], name))
        if mixed:
            witnessed_ammo = sorted(repeat_ammo.items())
            for (_, earlier), (_, later) in zip(witnessed_ammo, witnessed_ammo[1:]):
                require(all(later.get(identifier) == value for identifier, value in earlier.items()),
                        'previously paid outputs must persist through the intervening magazine and later repeats')
        handoffs = {'gun-again-a': 'gun-a', 'gun-after-mag-a': 'between', 'between': 'gun-again-a'}
        for target in later_names:
            if target not in gun_sources and target not in handoffs:
                continue
            unload = next(item for item in commands if item['name'] == target)
            unload_events = {(event['event'], event['phase']): event for event in unload['lifecycle']}
            admission = unload_events['admission', False]['sequence']
            if target in handoffs:
                predecessor = next(item for item in commands if item['name'] == handoffs[target])
                previous = {(event['event'], event['phase']): event['sequence'] for event in predecessor['lifecycle']}
                handoff = ('finish', 'complete' if selection['kind'] == 'sp' else 'perform') if editing else ('begin', 'perform')
                require(previous[handoff] < admission
                        and previous['finish', 'perform'] < unload_events['begin', 'perform']['sequence'],
                        'native admission/effect must follow its preceding unload: ' + target)
                continue
            equip = next(item for item in preparations if item['target'] == target)
            equip_events = {(event['event'], event['phase']): event for event in equip['lifecycle']}
            if not editing:
                require(equip_events['begin', 'perform']['sequence'] < admission < equip_events['finish', 'perform']['sequence'],
                        'disabled native unload admission must be nested inside own equip perform')
            elif selection['kind'] == 'sp':
                require(equip_events['finish', 'complete']['sequence'] < admission < unload_events['begin', 'perform']['sequence'],
                        'enabled SP unload admission must follow native equip complete finish')
            else:
                # Host's audited Lifecycle barrier waits for client perform and native removal,
                # while complete is server-owned and need not appear in this client trace.
                require(equip_events['finish', 'perform']['sequence'] < admission < unload_events['begin', 'perform']['sequence'],
                        'enabled Host unload admission must follow native equip perform finish')
            if selection['kind'] == 'sp':
                require(equip_events['finish', 'perform']['sequence'] < equip_events['begin', 'complete']['sequence']
                        < equip_events['finish', 'complete']['sequence'] < unload_events['begin', 'perform']['sequence'],
                        'native SP complete handoff before unload effect boundary')
            handed_off = False
            for _, holds_target in sorted(hand_events[target]):
                require(not handed_off or holds_target, 'native hands reverted after target handoff')
                handed_off = handed_off or holds_target
        require(len(set(sequences)) == len(sequences) and sorted(sequences) == list(range(min(sequences), max(sequences) + 1)), 'duplicated/missing observer boundary serial')
        later_order = [stage for name in later_names for stage in (('equip-' + name, name) if name in gun_sources else (name,))]
        expected_order = ['front', 'repeat-first', 'repeat-second'] + (['tail', 'target'] if editing else ['target', 'cancelled', 'tail']) + later_order
        require(row['pendingOrder'] == expected_order, 'literal committed pending queue order')
        skipped_names = {'equip-' + name for name in skipped_equip}
        expected_admissions = [name for name in expected_order if name not in skipped_names]
        require([name for _, name in sorted(executed)] == expected_admissions, 'committed native admission execution order')
        batches = [[name] for name in names] if case == 'direct' else (
            [[name] for name in names[:3]] + [['target', 'cancelled', 'tail']] + later_calls)
        calls = [dict(names=batch, entries=len(batch), queued=len(batch)) for batch in batches]
        require(type(row['producerCalls']) is list and row['producerCalls'] == calls
                and all(type(call['entries']) is int and type(call['queued']) is int for call in row['producerCalls']), 'public native/bulk producer call receipts')
        return []
    except (KeyError, TypeError, ValueError, IndexError, OverflowError, StopIteration) as error:
        return ['Magazine unload evidence differs: ' + str(error)]


def verify_rebind(selection, prepared, client, server):
    if not selection.get('options', {}).get('unload_rebind', False):
        require(not client and not server, 'unexpected replica refresh')
        return
    require(selection['kind'] == 'mp' and 'bulk' in prepared, 'replica refresh needs Host bulk')
    identifier = prepared['bulk']['firearms']['gun-a']['id']
    expected = [dict(case='bulk', phase=phase, item=identifier) for phase in ('Withdraw', 'Restore')]
    require(server == expected, 'server replica refresh order or item')
    names = ('gun-a', 'gun-again-a', 'gun-after-mag-a', 'gun-repeat-a')
    queued = [row for name in names for row in ('equip-' + name, name)]
    require(client == [dict(case='bulk', phase='Rebound', item=identifier, queued=queued)],
            'queued shotgun replacement missing before admission')


def verify(root, selection, catalog):
    root = Path(root); issues = []; outcomes = []; setups = []
    try:
        text = (root / 'client1-launch.log').read_text(errors='replace')
        authority = (root / 'server-launch.log').read_text(errors='replace') if selection['kind'] == 'mp' else text
        events = [value for value in report.events(text) if value.get('suite') == 'magazine-unload']
        setups = [value for value in events if value.get('event') == 'setup']; ends = [value for value in events if value.get('event') == 'complete']
        rows = [value for value in events if value.get('event') == 'case']; cases = list(selection.get('cases', CASES))
        prepared, verified = (_raw(authority, marker) for marker in ('PREPARED', 'VERIFIED')); placements = _raw(text, 'CLIENT_PLACEMENT')
        require(len(setups) == 1 and len(ends) == 1 and [value.get('id') for value in rows] == cases
                and all([value.get('case') for value in group] == cases for group in (prepared, verified, placements)), 'missing/duplicate/ordered grouped case receipts')
        verify_rebind(selection, dict(zip(cases, prepared)), _raw(text, 'REPLICA'), _raw(authority, 'REPLICA'))
        setup = setups[0]; end = ends[0]
        require(setup.get('cases') == cases and setup.get('queueEnabled') is (selection['mode'] == 'toolkit')
                and setup.get('nativeDurations') is True and type(setup.get('adapterInstalled')) is bool
                and (selection['mode'] != 'toolkit' or setup.get('adapterInstalled') is True)
                and end.get('cases') == cases and type(end.get('performed')) is int and end['performed'] == len(cases)
                and type(end.get('failed')) is int and end['failed'] == 0 and type(end.get('skipped')) is int and end['skipped'] == 0, 'setup or grouped completion')
        order = [(match.group(1), json.loads(match.group(2)).get('case')) for match in re.finditer(re.escape(PREFIX) + r'(PREPARED|VERIFIED) ([^\n]+)', authority)]
        require(order == [(marker, case) for case in cases for marker in ('PREPARED', 'VERIFIED')], 'authority preparation/effect order')
        # Old sealed captures keep the exact pre-mixed fixture they ran.
        frozen_path = root / 'snapshot-hashes.json'
        frozen = provenance.read_json(frozen_path) if 'bulk' in cases and frozen_path.exists() else {}
        require(type(frozen) is dict, 'invalid frozen source snapshot')
        bulk_fixture = frozen.get(CLIENT_FIXTURE_PATH)
        for index, case in enumerate(cases):
            row = rows[index]
            require(row.get('actor') == 'client1' and row.get('kind') == selection['kind'] and row.get('mode') == selection['mode']
                    and placements[index] == dict(case=case, proof=row.get('clientPlacement')), 'actor/selection/local placement evidence')
            errors = check_case(row, selection, prepared[index], verified[index], bulk_fixture=bulk_fixture); issues += errors
            outcomes.append(dict(actor='client1', case=case, status='failed' if errors else 'passed', reason='; '.join(errors),
                outcome=dict(effectsVerified=not errors, serverAuthorityVerified=not errors, tailCompleted=not errors,
                             pendingEditsVerified=not errors and selection['mode'] == 'toolkit')))
        require(complete(selection, 'client1', text), 'completion marker')
        for marker in ('VOICE_DISABLED', 'DISPLAY_READY', 'PREFLIGHT_COMPLETE', 'NATIVE_CONNECTED' if selection['kind'] == 'mp' else 'TRUE_SP'):
            require('[QUEUE_TEST] ' + marker in text, 'missing client readiness ' + marker)
        if selection['kind'] == 'mp': require('[STARTUP_TEST] SERVER_READY' in authority, 'missing native Host server readiness')
    except (OSError, ValueError, KeyError, TypeError) as error:
        issues.append(str(error))
    return dict(issues=issues, outcomes=outcomes, evidence=dict(adapterInstalled=setups[0].get('adapterInstalled') if len(setups) == 1 else None,
        limits=['Programmatic native inventory/public bulk producers; no physical input, active edits, recovery or group-fetch authority.',
                'Ammo conservation counts actionable getCurrentUses, not the unrelated factory getCount metadata; no future capacity credit.']))
