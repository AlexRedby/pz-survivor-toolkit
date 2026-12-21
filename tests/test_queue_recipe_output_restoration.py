"""Reject forged R08 accounting, owner substitution, option and native evidence."""
import copy
import json
from pathlib import Path
import sys
import tempfile
import unittest

ROOT=Path(__file__).resolve().parents[1]
sys.path.insert(0,str(ROOT/'tools'))
from queue_checks.adapters import recipe_output_restoration as adapter
from queue_checks.adapters import recipe_output_restoration_verifier as check
LEGACY_CASES=[case for case in adapter.CASES if not case.startswith('can-')]


def item(ident,kind,container='root',favorite=False,**extra):
    return dict(id=ident,type=kind,container=container,condition=10,favorite=favorite,weight=.1,**extra)


def evidence(case,kind='sp',editor=True):
    contract=check.spec(case)
    inputs=[item(10,contract['inputType'],'world' if contract.get('world') else 'floor'if contract.get('floor')else 'bag')]
    if contract['mixed']:inputs.append(item(11,contract['inputType']))
    baseline=[*inputs,item(12,'Base.Screwdriver','root' if case=='dismantle-tools-separate' else 'bag'),
              item(13,'Base.JarLid' if contract['jar'] else contract['outputType'],favorite=True),
              item(14,'Base.Nails',favorite=True),item(15,'Base.BookCarpentry1',pages=99,totalPages=100)]
    seed=dict(contract,case=case,bagId=1,inputIds=[v['id']for v in inputs],toolId=12,decoyId=13,
              unrelatedId=14,tailId=15,baseline=dict(case=case,bagId=1,worn=True,items=baseline))
    if contract.get('world'):
        seed['worldSource']=dict(x=11,y=20,z=0,objectIndex=1,containerIndex=0,sprite='carpentry_01_16',containerType='crate',ownerToken=case+':10')
        seed['baseline']['world']=dict(source=copy.deepcopy(seed['worldSource']),live=True,reachable=True,actor=dict(x=10,y=20,z=0),count=1)
        if contract['lostReach']:seed['escape']=dict(x=7,y=20,z=0)
    if contract.get('floor'):
        seed['actorOnlineID']=22
        seed['floorSource']=dict(x=10,y=20,z=0)
        seed['floorPose']=dict(seed['floorSource'],offX=0,offY=.34,offZ=0,rx=23,ry=17,rz=37,extended=True,ignoreRemove=False)
        for value in baseline:value.update(pose=False,count=1)
        baseline[0]['pose']=copy.deepcopy(seed['floorPose'])
        seed['floorDecoyId']=16
        baseline.append(item(16,contract['outputType'],'floor',True,count=1,pose=dict(seed['floorPose'],offX=.76,offY=.68,rx=0,ry=0,rz=149,extended=False,ignoreRemove=False)))
        seed['baseline']['floor']=dict(source=copy.deepcopy(seed['floorSource']),reachable=True,actor=dict(x=10,y=20,z=0))
        if contract['lostReach']:seed['escape']=dict(x=14,y=20,z=0)
    injected=item(20,'Base.JarLid' if contract['jar'] else contract['outputType'],favorite=True)
    if contract.get('floor'):injected.update(pose=False,count=1)
    destination=('root'if contract['lostReach']else 'floor')if contract.get('floor')else ('root' if contract['lostReach'] else 'world') if contract.get('world') else ('bag' if contract['option']and not contract['eat']and not contract['mixed'] else 'root')
    remaining_hunger = -.0882 if contract.get('eatSmart') else -.07
    output=[item(30+n,contract['outputType'],destination,**(dict(hunger=remaining_hunger)if contract['eat']else{}))for n in range(contract['outputCount'])]
    if contract['jar']:output.append(dict(item(30+contract['outputCount'],'Base.JarLid',destination),condition=4))
    if contract.get('floor'):
        for value in output:value['count']=1;value['pose']=False if contract['lostReach']else dict(seed['floorPose'],extended=False,ignoreRemove=True)
    remaining=copy.deepcopy(baseline[len(inputs):]);next(v for v in remaining if v['id']==15)['pages']=100
    result=dict(case=case,bagId=1,worn=True,items=remaining+[injected]+output,outputs=output,injected=injected,authority=True)
    if contract.get('world'):
        result['world']=copy.deepcopy(seed['baseline']['world']);result['world']['count']=contract['outputCount']-int(contract.get('cancelOne',False))
        if contract['lostReach']:result['world'].update(reachable=False,actor=seed['escape'],count=0)
    if contract.get('floor'):
        result['floor']=copy.deepcopy(seed['baseline']['floor'])
        if contract['lostReach']:result['floor'].update(reachable=False,actor=seed['escape'])
    if contract.get('cancelOne'):
        result['cancelledId']=output[1]['id'];output[1]['container']='root'
    after={k:copy.deepcopy(v)for k,v in result.items()if k!='authority'}
    row=dict(case=case,status='passed',failureReason=False,recipe=seed['recipe'],producer='ISInventoryPaneContextMenu.OnNewCraft',option=seed['option'],
             editor=editor,before=copy.deepcopy(seed['baseline']),inputIds=seed['inputIds'],bodyInputIds=seed['inputIds']+[12],
             bodyProgress=True,bodyDuration=100,tailProgress=True,nativeDurations=True,injectProgress=.25,injected=injected,
             actions=[dict(type='ISHandcraftAction',duration=100)],transfers={'pickup':dict(id=10,**{'from':'bag','to':'root'},progress=True,duration=50)},
             after=after,authority=copy.deepcopy(result))
    if contract.get('world'):
        row['transfers']['pickup']['from']='world'
        row.update(worldSource=copy.deepcopy(seed['worldSource']),worldAtDispatch=copy.deepcopy(seed['baseline']['world']),
                   worldAtIdle=copy.deepcopy(result['world']),worldAccessAtDispatch=dict(canAccess=True,safeHouseAllowed=True))
        if not contract['lostReach']:row['transfers']['return']=dict(id=30,**{'from':'root','to':'world'},progress=True,duration=50)
        if contract['lostReach']:row['walk']=dict(producer='ISWalkToTimedAction:new',target=seed['escape'],started=True,completed=True,duration=-1,final=seed['escape'])
    if contract.get('floor'):
        row['transfers']['pickup'].update(**{'from':'floor'},sourceCanonical=True)
        row.update(floorSource=copy.deepcopy(seed['floorSource']),floorAtDispatch=copy.deepcopy(seed['baseline']['floor']),floorAtIdle=copy.deepcopy(result['floor']),nativeCreatedIds=[v['id']for v in output],actorOnlineID=22,nativeCreatedSource='PZSurvivorToolkitRecipes/Created'if kind=='mp'else 'RecipeData',serverCreated=[],floorReturns=[])
        if kind=='mp':row['serverCreated']=[dict(module='PZSurvivorToolkitRecipes',command='Created',recipe=seed['recipe'],onlineID=22,watchID=1,floorWatch=2,consumed=[dict(id=10,fullType=seed['inputType'])],outputs=[dict(id=v['id'],fullType=v['type'])for v in output])]
        if contract['lostReach']:row['walk']=dict(producer='ISWalkToTimedAction:new',target=seed['escape'],started=True,completed=True,duration=-1,final=seed['escape'])
        else:
            for index,value in enumerate(output):
                duration=.25 if 'unpack'in case else 1.5
                row['floorReturns'].append(dict(id=value['id'],type='PZSurvivorToolkitReturnRecipeOutput',duration=duration,stockDuration=duration,allocated=True,started=True,rootBefore=True,worldAbsentBefore=True,events=[dict(boundary=boundary,phase=phase,**(dict(succeeded=True)if boundary=='finish'else{}))for phase in (('perform',)if kind=='mp'else ('complete','perform'))for boundary in ('begin','finish')]))
                row['transfers']['return'if index==0 else 'return'+str(index)]=dict(id=value['id'],**{'from':'root','to':'floor'},type='PZSurvivorToolkitReturnRecipeOutput',progress=True,duration=50,rootPresent=True,worldAbsent=True)
    if contract.get('cancelOne'):
        all_ids=[v['id']for v in output];target=all_ids[1]
        row['cancelled']=dict(producer='ActionQueue.cancel',id=target,unstarted=True,accepted=True,reason=False,removed=True,
                              sharedVisibleGroup=True,groupPreserved=True,activeSiblingId=all_ids[0],activeSiblingStarted=True,
                              followingSiblingId=all_ids[2],followingUnstarted=True,followingPreserved=True,
                              queueOrderBefore=all_ids,queueOrderAfter=[i for i in all_ids if i!=target],
                              nativeCreatedIds=all_ids,queuedBefore=all_ids,queuedAfter=[i for i in all_ids if i!=target])
        for ident in [i for i in all_ids if i!=target]:row['transfers']['return'+str(ident)]=dict(id=ident,**{'from':'root','to':'world'},progress=True,duration=50)
    row['openingOption']=seed['option'] if seed['kind']=='opening' else not seed['option']
    row['dismantleOption']=not row['openingOption']
    if contract['eat']:row.update(producer='ISInventoryPaneContextMenu.onEatItems',eatProgress=True,eatItemId=30,eatDuration=50,
                                 eatCallback='RecipeCodeOnCreate.openAndEat',eatRequestedPercentage=50,eatActionPercentage=50,eatActualPercentage=.5)
    if contract.get('eatSmart'):
        row.update(producer='ISInventoryPaneContextMenu.createMenu/EatSmartInt', bodyInputIds=[10],
                   eatRequestedPercentage=37, eatActionPercentage=37, eatActualPercentage=.37,
                   eatActorOnlineID=22, eatStarts=[dict(id=30, percentage=.37)], eatCommands=[], eatOutputTransfers=[])
        row['transfers']['pickup']['type'] = 'ISInventoryTransferAction'
        row['eatSmartMenu'] = dict(entrypoint='ISInventoryPaneContextMenu.createMenu', source='PZSurvivorToolkit/ItemRetentionUI.lua',
                                   callbackSource='ES_subMenuEat.lua', inputId=10, bagId=1, portions=[25,50,100],
                                   stockCallback='BulkFood.queueOne' if editor else 'ISInventoryPaneContextMenu.onEatItems',
                                   playerCalories=944.75, itemCalories=150, targetCalories=1000,
                                   fraction=(1000-944.75)/150, percentage=37, dispatch='ISContextMenu.onJoypadDown')
        if kind == 'mp':
            row['eatCommands'].append(dict(onlineID=22, id=30, percentage=.37))
        else:
            row['eatRecipeData'] = dict(inputId=10, outputId=30, outputType='Base.CannedSardinesOpen', percentage=37)
    return seed,injected,result,row


class RecipeOutputRestorationTests(unittest.TestCase):
    def test_native_counts_destinations_lid_condition_and_mixed_origins(self):
        for case in LEGACY_CASES:
            seed,injected,result,row=evidence(case)
            with self.subTest(case=case):
                self.assertEqual(check.seed_errors(seed),[])
                self.assertEqual(check.result_errors(seed,injected,result,True),[])
                self.assertEqual(check.evidence_errors(seed,injected,row,dict(options={})),[])

    def test_exact_decoy_and_input_ids_cannot_be_used_as_output_authority(self):
        for case in LEGACY_CASES:
            for mutation in ('retained-input','missing-output','duplicate-output','stolen-decoy','moved-decoy','wrong-option','changed-unrelated','wrong-quantity'):
                seed,injected,result,row=evidence(case)
                if mutation=='retained-input':result['items'].append(copy.deepcopy(seed['baseline']['items'][0]))
                elif mutation=='missing-output':result['items'].remove(result['outputs'][0]);result['outputs'].pop(0)
                elif mutation=='duplicate-output':result['items'].append(copy.deepcopy(result['outputs'][0]))
                elif mutation=='stolen-decoy':result['items'].remove(injected)
                elif mutation=='moved-decoy':result['injected']['container']='bag'
                elif mutation=='wrong-option':
                    for value in result['outputs']:value['container']='root' if value['container']=='bag' else 'bag'
                elif mutation=='changed-unrelated':result['items'][2]['condition']=0
                else:
                    extra=item(100,seed['outputType'],result['outputs'][0]['container']);result['items'].append(extra);result['outputs'].append(extra)
                with self.subTest(case=case,mutation=mutation):
                    self.assertTrue(check.result_errors(seed,injected,result,True))

    def test_paid_native_producer_and_correct_jar_lid_and_eat_are_required(self):
        for mutation in ('wrong-producer','no-progress','no-tail','instant','no-pickup','free-pickup','late-decoy','fake-input'):
            seed,injected,result,row=evidence('open-on')
            if mutation=='wrong-producer':row['producer']='test-created-output'
            elif mutation=='no-progress':row['bodyProgress']=False
            elif mutation=='no-tail':row['tailProgress']=False
            elif mutation=='instant':row['bodyDuration']=1
            elif mutation=='no-pickup':row['transfers']={}
            elif mutation=='free-pickup':row['transfers']['pickup']['duration']=0
            elif mutation=='late-decoy':row['injectProgress']=1
            else:row['bodyInputIds']=[]
            self.assertTrue(check.evidence_errors(seed,injected,row,dict(options={})))
        seed,injected,result,row=evidence('jar-on');result['outputs'][-1]['condition']=9
        self.assertTrue(check.result_errors(seed,injected,result,True))
        seed,injected,result,row=evidence('open-eat');row['eatItemId']=13
        self.assertTrue(check.evidence_errors(seed,injected,row,dict(options={})))
        row['eatItemId']=30;row['eatActualPercentage']=0
        self.assertTrue(check.evidence_errors(seed,injected,row,dict(options={})))
        row['eatActualPercentage']=.5;row['eatActionPercentage']=.5
        self.assertTrue(check.evidence_errors(seed,injected,row,dict(options={})))
        result['outputs'][0]['hunger']=-.14
        self.assertTrue(check.result_errors(seed,injected,result,True))

    def test_eatsmart_menu_and_exact_native_consumption(self):
        def duplicate_starts(row): row['eatStarts'].append(copy.deepcopy(row['eatStarts'][0]))
        def extra_transfer(row): row['transfers']['fakeReturn'] = dict(id=30,to='bag')
        def edit_menu(field,value): return lambda row: row['eatSmartMenu'].update({field:value})

        for kind in ('sp','mp'):
            for editor in (True,False):
                selection = dict(kind=kind, options=dict(queue_editor_enabled=editor))
                seed,injected,result,row = evidence('open-eatsmart',kind,editor)
                with self.subTest(kind=kind,editor=editor):
                    self.assertEqual(check.seed_errors(seed),[])
                    self.assertEqual(check.result_errors(seed,injected,result,True),[])
                    self.assertEqual(check.evidence_errors(seed,injected,row,selection),[])
                mutations = {
                    'direct dispatch': edit_menu('dispatch','call fixture callback'),
                    'wrong menu': edit_menu('source','OtherItemRetentionUI.lua'),
                    'wrong callback': edit_menu('callbackSource','WrongES_subMenuEat.lua'),
                    'duplicate stock portion': edit_menu('portions',[25,50,50,100]),
                    'wrong can': edit_menu('inputId',13),
                    'wrong original bag': edit_menu('bagId',20),
                    'changed calories': edit_menu('itemCalories',200),
                    'unrounded action': lambda row: row.update(eatActualPercentage=(1000-944.75)/150),
                    'wrong opened ID': lambda row: row.update(eatItemId=13),
                    'unexpected native input': lambda row: row['bodyInputIds'].append(12),
                    'second eat': duplicate_starts,
                    'synthetic return': extra_transfer,
                    'started output transfer': lambda row: row['eatOutputTransfers'].append(30),
                    'false stock owner': edit_menu('stockCallback', 'ISInventoryPaneContextMenu.onEatItems' if editor else 'BulkFood.queueOne'),
                }
                if kind == 'mp':
                    mutations['duplicate authority command'] = lambda row: row['eatCommands'].append(copy.deepcopy(row['eatCommands'][0]))
                    mutations['wrong authority actor'] = lambda row: row['eatCommands'][0].update(onlineID=99)
                else:
                    mutations['wrong recipe output'] = lambda row: row['eatRecipeData'].update(outputId=13)
                    mutations['missing recipe data'] = lambda row: row.pop('eatRecipeData')
                for name, mutate in mutations.items():
                    invalid = copy.deepcopy(row)
                    mutate(invalid)
                    with self.subTest(kind=kind,editor=editor,mutation=name):
                        self.assertTrue(check.evidence_errors(seed,injected,invalid,selection))
                after_two_bites = copy.deepcopy(result)
                after_two_bites['outputs'][0]['hunger'] = -.14 * (1 - 2 * .37)
                self.assertTrue(check.result_errors(seed,injected,after_two_bites,True))

    def test_swapped_or_coupled_output_settings_cannot_pass(self):
        for case in LEGACY_CASES:
            for mutation in ('swapped','coupled'):
                seed,injected,result,row=evidence(case)
                if mutation=='swapped':row['openingOption'],row['dismantleOption']=row['dismantleOption'],row['openingOption']
                else:row['dismantleOption']=row['openingOption']
                with self.subTest(case=case,mutation=mutation):
                    self.assertTrue(check.evidence_errors(seed,injected,row,dict(options={})))

    def test_shared_native_verifier_requires_owner_and_authority_agreement(self):
        for kind in ('sp','mp'):
            selection=dict(kind=kind,options={},cases=['jar-on'])
            seed,injected,result,row=evidence('jar-on')
            authority=''.join(check.PREFIX+event+' '+json.dumps(value)+'\n'for event,value in [
                ('PREPARED',seed),('INJECTED',dict(case='jar-on',item=injected)),('AUTHORITY',result)])
            owner=check.PREFIX+'EVIDENCE '+json.dumps(row)+'\n'+check.PREFIX+'COMPLETE '+json.dumps(dict(cases=selection['cases']))+'\n'
            with tempfile.TemporaryDirectory()as temporary:
                root=Path(temporary)
                (root/'client1-launch.log').write_text(owner+(authority if kind=='sp'else''))
                if kind=='mp':(root/'server-launch.log').write_text(authority)
                self.assertEqual(check.verify(root,selection,{})['issues'],[])
                row['after']['outputs'][0]['id']=999
                owner=check.PREFIX+'EVIDENCE '+json.dumps(row)+'\n'+check.PREFIX+'COMPLETE '+json.dumps(dict(cases=selection['cases']))+'\n'
                (root/'client1-launch.log').write_text(owner+(authority if kind=='sp'else''))
                self.assertTrue(check.verify(root,selection,{})['issues'])

    def test_failed_isolated_case_does_not_hide_later_native_case(self):
        selection=dict(kind='sp',options={},cases=['open-on','open-off'])
        authority=[];evidence_rows=[]
        for case in selection['cases']:
            seed,injected,result,row=evidence(case)
            if case=='open-on':
                result['outputs'][0]['container']='root'
                row.update(status='failed',failureReason='stable-idle-physical-outcome',authority=copy.deepcopy(result),
                           after={k:copy.deepcopy(v)for k,v in result.items()if k!='authority'})
            authority += [(event,value)for event,value in [('PREPARED',seed),('INJECTED',dict(case=case,item=injected)),('AUTHORITY',result)]]
            evidence_rows.append(('EVIDENCE',row))
        values=authority+evidence_rows+[('COMPLETE',dict(cases=selection['cases']))]
        with tempfile.TemporaryDirectory()as temporary:
            root=Path(temporary)
            (root/'client1-launch.log').write_text(''.join(check.PREFIX+event+' '+json.dumps(value)+'\n'for event,value in values))
            verdict=check.verify(root,selection,{})
            self.assertTrue(verdict['issues'])
            self.assertEqual([row['status']for row in verdict['outcomes']],['failed','passed'])
            self.assertEqual(verdict['evidence']['case_outcomes'],verdict['outcomes'])

    def test_failed_case_cleanup_requires_exact_costs_and_conserved_decoys(self):
        from lupa import LuaRuntime
        source=(ROOT/'tests/native_queue/recipe-output-restoration/shared/QueueRecipeOutputRestoration.lua').read_text()
        for mutation in ('settled-wrong-destination','unspent-input','changed-decoy','foreign-output','missing-output'):
            seed,injected,result,row=evidence('open-on')
            result['outputs'][0]['container']='root'
            if mutation=='unspent-input':result['items'].append(copy.deepcopy(seed['baseline']['items'][0]))
            elif mutation=='changed-decoy':result['items'][1]['condition']=0
            elif mutation=='foreign-output':result['items'].append(item(100,'Base.UnknownFixtureItem'))
            elif mutation=='missing-output':result['items'].remove(result['outputs'][0])
            lua=LuaRuntime()
            lua.globals()['WorldFixtureModule']=lua.execute((ROOT/'tests/native_queue/recipe-output-restoration/shared/QueueRecipeOutputWorld.lua').read_text())
            lua.globals()['CanFixtureModule']=lua.execute((ROOT/'tests/native_queue/recipe-output-restoration/shared/QueueRecipeOutputCans.lua').read_text())
            lua.globals()['FloorFixtureModule']=lua.execute((ROOT/'tests/native_queue/recipe-output-restoration/shared/QueueRecipeOutputFloor.lua').read_text())
            lua.execute("require=function(name)if name=='QueueRecipeOutputWorld'then return WorldFixtureModule elseif name=='QueueRecipeOutputFloor'then return FloorFixtureModule elseif name=='QueueRecipeOutputCans'then return CanFixtureModule end;return{}end;isClient=function()return false end")
            fixture=lua.execute(source)
            def convert(value):
                if isinstance(value,dict):return lua.table_from({k:convert(v)for k,v in value.items()})
                if isinstance(value,list):return lua.table_from([convert(v)for v in value])
                return value
            state=convert(dict(ids=seed,injected=injected,before={v['id']:v for v in seed['baseline']['items']}))
            snapshot=convert({k:v for k,v in result.items()if k not in ('outputs','injected','authority')})
            apply=lua.eval('function(f,s,value) f.snapshot=function()return value end;return f.recordFailure(s)end')
            actual=apply(fixture,state,snapshot)
            with self.subTest(mutation=mutation):
                self.assertEqual(actual is not None,mutation=='settled-wrong-destination')
                self.assertEqual(state['disposable'] is True,mutation=='settled-wrong-destination')
                self.assertIsNone(state['verified'])

    def test_fixed_world_source_and_native_reach_loss_cannot_be_substituted(self):
        for case in ('world-open-reachable','world-open-lost-reach'):
            for mutation in ('wrong-owner','wrong-index','source-contents','fake-reach','wrong-actor','wrong-pickup','return','access','safehouse','walk'):
                seed,injected,result,row=evidence(case)
                if mutation=='wrong-owner':seed['worldSource']['ownerToken']='foreign'
                elif mutation=='wrong-index':result['world']['source']['objectIndex']=99
                elif mutation=='source-contents':result['world']['count']+=1
                elif mutation=='fake-reach':result['world']['reachable']=not result['world']['reachable']
                elif mutation=='wrong-actor':result['world']['actor']=dict(x=10,y=20,z=1)
                elif mutation=='wrong-pickup':row['transfers']['pickup']['from']='bag'
                elif mutation=='return':
                    if case=='world-open-reachable':row['transfers'].pop('return')
                    else:row['transfers']['return']=dict(id=30,**{'from':'root','to':'world'},progress=True,duration=50)
                elif mutation=='access':row['worldAccessAtDispatch']['canAccess']=False
                elif mutation=='safehouse':row['worldAccessAtDispatch']['safeHouseAllowed']=False
                elif case=='world-open-lost-reach':row['walk']['started']=False
                else:row['walk']=dict(started=True)
                failures=check.seed_errors(seed)+check.result_errors(seed,injected,result,True)+check.evidence_errors(seed,injected,row,dict(options={}))
                with self.subTest(case=case,mutation=mutation):self.assertTrue(failures)

    def test_exact_floor_pose_paid_placement_and_lost_reach_are_independent(self):
        for case in ('floor-open-reachable','floor-unpack-reachable','floor-open-lost-reach'):
            for mutation in ('pose-offset','pose-rotation','pose-flags','ground-decoy','input-survived','native-ids','paid-return','source','walk','malformed-pose'):
                seed,injected,result,row=evidence(case)
                if mutation=='pose-offset':result['outputs'][0]['pose']=dict(seed['floorPose'],offX=.9)
                elif mutation=='pose-rotation':result['outputs'][0]['pose']=dict(seed['floorPose'],rz=0)
                elif mutation=='pose-flags':result['outputs'][0]['pose']=dict(seed['floorPose'],extended=True,ignoreRemove=True)
                elif mutation=='ground-decoy':next(v for v in result['items']if v['id']==16)['pose']['offX']=.1
                elif mutation=='input-survived':result['items'].append(copy.deepcopy(seed['baseline']['items'][0]))
                elif mutation=='native-ids':row['nativeCreatedIds']=[16]
                elif mutation=='paid-return':
                    if case!='floor-open-lost-reach':row['floorReturns'][0]['events']=[]
                    else:row['transfers']['return']=dict(id=30,**{'from':'root','to':'floor'},progress=True,duration=50)
                elif mutation=='source':row['floorAtDispatch']['source']['z']=1
                elif mutation=='malformed-pose':result['outputs'][0]['pose']=0 if seed['lostReach']else dict(seed['floorPose'],extended=0,ignoreRemove=1)
                elif mutation=='walk':
                    if case!='floor-open-lost-reach':row['walk']=dict(started=True)
                    else:row['walk']['completed']=False
                with self.subTest(case=case,mutation=mutation):
                    self.assertTrue(check.result_errors(seed,injected,result,True)+check.evidence_errors(seed,injected,row,dict(options={})))

    def test_native_floor_short_callbacks_and_host_created_receipts_are_required(self):
        for kind in ('sp','mp'):
            for mutation in ('valid','no-callback','duplicate-callback','failed-callback','zero-duration','changed-duration','missing-sibling','no-native','wrong-root','wrong-native-source','missing-created','wrong-consumed','wrong-created','wrong-actor'):
                seed,injected,result,row=evidence('floor-unpack-reachable',kind)
                if mutation=='no-callback':row['floorReturns'][0]['events']=[]
                elif mutation=='duplicate-callback':row['floorReturns'][0]['events'].append(copy.deepcopy(row['floorReturns'][0]['events'][-1]))
                elif mutation=='failed-callback':row['floorReturns'][0]['events'][-1]['succeeded']=False
                elif mutation=='zero-duration':row['floorReturns'][0]['duration']=0
                elif mutation=='changed-duration':row['floorReturns'][0]['stockDuration']=100
                elif mutation=='missing-sibling':row['floorReturns'].pop()
                elif mutation=='no-native':row['floorReturns'][0]['allocated']=False
                elif mutation=='wrong-root':row['floorReturns'][0]['rootBefore']=False
                elif mutation=='wrong-native-source':row['nativeCreatedSource']='fixture-output-scan'
                elif mutation in ('missing-created','wrong-consumed','wrong-created','wrong-actor'):
                    if kind=='sp':row['nativeCreatedIds']=[]
                    elif mutation=='missing-created':row['serverCreated']=[]
                    elif mutation=='wrong-consumed':row['serverCreated'][0]['consumed'][0]['id']=13
                    elif mutation=='wrong-created':row['serverCreated'][0]['outputs'][0]['id']=16
                    else:row['serverCreated'][0]['onlineID']=99
                with self.subTest(kind=kind,mutation=mutation):
                    errors=check.seed_errors(seed)+check.result_errors(seed,injected,result,True)+check.evidence_errors(seed,injected,row,dict(kind=kind,options={}))
                    self.assertEqual(errors==[],mutation=='valid')

    def test_floor_authority_accepts_only_conserved_exact_output_pose(self):
        from lupa import LuaRuntime
        for case in ('floor-open-reachable','floor-unpack-reachable','floor-open-lost-reach'):
            for mutation in ('valid','wrong-flags','missing-sibling','ground-decoy','wrong-destination'):
                seed,injected,result,row=evidence(case)
                if mutation=='wrong-flags':result['outputs'][0]['pose']=dict(seed['floorPose'])
                elif mutation=='missing-sibling':result['items'].remove(result['outputs'][-1])
                elif mutation=='ground-decoy':next(v for v in result['items']if v['id']==16)['pose']['rz']=0
                elif mutation=='wrong-destination':result['outputs'][0]['container']='floor'if seed['lostReach']else 'root'
                lua=LuaRuntime()
                lua.globals()['WorldFixtureModule']=lua.execute((ROOT/'tests/native_queue/recipe-output-restoration/shared/QueueRecipeOutputWorld.lua').read_text())
                lua.globals()['CanFixtureModule']=lua.execute((ROOT/'tests/native_queue/recipe-output-restoration/shared/QueueRecipeOutputCans.lua').read_text())
                lua.globals()['FloorFixtureModule']=lua.execute((ROOT/'tests/native_queue/recipe-output-restoration/shared/QueueRecipeOutputFloor.lua').read_text())
                lua.execute("require=function(name)if name=='QueueRecipeOutputWorld'then return WorldFixtureModule elseif name=='QueueRecipeOutputFloor'then return FloorFixtureModule elseif name=='QueueRecipeOutputCans'then return CanFixtureModule end;return{}end;isClient=function()return false end")
                fixture=lua.execute((ROOT/'tests/native_queue/recipe-output-restoration/shared/QueueRecipeOutputRestoration.lua').read_text())
                def convert(value):
                    if isinstance(value,dict):return lua.table_from({k:convert(v)for k,v in value.items()})
                    if isinstance(value,list):return lua.table_from([convert(v)for v in value])
                    return value
                state=convert(dict(ids=seed,injected=injected,before={v['id']:v for v in seed['baseline']['items']}))
                snapshot=convert({k:v for k,v in result.items()if k not in ('outputs','injected','authority')})
                apply=lua.eval('function(f,s,value)f.snapshot=function()return value end;return f.verify(s)end')
                with self.subTest(case=case,mutation=mutation):
                    self.assertEqual(apply(fixture,state,snapshot)is not None,mutation=='valid')

    def test_one_pending_world_return_cancellation_preserves_exact_siblings(self):
        for mutation in ('producer','started','denied','whole-group','foreign-id','lost-sibling','fake-created','moved-target','no-sibling-progress','following-lost'):
            seed,injected,result,row=evidence('world-unpack-cancel-one')
            if mutation=='producer':row['cancelled']['producer']='direct queue removal'
            elif mutation=='started':row['cancelled']['unstarted']=False
            elif mutation=='denied':row['cancelled']['accepted']=False
            elif mutation=='whole-group':row['cancelled']['groupPreserved']=False
            elif mutation=='foreign-id':row['cancelled']['id']=13
            elif mutation=='lost-sibling':row['cancelled']['queuedAfter']=row['cancelled']['queuedAfter'][1:]
            elif mutation=='fake-created':row['cancelled']['nativeCreatedIds']=[999]
            elif mutation=='moved-target':result['outputs'][1]['container']='world'
            elif mutation=='following-lost':row['cancelled']['followingPreserved']=False
            else:
                row['transfers'].pop('return32')
            errors=check.result_errors(seed,injected,result,True)+check.evidence_errors(seed,injected,row,dict(options={}))
            with self.subTest(mutation=mutation):self.assertTrue(errors)
        selection=dict(cases=['world-unpack-cancel-one'],kind='mp',mode='toolkit',clients=1,languages=['EN'],mods=adapter.MODS,options=dict(mp_host=True))
        with self.assertRaises(ValueError):adapter.validate(selection)
        selection.update(kind='sp',options=dict(queue_editor_enabled=False))
        with self.assertRaises(ValueError):adapter.validate(selection)

    def test_selection_retains_order_pack_and_real_menu_host_gate(self):
        selection=dict(cases=[c for c in adapter.CASES if c not in ('world-unpack-cancel-one','can-mystery-knife')],kind='mp',mode='toolkit',clients=1,languages=['EN'],mods=list(adapter.MODS),options=dict(mp_host=True))
        adapter.validate(selection)
        for changes in [dict(cases=list(reversed(adapter.CASES))),dict(mods=adapter.MODS+['P4TidyUpMeister']),dict(options={}),dict(options=dict(mp_host=True,queue_editor_enabled=0))]:
            invalid=dict(selection,**changes)
            with self.assertRaises(ValueError):adapter.validate(invalid)


if __name__=='__main__':unittest.main()
