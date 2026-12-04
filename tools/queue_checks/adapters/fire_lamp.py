"""Exact stock lamp conversion and grip-neutral battery maintenance receipts."""
import math
import re
import struct
from ..receipts import records
from .fire_extinguisher import same

CASES = ['lamp-modify', 'lamp-modify-editor-off', 'lamp-modify-stop', 'lamp-battery-control']


def roles(case):
    return [('bag', 'Base.Bag_Schoolbag')] + (
        [('battery', 'Base.Battery')] if case == 'lamp-battery-control' else
        [('driver', 'Base.Screwdriver'), ('scrap', 'Base.ElectronicsScrap')]
    ) + [('oldPrimary', 'Base.Pen'), ('oldSecondary', 'Base.Pencil'), ('book', 'Base.BookCarpentry1')]


def validate(selection):
    if not any(case in CASES for case in selection['cases']):
        return
    from .razor_restoration import MODS
    if (selection.get('mode') != 'toolkit' or selection.get('mods') != MODS
            or selection['kind'] == 'mp' and selection.get('options', {}).get('mp_host') is not True):
        raise ValueError('Lamp requires the selected pack without P4 and fresh SP/menu Host')


def _snapshot(value, prep, stage, outputs=None):
    if type(value) is not dict or set(value) != {'lamp', 'resources', 'outputs', 'bagWorn', 'primary', 'secondary', 'tailRead'}:
        return False
    battery, stop = prep['case'] == 'lamp-battery-control', prep['case'] == 'lamp-modify-stop'
    initial = stage == 'before'
    effect = stage in ('effect', 'insert-effect')
    expected_lamp = dict(objectIndex=prep.get('objectIndex'), sprite='lighting_indoor_01_8', canModify=True,
                         useBattery=battery or not initial and not stop, hasBattery=stage == 'insert-effect',
                         power=prep.get('installedPower') if stage == 'insert-effect' else 0, bulb='Base.LightBulb')
    if not same(value['lamp'], expected_lamp):
        return False
    if (value['bagWorn'] is not True or not same(value['tailRead'], stage == 'after' and not stop)
            or not same(value['primary'], prep['driver'] if not battery and not initial and (effect or stop) else prep['oldPrimary'])
            or not same(value['secondary'], (False if effect else prep['scrap']) if not battery and not initial and (effect or stop) else prep['oldSecondary'])):
        return False
    rows = value['resources']
    if type(rows) is not list or len(rows) != len(roles(prep['case'])):
        return False
    for n, (role, kind) in enumerate(roles(prep['case'])):
        row = rows[n]
        spent = not initial and (role == 'battery' or role == 'scrap' and not stop)
        location = ('absent' if spent else 'bag' if role in ('driver', 'scrap', 'battery') and
                    (initial or role == 'driver' and not effect and not stop) else 'root')
        expected = dict(id=prep[role], kind=kind, count=0 if spent else 1, location=location,
                        condition=False if spent else prep['resources'][n]['condition'],
                        uses=prep['resources'][n]['initialUses'] if not spent else 0)
        if not same(row, expected):
            return False
    if outputs is None:
        return same(value['outputs'], [])
    return same(value['outputs'], outputs)


def _completion(value):
    return (type(value) is dict and set(value) == {'transaction', 'kind', 'token', 'completed', 'nativeRemoved'}
            and type(value['transaction']) is int and -128 <= value['transaction'] <= 127 and value['transaction'] != 0
            and value['kind'] == 'ISLightActions' and type(value['token']) is str
            and re.fullmatch(r'[0-9a-fA-F]{8}(?:-[0-9a-fA-F]{4}){3}-[0-9a-fA-F]{12}', value['token']) is not None
            and value['completed'] is True and value['nativeRemoved'] is True)


def verify_case(case, selection, result, preparations, receipts, client, authority):
    issues = []
    outcome = dict(actor='client1', case=case, outcome={})
    if len(preparations) != 1 or len(receipts) != 1:
        return ['Missing or duplicate lamp authority trial'], outcome, None
    prep, receipt = preparations[0], receipts[0]
    battery, stop = case == 'lamp-battery-control', case == 'lamp-modify-stop'
    editor = case != 'lamp-modify-editor-off'
    duration = 60 if battery else 300
    resources = prep.get('resources')
    valid = type(resources) is list and len(resources) == len(roles(case))
    if valid:
        ids = []
        for entry, (role, kind) in zip(resources, roles(case)):
            if (type(entry) is not dict or set(entry) != {'role', 'kind', 'id', 'condition', 'initialUses'}
                    or entry.get('role') != role or entry.get('kind') != kind
                    or type(entry.get('id')) is not int or prep.get(role) != entry['id']
                    or type(entry.get('condition')) is not int or entry['condition'] < 0
                    or type(entry.get('initialUses')) is not int or entry['initialUses'] != (4 if role == 'battery' else 0)):
                valid = False
                break
            ids.append(entry['id'])
        valid = valid and len(set(ids)) == len(ids)
    if not valid:
        return ['Lamp exact prepared resource profile differs'], outcome, None
    for row in (prep, receipt):
        if row.get('case') != case or not same(row.get('trial'), 1):
            issues.append('Lamp authority case/trial differs')
    if (not same(prep.get('editor'), editor) or prep.get('actionType') != 'ISLightActions'
            or not same(prep.get('nativeDuration'), duration) or prep.get('sprite') != 'lighting_indoor_01_8'
            or type(prep.get('objectIndex')) is not int or prep['objectIndex'] < 0):
        issues.append('Lamp native producer/target differs')
    battery_uses = None
    if battery:
        power, max_uses = prep.get('installedPower'), prep.get('batteryMaxUses')
        if type(power) not in (int, float) or not 0 < power <= 1 or type(max_uses) is not int or not 0 < max_uses < 2**24:
            issues.append('Lamp exact battery input charge missing')
        else:
            # Java performs the multiplication as float before truncating to an int.
            battery_uses = math.floor(struct.unpack('f', struct.pack('f', max_uses * power))[0])
    if (not _snapshot(prep.get('baseline'), prep, 'before')
            or not same(result.get('before'), prep.get('baseline')) or not same(receipt.get('before'), prep.get('baseline'))):
        issues.append('Lamp initial source/grip/fixture differs')
    outputs = None
    if battery:
        value = result.get('after')
        outputs = value.get('outputs') if type(value) is dict else None
        if (type(outputs) is not list or len(outputs) != 1 or type(outputs[0]) is not dict
                or set(outputs[0]) != {'id', 'kind', 'condition', 'uses'} or type(outputs[0].get('id')) is not int
                or outputs[0]['id'] in ids or outputs[0].get('kind') != 'Base.Battery'
                or not same(outputs[0].get('uses'), battery_uses) or type(outputs[0].get('condition')) is not int):
            issues.append('Lamp native battery output identity/charge differs')
            outputs = []
    if (not _snapshot(result.get('after'), prep, 'after', outputs)
            or not same(receipt.get('after'), result.get('after')) or receipt.get('authority') is not True):
        issues.append('Lamp exact authoritative effect/resources/grip/reader differs')
    expected = dict(trial=1, status='passed', actionType='ISLightActions', nativeDuration=duration, editor=editor,
                    menu=True, noWalk=True, noP4=True, tailProgress=not stop, authorityVerified=True,
                    pickupCount=1 if battery else 2, equipCount=0 if battery else 2,
                    restoreCount=0 if stop or battery else 2, returnCount=0 if stop or battery else 1,
                    cleanupBeforeTail=not stop and not battery)
    if any(not same(result.get(k), v) for k, v in expected.items()):
        issues.append('Lamp native preparation/return evidence differs')
    if stop:
        delta = result.get('stopDelta')
        stopped = result.get('stopSnapshot')
        if type(delta) not in (int, float) or not 0 < delta < .15 or result.get('tailSnapshot') is not False:
            issues.append('Lamp early forceStop boundary differs')
        if not _snapshot(stopped, prep, 'after'):
            issues.append('Lamp stopped preparation spent or returned supplies')
    elif (result.get('stopDelta') is not False or result.get('stopSnapshot') is not False
            or not _snapshot(result.get('tailSnapshot'), prep, 'tail', outputs)):
        issues.append('Lamp reader preceded exact effect and cleanup')
    modes = ['AddBattery', 'RemoveBattery'] if battery else ['ModifyLamp']
    profiles = result.get('profiles')
    if type(profiles) is not list or len(profiles) != len(modes):
        issues.append('Lamp native action profile missing')
        profiles = []
    for profile, mode in zip(profiles, modes):
        expected_input = prep['battery'] if mode == 'AddBattery' else False if battery else prep['scrap']
        if (type(profile) is not dict or set(profile) != {'mode', 'input', 'progress', 'authorityCompletion', 'bodyEffect'}
                or profile.get('mode') != mode or not same(profile.get('input'), expected_input) or profile.get('progress') is not True):
            issues.append('Lamp native action exact input/mode/progress differs')
            continue
        if not stop and selection['kind'] == 'mp':
            if not _completion(profile['authorityCompletion']):
                issues.append('Lamp exact Host completion/native removal absent')
        elif profile['authorityCompletion'] is not False:
            issues.append('Unexpected lamp Host completion')
        if not stop and selection['kind'] == 'sp':
            stage = 'insert-effect' if mode == 'AddBattery' else 'tail' if battery else 'effect'
            if not _snapshot(profile['bodyEffect'], prep, stage, None if mode == 'AddBattery' else outputs):
                issues.append('Lamp local native complete effect absent')
        elif profile['bodyEffect'] is not False:
            issues.append('Unexpected lamp local effect')
    boundaries = result.get('boundaries')
    wanted = [dict(mode=mode, phase=phase, succeeded=True) for mode in modes
              for phase in (['perform'] if selection['kind'] == 'mp' else ['perform', 'complete'])]
    if stop:
        if not same(boundaries, []) and not same(boundaries, [dict(mode='ModifyLamp', phase='stop', succeeded=True)]):
            issues.append('Lamp forceStop completed native body')
    elif not same(boundaries, wanted):
        issues.append('Lamp native lifecycle differs')
    diagnostics = [row for row in records(client, '[FIRE_TEST] ', 'LAMP_DIAG') if row.get('case') == case]
    if diagnostics != [dict(case=case, trial=1, restoreCount=expected['restoreCount'], returnCount=expected['returnCount'])]:
        issues.append('Lamp final trial diagnostic differs')
    outcome['outcome'] = {key: result.get(key) for key in ('editor', 'before', 'after', 'profiles', 'stopDelta', 'restoreCount', 'returnCount')}
    return issues, outcome, None
