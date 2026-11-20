"""Ground restoration stays bound to the menu's physical paid input."""
import unittest
from lupa.lua51 import LuaRuntime
from tests.test_recipe_output_placement import LUA, SETUP

GROUND = r'''
local observer
PZSurvivorToolkit.ActionQueueLifecycle.registerObserver=function(_,value) floorObserver=value;return true end
floor=container(false);function floor:getType() return 'floor' end
ISInventoryPage={GetFloorContainer=function() return floor end}
square={reachable=true,objects={}}
function square:getWorldObjects() return {contains=function(_,v) return self.objects[v]==true end} end
source=item(1,'Base.Input',floor)
function source:getWorldItem() return self.world end
function source:getWorldXRotation() return 11 end
function source:getWorldYRotation() return 22 end
function source:getWorldZRotation() return 33 end
world={item=source,square=square,offX=.2,offY=.3,offZ=.1};source.world=world;square.objects[world]=true
function world:getSquare() return self.square end
function world:getOffX() return self.offX end
function world:getOffY() return self.offY end
function world:getOffZ() return self.offZ end
watchCalls=0
local floorAPI={reachable=function(_,sq) return sq.reachable end,
 pose=function(_,value,w)
  if w~=world or value~=source or not square.objects[w] then return end
  return {square=square,offX=w.offX,offY=w.offY,offZ=w.offZ,rx=11,ry=22,rz=33}
 end,
 watch=function()
  watchCalls=watchCalls+1
  if watchError then error('watch-error') end
  if isClient() then return 7 end
 end}
registerModule('PZSurvivorToolkit/RecipeFloorAuthority',floorAPI)
registerModule('PZSurvivorToolkit/RecipeOutputFloorPlacement',{new=function(_,who,value,sq,x,y,z,rz,rx,ry,ticket)
 local placement={Type='PZSurvivorToolkitReturnRecipeOutput',character=who,item=value,sq=sq,
  xoffset=x,yoffset=y,zoffset=z,rotation=rz,rotationX=rx,rotationY=ry,floorWatch=ticket}
 function placement:isValid() return self.sq.reachable end
 return placement
end})
PZSurvivorToolkit.ActionQueuePolicy.matchesCleanupPickupBinding=function(action) return action.native==true end
PZSurvivorToolkit.ActionQueueSettlement={captureEffect=function(action) return action.native and {} end,
 confirmEffect=function() return true end}
function pickupAction()
 return {Type='ISInventoryTransferAction',character=actor,item=source,srcContainer=floor,destContainer=root,
 native=true,queueList={{items={source}}}}
end
function paidPickup(pickup)
 assert(floorObserver.begin(pickup,'perform'))
 move(source,root);square.objects[world]=nil;source.world=nil
 floorObserver.finish(pickup,'perform',true)
end
function floorCraft()
 local recipe=recipe('UnpackBoxOfAdhesiveBandages',true)
 local outputs=PZSurvivorToolkit.ActionQueueRecipeOutputs
 local entry=outputs.floorRecipeEntry(source,recipe,0,false,0)
 assert(entry)
 local action,pickup
 local a,b,c=outputs.runFloorRecipe(entry,function()
  pickup=pickupAction();outputs.observeFloorPickup(pickup)
  action=makeAction(recipe,{source});outputs.capture(action)
  return 'native',nil,5
 end)
 assert(a=='native' and b==nil and c==5)
 return action,pickup
end
'''

class RecipeFloorTests(unittest.TestCase):
    def setUp(self):
        self.lua = LuaRuntime(unpack_returned_tuples=True)
        self.lua.execute(SETUP)
        self.lua.execute(GROUND)
        receipts = self.lua.execute((LUA / 'shared/PZSurvivorToolkit/RecipeOutputReceipts.lua').read_text())
        self.lua.globals().registerModule('PZSurvivorToolkit/RecipeOutputReceipts', receipts)
        self.lua.execute((LUA / 'client/PZSurvivorToolkit/ActionQueueRecipeOutputs.lua').read_text())

    def test_paid_exact_output_uses_pose_and_leaves_decoy(self):
        self.lua.execute('''
local action,pickup=floorCraft();paidPickup(pickup)
local decoy=item(99,'Base.Output',root)
runAction(action);tick()
assert(#transfers==1 and transfers[1].item~=decoy and transfers[1].sq==square)
assert(transfers[1].xoffset==.2 and transfers[1].rotationX==11 and transfers[1].rotation==33)
assert(watchCalls==1)
''')

    def test_moved_physical_source_and_unpaid_pickup_remain_in_root(self):
        for mutation in ["world.offX=.8", "pickup.native=false"]:
            with self.subTest(mutation=mutation):
                self.setUp()
                self.lua.execute("local action,pickup=floorCraft();" + mutation + '''
assert(not floorObserver.begin(pickup,'perform'))
move(source,root);square.objects[world]=nil;source.world=nil
runAction(action);tick();assert(#transfers==0)
''')

    def test_source_reach_loss_and_disabled_option_decline(self):
        self.lua.execute('''
openingOption=false
assert(not PZSurvivorToolkit.ActionQueueRecipeOutputs.floorRecipeEntry(source,recipe('UnpackBoxOfAdhesiveBandages',true),0,false,0))
assert(watchCalls==0)
openingOption=true
local action,pickup=floorCraft();paidPickup(pickup);runAction(action)
square.reachable=false;tick();assert(#transfers==0)
''')

    def test_watch_error_keeps_native_returns_and_does_not_leak_scope(self):
        self.lua.execute('''
local outputs=PZSurvivorToolkit.ActionQueueRecipeOutputs
local recipe=recipe('UnpackBoxOfAdhesiveBandages',true)
local entry=outputs.floorRecipeEntry(source,recipe,0,false,0)
watchError=true
local a,b,c=outputs.runFloorRecipe(entry,function() return 4,nil,9 end)
assert(a==4 and b==nil and c==9)
watchError=false
local action=makeAction(recipe,{source});outputs.capture(action)
runAction(action);tick();assert(#transfers==0)
''')

    def test_host_requires_authority_echo_for_exact_recipe_watch(self):
        for echo in [None, 8, 7]:
            with self.subTest(echo=echo):
                self.setUp()
                self.lua.execute("setRole(true,false);isItemTransactionDone=function() return true end;isItemTransactionRejected=function() return false end")
                self.lua.globals().authorityEcho = echo
                self.lua.execute('''
local action,pickup=floorCraft();pickup.transactionId=31;paidPickup(pickup)
runAction(action)
assert(#clientMessages==1 and clientMessages[1][2]=='Watch')
local watch=clientMessages[1][3]
assert(watch.floorWatch==7)
local outputs=action.logic:getRecipeData():getAllCreatedItems()
local args={onlineID=1,watchID=watch.watchID,recipe=watch.recipe,consumed=watch.consumed,
 outputs={{id=outputs:get(0):getID(),fullType=outputs:get(0):getFullType()}},floorWatch=authorityEcho}
Events.OnServerCommand.fire('PZSurvivorToolkitRecipes','Created',args);tick()
local state=PZSurvivorToolkit.ActionQueueRecipeOutputs.diagnostics(action)
if authorityEcho==7 then assert(#transfers==1 and transfers[1].floorWatch==7)
else assert(#transfers==0 and state.reason=='floor-authority-unavailable') end
''')

    def test_callback_error_closes_scope_and_unrelated_pickup_never_arms(self):
        self.lua.execute('''
local outputs=PZSurvivorToolkit.ActionQueueRecipeOutputs
local pickup=pickupAction();outputs.observeFloorPickup(pickup)
assert(watchCalls==0)
local recipe=recipe('UnpackBoxOfAdhesiveBandages',true)
local entry=outputs.floorRecipeEntry(source,recipe,0,false,0)
assert(not pcall(outputs.runFloorRecipe,entry,function() error('native-failure') end))
outputs.observeFloorPickup(pickup)
local action=makeAction(recipe,{source});outputs.capture(action)
runAction(action);tick();assert(#transfers==0)
''')

PLACEMENT_ENGINE = r'''
local modules={}
function require(name) return modules[name] end
local client,server=false,false
function isClient() return client end
function isServer() return server end
function getClassSimpleName(item) return item.class end
function constant(value) return function() return value end end
ISBaseTimedAction={}
function ISBaseTimedAction:derive(name)
 local class={Type=name};class.__index=class;return setmetatable(class,{__index=self})
end
function ISBaseTimedAction:new(character) return setmetatable({character=character},self) end
CharacterTrait={DEXTROUS='d',ALL_THUMBS='t'}
actor={isDead=constant(false),isEquipped=constant(false),isTimedActionInstant=constant(false),
 hasTrait=constant(false),isWearingAwkwardGloves=constant(false)}
root={entries={}}
function root:getItemWithID(id) return self.entries[id] end
function root:contains(item) return self.entries[item:getID()]==item end
function root:containsID(id) return self.entries[id]~=nil end
function root:Remove(item) self.entries[item:getID()]=nil;item.location=nil end
actor.getInventory=constant(root)
square={weight=0,reachable=true,placed={}}
actor.getCurrentSquare=constant(square)
function square:isAdjacentTo(other) return self==other end
function square:isBlockedTo() return false end
function square:getTotalWeightOfItemsOnFloor() return self.weight end
function square:AddWorldInventoryItem(item,x,y,z)
 local world={x=x,y=y,z=z}
 function world:setOffX(v) self.x=v end
 function world:setOffY(v) self.y=v end
 function world:setOffZ(v) self.z=v end
 function world:setExtendedPlacement(v) self.extended=v end
 function world:setIgnoreRemoveSandbox(v) self.persistent=v end
 function world:transmitCompleteItemToClients() self.transmitted=true end
 item.world=world;self.placed[#self.placed+1]=item
 return item
end
local function newItem(id,class)
 local item={id=id,class=class,location=root,getUnequippedWeight=constant(1),getActualWeight=constant(1),
 isFavorite=constant(false),getFullType=constant('Base.Output')}
 function item:getID() return self.id end
 function item:getContainer() return self.location end
 function item:getWorldItem() return self.world end
 function item:setWorldXRotation(v) self.rx=v end
 function item:setWorldYRotation(v) self.ry=v end
 function item:setWorldZRotation(v) self.rz=v end
 root.entries[id]=item;return item
end
function sendRemoveItemFromContainer(container,item) assert(container==root);item.removed=true end
permission=nil;claimCalls=0
canonical={offX=.21,offY=.32,offZ=.13,rx=10,ry=20,rz=30}
modules['PZSurvivorToolkit/RecipeFloorAuthority']={reachable=function(_,sq) return sq==square and sq.reachable end,
 claim=function(who,item,sq,consume,ticket)
  claimCalls=claimCalls+1
  if who~=actor or sq~=square or permission~=item or ticket~=7 then return end
  if consume then permission=nil end
  return canonical
 end}
function checkPlacement(Placement)
 local item=newItem(1,'Food')
 local action=Placement:new(actor,item,square,.2,.3,.1,33,11,22,nil)
 assert(action.Type=='PZSurvivorToolkitReturnRecipeOutput' and action:isValid())
 assert(action:complete() and root.entries[1]==nil and item.removed)
 assert(item.world.x==.2 and item.world.y==.3 and item.world.z==.1)
 assert(item.rx==11 and item.ry==22 and item.rz==33 and item.world.transmitted)
 assert(item.world.extended==false and item.world.persistent==true)
 assert(not action:complete())
 local radio=newItem(2,'Radio');assert(not Placement:new(actor,radio,square,.2,.3,.1,0,0,0):isValid())
 local heavy=newItem(3,'ComboItem');square.weight=50
 assert(not Placement:new(actor,heavy,square,.2,.3,.1,0,0,0):complete());assert(root.entries[3]==heavy)
 square.weight=0;client=true
 assert(not Placement:new(actor,heavy,square,.2,.3,.1,0,0,0):isValid())
 assert(Placement:new(actor,heavy,square,.2,.3,.1,0,0,0,7):isValid())
 client=false;server=true
 local authority=Placement:new(actor,heavy,square,.9,.8,.7,3,2,1,7)
 assert(not authority:isValid());permission=heavy
 assert(authority:isValid() and authority.xoffset==canonical.offX and authority.rotation==canonical.rz)
 assert(authority:complete() and heavy.world.x==canonical.offX and heavy.rx==canonical.rx)
 assert(permission==nil and not authority:complete())
 local foreign=newItem(4,'ComboItem');permission=foreign;square.reachable=false
 assert(not Placement:new(actor,foreign,square,.2,.3,.1,0,0,0,7):complete())
 assert(permission==foreign and root.entries[4]==foreign)
end
'''

class NativeRecipeFloorPlacementTests(unittest.TestCase):
    def test_installed_drop_shared_commit_and_kahlua_authority(self):
        import json
        import os
        from pathlib import Path
        import subprocess
        import tempfile
        game, jdk = os.environ.get('PZ_GAME'), os.environ.get('PZ_JDK')
        if not game or not jdk:
            self.skipTest('PZ_GAME and PZ_JDK are required for installed native drop execution')
        game, jdk = Path(game), Path(jdk)
        parts = [PLACEMENT_ENGINE]
        for name, path in [
            ('TimedActions/ISDropWorldItemAction', game / 'media/lua/shared/TimedActions/ISDropWorldItemAction.lua'),
            ('PZSurvivorToolkit/FloorBookPlacement', LUA / 'shared/PZSurvivorToolkit/FloorBookPlacement.lua'),
            ('PZSurvivorToolkit/RecipeOutputFloorPlacement', LUA / 'shared/PZSurvivorToolkit/RecipeOutputFloorPlacement.lua'),
        ]:
            parts.append('modules[' + json.dumps(name) + ']=assert(loadstring(' + json.dumps(path.read_text()) + '))()')
        parts.append("checkPlacement(modules['PZSurvivorToolkit/RecipeOutputFloorPlacement'])")
        source='\n'.join(parts)
        LuaRuntime().execute(source)
        with tempfile.TemporaryDirectory(prefix='recipe-floor-') as tmp:
            temporary=Path(tmp)
            fixture=temporary / 'floor.lua'
            fixture.write_text(source)
            root=LUA.parents[3]
            classpath=str(game / 'projectzomboid.jar')
            subprocess.run([str(jdk / 'bin/javac'), '-cp', classpath, '-d', str(temporary), str(root / 'tests/RecipeOutputContractChecks.java')], check=True, capture_output=True, text=True)
            result=subprocess.run([str(jdk / 'bin/java'), '-cp', os.pathsep.join((str(temporary),classpath)), 'RecipeOutputContractChecks',str(game),str(fixture)], check=True,capture_output=True,text=True)
            self.assertIn('RECIPE_OUTPUT_STOCK_KAHLUA_CONTRACT_PASS',result.stdout)
