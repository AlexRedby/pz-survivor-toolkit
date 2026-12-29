"""Verify the unpaid standalone welding edit across a native replacement of the fitted hood."""
from math import isclose, isfinite
from pathlib import Path

from .. import placement, receipts
from .vehicle_part_restoration import PREFIX, REPAIR_IDENTITY, REPAIR_SOURCE

ITEM_TYPES = {
    'old': 'Base.EngineDoor1', 'replacement': 'Base.EngineDoor1',
    'materialA': 'Base.SheetMetal', 'materialB': 'Base.SheetMetal', 'torch': 'Base.BlowTorch',
    'wrench': 'Base.Wrench', 'bag': 'Base.Bag_Military', 'front': 'Base.BookCarpentry1',
    'between': 'Base.BookForaging1', 'gate': 'Base.BookCooking1', 'cross': 'Base.BookFarming1',
}
READER_REMAINDER = {'front': 2, 'between': 2, 'gate': 6, 'cross': 2}
ORIGINAL_ORDER = 'front,uninstall,between,install,gate,approach,repair,cross,donor'
MOVED_ORDER = 'front,uninstall,between,install,gate,approach,cross,repair,donor'
STALE_ORDER = 'gate,approach,repair,cross,donor'
PART_ACTIONS = 'shared/Vehicles/TimedActions/'
REPAIR_ACTION = PART_ACTIONS + 'ISFixVehiclePartAction.lua'
FIX_MENU = 'client/ISUI/ISInventoryPaneContextMenu.lua'
TOOLKIT = 'client/PZSurvivorToolkit/'
REPAIR_LINES = {'stock': (68, 46), 'cleanui': (69, 47)}
PREPARATION = {'ISPathFindAction', 'ISOpenVehicleDoor', 'ISCloseVehicleDoor'}
UNPAID_COUNTS = tuple(action + suffix for action in ('repair', 'donor') for suffix in ('Starts', 'Begins', 'Effects'))
CUT_FIELDS = ('case', 'gate', 'stale', 'cancellation', 'retained', 'pendingAtCut', 'cutSnapshot', *UNPAID_COUNTS)
SNAPSHOT_FIELDS = {'case', 'vehicleId', 'part', 'script', 'fitted', 'partCondition', 'items', 'readers'}
ITEM_FIELDS = {'id', 'type', 'condition', 'repairs', 'count', 'uses', 'copies', 'source'}


def source_file(root, relative):
    return root.replace('\\', '/').rstrip('/') + '/media/lua/' + relative


def check_sources(seed, row, repair_source, runtime, authority_cache):
    # Menu Host normally runs from the owner's cache. The execution record
    # identifies the cache actually used by the authority.
    game = runtime['game']
    client_cache = runtime['roles']['client1']['cache']
    mods = client_cache.rstrip('/\\') + '/mods/'
    toolkit = mods + 'PZSurvivorToolkit/42'
    repair = authority = game
    if repair_source == 'cleanui':
        repair = mods + 'CleanUI/42.23'
        authority = (authority_cache or client_cache).rstrip('/\\') + '/mods/CleanUI/42.23'
    action_file = source_file(repair, REPAIR_ACTION)
    authority_action = source_file(authority, REPAIR_ACTION)
    menu_file = source_file(repair, FIX_MENU)
    menu, producers = row['menu'], row['producers']
    if (any(path != action_file for path in (menu['constructor'], menu['completion']))
            or any(path != authority_action for path in (seed['repairConstructor'], seed['repairCompletion']))
            or (menu['constructorLine'], menu['completionLine']) != REPAIR_LINES[repair_source]
            or (seed['repairConstructorLine'], seed['repairCompletionLine']) != REPAIR_LINES[repair_source]
            or menu['build'] != menu_file or menu['source'] not in {
                source_file(game, 'client/Vehicles/ISUI/ISVehicleMechanics.lua'),
                source_file(toolkit, TOOLKIT + 'VehicleMechanics.lua'),
                source_file(toolkit, 'client/PZSurvivorWishlist/Vehicles.lua')
            }):
        raise ValueError('Mechanics producer or client/authority repair source differs')
    callbacks = {menu_file}
    lookup = False
    if repair_source == 'cleanui':
        callbacks.add(source_file(toolkit, TOOLKIT + 'ActionQueueInventoryRepair.lua'))
        lookup = source_file(repair, 'shared/CleanUI/CleanUI_FixingHelper.lua')
    if menu['callback'] not in callbacks or menu['lookup'] != lookup:
        raise ValueError('Wrong repair callback or recipe lookup provider')
    mechanics_callbacks = {source_file(game, 'client/Vehicles/ISUI/ISVehiclePartMenu.lua'),
                           source_file(toolkit, TOOLKIT + 'ActionQueueVehicleParts.lua')}
    for action, body in (('install', 'ISInstallVehiclePart.lua'), ('uninstall', 'ISUninstallVehiclePart.lua')):
        if producers[action] not in mechanics_callbacks or producers[action + 'Body'] != source_file(game, PART_ACTIONS + body):
            raise ValueError(f'Wrong source for native mechanics action {action}')
    if row['approach'] != dict(vehicleId=seed['vehicleId'], area='Engine', standalone=True,
                               constructor=source_file(game, 'client/Vehicles/TimedActions/ISPathFindAction.lua')):
        raise ValueError('Wrong approach to the hood or unexpected repair grouping')
    if (row['wrench']['equip'] != source_file(game, 'shared/TimedActions/ISEquipWeaponAction.lua')
            or row['reader']['source'] != source_file(game, 'shared/TimedActions/ISReadABook.lua')):
        raise ValueError('Wrong native wrench or reader closure')


def check_menu(seed, row, repair_source):
    ids, menu = seed['items'], row['menu']
    wrench = row['wrench']
    if wrench['id'] != ids['wrench'] or wrench['primary'] is not True or wrench['noQueuedEquip'] is not True:
        raise ValueError('Mechanics jobs did not reuse the prepared native wrench grip')
    if (row['repairSource'] != repair_source or seed['repairSource'] != repair_source
            or row['noP4'] is not True or row['automaticRestoration'] is not False):
        raise ValueError('Wrong stock or CleanUI repair stand')
    if (menu['enabled'] is not True or menu['item'] != ids['old'] or menu['vehicleId'] != seed['vehicleId']
            or menu['part'] != 'EngineDoor' or menu['recipe'] != 'Fix Hood Welding'
            or type(menu['requiredCount']) is not int or menu['requiredCount'] != 2
            or any(type(menu[key]) is not int or menu[key] < 0 for key in ('fixingNum', 'fixerNum', 'actionFixingNum', 'actionFixerNum'))
            or menu['fixingNum'] != menu['actionFixingNum'] or menu['fixerNum'] != menu['actionFixerNum']):
        raise ValueError('Repair submenu does not select the fitted original hood')
    material, donor = menu['material'], menu['donor']
    if ({material['id'], donor['id']} != {ids['materialA'], ids['materialB']}
            or material['type'] != ITEM_TYPES['materialA'] or donor['type'] != ITEM_TYPES['materialB']
            or type(material['uses']) is not int or material['uses'] != 1
            or menu['fuel'] != {'id': ids['torch'], 'type': ITEM_TYPES['torch'], 'uses': 2}
            or row['donorTransfer'] != dict(id=donor['id'], type='ISInventoryTransferAction', source='root', destination=ids['bag'])):
        raise ValueError('Exact selected sheet, same-type donor or torch requirement differs')
    reader = row['reader']
    if reader['id'] != ids['cross'] or reader['type'] != ITEM_TYPES['cross'] or reader['independent'] is not True:
        raise ValueError('Crossed action is not the independent native reader')


def check_edit(edit, target, before, after, reason):
    if (edit['target'] != target or edit['before'] != before or edit['after'] != after
            or edit['allowed'] is not (reason is False) or type(edit['reason']) is not type(reason) or edit['reason'] != reason
            or edit['unchanged'] is not (before == after) or edit['exactOrder'] is not True):
        raise ValueError(f'Unexpected repair move across {target} with queue {before}')


def check_edits(seed, row, cut, editor):
    reason = 'move_craft_inputs' if editor else 'unavailable'
    check_edit(row['donor'], 'donor', ORIGINAL_ORDER, ORIGINAL_ORDER, reason)
    if editor:
        check_edit(row['fitted'], 'cross', ORIGINAL_ORDER, MOVED_ORDER, False)
        check_edit(row['restore'], 'cross', MOVED_ORDER, ORIGINAL_ORDER, False)
    else:
        check_edit(row['fitted'], 'cross', ORIGINAL_ORDER, ORIGINAL_ORDER, reason)
        if 'restore' in row:
            raise ValueError('Disabled editor recorded a reverse move')
    check_edit(row['stale'], 'cross', STALE_ORDER, STALE_ORDER, reason)
    if (cut != {key: row[key] for key in CUT_FIELDS}
            or any(type(value[key]) is not int or value[key] != 0 for value in (row, cut) for key in UNPAID_COUNTS)
            or row['retained'] != 'gate,approach,cross' or any(row['progress'][key] is not True for key in ('front', 'cross'))
            or row['cancellation']['method'] != ('editor' if editor else 'fixture')
            or row['cancellation']['accepted'] is not True or row['cancellation']['reason'] is not False):
        raise ValueError('Missing pending repair boundary or unexpected execution')
    check_edit(cut['stale'], 'cross', STALE_ORDER, STALE_ORDER, reason)
    if (cut['cancellation']['accepted'] is not True or cut['cancellation']['reason'] is not False
            or row['cutSnapshot'] != row['swap']):
        raise ValueError('Cleanup changed the live gate or pending work')
    gate, baseline = cut['gate'], seed['baseline']['readers']['gate']
    ratio = baseline['pages'] / baseline['total']
    if (gate['id'] != baseline['id'] or gate['current'] is not True
            or any(type(gate[key]) not in (int, float) or not isfinite(gate[key]) for key in ('elapsed', 'delta'))
            or not 0 < gate['delta'] < 1 or not 0 <= gate['elapsed'] < .75
            or not isclose(gate['elapsed'], max(0, (gate['delta'] - ratio) / (1 - ratio)), abs_tol=1e-10)):
        raise ValueError('Stale edit was outside the running reader safety boundary')


def check_pending(pending, order):
    if pending.keys() != {'approach', 'repair', 'donor'}:
        raise ValueError('Missing queued approach, repair or donor')
    for action, state in pending.items():
        if (state.keys() != {'index', 'native'} or type(state['index']) is not int
                or state['index'] != order.index(action) + 1 or state['native'] is not False):
            raise ValueError(f'Native {action} was already admitted')


def check_queue(row, cut, host):
    submitted = row['submitted']
    if (type(submitted) is not list or any(type(action) is not str for action in submitted)
            or len(set(submitted)) != len(submitted)
            or [action for action in submitted if ':' not in action] != ORIGINAL_ORDER.split(',')):
        raise ValueError('Wrong full native submission order')
    preparations = {name + ':' + kind for name in ('install', 'uninstall') for kind in PREPARATION}
    if set(submitted) - set(ORIGINAL_ORDER.split(',')) - preparations:
        raise ValueError('Unrelated preparation in mechanics queue')
    uninstall = [i for i, action in enumerate(submitted) if action.split(':', 1)[0] == 'uninstall']
    install = [i for i, action in enumerate(submitted) if action.split(':', 1)[0] == 'install']
    if not (submitted.index('front') < min(uninstall) <= max(uninstall) < submitted.index('between')
            < min(install) <= max(install) < submitted.index('gate')):
        raise ValueError('Preparation escaped its mechanics callback')
    check_pending(row['pendingAtSubmit'], submitted)
    for value in (row, cut):
        check_pending(value['pendingAtCut'], STALE_ORDER.split(','))

    trace = row['swapTrace']
    allowed = set(submitted) - {'approach', 'repair', 'donor', 'cross'}
    boundaries = {'started', 'perform-begin', 'perform-finish', 'complete-begin', 'complete-finish', 'stop-begin', 'stop-finish'}
    if type(trace) is not list or any(event['action'] not in allowed or event['event'] not in boundaries
                                     or (event['event'].endswith('-finish') and type(event['succeeded']) is not bool)
                                     for event in trace):
        raise ValueError('Unexpected action or boundary in mechanics trace')
    native_events = ['started', 'perform-begin', 'perform-finish']
    if not host:
        native_events.extend(['complete-begin', 'complete-finish'])
    approach = row['approachTrace']
    if (type(approach) is not list or [entry['event'] for entry in approach] != native_events
            or any(entry['phase'] != 'tail' or entry['event'].endswith('-finish') and entry['succeeded'] is not True
                   for entry in approach)):
        raise ValueError('Retained native approach did not run exactly once after the cut')
    order = ['uninstall', 'between', 'install', 'gate']
    started = [event['action'] for event in trace if event['event'] == 'started' and event['action'] in order]
    if started != order:
        raise ValueError('Native mechanics or reader starts are missing, repeated or out of order')
    for action in ('uninstall', 'install'):
        events = [event for event in trace if event['action'] == action]
        if ([event['event'] for event in events] != native_events
                or any(event['succeeded'] is not True for event in events if event['event'].endswith('-finish'))):
            raise ValueError(f'Native {action} did not complete once')
    mechanics = row['mechanics']
    if type(mechanics) is not list or len(mechanics) != 2:
        raise ValueError('Missing ordered mechanic success events')
    # The next reader can start inside perform(), before complete() emits
    # OnMechanicActionDone. On Host the result can precede client perform().
    starts = [i for i, event in enumerate(trace, 1)
              if event['event'] == 'started' and event['action'] in ('uninstall', 'install')]
    starts.append(len(trace) + 1)
    for i, (action, reader) in enumerate((('uninstall', 'between'), ('install', 'gate'))):
        result = mechanics[i]
        index = result['traceIndex']
        if (result['success'] is not True or type(index) is not int or not starts[i] <= index < starts[i + 1]
                or result['current'] not in (action, reader)):
            raise ValueError('Mechanic success event outside the matching native action')


def check_snapshot(snapshot, ids):
    if (snapshot.keys() != SNAPSHOT_FIELDS or snapshot['items'].keys() != ids.keys()
            or snapshot['readers'].keys() != READER_REMAINDER.keys()
            or any(type(snapshot[key]) is not int for key in ('vehicleId', 'fitted', 'partCondition'))):
        raise ValueError('Incomplete vehicle or inventory snapshot')
    for key, item in snapshot['items'].items():
        if (item.keys() != ITEM_FIELDS or type(item['id']) is not int or item['id'] != ids[key]
                or item['type'] != ITEM_TYPES[key] or item['source'] not in ('vehicle', 'root')
                or any(type(item[field]) is not int or item[field] < 0 for field in ('condition', 'repairs', 'count', 'uses', 'copies'))
                or item['count'] < 1 or item['copies'] != 1):
            raise ValueError(f'Incomplete item identity or physical state: {key}')
    for key, reader in snapshot['readers'].items():
        if (reader.keys() != {'id', 'pages', 'total'} or any(type(value) is not int for value in reader.values())
                or reader['id'] != ids[key] or not 0 <= reader['pages'] <= reader['total'] or reader['total'] <= 0):
            raise ValueError(f'Incomplete reader identity or progress: {key}')


def check_swap(seed, row, cut, final, editor, repair_source, runtime, host, authority_cache=None):
    ids, baseline = seed['items'], seed['baseline']
    if (ids.keys() != ITEM_TYPES.keys() or any(type(item) is not int for item in ids.values())
            or len(set(ids.values())) != len(ids)):
        raise ValueError('Missing distinct fixture item identities')
    for snapshot in (baseline, row['baseline'], row['fittedSnapshot'], row['swap'], row['cutSnapshot'], cut['cutSnapshot'],
                     row['after'], row['authority'], final):
        check_snapshot(snapshot, ids)
    if (row['editor'] is not editor or row['case'] != REPAIR_IDENTITY or seed['case'] != REPAIR_IDENTITY
            or row['baseline'] != baseline
            or row['staleItem'] != ids['old'] or ids['old'] != baseline['fitted']
            or seed['chance'] != 100 or seed['script'] != 'Base.CarNormal' or type(seed['vehicleId']) is not int
            or baseline['script'] != seed['script'] or baseline['vehicleId'] != seed['vehicleId']
            or baseline['part'] != 'EngineDoor' or baseline['case'] != REPAIR_IDENTITY
            or baseline['partCondition'] != 45 or baseline['items']['old']['condition'] != 45
            or baseline['items']['replacement']['condition'] != 80 or baseline['items']['torch']['uses'] < 2
            or any(baseline['items'][key]['uses'] < 1 for key in ('materialA', 'materialB'))):
        raise ValueError('Repair target or baseline hood identity differs')
    for key, item in baseline['items'].items():
        if item['source'] != ('vehicle' if key == 'old' else 'root'):
            raise ValueError(f'Unexpected baseline item or ownership: {key}')
    for key, remainder in READER_REMAINDER.items():
        book = baseline['readers'][key]
        if book['pages'] != book['total'] - remainder:
            raise ValueError(f'Unexpected initial reader progress: {key}')
    check_sources(seed, row, repair_source, runtime, authority_cache)
    check_menu(seed, row, repair_source)

    fitted = row['fittedSnapshot']
    front, fitted_front = baseline['readers']['front'], fitted['readers']['front']
    fitted_readers = dict(baseline['readers'], front=dict(front, pages=fitted_front['pages']))
    if (fitted != dict(baseline, readers=fitted_readers)
            or not front['pages'] <= fitted_front['pages'] < front['total']):
        raise ValueError('Fitted move changed the original hood, inputs or pending readers')

    expected_items = dict(baseline['items'], old=dict(baseline['items']['old'], source='root'),
                          replacement=dict(baseline['items']['replacement'], source='vehicle'))
    expected = dict(baseline, fitted=ids['replacement'], partCondition=80, items=expected_items)
    for observation in (row['swap'], row['after'], row['authority'], final):
        if observation['items'] != expected_items:
            raise ValueError('Repair inputs changed or the replacement hood was modified')
    vacancy = dict(vehicleId=seed['vehicleId'], part='EngineDoor', old=ids['old'],
                   replacement=ids['replacement'], reader=ids['between'], installPending=True)
    if row['vacancy'] != vacancy or row['vacancy']['installPending'] is not True:
        raise ValueError('Empty hood slot or exact carried parts missing before installation')
    between = baseline['readers']['between']
    swap_readers = dict(baseline['readers'], front=dict(front, pages=front['total']),
                        between=dict(between, pages=between['total']))
    gate, swap_gate = swap_readers['gate'], row['swap']['readers']['gate']
    swap_readers['gate'] = dict(gate, pages=swap_gate['pages'])
    if row['swap'] != dict(expected, readers=swap_readers) or not gate['pages'] <= swap_gate['pages'] < gate['total']:
        raise ValueError('Native swap or retained reader boundary differs')
    finished_readers = {key: dict(book, pages=book['total']) for key, book in baseline['readers'].items()}
    if final != dict(expected, readers=finished_readers) or row['after'] != final or row['authority'] != final:
        raise ValueError('Authority differs on the exact swap or retained reading outcome')
    check_edits(seed, row, cut, editor)
    check_queue(row, cut, host)


def check_host(seed, row, swap, authority):
    ids = seed['items']
    identity = seed['hostIdentity']
    online = identity['onlineId']
    expected = dict(case=REPAIR_IDENTITY, actor='client1', onlineId=online, vehicleId=seed['vehicleId'],
                    part='EngineDoor', old=ids['old'], replacement=ids['replacement'])
    for observed in (identity, row['hostIdentity'], row['authorityIdentity'], swap['identity'], authority['identity']):
        if (observed != expected or any(type(observed[key]) is not int for key in ('onlineId', 'vehicleId', 'old', 'replacement'))
                or online < 0):
            raise ValueError('Host repair authority is bound to another actor or hood')
    snapshot = swap['snapshot']
    check_snapshot(snapshot, ids)
    if (swap['vacancyObserved'] is not True or swap['beforeVerify'] is not True
            or any(snapshot[key] != row['swap'][key] for key in SNAPSHOT_FIELDS - {'readers'})):
        raise ValueError('Host did not observe the same physical hood swap')


def read_stream(text, expected):
    if '[QUEUE_TEST] FAIL ' in text or PREFIX + 'FAILED ' in text:
        raise ValueError('Incomplete vehicle identity capture')
    events = {}
    for line in text.splitlines():
        _, marker, payload = line.partition(PREFIX)
        if not marker:
            continue
        event, separator, value = payload.partition(' ')
        if not separator or event not in expected or event in events:
            raise ValueError(f'Unexpected, misplaced or repeated repair event {event}')
        events[event] = receipts.decode_object(value)
    if tuple(events) != expected:
        raise ValueError('Missing or out-of-order repair events: ' + ', '.join(expected))
    return events


def verify(root, selection, catalog):
    issues, evidence = [], {}
    try:
        root = Path(root)
        client = (root / 'client1-launch.log').read_text(errors='replace')
        host = selection['kind'] == 'mp'
        if host:
            client_events = read_stream(client, ('CUT', 'EVIDENCE', 'COMPLETE'))
            server = (root / 'server-launch.log').read_text(errors='replace')
            authority = read_stream(server, ('LAYOUT', 'PREPARED', 'AUTHORITY_SWAP', 'AUTHORITY'))
            final = authority['AUTHORITY']['snapshot']
        else:
            client_events = read_stream(client, ('LAYOUT', 'PREPARED', 'CUT', 'AUTHORITY', 'EVIDENCE', 'COMPLETE'))
            authority = client_events
            final = authority['AUTHORITY']
        if client_events['COMPLETE'] != {'cases': [REPAIR_IDENTITY]}:
            raise ValueError('Incomplete vehicle identity capture')
        seed, row, cut = authority['PREPARED'], client_events['EVIDENCE'], client_events['CUT']
        if any(authority['LAYOUT'][key] != seed[key] for key in ('case', 'vehicleId', 'script', 'placement')):
            raise ValueError('Repair layout and prepared authority differ')
        placement.validate(seed['placementProof'], seed['placement'], 'replica' if host else 'local', centered=True)
        placement.validate(row['placement'], seed['placement'], 'local', centered=True)
        evidence = dict(prepared=seed, observation=row, cut=cut, authority=final)
        runtime = receipts.decode_object((root / 'runtime.json').read_text())
        authority_cache = None
        if host:
            execution = receipts.decode_object((root / 'execution.json').read_text())
            authority_cache = execution['processes']['server']['cache']
            if not isinstance(authority_cache, str) or not authority_cache:
                raise ValueError('Missing executed Host authority cache')
        check_swap(seed, row, cut, final, selection['mode'] == 'toolkit', selection['options'][REPAIR_SOURCE],
                   runtime, host, authority_cache)
        if host:
            evidence['authoritySwap'] = authority['AUTHORITY_SWAP']
            check_host(seed, row, authority['AUTHORITY_SWAP'], authority['AUTHORITY'])
    except (OSError, KeyError, TypeError, ValueError, AttributeError, IndexError) as error:
        issues.append(str(error))
    result = dict(actor='client1', case=REPAIR_IDENTITY, status='failed' if issues else 'passed', reason=', '.join(issues))
    if not issues:
        editor = selection['mode'] == 'toolkit'
        result['outcome'] = dict(effectsVerified=True, readerCompleted=True, approachCompleted=True,
                                 fittedMoveReversed=editor, donorMoveDenied=editor, staleMoveDenied=editor,
                                 unpaidRepairRemoved=True, replacementUntouched=True, inputsPreserved=True,
                                 authoritySwapVerified=host)
    return dict(issues=issues, evidence=evidence, outcomes=[result])
