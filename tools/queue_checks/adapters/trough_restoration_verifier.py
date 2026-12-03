"""Root-vessel grip restoration and conserved native trough debit/credit."""
import math
import re

from .mod_tool_restoration_verifier import close

CASES = ('animal-trough', 'animal-trough-stop')
PRODUCER = 'ISWorldObjectContextMenu.createMenu/onAddFluidFromItem'


class _InvalidReceipt(ValueError):
    pass


def _require(condition, message):
    if not condition:
        raise _InvalidReceipt(message)


def _number(value):
    return type(value) in (int, float) and math.isfinite(value)


def _identity(ids, row):
    before = ids['baseline']; target = row['trough']; initial = before['trough']
    _require(row['case'] == ids['case'] and row['tool'] == ids['toolId']
             and row['type'] == 'Base.WaterBottle' and row['source'] == 'root'
             and row['worn'] is True and row['condition'] == before['condition']
             and row['water'] is True, 'Trough vessel identity, root source, water or worn bag differs')
    _require(target['at'] == ids['trough']['at'] and target['marker'] == ids['trough']['marker']
             and target['sprite'] == ids['trough']['sprite'] and close(target['capacity'], initial['capacity'])
             and target['water'] is True and target['food'] == 0 and target['animals'] == 0,
             'Exact trough identity, capacity, water or independent contents differ')


def _payment(ids, row, *, partial=False, running=False):
    before = ids['baseline']; units = ids['trough']['units']
    amount = row['amount']; target = row['trough']['amount']
    _require(_number(amount) and _number(target), 'Trough fluid endpoint amount is invalid')
    debit = before['amount'] - amount; credit = target - before['trough']['amount']
    # Object and item fluid packets arrive independently on Host. A running
    # snapshot is observational, while the actual stop and final authorities
    # must each expose both conserved native endpoints.
    if not running:
        _require(close(debit, credit), 'Native trough debit and credit are not conserved')
    if partial:
        _require(0 < debit < units, 'Canceled trough pour lost its partial native payment or completed')
    elif running:
        _require(0 <= debit < units and 0 <= credit < units,
                 'Observed trough body already completed or created fluid')
    else:
        _require(close(debit, units) and close(credit, units), 'Completed trough native debit or credit differs')


def seed_errors(ids):
    try:
        row = ids['baseline']; refs = [ids[k] for k in ('bagId', 'primaryId', 'secondaryId', 'tailId', 'toolId')]
        _require(ids['case'] in CASES and type(ids['host']) is bool and type(ids['actor']) is int
                 and all(type(i) is int and i > 0 for i in refs) and len(set(refs)) == len(refs),
                 'Initial trough case, actor or loadout identities differ')
        _require(ids['trough']['marker'] == ids['toolId'] and ids['trough']['sprite'] == 'location_farm_accesories_01_14'
                 and close(ids['trough']['units'], .5), 'Initial exact trough marker, sprite or native units differ')
        at = ids['trough']['at']
        _require(set(at) == {'x', 'y', 'z'} and all(type(v) is int for v in at.values()), 'Initial trough square is invalid')
        _identity(ids, row)
        _require(row['primary'] == ids['primaryId'] and row['secondary'] == ids['secondaryId']
                 and type(row['condition']) is int and row['condition'] > 0 and close(row['jobDelta'], 0)
                 and close(row['tailAmount'], 1) and close(row['amount'], 1)
                 and close(row['trough']['capacity'], 50) and close(row['trough']['amount'], 49.5),
                 'Initial trough grip, vessel, independent tail or destination amount differs')
        return []
    except _InvalidReceipt as error:
        return [str(error)]
    except (KeyError, TypeError, ValueError, AttributeError):
        return ['Invalid initial trough receipt schema']


def _physical(ids, row, *, running=False, before_stop=False, drink_started=False):
    before = ids['baseline']; stopped = ids['case'] == 'animal-trough-stop'
    _identity(ids, row)
    held = stopped or running or before_stop
    _require(row['primary'] == (ids['toolId'] if held else before['primary'])
             and row['secondary'] == before['secondary'], 'Trough physical hand grip differs')
    _payment(ids, row, running=running and not before_stop, partial=before_stop or stopped and not running)
    if drink_started:
        _require(_number(row['tailAmount']) and 0 < row['tailAmount'] <= before['tailAmount'],
                 'Following trough drink has invalid remaining water')
    else:
        _require(close(row['tailAmount'], before['tailAmount'] if running or before_stop or stopped else 0),
                 'Trough independent tail payment differs')
    if not running and not before_stop:
        _require(close(row['jobDelta'], 0), 'Trough terminal job progress was not cleared')


def result_errors(ids, row, *, authority):
    try:
        _require(row['authority'] is authority, 'Trough physical authority differs')
        _physical(ids, row)
        return []
    except _InvalidReceipt as error:
        return [str(error)]
    except (KeyError, TypeError, ValueError, AttributeError):
        return ['Invalid trough physical receipt schema']


def evidence_errors(row, ids, selection):
    try:
        stopped = ids['case'] == 'animal-trough-stop'; menu = row['menu']
        _require(row['producer'] == PRODUCER and row['bodyType'] == 'ISAddFluidFromItemAction'
                 and row['before'] == ids['baseline'], 'Real trough producer, native body or baseline differs')
        _require(row['bodyProgress'] is True and row['usedTarget'] is True and row['usedTool'] == ids['toolId']
                 and row['bodyItemId'] == ids['toolId'] and row['expectedBodyItemId'] == ids['toolId'],
                 'Native trough body did not progress with exact selected vessel/target')
        # Stock create() applies adjustMaxTime to the constructor's 42 units.
        # Moodles, hand pain and thermoregulation can increase the actual time.
        _require(_number(row['bodyDuration']) and row['bodyDuration'] >= 42 and type(row['nativeRef']) is str
                 and row['nativeRef'] not in ('', 'nil') and row['nativeMethodsUnchanged'] is True,
                 'Trough normal duration, allocation or native callbacks differ')
        _require(row['nativePlan'] == dict(start=1, ending=.5, units=.5), 'Native trough debit plan differs')
        _require(row['editor'] is selection.get('options', {}).get('queue_editor_enabled', True)
                 and type(row['editorTicks']) is int and row['editorTicks'] > 0,
                 'Trough editor setting or observed ticks differ')
        _require(menu['exact'] is True and menu['javaBuilder'] is True and menu['root'] is True
                 and menu['worldobjects'] is True and menu['inputId'] == ids['toolId']
                 and menu['target'] == ids['trough']['at'] and menu['marker'] == ids['trough']['marker']
                 and menu['source'].replace('\\', '/').endswith('/ActionQueueTroughRestoration.lua'),
                 'Real Java trough world-menu exact root vessel or target selection differs')
        _require(row['bodyHands'] == dict(primary=ids['toolId'], secondary=ids['secondaryId']),
                 'Trough native body exact hand grip differs')
        _physical(ids, row['running'], running=True)
        _require(bool(row.get('stoppedByPlayer')) is stopped and row['tailProgress'] is (not stopped)
                 and not row['diagnostics']['blocked'] and row['diagnostics']['transfers'] == [],
                 'Trough interruption, tail, unexpected vessel transfer or unsettled return differs')
        if stopped:
            _require(_number(row['stopDelta']) and 0 < row['stopDelta'] < .75 and not row.get('beforeTail'),
                     'Trough cancellation missed its partial boundary or started the tail')
            _physical(ids, row['beforeStop'], before_stop=True)
            # Host may pay a final animation update before processing stop.
            # Both independently observed terminal endpoints still conserve the
            # exact native partial debit and must never reach normal completion.
            for final in (row['after'], row['authority']):
                _require(final['amount'] <= row['beforeStop']['amount'] + .0001,
                         'Canceled trough pour refunded fluid or replayed preparation')
        else:
            _physical(ids, row['beforeTail'], drink_started=True)
        if ids['host']:
            record = row['troughReceipt']; terminal = 'canceled' if stopped else 'completed'
            _require(record['kind'] == 'ISAddFluidFromItemAction'
                     and type(record['transaction']) is int and -128 <= record['transaction'] <= 127 and record['transaction'] != 0
                     and type(record['token']) is str and re.fullmatch(r'[0-9a-f]{8}(?:-[0-9a-f]{4}){3}-[0-9a-f]{12}', record['token']),
                     'Trough Host receipt has no exact native transaction identity')
            _require(row['troughTerminal'] == terminal or stopped and row['troughTerminal'] is False,
                     'Trough local Host terminal classification differs')
            _require(row['troughReceipts'] == [dict(record, protocol=1, player=ids['actor'], state=state) for state in ('started', terminal)],
                     'Trough Host started/terminal receipts are missing, duplicated or mismatched')
        return []
    except _InvalidReceipt as error:
        return [str(error)]
    except (KeyError, TypeError, ValueError, AttributeError):
        return ['Invalid trough producer evidence schema']
