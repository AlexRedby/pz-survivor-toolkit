"""Check native fishing costs, exact origins, menu selection and original hand intentions."""
from math import floor, isfinite
from struct import pack, unpack

CASES = ('fishing-attach', 'fishing-food', 'fishing-remove', 'fishing-hook', 'fishing-line', 'fishing-cancel', 'fishing-force-reequip')
CALLBACKS = dict(zip(CASES, ('addLure', 'addLure', 'removeLure', 'changeHook', 'changeLine', 'changeLine', 'changeLine')))
BODY = dict(zip(CASES, ('AIAttachLureAction', 'AIAttachLureAction', 'AIRemoveLureAction',
                       'ISChangeFishingRodEquip', 'ISChangeFishingRodEquip', 'ISChangeFishingRodEquip', 'ISChangeFishingRodEquip')))
TYPES = {'fishing-attach': 'Base.MinnowLure', 'fishing-food': 'Base.DogfoodOpen',
         'fishing-remove': 'Base.MinnowLure', 'fishing-hook': 'Base.FishingHook', 'fishing-line': 'Base.FishingLine', 'fishing-cancel': 'Base.FishingLine', 'fishing-force-reequip': 'Base.FishingLine'}
CANCEL = ('fishing-cancel', 'fishing-force-reequip')


def rows(snapshot):
    items = snapshot['items']
    if type(items) is not list or any(type(r['id']) is not int or r['id'] <= 0 or r['count'] != 1 for r in items):
        raise ValueError('Invalid physical fishing identities or quantities')
    result = {r['id']: r for r in items}
    if len(result) != len(items):
        raise ValueError('Duplicate fishing identity')
    return result


def close(a, b):
    return type(a) in (int, float) and type(b) in (int, float) and isfinite(a) and isfinite(b) and abs(a-b) < .000001


def binary32(value):
    return unpack('!f', pack('!f', value))[0]


def line_uses(item):
    # Native setCurrentUsesFloat: float clamp/divide, Math.round, then float uses*useDelta.
    step, delta = item['useDelta'], item['delta']
    if (type(step) not in (int, float) or not isfinite(step) or step <= 0
            or type(item['uses']) is not int or item['uses'] <= 0
            or delta != binary32(item['uses'] * step)):
        raise ValueError('Inconsistent native line quantities')
    requested = max(0, min(1, binary32(delta - .125)))
    uses = floor(binary32(requested / step) + .5)
    if not 0 < uses < item['uses']:
        raise ValueError('Line change did not spend a native use')
    return uses, binary32(uses * step)


def seed_errors(ids):
    try:
        case = ids['case']; before = ids['baseline']; items = rows(before)
        keys = ['bagId', 'otherBagId', 'rodId', 'decoyId', 'tailId', 'primaryId', 'secondaryId']
        if case != 'fishing-remove': keys.append('inputId')
        values = [ids[k] for k in keys]
        if (case not in CASES or any(type(v) is not int or v <= 0 for v in values) or len(set(values)) != len(values)
                or before['case'] != case or before['bagId'] != ids['bagId'] or before['otherBagId'] != ids['otherBagId']
                or before['worn'] is not True or before['otherWorn'] is not True
                or before['primary'] != ids['primaryId'] or before['secondary'] != ids['secondaryId']
                or before['hook'] != 'Base.Paperclip' or before['line'] != 'Base.Twine' or before['lineCondition'] != .5
                or before['lure'] != ('Base.MinnowLure' if case == 'fishing-remove' else False)):
            return ['Fishing seed hand intentions, identities or rod metadata differ']
        expected = {'rodId': ('Base.FishingRod', 'bag'), 'decoyId': (TYPES[case], 'bag'),
                    'primaryId': ('Base.Book', 'root'), 'secondaryId': ('Base.Pencil', 'root'), 'tailId': ('Base.WaterBottle', 'root')}
        if case != 'fishing-remove': expected['inputId'] = (TYPES[case], 'other')
        if set(items) != {ids[k] for k in expected}:
            return ['Fishing seed contains foreign items of owned types']
        for key, (kind, container) in expected.items():
            item = items[ids[key]]
            if item['type'] != kind or item['container'] != container or item['favorite'] is not True:
                return ['Fishing selected input, separate origin or favorite intention differs']
        if not close(items[ids['tailId']]['amount'], 1): return ['Fishing independent tail seed differs']
        if case == 'fishing-line' or case in CANCEL:
            for ident in (ids['inputId'], ids['decoyId']):
                line = items[ident]
                if line['delta'] != 1 or line['uses'] != 10 or not close(line['useDelta'], .1):
                    return ['Fishing line is not a full native ten-use spool']
                line_uses(line)
        if case == 'fishing-food' and not close(items[ids['inputId']]['hunger'], -.2): return ['Food bait dose seed differs']
        return []
    except (KeyError, ValueError, TypeError):
        return ['Malformed fishing seed']


def cancellation_snapshot(ids, *, force):
    before = ids['baseline']
    expected = dict(before)
    expected['items'] = [dict(item, container='root') if item['id'] in (ids['rodId'], ids['inputId']) else dict(item)
                         for item in before['items']]
    if not force: expected.update(primary=ids['rodId'], secondary=ids['inputId'])
    return expected


def result_errors(ids, result, *, authority):
    try:
        case = ids['case']; before = ids['baseline']; initial = rows(before); after = rows(result)
        errors = []
        if (result.get('authority') is not authority or any(result[k] != before[k] for k in
                ('case', 'bagId', 'otherBagId', 'worn', 'otherWorn') + (() if case in CANCEL else ('primary', 'secondary')))):
            errors.append('Fishing exact original hands, bags or authority differ')
        if case in CANCEL:
            expected = cancellation_snapshot(ids, force=case == 'fishing-force-reequip')
            if {k: v for k, v in result.items() if k != 'authority'} != expected:
                errors.append('Canceled fishing must keep whole exact fetched items in root, unchanged rod and requested hands')
            return errors
        consumed = case in ('fishing-attach', 'fishing-hook')
        for ident, item in initial.items():
            expected = dict(item)
            if ident == ids['tailId']: expected['amount'] = 0
            if ident == ids.get('inputId'):
                if consumed:
                    if ident in after: errors.append('Native fishing consumed input survived or was refunded')
                    continue
                if case == 'fishing-line': expected['uses'], expected['delta'] = line_uses(item)
                if case == 'fishing-food':
                    current = after.get(ident, {})
                    if not close(current.get('hunger'), item['hunger'] + .05):
                        errors.append('Food bait portion was not debited exactly once')
                    expected['hunger'] = current.get('hunger')
            if after.get(ident) != expected:
                errors.append('Fishing exact item origin, quantity, favorite or unrelated item changed')
        added = [item for ident, item in after.items() if ident not in initial]
        if case == 'fishing-remove':
            if len(added) != 1 or added[0]['type'] != 'Base.MinnowLure' or added[0]['container'] != 'root':
                errors.append('Native removed artificial lure must be one fresh pocket output')
        elif added: errors.append('Fishing created unexpected items')
        expected_metadata = {k: before[k] for k in ('lure', 'hook', 'line', 'lineCondition')}
        if case in ('fishing-attach', 'fishing-food'): expected_metadata['lure'] = TYPES[case]
        if case == 'fishing-remove': expected_metadata['lure'] = False
        if case == 'fishing-hook': expected_metadata['hook'] = TYPES[case]
        if case == 'fishing-line': expected_metadata.update(line=TYPES[case], lineCondition=1)
        if any(result[k] != value for k, value in expected_metadata.items()):
            errors.append('Native fishing rod bait or tackle effect differs')
        return errors
    except (KeyError, ValueError, TypeError):
        return ['Malformed fishing result']


def evidence_errors(row, ids, selection):
    try:
        from .mod_tool_restoration_verifier import loan_transfer_errors, transfer_seen
        case = ids['case']; duration = row['bodyDuration']; errors = []
        if (row['case'] != case or row['before'] != ids['baseline'] or row['bodyType'] != BODY[case]
                or row['producer'] != 'ISInventoryPaneContextMenu.createMenu/' + CALLBACKS[case]
                or row['selectedRodId'] != ids['rodId'] or row['selectedInputId'] != ids.get('inputId', False)
                or row['bodyItemId'] != ids.get('inputId', ids['rodId'])
                or row['menuBoundOriginal'] is not True or row['menuExact'] is not True or not row['menuSource'].endswith('ISInventoryPaneContextMenu.lua')
                or row['bodyProgress'] is not True or row['tailProgress'] is not (case not in CANCEL)
                or row['fishingManagerReleased'] is not (case != 'fishing-cancel')
                or type(duration) not in (int, float) or not isfinite(duration) or duration <= 1
                or row['editor'] is not selection.get('options', {}).get('queue_editor_enabled', True)
                or type(row['editorTicks']) is not int or row['editorTicks'] <= 0
                or row['diagnostics']['blocked']):
            errors.append('Fishing actual native menu, body, editor, tail or manager lifecycle missing')
        if case in CANCEL:
            errors.extend(cancellation_errors(row, ids, selection))
            return errors
        loans = [ids['rodId']]
        if case in ('fishing-line', 'fishing-food'): loans.append(ids['inputId'])
        errors.extend(loan_transfer_errors(row, ids, loans))
        if case in ('fishing-attach', 'fishing-hook'):
            pickup = [r for r in row['diagnostics']['transfers'] if r['itemId'] == ids['inputId']]
            if len(pickup) != 1 or not transfer_seen(pickup[0]):
                errors.append('Consumed fishing input needs one exact native pickup and no return')
        return errors
    except (KeyError, ValueError, TypeError):
        return ['Malformed fishing evidence']


def cancellation_errors(row, ids, selection):
    from .mod_tool_restoration_verifier import NATIVE_TRANSFER_FIELDS, transfer_seen
    errors = []
    delta = row['cancelDelta']
    if (row['forceReequip'] is not (ids['case'] == 'fishing-force-reequip') or row['canceled'] is not True
            or row['cancelEntrypoint'] != 'ISBaseTimedAction.forceStop'
            or not row['cancelStopSource'].endswith('ISChangeFishingRodEquip.lua')
            or type(delta) not in (int, float) or not isfinite(delta) or not 0 < delta < .25
            or type(row['cancelNativeRef']) is not str or row['cancelNativeRef'] in ('', 'nil')
            or row['nativeStop'] is not True or row['nativeDrained'] is not True or row['nativeStopCleanup'] is not True
            or row['bodyCommitted'] is not False
            or row['cancelBefore'] != cancellation_snapshot(ids, force=False)):
        errors.append('Fishing cancellation lacks genuine progressed native stop before any paid outcome')
    transfers = row['diagnostics']['transfers']
    # The native producer picks up line before rod. Cancellation earns no return.
    if [r['itemId'] for r in transfers] != [ids['inputId'], ids['rodId']]:
        errors.append('Canceled fishing needs only the exact ordered line and rod pickups')
    for r in transfers:
        if (not NATIVE_TRANSFER_FIELDS.issubset(r) or not transfer_seen(r)
                or any(type(r.get(key)) is not str or not r[key] for key in ('source', 'destination'))
                or r['source'] == r['destination']):
            errors.append('Canceled fishing pickup lacks actual native exact-item movement')
    if len(transfers) == 2 and (transfers[0]['destination'] != transfers[1]['destination']
                                or transfers[0]['source'] == transfers[1]['source']):
        errors.append('Canceled fishing pickups lost separate origins and shared root destination')
    terminal = row['cancelReceipts']
    if selection.get('kind') == 'mp':
        started = row['cancelStarted']
        identity = ('protocol', 'player', 'transaction', 'kind', 'token')
        if (started['state'] != 'started' or started['protocol'] != 1 or started['kind'] != BODY[ids['case']]
                or type(started['player']) is not int or started['player'] < 0
                or type(started['transaction']) is not int or not -128 <= started['transaction'] <= 127 or started['transaction'] == 0
                or type(started['token']) is not str or len(started['token']) != 36
                or len(terminal) != 1 or terminal[0]['state'] != 'canceled'
                or any(terminal[0][key] != started[key] for key in identity)):
            errors.append('Fishing Host requires the same admitted native transaction to acknowledge cancellation')
    elif terminal or row.get('cancelStarted'):
        errors.append('SP fishing cancellation invented Host admission receipts')
    return errors
