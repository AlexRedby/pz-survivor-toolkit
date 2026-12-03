"""World-menu YES slaughter: exact live reference, native corpse, grip and tail."""
import math
import re
from .mod_tool_restoration_verifier import close

CASES = ('animal-slaughter', 'animal-slaughter-stop', 'animal-slaughter-unarmed')
ENTRY = 'AnimalContextMenu.doMenu/onKillAnimal/YES'


class Invalid(ValueError):
    pass


def require(value, message):
    if not value:
        raise Invalid(message)


def number(value):
    return type(value) in (float, int) and math.isfinite(value)


def unarmed(ids):
    return ids['case'] == 'animal-slaughter-unarmed'


def stopped(ids):
    return ids['case'] == 'animal-slaughter-stop'


def _animal(ids, row):
    a = row['animal']
    require(a['id'] == ids['targetId'] and a['online'] == ids['online']
            and a['kind'] == ids['kind'] and a['breed'] == ids['breed']
            and a['unarmed'] is unarmed(ids) and number(a['health']) and a['health'] >= 0
            and type(a['dead']) is bool and type(a['world']) is bool and type(a['registered']) is bool
            and (a['square'] is False or type(a['square']) is dict
                 and all(type(a['square'][key]) is int for key in ('x', 'y', 'z')))
            and type(row['livePresent']) is bool,
            'Original slaughter animal identity or native health state differs')
    return a


def _gear(ids, row):
    before = ids['baseline']
    require(row['case'] == ids['case'] and row['worn'] is True
            and row['rootItems'] == before['rootItems'] and row['bagItems'] == before['bagItems'],
            'Slaughter inventory identities, containers, condition or backpack differ')
    if unarmed(ids):
        require(all(row[key] is False for key in ('tool', 'type', 'condition', 'broken', 'killTag', 'twoHands', 'source')),
                'Native unarmed slaughter acquired a tool')
    else:
        require(row['tool'] == ids['toolId'] and row['type'] == ('Base.Crowbar' if stopped(ids) else 'Base.HuntingKnife')
                and row['condition'] == before['condition'] and row['broken'] is False
                and row['killTag'] is True and row['twoHands'] is stopped(ids) and row['source'] == 'root',
                'Exact usable pocket slaughter tool, native tag or grip differs')


def _hands(ids, row, *, running=False):
    held = (running or stopped(ids)) and not unarmed(ids)
    require(row['primary'] == (ids['toolId'] if held else ids['primaryId'])
            and row['secondary'] == (ids['toolId'] if held and stopped(ids) else ids['secondaryId']),
            'Native slaughter hand restoration or two-handed cancellation grip differs')


def _effect(ids, row, *, living=False, authority=False, corpse_required=True):
    a = _animal(ids, row)
    corpses = row['corpses']
    require(type(corpses) is list, 'Slaughter corpse observations are malformed')
    if living:
        require(a['health'] > 0 and close(a['health'], ids['baseline']['animal']['health'])
                and a['dead'] is False and a['registered'] is True and a['square'] == ids['animalSquare']
                and row['livePresent'] is True and not corpses,
                'Slaughter paid death before the claimed early cancellation or body observation')
        return
    require(a['health'] <= 0 and a['dead'] is True and row['livePresent'] is False
            and (not corpse_required or a['registered'] is False),
            'Original selected slaughter reference did not die')
    require(len(corpses) == 1 if corpse_required else len(corpses) <= 1,
            'Native slaughter has no unique replacement corpse')
    for body in corpses:
        require(type(body['id']) is int and body['id'] not in ids['originalCorpses']
                and type(body['online']) is int and body['animal'] is True
                and body['kind'] == ids['kind'] and body['breed'] == ids['breed'] and body['parts'] is True
                and all(type(body[key]) is int for key in ('x', 'y', 'z'))
                and body['z'] == ids['animalSquare']['z'],
                'Native slaughter replacement corpse identity, anatomy or position differs')
        # The death animation can carry the body across a tile. The native
        # character ID ties the resulting corpse to its original target.
        if authority or not ids['host']:
            require(body['online'] == ids['online'], 'Corpse does not identify the selected native animal')
        if body['online'] < 0 and not ids['host']:
            require(all(body[k] == ids['animalSquare'][k] for k in ('x', 'y')),
                    'Unidentified SP corpse is outside the original target square')


def _physical(ids, row, *, authority=False, drink_started=False):
    _gear(ids, row); _hands(ids, row)
    # Unarmed slaughter creates no gear obligation. In Host the following
    # drink can start before this client's otherwise valid living replica
    # receives the death update. Both final receipts must still show death.
    pending_unarmed_update = (drink_started and ids['host'] and unarmed(ids)
                              and row['animal']['dead'] is False)
    _effect(ids, row, living=stopped(ids) or pending_unarmed_update,
            authority=authority, corpse_required=not drink_started)
    if drink_started:
        require(number(row['tailAmount']) and 0 < row['tailAmount'] <= 1,
                'Independent queued slaughter drink has invalid progress')
    else:
        require(close(row['tailAmount'], 1 if stopped(ids) else 0),
                'Independent slaughter tail completion or cancellation differs')


def seed_errors(ids):
    try:
        before = ids['baseline']; armed = not unarmed(ids)
        refs = [ids[k] for k in ('bagId', 'primaryId', 'secondaryId', 'tailId')]
        if armed:
            refs.append(ids['toolId'])
        require(ids['case'] in CASES and type(ids['host']) is bool and type(ids['actor']) is int
                and all(type(i) is int and i > 0 for i in refs) and len(set(refs)) == len(refs)
                and type(ids['targetId']) is int and type(ids['online']) is int
                and (armed or ids['toolId'] is False)
                and (not ids['host'] or ids['online'] >= 0), 'Slaughter seed identities or actor differ')
        require((ids['kind'], ids['breed']) == (('hen', 'rhodeisland') if unarmed(ids) else ('cow', 'holstein'))
                and type(ids['originalCorpses']) is list
                and all(type(i) is int for i in ids['originalCorpses'])
                and all(type(ids['animalSquare'][key]) is int for key in ('x', 'y', 'z')),
                'Slaughter seed species, native capability or square differs')
        _gear(ids, before)
        _effect(ids, before, living=True)
        require(before['primary'] == ids['primaryId'] and before['secondary'] == ids['secondaryId']
                and close(before['tailAmount'], 1) and before['bagItems'] == [],
                'Slaughter previous hand pair or independent drink seed differs')
        require(type(before['rootItems']) is list and all(type(item['id']) is int and item['id'] > 0
                and type(item['type']) is str and type(item['condition']) is int and type(item['broken']) is bool
                for item in before['rootItems']), 'Slaughter initial item state schema differs')
        item_ids = [item['id'] for item in before['rootItems']]
        require(len(set(item_ids)) == len(item_ids) and set(refs) <= set(item_ids), 'Exact slaughter seed items absent or duplicated')
        if armed:
            require(type(before['condition']) is int and before['condition'] > 0, 'Slaughter pocket tool is broken')
        return []
    except Invalid as error:
        return [str(error)]
    except (KeyError, TypeError, ValueError, AttributeError, OverflowError):
        return ['Invalid initial slaughter receipt schema']


def result_errors(ids, row, *, authority):
    try:
        require(row['authority'] is authority, 'Slaughter physical authority differs')
        _physical(ids, row, authority=authority)
        return []
    except Invalid as error:
        return [str(error)]
    except (KeyError, TypeError, ValueError, AttributeError, OverflowError):
        return ['Invalid slaughter physical receipt schema']


def evidence_errors(row, ids, selection):
    try:
        stop = stopped(ids); menu = row['menu']
        before = row['before']; seed = ids['baseline']
        require({key: value for key, value in before.items() if key != 'animal'}
                == {key: value for key, value in seed.items() if key != 'animal'}
                and {key: value for key, value in before['animal'].items() if key != 'world'}
                == {key: value for key, value in seed['animal'].items() if key != 'world'}
                and row['producer'] == ENTRY and row['bodyType'] == 'ISKillAnimal',
                'Slaughter actual world menu, native body or baseline differs')
        _effect(ids, before, living=True)
        require(menu['exact'] is True and menu['nativeWorldMenu'] is True and menu['entrypoint'] == ENTRY
                and menu['source'].replace('\\', '/').endswith('/ISAnimalContextMenu.lua')
                and menu['confirmSource'].replace('\\', '/').endswith('/ActionQueueKillRestoration.lua')
                and menu['confirmation'] == 'YES' and menu['targetId'] == ids['targetId']
                and menu['inputId'] == ids['toolId'] and menu['root'] is (not unarmed(ids)),
                'Real slaughter world-menu target, exact tool or YES confirmation differs')
        require(row['bodyProgress'] is True and row['usedTarget'] is True and row['usedTool'] == ids['toolId']
                and row['bodyItemId'] is False and row['expectedBodyItemId'] is False
                and row['nativeDuration'] == 80 and number(row['bodyDuration']) and row['bodyDuration'] > 1
                and row['nativeMethodsUnchanged'] is True
                and type(row['nativeRef']) is str and row['nativeRef'] not in ('', 'nil'),
                'Exact native slaughter body, unchanged allocation or ordinary duration differs')
        require(row['editor'] is selection.get('options', {}).get('queue_editor_enabled', True)
                and type(row['editorTicks']) is int and row['editorTicks'] > 0, 'Slaughter editor state or observed ticks differ')
        _gear(ids, row['running']); _hands(ids, row['running'], running=True); _effect(ids, row['running'], living=True)
        require(row['bodyHands'] == {key: row['running'][key] for key in ('primary', 'secondary')}
                and close(row['running']['tailAmount'], 1), 'Slaughter observed native grip or untouched tail differs')
        require(bool(row.get('stoppedByPlayer')) is stop and row['tailProgress'] is (not stop)
                and not row['diagnostics']['blocked'] and row['diagnostics']['transfers'] == [],
                'Slaughter cancellation, independent tail, return debt or unexpected transfer differs')
        if stop:
            require(number(row['stopDelta']) and 0 < row['stopDelta'] < .1 and not row.get('beforeTail'),
                    'Slaughter stop missed the early pre-death boundary')
            _gear(ids, row['beforeStop']); _hands(ids, row['beforeStop'], running=True)
            _effect(ids, row['beforeStop'], living=True)
            require(close(row['beforeStop']['tailAmount'], 1), 'Slaughter tail progressed before cancellation')
        else:
            _physical(ids, row['beforeTail'], drink_started=True)
        _physical(ids, row['after'])
        if ids['host']:
            record = row['slaughterReceipt']; terminal = 'canceled' if stop else 'completed'
            require(record['kind'] == 'ISKillAnimal' and type(record['transaction']) is int
                    and -128 <= record['transaction'] <= 127 and record['transaction'] != 0
                    and type(record['token']) is str and re.fullmatch(r'[0-9a-f]{8}(?:-[0-9a-f]{4}){3}-[0-9a-f]{12}', record['token']),
                    'Slaughter Host receipt has no exact ordinary native transaction identity')
            require(row['slaughterTerminal'] == terminal or stop and row['slaughterTerminal'] is False,
                    'Slaughter local Host terminal differs')
            require(row['slaughterReceipts'] == [dict(record, protocol=1, player=ids['actor'], state='started'),
                                                 dict(record, protocol=1, player=ids['actor'], state=terminal)],
                    'Slaughter exact ordinary Host started/terminal receipts differ')
        return []
    except Invalid as error:
        return [str(error)]
    except (KeyError, TypeError, ValueError, AttributeError, OverflowError):
        return ['Invalid slaughter producer evidence schema']
