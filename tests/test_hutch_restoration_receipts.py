"""Hutch restoration requires exact native payment and authenticated success."""
import copy
import os
from pathlib import Path
import sys
import unittest

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / 'tools'))
from queue_checks.adapters import hutch_restoration_verifier as hutch

ROOT = Path(__file__).resolve().parents[1]


def fixture(case='animal-hutch', host=True):
    ids = dict(case=case, host=host, actor=10, bagId=1, primaryId=2, secondaryId=3,
               toolId=4, tailId=5, waterId=6, bleachId=7, hutch=dict(x=100, y=100, z=0, index=1))
    before = dict(case=case, hutch=ids['hutch'], dirt=6, primary=2, secondary=3, worn=True,
                  tool=4, type='Base.Mop', condition=10, jobDelta=0, source='bag', tailAmount=1,
                  water=dict(id=6, type='Base.WaterBottle', amount=.01 if case.endswith('water-short') else .1, root=True),
                  bleach=dict(id=7, type='Base.Bleach', amount=.002 if case.endswith('cleaner-short') else .02, root=True))
    ids['baseline'] = before
    result = copy.deepcopy(before)
    ticks = 0 if case.endswith('stop') else 1 if case.endswith('water-short') else 5 if case.endswith('cleaner-short') else 3
    result.update(authority=True, dirt=6 if ticks == 0 else 4 if case.endswith('water-short') else 0,
                  tailAmount=0 if hutch.expects_tail(ids) else 1)
    result['water']['amount'] = max(0, before['water']['amount'] - .01*ticks)
    result['bleach']['amount'] = max(0, before['bleach']['amount'] - .002*ticks)
    if not hutch.restored(ids):
        result.update(primary=4, source='root')
    running = copy.deepcopy(before); running.update(primary=4, source='root')
    stop = case.endswith('stop'); terminal = 'canceled' if stop else 'completed'
    outcome = False if stop else 'completed' if hutch.restored(ids) else 'unfinished'
    record = dict(kind='ISHutchCleanFloor', transaction=1, token='00000000-0000-0000-0000-000000000001')
    evidence = dict(producer='ISHutchUI.onCleanFloor', bodyType='ISHutchCleanFloor', before=before,
                    bodyProgress=True, usedTarget=True, usedTool=4, bodyItemId=4, expectedBodyItemId=4,
                    bodyDuration=125, nativeRef='native action', nativeMethodsUnchanged=True,
                    editor=True, editorTicks=2, bodyHands=dict(primary=4, secondary=3), running=running,
                    stoppedByPlayer=stop, tailProgress=hutch.expects_tail(ids),
                    menu=dict(exact=True, nativeUI=True, entrypoint='ISHutchUI.ShowWindow/roostParentPanel.birdPooCleanBtn',
                              source='/ActionQueueHutchRestoration.lua', inputId=4, waterId=6, bleachId=7),
                    diagnostics=dict(blocked=[], transfers=[dict(itemId=4, source='bag', destination='root', progress=True)]),
                    hutchReceipt=record, hutchTerminal=terminal, hutchOutcome=outcome,
                    hutchReceipts=[dict(record, protocol=1, player=10, state='started', hutchOutcome=False),
                                   dict(record, protocol=1, player=10, state=terminal, hutchOutcome=outcome)])
    if hutch.restored(ids):
        evidence['diagnostics']['transfers'].append(dict(itemId=4, source='root', destination='bag', progress=True))
    if hutch.expects_tail(ids):
        evidence['beforeTail'] = copy.deepcopy(result)
        evidence['beforeTail']['tailAmount'] = 1
    if stop:
        evidence.update(stopDelta=.01, beforeStop=copy.deepcopy(running))
    return ids, result, evidence


class HutchRestorationReceipts(unittest.TestCase):
    def test_exact_native_results_and_physical_returns(self):
        for host in (False, True):
            for case in hutch.CASES:
                with self.subTest(case=case, host=host):
                    ids, result, evidence = fixture(case, host)
                    self.assertEqual([], hutch.seed_errors(ids))
                    self.assertEqual([], hutch.result_errors(ids, result, authority=True))
                    self.assertEqual([], hutch.evidence_errors(evidence, ids, {}))
                    for mutate in (lambda row: row.update(dirt=3),
                                   lambda row: row['water'].update(amount=row['water']['amount']+.01),
                                   lambda row: row['bleach'].update(amount=row['bleach']['amount']+.002),
                                   lambda row: row.update(secondary=4),
                                   lambda row: row.update(primary=99),
                                   lambda row: row.update(source='other')):
                        changed = copy.deepcopy(result); mutate(changed)
                        self.assertTrue(hutch.result_errors(ids, changed, authority=True))

    def test_no_return_for_short_water_or_player_stop_and_bleach_runs_out_normally(self):
        for case in ('animal-hutch-stop', 'animal-hutch-water-short'):
            ids, result, _ = fixture(case)
            result.update(primary=ids['primaryId'], source='bag')
            self.assertTrue(hutch.result_errors(ids, result, authority=True))
        ids, result, _ = fixture('animal-hutch-cleaner-short')
        self.assertEqual(0, result['bleach']['amount'])
        result['water']['amount'] = .07
        self.assertTrue(hutch.result_errors(ids, result, authority=True))

    def test_wire_identity_and_native_outcome_may_not_be_forged(self):
        for case in hutch.CASES:
            ids, _, evidence = fixture(case)
            for mutate in (lambda row: row['hutchReceipts'][-1].update(transaction=99),
                           lambda row: row['hutchReceipts'][-1].update(hutchOutcome='unavailable'),
                           lambda row: row['hutchReceipts'].append(copy.deepcopy(row['hutchReceipts'][-1])),
                           lambda row: row.update(hutchOutcome='unavailable'),
                           lambda row: row['menu'].update(inputId=99),
                           lambda row: row['diagnostics']['transfers'].pop(0)):
                changed = copy.deepcopy(evidence); mutate(changed)
                self.assertTrue(hutch.evidence_errors(changed, ids, {}))

    def test_native_duration_adjustment_keeps_original_minimum(self):
        ids, _, evidence = fixture()
        for duration in (125, 125.1, 150):
            self.assertEqual([], hutch.evidence_errors(dict(evidence, bodyDuration=duration), ids, {}))
        for duration in (124.99, 1, 0, False, float('nan'), float('inf')):
            self.assertTrue(hutch.evidence_errors(dict(evidence, bodyDuration=duration), ids, {}))

    def test_nan_debits_and_duplicate_seed_identity_are_rejected(self):
        ids, result, _ = fixture()
        for key in ('water', 'bleach'):
            changed = copy.deepcopy(result); changed[key]['amount'] = float('nan')
            self.assertTrue(hutch.result_errors(ids, changed, authority=True))
        ids['waterId'] = ids['tailId']
        self.assertTrue(hutch.seed_errors(ids))

    def test_scoped_sp_endpoint_proof_and_manual_cancellation(self):
        from lupa.lua51 import LuaRuntime
        lua = LuaRuntime(unpack_returned_tuples=True)
        lua.globals().clientRoot = str(ROOT / 'PZSurvivorToolkit/42/media/lua/client')
        code = r'''
package.path=clientRoot..'/?.lua;'..package.path
local file=clientRoot..'/PZSurvivorToolkit/ActionQueueHutchRestoration.lua'
local function scenario(kind,manual,host)
 local captured,target,action,earned
 local waterAmount=kind=='short'and .01 or .1
 local bleachAmount=kind=='cleaner'and .002 or .02
 local mop={};function mop:isBroken()return false end;function mop:getID()return 4 end;function mop:getFullType()return'Base.Mop'end
 local function supply(amount)
  local fluid={amount=amount};function fluid:getAmount()return self.amount end;function fluid:isEmpty()return self.amount<=0 end
  local item={fluid=fluid};function item:getFluidContainer()return fluid end;return item
 end
 local water,bleach=supply(waterAmount),supply(bleachAmount)
 local inv={};function inv:getItemById(id)if id==4 then return mop end end
 function inv:getFirstWaterFluidSources()if not water.fluid:isEmpty()then return water end end
 function inv:getFirstTagEvalRecurse(tag,predicate)
  assert(tag==ItemTag.CLEAN_STAINS and type(predicate)=='function')
  assert(not predicate({isBroken=function()return true end})and predicate(mop))
  return mop
 end
 function mop:getContainer()return inv end
 local p={};function p:getInventory()return inv end;function p:getPrimaryHandItem()return mop end
 for _,method in ipairs({'isDead','isAsleep','isPlayerMoving','pressedMovement','pressedCancelAction'})do p[method]=function()return false end end
 local hutch={dirt=6};function hutch:getHutchDirt()return self.dirt end
 local queue={queue={}};ISTimedActionQueue={queues={[p]=queue}}
 function isClient()return host==true end;function isServer()return false end
 local event={Add=function()end};Events={OnMainMenuEnter=event}
 function getActivatedMods()return{contains=function()return false end}end
 ItemTag={CLEAN_STAINS='mop'}
 luautils={walkAdj=function()return true end};ISWorldObjectContextMenu={equip=function()end,transferIfNeeded=function()end}
 ISHutchUI={};ISHutchUI.__index=ISHutchUI
 local class={};class.__index=class;ISHutchCleanFloor=class
 for _,method in ipairs({'new','isValid','waitToStart','complete','animEvent','serverStart','getDuration','start','perform'})do class[method]=function()end end
 class.stop=function(a)earned=captured.normalStop(a,target,a.snapshot,queue)end
 class.forceStop=function(a)class.stop(a)end
 class.clean=function(a)
  if not a.water or a.water.fluid:isEmpty()then a.water=inv:getFirstWaterFluidSources();if not a.water then a:forceStop();return end end
  if hutch.dirt==0 then a:forceStop();return end
  local strength=bleach.fluid:isEmpty()and 1 or 2
  hutch.dirt=math.max(0,hutch.dirt-strength)
  a.water.fluid.amount=math.max(0,a.water.fluid.amount-.01)
  bleach.fluid.amount=math.max(0,bleach.fluid.amount-.002)
 end
 class.update=function(a)a:clean()end
 ISHutchUI.onCleanFloor=function(ui)
  action=setmetatable({character=p,hutch=hutch,mop=mop,water=water},class)
  queue.queue[1],queue.current=action,action
 end
 local proof={own=function(owner,key)return owner[key]end,closure=function()return true end,matches=function()return true end}
 function proof.captureBindings(specs)
  local entries={};for _,spec in ipairs(specs)do for _,key in ipairs(spec.keys)do entries[#entries+1]={spec.owner,key,spec.owner[key]}end end
  return function()for _,entry in ipairs(entries)do if entry[1][entry[2]]~=entry[3]then return false end end;return true end
 end
 package.loaded['PZSurvivorToolkit/SourceProof']=proof
 PZSurvivorToolkit={Settings={automaticRestoration=function()return true end},ActionQueueRestoration={prepareOwnHandIntent=function()return true end},
  ActionQueuePolicy={},ActionQueueAcknowledgements={hutchOutcome=function(a,receipt)return receipt end},ActionQueueWorldScrap={}}
 PZSurvivorToolkit.ActionQueueWorldScrap.animalCare=function(callback,actor,t,binding,...)
  captured,target=binding,t;t.binding=binding;return callback(...)
 end
 local module=dofile(file);module.install()
 ISHutchUI.onCleanFloor(setmetatable({chr=p,hutch=hutch},ISHutchUI))
 assert(captured and action,'binding absent')
 if kind=='identity' then
  local bag,policy={},PZSurvivorToolkit.ActionQueuePolicy
  policy.isOrdinaryTransfer=function(a)return not a.custom end
  policy.isCarriedContainer=function(src,actor)return src==bag and actor==p end
  local fetch={Type='ISInventoryTransferAction',item=mop,srcContainer=bag,destContainer=inv}
  local function accepts()return captured.preparation(fetch,target)=='gear'end
  assert(accepts())
  fetch.srcContainer={};assert(not accepts(),'foreign source admitted');fetch.srcContainer=bag
  fetch.destContainer=bag;assert(not accepts(),'non-root destination admitted');fetch.destContainer=inv
  fetch.custom=true;assert(not accepts(),'custom transfer admitted');fetch.custom=nil
  local equip={Type='ISEquipWeaponAction',item=mop,primary=true}
  assert(captured.preparation(equip,target)=='gear')
  for _,flag in ipairs({'twoHands','fromHotbar','alwaysTurnOn'})do
   equip[flag]=true;assert(not captured.preparation(equip,target),flag);equip[flag]=nil
  end
  -- Inventory, hand and action now agree on another instance of the same item.
  mop=setmetatable({},{__index=mop})
  fetch.item,action.mop=mop,mop
  assert(accepts()==host and (captured.observeStarted(action,target)~=nil)==host,'replica identity')
  mop.getContainer=function()return bag end
  assert(not captured.observeStarted(action,target),'nested item treated as root')
  mop.getContainer=nil
  mop.getFullType=function()return 'Base.Other'end
  assert(not accepts() and not captured.observeStarted(action,target),'same ID with different type admitted')
  return
 end
 action.snapshot=captured.observeStarted(action,target)
 local native={getTable=function()return action end,isStarted=function()return true end};action.action=native;action:start()
 if host then
  assert(captured.paid(action,target,action.snapshot,nil,'completed')==true)
  assert(captured.paid(action,target,action.snapshot,nil,'unfinished')==false)
  return
 end
 if manual=='early'then action:forceStop();assert(not earned,'manual early stop earned');return end
 if kind=='short'then action:update();action:update();assert(not earned and hutch.dirt==4,'water shortage earned');return end
 local ticks=kind=='cleaner'and 5 or 3
 for i=1,ticks do action:update()end
 assert(hutch.dirt==0,'native debit missing')
 if manual=='after'then action:forceStop();assert(not earned,'manual final-boundary stop earned');return end
 action:stop();assert(earned,'native last-debit invalid stop did not earn')
end
scenario('identity',nil,false);scenario('identity',nil,true)
scenario('normal');scenario('cleaner');scenario('short');scenario('normal','early');scenario('normal','after');scenario('normal',nil,true)
'''
        lua.execute(code)


@unittest.skipUnless(os.environ.get('PZ_GAME'), 'Set PZ_GAME for the installed-source queue regression')
class HutchNativeSources(unittest.TestCase):
    def test_borrowed_mop_native_stop_cleanup_and_interruptions(self):
        from lupa.lua51 import LuaRuntime
        lua = LuaRuntime(unpack_returned_tuples=True)
        lua.globals().ProjectRoot = str(ROOT)
        lua.globals().NativeActionRoot = str(Path(os.environ['PZ_GAME']) / 'media/lua')
        lua.execute(NATIVE_HUTCH_QUEUE_CHECK)


# Actual stock UI producer (including its private mop predicate), world-menu
# equip/transfer, hutch action, SourceProof and shared queue/borrowing pipeline.
# Java inventory, fluid storage and native stop/removal delivery are doubles.
NATIVE_HUTCH_QUEUE_CHECK = r'''
local create=assert(loadfile(ProjectRoot..'/tests/support/borrowing_composition.lua'))()
local function fixture(options)
 options=options or {}
 local f=create(false,{p4=false,carried=true,queue=options.editor~=false,
  beforeQueueLoad=function(e,native,nativeFunction)
   e.triggerEvent=function()end;e.sendEquip=function()end
   nativeFunction('client/ISUI/ISWorldObjectContextMenu.lua','function ISWorldObjectContextMenu.transferIfNeeded(')
   nativeFunction('client/ISUI/ISWorldObjectContextMenu.lua','ISWorldObjectContextMenu.equip = function(')
   nativeFunction('client/ISUI/ISInventoryPaneContextMenu.lua','ISInventoryPaneContextMenu.wearItem = function(')
   native('client/ISUI/ISPanelJoypad.lua')
   native('client/ISUI/ISCollapsableWindow.lua')
   native('client/ISUI/ISCollapsableWindowJoypad.lua')
   native('client/ISUI/ISUI3DModel.lua')
   -- Keep the real producer's private predicate, not a global stand-in.
   native('client/ISUI/Hutch/ISHutchUI.lua')
   native('shared/TimedActions/Animals/ISHutchCleanFloor.lua')
  end})
 local e,p=f.env,f.player
 e.ISMoveableSpriteProps={}
 e.require('PZSurvivorToolkit/ActionQueueTidyIntent')
 e.require('PZSurvivorToolkit/ActionQueueWorldScrap')
 local module=e.require('PZSurvivorToolkit/ActionQueueHutchRestoration')
 local primary=f.tool(3401,'Base.Pen',f.inventory)
 local secondary=f.tool(3402,'Base.Pencil',f.inventory)
 local mop=f.tool(3403,'Base.Mop',options.held and f.inventory or f.source)
 mop.class='HandWeapon';mop.getCategory=function()return'Weapon'end;mop.getCondition=function()return 3 end
 mop.isTwoHandWeapon=function()return true end;mop.getSwingAnim=function()return'Bat'end
 mop.hasTag=function(_,tag)return tag==e.ItemTag.CLEAN_STAINS end
 p.primary,p.secondary=options.held and mop or primary,secondary
 p.isEquipped=function(self,item)return self.primary==item or self.secondary==item end
 p.faceThisObject=function()end;p.getWornItems=function()return {size=function()return 0 end,contains=function()return false end}end
 p.SetVariable=function()end;p.setVariable=p.SetVariable
 p.reportEvent=function()end;p.playSound=function()return 1 end;p.stopOrTriggerSound=function()end
 e.luautils.walkAdj=function()return true end
 local function supply(amount)
  local fluid={amount=amount}
  fluid.getAmount=function(self)return self.amount end
  fluid.isEmpty=function(self)return self.amount<=0 end
  fluid.removeFluid=function(self,amount)self.amount=math.max(0,self.amount-amount)end
  local item={getFluidContainer=function()return fluid end,sendSyncEntity=function()end}
  return item,fluid
 end
 local water,w=supply(options.short and .01 or .1)
 local bleach,b=supply(options.cleaner and .002 or .02)
 f.inventory.getFirstTagEvalRecurse=function(_,tag,predicate)
  assert(tag==e.ItemTag.CLEAN_STAINS and type(predicate)=='function'and predicate(mop),'native mop selector invalid')
  return mop
 end
 f.inventory.getFirstWaterFluidSources=function()if not w:isEmpty()then return water end end
 f.inventory.getFirstCleaningFluidSources=function()if not b:isEmpty()then return bleach end end
 local hutch={class='IsoHutch',dirt=6,cleanCalls=0}
 hutch.getEntrySq=function()return f.origin end
 hutch.getHutchDirt=function(self)return self.dirt end
 hutch.setHutchDirt=function(self,value)self.dirt=value;self.cleanCalls=self.cleanCalls+1 end
 hutch.sync=function()end
 module.install()
 local proof=e.require('PZSurvivorToolkit/SourceProof')
 assert(proof.closure(e.ISHutchUI.onCleanFloor,'ActionQueueHutchRestoration.lua'),'hutch adapter installation failed')
 e.ISHutchUI.onCleanFloor(setmetatable({chr=p,hutch=hutch},e.ISHutchUI))
 local body
 for _,row in ipairs(f.queue.queue)do if row.Type=='ISHutchCleanFloor'then assert(not body);body=row end end
 assert(body and body.hutch==hutch and body.mop==mop and body.water==water and body.bleach==bleach and body.maxTime==125,'native hutch body differs')
 local function step()
  local row=assert(f.queue.current)
  if row.Type=='ISQueueActionsAction'then row:waitToStart();assert(not row:waitToStart(),'hutch cleanup remained blocked')end
  f.start(row)
  if row==body then e.PZSurvivorToolkit.ActionQueueLifecycle.started(row);f.prestarted=true;return end
  if row.Type=='ISQueueActionsAction'then row:update();if row.action.forced then f.dispatch(row,'perform')end;return end
  f.dispatch(row,'perform')
 end
 local function drain(untilAction)
  for _=1,60 do if not f.queue.current or f.queue.current==untilAction then return end;step()end
  error('native hutch chain did not settle')
 end
 f.drain=drain;f.body=body;f.tool=mop;f.primary=primary;f.secondary=secondary
 f.water=w;f.bleach=b;f.hutch=hutch
 return f
end
for _,editor in ipairs({false,true})do
 local f=fixture({editor=editor});f.drain(f.body)
 assert(f.player.primary==f.tool and f.player.secondary==f.secondary and f.tool.container==f.inventory,'native prep did not take exact mop into primary')
 f.start(f.body);f.env.PZSurvivorToolkit.ActionQueueLifecycle.started(f.body)
 for tick=1,60 do f.body:update()end
 assert(f.hutch.dirt==0 and f.hutch.cleanCalls==3,'stock native doses differ')
 assert(not f.body:isValid()and not f.body.action.stopped,'last native debit did not invalidate hutch naturally')
 f.dispatch(f.body,'stop');f.remove(f.body);f.queue:tick();f.drain()
 assert(f.tool.container==f.source and f.player.primary==f.primary and f.player.secondary==f.secondary,'SP last-debit stop lost earned mop/source/hands restoration')
 assert(math.abs(f.water.amount-.07)<.00001 and math.abs(f.bleach.amount-.014)<.00001,'native debit replayed during cleanup')
end

local function begin(f)
 f.drain(f.body);f.start(f.body)
 f.env.PZSurvivorToolkit.ActionQueueLifecycle.started(f.body)
 assert(f.player.primary==f.tool and f.tool.container==f.inventory,'hutch prep did not remain paid at body start')
end
local function naturallyStopped(f)
 assert(not f.body:isValid(),'expected native last-debit isValid rejection')
 -- Model Java's stop dispatch and native removal, rather than forceStop:
 -- explicit forceStop is a player cancellation and must revoke the proof.
 f.dispatch(f.body,'stop');f.remove(f.body);f.queue:tick();f.drain()
end
for _,editor in ipairs({false,true})do
 local cleaner=fixture({editor=editor,cleaner=true});begin(cleaner)
 for _=1,100 do cleaner.body:update()end
 naturallyStopped(cleaner)
 assert(cleaner.hutch.dirt==0 and cleaner.hutch.cleanCalls==5 and cleaner.bleach.amount==0
  and math.abs(cleaner.water.amount-.05)<.00001,'bleach depletion failed native ordinary cleaning')
 assert(cleaner.tool.container==cleaner.source and cleaner.player.primary==cleaner.primary
  and cleaner.player.secondary==cleaner.secondary,'bleach depletion failed earned cleanup')
 local short=fixture({editor=editor,short=true});begin(short)
 for _=1,40 do short.body:update()end
 assert(short.body.action.stopped,'native water shortage did not request forceStop')
 short.stop(short.body);short.drain()
 assert(short.hutch.dirt==4 and short.water.amount==0 and math.abs(short.bleach.amount-.018)<.00001
  and short.hutch.cleanCalls==1,'water shortage erased or replayed native debit')
 assert(short.tool.container==short.inventory and short.player.primary==short.tool
  and short.player.secondary==short.secondary,'water shortage acquired false hand/source restoration')
 local canceled=fixture({editor=editor});begin(canceled)
 canceled.body:forceStop();canceled.stop(canceled.body);canceled.drain()
 assert(canceled.hutch.dirt==6 and canceled.hutch.cleanCalls==0 and canceled.water.amount==.1 and canceled.bleach.amount==.02,
  'manual stop performed or replayed native cleaning')
 assert(canceled.tool.container==canceled.inventory and canceled.player.primary==canceled.tool
  and canceled.player.secondary==canceled.secondary,'manual stop acquired false hand/source restoration')
 local explicit=fixture({editor=editor});explicit.drain(explicit.body)
 explicit.env.ISInventoryPaneContextMenu.OnPrimaryWeapon({explicit.tool},0)
 explicit.start(explicit.body);explicit.env.PZSurvivorToolkit.ActionQueueLifecycle.started(explicit.body)
 for _=1,60 do explicit.body:update()end
 naturallyStopped(explicit)
 assert(explicit.tool.container==explicit.inventory and explicit.player.primary==explicit.tool
  and explicit.player.secondary==explicit.secondary,'hutch cleanup overrode newer explicit hand intent')
end
'''


if __name__ == '__main__':
    unittest.main()
