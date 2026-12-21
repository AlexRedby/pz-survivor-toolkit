"""Cross-check wring teardown against run-bound stages and both physical observers."""
import json

from ..case_stages import CaseStages, PREFIX


def _stages(runtime, selection, text):
    tracker = CaseStages(runtime, selection)
    if tracker.roles != ['client1']:
        raise ValueError('wring cleanup needs one client')
    checked = {}
    try:
        tracker.check({'client1': text}, checked, final=True)
    except RuntimeError as error:
        # A later gameplay/setup failure does not invalidate already closed cases.
        # Let the common report handle it, but never ignore a protocol violation.
        if checked.get('setup_failure', {}).get('kind') == 'fixture-case-stage-protocol':
            raise ValueError(str(error)) from error
    receipts = checked['case_stages']['receipts']['client1']
    offsets = []
    at = 0
    for line in text.splitlines(keepends=True):
        offsets.append(at)
        at += len(line)
    return tracker.token, [(offsets[r['line'] - 1], r) for r in receipts]


def _manifest(ids):
    keys = [spec['id'] for spec in ids['items'].values()]
    if ids['source']['bag'] is not False:
        keys.append(ids['source']['bag'])
    if 'capacityProfile' in ids:
        keys.extend(spec['id'] for spec in ids['capacityProfile']['items'])
    if not keys or any(type(value) is not int for value in keys) or len(set(keys)) != len(keys):
        raise ValueError('invalid or duplicate wring fixture identity')
    return set(keys)


def _same(actual, expected):
    # Python otherwise equates true with item ID 1 and false with sentinel 0.
    return json.dumps(actual, sort_keys=True, allow_nan=False) == json.dumps(expected, sort_keys=True, allow_nan=False)


def _closed(row, server, client, token, ordinal):
    ids = row['ids']
    clothes = {name: spec['id'] for name, spec in ids['items'].items()}
    before = ids['initialEquipment']
    receipt = dict(case=ids['case'], token=token, ordinal=ordinal, clothes=clothes,
                   source=ids['source'], before=before, after=before)
    expected = dict(receipt)
    if 'capacityProfile' in ids:
        expected['profile'] = row['capacityProfile']['cleanupServer']
    if (not _same(server, expected) or type(client['blocked']) is not bool
            or not _same(client, dict(receipt, blocked=client['blocked'], queueIdle=True))
            or not _same(row['cleanup'], dict(server=server, client=client))):
        raise ValueError('wring cleanup differs from its equipment, run or exact item manifest')
    return dict(ordinal=ordinal, token=token, blocked=client['blocked'])


def verify(root, selection, context):
    client, authority = context['client'], context['authority']
    token, stages = _stages(context['runtime'], selection, context['text'])
    if selection['kind'] == 'mp' and PREFIX in context['authority_text']:
        raise ValueError('wring client stages on the server')
    seen = set()
    for ordinal, ids in enumerate((v for _, name, v in authority if name == 'PREPARED'), 1):
        keys = _manifest(ids)
        if (ids.get('token') != token or ids.get('ordinal') != ordinal or type(ids['ordinal']) is not int
                or seen.intersection(keys)):
            raise ValueError('wring preparation from a different run, case or retired item')
        seen.update(keys)
        before = context['equipment'](ids['initialEquipment'])
        equipped = [*before['worn'], before['primary'], before['secondary']]
        if any(item and item['id'] in seen for item in equipped):
            raise ValueError('wring equipment still contains an active or retired fixture ID')

    closures = {}
    previous = -1
    for index, (closing, row) in enumerate(context['rows']):
        if row.get('status') != 'passed':
            break
        case = row['id']
        local = [(at, name, value) for at, name, value in client if value.get('case') == case]
        bounds = [(at, r) for at, r in stages if r['case'] == case]
        if len(bounds) != 4 or bounds[-1][1]['status'] != 'passed':
            raise ValueError('missing completed wring cleanup stage')
        setup, play, cleanup, passed = (at for at, _ in bounds)
        if not previous < setup < play < cleanup < passed < closing:
            raise ValueError('wring stages outside case boundaries')
        for at, marker, _ in local:
            if marker in ('CLIENT_PLACEMENT', 'PREPARED', 'WEAR_BASELINE'):
                allowed = setup < at < play
            elif marker in ('PROFILE_CLEANED', 'CLEANED', 'CLIENT_CLEANED'):
                allowed = cleanup < at < passed
            else:
                allowed = play < at < cleanup
            if not allowed:
                raise ValueError('wring receipt outside its stage: ' + marker)
        if not local or local[-1][1] != 'CLIENT_CLEANED':
            raise ValueError('client did not confirm wring cleanup')
        server, = [value for _, name, value in authority if name == 'CLEANED' and value.get('case') == case]
        closures[case] = _closed(row, server, local[-1][2], token, index + 1)
        previous = closing
    if any(at <= previous for at, receipt in stages if receipt['case'] not in closures):
        raise ValueError('later wring stage precedes a closed case')
    return closures
