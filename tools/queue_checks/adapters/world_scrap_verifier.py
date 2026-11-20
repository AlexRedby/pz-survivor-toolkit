"""Verify the native world object, its drops and the actor's tools in SP and Host."""
from pathlib import Path

from .. import receipts


PREFIX = '[WORLD_SCRAP] '
CHAIR = 'furniture_seating_indoor_01_56'


def check_case(seed, authority, evidence, kind):
    problems = []
    case = seed['case']
    cancelled = case == 'active-cancel'
    borrowed = case == 'borrowed-success'
    before = seed['baseline']
    after = evidence['after']

    if (seed['material'] != 'Wood' or seed['sprite'] != CHAIR or seed['borrowed'] is not borrowed
            or before['objectSprite'] != CHAIR or not before['objectPresent'] or before['materials']
            or not before['bagWorn'] or not after['bagWorn']):
        problems.append('Unexpected chair, initial floor or worn bag')
    if after['objectPresent'] is not cancelled or (cancelled and after['objectSprite'] != CHAIR):
        problems.append('Wrong final state for the original chair')
    if authority != {**after, 'authority': True} or evidence['authority'] != authority:
        problems.append('Final snapshot differs from the authority')

    if not all(evidence[key] for key in ('menu', 'noP4', 'independentTail', 'bodyProgress', 'tailProgress')):
        problems.append('Missing native menu, action or following reader evidence')
    if evidence['duration'] <= 1 or evidence['canceled'] is not cancelled:
        problems.append('Unexpected native duration or cancellation')
    if cancelled:
        if not 0 < evidence['cancelDelta'] < 1 or evidence['complete'] or after['materials']:
            problems.append('Cancelled action committed or produced materials')
    else:
        finished = any(b['succeeded'] and b['phase'] in ('perform', 'complete') for b in evidence['boundaries'])
        if kind == 'sp' and (not finished or not evidence['complete']):
            problems.append('Missing native SP completion')
        # The menu Host client animates scrap; its Lua lifecycle callbacks need not
        # run there. The authority must remove this chair and issue its wood drops.
        if not after['materials']:
            problems.append('No physical wood drop witnessed on completion')
    if case == 'held-success' and not all(evidence.get(k) for k in ('deferred', 'expanded', 'leadProgress')):
        problems.append('Scrap did not expand behind the active reader')

    tools = {seed['hammerId'], seed['sawId']}
    books = {seed['leadId'], seed['tailId']}
    items = {item['id']: item for item in after['items']}
    if (len(tools | books) != 4 or len(before['items']) != 4 or len(after['items']) != 4
            or {item['id'] for item in before['items']} != tools | books or set(items) != tools | books):
        problems.append('Tool or book identities changed')
    else:
        for original in before['items']:
            item = items[original['id']]
            if item['type'] != original['type'] or item['condition'] != original['condition']:
                problems.append(f"Type or condition changed for {original['type']}")
            borrowed_tool = borrowed and item['id'] in tools
            if original['container'] != ('bag' if borrowed_tool else 'root'):
                problems.append(f"Incorrect starting container for {original['type']}")
            if item['container'] not in (('bag', 'root') if borrowed_tool else ('root',)):
                problems.append(f"Lost {original['type']} from the actor's inventory")
        for book_id in ([seed['leadId'], seed['tailId']] if case == 'held-success' else [seed['tailId']]):
            if items[book_id]['pages'] != items[book_id]['totalPages']:
                problems.append('Reader did not finish the selected book')
    if not borrowed and any(s['primary'] != seed['hammerId'] or s['secondary'] != seed['sawId']
                            for s in (before, after)):
        problems.append('Already-held hammer or saw changed hands')

    drops = after['materials']
    if len({item['id'] for item in drops}) != len(drops):
        problems.append('Duplicate material ID')
    for item in drops:
        if (item['type'] not in ('Base.Plank', 'Base.UnusableWood', 'Base.Screws')
                or any(item[k] != seed['target'][k] for k in ('x', 'y', 'z'))):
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
            except (KeyError, TypeError, ValueError) as error:
                problems.append(f'Malformed case evidence: {error}')
        issues.extend(f'{case}: {problem}' for problem in problems)
        outcomes.append(dict(actor='client1', case=case, status='failed' if problems else 'passed',
                             reason='; '.join(problems)))
    return dict(issues=issues, outcomes=outcomes)
