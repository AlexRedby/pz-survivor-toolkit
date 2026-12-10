"""Physical authority and native-producer evidence for consumable restoration."""
from pathlib import Path
import math
from .. import receipts

PREFIX = '[CONSUMABLE_RESTORATION] '
PRODUCERS = {'food-partial': 'ISInventoryPaneContextMenu.onEatItems',
             'food-consumed': 'ISInventoryPaneContextMenu.onEatItems',
             'fluid-empty': 'ISFluidContainerMenu.emptyFluidContainer',
             'compost': 'ISWorldObjectContextMenu.onGetCompost',
             'food-stop': 'ISInventoryPaneContextMenu.onEatItems',
             'fluid-empty-stop': 'ISFluidContainerMenu.emptyFluidContainer',
             'food-row-cancel': 'ISInventoryPaneContextMenu.onEatItems',
             'fluid-empty-row-cancel': 'ISFluidContainerMenu.emptyFluidContainer'}
STOP_CASES = ('food-stop', 'fluid-empty-stop')
ROW_CANCEL_CASES = ('food-row-cancel', 'fluid-empty-row-cancel')
FLUID_CASES = ('fluid-empty', 'fluid-empty-stop', 'fluid-empty-row-cancel')

def complete(selection, role, text):
    return role == 'client1' and receipts.records(text, PREFIX, 'COMPLETE') == [dict(cases=selection['cases'])]

def close(a, b):
    return (type(a) in (int, float) and type(b) in (int, float)
            and math.isfinite(a) and math.isfinite(b) and abs(a - b) < .0001)


def row_map(snapshot):
    rows = snapshot['items']
    if type(rows) is not list or len({item['id'] for item in rows}) != len(rows):
        raise ValueError('Duplicate or missing exact physical identities')
    return {item['id']: item for item in rows}


def seed_errors(ids):
    try:
        case = ids['case']
        kind = 'Base.EmptySandbag' if case == 'compost' else 'Base.WaterBottle' if case in FLUID_CASES else 'Base.Cereal'
        wanted = [ids[name] for name in ('bagId', 'inputId', 'decoyId', 'neighborId', 'tailId')]
        baseline = ids['baseline']; rows = row_map(baseline)
        if (case not in PRODUCERS or ids['inputType'] != kind or len(set(wanted)) != len(wanted)
                or any(type(value) is not int or value <= 0 for value in wanted)
                or baseline['case'] != case or baseline['bagId'] != ids['bagId']
                or baseline['worn'] is not True or baseline['primary'] is not False or baseline['secondary'] is not False):
            return ['Consumable seed actor, exact identities or ownership differs']
        for key, expected_type, container in [('inputId', kind, 'bag'), ('neighborId', kind, 'bag'),
                ('decoyId', 'Base.CompostBag' if case == 'compost' else kind, 'root'),
                ('tailId', 'Base.WaterBottle', 'root')]:
            row = rows[ids[key]]
            if row['type'] != expected_type or row['container'] != container or row['favorite'] is not True:
                return ['Consumable seed input/neighbor/decoy/tail differs']
        if case == 'compost' and (not close(baseline['compost'], 35) or ids['compostUses'] != 4):
            return ['Native compost seed uses/cost differs']
        return []
    except (KeyError, ValueError, TypeError):
        return ['Invalid consumable seed schema']


def result_errors(ids, result, *, authority):
    errors = []
    try:
        case = ids['case']
        before, after = row_map(ids['baseline']), row_map(result)
        if (result.get('authority') is not authority or result['case'] != case
                or result['bagId'] != ids['bagId'] or result['worn'] is not True
                or result['primary'] is not False or result['secondary'] is not False):
            errors.append('Final authority, bag ownership or hand restoration differs')
        for ident in before.keys() - {ids['inputId'], ids['tailId']}:
            if before[ident] != after.get(ident): errors.append('Unrelated exact item/decoy changed')
        tail, seed_tail = after[ids['tailId']], before[ids['tailId']]
        if (tail['type'] != 'Base.WaterBottle' or tail['container'] != 'root'
                or tail['favorite'] != seed_tail['favorite'] or not close(tail['amount'], 0)
                or tail['capacity'] != seed_tail['capacity'] or tail['weight'] != seed_tail['weight'] or tail['water'] is not True):
            errors.append('Independent native tail effect differs')
        item, seed = after.get(ids['inputId']), before[ids['inputId']]
        if case in (*STOP_CASES, *ROW_CANCEL_CASES):
            if (not item or item['type'] != seed['type'] or item['container'] != 'root'
                    or item['favorite'] != seed['favorite']):
                errors.append('Interrupted consumable exact remainder/ownership differs')
            elif case not in FLUID_CASES:
                fraction = item['hunger'] / seed['hunger']
                if (not 0 < fraction <= 1 or item['baseHunger'] != seed['baseHunger']
                        or not close(item['weight'], seed['weight'] * fraction)):
                    errors.append('Native food stop changed its actual retained portion')
            elif (not 0 <= item['amount'] <= seed['amount'] or item['capacity'] != seed['capacity']
                    or item['water'] is not True or item['weight'] != seed['weight']):
                errors.append('Native bottle stop changed its actual retained fluid')
        elif case == 'food-partial':
            if (not item or item['type'] != seed['type'] or item['container'] != 'bag'
                    or item['baseHunger'] != seed['baseHunger'] or item['favorite'] != seed['favorite']
                    or not close(item['hunger'], seed['hunger'] * .5) or not close(item['weight'], seed['weight'] * .5)):
                errors.append('Partial food exact remainder/ownership differs')
        elif case == 'food-consumed':
            if item is not None: errors.append('Consumed food was restored or duplicated')
        elif case == 'fluid-empty':
            if (not item or item['type'] != seed['type'] or item['container'] != 'bag'
                    or not close(item['amount'], 0) or item['capacity'] != seed['capacity']
                    or item['favorite'] != seed['favorite'] or item['water'] is not True):
                errors.append('Emptied exact vessel content/ownership differs')
        elif case == 'compost':
            new = [value for ident, value in after.items() if ident not in before]
            if (item is not None or len(new) != 1 or new[0]['type'] != 'Base.CompostBag'
                    or new[0]['container'] != 'bag' or new[0]['uses'] != ids['compostUses']
                    or not close(new[0]['delta'], 1) or not close(result['compost'], 25)):
                errors.append('Exact compost replacement, uses or paid cost differs')
        else: errors.append('Unknown consumable case')
        if len(after) != len(before) - (case == 'food-consumed'):
            errors.append('Consumable total item conservation differs')
    except (KeyError, TypeError, ValueError, ZeroDivisionError) as error:
        errors.append('Invalid physical consumable receipt: ' + str(error))
    return errors


def row_cancellation_errors(row, ids, selection):
    try:
        proof = row['cancellation']
        pickup = proof['pickup']
        baseline, paid = row_map(ids['baseline']), row_map(pickup['snapshot'])
        before, after = row_map(proof['before']), row_map(row['after'])
        case = ids['case']
        kind = 'ISFluidEmptyAction' if case in FLUID_CASES else 'ISEatFoodAction'
        if (proof['source'] != 'ActionQueuePanel.row'
                or not all(proof[field] is True for field in ('requested', 'started', 'tailQueued',
                    'pressed', 'accepted', 'nativeDrained', 'oldTailStarted', 'tailAfterStop'))
                or proof['preview'] is not False or proof['sharedDenial'] != 'operation_shared_item'
                or any(proof[key] != 1 for key in ('bodyStarts', 'tailStarts'))
                or proof['returnStarts'] != 0 or proof['completions'] != 0
                or not .25 <= proof['progress'] < .8
                or not proof['stopSource'].endswith('/' + kind + '.lua')
                or any(proof[key] in ('', 'nil') for key in ('bodyRef', 'nativeRef', 'oldTailRef'))):
            return ['Individual consumable cancel lost its native stop or independent original tail: ' + str(proof.get('preview'))]
        if selection['kind'] == 'mp':
            started, terminal = proof['wireStarted'], proof['wireTerminal']
            if (proof.get('wireConflict') or proof.get('terminalMissing') or proof['terminal'] != 'canceled'
                    or started['protocol'] != 1 or started['player'] != proof['actorOnline']
                    or started['kind'] != kind or started['state'] != 'started'
                    or type(started['transaction']) is not int or started['transaction'] == 0
                    or not isinstance(started['token'], str) or len(started['token']) != 36
                    or terminal != dict(started, state='canceled')):
                return ['Individual Host stop lacks its matching native canceled episode']
        ident = ids['inputId']
        if (pickup['succeeded'] is not True or pickup['sameOperation'] is not True
                or pickup['itemId'] != ident or pickup['source'] != 'bag' or pickup['destination'] != 'root'
                or paid[ident] != dict(baseline[ident], container='root')
                or any(snapshot.keys() != baseline.keys()
                    or any(snapshot[key] != baseline[key] for key in baseline.keys() - {ident})
                    for snapshot in (paid, before))):
            return ['Individual cancel missed the exact paid pickup or started the tail early']
        if case in FLUID_CASES:
            if (not 0 < after[ident]['amount'] < paid[ident]['amount']
                    or after[ident]['amount'] > before[ident]['amount'] + .0001):
                return ['Individual fluid stop lost the partly drained amount']
        elif before[ident] != paid[ident] or not paid[ident]['hunger'] < after[ident]['hunger'] < 0:
            return ['Individual food stop failed to preserve the paid partial bite']
    except (KeyError, TypeError, ValueError, ZeroDivisionError, AttributeError):
        return ['Invalid individual consumable cancel evidence']
    return []


def cancellation_errors(row, ids, selection):
    if ids['case'] in ROW_CANCEL_CASES:
        return row_cancellation_errors(row, ids, selection)
    if ids['case'] not in STOP_CASES:
        return ['Unexpected consumable cancellation'] if 'cancellation' in row else []
    try:
        proof = row['cancellation']
        pickup = proof['pickup']
        baseline = row_map(ids['baseline'])
        paid = row_map(pickup['snapshot'])
        before = row_map(proof['before'])
        idle = row_map(proof['clientIdle'])
        authority = proof['authorityIdle']
        authority_rows = row_map(authority)
        tail = proof['newTailBoundary']
        new_start = row_map(tail['snapshot'])
        after = row_map(row['after'])
        expected_stop = 'ISEatFoodAction.lua' if ids['case'] == 'food-stop' else 'ISFluidEmptyAction.lua'
        if selection['kind'] == 'mp':
            started, terminal = proof['wireStarted'], proof['wireTerminal']
            kind = 'ISEatFoodAction' if ids['case'] == 'food-stop' else 'ISFluidEmptyAction'
            if (proof.get('terminalMissing') or proof.get('wireConflict')
                    or type(proof['actorOnline']) is not int or proof['actorOnline'] < 0
                    or started['protocol'] != 1 or started['player'] != proof['actorOnline']
                    or started['kind'] != kind or started['state'] != 'started'
                    or type(started['transaction']) is not int or not -128 <= started['transaction'] <= 127
                    or started['transaction'] == 0 or not isinstance(started['token'], str)
                    or len(started['token']) != 36
                    or terminal != dict(started, state='canceled')):
                return ['Stopped Host episode lacks the exact real Started/Canceled packet pair']
        if ('failure' in proof or proof['source'] != 'IsoPlayer.StopAllActionQueue'
                or proof['requested'] is not True or proof['started'] is not True
                or proof['tailQueued'] is not True or proof['oldTailStarted'] is not False
                or proof['originalTailRemoved'] is not True or proof['queueIdle'] is not True
                or proof['nativeDrained'] is not True or proof['restarted'] is not True
                or tail['bodyDrained'] is not True or tail['independent'] is not True
                or tail['afterAuthorityIdle'] is not True or proof['returnStarts'] != 0
                or type(proof['completions']) is not int or proof['completions'] != 0
                or not .25 <= proof['progress'] < .8
                or not proof['stopSource'].endswith('/' + expected_stop)
                or any(not isinstance(proof[key], str) or proof[key] in ('', 'nil')
                       for key in ('bodyRef', 'nativeRef', 'oldTailRef', 'newTailRef'))
                or proof['newTailRef'] in (proof['oldTailRef'], proof['bodyRef'])
                or tail['actionRef'] != proof['newTailRef']
                or selection['kind'] == 'mp' and proof.get('terminal') != 'canceled'):
            return ['Interrupted consumable real Stop All, canceled original tail or new command differs']
        if (pickup['succeeded'] is not True or pickup['sameOperation'] is not True
                or pickup['payment'] not in ('settled', 'native-perform-finish')
                or pickup['itemId'] != ids['inputId'] or pickup['source'] != 'bag'
                or pickup['destination'] != 'root'
                or any(not isinstance(pickup[key], str) or pickup[key] in ('', 'nil')
                       for key in ('actionRef', 'nativeRef'))):
            return ['Interrupted consumable lacks exact paid native pickup']
        for snapshot in (pickup['snapshot'], proof['before'], proof['clientIdle'], authority, tail['snapshot']):
            if (snapshot['case'] != ids['case'] or snapshot['bagId'] != ids['bagId']
                    or snapshot['worn'] is not True or snapshot['primary'] is not False
                    or snapshot['secondary'] is not False):
                return ['Interrupted consumable changed actual native hands or worn bag']
        if (authority['authority'] is not True or idle != authority_rows
                or {key: value for key, value in authority.items() if key != 'authority'} != proof['clientIdle']):
            return ['Stopped native authority and owner idle endpoints differ']
        expected = dict(baseline[ids['inputId']], container='root')
        if paid[ids['inputId']] != expected:
            return ['Interrupted consumable pickup did not preserve exact unspent input']
        for values in (paid, before, idle, new_start):
            if (values.keys() != baseline.keys()
                    or any(values[ident] != baseline[ident]
                           for ident in baseline.keys() - {ids['inputId']})):
                return ['Stopped original tail/neighbor was changed before a new command']
            if values[ids['inputId']]['container'] != 'root':
                return ['Interrupted consumable returned automatically']
        if any(idle[ident] != after[ident] or new_start[ident] != idle[ident]
               for ident in baseline.keys() - {ids['tailId']}):
            return ['New independent command changed the exact stopped remainder']
        if ids['case'] == 'food-stop':
            if before[ids['inputId']] != expected:
                return ['Food changed before native stop payment']
        elif authority_rows[ids['inputId']]['amount'] > before[ids['inputId']]['amount'] + .0001:
            return ['Stopped bottle restored native paid fluid']
    except (KeyError, TypeError, ValueError, ZeroDivisionError, AttributeError):
        return ['Invalid interrupted consumable evidence']
    return []


def evidence_errors(row, ids, selection):
    errors = []
    case = ids['case']
    body = 'PZSurvivorToolkitCollectCompost' if case == 'compost' else 'ISFluidEmptyAction' if case in FLUID_CASES else 'ISEatFoodAction'
    duration = row.get('bodyDuration')
    if (row.get('case') != case or row.get('producer') != PRODUCERS[case]
            or row.get('inputId') != ids['inputId'] or row.get('before') != ids['baseline']
            or row.get('editor') is not selection.get('options', {}).get('queue_editor_enabled', True)
            or row.get('bodyProgress') is not True or row.get('tailProgress') is not True
            or type(row.get('editorTicks')) is not int or row['editorTicks'] <= 0
            or row.get('bodyItemId') != ids['inputId'] or row.get('bodyType') != body
            or type(duration) not in (int, float) or not math.isfinite(duration) or duration <= 1
            or not row.get('actions')):
        errors.append('Native producer, exact started body, tail or editor control differs')
    errors.extend(cancellation_errors(row, ids, selection))
    return errors


def verify(root, selection, catalog):
    errors, common = [], []
    case_errors = {case: [] for case in selection['cases']}
    try:
        root = Path(root)
        owner = (root / 'client1-launch.log').read_text(errors='replace')
        authority = (root / 'server-launch.log').read_text(errors='replace') if selection['kind'] == 'mp' else owner
        seeds = receipts.records(authority, PREFIX, 'PREPARED')
        results = receipts.records(authority, PREFIX, 'AUTHORITY')
        evidence = receipts.records(owner, PREFIX, 'EVIDENCE')
        stopped = receipts.records(authority, PREFIX, 'STOPPED_AUTHORITY')
        expected_stops = [case for case in selection['cases'] if case in STOP_CASES]
        if [item.get('case') for item in stopped] != expected_stops:
            common.append('Stopped authority cases missing, duplicated or reordered')
        stopped_by_case = {item['case']: item for item in stopped}
        if not complete(selection, 'client1', owner): common.append('Native completion missing or duplicated')
        for rows in (seeds, results, evidence):
            if [row.get('case') for row in rows] != selection['cases']:
                common.append('Consumable cases missing, duplicated or reordered')
        if not common:
            for ids, result, row in zip(seeds, results, evidence):
                current = case_errors[ids['case']]
                try:
                    current.extend(seed_errors(ids))
                    current.extend(result_errors(ids, result, authority=True))
                    current.extend(evidence_errors(row, ids, selection))
                    if ids['case'] in STOP_CASES and row.get('cancellation', {}).get('authorityIdle') != stopped_by_case[ids['case']]:
                        current.append('Stopped authority receipt differs from independent process log')
                    client = dict(row['after'], authority=False)
                    current.extend(result_errors(ids, client, authority=False))
                    if row['authority'] != result or row['after'] != {key: value for key, value in result.items() if key != 'authority'}:
                        current.append('Owner and authority physical receipts differ')
                except (KeyError, ValueError, TypeError, ZeroDivisionError) as error:
                    current.append('Invalid consumable case evidence: ' + str(error))
                errors.extend(current)
    except (OSError, KeyError, ValueError, TypeError) as error:
        common.append('Invalid consumable evidence: ' + str(error))
    errors.extend(common)
    return dict(issues=errors, outcomes=[dict(actor='client1', case=case,
        status='failed' if common or case_errors[case] else 'passed',
        reason='; '.join(common + case_errors[case])) for case in selection['cases']])
