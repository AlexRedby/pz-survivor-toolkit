"""Exact native wreck deletion, complete torch payment and preparation disposition."""
from copy import deepcopy
import math
from pathlib import Path
import re
from .. import receipts, placement

PREFIX = '[WRECK_RESTORATION] '
TYPES = dict(bag='Base.Bag_Military', torch='Base.BlowTorch', mask='Base.WeldingMask',
             hat='Base.Hat_CrashHelmetFULL', primary='Base.Hammer', secondary='Base.Screwdriver', book='Base.BookMechanic1')


def number(value):
    return type(value) in (int, float) and math.isfinite(value)


def prepared(seed):
    value = deepcopy(seed['baseline'])
    value['items']['torch']['container'] = value['items']['mask']['container'] = 'root'
    value.update(primary=seed['items']['torch']['id'], hatWorn=False, maskWorn=True)
    value['worn'] = [v for v in value['worn'] if v['id'] != seed['items']['hat']['id']]
    value['worn'].append(dict(id=seed['items']['mask']['id'], location=seed['maskLocation']))
    value['worn'].sort(key=lambda row: row['location'])
    return value


def check_case(seed, authority, evidence, kind):
    problems = []
    case = seed['case'];stop = case == 'force-stop';editor = case != 'complete-editor-off'
    if case not in ('complete', 'force-stop', 'complete-editor-off') or seed['stop'] is not stop:
        return ['Unknown native wreck case']
    for proof, mode in ((evidence['clientPlacement'], 'local'),
                        (seed['placementProof'], 'replica' if kind == 'mp' else 'local')):
        centered = isinstance(proof, dict) and proof.get('centered') is True
        placement.validate(proof, seed['placement'], mode, centered=centered)
    before, after, body, items = seed['baseline'], evidence['after'], evidence['body'], seed['items']
    if (before['case'] != case or after['case'] != case or evidence['case'] != case
            or evidence['before'] != before or authority != dict(after, authority=True) or evidence['authority'] != authority):
        problems.append('Exact client evidence differs from independent authority or initial admission')
    if (evidence['noP4'] is not True or evidence['nativeSource'] is not True or evidence['editor'] is not editor
            or evidence['independentTail'] is not True or evidence['tailProgress'] is not True
            or evidence['producer'] != 'ISVehicleMenu.onRemoveBurntVehicle'):
        problems.append('Missing actual no-P4 native menu producer, source, editor or reader control')
    if set(items) != set(TYPES) or len({v['id'] for v in items.values()}) != len(TYPES):
        problems.append('Fixture item identities missing or duplicated')
    for name, item_type in TYPES.items():
        spec = items[name]
        if type(spec['id']) is not int or spec['type'] != item_type:
            problems.append('Seed item identity/type differs')
        initial = before['items'][name]
        if (initial['id'] != spec['id'] or initial['type'] != item_type or initial['count'] != 1
                or initial['favorite'] is not True or initial['container'] != ('bag' if name in ('torch', 'mask') else 'root')
                or type(initial['condition']) is not int or initial['condition'] <= 0):
            problems.append('Exact stock borrowed torch/mask or prior gear setup differs')
    if (set(before['items']) != set(TYPES) or before['items']['torch']['uses'] != 10
            or before['items']['torch']['amount'] != 1 or before['primary'] != items['primary']['id']
            or before['secondary'] != items['secondary']['id'] or before['hatWorn'] is not True
            or before['maskWorn'] is not False or before['bagWorn'] is not True
            or before['hatReference'] is not True or before['maskReference'] is not True
            or before['pages'] != before['totalPages'] - 1 or before['totalPages'] <= 1 or before['drops']):
        problems.append('Native baseline held tools, hat, full ten-use torch or empty wreck floor differs')
    vehicle = before['vehicle']
    if (seed['script'] != 'Base.CarNormalBurnt' or vehicle['script'] != seed['script']
            or vehicle['trackedId'] != seed['vehicleId'] or vehicle['removed'] is not False or vehicle['inCell'] is not True
            or kind == 'mp' and vehicle['lookupSame'] is not True):
        problems.append('Exact spawned stock wreck was not present initially')
    for name, location in (('hat', seed['hatLocation']), ('bag', seed['bagLocation'])):
        if [v for v in before['worn'] if v['id'] == items[name]['id']] != [dict(id=items[name]['id'], location=location)]:
            problems.append('Original exact hat/bag worn location differs')
    active = prepared(seed)
    if body['snapshot'] != active:
        problems.append('Actual native torch/mask preparation not witnessed before payment/removal')
    if (body['type'] != 'ISRemoveBurntVehicle' or body['sourceBound'] is not True or body['targetReference'] is not True
            or body['admittedDuration'] != 800 or seed['duration'] != 800 or body['progress'] is not True
            or body['nativePresent'] is not True or not isinstance(body['nativeRef'], str) or not body['nativeRef']
            or not number(body['delta']) or not 0 < body['delta'] < 1
            or not number(body['effectiveDuration']) or not number(body['nativeDuration'])
            or body['effectiveDuration'] <= 1 or abs(body['effectiveDuration'] - body['nativeDuration']) > .008):
        problems.append('Native body target reference, actual Java progress or ordinary unshortened duration absent')
    actions = evidence['actions']
    for name in ('torch', 'mask'):
        if not any(row['type'] == 'ISInventoryTransferAction' and row['itemId'] == items[name]['id']
                   and row['source'] == 'bag' and row['destination'] == 'root' for row in actions):
            problems.append('Exact native borrowed ' + name + ' transfer absent')
    if not any(row['type'] == 'ISWearClothing' and row['itemId'] == items['mask']['id'] for row in actions):
        problems.append('Actual native welding mask wear absent')
    completed = any(v['phase'] == 'complete' and v['succeeded'] is True for v in body['boundaries'])
    performed = any(v['phase'] == 'perform' and v['succeeded'] is True for v in body['boundaries'])
    if kind == 'sp' and (stop and (completed or performed) or not stop and not completed):
        problems.append('Native SP completion absent or interrupted action performed/completed')
    if kind == 'mp':
        ack = evidence['ack']
        if (ack['kind'] != 'ISRemoveBurntVehicle' or type(ack['transaction']) is not int
                or not -128 <= ack['transaction'] <= 127 or ack['transaction'] == 0
                or not isinstance(ack['token'], str) or not re.fullmatch(r'[\da-fA-F]{8}(?:-[\da-fA-F]{4}){3}-[\da-fA-F]{12}', ack['token'])
                or ack['state'] != ('canceled' if stop else 'completed')):
            problems.append('Sealed native Host terminal transaction absent or wrong')
    expected = deepcopy(active if stop else before)
    expected['pages'] = before['totalPages']
    if stop:
        control = evidence['stop']
        if (control['source'] != 'ISRemoveBurntVehicle.forceStop' or control['nativeRef'] != body['nativeRef']
                or not number(control['delta']) or not 0 < control['delta'] < 1 or control['snapshot'] != active
                or control['current'] is not True or control['nativePresent'] is not True
                or evidence['stopDequeued'] is not True or evidence['stoppedIdle'] != active):
            problems.append('Forced stop lacks actual native dequeue and unchanged paid preparation/effects')
    else:
        expected['items']['torch'].update(uses=0, amount=0)
        expected['vehicle'].update(removed=True, inCell=False, lookupSame=False)
        expected['drops'] = deepcopy(after['drops'])
    # Native float arithmetic may retain only sub-micro residual fuel, never a use.
    comparable = deepcopy(after)
    amount = comparable['items']['torch']['amount']
    if not stop and number(amount) and 0 <= amount < .000001:
        comparable['items']['torch']['amount'] = 0
    if comparable != expected:
        problems.append('Final exact target, ten-use payment, borrowed gear, prior tools/hat or reader differs')
    drop_ids = []
    for drop in after['drops']:
        drop_ids.append(drop['id'])
        if (type(drop['id']) is not int or not isinstance(drop['type'], str) or not drop['type'].startswith('Base.')
                or type(drop['count']) is not int or drop['count'] < 1 or any(drop[k] != seed['target'][k] for k in ('x', 'y', 'z'))):
            problems.append('Native wreck salvage identity/location malformed')
    if len(drop_ids) != len(set(drop_ids)):
        problems.append('Native wreck salvage IDs duplicated')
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
            issues.append('Wreck evidence published by the wrong process')
    except (OSError, TypeError, ValueError) as error:
        issues.append('Cannot read native wreck evidence: ' + str(error))
    for case in cases:
        data, problems = [], []
        for event in ('PREPARED', 'AUTHORITY', 'EVIDENCE'):
            rows = [r for r in streams.get(event, []) if r.get('case') == case]
            if len(rows) != 1: problems.append('Expected one ' + event + ' record')
            else: data.append(rows[0])
        if not problems:
            try: problems = check_case(*data, selection['kind'])
            except (KeyError, TypeError, ValueError, IndexError) as error: problems.append('Malformed native wreck evidence: ' + str(error))
        issues.extend(case + ': ' + p for p in problems)
        outcomes.append(dict(actor='client1', case=case, status='failed' if problems else 'passed', reason='; '.join(problems)))
    return dict(issues=issues, outcomes=outcomes)
