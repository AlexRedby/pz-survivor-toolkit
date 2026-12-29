"""Fail-closed selection and absent/invalid live razor evidence checks."""
import copy
import json
from pathlib import Path
import sys
import shutil
import subprocess
import tempfile
import unittest

PROJECT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(PROJECT / 'tools'))
from queue_checks import adapters
from queue_checks.adapters import razor_restoration as a
from queue_checks.adapters import razor_restoration_verifier as v


def selection(kind='mp'):
    return dict(suite='razor-restoration', cases=list(a.CASES), kind=kind, mode='toolkit',
                languages=['EN'], clients=1, mods=list(a.MODS), options={'mp_host': True} if kind == 'mp' else {})


def control_observation(case):
    # Receipt sub-schemas only; these never constitute a passing native run.
    ids = dict(case=case, initialBeard='LongScruffy', targetBeard='Moustache', bag=dict(id=42, type='Base.Bag_Military'),
               items={name: dict(id=index, type=kind) for index, (name, kind) in enumerate(v.item_types(case).items(), 73)})
    ids['items']['tail'].update(initial=8, total=10)
    ids['baseline'] = dict(case=case, appearance=dict(beard='LongScruffy'), primary=74, secondary=False,
        items=[dict(id=42, type='Base.Bag_Military', container='root'),
               *[dict(id=item['id'], type=item['type'], container=42 if name == 'razor' else 'root') for name, item in ids['items'].items()]],
        origin=dict(id=42, type='Base.Bag_Military', container='root', worn=True, sourceCount=1), worn=[dict(id=42, location='Back')],
        tail=dict(id=76, type='Base.BookCarpentry1', pages=8, characterPages=8, total=10))
    ids['baseline'].update(v.seed_hands(ids))
    if case in v.HEAVY_CASES:
        ids['placement'] = dict(x=10, y=10, z=0); ids['heavyActor'] = 4
        ids['baseline']['heavy'] = v.heavy_physical(ids, 'root')
    if case == 'cut-hair-scissors' or case in v.SHARED_CASES:
        ids.update(initialHair='Fabian', targetHair='Bald')
        ids['baseline']['appearance'].update(hair='Fabian', nonAttached=False)
    if case in v.BELT_CASES:
        ids.update(beltIndex=4,beltConfigured=True)
        ids['baseline']['belt']=v.belt_seed(ids)
        ids['baseline']['origin']['sourceCount']=0
        next(item for item in ids['baseline']['items'] if item['id']==ids['items']['razor']['id'])['container']='root'
    roles = {'trim': [dict(actionRef='trim', nativeRef='native', operationRef='episode', startedAt=1)],
             'tail': [dict(actionRef='tail', operationRef='independent', startedAt=10, admittedAt=9)],
             'command': [dict(actionRef='command')], 'restore': [dict(admittedAt=9)]}
    control = dict(source='authority.ChangeOrigin', input='authority-command', at=2, requestedAt=2, acceptedAt=3,
                   trimRef='trim', trimNative='native', trimDelta=0.4, before=v.borrowed_snapshot(ids), accepted=True)
    changed = copy.deepcopy(control['before'])
    if case == 'unavailable-origin':
        changed['origin'].update(container='unavailable', worn=False); changed['items'][0]['container']='unavailable'; changed['worn']=[]
    origin = dict(case=case, kind='unavailable' if case == 'unavailable-origin' else 'full', authority=True,
                  requestedAt=2, at=3, bagId=42, itemId=73, itemType='Base.Razor', capacityBefore=28, roomBefore=True,
                  capacityAfter=28 if case == 'unavailable-origin' else 0, roomAfter=case == 'unavailable-origin',
                  before=copy.deepcopy(control['before']), after=changed)
    debts = [dict(id=9, itemId=73, itemType='Base.Razor', reason='cleanup-return' if case == 'unavailable-origin' else 'admission', state='blocked')]
    snapshot = v.expected(ids, False); snapshot.pop('authority'); snapshot['tail'].update(pages=8, characterPages=8)
    blocked = dict(at=11, debts=debts, snapshot=snapshot, tailRef='tail', tailStarted=True, tailProgress=False,
                   ui=dict(source='ActionQueuePanel.KeepReturn', visible=True, id=9, itemId=73))
    ev = dict(control=control, origin=origin, blocked=blocked, debts=copy.deepcopy(debts))
    if case == 'keep-return':
        ev['debts']=[]
        ev['keep']=dict(source='ActionQueuePanel.KeepReturn', input='programmatic-press-callback', at=12, id=9, itemId=73,
            before=copy.deepcopy(snapshot), after=copy.deepcopy(snapshot), tailRef='tail',
            **{key: True for key in ('visible', 'tailStarted', 'tailProgress', 'queueActive', 'pressCaptured', 'cleared', 'sameSnapshot', 'accepted')})
    return ids, roles, ev


def belt_pending_observation(kind):
    ids, _, _ = control_observation('belt-scissors-pending')
    scissors, book = (ids['items'][name]['id'] for name in ('razor', 'tail'))
    specs = (
        ('preparationEquip', 'ISEquipWeaponAction', scissors, 'manual', 1),
        ('pendingCheck', 'ISQueueActionsAction', False, 'grooming', 4),
        ('trim', 'ISTrimBeard', scissors, 'grooming', 5),
        ('command', 'ISQueueActionsAction', False, 'grooming', 8),
        ('tail', 'ISReadABook', book, 'reading', 9),
    )
    phases = ('perform', 'complete') if kind == 'sp' else ('perform',)
    roles = {}
    for role, action_type, item, operation, admitted in specs:
        action = dict(role=role, actionRef=role, type=action_type, operationRef=operation, itemId=item,
                      admissions=1, admittedAt=admitted, startedAt=admitted + 1, nativeRef='native-' + role,
                      ack=[], transfers=[])
        action['events'] = [dict(boundary=boundary, phase=phase, nativeRef=action['nativeRef'], at=admitted + 2, succeeded=True)
                            for phase in phases for boundary in ('begin', 'finish')]
        if kind == 'mp' and action_type != 'ISQueueActionsAction':
            ack = dict(kind=action_type, transaction=admitted, token='12345678-1234-1234-1234-123456789abc',
                       nativeRef=action['nativeRef'], operationRef=operation,
                       **dict.fromkeys(('nativeSame', 'actorSame', 'queueSame', 'rootSame', 'itemSame', 'operationSame'), True))
            action['ack'] = [dict(ack, state='started', at=admitted + 1), dict(ack, state='completed', at=admitted + 2)]
        roles[role] = [action]
    equip = roles['preparationEquip'][0]
    equip.update(equipPrimary=True, equipTwoHands=False, fromHotbar=True)
    ev = dict(
        initialRevision=6, finalIconId=scissors, approach=False,
        pendingEquip=dict(source='ISInventoryPaneContextMenu.OnPrimaryWeapon', at=1.5, actionRef='preparationEquip',
                          nativeRef='native-preparationEquip', itemId=scissors, before=6, after=7, delta=0, nativePresent=True,
                          iconId=scissors, pendingAfterProducer=True, snapshot=copy.deepcopy(ids['baseline'])),
        preparationBoundary=dict(at=6.5, actionRef='preparationEquip', nativeRef='native-preparationEquip',
                                 groomingRef='trim', groomingNative='native-trim', groomingDelta=.4,
                                 snapshot=v.borrowed_snapshot(ids)),
        producerQueue=[name for name, *_ in specs[:-1]],
        producerEntries=[dict(position=index, role=name, actionRef=name, operationRef=operation, sameToken=name != 'preparationEquip',
                              actorSame=True, queueEntrySame=True)
                         for index, (name, _, _, operation, _) in enumerate(specs[:-1], 1)],
    )
    return ids, roles, ev


def shared_step_observation(kind='sp'):
    # Focused cancellation/intent boundary sub-schemas, never a native run pass.
    ids, roles, _ = control_observation(v.SHARED_STEP_CASE)
    roles['second'] = [dict(actionRef='second', nativeRef='native-second', operationRef='haircut', admittedAt=3.5, startedAt=4)]
    roles['explicitEquip'] = [dict(actionRef='explicit', operationRef='new-primary', admittedAt=11, startedAt=12,
                                  equipPrimary=True, equipTwoHands=False)]
    before = v.borrowed_snapshot(ids)
    flags = {key: True for key in ('actionSame', 'nativeSame', 'actorSame', 'queueSame', 'rootSame')}
    native_before = dict(at=2, actionRef='trim', nativeRef='native', member=True, current=True, beard='LongScruffy', **flags)
    native_after = dict(native_before, at=3, member=False, current=False, boundary='before-next-admission',
        snapshot=copy.deepcopy(before), cleanupRemoved=True, secondQueued=True, secondUnallocated=True,
        tailQueued=True, operationCancelled=False, debts=[])
    control = dict(source='ActionQueuePanel.List', input='programmatic-press-release', at=2,
        trimRef='trim', trimNative='native', trimDelta=.4, before=copy.deepcopy(before), after=copy.deepcopy(before),
        accepted=True, reason=False, targetRef='trim', operationRef='episode', header=False,
        hitTested=True, pressCaptured=True, tailQueued=True, members=['trim'], stepOnly=True,
        secondRef='second', secondOperation='haircut', secondQueued=True, secondUnallocated=True, operationCancelled=False, debtsBefore=[], debtsAfter=[],
        expansion=dict(source='ActionQueuePanel.List', input='programmatic-press-release', expanded=True, operationRef='episode'),
        nativeStop=dict(before=native_before, after=native_after))
    intent = dict(source='ISInventoryPaneContextMenu.OnPrimaryWeapon', at=6, before=4, after=5,
        trimRef='second', trimNative='native-second', trimDelta=.4, explicitActionRef='explicit', explicitUnallocated=True,
        snapshot=copy.deepcopy(before), afterSnapshot=copy.deepcopy(before),
        queueBefore=['second', 'tail'], queueAfter=['second', 'tail', 'explicit'])
    at_explicit = v.expected(ids, kind == 'sp'); at_explicit.pop('authority'); at_explicit['primary']=ids['items']['razor']['id']
    ev = dict(control=control, initialRevision=4, secondBoundary=dict(at=5, snapshot=copy.deepcopy(before), debts=[]), intent=intent,
              explicitBoundary=dict(actionRef='explicit', at=11, snapshot=at_explicit, debts=[]), debts=[])
    if kind == 'mp':
        roles['trim'][0]['ack'] = [dict(state='started', at=1.5)]
        roles['second'][0]['ack'] = [dict(state='started', at=4)]
    return ids, roles, ev


def native_equip_observation(role, kind, *, two=False):
    # A focused receipt sub-schema; never a fabricated native gameplay pass.
    row = dict(role=role, type='ISEquipWeaponAction', actionRef=role + '-equip', nativeRef='native-' + role,
        operationRef='episode', startedAt=10, equipPrimary=True, equipTwoHands=two,
        events=[dict(boundary=boundary, phase=phase, at=11 + index, nativeRef='native-' + role, succeeded=True)
                for index, (boundary, phase) in enumerate((('begin', 'perform'), ('finish', 'perform'),
                     ('begin', 'complete'), ('finish', 'complete'))) if kind == 'sp' or phase == 'perform'], ack=[])
    if kind == 'mp':
        row['ack'] = [dict(state='completed', at=14, kind=row['type'], transaction=7,
            token='01234567-89ab-cdef-0123-456789abcdef', nativeRef=row['nativeRef'], operationRef='episode',
            **{key: True for key in ('nativeSame', 'actorSame', 'queueSame', 'rootSame', 'itemSame', 'operationSame')})]
    return row


class RazorRestorationTests(unittest.TestCase):
    def test_inventory_must_replicate_before_the_single_host_hand_seed(self):
        script = r'''
package.preload.QueueEnergyPlacement=function()return {atCentered=function()return true end}end
local F=assert(loadfile(arg[1]))()
local root,bag,inside={},{},{}
local player={getInventory=function()return root end}
function player:getPrimaryHandItem()return self.first end
function player:getSecondaryHandItem()return self.second end
function player:setPrimaryHandItem(item)self.first=item end
function player:setSecondaryHandItem(item)self.second=item end
local function item(id,kind,container)
 return {getID=function()return id end,getFullType=function()return kind end,getContainer=function()return container end}
end
bag=item(42,'Base.Bag_Military',root)
function bag:getItemContainer()return inside end
local items={[42]=bag,[73]=item(73,'Base.Razor',inside)}
F.find=function(_,id)return items[id]end
local ids={case='new-primary-intent',bag={id=42,type='Base.Bag_Military'},
 items={previous={id=74,type='Base.Hammer'},razor={id=73,type='Base.Razor'}}}
assert(select(2,F.inventoryReady(player,ids))=='previous')
items[74]=item(74,'Base.Hammer',inside)
assert(select(2,F.inventoryReady(player,ids))=='previous')
items[74]=item(74,'Base.Hammer',root)
player.second=items[74]
assert(select(2,F.inventoryReady(player,ids))=='previous-hands')
player.second=nil
local ack=assert(F.inventoryReady(player,ids))
assert(ack.items.previous==74 and ack.items.razor==73 and not player.first)
isClient=function()return false end
isServer=function()return true end
local sends=0
sendEquip=function(p)assert(p.first==items[74]and not p.second);sends=sends+1 end
F.snapshot=function()return {primary=74,secondary=false}end
local state={player=player,ids=ids}
F.equipSeed(state)
assert(ids.baseline.primary==74 and not pcall(F.equipSeed,state) and sends==1)
'''
        result = subprocess.run(['luajit', '-', str(PROJECT / 'tests/native_queue/razor-restoration/shared/QueueRazorRestoration.lua')],
                                input=script, text=True, capture_output=True)
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)

    def test_host_setup_receipts_bind_live_hands_to_inventory_and_first_action(self):
        ids = dict(case='empty-primary', bag=dict(id=42), items=dict(previous=dict(id=74), razor=dict(id=73)),
                   baseline=dict(primary=False, secondary=74))
        ready = v.PREFIX + 'INVENTORY_READY ' + json.dumps(dict(case=ids['case'], bag=42, items=dict(previous=74, razor=73))) + '\n'
        hands = v.PREFIX + 'HANDS_READY ' + json.dumps(dict(case=ids['case'], **ids['baseline'])) + '\n'
        def verify(client, authority, action=1000):
            v.check_host_setup('placement\n' + client, authority, [(500, ids)], [(900, {})], [(0, {})],
                               [(action, dict(case=ids['case']))])
        verify(ready + hands, ready)
        for client, authority in [(hands, ready), (hands + ready, ready), (ready + hands, ready * 2),
                                  (ready + hands, ready.replace('74', '99')),
                                  (ready + hands.replace('74', '73'), ready),
                                  (ready + hands.replace('false', '0'), ready)]:
            with self.assertRaises(ValueError):
                verify(client, authority)
        with self.assertRaises(ValueError):
            verify(ready + hands, ready, action=1)

    def test_heavy_interruption_selection_and_native_stop_preserve_paid_world_state(self):
        for kind in ('sp', 'mp'):
            for editor in (True, False):
                value = selection(kind); value['cases'] = ['heavy-stone-anvil-cancel']
                value['options']['queue_editor_enabled'] = editor
                a.validate(value)
        ids, roles, _ = control_observation('heavy-stone-anvil-cancel')
        roles['stoppedTail'] = [dict(actionRef='old-reader', operationRef='old-reader-operation')]
        state = v.borrowed_snapshot(ids)
        native = dict(at=2, actionRef='trim', nativeRef='native', member=True, current=True,
            beard=ids['initialBeard'], **{key: True for key in ('actionSame', 'nativeSame', 'actorSame', 'queueSame', 'rootSame')})
        control = dict(source='ISTrimBeard.forceStop', input='native-force-stop', at=2,
            trimRef='trim', trimNative='native', trimDelta=.2, before=state, after=copy.deepcopy(state),
            accepted=True, stoppedTailRef='old-reader', tailQueued=True,
            nativeStop=dict(before=native, after=dict(native, at=3, boundary='poll', member=False, current=False, snapshot=copy.deepcopy(state))))
        ev = dict(control=control, tailResubmitted=True, tailResubmittedAt=4)
        self.assertEqual(v.control_errors(ev, roles, ids), [])
        for mutate in (lambda e: e.update(tailResubmitted=False),
                       lambda e: e['control'].update(stoppedTailRef='other'),
                       lambda e: e['control']['after']['heavy'].update(state='root'),
                       lambda e: e['control']['nativeStop']['after'].update(member=True)):
            changed = copy.deepcopy(ev); mutate(changed)
            self.assertTrue(v.control_errors(changed, roles, ids))
        authority = dict(heavyTransitions=[dict(case=ids['case'], authority=True, itemSame=True,
            player=ids['heavyActor'], at=1, phase='dropped', physical=v.heavy_physical(ids, 'world'), snapshot=state)])
        self.assertEqual(v.heavy_errors({}, authority, ids, 'mp'), [])
        recovered = copy.deepcopy(authority); recovered['heavyTransitions'].append(dict(authority['heavyTransitions'][0], phase='recovered'))
        self.assertTrue(v.heavy_errors({}, recovered, ids, 'mp'))

    def test_stop_after_paid_heavy_pickup_preserves_effects_and_blocks_only_razor_return(self):
        for kind in ('sp', 'mp'):
            value = selection(kind); value['cases'] = ['heavy-stone-anvil-cancel', v.STOP_AFTER_PICKUP]
            a.validate(value)
            value['options']['queue_editor_enabled'] = False
            with self.assertRaises(ValueError): a.validate(value)
            ids, _, _ = control_observation(v.STOP_AFTER_PICKUP)
            self.assertNotIn(v.STOP_AFTER_PICKUP, v.CANCEL_CASES)
            self.assertNotIn(v.STOP_AFTER_PICKUP, v.RESTORE_BOUNDARY_CASES)
            before = v.expected(ids, kind == 'sp'); before.pop('authority')
            before['tail'].update(pages=8, characterPages=8)
            self.assertEqual(before['appearance']['beard'], ids['targetBeard'])
            self.assertEqual((before['primary'], before['secondary']), (ids['items']['razor']['id'], False))
            self.assertEqual(before['heavy'], v.heavy_physical(ids, 'root'))
            transfer = dict(at=3, done=kind == 'mp', physical=dict(sourceCount=0, destinationCount=1))
            restore = native_equip_observation('restore', kind, two=True)
            restore.update(startedAt=4, events=[])
            restore['ack'] = [dict(state='started', at=4.5), dict(state='canceled', at=6)] if kind == 'mp' else []
            roles = dict(restore=[restore], heavyPickup=[dict(actionRef='heavy', nativeRef='native-heavy', startedAt=2,
                         operationRef='episode', transfers=[transfer])], trim=[dict(actionRef='trim', startedAt=1, operationRef='episode')],
                         tail=[dict(admittedAt=7)])
            after = dict(at=6.5, actionRef=restore['actionRef'], nativeRef=restore['nativeRef'],
                         nativeAbsent=True, current=False, snapshot=copy.deepcopy(before))
            control = dict(source='ISEquipWeaponAction.forceStop', input='native-force-stop', at=5, delta=.2,
                actionRef=restore['actionRef'], nativeRef=restore['nativeRef'], pickupRef='heavy', pickupNative='native-heavy',
                trimRef='trim', nativePresent=True, before=before, after=after, transfer=transfer)
            ev = dict(pickupStop=control, debts=[dict(id=9, itemId=ids['items']['razor']['id'], itemType='Base.Razor',
                                                   state='blocked', reason='cleanup-outcome')])
            self.assertEqual(v.pickup_stop_errors(ev, roles, ids, kind), [])
            mutations = (lambda e: e['pickupStop']['before']['appearance'].update(beard=ids['initialBeard']),
                         lambda e: e['pickupStop']['after']['snapshot'].update(primary=ids['items']['previous']['id']),
                         lambda e: e['pickupStop']['after']['snapshot']['heavy'].update(worldPresent=True),
                         lambda e: e['pickupStop']['after']['snapshot'].update(worn=[]),
                         lambda e: e['pickupStop'].update(nativePresent=False),
                         lambda e: e['pickupStop'].update(delta=1),
                         lambda e: e['pickupStop']['after'].update(at=8),
                         lambda e: e['pickupStop'].update(pickupRef='other'),
                         lambda e: e['pickupStop']['transfer']['physical'].update(destinationCount=0),
                         lambda e: e.update(debts=[]),
                         lambda e: e['debts'][0].update(itemId=ids['items']['previous']['id']))
            for mutate in mutations:
                changed = copy.deepcopy(ev); mutate(changed)
                self.assertTrue(v.pickup_stop_errors(changed, roles, ids, kind))
            changed_roles = copy.deepcopy(roles); changed_roles['returned'] = [dict(actionRef='returned')]
            self.assertTrue(v.pickup_stop_errors(ev, changed_roles, ids, kind))
            if kind == 'mp':
                changed = copy.deepcopy(ev); changed['pickupStop']['transfer']['done'] = False
                self.assertTrue(v.pickup_stop_errors(changed, roles, ids, kind))
                changed_roles = copy.deepcopy(roles); changed_roles['restore'][0]['ack'][1]['state'] = 'completed'
                self.assertTrue(v.pickup_stop_errors(ev, changed_roles, ids, kind))

    def test_actual_heavy_pickup_stop_waits_for_paid_transfer_and_native_progress(self):
        from lupa.lua51 import LuaRuntime
        source = (PROJECT / 'tests/native_queue/razor-restoration/client/ZZRazorRestoration.lua').read_text()
        stop = source[source.index('observePickupStop=function(nextAction)'):source.index('local function cancelActive(trim,row)')]
        for client in (False, True):
            lua = LuaRuntime()
            lua.globals().client = client
            lua.execute("""
                function clone(v)if type(v)~='table'then return v end;local o={};for k,x in pairs(v)do o[k]=clone(x)end;return o end
                function equal(a,b)if type(a)~=type(b)then return false end;if type(a)~='table'then return a==b end
                    for k,v in pairs(a)do if not equal(v,b[k])then return false end end
                    for k in pairs(b)do if a[k]==nil then return false end end;return true end
                now=10;function getTimestampMs()now=now+1;return now end
                function isClient()return client end
                evidence={};ids={case='heavy-stone-anvil-stop-after-pickup',items={previous={id=74},razor={id=73}},targetBeard='Moustache'}
                state={};root={};nativePresent=true;status='started';stops=0;emitted={}
                actor={getInventory=function()return root end,getCharacterActions=function()return{contains=function()return nativePresent end}end}
                function getPlayer()return actor end
                previous={getWorldItem=function()return nil end,getContainer=function()return root end}
                physical={heavy={state='root',rootPresent=true,worldPresent=false},primary=73,secondary=false,appearance={beard='Moustache'}}
                F={stopAfterPickup=function(c)return c==ids.case end,find=function()return previous end,snapshot=function()return clone(physical)end,same=equal}
                action={action={},getJobDelta=function()return .25 end,forceStop=function()stops=stops+1 end}
                heavy={action={}};trim={};actions={restore=action,heavyPickup=heavy,trim=trim}
                paid={physical={sourceCount=0,destinationCount=1},done=true}
                tracks={[action]={progress=false,native=action.action,receipt={},actionRef='equip'},
                        [heavy]={actionRef='pickup',transfers={paid,{physical={sourceCount=0,destinationCount=1},done=false}}},[trim]={actionRef='trim'}}
                queue={current=action};function q()return queue end
                T={ActionQueueAcknowledgements={state=function()return status end}}
                function acknowledge()end
                function raw(event,value)emitted[#emitted+1]=clone(value)end
            """)
            lua.execute(stop + '\n pollStop=stopAfterPickup')
            lua.execute("""
                pollStop();assert(stops==0 and not evidence.pickupStop)
                tracks[action].progress=true
                if client then status='waiting';pollStop();assert(stops==0);status='started' end
                pollStop();assert(stops==1 and(not client or evidence.pickupStop.transfer==paid)and evidence.pickupStop.delta==.25)
                pollStop();assert(stops==1 and not evidence.pickupStop.after)
                nativePresent=false;queue.current={};observePickupStop(queue.current)
                assert(evidence.pickupStop.after.nativeAbsent and equal(evidence.pickupStop.after.snapshot,evidence.pickupStop.before))
                pollStop();assert(stops==1 and #emitted==1)
            """)
            lua.globals().fixturePath = str(PROJECT / 'tests/native_queue/razor-restoration/shared/QueueRazorRestoration.lua')
            lua.execute("""
                package.preload.QueueEnergyPlacement=function()return {}end
                local F=assert(loadfile(fixturePath))()
                local ids={case='heavy-stone-anvil-stop-after-pickup',initialBeard='LongScruffy',targetBeard='Moustache',
                    bag={id=42},items={razor={id=73},previous={id=74},tail={total=10}},
                    baseline={appearance={beard='LongScruffy'},primary=74,secondary=74,tail={pages=8,characterPages=8},
                        heavy={state='root',rootPresent=true,worldPresent=false},origin={sourceCount=1},
                        items={{id=73,container=42},{id=74,container='root'}}}}
                local final=F.expected(ids)
                assert(F.heavyCase(ids.case)and not F.cancelCase(ids.case)and not F.restoreBoundaryCase(ids.case))
                assert(final.primary==73 and final.secondary==false and final.appearance.beard=='Moustache')
                assert(final.heavy.state=='root'and final.heavy.rootPresent and not final.heavy.worldPresent)
                assert(final.origin.sourceCount==0 and final.items[1].container=='root'and final.items[2].container=='root')
                assert(ids.baseline.primary==74 and ids.baseline.appearance.beard=='LongScruffy')
            """)
            # Compile every touched fixture without starting the game or loading its globals.
            for path in (PROJECT / 'tests/native_queue/razor-restoration').rglob('*.lua'):
                lua.globals().fixturePath = str(path)
                lua.execute('assert(loadfile(fixturePath))')

    def test_runner_declares_ordered_real_producer_bank(self):
        self.assertEqual(adapters.get('razor-restoration'), a)
        self.assertEqual([row['id'] for row in a.definitions()['razor-restoration']['cases']], list(a.CASES))
        for kind in ('sp', 'mp'):
            a.validate(selection(kind))

    def test_shared_editor_off_controls_complete_both_native_consumers(self):
        from queue_checks.adapters import razor_shared_verifier
        for kind in ('sp', 'mp'):
            for case in ('shared-complete-full-origin', 'shared-complete-unavailable-origin'):
                value = selection(kind); value['cases'] = [case]
                value['options']['queue_editor_enabled'] = False
                a.validate(value)
                ids, _, _ = control_observation(case)
                ids.update(initialHair='Fabian', targetHair='Bald')
                ids['baseline']['appearance'].update(hair='Fabian', nonAttached=False)
                result = v.expected(ids, True)
                self.assertEqual(result['appearance']['beard'], ids['targetBeard'])
                self.assertEqual(result['appearance']['hair'], ids['targetHair'])
                self.assertEqual(result['origin']['sourceCount'], 0)
                self.assertEqual(razor_shared_verifier.check_case({}, value, {}, {}),
                                 ["Malformed shared razor evidence: 'ids'"])
            for case in ('shared-full-origin', 'shared-unavailable-origin'):
                value = selection(kind); value['cases'] = [case]
                value['options']['queue_editor_enabled'] = False
                with self.assertRaises(ValueError): a.validate(value)
                ids, _, _ = control_observation(case)
                ids.update(initialHair='Fabian', targetHair='Bald')
                result = v.expected(ids, True)
                self.assertEqual(result['appearance']['beard'], ids['initialBeard'])
                self.assertEqual(result['appearance']['hair'], ids['targetHair'])
                self.assertEqual(v.item_types(case)['razor'], 'Base.Scissors')

    def test_shared_step_cancel_requires_exact_expanded_child_and_preserved_successors(self):
        for kind in ('sp', 'mp'):
            value = selection(kind); value['cases'] = [v.SHARED_STEP_CASE]; a.validate(value)
            ids, roles, ev = shared_step_observation(kind)
            self.assertEqual(v.control_errors(ev, roles, ids, kind), [])
            for mutate in (lambda e: e['control'].update(header=True),
                           lambda e: e['control'].update(members=['trim', 'command']),
                           lambda e: e['control'].update(secondRef='foreign'),
                           lambda e: e['control'].update(secondOperation='episode'),
                           lambda e: e['control'].update(secondUnallocated=False),
                           lambda e: e['control'].update(operationCancelled=True),
                           lambda e: e['control'].update(debtsAfter=[dict(itemId=73)]),
                           lambda e: e['control']['expansion'].update(expanded=False),
                           lambda e: e['control']['nativeStop']['after'].update(debts=[dict(itemId=73)]),
                           lambda e: e['control']['nativeStop']['after'].update(cleanupRemoved=False),
                           lambda e: e['control']['nativeStop']['after'].update(secondQueued=False),
                           lambda e: e['control']['nativeStop']['after'].update(operationCancelled=True)):
                changed=copy.deepcopy(ev);mutate(changed)
                self.assertTrue(v.control_errors(changed, roles, ids, kind))
            value['options']['queue_editor_enabled'] = False
            with self.assertRaises(ValueError): a.validate(value)

    def test_shared_step_later_native_intent_preserves_haircut_reader_and_actual_hands(self):
        from queue_checks.adapters import razor_shared_verifier as shared
        for kind in ('sp', 'mp'):
            ids, roles, ev = shared_step_observation(kind)
            self.assertEqual(shared.step_intent_errors(ev, roles, ids, kind), [])
            for mutate in (lambda e: e['intent'].update(source='fixture-setter'),
                           lambda e: e['intent'].update(at=3),
                           lambda e: e['intent'].update(before=3),
                           lambda e: e['intent'].update(after=4),
                           lambda e: e['intent'].update(queueBefore=['second']),
                           lambda e: e['intent'].update(queueAfter=['second', 'explicit', 'tail']),
                           lambda e: e['intent'].update(explicitUnallocated=False),
                           lambda e: e['intent']['snapshot'].update(primary=ids['items']['replacement']['id']),
                           lambda e: e['intent']['afterSnapshot'].update(primary=ids['items']['replacement']['id']),
                           lambda e: e['secondBoundary'].update(debts=[dict(itemId=73)]),
                           lambda e: e['secondBoundary']['snapshot']['appearance'].update(beard=ids['targetBeard']),
                           lambda e: e['explicitBoundary']['snapshot'].update(primary=ids['items']['replacement']['id']),
                           lambda e: e['explicitBoundary']['snapshot']['appearance'].update(hair=ids['initialHair']),
                           lambda e: e['explicitBoundary']['snapshot']['tail'].update(pages=ids['items']['tail']['initial']),
                           lambda e: e['explicitBoundary'].update(debts=[dict(itemId=ids['items']['razor']['id'])]),
                           lambda e: e.update(debts=[dict(itemId=ids['items']['razor']['id'])])):
                changed=copy.deepcopy(ev);mutate(changed)
                self.assertTrue(shared.step_intent_errors(changed, roles, ids, kind))
            for operation in ('episode', 'haircut', 'independent'):
                changed=copy.deepcopy(roles);changed['explicitEquip'][0]['operationRef']=operation
                self.assertTrue(shared.step_intent_errors(ev, changed, ids, kind))
            if kind == 'mp':
                for name in ('trim', 'second'):
                    changed=copy.deepcopy(roles);changed[name][0]['ack']=[]
                    self.assertTrue(shared.step_intent_errors(ev, changed, ids, kind))

    def test_shared_step_expected_preserves_unfinished_beard_and_later_explicit_primary(self):
        # Execute the fixture model only; this does not assert native execution.
        from lupa import LuaRuntime
        lua=LuaRuntime(unpack_returned_tuples=True)
        lua.globals().fixturePath=str(PROJECT / 'tests/native_queue/razor-restoration/shared/QueueRazorRestoration.lua')
        lua.execute("""
            package.preload.QueueEnergyPlacement=function()return {}end
            local F=assert(loadfile(fixturePath))()
            local case='shared-step-new-intent'
            local ids={case=case,initialBeard='LongScruffy',targetBeard='Moustache',targetHair='Bald',bag={id=42},
                items={razor={id=73},previous={id=74},replacement={id=75},tail={total=10}},
                baseline={appearance={beard='LongScruffy',hair='Fabian'},primary=74,secondary=false,worn={{id=42}},
                    tail={pages=8,characterPages=8},origin={sourceCount=1},items={{id=73,container=42}}}}
            local result=F.expected(ids)
            assert(F.sharedStepCase(case)and F.sharedCase(case)and F.cancelCase(case))
            assert(not F.returnedCase(case)and not F.unavailableOrigin(case)and not F.intentCase(case))
            assert(result.primary==75 and result.secondary==false and result.origin.sourceCount==0)
            assert(result.appearance.beard=='LongScruffy'and result.appearance.hair=='Bald')
            assert(result.items[1].container=='root'and result.tail.pages==10)
            assert(ids.baseline.primary==74 and ids.baseline.items[1].container==42)
        """)

    def test_belt_receipts_require_exact_root_tool_and_native_newer_slot_request(self):
        # Receipt sub-schema only; never a fabricated successful native run.
        ids, roles, _ = control_observation('belt-scissors-replace')
        ids['baseline']['belt'] = v.belt_seed(ids)
        ids['baseline']['origin']['sourceCount'] = 0
        next(item for item in ids['baseline']['items'] if item['id'] == ids['items']['razor']['id'])['container'] = 'root'
        roles.update(slotDetach=[dict(actionRef='detach')], slotAttach=[dict(actionRef='attach', startedAt=12, operationRef='new-slot')])
        during = v.borrowed_snapshot(ids)
        self.assertFalse(during['belt']['occupant'])
        self.assertEqual(during['belt']['tool']['slot'], 4)
        value = dict(source='ISHotbar.attachItem', at=3, trimRef='trim', trimNative='native', trimDelta=.4,
                     detachRef='detach', attachRef='attach', before=copy.deepcopy(during), after=copy.deepcopy(during))
        ev = dict(replacement=value)
        self.assertEqual(v.replacement_errors(ev, roles, ids, 'sp'), [])
        for mutate in (lambda e: e['replacement'].update(source='fixture-setter'),
                       lambda e: e['replacement'].update(at=11),
                       lambda e: e['replacement'].update(attachRef='foreign'),
                       lambda e: e['replacement']['before']['belt']['tool'].update(root=False),
                       lambda e: e['replacement']['after']['belt'].update(occupant=ids['items']['replacement']['id'])):
            changed=copy.deepcopy(ev);mutate(changed)
            self.assertTrue(v.replacement_errors(changed, roles, ids, 'sp'))
        final=v.expected(ids,True)
        self.assertEqual(final['primary'], ids['items']['previous']['id'])
        self.assertEqual(final['belt']['occupant'], ids['items']['replacement']['id'])
        self.assertEqual(final['belt']['tool']['slot'], -1)
        self.assertTrue(final['belt']['tool']['root'])
        self.assertTrue(v.replacement_errors(ev,roles,ids,'mp'))
        roles['trim'][0]['ack']=[dict(state='started',at=2)]
        self.assertEqual(v.replacement_errors(ev,roles,ids,'mp'),[])

    def test_host_detached_belt_tool_requires_exact_empty_wire_strings(self):
        # Endpoint receipt sub-schema, not a fabricated native run.
        ids, _, _ = control_observation('belt-scissors-replace')
        host = v.expected(ids, True, authority_wire=True)
        local = v.expected(ids, False)
        self.assertEqual(host['belt']['tool']['slotType'], '')
        self.assertEqual(host['belt']['tool']['model'], '')
        self.assertIs(local['belt']['tool']['slotType'], False)
        self.assertEqual(v.belt_endpoint_errors(host, ids, True, 'mp'), [])
        self.assertEqual(v.belt_endpoint_errors(local, ids, False, 'mp'), [])
        self.assertTrue(v.belt_endpoint_errors(host, ids, True, 'sp'))
        for mutate in (lambda value: value['belt']['tool'].update(slotType=False),
                       lambda value: value['belt']['tool'].update(slotType='SmallBeltLeft'),
                       lambda value: value['belt']['tool'].update(model='Belt Left Screwdriver'),
                       lambda value: value['belt']['tool'].update(id=ids['items']['replacement']['id']),
                       lambda value: value['belt'].update(occupant=ids['items']['razor']['id']),
                       lambda value: value['belt']['replacement'].update(id=ids['items']['razor']['id'])):
            changed=copy.deepcopy(host);mutate(changed)
            self.assertTrue(v.belt_endpoint_errors(changed,ids,True,'mp'))
        self.assertEqual(host['belt']['tool']['slotType'], '')

    def test_pending_belt_grooming_keeps_manual_grip_and_separate_grooming_and_reader(self):
        for kind in ('sp', 'mp'):
            with self.subTest(kind=kind):
                ids, roles, ev = belt_pending_observation(kind)
                self.assertEqual(v.producer_errors(ev, roles, ids), [])
                self.assertEqual(v.pending_belt_errors(ev, roles, ids, kind), [])
                final = v.expected(ids, True, authority_wire=kind == 'mp')
                self.assertEqual(final['appearance']['beard'], 'Moustache')
                self.assertEqual(final['primary'], ids['items']['razor']['id'])
                self.assertIs(final['belt']['occupant'], False)
                self.assertEqual(final['belt']['tool'], ids['baseline']['belt']['tool'])
                self.assertEqual(final['tail']['pages'], ids['items']['tail']['total'])
                for mutate in (lambda r: r.update(primary=ids['items']['previous']['id']),
                               lambda r: r['appearance'].update(beard=ids['initialBeard']),
                               lambda r: r['belt'].update(occupant=ids['items']['razor']['id']),
                               lambda r: r['belt']['tool'].update(slot=-1),
                               lambda r: r['tail'].update(pages=ids['items']['tail']['initial'])):
                    wrong = copy.deepcopy(final); mutate(wrong)
                    self.assertTrue(v.belt_endpoint_errors(wrong, ids, True, kind))

    def test_pending_belt_grooming_rejects_lost_manual_input_or_replayed_action(self):
        ids, roles, ev = belt_pending_observation('sp')
        for mutate in (lambda e: e['pendingEquip'].update(source='ISHotbar.activateSlot'),
                       lambda e: e['pendingEquip'].update(after=e['initialRevision']),
                       lambda e: e['pendingEquip'].update(nativeRef='foreign'),
                       lambda e: e['pendingEquip'].update(delta=.1),
                       lambda e: e['pendingEquip'].update(pendingAfterProducer=False),
                       lambda e: e['pendingEquip']['snapshot'].update(primary=ids['items']['razor']['id']),
                       lambda e: e['preparationBoundary']['snapshot']['belt'].update(occupant=ids['items']['razor']['id']),
                       lambda e: e.update(finalIconId=ids['items']['replacement']['id'])):
            wrong = copy.deepcopy(ev); mutate(wrong)
            self.assertTrue(v.pending_belt_errors(wrong, roles, ids, 'sp'))
        for mutate in (lambda a: a['preparationEquip'][0].update(admissions=2),
                       lambda a: a['preparationEquip'][0].update(equipPrimary=False),
                       lambda a: a['pendingCheck'][0].update(type='ISEquipWeaponAction'),
                       lambda a: a['pendingCheck'][0].update(admittedAt=10),
                       lambda a: a['command'][0].update(transfers=[{}]),
                       lambda a: a['tail'][0].update(operationRef='manual')):
            wrong = copy.deepcopy(roles); mutate(wrong)
            self.assertTrue(v.pending_belt_errors(ev, wrong, ids, 'sp'))
        for mutate in (lambda e: e['producerQueue'].insert(2, 'restore'),
                       lambda e: e['producerEntries'][0].update(sameToken=True),
                       lambda e: e['producerEntries'][1].update(operationRef='manual')):
            wrong = copy.deepcopy(ev); mutate(wrong)
            self.assertTrue(v.producer_errors(wrong, roles, ids))

    def test_pending_belt_host_requires_exact_completed_manual_equip_and_grooming_admission(self):
        ids, roles, ev = belt_pending_observation('mp')
        for mutate in (lambda a: a['preparationEquip'][0]['ack'].pop(),
                       lambda a: a['preparationEquip'][0]['ack'][-1].update(transaction=0),
                       lambda a: a['preparationEquip'][0]['ack'][-1].update(transaction=128),
                       lambda a: a['preparationEquip'][0]['ack'][-1].update(actorSame=False),
                       lambda a: a['preparationEquip'][0]['ack'][-1].update(token='not-a-uuid'),
                       lambda a: a['trim'][0]['ack'].pop(0)):
            wrong = copy.deepcopy(roles); mutate(wrong)
            self.assertTrue(v.pending_belt_errors(ev, wrong, ids, 'mp'))

    def test_selection_refuses_wrong_provider_and_dedicated_host(self):
        mutations = [lambda s: s.update(mode='native'), lambda s: s['mods'].append('P4TidyUpMeister'),
                     lambda s: s['options'].pop('mp_host'), lambda s: s.update(cases=list(reversed(a.CASES))),
                     lambda s: s.update(clients=2), lambda s: s['options'].update(world_template='old-save')]
        for mutate in mutations:
            value = copy.deepcopy(selection()); mutate(value)
            with self.assertRaises(ValueError):
                a.validate(value)

    def test_ordered_subsets_preserve_old_and_individual_control_cases(self):
        self.assertEqual(a.CASES, ('restore-success', 'empty-primary', 'new-primary-intent', 'cancel-active',
                                  'full-origin', 'unavailable-origin', 'keep-return', 'trim-scissors', 'cut-hair-scissors',
                                  'two-handed-axe', 'two-handed-axe-new-primary-intent',
                                  'one-handed-axe', 'one-handed-axe-new-primary-intent',
                                  'mandatory-both-stone-wheel', 'mandatory-both-wood-axe-new-primary-intent',
                                  'heavy-stone-anvil', 'heavy-stone-anvil-cancel', 'heavy-stone-anvil-stop-after-pickup', 'heavy-stone-anvil-new-primary-intent', 'heavy-stone-anvil-unavailable',
                                  'belt-scissors', 'belt-scissors-pending', 'belt-scissors-cancel', 'belt-scissors-replace', 'shared-full-origin', 'shared-unavailable-origin', 'shared-complete-full-origin', 'shared-complete-unavailable-origin', 'shared-step-new-intent'))
        for kind in ('sp', 'mp'):
            for cases in (list(a.CASES[:2]), *([case] for case in a.CASES), list(a.CASES[2:])):
                value = selection(kind); value['cases'] = cases
                a.validate(value)
        for cases in ([], ['cancel-active', 'cancel-active'], ['foreign'], ['keep-return', 'full-origin']):
            value = selection(); value['cases'] = cases
            with self.assertRaises(ValueError):
                a.validate(value)

    def test_editor_off_reuses_ordinary_restore_cases_in_sp_and_host(self):
        for kind in ('sp', 'mp'):
            value = selection(kind)
            value['cases'] = ['restore-success']
            value['options']['queue_editor_enabled'] = False
            for cases in (['restore-success'], ['empty-primary'], ['trim-scissors'], ['cut-hair-scissors'],
                          ['restore-success', 'empty-primary', 'trim-scissors', 'cut-hair-scissors']):
                value['cases'] = cases
                a.validate(value)
            for change in (lambda s: s.update(cases=['new-primary-intent']),
                           lambda s: s.update(cases=list(a.CASES)),
                           lambda s: s['mods'].append('P4TidyUpMeister')):
                changed = copy.deepcopy(value); change(changed)
                with self.assertRaises(ValueError):
                    a.validate(changed)
            for invalid in (None, 0, 1, 'false'):
                value['options']['queue_editor_enabled'] = invalid
                with self.assertRaises(ValueError):
                    a.validate(value)
        enabled = selection(); enabled['options']['queue_editor_enabled'] = True
        a.validate(enabled)

    def test_editor_off_receipts_cover_producer_native_admission_and_completion(self):
        # Editor receipt sub-schema only: no fabricated successful native run.
        actions = [dict(role=name, actionRef=name, admittedAt=2 + index, startedAt=3 + index,
                        events=[dict(at=4 + index)])
                   for index, name in enumerate(('pickup', 'preparationEquip', 'trim', 'restore', 'returned', 'tail'))]
        samples = [dict(boundary='before-producer', at=1, ticks=0, actionRef=False, option=False, setting=False)]
        samples.extend(dict(boundary='native-admission', at=action['admittedAt'], ticks=index,
                            actionRef=action['actionRef'], option=False, setting=False)
                       for index, action in enumerate(actions, 1))
        samples.append(dict(boundary='after-completion', at=10, ticks=10, actionRef=False, option=False, setting=False))
        # Host resolves item proxies between queue construction and native admission.
        actions[1]['actionRef'] = 'ISEquipWeaponAction 0x42{ item=menu reference }'
        samples[2]['actionRef'] = 'ISEquipWeaponAction 0x42{ item=native reference }'
        ev = dict(actions=actions, editor=samples)
        for kind in ('sp', 'mp'):
            value = selection(kind); value['cases'] = ['restore-success']; value['options']['queue_editor_enabled'] = False
            self.assertEqual(v.editor_errors(ev, value), [])
            for mutate in (lambda e: e.pop('editor'), lambda e: e['editor'].pop(0),
                           lambda e: e['editor'].pop(2), lambda e: e['editor'][-1].update(at=8),
                           lambda e: e['editor'][1].update(actionRef='foreign'),
                           lambda e: e['editor'][1].update(option=True),
                           lambda e: e['editor'][1].update(setting=True),
                           lambda e: e['editor'][-1].update(ticks=0),
                           lambda e: e['actions'][0].pop('admittedAt'),
                           lambda e: e['actions'][0]['events'][0].update(at=11)):
                changed = copy.deepcopy(ev); mutate(changed)
                self.assertTrue(v.editor_errors(changed, value))
        # The scoped native stop can retire precisely one reader before admission.
        retired = dict(role='stoppedTail', actionRef='old-reader')
        ev['actions'].append(retired)
        self.assertTrue(v.editor_errors(ev, value))
        self.assertEqual(v.editor_errors(ev, value, retired), [])
        self.assertTrue(v.editor_errors(ev, value, dict(retired)))
        self.assertEqual(v.editor_errors({}, selection()), [])
        self.assertTrue(v.editor_errors(ev, selection()))

    def test_reset_trim_requires_the_server_reply_for_the_started_actor_and_episode(self):
        start = dict(state='started', kind='ISTrimBeard', token='episode', transaction=7, nativeRef='body')
        wire = dict(protocol=1, player=0, state='canceled', kind='ISTrimBeard', token='episode', transaction=7)
        stop = dict(start, state='canceled', wire=wire)
        self.assertTrue(v.reset_trim_wire_matches([start, stop], 0))
        self.assertFalse(v.reset_trim_wire_matches([start], 0))
        for key, wrong in [('player', 1), ('transaction', 8), ('token', 'other'), ('state', 'completed')]:
            self.assertFalse(v.reset_trim_wire_matches([start, dict(stop, wire=dict(wire, **{key: wrong}))], 0))

    def test_native_force_stop_raw_control_requires_exact_initial_and_final_records(self):
        # Raw record sub-schema only: never a fabricated successful native run.
        control = dict(source='ISTrimBeard.forceStop', input='native-force-stop', at=2,
            trimRef='trim', trimNative='native', before={'primary': 73}, after={'primary': 73},
            nativeStop=dict(before=dict(member=True, current=True, at=2),
                            after=dict(member=False, current=False, at=3)))
        initial = copy.deepcopy(control); initial['nativeStop'].pop('after')
        expected = [dict(case='heavy-stone-anvil-cancel', observation=value) for value in (initial, control)]
        self.assertEqual(v.raw_control_observations('heavy-stone-anvil-cancel', control), expected)
        for changed in (expected[:1], expected[1:], list(reversed(expected)), expected + expected[1:]):
            self.assertNotEqual(v.raw_control_observations('heavy-stone-anvil-cancel', control), changed)
        changed = copy.deepcopy(expected); changed[0]['observation']['trimNative']='other'
        self.assertNotEqual(v.raw_control_observations('heavy-stone-anvil-cancel', control), changed)
        panel = dict(control, source='ActionQueuePanel.List')
        self.assertEqual(v.raw_control_observations('heavy-stone-anvil-cancel', panel),
                         [dict(case='heavy-stone-anvil-cancel', observation=panel)])
        self.assertEqual(control['nativeStop']['after']['member'], False)

    def test_shared_editor_observer_accepts_admitted_unstarted_denial_only(self):
        # Admission receipt sub-schema, never a fabricated native gameplay pass.
        value = selection('sp'); value['cases'] = ['shared-complete-full-origin']
        value['options']['queue_editor_enabled'] = False
        action = dict(role='returned', actionRef='return', admittedAt=2, started=False, progress=False, events=[])
        ev = dict(shared={'sameItem': True}, actions=[action],
                  blocked=dict(returnAttempt=dict(actionRef='return', started=False)), editor=[
                      dict(boundary='before-producer', at=1, ticks=0, actionRef=False, option=False, setting=False),
                      dict(boundary='native-admission', at=2, ticks=1, actionRef='return', option=False, setting=False),
                      dict(boundary='after-completion', at=3, ticks=2, actionRef=False, option=False, setting=False)])
        self.assertEqual(v.editor_errors(ev, value), [])
        for mutate in (lambda e: e['blocked']['returnAttempt'].update(actionRef='foreign'),
                       lambda e: e['actions'][0].update(started=True),
                       lambda e: e['actions'][0].update(progress=True),
                       lambda e: e.pop('shared'),
                       lambda e: e['actions'][0].update(role='second')):
            changed=copy.deepcopy(ev);mutate(changed)
            self.assertTrue(v.editor_errors(changed,value))

    def test_active_cancel_requires_native_stop_and_exact_canceled_host_ack(self):
        # Lifecycle sub-schema only: no fabricated successful native case/run.
        action = dict(role='trim', type='ISTrimBeard', nativeRef='native', operationRef='episode',
                      events=[])
        action['ack'] = [dict(state='canceled', kind='ISTrimBeard', transaction=7,
                              token='01234567-89ab-cdef-0123-456789abcdef', nativeRef='native', operationRef='episode',
                              **{key: True for key in ('nativeSame', 'actorSame', 'queueSame', 'rootSame', 'itemSame', 'operationSame')})]
        self.assertEqual(v.lifecycle_errors(action, 'mp', canceled=True), [])
        self.assertEqual(v.lifecycle_errors(action, 'sp', canceled=True), [])
        for mutate in (lambda a: a['ack'][0].update(state='completed'),
                       lambda a: a['ack'][0].update(state='rejected'),
                       lambda a: a['ack'][0].update(nativeSame=False),
                       lambda a: a['ack'][0].update(operationRef='foreign'),
                       lambda a: a['ack'].append(copy.deepcopy(a['ack'][0])),
                       lambda a: a['events'].append(dict(boundary='begin', phase='perform', at=1, nativeRef='native'))):
            changed = copy.deepcopy(action); mutate(changed)
            self.assertTrue(v.lifecycle_errors(changed, 'mp', canceled=True))
        self.assertTrue(v.lifecycle_errors(action, 'mp'))

    def test_approach_admission_requires_exact_container_array_and_token(self):
        # This tests a receipt sub-schema, never a successful native case/run.
        names = ('approach', 'pickup', 'preparationEquip', 'trim', 'command')
        roles = {name: [dict(actionRef=name, operationRef='episode', allocated=True)] for name in names}
        roles['pickup'][0]['sourceRef'] = 'canonical-source'
        ids = {'bag': {'id': 42}}
        ev = dict(producerQueue=list(names), producerEntries=[dict(position=index, actionRef=name, role=name,
                  operationRef='episode', sameToken=True, actorSame=True, queueEntrySame=True)
                  for index, name in enumerate(names, 1)],
                  approach=dict(actionRef='approach', position=1, type='ISQueueActionsAction', bagId=42,
                                containerRef='canonical-source', operationRef='episode', sourceBound=True,
                                pickupSourceSame=True, canonicalBag=True, actorSame=True, sameToken=True,
                                queueSame=True, listSame=True, queueEntrySame=True))
        self.assertEqual(v.producer_errors(ev, roles, ids), [])
        for field, value in [('sourceBound', False), ('bagId', 99), ('position', 2), ('containerRef', 'foreign'),
                             ('operationRef', 'foreign'), ('queueEntrySame', False), ('listSame', False), ('actorSame', False)]:
            changed = copy.deepcopy(ev); changed['approach'][field] = value
            self.assertTrue(v.producer_errors(changed, roles, ids), field)
        changed = copy.deepcopy(ev); changed['producerEntries'][1]['position'] = 1
        self.assertTrue(v.producer_errors(changed, roles, ids))
        changed = copy.deepcopy(ev); changed['producerQueue'] = list(reversed(names))
        self.assertTrue(v.producer_errors(changed, roles, ids))
        changed = copy.deepcopy(roles); changed['pickup'][0]['operationRef'] = 'foreign'
        self.assertTrue(v.producer_errors(ev, changed, ids))

    def test_scissors_cases_keep_exact_borrowed_return_and_independent_appearance(self):
        for case in ('trim-scissors', 'cut-hair-scissors'):
            ids, _, _ = control_observation(case)
            ids['items']['razor']['type'] = 'Base.Scissors'
            ids['baseline']['items'][1]['type'] = 'Base.Scissors'
            ids['baseline']['appearance'].update(hair='Fabian', nonAttached=False)
            if case == 'cut-hair-scissors':
                ids.update(initialHair='Fabian', targetHair='Bald')
            final = v.expected(ids, True)
            self.assertEqual(final['primary'], ids['items']['previous']['id'])
            self.assertEqual(final['items'], ids['baseline']['items'])
            self.assertEqual(final['origin'], ids['baseline']['origin'])
            self.assertEqual(final['tail']['pages'], ids['items']['tail']['total'])
            appearance = copy.deepcopy(ids['baseline']['appearance'])
            appearance['hair' if case == 'cut-hair-scissors' else 'beard'] = 'Bald' if case == 'cut-hair-scissors' else 'Moustache'
            self.assertEqual(final['appearance'], appearance)
            self.assertEqual(v.item_types(case)['razor'], 'Base.Scissors')
            for role in ('pickup', 'returned'):
                pickup = role == 'pickup'
                physical = dict(case=case, role=role, at=10, authority=True, itemId=73, itemType='Base.Scissors',
                    source=42 if pickup else 'root', destination='root' if pickup else 42,
                    sourceCount=0, destinationCount=1, canonical=True, bagCanonical=True)
                self.assertEqual(v.physical_transfer_errors(physical, ids, role, True), [])
                for field, value in (('itemType', 'Base.Razor'), ('itemId', 99), ('bagCanonical', False)):
                    changed = dict(physical, **{field: value})
                    self.assertTrue(v.physical_transfer_errors(changed, ids, role, True))
            receipts = [dict(case=case, role=role, at=10 + index, authority=True, itemId=73, itemType='Base.Scissors',
                source=42 if role == 'pickup' else 'root', destination='root' if role == 'pickup' else 42,
                sourceCount=0, destinationCount=1, canonical=True, bagCanonical=True)
                for index, role in enumerate(('pickup', 'returned'))]
            self.assertEqual(v.authority_transfer_errors(dict(transfers=receipts), ids), [])
            self.assertTrue(v.authority_transfer_errors(dict(transfers=receipts[:1]), ids))

    def test_prepared_scissors_exact_type_and_actual_hair_change_are_required(self):
        for case in ('trim-scissors', 'cut-hair-scissors'):
            ids, _, _ = control_observation(case)
            baseline = ids['baseline']; baseline['male'] = True
            for item in baseline['items']:
                item.update(canonical=True, condition=10, favorite=True, count=1)
            target = dict(x=10, y=10, z=0)
            ids['placement'] = target
            ids['placementProof'] = dict(mode='replica', target=target,
                actual=dict(x=10.5, y=10.5, z=0, square=target, currentSquare=target),
                teleports=0, stableMs=500, quietMs=0, elapsedMs=500, centered=True, centers=0)
            v.validate_prepared(ids, selection())
            for mutate in (lambda i: i['items']['razor'].update(type='Base.Razor'),
                           lambda i: i['baseline']['items'][1].update(container='root')):
                changed = copy.deepcopy(ids); mutate(changed)
                with self.assertRaises(ValueError):
                    v.validate_prepared(changed, selection())
            if case == 'cut-hair-scissors':
                for mutate in (lambda i: i.update(initialHair='Bald'), lambda i: i.update(targetHair='Fabian'),
                               lambda i: i['baseline']['appearance'].update(nonAttached='PonyTail')):
                    changed = copy.deepcopy(ids); mutate(changed)
                    with self.assertRaises(ValueError):
                        v.validate_prepared(changed, selection())

    @unittest.skipUnless(shutil.which('luajit'), 'LuaJIT unavailable')
    def test_native_fixture_expected_scissors_return_and_distinct_grooming_effects(self):
        # Test the shared fixture state model, not a synthetic native pass receipt.
        script = r'''
package.preload.QueueEnergyPlacement=function()return {}end
local F=assert(loadfile(arg[1]))()
for _,case in ipairs({'trim-scissors','cut-hair-scissors'})do
 local ids={case=case,initialBeard='LongScruffy',targetBeard='Moustache',initialHair='Fabian',targetHair='Bald',
  items={razor={id=73},previous={id=74},tail={total=10}},
  baseline={appearance={beard='LongScruffy',hair='Fabian',nonAttached=false},primary=74,
   tail={pages=8,characterPages=8},origin={sourceCount=1},items={{id=73,container=42}}}}
 local final=F.expected(ids)
 assert(F.returnedCase(case)and final.primary==74 and final.items[1].container==42 and final.origin.sourceCount==1)
 assert(final.tail.pages==10 and final.tail.characterPages==10)
 assert(final.appearance.beard==(case=='trim-scissors'and'Moustache'or'LongScruffy'))
 assert(final.appearance.hair==(case=='cut-hair-scissors'and'Bald'or'Fabian'))
 assert(ids.baseline.appearance.beard=='LongScruffy'and ids.baseline.appearance.hair=='Fabian')
end
'''
        result = subprocess.run(['luajit', '-', str(PROJECT / 'tests/native_queue/razor-restoration/shared/QueueRazorRestoration.lua')],
                                input=script, text=True, capture_output=True)
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)

    def test_empty_primary_exact_secondary_and_borrowed_return_state(self):
        ids, _, _ = control_observation('empty-primary')
        baseline = ids['baseline']; baseline['male'] = True
        for item in baseline['items']:
            item.update(canonical=True, condition=10, favorite=True, count=1)
        target = dict(x=10, y=10, z=0)
        ids['placement'] = target
        ids['placementProof'] = dict(mode='replica', target=target,
            actual=dict(x=10.5, y=10.5, z=0, square=target, currentSquare=target),
            teleports=0, stableMs=500, quietMs=0, elapsedMs=500, centered=True, centers=0)
        v.validate_prepared(ids, selection())
        final = v.expected(ids, True)
        self.assertIs(final['primary'], False)
        self.assertEqual(final['secondary'], ids['items']['previous']['id'])
        self.assertEqual(final['items'][1]['container'], ids['bag']['id'])
        self.assertEqual(final['tail']['pages'], ids['items']['tail']['total'])
        self.assertEqual(v.borrowed_snapshot(ids)['secondary'], final['secondary'])
        for mutate in (lambda i: i['baseline'].update(primary=i['items']['previous']['id']),
                       lambda i: i['baseline'].update(primary=0),
                       lambda i: i['baseline'].update(secondary=False),
                       lambda i: i['baseline'].update(secondary=i['items']['replacement']['id'])):
            changed = copy.deepcopy(ids); mutate(changed)
            with self.assertRaises(ValueError): v.validate_prepared(changed, selection())

    def test_empty_primary_requires_completed_native_unequip_before_exact_return(self):
        # Focused receipt sub-schema checks, never a fabricated native pass.
        ids, _, _ = control_observation('empty-primary')
        for kind in ('sp', 'mp'):
            restore = dict(role='restore', type='ISUnequipAction', actionRef='unequip', nativeRef='native',
                operationRef='episode', startedAt=10,
                events=[dict(boundary=boundary, phase=phase, at=11 + index, nativeRef='native', succeeded=True)
                        for index, (boundary, phase) in enumerate((('begin', 'perform'), ('finish', 'perform'),
                             ('begin', 'complete'), ('finish', 'complete'))) if kind == 'sp' or phase == 'perform'], ack=[])
            if kind == 'mp':
                restore['ack'] = [dict(state='completed', at=14, kind='ISUnequipAction', transaction=7,
                    token='01234567-89ab-cdef-0123-456789abcdef', nativeRef='native', operationRef='episode',
                    **{key: True for key in ('nativeSame', 'actorSame', 'queueSame', 'rootSame', 'itemSame', 'operationSame')})]
            returned = dict(actionRef='return', admittedAt=15, startedAt=16)
            roles = dict(restore=[restore], returned=[returned])
            snapshot = v.expected(ids, kind == 'sp'); snapshot.pop('authority')
            snapshot['origin']['sourceCount'] = 0; snapshot['items'][1]['container'] = 'root'
            snapshot['tail'].update(pages=8, characterPages=8)
            ev = dict(restoreBoundary=dict(at=15, actionRef='unequip', nativeRef='native', returnRef='return', snapshot=snapshot))
            self.assertEqual(v.lifecycle_errors(restore, kind), [])
            self.assertEqual(v.restore_boundary_errors(ev, roles, ids, kind), [])
            for mutate in (lambda e: e.pop('restoreBoundary'),
                           lambda e: e['restoreBoundary'].update(actionRef='foreign'),
                           lambda e: e['restoreBoundary'].update(nativeRef='foreign'),
                           lambda e: e['restoreBoundary'].update(returnRef='foreign'),
                           lambda e: e['restoreBoundary'].update(at=17),
                           lambda e: e['restoreBoundary']['snapshot'].update(primary=73),
                           lambda e: e['restoreBoundary']['snapshot'].update(primary=0),
                           lambda e: e['restoreBoundary']['snapshot'].update(secondary=False),
                           lambda e: e['restoreBoundary']['snapshot']['items'][1].update(container=42),
                           lambda e: e['restoreBoundary']['snapshot']['tail'].update(pages=9)):
                changed = copy.deepcopy(ev); mutate(changed)
                self.assertTrue(v.restore_boundary_errors(changed, roles, ids, kind))
            changed = copy.deepcopy(roles)
            terminal = changed['restore'][0]['events'][-1] if kind == 'sp' else changed['restore'][0]['ack'][0]
            terminal['at'] = 17
            self.assertTrue(v.restore_boundary_errors(ev, changed, ids, kind))
            changed = copy.deepcopy(roles)
            changed['restore'][0]['events' if kind == 'sp' else 'ack'] = []
            self.assertTrue(v.restore_boundary_errors(ev, changed, ids, kind))
            if kind == 'mp':
                for mutate in (lambda a: a['ack'][0].update(state='rejected'),
                               lambda a: a['ack'][0].update(kind='ISEquipWeaponAction'),
                               lambda a: a['ack'][0].update(itemSame=False)):
                    changed = copy.deepcopy(restore); mutate(changed)
                    self.assertTrue(v.lifecycle_errors(changed, kind))
        old_ids, _, _ = control_observation('restore-success')
        self.assertTrue(v.restore_boundary_errors(ev, roles, old_ids, 'sp'))

    @unittest.skipUnless(shutil.which('luajit'), 'LuaJIT unavailable')
    def test_native_fixture_empty_primary_keeps_exact_secondary_and_tool_origin(self):
        script = r'''
package.preload.QueueEnergyPlacement=function()return {}end
local F=assert(loadfile(arg[1]))()
local ids={case='empty-primary',initialBeard='LongScruffy',targetBeard='Moustache',
 items={razor={id=73},previous={id=74},tail={total=10}},
 baseline={appearance={beard='LongScruffy'},primary=false,secondary=74,
  tail={pages=8,characterPages=8},origin={sourceCount=1},items={{id=73,container=42}}}}
local final=F.expected(ids)
assert(F.returnedCase(ids.case)and final.primary==false and final.secondary==74)
assert(final.items[1].container==42 and final.origin.sourceCount==1)
assert(final.tail.pages==10 and final.tail.characterPages==10 and final.appearance.beard=='Moustache')
assert(ids.baseline.primary==false and ids.baseline.secondary==74 and ids.baseline.tail.pages==8)
'''
        result = subprocess.run(['luajit', '-', str(PROJECT / 'tests/native_queue/razor-restoration/shared/QueueRazorRestoration.lua')],
                                input=script, text=True, capture_output=True)
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)

    def test_haircut_host_completion_uses_native_cut_hair_ack(self):
        action = dict(role='trim', type='ISCutHair', nativeRef='native', operationRef='episode',
            events=[dict(boundary=boundary, phase='perform', at=10, nativeRef='native', succeeded=True)
                    for boundary in ('begin', 'finish')],
            ack=[dict(state='completed', kind='ISCutHair', transaction=7,
                token='01234567-89ab-cdef-0123-456789abcdef', nativeRef='native', operationRef='episode',
                **{key: True for key in ('nativeSame', 'actorSame', 'queueSame', 'rootSame', 'itemSame', 'operationSame')})])
        self.assertEqual(v.grooming('cut-hair-scissors'), ('ISCharacterScreen.onCutHair', 'ISCutHair', 'Bald'))
        self.assertEqual(v.lifecycle_errors(action, 'mp'), [])
        for mutate in (lambda a: a['ack'][0].update(kind='ISTrimBeard'),
                       lambda a: a['ack'][0].update(state='canceled'),
                       lambda a: a['ack'][0].update(itemSame=False)):
            changed = copy.deepcopy(action); mutate(changed)
            self.assertTrue(v.lifecycle_errors(changed, 'mp'))

    def test_short_host_return_needs_the_entire_paid_transaction_and_authority(self):
        ids = dict(case='restore-success', bag=dict(id=42), items={'razor': dict(id=73, type='Base.Razor')})
        physical = dict(case=ids['case'], role='returned', at=20, authority=False, itemId=73, itemType='Base.Razor',
                        source='root', destination=42, sourceCount=0, destinationCount=1, canonical=True, bagCanonical=True)
        authority = dict(transfers=[dict(physical, authority=True, role='pickup', source=42, destination='root', at=1),
                                    dict(physical, authority=True)])
        paid = dict(at=20, boundary='begin-perform', transaction=7, done=True, rejected=False, duration=9,
                    physical=physical, itemState='canonical-replica', itemExact=True, itemCanonical=True,
                    nativeRef='native', operationRef='episode', nativeSame=True, actorSame=True, operationSame=True,
                    sourceSame=True, destinationSame=True, queueSame=True, rootSame=True)
        pending = dict(paid, at=10, boundary='poll', done=False, itemState='original', duration=0,
                       physical=dict(physical, at=10, sourceCount=1, destinationCount=0))
        retired = dict(paid, at=22, boundary='finish-perform', transaction=0, done=False, duration=False)
        action = dict(role='returned', nativeRef='native', operationRef='episode', ack=[], started=True, allocated=True,
                      startedAt=11, progress=False, effectiveDuration=9, transfers=[pending, paid, retired],
                      events=[dict(boundary='begin', phase='perform', at=21, nativeRef='native'),
                              dict(boundary='finish', phase='perform', at=23, nativeRef='native', succeeded=True)])
        self.assertTrue(v.return_between_polls(action, ids, 'mp', authority))
        self.assertFalse(v.return_between_polls(action, ids, 'sp', authority))
        for mutate in (lambda a: a.update(role='pickup'), lambda a: a.pop('progress'),
                       lambda a: a.update(started=False), lambda a: a.update(startedAt=21),
                       lambda a: a['transfers'].pop(0), lambda a: a['transfers'][0].update(transaction=6),
                       lambda a: a['transfers'][0]['physical'].update(sourceCount=0, destinationCount=1),
                       lambda a: a['transfers'][1].update(done=False), lambda a: a['transfers'][1].update(duration=8),
                       lambda a: a['transfers'][1]['physical'].update(itemId=99),
                       lambda a: a['transfers'][1].update(itemCanonical=False),
                       lambda a: a['transfers'][2].update(transaction=7),
                       lambda a: a['events'][1].update(succeeded=False)):
            changed = copy.deepcopy(action)
            mutate(changed)
            self.assertFalse(v.return_between_polls(changed, ids, 'mp', authority))
        authority['transfers'].pop()
        self.assertFalse(v.return_between_polls(action, ids, 'mp', authority))

    def test_host_transfer_uses_inventory_transaction_and_canonical_identity(self):
        # Sub-schema observations only; these are not native run/pass receipts.
        ids = dict(case='restore-success', bag=dict(id=42), items={'razor': dict(id=73, type='Base.Razor')})
        physical = dict(case=ids['case'], role='pickup', at=10, authority=False, itemId=73, itemType='Base.Razor',
                        source=42, destination='root', sourceCount=0, destinationCount=1, canonical=True, bagCanonical=True)
        sample = dict(at=10, boundary='begin-perform', transaction=7, done=True, rejected=False, duration=30,
                      physical=physical, itemState='canonical-replica', itemExact=True, itemCanonical=True,
                      nativeRef='native', operationRef='episode', nativeSame=True, actorSame=True, operationSame=True,
                      sourceSame=True, destinationSame=True, queueSame=True, rootSame=True)
        action = dict(role='pickup', nativeRef='native', operationRef='episode', ack=[], transfers=[sample])
        self.assertEqual(v.transfer_errors(action, ids, 'mp'), [])
        cleared = copy.deepcopy(sample); cleared.update(boundary='finish-perform', transaction=0, done=False, itemState='nil', itemCanonical=False)
        action['transfers'].append(cleared)
        self.assertEqual(v.transfer_errors(action, ids, 'mp'), [])
        for mutate in (lambda a: a['transfers'][0].update(sourceSame=False),
                       lambda a: a['transfers'][0].update(itemExact=False),
                       lambda a: a['transfers'][0].update(rejected=True),
                       lambda a: a.update(ack=[dict(state='completed', token='invented')]),
                       lambda a: a['transfers'][0]['physical'].update(itemId=99),
                       lambda a: a['transfers'].reverse()):
            changed = copy.deepcopy(action); mutate(changed)
            self.assertTrue(v.transfer_errors(changed, ids, 'mp'))
        authority = copy.deepcopy(physical); authority['authority'] = True
        receipt = dict(transfers=[authority])
        intent_ids = copy.deepcopy(ids); intent_ids['case'] = 'new-primary-intent'; authority['case'] = intent_ids['case']
        self.assertEqual(v.authority_transfer_errors(receipt, intent_ids), [])
        authority['destinationCount'] = 0; authority['sourceCount'] = 1
        self.assertTrue(v.authority_transfer_errors(receipt, intent_ids))

    def test_origin_authority_and_visible_debt_keep_are_exact(self):
        for case in ('full-origin', 'unavailable-origin', 'keep-return'):
            ids, roles, ev = control_observation(case)
            self.assertEqual(v.control_errors(ev, roles, ids), [], case)
            for mutate in (lambda e: e['origin'].update(authority=False),
                           lambda e: e['origin'].update(itemId=99),
                           lambda e: e['origin']['before'].update(primary=99),
                           lambda e: e['control'].update(trimDelta=1),
                           lambda e: e['control'].update(accepted=False),
                           lambda e: e['blocked']['debts'][0].update(itemId=99),
                           lambda e: e['blocked']['snapshot']['items'].pop(),
                           lambda e: e['blocked']['ui'].update(visible=False),
                           lambda e: e['blocked'].update(tailRef='foreign')):
                changed = copy.deepcopy(ev); mutate(changed)
                self.assertTrue(v.control_errors(changed, roles, ids), case)
        ids, roles, ev = control_observation('keep-return')
        for mutate in (lambda e: e['keep'].update(id=99), lambda e: e['keep'].update(tailProgress=False),
                       lambda e: e['keep'].update(queueActive=False), lambda e: e['keep']['after'].update(primary=99),
                       lambda e: e.update(debts=copy.deepcopy(e['blocked']['debts']))):
            changed = copy.deepcopy(ev); mutate(changed)
            self.assertTrue(v.control_errors(changed, roles, ids))

    def test_host_capacity_replica_is_explicit_and_authority_bound(self):
        ids, roles, ev = control_observation('full-origin')
        self.assertTrue(v.control_errors(ev, roles, ids, 'mp'))
        ev['originReplica'] = dict(source='authority-confirmed-capacity', case='full-origin', at=4, authorityAt=3,
            requestedAt=2, bagId=42, itemId=73, capacityBefore=28, roomBefore=True, capacityAfter=0, roomAfter=False,
            trimRef='trim', trimNative='native', trimDelta=0.5, before=copy.deepcopy(ev['control']['before']),
            after=copy.deepcopy(ev['control']['before']), unchanged=True)
        self.assertEqual(v.control_errors(ev, roles, ids, 'mp'), [])
        self.assertTrue(v.control_errors(ev, roles, ids, 'sp'))
        for mutate in (lambda e: e['originReplica'].update(authorityAt=99),
                       lambda e: e['originReplica'].update(trimDelta=1),
                       lambda e: e['originReplica'].update(itemId=99),
                       lambda e: e['originReplica'].update(roomAfter=True),
                       lambda e: e['originReplica']['after'].update(primary=99)):
            changed = copy.deepcopy(ev); mutate(changed)
            self.assertTrue(v.control_errors(changed, roles, ids, 'mp'))

    def test_active_cancel_matches_real_header_members_and_unchanged_grooming(self):
        ids, roles, ev = control_observation('cancel-active')
        control = ev['control']; control.update(source='ActionQueuePanel.List', input='programmatic-press-release',
            after=copy.deepcopy(control['before']), reason=False, targetRef='trim', operationRef='episode',
            members=['trim', 'command'], **{key: True for key in ('header', 'hitTested', 'pressCaptured', 'tailQueued')})
        before = dict(at=2, actionRef='trim', nativeRef='native', member=True, current=True, beard='LongScruffy',
                      **{key: True for key in ('actionSame', 'nativeSame', 'actorSame', 'queueSame', 'rootSame')})
        after = dict(before, at=3, member=False, current=False, boundary='after-release', snapshot=copy.deepcopy(control['before']))
        control['nativeStop'] = dict(before=before, after=after)
        ev = dict(control=control)
        self.assertEqual(v.control_errors(ev, roles, ids), [])
        for mutate in (lambda e: e['control'].update(members=['trim', 'tail']),
                       lambda e: e['control'].update(operationRef='foreign'),
                       lambda e: e['control'].update(pressCaptured=False),
                       lambda e: e['control'].update(trimNative='foreign'),
                       lambda e: e['control']['after']['appearance'].update(beard='Moustache'),
                       lambda e: e['control']['nativeStop']['after'].update(member=True),
                       lambda e: e['control']['nativeStop']['after'].update(nativeRef='foreign'),
                       lambda e: e['control']['nativeStop']['after'].update(at=10)):
            changed = copy.deepcopy(ev); mutate(changed)
            self.assertTrue(v.control_errors(changed, roles, ids))
        self.assertEqual(v.expected(ids, True)['appearance']['beard'], 'LongScruffy')
        self.assertEqual(v.expected(ids, True)['primary'], ids['items']['razor']['id'])
        self.assertEqual(v.expected(ids, True)['items'][1]['container'], 'root')

    def test_unfinished_grooming_retains_native_grip_without_location_or_belt_cleanup(self):
        for case in v.CANCEL_CASES:
            ids, _, _ = control_observation(case)
            before = copy.deepcopy(ids['baseline'])
            result = v.expected(ids, True)
            self.assertEqual(result['primary'], ids['items']['replacement' if case == v.SHARED_STEP_CASE else 'razor']['id'])
            self.assertEqual(result['appearance']['beard'], ids['initialBeard'])
            self.assertEqual(result['origin']['sourceCount'], 0)
            tool = next(item for item in result['items'] if item['id'] == ids['items']['razor']['id'])
            self.assertEqual(tool['container'], 'root')
            if case in v.BELT_CASES:
                self.assertFalse(result['belt']['occupant'])
                self.assertEqual(result['belt']['tool'], ids['baseline']['belt']['tool'])
            if case in v.SHARED_CASES:
                self.assertEqual(result['appearance']['hair'], ids['targetHair'])
            self.assertEqual(ids['baseline'], before)
        self.assertNotIn('cancel-active', v.RETURNED_CASES)
        for case in ('restore-success', 'trim-scissors', 'cut-hair-scissors'):
            ids, _, _ = control_observation(case)
            self.assertEqual(v.expected(ids, True)['primary'], ids['items']['previous']['id'])
            self.assertEqual(v.expected(ids, True)['origin']['sourceCount'], 1)

    def test_canceled_original_command_cannot_be_admitted_retokened_or_expanded(self):
        roles = dict(trim=[dict(operationRef='original')], command=[dict(operationRef='original', type='ISQueueActionsAction',
                     allocated=False, started=False, progress=False, events=[], ack=[])])
        self.assertEqual(v.canceled_cleanup_errors(roles), [])
        for change in (dict(allocated=True), dict(started=True), dict(progress=True),
                       dict(events=[dict(phase='perform')]), dict(ack=[dict(state='completed')]),
                       dict(operationRef='fresh-cleanup'), dict(type='ISEquipWeaponAction'),
                       dict(transfers=[dict(itemId=1)]), dict(admittedAt=10), dict(nativeRef='native'),
                       dict(operationTransition={}), dict(originalOperationRef='original')):
            changed = copy.deepcopy(roles); changed['command'][0].update(change)
            self.assertTrue(v.canceled_cleanup_errors(changed))
        for role in ('restore', 'returned', 'heavyPickup'):
            changed = copy.deepcopy(roles); changed[role] = [dict(operationRef='original')]
            self.assertTrue(v.canceled_cleanup_errors(changed))

    def test_native_fixture_expected_unfinished_and_shared_successor_disposition(self):
        from lupa.lua51 import LuaRuntime
        lua = LuaRuntime()
        lua.globals().fixturePath = str(PROJECT / 'tests/native_queue/razor-restoration/shared/QueueRazorRestoration.lua')
        lua.execute("""
            package.preload.QueueEnergyPlacement=function()return {}end
            local F=assert(loadfile(fixturePath))()
            for _,case in ipairs({'heavy-stone-anvil-cancel','cancel-active','belt-scissors-cancel','shared-full-origin','shared-unavailable-origin'})do
                local ids={case=case,initialBeard='LongScruffy',targetBeard='Moustache',initialHair='Fabian',targetHair='Bald',bag={id=42},
                    items={razor={id=73},previous={id=74},tail={total=10}},
                    baseline={appearance={beard='LongScruffy',hair='Fabian'},primary=74,secondary=false,worn={{id=42}},
                        tail={pages=8,characterPages=8},origin={sourceCount=1},items={{id=73,container=42},{id=42,container='root'}},
                        belt={occupant=73,tool={slot=4}}}}
                if F.beltCase(case)then ids.baseline.items[1].container='root';ids.baseline.origin.sourceCount=0 end
                if F.heavyCase(case)then
                    ids.baseline.secondary=74;ids.baseline.heavy={state='root',rootPresent=true,worldPresent=false}
                    ids.baseline.items[#ids.baseline.items+1]={id=74,container='root'}
                end
                local final=F.expected(ids)
                assert(F.cancelCase(case)and not F.returnedCase(case)and final.primary==73)
                assert(final.appearance.beard=='LongScruffy'and final.items[1].container=='root')
                if F.sharedCase(case)then assert(final.appearance.hair=='Bald')end
                if F.heavyCase(case)then assert(final.secondary==false and final.heavy.state=='world'and not final.heavy.rootPresent and final.heavy.worldPresent)end
                if F.beltCase(case)then assert(final.belt.occupant==false and final.belt.tool.slot==4)
                else assert(final.origin.sourceCount==0)end
                assert(ids.baseline.primary==74 and ids.baseline.tail.pages==8)
            end
        """)

    def test_mutable_kahlua_diagnostics_keep_only_exact_action_identity(self):
        self.assertEqual(v.action_key('ISTrimBeard 0x123{ item=razor }'),
                         v.action_key('ISTrimBeard 0x123{ item=razor, action=native }'))
        self.assertNotEqual(v.action_key('ISTrimBeard 0x123{}'), v.action_key('ISTrimBeard 0x124{}'))
        self.assertNotEqual(v.action_key('ISTrimBeard 0x123{}'), v.action_key('ISCutHair 0x123{}'))
        self.assertNotEqual(v.action_key('ISTrimBeard 0x123{}'), v.action_key('ISTrimBeard 0x0123{}'))

    def test_only_exact_sp_admission_failure_accepts_native_nan_duration_diagnostic(self):
        nan = {'__queueNonfiniteNumber': 'nan'}
        self.assertTrue(v.denied_duration(nan, 'admission', 'sp'))
        for value, reason, kind in ((nan, 'server', 'mp'), (nan, 'admission', 'mp'), (nan, 'unmoved', 'sp'),
                                    ({'__queueNonfiniteNumber': '+inf'}, 'admission', 'sp'),
                                    (dict(nan, foreign=True), 'admission', 'sp'), (float('nan'), 'admission', 'sp')):
            self.assertFalse(v.denied_duration(value, reason, kind))

    def test_full_origin_native_admission_failure_is_not_successful_transfer(self):
        ids, _, ev = control_observation('full-origin')
        action = dict(role='returned', actionRef='return', itemId=73, operationRef='episode',
                      allocated=False, started=False, progress=False, events=[], ack=[], transfers=[])
        attempt = dict(at=11, actionRef='return', nativeRef='native-return', itemId=73, reason='admission',
                       allocated=True, started=False, progress=False, queued=False,
                       physical=dict(case=ids['case'], role='returned', at=11, authority=False,
                                     itemId=73, itemType='Base.Razor', source='root', destination=42,
                                     sourceCount=1, destinationCount=0, canonical=True, bagCanonical=True))
        ev['blocked']['returnAttempt'] = attempt
        self.assertEqual(v.denied_return_errors(action, ev, ids, 'mp'), [])
        polled = copy.deepcopy(action); polled.update(allocated=True, nativeRef='native-return', effectiveDuration=0)
        polled['transfers'] = [dict(at=10, boundary='poll', transaction=0, done=False, rejected=False, duration=False,
            physical=copy.deepcopy(attempt['physical']), itemState='original', nativeRef='native-return', operationRef='episode',
            **{key: True for key in ('itemExact', 'nativeSame', 'actorSame', 'operationSame', 'sourceSame', 'destinationSame', 'queueSame', 'rootSame')})]
        self.assertEqual(v.denied_return_errors(polled, ev, ids, 'mp'), [])
        for field, value in (('transaction', 1), ('done', True), ('rejected', True), ('sourceSame', False), ('boundary', 'begin-perform')):
            changed = copy.deepcopy(polled); changed['transfers'][0][field] = value
            self.assertTrue(v.denied_return_errors(changed, ev, ids, 'mp'))
        for mutate in (lambda a,e: e['blocked']['returnAttempt'].update(allocated=False),
                       lambda a,e: e['blocked']['returnAttempt'].update(queued=True),
                       lambda a,e: e['blocked']['returnAttempt']['physical'].update(sourceCount=0, destinationCount=1),
                       lambda a,e: a.update(started=True), lambda a,e: a.update(ack=[dict(state='completed')]),
                       lambda a,e: e['blocked']['returnAttempt'].update(reason='server')):
            changed_action, changed_ev = copy.deepcopy(action), copy.deepcopy(ev); mutate(changed_action, changed_ev)
            self.assertTrue(v.denied_return_errors(changed_action, changed_ev, ids, 'mp'))

    def test_host_rejected_return_requires_exact_inventory_transaction_and_native_stop(self):
        ids, _, ev = control_observation('full-origin')
        ev['blocked']['debts'][0]['reason'] = 'server'
        physical = dict(case=ids['case'], role='returned', at=11, authority=False,
                        itemId=73, itemType='Base.Razor', source='root', destination=42,
                        sourceCount=1, destinationCount=0, canonical=True, bagCanonical=True)
        ev['blocked']['returnAttempt'] = dict(at=12, actionRef='return', nativeRef='native-return', itemId=73,
            reason='server', allocated=True, started=True, progress=True, queued=False, physical=physical)
        sample = dict(at=11, nativeRef='native-return', operationRef='episode', boundary='begin-stop',
            transaction=21, rejected=True, done=False, physical=copy.deepcopy(physical), itemState='canonical-replica',
            **{key: True for key in ('itemExact', 'nativeSame', 'actorSame', 'operationSame', 'sourceSame', 'destinationSame', 'queueSame', 'rootSame')})
        action = dict(role='returned', actionRef='return', nativeRef='native-return', itemId=73, operationRef='episode',
            allocated=True, started=True, progress=True, ack=[], transfers=[sample],
            events=[dict(at=11+index, boundary=boundary, phase='stop', nativeRef='native-return', succeeded=True)
                    for index, boundary in enumerate(('begin', 'finish'))])
        self.assertEqual(v.denied_return_errors(action, ev, ids, 'mp'), [])
        for mutate in (lambda a: a['transfers'][0].update(rejected=False),
                       lambda a: a['transfers'][0].update(sourceSame=False),
                       lambda a: a['transfers'][0].update(done=True),
                       lambda a: a['transfers'][0].update(transaction=0),
                       lambda a: a['events'][0].update(phase='perform'),
                       lambda a: a['transfers'][0]['physical'].update(sourceCount=0, destinationCount=1),
                       lambda a: a['transfers'].append(dict(a['transfers'][0], transaction=22))):
            changed = copy.deepcopy(action); mutate(changed)
            self.assertTrue(v.denied_return_errors(changed, ev, ids, 'mp'))
        self.assertTrue(v.denied_return_errors(action, ev, ids, 'sp'))

    def test_equipment_cases_batch_in_sp_and_menu_host(self):
        cases = [case for case in a.CASES if case in v.EQUIPMENT_CASES]
        for kind in ('sp', 'mp'):
            value = selection(kind); value['cases'] = cases
            a.validate(value)
        definitions = {row['id']: row for row in a.definitions()['razor-restoration']['cases']}
        for case in cases:
            self.assertEqual(definitions[case]['kinds'], ['sp', 'mp'])

    def test_equipment_seed_and_exact_hands_follow_native_effects(self):
        for case in v.EQUIPMENT_CASES:
            ids, _, _ = control_observation(case)
            baseline = ids['baseline']; baseline['male'] = True
            for item in baseline['items']:
                item.update(canonical=True, condition=10, favorite=True, count=1)
            target = dict(x=10, y=10, z=0)
            ids['placement'] = target
            ids['placementProof'] = dict(mode='replica', target=target,
                actual=dict(x=10.5, y=10.5, z=0, square=target, currentSquare=target),
                teleports=0, stableMs=500, quietMs=0, elapsedMs=500, centered=True, centers=0)
            v.validate_prepared(ids, selection())
            expected_type = {'mandatory-both-stone-wheel': 'Base.StoneWheelSmall',
                             'mandatory-both-wood-axe-new-primary-intent': 'Base.WoodAxe',
                             **{case: 'Base.StoneAnvil' for case in v.HEAVY_CASES}}.get(case, 'Base.Axe')
            self.assertEqual(ids['items']['previous']['type'], expected_type)
            self.assertEqual(baseline['primary'], ids['items']['previous']['id'])
            held_secondary = ids['items']['secondary']['id'] if case in v.ONE_HANDED_AXE_CASES else baseline['primary']
            borrowed_secondary = held_secondary if case in v.ONE_HANDED_AXE_CASES else False
            self.assertEqual(baseline['secondary'], held_secondary)
            borrowed = v.borrowed_snapshot(ids)
            self.assertEqual(borrowed['primary'], ids['items']['razor']['id'])
            self.assertEqual(borrowed['secondary'], borrowed_secondary)
            final = v.expected(ids, True)
            if case in v.INTENT_CASES:
                self.assertEqual(final['primary'], ids['items']['replacement']['id'])
                self.assertEqual(final['secondary'], borrowed_secondary)
                self.assertEqual(final['items'][1]['container'], 'root')
                self.assertEqual(final['origin']['sourceCount'], 0)
            elif case == v.STOP_AFTER_PICKUP:
                self.assertEqual(final['primary'], ids['items']['razor']['id'])
                self.assertFalse(final['secondary'])
                self.assertEqual(final['heavy']['state'], 'root')
                self.assertEqual(final['appearance']['beard'], ids['targetBeard'])
                self.assertEqual(final['origin']['sourceCount'], 0)
            elif case == 'heavy-stone-anvil-cancel':
                self.assertEqual(final['primary'], ids['items']['razor']['id'])
                self.assertFalse(final['secondary'])
                self.assertEqual(final['heavy']['state'], 'world')
                self.assertEqual(final['appearance']['beard'], ids['initialBeard'])
                self.assertEqual(final['origin']['sourceCount'], 0)
            elif case == v.UNAVAILABLE_HEAVY:
                self.assertEqual(final['primary'], ids['items']['razor']['id'])
                self.assertFalse(final['secondary'])
                self.assertEqual(final['heavy']['state'], 'unavailable')
                self.assertEqual(final['origin']['sourceCount'], 0)
            else:
                self.assertEqual(final['primary'], ids['items']['previous']['id'])
                self.assertEqual(final['secondary'], held_secondary)
                self.assertEqual(final['items'][1]['container'], ids['bag']['id'])
                self.assertEqual(final['origin']['sourceCount'], 1)
            self.assertEqual(final['tail']['pages'], ids['items']['tail']['total'])
            self.assertEqual(final['tail']['characterPages'], ids['items']['tail']['total'])
            if case in v.ONE_HANDED_AXE_CASES:
                self.assertEqual(ids['items']['secondary']['type'], 'Base.Pen')
            for mutate in (lambda i: i['baseline'].update(secondary=False),
                           lambda i: i['baseline'].update(secondary=i['items']['replacement']['id']),
                           lambda i: i['items']['previous'].update(type='Base.Hammer')):
                changed = copy.deepcopy(ids); mutate(changed)
                with self.assertRaises(ValueError): v.validate_prepared(changed, selection())

    def test_equipment_native_restore_completes_exact_hands_before_return(self):
        # Receipt sub-schema checks do not constitute a native gameplay pass.
        for case, kind in ((case, kind) for case in ('two-handed-axe', 'one-handed-axe', 'mandatory-both-stone-wheel') for kind in ('sp', 'mp')):
            ids, _, _ = control_observation(case)
            two = case in v.SHARED_HAND_CASES
            restore = native_equip_observation('restore', kind, two=two)
            roles = dict(restore=[restore], returned=[dict(actionRef='return', admittedAt=15, startedAt=16)])
            snapshot = v.expected(ids, kind == 'sp'); snapshot.pop('authority')
            snapshot['origin']['sourceCount'] = 0; snapshot['items'][1]['container'] = 'root'
            snapshot['tail'].update(pages=8, characterPages=8)
            ev = dict(restoreBoundary=dict(at=15, actionRef=restore['actionRef'], nativeRef=restore['nativeRef'], returnRef='return', snapshot=snapshot))
            self.assertEqual(v.lifecycle_errors(restore, kind), [])
            self.assertEqual(v.restore_boundary_errors(ev, roles, ids, kind), [])
            for slot in ('primary', 'secondary'):
                for invalid in (False, ids['items']['replacement']['id'], ids['items']['razor']['id']):
                    changed = copy.deepcopy(ev); changed['restoreBoundary']['snapshot'][slot] = invalid
                    self.assertTrue(v.restore_boundary_errors(changed, roles, ids, kind))
            for mutate in (lambda r: r['restore'][0].update(equipTwoHands=not two),
                           lambda r: r['restore'][0].update(equipPrimary=False),
                           lambda r: r['restore'][0].update(**{'events' if kind == 'sp' else 'ack': []}),
                           lambda r: r['returned'][0].update(admittedAt=13)):
                changed = copy.deepcopy(roles); mutate(changed)
                self.assertTrue(v.restore_boundary_errors(ev, changed, ids, kind))

    def test_equipment_new_intent_keeps_unpaid_exact_razor_debt(self):
        for case in ('two-handed-axe-new-primary-intent', 'one-handed-axe-new-primary-intent', 'mandatory-both-wood-axe-new-primary-intent'):
            ids, _, _ = control_observation(case)
            roles = dict(trim=[dict(actionRef='trim', nativeRef='native-trim', operationRef='borrow', startedAt=1)],
                         tail=[dict(operationRef='independent', startedAt=10)],
                         explicitEquip=[dict(actionRef='explicit', operationRef='new-intent', startedAt=20)])
            ev = dict(initialRevision=4, debts=[dict(itemId=73, itemType='Base.Razor', state='blocked', reason='cleanup-unresolved')],
                      intent=dict(at=5, before=4, after=5, trimDelta=.4, trimRef='trim', trimNative='native-trim',
                          explicitActionRef='explicit', explicitUnallocated=True, snapshot=v.borrowed_snapshot(ids)))
            self.assertEqual(v.intent_errors(ev, roles, ids), [])
            for mutate in (lambda e: e['intent']['snapshot'].update(secondary=74),
                           lambda e: e['intent']['snapshot'].update(primary=75),
                           lambda e: e['intent'].update(after=4),
                           lambda e: e['intent'].update(explicitUnallocated=False),
                           lambda e: e['intent'].update(trimDelta=0),
                           lambda e: e.update(debts=[]),
                           lambda e: e['debts'][0].update(itemId=75),
                           lambda e: e['debts'][0].update(reason='admission')):
                changed = copy.deepcopy(ev); mutate(changed)
                self.assertTrue(v.intent_errors(changed, roles, ids))
            for operation in ('borrow', 'independent'):
                changed = copy.deepcopy(roles); changed['explicitEquip'][0]['operationRef'] = operation
                self.assertTrue(v.intent_errors(ev, changed, ids))

    @unittest.skipUnless(shutil.which('luajit'), 'LuaJIT unavailable')
    def test_native_fixture_expected_equipment_hands_and_superseding_intent(self):
        source = r"""
package.preload.QueueEnergyPlacement=function()return {}end
local F=dofile(arg[1])
for _,case in ipairs({'two-handed-axe','two-handed-axe-new-primary-intent','one-handed-axe','one-handed-axe-new-primary-intent','mandatory-both-stone-wheel','mandatory-both-wood-axe-new-primary-intent'})do
 local secondary=F.oneHandedCase(case)and 77 or 74
 local ids={case=case,initialBeard='LongScruffy',targetBeard='Moustache',
  items={razor={id=73},previous={id=74},replacement={id=75},tail={id=76,initial=8,total=10}},
  baseline={appearance={beard='LongScruffy'},primary=74,secondary=secondary,
   items={{id=73,container=42}},origin={sourceCount=1},tail={pages=8,characterPages=8}}}
 local final=F.expected(ids)
 local wantedSecondary=secondary
 if F.sharedHandCase(case)and F.intentCase(case)then wantedSecondary=false end
 assert(F.equipmentCase(case)and final.appearance.beard=='Moustache')
 if F.intentCase(case)then
  assert(not F.returnedCase(case)and final.primary==75 and final.secondary==wantedSecondary)
  assert(final.items[1].container=='root'and final.origin.sourceCount==0)
 else
  assert(F.returnedCase(case)and final.primary==74 and final.secondary==wantedSecondary)
  assert(final.items[1].container==42 and final.origin.sourceCount==1)
 end
 assert(final.tail.pages==10 and final.tail.characterPages==10)
 assert(ids.baseline.primary==74 and ids.baseline.secondary==secondary and ids.baseline.tail.pages==8)
end
"""
        result = subprocess.run(['luajit', '-', str(PROJECT / 'tests/native_queue/razor-restoration/shared/QueueRazorRestoration.lua')],
                                input=source, text=True, capture_output=True)
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)

    def test_new_equipment_native_mode_requires_explicit_flag(self):
        for case in v.ONE_HANDED_AXE_CASES | v.MANDATORY_BOTH_CASES:
            ids, _, _ = control_observation(case)
            for role in ('preparationEquip', 'restore', 'explicitEquip'):
                two = role == 'restore' and case in v.SHARED_HAND_CASES
                action = native_equip_observation(role, 'mp', two=two)
                self.assertEqual(v.equip_mode_errors(action, ids), [])
                for mutate in (lambda a: a.pop('equipTwoHands'), lambda a: a.update(equipTwoHands=not two),
                               lambda a: a.update(equipPrimary=False)):
                    changed = copy.deepcopy(action); mutate(changed)
                    self.assertTrue(v.equip_mode_errors(changed, ids))
        # Previously sealed two-handed preparation had no serialized false flag.
        ids, _, _ = control_observation('two-handed-axe')
        old = native_equip_observation('preparationEquip', 'mp'); old.pop('equipTwoHands')
        self.assertEqual(v.equip_mode_errors(old, ids), [])
        self.assertEqual(v.preparation_boundary_errors({}, {}, ids, 'mp'), [])

    def test_equipment_grooming_progress_keeps_exact_hands_and_host_receipt(self):
        for case, kind in ((case, kind) for case in v.PREPARATION_BOUNDARY_CASES for kind in ('sp', 'mp')):
            ids, _, _ = control_observation(case)
            prepared = native_equip_observation('preparationEquip', kind)
            trim = dict(actionRef='trim', nativeRef='native-trim', admittedAt=15, startedAt=16)
            roles = dict(preparationEquip=[prepared], trim=[trim])
            ev = dict(preparationBoundary=dict(at=17, actionRef=prepared['actionRef'], nativeRef=prepared['nativeRef'],
                groomingRef='trim', groomingNative='native-trim', groomingDelta=.4, snapshot=v.borrowed_snapshot(ids)))
            self.assertEqual(v.preparation_boundary_errors(ev, roles, ids, kind), [])
            for mutate in (lambda e: e.pop('preparationBoundary'),
                           lambda e: e['preparationBoundary']['snapshot'].update(secondary=False if case in v.ONE_HANDED_AXE_CASES else 75),
                           lambda e: e['preparationBoundary']['snapshot'].update(secondary=74),
                           lambda e: e['preparationBoundary'].update(groomingDelta=0),
                           lambda e: e['preparationBoundary'].update(groomingNative='foreign'),
                           lambda e: e['preparationBoundary'].update(nativeRef='foreign')):
                changed = copy.deepcopy(ev); mutate(changed)
                self.assertTrue(v.preparation_boundary_errors(changed, roles, ids, kind))
            changed = copy.deepcopy(roles)
            changed['preparationEquip'][0]['events' if kind == 'sp' else 'ack'] = []
            self.assertTrue(v.preparation_boundary_errors(ev, changed, ids, kind))
            if kind == 'mp':
                late = copy.deepcopy(roles); late['preparationEquip'][0]['ack'][0]['at'] = 18
                self.assertEqual(v.preparation_boundary_errors(ev, late, ids, kind), [])
                for mutate in (lambda a: a['ack'][0].update(state='rejected'),
                               lambda a: a['ack'][0].update(nativeSame=False),
                               lambda a: a['ack'][0].update(token='foreign')):
                    changed = copy.deepcopy(roles); mutate(changed['preparationEquip'][0])
                    self.assertTrue(v.preparation_boundary_errors(ev, changed, ids, kind))

    def test_mandatory_hand_seed_requires_native_type_and_no_force_drop(self):
        for case, previous_type, weapon in (('mandatory-both-stone-wheel', 'Base.StoneWheelSmall', False),
                                           ('mandatory-both-wood-axe-new-primary-intent', 'Base.WoodAxe', True)):
            ids, _, _ = control_observation(case)
            seed = dict(id=ids['items']['previous']['id'], secondary=ids['items']['previous']['id'], type=previous_type,
                        requiresBoth=True, handWeapon=weapon, supportsTwo=weapon, ordinary=True, forceDropHeavy=False)
            self.assertEqual(v.hand_seed_errors(seed, ids), [])
            for mutate in (lambda s: s.update(forceDropHeavy=True), lambda s: s.update(forceDropHeavy=0),
                           lambda s: s.pop('forceDropHeavy'), lambda s: s.update(requiresBoth=False),
                           lambda s: s.update(handWeapon=not weapon), lambda s: s.update(supportsTwo=not weapon),
                           lambda s: s.update(secondary=ids['items']['replacement']['id'])):
                changed = copy.deepcopy(seed); mutate(changed)
                self.assertTrue(v.hand_seed_errors(changed, ids))

    def test_heavy_seed_requires_own_capture_exact_both_grips_and_no_ordinary_restore(self):
        for case in v.HEAVY_CASES:
            ids, _, _ = control_observation(case); previous = ids['items']['previous']; at = ids['placement']
            seed = dict(id=previous['id'], secondary=previous['id'], type='Base.StoneAnvil', requiresBoth=True,
                        handWeapon=False, supportsTwo=False, ordinary=False, ordinaryUnavailable=True, forceDropHeavy=True,
                        heavy=dict(captured=True, actorSame=True, rootSame=True, itemSame=True, squareSame=True,
                            primarySame=True, secondarySame=True, id=previous['id'], type=previous['type'],
                            position=dict(x=at['x']+.5, y=at['y']+.5, z=at['z']), square=dict(at)))
            self.assertEqual(v.hand_seed_errors(seed, ids), [])
            for mutate in (lambda s: s.update(ordinary=True), lambda s: s.update(ordinaryUnavailable=False),
                           lambda s: s.pop('heavy'), lambda s: s['heavy'].update(captured=False),
                           lambda s: s['heavy'].update(captured=1), lambda s: s['heavy'].update(itemSame=1),
                           lambda s: s['heavy'].update(itemSame=False), lambda s: s['heavy'].update(actorSame=False),
                           lambda s: s['heavy'].update(rootSame=False), lambda s: s['heavy'].update(primarySame=False),
                           lambda s: s['heavy'].update(secondarySame=False), lambda s: s['heavy'].update(squareSame=False),
                           lambda s: s['heavy'].update(id=999), lambda s: s['heavy']['position'].update(x=11.5),
                           lambda s: s['heavy']['square'].update(x=11)):
                changed = copy.deepcopy(seed); mutate(changed)
                self.assertTrue(v.hand_seed_errors(changed, ids))

    @unittest.skipUnless(shutil.which('luajit'), 'luajit is required for actual fixture helper checks')
    def test_heavy_world_helper_rejects_duplicate_or_foreign_physical_identity(self):
        script = r"""
package.preload.QueueEnergyPlacement=function()return{}end
instanceof=function()return false end
local function list(values)return{size=function()return #values end,get=function(_,i)return values[i+1]end}end
local inventory,objects={},{}
local root={getItems=function()return list(inventory)end,getItemById=function(_,id)
 for _,item in ipairs(inventory)do if item:getID()==id then return item end end end}
local square={getWorldObjects=function()return list(objects)end}
getCell=function()return{getGridSquare=function(_,x,y,z)assert(x==10 and y==10 and z==0);return square end}end
local item={id=74,kind='Base.StoneAnvil',owner=root}
function item:getID()return self.id end
function item:getFullType()return self.kind end
function item:getContainer()return self.owner end
function item:getWorldItem()return self.world end
local world={getItem=function()return item end,getSquare=function()return square end}
local state={player={getInventory=function()return root end},previousItem=item,
 ids={case='heavy-stone-anvil',placement={x=10,y=10,z=0},items={previous={id=74,type='Base.StoneAnvil'}}}}
local F=dofile(arg[1]);inventory[1]=item
local value=F.heavySnapshot(state);assert(value.physical.state=='root'and value.physical.canonical and not value.physical.worldPresent)
inventory[1]=nil;objects[1]=world;item.world=world;item.owner=nil
value=F.heavySnapshot(state);assert(value.item==item and value.world==world and value.physical.state=='world'and value.physical.canonical)
inventory[1]=item;assert(not pcall(F.heavySnapshot,state),'inventory/world duplicate accepted');inventory[1]=nil
objects[2]=world;assert(not pcall(F.heavySnapshot,state),'duplicate world ID accepted');objects[2]=nil
item.kind='Base.Generator';assert(not pcall(F.heavySnapshot,state),'foreign heavy type accepted');item.kind='Base.StoneAnvil'
item.world=nil;value=F.heavySnapshot(state);assert(not value.physical.canonical,'broken world backlink accepted')
objects[1]=nil;value=F.heavySnapshot(state);assert(value.item==item and value.physical.state=='unavailable'and value.physical.canonical)
"""
        result = subprocess.run(['luajit', '-', str(PROJECT / 'tests/native_queue/razor-restoration/shared/QueueRazorRestoration.lua')],
                                input=script, capture_output=True, text=True)
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)

    def test_heavy_authority_receipts_reject_foreign_drop_recovery_and_removed_item(self):
        # Focused sub-schema receipts only; these never constitute a native pass.
        for case in v.HEAVY_CASES:
            ids, _, _ = control_observation(case)
            dropped = dict(case=case, phase='dropped', at=2, authority=True, player=4, itemSame=True,
                           physical=v.heavy_physical(ids, 'world'), snapshot=v.borrowed_snapshot(ids))
            rows = [dropped]; ev = {}
            if case in ('heavy-stone-anvil', v.STOP_AFTER_PICKUP):
                recovered = copy.deepcopy(dropped); recovered.update(phase='recovered', at=5, physical=v.heavy_physical(ids, 'root'))
                recovered['snapshot']['heavy'] = copy.deepcopy(recovered['physical']); rows.append(recovered)
            elif case == v.UNAVAILABLE_HEAVY:
                after = copy.deepcopy(dropped['snapshot']); after['heavy'] = v.heavy_physical(ids, 'unavailable')
                for item in after['items']:
                    if item['id'] == ids['items']['previous']['id']: item['container'] = 'unavailable'
                ev['preparationBoundary'] = {'at': 1}
                ev['heavyRemoval'] = dict(case=case, authority=True, requestedAt=1.5, at=4, before=dropped['snapshot'], after=after)
                rows.append(dict(case=case, phase='removed', at=5, authority=True, player=4, itemSame=True,
                                 physical=after['heavy'], snapshot=after))
            authority = dict(heavyTransitions=rows)
            self.assertEqual(v.heavy_errors(ev, authority, ids, 'mp'), [])
            for mutate in (lambda a: a['heavyTransitions'][0].update(itemSame=False),
                           lambda a: a['heavyTransitions'][0].update(authority=False),
                           lambda a: a['heavyTransitions'][0].update(player=999),
                           lambda a: a['heavyTransitions'][0]['physical'].update(id=999),
                           lambda a: a['heavyTransitions'][0]['physical'].update(worldPresent=False),
                           lambda a: a.update(heavyTransitions=[])):
                changed = copy.deepcopy(authority); mutate(changed)
                self.assertTrue(v.heavy_errors(ev, changed, ids, 'mp'))
            if case == v.UNAVAILABLE_HEAVY:
                for field, invalid in [('requestedAt', 0), ('requestedAt', 6), ('at', 1.75), ('at', 6)]:
                    changed = copy.deepcopy(ev)
                    changed['heavyRemoval'][field] = invalid
                    self.assertTrue(v.heavy_errors(changed, authority, ids, 'mp'))
                changed = copy.deepcopy(ev); changed['heavyRemoval']['after']['primary'] = ids['items']['previous']['id']
                self.assertTrue(v.heavy_errors(changed, authority, ids, 'mp'))

    def test_heavy_transfer_requires_same_world_id_and_root_destination(self):
        ids, _, _ = control_observation('heavy-stone-anvil')
        for state in ('world', 'root'):
            row = dict(case=ids['case'], role='heavyPickup', at=4, authority=False,
                       itemId=ids['items']['previous']['id'], itemType='Base.StoneAnvil', source='world', destination='root',
                       sourceCount=int(state == 'world'), destinationCount=int(state == 'root'), canonical=True,
                       bagCanonical=True, heavy=v.heavy_physical(ids, state))
            self.assertEqual(v.physical_transfer_errors(row, ids, 'heavyPickup', False), [])
            for mutate in (lambda r: r.update(itemId=999), lambda r: r.update(source='root'),
                           lambda r: r.update(destinationCount=True), lambda r: r['heavy'].update(type='Base.Generator'),
                           lambda r: r['heavy'].update(x=11), lambda r: r.update(canonical=False)):
                changed = copy.deepcopy(row); mutate(changed)
                self.assertTrue(v.physical_transfer_errors(changed, ids, 'heavyPickup', False))

    def test_missing_live_logs_never_pass(self):
        with tempfile.TemporaryDirectory() as directory:
            result = v.verify(Path(directory), selection(), {})
        self.assertTrue(result['issues'])
        self.assertTrue(all(row['status'] == 'failed' for row in result['outcomes']))

    def test_empty_case_evidence_never_passes(self):
        for kind in ('sp', 'mp'):
            self.assertTrue(v.check_case({}, selection(kind), {}, {}))

    def test_sources_exist_and_exclude_legacy_synthetic_producer(self):
        sources = a.sources(PROJECT, selection())
        self.assertTrue(all(path.is_file() for path in sources))
        self.assertFalse(any('claimed-return/client' in str(path) for path in sources))


if __name__ == '__main__':
    unittest.main()
