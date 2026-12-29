"""Native full-queue cancellation and one-shot reconstruction of its unspent remainder."""
import json
from pathlib import Path
import re
import shutil

from .. import fixture_java, placement, report
from .recovery_selection import validate as validate_recovery_selection
from .tv_controls import MODS, _close, _duration, _ids, _number

CASES = ('movement-cancel', 'clear-queue')
CONSUMPTION = 'untouched-consumption'
HANDCRAFT = 'untouched-handcraft'
HANDCRAFT_INVENTORY_MENU = 'handcraft_inventory_menu'
HANDCRAFT_INVENTORY_LOSS = 'handcraft_inventory_loss'
HANDCRAFT_LOSS_BOUNDARIES = ('before-rebind', 'before-allocation')
ITEM_CASES = (CONSUMPTION, HANDCRAFT)
PREFIX = '[QUEUE_RECOVERY] '
ORIGINAL = ['front', 'volume', 'tail']
PHYSICAL = ['front', 'approach', 'volume', 'tail']
STARTS = ['prefix', 'front', 'restoredFront', 'restoredVolume', 'restoredTail']


def _item_scenario(case, scope):
    return dict(scope=scope, mods=list(MODS), checks={
        'cancel-active': {case: dict(effectsVerified=True, tailCompleted=True)},
        'server-authority': {case: dict(effectsVerified=True, serverAuthorityVerified=True)},
    })


def _inventory_scenario(loss=None):
    observed = dict(effectsVerified=True, inventoryMenuObserved=True)
    if loss:
        observed['sheetLossBoundary'] = loss
    checks = {
        'lost-before-start' if loss else 'cancel-active': {
            HANDCRAFT: dict(observed, tailCompleted=True, craftRecoveryVerified=True)},
        'server-authority': {HANDCRAFT: dict(observed, serverAuthorityVerified=True)},
    }
    return dict(
        scope=('Restore the inventory SheetRope request after cancelling an active meal. '
               + (f'Remove only the selected Sheet at {loss} and finish the independent reader.' if loss else
                  'Use a fresh logical owner and the selected Sheet. Queue-off stops after original owner cleanup.')),
        mods=list(MODS), checks=checks, modes=['toolkit'] if loss else ['native', 'toolkit'],
        option_flags={HANDCRAFT_INVENTORY_MENU: True}, option_values={HANDCRAFT_INVENTORY_LOSS: loss})


def definitions():
    checks = {name: {case: {'effectsVerified': True, 'serverAuthorityVerified': True} for case in CASES}
              for name in ('success-queued', 'server-authority')}
    return {'queue-recovery': {'status': 'ready', 'clients': 1, 'default_mods': list(MODS),
        'scenario_actions': {
            CONSUMPTION: _item_scenario(CONSUMPTION, 'Clear during an active meal. Only untouched carried cereal, water and an independent reader may resume once. Native control stops without Restore.'),
            HANDCRAFT: dict(_item_scenario(HANDCRAFT, 'Clear during an active meal. Only the untouched root Sheet, SheetRope recipe and an independent reader may resume once. Native control stops without Restore.'),
                            option_flags={HANDCRAFT_INVENTORY_MENU: False}, option_values={HANDCRAFT_INVENTORY_LOSS: None}),
            'inventory-handcraft': _inventory_scenario(),
            **{'inventory-handcraft-' + loss: _inventory_scenario(loss) for loss in HANDCRAFT_LOSS_BOUNDARIES},
            'cancelled-remainder': {'mods': list(MODS), 'checks': checks,
            'scope': 'Two ordered full-selected-pack fresh macOS SP/menu-Host cases: public native StopAllActionQueueWalking and native ISTimedActionQueue.clear. Restore a progressed native skill reader plus untouched TV volume and independent reader once through the public Toolkit recovery API, after actual Java drain. Completed TV prefix never repeats. Queue-off controls retain cancellation with no recovery history. Exact inventory/pages/device identities, unchanged native durations and ordered native Host control receipts. Programmatic entrypoints; no physical-key, mouse or rendering claim.'}},
        'cases': [dict(id=case, producer='fixture', capability='effect', kinds=['sp', 'mp'],
                       modes=['native', 'toolkit'], languages=['EN']) for case in (*CASES, *ITEM_CASES)]}}


def validate(selection):
    selected = selection.get('cases')
    cases = selected if selected in ([CONSUMPTION], [HANDCRAFT]) else CASES
    validate_recovery_selection(selection, suite='queue-recovery', cases=cases, mods=MODS)
    options = selection.get('options', {})
    menu = options.get(HANDCRAFT_INVENTORY_MENU, False)
    if type(menu) is not bool or menu and (selected != [HANDCRAFT] or options.get('seed_run')):
        raise ValueError('Inventory menu craft observation requires an explicit fresh untouched-handcraft run')
    if HANDCRAFT_INVENTORY_LOSS in options and (not menu or selection['mode'] != 'toolkit'
            or options[HANDCRAFT_INVENTORY_LOSS] not in HANDCRAFT_LOSS_BOUNDARIES):
        raise ValueError('Inventory menu craft loss requires Toolkit and one exact preallocation boundary')


def _observe_drink(selection):
    return selection.get('kind') == 'mp' and selection.get('cases') == [CONSUMPTION]


def sources(project, selection):
    root = Path(project) / 'tests/native_queue'
    probe = [root / 'queue-recovery/java/DrinkProgress.java', Path(fixture_java.__file__)] if _observe_drink(selection) else []
    return [Path(__file__).with_name('tv_controls.py'), Path(__file__).with_name('recovery_selection.py'),
            Path(placement.__file__), *probe,
            *sorted((root / 'queue-recovery').rglob('*.lua')), *sorted((root / 'startup').rglob('*.lua')),
            root / 'health/shared/QueueHealthEvents.lua', root / 'support/QueueEnergyPlacement.lua']


def stage(project, output, game, jdk, selection, locations, runtime):
    validate(selection)
    root = Path(project) / 'tests/native_queue'
    for role in runtime['roles'].values():
        lua = Path(role['cache']) / 'mods/ActionQueueTest/42/media/lua'
        for side, name in [('client', 'ZZStartup.lua'), ('server', 'ZZStartupServer.lua')]:
            shutil.copy2(root / 'startup' / side / name, lua / side / name)
        shutil.copy2(root / 'health/shared/QueueHealthEvents.lua', lua / 'shared')
    runtime.setdefault('fixture', {}).update(server_ready='[STARTUP_TEST] SERVER_READY',
        failure_markers=['[QUEUE_TEST] FAIL queue-recovery'], sandbox={'Zombies': 6, 'MinutesPerPage': 2.0})
    if _observe_drink(selection):
        fixture_java.stage(root / 'queue-recovery/java/DrinkProgress.java', Path(output) / 'drink-progress', game, jdk,
                           runtime, name='QueueRecoveryDrinkProbe', package='org.pzsurvivortoolkit.recoveryfixture',
                           title='Disposable drink event observation')


def _raw(text, marker):
    values = [json.loads(m.group(1)) for m in re.finditer(re.escape(PREFIX + marker + ' ') + r'([^\n]+)', text)]
    if any(not isinstance(v, dict) for v in values):
        raise ValueError('Malformed recovery raw ' + marker)
    return values


def complete(selection, role, text):
    try:
        values = _raw(text, 'COMPLETE')
        return role == 'client1' and len(values) == 1 and values[0].get('cases') == selection['cases']
    except (ValueError, TypeError):
        return False


def _snapshot(value, spec, phase, baseline=None):
    if (not isinstance(value, dict) or value.get('case') != spec['case'] or value.get('tv') != spec['tv']
            or not _ids(value.get('rootIds')) or not _ids(value.get('carriedIds'))
            or not set(value['rootIds']) <= set(value['carriedIds'])):
        return False
    d = value.get('device', {})
    volume = .5 if phase == 'input' else .25 if phase == 'final' and spec['mode'] == 'toolkit' else .4
    if (set(d) != {'on', 'power', 'powerable', 'volume', 'channel', 'hasMedia'}
            or d['on'] is not True or d['powerable'] is not True or d['hasMedia'] is not False
            or type(d['channel']) is not int or d['channel'] != 90000
            or not _number(d['power']) or not 0 < d['power'] <= 1 or not _close(d['volume'], volume)):
        return False
    if set(value.get('books', {})) != {'front', 'tail'}:
        return False
    for name, book in value['books'].items():
        s = spec[name]
        pages = book.get('pages')
        if (book.get('id') != s['id'] or book.get('type') != s['type'] or book.get('root') is not True
                or type(book.get('count')) is not int or book['count'] != 1 or book.get('total') != s['pages']
                or type(pages) is not int or book.get('characterPages') != pages or s['id'] not in value['rootIds']):
            return False
        if phase == 'input' or name == 'tail' and phase == 'baseline':
            if pages != s['initial']: return False
        elif phase == 'baseline':
            if not s['initial'] < pages < s['pages']: return False
        elif spec['mode'] == 'toolkit':
            if pages != s['pages']: return False
        elif not baseline or pages != baseline['books'][name]['pages']:
            return False
    return True


def _steps(value, spec, tokens, enabled, restored=False):
    if (not isinstance(tokens, list) or len(tokens) != 3
            or any(type(token) is not int for token in tokens)):
        return False
    expected = []
    target = {key: spec['tv'][key] for key in ('x', 'y', 'z')}
    for name in PHYSICAL if enabled else ORIGINAL:
        group = 0 if name == 'front' else 2 if name == 'tail' else 1
        kind = ('ISQueueActionsAction' if name == 'approach' or restored and name in ('front', 'tail')
                else 'ISRadioAction' if name == 'volume' else 'ISReadABook')
        expected.append(dict(name=name, type=kind, token=tokens[group],
                             approach=dict(owned=True, helper='walkAdj', target=target) if name == 'approach' else False))
    if not isinstance(value, list) or len(value) != len(expected):
        return False
    for step in value:
        if (not isinstance(step, dict) or set(step) != {'name', 'type', 'token', 'approach'}
                or type(step['token']) is not int):
            return False
        proof = step['approach']
        if step['name'] == 'approach':
            if (not isinstance(proof, dict) or proof.get('owned') is not True
                    or not isinstance(proof.get('target'), dict)
                    or any(type(coordinate) is not int for coordinate in proof['target'].values())):
                return False
        elif proof is not False:
            return False
    return value == expected


def _projection_ui(value, tokens):
    if (not isinstance(value, dict) or not isinstance(tokens, list) or len(tokens) != 3
            or any(type(token) is not int for token in tokens)
            or any(value.get(key) is not True for key in
                   ('nativeUI', 'nativeSnapshot', 'stableReuse', 'actionsUnchanged', 'expansionRestored',
                    'hiddenCleared', 'reopened', 'visibilityRestored'))
            or type(value.get('queueCount')) is not int or value['queueCount'] != 4
            or type(value.get('groups')) is not int or value['groups'] != 3
            or type(value.get('operation')) is not int or value['operation'] != tokens[1]):
        return False
    collapsed = [(1, False, 1, 1, 1, 1), (2, True, 2, 3, 2, 3), (4, False, 4, 4, 4, 4)]
    expanded = collapsed[:2] + [(2, False, 2, 2, 2, 3), (3, False, 3, 3, 2, 3)] + collapsed[2:]
    for name, specs in (('collapsed', collapsed), ('expanded', expanded), ('reopenedView', collapsed)):
        sample = value.get(name)
        if (not isinstance(sample, dict) or sample.get('stableRows') is not True
                or type(sample.get('currentIndex')) is not int or sample['currentIndex'] != 1
                or not isinstance(sample.get('rows'), list) or len(sample['rows']) != len(specs)):
            return False
        for row, (index, header, first, last, group_first, group_last) in zip(sample['rows'], specs):
            expected = dict(actionIndex=index, header=header, first=first, last=last,
                            groupFirst=group_first, groupLast=group_last,
                            token=tokens[0 if index == 1 else 2 if index == 4 else 1])
            if (not isinstance(row, dict) or row != expected or type(row.get('header')) is not bool
                    or any(type(row.get(key)) is not int for key in expected if key != 'header')):
                return False
    return True


def check_case(row, case, selection, prepared, authority_baseline, verified, acks):
    errors = []
    spec = row.get('ids')
    try:
        if (not isinstance(spec, dict) or spec != prepared or spec['case'] != case or spec['mode'] != selection['mode']
                or set(spec['tv']) != {'x', 'y', 'z', 'index'} or any(type(v) is not int for v in spec['tv'].values())
                or spec['tv']['index'] < 0 or set(spec['origin']) != {'x', 'y', 'z'}
                or any(type(v) is not int for v in spec['origin'].values())
                or spec['tv']['x'] != spec['origin']['x'] - 1 or spec['tv']['y'] != spec['origin']['y'] or spec['tv']['z'] != spec['origin']['z']):
            raise ValueError()
        for name, kind, left in [('front', 'Base.BookCarpentry1', 3), ('tail', 'Base.BookCooking1', 2)]:
            s = spec[name]
            if (s['type'] != kind or any(type(s[k]) is not int for k in ('id', 'pages', 'initial'))
                    or s['initial'] != s['pages'] - left or s['initial'] < 0): raise ValueError()
        if spec['front']['id'] == spec['tail']['id']: raise ValueError()
    except (KeyError, ValueError, TypeError):
        return ['Missing exact authoritative recovery identities']
    try:
        placement.validate(row.get('clientPlacement'), spec['origin'], 'local')
        placement.validate(spec.get('placementProof'), spec['origin'], 'replica' if selection['kind'] == 'mp' else 'local')
    except ValueError as error:
        errors.append(str(error))
    enabled = selection['mode'] == 'toolkit'
    if (row.get('status') != 'passed' or row.get('queueIdle') is not True
            or not _number(row.get('settleMilliseconds')) or row['settleMilliseconds'] < 1000):
        errors.append('Missing native idle settling')
    for key, phase in [('input', 'input'), ('baseline', 'baseline'), ('authorityBaseline', 'baseline'), ('client', 'final'), ('server', 'final')]:
        if not _snapshot(row.get(key), spec, phase, row.get('authorityBaseline') if key == 'server' else row.get('baseline')):
            errors.append('Wrong exact recovery snapshot: ' + key)
    if row.get('authorityBaseline') != authority_baseline or row.get('server') != verified:
        errors.append('Independent raw authority readbacks differ')
    if not errors:
        for key in ('rootIds', 'carriedIds'):
            if any(row[name][key] != row['input'][key] for name in ('baseline', 'authorityBaseline', 'client', 'server')):
                errors.append('Exact item conservation differs')
    wishlist = row.get('wishlist', {})
    try:
        for name in ('empty', 'collapsed'):
            sample = wishlist[name]
            if (not _number(sample['elapsedMs']) or not 1500 <= sample['elapsedMs'] < 10000
                    or type(sample['draws']) is not int or sample['draws'] < 10
                    or any(type(sample[key]) is not int or sample[key] != 0
                           for key in ('carriedCalls', 'rowClears', 'selectorClears'))):
                raise ValueError()
        expanded = wishlist['expanded']
        if (expanded['amount'] != 7 or type(expanded['carried']) is not int or expanded['carried'] < 1
                or expanded['firstDrawFresh'] is not True
                or any(wishlist[key] is not True for key in ('reopened', 'removed', 'restored'))):
            raise ValueError()
    except (KeyError, ValueError, TypeError):
        errors.append('Wishlist native idle/expand/cleanup workload evidence differs')
    cancellation, recovery = row.get('cancellation', {}), row.get('recovery', {})
    entrypoint = 'IsoGameCharacter.StopAllActionQueueWalking' if case == 'movement-cancel' else 'ISTimedActionQueue.clear'
    if (cancellation.get('entrypoint') != entrypoint or cancellation.get('initialQueue') != (PHYSICAL if enabled else ORIGINAL)
            or cancellation.get('drained') is not True or cancellation.get('movementStopped') is not True
            or type(cancellation.get('nativeCount')) is not int or cancellation['nativeCount'] != 1
            or not _snapshot(cancellation.get('before'), spec, 'baseline')):
        errors.append('Native cancellation, saved progress or Java drain evidence differs')
    old = cancellation.get('oldTokens', [])
    if (len(old) != 3 or any(type(r.get('id')) is not int or r.get('cancelled') is not True for r in old)
            or len({r.get('id') for r in old}) != 3):
        errors.append('Original operation tokens were not distinctly cancelled')
    if not _steps(cancellation.get('steps'), spec, [r.get('id') for r in old], enabled):
        errors.append('Original physical actions or exact preparation operation differ')
    if enabled:
        if not _projection_ui(cancellation.get('projectionUI'), [r.get('id') for r in old]):
            errors.append('Original production queue projection UI evidence differs')
        if not _projection_ui(recovery.get('projectionUI'), recovery.get('tokens')):
            errors.append('Restored production queue projection UI evidence differs')
        workload = recovery.get('previewWorkload', {})
        if (not _number(workload.get('elapsedMs')) or not 1500 <= workload['elapsedMs'] < 10000
                or type(workload.get('previews')) is not int or workload['previews'] < 4
                or (type(workload.get('plans')) is not int or workload['plans'] != 0)
                or workload.get('nativeUI') is not True):
            errors.append('Idle recovery UI reconstructed actions or lacks native observations')
        tokens = recovery.get('tokens')
        if (type(recovery.get('id')) is not int or recovery['id'] < 1 or recovery.get('count') != 3
                or type(recovery.get('count')) is not int or type(recovery.get('skipped')) is not int or recovery['skipped'] != 0
                or recovery.get('available') is not True or recovery.get('restored') is not True or recovery.get('previewPure') is not True
                or recovery.get('duplicateRejected') is not True or recovery.get('historyAbsent') is not True
                or not isinstance(tokens, list) or not all(type(token) is int for token in tokens)):
            errors.append('Missing one-shot public recovery evidence')
        if (not isinstance(tokens, list) or len(tokens) != 3 or len(set(tokens)) != 3
                or set(tokens) & {r.get('id') for r in old} or row.get('restoredQueue') != PHYSICAL
                or not _steps(recovery.get('steps'), spec, tokens, True, restored=True)):
            errors.append('Recovery reused tokens or changed remainder order')
    elif (recovery.get('available') is not False or recovery.get('restored') is not False or recovery.get('historyAbsent') is not True
          or row.get('restoredQueue') != []):
        errors.append('Queue-off control recovered work or retained history')
    expected_starts = STARTS if enabled else STARTS[:2]
    if row.get('order') != expected_starts:
        errors.append('Completed prefix repeated or observed action order differs')
    commands = row.get('commands', [])
    expected_names = ['prefix', 'front', 'volume', 'tail'] + (STARTS[2:] if enabled else [])
    names = [r.get('name') for r in commands]
    if names[:4] != expected_names[:4] or sorted(names[4:]) != sorted(expected_names[4:]):
        errors.append('Missing, duplicate or foreign native action')
    native_acks = []
    prefix_token = commands[0].get('token') if commands else None
    if type(prefix_token) is not int or prefix_token in {r.get('id') for r in old}:
        errors.append('Paid prefix lacks its own original identity')
    if enabled and prefix_token in recovery.get('tokens', []):
        errors.append('Recovery reused the paid prefix token')
    for command in commands:
        name = command.get('name'); book = name in ('front', 'tail', 'restoredFront', 'restoredTail')
        cancelled = name in ORIGINAL
        did_start = name in expected_starts
        if (command.get('type') != ('ISReadABook' if book else 'ISRadioAction')
                or command.get('mode') != ('' if book else 'SetVolume')
                or command.get('producer') != ('native ISReadABook constructor' if book else 'recovery native ISRadioAction constructor' if name == 'restoredVolume' else 'native RWM callback')
                or command.get('cancelled') is not cancelled or command.get('started') is not did_start
                or command.get('progress') is not did_start or not _number(command.get('duration')) or command['duration'] <= 1
                or not book and command['duration'] != 30):
            errors.append('Native producer/start/cancellation differs: ' + str(name))
        if name in ORIGINAL and command.get('token') != (old[ORIGINAL.index(name)].get('id') if len(old) == 3 else None):
            errors.append('Original native action token differs')
        if did_start and not _duration(command): errors.append('Native allocation duration differs: ' + str(name))
        if book:
            s = spec['front' if name in ('front', 'restoredFront') else 'tail']
            initial = row.get('baseline', {}).get('books', {}).get('front', {}).get('pages') if name == 'restoredFront' else s['initial']
            if command.get('itemId') != s['id'] or command.get('initialPages') != initial:
                errors.append('Native read identity/checkpoint differs: ' + str(name))
        if enabled and name in STARTS[2:] and command.get('token') != recovery.get('tokens', [None]*3)[STARTS[2:].index(name)]:
            errors.append('Real restored native action has wrong fresh token')
        if selection['kind'] == 'mp' and not book and did_start:
            ack = command.get('ack', {})
            if (ack.get('kind') != 'ISRadioAction' or ack.get('state') != 'completed'
                    or type(ack.get('transaction')) is not int or not -128 <= ack['transaction'] <= 127 or ack['transaction'] == 0
                    or not re.fullmatch(r'[0-9a-fA-F]{8}(?:-[0-9a-fA-F]{4}){3}-[0-9a-fA-F]{12}', str(ack.get('token')))):
                errors.append('Missing completed native Host transaction: ' + str(name))
            else: native_acks.append((name, ack))
        elif command.get('ack') is not None:
            errors.append('Unstarted/native-book/SP action has unexpected receipt')
    expected_acks = [dict(case=case, name=name, **{k: ack[k] for k in ('kind', 'transaction', 'token')}, state=state)
                     for name, ack in native_acks for state in ('started', 'completed')]
    if acks != expected_acks or len({ack['token'] for _, ack in native_acks}) != len(native_acks):
        errors.append('Raw native Host receipts missing, duplicated, reused or reordered')
    return errors


CONSUMABLE_TYPES = dict(active='Base.Cereal', food='Base.Cereal', decoy='Base.Cereal',
                        drink='Base.WaterBottle', tail='Base.BookCooking1')
CONSUMABLE_ACTIONS = dict(active='ISEatFoodAction', food='ISEatFoodAction',
                          drink='ISDrinkFluidAction', tail='ISReadABook')
CRAFT_TYPES = dict(active='Base.Cereal', craft='Base.Sheet', decoy='Base.Sheet', tail='Base.BookCooking1')
CRAFT_ACTIONS = dict(active='ISEatFoodAction', craft='ISHandcraftAction', tail='ISReadABook')
PORTION = .25


def _item_snapshot(snapshot, identities, case, crafted=False, lost=False):
    fields = {'case', 'carried', 'hands', 'items'}
    if case == HANDCRAFT:
        fields.add('output')
    if (set(snapshot) != fields or snapshot['case'] != case or not _ids(snapshot['carried'])
            or set(snapshot['hands']) != {'primary', 'secondary'}
            or any(value is not False and (type(value) is not int or value not in snapshot['carried'])
                   for value in snapshot['hands'].values()) or set(snapshot['items']) != set(identities)):
        return False
    if crafted:
        output = snapshot['output']
        if (not isinstance(output, dict) or set(output) != {'id', 'type'} or type(output['id']) is not int
                or output['type'] != 'Base.SheetRope' or output['id'] not in snapshot['carried']):
            return False
    elif case == HANDCRAFT and snapshot['output'] is not False:
        return False
    for name, item in snapshot['items'].items():
        identity = identities[name]
        if (crafted or lost) and name == 'craft':
            if item is not False or identity['id'] in snapshot['carried']:
                return False
            continue
        if (type(item.get('id')) is not int or item['id'] != identity['id'] or item['type'] != identity['type']
                or item['id'] not in snapshot['carried'] or type(item['favorite']) is not bool):
            return False
        item_fields = {'id', 'type', 'favorite'}
        if name == 'drink':
            item_fields |= {'amount', 'capacity'}
            if (not _number(item['amount']) or not _number(item['capacity'])
                    or not 0 < item['amount'] <= item['capacity']):
                return False
        elif name == 'tail':
            item_fields |= {'pages', 'total', 'characterPages'}
            if (any(type(item[key]) is not int for key in ('pages', 'total', 'characterPages'))
                    or not 0 < item['pages'] <= item['total'] or item['characterPages'] != item['pages']):
                return False
        elif item['type'] == 'Base.Cereal':
            item_fields |= {'remaining', 'base'}
            if not _number(item['remaining']) or not _number(item['base']) or not item['base'] <= item['remaining'] < 0:
                return False
        if set(item) != item_fields:
            return False
    return True


def _exact(value, expected):
    return isinstance(value, dict) and value.keys() == expected.keys() and all(
        type(value[key]) is type(item) and value[key] == item for key, item in expected.items())


def check_inventory_menu(menu, sheet_id, decoy_id, enabled, loss):
    if not isinstance(menu, dict) or set(menu) != {'pending', 'cleanup', 'recoveryCrafts', 'rebound', 'freshCleanup', 'loss'}:
        return False
    pending = menu['pending']
    if not isinstance(pending, dict):
        return False
    expected = dict(method='ISInventoryPaneContextMenu.createMenu+ISContextMenu.onMouseUp', cleanUI=True,
                    builderLine=3830, completionLine=3946, recipe='Base.CraftSheetRope', sheetId=sheet_id,
                    nativeTime=250, exactOwner=True, waiting=True, rootSelection=True,
                    recovery='inventory-handcraft' if enabled else 'unsupported', independentTail=True)
    if any(pending.get(key) != value or type(pending[key]) is not type(value) for key, value in expected.items()):
        return False
    if (set(pending) != set(expected) | {'producer', 'actualSlot'} or pending['producer'] not in
            ('TorchRefillReturn.lua', 'ISInventoryPaneContextMenu.lua')
            or type(pending['actualSlot']) is not int or pending['actualSlot'] <= 0):
        return False
    rebind = enabled and loss != 'before-rebind'
    started = rebind and not loss
    if not _exact(menu['cleanup'], dict(oldOwnerInactive=True, oldOwnerSlotCleared=True,
                                       oldOwnerRetired=True, originalBodyUnallocated=True, stops=1)):
        return False
    if type(menu['recoveryCrafts']) is not int or menu['recoveryCrafts'] != int(rebind):
        return False
    if rebind:
        if (not _exact(menu['rebound'], dict(sheetId=sheet_id, distinctOwner=True, distinctOperation=True,
                         exactOwner=True, unallocated=True, independentTail=True, rootOnly=True, nativeTime=250))
                or not _exact(menu['freshCleanup'], dict(inactive=True, slotCleared=True, stops=1, started=started,
                            nativeLogicDistinct=started, cancelledBeforeAllocation=not started))):
            return False
    elif menu['rebound'] is not False or menu['freshCleanup'] is not False:
        return False
    if not loss:
        return menu['loss'] is False
    return _exact(menu['loss'], dict(case=HANDCRAFT, boundary=loss, sheetId=sheet_id, decoyId=decoy_id, exactRemoval=True))


def _drink_peak(debit, original, enabled):
    if (not isinstance(debit, dict) or set(debit) != {'actor', 'id', 'actions', 'events', 'portion', 'initial', 'peak', 'after'}
            or debit['actor'] != 'client1' or type(debit['id']) is not int or debit['id'] != original['id']
            or type(debit['actions']) is not int or debit['actions'] != int(enabled)
            or type(debit['events']) is not int or not all(_number(debit[k]) for k in ('initial', 'after', 'portion', 'peak'))
            or debit['initial'] != original['amount'] or debit['initial'] != .5 or original['capacity'] != 1
            or debit['portion'] != (PORTION if enabled else 0)):
        return None
    if not enabled:
        return 0 if debit['events'] == debit['peak'] == 0 and debit['after'] == original['amount'] else None
    peak = debit['peak']
    if (debit['events'] <= 0 or peak <= 0 or original['amount'] * PORTION * (peak - 1) > .01
            or abs(debit['after'] - original['amount'] * (1 - PORTION * peak)) >= .00001):
        return None
    # complete() requests 1.0, but cannot undo a larger native animation debit.
    return max(1, peak)


def check_item_recovery(row, case, selection, prepared, authority_baseline, verified, acks):
    errors = []
    enabled = selection['mode'] == 'toolkit'
    craft = case == HANDCRAFT
    inventory_menu = craft and selection.get('options', {}).get(HANDCRAFT_INVENTORY_MENU) is True
    loss = selection.get('options', {}).get(HANDCRAFT_INVENTORY_LOSS, False) if inventory_menu else False
    crafted = craft and enabled and not loss
    item_types, action_types = (CRAFT_TYPES, CRAFT_ACTIONS) if craft else (CONSUMABLE_TYPES, CONSUMABLE_ACTIONS)
    try:
        if (row['ids'] != prepared or prepared['case'] != case or prepared['mode'] != selection['mode']
                or set(prepared['items']) != set(item_types)
                or any(set(item) != {'id', 'type'} or type(item['id']) is not int or item['type'] != item_types[name]
                       for name, item in prepared['items'].items())
                or len({item['id'] for item in prepared['items'].values()}) != len(item_types)):
            return ['Missing exact authoritative item identities']
        placement.validate(row['clientPlacement'], prepared['origin'], 'local')
        placement.validate(prepared['placementProof'], prepared['origin'], 'replica' if selection['kind'] == 'mp' else 'local')
        initial, baseline, final = prepared['input'], row['baseline'], row['client']
        identities = prepared['items']
        if inventory_menu:
            if not check_inventory_menu(row.get('inventoryMenu'), identities['craft']['id'], identities['decoy']['id'], enabled, loss):
                errors.append('Missing exact menu selection, original/fresh owners or input-loss evidence')
        elif 'inventoryMenu' in row:
            errors.append('Inventory menu evidence belongs to the explicit observation variant')
        if (not all(_item_snapshot(snapshot, identities, case) for snapshot in (initial, baseline, authority_baseline))
                or not all(_item_snapshot(snapshot, identities, case, crafted, bool(loss)) for snapshot in (final, verified))):
            return ['Missing exact item snapshots']
        expected_carried = list(initial['carried'])
        if crafted:
            output_id = final['output']['id']
            if output_id in expected_carried:
                errors.append('Craft output reused an original inventory ID')
            expected_carried.remove(identities['craft']['id'])
            expected_carried.append(output_id)
            expected_carried.sort()
        if loss:
            expected_carried.remove(identities['craft']['id'])
        if (baseline != authority_baseline or final != verified or row['server'] != verified
                or baseline['carried'] != initial['carried'] or final['carried'] != expected_carried
                or baseline['hands'] != initial['hands'] or final['hands'] != initial['hands']
                or craft and any(value is not False for value in final['hands'].values())):
            errors.append('Client/authority snapshots, carried identities or hands differ')
        start, middle, end = (snapshot['items'] for snapshot in (initial, baseline, final))
        if (any(not _close(item['remaining'], item['base']) for item in start.values() if item['type'] == 'Base.Cereal')
                or not craft and not _close(start['drink']['amount'], .5 * start['drink']['capacity'])
                or start['tail']['pages'] != start['tail']['total'] - 1
                or any(middle[name] != start[name] for name in start if name != 'active')
                or middle['active']['base'] != start['active']['base']
                or middle['active']['favorite'] is not start['active']['favorite']):
            errors.append('Untouched inputs changed before Restore')
        expected = {name: dict(item) for name, item in middle.items()}
        progress = 1
        if _observe_drink(selection):
            progress = _drink_peak(row.get('drinkDebit'), middle['drink'], enabled)
            if progress is None:
                return errors + ['Missing or inconsistent exact server drink progress']
        elif 'drinkDebit' in row:
            errors.append('Unexpected server drink observation')
        if enabled:
            if crafted or loss:
                expected['craft'] = False
            elif not craft:
                expected['food']['remaining'] -= PORTION * middle['food']['base']
                expected['drink']['amount'] *= 1 - PORTION * progress
            expected['tail'].update(pages=middle['tail']['total'], characterPages=middle['tail']['total'])
        for name, physical in end.items():
            wanted = expected[name]
            same = physical is False if wanted is False else all(
                abs(physical[key] - value) < .00001 if key == 'amount'
                else _close(physical[key], value) if key == 'remaining' else physical[key] == value
                for key, value in wanted.items())
            if not same:
                errors.append('Wrong exact final effects for ' + name)
        cancellation = row['cancellation']
        if (row.get('status') != 'passed' or row.get('queueIdle') is not True or cancellation['drained'] is not True
                or cancellation['entrypoint'] != 'ISTimedActionQueue.clear'
                or not _number(cancellation['nativeProgress']) or not .2 <= cancellation['nativeProgress'] < .9):
            errors.append('Missing active native stop and settlement')
        recovery = row['recovery']
        expected_recovery = dict(available=enabled, restored=enabled, historyAbsent=True)
        if enabled:
            expected_recovery.update(duplicateRejected=True, skipped=1, count=len(action_types)-1)
        if set(recovery) != set(expected_recovery) or any(
                type(recovery[key]) is not type(value) or recovery[key] != value for key, value in expected_recovery.items()):
            errors.append('Public one-shot recovery result differs')
        names = ['active', 'tail'] if loss else list(action_types) if enabled else ['active']
        if len(row['order']) != len(names):
            errors.append('Wrong number of native action starts')
        else:
            for entry, name in zip(row['order'], names):
                if (set(entry) != {'name', 'id', 'type', 'portion', 'duration', 'progress'}
                        or entry['name'] != name or type(entry['id']) is not int or entry['id'] != identities[name]['id']
                        or entry['type'] != action_types[name] or entry['progress'] is not True
                        or not _number(entry['duration']) or entry['duration'] <= 1
                        or (entry['portion'] is not False if name in ('craft', 'tail') else entry['portion'] != PORTION)):
                    errors.append('Wrong native start for ' + name)
        if acks:
            errors.append('Unexpected radio acknowledgement in item recovery')
    except (KeyError, ValueError, TypeError, AttributeError) as error:
        errors.append('Malformed item recovery evidence: ' + str(error))
    return errors


def verify(root, selection, catalog):
    root = Path(root); issues, outcomes = [], []
    try:
        text = (root / 'client1-launch.log').read_text(errors='replace')
        authority = (root / 'server-launch.log').read_text(errors='replace') if selection['kind'] == 'mp' else text
        events = [r for r in report.events(text) if r.get('suite') == 'queue-recovery']
        setups = [r for r in events if r.get('event') == 'setup']; rows = [r for r in events if r.get('event') == 'case']
        completed = [r for r in events if r.get('event') == 'complete']
        cases = selection['cases']
        debits = _raw(authority, 'DRINK_DEBIT')
        if _observe_drink(selection):
            positions = [authority.find(PREFIX + marker + ' ') for marker in ('BASELINE', 'DRINK_DEBIT', 'VERIFIED')]
            if (len(rows) != 1 or len(debits) != 1 or not _exact(debits[0], rows[0].get('drinkDebit', {}))
                    or not 0 <= positions[0] < positions[1] < positions[2] or _raw(text, 'DRINK_DEBIT')):
                issues.append('Missing, duplicate or mismatched server drink receipt')
        elif debits:
            issues.append('Unexpected server drink receipt')
        inventory_menu = selection.get('options', {}).get(HANDCRAFT_INVENTORY_MENU) is True
        if inventory_menu:
            menu = rows[0].get('inventoryMenu') if len(rows) == 1 else None
            pending, cleaned = (_raw(text, marker) for marker in ('MENU_PENDING', 'MENU_OWNER_CLEANED'))
            if (not isinstance(menu, dict) or pending != [menu.get('pending')] or cleaned != [menu.get('cleanup')]
                    or not 0 <= text.find(PREFIX + 'MENU_PENDING ') < text.find(PREFIX + 'MENU_OWNER_CLEANED ')):
                issues.append('Missing or unordered separate menu selection and original-owner cleanup receipts')
            if isinstance(menu, dict):
                count = bool(menu.get('rebound'))
                fresh, settled = (_raw(text, marker) for marker in ('MENU_REBOUND', 'MENU_FRESH_CLEANED'))
                if fresh != ([menu['rebound']] if count else []) or settled != ([menu['freshCleanup']] if count else []):
                    issues.append('Missing or duplicated exact fresh owner receipts')
                expected = ([menu['loss']] if menu.get('loss') else [])
                if _raw(text, 'CLIENT_SHEET_LOST') != expected or _raw(authority, 'AUTHORITY_SHEET_LOST') != expected:
                    issues.append('Missing exact staged Sheet loss on the client and authority')
                if count:
                    order = ['MENU_OWNER_CLEANED', 'MENU_REBOUND']
                    if expected:
                        order.append('CLIENT_SHEET_LOST')
                    order += ['MENU_FRESH_CLEANED', 'COMPLETE']
                else:
                    order = ['MENU_OWNER_CLEANED', 'CLIENT_SHEET_LOST', 'COMPLETE'] if expected else []
                positions = [text.find(PREFIX + marker + ' ') for marker in order]
                if -1 in positions or positions != sorted(positions):
                    issues.append('Fresh owner and staged loss receipts out of order')
                if expected:
                    positions = [authority.find(PREFIX + marker + ' ') for marker in ('BASELINE', 'AUTHORITY_SHEET_LOST', 'VERIFIED')]
                    if not 0 <= positions[0] < positions[1] < positions[2]:
                        issues.append('Authority loss is outside the unspent baseline and final snapshots')
        if len(cases) == 1 and cases[0] in ITEM_CASES:
            markers = [authority.find(PREFIX + marker + ' ') for marker in ('PREPARED', 'BASELINE', 'VERIFIED')]
            if not 0 <= markers[0] < markers[1] < markers[2]:
                issues.append('Missing or unordered independent authority receipts')
        if (len(setups) != 1 or setups[0].get('cases') != cases or setups[0].get('nativeDurations') is not True
                or setups[0].get('queueEnabled') is not (selection['mode'] == 'toolkit')
                or len(completed) != 1 or completed[0].get('cases') != cases or completed[0].get('performed') != len(cases)
                or completed[0].get('failed') != 0 or completed[0].get('skipped') != 0):
            issues.append('Missing exact recovery setup/completion gate')
        prepared, baseline, verified = (_raw(authority, marker) for marker in ('PREPARED', 'BASELINE', 'VERIFIED'))
        acks = _raw(text, 'ACK')
        client_placements = _raw(text, 'CLIENT_PLACEMENT')
        if ([r.get('id') for r in rows] != cases
                or [r.get('case') for r in client_placements] != cases
                or any([r.get('case') for r in values] != cases for values in (prepared, baseline, verified))):
            issues.append('Case/authority evidence missing, duplicated or out of order')
        for i, case in enumerate(cases):
            row = rows[i] if i < len(rows) else {}
            arguments = (selection, prepared[i] if i < len(prepared) else None,
                         baseline[i] if i < len(baseline) else None, verified[i] if i < len(verified) else None,
                         [a for a in acks if a.get('case') == case])
            errors = (check_item_recovery if case in ITEM_CASES else check_case)(row, case, *arguments)
            local_receipt = client_placements[i] if i < len(client_placements) else {}
            if (set(local_receipt) != {'case', 'proof'} or local_receipt.get('proof') != row.get('clientPlacement')):
                errors.append('Independent raw owning-client placement differs')
            if row.get('actor') != 'client1' or row.get('kind') != selection['kind'] or row.get('mode') != selection['mode']:
                errors.append('Recovery actor/kind/mode differs')
            issues += [case + ': ' + error for error in errors]
            outcome = dict(effectsVerified=not errors, serverAuthorityVerified=not errors,
                           tailCompleted=not errors and selection['mode']=='toolkit')
            if inventory_menu:
                outcome.update(inventoryMenuObserved=not errors,
                               craftRecoveryVerified=not errors and selection['mode']=='toolkit',
                               craftRecoveryUnavailable=not errors and selection['mode']=='native')
                if not errors and menu['loss']:
                    outcome['sheetLossBoundary'] = menu['loss']['boundary']
            outcomes.append(dict(actor='client1', case=case, status='failed' if errors else 'passed', reason='; '.join(errors),
                                 outcome=outcome))
        if any(a.get('case') not in cases for a in acks): issues.append('Unknown-case native receipt')
        if not complete(selection, 'client1', text): issues.append('Missing unique recovery completion marker')
    except (OSError, ValueError, KeyError, TypeError, AttributeError, IndexError) as error:
        issues.append('Recovery verifier ' + type(error).__name__ + ': ' + str(error))
    return dict(issues=issues, outcomes=outcomes, evidence={'limits': [
        'Programmatic native movement-stop/full-clear entrypoints; no physical keyboard/mouse or rendering claim.',
        'Idle recovery preview observes natural UI callbacks without replacing action lifecycles; Wishlist uses public requests, native collapse/title-hover callbacks and first-post-draw freshness. Operation counts are not CPU/FPS timing or large-inventory native stress; no second-player revocation coverage is implied.',
        'Fresh one-client selected-pack macOS SP/menu Host, adjacent powered TV and root skill books in the original bank.',
        'Untouched item banks use root native singletons, exact clean-water and ordinary food doses or manual stock sheet-rope crafting, an active cancelled meal and a root book tail. Inventory menu variants check an exact untouched root Sheet, fresh context cleanup and separately staged input loss. Scope excludes cutlery, Neat batches, bag/floor preparation and partial replay.']})
