"""Manual native firearm stops retain paid pickups and never replay native effects."""
from copy import deepcopy

CASES = tuple(f'firearm-insert-stop-{boundary}{suffix}'
              for boundary in ('prep', 'body', 'rack') for suffix in ('', '-force'))


def stage(case):
    return case.removeprefix('firearm-insert-stop-').removesuffix('-force')


def snapshot(ids, *, primary, secondary):
    expected = deepcopy(ids['baseline'])
    expected.update(primary=primary, secondary=secondary)
    expected['items'] = [item for item in expected['items']
                         if stage(ids['case']) != 'rack' or item['id'] != ids['magazineId']]
    for item in expected['items']:
        if item['id'] in (ids['gunId'], ids['magazineId']): item['container'] = 'root'
        if item['id'] == ids['gunId'] and stage(ids['case']) == 'rack':
            item['ammunition'].update(count=3, containsClip=True)
    return expected


def result_errors(ids, result, *, authority):
    try:
        restore = stage(ids['case']) == 'prep' or ids['case'].endswith('-force')
        primary = ids['primaryId'] if restore else ids['gunId']
        secondary = ids['secondaryId'] if restore else result['secondary']
        if not restore and secondary is not False and secondary != ids['secondaryId']:
            return ['Canceled firearm has a foreign native secondary hand']
        expected = snapshot(ids, primary=primary, secondary=secondary)
        expected['authority'] = authority
        if result != expected:
            return ['Canceled firearm exact paid pickups, spent magazine, native rounds, pocket retention or requested hands differ']
        return []
    except (KeyError, TypeError, ValueError):
        return ['Malformed stopped firearm result']


def evidence_errors(row, ids, selection):
    from .firearm_restoration_verifier import native_errors
    from .mod_tool_restoration_verifier import NATIVE_TRANSFER_FIELDS, transfer_seen
    try:
        boundary = stage(ids['case']); prep = boundary == 'prep'; rack = boundary == 'rack'
        kind = 'ISEquipWeaponAction' if prep else 'ISRackFirearm' if rack else 'ISInsertMagazine'
        if (row['case'] != ids['case'] or row['before'] != ids['baseline']
                or row['producer'] != 'ISInventoryPaneContextMenu.createMenu/onInsertMagazine'
                or row['bodyType'] != 'ISInsertMagazine' or row['expectedBodyItemId'] != ids['gunId']
                or row['selectedGunId'] != ids['gunId'] or row['selectedMagazineId'] != ids['magazineId']
                or row['menuExact'] is not True or row['noP4'] is not True or row['jamMultiplier'] != 0
                or not row['menuSource'].endswith('ActionQueueFirearmRestoration.lua')
                or not row['bodySource'].endswith('ISInsertMagazine.lua')
                or row['forceReequip'] is not ids['case'].endswith('-force')
                or row['canceled'] is not True or row['cancelStage'] != boundary or row['cancelType'] != kind
                or row['cancelEntrypoint'] != 'ISBaseTimedAction.forceStop'
                or not row['cancelStopSource'].endswith(kind + '.lua')
                or type(row['cancelNativeRef']) is not str or row['cancelNativeRef'] in ('', 'nil')
                or any(row[key] is not True for key in ('nativeStop', 'nativeDrained', 'nativeStopCleanup'))
                or row['stopCommitted'] is not False or row['tailProgress'] is not False
                or row['editor'] is not selection.get('options', {}).get('queue_editor_enabled', True)
                or type(row['editorTicks']) is not int or row['editorTicks'] <= 0 or row['diagnostics']['blocked']):
            return ['Actual native firearm stop boundary, exact producer, force setting, drain or independent tail differs']
        errors = []
        stopped = row['cancelBefore']
        if stopped['secondary'] is not False and stopped['secondary'] != ids['secondaryId']:
            errors.append('Stopped firearm native secondary grip is foreign')
        expected = snapshot(ids, primary=ids['primaryId'] if prep else ids['gunId'],
                            secondary=ids['secondaryId'] if prep else stopped['secondary'])
        if stopped != expected:
            errors.append('Native firearm stopped after payment or before exact pickups/grip')
        if not row['forceReequip'] and any(row['after'][key] != stopped[key] for key in ('primary', 'secondary')):
            errors.append('ForceReequip off changed the exact native stopped hands')
        equip = row['equipNative']; body = row['bodyNative']
        if (equip['type'] != 'ISEquipWeaponAction' or equip['itemId'] != ids['gunId']
                or equip['started'] is not True or not equip['nativeSource'].endswith('ISEquipWeaponAction.lua')):
            errors.append('Actual exact native preparation equip is missing')
        if prep:
            if (equip.get('completed') or equip.get('performEntered') or body.get('started') or row['bodyProgress']
                    or equip['nativeRef'] != row['cancelNativeRef']):
                errors.append('Preparation stop occurred after native grip payment or body start')
        else:
            if equip.get('completed') is not True or body.get('started') is not True or row['bodyProgress'] is not True:
                errors.append('Stopped firearm body lacks paid native equip or animation start')
            if (not rack and body['nativeRef'] != row['cancelNativeRef']
                    or row['bodyDuration'] != -1 or row['bodyItemId'] != ids['gunId']):
                errors.append('Stopped firearm animation body identity or duration differs')
        if rack:
            errors.extend(native_errors(body, 'ISInsertMagazine', ids['gunId']))
            child = row['childNative']
            if (child['type'] != 'ISRackFirearm' or child['itemId'] != ids['gunId']
                    or child['started'] is not True or child.get('completed')
                    or not child['nativeSource'].endswith('ISRackFirearm.lua')
                    or child['nativeRef'] != row['cancelNativeRef'] or child['sameOperation'] is not True
                    or child['initiallyQueued'] is not False or body['finishedAt'] > child['startedAt']):
                errors.append('Stopped generated rack lacks its completed parent, real native start or shared operation')
        elif body.get('completed') or 'childNative' in row:
            errors.append('Unpaid firearm stop completed or generated a native rack')
        actions = row['actions']
        if (sum(action['type'] == 'ISInsertMagazine' and action['itemId'] == ids['gunId'] for action in actions) != 1
                or any(action['type'] == 'ISRackFirearm' for action in actions)):
            errors.append('Stop case must produce one original insert and only a dynamically generated rack')
        transfers = row['diagnostics']['transfers']
        if ({transfer['itemId'] for transfer in transfers} != {ids['gunId'], ids['magazineId']}
                or len(transfers) != 2 or any(not NATIVE_TRANSFER_FIELDS.issubset(transfer)
                    or not transfer_seen(transfer) or transfer['source'] == transfer['destination'] for transfer in transfers)
                or len({transfer['source'] for transfer in transfers}) != 2
                or len({transfer['destination'] for transfer in transfers}) != 1):
            errors.append('Canceled firearm must keep exact genuine pickups from separate bags without return or replay')
        receipts = row['cancelReceipts']
        if selection.get('kind') == 'mp':
            started = row['cancelStarted']
            if (started['protocol'] != 1 or started['state'] != 'started' or started['kind'] != kind
                    or type(started['player']) is not int or started['player'] < 0
                    or type(started['transaction']) is not int or not -128 <= started['transaction'] <= 127 or started['transaction'] == 0
                    or type(started['token']) is not str or len(started['token']) != 36
                    or len(receipts) != 1 or receipts[0]['state'] != 'canceled'
                    or any(receipts[0][key] != started[key] for key in ('protocol','player','kind','transaction','token'))):
                errors.append('Exact stopped native transaction lacks one matching Host cancellation receipt')
        elif receipts or 'cancelStarted' in row:
            errors.append('SP firearm stop contains foreign Host receipts')
        if rack and selection.get('kind') == 'mp':
            parent = row['insertStarted']; child = row['cancelStarted']
            if (parent['kind'] != 'ISInsertMagazine' or parent['state'] != 'started'
                    or parent['player'] != child['player'] or parent['protocol'] != child['protocol']
                    or (parent['transaction'], parent['token']) == (child['transaction'], child['token'])):
                errors.append('Generated rack cancellation reused or lost the exact insert transaction')
        return errors
    except (KeyError, TypeError, ValueError):
        return ['Malformed native firearm stop evidence']
