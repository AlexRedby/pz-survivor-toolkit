"""Verify the native world object, its drops and the actor's tools in SP and Host."""
from pathlib import Path
import math

from .. import receipts


PREFIX = '[WORLD_SCRAP] '
CHAIR = 'furniture_seating_indoor_01_56'


def check_repair_case(seed, authority, evidence, kind):
    problems = []
    case = seed['case']
    metal, held = case == 'repair-mask', case == 'repair-held'
    before, after = seed['baseline'], evidence['after']
    sprite, material = ('location_business_office_generic_01_16', 'SmallMetalPlates') if metal else (CHAIR, 'Wood')
    if (not seed['repair'] or seed['mode'] != 'repair' or seed['borrowed'] is held
            or seed['metal'] is not metal or seed['sprite'] != sprite or seed['material'] != material
            or seed['repairChance'] != 100 or seed['nativePrimaryToolId'] != seed['hammerId']
            or seed['nativeSecondaryToolId'] != seed['sawId'] or seed['isMoveable'] is not True
            or seed['rawWeight'] != (100 if metal else 75)):
        problems.append('Unexpected native repair target, chance or selected tools')
    if (not before['objectPresent'] or not after['objectPresent'] or before['objectSprite'] != sprite
            or after['objectSprite'] != sprite or before['objectIndex'] != after['objectIndex']
            or not 0 < before['objectHealth'] < before['objectMaxHealth']
            or before['objectMaxHealth'] != math.floor(seed['rawWeight'] * (1 if metal else 1.5))
            or before['objectMaxHealth'] != after['objectMaxHealth']
            or after['objectHealth'] != after['objectMaxHealth']):
        problems.append('Original repair target disappeared or exact health did not restore')
    if (before['objectContainerItems'] or after['objectContainerItems']
            or before['objectContainerCount'] != after['objectContainerCount']
            or metal and before['objectContainerCount'] < 1):
        problems.append('Native repair target container changed or was not empty')
    if before['materials'] or after['materials'] or not before['bagWorn'] or not after['bagWorn']:
        problems.append('Unexpected repair floor output or worn bag')
    if authority != {**after, 'authority': True} or evidence['authority'] != authority:
        problems.append('Final repair snapshot differs from the authority')
    if (not all(evidence.get(k) for k in ('cursor', 'noP4', 'independentTail', 'bodyProgress', 'tailProgress'))
            or evidence['canceled'] or evidence['duration'] <= 1
            or evidence['editor'] is not (not case.endswith('-editor-off'))
            or evidence['forceReequip'] is not False or evidence['optout'] is not False):
        problems.append('Missing actual cursor/body/tail or requested editor setting')
    if kind == 'sp' and (not evidence['complete'] or not any(
            b['succeeded'] and b['phase'] == 'complete' for b in evidence['boundaries'])):
        problems.append('Native SP repair completion absent')
    tools = {seed['hammerId'], seed['sawId']}
    initial = {r['id']: r for r in before['items']}
    final = {r['id']: r for r in after['items']}
    if set(initial) != set(seed['itemIds']) or set(final) != set(initial):
        problems.append('Repair gear or grip identities changed')
    else:
        for item_id, row in initial.items():
            result = final[item_id]
            container = 'bag' if not held and item_id in tools else 'root'
            if (row['container'] != container or result['container'] != container
                    or any(result[k] != row[k] for k in ('type', 'condition', 'worn', 'uses'))):
                problems.append(f"Repair changed identity, location or state of {row['type']}")
        if final[seed['tailId']]['pages'] != final[seed['tailId']]['totalPages']:
            problems.append('Independent native reader did not finish')
    grip = (seed['hammerId'], seed['sawId']) if held else (seed['oldPrimaryId'], seed['oldSecondaryId'])
    if (before['primary'], before['secondary']) != grip or (after['primary'], after['secondary']) != grip:
        problems.append('Repair changed the established grip')
    if metal and (not evidence.get('maskReplaced') or not initial[seed['oldHatId']]['worn']):
        problems.append('Native repair did not replace and restore the original helmet')
    definitions = {
        'Wood': [('Base.Plank', 2, True), ('Base.Nails', 4, False), ('Base.Screws', 4, False)],
        'SmallMetalPlates': [('Base.NutsBolts', 1, True), ('Base.SheetMetal', 1, False),
            ('Base.SmallSheetMetal', 2, False), ('Base.SteelChunk', 4, False), ('Base.SteelPiece', 8, False)],
        'MetalScrap': [('Base.ScrapMetal', 1, False), ('Base.SteelChunk', 4, False), ('Base.SteelPiece', 8, False)],
        'Nails': [('Base.Nails', 2, False), ('Base.Screws', 2, False)],
        'Screws': [('Base.NutsBolts', 2, False), ('Base.Screws', 2, False)],
    }
    damage = 1 - before['objectHealth'] / before['objectMaxHealth']
    recipe = {}
    for mat in (seed['material'], seed['material2'], seed['material3']):
        if not mat or mat == 'Undefined':
            continue
        if mat not in definitions:
            problems.append(f'Unqualified repair material {mat}')
            continue
        for item_type, amount, required in definitions[mat]:
            key = item_type, required
            recipe[key] = math.floor(recipe.get(key, 0) + max(amount * damage, 1))
    selected, optional = {}, False
    for (item_type, required), amount in recipe.items():
        if required or not optional:
            selected[item_type] = (amount, required)
            optional = optional or not required
    declared = {p['type']: (p['amount'], p['required']) for p in seed['repairParts']}
    if declared != selected:
        problems.append('Seeded paid repair parts differ from the stock recipe')
    old_parts = {p['type']: p['items'] for p in before['parts']}
    new_parts = {p['type']: p['items'] for p in after['parts']}
    if set(old_parts) != set(selected) or set(new_parts) != set(selected):
        problems.append('Repair part types differ from the seeded stock recipe')
    for part in seed['repairParts']:
        item_type, amount = part['type'], part['amount']
        original, remaining = old_parts.get(item_type, []), new_parts.get(item_type, [])
        original_ids, remaining_ids = {r['id'] for r in original}, {r['id'] for r in remaining}
        if (original_ids != set(part['ids']) or len(original) != amount + 1
                or not remaining_ids <= original_ids or len(remaining) != len(original) - amount
                or len(remaining_ids) != len(remaining) or any(r['container'] != 'root' for r in remaining)):
            problems.append(f'Native repair did not pay exact original {item_type} parts')
    return problems


def check_case(seed, authority, evidence, kind):
    if seed['case'].startswith('repair-'):
        return check_repair_case(seed, authority, evidence, kind)
    problems = []
    case = seed['case']
    late_optout = case.startswith('optout-after-pickup')
    if late_optout and evidence.get('contextOptout') is not True:
        problems.append('World menu opt-out after both native tool pickups was not observed')
    cancelled = 'cancel' in case
    borrowed = case not in ('held-success', 'active-cancel')
    metal = case.startswith('mask-')
    expected_options = dict(editor=not case.endswith('-editor-off'), forceReequip=False,
                            optout=case == 'optout-cancel', manual=case == 'manual-override',
                            cancelled=cancelled, borrowed=borrowed, metal=metal)
    if any(seed[k] is not value for k, value in expected_options.items()):
        problems.append('Fixture baseline does not match the declared case')
    before, after = seed['baseline'], evidence['after']
    if (before['objectSprite'] != seed['sprite'] or not before['objectPresent']
            or before['materials'] or not before['bagWorn'] or not after['bagWorn']
            or not metal and (seed['material'] != 'Wood' or seed['sprite'] != CHAIR)
            or metal and (seed['material'] != 'SmallMetalPlates' or seed['sprite'] != 'industry_02_0')):
        problems.append('Unexpected stock object, initial floor or worn bag')
    if after['objectPresent'] is not cancelled or cancelled and after['objectSprite'] != seed['sprite']:
        problems.append('Wrong final state for the original object')
    if authority != {**after, 'authority': True} or evidence['authority'] != authority:
        problems.append('Final snapshot differs from the authority')
    if not all(evidence[key] for key in ('menu', 'noP4', 'independentTail', 'bodyProgress', 'tailProgress')):
        problems.append('Missing native menu, action or following reader evidence')
    if any(evidence[k] is not seed[k] for k in ('editor', 'forceReequip', 'optout')):
        problems.append('Requested queue/stop option differs from execution')
    if evidence['duration'] <= 1 or evidence['canceled'] is not cancelled:
        problems.append('Unexpected native duration or cancellation')
    if cancelled:
        if not 0 < evidence['cancelDelta'] < 1 or evidence['complete'] or after['materials']:
            problems.append('Cancelled action committed or produced materials')
    else:
        finished = any(b['succeeded'] and b['phase'] in ('perform', 'complete') for b in evidence['boundaries'])
        if kind == 'sp' and (not finished or not evidence['complete']):
            problems.append('Missing native SP completion')
        if not after['materials']:
            problems.append('No physical material drop witnessed on completion')
    if case == 'held-success' and not all(evidence.get(k) for k in ('deferred', 'expanded', 'leadProgress')):
        problems.append('Scrap did not expand behind the active reader')
    if metal and not any(row['id'] == seed['oldHatId'] and row['worn'] for row in before['items']):
        problems.append('Conflicting old helmet was not initially worn')
    if metal and not evidence.get('maskReplaced'):
        problems.append('No active native mask/conflicting helmet transition')
    tools = {seed['hammerId'], seed['sawId']}
    items = {item['id']: item for item in after['items']}
    if (len(seed['itemIds']) != len(set(seed['itemIds'])) or set(items) != set(seed['itemIds'])
            or len(after['items']) != len(before['items'])):
        problems.append('Tool, book or old grip identities changed')
    else:
        for original in before['items']:
            item = items[original['id']]
            if item['type'] != original['type'] or item['condition'] != original['condition']:
                problems.append(f"Type or condition changed for {original['type']}")
            is_tool = item['id'] in tools
            initial = 'bag' if borrowed and is_tool else 'root'
            final = 'root' if (cancelled or late_optout) and borrowed and is_tool else initial
            if original['container'] != initial or item['container'] != final:
                problems.append(f"Wrong exact container for {original['type']}")
            if metal and item['id'] == seed['hammerId']:
                expected_uses = original['uses'] if cancelled else original['uses'] - 0.1
                if abs(item['uses'] - expected_uses) > 0.001:
                    problems.append('Native blowtorch uses differ from the expected completion boundary')
            expected_worn = original['worn']
            if metal and cancelled and item['id'] in (seed['sawId'], seed['oldHatId']):
                expected_worn = item['id'] == seed['sawId']
            if item['worn'] != expected_worn:
                problems.append(f"Wrong final worn state for {original['type']}")
        for book_id in ([seed['leadId'], seed['tailId']] if case == 'held-success' else [seed['tailId']]):
            if items[book_id]['pages'] != items[book_id]['totalPages']:
                problems.append('Reader did not finish the selected book')
    if not borrowed:
        expected = (seed['hammerId'], seed['sawId'])
    elif metal and cancelled:
        at_cancel = evidence['atCancel']
        expected = (seed['hammerId'], at_cancel['secondary'])
        if at_cancel['primary'] != seed['hammerId'] or not at_cancel['objectPresent']:
            problems.append('No active blowtorch grip and original target at the native stop')
    elif late_optout or cancelled:
        expected = (seed['hammerId'], seed['sawId'])
    else:
        expected = (seed['overrideId'] if seed['manual'] else seed['oldPrimaryId'], seed['oldSecondaryId'])
    if (after['primary'], after['secondary']) != expected:
        problems.append('Final old grip, explicit intent or native stopped grip differs')
    if seed['manual'] and (not evidence.get('manualOverride') or evidence.get('tailPrimary') == seed['oldPrimaryId']):
        problems.append('Later explicit primary intent was overwritten before the reader')
    drops = after['materials']
    if len({item['id'] for item in drops}) != len(drops):
        problems.append('Duplicate material ID')
    for item in drops:
        allowed = seed['dropTypes'] if metal else ['Base.Plank', 'Base.UnusableWood', 'Base.Screws']
        if item['type'] not in allowed or any(item[k] != seed['target'][k] for k in ('x', 'y', 'z')):
            problems.append('Unexpected scrap material or destination square')
    return problems


def verify(root, selection, catalog):
    cases = selection['cases']
    issues = []
    outcomes = []
    streams = {}
    try:
        client = (Path(root) / 'client1-launch.log').read_text(errors='replace')
        authority = (Path(root) / 'server-launch.log').read_text(errors='replace') if selection['kind'] == 'mp' else client
        if receipts.records(client, PREFIX, 'COMPLETE') != [{'cases': cases}]:
            issues.append('Completion absent or duplicate')
        if selection['kind'] == 'mp':
            confirmed = receipts.records(authority, PREFIX, 'BASELINE_CONFIRMED')
            if [r.get('case') for r in confirmed] != [c for c in cases if (c.startswith('mask-') or c == 'repair-mask')]:
                issues.append('Authority mask baseline confirmation absent, duplicate or out of order')
            streams['BASELINE_CONFIRMED'] = confirmed
        for event, log in [('PREPARED', authority), ('AUTHORITY', authority), ('EVIDENCE', client)]:
            entries = receipts.records(log, PREFIX, event)
            if [entry.get('case') for entry in entries] != cases:
                issues.append(f'{event} cases missing, duplicated or out of order')
            streams[event] = entries
    except (OSError, TypeError, ValueError) as error:
        issues.append(f'Cannot read world scrap evidence: {error}')

    for case in cases:
        records = []
        problems = []
        for event in ('PREPARED', 'AUTHORITY', 'EVIDENCE'):
            matches = [r for r in streams.get(event, []) if r.get('case') == case]
            if len(matches) == 1:
                records.append(matches[0])
            else:
                problems.append(f'Expected one {event} record, found {len(matches)}')
        if not problems:
            try:
                problems = check_case(*records, selection['kind'])
                if selection['kind'] == 'mp' and (case.startswith('mask-') or case == 'repair-mask'):
                    confirmed = [r for r in streams.get('BASELINE_CONFIRMED', []) if r.get('case') == case]
                    if len(confirmed) != 1 or confirmed[0]['snapshot'] != records[0]['baseline']:
                        problems.append('Actual owner-worn helmet baseline differs from the authority')
            except (KeyError, TypeError, ValueError) as error:
                problems.append(f'Malformed case evidence: {error}')
        issues.extend(f'{case}: {problem}' for problem in problems)
        outcomes.append(dict(actor='client1', case=case, status='failed' if problems else 'passed',
                             reason='; '.join(problems)))
    return dict(issues=issues, outcomes=outcomes)
