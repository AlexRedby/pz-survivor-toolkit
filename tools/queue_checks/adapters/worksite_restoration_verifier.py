"""Physical effects of the stock worksite commands, including their real equipment transfers."""
from .mod_tool_restoration_verifier import close, loan_transfer_errors

PROFILES = {
    'worksite-build': ('ISWidgetBuildControl.onButtonClick/ISBuildIsoEntity.tryBuild', 'ISBuildAction'),
    'worksite-grass': ('doRemoveGrass', 'ISRemoveGrass'),
    'worksite-plumbing': ('onPlumbItem', 'ISPlumbItem'),
    'worksite-barricade': ('onUnbarricade', 'ISUnbarricadeAction'),
    'worksite-metal-control': ('onUnbarricadeMetal', 'ISUnbarricadeAction'),
    'worksite-metal': ('onUnbarricadeMetal', 'ISUnbarricadeAction'),
    'worksite-grave': ('onFillGrave', 'ISFillGrave'),
    'worksite-ore': ('onRemoveGroundCoverItemPickAxe', 'ISPickAxeGroundCoverItem'),
    'worksite-demolition': ('ISDestroyCursor.tryBuild', 'ISDestroyStuffAction'),
}


def seed_errors(ids):
    if ids['case'] == 'worksite-build':
        from .worksite_build_verifier import seed_errors as check
        return check(ids)
    case, row = ids['case'], ids['baseline']
    keys = ['primaryId', 'secondaryId', 'bagId', 'tailId']
    if case != 'worksite-grass':
        keys.append('toolId')
    refs = [ids[k] for k in keys]
    world = row['world']
    if (case not in PROFILES or row['case'] != case or len(set(refs)) != len(refs)
            or any(type(v) is not int or v <= 0 for v in refs) or row['worn'] is not True
            or row['primary'] != ids['primaryId'] or row['secondary'] != ids['secondaryId']
            or row['tool'] != ids['toolId'] or row['source'] != ('bag' if ids['toolId'] else False)
            or not close(row['tailAmount'], 1) or world['present'] is not True
            or case == 'worksite-grave' and (not world['other'] or world['filled'] or world['otherFilled'])
            or case == 'worksite-plumbing' and (world['connected'] or not world['pipeable'])
            or case in ('worksite-metal', 'worksite-metal-control') and (not world['metal'] or row['uses'] <= 1)
            or case == 'worksite-barricade' and world['planks'] != 1):
        return ['Initial world, original grip or borrowed tool differs']
    return []


def settled(ids, result):
    if ids['case'] == 'worksite-build':
        from .worksite_build_verifier import settled as check
        return check(ids, result)
    before, world, case = ids['baseline'], result['world'], ids['case']
    grip = dict(worn=True, primary=before['primary'], secondary=before['secondary'], tool=before['tool'], source=before['source'])
    if case == 'worksite-metal-control':
        grip.update(primary=ids['toolId'], source='root')
    if any(result[key] != expected for key, expected in grip.items()):
        return ['Previous grip or exact source bag was not restored']
    if ids['toolId'] and not 0 < result['condition'] <= before['condition']:
        return ['Tool broke, was lost or had wear reversed']
    if case == 'worksite-grave':
        if not (world['present'] and world['other'] and world['filled'] and world['otherFilled']
                and world['sprite'] != before['world']['sprite'] and world['otherSprite'] != before['world']['otherSprite']):
            return ['Both halves of the original grave must be filled']
    elif case == 'worksite-plumbing':
        if not world['present'] or not world['connected'] or world['pipeable']:
            return ['The selected sink was not connected']
    elif case in ('worksite-metal', 'worksite-metal-control'):
        allowed = {0, 1} if ids['host'] else {1}
        if not world['present'] or world['metal'] or before['uses'] - result['uses'] not in allowed:
            return ['Native sheet removal or torch charge differs']
    elif case == 'worksite-barricade':
        if not world['present'] or world['planks'] != 0:
            return ['The door must survive with the original barricade removed']
    elif world['present']:
        return ['The selected world object survived']
    if case in ('worksite-barricade', 'worksite-metal', 'worksite-metal-control', 'worksite-grass'):
        old, new = set(before['products']), set(result['products'])
        allowed = {2, 3} if case == 'worksite-grass' else {1}
        if not old <= new or len(new-old) not in allowed or len(new) != len(result['products']):
            return ['Native output items were lost or duplicated']
    return []


def result_errors(ids, result, *, authority):
    errors = settled(ids, result)
    if result.get('authority') is not authority or not close(result['tailAmount'], 0):
        errors.append('Independent drink or authority differs')
    return errors


def evidence_errors(row, ids, selection):
    if ids['case'] == 'worksite-build':
        from .worksite_build_verifier import evidence_errors as check
        return check(row, ids, selection)
    case = ids['case']
    if ((row['producer'], row['bodyType']) != PROFILES[case] or row['bodyDuration'] <= 1
            or row['before'] != ids['baseline'] or row['editor'] != selection.get('options', {}).get('queue_editor_enabled', True)
            or row['automatic'] is not (case != 'worksite-metal-control') or ids['host'] is not (selection['kind'] == 'mp')
            or not row['bodyProgress'] or not row['tailProgress']):
        return ['Native producer, body progress or independent following action differs']
    primary = ids['toolId'] or ids['primaryId']
    secondary = primary if case in ('worksite-ore', 'worksite-grave', 'worksite-demolition') else ids['secondaryId']
    if row['bodyHands'] != dict(primary=primary, secondary=secondary):
        return ['The native work used an unexpected grip']
    errors = settled(ids, row['beforeTail'])
    if case == 'worksite-metal-control':
        from .mod_tool_restoration_verifier import transfer_seen
        transfers = row['diagnostics']['transfers']
        if len(transfers) != 1 or transfers[0]['itemId'] != ids['toolId'] or not transfer_seen(transfers[0]):
            errors.append('Control requires the stock pickup with no return')
    elif ids['toolId']:
        errors.extend(loan_transfer_errors(row, ids, [ids['toolId']]))
    elif row['diagnostics']['transfers']:
        errors.append('Manual grass removal generated an inventory transfer')
    return errors
