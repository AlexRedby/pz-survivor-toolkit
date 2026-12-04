"""Physical headwear identity, native grooming outcome and later intent evidence."""
from copy import deepcopy
import math
import re
from pathlib import Path
from .. import receipts, placement

PREFIX = '[GROOMING_HEADWEAR] '
OPERATIONS = ('haircut', 'dye-hair', 'dye-beard')
OUTCOMES = ('complete', 'stop', 'conflict')


def number(value):
    return type(value) in (int, float) and math.isfinite(value)


def check_case(seed, authority, evidence, kind):
    problems = []
    operation, outcome = seed['operation'], seed['outcome']
    if operation not in OPERATIONS or outcome not in OUTCOMES or seed['case'] != operation + '-' + outcome:
        return ['Unknown native grooming case']
    case = seed['case']
    placement.validate(evidence['clientPlacement'], seed['placement'], 'local', centered=True)
    placement.validate(seed['placementProof'], seed['placement'], 'replica' if kind == 'mp' else 'local', centered=True)
    before, after, body = seed['baseline'], evidence['after'], evidence['body']
    if evidence['case'] != case or before['case'] != case or after['case'] != case:
        problems.append('Case identities differ')
    if authority != dict(after, authority=True) or evidence['authority'] != authority:
        problems.append('Exact client snapshot differs from independent authority')
    if not (evidence['noP4'] is True and evidence['editor'] is True
            and evidence['independentTail'] is True and evidence['tailProgress'] is True):
        problems.append('Missing no-P4 Toolkit or independent native reader control')
    if evidence['before'] != before:
        problems.append('Client native admission differs from authority baseline')
    names = {'old', 'new', 'scissors', 'book'} | ({'dye'} if operation != 'haircut' else set())
    types = dict(old='Base.Hat_DustMask' if operation == 'dye-beard' else 'Base.Hat_BaseballCap',
                 new='Base.Hat_DustMask' if operation == 'dye-beard' else 'Base.Hat_BaseballCap',
                 scissors='Base.Scissors', book='Base.BookMechanic1', dye='Base.HairDyeCommon')
    items = seed['items']
    if set(items) != names or len({v['id'] for v in items.values()}) != len(names):
        problems.append('Seed item identities missing or duplicated')
    for name in names:
        spec = items[name]
        if (type(spec['id']) is not int or spec['type'] != types[name]
                or set(before['items']) != names or set(after['items']) != names):
            problems.append('Seed item type/identity differs')
            continue
        for snapshot in (before, after, body['snapshot']):
            row = snapshot['items'][name]
            if (row['id'] != spec['id'] or row['type'] != types[name] or row['root'] is not True
                    or row['count'] != 1 or row['favorite'] is not True or row['condition'] != before['items'][name]['condition']):
                problems.append('Exact root clothing, scissors, dye or reader changed')
    if (before['oldWorn'] is not True or before['newWorn'] is not False
            or before['oldReference'] is not True or before['newReference'] is not True
            or before['primary'] != items['scissors']['id'] or before['secondary'] is not False
            or before['pages'] != before['totalPages'] - 1 or before['totalPages'] <= 1
            or before['nonAttached'] is not False or before['hair'] != seed['initialStyle']
            or before['beard'] != 'LongScruffy'
            or before['hairColor'] != dict(r=51, g=102, b=153)
            or before['beardColor'] != dict(r=153, g=102, b=51)):
        problems.append('Native baseline appearance, clothing or held-scissors setup differs')
    old_worn = dict(id=items['old']['id'], location=seed['location'])
    if [v for v in before['worn'] if v['location'] == seed['location']] != [old_worn]:
        problems.append('Original item is not worn at its exact native location')
    expected = deepcopy(before)
    expected.update(oldWorn=outcome == 'complete', newWorn=outcome == 'conflict', pages=before['totalPages'])
    if outcome != 'complete':
        expected['worn'] = [v for v in before['worn'] if v != old_worn]
        if outcome == 'conflict':
            expected['worn'].append(dict(id=items['new']['id'], location=seed['location']))
            expected['worn'].sort(key=lambda row: row['location'])
    if operation == 'haircut':
        if seed['targetStyle'] != 'CrewCut' or seed['initialStyle'] == seed['targetStyle']:
            problems.append('Native menu haircut has no actual transition')
        if outcome != 'stop':
            expected['hair'] = seed['targetStyle']
    else:
        if before['dyeAmount'] != 1:
            problems.append('Native dye does not start full')
        if outcome != 'stop':
            expected['dyeAmount'] = .5
            expected['beardColor' if operation == 'dye-beard' else 'hairColor'] = seed['dyeColor']
    if after != expected:
        problems.append('Final clothing choice, unrelated equipment, appearance, fluid or reader differs')
    prepared_body = deepcopy(before)
    prepared_body['worn'] = [v for v in before['worn'] if v != old_worn]
    prepared_body['oldWorn'] = False
    if body['snapshot'] != prepared_body:
        problems.append('Native removal before active body is not physically witnessed')
    action_type = 'ISCutHair' if operation == 'haircut' else 'ISDyeHair'
    duration = 300 if operation == 'haircut' else 120
    if (evidence['producer'] != ('ISCharacterScreen.onCutHair' if operation == 'haircut' else 'ISInventoryPaneContextMenu.onDyeHair')
            or body['type'] != action_type or body['sourceBound'] is not True
            or body['admittedDuration'] != duration or body['progress'] is not True
            or body['nativePresent'] is not True or not isinstance(body['nativeRef'], str) or not body['nativeRef']
            or not number(body['delta']) or not 0 < body['delta'] < 1
            or not number(body['effectiveDuration']) or not number(body['nativeDuration'])
            or body['effectiveDuration'] <= 1 or abs(body['effectiveDuration'] - body['nativeDuration']) > max(.001, duration * .00001)):
        problems.append('Native producer, active Java body, source or unshortened duration absent')
    completed = any(v['phase'] == 'complete' and v['succeeded'] is True for v in body['boundaries'])
    performed = any(v['phase'] == 'perform' and v['succeeded'] is True for v in body['boundaries'])
    # The completion observer does not publish a forceStop phase. The exact
    # progressed native action and its effective dequeue prove stop below.
    if kind == 'sp' and (outcome == 'stop' and (performed or completed) or outcome != 'stop' and not completed):
        problems.append('Native SP completion boundary absent or contradicted')
    if kind == 'mp':
        ack = evidence['ack']
        if (ack['kind'] != action_type or type(ack['transaction']) is not int or not -128 <= ack['transaction'] <= 127 or ack['transaction'] == 0
                or not isinstance(ack['token'], str) or not re.fullmatch(r'[\da-fA-F]{8}(?:-[\da-fA-F]{4}){3}-[\da-fA-F]{12}', ack['token'])
                or ack['state'] != ('canceled' if outcome == 'stop' else 'completed')):
            problems.append('Sealed native Host transaction terminal state differs')
    if outcome == 'stop':
        control = evidence['stop']
        if (control['source'] != action_type + '.forceStop' or control['nativeRef'] != body['nativeRef']
                or not number(control['delta']) or not 0 < control['delta'] < 1
                or control['current'] is not True or control['nativePresent'] is not True
                or control['snapshot'] != prepared_body or evidence['stopDequeued'] is not True
                or evidence['stoppedIdle'] != prepared_body):
            problems.append('Forced stop lacks actual native removal, dequeue or unchanged idle effects')
    elif outcome == 'conflict':
        intent = evidence['intent']
        if (intent['producer'] != 'ISInventoryPaneContextMenu.wearItem' or intent['itemId'] != items['new']['id']
                or intent['location'] != seed['location'] or intent['pending'] is not True
                or not number(intent['delta']) or not 0 < intent['delta'] < 1
                or intent['snapshot'] != prepared_body or evidence.get('choiceProgress') is not True
                or evidence['unwantedReturn'] is not False):
            problems.append('Later pending native wear intent missing, changed or overwritten')
    return problems


def verify(root, selection, catalog):
    cases, issues, outcomes, streams = selection['cases'], [], [], {}
    try:
        client = (Path(root) / 'client1-launch.log').read_text(errors='replace')
        authority = (Path(root) / 'server-launch.log').read_text(errors='replace') if selection['kind'] == 'mp' else client
        if receipts.records(client, PREFIX, 'COMPLETE') != [dict(cases=cases)]:
            issues.append('Completion absent or duplicated')
        for event, text in [('PREPARED', authority), ('AUTHORITY', authority), ('EVIDENCE', client)]:
            rows = receipts.records(text, PREFIX, event)
            if [r.get('case') for r in rows] != cases:
                issues.append(event + ' cases missing, duplicated or out of order')
            streams[event] = rows
        if selection['kind'] == 'mp' and (receipts.records(client, PREFIX, 'AUTHORITY') or receipts.records(client, PREFIX, 'PREPARED')
                                         or receipts.records(authority, PREFIX, 'EVIDENCE')):
            issues.append('Headwear evidence published by the wrong process')
    except (OSError, TypeError, ValueError) as error:
        issues.append('Cannot read native headwear evidence: ' + str(error))
    for case in cases:
        data, problems = [], []
        for event in ('PREPARED', 'AUTHORITY', 'EVIDENCE'):
            rows = [r for r in streams.get(event, []) if r.get('case') == case]
            if len(rows) != 1:
                problems.append('Expected one ' + event + ' record')
            else:
                data.append(rows[0])
        if not problems:
            try:
                problems = check_case(*data, selection['kind'])
            except (KeyError, TypeError, ValueError, IndexError) as error:
                problems.append('Malformed native headwear evidence: ' + str(error))
        issues.extend(case + ': ' + p for p in problems)
        outcomes.append(dict(actor='client1', case=case, status='failed' if problems else 'passed', reason='; '.join(problems)))
    return dict(issues=issues, outcomes=outcomes)
