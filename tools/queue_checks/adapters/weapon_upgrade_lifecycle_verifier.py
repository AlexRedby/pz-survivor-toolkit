"""Exact native attachment bulk, paid-prefix and manual-stop receipts."""
from copy import deepcopy
from math import isfinite

CASES = ('upgrade-remove-bulk', 'upgrade-install-stop-pickup-force') + tuple(
    f'upgrade-{operation}-stop-{boundary}{suffix}'
    for operation, boundaries in (('install', ('prep', 'body')), ('remove-bulk', ('prep', 'body', 'second')))
    for boundary in boundaries for suffix in ('', '-force'))


def stage(case):
    return case.split('-stop-', 1)[1].removesuffix('-force') if '-stop-' in case else None


def install(case): return case.startswith('upgrade-install')
def bulk(case): return case.startswith('upgrade-remove-bulk')
def order(ids): return ids.get('partOrder', [ids['partId']])


def seed_errors(ids):
    from .weapon_upgrade_restoration_verifier import seed_errors as ordinary
    try:
        case = ids['case']
        if case not in CASES: return ['Unknown attachment lifecycle case']
        sample = deepcopy(ids); sample['case'] = 'upgrade-install' if install(case) else 'upgrade-remove'
        sample['baseline']['case'] = sample['case']
        if bulk(case):
            if (type(ids['secondPartId']) is not int or ids['secondPartId'] <= 0
                    or ids['secondPartId'] in [ids[key] for key in ('bagId', 'otherBagId', 'gunId', 'toolId', 'partId', 'primaryId', 'secondaryId', 'tailId')]
                    or ids['partOrder'] not in ([ids['partId'], ids['secondPartId']], [ids['secondPartId'], ids['partId']])
                    or ids['secondPartType'] != 'Sling' or ids['secondPart']['id'] != ids['secondPartId']
                    or ids['secondPart']['type'] != 'Base.AmmoStraps' or ids['secondPart']['favorite'] is not True
                    or type(ids['secondPart']['condition']) is not int or ids['secondPart']['condition'] <= 0
                    or ids['baseline']['secondAttachment'] != ids['secondPart']):
                return ['Bulk exact distinct second attachment, native order or slot differs']
            gun = next(item for item in sample['baseline']['items'] if item['id'] == ids['gunId'])
            if gun['favorite'] is not False: return ['Genuine bulk selection requires eligible unfavorited gun']
            gun['favorite'] = True; sample['baseline'].pop('secondAttachment')
        return ordinary(sample)
    except (KeyError, TypeError, ValueError, StopIteration):
        return ['Malformed attachment lifecycle seed']


def snapshot(ids, *, paid, collected, primary, secondary, tail=False):
    result = deepcopy(ids['baseline']); result.update(primary=primary, secondary=secondary)
    rows = result['items']
    if install(ids['case']) and paid:
        rows[:] = [item for item in rows if item['id'] != ids['partId']]
        result['attachment'] = deepcopy(ids['part'])
    for item in rows:
        if collected and (item['id'] == ids['gunId'] or collected != 'gun' and item['id'] == ids['toolId']): item['container'] = 'root'
        if tail and item['id'] == ids['tailId']: item['amount'] = 0
    if not install(ids['case']):
        for ident in order(ids)[:paid]:
            key = 'attachment' if ident == ids['partId'] else 'secondAttachment'
            result[key] = False
            part = ids['part'] if ident == ids['partId'] else ids['secondPart']
            rows.append(dict(part, container='root'))
    rows.sort(key=lambda item: item['id'])
    return result


def stopped_snapshot(ids, observed, *, final=False):
    boundary = stage(ids['case']); restore = final and ids['case'].endswith('-force')
    primary = ids['primaryId'] if restore or boundary in ('prep', 'pickup') else ids['toolId']
    secondary = ids['secondaryId'] if restore else ids['partId'] if install(ids['case']) else ids['secondaryId'] if boundary == 'prep' else observed['secondary']
    if not restore and not install(ids['case']) and secondary is not False and secondary != ids['secondaryId']:
        raise ValueError('Foreign native secondary')
    return snapshot(ids, paid=int(boundary == 'second'), collected='gun' if boundary == 'pickup' else True, primary=primary, secondary=secondary)


def result_errors(ids, result, *, authority):
    try:
        expected = stopped_snapshot(ids, result, final=True) if stage(ids['case']) else snapshot(
            ids, paid=2, collected=False, primary=ids['primaryId'], secondary=ids['secondaryId'], tail=True)
        expected['authority'] = authority
        return [] if result == expected else ['Exact native attachment payments, IDs, retained pockets, ammunition, earned grip or tail differs']
    except (KeyError, TypeError, ValueError): return ['Malformed attachment lifecycle result']


def evidence_errors(row, ids, selection):
    from .mod_tool_restoration_verifier import loan_transfer_errors, transfer_seen, NATIVE_TRANSFER_FIELDS
    try:
        case = ids['case']; boundary = stage(case); prep = boundary == 'prep'; pickup = boundary == 'pickup'; body = 'ISUpgradeWeapon' if install(case) else 'ISRemoveWeaponUpgrade'
        producer = 'ISInventoryPaneContextMenu.createMenu/' + ('BulkFirearms.queueAttachments' if bulk(case) else 'onUpgradeWeapon')
        if (row['case'] != case or row['before'] != ids['baseline'] or row['producer'] != producer
                or row['bodyType'] != body or row['expectedBodyItemId'] != ids['gunId']
                or row['selectedGunId'] != ids['gunId'] or row['selectedPartId'] != ids['partId'] or row['selectedPartIds'] != order(ids)
                or row['menuExact'] is not True or row['noP4'] is not True
                or not row['menuSource'].endswith('BulkFirearms.lua' if bulk(case) else 'ActionQueueWeaponUpgrades.lua')
                or not row['bodySource'].endswith(body + '.lua')
                or row['forceReequip'] is not case.endswith('-force')
                or row['editor'] is not selection.get('options', {}).get('queue_editor_enabled', True)
                or type(row['editorTicks']) is not int or row['editorTicks'] <= 0 or row['diagnostics']['blocked']):
            return ['Genuine attachment UI selection, native callbacks, force setting or editor evidence differs']
        errors = []; bodies = row['bodies']
        started_count = 0 if prep or pickup else 2 if boundary in (None, 'second') else 1
        if len(bodies) > len(order(ids)) or len(bodies) < started_count:
            errors.append('Native attachment bodies are missing or duplicated')
        for index, native in enumerate(bodies):
            if (native['ordinal'] != index + 1 or native['type'] != body or native['itemId'] != ids['gunId']
                    or native['partId'] != order(ids)[index] or not native['nativeSource'].endswith(body + '.lua')):
                errors.append('Native attachment body exact identity, slot, order or source differs')
            should_start = index < started_count
            should_pay = boundary is None or boundary == 'second' and index == 0
            if should_start:
                grip = native['handsAtStart']
                if (native.get('started') is not True or not isinstance(native['nativeRef'], str) or native['nativeRef'] in ('', 'nil')
                        or type(native['duration']) not in (int, float) or not isfinite(native['duration']) or native['duration'] <= 1
                        or type(native['runningTicks']) is not int or native['runningTicks'] <= 0
                        or grip['primary'] != ids['toolId'] or (grip['secondary'] != ids['partId'] if install(case) else grip['secondary'] is not False and grip['secondary'] != ids['secondaryId'])):
                    errors.append('Native attachment body lacks ordinary execution or exact earned grip')
            elif native.get('started'):
                errors.append('Unpaid future attachment body started after cancellation')
            if should_pay:
                if (native.get('completed') is not True or native['performRef'] != native['nativeRef']
                        or native['finishedAt'] < native['startedAt']):
                    errors.append('Paid native attachment prefix lacks its real perform boundary')
            elif native.get('completed') or native.get('performRef'):
                errors.append('Canceled attachment body committed or replayed payment')
        if not boundary:
            expected = snapshot(ids, paid=2, collected=False, primary=ids['primaryId'], secondary=ids['secondaryId'])
            if row['tailProgress'] is not True or row['bodyProgress'] is not True or row['tailGate'] != dict(completed=True, snapshot=expected):
                errors.append('Explicit independent tail overtook native attachment payments or returns')
            errors.extend(loan_transfer_errors(row, ids, [ids['gunId'], ids['toolId']]))
        else:
            kind = 'ISInventoryTransferAction' if pickup else 'ISEquipWeaponAction' if prep else body
            if (row['canceled'] is not True or row['cancelStage'] != boundary or row['cancelType'] != kind
                    or row['cancelEntrypoint'] != 'ISBaseTimedAction.forceStop'
                    or not row['cancelStopSource'].endswith(kind + '.lua')
                    or type(row['cancelNativeRef']) is not str or row['cancelNativeRef'] in ('', 'nil')
                    or any(row[key] is not True for key in ('nativeStop', 'nativeDrained', 'nativeStopCleanup'))
                    or row['stopCommitted'] is not False or row['tailProgress'] is not False
                    or row['bodyProgress'] is not (not prep and not pickup)
                    or row['cancelBefore'] != stopped_snapshot(ids, row['cancelBefore'])):
                errors.append('Native stop missed exact paid prefix, preparation grip, drain or untouched tail')
            if not row['forceReequip'] and any(row['after'][key] != row['cancelBefore'][key] for key in ('primary', 'secondary')):
                errors.append('ForceReequip off changed the exact observed earned grip')
            transfers = row['diagnostics']['transfers']
            if pickup:
                # Transfers set started=False in their native stop or final perform.
                # nativeStopCleanup observed the same drained object; the transfer log
                # below rules out perform and both endpoints still show no payment.
                native = row['pickupNative']
                if (native['type'] != kind or native['itemId'] != ids['toolId']
                        or native['nativeRef'] != row['cancelNativeRef'] or native['allocated'] is not True
                        or not native['nativeSource'].endswith(kind+'.lua')
                        or type(native['transactionId']) is not int or (selection.get('kind') == 'mp' and native['transactionId'] == 0)
                        or native['sourceCount'] != 1 or native['destinationCount'] != 0
                        or 'equipNative' in row or native['nativeSource'] != row['cancelStopSource']):
                    errors.append('Interrupted pickup lacks its allocated native transfer, unpaid exact endpoints or real stop entry')
                picked = [t for t in transfers if t['itemId'] == ids['gunId']]
                pending = [t for t in transfers if t['itemId'] == ids['toolId']]
                if (len(transfers) != 2 or len(picked) != 1 or len(pending) != 1
                        or not NATIVE_TRANSFER_FIELDS.issubset(picked[0]) or not transfer_seen(picked[0])
                        or pending[0].get('performed') or pending[0]['startedSourceCount'] != 1 or pending[0]['startedDestinationCount'] != 0
                        or pending[0]['source'] != native['source'] or pending[0]['destination'] != native['destination']
                        or picked[0]['destination'] != pending[0]['destination'] or picked[0]['source'] == pending[0]['source']):
                    errors.append('Stopped pickup replayed or returned resources instead of retaining exact observed unpaid endpoints')
            else:
                equip = row['equipNative']
                if (equip['type'] != 'ISEquipWeaponAction' or equip['itemId'] != ids['toolId']
                        or equip.get('started') is not True or not equip['nativeSource'].endswith('ISEquipWeaponAction.lua')):
                    errors.append('Meaningful native screwdriver preparation is missing')
                if prep:
                    if equip.get('completed') or equip.get('performEntered') or equip['nativeRef'] != row['cancelNativeRef']:
                        errors.append('Preparation stop occurred after primary grip payment')
                elif equip.get('completed') is not True or bodies[started_count - 1]['nativeRef'] != row['cancelNativeRef']:
                    errors.append('Stopped native body lacks paid equip or exact stop identity')
                if (len(transfers) != 2 or {t['itemId'] for t in transfers} != {ids['gunId'], ids['toolId']}
                        or any(not NATIVE_TRANSFER_FIELDS.issubset(t) or not transfer_seen(t) or t['source'] == t['destination'] for t in transfers)
                        or len({t['source'] for t in transfers}) != 2 or len({t['destination'] for t in transfers}) != 1):
                    errors.append('Canceled attachment must retain exact genuine pickups from separate bags without return or replay')
            receipts = row['cancelReceipts']
            if selection.get('kind') == 'mp' and not pickup:
                started = row['cancelStarted']
                if (started['protocol'] != 1 or started['state'] != 'started' or started['kind'] != kind
                        or type(started['player']) is not int or started['player'] < 0
                        or type(started['transaction']) is not int or not -128 <= started['transaction'] <= 127 or started['transaction'] == 0
                        or type(started['token']) is not str or len(started['token']) != 36
                        or len(receipts) != 1 or receipts[0]['state'] != 'canceled'
                        or any(receipts[0][key] != started[key] for key in ('protocol', 'player', 'kind', 'transaction', 'token'))):
                    errors.append('Exact stopped native transaction lacks one matching Host cancellation receipt')
            elif receipts or 'cancelStarted' in row: errors.append('SP attachment stop contains foreign Host receipts')
        return errors
    except (KeyError, TypeError, ValueError, IndexError): return ['Malformed attachment lifecycle evidence']
