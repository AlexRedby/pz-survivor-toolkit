"""Exact floor identities and two-hand restoration for real world-menu raking."""
from copy import deepcopy
import math
import re

from .mod_tool_restoration_verifier import close, loan_transfer_errors, transfer_seen

CASES = ('animal-rake', 'animal-rake-stop')
PRODUCER = 'ISWorldObjectContextMenu.createMenu/onRakeDung/ISBuildingObject.tryBuild'


class _InvalidReceipt(ValueError):
    pass


def _require(condition, message):
    # Receipt validation must remain active when Python runs with -O.
    if not condition:
        raise _InvalidReceipt(message)


def _items(row):
    values = row['items']
    _require(type(values) is list, 'Exact rake item observations are missing')
    result = {v['id']: v for v in values}
    _require(len(result) == len(values)
             and all(type(v['id']) is int and v['id'] > 0 for v in values),
             'Rake item identities are invalid or duplicated')
    return result


def _seed_map(ids):
    seeds = ids['rake']['seeds']
    _require(len(seeds) == 4 and len({s['id'] for s in seeds}) == 4,
             'Exact rake floor seed identities are missing or duplicated')
    _require([s['role'] for s in seeds] == ['pickup', 'pickup', 'inside-control', 'outside-control'],
             'Rake pickup and control seed roles differ')
    area = ids['rake']['area']; x, y, z = (area[k] for k in ('x', 'y', 'z'))
    expected = [('Base.Dung_Cow', x, y), ('Base.Dung_Chicken', x+2, y+2),
                ('Base.Stone2', x+1, y), ('Base.Dung_Cow', x-1, y)]
    _require(all((s['type'], s['x'], s['y'], s['z'], s['source']) == (kind, a, b, z, 'floor')
                 for s, (kind, a, b) in zip(seeds, expected)),
             'Rake seed types, floor locations or radius controls differ')
    return {s['id']: {k: v for k, v in s.items() if k != 'role'} for s in seeds}


def _dirty(ids, picked):
    area = ids['rake']['area']; x, y, z = (area[k] for k in ('x', 'y', 'z'))
    dirty = {(s['x'], s['y']) for s in ids['rake']['seeds']
             if s['type'].startswith('Base.Dung_') and (not picked or s['role'] != 'pickup')}
    return [dict(x=a, y=b, z=z, dung=(a, b) in dirty)
            for a in range(x-1, x+3) for b in range(y, y+3)]


def seed_errors(ids):
    try:
        row = ids['baseline']; refs = [ids[k] for k in ('bagId', 'primaryId', 'secondaryId', 'tailId', 'toolId')]
        seeds = _seed_map(ids)
        _require(ids['case'] in CASES and row['case'] == ids['case'], 'Initial rake case identity differs')
        _require(all(type(i) is int and i > 0 for i in refs) and len(set(refs)) == len(refs)
                 and not set(refs) & set(seeds) and ids['rake']['radius'] == 3 and type(ids['actor']) is int,
                 'Initial rake actor, loadout identities or radius differ')
        _require(row['worn'] is True and row['primary'] == ids['primaryId'] and row['secondary'] == ids['secondaryId']
                 and row['tool'] == ids['toolId'] and row['type'] == 'Base.Rake' and row['source'] == 'bag',
                 'Initial rake, original bag or hands differ')
        _require(type(row['condition']) is int and row['condition'] > 0 and close(row['jobDelta'], 0)
                 and close(row['tailAmount'], 1), 'Initial rake condition, progress or independent tail differs')
        _require(_items(row) == seeds and row['dirty'] == _dirty(ids, False),
                 'Initial exact dirty floor and control observations differ')
        return []
    except _InvalidReceipt as error:
        return [str(error)]
    except (KeyError, TypeError, ValueError, AttributeError):
        return ['Invalid initial rake receipt schema']


def _physical(ids, row, *, running=False, drink_started=False):
    before = ids['baseline']; stopped = ids['case'] == 'animal-rake-stop'
    expected = deepcopy(_seed_map(ids)); picked = not stopped and not running
    if picked:
        for seed in ids['rake']['seeds']:
            if seed['role'] == 'pickup':
                expected[seed['id']].update(source='root', x=False, y=False, z=False)
    held = stopped or running
    _require(row['case'] == ids['case'] and row['tool'] == ids['toolId'] and row['type'] == 'Base.Rake'
             and row['worn'] is True and row['condition'] == before['condition'],
             'Rake physical identity, worn bag or native condition differs')
    _require(row['primary'] == (ids['toolId'] if held else before['primary'])
             and row['secondary'] == (ids['toolId'] if held else before['secondary'])
             and row['source'] == ('root' if held else 'bag'),
             'Rake physical hand grips or original source differ')
    _require(_items(row) == expected and row['dirty'] == _dirty(ids, picked),
             'Native rake exact floor pickup or retained controls differ')
    remaining = row['tailAmount']
    if drink_started:
        # The client samples the first positive drink progress. SP can already
        # have debited water, while Host can still show the original amount.
        _require(type(remaining) in (float, int) and 0 < remaining <= before['tailAmount'],
                 'Rake following drink has invalid remaining water while in progress')
    else:
        _require(close(remaining, before['tailAmount'] if running or stopped else 0),
                 'Rake independent tail payment differs')
    if not running:
        _require(close(row['jobDelta'], 0), 'Rake terminal job progress was not cleared')


def result_errors(ids, row, *, authority):
    try:
        _require(row['authority'] is authority, 'Rake physical authority differs')
        _physical(ids, row)
        return []
    except _InvalidReceipt as error:
        return [str(error)]
    except (KeyError, TypeError, ValueError, AttributeError):
        return ['Invalid rake physical receipt schema']


def evidence_errors(row, ids, selection):
    try:
        stopped = ids['case'] == 'animal-rake-stop'; menu = row['menu']; cursor = row['cursor']
        _require(row['producer'] == PRODUCER and row['bodyType'] == 'ISPickupDung' and row['before'] == ids['baseline'],
                 'Real rake producer, native body or exact baseline differs')
        _require(row['bodyProgress'] is True and row['usedTarget'] is True and row['usedTool'] == ids['toolId']
                 and row['bodyItemId'] == ids['toolId'] and row['expectedBodyItemId'] == ids['toolId'],
                 'Native rake did not progress with its exact selected input and area')
        _require(type(row['bodyDuration']) in (int, float) and math.isfinite(row['bodyDuration']) and row['bodyDuration'] > 1
                 and type(row['nativeRef']) is str and row['nativeRef'] not in ('', 'nil')
                 and row['nativeMethodsUnchanged'] is True,
                 'Rake native allocation, normal duration or unchanged callbacks differ')
        _require(row['editor'] is selection.get('options', {}).get('queue_editor_enabled', True)
                 and type(row['editorTicks']) is int and row['editorTicks'] > 0,
                 'Rake editor setting or observed ticks differ')
        _require(menu['exact'] is True and menu['getUp'] is True and menu['inputId'] == ids['toolId']
                 and menu['source'].replace('\\', '/').endswith('/ISWorldObjectContextMenu.lua')
                 and menu['getUpSource'].replace('\\', '/').endswith('/ISContextMenu.lua'),
                 'Real rake world-menu selection or native get-up callback differs')
        _require(cursor['type'] == 'ISPickDungCursor' and cursor['inputId'] == ids['toolId'] and cursor['valid'] is True
                 and cursor['radius'] == ids['rake']['radius']
                 and {k: cursor[k] for k in ('x', 'y', 'z')} == ids['rake']['area']
                 and cursor['entrypoint'] == 'ISBuildingObject.tryBuild'
                 and ((cursor['dispatch'] == 'toolkit-skip-build' and cursor['source'].replace('\\', '/').endswith('/ActionQueueWorld.lua'))
                      or (cursor['dispatch'] == 'native' and cursor['source'] == cursor['delegateSource']))
                 and cursor['delegateSource'].replace('\\', '/').endswith('/ISBuildingObject.lua') and cursor['delegateGuard'] is True
                 and cursor['owner'] is True and cursor['skipBuildAction'] is True and cursor['cheat'] is False,
                 'Rake menu-created native cursor, owned Toolkit dispatch, radius or target differs')
        _require(row['bodyHands'] == dict(primary=ids['toolId'], secondary=ids['toolId']),
                 'Native rake body did not hold the exact tool in both hands')
        _physical(ids, row['running'], running=True)
        _require(bool(row.get('stoppedByPlayer')) is stopped and row['tailProgress'] is (not stopped)
                 and not row['diagnostics']['blocked'],
                 'Rake interruption attribution, tail progress or unsettled return differs')
        if stopped:
            _require(0 < row['stopDelta'] < .75 and not row.get('beforeTail'),
                     'Rake cancellation missed its early boundary or started the tail')
            _physical(ids, row['beforeStop'], running=True)
            transfers = row['diagnostics']['transfers']
            _require(len(transfers) == 1 and transfers[0]['itemId'] == ids['toolId'] and transfer_seen(transfers[0]),
                     'Canceled rake did not retain pickup-only native transfer history')
        else:
            _physical(ids, row['beforeTail'], drink_started=True)
        if ids['host']:
            record = row['rakeReceipt']; terminal = 'canceled' if stopped else 'completed'
            _require(record['kind'] == 'ISPickupDung'
                     and type(record['transaction']) is int and -128 <= record['transaction'] <= 127 and record['transaction'] != 0
                     and type(record['token']) is str and re.fullmatch(r'[0-9a-f]{8}(?:-[0-9a-f]{4}){3}-[0-9a-f]{12}', record['token']),
                     'Rake Host receipt has no exact native transaction identity')
            _require(row['rakeTerminal'] == terminal or stopped and row['rakeTerminal'] is False,
                     'Rake local Host terminal classification differs')
            _require(row['rakeReceipts'] == [dict(record, protocol=1, player=ids['actor'], state=state) for state in ('started', terminal)],
                     'Rake Host started and terminal receipts are missing, duplicated or mismatched')
        return [] if stopped else loan_transfer_errors(row, ids, [ids['toolId']])
    except _InvalidReceipt as error:
        return [str(error)]
    except (KeyError, TypeError, ValueError, AttributeError):
        return ['Invalid rake producer evidence schema']
