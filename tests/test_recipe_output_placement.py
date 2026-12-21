"""Exact transaction receipts place outputs without inventory-difference guesses."""
from pathlib import Path
import os
import json
import subprocess
import tempfile
import unittest
from lupa.lua51 import LuaRuntime

ROOT = Path(__file__).resolve().parents[1]
LUA = ROOT / 'PZSurvivorToolkit/42/media/lua'

SETUP = r'''
unpack=unpack
local modules={}
function require(name) return modules[name] end
PZSurvivorToolkit={}
ResourceType={Item='item'};ItemType={FOOD='food',DRAINABLE='drainable',CONTAINER='container'}
function instanceof(value,kind) return type(value)=='table' and value.kind==kind end
local client,server=false,false
function isClient() return client end
function isServer() return server end
function getFilenameOfClosure(callback) return debug.getinfo(callback,'S').source end
function getFirstLineOfClosure(callback)
 if callback==nativeStartForTest then return 91 end
 if callback==nativePerformForTest then return 226 end
 if callback==nativeServerStartForTest then return 72 end
 return debug.getinfo(callback,'S').linedefined+1
end
local trusted=true
modules['PZSurvivorToolkit/SourceProof']={closure=function() return trusted end,matches=function() return trusted end}
local packaged={supports=function(recipe) return recipe.packaged==true end}
modules['PZSurvivorToolkit/PackagedFood']=packaged;PZSurvivorToolkit.PackagedFood=packaged
function list(values)
 local result={kind='List',values=values or {}}
 function result:size() return #self.values end
 function result:get(n) return self.values[n+1] end
 return result
end
function container(carried)
 local result={entries={},carried=carried,room=true}
 function result:getItemById(id) return self.entries[id] end
 function result:getItemWithID(id) return self.entries[id] end
 function result:hasRoomFor() return self.room end
 return result
end
function item(id,fullType,location)
 local script={}
 function script:isItemType() return false end
 function script:getReplaceOnUse() end
 function script:getReplaceOnDeplete() end
 function script:getOnBreak() end
 local result={kind='InventoryItem',id=id,fullType=fullType,location=location,script=script}
 function result:getID() return self.id end
 function result:getFullType() return self.fullType end
 function result:getContainer() return self.location end
 function result:getScriptItem() return self.script end
 function result:getCurrentUses() return 1 end
 function result:isFavorite() return self.favorite==true end
 location.entries[id]=result
 return result
end
function move(item,destination)
 item.location.entries[item.id]=nil;item.location=destination
 if destination then destination.entries[item.id]=item end
end
function input(itemType)
 local value={kind='InputScript'}
 function value:getResourceType() return ResourceType.Item end
 function value:isVariableAmount() return false end
 function value:isApplyOnTick() return false end
 function value:hasConsumeFromItem() return false end
 function value:hasCreateToItem() return false end
 function value:isReplace() return false end
 function value:isKeep() return false end
 function value:isTool() return false end
 function value:isItemCount() return false end
 function value:containsItem(script) return true end
 function value:getIntAmount() return 1 end
 function value:getAmount() return 1 end
 function value:getRelativeScale() return 1 end
 return value
end
function recipe(name,multiple,inputs)
 local result={kind='CraftRecipe',name=name,inputs=list(inputs or {input()})}
 function result:getName() return self.name end
 function result:getCategory() return 'Packing' end
 function result:getOutputs() return list({{getIntAmount=function() return multiple and 24 or 1 end}}) end
 function result:getScriptLines() return list({'item 1 Base.Input'}) end
 function result:getScriptObjectFullType() return 'Base.'..self.name end
 function result:isCanBeDoneFromFloor() return false end
 function result:getInputs() return self.inputs end
 function result:getIndexForIO(value)
  for n,v in ipairs(self.inputs.values) do if v==value then return n-1 end end
 end
 return result
end
root=container(false);bag=container(true);bag2=container(true)
actor={root=root,kind='IsoPlayer',modData={}}
function actor:getInventory() return self.root end
function actor:getPlayerNum() return 0 end
function actor:getOnlineID() return 1 end
function actor:isDead() return false end
function actor:isAsleep() return false end
function actor:getModData() return self.modData end
function actor:hasTimedActions() return false end
function actor:isPlayerMoving() return false end
function actor:pressedMovement() return false end
function actor:isEquipped(item) return item.equipped==true end
local actorForLookup=actor
function getSpecificPlayer() return actorForLookup end
function getPlayerByOnlineID() return actorForLookup end
local mods={contains=function() return false end}
function getActivatedMods() return mods end
local now=0
function getTimestampMs() return now end
openingOption=true;dismantleOption=true
PZSurvivorToolkit.Settings={restoreOpeningOutputs=function() return openingOption end,
 restoreDismantleOutputs=function() return dismantleOption end,
 automaticRestoration=function(player)
    local state=player:getModData().P4TidyUpMeister
    return state==nil or type(state)=="table" and state.doNotReequip~=true
 end}
PZSurvivorToolkit.ActionQueuePolicy={isCarriedContainer=function(value) return value.carried end}
PZSurvivorToolkit.ActionQueueCraft={supports=function() return true end,supportsRecipeOutputPlacement=function() return true end}
local observer
PZSurvivorToolkit.ActionQueueLifecycle={registerObserver=function(_,value) observer=value;return true end}
PZSurvivorToolkit.BulkFood={isOpening=function(action) return action.bulkMeal==true end}
PZSurvivorToolkit.BulkActions={guardTransfer=function(value) value.guarded=true;return value end}
PZSurvivorToolkit.ActionQueueOperations={run=function(callback) return callback() end}
queue={queue={},toolkitOperationGeneration=0}
ISTimedActionQueue={queues={[actor]=queue},getTimedActionQueue=function() return queue end}
transfers={}
function ISTimedActionQueue.add(action) transfers[#transfers+1]=action end
ISInventoryTransferAction={new=function(_,player,value,src,dest)
 return {character=player,item=value,srcContainer=src,destContainer=dest}
end}
Events={}
for _,name in ipairs({'OnPlayerUpdate','OnServerCommand','OnClientCommand','OnDisconnect','OnPlayerDeath'}) do
 local callbacks={}
 Events[name]={Add=function(callback) callbacks[#callbacks+1]=callback end,
  fire=function(...) for _,callback in ipairs(callbacks) do callback(...) end end}
end
ISHandcraftAction={}
function ISHandcraftAction:start() self.started=true;self.craftStarted=true end
function ISHandcraftAction:serverStart() self.serverStarted=true end
local serial=100
function ISHandcraftAction:performRecipe()
 if self.fail then error('native-failure') end
 local data=self.logic:getRecipeData()
 for _,value in ipairs(data.consumed.values) do if not self.retainConsumed then move(value,nil) end end
 data.created.values={}
 for n=1,self.outputCount do
  serial=serial+1;data.created.values[n]=item(serial,'Base.Output',root)
 end
 if self.jar then serial=serial+1;jarProduced=item(serial,'Base.JarLid',root) end
 return 'native-result',nil,17
end
nativePerformForTest=ISHandcraftAction.performRecipe;nativeStartForTest=ISHandcraftAction.start;nativeServerStartForTest=ISHandcraftAction.serverStart
function makeAction(recipe,values,manual)
 local data={recipe=recipe,created=list(),consumed=list(values)}
 function data:getAllCreatedItems() return self.created end
 function data:getAllConsumedItems() return self.consumed end
 function data:getRecipe() return self.recipe end
 local action={character=actor,craftRecipe=recipe,items=list(values),outputCount=1,eatPercentage=0,
 logic={getRecipeData=function() return data end}}
 if manual then action.manualInputs=manual end
 setmetatable(action,{__index=ISHandcraftAction})
 -- The native action uses its class as the actual metatable.
 ISHandcraftAction.__index=ISHandcraftAction;setmetatable(action,ISHandcraftAction)
 return action,data
end
function tick() Events.OnPlayerUpdate.fire(actor) end
function setRole(c,s) client=c;server=s end
function setTrusted(value) trusted=value end
function advance(ms) now=now+ms end
function runAction(action)
 for _,value in ipairs(action.items.values) do move(value,root) end
 action:start();local result={action:performRecipe()};if observer then observer.finish(action,'complete',true) end;return unpack(result,1,3)
end
function sendServerCommand(_,module,command,args) message={module,command,args} end
clientMessages={}
function sendClientCommand(owner,module,command,args) assert(owner==actorForLookup,'wrong client command actor');clientMessages[#clientMessages+1]={module,command,args} end
function registerModule(name,value) modules[name]=value end
'''


class RecipeOutputPlacementTests(unittest.TestCase):
    def setUp(self, server=False, cook_order=None):
        self.lua = LuaRuntime(unpack_returned_tuples=True)
        self.lua.execute(SETUP)
        if server:
            self.lua.globals().setRole(False, True)
        if cook_order == 'before':
            self.install_project_cook()
        receipts = self.lua.execute((LUA / 'shared/PZSurvivorToolkit/RecipeOutputReceipts.lua').read_text())
        self.lua.globals().registerModule('PZSurvivorToolkit/RecipeOutputReceipts', receipts)
        self.outputs = self.lua.execute((LUA / 'client/PZSurvivorToolkit/ActionQueueRecipeOutputs.lua').read_text())
        self.lua.globals().registerModule('PZSurvivorToolkit/ActionQueueRecipeOutputs', self.outputs)
        if cook_order == 'after':
            self.install_project_cook()

    def install_project_cook(self):
        path = os.environ.get('PZ_PROJECT_COOK_FROZEN_SOURCE')
        if not path:
            self.skipTest('PZ_PROJECT_COOK_FROZEN_SOURCE is required for reviewed delegate source checks')
        source = Path(path).read_text()
        a, b = 1, 0
        for unit in ''.join(line + '\n' for line in source.splitlines()):
            a = (a + ord(unit)) % 65521
            b = (b + a) % 65521
        self.assertEqual(3756381974, b * 65536 + a)
        start = source.index('local PJCK_HANDCRAFT_NET_MARKER')
        end = source.index('\nPJCK_installEvolvedActionHook()', start)
        self.lua.execute("markedCalls=0;PJCK_FrozenCooking={isEnabled=function() return true end,withHandcraftAction=function(action,callback) markedCalls=markedCalls+1;return callback() end}")
        chunk = '\n' * source[:start].count('\n') + source[start:end] + '\nPJCK_installHandcraftActionHooks()'
        self.lua.execute(chunk, name='@PJCK_FrozenCooking.lua')

    def run_lua(self, source):
        self.lua.execute(source)

    def test_exact_results_leave_decoy_and_preserve_native_returns(self):
        self.run_lua('''
local source=item(1,'Base.Input',bag)
local action=makeAction(recipe('UnpackBoxOfAdhesiveBandages',true),{source})
PZSurvivorToolkit.ActionQueueRecipeOutputs.capture(action)
local decoy=item(99,'Base.Output',root)
local a,b,c=runAction(action);assert(a=='native-result' and b==nil and c==17)
tick();assert(#transfers==1 and transfers[1].guarded and transfers[1].destContainer==bag)
assert(transfers[1].item~=decoy and root.entries[99]==decoy)
tick();assert(#transfers==1)
''')

    def test_defaults_independent_options_and_opt_out(self):
        for opening, dismantle, name, expected in [(False, True, 'UnpackBoxOfAdhesiveBandages', 0),
                                                 (True, False, 'DismantlePowerBar', 0),
                                                 (False, True, 'DismantlePowerBar', 1)]:
            with self.subTest(name=name, opening=opening, dismantle=dismantle):
                self.setUp()
                self.lua.globals().openingOption = opening
                self.lua.globals().dismantleOption = dismantle
                self.run_lua(f"local action=makeAction(recipe('{name}',true),{{item(1,'Base.Input',bag)}});"
                             "PZSurvivorToolkit.ActionQueueRecipeOutputs.capture(action);runAction(action);tick();"
                             f"assert(#transfers=={expected})")
        self.setUp()
        self.run_lua("actor.modData.P4TidyUpMeister={doNotReequip=true};local action=makeAction(recipe('UnpackBoxOfAdhesiveBandages',true),{item(1,'Base.Input',bag)});PZSurvivorToolkit.ActionQueueRecipeOutputs.capture(action);runAction(action);tick();assert(#transfers==0)")

    def test_mixed_origins_root_sources_and_foreign_ownership(self):
        self.run_lua('''
local r=recipe('DismantleComposite',false,{input(),input()})
local a,b=item(1,'Base.A',bag),item(2,'Base.B',bag2)
local action=makeAction(r,{a,b},{[0]=list({a}),[1]=list({b})})
PZSurvivorToolkit.ActionQueueRecipeOutputs.capture(action);runAction(action);tick();assert(#transfers==0)
local rooted=makeAction(recipe('DismantlePowerBar'),{item(3,'Base.Input',root)})
PZSurvivorToolkit.ActionQueueRecipeOutputs.capture(rooted);runAction(rooted);tick();assert(#transfers==0)
local owned,data=makeAction(recipe('DismantlePowerBar'),{item(4,'Base.Input',bag)})
PZSurvivorToolkit.ActionQueueRecipeOutputs.capture(owned);runAction(owned)
local foreign=container(false);move(data.created:get(0),foreign)
tick();advance(31000);tick();assert(#transfers==0 and data.created:get(0):getContainer()==foreign)
''')

    def test_fixed_storage_rechecks_access_before_network_start_and_local_write(self):
        for change in ('here.reachable=false', 'actor.unlocked=false', 'box.room=false',
                       'box.parent={}', 'cellSquare={}', 'box.allowed=false',
                       'setRole(true,false);safehouseAllowed=false'):
            with self.subTest(change=change):
                self.setUp()
                self.run_lua("ISBaseTimedAction={};ISTransferAction={};ISDrinkFluidAction={};ISEatFoodAction={};"
                             "registerModule('PZSurvivorToolkit/ActionQueueWeights', {})")
                self.run_lua((LUA / 'client/PZSurvivorToolkit/ActionQueueItemEditAdapters.lua').read_text())
                self.run_lua('''
local box=container(false)
local square={getX=function() return 1 end,getY=function() return 0 end,getZ=function() return 0 end}
local here={reachable=true,canReachTo=function(self,other) return self.reachable and other==square end}
local cellSquare=square
getCell=function() return {getGridSquare=function() return cellSquare end} end
actor.unlocked=true
function actor:getCurrentSquare() return here end
function actor:canAccessContainer(container) return self.unlocked and container==box end
local safehouseAllowed=true
SafeHouse={isSafehouseAllowLoot=function() return safehouseAllowed end}
box.parent={};box.allowed=true
function box:getParent() return self.parent end
function box:getSourceGrid() return square end
function box:isItemAllowed() return self.allowed end
function root:isRemoveItemAllowed() return true end
PZSurvivorToolkit.ActionQueueItemEditAdapters.worldContainer=function(c) if c==box then return {c} end end
local action,data=makeAction(recipe('UnpackBoxOfAdhesiveBandages',true),{item(1,'Base.Input',box)})
action.outputCount=2
local constructor=ISInventoryTransferAction.new
ISInventoryTransferAction.new=function(...)
    local transfer=constructor(...)
    function transfer:start() self.submitted=not self.dontAdd end
    function transfer:transferItem(value) move(value,self.destContainer) end
    return transfer
end
local outputs=PZSurvivorToolkit.ActionQueueRecipeOutputs
outputs.capture(action)
runAction(action);tick()
assert(#transfers==2 and transfers[1].item==data.created:get(0))
transfers[1]:start()
assert(transfers[1].submitted)
''' + change + '''
transfers[1]:transferItem(data.created:get(0))
transfers[2]:start()
assert(not transfers[2].submitted)
assert(data.created:get(0):getContainer()==root and data.created:get(1):getContainer()==root)
tick();assert(#transfers==2, 'skipped transfers cannot reappear')
''')

    def test_replica_wait_and_ambiguous_host_receipts(self):
        self.run_lua('''
setRole(true,false)
local action=makeAction(recipe('DismantlePowerBar'),{item(1,'Base.Input',bag)})
PZSurvivorToolkit.ActionQueueRecipeOutputs.capture(action);move(action.items:get(0),root);action:start()
move(action.items:get(0),nil)
local args={onlineID=1,watchID=1,recipe='Base.DismantlePowerBar',consumed={{id=1,fullType='Base.Input'}},outputs={{id=90,fullType='Base.Output'}}}
Events.OnServerCommand.fire('PZSurvivorToolkitRecipes','Created',args);tick();assert(#transfers==0)
local replica=item(90,'Base.Output',root);tick();assert(#transfers==1 and transfers[1].item==replica)
Events.OnServerCommand.fire('PZSurvivorToolkitRecipes','Created',args);tick();assert(#transfers==1)
''')
        self.setUp()
        self.run_lua('''
setRole(true,false)
local source=item(1,'Base.Input',bag)
local a=makeAction(recipe('DismantlePowerBar'),{source})
local b=makeAction(recipe('DismantlePowerBar'),{source})
PZSurvivorToolkit.ActionQueueRecipeOutputs.capture(a);PZSurvivorToolkit.ActionQueueRecipeOutputs.capture(b)
move(source,root);a:start();b:start();move(source,nil);item(90,'Base.Output',root)
Events.OnServerCommand.fire('PZSurvivorToolkitRecipes','Created',{onlineID=1,watchID=1,recipe='Base.DismantlePowerBar',consumed={{id=1,fullType='Base.Input'}},outputs={{id=90,fullType='Base.Output'}}})
tick();assert(#transfers==1)
''')

    def test_meal_capacity_source_loss_and_unproved_pickup(self):
        for change in ('action.bulkMeal=true', 'bag.room=false', 'bag.carried=false',
                       'openingOption=false', 'actor.modData.P4TidyUpMeister={doNotReequip=true}',
                       'queue.toolkitOperationGeneration=1'):
            with self.subTest(change=change):
                self.setUp()
                self.run_lua("local action=makeAction(recipe('UnpackBoxOfAdhesiveBandages',true),{item(1,'Base.Input',bag)});PZSurvivorToolkit.ActionQueueRecipeOutputs.capture(action);runAction(action);" + change + ";tick();assert(#transfers==0)")
        self.setUp()
        self.run_lua("local action=makeAction(recipe('UnpackBoxOfAdhesiveBandages',true),{item(1,'Base.Input',bag)});PZSurvivorToolkit.ActionQueueRecipeOutputs.capture(action);action:start();action:performRecipe();tick();assert(#transfers==0)")

    def test_native_errors_and_unknown_sources_remain_native(self):
        self.run_lua("local action=makeAction(recipe('DismantlePowerBar'),{item(1,'Base.Input',bag)});action.fail=true;local ok,error=pcall(function() runAction(action) end);assert(not ok and error:find('native%-failure'));tick();assert(#transfers==0)")
        self.setUp()
        self.run_lua("setTrusted(false);local action=makeAction(recipe('DismantlePowerBar'),{item(1,'Base.Input',bag)});PZSurvivorToolkit.ActionQueueRecipeOutputs.capture(action);assert(runAction(action)=='native-result');tick();assert(#transfers==0)")


    def test_changed_public_callback_does_not_acquire_outputs(self):
        self.run_lua('''
local action=makeAction(recipe('DismantlePowerBar'),{item(1,'Base.Input',bag)})
PZSurvivorToolkit.ActionQueueRecipeOutputs.capture(action)
local before=ISHandcraftAction.performRecipe
ISHandcraftAction.performRecipe=function(...) return before(...) end
assert(not PZSurvivorToolkit.RecipeOutputReceipts.supported())
assert(runAction(action)=='native-result')
tick();assert(#transfers==0)
''')

    def test_untracked_authority_emits_nothing(self):
        self.setUp(server=True)
        self.run_lua("local action=makeAction(recipe('DismantlePowerBar'),{item(1,'Base.Input',root)});runAction(action);assert(message==nil)")

    def test_authority_requires_owned_exact_opt_in_and_consumes_watch(self):
        self.setUp(server=True)
        self.run_lua('''
local action=makeAction(recipe('DismantlePowerBar'),{item(1,'Base.Input',root)})
local args={watchID=7,recipe='Base.DismantlePowerBar',consumed={{id=1,fullType='Base.Input'}}}
Events.OnClientCommand.fire('PZSurvivorToolkitRecipes','Watch',actor,args)
runAction(action);assert(message and message[3].watchID==7 and #message[3].outputs==1)
message=nil
Events.OnClientCommand.fire('PZSurvivorToolkitRecipes','Watch',actor,args)
-- Repeating a watch after actual consumption cannot arm another transaction.
local nextAction=makeAction(recipe('DismantlePowerBar'),{item(2,'Base.Input',root)})
runAction(nextAction);assert(message==nil)
local foreign=container(false)
local unowned=makeAction(recipe('DismantlePowerBar'),{item(3,'Base.Input',foreign)})
Events.OnClientCommand.fire('PZSurvivorToolkitRecipes','Watch',actor,{watchID=8,recipe='Base.DismantlePowerBar',consumed={{id=3,fullType='Base.Input'}}})
runAction(unowned);assert(message==nil)
''')
        self.setUp(server=True)
        self.run_lua('''
local action=makeAction(recipe('DismantlePowerBar'),{item(1,'Base.Input',root)})
for id=1,2 do Events.OnClientCommand.fire('PZSurvivorToolkitRecipes','Watch',actor,{watchID=id,recipe='Base.DismantlePowerBar',consumed={{id=1,fullType='Base.Input'}}}) end
runAction(action);assert(message==nil)
''')

    def test_abandoned_queued_captures_do_not_fill_active_quota(self):
        self.run_lua('''
for n=1,100 do
 local abandoned=makeAction(recipe('DismantlePowerBar'),{item(n,'Base.Input',bag)})
 PZSurvivorToolkit.ActionQueueRecipeOutputs.capture(abandoned)
 -- Removed without start, stop or finish; no module-owned active record.
end
local action=makeAction(recipe('DismantlePowerBar'),{item(1000,'Base.Input',bag)})
PZSurvivorToolkit.ActionQueueRecipeOutputs.capture(action);runAction(action);tick();assert(#transfers==1)
''')

    def test_never_started_captures_send_no_authority_subscriptions(self):
        self.run_lua('''
setRole(true,false)
local source=item(1,'Base.Input',bag)
for n=1,100 do
 local removed=makeAction(recipe('DismantlePowerBar'),{source})
 PZSurvivorToolkit.ActionQueueRecipeOutputs.capture(removed)
end
assert(#clientMessages==0)
local action=makeAction(recipe('DismantlePowerBar'),{source})
PZSurvivorToolkit.ActionQueueRecipeOutputs.capture(action)
assert(#clientMessages==0)
move(source,root);action:start()
assert(#clientMessages==1 and clientMessages[1][2]=='Watch' and clientMessages[1][3].consumed[1].id==1)
''')

    def test_abandoned_server_watches_do_not_starve_players_and_disconnect_clears(self):
        self.setUp(server=True)
        self.run_lua('''
local source=item(1,'Base.Input',root)
for id=1,100 do
 Events.OnClientCommand.fire('PZSurvivorToolkitRecipes','Watch',actor,
  {watchID=id,recipe='Base.Abandoned'..id,consumed={{id=1,fullType='Base.Input'}}})
end
Events.OnClientCommand.fire('PZSurvivorToolkitRecipes','Watch',actor,
 {watchID=101,recipe='Base.DismantlePowerBar',consumed={{id=1,fullType='Base.Input'}}})
local action=makeAction(recipe('DismantlePowerBar'),{source});runAction(action)
assert(message and message[3].watchID==101);message=nil
local nextSource=item(2,'Base.Input',root)
Events.OnClientCommand.fire('PZSurvivorToolkitRecipes','Watch',actor,
 {watchID=102,recipe='Base.DismantlePowerBar',consumed={{id=2,fullType='Base.Input'}}})
Events.OnDisconnect.fire()
runAction(makeAction(recipe('DismantlePowerBar'),{nextSource}));assert(message==nil)
local lastSource=item(3,'Base.Input',root)
Events.OnClientCommand.fire('PZSurvivorToolkitRecipes','Watch',actor,
 {watchID=103,recipe='Base.DismantlePowerBar',consumed={{id=3,fullType='Base.Input'}}})
runAction(makeAction(recipe('DismantlePowerBar'),{lastSource}));assert(message and message[3].watchID==103)
''')

    def test_reviewed_project_cook_load_orders_preserve_unmarked_delegates(self):
        for order in ('before', 'after'):
            with self.subTest(order=order):
                self.setUp(cook_order=order)
                self.run_lua('''
assert(PZSurvivorToolkit.RecipeOutputReceipts.supported())
local action=makeAction(recipe('DismantlePowerBar'),{item(1,'Base.Input',bag)})
PZSurvivorToolkit.ActionQueueRecipeOutputs.capture(action)
local a,b,c=runAction(action);tick()
assert(a=='native-result' and b==nil and c==17 and #transfers==1 and markedCalls==0)
assert(PZSurvivorToolkit.ActionQueueRecipeOutputs.diagnostics(action).native.phase=='emitted')
local marked=makeAction(recipe('DismantlePowerBar'),{item(2,'Base.Input',bag)})
PZSurvivorToolkit.ActionQueueRecipeOutputs.capture(marked);marked.pjckAllowFrozenCooking=true
assert(runAction(marked)=='native-result');tick()
assert(#transfers==1 and markedCalls==2)
assert(PZSurvivorToolkit.ActionQueueRecipeOutputs.diagnostics(marked).reason=='marked-frozen-cooking')
''')

    def test_real_craft_snapshot_allows_only_reviewed_late_recipe_methods(self):
        for order in ('before', 'after'):
            with self.subTest(order=order):
                self.setUp(cook_order='before' if order == 'before' else None)
                self.run_lua("ISFixAction={Type='ISFixAction'};ISCraftAction={Type='ISCraftAction'};ISFixVehiclePartAction={Type='ISFixVehiclePartAction'};ISHandcraftAction.Type='ISHandcraftAction'")
                self.lua.execute((LUA / 'client/PZSurvivorToolkit/ActionQueueCraft.lua').read_text())
                if order == 'after':
                    self.install_project_cook()
                self.run_lua('''
local craft=PZSurvivorToolkit.ActionQueueCraft
local action=makeAction(recipe('DismantlePowerBar'),{item(1,'Base.Input',bag)})
assert(craft.supportsRecipeOutputPlacement(action))
if PJCK_FrozenCooking._originalHandcraftStart~=nativeStartForTest then assert(not craft.supports(action)) end
PZSurvivorToolkit.ActionQueueRecipeOutputs.capture(action)
assert(PZSurvivorToolkit.ActionQueueRecipeOutputs.diagnostics(action).stage=='captured')
runAction(action);tick();assert(#transfers==1)
local marked=makeAction(recipe('DismantlePowerBar'),{item(2,'Base.Input',bag)})
marked.pjckAllowFrozenCooking=true
if PJCK_FrozenCooking._originalHandcraftStart==nativeStartForTest then
 -- Cook loaded before our wrapper/snapshot, so its already-reviewed native
 -- methods still match; output capture separately refuses the marked path.
else assert(not craft.supports(marked) and not craft.supportsRecipeOutputPlacement(marked)) end
local saved=ISHandcraftAction.start
ISHandcraftAction.start=function(value) return saved(value) end
assert(not craft.supports(action) and not craft.supportsRecipeOutputPlacement(action))
''')

    def test_host_watch_uses_action_actor_without_global_alias(self):
        self.run_lua('''
setRole(true,false)
local source=item(1,'Base.Input',bag)
local action=makeAction(recipe('DismantlePowerBar'),{source})
PZSurvivorToolkit.ActionQueueRecipeOutputs.capture(action)
move(source,root);actor=nil;action:start()
assert(#clientMessages==1 and clientMessages[1][2]=='Watch')
''')

    def test_item_count_accepts_whole_multi_use_donor_and_rejects_retained_original(self):
        self.run_lua('''
local wholeInput=input();function wholeInput:isItemCount() return true end
local source=item(1,'Base.Input',bag);function source:getCurrentUses() return 40 end
local action=makeAction(recipe('DismantleWholeItem',false,{wholeInput}),{source})
local neighbor=item(99,'Base.Input',root)
PZSurvivorToolkit.ActionQueueRecipeOutputs.capture(action)
runAction(action);tick();assert(#transfers==1 and root:getItemById(1)==nil and root:getItemById(99)==neighbor)
local partialSource=item(2,'Base.Input',bag);function partialSource:getCurrentUses() return 40 end
local partial=makeAction(recipe('DismantleUses',false),{partialSource})
PZSurvivorToolkit.ActionQueueRecipeOutputs.capture(partial)
assert(PZSurvivorToolkit.ActionQueueRecipeOutputs.diagnostics(partial).reason=='selected-input-contract')
runAction(partial);tick();assert(#transfers==1)
local retainedSource=item(3,'Base.Input',bag);function retainedSource:getCurrentUses() return 40 end
local retained=makeAction(recipe('DismantleWholeItem',false,{wholeInput}),{retainedSource});retained.retainConsumed=true
PZSurvivorToolkit.ActionQueueRecipeOutputs.capture(retained)
runAction(retained);tick()
assert(#transfers==1 and root:getItemById(3)==retainedSource)
assert(PZSurvivorToolkit.ActionQueueRecipeOutputs.diagnostics(retained).native.detail=='receipt-rejected')
''')

    def test_installed_kahlua_executes_native_action_and_real_delegate_metadata(self):
        game, cook, jdk = (os.environ.get(name) for name in ('PZ_GAME', 'PZ_PROJECT_COOK_FROZEN_SOURCE', 'PZ_JDK'))
        if not all((game, cook, jdk)):
            self.skipTest('PZ_GAME, PZ_PROJECT_COOK_FROZEN_SOURCE and PZ_JDK are required for installed Kahlua execution')
        game, jdk = Path(game), Path(jdk)
        cook_source = Path(cook).read_text()
        start = cook_source.index('local PJCK_HANDCRAFT_NET_MARKER')
        end = cook_source.index('\nPJCK_installEvolvedActionHook()', start)
        cook_chunk = '\n' * cook_source[:start].count('\n') + cook_source[start:end] + '\nPJCK_installHandcraftActionHooks()'
        setup = SETUP
        a = setup.index('function getFilenameOfClosure')
        b = setup.index('local trusted=true', a)
        setup = setup[:a] + 'getFirstLineOfClosure=NativeFirstLineOfClosure;getFilenameOfClosure=NativeFilenameOfClosure\n' + setup[b:]
        engine = r'''
local oldList=list
function list(values)
 local value=oldList(values)
 function value:add(item) self.values[#self.values+1]=item end
 function value:contains(item) for _,entry in ipairs(self.values) do if entry==item then return true end end;return false end
 return value
end
local oldItem=item
function item(...)
 local value=oldItem(...);value.modData={}
 function value:setJobDelta() end
 function value:setJobType() end
 function value:getModData() return self.modData end
 return value
end
local oldRecipe=recipe
function recipe(...)
 local value=oldRecipe(...)
 function value:getTranslationName() return self.name end
 function value:getTags() return list() end
 return value
end
ISBaseTimedAction={derive=function(self,name)
 local value={Type=name};value.__index=value;return setmetatable(value,{__index=self})
end,setOverrideHandModels=function() end}
showDebugInfoInChat=function() end
local oldMake=makeAction
function makeAction(...)
 local action,data=oldMake(...)
 function data:luaCallOnCreate() end
 function data:processDestroyAndUsedItems() for _,value in ipairs(self.consumed.values) do move(value,nil) end end
 return action,data
end
local activeAction,outputSerial=nil,5000
HandcraftLogic={new=function()
 local logic=activeAction.logic
 function logic:setContainers() end
 function logic:setRecipe() end
 function logic:setTargetVariableInputRatio() end
 function logic:getModelHandOne() end
 function logic:getModelHandTwo() end
 function logic:performCurrentRecipe()
  self:getRecipeData().created.values={}
  for n=1,activeAction.outputCount do
   outputSerial=outputSerial+1
   self:getRecipeData().created:add(item(outputSerial,'Base.Output',root))
  end
  return true
 end
 function logic:getCreatedOutputItems(destination)
  for _,value in ipairs(self:getRecipeData().created.values) do destination:add(value) end
 end
 return logic
end}
ArrayList={new=function() return list() end}
Actions={addOrDropItem=function(owner,value) assert(owner==actor);assert(value:getContainer()==root) end}
local proof=require('PZSurvivorToolkit/SourceProof')
local oldClosure=proof.closure
proof.closure=function(callback,filename)
 if filename=='ISHandcraftAction.lua' or filename=='PJCK_FrozenCooking.lua' then
  local name=NativeFilenameOfClosure(callback)
  return type(name)=='string' and name:match('([^/]+)$')==filename
 end
 return oldClosure(callback,filename)
end
function installedRun(action)
 activeAction=action
 for _,value in ipairs(action.items.values) do move(value,root) end
 action:start();action:performRecipe()
end
ISFixAction={Type='ISFixAction'};ISCraftAction={Type='ISCraftAction'};ISFixVehiclePartAction={Type='ISFixVehiclePartAction'}
'''
        native = game / 'media/lua/shared/Entity/TimedActions/ISHandcraftAction.lua'
        native_load = f"assert(loadfile({json.dumps(str(native))}))()\n"
        cook_load = "PJCK_FrozenCooking={isEnabled=function() return true end,withHandcraftAction=function(action,callback) return callback() end}\n" + f"assert(loadstring({json.dumps(cook_chunk)}, '@PJCK_FrozenCooking.lua'))()\n"
        receipts_load = f"registerModule('PZSurvivorToolkit/RecipeOutputReceipts',assert(loadfile({json.dumps(str(LUA / 'shared/PZSurvivorToolkit/RecipeOutputReceipts.lua'))}))())\n"
        outputs_load = f"registerModule('PZSurvivorToolkit/ActionQueueRecipeOutputs',assert(loadfile({json.dumps(str(LUA / 'client/PZSurvivorToolkit/ActionQueueRecipeOutputs.lua'))}))())\n"
        craft_load = f"assert(loadfile({json.dumps(str(LUA / 'client/PZSurvivorToolkit/ActionQueueCraft.lua'))}))()\n"
        check = r'''
assert(NativeFirstLineOfClosure(PJCK_FrozenCooking._originalHandcraftServerStart)==72)
assert(PZSurvivorToolkit.RecipeOutputReceipts.supported())
local action=makeAction(recipe('DismantlePowerBar'),{item(1,'Base.Input',bag)})
assert(PZSurvivorToolkit.ActionQueueCraft.supportsRecipeOutputPlacement(action))
PZSurvivorToolkit.ActionQueueRecipeOutputs.capture(action)
assert(PZSurvivorToolkit.ActionQueueRecipeOutputs.diagnostics(action).stage=='captured')
installedRun(action);tick()
local state=PZSurvivorToolkit.ActionQueueRecipeOutputs.diagnostics(action)
assert(state.native.phase=='emitted' and #transfers==1)
assert(transfers[1].destContainer==bag and transfers[1].item:getFullType()=='Base.Output')
'''
        with tempfile.TemporaryDirectory(prefix='pz-recipe-contract-') as directory:
            temporary = Path(directory)
            fixtures = []
            for order in ('before', 'after'):
                fixture = temporary / f'{order}.lua'
                parts = [setup, engine, native_load]
                if order == 'before':
                    parts.append(cook_load)
                parts.extend((receipts_load, outputs_load, craft_load))
                if order == 'after':
                    parts.append(cook_load)
                parts.append(check)
                fixture.write_text('\n'.join(parts))
                fixtures.append(str(fixture))
            classpath = str(game / 'projectzomboid.jar')
            subprocess.run([str(jdk / 'bin/javac'), '-cp', classpath, '-d', str(temporary), str(ROOT / 'tests/RecipeOutputContractChecks.java')], check=True, capture_output=True, text=True)
            result = subprocess.run([str(jdk / 'bin/java'), '-cp', os.pathsep.join((str(temporary), classpath)), 'RecipeOutputContractChecks', str(game), *fixtures], check=True, capture_output=True, text=True)
            self.assertEqual(2, result.stdout.count('RECIPE_OUTPUT_STOCK_KAHLUA_CONTRACT_PASS'))

    def test_stock_jar_requires_exact_lid_bridge_and_closes_on_native_failure(self):
        game = os.environ.get('PZ_GAME')
        if not game:
            self.skipTest('PZ_GAME is required for the stock jar recipe source pin')
        source = (Path(game) / 'media/scripts/generated/recipes/recipes_jarring.txt').read_text()
        start = source.index('craftRecipe OpenJarOfFood')
        end = source.index('{', start) + 1
        depth = 1
        while depth:
            depth += (source[end] == '{') - (source[end] == '}')
            end += 1
        self.lua.globals().jarRecipeBody = source[start:end]
        self.run_lua('''
closed=0
function toolkitRecipeOnCreate() return 'RecipeCodeOnCreate.applyLidCondition' end
function toolkitBeginJarLidReceipt(data,owner) return {data=data,owner=owner} end
function toolkitFinishJarLidReceipt(handle) assert(handle.owner==actor);closed=closed+1;return jarProduced end
local function jarRecipe()
 local value=recipe('OpenJarOfFood')
 value.inputs.values[1].isItemCount=function() return true end
 function value:getLoadedScriptBodies() return list({'pz-vanilla',jarRecipeBody}) end
 function value:getScriptLines() return list({'OnCreate = RecipeCodeOnCreate.applyLidCondition,'}) end
 return value
end
local source=item(1,'Base.JarFood',bag)
function source:getCurrentUses() return 40 end
function source.script:isItemType(kind) return kind==ItemType.FOOD end
local action,data=makeAction(jarRecipe(),{source});action.jar=true
local decoy=item(90,'Base.JarLid',root)
PZSurvivorToolkit.ActionQueueRecipeOutputs.capture(action);runAction(action);tick()
assert(closed==1 and #transfers==2 and transfers[2].item==jarProduced and root.entries[90]==decoy)
assert(root:getItemById(1)==nil,'whole forty-use physical jar remained')
local failed=makeAction(jarRecipe(),{item(2,'Base.JarFood',bag)});failed.jar=true;failed.fail=true
PZSurvivorToolkit.ActionQueueRecipeOutputs.capture(failed)
assert(not pcall(function() runAction(failed) end));assert(closed==2)
-- A bridge failure cannot leave a half-proven food-only placement.
jarProduced=nil
function toolkitFinishJarLidReceipt() closed=closed+1;return nil end
local unsupported=makeAction(jarRecipe(),{item(3,'Base.JarFood',bag)})
PZSurvivorToolkit.ActionQueueRecipeOutputs.capture(unsupported);runAction(unsupported);tick()
assert(#transfers==2)
''')


if __name__ == '__main__':
    unittest.main()
