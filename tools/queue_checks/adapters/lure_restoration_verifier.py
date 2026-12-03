"""Real indefinite lure: native approach/payment versus stop before payment."""
import math
import re
from .mod_tool_restoration_verifier import close

CASES = ('animal-lure', 'animal-lure-stop')


class Invalid(ValueError):
    pass


def require(value, message):
    if not value:
        raise Invalid(message)


def number(value):
    return type(value) in (float, int) and math.isfinite(value)


def _animal(ids, row):
    animal = row['animal']
    require(animal['id'] == ids['targetId'] and animal['kind'] == 'cow'
            and all(number(animal[key]) for key in ('hunger', 'acceptance', 'distance'))
            and 0 <= animal['hunger'] <= 1 and 0 <= animal['acceptance'] <= 100 and animal['distance'] >= 0
            and type(animal['lured']) is bool and type(animal['luredCount']) is int and animal['luredCount'] >= 0,
            'Selected live cow identity, hunger or luring state differs')
    return animal


def _identity(ids, row):
    require(row['case'] == ids['case'] and row['worn'] is True and row['secondary'] == ids['secondaryId'],
            'Lure case, original secondary or worn backpack differs')
    _animal(ids, row)


def _held(ids, row):
    before = ids['baseline']
    require(row['tool'] == ids['toolId'] and row['type'] == 'Base.Carrots' and row['condition'] == before['condition']
            and close(row['food'], before['food']) and row['source'] == 'root' and row['owner'] is True
            and row['primary'] == ids['toolId'], 'Unpaid exact carrot, owner, root source or native hands differ')


def _physical(ids, row, *, authority=False, drink_started=False):
    _identity(ids, row)
    stop = ids['case'] == 'animal-lure-stop'
    if stop:
        _held(ids, row)
    else:
        require(all(row[key] is False for key in ('tool', 'type', 'condition', 'food', 'source', 'owner'))
                and row['primary'] == ids['primaryId'], 'Paid carrot survived or original primary was not restored')
    animal = row['animal']
    if authority or not ids['host']:
        require(animal['lured'] is False and animal['luredCount'] == 0, 'Native terminal left target registered for luring')
        if stop:
            require(animal['hunger'] >= ids['baseline']['animal']['hunger']-.001
                    and animal['acceptance'] < 95, 'Interrupted lure paid the cow or changed its acceptance')
        else:
            require(animal['hunger'] < ids['baseline']['animal']['hunger']-.01 and animal['acceptance'] >= 95,
                    'Natural lure did not pay selected cow hunger and acceptance')
    if drink_started:
        require(number(row['tailAmount']) and 0 < row['tailAmount'] <= 1, 'Independent queued drink has invalid progress')
    else:
        require(close(row['tailAmount'], 1 if stop else 0), 'Independent queued drink completion/cancellation differs')


def seed_errors(ids):
    try:
        before = ids['baseline']; refs = [ids[k] for k in ('bagId', 'primaryId', 'secondaryId', 'toolId', 'tailId')]
        require(ids['case'] in CASES and type(ids['host']) is bool and type(ids['actor']) is int
                and all(type(i) is int and i > 0 for i in refs) and len(set(refs)) == len(refs)
                and type(ids['targetId']) is int, 'Lure seed case, actor or exact identities differ')
        lane = ids['lane']
        require(lane['open'] is True and lane['length'] == 6 and lane['halfWidth'] == 1
                and type(lane['dx']) is int and type(lane['dy']) is int
                and abs(lane['dx'])+abs(lane['dy']) == 1, 'Cow seed has no open straight approach corridor')
        _identity(ids, before)
        require(before['tool'] == ids['toolId'] and before['type'] == 'Base.Carrots'
                and type(before['condition']) is int and before['condition'] > 0
                and number(before['food']) and before['food'] < 0 and before['source'] == 'root' and before['owner'] is True
                and before['primary'] == ids['primaryId'] and close(before['tailAmount'], 1),
                'Exact pocket carrot, previous hands or independent drink seed differs')
        a = before['animal']
        require(a['distance'] > 4 and close(a['hunger'], 1) and close(a['acceptance'], 90)
                and a['lured'] is False and a['luredCount'] == 0, 'Cow seed is not distant, hungry and naturally eligible')
        return []
    except Invalid as error:
        return [str(error)]
    except (KeyError, TypeError, ValueError, AttributeError, OverflowError):
        return ['Invalid initial lure receipt schema']


def result_errors(ids, row, *, authority):
    try:
        require(row['authority'] is authority, 'Lure physical authority differs')
        _physical(ids, row, authority=authority)
        return []
    except Invalid as error:
        return [str(error)]
    except (KeyError, TypeError, ValueError, AttributeError, OverflowError):
        return ['Invalid lure physical receipt schema']


def evidence_errors(row, ids, selection):
    try:
        stop = ids['case'] == 'animal-lure-stop'; menu = row['menu']; before = row['before']
        # AI movement and hunger continue between authoritative seed and menu.
        require({k:v for k,v in before.items() if k != 'animal'} ==
                {k:v for k,v in ids['baseline'].items() if k != 'animal'}, 'Lure exact inventory baseline differs')
        require(_animal(ids, before)['distance'] > 4 and row['producer'] == 'AnimalContextMenu.doMenu/onLure'
                and row['bodyType'] == 'ISLureAnimal', 'Actual distant animal menu or native body differs')
        require(menu['exact'] is True and menu['nativeWorldMenu'] is True
                and menu['entrypoint'] == 'AnimalContextMenu.doMenu/onLure'
                and menu['source'].replace('\\', '/').endswith('/ActionQueueLureRestoration.lua')
                and menu['inputId'] == ids['toolId'] and menu['targetId'] == ids['targetId'] and menu['root'] is True,
                'Actual world-menu exact target/carrot selection differs')
        require(row['bodyProgress'] is True and row['usedTarget'] is True and row['usedTool'] == ids['toolId']
                and row['bodyItemId'] == ids['toolId'] and row['expectedBodyItemId'] == ids['toolId']
                and row['bodyDuration'] == -1 and row['nativeMethodsUnchanged'] is True
                and type(row['nativeRef']) is str and row['nativeRef'] not in ('', 'nil')
                and type(row['observedTicks']) is int and row['observedTicks'] > 0,
                'Exact indefinite native lure, allocation or running observation differs')
        require(row['editor'] is selection.get('options', {}).get('queue_editor_enabled', True)
                and type(row['editorTicks']) is int and row['editorTicks'] > 0,
                'Lure editor setting or observed ticks differ')
        require(row['bodyHands'] == dict(primary=ids['toolId'], secondary=ids['secondaryId']), 'Lure native grip differs')
        _identity(ids, row['running']); _held(ids, row['running'])
        require(close(row['running']['tailAmount'], 1) and row['registeredTarget'] is True
                and number(row['closestDistance']) and row['closestDistance'] >= 0,
                'Native selected cow registration or pre-tail observation missing')
        require(bool(row.get('stoppedByPlayer')) is stop and row['tailProgress'] is (not stop)
                and not row['diagnostics']['blocked'], 'Lure cancellation, independent tail or return debt differs')
        if stop:
            pre = row['beforeStop']; _identity(ids, pre); _held(ids, pre)
            require(pre['animal']['lured'] is True and pre['animal']['distance'] > 4
                    and close(pre['tailAmount'], 1) and not row.get('beforeTail'), 'Player interruption was not before native payment')
        else:
            require(row['closestDistance'] < before['animal']['distance']-1,
                    'Selected cow did not naturally approach the player')
            _physical(ids, row['beforeTail'], drink_started=True)
        _physical(ids, row['after'])
        if ids['host']:
            record = row['lureReceipt']; terminal = 'canceled' if stop else 'completed'; outcome = False if stop else 'completed'
            require(record['kind'] == 'ISLureAnimal' and type(record['transaction']) is int
                    and -128 <= record['transaction'] <= 127 and record['transaction'] != 0
                    and type(record['token']) is str and re.fullmatch(r'[0-9a-f]{8}(?:-[0-9a-f]{4}){3}-[0-9a-f]{12}', record['token']),
                    'Lure Host receipt has no exact native transaction identity')
            require((row['lureTerminal'] == terminal or stop and row['lureTerminal'] is False)
                    and row['lureOutcome'] == outcome, 'Native lure Host terminal/outcome differs')
            require(row['lureReceipts'] == [dict(record, protocol=1, player=ids['actor'], state='started', lureOutcome=False),
                                            dict(record, protocol=1, player=ids['actor'], state=terminal, lureOutcome=outcome)],
                    'Lure exact Host started/terminal receipts differ')
        transfers = row['diagnostics']['transfers']
        require(type(transfers) is list and not transfers,
                'Pocket-carrot lure unexpectedly transferred inventory')
        return []
    except Invalid as error:
        return [str(error)]
    except (KeyError, TypeError, ValueError, AttributeError, OverflowError):
        return ['Invalid lure producer evidence schema']
