"""Real WashFix flat clothing menus, finite resources and native reset isolation."""
import json
import math
from pathlib import Path
import re

from . import craft

BATCH_CASES = ['borrowed-batch', 'borrowed-batch-partial', 'borrowed-batch-empty', 'borrowed-batch-lost']
CLOTHING_CASES = BATCH_CASES + ['borrowed-single-soap', 'cancel-after-pickup']
BODY_CASES = ['body-full', 'body-water-limited', 'body-cancel']
MIXED_PARTIAL = 'mixed-partial'
MIXED_CASES = ['mixed-all', MIXED_PARTIAL, 'mixed-reset-after-body']
BANDAGE_MULTIPLE = 'bandage-multiple'
BANDAGE_CASES = ['bandage-all', 'bandage-reset-after-body', BANDAGE_MULTIPLE]
CASES = CLOTHING_CASES + BODY_CASES + MIXED_CASES + BANDAGE_CASES
MODS = craft.MODS + ['WashFix']
GARMENTS = ['Base.Tshirt_DefaultTEXTURE_TINT', 'Base.Shirt_FormalWhite']
BEHAVIOR = 'compat.wash-clothing'


def definitions():
    return {'washing': {'status': 'ready', 'clients': 1, 'default_mods': MODS,
                        'cases': [dict(id=case, producer='fixture', capability='effect', kinds=['sp', 'mp'],
                                       languages=['EN'], modes=['native', 'toolkit']) for case in CASES]}}


def editor_enabled(selection, case):
    return selection['mode'] == 'toolkit' and case not in selection.get('options', {}).get('washing_editor_off_cases', [])


def validate(selection):
    cases, options = selection.get('cases'), selection.get('options', {})
    if (type(cases) is not list or not cases or cases != [case for case in CASES if case in cases]
            or selection.get('kind') not in ('sp', 'mp') or selection.get('mode') not in ('native', 'toolkit')
            or selection.get('languages') != ['EN'] or type(selection.get('clients', 1)) is not int
            or selection.get('clients', 1) != 1 or type(options) is not dict or options.get('world_template')
            or selection.get('actor', 'client1') != 'client1' or not set(MODS) <= set(selection.get('mods', []))
            or selection.get('kind') == 'mp' and options.get('mp_host') is not True):
        raise ValueError('Washing requires ordered cases, fresh SP/menu Host, one EN client and WashFix')
    if 'P4TidyUpMeister' in selection['mods'] or options.get('washing_without_p4', True) is not True:
        raise ValueError('Washing requires P4 absent')
    disabled = options.get('washing_editor_off_cases', [])
    if (type(disabled) is not list or disabled != [case for case in CLOTHING_CASES + [MIXED_PARTIAL, BANDAGE_MULTIPLE]
                                                   if case in disabled]
            or any(case not in cases for case in disabled) or disabled and selection['mode'] != 'toolkit'):
        raise ValueError('Washing editor-off controls require ordered supported cases')


def sources(project, selection):
    root = Path(project) / 'tests/native_queue'
    return [Path(__file__), Path(craft.__file__), *sorted((root / 'washing').rglob('*.lua')),
            *sorted((root / 'craft/scripts').rglob('*.txt')), root / 'health/shared/QueueHealthEvents.lua',
            *sorted((root / 'startup').rglob('*.lua'))]


def stage(project, output, game, jdk, selection, locations, runtime):
    validate(selection)
    craft.stage_common(project, output, game, jdk, selection, locations, runtime)


def complete(selection, role, text):
    return role == 'client1' and len(re.findall(r'\[WASHING_TEST\] COMPLETE(?:\s|$)', text)) == 1


def number(value):
    return type(value) in (int, float) and math.isfinite(value)


def same(a, b):
    # A relative tolerance can equate different inventory IDs on real saves.
    if type(a) is int and type(b) is int:
        return a == b
    if number(a) and number(b):
        return math.isclose(a, b, rel_tol=0, abs_tol=2e-5)
    if type(a) is not type(b):
        return False
    if isinstance(a, dict):
        return set(a) == set(b) and all(same(a[k], b[k]) for k in a)
    if isinstance(a, list):
        return len(a) == len(b) and all(same(x, y) for x, y in zip(a, b))
    return a == b


def matches(value, expected):
    return isinstance(value, dict) and all(k in value and same(value[k], v) for k, v in expected.items())


def sealed_wash_action(selection, record):
    if matches(record, dict(behavior=BEHAVIOR, sourceProof=True)):
        return True
    # WashFix prequeues its own back-transfer. The queue classifies that as an
    # ordinary transfer when P4 is absent, independently of pickup and washing.
    idle = dict(perform=0, complete=0, stop=0)
    return ('WashFix' in selection.get('mods', []) and 'P4TidyUpMeister' not in selection['mods']
            and selection.get('options', {}).get('washing_without_p4', True) is True
            and matches(record, dict(kind='ISInventoryTransferAction', behavior='native.ISInventoryTransferAction',
                                     sourceProof=True, pickup=False, returned=True, postReset=False,
                                     begin=idle, finish=idle, privateDeferrals=0)))


def started_timer(record, raw_duration, *, adjusted_duration=True):
    duration, modifier, maximum, native = (
        record.get(k) for k in ('duration', 'durationModifier', 'nativeMaxTime', 'nativeTime')
    )
    if not all(number(v) and v > 0 for v in (duration, modifier, maximum, native)):
        return False
    expected = raw_duration * modifier if adjusted_duration else raw_duration
    return (same(duration, expected) and type(native) is int and native == int(maximum)
            and math.isclose(maximum, duration * modifier, rel_tol=.05, abs_tol=1))


def ids(values):
    return type(values) is list and all(type(v) is int for v in values) and len(set(values)) == len(values)


def clothing(value):
    if (not isinstance(value, dict) or type(value.get('id')) is not int or value.get('kind') not in GARMENTS
            or value.get('transforming') is not False
            or not all(number(value.get(k)) and 0 <= value[k] <= 100 for k in ('blood', 'dirt', 'wetness'))):
        return False
    parts = value.get('parts')
    return (type(parts) is list and bool(parts) and all(isinstance(p, dict) and type(p.get('index')) is int
            and all(number(p.get(k)) and 0 <= p[k] <= 1 for k in ('blood', 'dirt')) for p in parts)
            and len({p['index'] for p in parts}) == len(parts))


def prepared(value, case):
    if not isinstance(value, dict) or value.get('case') != case or case not in CASES:
        return False
    count = 2 if case in BATCH_CASES + MIXED_CASES else 1
    sink, soap, garments = value.get('sink'), value.get('soap'), value.get('garments')
    partial_uses = {'borrowed-batch-partial': 1, MIXED_PARTIAL: 2}.get(case)
    if case == 'borrowed-batch-empty':
        if not same(soap, dict(uses=0)):
            return False
    elif (not isinstance(soap, dict) or type(soap.get('id')) is not int or soap.get('kind') != 'Base.Soap2'
          or type(soap.get('uses')) is not int
          or (soap['uses'] != partial_uses if partial_uses is not None else soap['uses'] <= count)):
        return False
    soap_ids = [soap['id']] if 'id' in soap else []
    return (type(value.get('actorId')) is int and type(value.get('bagId')) is int
            and value.get('bagType') == 'Base.Bag_ALICEpack_Army' and type(value.get('book')) is int
            and isinstance(sink, dict) and all(type(sink.get(k)) is int for k in ('x', 'y', 'z', 'objectIndex'))
            and sink['objectIndex'] >= 0 and sink.get('sprite') == 'location_business_office_generic_01_49'
            and sink.get('entity') == 'Base.WaterDispenser' and same(sink.get('capacity'), 15)
            and isinstance(sink.get('ownerToken'), str) and sink['ownerToken'].startswith(case + ':')
            and all(number(sink.get(k)) and sink[k] > 0 for k in ('amount', 'capacity'))
            and same(sink['amount'], sink['capacity']) and sink['amount'] < 10000
            and matches(sink, dict(moved=True, usesExternalWaterSource=False, canBeWaterPiped=True, inputLocked=True))
            and type(garments) is list and len(garments) == count
            and [v.get('kind') for v in garments if isinstance(v, dict)] == GARMENTS[:count]
            and all(clothing(v) and v['blood'] > 0 and v['dirt'] > 0 and v['wetness'] == 0
                    and v.get('requiredSoap') == sum(p['blood'] > 0 for p in v['parts'])
                    and type(v.get('requiredSoap')) is int and v['requiredSoap'] == 1
                    and type(v.get('requiredWater')) is int
                    and v['requiredWater'] == math.ceil(4 + sum(p['blood'] * 3 + p['dirt'] for p in v['parts']))
                    for v in garments)
            and sink['amount'] > sum(v['requiredWater'] for v in garments)
            and ids(value.get('allIds')) and value['allIds'] == sorted(value['allIds'])
            and ids([value['bagId'], value['book'], *soap_ids, *[v['id'] for v in garments]])
            and {value['bagId'], value['book'], *soap_ids, *[v['id'] for v in garments]} <= set(value['allIds']))


def body_snapshot(value):
    if not isinstance(value, dict) or not ids(value.get('makeupIds')):
        return False
    parts = value.get('parts')
    return (type(parts) is list and len(parts) == 18 and all(isinstance(p, dict) and type(p.get('index')) is int
            and p['index'] == i and all(number(p.get(k)) and 0 <= p[k] <= 1 for k in ('blood', 'dirt'))
            for i, p in enumerate(parts)))


def body_prepared(p, case):
    if not isinstance(p, dict) or case not in BODY_CASES + MIXED_CASES + BANDAGE_CASES or p.get('case') != case:
        return False
    sink, soap, makeup, body = (p.get(k) for k in ('sink', 'soap', 'makeup', 'body'))
    if not body_snapshot(body): return False
    return (type(p.get('actorId')) is int and type(p.get('book')) is int
            and isinstance(sink, dict) and all(type(sink.get(k)) is int for k in ('x', 'y', 'z', 'objectIndex'))
            and sink['objectIndex'] >= 0 and matches(sink, dict(sprite='location_business_office_generic_01_49', entity='Base.WaterDispenser',
                capacity=15, amount=1 if case == 'body-water-limited' else 15, moved=True, usesExternalWaterSource=False, canBeWaterPiped=True, inputLocked=True))
            and isinstance(sink.get('ownerToken'), str) and sink['ownerToken'].startswith(case + ':')
            and isinstance(soap, dict) and type(soap.get('id')) is int and soap.get('kind') == 'Base.Soap2'
            and type(soap.get('uses')) is int and soap['uses'] > 1
            and isinstance(makeup, dict) and type(makeup.get('id')) is int and makeup.get('kind') == 'Base.MakeUp_Crow'
            and isinstance(makeup.get('slot'), str) and makeup['slot'] == 'base:makeup_eyes'
            and matches(p.get('weather'), dict(precipitation=0, rain=0, snow=0, rainAlwaysClean=False))
            and body['makeupIds'] == [makeup['id']]
            and body['parts'][0]['blood'] > 0 and body['parts'][0]['dirt'] > 0
            and body['parts'][1]['blood'] == 0 and body['parts'][1]['dirt'] > 0
            and all(v['blood'] == v['dirt'] == 0 for v in body['parts'][2:])
            and matches(p, dict(requiredWater=2, requiredSoap=1, expectedDuration=70 if case == 'body-water-limited' else 140))
            and ids(p.get('allIds')) and p['allIds'] == sorted(p['allIds'])
            and ids([p['book'], soap['id'], makeup['id']]) and set([p['book'], soap['id'], makeup['id']]) <= set(p['allIds']))


def check_body_case(selection, row, p, receipt):
    if not isinstance(p, dict) or not body_prepared(p, p.get('case')):
        return ['Body native preparation/identity/seed differs']
    if not isinstance(row, dict) or not isinstance(receipt, dict): return ['Body actor/server evidence is not an object']
    cancel, enabled = p['case'] == 'body-cancel', selection['mode'] == 'toolkit'
    charged = 0 if cancel else 1 if p['case'] == 'body-water-limited' else 2
    issues = []
    def fail(reason): issues.append(reason + ': ' + p['case'])
    soap_list = dict(shape='java-list', count=1, ownOnly=True, items=[p['soap']])
    if (not matches(row, dict(status='passed', sourceMethodsUnchanged=True, nativeSourceVerified=True, localDeferrals=0,
            tailProgress=True, tailIndependent=True, originalTailStarted=not cancel, reset=cancel, lateSourceActions=0))
            or not matches(row.get('menu'), dict(method='WS.WMI_BuildWashMenu+ISContextMenu.onMouseUp', choice='yourself', exactArguments=True,
                actorMatches=True, sinkMatches=True, closeContextMatches=True, soapList=soap_list))
            or not isinstance(row.get('menu', {}).get('callback'), str)):
        fail('Real native Yourself menu/progress/reset evidence differs')
    expected_parts = [dict(v, blood=0, dirt=0) if i < charged else dict(v) for i, v in enumerate(p['body']['parts'])]
    remaining_ids = p['allIds'] if cancel else [v for v in p['allIds'] if v != p['makeup']['id']]
    water = p['sink']['amount'] - charged
    if (not matches(receipt, dict(case=p['case'], actorId=p['actorId'], bookId=p['book'], tailRead=True, allIds=remaining_ids,
            weather=p['weather'], body=dict(parts=expected_parts, makeupIds=[p['makeup']['id']] if cancel else []),
            soap=dict(p['soap'], uses=p['soap']['uses'] - int(not cancel), rootCount=1, totalCount=1),
            makeup=dict(p['makeup'], rootCount=int(cancel), totalCount=int(cancel), worn=cancel),
            sink=dict(source=p['sink'], amount=water, fluidAmount=water, pureWater=water > 0,
                moved=True, usesExternalWaterSource=False, canBeWaterPiped=True, inputLocked=True)))
            or not matches(row, {k: v for k, v in receipt.items() if k != 'case'}) or not same(row.get('actualResources'), receipt)):
        fail('Authoritative body/soap/water/makeup/identity cost or client view differs')
    records = row.get('records')
    if type(records) is not list or len(records) != 1 or not isinstance(records[0], dict):
        return issues + ['Exactly one original native body action required']
    record = records[0]
    if (not matches(record, dict(kind='ISWashYourself', actorId=p['actorId'], duration=p['expectedDuration'], progress=True,
            behavior='native.ISWashYourself', sourceProof=True, methodsUnchanged=True, sinkMatches=True,
            soaps=soap_list, requiredWater=2, requiredSoap=1)) or record.get('failedBoundary')):
        fail('Original native body class, actor, soap selection, duration or progress differs')
    begin, finish, shared = record.get('begin'), record.get('finish'), record.get('sharedFinish')
    for values in (begin, finish, shared):
        if not isinstance(values, dict) or set(values) != {'perform', 'complete', 'stop'} or not all(type(v) is int and 0 <= v <= 1 for v in values.values()):
            return issues + ['Body native boundary envelope missing or repeated']
    if not same(begin, finish): fail('Body native boundary did not finish once')
    if cancel:
        if begin['perform'] or begin['complete'] or any(shared.values()): fail('Canceled body action completed or claimed a shared effect')
        reset = row.get('resetProof')
        if (not matches(reset, dict(method='ISTimedActionQueue.clear', oldTailRemoved=True, freshIndependent=True))
                or not number(reset.get('progress')) or not 0 < reset['progress'] < .25
                or not all(type(reset.get(k)) is int for k in ('beforeGeneration', 'afterGeneration', 'freshGeneration'))
                or reset['afterGeneration'] <= reset['beforeGeneration'] or reset['freshGeneration'] != reset['afterGeneration']
                or not number(row.get('lateObservedMs')) or row['lateObservedMs'] < 3000):
            fail('Body reset/fresh reader/late-callback observation differs')
    else:
        phases = dict(perform=1, complete=int(selection['kind'] == 'sp'), stop=0)
        if not same(begin, phases) or not same(shared, {k: int(enabled) * v for k, v in phases.items()}):
            fail('Body bypassed common native lifecycle or entered legacy completion scope')
    return issues


def bandage_snapshot(value, kind=None):
    return (isinstance(value, dict) and type(value.get('id')) is int
            and (value.get('kind') == kind if kind else value.get('kind') in ('Base.BandageDirty', 'Base.Bandage', False))
            and type(value.get('favorite')) is bool
            and (value.get('blood') is False or number(value.get('blood')) and 0 <= value['blood'] <= 100)
            and all(type(value.get(k)) is int and value[k] in (0, 1) for k in ('rootCount', 'sourceCount', 'totalCount'))
            and value['rootCount'] + value['sourceCount'] <= value['totalCount'])


def bandage_prepared(p):
    spec = p.get('bandage')
    if (not isinstance(spec, dict) or spec.get('afterType') != 'Base.Bandage'
            or not number(spec.get('waterOverride')) or not .5 <= spec['waterOverride'] <= 10
            or type(spec.get('baselineClean')) is not list
            or not all(bandage_snapshot(v, 'Base.Bandage') and v['totalCount'] == 1 for v in spec['baselineClean'])):
        return False
    multiple = p['case'] == BANDAGE_MULTIPLE
    inputs = spec.get('inputs') if multiple else [spec]
    profiles = [True, False] if multiple else [True]
    if type(inputs) is not list or len(inputs) != len(profiles):
        return False
    for item, favorite in zip(inputs, profiles):
        if (not matches(item, dict(kind='Base.BandageDirty', afterType='Base.Bandage', favorite=favorite))
                or type(item.get('id')) is not int or not number(item.get('blood')) or not 0 <= item['blood'] <= 100
                or multiple and not same(item['blood'], 0)):
            return False
    baseline = spec['baselineClean']
    if multiple and (type(spec.get('controlId')) is not int
                     or not any(matches(v, dict(id=spec['controlId'], rootCount=1, sourceCount=0)) for v in baseline)):
        return False
    bandage_ids = [v['id'] for v in inputs + baseline]
    return (ids([p['book'], p['bagId'], p['soap']['id'], p['makeup']['id'], *[v['id'] for v in p['garments']], *bandage_ids])
            and all(value in p['allIds'] for value in bandage_ids))


def bandage_result(p, value, reset):
    if (not isinstance(value, dict) or not same(value.get('baselineClean'), p['bandage']['baselineClean'])
            or type(value.get('created')) is not list):
        return None
    spec = p['bandage']
    multiple = p['case'] == BANDAGE_MULTIPLE
    inputs = spec['inputs'] if multiple else [spec]
    sources = value.get('inputs') if multiple else [value.get('input')]
    if (type(sources) is not list or len(sources) != len(inputs)
            or any(not bandage_snapshot(source) or source['id'] != item['id'] for source, item in zip(sources, inputs))):
        return None
    if reset:
        source = sources[0]
        if (value['created'] or not matches(source, dict(kind=spec['kind'], favorite=True, blood=spec['blood'], totalCount=1))
                or source['rootCount'] + source['sourceCount'] != 1): return None
        return [v for v in p['allIds'] if v != p['makeup']['id']]
    absent = dict(kind=False, favorite=False, blood=False, rootCount=0, sourceCount=0, totalCount=0)
    if any(not matches(source, absent) for source in sources) or len(value['created']) != len(inputs):
        return None
    outputs = {}
    for result in value['created']:
        if (not bandage_snapshot(result, spec['afterType']) or result['id'] in p['allIds']
                or result['favorite'] in outputs
                or not matches(result, dict(blood=0, rootCount=0, sourceCount=1, totalCount=1))):
            return None
        outputs[result['favorite']] = result['id']
    if set(outputs) != {item['favorite'] for item in inputs} or not ids(list(outputs.values())):
        return None
    removed = {p['makeup']['id'], *(item['id'] for item in inputs)}
    return sorted([v for v in p['allIds'] if v not in removed] + list(outputs.values()))


def check_mixed_case(selection, row, p, receipt):
    if not prepared(p, p.get('case')) or not body_prepared(p, p.get('case')):
        return ['Mixed washing preparation differs']
    if not isinstance(row, dict) or not isinstance(receipt, dict): return ['Mixed evidence is not an object']
    is_bandage = p['case'] in BANDAGE_CASES
    if is_bandage and not bandage_prepared(p): return ['Native bandage preparation/source identity differs']
    multiple = p['case'] == BANDAGE_MULTIPLE
    bandages = (p['bandage']['inputs'] if multiple else [p['bandage']]) if is_bandage else []
    partial = p['case'] == MIXED_PARTIAL
    reset = p['case'] in ('mixed-reset-after-body', 'bandage-reset-after-body')
    enabled = editor_enabled(selection, p['case'])
    removed_ids = {p['makeup']['id']}
    if partial:
        if not ids([p['makeup']['id'], p['soap']['id'], p['book'], p['bagId'], *[v['id'] for v in p['garments']]]):
            return ['Mixed partial preparation reused a physical resource ID']
        removed_ids.add(p['soap']['id'])
    final_ids = (bandage_result(p, receipt.get('bandage'), reset) if is_bandage
                 else [v for v in p['allIds'] if v not in removed_ids])
    if final_ids is None: return ['Native old/new bandage identity/favorite/direct endpoint differs']
    issues=[]
    def fail(reason): issues.append(reason + ': ' + p['case'])
    if (not matches(row, dict(status='passed',mixed=True,sourceMethodsUnchanged=True,tailProgress=True,tailIndependent=True,
            lateSourceActions=0,reset=reset,originalTailStarted=not reset))
            or not matches(row.get('menu'),dict(method='WS.WMI_BuildWashMenu+ISContextMenu.onMouseUp',choice='mixed-all',exactArguments=True,
                noSoap=partial,requested=len(p['garments']),bagWorn=True,washYourself=True,cleanBandages=is_bandage,soapId=p['soap']['id'],soapUses=p['soap']['uses']))):
        fail('Real mixed All dispatch or independent tail differs')
    menu = row.get('menu')
    inputs = menu.get('inputIds') if isinstance(menu, dict) else None
    if not ids(inputs) or sorted(inputs) != sorted(v['id'] for v in p['garments']):
        return issues + ['Mixed All selected foreign/duplicate clothing']
    if partial and (not isinstance(menu.get('callback'), str) or not menu['callback']
                    or row.get('editor') is not enabled):
        fail('Mixed partial menu callback or live editor setting differs')
    bandage_ids = menu.get('bandageInputIds') if is_bandage else []
    if not ids(bandage_ids) or sorted(bandage_ids) != sorted(item['id'] for item in bandages):
        return issues + ['Mixed All selected foreign/duplicate bandages']
    if multiple and (not matches(row, dict(editor=enabled, bandagesBeforeReader=True))
                     or not isinstance(menu.get('callback'), str) or not menu['callback']):
        fail('Multiple bandage menu, live editor or pre-reader endpoints differ')
    if not matches(menu.get('soapList'),dict(shape='java-list',count=1,ownOnly=True,items=[p['soap']])): fail('Mixed actual native soap list differs')
    clean_parts=[dict(v,blood=0,dirt=0)for v in p['body']['parts']]
    soap_used = 2 if partial else 1 + (0 if reset else sum(v['requiredSoap'] for v in p['garments']))
    water_used=2+(0 if reset else sum(v['requiredWater']for v in p['garments'])+(len(bandages)*p['bandage']['waterOverride'] if is_bandage else 0))
    water_left = p['sink']['amount'] - water_used
    # Native FluidContainer drops its only fluid entry at exact depletion.
    pure_water = not (multiple and same(water_left, 0))
    if (not matches(receipt,dict(case=p['case'],actorId=p['actorId'],bagId=p['bagId'],bagType=p['bagType'],bagRootCount=1,
            bookId=p['book'],tailRead=True,allIds=final_ids,weather=p['weather'],
            body=dict(parts=clean_parts,makeupIds=[]),makeup=dict(p['makeup'],rootCount=0,totalCount=0,worn=False),
            soap=dict(p['soap'],uses=p['soap']['uses']-soap_used,rootCount=int(not partial),totalCount=int(not partial)),
            sink=dict(source=p['sink'],amount=water_left,fluidAmount=water_left,pureWater=pure_water,
                moved=True,usesExternalWaterSource=False,canBeWaterPiped=True,inputLocked=True)))
            or not matches(row,{k:v for k,v in receipt.items()if k!='case'})):
        fail('Mixed authoritative body/clothing costs, makeup or IDs differ')
    if partial and (not same(receipt.get('depletedUses'), 0) or 'soapRemoval' in receipt or 'removalObserved' in row):
        fail('Authority did not observe the original Soap2 reach zero uses through washing')
    garments=receipt.get('garments'); local=row.get('actualResources')
    if type(garments)is not list or len(garments)!=len(p['garments']) or not all(clothing(v)for v in garments): return issues+['Mixed clothing receipts missing']
    for actual,before in zip(garments,p['garments']):
        if not matches(actual,dict(id=before['id'],kind=before['kind'],totalCount=1)) or type(actual.get('rootCount'))is not int or actual.get('rootCount')not in (0,1) or actual.get('sourceCount')!=1-actual['rootCount']:
            fail('Mixed exact garment endpoint differs')
        elif reset:
            if not matches(actual,{k:before[k]for k in ('blood','dirt','parts')}) or actual['wetness']!=0: fail('Reset changed unpaid clothing')
        elif (actual['sourceCount']!=1 or actual['blood']!=0 or actual['dirt']!=0 or not same(actual['parts'],[dict(v,blood=0,dirt=0)for v in before['parts']])):
            fail('Mixed native clothes washing/return incomplete')
    if not isinstance(local,dict): fail('Mixed client resource snapshot missing')
    else:
        for key,value in receipt.items():
            if key == 'depletedUses' and partial and selection['kind'] == 'mp' and key not in local:
                continue
            if key!='garments'and not same(local.get(key),value): fail('Mixed client/server resource desync')
        observed=local.get('garments')
        if type(observed)is not list or len(observed)!=len(p['garments']) or not all(clothing(v)for v in observed): fail('Mixed client garment view missing')
        elif any(not matches(a,{k:v for k,v in b.items()if k!='wetness'})for a,b in zip(observed,garments)): fail('Mixed client/server garment desync')
    body=row.get('bodyEvidence',{}); records=body.get('records')if isinstance(body,dict)else None
    phases=dict(perform=1,complete=int(selection['kind']=='sp'),stop=0)
    if (not matches(body,dict(sourceMethodsUnchanged=True,nativeSourceVerified=True,localDeferrals=0,tailProgress=True,tailIndependent=True,
            originalTailStarted=not reset,reset=False,lateSourceActions=0)) or type(records)is not list or len(records)!=1
            or not matches(records[0],dict(kind='ISWashYourself',actorId=p['actorId'],duration=140,progress=True,behavior='native.ISWashYourself',
                sourceProof=True,methodsUnchanged=True,sinkMatches=True,requiredWater=2,requiredSoap=1,
                soaps=dict(shape='java-list',count=1,ownOnly=True,items=[p['soap']]),begin=phases,finish=phases,
                sharedFinish={k:int(enabled)*v for k,v in phases.items()})) or records[0].get('failedBoundary')):
        fail('Mixed body did not pay through the unchanged common native lifecycle')
    elif partial and not started_timer(records[0], p['expectedDuration'], adjusted_duration=False):
        fail('Mixed partial body timer did not start at the native paid duration')
    records=row.get('records')
    if type(records)is not list or not all(isinstance(v,dict)for v in records): return issues+['Mixed clothing action records absent']
    before_by_id={v['id']:v for v in p['garments']}
    before_by_id.update({item['id']: dict(item, dirt=0) for item in bandages})
    washes=[v for v in records if v.get('kind')=='ISWashClothing']
    if not reset and [v.get('id')for v in washes]!=inputs+bandage_ids: fail('Mixed native washes missing/duplicated/reordered')
    if partial:
        expected_progress = [dict(kind='body'), *[
            dict(id=item_id, kind=phase) for item_id in inputs for phase in ('pickup', 'wash', 'return')
        ]]
        if not same(row.get('progression'), expected_progress):
            fail('Mixed partial body, pickup, wash and original-container return progression differs')
    for value in records:
        item_id,kind=value.get('id'),value.get('kind')
        original=before_by_id.get(item_id) if type(item_id) is int else None
        if original is None or kind not in ('ISWashClothing','ISInventoryTransferAction','WMI_WaitForInvUpdate')or value.get('revivedAfterReset')or value.get('methodsUnchanged')is not True: fail('Mixed foreign/revived/changed action');continue
        begin=value.get('begin'); finish=value.get('finish')
        if not isinstance(begin,dict)or set(begin)!={'perform','complete','stop'}or not all(type(n)is int and 0<=n<=1 for n in begin.values())or not same(begin,finish)or value.get('failedBoundary'): fail('Mixed native clothing lifecycle repeated/incomplete')
        if is_bandage:
            legacy=enabled and matches(value,dict(behavior='compat.selected-chains',sourceProof=True))
            fallback=value.get('behavior')is None and value.get('sourceProof')is False and value.get('reviewedNativeFallback')is True
            if fallback and kind=='ISInventoryTransferAction': fallback=matches(value.get('fallbackFacts'),dict(classMatches=True,constructorMatches=True,classCompleteNil=True,instanceCompleteNil=True,approvedConstructor=True))
            native=kind=='ISInventoryTransferAction'and matches(value,dict(behavior='native.ISInventoryTransferAction',sourceProof=True))
            if not (legacy or fallback or native): fail('Bandage aggregate unknown legacy/native source binding')
            expected_perform=(value.get('legacyBegin')if legacy and reset and kind!='ISWashClothing'else int(legacy and not reset and value.get('progress')is True))
            if type(expected_perform)is not int or expected_perform not in (0,1): fail('Bandage repeated legacy boundary')
            if not matches(value,dict(legacyBegin=expected_perform,legacyFinish=expected_perform,privateDeferrals=expected_perform)):
                fail('Bandage legacy perform/private deferral differs')
        elif enabled:
            if not sealed_wash_action(selection, value): fail('Mixed clothes lack sealed shared producer or native return')
        elif not(value.get('behavior')is None and value.get('sourceProof')is False or kind=='ISInventoryTransferAction'and matches(value,dict(behavior='native.ISInventoryTransferAction',sourceProof=True))): fail('Mixed queue-off ownership differs')
        if (not enabled or is_bandage)and not same(begin,dict(perform=0,complete=0,stop=0)): fail('Mixed native cleanup claimed shared lifecycle')
        if kind=='ISWashClothing':
            no_soap = partial and item_id == inputs[1]
            duration = max(100, min(800, min(500, (original['blood'] + original['dirt']) * 15) * (5 if no_soap else 1)))
            if not matches(value,dict(noSoap=no_soap,bloodAmount=original['blood'],dirtAmount=original['dirt']))or not number(value.get('duration'))or value['duration']<duration: fail('Mixed native washing timing/profile differs')
            if partial:
                soap_at_start = (dict(present=False, ownRoot=False, uses=0) if no_soap
                                 else dict(present=True, ownRoot=True, id=p['soap']['id'], uses=1))
                if (not started_timer(value, duration) or value.get('sinkMatches') is not True
                        or not same(value.get('soapAtStart'), soap_at_start)):
                    fail('Mixed partial native Java timer, sink or last soap dose differs')
            if reset:
                if value.get('progress')or any(begin.values()): fail('Mixed reset allowed unpaid clothes wash')
            elif not matches(value,dict(progress=True,inputRoot=True))or not same(begin,dict(perform=int(enabled and not is_bandage),complete=int(enabled and not is_bandage and selection['kind']=='sp'),stop=0)): fail('Mixed clothes bypassed paid shared lifecycle')
        if partial and not matches(value, dict(privateDeferrals=0, legacyBegin=0, legacyFinish=0)):
            fail('Mixed partial clothing entered private completion scope')
        if partial and kind == 'ISInventoryTransferAction' and value.get('endpointsMatch') is not True:
            fail('Mixed partial transfer did not use the declared bag and root')
        if kind=='ISInventoryTransferAction'and value.get('progress')and selection['kind']=='mp'and(not number(value.get('transactionDuration'))or value['transactionDuration']<=1): fail('Mixed native transfer cost absent')
    if is_bandage:
        if not matches(row,dict(bandageMode=True,newBandageTransfers=0)) or not matches(menu,dict(bandageWater=p['bandage']['waterOverride'])):
            fail('Bandage All selection or forbidden synthetic timed return differs')
        if type(row.get('localDeferrals'))is not int or row['localDeferrals']!=sum(v.get('privateDeferrals',0)for v in records): fail('Bandage private deferrals not tied to exact actions')
        for value in records:
            if type(value.get('privateDeferrals'))is not int or value['privateDeferrals']not in (0,1): fail('Bandage repeated/unbound private deferral')
            if not enabled and (value.get('privateDeferrals')or value.get('legacyBegin')or value.get('legacyFinish')): fail('Queue-off bandage claimed legacy boundary')
            if value.get('kind') != 'ISWashClothing' or value.get('id') not in bandage_ids:
                continue
            source = before_by_id[value['id']]
            if not matches(value, dict(afterType=source['afterType'], favorite=source['favorite'],
                                       waterOverride=p['bandage']['waterOverride'], returnContainerMatches=True)):
                fail('Native transforming wash lost favorite/water/return-container identity')
            if multiple and not started_timer(value, 100):
                fail('Transforming wash did not start at the native duration')
        for item in bandages:
            transfers = [v for v in records if v.get('kind') == 'ISInventoryTransferAction'
                         and v.get('id') == item['id'] and not v.get('postReset')]
            if not reset and (len(transfers) != 1 or not matches(
                    transfers[0], dict(pickup=True, returned=False, progress=True, reviewedBandagePickup=True))):
                fail('Bandage exact native pickup/direct return path differs')
    elif row.get('localDeferrals')!=0: fail('Shared mixed clothing entered private completion scope')
    if row.get('waitsObserved')!=sum(v.get('kind')=='WMI_WaitForInvUpdate'for v in records): fail('Mixed natural wait count differs')
    if not reset:
        if row.get('returnsBeforeRead')is not True: fail('Mixed returns did not precede independent reader')
        for ident in inputs or []:
            transfers=[v for v in records if v.get('kind')=='ISInventoryTransferAction'and v.get('id')==ident and not v.get('postReset')]
            if len(transfers)!=2 or not matches(transfers[0],dict(pickup=True,returned=False,progress=True))or not matches(transfers[1],dict(pickup=False,returned=True,progress=True)): fail('Mixed exact paid pickup/return chain differs')
    else:
        proof=row.get('resetProof');paid=proof.get('paid')if isinstance(proof,dict)else None
        if (not matches(proof,dict(method='ISTimedActionQueue.clear',afterPaidBody=True,beforeClothesWash=True,oldTailRemoved=True,freshIndependent=True))
                or not all(type(proof.get(k))is int for k in ('beforeGeneration','afterGeneration','freshGeneration'))
                or proof['afterGeneration']<=proof['beforeGeneration']or proof['freshGeneration']!=proof['afterGeneration']
                or not number(row.get('lateObservedMs'))or row['lateObservedMs']<3000
                or not matches(paid,dict(body=dict(parts=clean_parts,makeupIds=[]),soapUses=p['soap']['uses']-1,waterAmount=p['sink']['amount']-2,makeupRootAbsent=True))):
            fail('Mixed reset lacked actual paid body proof/fresh generation')
        if isinstance(paid,dict):
            if is_bandage:
                if (proof.get('beforeBandageWash') is not True
                        or not same(paid.get('bandage'), receipt['bandage'])):
                    fail('Unwashed bandage changed after reset')
            paid_garments=paid.get('garments')
            if type(paid_garments)is not list or len(paid_garments)!=len(p['garments']) or any(not matches(a,{k:v[k]for k in ('id','kind','blood','dirt','parts')})for a,v in zip(paid_garments,p['garments'])): fail('Mixed reset preceded dirty clothing proof')
            else:
                for paid_item,actual in zip(paid_garments,garments):
                    if type(paid_item.get('rootCount'))is not int or paid_item['rootCount']not in (0,1)or paid_item.get('sourceCount')!=1-paid_item['rootCount']:
                        fail('Mixed paid checkpoint endpoint missing');continue
                    pickups=[v for v in records if v.get('id')==actual['id']and v.get('kind')=='ISInventoryTransferAction'and v.get('pickup')and v.get('progress')]
                    if (paid_item['rootCount']or actual['rootCount'])and not pickups: fail('Mixed root retention has no paid native pickup')
                    if not matches(paid_item, dict(rootCount=actual['rootCount'], sourceCount=actual['sourceCount'])):
                        fail('Unwashed clothing changed containers after reset')
    return issues


def check_case(selection, row, prep, receipt):
    if not isinstance(row, dict) or not isinstance(prep, dict) or not isinstance(receipt, dict):
        return ['Washing actor/server receipt is not an object']
    case = prep.get('case')
    if not all(side.get('p4Absent') is True for side in (row, prep)):
        return ['Washing requires live P4 absence on both peers']
    if case not in BODY_CASES and not all(side.get('waterRuleVerified') is True for side in (row, prep)):
        return ['Washing water rule binding was not verified on both peers']
    records = row.get('records')
    if type(records) is not list or not all(isinstance(v, dict) for v in records):
        return ['Native washing action observations missing']
    if (type(row.get('lateSourceActions')) is not int or row['lateSourceActions'] != 0
            or any(key in row for key in ('replayProof', 'ownedCleanupActions', 'creationOverflow'))
            or any(v.get('postReset', False) is not False or v.get('revivedAfterReset', False) is not False
                   or 'ownedRestore' in v or 'creation' in v for v in records)):
        return ['Unexpected action or obsolete cleanup evidence after washing reset']
    if case in MIXED_CASES + BANDAGE_CASES:
        return check_mixed_case(selection, row, prep, receipt)
    if case in BODY_CASES:
        return check_body_case(selection, row, prep, receipt)
    if not prepared(prep, case):
        return ['Washing native preparation/identity/resource envelope differs']
    cancel, enabled = prep['case'] == 'cancel-after-pickup', editor_enabled(selection, prep['case'])
    batch = case in BATCH_CASES
    initial_soap = prep['soap']
    menu = row.get('menu')
    issues = []
    def fail(reason):
        issues.append(reason + ': ' + prep['case'])
    if batch and row.get('editor') is not enabled:
        fail('Live washing editor setting differs')
    if (not matches(row, dict(status='passed', sourceMethodsUnchanged=True, localDeferrals=0, tailProgress=True, tailIndependent=True,
                             lateSourceActions=0, reset=cancel, originalTailStarted=not cancel,
                             returnsBeforeRead=not cancel))
            or not matches(menu, dict(method='WS.WMI_BuildWashMenu+ISContextMenu.onMouseUp',
                    exactArguments=True, noSoap=batch, requested=len(prep['garments']), bagWorn=True,
                    soapUses=initial_soap['uses'], choice='bag-aggregate' if batch else 'bag-individual'))
            or menu.get('soapId') != initial_soap.get('id')
            or not isinstance(menu.get('callback'), str)):
        fail('Real native menu, callbacks, tail or reset contract differs')
    input_ids = menu.get('inputIds') if isinstance(menu, dict) else None
    if not ids(input_ids) or sorted(input_ids) != sorted(v['id'] for v in prep['garments']):
        fail('Native flat menu selected another physical clothing batch')
    soaps = menu.get('soapList') if isinstance(menu, dict) else None
    expected_menu_soap = [initial_soap] if 'id' in initial_soap else []
    if (not isinstance(soaps, dict) or soaps.get('shape') not in ('lua-table', 'java-list')
            or not matches(soaps, dict(count=len(expected_menu_soap), ownOnly=True, items=expected_menu_soap))
            or soaps.get('truncated')):
        fail('Actual native soap-list argument shape or exact items differ')
    gone = case in ('borrowed-batch-partial', 'borrowed-batch-lost')
    final_ids = [item_id for item_id in prep['allIds'] if not gone or item_id != initial_soap['id']]
    if (not matches(receipt, dict(case=case, actorId=prep['actorId'], bagId=prep['bagId'], bagType=prep['bagType'],
                                  bagRootCount=1, bookId=prep['book'], tailRead=True, allIds=final_ids))
            or not matches(row, {k: v for k, v in receipt.items() if k != 'case'})):
        fail('Native authority identity, conservation or reader receipt differs')
    retained = bool(expected_menu_soap) and not gone
    soap_uses = initial_soap['uses'] - (0 if cancel else sum(v['requiredSoap'] for v in prep['garments'])) if retained else 0
    if not same(receipt.get('soap'), dict(initial_soap, uses=soap_uses, rootCount=int(retained), totalCount=int(retained))):
        fail('Actual soap uses or membership differ from native covered-part charges')
    if case == 'borrowed-batch-partial' and not same(receipt.get('depletedUses'), 0):
        fail('Authority did not observe the original Soap2 reach zero uses')
    if case == 'borrowed-batch-lost' and ids(input_ids) and len(input_ids) == 2:
        first_id, second_id = input_ids
        first = next((v for v in prep['garments'] if v['id'] == first_id), None)
        if (not first or not same(receipt.get('soapRemoval'), dict(case=case, actorId=prep['actorId'],
                id=initial_soap['id'], kind=initial_soap['kind'], remainingUses=initial_soap['uses'] - 1,
                firstId=first_id, secondId=second_id, sourceBagId=prep['bagId'],
                waterAmount=prep['sink']['amount'] - first['requiredWater'], authorityAbsent=True))
                or not same(row.get('removalObserved'), dict(id=initial_soap['id'], firstId=first_id,
                        secondId=second_id, afterSteps=3))):
            fail('Soap loss lacked exact paid-wash boundary, authority receipt or client replication')
    elif 'soapRemoval' in receipt or 'removalObserved' in row:
        fail('Unexpected soap removal outside the declared loss scenario')
    expected_water = prep['sink']['amount'] - (0 if cancel else sum(v['requiredWater'] for v in prep['garments']))
    if not matches(receipt.get('sink'), dict(source=prep['sink'], amount=expected_water, fluidAmount=expected_water, pureWater=True,
                                            moved=True, usesExternalWaterSource=False, canBeWaterPiped=True, inputLocked=True)):
        fail('Actual finite sink water debit differs')
    garments = receipt.get('garments')
    if type(garments) is not list or len(garments) != len(prep['garments']) or not all(clothing(v) for v in garments):
        return issues + ['Washing final clothing snapshots missing']
    for actual, before in zip(garments, prep['garments']):
        if not matches(actual, dict(id=before['id'], kind=before['kind'], totalCount=1,
                                    rootCount=int(cancel), sourceCount=int(not cancel))):
            fail('Same-ID clothing was duplicated, transformed or returned to another endpoint')
        if cancel:
            if not matches(actual, {k: before[k] for k in ('blood', 'dirt', 'parts')}):
                fail('Canceled wash changed clothing')
        elif (actual['blood'] != 0 or actual['dirt'] != 0
              or not same(actual['parts'], [dict(p, blood=0, dirt=0) for p in before['parts']])):
            fail('Native wash did not clean covered blood/dirt')
    local = row.get('actualResources')
    if not isinstance(local, dict):
        fail('Independent local resource snapshot missing')
    else:
        # Wetness dries naturally between client and server observations.
        for key, value in receipt.items():
            if key not in ('garments', 'soapRemoval', 'depletedUses') and not same(local.get(key), value):
                fail('Client and server resources disagree')
        observed = local.get('garments')
        if type(observed) is not list or len(observed) != len(garments) or not all(clothing(v) for v in observed):
            fail('Client clothing view missing')
        else:
            for a, b in zip(observed, garments):
                if not matches(a, {k: v for k, v in b.items() if k != 'wetness'}):
                    fail('Client and server clothing views disagree')
    if cancel:
        reset = row.get('resetProof')
        if (not matches(reset, dict(method='ISTimedActionQueue.clear', id=prep['garments'][0]['id'],
                                   rootObserved=True, oldTailRemoved=True, freshIndependent=True))
                or not number(reset.get('progress')) or not 0 < reset['progress'] < .25
                or not all(type(reset.get(k)) is int for k in ('beforeGeneration', 'afterGeneration', 'freshGeneration'))
                or reset['afterGeneration'] <= reset['beforeGeneration']
                or reset['freshGeneration'] != reset['afterGeneration']
                or not number(row.get('lateObservedMs')) or row['lateObservedMs'] < 3000):
            fail('Native reset, fresh generation or late-callback observation missing')
    washes = [v for v in records if v.get('kind') == 'ISWashClothing']
    transfers = [v for v in records if v.get('kind') == 'ISInventoryTransferAction' and v.get('postReset') is not True]
    waits = [v for v in records if v.get('kind') == 'WMI_WaitForInvUpdate']
    if type(row.get('waitsObserved')) is not int or row['waitsObserved'] != len(waits):
        fail('Natural inventory-wait observation count differs')
    for wait in waits:
        if (wait.get('id') not in {v['id'] for v in prep['garments']} or wait.get('duration') != 1
                or type(wait.get('duration')) not in (int, float)
                or not matches(wait.get('begin'), dict(perform=int(enabled)))):
            fail('Original one-tick inventory wait binding or native boundary differs')
    if [v.get('id') for v in washes] != input_ids:
        fail('Native washes missing, duplicated or reordered')
    if batch and ids(input_ids) and not same(row.get('progression'),
            [dict(id=item_id, kind=phase) for item_id in input_ids for phase in ('pickup', 'wash', 'return')]):
        fail('Native progress did not follow each pickup, wash and original-container return')
    for r in records:
        if not matches(r, dict(methodsUnchanged=True)):
            fail('Original native washing source methods changed')
        if enabled:
            if not sealed_wash_action(selection, r):
                fail('Sealed washing family/source method proof differs')
        else:
            unclassified = r.get('behavior') is None and r.get('sourceProof') is False
            native_transfer = r.get('kind') == 'ISInventoryTransferAction' and matches(r, dict(behavior='native.ISInventoryTransferAction', sourceProof=True))
            if not (unclassified or native_transfer):
                fail('Disabled queue claimed foreign integration ownership')
        if r.get('kind') not in ('ISWashClothing', 'ISInventoryTransferAction', 'WMI_WaitForInvUpdate') or r.get('id') not in {v['id'] for v in prep['garments']}:
            fail('Foreign native action in washing family observations')
        begin, finish = r.get('begin'), r.get('finish')
        if (not isinstance(begin, dict) or set(begin) != {'perform', 'complete', 'stop'}
                or not all(type(v) is int and 0 <= v <= 1 for v in begin.values()) or not same(begin, finish)
                or r.get('failedBoundary')):
            fail('Native shared lifecycle boundary was repeated or not finished')
        if not enabled and not same(begin, dict(perform=0, complete=0, stop=0)):
            fail('Shared washing lifecycle was claimed without enabled family ownership')
    original_by_id = {v['id']: v for v in prep['garments']}
    for index, r in enumerate(washes):
        before = original_by_id.get(r.get('id'))
        if before is None:
            fail('Foreign native wash action');continue
        no_soap = (case == 'borrowed-batch-empty'
                   or index > 0 and case in ('borrowed-batch-partial', 'borrowed-batch-lost'))
        raw_duration = max(100, min(800, min(500, (before['blood'] + before['dirt']) * 15) * (5 if no_soap else 1)))
        if batch and not started_timer(r, raw_duration):
            fail('Native Java time did not use this garment’s soap mode')
        if (not matches(r, dict(progress=True, inputRoot=True, noSoap=no_soap, bloodAmount=before['blood'], dirtAmount=before['dirt']))
                or not number(r.get('duration')) or r['duration'] < raw_duration
                or not matches(r.get('begin'), dict(perform=int(enabled and not cancel), complete=int(enabled and not cancel and selection['kind'] == 'sp')))):
            fail('Wash ran without real root input, native cost/progress or shared boundary')
    for before in prep['garments']:
        related = [v for v in transfers if v.get('id') == before['id']]
        if (len(related) != 2 or not related[0].get('pickup') or not related[1].get('returned')
                or related[0].get('progress') is not True or (not cancel and related[1].get('progress') is not True)):
            fail('Native same-ID pickup or original-container return chain differs')
        if selection['kind'] == 'mp' and any(not number(v.get('transactionDuration')) or v['transactionDuration'] <= 1 for v in related if v.get('progress')):
            fail('Native inventory transaction cost missing')
        if cancel and related and related[-1].get('progress') is True:
            fail('Old return revived after native clear')
    return issues


def verify(root, selection, catalog):
    from ..report import events
    root, issues = Path(root), []
    text = (root / 'client1-launch.log').read_text(errors='replace')
    authority = (root / 'server-launch.log').read_text(errors='replace') if selection['kind'] == 'mp' else text
    records, raw = events(text), []
    for match in re.finditer(r'\[WASHING_TEST\] (PREPARED|VERIFIED) (.*)', authority):
        try:
            value = json.loads(match.group(2))
            if not isinstance(value, dict): raise ValueError('not an object')
            raw.append((match.group(1), value))
        except (ValueError, TypeError) as error:
            issues.append('Invalid washing authority JSON: ' + str(error))
    cases = selection['cases']
    if [v.get('event') for v in records] != ['setup'] + ['case'] * len(cases) + ['complete']:
        issues.append('Missing, duplicated or reordered washing events')
    if [(k, v.get('case')) for k, v in raw] != [(k, c) for c in cases for k in ('PREPARED', 'VERIFIED')]:
        issues.append('Missing, duplicated or reordered washing authority')
    if not complete(selection, 'client1', text) or '[QUEUE_TEST] FAIL ' in text + authority:
        issues.append('Native washing fixture failed or completion missing')
    for row in records:
        if not matches(row, dict(suite='washing', kind=selection['kind'], mode=selection['mode'], actor='client1')):
            issues.append('Washing event context differs')
    for event, expected in [('setup', dict(cases=cases, expected=len(cases), queueEnabled=selection['mode'] == 'toolkit', nativeDurations=True)),
                            ('complete', dict(cases=cases, expected=len(cases), performed=len(cases), failed=0, skipped=0))]:
        rows = [v for v in records if v.get('event') == event]
        if len(rows) != 1 or not matches(rows[0], expected): issues.append('Washing ' + event + ' differs')
    rows = [v for v in records if v.get('event') == 'case']
    if [v.get('id') for v in rows] != cases: issues.append('Washing selected cases differ')
    outcomes = []
    for case in cases:
        row = next((v for v in rows if v.get('id') == case), {})
        prep = next((v for k, v in raw if k == 'PREPARED' and v.get('case') == case), {})
        receipt = next((v for k, v in raw if k == 'VERIFIED' and v.get('case') == case), {})
        failures = check_case(selection, row, prep, receipt)
        options = selection.get('options', {})
        if options.get('washing_editor_off_cases') and row.get('editor') is not editor_enabled(selection, case):
            failures.append('Live washing editor setting differs: ' + case)
        issues.extend(failures)
        outcomes.append(dict(actor='client1', case=case, status='failed' if failures else 'passed',
                             reason='; '.join(failures), outcome=row))
    if issues:
        for row in outcomes: row.update(status='failed', reason='; '.join(issues))
    evidence = {'limits': [
        'Ordinary non-transforming Clothing from a genuinely worn bag through the public WashFix flat menu; finite native sink, soap and same-ID endpoints.',
        'waitsObserved counts only naturally observed one-tick inventory waits; zero does not establish delayed-replication coverage.',
        'Bag aggregates use the unchanged WashFix menu callback. Each native wash records the live soap mode and Java duration, and the authority verifies consumption, depletion or explicit removal and the final endpoints.',
        'After native clear only the fresh independent reader may run. Dirty items must stay where the reset found them.',
        'Mixed cases check paid body effects before washing clothes. The partial budget case checks both live soap modes and Java timers after the body wash.',
        'Bandage cases require exact new clean IDs in the original bag, with favorite flags carried over. The multiple case also tracks a preexisting clean ID in the root inventory.',
        'Body cases exercise the real Yourself menu with dirty body parts, worn makeup, limited water and native reset.']}
    return dict(issues=issues, outcomes=outcomes, evidence=evidence)
