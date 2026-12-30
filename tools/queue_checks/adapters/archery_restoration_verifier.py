"""Check nock effects, live hand-event facts and the native stop boundary."""
import json
import math


NOCK = 'archery-nock'
STOP = 'archery-nock-stop'
CASES = (NOCK, STOP)
BODY = 'WPANC_NockArrowAction'
TRACKING_SCOPE = 'current-source-state-only'
TRACKING_STATUS = 'partial'
ITEM_KEYS = ('bowId', 'arrowId', 'spareId', 'bagId', 'quiverId', 'choiceId', 'tailId')


def _same(actual, expected):
    return json.dumps(actual, sort_keys=True) == json.dumps(expected, sort_keys=True)


def seed_errors(ids):
    row = ids['baseline']
    occupants = [ids[key] for key in ITEM_KEYS]
    if (type(ids.get('host')) is not bool
            or row['case'] != ids['case'] or row['bowId'] != ids['bowId'] or row['bowLocation'] != 'bag'
            or any(type(item) is not int or item <= 0 for item in occupants)
            or len(set(occupants)) != len(occupants) or ids['material'] != 'iron'
            or not _same(row['hands'], {'primary': False, 'secondary': False})
            or row['ammo'] != 0 or row['serial'] != 0 or row['loadedMaterial'] != ''
            or row['loadedCondition'] != 0):
        return ['Malformed archery seed']
    if (row['originalPresent'] is not True or row['bagWorn'] is not True or row['quiverWorn'] is not True
            or row['water'] != 1 or row['spareId'] != ids['spareId'] or row['spareCondition'] != 5
            or row['arrows'] != [{'id': ids['arrowId'], 'kind': 'WPANC.IronArrow', 'condition': 3}]):
        return ['Archery seed did not capture the worn sources and same-type spare']
    return []


def equipped(ids):
    return dict(ids['baseline'], bowLocation='root', hands={'primary': ids['bowId'], 'secondary': False})


def returned(ids, row, *, water):
    arrow, = row['arrows']
    if (type(arrow['id']) is not int or arrow['id'] <= 0
            or any(arrow['id'] == ids[key] for key in ITEM_KEYS)
            or arrow['kind'] != 'WPANC.IronArrow' or arrow['condition'] != 3):
        raise ValueError('Returned arrow identity, material or condition differs')
    return dict(ids['baseline'], bowLocation='root', serial=2, originalPresent=False, arrows=[arrow],
                water=water, hands={'primary': False, 'secondary': ids['choiceId']})


def result_errors(ids, result, authority):
    if ids['case'] == STOP:
        expected = dict(equipped(ids), water=0, authority=authority)
    else:
        expected = dict(returned(ids, result, water=0), authority=authority)
    return [] if _same(result, expected) else ['Final bow, quiver, materials or explicit hand choice differ']


def tracking_errors(row, *, stopped):
    observations = row.get('tracking')
    expected = {'before': True, 'active': False, 'settled': not stopped}
    if not stopped:
        expected['nocked'] = False
    if not isinstance(observations, dict) or set(observations) != set(expected):
        return ['Missing live archery tracking at a required boundary']
    for boundary, absent in expected.items():
        observed = observations[boundary]
        if (not isinstance(observed, dict) or observed.get('sharedTrackingAbsent') is not absent
                or observed.get('primaryObserved') is not True or observed.get('secondaryObserved') is not True
                or observed.get('scope') != TRACKING_SCOPE or observed.get('status') != TRACKING_STATUS
                or observed.get('effectComplete') is not False or observed.get('bowCertified') is not False
                or (boundary in ('active', 'nocked') and observed.get('choiceCertified') is not False)
                or (boundary in ('before', 'settled') and 'choiceCertified' in observed)):
            return [f'Shared archery tracking or partial-effect boundary differs at {boundary}']
    return []


def freshness_errors(ids, row, *, stopped):
    receipt = row.get('nockReceipt')
    reset = row.get('reset')
    if ids['host']:
        if (not isinstance(receipt, dict) or receipt.get('state') != 'started'
                or receipt.get('kind') != BODY or type(receipt.get('generation')) is not int
                or receipt['generation'] < 0 or type(receipt.get('queueGeneration')) is not int
                or receipt['queueGeneration'] != receipt['generation'] or receipt.get('current') is not True
                or receipt.get('queueMatches') is not True or receipt.get('nativeMatches') is not True):
            return ['Host did not witness a fresh native Started for this nock']
    elif receipt is not None:
        return ['SP reported a Host nock receipt']
    if stopped:
        if (not isinstance(reset, dict) or type(reset.get('beforeGeneration')) is not int
                or type(reset.get('afterGeneration')) is not int or reset['beforeGeneration'] < 0
                or reset['afterGeneration'] <= reset['beforeGeneration'] or reset.get('sameQueue') is not True
                or reset.get('cleared') is not True):
            return ['Forced stop did not witness the native queue reset']
        if ids['host']:
            if receipt['generation'] != reset['beforeGeneration'] or reset.get('receiptRevoked') is not True:
                return ['Host queue reset did not revoke the exact Started receipt']
        elif 'receiptRevoked' in reset:
            return ['SP reported Host receipt revocation']
    elif reset is not None:
        return ['Completed nock reported a forced-stop queue reset']
    return []


def evidence_errors(ids, row, selection):
    stopped = ids['case'] == STOP
    diagnostics = row['diagnostics']
    actions = row['actions']
    if (ids['host'] is not (selection['kind'] == 'mp')
            or row['case'] != ids['case'] or not _same(row['before'], ids['baseline'])
            or row['editor'] is not selection.get('options', {}).get('queue_editor_enabled', True)
            or type(row['editorTicks']) is not int or row['editorTicks'] <= 0
            or row['producer'] != 'WPANC.BowReloadUI/nock'
            or row['bodyType'] != BODY or row['bodyItemId'] != ids['bowId']
            or row['expectedBodyItemId'] != ids['bowId'] or row['bodyDuration'] != -1
            or row['material'] != ids['material'] or row['armed'] is not True
            or row['bodyProgress'] is not True or row['tailProgress'] is not True
            or row['tailQueued'] is not True
            or [step['type'] for step in actions] != ['ISInventoryTransferAction', 'ISEquipWeaponAction', BODY]
            or any(step['itemId'] != ids['bowId'] for step in actions)
            or actions[2]['duration'] != -1):
        return ['Material-specific native body, bow preparation or continuation differs']
    equip_duration = actions[1]['duration']
    if (type(equip_duration) not in (int, float) or not math.isfinite(equip_duration) or equip_duration <= 1
            or diagnostics['blocked'] != []
            or not _same(diagnostics['snapshot'], row['after'])):
        return ['Native bow equipment or settled physical snapshot differs']
    body = diagnostics['body']
    if body['type'] != BODY or body['native'] is not True or body['started'] is not True:
        return ['Missing exact native nock start']
    transfers = diagnostics['transfers']
    if len(transfers) != 1:
        return ['Missing or duplicate native bow pickup']
    transfer, = transfers
    counts = dict(startedSourceCount=1, startedDestinationCount=0, finishSourceCount=0, finishDestinationCount=1)
    if (transfer['itemId'] != ids['bowId'] or transfer['progress'] is not True or transfer['performed'] is not True
            or not isinstance(transfer['nativeRef'], str) or not transfer['nativeRef']
            or not _same({key: transfer.get(key) for key in counts}, counts)):
        return ['Native bow pickup did not move the exact prepared item']
    if stopped:
        if row['interrupted'] is not True or not _same(row['atStop'], equipped(ids)):
            return ['The active nock was not interrupted before any debit']
    else:
        loaded = dict(equipped(ids), ammo=1, loadedMaterial=ids['material'], loadedCondition=3,
                      serial=1, originalPresent=False, arrows=[])
        choice = returned(ids, row['choice'], water=1)
        if (not _same(row['nocked'], loaded) or not _same(row['choice'], choice)
                or not _same(row['after'], dict(choice, water=0))):
            return ['Nock or explicit off-hand choice changed the wrong arrow or changed its condition']
    return tracking_errors(row, stopped=stopped) + freshness_errors(ids, row, stopped=stopped)


def witness_errors(row, producer, settlement):
    expected = {key: row[key] for key in
                ('case', 'editor', 'before', 'actions', 'producer', 'bodyType', 'expectedBodyItemId',
                 'tailQueued', 'material')}
    expected.update(bodyProgress=False, tailProgress=False, editorTicks=0,
                    tracking={'before': row['tracking']['before']})
    if (not _same(producer, expected)
            or not _same(settlement, {'case': row['case'], 'diagnostics': row['diagnostics']})):
        return ['Separate archery producer or settlement receipt differs from case evidence']
    return []


def outcome(case, selection):
    host = selection['kind'] == 'mp'
    result = dict(bowPreparationVerified=True, freshDrinkCompleted=True,
                  handEffectStatus=TRACKING_STATUS, handEffectScope=TRACKING_SCOPE, handEffectComplete=False,
                  queueEditorEnabled=selection.get('options', {}).get('queue_editor_enabled', True),
                  serverAuthorityVerified=host, freshHostStartedVerified=host)
    if case == NOCK:
        result.update(selectedArrowNockedVerified=True, explicitOffHandUnloadVerified=True,
                      replacementArrowInQuiverVerified=True)
    else:
        result.update(nativeStopBeforeArrowDebitVerified=True, nativeQueueResetVerified=True,
                      hostStartedRevokedVerified=host)
    return result
