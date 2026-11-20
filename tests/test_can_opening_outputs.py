"""Placement-only stock can callbacks preserve native ownership and side effects."""
import os
import json
import subprocess
import tempfile
from pathlib import Path
import re
import unittest
from lupa.lua51 import LuaRuntime
from tests.test_recipe_output_placement import LUA, SETUP

VARIANTS = {
    'OpenWaterRationCan': 'openWaterCan',
    'OpenWaterRationCanWithKnifeOrSharpStoneFlake': 'openWaterCanKnife',
    'OpenUnlabeledCan': 'openMysteryCan',
    'OpenUnlabeledCanWithKnifeOrSharpStoneFlake': 'openMysteryCan',
    'OpenDentedUnlabeledCan': 'openDentedCan',
    'OpenDentedUnlabeledCanWithKnifeOrSharpStoneFlake': 'openDentedCanKnife',
    'OpenCannedFoodWithKnifeOrSharpStoneFlake': 'openCan',
}

ENGINE = r'''
RecipeCodeOnCreate={}
for _,name in ipairs({'openWaterCan','openWaterCanKnife','openMysteryCan','openDentedCan','openDentedCanKnife','openCan','openAndEat'}) do
 RecipeCodeOnCreate[name]=function() end
end
function getClassSimpleName(value)
 for _,callback in pairs(RecipeCodeOnCreate) do if value==callback then return 'LuaJavaInvoker' end end
 return 'LuaClosure'
end
function toolkitRecipeOnCreate(recipe) return recipe.callback end
nativeCalls,closed=0,0
function toolkitBeginCanOpeningReceipt(data,owner,name)
 assert(owner==actor and name==data:getRecipe().callback)
 return {data=data,owner=owner}
end
function toolkitFinishCanOpeningReceipt(handle)
 closed=closed+1;assert(handle.owner==actor)
 if bridgeMissing then return end
 return nativePrimary
end
local baseRecipe=recipe
function canRecipe(name)
 local value=baseRecipe(name)
 value.callback=callbackNames[name]
 function value:getLoadedScriptBodies() return list({'pz-vanilla',recipeBodies[name]}) end
 function value:getScriptLines() return list({'OnCreate = '..self.callback..','}) end
 return value
end
function ISHandcraftAction:performRecipe()
 nativeCalls=nativeCalls+1
 local data=self.logic:getRecipeData()
 for _,value in ipairs(data.consumed.values) do if not self.retainConsumed then move(value,nil) end end
 data.created.values={}
 if self.fail then error('native-knife-failure') end
 if self.craftRecipe:getName()=='OpenCannedFoodWithKnifeOrSharpStoneFlake' then
  nativePrimary=item(501,'Base.OpenBeans',root);data.created.values={nativePrimary}
 else
  local water=self.craftRecipe:getName():find('Water',1,true)
  nativePrimary=item(501,water and 'Base.WaterRationCanEmpty' or 'Base.CannedPeasOpen',root)
  nativePrimary.fluid=water and .3 or nil
  nativePrimary.NoLabel=not water;nativePrimary.poison=not water and 6 or nil
 end
 self.knifeEffects=(self.knifeEffects or 0)+1
 return 'native',nil,17
end
nativePerformForTest=ISHandcraftAction.performRecipe
function closedCan(id)
 local value=item(id,'Base.Input',bag)
 function value.script:isItemType(kind) return kind==ItemType.FOOD end
 return value
end
'''

CLIENT_RETURN = r'''
setRole(true,false)
local register=PZSurvivorToolkit.ActionQueueLifecycle.registerObserver
PZSurvivorToolkit.ActionQueueLifecycle.registerObserver=function(id,hooks) canLifecycle=hooks;return register(id,hooks) end
function getTexture(name) return name end
local recipe=canRecipe(clientVariant)
clientAction=makeAction(recipe,{closedCan(1)})
PZSurvivorToolkit.ActionQueueRecipeOutputs.capture(clientAction)
runAction(clientAction)
local watch=clientMessages[1][3]
nativePrimary.data={NoLabel=nativeNoLabel};nativePrimary.texture='Item_CannedPineappleOpen'
function nativePrimary:getModData() return self.data end
function nativePrimary:setTexture(value) self.texture=value end
Events.OnServerCommand.fire('PZSurvivorToolkitRecipes','Created',
 {onlineID=1,watchID=watch.watchID,recipe=watch.recipe,consumed=watch.consumed,
 outputs={{id=nativePrimary:getID(),fullType=nativePrimary:getFullType()}}})
tick();assert(#transfers==1)
clientTransfer=transfers[1];clientTransfer.Type='ISInventoryTransferAction'
clientTransfer.transactionId=81
function isItemTransactionDone() return true end
function isItemTransactionRejected() return false end
-- A transfer receives a fresh same-ID replica. Its script icon replaced the
-- earlier client-only texture, while server NoLabel/models remain intact.
root.entries[501]=nil
clientReplica=item(501,nativePrimary:getFullType(),bag)
clientReplica.data={NoLabel=nativeNoLabel};clientReplica.texture='Item_CannedPineappleOpen'
clientReplica.staticModel='native-model';clientReplica.poison=6
function clientReplica:getModData() return self.data end
function clientReplica:setTexture(value) self.texture=value end
'''

class CanOpeningOutputTests(unittest.TestCase):
    def setUp(self, server=False):
        game = os.environ.get('PZ_GAME')
        if not game:
            self.skipTest('PZ_GAME is required for reviewed stock can recipe bodies')
        source = (Path(game) / 'media/scripts/generated/recipes/recipes_cannedFood.txt').read_text()
        self.lua=LuaRuntime(unpack_returned_tuples=True)
        self.lua.execute(SETUP)
        self.recipe_bodies={}
        bodies=self.lua.table()
        names=self.lua.table()
        for name,callback in VARIANTS.items():
            match=re.search(r'craftRecipe '+name+r'\s*\{',source)
            pos,depth=match.end(),1
            while depth:
                depth+=(source[pos]=='{')-(source[pos]=='}')
                pos+=1
            self.recipe_bodies[name]=source[match.start():pos]
            bodies[name]=self.recipe_bodies[name]
            names[name]='RecipeCodeOnCreate.'+callback
        self.lua.globals().recipeBodies=bodies
        self.lua.globals().callbackNames=names
        self.lua.execute(ENGINE)
        if server:
            self.lua.globals().setRole(False, True)
        can=self.lua.execute((LUA / 'shared/PZSurvivorToolkit/CanOpeningOutputs.lua').read_text())
        self.lua.globals().registerModule('PZSurvivorToolkit/CanOpeningOutputs',can)
        receipts=self.lua.execute((LUA / 'shared/PZSurvivorToolkit/RecipeOutputReceipts.lua').read_text())
        self.lua.globals().registerModule('PZSurvivorToolkit/RecipeOutputReceipts',receipts)
        self.lua.execute((LUA / 'client/PZSurvivorToolkit/ActionQueueRecipeOutputs.lua').read_text())

    def test_exact_primary_receipt_preserves_fluid_chance_and_knife_state(self):
        for name in VARIANTS:
            with self.subTest(recipe=name):
                self.setUp()
                self.lua.globals().variant=name
                self.lua.execute('''
local recipe=canRecipe(variant)
assert(PZSurvivorToolkit.CanOpeningOutputs.supports(recipe))
assert(not PZSurvivorToolkit.PackagedFood.supports(recipe),'smart eating broadened')
local action=makeAction(recipe,{closedCan(1)})
local decoy=item(99,'Base.CannedPeasOpen',root)
PZSurvivorToolkit.ActionQueueRecipeOutputs.capture(action)
local a,b,c=runAction(action);tick()
assert(a=='native' and b==nil and c==17 and nativeCalls==1 and action.knifeEffects==1)
assert(#transfers==1 and transfers[1].item==nativePrimary and transfers[1].item~=decoy)
assert(root.entries[99]==decoy and root.entries[1]==nil)
if variant:find('Water',1,true) then assert(nativePrimary.fluid==.3)
elseif variant~='OpenCannedFoodWithKnifeOrSharpStoneFlake' then assert(nativePrimary.NoLabel and nativePrimary.poison==6) end
assert(closed==(variant=='OpenCannedFoodWithKnifeOrSharpStoneFlake' and 0 or 1))
''')

    def test_missing_bridge_result_retained_donor_and_native_failure_never_place(self):
        for change in ['bridgeMissing=true','action.retainConsumed=true','action.fail=true']:
            with self.subTest(change=change):
                self.setUp()
                self.lua.execute("local action=makeAction(canRecipe('OpenDentedUnlabeledCanWithKnifeOrSharpStoneFlake'),{closedCan(1)});PZSurvivorToolkit.ActionQueueRecipeOutputs.capture(action);"+change+'''
local ok=pcall(runAction,action);tick()
assert(#transfers==0 and closed==1 and nativeCalls==1)
''')

    def test_recipe_body_callback_and_provider_changes_fail_closed(self):
        self.lua.execute('''
local name='OpenUnlabeledCanWithKnifeOrSharpStoneFlake'
local recipe=canRecipe(name)
local can=PZSurvivorToolkit.CanOpeningOutputs
assert(can.supports(recipe))
recipeBodies[name]=recipeBodies[name]:gsub('mode:keep','mode:destroy')
assert(not can.supports(recipe))
local water=canRecipe('OpenWaterRationCan');assert(can.supports(water))
water.callback='RecipeCodeOnCreate.openDentedCan';assert(not can.supports(water))
local dented=canRecipe('OpenDentedUnlabeledCan');assert(can.supports(dented))
RecipeCodeOnCreate.openDentedCan=function() end
assert(not can.supports(dented))
toolkitBeginCanOpeningReceipt=nil
assert(not can.supports(canRecipe('OpenWaterRationCan')))
assert(can.supports(canRecipe('OpenCannedFoodWithKnifeOrSharpStoneFlake')))
''')

    def test_host_emits_exact_primary_only_for_paid_watch_and_does_not_replay(self):
        self.setUp(server=True)
        self.lua.execute('''
local recipe=canRecipe('OpenWaterRationCanWithKnifeOrSharpStoneFlake')
local source=closedCan(1);move(source,root)
local action=makeAction(recipe,{source})
Events.OnClientCommand.fire('PZSurvivorToolkitRecipes','Watch',actor,
 {watchID=71,recipe=recipe:getScriptObjectFullType(),consumed={{id=1,fullType=source:getFullType()}}})
local a,b,c=action:performRecipe()
assert(a=='native' and b==nil and c==17 and nativeCalls==1)
assert(message and message[2]=='Created' and message[3].watchID==71)
assert(#message[3].outputs==1 and message[3].outputs[1].id==nativePrimary:getID())
assert(nativePrimary.fluid==.3 and closed==1)
message=nil
local other=closedCan(2);move(other,root)
local unrelated=makeAction(recipe,{other});unrelated:performRecipe()
assert(not message and nativeCalls==2 and closed==1)
''')

    def test_explicit_eating_remains_outside_placement(self):
        self.lua.execute('''
local action=makeAction(canRecipe('OpenCannedFoodWithKnifeOrSharpStoneFlake'),{closedCan(1)})
action.eatPercentage=50
PZSurvivorToolkit.ActionQueueRecipeOutputs.capture(action)
runAction(action);tick();assert(#transfers==0 and nativeCalls==1)
''')

    def prepare_client_return(self, variant='OpenUnlabeledCan', no_label=True):
        self.lua.globals().clientVariant=variant
        self.lua.globals().nativeNoLabel=no_label
        self.lua.execute(CLIENT_RETURN)

    def test_client_replica_texture_reconciles_after_exact_paid_transfer(self):
        for variant,expected in [
            ('OpenUnlabeledCan','Item_CannedUnlabeled_Open'),
            ('OpenDentedUnlabeledCan','Item_CannedUnlabeled_Gross'),
            ('OpenDentedUnlabeledCanWithKnifeOrSharpStoneFlake','Item_CannedUnlabeled_Gross'),
        ]:
            for no_label in [True,'true']:
                with self.subTest(variant=variant,no_label=no_label):
                    self.setUp()
                    self.prepare_client_return(variant,no_label)
                    self.lua.globals().expectedTexture=expected
                    self.lua.execute('''
assert(nativePrimary.texture==expectedTexture,'root receipt did not repair missing native command')
local decoy=item(99,clientReplica:getFullType(),bag);decoy.texture='decoy'
assert(canLifecycle.begin(clientTransfer,'perform'))
canLifecycle.finish(clientTransfer,'perform',true)
assert(clientReplica.texture==expectedTexture and decoy.texture=='decoy')
assert(clientReplica.data.NoLabel==nativeNoLabel and clientReplica.staticModel=='native-model' and clientReplica.poison==6)
assert(nativeCalls==1,'presentation replayed native callback')
clientReplica.texture='later-owner'
canLifecycle.finish(clientTransfer,'perform',true)
assert(clientReplica.texture=='later-owner','presentation receipt replayed')
''')

    def test_other_recipes_skip_extra_root_lookup_and_sp_skips_qualification(self):
        for variant in ['OpenWaterRationCan','OpenCannedFoodWithKnifeOrSharpStoneFlake']:
            with self.subTest(variant=variant):
                self.setUp()
                self.lua.globals().clientVariant=variant
                self.lua.globals().nativeNoLabel=True
                source=CLIENT_RETURN.replace("Events.OnServerCommand.fire('PZSurvivorToolkitRecipes'", "local original=root.getItemWithID;local lookups=0;root.getItemWithID=function(self,id) lookups=lookups+1;return original(self,id) end\nEvents.OnServerCommand.fire('PZSurvivorToolkitRecipes'")
                source=source.replace('tick();assert(#transfers==1)', "assert(lookups==0,'unrelated recipe added root lookup');root.getItemWithID=original;tick();assert(#transfers==1)")
                self.lua.execute(source)
        self.lua.execute('''
setRole(false,false)
assert(not PZSurvivorToolkit.CanOpeningOutputs.texture({getName=function() error('SP recipe inspection') end}))
''')

    def test_late_replica_uses_existing_settled_event_without_polling(self):
        self.prepare_client_return()
        self.lua.execute('''
bag.entries[501]=nil
assert(canLifecycle.begin(clientTransfer,'perform'))
canLifecycle.finish(clientTransfer,'perform',true)
assert(clientReplica.texture=='Item_CannedPineappleOpen')
bag.entries[501]=clientReplica
canLifecycle.settled(clientTransfer)
assert(clientReplica.texture=='Item_CannedUnlabeled_Open')
clientReplica.texture='later-owner'
canLifecycle.settled(clientTransfer)
assert(clientReplica.texture=='later-owner')
''')

    def test_client_texture_reconcile_rejects_foreign_failed_or_unlabeled_missing(self):
        for mutation in [
            'clientTransfer.destContainer=bag2',
            'clientTransfer.item=item(700,clientReplica:getFullType(),root)',
            "clientReplica.fullType='Base.ForeignFood'",
            'clientReplica.data.NoLabel=false',
            'function isItemTransactionRejected() return true end',
            'function isItemTransactionDone() return false end',
        ]:
            with self.subTest(mutation=mutation):
                self.setUp();self.prepare_client_return()
                self.lua.execute(mutation+'''
canLifecycle.begin(clientTransfer,'perform');canLifecycle.finish(clientTransfer,'perform',true)
assert(clientReplica.texture=='Item_CannedPineappleOpen' and nativeCalls==1)
''')
        self.setUp();self.prepare_client_return()
        self.lua.execute('''
assert(canLifecycle.begin(clientTransfer,'perform'))
canLifecycle.finish(clientTransfer,'perform',false)
assert(clientReplica.texture=='Item_CannedPineappleOpen')
''')

    def test_stock_client_command_misses_bag_item_and_reconcile_restores_only_texture(self):
        self.prepare_client_return()
        source=(Path(os.environ['PZ_GAME'])/'media/lua/client/ServerCommands.lua').read_text()
        start=source.index('Commands.recipe.OpenMysteryCan = function')
        end=source.index('Commands.recipe.SayText = function',start)
        self.lua.execute('Commands={recipe={}};function getPlayer() return actor end;ModelKey={TIN_CAN_EMPTY="tin",MYSTERY_CAN_OPEN="mystery"}')
        self.lua.execute(source[start:end])
        self.lua.execute('''
Commands.recipe.OpenMysteryCan({itemId=501})
assert(clientReplica.texture=='Item_CannedPineappleOpen','native command unexpectedly found bag item')
assert(canLifecycle.begin(clientTransfer,'perform'))
canLifecycle.finish(clientTransfer,'perform',true)
assert(clientReplica.texture=='Item_CannedUnlabeled_Open')
assert(clientReplica.data.NoLabel==true and clientReplica.staticModel=='native-model' and clientReplica.poison==6)
''')

    def test_installed_kahlua_executes_variant_receipt_contract(self):
        jdk=os.environ.get('PZ_JDK')
        if not jdk:
            self.skipTest('PZ_JDK is required for installed Kahlua execution')
        game,jdk=Path(os.environ['PZ_GAME']),Path(jdk)
        def table(values):
            return '{'+','.join('['+json.dumps(key)+']='+json.dumps(value) for key,value in values.items())+'}'
        metadata='recipeBodies='+table(self.recipe_bodies)+';callbackNames='+table({name:'RecipeCodeOnCreate.'+callback for name,callback in VARIANTS.items()})
        root=LUA.parents[3]
        parts=[SETUP,metadata,ENGINE]
        for name,path in [
            ('PZSurvivorToolkit/CanOpeningOutputs',LUA/'shared/PZSurvivorToolkit/CanOpeningOutputs.lua'),
            ('PZSurvivorToolkit/RecipeOutputReceipts',LUA/'shared/PZSurvivorToolkit/RecipeOutputReceipts.lua'),
            ('PZSurvivorToolkit/ActionQueueRecipeOutputs',LUA/'client/PZSurvivorToolkit/ActionQueueRecipeOutputs.lua'),
        ]:
            parts.append('registerModule('+json.dumps(name)+',assert(loadstring('+json.dumps(path.read_text())+'))())')
        with tempfile.TemporaryDirectory(prefix='can-opening-') as tmp:
            temporary=Path(tmp)
            fixtures=[]
            for name in VARIANTS:
                fixture=temporary/(name+'.lua')
                fixture.write_text('\n'.join(parts)+"\nlocal action=makeAction(canRecipe("+json.dumps(name)+"""),{closedCan(1)})
PZSurvivorToolkit.ActionQueueRecipeOutputs.capture(action)
local a,b,c=runAction(action);tick()
assert(a=='native' and b==nil and c==17 and nativeCalls==1 and #transfers==1 and transfers[1].item==nativePrimary)
""")
                fixtures.append(str(fixture))
            fixture=temporary/'client-texture.lua'
            fixture.write_text('\n'.join(parts)+"\nclientVariant='OpenDentedUnlabeledCan';nativeNoLabel=true\n"+CLIENT_RETURN+'''
assert(canLifecycle.begin(clientTransfer,'perform'))
canLifecycle.finish(clientTransfer,'perform',true)
assert(clientReplica.texture=='Item_CannedUnlabeled_Gross' and clientReplica.data.NoLabel==true and clientReplica.poison==6)
''')
            fixtures.append(str(fixture))
            classpath=str(game/'projectzomboid.jar')
            subprocess.run([str(jdk/'bin/javac'),'-cp',classpath,'-d',str(temporary),str(root/'tests/RecipeOutputContractChecks.java')],check=True,capture_output=True,text=True)
            result=subprocess.run([str(jdk/'bin/java'),'-cp',os.pathsep.join((str(temporary),classpath)),'RecipeOutputContractChecks',str(game),*fixtures],check=True,capture_output=True,text=True)
            self.assertEqual(len(fixtures),result.stdout.count('RECIPE_OUTPUT_STOCK_KAHLUA_CONTRACT_PASS'))
