"""Verify an unchanged grip and independent transfers around a native equip refusal."""
from copy import deepcopy
from pathlib import Path

from .. import receipts
from .vehicle_part_restoration import PREFIX, REPEATED_EQUIP

ITEM_TYPES = {'bag': 'Base.Bag_Military', 'paid': 'Base.Pen', 'wrench': 'Base.Wrench', 'tail': 'Base.Pencil'}
ORDER = ['paid', 'first', 'repeatEquip', 'tail']
EQUIP = 'ISEquipWeaponAction'
TRANSFER = 'ISInventoryTransferAction'
CALLBACKS = {f'{method}-{boundary}' for method in ('perform', 'complete', 'stop') for boundary in ('begin', 'finish')}
TRANSFER_SOURCES = {TRANSFER + '.lua', 'CartTransferInterceptor.lua', 'TransferRestrictions.lua'}


def require(condition, reason):
    if not condition:
        raise ValueError(reason)


def snapshot(value, ids):
    require(value['case'] == REPEATED_EQUIP and value['items'].keys() == ids.keys(), 'Physical snapshot identity differs')
    for key, item in value['items'].items():
        require(item['id'] == ids[key] and type(item['copies']) is int and item['copies'] >= 0, f'Wrong physical identity for {key}')
        if item['copies'] == 0:
            require(item['source'] == 'missing' and item['type'] is False, f'Invalid missing-item receipt for {key}')
        else:
            require(item['source'] in ('root', 'bag', 'other') and item['type'] == ITEM_TYPES[key], f'Wrong physical location for {key}')
    require(type(value['exactPrimary']) is bool and (not value['exactPrimary']
            or value['primary'] == ids['wrench'] and value['items']['wrench']['copies'] == 1), 'Wrong exact primary grip')


def physical(snapshot, key, moved):
    item = snapshot['items'][key]
    return item['copies'] == 1 and item['source'] == ('bag' if moved else 'root')


def check_wire(wire, player, host):
    if not wire:
        return 'unobserved'
    started = wire[0]
    require(host and 1 <= len(wire) <= 2 and started['state'] == 'started'
            and type(player) is int and player >= 0 and type(started['player']) is int and started['player'] == player
            and type(started['transaction']) is int and -128 <= started['transaction'] <= 127 and started['transaction'] != 0
            and isinstance(started['token'], str) and len(started['token']) == 36, 'Unbound Host equipment receipt')
    if len(wire) == 1:
        return 'started'
    terminal = wire[-1]
    require(terminal['state'] in ('canceled', 'completed', 'rejected')
            and type(terminal['transaction']) is int and type(terminal['player']) is int
            and all(terminal[key] == started[key] for key in ('token', 'transaction', 'player')), 'Foreign Host terminal receipt')
    return terminal['state']


def check_capture(seed, observed, local, authority, editor, host):
    ids, baseline = seed['ids'], seed['baseline']
    require(seed['case'] == REPEATED_EQUIP and observed['case'] == REPEATED_EQUIP and ids.keys() == ITEM_TYPES.keys()
            and len(set(ids.values())) == len(ids) and observed['editor'] is editor
            and observed['order'] == ORDER and observed['producer'].rsplit('/', 1)[-1] == 'ISWorldObjectContextMenu.lua',
            'Native scenario selection or queue order differs')
    require(observed['baseline'] == baseline and observed['after'] == local
            and observed['authority'] == authority and (host or local == authority), 'Missing exact local or authority receipt')
    for value in (baseline, local, authority):
        snapshot(value, ids)
    require(all(physical(baseline, key, False) for key in ids)
            and baseline['primary'] != ids['wrench'] and baseline['secondary'] != ids['wrench']
            and not baseline['exactPrimary'], 'Wrench started with a grip or an unowned fixture item')

    admissions, wire_states, transcripts = {}, {}, {}
    for name in ORDER:
        row = observed['rows'][name]
        equip = name in ('first', 'repeatEquip')
        constructors = {EQUIP + '.lua'} if equip else TRANSFER_SOURCES
        require(row['type'] == (EQUIP if equip else TRANSFER) and row['item'] == ids['wrench' if equip else name]
                and row['constructor'].rsplit('/', 1)[-1] in constructors
                and (not equip or row['primary'] is True and row['twoHands'] is False), f'Wrong native row for {name}')
        native = row['nativeEnd']
        require(native is False or isinstance(native, dict) and native.keys() == {'started', 'finished', 'forced'}
                and all(type(value) is bool for value in native.values()), f'Invalid native handle state for {name}')
        times = []
        for event in row['events']:
            label = event['event']
            require(label in CALLBACKS or label in ('admit', 'running'), f'Foreign native boundary for {name}')
            if label.endswith('-finish'):
                require(type(event['succeeded']) is bool, f'Missing callback result for {name}')
            times.append(event['time'])
            snapshot(event['effect'], ids)
        require(times == sorted(times), f'Out of order native observations for {name}')
        admissions[name] = [event for event in row['events'] if event['event'] == 'admit']
        require(len(admissions[name]) <= 1, f'Replayed native row for {name}')
        transcripts[name] = {event['event']: event for event in row['events']}
        wire_states[name] = check_wire(row['wire'], seed['player'], host and equip)
    admitted = [admissions[name][0]['time'] for name in ORDER if admissions[name]]
    require(admitted == sorted(admitted), 'Native rows were admitted out of order')
    require(admissions['paid'] and admissions['first'] and
            physical(admissions['first'][0]['effect'], 'paid', True) and all(physical(value, 'paid', True) for value in (local, authority)),
            'No paid preceding transfer before the first equip on the client and at the terminal authority')

    repeat_events = transcripts['repeatEquip']
    equip_boundary = repeat_events.get('running') or repeat_events.get('perform-begin') or repeat_events.get('admit')
    complete = repeat_events.get('complete-finish', {})
    has_stop = 'stop-begin' in repeat_events or 'stop-finish' in repeat_events
    has_effect_callback = 'perform-begin' in repeat_events or bool(complete)
    tail_outcomes = {}
    for role, after in (('client', local), ('authority', authority)):
        if physical(after, 'tail', True):
            require(admissions['tail'], 'Tail moved without its observed native admission')
            tail_outcomes[role] = 'delivered'
        elif after['items']['tail']['copies'] == 0:
            tail_outcomes[role] = 'missing'
        elif physical(after, 'tail', False):
            tail_outcomes[role] = 'admitted-unpaid' if admissions['tail'] else 'unadmitted'
        else:
            tail_outcomes[role] = 'unexpected-location'
    return dict(repeatAdmitted=bool(admissions['repeatEquip']),
                alreadyHeld=equip_boundary is not None and equip_boundary['effect']['exactPrimary'],
                heldAtAdmission=repeat_events.get('admit', {}).get('effect', {}).get('exactPrimary', 'unobserved'),
                interrupted=has_stop if has_stop or has_effect_callback else 'unobserved',
                callback=complete.get('succeeded', 'unobserved'), wire=wire_states['repeatEquip'],
                wrenchMissing={role: after['items']['wrench']['copies'] == 0
                               for role, after in (('client', local), ('authority', authority))},
                grip={role: after['exactPrimary'] for role, after in (('client', local), ('authority', authority))},
                tail=tail_outcomes)


def check_delivery(seed, observed, local, authority=None):
    rows = observed['rows']
    require(rows.keys() == set(ORDER), 'Unexpected native rows in the repeated equip sequence')
    host = authority is not None
    if host:
        first, repeat = rows['first']['wire'], rows['repeatEquip']['wire']
        require(check_wire(first, seed['player'], True) == 'completed'
                and check_wire(repeat, seed['player'], True) == 'rejected',
                'Host must complete the original equip and reject only the repeated request')
        require(first[0]['token'] != repeat[0]['token'] and first[0]['transaction'] != repeat[0]['transaction'],
                'Host equip requests reused the same token or transaction')
    baseline = seed['baseline']
    paid = deepcopy(baseline)
    paid['items']['paid']['source'] = 'bag'
    held = deepcopy(paid)
    held.update(primary=seed['ids']['wrench'], exactPrimary=True)
    delivered = deepcopy(held)
    delivered['items']['tail']['source'] = 'bag'
    effects = {
        'paid': (baseline, paid, paid),
        'first': (paid, paid, held),
        'repeatEquip': (held, held, held),
        'tail': (held, delivered, delivered),
    }

    previous_perform = previous_complete = None
    for name in ORDER:
        events = rows[name]['events']
        labels = [event['event'] for event in events]
        require('admit' in labels, 'Independent tail transfer was not admitted after the repeated equip'
                if name == 'tail' else f'Native row {name} was not admitted')
        require(not any(label.startswith('stop-') for label in labels), f'Native row {name} was stopped')
        expected = ['admit'] + (['running'] if 'running' in labels else []) + ['perform-begin', 'perform-finish']
        if not host:
            expected += ['complete-begin', 'complete-finish']
        require(labels == expected, f'Missing, replayed or out-of-order native callback for {name}')
        require(all(type(event['time']) is int for event in events), f'Invalid native callback time for {name}')
        transcript = dict(zip(labels, events))
        perform = transcript['perform-begin']
        complete = transcript['perform-finish' if host else 'complete-finish']
        require(previous_perform is None or previous_perform['time'] <= transcript['admit']['time'],
                f'Native row {name} admitted before its predecessor performed')
        require(previous_complete is None or previous_complete['time'] <= perform['time'],
                f'Native row {name} performed before its predecessor completed')
        require(transcript['perform-finish']['succeeded'] is True, f'Native perform failed for {name}')
        if not host:
            require(complete['succeeded'] is (name != 'repeatEquip'), f'Wrong native complete result for {name}')

        before, performed, completed = effects[name]
        admitted = transcript['admit']
        admission_effects = (before,)
        if not host and name == 'repeatEquip' and admitted['time'] <= previous_complete['time']:
            # The stock queue can admit the next row during the first equip's perform.
            admission_effects = (paid,) if admitted['time'] < previous_complete['time'] else (paid, held)
        require(admitted['effect'] in admission_effects, f'Wrong physical effect at native admission for {name}')
        # Host applies the effect before client perform. A Rejected receipt
        # is independent of the successful client callback that advances the queue.
        if host:
            if 'running' in transcript:
                require(transcript['running']['effect'] in (before, completed), f'Wrong in-flight effect for {name}')
            expected_effects = {'perform-begin': completed, 'perform-finish': completed}
        else:
            expected_effects = {'running': before, 'perform-begin': before, 'perform-finish': performed,
                                'complete-begin': performed, 'complete-finish': completed}
        for label, effect in expected_effects.items():
            if label in transcript:
                require(transcript[label]['effect'] == effect, f'Wrong physical effect for {name} at {label}')
        previous_perform, previous_complete = perform, complete

    require(local == delivered, 'Terminal inventory or exact primary grip changed after the independent tail transfer')
    if host:
        require(authority == delivered, 'Host did not retain the exact primary wrench and both independent transfers')
        terminal = dict(firstReceipt='completed', repeatReceipt='rejected', authorityMatched=True)
    else:
        terminal = dict(repeatComplete=False)
    return dict(effectsVerified=True, exactPrimary=True, repeatDeclined=True, tailDelivered=True, **terminal)


def verify(root, selection, catalog):
    issues, evidence, reason, outcome = [], {}, '', None
    host = selection['kind'] == 'mp'

    def one(text, event):
        values = receipts.records(text, PREFIX, event)
        require(len(values) == 1, 'Missing or duplicated repeated equip event ' + event)
        return values[0]

    try:
        client = (Path(root) / 'client1-launch.log').read_text(errors='replace')
        server = (Path(root) / 'server-launch.log').read_text(errors='replace') if host else client
        require('[QUEUE_TEST] FAIL vehicle-part-restoration' not in client + server
                and one(client, 'COMPLETE') == {'cases': [REPEATED_EQUIP]}, 'Incomplete repeated equip fixture')
        seed, observed = one(server, 'PREPARED'), one(client, 'EVIDENCE')
        local, authority = one(client, 'LOCAL'), one(server, 'AUTHORITY')
        evidence = dict(prepared=seed, observation=observed, authority=authority)
        evidence['result'] = check_capture(seed, observed, local, authority, selection['mode'] == 'toolkit', host)
        outcome = check_delivery(seed, observed, local, authority if host else None)
        reason = ('Host rejected the repeated equip' if host else 'Repeated native complete returned false')
        reason += ' with the exact wrench held and both independent transfers delivered'
    except (OSError, KeyError, TypeError, ValueError, AttributeError) as error:
        issues.append(str(error))
    row = dict(actor='client1', case=REPEATED_EQUIP, status='failed' if issues else 'passed',
               reason=', '.join(issues) or reason)
    if outcome is not None:
        row['outcome'] = outcome
    return dict(issues=issues, evidence=evidence, outcomes=[row])
