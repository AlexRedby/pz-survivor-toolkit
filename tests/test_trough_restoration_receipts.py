"""Reject lost fluid, substituted troughs and restoration after a partial stop."""
from copy import deepcopy
import os
from pathlib import Path
import unittest

from tools.queue_checks.adapters import trough_restoration_verifier as trough

ROOT = Path(__file__).resolve().parents[1]


def fixture(stopped=False, host=False):
    case = 'animal-trough-stop' if stopped else 'animal-trough'
    at = dict(x=9, y=20, z=0)
    ids = dict(case=case, host=host, actor=0, bagId=1, primaryId=2, secondaryId=3,
               tailId=4, toolId=5, trough=dict(at=at, marker=5, sprite='location_farm_accesories_01_14', units=.5))
    before = dict(case=case, primary=2, secondary=3, worn=True, tool=5, type='Base.WaterBottle',
                  condition=10, jobDelta=0, source='root', amount=1, water=True, tailAmount=1,
                  trough=dict(at=at, marker=5, sprite=ids['trough']['sprite'], capacity=50, amount=49.5,
                              water=True, food=0, animals=0))
    ids['baseline'] = deepcopy(before)
    running = deepcopy(before); running.update(primary=5, jobDelta=.2, amount=.9)
    running['trough']['amount'] = 49.6
    final = deepcopy(before); final.update(primary=5 if stopped else 2, amount=.9 if stopped else .5,
                                         tailAmount=1 if stopped else 0)
    final['trough']['amount'] = 49.6 if stopped else 50
    row = dict(case=case, before=before, after=deepcopy(final), authority=dict(deepcopy(final), authority=True),
               producer=trough.PRODUCER, bodyType='ISAddFluidFromItemAction', bodyProgress=True,
               bodyItemId=5, expectedBodyItemId=5, usedTool=5, usedTarget=True,
               bodyHands=dict(primary=5, secondary=3), bodyDuration=42, nativeRef='native-trough',
               nativeMethodsUnchanged=True, editor=True, editorTicks=2, nativePlan=dict(start=1, ending=.5, units=.5),
               running=running, tailProgress=not stopped, diagnostics=dict(blocked=[], transfers=[]),
               menu=dict(exact=True, javaBuilder=True, root=True, worldobjects=True, inputId=5, target=at, marker=5,
                         source='media/lua/client/PZSurvivorToolkit/ActionQueueTroughRestoration.lua'))
    if stopped:
        row.update(stoppedByPlayer=True, stopDelta=.2, beforeStop=deepcopy(running))
    else:
        row['beforeTail'] = dict(deepcopy(final), tailAmount=1)
    if host:
        record = dict(kind='ISAddFluidFromItemAction', transaction=1, token='00000000-0000-0000-0000-000000000001')
        terminal = 'canceled' if stopped else 'completed'
        row.update(troughReceipt=record, troughTerminal=False if stopped else terminal,
                   troughReceipts=[dict(record, protocol=1, player=0, state=state) for state in ('started', terminal)])
    return ids, row


class TroughReceipts(unittest.TestCase):
    def test_native_root_vessel_completion_and_partial_stop_sp_and_host(self):
        for stopped in (False, True):
            for host in (False, True):
                ids, row = fixture(stopped, host)
                self.assertEqual([], trough.seed_errors(ids))
                self.assertEqual([], trough.result_errors(ids, row['authority'], authority=True))
                self.assertEqual([], trough.result_errors(ids, dict(row['after'], authority=False), authority=False))
                self.assertEqual([], trough.evidence_errors(row, ids, {}))

    def test_running_host_packets_may_arrive_independently_but_stop_must_balance(self):
        ids, row = fixture(False, True)
        row['running']['amount'] = 1
        self.assertEqual([], trough.evidence_errors(row, ids, {}))
        ids, row = fixture(True, True)
        row['beforeStop']['amount'] = 1
        self.assertTrue(trough.evidence_errors(row, ids, {}))
        row['beforeStop']['amount'] = .9
        row['running']['trough']['amount'] = 49.5
        self.assertEqual([], trough.evidence_errors(row, ids, {}))

    def test_native_adjust_max_time_preserves_the_constructor_duration_floor(self):
        for stopped in (False, True):
            ids, row = fixture(stopped)
            row['bodyDuration'] = 42.00433588027954
            self.assertEqual([], trough.evidence_errors(row, ids, {}))
            for invalid in (1, 41.99, float('nan'), float('inf'), True):
                row['bodyDuration'] = invalid
                self.assertTrue(trough.evidence_errors(row, ids, {}))

    def test_completion_requires_both_conserved_endpoints_and_prior_grip(self):
        ids, row = fixture()
        for edit in (lambda r: r.update(amount=1),
                     lambda r: r['trough'].update(amount=49.5),
                     lambda r: r.update(amount=.4),
                     lambda r: r['trough'].update(amount=50.1),
                     lambda r: r.update(primary=5),
                     lambda r: r.update(secondary=5),
                     lambda r: r.update(source='bag'),
                     lambda r: r.update(water=False),
                     lambda r: r['trough'].update(water=False),
                     lambda r: r['trough'].update(marker=999),
                     lambda r: r['trough'].update(food=1),
                     lambda r: r.update(amount=float('nan'))):
            changed = deepcopy(row['authority']); edit(changed)
            self.assertTrue(trough.result_errors(ids, changed, authority=True))

    def test_partial_stop_retains_actual_debit_and_grip_without_replay(self):
        ids, row = fixture(True, True)
        for edit in (lambda r: r.update(primary=2),
                     lambda r: r.update(source='bag'),
                     lambda r: r.update(amount=1),
                     lambda r: r.update(amount=.5),
                     lambda r: r['trough'].update(amount=50),
                     lambda r: r.update(tailAmount=0)):
            changed = deepcopy(row['authority']); edit(changed)
            self.assertTrue(trough.result_errors(ids, changed, authority=True))
        for edit in (lambda r: r.update(tailProgress=True),
                     lambda r: r.update(stopDelta=.9),
                     lambda r: r['beforeStop'].update(amount=1),
                     lambda r: r['after'].update(amount=.95),
                     lambda r: r['troughReceipts'][-1].update(state='completed'),
                     lambda r: r['troughReceipts'][-1].update(token='foreign'),
                     lambda r: r['diagnostics']['transfers'].append(dict(itemId=5))):
            changed = deepcopy(row); edit(changed)
            self.assertTrue(trough.evidence_errors(changed, ids, {}))
        # An in-flight Host animation update may pay more before server stop.
        row['after']['amount'] = row['authority']['amount'] = .85
        row['after']['trough']['amount'] = row['authority']['trough']['amount'] = 49.65
        self.assertEqual([], trough.evidence_errors(row, ids, {}))
        self.assertEqual([], trough.result_errors(ids, row['authority'], authority=True))

    def test_java_menu_exact_target_native_plan_and_body_are_required(self):
        ids, row = fixture()
        for edit in (lambda r: r['menu'].update(javaBuilder=False),
                     lambda r: r['menu'].update(root=False),
                     lambda r: r['menu'].update(inputId=999),
                     lambda r: r['menu'].update(marker=999),
                     lambda r: r['menu'].update(worldobjects=False),
                     lambda r: r['nativePlan'].update(units=1),
                     lambda r: r.update(bodyDuration=1),
                     lambda r: r.update(bodyProgress=False),
                     lambda r: r.update(usedTarget=False),
                     lambda r: r.update(nativeMethodsUnchanged=False),
                     lambda r: r['diagnostics'].update(blocked=[dict(itemId=5)])):
            changed = deepcopy(row); edit(changed)
            self.assertTrue(trough.evidence_errors(changed, ids, {}))

    def test_missing_or_malformed_receipts_cannot_pass(self):
        ids, row = fixture(False, True)
        for key in ('toolId', 'baseline', 'trough', 'actor'):
            bad = deepcopy(ids); bad.pop(key)
            self.assertTrue(trough.seed_errors(bad))
        for key in ('amount', 'trough', 'source', 'authority'):
            bad = deepcopy(row['authority']); bad.pop(key)
            self.assertTrue(trough.result_errors(ids, bad, authority=True))
        for key in ('menu', 'running', 'nativePlan', 'bodyProgress', 'beforeTail', 'troughReceipt', 'troughReceipts'):
            bad = deepcopy(row); bad.pop(key)
            self.assertTrue(trough.evidence_errors(bad, ids, {}))
        row['beforeTail']['tailAmount'] = .998
        self.assertEqual([], trough.evidence_errors(row, ids, {}))


@unittest.skipUnless(os.environ.get('PZ_GAME'), 'Set PZ_GAME for the installed-source queue regression')
class TroughNativeSources(unittest.TestCase):
    def test_native_completion_stop_and_later_explicit_intent(self):
        from lupa.lua51 import LuaRuntime
        lua = LuaRuntime(unpack_returned_tuples=True)
        lua.globals().ProjectRoot = str(ROOT)
        lua.globals().NativeActionRoot = str(Path(os.environ['PZ_GAME']) / 'media/lua')
        lua.execute(NATIVE_QUEUE_CHECK)


# Actual stock producer and action, actual SourceProof, shared Toolkit queue and
# restoration pipeline. Java fluid storage/transport and UI are boundary doubles.
NATIVE_QUEUE_CHECK = r'''
local create=assert(loadfile(ProjectRoot..'/tests/support/borrowing_composition.lua'))()
local function fixture(client,options)
 options=options or {}
 local f=create(client,{p4=false,carried=true,queue=options.editor~=false,
  beforeQueueLoad=function(e,native,nativeFunction)
   e.triggerEvent=function()end;e.sendEquip=function()end
   nativeFunction('client/ISUI/ISWorldObjectContextMenu.lua','function ISWorldObjectContextMenu.transferIfNeeded(')
   nativeFunction('client/ISUI/ISWorldObjectContextMenu.lua','ISWorldObjectContextMenu.equip = function(')
   nativeFunction('client/ISUI/ISWorldObjectContextMenu.lua','ISWorldObjectContextMenu.onAddFluidFromItem = function(')
   nativeFunction('client/ISUI/ISInventoryPaneContextMenu.lua','ISInventoryPaneContextMenu.wearItem = function(')
   native('shared/TimedActions/ISAddFluidFromItemAction.lua')
  end})
 local e,p=f.env,f.player
 e.ISMoveableSpriteProps={}
 e.require('PZSurvivorToolkit/ActionQueueTidyIntent')
 e.require('PZSurvivorToolkit/ActionQueueWorldScrap')
 local module=e.require('PZSurvivorToolkit/ActionQueueTroughRestoration')
 local primary=f.tool(3401,'Base.Pen',f.inventory)
 local secondary=f.tool(3402,'Base.Pencil',f.inventory)
 local vessel=f.tool(3403,'Base.WaterBottle',f.inventory)
 p.primary,p.secondary=options.held and vessel or primary,secondary
 p.isEquipped=function(self,item)return self.primary==item or self.secondary==item end
 p.faceThisObject=function()end;p.getWornItems=function()return {size=function()return 0 end,contains=function()return false end}end
 e.luautils.walkAdjObject=function()return true end
 local source={amount=1};source.getAmount=function(self)return self.amount end
 vessel.getFluidContainer=function()return source end;vessel.canStoreWater=function()return true end
 vessel.getPourType=function()return 'Bottle'end;vessel.syncItemFields=function()end
 local destination={amount=49.5};local trough={class='IsoFeedingTrough'}
 trough.getFluidContainer=function()return destination end
 trough.getFluidAmount=function()return destination.amount end
 trough.getFluidCapacity=function()return 50 end
 trough.getObjectIndex=function()return 1 end;trough.getSquare=function()return f.origin end
 trough.canTransferFluidFrom=function(_,fluid)return fluid==source and fluid.amount>0 end
 trough.transferFluidFrom=function(_,fluid,amount)
  assert(fluid==source);source.amount=source.amount-amount;destination.amount=destination.amount+amount
  f.debit=(f.debit or 0)+amount
 end
 assert(module.install(),'source-backed trough installation failed')
 e.ISWorldObjectContextMenu.onAddFluidFromItem({trough},trough,vessel,p)
 local body
 for _,row in ipairs(f.queue.queue)do if row.Type=='ISAddFluidFromItemAction'then assert(not body);body=row end end
 assert(body and body.itemFrom==vessel and body.objectTo==trough and body.addUnits==.5,'native trough body missing')
 local function step()
  local row=assert(f.queue.current)
  if row.Type=='ISQueueActionsAction'then row:waitToStart();assert(not row:waitToStart(),'trough cleanup remained blocked')end
  if row~=body or not f.prestarted then
   f.start(row);if row==body then e.PZSurvivorToolkit.ActionQueueLifecycle.started(row)end
  end
  if row.Type=='ISQueueActionsAction'then row:update();if row.action.forced then f.dispatch(row,'perform')end;return end
  if client and row.Type~='ISWalkToTimedAction'then
   if not row.toolkitNativeTransaction then
    f.transaction=(f.transaction or 30)+1;row.toolkitNativeTransaction,row.toolkitNativeKind=f.transaction,row.Type
    f.acknowledge(row,'started')
   end
   assert(row:complete());f.acknowledge(row,'completed')
  end
  f.dispatch(row,'perform')
 end
 local function drain(untilAction)
  for _=1,60 do if not f.queue.current or f.queue.current==untilAction then return end;step()end
  error('native trough chain did not settle')
 end
 f.drain=drain;f.body=body;f.tool=vessel;f.primary=primary;f.secondary=secondary
 f.sourceFluid=source;f.destinationFluid=destination
 return f
end
for _,client in ipairs({false,true})do
 for _,editor in ipairs({false,true})do
  local f=fixture(client,{editor=editor});f.drain()
  assert(f.player.primary==f.primary and f.player.secondary==f.secondary and f.tool.container==f.inventory,
   'normal trough completion failed prior-grip/root restoration client='..tostring(client))
  assert(f.sourceFluid.amount==.5 and f.destinationFluid.amount==50 and f.debit==.5,'normal trough debit/credit replayed or lost')
 end
 local f=fixture(client);f.drain(f.body);f.start(f.body)
 f.env.PZSurvivorToolkit.ActionQueueLifecycle.started(f.body)
 if client then f.body.toolkitNativeTransaction,f.body.toolkitNativeKind=61,f.body.Type;f.acknowledge(f.body,'started')end
 f.body:updateAdd(.25)
 assert(f.sourceFluid.amount==.875 and f.destinationFluid.amount==49.625)
 f.body:forceStop();f.stop(f.body,client)
 if client then f.acknowledge(f.body,'canceled')end
 f.drain()
 assert(f.player.primary==f.tool and f.player.secondary==f.secondary and f.tool.container==f.inventory,'partial trough stop restored old grip')
 assert(f.sourceFluid.amount==.875 and f.destinationFluid.amount==49.625 and f.debit==.125,'partial trough debit was replayed/refunded')
 local explicit=fixture(client);explicit.drain(explicit.body)
 explicit.env.ISInventoryPaneContextMenu.OnPrimaryWeapon({explicit.tool},0)
 explicit.drain()
 assert(explicit.player.primary==explicit.tool and explicit.tool.container==explicit.inventory,'trough return overrode later explicit hand intent')
 local held=fixture(client,{held=true});held.drain()
 assert(held.player.primary==held.tool and held.tool.container==held.inventory,'already held trough vessel acquired a false return')
end
'''


if __name__ == '__main__':
    unittest.main()
