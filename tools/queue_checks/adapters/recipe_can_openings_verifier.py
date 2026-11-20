"""Independent physical and native callback receipts for shipped can openings."""
import math

RANDOM_TYPES=['Base.CannedBologneseOpen','Base.CannedCarrotsOpen','Base.CannedChiliOpen','Base.CannedCornOpen',
 'Base.CannedFruitCocktailOpen','Base.CannedPeachesOpen','Base.CannedPeasOpen','Base.CannedPineappleOpen',
 'Base.CannedPotatoOpen','Base.CannedTomatoOpen','Base.DogfoodOpen','Base.OpenBeans']
CASES={
 'can-mystery-off':('OpenUnlabeledCan','MysteryCan','mystery','openMysteryCan',False),
 'can-water-opener':('OpenWaterRationCan','WaterRationCan','water','openWaterCan',False),
 'can-mystery-opener':('OpenUnlabeledCan','MysteryCan','mystery','openMysteryCan',False),
 'can-dented-opener':('OpenDentedUnlabeledCan','DentedCan','dented','openDentedCan',False),
 'can-water-knife':('OpenWaterRationCanWithKnifeOrSharpStoneFlake','WaterRationCan','water','openWaterCanKnife',True),
 'can-dented-knife':('OpenDentedUnlabeledCanWithKnifeOrSharpStoneFlake','DentedCan','dented','openDentedCanKnife',True),
 'can-labeled-knife':('OpenCannedFoodWithKnifeOrSharpStoneFlake','TinnedBeans','labeled','openCan',True),
 'can-mystery-knife':('OpenUnlabeledCanWithKnifeOrSharpStoneFlake','MysteryCan','mystery','openMysteryCan',True),
}

def spec(case):
    if case not in CASES:return None
    recipe,source,kind,callback,knife=CASES[case]
    types=['Base.WaterRationCanEmpty']if kind=='water'else ['Base.OpenBeans']if kind=='labeled'else list(RANDOM_TYPES)
    return dict(can=True,canKind=kind,canKnife=knife,nativeCallback='RecipeCodeOnCreate.'+callback,kind='opening',
                option=case!='can-mystery-off',eat=False,jar=False,mixed=False,recipe='Base.'+recipe,inputType='Base.'+source,
                outputType='Base.WaterRationCanEmpty'if kind=='water'else 'Base.OpenBeans',outputTypes=types,outputCount=1,
                toolType='Base.KitchenKnife'if knife else 'Base.TinOpener')

def number(value):return type(value)in(int,float)and math.isfinite(value)

def rows(value):
    result={}
    for row in value['items']:
        if type(row)is not dict or type(row.get('id'))is not int or row['id']in result:raise ValueError('duplicate physical ID')
        result[row['id']]=row
    return result

def stable(row):
    if not isinstance(row,dict):return row
    result=dict(row)
    if 'food'in result:result['food']={k:v for k,v in result['food'].items()if k not in ('ageBand','fresh','rotten')}
    return result

def surface_errors(ids,value):
    try:
        at=ids['canSurface']
        if (set(at)!={'x','y','z','objectIndex','sprite','ownerToken'}
                or any(type(at[k])is not int for k in ('x','y','z','objectIndex'))or at['objectIndex']<0
                or at['sprite']not in ('furniture_tables_low_01_0','furniture_tables_high_01_0','furniture_tables_low_01_1','furniture_tables_high_01_1')
                or at['ownerToken']!=ids['case']+':'+str(ids['inputIds'][0])
                or value!=dict(source=at,generic=True,usable=True)):
            return ['Exact owned native can crafting surface differs']
        return []
    except (KeyError,TypeError,ValueError):return ['Malformed native can crafting surface']

def seed_errors(ids):
    try:
        expected=spec(ids['case']);before=rows(ids['baseline'])
        if not expected or any(ids.get(k)!=v or type(ids.get(k))is not type(v)for k,v in expected.items()):
            return ['Shipped can recipe/callback contract differs']
        owned=[ids[k]for k in ('bagId','toolId','unrelatedId','tailId')]+ids['inputIds']+ids['decoyIds']
        if (any(type(i)is not int for i in owned)or len(set(owned))!=len(owned)or len(ids['inputIds'])!=1
                or type(ids.get('actorOnlineID'))is not int or ids['decoyId']not in ids['decoyIds']
                or len(ids['decoyIds'])!=len(expected['outputTypes'])
                or ids['baseline']['case']!=ids['case']or ids['baseline']['bagId']!=ids['bagId']or ids['baseline']['worn']is not True):
            return ['Can source, actor or exact original identities differ']
        source=before[ids['inputIds'][0]];tool=before[ids['toolId']]
        if (source['type']!=ids['inputType']or source['container']!='bag'or source['favorite']is not False or source['count']!=1
                or tool['type']!=ids['toolType']or tool['container']!='bag'or tool['favorite']is not False
                or tool['count']!=1 or tool['condition']<=0 or tool['condition']!=tool['conditionMax']):
            return ['Exact can input or kept opener/knife seed differs']
        decoys=[before[i]for i in ids['decoyIds']]
        if ([i['type']for i in decoys]!=ids['outputTypes']or any(i['container']!='root'or i['favorite']is not True for i in decoys)):
            return ['Every possible random result must have an independent exact root decoy']
        if before[ids['unrelatedId']]['type']!='Base.Nails'or before[ids['unrelatedId']]['container']!='root':
            return ['Independent unrelated can item missing']
        tail=before[ids['tailId']]
        if tail['type']!='Base.BookCarpentry1'or tail['container']!='root'or tail['pages']!=tail['totalPages']-1:
            return ['Independent can reader seed differs']
        return surface_errors(ids,ids['baseline'].get('surface'))if ids['canKnife']else []
    except (KeyError,TypeError,ValueError):return ['Malformed can seed receipt']

def food_errors(row,kind):
    try:
        food=row['food']
        if (any(not number(food[k])for k in ('scriptHunger','hunger','baseHunger','calories','carbohydrates','lipids','proteins'))
                or food['hunger']>=0 or abs(food['hunger']-food['scriptHunger'])>.00001
                or abs(food['baseHunger']-food['scriptHunger'])>.00001
                or any(food[k]<0 for k in ('calories','carbohydrates','lipids','proteins'))
                or type(food['poisonPower'])is not int or not 0<=food['poisonPower']<=9
                or type(food['poisonDetection'])is not int or not -1<=food['poisonDetection']<=4
                or food['ageBand']not in ('fresh','stale','rotten')or type(food['fresh'])is not bool or type(food['rotten'])is not bool):
            return ['Actual native food contents, freshness or poison values differ']
        if kind in ('mystery','dented'):
            if food['noLabel']is not True:return ['Unlabeled native output lost its NoLabel property']
            if kind=='mystery':
                if food['staticModel']!='MysteryCan_Open'or food['worldModel']!='TinCanEmpty'or not food['fresh']or food['rotten']:
                    return ['Native mystery presentation or fresh output differs']
            elif (food['staticModel']not in ('DentedCan_Open','DentedCan_Open_Gross')or food['worldModel']!=food['staticModel']
                  or food['staticModel']=='DentedCan_Open_Gross'and(food['ageBand']!='rotten'or food['rotten']is not True)):
                return ['Native dented age/rotten model state differs']
        elif food['noLabel']is not False:return ['Labeled knife output incorrectly became unlabeled']
        return []
    except (KeyError,TypeError,ValueError):return ['Malformed native can food properties']

def result_errors(ids,injected,result,authority):
    errors=[]
    try:
        before,after=rows(ids['baseline']),rows(result)
        if ids['canKnife']:errors.extend(surface_errors(ids,result.get('surface')))
        if (result.get('authority')is not authority or result['case']!=ids['case']or result['bagId']!=ids['bagId']or result['worn']is not True
                or injected['id']in before or injected['type']!=ids['outputType']or injected['container']!='root'or injected['favorite']is not True
                or result['injected']!=injected or stable(after.get(injected['id']))!=stable(injected)):
            errors.append('Can concurrent decoy or actual actor/source differs')
        if any(i in after for i in ids['inputIds']):errors.append('Exact consumed can survived or reappeared')
        for ident in ids['decoyIds']+[ids['unrelatedId']]:
            if stable(after.get(ident))!=stable(before[ident]):errors.append('Can root decoy or unrelated exact item changed')
        tool,original=after[ids['toolId']],before[ids['toolId']]
        if (any(tool.get(k)!=original[k]for k in ('id','type','count','favorite','weight','conditionMax'))
                or tool['container']!='bag'or type(tool['condition'])is not int or not 0<=tool['condition']<=original['condition']):
            errors.append('Exact kept opener/knife or allowed native condition debit differs')
        tail,original=after[ids['tailId']],before[ids['tailId']]
        if tail['pages']!=tail['totalPages']or any(tail.get(k)!=v for k,v in original.items()if k!='pages'):
            errors.append('Independent native can reader did not complete unchanged')
        new=[row for ident,row in after.items()if ident not in before and ident!=injected['id']]
        if result['outputs']!=new or len(new)!=1 or len(after)!=len(before)+1:
            errors.append('Exact paid can input/output conservation differs')
        if len(new)==1:
            output=new[0]
            if (output['type']not in ids['outputTypes']or output['container']!=('bag'if ids['option']else 'root')or output['favorite']is not False
                    or type(output['count'])is not int or output['count']!=1 or not number(output['weight'])or output['weight']<=0):
                errors.append('Exact native can output type, quantity or original bag destination differs')
            if ids['canKind']=='water':
                fluid=output['fluid']
                if (any(not number(fluid[k])or abs(fluid[k]-.3)>.00001 for k in ('amount','capacity','water'))
                        or fluid['primary']!='Water'or fluid['pureWater']is not True or fluid['tainted']is not False or fluid['poisonous']is not False):
                    errors.append('Native ration output did not retain its full clean water contents')
            else:errors.extend(food_errors(output,ids['canKind']))
    except (KeyError,TypeError,ValueError)as error:errors.append('Malformed can physical result: '+str(error))
    return errors

def evidence_errors(ids,injected,row,selection):
    errors=[]
    try:
        if (row['case']!=ids['case']or row['recipe']!=ids['recipe']or row['producer']!='ISInventoryPaneContextMenu.OnNewCraft'
                or row['declaredCallback']!=ids['nativeCallback']or row['actorOnlineID']!=ids['actorOnlineID']
                or row['option']is not ids['option']or row['openingOption']is not ids['option']or row['dismantleOption']is not (not ids['option'])
                or row['editor']is not selection.get('options',{}).get('queue_editor_enabled',True)
                or row['before']!=ids['baseline']or row['inputIds']!=ids['inputIds']
                or not set(ids['inputIds']+[ids['toolId']])<=set(row['bodyInputIds'])
                or row['bodyProgress']is not True or row['tailProgress']is not True or row['nativeDurations']is not True
                or not number(row['bodyDuration'])or row['bodyDuration']<=1
                or not any(v.get('type')=='ISHandcraftAction'for v in row.get('actions',[]))
                or row['injected']!=injected or not number(row['injectProgress'])or not 0<row['injectProgress']<1):
            errors.append('Actual native can command, selected inputs, settings, paid body or independent tail differs')
        if ids['canKnife']and(row.get('surfaceAtDispatch')!=ids['baseline'].get('surface')or row.get('surfaceAtIdle')!=row['after'].get('surface')or row.get('bodySurfaceSame')is not True):
            errors.append('Normal native surface selection or actual handcraft object differs')
        trace=list(row['transfers'].values());created=sorted(i['id']for i in row['after']['outputs'])
        if not any(v.get('id')==ids['inputIds'][0]and v.get('from')=='bag'and v.get('to')=='root'and v.get('progress')is True
                   and number(v.get('duration'))and v['duration']>1 for v in trace):
            errors.append('Paid exact native can bag pickup missing')
        returned={v.get('id')for v in trace if v.get('from')=='root'and v.get('to')=='bag'and v.get('progress')is True
                  and number(v.get('duration'))and v['duration']>0}
        if ids['option']and not set(created)<=returned:errors.append('Exact newly created can output lacks its native bag return')
        if not ids['option']and set(created)&returned:errors.append('Disabled can return moved a newly created native control output')
        if ids['option']and ids['canKind']in ('mystery','dented'):
            presentation=row.get('outputPresentation',[])
            texture='CannedUnlabeled_Gross'if ids['canKind']=='dented'else 'CannedUnlabeled_Open'
            if len(presentation)!=1 or presentation[0].get('id')not in created or not isinstance(presentation[0].get('texture'),str)or texture not in presentation[0]['texture']:
                errors.append('Actual native random can client texture or exact output presentation differs')
        host=selection.get('kind','sp')=='mp';source='PZSurvivorToolkitRecipes/Created'if host else 'RecipeOutputReceipts.onCreated'
        native=row['canReceipts']
        if not ids['option']:
            source='recipe/OpenMysteryCan'
            commands=[v for v in row['presentationTrace']['commands']if v.get('module')=='recipe'and v.get('command')=='OpenMysteryCan']
            if (not host or native!=[]or row['nativeCreatedSource']!=source or row['nativeCreatedIds']!=created
                    or sorted(v['id']for v in commands)!=created):
                errors.append('Native no-return control lacks its actual stock server-issued output ID')
        elif len(native)!=1 or row['nativeCreatedSource']!=source or row['nativeCreatedIds']!=created:
            errors.append('Actual native can callback/Host output receipt missing or duplicated')
        else:
            receipt=native[0]
            if (receipt['source']!=source or receipt['recipe']!=ids['recipe']
                    or receipt['consumed']!=[dict(id=i,fullType=ids['inputType'])for i in sorted(ids['inputIds'])]
                    or receipt['outputs']!=[dict(id=i['id'],fullType=i['type'])for i in row['after']['outputs']]):
                errors.append('Native can callback exact paid input/output identities differ')
            if host:
                if receipt.get('onlineID')!=ids['actorOnlineID']or type(receipt.get('watchID'))is not int or receipt['watchID']<=0:
                    errors.append('Actual native Host can actor/watch identity differs')
            elif receipt.get('bodySame')is not True or receipt.get('actorOnlineID')!=ids['actorOnlineID']:
                errors.append('SP observed another action instead of the exact native can callback')
        before_icons,after_icons=row.get('decoyPresentationBefore'),row.get('decoyPresentationAfter')
        injected_before,injected_after=row.get('injectedPresentationBefore'),row.get('injectedPresentationAfter')
        if (before_icons!=after_icons or not isinstance(before_icons,list)
                or [v.get('id')for v in before_icons]!=ids['decoyIds']
                or any(not isinstance(v.get('texture'),str)or not v['texture']for v in before_icons)
                or injected_before!=injected_after or not isinstance(injected_before,list)or len(injected_before)!=1
                or injected_before[0].get('id')!=injected['id']or not isinstance(injected_before[0].get('texture'),str)):
            errors.append('Native can presentation changed an independent same-type root or concurrent decoy')
        trace=row.get('presentationTrace',{})
        roots,after=trace.get('roots',[]),trace.get('after',[])
        actual={v['id']:v for v in row['after']['outputs']}
        final_textures={v['id']:v['texture']for v in row.get('outputPresentation',[])}
        if ({v.get('id')for v in roots}!=set(created)or len(roots)!=len(created)
                or {v.get('id')for v in after}!=set(created)or len(after)!=len(created)):
            errors.append('Exact can first-root or after-transfer presentation observation missing')
        else:
            initial={v['id']:v for v in roots}
            for observed in after:
                first=initial[observed['id']];destination='bag'if ids['option']else 'root'
                if (first.get('boundary')!='first-observed-root'or first.get('rootPresent')is not True
                        or first.get('present')is not True or first.get('location')!='root'
                        or first.get('fullType')!=actual[observed['id']]['type']
                        or not number(first.get('at'))or not number(observed.get('at'))or first['at']>observed['at']
                        or observed.get('boundary')!='after-native-queue-idle'or observed.get('present')is not True
                        or observed.get('location')!=destination or observed.get('rootPresent')is not (not ids['option'])
                        or observed.get('fullType')!=actual[observed['id']]['type']
                        or not isinstance(observed.get('texture'),str)or not observed['texture']
                        or observed['texture']!=final_textures.get(observed['id'])):
                    errors.append('Actual exact-ID native can root/transfer timeline differs')
        if host and ids['canKind']in ('mystery','dented'):
            expected_command='OpenDentedCan'if ids['canKind']=='dented'else 'OpenMysteryCan'
            commands=[v for v in trace.get('commands',[])if v.get('id')in created and v.get('module')=='recipe'and v.get('command')==expected_command]
            if len(commands)!=len(created)or any(not number(v.get('at'))or type(v.get('rootPresent'))is not bool or v.get('boundary')!='native-recipe-command-observer'for v in commands):
                errors.append('Actual stock native can command timing/identity observation missing')
        expected_data=created if not host and ids['canKind']=='labeled'else []
        if row['recipeDataCreatedIds']!=expected_data:errors.append('Indirect can callback output was confused with stock RecipeData outputs')
    except (KeyError,TypeError,ValueError)as error:errors.append('Malformed native can evidence: '+str(error))
    return errors
