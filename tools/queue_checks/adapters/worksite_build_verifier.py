"""The stock crate must pay exact recipe inputs before its hammer can settle."""
from .mod_tool_restoration_verifier import close

PRODUCER = 'ISWidgetBuildControl.onButtonClick/ISBuildIsoEntity.tryBuild'
NEAT_PRODUCER = 'NB_BuildingPanel.startBuild/ISBuildIsoEntity.tryBuild'
ENTITY, SPRITE = 'Wood_Crate_Lvl1', 'carpentry_01_19'


def _materials(ids):
    materials = ids['build']['materials']
    result = {key: sorted((dict(id=item['id'], type=item['type'], source='root')
                         for item in materials if item['type'] == kind), key=lambda row: row['id'])
            for key, kind in (('planks', 'Base.Plank'), ('nails', 'Base.Nails'))}
    result['world'] = []
    return result


def seed_errors(ids):
    before, build = ids['baseline'], ids['build']
    refs = [ids[key] for key in ('bagId', 'tailId', 'primaryId', 'secondaryId', 'toolId')]
    refs += [item['id'] for item in build['materials']]
    if (ids['case'] != 'worksite-build' or before['case'] != ids['case']
            or any(type(value) is not int or value <= 0 for value in refs) or len(set(refs)) != len(refs)
            or build['entity'] != ENTITY or build['sprite'] != SPRITE
            or not isinstance(build['recipe'], str) or not build['recipe']
            or before['worn'] is not True or before['tool'] != ids['toolId'] or before['source'] != 'bag'
            or before['primary'] != ids['primaryId'] or before['secondary'] != ids['secondaryId']
            or not close(before['tailAmount'], 1) or before['condition'] <= 0):
        return ['Initial crate identity, exact borrowed hammer or original grip differs']
    expected = _materials(ids)
    if (any(len(expected[key]) != 4 for key in ('planks', 'nails'))
            or len(build['materials']) != 8 or before['materials'] != expected):
        return ['Stock crate must start with exact funded plank and nail IDs in root']
    world = before['world']
    if (world['present'] is not False or world['objects'] != 1 or world['netId'] is not False
            or world['sprite'] is not False or world['entity'] is not False or world['index'] is not False
            or {key: world[key] for key in ('x', 'y', 'z')} != build['target']
            or world['floor'] != build['floor']):
        return ['Crate target must be an exact fresh square with only its original floor']
    return []


def settled(ids, result):
    before, build, world = ids['baseline'], ids['build'], result['world']
    errors = []
    if any(result[key] != before[key] for key in ('worn', 'primary', 'secondary', 'tool', 'source')):
        errors.append('Original hammer, bag or prior grip was not restored')
    if not 0 < result['condition'] <= before['condition']:
        errors.append('Hammer broke, disappeared or had its wear refunded')
    if result['materials'] != dict(planks=[], nails=[], world=[]):
        errors.append('Crate recipe did not consume every exact seeded plank and nail')
    net_id = world['netId']
    if (world['present'] is not True or world['objects'] != 2 or world['index'] != 1
            or world['sprite'] != SPRITE or world['entity'] != ENTITY
            or not isinstance(net_id, str) or not net_id.isdecimal() or int(net_id) <= 0
            or {key: world[key] for key in ('x', 'y', 'z')} != build['target']
            or world['floor'] != before['world']['floor']):
        errors.append('Exact newly built stock crate or original floor differs')
    return errors


def evidence_errors(row, ids, selection):
    expected_ui = dict(recipe=ids['build']['recipe'], entity=ENTITY, target=ids['build']['target'],
                       skill=3, learned=True, funded=True, valid=True, enabled=True, propOnly=True, cheat=False)
    producer = NEAT_PRODUCER if 'Neat_Building_UIOnly' in selection.get('mods', ()) else PRODUCER
    if ((row['producer'], row['bodyType']) != (producer, 'ISBuildAction')
            or row['bodyDuration'] <= 1 or not row['bodyProgress'] or not row['tailProgress']
            or row['before'] != ids['baseline'] or row.get('buildUI') != expected_ui
            or row['editor'] != selection.get('options', {}).get('queue_editor_enabled', True)
            or row['bodyHands'] != dict(primary=ids['primaryId'], secondary=ids['secondaryId'])):
        return ['Stock Build panel, selected recipe, real availability, progress or unchanged real grip differs']
    prop = row.get('buildProp', {})
    if (prop.get('id') != ids['toolId'] or prop.get('source') != 'bag'
            or not isinstance(prop.get('model'), str) or not prop['model']):
        return ['Native animation Prop1 must use the exact kept hammer from its original bag']
    errors = settled(ids, row['beforeTail'])
    if row['beforeTail']['world'] != row['after']['world']:
        errors.append('The exact paid crate changed during the independent following action')
    # The fixture samples the crate on the first *progressing* drink tick.
    # SP can already have taken a sip. Host can still show the full bottle.
    order = [(action['type'], action['itemId']) for action in row['actions']
             if action['type'] in ('ISBuildAction', 'ISDrinkFluidAction')]
    if (order != [('ISBuildAction', False), ('ISDrinkFluidAction', ids['tailId'])]
            or not 0 < row['beforeTail']['tailAmount'] <= ids['baseline']['tailAmount']
            or not close(row['after']['tailAmount'], 0)):
        errors.append('The exact following drink must progress after construction and finish empty')
    if row['diagnostics']['transfers']:
        errors.append('Prop-only stock Build recipe generated an inventory transfer')
    return errors
