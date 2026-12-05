"""Check the exact nock debit, explicit hand choice and forced-stop boundary."""


def seed_errors(ids):
    row = ids['baseline']
    occupants = [ids[key] for key in ('bowId', 'arrowId', 'spareId', 'bagId', 'quiverId', 'choiceId', 'tailId')]
    if (row['case'] != ids['case'] or row['bowId'] != ids['bowId'] or row['bowLocation'] != 'bag'
            or any(type(item) is not int or item <= 0 for item in occupants)
            or len(set(occupants)) != len(occupants) or ids['material'] != 'iron'
            or row['hands'] != {'primary': False, 'secondary': False}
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
            or arrow['id'] in (ids['arrowId'], ids['spareId'])
            or arrow['kind'] != 'WPANC.IronArrow' or arrow['condition'] != 3):
        raise ValueError('Returned arrow identity, material or condition differs')
    return dict(ids['baseline'], bowLocation='root', serial=2, originalPresent=False, arrows=[arrow],
                water=water, hands={'primary': False, 'secondary': ids['choiceId']})


def result_errors(ids, result, authority):
    if ids['case'] == 'archery-nock-stop':
        expected = dict(equipped(ids), water=0, authority=authority)
    else:
        expected = dict(returned(ids, result, water=0), authority=authority)
    return [] if result == expected else ['Final bow, quiver, materials or explicit hand choice differ']


def evidence_errors(ids, row):
    body = 'WPANC_NockArrowAction'
    actions = [step for step in row['actions'] if step['type'] == body]
    transfers = row['diagnostics']['transfers']
    if (row['before'] != ids['baseline'] or row['producer'] != 'WPANC.BowReloadUI/nock'
            or row['bodyType'] != body or row['bodyItemId'] != ids['bowId'] or row['bodyDuration'] != -1
            or len(actions) != 1 or actions[0]['itemId'] != ids['bowId'] or row['material'] != ids['material']
            or row['bodyProgress'] is not True or row['armed'] is not True or row['tailProgress'] is not True
            or row['diagnostics']['blocked'] or any(step['itemId'] != ids['bowId'] for step in transfers)):
        return ['Material-specific native body, bow preparation or continuation differs']
    if ids['case'] == 'archery-nock-stop':
        if row['interrupted'] is not True or row['atStop'] != equipped(ids):
            return ['The active nock was not interrupted before any debit']
    else:
        loaded = dict(equipped(ids), ammo=1, loadedMaterial=ids['material'], loadedCondition=3,
                      serial=1, originalPresent=False, arrows=[])
        if row['nocked'] != loaded or row['choice'] != returned(ids, row['choice'], water=1):
            return ['Nock or explicit off-hand choice changed the wrong arrow or changed its condition']
    return []
