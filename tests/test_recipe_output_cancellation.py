"""Cancel-only ownership for guarded recipe returns, through real Policy/Controller."""
from pathlib import Path
import os
import json
import subprocess
import tempfile
import unittest
from lupa.lua51 import LuaRuntime

ROOT = Path(__file__).resolve().parents[1]

SETUP = r'''
local function storage(kind,parent)
 return {class='ItemContainer',getType=function() return kind end,getContainingItem=function()end,
  getParent=function()return parent end,getAcceptItemFunction=function()end,
  getItems=function()return {size=function()return 0 end}end,
  getCapacityWeight=function()return 0 end,getEffectiveCapacity=function()return 50 end}
end
f.player.class='IsoPlayer'
local root=f.player.inventory
for key,value in pairs(storage('none',f.player))do root[key]=value end
local destination=storage('crate',{class='IsoObject'})
local bulk=f.project('BulkActions')
local guardFixedTransfer,bindWaitingReturn,bindWaitingFloor=assert(loadstring(OwnedReturnFunctions,'@'..OwnedReturnFilename))()
f.project('ActionQueueLabels')
local controller=f.project('ActionQueue')
local function book(kind)return f.action(ISReadABook,{item=f.item(kind or 'Base.BookCarpentry1')})end
local function owned(token,item,target)
 item=item or f.item('Base.Output')
 target=target or destination
 local action=f.action(ISInventoryTransferAction,{item=item,srcContainer=root,destContainer=target,queueList={}})
 if token then action.toolkitQueueOperation=token end
 local record={actor=f.player,root=root,source=target}
 local wrappers=guardFixedTransfer(action,record,item)
 bulk.guardTransfer(action)
 bindWaitingReturn(action,record,item,wrappers)
 return action
end
local function contract(action)
 local result,source=policy.inspect(action)
 assert(result and source=='toolkit.recipe-output-return','owned pending return lost its cancel-only descriptor')
 assert(not policy.matchesNative(action) and result.edit==nil,'cancel permission acquired ordinary transfer credit')
 assert(result.knownInputs==false and result.unknownOutputs==true and result.interrupt=='finish-step')
 return result
end
'''


ACTIVE_SINGLE_CASE = r'''
local token={toolkitStarted=true}
local active,target,later=owned(token),owned(token),owned(token)
local native={isStarted=function()return true end,finished=function()return false end,isForceComplete=function()return false end}
active.started=true;active.action=native
local queue=f.queue(active,target,later)
assert(policy.inspect(active)==nil,'active guarded row unexpectedly acquired waiting permission')
contract(target);contract(later)
assert(not policy.evaluateCancel(queue,active).allowed,'waiting ownership granted active stop privilege')
local decision=policy.evaluateCancel(queue,target)
assert(decision.allowed and not decision.first and not decision.last,'single keep was widened to group cancellation')
assert(controller.cancel(queue,target))
assert(#queue.queue==2 and queue.queue[1]==active and queue.queue[2]==later)
assert(queue.current==active and active.action==native and active.started and not token.toolkitCancelled)
assert(policy.inspect(active)==nil and policy.matchesNative(later)==false)
'''


class RecipeOutputCancellationTests(unittest.TestCase):
    def setUp(self):
        game = os.environ.get('PZ_GAME')
        if not game:
            self.skipTest('PZ_GAME is required for native Policy/Controller cancellation checks')
        self.game = Path(game)
        policy_fixture = (ROOT / 'tests/test_action_queue_policy.lua').read_text()
        self.prefix = ("getFirstLineOfClosure=NativeFirstLineOfClosure or function(callback) return debug.getinfo(callback,'S').linedefined+1 end\n"
                       + policy_fixture[:policy_fixture.index('local head=f.action')])
        runtime = ROOT / 'PZSurvivorToolkit/42/media/lua/client/PZSurvivorToolkit/ActionQueueRecipeOutputs.lua'
        source = runtime.read_text()
        start = source.index('local waitingKey,')
        end = source.index('\nlocal function place(record)', start)
        self.functions = ("local Toolkit=PZSurvivorToolkit;local Proof=require 'PZSurvivorToolkit/SourceProof'\n"
                          "local function sourceAvailable() error('cancellation queried reach or ran a transfer') end\n"
                          + source[start:end] + '\nreturn guardFixedTransfer,bindWaitingReturn,bindWaitingFloor\n')
        self.filename = str(runtime)

    def execute(self, body):
        lua = LuaRuntime(unpack_returned_tuples=True)
        lua.globals().ProjectRoot = str(ROOT)
        lua.globals().NativeActionRoot = str(self.game / 'media/lua')
        lua.globals().OwnedReturnFunctions = self.functions
        lua.globals().OwnedReturnFilename = self.filename
        lua.execute(self.prefix + SETUP + body)

    def test_single_pending_return_can_be_cancelled_without_touching_neighbors(self):
        self.execute(r'''
local head,row=book(),owned()
local queue=f.queue(head,row)
contract(row)
assert(policy.evaluateCancel(queue,row).allowed)
assert(not policy.evaluateMove(queue,row,head).allowed,'cancel-only row acquired move permission')
local accepted,reason=controller.cancel(queue,row)
assert(accepted and reason==nil and #queue.queue==1 and queue.queue[1]==head)
assert(not row.started and not row.action)
''')

    def test_single_waiting_return_preserves_started_same_token_and_remaining_sibling(self):
        self.execute(ACTIVE_SINGLE_CASE)

    def test_floor_output_keep_preserves_neighbors_and_rechecks_ownership(self):
        self.execute(r'''
f.native('shared/TimedActions/ISDropWorldItemAction.lua')
local shared=ProjectRoot..'/PZSurvivorToolkit/42/media/lua/shared/PZSurvivorToolkit/'
local bookClass=dofile(shared..'FloorBookPlacement.lua')
local previous=require
require=function(name)
 if name=='PZSurvivorToolkit/FloorBookPlacement' then return bookClass end
 return previous(name)
end
local floorClass=dofile(shared..'RecipeOutputFloorPlacement.lua')
require=previous
local token={toolkitStarted=true}
local function floorRow()
 local item=f.item('Base.Bandaid')
 local action=f.action(floorClass,{item=item,sq=destination,toolkitQueueOperation=token,floorWatch=1})
 bindWaitingFloor(action,{actor=f.player,root=root},item)
 return action
end
local current,row,later=floorRow(),floorRow(),floorRow()
current.started=true;current.action={}
local queue=f.queue(current,row,later)
contract(row)
row.floorWatch=2
assert(not policy.inspect(row),'changed floor grant still owns the row')
row.floorWatch=1
assert(controller.cancel(queue,row))
assert(#queue.queue==2 and queue.queue[1]==current and queue.queue[2]==later and not token.toolkitCancelled)
''')

    def test_single_waiting_cancellation_rejects_unproved_surviving_suffix(self):
        suffixes = (
            "book('Base.BookMetalWelding1')",
            "owned(token,f.item('Base.Other'),storage('crate',{}))",
            "(function() local item=f.item('Base.Output');item.id=target.item:getID();return owned(token,item) end)()",
        )
        for suffix in suffixes:
            with self.subTest(suffix=suffix):
                self.execute("local token={toolkitStarted=true};local active,target=owned(token),owned(token);"
                             "active.started=true;active.action={};local suffix=" + suffix
                             + ";local queue=f.queue(active,target,suffix);contract(target);"
                             "assert(not policy.evaluateCancel(queue,target).allowed);"
                             "assert(not controller.cancel(queue,target));assert(#queue.queue==3 and not token.toolkitCancelled)")

    def test_group_pending_returns_cancel_together_without_resource_credit(self):
        self.execute(r'''
local token={}
local head,a,b,tail=book(),owned(token),owned(token),book('Base.BookMetalWelding1')
local queue=f.queue(head,a,b,tail)
contract(a);contract(b)
local decision=policy.evaluateCancel(queue,a,true)
assert(decision.allowed and decision.first==2 and decision.last==3)
assert(controller.cancelOperation(queue,a))
assert(token.toolkitCancelled and #queue.queue==2 and queue.queue[1]==head and queue.queue[2]==tail)
''')

    def test_ordinary_unowned_rows_do_no_receipt_metadata_work(self):
        self.execute(r'''
local head,row,tail=book(),owned(),book('Base.BookMetalWelding1')
local ordinary=f.action(ISInventoryTransferAction,{item=f.item('Base.Other'),srcContainer=root,destContainer=destination,queueList={}})
local behavior=PZSurvivorToolkit.ActionQueueDefinitions.entries['toolkit.recipe-output-return'].behavior
getFilenameOfClosure=function()error('unowned action performed receipt metadata')end
getFirstLineOfClosure=function()error('unowned action performed receipt metadata')end
assert(not behavior.matches(ordinary) and behavior.inspect(ordinary)==nil)
''')

    def test_started_row_acquires_no_active_stop_privilege(self):
        self.execute(r'''
local row=owned()
row.action={};row.started=true
local queue=f.queue(row,book())
assert(policy.inspect(row)==nil)
assert(not policy.evaluateCancel(queue,row).allowed)
assert(not policy.evaluateCancel(queue,row,true).allowed)
''')

    def test_installed_kahlua_raw_filter_and_real_active_sibling_policy(self):
        jdk = os.environ.get('PZ_JDK')
        if not jdk:
            self.skipTest('PZ_JDK is required for installed Kahlua cancellation execution')
        jdk = Path(jdk)
        functions = self.functions.replace(
            "local function sourceAvailable()",
            "local savedOwn=Proof.own;Proof.own=function(...) CandidateOwnReads=CandidateOwnReads+1;return savedOwn(...) end\nlocal function sourceAvailable()")
        body = ACTIVE_SINGLE_CASE + r'''
local row=owned()
contract(row)
local behavior=PZSurvivorToolkit.ActionQueueDefinitions.entries['toolkit.recipe-output-return'].behavior
local ordinary=f.action(ISInventoryTransferAction,{item=f.item('Base.Other'),srcContainer=root,destContainer=destination,queueList={}})
CandidateOwnReads=0
assert(not behavior.matches(ordinary) and CandidateOwnReads==0,'unowned candidate performed own scan')
local calls=0
local foreign=setmetatable({Type='ISInventoryTransferAction'},{__index=function()calls=calls+1;error('foreign index invoked')end})
assert(not behavior.matches(foreign) and CandidateOwnReads==0 and calls==0,'candidate invoked Lua index callback')
local marker,receipt
for key,value in pairs(row)do if type(key)=='table'then marker,receipt=key,value end end
assert(marker and receipt)
ISInventoryTransferAction[marker]=receipt
assert(rawget(ordinary,marker)==receipt,'installed Kahlua inheritance semantics changed')
assert(behavior.matches(ordinary) and CandidateOwnReads==0)
assert(behavior.inspect(ordinary)==nil and CandidateOwnReads>0,'inherited marker acquired own permission')
ISInventoryTransferAction[marker]=nil
local copied={};for key,value in pairs(row)do copied[key]=value end;setmetatable(copied,getmetatable(row))
assert(behavior.matches(copied) and behavior.inspect(copied)==nil,'copied marker acquired owner contract')
'''
        with tempfile.TemporaryDirectory(prefix='pz-output-cancel-kahlua-') as directory:
            temporary = Path(directory)
            prelude = ('CandidateOwnReads=0\nProjectRoot=' + json.dumps(str(ROOT))
                       + '\nNativeActionRoot=' + json.dumps(str(self.game / 'media/lua'))
                       + '\nOwnedReturnFunctions=' + json.dumps(functions)
                       + '\nOwnedReturnFilename=' + json.dumps(self.filename) + '\n')
            fixture = temporary / 'pending-return.lua'
            fixture.write_text(prelude + self.prefix + SETUP + body)
            classpath = str(self.game / 'projectzomboid.jar')
            subprocess.run([str(jdk / 'bin/javac'), '-cp', classpath, '-d', str(temporary),
                            str(ROOT / 'tests/RecipeOutputContractChecks.java')], check=True, capture_output=True, text=True)
            result = subprocess.run([str(jdk / 'bin/java'), '-cp', os.pathsep.join((str(temporary), classpath)),
                                     'RecipeOutputContractChecks', str(self.game), str(fixture)],
                                    check=True, capture_output=True, text=True)
            self.assertIn('RECIPE_OUTPUT_STOCK_KAHLUA_CONTRACT_PASS', result.stdout)

    def test_substitution_malformed_markers_and_copy_cannot_claim_ownership(self):
        changes = (
            "row.start=function()error('foreign start executed')end",
            "row.transferItem=function()error('foreign write executed')end",
            "row.forceCancel=function()error('foreign cancel executed')end",
            "row.onCompleteFunc=function()error('foreign completion executed')end",
            "row.onCancelFunc=function()error('foreign cancellation executed')end",
            "row.item=f.item('Base.Other')",
            "row.destContainer=storage('crate',{})",
            "row.toolkitTransferGuard.original=function()end",
            "ISInventoryTransferAction={}",
            "for key in pairs(row)do if type(key)=='table'then row[key]={}end end",
        )
        for change in changes:
            with self.subTest(change=change):
                self.execute("local row=owned();local queue=f.queue(book(),row,book());contract(row);" + change
                             + ";assert(policy.inspect(row)==nil);assert(not policy.evaluateCancel(queue,row).allowed)")
        self.execute(r'''
local original=owned()
local copied={};for key,value in pairs(original)do copied[key]=value end
setmetatable(copied,getmetatable(original))
local queue=f.queue(book(),copied,book())
assert(policy.inspect(copied)==nil and not policy.evaluateCancel(queue,copied).allowed)
-- A same-file wrapper marker with a different private challenge cannot own it.
for key in pairs(original)do if type(key)=='table'then copied[key]=function()error('foreign receipt executed')end end end
assert(policy.inspect(copied)==nil)
''')


if __name__ == '__main__':
    unittest.main()
