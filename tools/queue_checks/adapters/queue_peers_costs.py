"""Read-only measurements of B42.23 singleton transfer processing and encoding."""

import argparse
from collections import Counter
import json
from pathlib import Path

CASES = ('disjoint-returns', 'shared-capacity', 'contested-pickup')
ROLES = ('client1', 'client2')
DIRECTIONS = ('pickup', 'return')
LIMITS = [
    'Client timing covers native createItemTransaction. Host timing covers native processServer for decoded Request messages. These are elapsed wall intervals with the disposable probe attached.',
    'Arrival separation and in-flight overlap use one Host monotonic clock. The overlap window ends when the earlier request encodes its terminal reply. Client/server clocks are not subtracted.',
    'Counts and bytes cover successful ItemTransactionPacket.write calls and deltas of ByteBufferWriter.position only. Inventory replication, packet type framing, RakNet/UDP headers, retransmissions and unrelated traffic are outside this scope.',
    'The sample keeps the original full-pack book, transfer and rejection operations. Reader-tail and Keep differences remain part of the functional outcomes. These samples do not measure frame cost, transport latency, WAN behavior or aggregate bandwidth.',
]


def _int(value, minimum=0):
    return type(value) is int and value >= minimum


def _packet_rows(value, server, transaction, start):
    if type(value) is not list or len(value) > 2:
        return False
    states = []
    prior = start
    for packet in value:
        if (type(packet) is not dict or not _int(packet.get('atOffsetNs'), prior)
                or not _int(packet.get('payloadBytes'), 1) or packet['payloadBytes'] > 65535):
            return False
        prior = packet['atOffsetNs']
        states.append(packet.get('state'))
    if server:
        return states in (['Accept', 'Done'], ['Reject'])
    return states == (['Request'] if transaction else [])


def _samples(receipt, seed, role):
    if (type(receipt) is not dict or any(receipt.get(key) != seed[key] for key in ('case', 'token', 'index'))
            or type(receipt.get('index')) is not int or receipt.get('role') != role
            or receipt.get('sourceExact') is not True or receipt.get('overloaded') is not False):
        return None
    rows = receipt.get('attempts')
    if type(rows) is not list or not 1 <= len(rows) <= 12:
        return None
    actors = {row['role']: row for row in seed['actors']}
    previous = 0
    identities = set()
    for row in rows:
        actor = actors.get(row.get('actor')) if type(row) is dict else None
        if (actor is None or role != 'server' and row['actor'] != role
                or type(row.get('onlineId')) is not int or row['onlineId'] != actor['onlineId']
                or type(row.get('item')) is not int or row['item'] != actor['front']['id']
                or row.get('direction') not in DIRECTIONS or not _int(row.get('beginOffsetNs'), previous)
                or not _int(row.get('durationNs'), 1) or not _int(row.get('transaction'), -128)
                or row['transaction'] > 127 or role == 'server' and row['transaction'] == 0
                or row.get('completed') is not True or row.get('failed') is not False
                or not _packet_rows(row.get('encoded'), role == 'server', row['transaction'], row['beginOffsetNs'])):
            return None
        previous = row['beginOffsetNs']
        if row['transaction']:
            identity = (row['actor'], row['transaction'])
            if identity in identities:
                return None
            identities.add(identity)
    return rows


def _cost(rows):
    count = Counter()
    size = Counter()
    for row in rows:
        for packet in row['encoded']:
            count[packet['state']] += 1
            size[packet['state']] += packet['payloadBytes']
    return dict(admissions=[dict(actor=row['actor'], direction=row['direction'], durationNs=row['durationNs'],
                                 lastEncodedState=row['encoded'][-1]['state'] if row['encoded'] else None)
                            for row in rows],
                encodedMessages=dict(count), encodedPayloadBytes=dict(size),
                locallyUnsubmitted=sum(row['transaction'] == 0 for row in rows))


def _native_claims(clients):
    claims = {}
    for actor, client in clients.items():
        for row in client['records']:
            role, transaction = row.get('role'), row.get('transaction')
            if role not in DIRECTIONS or not _int(transaction, -128) or transaction == 0:
                continue
            stop = row.get('nativeStopEntry')
            reject = isinstance(stop, dict) and stop.get('rejected') is True
            done = (any(step.get('phase') in ('perform', 'complete') and step.get('succeeded') is True
                        for step in row.get('finishes', []))
                    and any(sample.get('done') is True and sample.get('rejected') is False
                            and sample.get('transaction') == transaction for sample in row.get('samples', [])))
            if reject == done or (actor, role, transaction) in claims:
                return None
            claims[actor, role, transaction] = 'Reject' if reject else 'Done'
    return claims


def _overlap(server, direction):
    first_by_role = {}
    for item in server:
        if item['direction'] == direction:
            first_by_role.setdefault(item['actor'], item)
    if set(first_by_role) != set(ROLES):
        return None
    first, second = sorted(first_by_role.values(), key=lambda row: row['beginOffsetNs'])
    entered = second['beginOffsetNs']
    accepted, terminal = first['encoded'][0], first['encoded'][-1]
    return dict(firstActor=first['actor'], secondActor=second['actor'],
                startSeparationNs=entered - first['beginOffsetNs'],
                overlapped=accepted['state'] == 'Accept' and accepted['atOffsetNs'] <= entered < terminal['atOffsetNs'])


def qualify(seed, clients, receipts):
    """Correlate the measured callbacks with already validated native outcomes."""
    snapshots = {role: _samples(receipts.get(role), seed, role) for role in ('server', *ROLES)}
    if any(value is None for value in snapshots.values()):
        return ['Malformed, missing, overflowed or foreign native cost sample'], None
    host = snapshots['server']
    outgoing = snapshots['client1'] + snapshots['client2']
    client_wire = {(row['actor'], row['direction'], row['transaction']) for row in outgoing if row['transaction']}
    server_wire = {(row['actor'], row['direction'], row['transaction']): row['encoded'][-1]['state'] for row in host}
    claims = _native_claims(clients)
    if claims is None or client_wire != server_wire.keys() or claims != server_wire:
        return ['Client serialization, authority admission and exact native outcome disagree'], None
    for row in outgoing:
        if row['transaction'] == 0 and not any(item.get('role') == row['direction'] and item.get('item') == row['item']
                                                for item in clients[row['actor']]['records']):
            return ['Unsubmitted native admission did not match a planned fixture operation'], None
    overlap = {direction: _overlap(host, direction) for direction in DIRECTIONS}
    required = {'contested-pickup': 'pickup', 'shared-capacity': 'return'}.get(seed['case'])
    errors = []
    if required and (overlap[required] is None or not overlap[required]['overlapped']):
        errors.append('Expected pair did not overlap while the first accepted request was in flight')
    topology = Counter((row['direction'], row['encoded'][-1]['state']) for row in host)
    local_operations = Counter((row['direction'], row['transaction'] != 0) for row in outgoing)
    return errors, dict(overlap=overlap, server=_cost(host), clients={role: _cost(snapshots[role]) for role in ROLES},
                        clientOperations=[dict(direction=direction, submitted=submitted, count=count)
                                          for (direction, submitted), count in sorted(local_operations.items())],
                        operationOutcomes=[dict(direction=direction, terminal=terminal, count=count)
                                           for (direction, terminal), count in sorted(topology.items())])


def paired(toolkit, native):
    from .. import report

    runs = {'toolkit': toolkit, 'native': native}
    costs = {}
    for mode, value in runs.items():
        selection = value['selection']
        evidence = value['functional']['evidence']['peerContentionCost']
        if (value.get('status') != 'passed' or selection.get('suite') != 'queue-transfer-peers'
                or selection.get('mode') != mode or selection['options'].get('peer_contention_cost') is not True
                or selection['resources'].get('exclusive') is not True or evidence.get('mode') != mode
                or evidence.get('qualified') is not True):
            raise ValueError(mode + ' requires a passed exclusive queue-transfer-peers cost report')
        costs[mode] = evidence['cases']
    compatibility = report.compare(toolkit, native)
    if not compatibility['compatible']:
        raise ValueError('Run inputs differ or a report is incomplete: ' + '; '.join(compatibility['reasons']))
    cases = toolkit['selection']['cases']
    if (not cases or set(cases) - set(CASES) or native['selection']['cases'] != cases
            or any(set(observed) != set(cases) for observed in costs.values())):
        raise ValueError('Selected and measured cases differ')
    results = {}
    for case in cases:
        control, candidate = costs['native'][case], costs['toolkit'][case]
        if (candidate['operationOutcomes'] != control['operationOutcomes']
                or candidate['clientOperations'] != control['clientOperations']):
            raise ValueError(case + ' did not retain the same native transfer work and terminal states')
        results[case] = dict(native=control, toolkit=candidate)
    return dict(cases=results, limits=LIMITS)


def main(argv=None):
    from ..report import read_json

    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('toolkit_report', type=Path)
    parser.add_argument('native_report', type=Path)
    args = parser.parse_args(argv)
    try:
        result = paired(read_json(args.toolkit_report), read_json(args.native_report))
    except (OSError, ValueError, KeyError, TypeError, AttributeError) as error:
        parser.exit(1, str(error) + '\n')
    print(json.dumps(result, indent=2))


if __name__ == '__main__':
    main()
