"""Native washing receipts prove costs, same-ID endpoints and post-reset isolation."""
import copy
import json
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile
import unittest
from unittest.mock import patch

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / 'tools'))
from queue_checks.adapters import washing


def evidence(cancel=False, kind='sp', mode='toolkit', single=False, case=None):
    case = case or ('cancel-after-pickup' if cancel else 'borrowed-single-soap' if single else 'borrowed-batch')
    cancel, batch = case == 'cancel-after-pickup', case in washing.BATCH_CASES
    soap = dict(id=30, kind='Base.Soap2', uses=1 if case == 'borrowed-batch-partial' else 20)
    if case == 'borrowed-batch-empty':
        soap = dict(uses=0)
    soap_ids = [soap['id']] if 'id' in soap else []
    selection = dict(suite='washing', cases=[case], kind=kind, mode=mode, clients=1, languages=['EN'],
                     mods=list(washing.MODS), options={'mp_host': True} if kind == 'mp' else {})
    sink = dict(x=1, y=2, z=0, objectIndex=1, sprite='location_business_office_generic_01_49', entity='Base.WaterDispenser', ownerToken=case + ':client1:1', amount=15, capacity=15,
                moved=True, usesExternalWaterSource=False, canBeWaterPiped=True,inputLocked=True)
    garments = [dict(id=100 + i, kind=kind, blood=7.5, dirt=5, wetness=0, transforming=False,
                     parts=[dict(index=0, blood=.15, dirt=.1), dict(index=1, blood=0, dirt=0)],
                     requiredWater=5, requiredSoap=1) for i, kind in enumerate(washing.GARMENTS[:2 if batch else 1])]
    prep = dict(case=case, p4Absent=True, waterRuleVerified=True, actorId=1, bagId=10, bagType='Base.Bag_ALICEpack_Army', book=20,
                soap=soap, sink=sink, garments=garments,
                allIds=sorted([10, 20, 999, *soap_ids] + [v['id'] for v in garments]))
    actual, records = [], []
    for index, before in enumerate(garments):
        no_soap = case == 'borrowed-batch-empty' or index == 1 and case in ('borrowed-batch-partial', 'borrowed-batch-lost')
        value = {k: copy.deepcopy(v) for k, v in before.items() if k not in ('requiredWater', 'requiredSoap')}
        value.update(rootCount=int(cancel), sourceCount=int(not cancel), totalCount=1)
        if not cancel:
            value.update(blood=0, dirt=0, wetness=95, parts=[dict(v, blood=0, dirt=0) for v in before['parts']])
        actual.append(value)
        boundary = dict(perform=0, complete=0, stop=0)
        common = dict(id=before['id'], postReset=False, behavior=washing.BEHAVIOR if mode == 'toolkit' else None, sourceProof=mode == 'toolkit', methodsUnchanged=True,
                      begin=boundary, finish=boundary)
        records += [dict(copy.deepcopy(common), kind='ISInventoryTransferAction', progress=True, pickup=True, returned=False, transactionDuration=50),
                    dict(copy.deepcopy(common), kind='ISWashClothing', progress=True, inputRoot=True, noSoap=no_soap,
                         bloodAmount=before['blood'], dirtAmount=before['dirt'], duration=800 if no_soap else 187.5),
                    dict(copy.deepcopy(common), kind='ISInventoryTransferAction', progress=not cancel,
                         pickup=False, returned=True, transactionDuration=50 if not cancel else None)]
        wash = records[-2]
        if batch:
            wash.update(durationModifier=1, nativeMaxTime=wash['duration'], nativeTime=int(wash['duration']))
        if mode == 'native': records[-1].update(behavior='native.ISInventoryTransferAction',sourceProof=True)
        if not cancel and mode == 'toolkit':
            wash['begin'] = dict(perform=1, complete=int(kind == 'sp'), stop=0)
            wash['finish'] = copy.deepcopy(wash['begin'])
    retained = bool(soap_ids) and case not in ('borrowed-batch-partial', 'borrowed-batch-lost')
    soap_uses = soap['uses'] - (0 if cancel else len(garments)) if retained else 0
    receipt = dict(case=case, actorId=1, bagId=10, bagType=prep['bagType'], bagRootCount=1,
                   soap=dict(soap, uses=soap_uses, rootCount=int(retained), totalCount=int(retained)),
                   sink=dict(source=sink, amount=15 - (0 if cancel else len(garments) * 5), fluidAmount=15 - (0 if cancel else len(garments) * 5), pureWater=True,
                             moved=True, usesExternalWaterSource=False, canBeWaterPiped=True,inputLocked=True),
                   garments=actual, bookId=20, tailRead=True,
                   allIds=[v for v in prep['allIds'] if retained or v not in soap_ids])
    row = dict(status='passed', editor=mode=='toolkit', p4Absent=True, waterRuleVerified=True, sourceMethodsUnchanged=True, localDeferrals=0, tailProgress=True, tailIndependent=True, lateSourceActions=0,
               reset=cancel, originalTailStarted=not cancel, returnsBeforeRead=not cancel, records=records,
               menu=dict(method='WS.WMI_BuildWashMenu+ISContextMenu.onMouseUp', callback='function: native',
                         exactArguments=True, noSoap=batch, requested=len(garments), bagWorn=True, inputIds=[v['id'] for v in garments],
                         soapUses=soap['uses'], soapList=dict(shape='lua-table', count=len(soap_ids), ownOnly=True,
                                                            items=[copy.deepcopy(soap)] if soap_ids else []),
                         choice='bag-aggregate' if batch else 'bag-individual'),
               actualResources=copy.deepcopy(receipt), lateObservedMs=3200 if cancel else 0, waitsObserved=0)
    if soap_ids:
        row['menu']['soapId'] = soap['id']
    if batch:
        row['progression'] = [dict(id=g['id'], kind=phase) for g in garments for phase in ('pickup', 'wash', 'return')]
    if case == 'borrowed-batch-partial':
        receipt['depletedUses'] = 0
    if case == 'borrowed-batch-lost':
        first, second = [g['id'] for g in garments]
        receipt['soapRemoval'] = dict(case=case, actorId=1, id=soap['id'], kind=soap['kind'], remainingUses=soap['uses'] - 1,
                                      firstId=first, secondId=second, sourceBagId=10, waterAmount=10, authorityAbsent=True)
        row['removalObserved'] = dict(id=soap['id'], firstId=first, secondId=second, afterSteps=3)
    if cancel:
        row['resetProof'] = dict(method='ISTimedActionQueue.clear', id=100, rootObserved=True, progress=.1,
                                 beforeGeneration=1, afterGeneration=2, freshGeneration=2,
                                 oldTailRemoved=True, freshIndependent=True)
    row.update({k: copy.deepcopy(v) for k, v in receipt.items() if k != 'case'})
    return selection, row, prep, receipt


def body_evidence(case='body-full', kind='sp', mode='toolkit'):
    cancel = case == 'body-cancel'
    selection = dict(suite='washing', cases=[case], kind=kind, mode=mode, clients=1, languages=['EN'],
                     mods=list(washing.MODS), options={'mp_host': True} if kind == 'mp' else {})
    sink = dict(x=1, y=2, z=0, objectIndex=1, sprite='location_business_office_generic_01_49', entity='Base.WaterDispenser',
                ownerToken=case + ':client1:1', amount=1 if case == 'body-water-limited' else 15, capacity=15,
                moved=True, usesExternalWaterSource=False, canBeWaterPiped=True, inputLocked=True)
    parts = [dict(index=i, blood=.1490196 if i == 0 else 0, dirt=.0980392 if i < 2 else 0) for i in range(18)]
    prep = dict(case=case, p4Absent=True, actorId=0, sink=sink, soap=dict(id=30, kind='Base.Soap2', uses=20),
                weather=dict(precipitation=0,rain=0,snow=0,rainAlwaysClean=False),
                makeup=dict(id=40, kind='Base.MakeUp_Crow', slot='base:makeup_eyes'), body=dict(parts=parts, makeupIds=[40]),
                book=20, requiredWater=2, requiredSoap=1, expectedDuration=70 if case == 'body-water-limited' else 140, allIds=[20, 30, 40, 999])
    washed = 0 if cancel else 1 if case == 'body-water-limited' else 2
    water = sink['amount'] - washed
    receipt = dict(weather=copy.deepcopy(prep['weather']),case=case, actorId=0, bookId=20, tailRead=True, allIds=copy.deepcopy(prep['allIds']) if cancel else [20, 30, 999],
                   body=dict(parts=[dict(p, blood=0, dirt=0) if p['index'] < washed else copy.deepcopy(p) for p in parts], makeupIds=[40] if cancel else []),
                   soap=dict(prep['soap'], uses=20 - int(not cancel), rootCount=1, totalCount=1),
                   makeup=dict(prep['makeup'], rootCount=int(cancel), totalCount=int(cancel), worn=cancel),
                   sink=dict(source=sink, amount=water, fluidAmount=water, pureWater=water > 0, moved=True,
                             usesExternalWaterSource=False, canBeWaterPiped=True, inputLocked=True))
    phases = dict(perform=int(not cancel), complete=int(not cancel and kind == 'sp'), stop=0)
    soap_list = dict(shape='java-list', count=1, ownOnly=True, items=[prep['soap']])
    row = dict(status='passed', p4Absent=True, sourceMethodsUnchanged=True, nativeSourceVerified=True, localDeferrals=0, tailProgress=True,
               tailIndependent=True, originalTailStarted=not cancel, reset=cancel, lateSourceActions=0, lateObservedMs=3500 if cancel else 0,
               menu=dict(method='WS.WMI_BuildWashMenu+ISContextMenu.onMouseUp', choice='yourself', exactArguments=True,
                         actorMatches=True, sinkMatches=True, closeContextMatches=True, soapList=soap_list, callback='closure native'),
               records=[dict(kind='ISWashYourself', actorId=0, duration=prep['expectedDuration'], progress=True,
                             behavior='native.ISWashYourself', sourceProof=True, methodsUnchanged=True, sinkMatches=True,
                             soaps=soap_list, requiredWater=2, requiredSoap=1, begin=phases, finish=copy.deepcopy(phases),
                             sharedFinish={k: v * int(mode == 'toolkit') for k, v in phases.items()})], actualResources=copy.deepcopy(receipt))
    if cancel: row['resetProof'] = dict(method='ISTimedActionQueue.clear', progress=.1, beforeGeneration=0, afterGeneration=2,
                                      freshGeneration=2, oldTailRemoved=True, freshIndependent=True)
    row.update({k: copy.deepcopy(v) for k, v in receipt.items() if k != 'case'})
    return selection, row, prep, receipt


def rotating_body_evidence(kind='sp', mode='toolkit'):
    selection, row, prep, receipt = body_evidence(kind=kind, mode=mode)
    selection['options']['washing_body_soap_transition'] = True
    prep.update(bodySource='WMI_WashYourself', bodySoapTransition=True)
    started, reserve, late = [dict(prep['soap'], id=i) for i in (31, 32, 33)]
    base = dict(case='body-full', actorId=prep['actorId'], waterBefore=15)
    receipt.update(soap=dict(prep['soap'], uses=0, rootCount=0, totalCount=0), allIds=[20, 32, 33, 999],
                   bodySoapMenu=dict(base, stage='menu', removed=prep['soap'], issued=[started, reserve], captured=False),
                   bodySoapRunning=dict(base, stage='running', removed=started, issued=[late],
                                        captured=dict(kind='WMI_WashYourself', progress=.2, items=[started, reserve])),
                   bodySoapsAfter=dict(removedMenu=prep['soap'], removedRunning=started,
                                       reserve=dict(reserve, uses=19), late=late, capturedRestored=True))
    row.update(bodySource=prep['bodySource'], bodySoapClick=dict(retainedMenuId=30, bodyIds=[31, 32], sameMenu=True),
               bodySoapActive=dict(progress=.3, requestProgress=.1, staleId=31, originalTailWaiting=True))
    row['records'][0].update(kind=prep['bodySource'], sourceProof=False, behavior=None, waterLimit=2,
                             durationModifier=1, nativeTime=140, nativeMaxTime=140,
                             soaps=dict(shape='java-list', count=2, ownOnly=False, items=[started, reserve]))
    row.update(copy.deepcopy({k: v for k, v in receipt.items() if k != 'case'}))
    row['actualResources'] = copy.deepcopy(receipt)
    return selection, row, prep, receipt


def mixed_evidence(case='mixed-all', kind='sp', mode='toolkit'):
    selection,row,p,receipt=evidence(False,kind,mode)
    reset=case=='mixed-reset-after-body'
    partial = case == washing.MIXED_PARTIAL
    _,body,bp,br=body_evidence('body-full',kind,mode)
    p.update(case=case,weather=bp['weather'],makeup=bp['makeup'],body=bp['body'],requiredWater=2,requiredSoap=1,expectedDuration=140)
    p['sink']['ownerToken']=case+':client1:1';p['allIds']=sorted(p['allIds']+[40])
    body['records'][0]['actorId']=p['actorId'];body['originalTailStarted']=not reset
    row.update(mixed=True,reset=reset,originalTailStarted=not reset,bodyEvidence=body)
    row['menu'].update(choice='mixed-all',noSoap=False,washYourself=True,cleanBandages=False)
    row['menu']['soapList']['shape']='java-list'
    for value in row['records']:
        if value['kind']=='ISWashClothing':value.update(noSoap=False,duration=187.5)
    if reset:
        row['records']=[dict(v,progress=False)for v in row['records']if v['kind']=='ISInventoryTransferAction'and v.get('pickup')]
        row.update(returnsBeforeRead=True,lateObservedMs=3500,
            resetProof=dict(method='ISTimedActionQueue.clear',afterPaidBody=True,beforeClothesWash=True,beforeGeneration=1,afterGeneration=2,freshGeneration=2,
                oldTailRemoved=True,freshIndependent=True,paid=dict(body=br['body'],soapUses=19,waterAmount=13,makeupRootAbsent=True,
                    garments=[dict(v,rootCount=0,sourceCount=1)for v in p['garments']])))
        receipt['garments']=[dict(v,rootCount=0,sourceCount=1,totalCount=1)for v in p['garments']]
    receipt.update(case=case,weather=p['weather'],body=br['body'],makeup=br['makeup'],allIds=[v for v in p['allIds']if v!=40])
    receipt['soap']['uses']=19 if reset else 17
    receipt['sink'].update(amount=13 if reset else 3,fluidAmount=13 if reset else 3)
    if partial:
        p['soap']['uses'] = 2
        row['menu'].update(noSoap=True, soapUses=2)
        row['menu']['soapList']['items'] = [copy.deepcopy(p['soap'])]
        body_record = body['records'][0]
        body_record['soaps']['items'] = [copy.deepcopy(p['soap'])]
        body_record.update(durationModifier=1, nativeMaxTime=140, nativeTime=140)
        row['progression'].insert(0, dict(kind='body'))
        for value in row['records']:
            value.update(privateDeferrals=0, legacyBegin=0, legacyFinish=0)
            if value['kind'] == 'ISInventoryTransferAction':
                value['endpointsMatch'] = True
            elif value['kind'] == 'ISWashClothing':
                first = value['id'] == row['menu']['inputIds'][0]
                duration = 187.5 if first else 800
                value.update(noSoap=not first, duration=duration, durationModifier=1, nativeMaxTime=duration,
                             nativeTime=int(duration), sinkMatches=True,
                             soapAtStart=(dict(present=True, ownRoot=True, id=p['soap']['id'], uses=1) if first
                                          else dict(present=False, ownRoot=False, uses=0)))
        receipt['soap'].update(uses=0, rootCount=0, totalCount=0)
        receipt['allIds'].remove(p['soap']['id'])
        receipt['depletedUses'] = 0
    row.update({k:copy.deepcopy(v)for k,v in receipt.items()if k!='case'});row['actualResources']=copy.deepcopy(receipt)
    if partial and kind == 'mp':
        row['actualResources'].pop('depletedUses')
    selection['cases']=[case]
    return selection,row,p,receipt


SINGLE_BANDAGE_CASES = ['bandage-all', 'bandage-reset-after-body']


def bandage_evidence(case='bandage-all', kind='sp', mode='toolkit', legacy=True):
    reset=case=='bandage-reset-after-body'
    selection,row,p,r=mixed_evidence('mixed-reset-after-body'if reset else'mixed-all',kind,mode)
    p['case']=case;p['sink']['ownerToken']=case+':client1:1';p['garments']=p['garments'][:1]
    p['allIds']=sorted([v for v in p['allIds']if v!=101]+[50])
    baseline=[dict(id=999,kind='Base.Bandage',favorite=False,blood=0,rootCount=1,sourceCount=0,totalCount=1)]
    p['bandage']=dict(id=50,kind='Base.BandageDirty',afterType='Base.Bandage',favorite=True,blood=0,waterOverride=4,baselineClean=baseline)
    r['case']=case;r['garments']=r['garments'][:1]
    r['bandage']=dict(input=dict(id=50,kind='Base.BandageDirty'if reset else False,favorite=reset,blood=0 if reset else False,
                                     rootCount=0,sourceCount=int(reset),totalCount=int(reset)),baselineClean=copy.deepcopy(baseline),
                       created=[]if reset else[dict(id=60,kind='Base.Bandage',favorite=True,blood=0,rootCount=0,sourceCount=1,totalCount=1)])
    r['allIds']=sorted([v for v in p['allIds']if v not in ((40,)if reset else(40,50))]+([]if reset else[60]))
    r['sink'].update(amount=13 if reset else 4,fluidAmount=13 if reset else 4);r['soap']['uses']=19 if reset else 18
    row['menu'].update(requested=1,inputIds=[100],cleanBandages=True,bandageInputIds=[50],bandageWater=4)
    row.update(bandageMode=True,newBandageTransfers=0)
    row['records']=[v for v in row['records']if v['id']==100]
    zero=dict(perform=0,complete=0,stop=0)
    pickup=dict(kind='ISInventoryTransferAction',id=50,duration=50,progress=not reset,postReset=False,pickup=True,returned=False,
                sourceProof=False,reviewedNativeFallback=True,reviewedBandagePickup=True,privateDeferrals=0,legacyBegin=0,legacyFinish=0,
                methodsUnchanged=True,begin=copy.deepcopy(zero),finish=copy.deepcopy(zero),transactionDuration=50,
                fallbackFacts=dict(classMatches=True,constructorMatches=True,classCompleteNil=True,instanceCompleteNil=True,approvedConstructor=True))
    row['records'].insert(1,pickup)
    if not reset:row['records'].append(dict(kind='ISWashClothing',id=50,duration=100,progress=True,postReset=False,inputRoot=True,
        bloodAmount=0,dirtAmount=0,noSoap=False,afterType='Base.Bandage',favorite=True,waterOverride=4,returnContainerMatches=True,
        methodsUnchanged=True,begin=copy.deepcopy(zero),finish=copy.deepcopy(zero)))
    for value in row['records']:
        if value is pickup:continue
        adopted=mode=='toolkit'and legacy
        value.update(behavior='compat.selected-chains'if adopted else None,sourceProof=adopted,reviewedNativeFallback=not adopted,
                     privateDeferrals=int(adopted and not reset),legacyBegin=int(adopted and not reset),legacyFinish=int(adopted and not reset),
                     begin=copy.deepcopy(zero),finish=copy.deepcopy(zero))
    for value in row['records']:
        if value['kind']=='ISInventoryTransferAction'and value.get('reviewedNativeFallback'):value['fallbackFacts']=dict(classMatches=True,constructorMatches=True,classCompleteNil=True,instanceCompleteNil=True,approvedConstructor=True)
    row['localDeferrals']=sum(v['privateDeferrals']for v in row['records'])
    if reset:
        row['resetProof']['beforeBandageWash']=True;row['resetProof']['paid']['garments']=row['resetProof']['paid']['garments'][:1]
        row['resetProof']['paid']['bandage']=copy.deepcopy(r['bandage'])
    selection['cases']=[case]
    row.update({k:copy.deepcopy(v)for k,v in r.items()if k!='case'});row['actualResources']=copy.deepcopy(r)
    return selection,row,p,r


def multiple_bandage_evidence(kind='sp', enabled=True):
    selection, row, prep, receipt = bandage_evidence(kind=kind, legacy=enabled)
    case = washing.BANDAGE_MULTIPLE
    selection['cases'] = [case]
    if not enabled:
        selection['options']['washing_editor_off_cases'] = [case]
    row.update(editor=enabled, bandagesBeforeReader=True)
    row['bodyEvidence']['records'][0]['sharedFinish'] = {
        key: int(enabled) * value for key, value in row['bodyEvidence']['records'][0]['finish'].items()
    }
    prep['case'] = receipt['case'] = case
    prep['sink']['ownerToken'] = case + ':client1:1'
    receipt['sink']['source'] = prep['sink']
    first = prep['bandage']
    spec = {key: first.pop(key) for key in ('afterType', 'waterOverride', 'baselineClean')}
    first['afterType'] = spec['afterType']
    second = dict(first, id=51, favorite=False)
    prep['bandage'] = dict(spec, inputs=[first, second], controlId=999)
    prep['allIds'] = sorted([*prep['allIds'], second['id']])
    receipt['bandage']['inputs'] = [receipt['bandage'].pop('input')]
    receipt['bandage']['inputs'].append(dict(receipt['bandage']['inputs'][0], id=second['id']))
    receipt['bandage']['created'].append(dict(receipt['bandage']['created'][0], id=61, favorite=False))
    receipt['allIds'] = sorted([*receipt['allIds'], 61])
    receipt['sink'].update(amount=0, fluidAmount=0, pureWater=False)
    row['menu'].update(callback='verified WMI callback', bandageInputIds=[first['id'], second['id']])
    pickup = next(value for value in row['records'] if value['id'] == first['id'] and value['pickup'])
    wash = row['records'][-1]
    wash.update(durationModifier=1, nativeMaxTime=100, nativeTime=100)
    row['records'].extend([dict(copy.deepcopy(pickup), id=second['id']),
                           dict(copy.deepcopy(wash), id=second['id'], favorite=False)])
    row['localDeferrals'] = sum(value['privateDeferrals'] for value in row['records'])
    row.update({key: copy.deepcopy(value) for key, value in receipt.items() if key != 'case'})
    row['actualResources'] = copy.deepcopy(receipt)
    return selection, row, prep, receipt


class WashingTests(unittest.TestCase):
    def test_p4_free_wash_accepts_only_the_native_back_transfer(self):
        selection, row, prep, receipt = evidence()
        selection['options'] = {'washing_without_p4': True}
        record = next(value for value in row['records'] if value.get('returned'))
        idle = dict(perform=0, complete=0, stop=0)
        record.update(behavior='native.ISInventoryTransferAction', begin=idle, finish=idle,
                      postReset=False, privateDeferrals=0)
        self.assertEqual([], washing.check_case(selection, row, prep, receipt))
        for field, value in (('pickup', True), ('returned', False), ('postReset', True),
                             ('sourceProof', False), ('privateDeferrals', 1),
                             ('begin', dict(idle, perform=1))):
            with self.subTest(field=field):
                self.assertFalse(washing.sealed_wash_action(selection, dict(record, **{field: value})))
        self.assertFalse(washing.sealed_wash_action({}, record))

    def test_bandage_menu_uses_the_mixed_path_without_p4(self):
        selection, row, prep, receipt = bandage_evidence(kind='mp')
        selection['options']['washing_without_p4'] = True
        washing.validate(selection)
        self.assertEqual([], washing.check_case(selection, row, prep, receipt))
        with self.assertRaises(ValueError):
            washing.validate(dict(selection, mods=selection['mods'] + ['P4TidyUpMeister']))
        washing.validate(dict(selection, cases=['body-full']))
        for value in (False, 1, None):
            with self.assertRaises(ValueError):
                washing.validate(dict(selection, options=dict(mp_host=True, washing_without_p4=value)))

    def test_native_bandage_all_exact_new_id_and_reset_sp_host_on_off(self):
        for case in SINGLE_BANDAGE_CASES:
            for kind in ('sp','mp'):
                for mode in ('native','toolkit'):
                    for legacy in (False,True):
                        with self.subTest(case=case,kind=kind,mode=mode,legacy=legacy):
                            d=bandage_evidence(case,kind,mode,legacy);washing.validate(d[0]);self.assertEqual([],washing.check_case(*d))

    def test_multiple_bandages_use_real_mixed_contract_with_both_editor_settings(self):
        for kind in ('sp', 'mp'):
            for enabled in (False, True):
                with self.subTest(kind=kind, enabled=enabled):
                    data = multiple_bandage_evidence(kind, enabled)
                    washing.validate(data[0])
                    self.assertEqual([], washing.check_case(*data))

    def test_multiple_bandages_reject_unpaid_foreign_or_untracked_items(self):
        for fault in ('old-id', 'clean-control', 'same-result', 'favorite', 'wrong-destination',
                      'foreign-wash', 'shared-completion', 'new-timed-return', 'reader', 'water', 'soap'):
            with self.subTest(fault=fault):
                data = multiple_bandage_evidence()
                _, row, _, receipt = data
                bandages = receipt['bandage']
                if fault == 'old-id':
                    bandages['inputs'][1]['totalCount'] = 1
                elif fault == 'clean-control':
                    bandages['baselineClean'][0].update(rootCount=0, sourceCount=1)
                elif fault == 'same-result':
                    bandages['created'][1]['id'] = bandages['created'][0]['id']
                elif fault == 'favorite':
                    bandages['created'][1]['favorite'] = True
                elif fault == 'wrong-destination':
                    bandages['created'][1].update(rootCount=1, sourceCount=0)
                elif fault == 'foreign-wash':
                    row['records'][-1]['id'] = 998
                elif fault == 'shared-completion':
                    row['records'][-1]['behavior'] = washing.BEHAVIOR
                elif fault == 'new-timed-return':
                    row['newBandageTransfers'] = 1
                elif fault == 'reader':
                    row['bandagesBeforeReader'] = False
                elif fault == 'water':
                    receipt['sink']['amount'] = 4
                elif fault == 'soap':
                    receipt['soap']['uses'] -= 1
                self.sync(data)
                self.assertTrue(washing.check_case(*data))

    def test_bandage_oracle_rejects_wrong_output_duplicate_ghost_favorite_cost_and_legacy_claims(self):
        for case in SINGLE_BANDAGE_CASES:
            for change in ('old-id','favorite','extra-clean','baseline','client','new-timed-return','wrong-menu','water-rule','water','soap',
                           'unknown-binding','missing-nil-proof','nonmatching-class','unapproved-constructor','legacy-deferral','duplicate-perform','missing-bandage-wash','reset-paid','output-id','output-root'):
                with self.subTest(case=case,change=change):
                    d=bandage_evidence(case);row,p,r=d[1:]
                    if change=='old-id':r['bandage']['input']['totalCount']=1-int(case=='bandage-reset-after-body');self.sync(d)
                    elif change=='favorite':
                        value=r['bandage']['input']if case.endswith('body')else r['bandage']['created'][0]
                        value['favorite']=False if case.endswith('body')else False;self.sync(d)
                    elif change=='extra-clean':r['bandage']['created'].append(dict(id=61,kind='Base.Bandage',favorite=True,blood=0,rootCount=0,sourceCount=1,totalCount=1));self.sync(d)
                    elif change=='baseline':r['bandage']['baselineClean'][0]['favorite']=True;self.sync(d)
                    elif change=='client':row['actualResources']['bandage']['input']['id']=777
                    elif change=='new-timed-return':row['newBandageTransfers']=1
                    elif change=='wrong-menu':row['menu']['cleanBandages']=False
                    elif change=='water-rule':row['menu']['bandageWater']=1
                    elif change=='water':r['sink']['amount']+=1;self.sync(d)
                    elif change=='soap':r['soap']['uses']-=1;self.sync(d)
                    elif change=='unknown-binding':row['records'][1]['reviewedNativeFallback']=False
                    elif change=='missing-nil-proof':row['records'][1]['fallbackFacts'].pop('instanceCompleteNil')
                    elif change=='nonmatching-class':row['records'][1]['fallbackFacts']['classMatches']=False
                    elif change=='unapproved-constructor':row['records'][1]['fallbackFacts']['approvedConstructor']=False
                    elif change=='legacy-deferral':row['records'][0]['privateDeferrals']=2
                    elif change=='duplicate-perform':row['records'][0]['legacyBegin']=2
                    elif case=='bandage-reset-after-body':
                        if change=='reset-paid':row['resetProof']['paid']['bandage']['input']['favorite']=False
                        else:continue
                    elif change=='missing-bandage-wash':row['records'].pop()
                    elif change=='output-id':r['bandage']['created'][0]['id']=999;self.sync(d)
                    elif change=='output-root':r['bandage']['created'][0].update(rootCount=1,sourceCount=0);self.sync(d)
                    else:continue
                    self.assertTrue(washing.check_case(*d))

    def test_bandage_pair_keeps_real_authority_and_legacy_completion_evidence_in_one_log(self):
        for kind in ('sp','mp'):
            with self.subTest(kind=kind),tempfile.TemporaryDirectory()as tmp:
                root=Path(tmp);cases=SINGLE_BANDAGE_CASES;context=dict(suite='washing',kind=kind,mode='toolkit',actor='client1')
                rows=[dict(event='setup',cases=cases,expected=2,queueEnabled=True,nativeDurations=True)];raw=[]
                for case in cases:
                    _,row,p,r=bandage_evidence(case,kind)
                    rows.append(dict(row,event='case',id=case));raw.extend([('PREPARED',p),('VERIFIED',r)])
                rows.append(dict(event='complete',cases=cases,expected=2,performed=2,failed=0,skipped=0))
                text='\n'.join('[QUEUE_CHECK] '+json.dumps(dict(v,**context))for v in rows)+'\n[WASHING_TEST] COMPLETE\n'
                authority='\n'.join('[WASHING_TEST] '+k+' '+json.dumps(v)for k,v in raw)
                (root/'client1-launch.log').write_text(text+('\n'+authority if kind=='sp'else''))
                if kind=='mp':(root/'server-launch.log').write_text(authority)
                selection=dict(bandage_evidence(kind=kind)[0],cases=cases)
                self.assertEqual([],washing.verify(root,selection,{})['issues'])

    def test_mixed_native_body_and_shared_clothes_success_reset_both_modes(self):
        for case in washing.MIXED_CASES:
            for kind in ('sp','mp'):
                for mode in ('native','toolkit'):
                    with self.subTest(case=case,kind=kind,mode=mode):
                        d=mixed_evidence(case,kind,mode);washing.validate(d[0]);self.assertEqual([],washing.check_case(*d))

    def test_mixed_oracle_rejects_unpaid_body_extra_cost_late_wash_desync_and_wrong_menu(self):
        for case in washing.MIXED_CASES:
            for change in ('body','makeup','soap','water','body-boundary','body-duration','missing-body','unsealed-clothes','no-reader','menu','duplicate',
                           'dirty-clothes','late-source','client','missing-paid','old-tail','same-generation','unpaid-wash','extra-output'):
                with self.subTest(case=case,change=change):
                    d=mixed_evidence(case);row,p,r=d[1:]
                    if change=='body':r['body']['parts'][0]['blood']=.15;self.sync(d)
                    elif change=='makeup':r['makeup']['rootCount']=1;self.sync(d)
                    elif change=='soap':r['soap']['uses']+=1;self.sync(d)
                    elif change=='water':r['sink']['amount']+=1;self.sync(d)
                    elif change=='body-boundary':row['bodyEvidence']['records'][0]['sharedFinish']['perform']=0
                    elif change=='body-duration':row['bodyEvidence']['records'][0]['duration']=1
                    elif change=='missing-body':row['bodyEvidence']['records']=[]
                    elif change=='unsealed-clothes':row['records'][0]['behavior']='compat.selected-chains'
                    elif change=='no-reader':row['tailProgress']=False
                    elif change=='menu':row['menu']['cleanBandages']=True
                    elif change=='duplicate':row['menu']['inputIds'][1]=100
                    elif change=='dirty-clothes':r['garments'][0]['blood']=0 if case=='mixed-reset-after-body'else 7.5;self.sync(d)
                    elif change=='late-source':row['lateSourceActions']=1
                    elif change=='client':row['actualResources']['soap']['uses']+=1
                    elif change=='extra-output':r['allIds'].append(9999);self.sync(d)
                    elif case!='mixed-reset-after-body':continue
                    elif change=='missing-paid':row['resetProof']['paid']=None
                    elif change=='old-tail':row['originalTailStarted']=True
                    elif change=='same-generation':row['resetProof']['afterGeneration']=1
                    else:row['records'].append(dict(kind='ISWashClothing',id=100,progress=True))
                    self.assertTrue(washing.check_case(*d))

    def test_mixed_partial_honors_the_editor_off_override_in_sp_and_host(self):
        for kind in ('sp', 'mp'):
            with self.subTest(kind=kind):
                data = mixed_evidence(washing.MIXED_PARTIAL, kind, 'native')
                selection, row, _, _ = data
                selection['mode'] = 'toolkit'
                selection['options']['washing_editor_off_cases'] = [washing.MIXED_PARTIAL]
                washing.validate(selection)
                self.assertEqual([], washing.check_case(*data))
                row['editor'] = True
                self.assertTrue(washing.check_case(*data))

    def test_mixed_partial_rejects_wrong_live_mode_timers_depletion_and_endpoints(self):
        corruptions = {
            'menu budget flag': lambda row, prep, receipt: row['menu'].update(noSoap=False),
            'menu seed': lambda row, prep, receipt: prep['soap'].update(uses=3),
            'body Java timer': lambda row, prep, receipt: row['bodyEvidence']['records'][0].update(nativeTime=1),
            'first starts dry': lambda row, prep, receipt: row['records'][1].update(noSoap=True),
            'first gets another bar': lambda row, prep, receipt: row['records'][1]['soapAtStart'].update(id=999),
            'body did not spend its dose': lambda row, prep, receipt: row['records'][1]['soapAtStart'].update(uses=2),
            'last uses soap': lambda row, prep, receipt: row['records'][4].update(noSoap=False),
            'last still sees bar': lambda row, prep, receipt: row['records'][4]['soapAtStart'].update(present=True),
            'only Lua duration corrected': lambda row, prep, receipt: row['records'][4].update(nativeTime=187, nativeMaxTime=187.5),
            'first Java timer unchanged': lambda row, prep, receipt: row['records'][1].update(nativeTime=800, nativeMaxTime=800),
            'returns to other bag': lambda row, prep, receipt: row['records'][2].update(endpointsMatch=False),
            'last return did not run': lambda row, prep, receipt: row['records'][5].update(progress=False),
            'reader starts before returns': lambda row, prep, receipt: row.update(returnsBeforeRead=False),
            'private completion': lambda row, prep, receipt: row['records'][4].update(privateDeferrals=1),
            'foreign sink': lambda row, prep, receipt: row['records'][4].update(sinkMatches=False),
            'body did not run first': lambda row, prep, receipt: row['progression'].append(row['progression'].pop(0)),
            'fake removal': lambda row, prep, receipt: receipt.update(soapRemoval={'id': prep['soap']['id']}),
            'missing zero-use proof': lambda row, prep, receipt: receipt.pop('depletedUses'),
            'depletion never reached zero': lambda row, prep, receipt: receipt.update(depletedUses=1),
            'empty bar kept': lambda row, prep, receipt: receipt['soap'].update(rootCount=1, totalCount=1),
            'missing soap ID conservation': lambda row, prep, receipt: receipt['allIds'].append(prep['soap']['id']),
            'wrong water': lambda row, prep, receipt: receipt['sink'].update(amount=8, fluidAmount=8),
        }
        for kind in ('sp', 'mp'):
            for mode in ('native', 'toolkit'):
                for name, corrupt in corruptions.items():
                    with self.subTest(kind=kind, mode=mode, corruption=name):
                        data = mixed_evidence(washing.MIXED_PARTIAL, kind, mode)
                        corrupt(*data[1:])
                        self.sync(data)
                        self.assertTrue(washing.check_case(*data))

    @unittest.skipUnless(shutil.which('luajit'),'LuaJIT is required for actual mixed selector')
    def test_actual_mixed_menu_rejects_changed_body_bandages_foreign_ids_and_args(self):
        script=r'''
package.loaded.QueueWashingBodyFixture={};package.loaded.QueueWashingFixture={}
local M=assert(loadfile(arg[1]))()
assert(not pcall(M.assertBodyQueued,{records={}}),'mixed All body loss did not fail before effects')
assert(not pcall(M.assertBodyQueued,{records={{kind='ISWashClothing'}}}),'wrong native action counted as body')
assert(M.assertBodyQueued({records={{kind='ISWashYourself'}}}))
function instanceof(item,kind)return item.class==kind end
local player,sink,soap,source={},{},{},{}
local function item(id)return{class='Clothing',getID=function()return id end,getFullType=function()return 'Base.Shirt'end,getContainer=function()return source end,getItemAfterCleaning=function()return nil end}end
local first,second=item(1),item(2);local ids={garments={{id=1,kind='Base.Shirt'},{id=2,kind='Base.Shirt'}}}
local root={options={}};local data={washYourself=true,cleanBandages=false,regularItems={first,second}}
local option={target=player,param1=sink,param2={size=function()return 1 end,get=function()return soap end},param3=data,param4=false,param5=root,onSelect=function()end}
root.options={option};local state={sink=sink,soap=soap,source=source}
assert(M.selectMenu(root,player,state,ids)==root)
for _,field in ipairs({'target','param1','param4','param5','param6','notAvailable'})do
 local old=option[field];option[field]={};assert(M.selectMenu(root,player,state,ids)==nil,'foreign option '..field);option[field]=old
end
data.cleanBandages=true;assert(not M.selectMenu(root,player,state,ids));data.cleanBandages=false
data.washYourself=false;assert(not M.selectMenu(root,player,state,ids));data.washYourself=true
data.extra=true;assert(not M.selectMenu(root,player,state,ids));data.extra=nil
data.regularItems={first,first};assert(not M.selectMenu(root,player,state,ids));data.regularItems={first,second}
ids.case='mixed-partial'
function getText(key)assert(key=='ContextMenu_All');return 'All'end
option.name='All'
assert(not M.selectMenu(root,player,state,ids),'partial scenario accepted a full-budget menu')
option.param4=true
assert(M.selectMenu(root,player,state,ids)==root)
option.name='Other';assert(not M.selectMenu(root,player,state,ids));option.name='All'
option.param10=true;assert(not M.selectMenu(root,player,state,ids));option.param10=nil
ids.case=nil;option.param4=false
ids.bandage={id=50};data.cleanBandages=true;assert(M.selectMenu(root,player,state,ids)==root)
data.cleanBandages=false;assert(not M.selectMenu(root,player,state,ids));data.cleanBandages=true
ids.case='bandage-multiple';assert(M.selectMenu(root,player,state,ids)==root)
option.name='Other';assert(not M.selectMenu(root,player,state,ids));option.name='All'
first.getItemAfterCleaning=function()return 'Base.Bandage'end;assert(not M.selectMenu(root,player,state,ids))
'''
        result=subprocess.run([shutil.which('luajit'),'-',str(ROOT/'tests/native_queue/washing/client/QueueWashingMixed.lua')],input=script,text=True,capture_output=True)
        self.assertEqual(0,result.returncode,result.stdout+result.stderr)

    def test_body_native_full_partial_and_reset_in_sp_host_both_modes(self):
        for case in washing.BODY_CASES:
            for kind in ('sp', 'mp'):
                for mode in ('native', 'toolkit'):
                    with self.subTest(case=case, kind=kind, mode=mode):
                        d = body_evidence(case, kind, mode)
                        washing.validate(d[0])
                        self.assertEqual([], washing.check_case(*d))

    def test_isolated_body_rotation_requires_exact_menu_action_and_payment(self):
        for kind in ('sp', 'mp'):
            for mode in ('native', 'toolkit'):
                evidence = rotating_body_evidence(kind, mode)
                washing.validate(evidence[0])
                self.assertEqual([], washing.check_case(*evidence))
        invalid = rotating_body_evidence()[0]
        for change in (dict(cases=['body-full', 'body-cancel']), dict(options={'washing_body_soap_transition': 1})):
            with self.assertRaisesRegex(ValueError, 'isolated body-full'):
                washing.validate(dict(invalid, **change))
        for field, update in (
                ('bodySoapClick', dict(sameMenu=False)),
                ('bodySoapActive', dict(progress=1)),
                ('bodySoapActive', dict(originalTailWaiting=False)),
                ('bodySoapActive', dict(staleId=33)),
                ('bodySoapRunning', dict(captured=False)),
                ('bodySoapRunning', dict(waterBefore=13)),
                ('bodySoapRunning', dict(issued=[dict(id=30, kind='Base.Soap2', uses=20)])),
                ('bodySoapsAfter', dict(capturedRestored=False)),
                ('bodySoapsAfter', dict(removedRunning=dict(id=31, kind='Base.Soap2', uses=19))),
                ('bodySoapsAfter', dict(reserve=dict(id=32, kind='Base.Soap2', uses=20))),
                ('bodySoapsAfter', dict(late=dict(id=33, kind='Base.Soap2', uses=19)))):
            with self.subTest(field=field, update=update):
                samples = rotating_body_evidence()
                row, receipt = samples[1], samples[3]
                if field in receipt:
                    receipt[field] = dict(receipt[field], **update)
                    self.sync(samples)
                else:
                    row[field].update(update)
                self.assertTrue(washing.check_case(*samples))
        samples = rotating_body_evidence()
        samples[0]['options'].clear()
        self.assertTrue(washing.check_case(*samples))

    def test_body_soap_rotations_need_ordered_independent_authority_receipts(self):
        selection, row, prep, receipt = rotating_body_evidence('mp')
        context = dict(suite='washing', kind='mp', mode='toolkit', actor='client1')
        rows = [dict(event='setup', cases=['body-full'], expected=1, queueEnabled=True, nativeDurations=True),
                dict(row, event='case', id='body-full'),
                dict(event='complete', cases=['body-full'], expected=1, performed=1, failed=0, skipped=0)]
        changes = [('BODY_SOAP_CHANGED', receipt[key]) for key in ('bodySoapMenu', 'bodySoapRunning')]
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            (root / 'client1-launch.log').write_text(''.join('[QUEUE_CHECK] ' + json.dumps(dict(v, **context)) + '\n'
                                                           for v in rows) + '[WASHING_TEST] COMPLETE\n')
            for events in (changes, [], changes[::-1], changes[:1], changes + changes):
                (root / 'server-launch.log').write_text(''.join('[WASHING_TEST] ' + name + ' ' + json.dumps(event) + '\n'
                    for name, event in [('PREPARED', prep), *events, ('VERIFIED', receipt)]))
                issues = washing.verify(root, selection, {})['issues']
                self.assertEqual(events == changes, not issues, issues)

    def test_body_cost_makeup_partial_and_authority_falsifications_fail(self):
        for case in washing.BODY_CASES:
            for change in ('water', 'soap', 'makeup-root', 'makeup-slot', 'body', 'ids', 'client', 'duration', 'progress',
                           'legacy', 'behavior', 'proof', 'repeated', 'shared', 'all-menu', 'other-context', 'weather', 'late-body'):
                with self.subTest(case=case, change=change):
                    d = body_evidence(case);row, prep, receipt = d[1:]
                    if change == 'water': receipt['sink']['amount'] += 1
                    elif change == 'soap': receipt['soap']['uses'] += 1
                    elif change == 'makeup-root': receipt['makeup']['totalCount'] = 1 - receipt['makeup']['totalCount']
                    elif change == 'makeup-slot': receipt['body']['makeupIds'] = [] if case == 'body-cancel' else [40]
                    elif change == 'body': receipt['body']['parts'][1]['dirt'] = 0 if case != 'body-full' else .0980392
                    elif change == 'ids': receipt['allIds'].append(12345)
                    elif change == 'client': row['actualResources']['soap']['uses'] += 1
                    elif change == 'duration': row['records'][0]['duration'] = 1
                    elif change == 'progress': row['records'][0]['progress'] = False
                    elif change == 'legacy': row['localDeferrals'] = 1
                    elif change == 'behavior': row['records'][0]['behavior'] = 'compat.selected-chains'
                    elif change == 'proof': row['records'][0]['sourceProof'] = False
                    elif change == 'repeated': row['records'][0]['begin']['perform'] = 2
                    elif change == 'shared': row['records'][0]['sharedFinish']['perform'] = int(case == 'body-cancel')
                    elif change == 'all-menu': row['menu']['choice'] = 'all'
                    elif change == 'other-context': row['menu']['closeContextMatches'] = False
                    elif change == 'weather': receipt['weather']['rain'] = .3;self.sync(d)
                    else: row['lateSourceActions'] = 1
                    if change in ('water', 'soap', 'makeup-root', 'makeup-slot', 'body', 'ids'):
                        self.sync(d)
                    self.assertTrue(washing.check_case(*d))
        for change in ('no-reset', 'old-tail', 'late-progress', 'same-generation', 'short-watch'):
            d = body_evidence('body-cancel');r=d[1]
            if change == 'no-reset': r['reset'] = False
            elif change == 'old-tail': r['originalTailStarted'] = True
            elif change == 'late-progress': r['resetProof']['progress'] = .5
            elif change == 'same-generation': r['resetProof']['afterGeneration'] = 0
            else: r['lateObservedMs'] = 0
            with self.subTest(change=change): self.assertTrue(washing.check_case(*d))

    def test_body_logs_require_own_server_authority_without_clothing_replay(self):
        for kind in ('sp', 'mp'):
            with tempfile.TemporaryDirectory() as tmp:
                root = Path(tmp);cases = list(washing.BODY_CASES)
                context=dict(suite='washing',kind=kind,mode='toolkit',actor='client1')
                rows=[dict(event='setup',cases=cases,expected=len(cases),queueEnabled=True,nativeDurations=True)];raw=[]
                for case in cases:
                    _,row,prep,receipt=body_evidence(case,kind)
                    rows.append(dict(row,event='case',id=case));raw += [('PREPARED',prep),('VERIFIED',receipt)]
                rows.append(dict(event='complete',cases=cases,expected=len(cases),performed=len(cases),failed=0,skipped=0))
                text='\n'.join('[QUEUE_CHECK] '+json.dumps(dict(v,**context))for v in rows)+'\n[WASHING_TEST] COMPLETE\n'
                authority='\n'.join('[WASHING_TEST] '+k+' '+json.dumps(v)for k,v in raw)
                actor=root/'client1-launch.log';actor.write_text(text+('\n'+authority if kind=='sp'else''))
                if kind=='mp':(root/'server-launch.log').write_text(authority)
                selection=dict(body_evidence(kind=kind)[0],cases=cases)
                self.assertEqual([],washing.verify(root,selection,{})['issues'])
                actor.write_text(actor.read_text()+'\n[QUEUE_TEST] FAIL late body error')
                result=washing.verify(root,selection,{})
                self.assertTrue(result['issues']);self.assertTrue(all(v['status']=='failed'for v in result['outcomes']))

    @unittest.skipUnless(shutil.which('luajit'), 'LuaJIT is required for actual body selector')
    def test_actual_body_menu_selector_rejects_all_foreign_disabled_and_ambiguous_options(self):
        script = r'''
package.loaded['TimedActions/ISWashYourself']={}
package.loaded.QueueWashingBodyFixture={};package.loaded.QueueHealthEvents={}
PZSurvivorToolkit={ActionQueueLifecycle={registerObserver=function()return true end},ActionQueueOperations={deferCompletion=function()return false end}}
local M=assert(loadfile(arg[1]))()
local player,sink,soap={},{},{}
local list={size=function()return 1 end,get=function(_,i)assert(i==0);return soap end}
local root={options={}};local menu={options={}}
function root:getSubMenu()return menu end
local body={target=player,param1=sink,param2=list,param3=root,onSelect=function()end}
local all={target=player,param1=sink,param2=list,param3={washYourself=true},param4=false,onSelect=function()end}
menu.options={all,body};root.options={{subOption=1}}
local selected,index,option=M.selectMenu(root,player,sink,soap)
assert(selected==menu and index==2 and option==body)
for _,key in ipairs({'target','param1','param2','param3','param4','param5','param6','onSelect','notAvailable','isDisabled'})do
 local old=body[key]
 if key=='notAvailable'or key=='isDisabled'then body[key]=true
 elseif key=='onSelect'then body[key]=nil else body[key]={}end
 assert(M.selectMenu(root,player,sink,soap)==nil,'accepted foreign body option '..key)
 body[key]=old
end
menu.options={body,body};assert(not pcall(M.selectMenu,root,player,sink,soap),'accepted duplicate body selection')
print('actual body selector passed')
'''
        result=subprocess.run([shutil.which('luajit'),'-',str(ROOT/'tests/native_queue/washing/client/QueueWashingBody.lua')],input=script,text=True,capture_output=True)
        self.assertEqual(0,result.returncode,result.stdout+result.stderr)

    def test_clothing_and_body_cases_in_one_log(self):
        for kind in ('sp', 'mp'):
            with self.subTest(kind=kind), tempfile.TemporaryDirectory() as tmp:
                root=Path(tmp); cases=list(washing.CLOTHING_CASES+washing.BODY_CASES)
                context=dict(suite='washing',kind=kind,mode='toolkit',actor='client1')
                rows=[dict(event='setup',cases=cases,expected=len(cases),queueEnabled=True,nativeDurations=True)]; raw=[]
                for case in cases:
                    d=body_evidence(case,kind) if case in washing.BODY_CASES else evidence(kind=kind,case=case)
                    _,row,prep,receipt=d
                    rows.append(dict(row,event='case',id=case));raw += [('PREPARED',prep),('VERIFIED',receipt)]
                rows.append(dict(event='complete',cases=cases,expected=len(cases),performed=len(cases),failed=0,skipped=0))
                text='\n'.join('[QUEUE_CHECK] '+json.dumps(dict(v,**context))for v in rows)+'\n[WASHING_TEST] COMPLETE\n'
                authority='\n'.join('[WASHING_TEST] '+k+' '+json.dumps(v)for k,v in raw)
                (root/'client1-launch.log').write_text(text+('\n'+authority if kind=='sp'else''))
                if kind=='mp':(root/'server-launch.log').write_text(authority)
                selection=dict(body_evidence(kind=kind)[0],cases=cases)
                runtime={'roles':{'client1':{'cache':str(root/'client1')},'server':{'cache':str(root/'server')}}} if kind=='mp' else {}
                washing.validate(selection)
                self.assertEqual([],washing.verify(root,selection,runtime)['issues'])

    @unittest.skipUnless(shutil.which('luajit'), 'LuaJIT is required for actual body lifecycle bridge')
    def test_body_observer_requests_native_scope_off_without_granting_shared_ownership(self):
        script = r'''
package.path=arg[1]..'/client/?.lua;'..arg[1]..'/shared/?.lua;'..package.path
for _,name in ipairs({'TimedActions/ISQueueActionsAction','PZSurvivorToolkit/ActionQueueOperations','TimedActions/ISWashYourself','QueueWashingBodyFixture','QueueHealthEvents'})do package.loaded[name]={}end
ISQueueActionsAction={start=function()end}
PZSurvivorToolkit={Settings={actionQueue=function()return false end},ActionQueueOperations={deferCompletion=function()return false end,adoptCommandLifecycle=function()end}}
ISTimedActionQueue={queues={}}
local L=require 'PZSurvivorToolkit/ActionQueueLifecycle';assert(loadfile(arg[2]))()
local function up(fn,key,value)
 for i=1,100 do local name,current=debug.getupvalue(fn,i);if not name then break end
  if name==key then if value~=nil then debug.setupvalue(fn,i,value)end;return current end
 end;error('missing upvalue '..key)
end
local observers=up(up(L.begin,'observe'),'observers');assert(#observers==1)
local actor={};local action={Type='ISWashYourself',character=actor,action={}}
local q={character=actor,current=action,queue={action}};ISTimedActionQueue.queues[actor]=q
local phases={perform=0,complete=0,stop=0}
local entry={row={begin=phases}}
up(observers[1].begin,'active',{player=actor,seen={[action]=entry}})
assert(L.begin(action,'perform')==true,'queue-off observer did not request native bridge scope')
assert(phases.perform==1 and L.current(actor)==nil,'observation granted queue-off shared ownership')
assert(L.begin({Type='ISWashClothing',character=actor},'perform')==false,'foreign action requested body scope')
assert(L.begin({Type='ISWashYourself',character={}},'perform')==false,'foreign actor requested body scope')
assert(L.begin(action,'unknown')==false,'unknown phase requested body scope')
print('actual body bridge scope passed')
'''
        result=subprocess.run([shutil.which('luajit'),'-',
            str(ROOT/'PZSurvivorToolkit/42/media/lua'),
            str(ROOT/'tests/native_queue/washing/client/QueueWashingBody.lua')],input=script,text=True,capture_output=True)
        self.assertEqual(0,result.returncode,result.stdout+result.stderr)

    @unittest.skipUnless(shutil.which('luajit'), 'LuaJIT is required for actual fixture cleanup')
    def test_actual_cleanup_requires_verified_same_id_endpoint_after_native_cancel(self):
        script = r'''
package.loaded['TimedActions/ISWashClothing']={};package.loaded.QueueHealthEvents={}
local F=assert(loadfile(arg[1]))()
local cleanup
for i=1,30 do local name,value=debug.getupvalue(F.prepare,i);if not name then break end;if name=='cleanup'then cleanup=value end end
assert(cleanup,'actual cleanup missing')
local function list(values)return{size=function()return #values end,get=function(_,i)return values[i+1]end}end
function instanceof(item,name)return name=='InventoryContainer'and item.bag==true end
function isServer()return false end
Fluid={Water={}}
local part={index=function()return 0 end}
BloodClothingType={getCoveredParts=function()return list({part})end}
local function container()
 local c={values={}}
 function c:getItems()return list(self.values)end
 function c:getItemById(id)
  for _,v in ipairs(self.values)do if v:getID()==id then return v end;if v.bag then local found=v:getItemContainer():getItemById(id);if found then return found end end end
 end
 function c:Remove(item)for i,v in ipairs(self.values)do if v==item then table.remove(self.values,i);item.container=nil;return end end;error('removing absent item')end
 return c
end
local function item(c,id,kind)
 local v={container=c,id=id,kind=kind}
 function v:getID()return self.id end;function v:getFullType()return self.kind end;function v:getContainer()return self.container end
 c.values[#c.values+1]=v;return v
end
local function fixture(endpoint)
 local root,source=container(),container()
 local bag=item(root,10,'Base.Bag_ALICEpack_Army');bag.bag=true;function bag:getItemContainer()return source end
 local garment=item(endpoint=='root'and root or source,100,'Base.Tshirt_DefaultTEXTURE_TINT')
 function garment:getBloodClothingType()return{}end;function garment:getBloodLevel()return 7.5 end;function garment:getDirtiness()return 5 end
 function garment:getWetness()return 0 end;function garment:getItemAfterCleaning()return nil end
 function garment:getBlood()return .15 end;function garment:getDirt()return .10 end
 local soap=item(root,30,'Base.Soap2');function soap:getCurrentUses()return 20 end
 local book=item(root,20,'Base.BookCarpentry1');function book:getAlreadyReadPages()return 220 end;function book:getNumberOfPages()return 220 end
 local actor={getInventory=function()return root end,getOnlineID=function()return 1 end,isEquipped=function()return false end}
 local fluid={getAmount=function()return 15 end,isPureFluid=function()return true end,isInputLocked=function()return true end}
 local square={transmitRemoveItemFromSquare=function(self,obj)self.removed=obj end}
 local sink={getFluidAmount=function()return 15 end,getFluidContainer=function()return fluid end,isMovedThumpable=function()return true end,
  getUsesExternalWaterSource=function()return false end,getModData=function()return{canBeWaterPiped=true}end,
  getSquare=function()return square end,getObjectIndex=function()return -1 end}
 F.resolveSink=function(spec)assert(spec=='owned-source');return sink end
 local state={player=actor,root=root,sink=sink,case='cancel-after-pickup',ids={bagId=10,bagType=bag:getFullType(),soap={id=30},book=20,sink='owned-source',
  garments={{id=100,kind=garment:getFullType()}}}}
 return state,garment,root,source,square,sink
end
for _,endpoint in ipairs({'bag','root'})do
 local state,garment,root,source,square,sink=fixture(endpoint)
 local receipt=assert(F.verify(state))
 assert(receipt.garments[1].rootCount==(endpoint=='root'and 1 or 0))
 cleanup(state);assert(state.verifiedReceipt==receipt)
 assert(#root.values==0 and square.removed==sink,'verified endpoint cleanup failed '..endpoint)
end
for _,mutation in ipairs({'endpoint','type','duplicate','missing-receipt','invalid-receipt','foreign-bag-item'})do
 local state,garment,root,source=fixture('bag');assert(F.verify(state))
 if mutation=='endpoint'then source:Remove(garment);root.values[#root.values+1]=garment;garment.container=root
 elseif mutation=='type'then garment.kind='Base.Shirt_FormalWhite'
 elseif mutation=='duplicate'then source.values[#source.values+1]=garment
 elseif mutation=='missing-receipt'then state.verifiedReceipt=nil
 elseif mutation=='invalid-receipt'then state.verifiedReceipt.garments[1].rootCount=1
 else item(source,777,'Base.Soap2')end
 assert(not pcall(cleanup,state),'cleanup accepted changed/unverified endpoint '..mutation)
 assert(root:getItemById(10),'failed endpoint preflight already removed bag')
end
print('actual verified receipt cleanup passed')
'''
        result=subprocess.run([shutil.which('luajit'),'-',str(ROOT/'tests/native_queue/washing/shared/QueueWashingFixture.lua')],input=script,text=True,capture_output=True)
        self.assertEqual(0,result.returncode,result.stdout+result.stderr)

    @unittest.skipUnless(shutil.which('luajit'), 'LuaJIT is required for actual readiness predicates')
    def test_actual_body_readiness_names_alias_parts_weather_and_bounds_diagnostics(self):
        script = r'''
package.loaded['TimedActions/ISWashYourself']={}
local logged,last={},nil;package.loaded.QueueHealthEvents={encode=function(value)last=value;return 'json'end};print=function()logged[#logged+1]=last end
local B=assert(loadfile(arg[1]))()
ItemBodyLocation={MAKE_UP_FULL_FACE='full',MAKE_UP_EYES='eyes',MAKE_UP_EYES_SHADOW='shadow',MAKE_UP_LIPS='lips'}
BloodBodyPartType={MAX={index=function()return 18 end},FromIndex=function(i)return i end}
SandboxVars={RainCleansBlood={AlwaysClean=false}};local rain=0
getClimateManager=function()return{getPrecipitationIntensity=function()return rain end,getRainIntensity=function()return rain end,getSnowIntensity=function()return 0 end}end
function instanceof()return false end
local client,server=false,false;function isClient()return client end;function isServer()return server end
local values={};local root={}
function root:getItems()return{size=function()return #values end,get=function(_,i)return values[i+1]end}end
function root:getItemById(id)for _,v in ipairs(values)do if v:getID()==id then return v end end end
local function item(id,kind)
 return{getID=function()return id end,getFullType=function()return kind end,getContainer=function()return root end,getCurrentUses=function()return 20 end}
end
local soap,book,makeup=item(30,'Base.Soap2'),item(20,'Base.BookCarpentry1'),item(40,'Base.MakeUp_Crow');values={soap,book,makeup}
local worn=makeup;local dirty=true;local visual={getBlood=function(_,i)return dirty and i==0 and .15 or 0 end,getDirt=function(_,i)return i<2 and .10 or 0 end}
local player={getInventory=function()return root end,getOnlineID=function()return 0 end,getHumanVisual=function()return visual end,
 getWornItem=function(_,slot)if slot=='eyes'then return worn end end}
local amount=15;local sink={getFluidAmount=function()return amount end}
local F={resolveSink=function()return sink end}
local meta={case='body-full',actorId=0,soap={id=30,kind='Base.Soap2',uses=20},book=20,makeup={id=40,kind='Base.MakeUp_Crow',slot='eyes'},sink={amount=15},body=B.snapshot(player),weather=B.weather()}
assert(B.preparationStatus(player,meta,F).ready)
worn=item(40,'Base.MakeUp_Crow')
local status=B.preparationStatus(player,meta,F)
assert(not status.ready and not status.predicates.makeupIdentity and not status.actual.makeupSameReference and status.predicates.wornIds and status.predicates.parts)
assert(status.actual.makeup.id==status.actual.wornMakeup.id and status.actual.makeupCount==1)
local alias=worn;alias.getContainer=function()return nil end
assert(not B.makeupIdentity(player,meta),'SP accepted visual alias')
client=true;assert(B.makeupIdentity(player,meta),'client rejected native unattached visual')
assert(B.preparationStatus(player,meta,F).ready,'client alias blocked readiness')
book.getAlreadyReadPages=function()return 220 end;book.getNumberOfPages=function()return 220 end
Fluid={Water={}};sink.getFluidContainer=function()return{getAmount=function()return amount end,isPureFluid=function()return true end,isInputLocked=function()return true end}end
sink.isMovedThumpable=function()return true end;sink.getUsesExternalWaterSource=function()return false end;sink.getModData=function()return{canBeWaterPiped=true}end
local receipt=assert(B.verify({player=player,root=root,ids=meta,case=meta.case,sink=sink},F))
assert(receipt.makeup.worn and receipt.makeup.rootCount==1 and receipt.makeup.totalCount==1,'client receipt lost native visual identity')
server=true;assert(not B.makeupIdentity(player,meta),'server accepted visual alias');server=false
for _,bad in ipairs({item(41,'Base.MakeUp_Crow'),item(40,'Base.MakeUp_Skull'),item(40,'Base.MakeUp_Crow')})do
 worn=bad;assert(not B.makeupIdentity(player,meta),'accepted wrong/attached worn identity')
end
local attached=item(40,'Base.MakeUp_Crow');attached.getContainer=function()return{}end;worn=attached;assert(not B.makeupIdentity(player,meta),'accepted foreign attached visual')
worn=alias;values[#values+1]=makeup;assert(not B.makeupIdentity(player,meta),'accepted duplicate root ID');values[#values]=nil
values[#values]=nil;assert(not B.makeupIdentity(player,meta),'accepted missing root');values[#values+1]=makeup
local oldSlot=meta.makeup.slot;meta.makeup.slot='lips';assert(not B.makeupIdentity(player,meta),'accepted wrong slot');meta.makeup.slot=oldSlot
assert(player:getWornItem('eyes')==alias and root:getItemById(40)==makeup,'identity observation rebound native objects')
client=false;worn=item(40,'Base.MakeUp_Crow')
dirty=false;assert(not B.preparationStatus(player,meta,F).predicates.parts);dirty=true
rain=.5;assert(not B.preparationStatus(player,meta,F).predicates.dry);rain=0
amount=0;assert(not B.preparationStatus(player,meta,F).predicates.sinkAmount);amount=15
local now=0;function getTimestampMs()return now end
for _,time in ipairs({0,200,1000,5000,15000,16000})do now=time;assert(not B.resolve(player,meta,F))end
assert(#logged==4,'readiness diagnostics were not bounded')
worn=makeup;assert(B.resolve(player,meta,F));assert(#logged==5 and logged[5].ready)
assert(B.resolve(player,meta,F));assert(#logged==5,'repeated ready diagnostics')
'''
        result=subprocess.run([shutil.which('luajit'),'-',str(ROOT/'tests/native_queue/washing/shared/QueueWashingBodyFixture.lua')],input=script,text=True,capture_output=True)
        self.assertEqual(0,result.returncode,result.stdout+result.stderr)

    def test_flat_then_mixed_cases_share_one_sp_host_log(self):
        for kind in ('sp','mp'):
            with self.subTest(kind=kind),tempfile.TemporaryDirectory()as tmp:
                root=Path(tmp);cases=['borrowed-single-soap',*washing.MIXED_CASES]
                context=dict(suite='washing',kind=kind,mode='toolkit',actor='client1')
                rows=[dict(event='setup',cases=cases,expected=len(cases),queueEnabled=True,nativeDurations=True)];raw=[]
                for case in cases:
                    _,row,p,r=mixed_evidence(case,kind)if case in washing.MIXED_CASES else evidence(False,kind,single=True)
                    rows.append(dict(row,event='case',id=case));raw.extend([('PREPARED',p),('VERIFIED',r)])
                rows.append(dict(event='complete',cases=cases,expected=len(cases),performed=len(cases),failed=0,skipped=0))
                text='\n'.join('[QUEUE_CHECK] '+json.dumps(dict(v,**context))for v in rows)+'\n[WASHING_TEST] COMPLETE\n'
                authority='\n'.join('[WASHING_TEST] '+k+' '+json.dumps(v)for k,v in raw)
                (root/'client1-launch.log').write_text(text+('\n'+authority if kind=='sp'else''))
                if kind=='mp':(root/'server-launch.log').write_text(authority)
                selection=dict(mixed_evidence(kind=kind)[0],cases=cases)
                self.assertEqual([],washing.verify(root,selection,{})['issues'])

    def test_mixed_reset_preserves_the_paid_endpoint_in_both_directions(self):
        d=mixed_evidence('mixed-reset-after-body');row,p,r=d[1:]
        r['garments'][0].update(rootCount=1,sourceCount=0);self.sync(d)
        self.assertTrue(washing.check_case(*d),'unpaid root retention was accepted')
        row['records'][0]['progress']=True
        row['resetProof']['paid']['garments'][0].update(rootCount=1,sourceCount=0)
        self.assertEqual([],washing.check_case(*d))
        r['garments'][0].update(rootCount=0,sourceCount=1);self.sync(d)
        self.assertTrue(washing.check_case(*d),'unproven post-reset return was accepted')

    @unittest.skipUnless(shutil.which('luajit'),'LuaJIT is required for actual bandage source guard')
    def test_actual_bandage_fallback_guard_requires_known_exact_bindings_and_water_rule_api(self):
        script=r'''
local files,prototypes={},{}
local function fn(file,hash,slots)
 local f=function()end;files[f]=file;prototypes[f]={hash=hash,slots=slots or {}};return f
end
getFilenameOfClosure=function(f)return files[f]end
package.loaded['PZSurvivorToolkit/SourceProof']={closure=function(f,name)return files[f]==name end,own=rawget}
local function capture(f,proof)
 local p=prototypes[f]
 if not p or p.hash~=proof.fingerprint then return false end
 for _,rule in ipairs(proof.captures)do
  local value=p.slots[rule.slot]
  if rule.test=='closure'then
   if not capture(value,rule.recipe)then return false end
  elseif rule.test=='identity'then
   if value~=rule.value then return false end
  elseif rule.test=='field'then
   if not value or value[rule.key]~=rule.predicate.value then return false end
  else error('unexpected predicate')end
 end
 return true
end
toolkitLuaCaptureFactsMatch=capture
toolkitLuaCaptureFactsApiMatches=function(f)return f==capture end
local complete=fn('WashWaterRule.lua');local trusted=true
package.loaded['PZSurvivorToolkit/WashWaterRule']={matchesComplete=function(f)return trusted and f==complete end}
PZSurvivorToolkit={ActionQueueCarts={status=function()return true end},ActionQueueCompat={verifySources=function()return true end}}
local M=assert(loadfile(arg[1]))()
local state={player={},root={},source={},sink={}}
local function item(input,container)
 return{getID=function()return input.id end,getFullType=function()return input.kind end,getContainer=function()return container end}
end
ISBaseTimedAction={begin=fn('ISBaseTimedAction.lua')}
ISWashClothing={new=fn('WMI_PatchWashClothing.lua'),start=fn('ISWashClothing.lua'),perform=fn('ISWashClothing.lua'),complete=complete,
 stop=fn('ISWashClothing.lua'),isValid=fn('WMI_PatchWashClothing.lua'),getDuration=fn('ISWashClothing.lua'),begin=ISBaseTimedAction.begin}
ISWashClothing.__index=ISWashClothing
local wash=setmetatable({Type='ISWashClothing'},ISWashClothing)
assert(M.reviewedFallback(wash));trusted=false;assert(not M.reviewedFallback(wash),'filename alone admitted unverified water cleanup');trusted=true
wash.perform=fn('ISWashClothing.lua');assert(not M.reviewedFallback(wash),'foreign instance lifecycle accepted');wash.perform=nil
wash.onCompleteFunc=fn('unknown.lua');assert(not M.reviewedFallback(wash));wash.onCompleteFunc=nil
ISInventoryTransferAction={new=fn('CartTransferInterceptor.lua'),start=fn('ISInventoryTransferAction.lua'),perform=fn('VisualUpdateQueue.lua'),
 stop=fn('ISInventoryTransferAction.lua'),isValid=fn('ISInventoryTransferAction.lua'),getDuration=fn('ISBaseTimedAction.lua')};ISInventoryTransferAction.__index=ISInventoryTransferAction
local approved=ISInventoryTransferAction.new;PZSurvivorToolkit.ActionQueueCarts.isTransferConstructor=function(f)return f==approved end

local bandage={id=40,kind='Base.BandageDirty'};local source='WMI_CleanBandagesContext.lua'
local legacy=fn(source,'4998790dcde1d54047eb6cba76683c61eb1e06054e8008e20f4691e719691ddb')
local bound=fn(source,'cc1b5f7b58d2ee03a4e22aa1fdda92359f5880c9984857d6ecad895ef6fa4dbf')
local legacyStart=fn(source,'61db46dd94df4e8b263960179cd3d511e2564b8443558e4678b568a1185477e9',{[1]=ISInventoryTransferAction.start})
local transfer=setmetatable({Type='ISInventoryTransferAction',item=item(bandage,state.source),wmiFullType=bandage.kind,
 character=state.player,srcContainer=state.source,destContainer=state.root,start=legacyStart,onCompleteFunc=legacy},ISInventoryTransferAction)
transfer.onCompleteArgs={transfer,state.source,true}
local function fallback()return M.reviewedFallback(transfer,state,nil,bandage)end
local accepted,origins,facts=fallback();assert(accepted and facts.classCompleteNil and facts.instanceCompleteNil and facts.approvedConstructor)
ISInventoryTransferAction.complete=fn('ISBaseTimedAction.lua');assert(not fallback(),'invented non-native complete accepted');ISInventoryTransferAction.complete=nil
approved=fn('TransferRestrictions.lua');ISInventoryTransferAction.new=approved;ISInventoryTransferAction.isValid=fn('Nested.lua');assert(fallback(),'known Restrictions/Nested bindings rejected')
ISInventoryTransferAction.new=fn('TransferRestrictions.lua');assert(not fallback(),'unapproved same-source constructor accepted');ISInventoryTransferAction.new=approved
transfer.wmiFullType='Base.Bandage';assert(not fallback());transfer.wmiFullType=bandage.kind
transfer.onCompleteFunc=fn(source);assert(not fallback(),'different WMI closure accepted')
transfer.wmiSelectedId=bandage.id;transfer.start=nil;transfer.onCompleteFunc=bound
assert(fallback() and M.reviewedBandagePickup(transfer,state,bandage),'exact-ID WMI pickup rejected')
transfer.wmiSelectedId=bandage.id+1;assert(not fallback(),'different WMI input ID accepted');transfer.wmiSelectedId=bandage.id
transfer.start=legacyStart;assert(not fallback(),'legacy WMI start accepted with exact ID');transfer.start=nil
transfer.start=ISInventoryTransferAction.start;assert(not fallback(),'instance start accepted with exact ID');transfer.start=nil
transfer.onCompleteFunc=legacy;assert(not fallback(),'legacy callback accepted with exact ID');transfer.onCompleteFunc=bound
transfer.onCompleteArgs[2]=state.root;assert(not fallback(),'foreign original container accepted');transfer.onCompleteArgs[2]=state.source
local owner=ISInventoryTransferAction;ISInventoryTransferAction=nil;assert(not fallback(),'missing class accepted');ISInventoryTransferAction=owner

local garment={id=100,kind='Base.Tshirt_DefaultTEXTURE_TINT'};local compat='ActionQueueCompat.lua'
local pickup=setmetatable({Type='ISInventoryTransferAction',character=state.player,item=item(garment,state.source),
 srcContainer=state.source,destContainer=state.root,wmiOriginalContainer=state.source,wmiExpectedFullType=garment.kind,
 wmiWillTransform=false,wmiRequireAdjSink=true,allowMissingItems=false,wmiBeforeInvIds={}},owner)
pickup.onCompleteArgs={pickup}
local bag={transfer=pickup,root=state.root,character=state.player,sink=state.sink}
local scope=fn(compat,'4fdd62c1518863e9c74b578a4c5b7338079663ae3fb769c8135fe9917a0bb023')
local nested=fn('WMI_WashingSubmenus.lua','796c7adad4d9f2dd1c626cba10bbe9b2f84656bad7befc8eb2641811755beb0e')
local original=fn('WMI_WashingSubmenus.lua','b256d8c1d900bace91de585c1b497b42166d2a0c12bc8d03f973d65b80373bdb',{[0]=nested})
local wrapper=fn(compat,'10473f7a811d0062340701f46f04d4694e5e48b8794381d9b456fcf5c9fda4c7',{[0]=scope,[1]=bag,[2]=original})
pickup.onCompleteFunc=wrapper
local function bagFallback()return M.reviewedFallback(pickup,state,garment)end
local ok,_,bagFacts=bagFallback();assert(ok and bagFacts.bagPickup,'real-structure native pickup wrapper rejected')
bag.transfer=transfer;assert(not bagFallback(),'same pickup wrapper for another transfer accepted');bag.transfer=pickup
bag.root={};assert(not bagFallback(),'unrelated root accepted');bag.root=state.root
pickup.onCompleteFunc=fn(compat);assert(not bagFallback(),'unrelated Toolkit callback accepted');pickup.onCompleteFunc=wrapper
pickup.wmiSelectedId=garment.id;pickup.wmiBeforeInvIds=nil
assert(not bagFallback(),'unpatched clothing callback accepted with exact ID')
prototypes[nested].hash='98b485795056012028a9e317188286d00334ebac20230d9ee6b3cc86e064fff2'
assert(bagFallback(),'exact-ID clothing callback rejected')
wash.character=state.player;wash.item=item(garment,state.root);wash.sink=state.sink
local begin=fn(compat,'9f437ef863d5043df029a13f700f9daa4904a56514d819373b5d76f462e4e09c',
 {[1]=wash,[3]=ISWashClothing,[9]=bag})
wash.begin=begin
local function washFallback(prior)return M.reviewedFallback(wash,state,garment,nil,prior)end
local washed,_,washFacts=washFallback(pickup);assert(washed and washFacts.bagWash,'real-structure native wash begin rejected')
assert(not washFallback(transfer),'different previously verified pickup accepted')
bag.sink={};assert(not washFallback(pickup),'other sink captured in begin');bag.sink=state.sink
wash.begin=fn(compat);assert(not washFallback(pickup),'foreign Toolkit begin accepted');wash.begin=begin
toolkitLuaCaptureFactsMatch=function()return true end
assert(not washFallback(pickup),'rebound capture helper accepted');toolkitLuaCaptureFactsMatch=capture
PZSurvivorToolkit.ActionQueueCarts.status=function()return false end;assert(not fallback(),'changed late Carts bindings accepted')
'''
        result=subprocess.run([shutil.which('luajit'),'-',str(ROOT/'tests/native_queue/washing/client/QueueWashingBandage.lua')],input=script,text=True,capture_output=True)
        self.assertEqual(0,result.returncode,result.stdout+result.stderr)

    @unittest.skipUnless(shutil.which('luajit'),'LuaJIT is required for actual bandage snapshot cleanup')
    def test_actual_bandage_snapshot_cleanup_requires_verified_new_id_favorite_and_endpoint(self):
        script=r'''
local M=assert(loadfile(arg[1]))()
function instanceof(value,name)return name=='InventoryContainer'and value.bag==true end
local function list(v)return{size=function()return#v end,get=function(_,i)return v[i+1]end}end
local function container()
 local c={values={}};function c:getItems()return list(self.values)end
 function c:getItemById(id)for _,v in ipairs(self.values)do if v.id==id then return v end;if v.bag then local found=v.source:getItemById(id);if found then return found end end end end
 return c
end
local function item(c,id,kind)
 local v={id=id,kind=kind,container=c,favorite=true};function v:getID()return self.id end;function v:getFullType()return self.kind end
 function v:getContainer()return self.container end;function v:isFavorite()return self.favorite end;function v:getBloodLevel()return 0 end
 c.values[#c.values+1]=v;return v
end
local function fixture(full)
 local root,source=container(),container();local bag=item(root,1,'Base.Bag');bag.bag=true;bag.source=source;function bag:getItemContainer()return source end
 local value=item(source,full and 20 or 10,full and'Base.Bandage'or'Base.BandageDirty')
 local actor={getInventory=function()return root end}
 local ids={bagId=1,bandage={id=10,kind='Base.BandageDirty',afterType='Base.Bandage',favorite=true,blood=0,baselineClean={}}}
 local state={root=root,player=actor,ids=ids,case=full and'bandage-all'or'bandage-reset-after-body'}
 state.verifiedReceipt={bandage=M.snapshot(actor,ids)};return state,value,root,source
end
for _,full in ipairs({false,true})do
 local state,value,root,source=fixture(full);local id=M.cleanup(state);assert(id==value.id)
 value.favorite=false;assert(not pcall(M.cleanup,state),'mutated favorite cleanup accepted');value.favorite=true
 value.container=root;assert(not pcall(M.cleanup,state),'changed endpoint cleanup accepted');value.container=source
 if full then item(source,21,'Base.Bandage');assert(not pcall(M.cleanup,state),'ambiguous new output accepted')end
end
local state=fixture(false);state.verifiedReceipt=nil;assert(not pcall(M.cleanup,state),'unverified bandage cleanup accepted')
local multiple,first,root,source=fixture(true)
multiple.case='bandage-multiple'
local second=item(source,21,'Base.Bandage');second.favorite=false
local control=item(root,30,'Base.Bandage');control.favorite=false
multiple.ids.allIds={1,10,11,30}
multiple.ids.bandage={afterType='Base.Bandage',inputs={{id=10},{id=11}},
 baselineClean={{id=30,kind='Base.Bandage',favorite=false,blood=0,rootCount=1,sourceCount=0,totalCount=1}}}
local result=assert(M.multipleResult(multiple.player,multiple.ids))
assert(result.created[1].id==first.id and result.created[2].id==second.id)
multiple.verifiedReceipt={bandage=result}
assert(#M.cleanupMultiple(multiple)==2)
second.favorite=true;assert(not M.multipleResult(multiple.player,multiple.ids));second.favorite=false
control.container=source;assert(not M.multipleResult(multiple.player,multiple.ids));control.container=root
second.id=22;assert(not pcall(M.cleanupMultiple,multiple),'changed clean ID passed cleanup');second.id=21
item(root,11,'Base.BandageDirty');assert(not M.multipleResult(multiple.player,multiple.ids))
'''
        result=subprocess.run([shutil.which('luajit'),'-',str(ROOT/'tests/native_queue/washing/shared/QueueWashingBandageFixture.lua')],input=script,text=True,capture_output=True)
        self.assertEqual(0,result.returncode,result.stdout+result.stderr)

    def sync(self, data):
        _, row, _, receipt = data
        row.update({k: copy.deepcopy(v) for k, v in receipt.items() if k != 'case'})
        row['actualResources'] = copy.deepcopy(receipt)

    def test_native_effects_and_explicit_reset_pass_in_sp_host_both_modes(self):
        for cancel, single in ((False, False), (False, True), (True, False)):
            for kind in ('sp', 'mp'):
                for mode in ('toolkit', 'native'):
                    with self.subTest(cancel=cancel, kind=kind, mode=mode):
                        data = evidence(cancel, kind, mode, single=single)
                        washing.validate(data[0])
                        self.assertEqual([], washing.check_case(*data))
        data = evidence();data[1]['actualResources']['garments'][0]['wetness'] = 94.5
        self.assertEqual([], washing.check_case(*data))
        data = evidence();data[3]['garments'][0]['wetness'] = 0;self.sync(data)
        self.assertEqual([], washing.check_case(*data))

    def test_sink_must_remain_an_own_finite_unplumbed_fluid_source(self):
        for change in ('moved', 'external', 'plumbed', 'infinite', 'component-free', 'generic-sink', 'wrong-entity', 'capacity', 'unlocked-prepare', 'unlocked-live'):
            with self.subTest(change=change):
                d = evidence()
                if change == 'moved': d[2]['sink']['moved'] = False
                elif change == 'external': d[2]['sink']['usesExternalWaterSource'] = True
                elif change == 'plumbed': d[2]['sink']['canBeWaterPiped'] = False
                elif change == 'infinite': d[2]['sink'].update(amount=10000,capacity=10000)
                elif change == 'component-free': d[3]['sink']['fluidAmount'] = 20
                elif change == 'generic-sink': d[2]['sink']['sprite'] = 'fixtures_sinks_01_0'
                elif change == 'wrong-entity': d[2]['sink']['entity'] = 'Base.WaterDispenserNoBottle'
                elif change == 'capacity': d[2]['sink'].update(capacity=20,amount=20)
                elif change == 'unlocked-prepare': d[2]['sink']['inputLocked'] = False
                else: d[3]['sink']['inputLocked'] = False
                self.sync(d)
                self.assertTrue(washing.check_case(*d))

    def test_definition_and_stage_use_common_native_bootstrap_without_runner_changes(self):
        definition = washing.definitions()['washing']
        self.assertEqual(1, definition['clients'])
        self.assertEqual([case for case in washing.CASES if case not in washing.HISTORICAL_CASES],
                         [v['id'] for v in definition['cases']])
        for kind in ('mp', 'sp'):
            selection = evidence(kind=kind)[0]
            with patch.object(washing.craft, 'stage_common') as common:
                washing.stage(ROOT, None, None, None, selection, {}, {})
                common.assert_called_once_with(ROOT, None, None, None, selection, {}, {})
        self.assertTrue(all(p.is_file() for p in washing.sources(ROOT, selection)))
        for change in ({'clients': 2}, {'clients': True}, {'languages': ['EN', 'RU']}, {'actor': 'client2'},
                       {'cases': list(reversed(washing.CASES))}, {'options': {'world_template': '/tmp/save'}},
                       {'mods': list(washing.craft.MODS)}, {'kind': 'mp', 'options': {}}):
            with self.subTest(change=change), self.assertRaises(ValueError):
                washing.validate(dict(selection, **change))

    def test_menu_family_progress_and_shared_migration_cannot_be_claimed_by_queue_idle(self):
        for change in ('menu', 'aggregate', 'bag', 'methods', 'family', 'proof', 'progress', 'root',
                       'duration', 'local-defer', 'no-shared', 'duplicate-boundary', 'incomplete-boundary', 'tail'):
            with self.subTest(change=change):
                d = evidence();row = d[1];wash = row['records'][1]
                if change == 'menu': row['menu']['method'] = 'fixtureScoped'
                elif change == 'aggregate': row['menu']['exactArguments'] = False
                elif change == 'bag': row['menu']['bagWorn'] = False
                elif change == 'methods': wash['methodsUnchanged'] = False
                elif change == 'family': wash['behavior'] = 'compat.selected-chains'
                elif change == 'proof': wash['sourceProof'] = False
                elif change == 'progress': wash['progress'] = False
                elif change == 'root': wash['inputRoot'] = False
                elif change == 'duration': wash['duration'] = 1
                elif change == 'local-defer': row['localDeferrals'] = 1
                elif change == 'no-shared': wash['begin']['perform'] = wash['finish']['perform'] = 0
                elif change == 'duplicate-boundary': wash['begin']['perform'] = wash['finish']['perform'] = 2
                elif change == 'incomplete-boundary': wash['finish']['perform'] = 0
                else: row['tailProgress'] = False
                self.assertTrue(washing.check_case(*d))

    def test_exact_consumption_cleaning_and_conservation_are_authoritative(self):
        for change in ('free-water', 'double-water', 'free-soap', 'double-soap', 'dirt', 'part', 'dry',
                       'duplicate', 'root', 'new-id', 'transform', 'foreign-output', 'tail'):
            with self.subTest(change=change):
                d = evidence(single=change == 'free-soap');receipt = d[3];item = receipt['garments'][0]
                if change == 'free-water': receipt['sink']['amount'] = 20
                elif change == 'double-water': receipt['sink']['amount'] = 0
                elif change == 'free-soap': receipt['soap']['uses'] = 20
                elif change == 'double-soap': receipt['soap']['uses'] = 16
                elif change == 'dirt': item['dirt'] = 1
                elif change == 'part': item['parts'][0]['blood'] = .15
                elif change == 'dry': item['wetness'] = 101
                elif change == 'duplicate': item['totalCount'] = 2
                elif change == 'root': item.update(rootCount=1, sourceCount=0)
                elif change == 'new-id': item['id'] += 10
                elif change == 'transform': item['transforming'] = True
                elif change == 'foreign-output': receipt['allIds'].append(888)
                else: receipt['tailRead'] = False
                self.sync(d)
                self.assertTrue(washing.check_case(*d))

    def test_local_view_cannot_echo_wrong_server_effects_or_disagree(self):
        for key in ('soap', 'sink', 'garments'):
            d = evidence();actual = d[1]['actualResources']
            if key == 'soap': actual[key]['uses'] += 1
            elif key == 'sink': actual[key]['amount'] += 1
            else: actual[key][0]['sourceCount'] = 0
            with self.subTest(key=key): self.assertTrue(washing.check_case(*d))

    def test_actual_menu_flags_and_both_native_soap_list_shapes_control_costs(self):
        for single in (False, True):
            for shape in ('lua-table', 'java-list'):
                d = evidence(single=single);d[1]['menu']['soapList']['shape'] = shape
                self.assertEqual([], washing.check_case(*d))
                for change in ('flag', 'soap-shape', 'soap-id', 'soap-count', 'soap-cost', 'no-soap-duration'):
                    with self.subTest(single=single, shape=shape, change=change):
                        bad = copy.deepcopy(d)
                        if change == 'flag': bad[1]['menu']['noSoap'] = single
                        elif change == 'soap-shape': bad[1]['menu']['soapList']['shape'] = 'invented-list'
                        elif change == 'soap-id': bad[1]['menu']['soapList']['items'][0]['id'] += 1
                        elif change == 'soap-count': bad[1]['menu']['soapList']['count'] = 2
                        elif change == 'soap-cost':
                            bad[3]['soap']['uses'] = 20;self.sync(bad)
                        elif not single:
                            bad[1]['records'][1]['duration'] = 800
                        else: continue
                        self.assertTrue(washing.check_case(*bad))

    def test_batch_uses_live_soap_even_when_menu_says_no_soap(self):
        for case in washing.BATCH_CASES:
            for kind in ('sp', 'mp'):
                for editor in (True, False):
                    with self.subTest(case=case, kind=kind, editor=editor):
                        evidence_row = evidence(kind=kind, mode='toolkit' if editor else 'native', case=case)
                        self.assertEqual([], washing.check_case(*evidence_row))
                        if not editor:
                            selection, row, _, _ = evidence_row
                            selection['mode'] = 'toolkit'
                            selection['options']['washing_editor_off_cases'] = [case]
                            washing.validate(selection)
                            self.assertEqual([], washing.check_case(*evidence_row))
                            row['editor'] = True
                            self.assertTrue(washing.check_case(*evidence_row))
                            row['editor'] = False
                        bad = copy.deepcopy(evidence_row)
                        bad[1]['records'][4]['noSoap'] = not bad[1]['records'][4]['noSoap']
                        self.assertTrue(washing.check_case(*bad))
        bad = evidence(case='borrowed-batch-partial')
        bad[1]['records'][4].update(nativeTime=187, nativeMaxTime=187.5)
        self.assertTrue(washing.check_case(*bad))
        bad = evidence(case='borrowed-batch-partial')
        bad[3].pop('depletedUses');self.sync(bad)
        self.assertTrue(washing.check_case(*bad))
        bad = evidence(case='borrowed-batch-empty')
        bad[1]['menu']['soapId'] = 30
        self.assertTrue(washing.check_case(*bad))

    def test_lost_soap_requires_replication_after_exact_paid_return_before_next_pickup(self):
        for change in ('wrong-soap', 'wrong-remaining-uses', 'wrong-first-item', 'unexpected-water',
                       'unreplicated', 'too-late', 'reordered-pickup'):
            with self.subTest(change=change):
                bad = evidence(kind='mp', case='borrowed-batch-lost')
                row, receipt = bad[1], bad[3]
                if change == 'wrong-soap': receipt['soapRemoval']['id'] += 1
                elif change == 'wrong-remaining-uses': receipt['soapRemoval']['remainingUses'] -= 1
                elif change == 'wrong-first-item': receipt['soapRemoval']['firstId'] += 1
                elif change == 'unexpected-water': receipt['soapRemoval']['waterAmount'] -= 5
                elif change == 'unreplicated': row.pop('removalObserved')
                elif change == 'too-late': row['removalObserved']['afterSteps'] = 4
                else: row['progression'][2], row['progression'][3] = row['progression'][3], row['progression'][2]
                self.sync(bad)
                self.assertTrue(washing.check_case(*bad))

    @unittest.skipUnless(shutil.which('luajit'), 'LuaJIT is required for actual observer delegation check')
    def test_actual_observer_distinguishes_late_actions_and_short_host_pickups(self):
        script = r'''
package.preload.QueuePreflight=function()return {onGameStart=function(events,fn)events.OnGameStart.Add(fn)end,onTick=function(events,fn)events.OnTick.Add(fn)end}end

for _,name in ipairs({'PZSurvivorToolkit/ActionQueuePanel','TimedActions/ISReadABook','ISUI/WMI_WashingSubmenus'})do package.loaded[name]={}end
local testKind=arg[3]or 'sp'
package.loaded.QueueTestSelection={mode='toolkit',kind=testKind,cases={'cancel-after-pickup'}}
package.loaded.QueueHealthEvents=assert(loadfile(arg[2]))();package.loaded.QueueWashingFixture={}
local tick
Events={};for _,name in ipairs({'OnServerCommand','OnGameStart','OnPlayerUpdate','OnTick'})do
 local event=name;Events[name]={Add=function(fn)if event=='OnTick'then tick=fn end end}
end
local ctor=function()end;ISInventoryTransferAction={new=ctor}
local observed;local queue={queue={}}
ISTimedActionQueue={
 getTimedActionQueue=function()return queue end,
 add=function(action,a,b)observed={action,a,b};return queue,nil,42 end,
 addAfter=function(previous,action)if previous then return queue,action end end,
 addToQueue=function(q,action)assert(q==queue);return 'direct' end}
local observer
PZSurvivorToolkit={ActionQueueLifecycle={registerObserver=function(_,o)observer=o;return true end},ActionQueueOperations={deferCompletion=function()end}}
assert(loadfile(arg[1]))()
local function set(fn,wanted,value)
 for i=1,100 do local name,found=debug.getupvalue(fn,i);if not name then break end
  if name==wanted then if value~=nil then debug.setupvalue(fn,i,value)end;return found end
 end;error('missing fixture upvalue '..wanted)
end
local actor={};function getPlayer()return actor end;function getTimestampMs()return 12345 end
local run={resetting=true,lateSourceActions=0}
set(set(ISTimedActionQueue.addToQueue,'admitted'),'run',run)
local late={Type='ISInventoryTransferAction',item={getID=function()return 987 end},character=actor}
local a,b,c=ISTimedActionQueue.add(late,'unchanged',77)
assert(a==queue and b==nil and c==42 and observed[1]==late and observed[2]=='unchanged'and observed[3]==77)
assert(run.lateSourceActions==1 and ISInventoryTransferAction.new==ctor)
run.resetting=false;run.reset=true
ISTimedActionQueue.add({Type='other',character={}})
assert(ISTimedActionQueue.addAfter(nil,late)==nil and run.lateSourceActions==1)
local fresh={Type='ISReadABook',character=actor}
run.admittingReader=fresh
ISTimedActionQueue.add(fresh)
run.admittingReader=nil;run.freshTail=fresh
assert(run.lateSourceActions==1)
local q,actual=ISTimedActionQueue.addAfter(fresh,late)
assert(q==queue and actual==late and run.lateSourceActions==2)
assert(ISTimedActionQueue.addToQueue(queue,{character=actor})=='direct' and run.lateSourceActions==3)
ISTimedActionQueue.add(fresh)
ISTimedActionQueue.add({Type='ISReadABook',character=actor})
assert(run.lateSourceActions==5)
-- A direct table insertion can also revive a removed action after the
-- washing loop has gone idle, while the client awaits its server receipt.
set(tick,'started',true);set(tick,'phase','receipt')
function isIngameState()return true end
function isClient()return testKind=='mp'end
function actor:isDead()return false end
function actor:getSquare()return {}end
function actor:getOnlineID()return 1 end
run.lateSourceActions=0
queue.queue={fresh};tick();assert(run.lateSourceActions==0)
queue.queue={fresh,late};tick();assert(run.lateSourceActions==1)
if testKind=='mp'then
 -- With the editor disabled the observer must explicitly request finish.
 local state={source={},root={}}
 set(observer.begin,'enabled',false)
 set(set(observer.begin,'completedPickup'),'state',state)
 local row={id=987,progress=false}
 run={currentAll=true,progression={},seen={[late]={row=row}}}
 set(observer.begin,'run',run)
 queue.current=late;late.srcContainer=state.source;late.destContainer=state.root
 late.wmiSelectedId=987;late.transactionId=7;late.queueList={{items={late.item}}}
 local duration,rejected=0,false
 function isItemTransactionDone(tx)return tx==7 end
 function isItemTransactionRejected()return rejected end
 function getItemTransactionDuration()return duration end
 assert(not observer.begin(late,'perform')and not row.completedPickup)
 duration=12;rejected=true
 assert(not observer.begin(late,'perform')and not row.completedPickup)
 rejected=false;late.queueList[1].items={fresh}
 assert(not observer.begin(late,'perform')and #run.progression==0)
 late.queueList[1].items={late.item}
 assert(observer.begin(late,'perform')==true and row.completedPickup.transaction==7)
 late.transactionId=0;observer.finish(late,'perform',true)
 assert(row.completedPickup.finished and row.transactionDuration==12 and not row.progress)
 assert(#run.progression==1 and run.progression[1].id==987 and run.progression[1].kind=='pickup')
end
print('actual reset observer preserves delegation and rejects late work')
'''
        for kind in ('sp', 'mp'):
            result = subprocess.run([shutil.which('luajit'), '-', str(ROOT / 'tests/native_queue/washing/client/ZZWashing.lua'),
                                     str(ROOT / 'tests/native_queue/health/shared/QueueHealthEvents.lua'), kind],
                                    input=script, text=True, capture_output=True)
            self.assertEqual(0, result.returncode, result.stdout + result.stderr)
            self.assertIn('actual reset observer preserves delegation and rejects late work', result.stdout)

    @unittest.skipUnless(shutil.which('luajit'), 'LuaJIT is required for actual menu selection check')
    def test_actual_selector_preserves_aggregate_no_soap_and_selects_individual_soap(self):
        script = r'''
package.preload.QueuePreflight=function()return {onGameStart=function(events,fn)events.OnGameStart.Add(fn)end,onTick=function(events,fn)events.OnTick.Add(fn)end}end

for _,name in ipairs({'PZSurvivorToolkit/ActionQueuePanel','TimedActions/ISReadABook','ISUI/WMI_WashingSubmenus'})do package.loaded[name]={}end
local config={mode='toolkit',cases={'borrowed-batch'}};package.loaded.QueueTestSelection=config
package.loaded.QueueHealthEvents=assert(loadfile(arg[2]))()
package.loaded.QueueWashingFixture={noSoap=function(case)return case=='borrowed-batch'end}
local tick
Events={};for _,name in ipairs({'OnServerCommand','OnGameStart','OnPlayerUpdate','OnTick'})do
 local event=name;Events[name]={Add=function(fn)if event=='OnTick'then tick=fn end end}
end
PZSurvivorToolkit={ActionQueueLifecycle={registerObserver=function()return true end},ActionQueueOperations={deferCompletion=function()end}}
ISTimedActionQueue={add=function()end}
assert(loadfile(arg[1]))()
local function upvalue(fn,wanted,value)
 for i=1,100 do local name,found=debug.getupvalue(fn,i);if not name then break end
  if name==wanted then if value~=nil then debug.setupvalue(fn,i,value)end;return found end
 end;error('missing fixture upvalue '..wanted)
end
local dispatch=upvalue(tick,'dispatch');local selectOption=upvalue(dispatch,'menuOption')
local actor,sink,source={},{},{}
function getPlayer()return actor end
function instanceof(value,kind)return type(value)=='table'and(kind=='InventoryItem'and value.id~=nil or kind=='Clothing'and value.clothing==true)end
local function item(id,kind,clothing)
 return {id=id,clothing=clothing,getID=function()return id end,getFullType=function()return kind end,
  getCurrentUses=function()return 20 end,getContainer=function()return source end}
end
local soap=item(30,'Base.Soap2',false);local a,b=item(100,'Base.Tshirt_DefaultTEXTURE_TINT',true),item(101,'Base.Shirt_FormalWhite',true)
upvalue(selectOption,'state',{sink=sink,soap=soap,source=source})
upvalue(selectOption,'ids',{garments={{id=100},{id=101}}})
local callback=function()end
local aggregate={name='bag all',target=actor,onSelect=callback,param1=sink,param2={soap},param3={a,b},param5=true}
local individual={name='one shirt',target=actor,onSelect=callback,param1=sink,param2={soap},param3={a},param5=false}
local all={name='aggregate body/items',target=actor,onSelect=callback,param1=sink,param2={soap},param3={regularItems={a,b}},param5=true}
local header={name='header',param2=false}
local menu={options={header,all,aggregate,individual}}
local selected,index,option,tree,soaps=selectOption(menu,{[100]=true,[101]=true})
assert(selected==menu and index==3 and option==aggregate and option.param5==true)
assert(soaps.shape=='lua-table'and soaps.count==1 and #tree.rows==4 and tree.rows[3].noSoap=='true')
config.cases[1]='borrowed-single-soap';upvalue(selectOption,'ids',{garments={{id=100}}})
selected,index,option,tree,soaps=selectOption(menu,{[100]=true})
assert(index==4 and option==individual and option.param5==false and soaps.shape=='lua-table')
individual.param2={size=function()return 1 end,get=function(_,i)assert(i==0);return soap end}
selected,index,option,tree,soaps=selectOption(menu,{[100]=true});assert(index==4 and soaps.shape=='java-list')
assert(aggregate.param5==true and individual.param5==false,'selector rewrote native callback arguments')
print('actual native menu shape/flag selection passed')
'''
        result = subprocess.run([shutil.which('luajit'), '-', str(ROOT / 'tests/native_queue/washing/client/ZZWashing.lua'),
                                 str(ROOT / 'tests/native_queue/health/shared/QueueHealthEvents.lua')],
                                input=script, text=True, capture_output=True)
        self.assertEqual(0, result.returncode, result.stdout + result.stderr)
        self.assertIn('actual native menu shape/flag selection passed', result.stdout)

    def test_natural_one_tick_wait_is_counted_without_fake_progress_or_longer_duration(self):
        for mode in ('native', 'toolkit'):
            d = evidence(kind='mp', mode=mode)
            boundary = dict(perform=int(mode == 'toolkit'), complete=0, stop=0)
            wait = dict(kind='WMI_WaitForInvUpdate', id=100, duration=1, progress=False, postReset=False,
                        behavior=washing.BEHAVIOR if mode == 'toolkit' else None, sourceProof=mode == 'toolkit', methodsUnchanged=True,
                        begin=boundary, finish=copy.deepcopy(boundary))
            d[1]['records'].insert(1, wait);d[1]['waitsObserved'] = 1
            self.assertEqual([], washing.check_case(*d))
            for change in ('count', 'duration', 'identity', 'finish'):
                bad = copy.deepcopy(d)
                if change == 'count': bad[1]['waitsObserved'] = 0
                elif change == 'duration': bad[1]['records'][1]['duration'] = 100
                elif change == 'identity': bad[1]['records'][1]['id'] = 555
                else: bad[1]['records'][1]['finish']['complete'] = 1
                with self.subTest(mode=mode, change=change): self.assertTrue(washing.check_case(*bad))

    def test_native_reset_preserves_dirty_root_item_and_fresh_generation_only(self):
        for change in ('not-reset', 'pre-pickup', 'late-cancel', 'old-tail', 'same-generation', 'fresh-grouped',
                       'late-action', 'old-return', 'washed-anyway', 'water', 'soap', 'short-watch'):
            with self.subTest(change=change):
                d = evidence(True);row = d[1];reset = row['resetProof']
                if change == 'not-reset': row['reset'] = False
                elif change == 'pre-pickup': reset['rootObserved'] = False
                elif change == 'late-cancel': reset['progress'] = .8
                elif change == 'old-tail': row['originalTailStarted'] = True
                elif change == 'same-generation': reset['afterGeneration'] = reset['beforeGeneration']
                elif change == 'fresh-grouped': reset['freshIndependent'] = False
                elif change == 'late-action': row['lateSourceActions'] = 1
                elif change == 'old-return': row['records'][2]['progress'] = True
                elif change == 'washed-anyway': d[3]['garments'][0].update(blood=0, dirt=0)
                elif change == 'water': d[3]['sink']['amount'] -= 5
                elif change == 'soap': d[3]['soap']['uses'] -= 1
                else: row['lateObservedMs'] = 0
                self.sync(d)
                self.assertTrue(washing.check_case(*d))

    def test_queue_off_preserves_unowned_native_execution_and_cannot_claim_shared_ownership(self):
        d = evidence(mode='native')
        self.assertEqual([], washing.check_case(*d))
        for change in ('compat', 'claimed-proof', 'claimed-shared', 'foreign-native'):
            bad=copy.deepcopy(d);record=bad[1]['records'][1]
            if change=='compat': record.update(behavior=washing.BEHAVIOR,sourceProof=True)
            elif change=='claimed-proof': record['sourceProof']=True
            elif change=='claimed-shared': record['begin']['perform']=record['finish']['perform']=1
            else: record.update(behavior='native.ISWashClothing',sourceProof=True)
            with self.subTest(change=change): self.assertTrue(washing.check_case(*bad))
        d=evidence(mode='toolkit');d[1]['records'][1].update(behavior=None,sourceProof=False)
        self.assertTrue(washing.check_case(*d),'enabled primary family proof must stay strict')

    def test_resets_require_explicit_quiet_queue_and_reject_obsolete_cleanup(self):
        for d in (evidence(True), body_evidence('body-cancel'), mixed_evidence('mixed-reset-after-body'),
                  bandage_evidence('bandage-reset-after-body')):
            for field in ('lateSourceActions', 'p4Absent'):
                bad = copy.deepcopy(d)
                del bad[1][field]
                self.assertTrue(washing.check_case(*bad))
            for field, value in (('lateSourceActions', 1), ('lateSourceActions', False),
                                 ('ownedCleanupActions', 1), ('replayProof', {'verified': True})):
                bad = copy.deepcopy(d)
                bad[1][field] = value
                self.assertTrue(washing.check_case(*bad))
            for change in (dict(postReset=True), dict(revivedAfterReset=True), dict(ownedRestore=True)):
                bad = copy.deepcopy(d)
                bad[1]['records'][0].update(change)
                self.assertTrue(washing.check_case(*bad))

    def test_reset_preserves_bandage_location_and_exact_item_ids(self):
        d = bandage_evidence('bandage-reset-after-body', kind='mp')
        d[3]['bandage']['input'].update(rootCount=1, sourceCount=0)
        self.sync(d)
        self.assertTrue(washing.check_case(*d))
        d = evidence(True, kind='mp')
        d[2]['bagId'] = 1220000001
        d[2]['allIds'] = sorted([d[2]['bagId'] if v == 10 else v for v in d[2]['allIds']])
        d[3].update(bagId=d[2]['bagId'], allIds=d[2]['allIds'])
        self.sync(d)
        self.assertEqual([], washing.check_case(*d))
        d[1]['actualResources']['bagId'] += 1
        self.assertTrue(washing.check_case(*d))

    def test_malformed_envelopes_fail_without_verifier_crashes(self):
        for index, value in ((1, None), (2, None), (3, [])):
            d = list(evidence());d[index] = value
            self.assertTrue(washing.check_case(*d))
        for target, key, value in ((1, 'records', None), (3, 'garments', [None]), (1, 'actualResources', []),
                                   (2, 'garments', None), (2, 'sink', None), (1, 'menu', None)):
            d = evidence();d[target][key] = value
            with self.subTest(key=key): self.assertTrue(washing.check_case(*d))

    def logs(self, root, kind, mode):
        data = [evidence(kind=kind, mode=mode, case=case) for case in washing.CLOTHING_CASES]
        selection = dict(data[0][0], cases=list(washing.CLOTHING_CASES))
        context = dict(suite='washing', kind=kind, mode=mode, actor='client1')
        rows = [dict(event='setup', cases=washing.CLOTHING_CASES, expected=len(data), queueEnabled=mode == 'toolkit', nativeDurations=True)]
        raw = []
        for _, row, prep, receipt in data:
            rows.append(dict(row, event='case', id=prep['case']))
            raw += [('PREPARED', prep), ('VERIFIED', receipt)]
        rows.append(dict(event='complete', cases=washing.CLOTHING_CASES, expected=len(data), performed=len(data), failed=0, skipped=0))
        text = '\n'.join('[QUEUE_CHECK] ' + json.dumps(dict(row, **context)) for row in rows) + '\n[WASHING_TEST] COMPLETE\n'
        authority = '\n'.join('[WASHING_TEST] ' + key + ' ' + json.dumps(value) for key, value in raw)
        (root / 'client1-launch.log').write_text(text + ('\n' + authority if kind == 'sp' else ''))
        if kind == 'mp': (root / 'server-launch.log').write_text(authority)
        return selection

    def test_log_gate_requires_authority_exact_order_and_no_native_failure(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            for kind in ('sp', 'mp'):
                for mode in ('toolkit', 'native'):
                    selection = self.logs(root, kind, mode)
                    self.assertEqual([], washing.verify(root, selection, {})['issues'])
                    for change in ('failure', 'duplicate', 'missing', 'server-echo', 'actor-p4', 'authority-p4',
                                   'actor-binding', 'authority-binding'):
                        if change == 'server-echo' and kind == 'sp': continue
                        with self.subTest(kind=kind, mode=mode, change=change):
                            self.logs(root, kind, mode)
                            path = root / ('server-launch.log' if kind == 'mp' else 'client1-launch.log')
                            text = path.read_text()
                            if change == 'failure': text += '\n[QUEUE_TEST] FAIL late washing callback'
                            elif change == 'duplicate': text += '\n' + next(line for line in text.splitlines() if '] VERIFIED ' in line)
                            elif change == 'missing': text = '\n'.join(line for line in text.splitlines() if '] PREPARED ' not in line)
                            elif change == 'server-echo':
                                (root / 'client1-launch.log').write_text((root / 'client1-launch.log').read_text() + '\n' + text)
                                text = ''
                            else:
                                if change.startswith('actor-'):
                                    path = root / 'client1-launch.log'
                                key = 'p4Absent' if change.endswith('-p4') else 'waterRuleVerified'
                                marker = '[QUEUE_CHECK] ' if change.startswith('actor-') else '] PREPARED '
                                text = '\n'.join(line.replace(f'"{key}": true', f'"{key}": false') if marker in line else line
                                                 for line in path.read_text().splitlines())
                            path.write_text(text)
                            self.assertTrue(washing.verify(root, selection, {})['issues'])
        self.assertFalse(washing.complete({}, 'server', '[WASHING_TEST] COMPLETE'))
        self.assertFalse(washing.complete({}, 'client1', '[WASHING_TEST] COMPLETE\n[WASHING_TEST] COMPLETE'))

    @unittest.skipUnless(shutil.which('luajit'), 'LuaJIT is required for native fixture syntax')
    def test_native_fixture_sources_parse(self):
        for path in (ROOT / 'tests/native_queue/washing').rglob('*.lua'):
            result = subprocess.run([shutil.which('luajit'), '-', str(path)], input='assert(loadfile(arg[1]))', capture_output=True, text=True)
            self.assertEqual(0, result.returncode, result.stdout + result.stderr)

    @unittest.skipUnless(shutil.which('luajit'), 'LuaJIT is required for native fixture setup check')
    def test_finite_source_constructs_the_declared_native_entity_not_an_untyped_sink(self):
        script = r'''
package.loaded['TimedActions/ISWashClothing']={}
package.loaded.QueueHealthEvents=assert(loadfile(arg[2]))()
local F=assert(loadfile(arg[1]))()
local sink=assert(F.createSource,'fixture source helper missing')
local entity={name='Base.WaterDispenser'}
function getScriptManager()return {getGameEntityScript=function(_,name)assert(name==entity.name);return entity end}end
function getTimestampMs()return 1 end
Fluid={Water={}}
IsoFlagType={waterPiped='waterPiped'}
local objects={}
local sq={getX=function()return 1 end,getY=function()return 0 end,getZ=function()return 0 end,
 getBuilding=function()return nil end,getRoom=function()return nil end,isNoWater=function()return false end,canStand=function()return true end,isFree=function()return true end,
 getObjects=function()return {size=function()return #objects end,get=function(_,i)return objects[i+1]end}end,
 AddSpecialObject=function(_,obj)objects[#objects+1]=obj;obj.index=#objects-1 end}
local origin={getX=function()return 0 end,getY=function()return 0 end,getZ=function()return 0 end,isBlockedTo=function()return false end}
local player={getSquare=function()return origin end,getBuilding=function()return nil end,getUsername=function()return 'client1'end}
function getCell()return {getGridSquare=function(_,x,y,z)if x==1 and y==0 and z==0 then return sq end end}end
function getSprite(name)return {getName=function()return name end,getProperties=function()return {get=function()return nil end,has=function()return false end}end}end
IsoObject={new=function(_,square,sprite)
 local obj={index=-1,data={},square=square,sprite=sprite}
 function obj:getSquare()return self.square end
 function obj:getObjectIndex()return self.index end
 function obj:getSprite()return self.sprite end
 function obj:getModData()return self.data end
 function obj:setMovedThumpable(v)self.moved=v end
 function obj:isMovedThumpable()return self.moved end
 function obj:setUsesExternalWaterSource(v)self.external=v end
 function obj:getUsesExternalWaterSource()return self.external end
 function obj:getFluidContainer()return self.fluid end
 function obj:getFluidAmount()return self.fluid:getAmount()end
 function obj:getEntityScript()return self.entity end
 return obj
end}
GameEntityFactory={CreateIsoEntityFromCellLoading=function()end,CreateIsoObjectEntity=function(obj,script,first)
 assert(script==entity and first==true);obj.entity=script
 obj.fluid={amount=3,locked=true,getAmount=function(self)return self.amount end,getCapacity=function()return 15 end,
  isInputLocked=function(self)return self.locked end,setInputLocked=function(self,value)self.locked=value end,
  canAddFluid=function(self)return not self.locked end,
  Empty=function(self)self.amount=0 end,addFluid=function(self,kind,amount)assert(kind==Fluid.Water);if not self.locked then self.amount=amount end end,
  isPureFluid=function(self,kind)return self.amount>0 and kind==Fluid.Water end,canPlayerEmpty=function()return true end}
end}
local obj,spec=sink(player,'borrowed-batch')
assert(obj.entity==entity and obj:getFluidAmount()==15 and spec.capacity==15 and spec.entity==entity.name)
assert(obj.fluid:isInputLocked() and spec.inputLocked,'native input lock was not restored')
assert(F.resolveSink(spec)==obj and #objects==1)
local diagnostic=F.sinkDiagnostic(obj,spec)
assert(diagnostic.pureWater and diagnostic.fluidAmount==15 and diagnostic.objectAmount==15 and diagnostic.inputLocked and not diagnostic.canAddWater)
assert(diagnostic.hasWater=='not-exposed')
obj.fluid:setInputLocked(false)
local missing,reason=F.resolveSink(spec);assert(not missing and reason=='native-input-lock-changed')
obj.fluid:setInputLocked(true)
print('declared native finite entity setup passed')
'''
        result = subprocess.run([shutil.which('luajit'), '-', str(ROOT / 'tests/native_queue/washing/shared/QueueWashingFixture.lua'),
                                 str(ROOT / 'tests/native_queue/health/shared/QueueHealthEvents.lua')],
                                input=script, text=True, capture_output=True)
        self.assertEqual(0, result.returncode, result.stdout + result.stderr)
        self.assertIn('declared native finite entity setup passed', result.stdout)


if __name__ == '__main__':
    unittest.main()
