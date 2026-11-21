"""Independent physical bush effects, native tool use and exact final disposition."""
from pathlib import Path
from .. import receipts

PREFIX = '[BUSH_RESTORATION] '
CASES = ['held', 'borrowed', 'series', 'series-editor-off']


def check_case(seed, authority, evidence, kind):
    issues = []
    case = seed['case']
    held = case == 'held'
    series = case in ('series', 'series-editor-off')
    count = 2 if series else 1
    before, after = seed['baseline'], evidence['after']
    if (seed['held'] is not held or seed['series'] is not series or seed['editor'] is not (case != 'series-editor-off')
            or len(seed['targets']) != count or len(before['targets']) != count or len(after['targets']) != count):
        issues.append('Declared native bush case or target count differs')
    if authority != {**after, 'authority': True} or evidence['authority'] != authority:
        issues.append('Client final bush snapshot differs from the authority')
    if (evidence['editor'] is not seed['editor'] or not evidence['noP4'] or not evidence['independentTail']
            or not evidence['tailProgress'] or not before['bagWorn'] or not after['bagWorn']):
        issues.append('Missing actual editor, independent reader or worn origin bag')
    if [r['target'] for r in evidence['producers']] != list(range(1, count + 1)) or any(
            r['source'] != 'ISWorldObjectContextMenu.doRemovePlant' for r in evidence['producers']):
        issues.append('Actual stock bush producers missing or duplicated')
    bodies = evidence['bodies']
    if len(bodies) != count:
        issues.append('Native bush bodies missing or duplicated')
    else:
        for n, body in enumerate(bodies, 1):
            if (body['target'] != n or not body['progress'] or body['weaponId'] != seed['toolId']
                    or body['duration'] <= 1 or body['condition'] <= 0):
                issues.append('Native bush body did not use the exact living cutting tool')
            if kind == 'sp' and (not body.get('complete') or not any(
                    r['phase'] == 'complete' and r['succeeded'] for r in body['boundaries'])):
                issues.append('Native SP bush completion absent')
    if series and not 0 < evidence.get('seriesIssuedAfterProgress', 0) < 1:
        issues.append('Second stock producer was not issued during the first native cut')
    old, new = ({r['id']: r for r in snapshot['items']} for snapshot in (before, after))
    if (len(seed['itemIds']) != len(set(seed['itemIds'])) or set(old) != set(seed['itemIds'])
            or set(new) != set(old) or len(after['items']) != len(before['items'])):
        issues.append('Tool, original grip or reader identities changed')
    else:
        for item_id, row in old.items():
            current = new[item_id]
            container = 'bag' if item_id == seed['toolId'] and not held else 'root'
            if (row['container'] != container or current['container'] != container
                    or current['type'] != row['type'] or current['conditionMax'] != row['conditionMax']):
                issues.append(f"Wrong exact identity or container for {row['type']}")
            if item_id == seed['toolId']:
                if row['type'] != 'Base.HandAxe' or not 0 < current['condition'] <= row['condition']:
                    issues.append('Cutting tool disappeared, broke or had native wear repaired')
            elif current['condition'] != row['condition']:
                issues.append(f"Unrelated {row['type']} condition changed")
        book = new[seed['bookId']]
        if book['type'] != 'Base.BookMechanic1' or book['pages'] != book['totalPages']:
            issues.append('Independent native reader did not finish')
    grip = (seed['toolId'] if held else seed['oldPrimaryId'], seed['oldSecondaryId'])
    if any((snapshot['primary'], snapshot['secondary']) != grip for snapshot in (before, after)):
        issues.append('Final cutting tool choice or original grip differs')
    drop_ids = []
    for target, initial, final in zip(seed['targets'], before['targets'], after['targets']):
        if (target['sprite'] != 'f_bushes_1_0' or not initial['present'] or initial['sprite'] != target['sprite']
                or initial['cuttableCount'] != 1 or initial['drops'] or final['present'] or final['sprite']
                or final['cuttableCount']):
            issues.append('Original stock bush absent initially or remained after native cut')
        if not any(r['type'] == 'Base.Twigs' for r in final['drops']):
            issues.append('Guaranteed native twig drop absent')
        for item in final['drops']:
            drop_ids.append(item['id'])
            if (item['type'] not in ('Base.Twigs', 'Base.TreeBranch2')
                    or any(item[k] != target[k] for k in ('x', 'y', 'z'))):
                issues.append('Unexpected native bush output or destination square')
    if len(drop_ids) != len(set(drop_ids)):
        issues.append('Native bush output IDs duplicated')
    return issues


def verify(root, selection, catalog):
    cases, issues, outcomes, streams = selection['cases'], [], [], {}
    try:
        client = (Path(root) / 'client1-launch.log').read_text(errors='replace')
        authority = (Path(root) / 'server-launch.log').read_text(errors='replace') if selection['kind'] == 'mp' else client
        if receipts.records(client, PREFIX, 'COMPLETE') != [dict(cases=cases)]:
            issues.append('Completion absent or duplicated')
        for event, log in [('PREPARED', authority), ('AUTHORITY', authority), ('EVIDENCE', client)]:
            entries = receipts.records(log, PREFIX, event)
            if [r.get('case') for r in entries] != cases:
                issues.append(f'{event} cases missing, duplicated or out of order')
            streams[event] = entries
    except (OSError, TypeError, ValueError) as error:
        issues.append(f'Cannot read native bush evidence: {error}')
    for case in cases:
        data, problems = [], []
        for event in ('PREPARED', 'AUTHORITY', 'EVIDENCE'):
            rows = [r for r in streams.get(event, []) if r.get('case') == case]
            if len(rows) != 1:
                problems.append(f'Expected one {event} record, found {len(rows)}')
            else:
                data.append(rows[0])
        if not problems:
            try:
                problems = check_case(*data, selection['kind'])
            except (KeyError, TypeError, ValueError) as error:
                problems.append(f'Malformed native bush evidence: {error}')
        issues.extend(f'{case}: {problem}' for problem in problems)
        outcomes.append(dict(actor='client1', case=case, status='failed' if problems else 'passed', reason='; '.join(problems)))
    return dict(issues=issues, outcomes=outcomes)
