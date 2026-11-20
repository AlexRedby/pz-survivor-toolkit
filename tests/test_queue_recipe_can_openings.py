"""Shipped water, random unlabeled/dented and knife native receipt regressions."""
import copy
import json
from pathlib import Path
import sys
import tempfile
import unittest
ROOT=Path(__file__).resolve().parents[1]
sys.path.insert(0,str(ROOT/'tools'))
from queue_checks.adapters import recipe_can_openings_verifier as cans
from queue_checks.adapters import recipe_output_restoration_verifier as main
from queue_checks.adapters import recipe_output_restoration as adapter


def food(kind='labeled'):
    return dict(scriptHunger=-.24,hunger=-.24,baseHunger=-.24,cooked=False,noLabel=kind!='labeled',ageBand='fresh',fresh=True,rotten=False,
                offAge=2,offAgeMax=4,poisonPower=0,poisonDetection=-1,calories=100,carbohydrates=10,lipids=1,proteins=5,
                staticModel='MysteryCan_Open'if kind=='mystery'else 'DentedCan_Open'if kind=='dented'else 'TinnedBeans_Open',
                worldModel='TinCanEmpty'if kind=='mystery'else 'DentedCan_Open'if kind=='dented'else 'TinnedBeans_Open',
                texture='Item_CannedUnlabeled_Gross'if kind=='dented'else 'Item_CannedUnlabeled_Open'if kind=='mystery'else 'Item_BeansOpen')

def item(ident,kind,container='root',favorite=False):
    row=dict(id=ident,type=kind,container=container,favorite=favorite,condition=10,conditionMax=10,weight=.5,count=1)
    if kind in cans.RANDOM_TYPES:row['food']=food()
    if kind=='Base.WaterRationCanEmpty':row['fluid']=dict(amount=0,water=0,capacity=.3,primary=False,pureWater=False,tainted=False,poisonous=False)
    return row

def evidence(case,kind='sp'):
    contract=cans.spec(case)
    source=item(10,contract['inputType'],'bag');tool=item(12,contract['toolType'],'bag')
    decoys=[item(20+n,typ,favorite=True)for n,typ in enumerate(contract['outputTypes'])]
    unrelated=item(13,'Base.Nails',favorite=True);tail=dict(item(14,'Base.BookCarpentry1'),pages=99,totalPages=100)
    before=[source,tool,unrelated,tail,*decoys]
    ids=dict(contract,case=case,actorOnlineID=0,bagId=1,inputIds=[10],toolId=12,decoyId=decoys[-1]['id'],decoyIds=[v['id']for v in decoys],unrelatedId=13,tailId=14,
             baseline=dict(case=case,bagId=1,worn=True,items=before))
    if contract['canKnife']:
        ids['canSurface']=dict(x=11,y=20,z=0,objectIndex=1,sprite='furniture_tables_low_01_0',ownerToken=case+':10')
        ids['baseline']['surface']=dict(source=copy.deepcopy(ids['canSurface']),generic=True,usable=True)
    injected=item(100,ids['outputType'],favorite=True)
    output=item(200,ids['outputTypes'][0],'bag'if ids['option']else 'root')
    if ids['canKind']=='water':output['fluid'].update(amount=.3,water=.3,primary='Water',pureWater=True)
    else:output['food']=food(ids['canKind']);output['food'].pop('texture')
    after=copy.deepcopy(before[1:])+[injected,output];next(v for v in after if v['id']==14)['pages']=100
    result=dict(case=case,bagId=1,worn=True,items=after,outputs=[output],injected=injected,authority=True)
    if contract['canKnife']:result['surface']=copy.deepcopy(ids['baseline']['surface'])
    native=dict(source='PZSurvivorToolkitRecipes/Created'if kind=='mp'else 'RecipeOutputReceipts.onCreated',recipe=ids['recipe'],
                consumed=[dict(id=10,fullType=ids['inputType'])],outputs=[dict(id=200,fullType=output['type'])])
    if kind=='mp':native.update(onlineID=0,watchID=1)
    else:native.update(bodySame=True,actorOnlineID=0)
    row=dict(case=case,status='passed',failureReason=False,recipe=ids['recipe'],producer='ISInventoryPaneContextMenu.OnNewCraft',declaredCallback=ids['nativeCallback'],
             actorOnlineID=0,option=ids['option'],openingOption=ids['option'],dismantleOption=not ids['option'],editor=True,before=copy.deepcopy(ids['baseline']),inputIds=[10],bodyInputIds=[10,12],
             bodyProgress=True,bodyDuration=400,tailProgress=True,nativeDurations=True,injectProgress=.25,injected=injected,
             actions=[dict(type='ISHandcraftAction',duration=400)],outputPresentation=[dict(id=200,texture=food(ids['canKind'])['texture'])],
             transfers=dict(pickup=dict(id=10,**{'from':'bag','to':'root'},duration=50,progress=True),returned=dict(id=200,**{'from':'root','to':'bag'},duration=50,progress=True)),
             canReceipts=[native],nativeCreatedSource=native['source'],nativeCreatedIds=[200],recipeDataCreatedIds=[200]if kind=='sp'and ids['canKind']=='labeled'else [],
             after={k:copy.deepcopy(v)for k,v in result.items()if k!='authority'},authority=copy.deepcopy(result))
    row['decoyPresentationBefore']=[dict(id=i,texture='Item_Decoy_'+str(i))for i in ids['decoyIds']]
    row['decoyPresentationAfter']=copy.deepcopy(row['decoyPresentationBefore'])
    row['injectedPresentationBefore']=[dict(id=100,texture='Item_Decoy_Concurrent')]
    row['injectedPresentationAfter']=copy.deepcopy(row['injectedPresentationBefore'])
    texture=row['outputPresentation'][0]['texture']
    def observed(boundary,at,where):
        return dict(id=200,boundary=boundary,at=at,rootPresent=where=='root',present=True,location=where,fullType=output['type'],texture=texture,noLabelType='boolean',noLabelValue=ids['canKind']in ('mystery','dented'))
    row['presentationTrace']=dict(commands=[],roots=[observed('first-observed-root',2,'root')],after=[observed('after-native-queue-idle',3,'bag'if ids['option']else 'root')])
    if kind=='mp'and ids['canKind']in ('mystery','dented'):
        command=observed('native-recipe-command-observer',1,'root');command.update(module='recipe',command='OpenDentedCan'if ids['canKind']=='dented'else 'OpenMysteryCan')
        row['presentationTrace']['commands']=[command]
    if not ids['option']:
        row['canReceipts']=[];row['nativeCreatedSource']='recipe/OpenMysteryCan';row['transfers'].pop('returned')
        row['outputPresentation'][0]['texture']='Item_BeansOpen';row['presentationTrace']['after'][0]['texture']='Item_BeansOpen'
    if contract['canKnife']:row.update(surfaceAtDispatch=copy.deepcopy(ids['baseline']['surface']),surfaceAtIdle=copy.deepcopy(result['surface']),bodySurfaceSame=True)
    return ids,injected,result,row


class CanOpeningTests(unittest.TestCase):
    def test_all_distinct_callbacks_and_actual_mystery_knife_declaration(self):
        for case in cans.CASES:
            for kind in (('mp',)if case=='can-mystery-off'else ('sp','mp')):
                ids,injected,result,row=evidence(case,kind)
                with self.subTest(case=case,kind=kind):
                    self.assertEqual(main.spec(case),cans.spec(case))
                    self.assertEqual(main.seed_errors(ids),[])
                    self.assertEqual(main.result_errors(ids,injected,result,True),[])
                    self.assertEqual(main.evidence_errors(ids,injected,row,dict(kind=kind,options={})),[])
        self.assertEqual(cans.spec('can-mystery-knife')['nativeCallback'],'RecipeCodeOnCreate.openMysteryCan')

    def test_exact_water_contents_random_food_state_and_kept_tool_effects(self):
        for case in (v for v in cans.CASES if v!='can-mystery-off'):
            for mutation in ('input-survived','stolen-decoy','foreign-result','duplicate-result','wrong-source','tool-replaced','tool-improved','bad-contents'):
                ids,injected,result,row=evidence(case)
                if mutation=='input-survived':result['items'].append(copy.deepcopy(ids['baseline']['items'][0]))
                elif mutation=='stolen-decoy':result['items'][3]['container']='bag'
                elif mutation=='foreign-result':result['outputs'][0]['type']='Base.Nails'
                elif mutation=='duplicate-result':result['items'].append(copy.deepcopy(result['outputs'][0]))
                elif mutation=='wrong-source':result['outputs'][0]['container']='root'
                elif mutation=='tool-replaced':result['items'][0]['id']=999
                elif mutation=='tool-improved':result['items'][0]['condition']=11
                elif ids['canKind']=='water':result['outputs'][0]['fluid']['water']=0
                elif ids['canKind']=='labeled':result['outputs'][0]['food']['noLabel']=True
                else:result['outputs'][0]['food']['noLabel']=False
                with self.subTest(case=case,mutation=mutation):self.assertTrue(cans.result_errors(ids,injected,result,True))
        ids,injected,result,row=evidence('can-dented-knife')
        result['items'][0]['condition']=9
        result['outputs'][0]['food'].update(ageBand='rotten',fresh=False,rotten=True,poisonPower=9,poisonDetection=4,staticModel='DentedCan_Open_Gross',worldModel='DentedCan_Open_Gross')
        self.assertEqual(cans.result_errors(ids,injected,result,True),[])
        for detection in (-2,5):
            result['outputs'][0]['food']['poisonDetection']=detection
            self.assertTrue(cans.result_errors(ids,injected,result,True))

    def test_native_receipt_and_paid_operations_cannot_be_inferred_from_scanning(self):
        for kind in ('sp','mp'):
            for mutation in ('no-receipt','wrong-callback','wrong-native-source','stolen-output-id','wrong-input','wrong-body','wrong-actor','fake-data-output','no-pickup','no-return','no-tail','late-decoy','swapped-option'):
                ids,injected,result,row=evidence('can-water-knife',kind)
                if mutation=='no-receipt':row['canReceipts']=[]
                elif mutation=='wrong-callback':row['declaredCallback']='RecipeCodeOnCreate.openWaterCan'
                elif mutation=='wrong-native-source':row['nativeCreatedSource']='inventory scan'
                elif mutation=='stolen-output-id':row['canReceipts'][0]['outputs'][0]['id']=ids['decoyId']
                elif mutation=='wrong-input':row['canReceipts'][0]['consumed'][0]['id']=12
                elif mutation=='wrong-body':
                    if kind=='sp':row['canReceipts'][0]['bodySame']=False
                    else:row['canReceipts'][0]['watchID']=0
                elif mutation=='wrong-actor':row['canReceipts'][0]['onlineID'if kind=='mp'else 'actorOnlineID']=7
                elif mutation=='fake-data-output':row['recipeDataCreatedIds']=[200]
                elif mutation=='no-pickup':row['transfers'].pop('pickup')
                elif mutation=='no-return':row['transfers'].pop('returned')
                elif mutation=='no-tail':row['tailProgress']=False
                elif mutation=='late-decoy':row['injectProgress']=1
                else:row['openingOption']=False;row['dismantleOption']=True
                with self.subTest(kind=kind,mutation=mutation):self.assertTrue(cans.evidence_errors(ids,injected,row,dict(kind=kind,options={})))

    def test_full_shared_verifier_matches_authority_and_client_exact_results(self):
        for kind in ('sp','mp'):
            selection=dict(kind=kind,options={},cases=['can-dented-knife'])
            ids,injected,result,row=evidence('can-dented-knife',kind)
            with tempfile.TemporaryDirectory()as temporary:
                root=Path(temporary)
                authority=''.join(main.PREFIX+event+' '+json.dumps(value)+'\n'for event,value in [('PREPARED',ids),('INJECTED',dict(case=ids['case'],item=injected)),('AUTHORITY',result)])
                owner=main.PREFIX+'EVIDENCE '+json.dumps(row)+'\n'+main.PREFIX+'COMPLETE '+json.dumps(dict(cases=selection['cases']))+'\n'
                (root/'client1-launch.log').write_text(owner+(authority if kind=='sp'else''))
                if kind=='mp':(root/'server-launch.log').write_text(authority)
                self.assertEqual(main.verify(root,selection,{})['issues'],[])

    def test_native_surface_ownership_and_real_body_selection_are_required(self):
        for mutation in ('owner','sprite','index','unusable','foreign-selection','changed-destination'):
            ids,injected,result,row=evidence('can-water-knife')
            if mutation=='owner':ids['canSurface']['ownerToken']='foreign'
            elif mutation=='sprite':ids['canSurface']['sprite']='carpentry_01_16'
            elif mutation=='index':result['surface']['source']['objectIndex']=99
            elif mutation=='unusable':result['surface']['usable']=False
            elif mutation=='foreign-selection':row['bodySurfaceSame']=False
            else:result['outputs'][0]['container']='root'
            with self.subTest(mutation=mutation):self.assertTrue(cans.seed_errors(ids)+cans.result_errors(ids,injected,result,True)+cans.evidence_errors(ids,injected,row,dict(options={})))

    def test_exact_native_command_root_and_after_transfer_trace_cannot_be_substituted(self):
        for mutation in ('command-id','missing-command','missing-root','foreign-root','root-not-held','after-id','after-root','after-texture','wrong-texture','decoy-icon','concurrent-icon'):
            ids,injected,result,row=evidence('can-mystery-opener','mp')
            trace=row['presentationTrace']
            if mutation=='command-id':trace['commands'][0]['id']=ids['decoyId']
            elif mutation=='missing-command':trace['commands']=[]
            elif mutation=='missing-root':trace['roots']=[]
            elif mutation=='foreign-root':trace['roots'][0]['id']=ids['decoyId']
            elif mutation=='root-not-held':trace['roots'][0]['rootPresent']=False
            elif mutation=='after-id':trace['after'][0]['id']=ids['decoyId']
            elif mutation=='after-root':trace['after'][0]['location']='root'
            elif mutation=='after-texture':trace['after'][0]['texture']='Item_BeansOpen'
            elif mutation=='decoy-icon':row['decoyPresentationAfter'][0]['texture']='Item_CannedUnlabeled_Open'
            elif mutation=='concurrent-icon':row['injectedPresentationAfter'][0]['texture']='Item_CannedUnlabeled_Open'
            else:row['outputPresentation'][0]['texture']='Item_BeansOpen'
            with self.subTest(mutation=mutation):self.assertTrue(cans.evidence_errors(ids,injected,row,dict(kind='mp',options={})))
        ids,injected,result,row=evidence('can-mystery-off','mp')
        self.assertEqual(cans.result_errors(ids,injected,result,True),[])
        self.assertEqual(cans.evidence_errors(ids,injected,row,dict(kind='mp',options={})),[])
        row['transfers']['forbidden']=dict(id=200,**{'from':'root','to':'bag'},progress=True,duration=50)
        self.assertTrue(cans.evidence_errors(ids,injected,row,dict(kind='mp',options={})))

    def test_actual_lua_authority_rejects_foreign_outputs_and_conserves_decoys(self):
        from lupa import LuaRuntime
        for case in ('can-water-opener','can-mystery-opener','can-labeled-knife'):
            for mutation in ('valid','root-output','foreign-output','missing-tool','changed-decoy'):
                ids,injected,result,row=evidence(case)
                if mutation=='root-output':result['outputs'][0]['container']='root'
                elif mutation=='foreign-output':result['outputs'][0]['type']='Base.Nails'
                elif mutation=='missing-tool':result['items'].pop(0)
                elif mutation=='changed-decoy':result['items'][3]['favorite']=False
                lua=LuaRuntime();lua.execute('isClient=function()return false end')
                module=lua.execute((ROOT/'tests/native_queue/recipe-output-restoration/shared/QueueRecipeOutputCans.lua').read_text())
                fixture=lua.eval('function()local f={};function f.same(a,b)if type(a)~=type(b)then return false end;if type(a)~="table"then return a==b end;for k,v in pairs(a)do if not f.same(v,b[k])then return false end end;for k in pairs(b)do if a[k]==nil then return false end end;return true end;return f end')()
                module.install(fixture)
                def convert(value):
                    if isinstance(value,dict):return lua.table_from({k:convert(v)for k,v in value.items()})
                    if isinstance(value,list):return lua.table_from([convert(v)for v in value])
                    return value
                state=convert(dict(ids=ids,injected=injected,before={v['id']:v for v in ids['baseline']['items']}))
                snapshot=convert({k:v for k,v in result.items()if k not in ('outputs','injected','authority')})
                apply=lua.eval('function(f,s,value)f.snapshot=function()return value end;return f.verify(s)end')
                with self.subTest(case=case,mutation=mutation):self.assertEqual(apply(fixture,state,snapshot)is not None,mutation=='valid')
