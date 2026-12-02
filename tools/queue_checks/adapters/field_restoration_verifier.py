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


def _terminal(ids, result):
    value = result.get('terminal')
    if (type(value) is not dict or value.get('source') != 'chosen-native-drying'
            or value.get('inputId') != ids['inputId'] or not isinstance(value.get('nativeRef'), str)
            or not value['nativeRef'] or type(value.get('editor')) is not bool or value.get('outcome') not in ('performed', 'stopped')
            or value.get('tailDisposition') not in ('retained', 'removed')
            or value['tailDisposition'] != ('retained' if ids['case'] != 'towel-stop' and(value['outcome']=='performed' or value['editor']) else 'removed')
            or ids['case'] == 'towel-stop' and (value['outcome'], value['tailDisposition']) != ('stopped', 'removed')):
        raise ValueError('missing or inconsistent chosen native drying terminal')
    return value


def result_errors(ids, result, *, authority):
    before = ids['baseline']
    case = ids['case']
    if (result.get('authority') is not authority or result['primary'] is not False or result['secondary'] is not False
            or result['worn'] is not True or any(result[key] != before[key] for key in ('case','bagId','tailId','tool'))):
        return ['field owner, hands, tool or worn bag differs']
    try:
        terminal = None if case == 'ground-fill' else _terminal(ids, result)
        if case == 'towel-stop':
            item = result['input']
            if (not item or any(item[key] != before['input'][key] for key in ('id','type')) or item['source'] != 'root'
                    or not 0 < item['uses'] < before['input']['uses'] or result['outputs']
                    or terminal['outputId'] is not False or result['tailAmount'] != before['tailAmount']):
                return ['walking stop did not preserve the paid towel and cancelled tail']
        else:
            outputs = result['outputs']
            completed = terminal is None or terminal['outcome'] == 'performed'
            expected_source = 'bag' if completed else 'root'
            expected_tail = 0 if terminal is None or terminal['tailDisposition'] == 'retained' else before['tailAmount']
            if (result['input'] is not False or len(outputs) != 1 or outputs[0]['id'] in
                    (ids['inputId'], ids['bagId'], ids['tailId'], ids.get('toolId')) or outputs[0]['source'] != expected_source
                    or outputs[0]['type'] != ids['outputType'] or result['tailAmount'] != expected_tail
                    or terminal is not None and terminal['outputId'] != outputs[0]['id']):
                return ['exact replacement, native terminal or actual tail settlement differs']
            if case == 'ground-fill' and (outputs[0]['uses'] != 1 or result['shovelled'] is not True):
                return ['ground was not collected exactly once']
    except (ValueError, KeyError, TypeError):
        return ['invalid field terminal or physical endpoint receipt']
    return []


def _lifecycle_errors(row, ids, selection):
    try:
        value = row['nativeDrying']; terminal = _terminal(ids, row['after'])
        if (terminal['editor'] is not selection.get('options',{}).get('queue_editor_enabled',True)
                or row.get('editor') is not terminal['editor']
                or value['type'] != 'ISDryMyself' or value['inputId'] != ids['inputId']
                or value['nativeRef'] != terminal['nativeRef'] or value['started'] is not True
                or value['callbacksUntouched'] is not True or value['nativeDrained'] is not True
                or value['stopSource'].replace('\\','/').rsplit('/',1)[-1] != 'ISDryMyself.lua'
                or value['performSource'].replace('\\','/').rsplit('/',1)[-1] != 'ISDryMyself.lua'
                or value['tailDisposition'] != terminal['tailDisposition']
                or value['tailStarted'] is not (terminal['tailDisposition'] == 'retained')
                or row['tailProgress'] is not value['tailStarted']
                or value['performed'] is not (terminal['outcome'] == 'performed')
                or value['stopped'] is not (terminal['outcome'] == 'stopped')
                or value['stopRequest'] != ('IsoPlayer.StopAllActionQueueWalking' if ids['case'] == 'towel-stop' else False)):
            return ['chosen native drying episode, callbacks or actual tail differs']
        events, stops = value['events'], value['stops']
        if terminal['outcome'] == 'stopped':
            expected = []
            for boundary in ('entry', 'returned'):
                returned = boundary == 'returned'
                expected.append(dict(boundary=boundary,phase='stop',succeeded=returned,nativeRef=value['nativeRef'],
                    source='disposable-jvm-stop',probeClass='net.alexredby.fieldstopprobe.Main',
                    nativeClass='zombie.characters.CharacterTimedActions.LuaTimedActionNew',
                    callbackObserved=returned,callbackSucceeded=returned,callbackUnchanged=True))
            if events != [] or stops != expected or any(type(event.get(key)) is not bool for event in stops
                    for key in ('succeeded','callbackObserved','callbackSucceeded','callbackUnchanged')):
                return ['missing exact native drying stop/callback evidence or unexpected completion']
        else:
            phases = ('perform', 'complete') if selection['kind'] == 'sp' else ('perform',)
            expected = [dict(boundary=boundary,phase=phase,succeeded=boundary=='finish',nativeRef=value['nativeRef'])
                        for phase in phases for boundary in ('begin','finish')]
            if stops != [] or events != expected or any(type(event.get('succeeded')) is not bool for event in events):
                return ['drying return lacks exact successful native perform/completion']
    except (ValueError, KeyError, TypeError, AttributeError):
        return ['invalid chosen native drying lifecycle evidence']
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
            or ground and row['tailProgress'] is not True):
        return ['field producer, body, exact input, duration or tail lifecycle missing']
    if not ground:
        errors = _lifecycle_errors(row, ids, selection)
        if errors: return errors
    if not ground and not (isfinite(row['finalWetness']) and 0 <= row['finalWetness'] < row['initialWetness']):
        return ['towel did not reduce wetness']
    if case == 'towel-stop' and not (0 < row['stoppedAfterUses'] < ids['baseline']['input']['uses']
                                     and row['after']['input']['uses'] <= row['stoppedAfterUses']):
        return ['no paid use before native movement cancellation or towel charge refunded']
    return []
