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


def item(ident,kind,container='root',favorite=False,**extra):
    return dict(id=ident,type=kind,container=container,condition=10,favorite=favorite,weight=.1,**extra)


def evidence(case):
    contract=check.spec(case)
    inputs=[item(10,contract['inputType'],'world' if contract.get('world') else 'bag')]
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
    injected=item(20,'Base.JarLid' if contract['jar'] else contract['outputType'],favorite=True)
    destination=('root' if contract['lostReach'] else 'world') if contract.get('world') else ('bag' if contract['option']and not contract['eat']and not contract['mixed'] else 'root')
    output=[item(30+n,contract['outputType'],destination,**(dict(hunger=-.07)if contract['eat']else{}))for n in range(contract['outputCount'])]
    if contract['jar']:output.append(dict(item(30+contract['outputCount'],'Base.JarLid',destination),condition=4))
    remaining=copy.deepcopy(baseline[len(inputs):]);remaining[-1]['pages']=100
    result=dict(case=case,bagId=1,worn=True,items=remaining+[injected]+output,outputs=output,injected=injected,authority=True)
    if contract.get('world'):
        result['world']=copy.deepcopy(seed['baseline']['world']);result['world']['count']=contract['outputCount']-int(contract.get('cancelOne',False))
        if contract['lostReach']:result['world'].update(reachable=False,actor=seed['escape'],count=0)
    if contract.get('cancelOne'):
        result['cancelledId']=output[1]['id'];output[1]['container']='root'
    after={k:copy.deepcopy(v)for k,v in result.items()if k!='authority'}
    row=dict(case=case,status='passed',failureReason=False,recipe=seed['recipe'],producer='ISInventoryPaneContextMenu.OnNewCraft',option=seed['option'],
             editor=True,before=copy.deepcopy(seed['baseline']),inputIds=seed['inputIds'],bodyInputIds=seed['inputIds']+[12],
             bodyProgress=True,bodyDuration=100,tailProgress=True,nativeDurations=True,injectProgress=.25,injected=injected,
             actions=[dict(type='ISHandcraftAction',duration=100)],transfers={'pickup':dict(id=10,**{'from':'bag','to':'root'},progress=True,duration=50)},
             after=after,authority=copy.deepcopy(result))
    if contract.get('world'):
        row['transfers']['pickup']['from']='world'
        row.update(worldSource=copy.deepcopy(seed['worldSource']),worldAtDispatch=copy.deepcopy(seed['baseline']['world']),
                   worldAtIdle=copy.deepcopy(result['world']),worldAccessAtDispatch=dict(canAccess=True,safeHouseAllowed=True))
        if not contract['lostReach']:row['transfers']['return']=dict(id=30,**{'from':'root','to':'world'},progress=True,duration=50)
        if contract['lostReach']:row['walk']=dict(producer='ISWalkToTimedAction:new',target=seed['escape'],started=True,completed=True,duration=-1,final=seed['escape'])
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
    return seed,injected,result,row


class RecipeOutputRestorationTests(unittest.TestCase):
    def test_native_counts_destinations_lid_condition_and_mixed_origins(self):
        for case in adapter.CASES:
            seed,injected,result,row=evidence(case)
            with self.subTest(case=case):
                self.assertEqual(check.seed_errors(seed),[])
                self.assertEqual(check.result_errors(seed,injected,result,True),[])
                self.assertEqual(check.evidence_errors(seed,injected,row,dict(options={})),[])

    def test_exact_decoy_and_input_ids_cannot_be_used_as_output_authority(self):
        for case in adapter.CASES:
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

    def test_swapped_or_coupled_output_settings_cannot_pass(self):
        for case in adapter.CASES:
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
            lua.execute("require=function(name)if name=='QueueRecipeOutputWorld'then return WorldFixtureModule end;return{}end;isClient=function()return false end")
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
        selection=dict(cases=[c for c in adapter.CASES if c!='world-unpack-cancel-one'],kind='mp',mode='toolkit',clients=1,languages=['EN'],mods=list(adapter.MODS),options=dict(mp_host=True))
        adapter.validate(selection)
        for changes in [dict(cases=list(reversed(adapter.CASES))),dict(mods=adapter.MODS+['P4TidyUpMeister']),dict(options={}),dict(options=dict(mp_host=True,queue_editor_enabled=0))]:
            invalid=dict(selection,**changes)
            with self.assertRaises(ValueError):adapter.validate(invalid)


if __name__=='__main__':unittest.main()
