"""Independent physical and native-entry-point checks for the field bank."""
from math import isfinite


def seed_errors(ids):
    case = ids['case']
    before = ids['baseline']
    item = before['input']
    keys = ['bagId', 'inputId', 'tailId']
    ground = case == 'ground-fill'
    if ground:
        keys.append('toolId')
    expected = [ids[key] for key in keys]
    if (any(type(value) is not int for value in expected) or len(set(expected)) != len(expected)
            or before['case'] != case or before['bagId'] != ids['bagId'] or before['tailId'] != ids['tailId']
            or before['worn'] is not True or before['primary'] is not False or before['secondary'] is not False
            or item['id'] != ids['inputId'] or item['source'] != 'bag' or before['outputs'] or before['shovelled']
            or before['tailAmount'] <= 0):
        return ['field baseline identities, worn bag, empty hands or tail differ']
    if ground:
        tool = before['tool']
        kinds = {'dirt': 'Base.Dirtbag', 'gravel': 'Base.Gravelbag', 'sand': 'Base.Sandbag'}
        if (item['type'] != 'Base.EmptySandbag' or ids['outputType'] != kinds.get(ids['ground']['kind'])
                or tool != dict(id=ids['toolId'], type='Base.Shovel', source='bag', uses=False)):
            return ['ground collection did not start with the owned bag and shovel']
    elif (case not in ('towel-stop', 'towel-deplete') or item['type'] != 'Base.BathTowel'
          or ids['outputType'] != 'Base.BathTowelWet' or before['tool'] is not False
          or type(item['uses']) is not int or (item['uses'] != 1 if case == 'towel-deplete' else item['uses'] <= 1)):
        return ['incorrect towel charge or replacement type']
    return []


def result_errors(ids, result, *, authority):
    before = ids['baseline']
    case = ids['case']
    if (result.get('authority') is not authority or result['primary'] is not False or result['secondary'] is not False
            or result['worn'] is not True or any(result[key] != before[key] for key in ('case','bagId','tailId','tool'))):
        return ['field owner, hands, tool or worn bag differs']
    if case == 'towel-stop':
        item = result['input']
        if (not item or any(item[key] != before['input'][key] for key in ('id','type')) or item['source'] != 'root'
                or not 0 < item['uses'] < before['input']['uses'] or result['outputs']
                or result['tailAmount'] != before['tailAmount']):
            return ['walking stop did not preserve the paid towel and cancelled tail']
    else:
        outputs = result['outputs']
        if (result['input'] is not False or len(outputs) != 1 or outputs[0]['id'] in
                (ids['inputId'], ids['bagId'], ids['tailId'], ids.get('toolId')) or outputs[0]['source'] != 'bag'
                or outputs[0]['type'] != ids['outputType'] or result['tailAmount'] != 0):
            return ['exact replacement or tail settlement differs']
        if case == 'ground-fill' and (outputs[0]['uses'] != 1 or result['shovelled'] is not True):
            return ['ground was not collected exactly once']
    return []


def evidence_errors(row, ids, selection):
    case = ids['case']
    ground = case == 'ground-fill'
    expected = 'ISShovelGroundCursor.create' if ground else 'ISInventoryPaneContextMenu.onDryMyself'
    if (row['producer'] != expected or row['bodyType'] != ('ISShovelGround' if ground else 'ISDryMyself')
            or row['before'] != ids['baseline'] or row['selectedInputId'] != ids['inputId']
            or (case != 'towel-deplete' and row['bodyItemId'] != ids['inputId'])
            or (case == 'towel-deplete' and row['bodyItemId'] != ids['inputId']
                and not any(item['id'] == row['bodyItemId'] for item in row['after']['outputs']))
            or row['bodyProgress'] is not True or row['bodyDuration'] <= 1
            or row['tailProgress'] is not (case != 'towel-stop')):
        return ['field producer, body, exact input, duration or tail lifecycle missing']
    if not ground and not (isfinite(row['finalWetness']) and 0 <= row['finalWetness'] < row['initialWetness']):
        return ['towel did not reduce wetness']
    if case == 'towel-stop' and not (0 < row['stoppedAfterUses'] < ids['baseline']['input']['uses']
                                     and row['after']['input']['uses'] <= row['stoppedAfterUses']):
        return ['no paid use before native movement cancellation or towel charge refunded']
    return []
