"""Exact native hutch dirt/fluid debits and completion-only mop restoration."""
import math
import re
from .mod_tool_restoration_verifier import close, loan_transfer_errors, transfer_seen

CASES = ('animal-hutch', 'animal-hutch-stop', 'animal-hutch-water-short', 'animal-hutch-cleaner-short')


class Invalid(ValueError):
    pass


def require(value, message):
    if not value:
        raise Invalid(message)


def expects_tail(ids):
    return ids['case'] != 'animal-hutch-stop' and (ids['host'] or ids['case'] != 'animal-hutch-water-short')


def restored(ids):
    return ids['case'] in ('animal-hutch', 'animal-hutch-cleaner-short')


def _identity(ids, row):
    before = ids['baseline']
    require(row['case'] == ids['case'] and row['hutch'] == ids['hutch']
            and row['tool'] == ids['toolId'] and row['type'] == 'Base.Mop'
            and row['condition'] == before['condition'] and row['worn'] is True,
            'Hutch, exact mop, native condition or worn bag differs')
    for key, kind in (('water', 'Base.WaterBottle'), ('bleach', 'Base.Bleach')):
        supply = row[key]
        require(supply['id'] == ids[key+'Id'] and supply['type'] == kind and supply['root'] is True,
                'Exact native hutch supply identity or source differs')


def _debit(ids, row, *, running=False):
    case = ids['case']; before = ids['baseline']; dirt = row['dirt']
    require(type(dirt) in (float, int) and math.isfinite(dirt) and dirt == int(dirt) and 0 <= dirt <= 6,
            'Native hutch dirt is invalid')
    if case == 'animal-hutch-cleaner-short':
        require(dirt == 6 or dirt <= 4, 'Cleaner depletion failed to retain native first double-strength debit')
        ticks = 0 if dirt == 6 else 5-dirt
    else:
        require(dirt % 2 == 0, 'Native bleach cleaning strength differs')
        ticks = (6-dirt)//2
    if case == 'animal-hutch-water-short':
        require(ticks <= 1, 'Water-short hutch cleaned without water')
    require(close(row['water']['amount'], max(0, before['water']['amount']-.01*ticks))
            and close(row['bleach']['amount'], max(0, before['bleach']['amount']-.002*ticks)),
            'Native hutch exact water/bleach debit differs')
    if not running:
        expected = 6 if case == 'animal-hutch-stop' else 4 if case == 'animal-hutch-water-short' else 0
        require(dirt == expected, 'Native hutch terminal dirt differs')


def _physical(ids, row, *, running=False, drink_started=False):
    _identity(ids, row); _debit(ids, row, running=running)
    before = ids['baseline']; held = running or not restored(ids)
    require(row['primary'] == (ids['toolId'] if held else before['primary'])
            and row['secondary'] == before['secondary'] and row['source'] == ('root' if held else 'bag'),
            'Hutch mop source or original hand restoration differs')
    if drink_started:
        require(type(row['tailAmount']) in (int, float) and 0 < row['tailAmount'] <= 1,
                'Independent hutch tail progress has invalid fluid')
    else:
        require(close(row['tailAmount'], 1 if running or not expects_tail(ids) else 0),
                'Independent hutch tail payment differs')
    if not running:
        require(close(row['jobDelta'], 0), 'Hutch mop job progress was not cleared')


def seed_errors(ids):
    try:
        row = ids['baseline']; refs = [ids[k] for k in ('bagId', 'primaryId', 'secondaryId', 'toolId', 'tailId', 'waterId', 'bleachId')]
        require(ids['case'] in CASES and type(ids['host']) is bool and type(ids['actor']) is int
                and all(type(i) is int and i > 0 for i in refs) and len(set(refs)) == len(refs),
                'Hutch case, actor or exact seed identities differ')
        require(type(ids['hutch']['index']) is int and ids['hutch']['index'] >= 0,
                'Hutch seed has no exact native object index')
        _identity(ids, row)
        require(row['primary'] == ids['primaryId'] and row['secondary'] == ids['secondaryId'] and row['source'] == 'bag'
                and type(row['condition']) is int and row['condition'] > 0 and close(row['jobDelta'], 0)
                and close(row['dirt'], 6) and close(row['tailAmount'], 1), 'Hutch initial hands, dirt or native mop state differs')
        require(close(row['water']['amount'], .01 if ids['case'] == 'animal-hutch-water-short' else .1)
                and close(row['bleach']['amount'], .002 if ids['case'] == 'animal-hutch-cleaner-short' else .02),
                'Hutch exact water/cleaner seed differs')
        return []
    except Invalid as error:
        return [str(error)]
    except (KeyError, TypeError, ValueError, AttributeError, OverflowError):
        return ['Invalid initial hutch receipt schema']


def result_errors(ids, row, *, authority):
    try:
        require(row['authority'] is authority, 'Hutch physical authority differs')
        _physical(ids, row)
        return []
    except Invalid as error:
        return [str(error)]
    except (KeyError, TypeError, ValueError, AttributeError, OverflowError):
        return ['Invalid hutch physical receipt schema']


def evidence_errors(row, ids, selection):
    try:
        stop = ids['case'] == 'animal-hutch-stop'; menu = row['menu']
        require(row['producer'] == 'ISHutchUI.onCleanFloor' and row['bodyType'] == 'ISHutchCleanFloor'
                and row['before'] == ids['baseline'], 'Real hutch UI producer, native body or baseline differs')
        require(row['bodyProgress'] is True and row['usedTarget'] is True and row['usedTool'] == ids['toolId']
                and row['bodyItemId'] == ids['toolId'] and row['expectedBodyItemId'] == ids['toolId']
                and type(row['bodyDuration']) in (int, float) and math.isfinite(row['bodyDuration'])
                and row['bodyDuration'] >= 125 and type(row['nativeRef']) is str and row['nativeRef'] not in ('', 'nil')
                and row['nativeMethodsUnchanged'] is True, 'Exact hutch body, native allocation or ordinary duration differs')
        require(row['editor'] is selection.get('options', {}).get('queue_editor_enabled', True)
                and type(row['editorTicks']) is int and row['editorTicks'] > 0, 'Hutch editor state or observed progress differs')
        require(menu['exact'] is True and menu['nativeUI'] is True
                and menu['entrypoint'] == 'ISHutchUI.ShowWindow/roostParentPanel.birdPooCleanBtn'
                and menu['source'].replace('\\', '/').endswith('/ActionQueueHutchRestoration.lua')
                and (menu['inputId'], menu['waterId'], menu['bleachId']) == (ids['toolId'], ids['waterId'], ids['bleachId']),
                'Real hutch UI clean button or exact supply selection differs')
        require(row['bodyHands'] == dict(primary=ids['toolId'], secondary=ids['secondaryId']), 'Native hutch body hand grips differ')
        _physical(ids, row['running'], running=True)
        require(bool(row.get('stoppedByPlayer')) is stop and row['tailProgress'] is expects_tail(ids)
                and not row['diagnostics']['blocked'], 'Hutch cancellation, tail progress or unsettled return differs')
        if stop:
            require(0 < row['stopDelta'] < .1 and not row.get('beforeTail'), 'Hutch stop missed the pre-debit boundary')
            _physical(ids, row['beforeStop'], running=True)
            require(close(row['beforeStop']['dirt'], 6), 'Hutch cancellation already cleaned dirt')
        elif expects_tail(ids):
            _physical(ids, row['beforeTail'], drink_started=True)
        if ids['host']:
            record = row['hutchReceipt']; terminal = 'canceled' if stop else 'completed'
            outcome = False if stop else 'completed' if restored(ids) else 'unfinished'
            require(record['kind'] == 'ISHutchCleanFloor' and type(record['transaction']) is int
                    and -128 <= record['transaction'] <= 127 and record['transaction'] != 0
                    and type(record['token']) is str and re.fullmatch(r'[0-9a-f]{8}(?:-[0-9a-f]{4}){3}-[0-9a-f]{12}', record['token']),
                    'Hutch Host receipt has no exact native transaction identity')
            require(row['hutchTerminal'] == terminal or stop and row['hutchTerminal'] is False,
                    'Hutch local Host terminal classification differs')
            require(row['hutchOutcome'] == outcome, 'Hutch Host success/shortage classification differs')
            expected = [dict(record, protocol=1, player=ids['actor'], state='started', hutchOutcome=False),
                        dict(record, protocol=1, player=ids['actor'], state=terminal, hutchOutcome=outcome)]
            require(row['hutchReceipts'] == expected, 'Hutch Host exact started/terminal receipts differ')
        if restored(ids):
            return loan_transfer_errors(row, ids, [ids['toolId']])
        transfers = row['diagnostics']['transfers']
        require(len(transfers) == 1 and transfers[0]['itemId'] == ids['toolId'] and transfer_seen(transfers[0]),
                'Unfinished hutch did not retain pickup-only native transfer history')
        return []
    except Invalid as error:
        return [str(error)]
    except (KeyError, TypeError, ValueError, AttributeError, OverflowError):
        return ['Invalid hutch producer evidence schema']
