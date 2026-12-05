"""Verify forced stops at the stock scythe and paid tree boundaries."""


def tree(ids):
    return ids['case'] == 'cut-tree-stop'


def seed_errors(ids):
    base = ids['baseline']
    hands = dict(primary=ids['oldPrimaryId'], secondary=ids['oldSecondaryId'])
    if (base['case'] != ids['case'] or base['toolId'] != ids['toolId']
            or base['kind'] != ('Base.HandAxe' if tree(ids) else 'Base.Scythe')
            or base['toolLocation'] != 'bag' or base['bagWorn'] is not True
            or base['targetPresent'] is not True or base['grass'] is tree(ids)
            or base['water'] != 1 or base['floorCount'] != 0 or base['tufts'] != 0
            or (base['primary'], base['secondary']) != (hands['primary'], hands['secondary'])):
        return ['Native vegetation seed, tools or old hands differ']
    if tree(ids) and (type(ids['initialHealth']) is not int or ids['initialHealth'] <= 30):
        return ['Tree fixture cannot observe a partial authoritative hit']
    return []


def stopped(ids):
    return dict(ids['baseline'], primary=ids['toolId'], toolLocation='root',
                secondary=ids['oldSecondaryId'] if tree(ids) else ids['toolId'])


def result_errors(ids, result, authority):
    expected = dict(stopped(ids), water=0, authority=authority)
    return [] if result == expected else ['Actual grip, tool location, original target or outputs differ after stop']


def evidence_errors(ids, row):
    body = 'ISChopTreeAction' if tree(ids) else 'ISScything'
    producer = 'doChopTree' if tree(ids) else 'ISScytheGrassCursor:create'
    bodies = [step for step in row['actions'] if step['type'] == body]
    if (row['producer'] != producer or row['bodyType'] != body or len(bodies) != 1
            or row['before'] != ids['baseline'] or row['atStop'] != stopped(ids)
            or row['bodyProgress'] is not True or row['tailProgress'] is not True
            or row['diagnostics']['blocked']
            or any(step['itemId'] != ids['toolId'] for step in row['diagnostics']['transfers'])):
        return ['Native producer, active stop or subsequent work differs']
    if tree(ids):
        paid = row['paid']
        if (row['bodyDuration'] != -1 or paid['toolId'] != ids['toolId'] or paid['case'] != ids['case']
                or not 0 < paid['health'] < ids['initialHealth']):
            return ['The tree stop was not after an exact native partial hit']
    elif (row['bodyItemId'] != ids['toolId'] or row['bodyDuration'] <= 1
          or not 0 < row['cancelDelta'] < 1):
        return ['The scythe action did not stop while active and before harvest']
    return []
