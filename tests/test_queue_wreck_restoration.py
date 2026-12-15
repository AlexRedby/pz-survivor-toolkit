"""Wreck evidence must bind native payment, deletion and exact gear disposition."""
from copy import deepcopy
import json
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / 'tools'))
from queue_checks.adapters import wreck_restoration as adapter
from queue_checks.adapters import wreck_restoration_verifier as verifier


def proof(mode):
    target = dict(x=100, y=100, z=0)
    actual = dict(x=100.5, y=100.5, z=0, square=target.copy(), currentSquare=target.copy())
    if mode == 'local': actual.update(queued=0, timed=False, moving=False, hasPath=False, deferredX=0, deferredY=0)
    return dict(mode=mode, target=target, actual=actual, teleports=int(mode == 'local'), centers=int(mode == 'local'),
                centered=True, stableMs=500, quietMs=500 if mode == 'local' else 0, elapsedMs=1100)


def evidence(case='complete', kind='sp'):
    stop = case == 'force-stop'
    items = {name: dict(id=i, type=value) for i, (name, value) in enumerate(verifier.TYPES.items(), 1)}
    seed = dict(case=case, stop=stop, items=items, vehicleId=51, script='Base.CarNormalBurnt',
                target=dict(x=101, y=100, z=0), placement=dict(x=100, y=100, z=0), placementProof=proof('replica' if kind == 'mp' else 'local'),
                duration=800, hatLocation='base:fullhat', maskLocation='base:maskfull', bagLocation='base:back')
    before = dict(case=case, items={name: dict(spec, container='bag' if name in ('torch', 'mask') else 'root',
                 condition=10, favorite=True, count=1, uses=10 if name == 'torch' else False, amount=1 if name == 'torch' else False)
                 for name, spec in items.items()},
                 worn=sorted([dict(id=items['hat']['id'], location=seed['hatLocation']), dict(id=items['bag']['id'], location=seed['bagLocation'])], key=lambda v: v['location']),
                 hatWorn=True, maskWorn=False, bagWorn=True, hatReference=True, maskReference=True,
                 primary=items['primary']['id'], secondary=items['secondary']['id'], pages=99, totalPages=100,
                 vehicle=dict(trackedId=51, script=seed['script'], removed=False, inCell=True, lookupSame=True), drops=[])
    seed['baseline'] = deepcopy(before)
    active = verifier.prepared(seed)
    after = deepcopy(active if stop else before);after['pages'] = 100
    if not stop:
        after['items']['torch'].update(uses=0, amount=0)
        after['vehicle'].update(removed=True, inCell=False, lookupSame=False)
        after['drops'] = [dict(id=99, type='Base.AluminumScrap', count=1, **seed['target'])]
    authority = dict(deepcopy(after), authority=True)
    actions = [dict(type='ISInventoryTransferAction', itemId=items[name]['id'], source='bag', destination='root') for name in ('torch', 'mask')]
    actions.append(dict(type='ISWearClothing', itemId=items['mask']['id'], source=False, destination=False))
    row = dict(case=case, noP4=True, nativeSource=True, editor=case != 'complete-editor-off', independentTail=True, tailProgress=True,
               clientPlacement=proof('local'), producer='ISVehicleMenu.onRemoveBurntVehicle', before=deepcopy(before), after=after, authority=authority,
               actions=actions, body=dict(type='ISRemoveBurntVehicle', sourceBound=True, targetReference=True, admittedDuration=800,
               nativeDuration=800, effectiveDuration=800, progress=True, nativePresent=True, nativeRef='native-wreck', delta=.25, snapshot=deepcopy(active),
               boundaries=[dict(phase='complete', succeeded=True)] if kind == 'sp' and not stop else []))
    if kind == 'mp': row['ack'] = dict(kind='ISRemoveBurntVehicle', transaction=1, token='00000000-0000-0000-0000-000000000001', state='canceled' if stop else 'completed')
    if stop: row.update(stop=dict(source='ISRemoveBurntVehicle.forceStop', nativeRef='native-wreck', delta=.25, current=True, nativePresent=True, snapshot=deepcopy(active)),
                        stopDequeued=True, stoppedIdle=deepcopy(active))
    return seed, authority, row


class WreckRestorationTests(unittest.TestCase):
    def test_native_complete_force_stop_and_editor_off_are_supported(self):
        self.assertNotIn('P4TidyUpMeister', adapter.MODS)
        for kind in ('sp', 'mp'):
            for case in adapter.CASES:
                with self.subTest(kind=kind, case=case): self.assertEqual(verifier.check_case(*evidence(case, kind), kind), [])

    def test_partial_payment_surviving_target_and_wrong_return_cannot_pass(self):
        for mutation in ('fuel', 'vehicle', 'torch-id', 'torch-origin', 'mask-worn', 'hat-ref', 'prior-tool', 'tail'):
            seed, authority, row = evidence()
            if mutation == 'fuel': row['after']['items']['torch'].update(uses=1, amount=.1)
            elif mutation == 'vehicle': row['after']['vehicle'].update(removed=False, inCell=True)
            elif mutation == 'torch-id': row['after']['items']['torch']['id'] = 888
            elif mutation == 'torch-origin': row['after']['items']['torch']['container'] = 'root'
            elif mutation == 'mask-worn': row['after']['maskWorn'] = True
            elif mutation == 'hat-ref': row['after']['hatReference'] = False
            elif mutation == 'prior-tool': row['after']['primary'] = seed['items']['torch']['id']
            else: row['after']['pages'] -= 1
            authority.clear();authority.update(deepcopy(row['after']), authority=True)
            with self.subTest(mutation=mutation): self.assertTrue(verifier.check_case(seed, authority, row, 'sp'))

    def test_force_stop_must_leave_actual_preparation_and_native_effects_unchanged(self):
        for mutation in ('before-native', 'dequeue', 'idle-return', 'fuel-spent', 'removed', 'completed'):
            seed, authority, row = evidence('force-stop')
            if mutation == 'before-native': row['stop']['delta'] = 0
            elif mutation == 'dequeue': row['stopDequeued'] = False
            elif mutation == 'idle-return': row['stoppedIdle']['hatWorn'] = True
            elif mutation == 'completed': row['body']['boundaries'].append(dict(phase='complete', succeeded=True))
            else:
                if mutation == 'fuel-spent': row['after']['items']['torch'].update(uses=0, amount=0)
                else: row['after']['vehicle']['removed'] = True
                authority.clear();authority.update(deepcopy(row['after']), authority=True)
            with self.subTest(mutation=mutation): self.assertTrue(verifier.check_case(seed, authority, row, 'sp'))

    def test_native_source_duration_target_and_borrowed_transfers_are_required(self):
        for field, value in (('sourceBound', False), ('targetReference', False), ('effectiveDuration', 1), ('nativePresent', False)):
            rows = evidence();rows[2]['body'][field] = value
            with self.subTest(field=field): self.assertTrue(verifier.check_case(*rows, 'sp'))
        rows = evidence();rows[2]['actions'] = []
        self.assertTrue(verifier.check_case(*rows, 'sp'))

    def test_host_authority_and_sealed_transaction_are_required(self):
        for field, value in (('state', 'started'), ('transaction', 0), ('token', 'invented')):
            rows = evidence(kind='mp');rows[2]['ack'][field] = value
            with self.subTest(field=field): self.assertTrue(verifier.check_case(*rows, 'mp'))
        rows = evidence(kind='mp');rows[1]['vehicle']['trackedId'] = 55
        self.assertTrue(verifier.check_case(*rows, 'mp'))

    def test_receipt_streams_fail_when_duplicate_or_authority_missing(self):
        for kind in ('sp', 'mp'):
            selection = dict(cases=['complete'], kind=kind)
            seed, authority, row = evidence(kind=kind)
            def record(event, data): return verifier.PREFIX + event + ' ' + json.dumps(data)
            a = [record('PREPARED', seed), record('AUTHORITY', authority)]
            c = [record('EVIDENCE', row), record('COMPLETE', dict(cases=selection['cases']))]
            with tempfile.TemporaryDirectory() as directory:
                root = Path(directory)
                if kind == 'mp': (root / 'server-launch.log').write_text('\n'.join(a))
                (root / 'client1-launch.log').write_text('\n'.join(c if kind == 'mp' else a + c))
                self.assertEqual(verifier.verify(root, selection, {})['issues'], [])
                (root / 'client1-launch.log').write_text('\n'.join((c if kind == 'mp' else a + c) + [record('EVIDENCE', row)]))
                self.assertTrue(verifier.verify(root, selection, {})['issues'])

    def test_selection_rejects_p4_saved_world_dedicated_host_and_duplicates(self):
        selection = dict(cases=list(adapter.CASES), kind='mp', mode='toolkit', clients=1,
                         languages=['EN'], mods=list(adapter.MODS), options=dict(mp_host=True))
        adapter.validate(selection)
        for patch in (dict(mods=adapter.MODS + ['P4TidyUpMeister']), dict(clients=True), dict(options={}),
                      dict(options=dict(mp_host=True, world_template='old-world')), dict(cases=['complete', 'complete'])):
            with self.subTest(patch=patch), self.assertRaises(ValueError): adapter.validate(dict(selection, **patch))

    def test_native_approach_accepts_stable_offset_inside_selected_square(self):
        seed, authority, row = evidence('force-stop', 'mp')
        for proof in (seed['placementProof'], row['clientPlacement']):
            proof.pop('centered')
            proof.pop('centers')
            proof['actual']['x'] = proof['target']['x'] + .88
        self.assertEqual(verifier.check_case(seed, authority, row, 'mp'), [])
        row['clientPlacement']['actual']['x'] += 1
        with self.assertRaises(ValueError):
            verifier.check_case(seed, authority, row, 'mp')

    @unittest.skipUnless(shutil.which('luajit'), 'LuaJIT unavailable')
    def test_native_fixture_and_shared_layout_lua_syntax(self):
        paths = [*(ROOT / 'tests/native_queue/wreck-restoration').rglob('*.lua'), ROOT / 'tests/native_queue/support/QueueVehicleServiceLayout.lua']
        for path in paths:
            with tempfile.TemporaryDirectory() as directory:
                result = subprocess.run([shutil.which('luajit'), '-b', str(path), str(Path(directory) / 'fixture.luac')], capture_output=True, text=True)
                self.assertEqual(result.returncode, 0, str(path) + ': ' + result.stderr)

    @unittest.skipUnless(shutil.which('luajit'), 'LuaJIT unavailable')
    def test_partial_native_debit_retains_terminal_wait_without_earning_return(self):
        source = ROOT / 'PZSurvivorToolkit/42/media/lua/client/PZSurvivorToolkit/ActionQueueWreckRestoration.lua'
        script = r"""
local file=assert(io.open(arg[1]));local source=file:read('*a');file:close()
local testChunk,replacements=source:gsub('return Wreck%s*$', 'return {resultVisible=resultVisible,paid=paid}', 1)
assert(replacements==1)
PZSurvivorToolkit={}
package.path=arg[2]..'/?.lua;'..package.path
package.loaded['PZSurvivorToolkit/SourceProof']={}
isClient=function()return true end
getClassSimpleName=function()return 'DrainableComboItem'end
ItemTag={REPLACE_PRIMARY='replace',WEARABLE='wearable'}
local proof=assert(loadstring(testChunk))()
local uses,amount,removed=10,1,false
local root={};local torch={}
function root:getItemById(id)if id==42 then return torch end end
function torch:getID()return 42 end
function torch:getFullType()return 'Base.BlowTorch'end
function torch:getContainer()return root end
function torch:getAttachedSlot()return -1 end
function torch:isKeepOnDeplete()return true end
function torch:getUseDelta()return .1 end
function torch:getCurrentUses()return uses end
function torch:getCurrentUsesFloat()return amount end
for _,name in ipairs({'isRequiresEquippedBothHands','isForceDropHeavyItem','canBeActivated','getIsCraftingConsumed','hasTag'})do
 torch[name]=function()return false end
end
torch.getWorldItem=function()return nil end
local vehicle={isRemovedFromWorld=function()return removed end}
local actor={}
local target={actor=actor,root=root,object=vehicle,torch={id=42,kind='Base.BlowTorch',item=torch},
 binding={current=function()return true end}}
local action={character=actor,vehicle=vehicle,item=torch}
local before={uses=10,amount=1,dose=1}
assert(not proof.resultVisible(action,target,before))
uses,amount=9,.9000000357627869
assert(proof.resultVisible(action,target,before),'first replicated use cannot retain the native wait')
removed=true
assert(not proof.paid(action,target,before,'completed'),'partial debit granted full return')
uses,amount=0,0
assert(not proof.paid(action,target,before,'started'),'visible debit granted return before Done')
assert(not proof.paid(action,target,before,'canceled'),'canceled receipt granted return')
assert(proof.paid(action,target,before,'completed'),'full correlated debit and removal did not earn return')
-- A stale inventory lookup alone cannot prove the selected tool is still in the root.
function torch:getContainer()return nil end
assert(not proof.paid(action,target,before,'completed'),'detached tool earned a return')
"""
        result = subprocess.run(['luajit', '-', str(source), str(source.parent.parent)], input=script, capture_output=True, text=True)
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)

    @unittest.skipUnless(shutil.which('luajit'), 'LuaJIT unavailable')
    def test_shared_layout_preserves_service_car_and_never_repairs_wreck(self):
        script = r"""
local L=assert(loadfile(arg[1]))();local now=1000;local calls={};local script
local function mark(value)calls[#calls+1]=value end
local function square(x,y,z)
 return {getX=function()return x end,getY=function()return y end,getZ=function()return z end,
 isOutside=function()return true end,isFree=function()return true end,getVehicleContainer=function()end,
 getWorldObjects=function()return {isEmpty=function()return true end}end,getFloor=function()return {}end,
 isVehicleIntersecting=function()return false end}
end
getCell=function()return {getGridSquare=function(_,x,y,z)return square(x,y,z)end}end
getTimestampMs=function()return now end;isServer=function()return false end;IsoDirections={N=1}
local p={getX=function()return 100 end,getY=function()return 100 end,getCurrentSquare=function()return square(100,100,0)end}
AdjacentFreeTileFinder={Find=function(target,player)
 assert(player==p and script=='Base.CarNormalBurnt')
 return square(target:getX()+1,target:getY(),target:getZ())
end}
addVehicleDebug=function(name,dir,unused,sq)
 script=name;assert(dir==1 and unused==nil)
 return {getSquare=function()return sq end,getId=function()return 7 end,getScriptName=function()return name end,
 setAngles=function()mark('angles')end,repair=function()mark('repair')end,setAlarmed=function(_,v)assert(v==false);mark('alarm')end,
 shutOff=function()mark('off')end,getPartById=function(_,id)assert(name=='Base.CarNormal'and id=='GasTank');return {getArea=function()return 'tank'end}end,
 getAreaCenter=function()return {getX=function()return 102 end,getY=function()return 102 end}end}
end
local s={};assert(not L.forPart(s,p,'fuel','GasTank'));assert(script=='Base.CarNormal')
assert(table.concat(calls,',')=='angles,angles,repair,alarm,off','existing service-car effects changed')
now=2000;local service=assert(L.forPart(s,p,'fuel','GasTank'));assert(service.script=='Base.CarNormal'and service.inlet)
calls={};local wreck={};assert(not L.forWreck(wreck,p,'complete'));assert(script=='Base.CarNormalBurnt')
assert(table.concat(calls,',')=='angles,angles','fixture repaired or activated the burnt target')
now=3000;local target=assert(L.forWreck(wreck,p,'complete'));assert(target.script=='Base.CarNormalBurnt'and target.target and not target.inlet)
"""
        result = subprocess.run([shutil.which('luajit'), '-', str(ROOT / 'tests/native_queue/support/QueueVehicleServiceLayout.lua')],
                                input=script, capture_output=True, text=True)
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)


if __name__ == '__main__': unittest.main()
