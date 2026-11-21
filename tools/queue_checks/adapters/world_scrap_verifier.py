"""Verify the native world object, its drops and the actor's tools in SP and Host."""
from pathlib import Path

from .. import receipts


PREFIX = '[WORLD_SCRAP] '
CHAIR = 'furniture_seating_indoor_01_56'


def check_case(seed, authority, evidence, kind):
    problems = []
    case = seed['case']
    cancelled = 'cancel' in case
    borrowed = case not in ('held-success', 'active-cancel')
    metal = case.startswith('mask-success')
    expected_options = dict(editor=not case.endswith('-editor-off'), forceReequip=case != 'option-off-cancel',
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
            final = 'root' if cancelled and borrowed and is_tool else initial
            if original['container'] != initial or item['container'] != final:
                problems.append(f"Wrong exact container for {original['type']}")
            if metal and item['id'] == seed['hammerId'] and abs(item['uses'] - (original['uses'] - 0.1)) > 0.001:
                problems.append('Native blowtorch identity or single use consumption differs')
            if item['worn'] != original['worn']:
                problems.append(f"Worn state changed for {original['type']}")
        for book_id in ([seed['leadId'], seed['tailId']] if case == 'held-success' else [seed['tailId']]):
            if items[book_id]['pages'] != items[book_id]['totalPages']:
                problems.append('Reader did not finish the selected book')
    if not borrowed:
        expected = (seed['hammerId'], seed['sawId'])
    elif cancelled and (not seed['forceReequip'] or seed['optout']):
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
            if [r.get('case') for r in confirmed] != [c for c in cases if c.startswith('mask-success')]:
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
                if selection['kind'] == 'mp' and case.startswith('mask-success'):
                    confirmed = [r for r in streams.get('BASELINE_CONFIRMED', []) if r.get('case') == case]
                    if len(confirmed) != 1 or confirmed[0]['snapshot'] != records[0]['baseline']:
                        problems.append('Actual owner-worn helmet baseline differs from the authority')
            except (KeyError, TypeError, ValueError) as error:
                problems.append(f'Malformed case evidence: {error}')
        issues.extend(f'{case}: {problem}' for problem in problems)
        outcomes.append(dict(actor='client1', case=case, status='failed' if problems else 'passed',
                             reason='; '.join(problems)))
    return dict(issues=issues, outcomes=outcomes)
