"""Selection and physical-identity rejection checks for R07 native evidence."""
import copy
import json
from pathlib import Path
import sys
import tempfile
import unittest

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / 'tools'))
from queue_checks.adapters import consumable_restoration as a
from queue_checks.adapters import consumable_restoration_verifier as v


def selection():
    return dict(suite=a.SUITE, cases=list(a.CASES), kind='mp', mode='toolkit',
                clients=1, languages=['EN'], mods=list(a.MODS), options={'mp_host': True})


def compost_receipt():
    # Physical sub-schema only; no generated producer/log evidence or passing native run.
    def item(ident, kind, container, **extra):
        return dict(id=ident, type=kind, container=container, favorite=True, weight=1, **extra)
    seed = dict(case='compost', bagId=90, inputId=1, inputType='Base.EmptySandbag',
                decoyId=2, neighborId=3, tailId=4, compostUses=4)
    rows = [item(1, 'Base.EmptySandbag', 'bag'),
            item(2, 'Base.CompostBag', 'root', uses=2, delta=.5),
            item(3, 'Base.EmptySandbag', 'bag'),
            item(4, 'Base.WaterBottle', 'root', amount=1, capacity=1, water=True)]
    seed['baseline'] = dict(case='compost', bagId=90, worn=True, primary=False,
                            secondary=False, compost=35, items=rows)
    result = copy.deepcopy(seed['baseline'])
    result['items'].pop(0)
    result['items'][-1]['amount'] = 0
    result['items'].append(item(5, 'Base.CompostBag', 'bag', uses=4, delta=1))
    result.update(authority=True, compost=25)
    return seed, result


class ConsumableRestorationChecks(unittest.TestCase):
    def test_selection_rejects_p4_non_host_and_nonboolean_editor(self):
        a.validate(selection())
        for mutate in (lambda s: s['mods'].append('P4TidyUpMeister'),
                       lambda s: s['options'].update(mp_host=False),
                       lambda s: s['options'].update(queue_editor_enabled=0)):
            value = selection(); mutate(value)
            with self.assertRaises(ValueError): a.validate(value)

    def test_compost_rejects_same_type_decoy_borrowing_and_unpaid_output(self):
        seed, result = compost_receipt()
        self.assertEqual([], v.result_errors(seed, result, authority=True))
        for mutate in (lambda r: r['items'][0].update(container='bag'),
                       lambda r: r['items'][-1].update(id=2),
                       lambda r: r.update(compost=35),
                       lambda r: r['items'][-1].update(uses=2),
                       lambda r: r['items'][-1].update(container='root')):
            value = copy.deepcopy(result); mutate(value)
            self.assertTrue(v.result_errors(seed, value, authority=True))

    def test_missing_native_evidence_cannot_pass(self):
        with tempfile.TemporaryDirectory() as root:
            Path(root, 'client1-launch.log').write_text('')
            Path(root, 'server-launch.log').write_text('')
            result = a.verify(root, selection(), {})
        self.assertTrue(result['issues'])
        self.assertTrue(all(row['status'] == 'failed' for row in result['outcomes']))


def stopped_receipt(case, *, no_debit=False):
    """Schema fixture only; native payment/transport remain an in-game gate."""
    kind = 'Base.Cereal' if case == 'food-stop' else 'Base.WaterBottle'
    values = dict(hunger=-.4, baseHunger=-.4) if case == 'food-stop' else dict(amount=1, capacity=1, water=True)
    def item(ident, container, **extra):
        return dict(id=ident, type=kind, container=container, favorite=True, weight=1, **extra)
    seed = dict(case=case, bagId=90, inputId=1, inputType=kind, decoyId=2, neighborId=3, tailId=4)
    seed['baseline'] = dict(case=case, bagId=90, worn=True, primary=False, secondary=False, compost=False,
        items=[item(1, 'bag', **values), item(2, 'root', **values), item(3, 'bag', **values),
               dict(id=4, type='Base.WaterBottle', container='root', favorite=True, weight=1, amount=1, capacity=1, water=True)])
    paid = copy.deepcopy(seed['baseline']); paid['items'][0]['container'] = 'root'
    before = copy.deepcopy(paid)
    if case == 'fluid-empty-stop' and not no_debit: before['items'][0]['amount'] = .6
    idle = copy.deepcopy(before)
    if not no_debit:
        if case == 'food-stop': idle['items'][0].update(hunger=-.24, weight=.6)
        else: idle['items'][0]['amount'] = .5
    result = copy.deepcopy(idle); result['items'][-1]['amount'] = 0
    final = dict(result, authority=True)
    row = dict(editor=True, after=result, cancellation=dict(source='IsoPlayer.StopAllActionQueue',
        requested=True, started=True, tailQueued=True, nativeDrained=True, queueIdle=True,
        oldTailStarted=False, originalTailRemoved=True, restarted=True, returnStarts=0,
        completions=0, progress=.4, nativeRef='native-body', bodyRef='body', terminal='canceled',
        oldTailRef='old-tail', newTailRef='new-tail', before=before, actorOnline=7,
        wireStarted=dict(protocol=1, player=7, transaction=4, kind='ISEatFoodAction' if case == 'food-stop' else 'ISFluidEmptyAction',
                         token='11111111-2222-3333-4444-555555555555', state='started'),
        wireTerminal=dict(protocol=1, player=7, transaction=4, kind='ISEatFoodAction' if case == 'food-stop' else 'ISFluidEmptyAction',
                          token='11111111-2222-3333-4444-555555555555', state='canceled'),
        stopSource='/native/' + ('ISEatFoodAction.lua' if case == 'food-stop' else 'ISFluidEmptyAction.lua'),
        clientIdle=copy.deepcopy(idle), authorityIdle=dict(copy.deepcopy(idle), authority=True),
        pickup=dict(itemId=1, source='bag', destination='root', succeeded=True, sameOperation=True,
                    payment='native-perform-finish', actionRef='fetch', nativeRef='native-fetch', snapshot=paid),
        newTailBoundary=dict(bodyDrained=True, independent=True, afterAuthorityIdle=True,
                             actionRef='new-tail', snapshot=copy.deepcopy(idle))))
    return seed, final, row


class ConsumableStopChecks(unittest.TestCase):
    def test_native_stop_selection_keeps_canonical_order_in_both_editor_modes(self):
        self.assertEqual(['compost', 'food-partial', 'food-consumed', 'fluid-empty', *a.STOP_CASES, *a.ROW_CANCEL_CASES], a.CASES)
        for case in a.STOP_CASES:
            value = selection(); value['cases'] = [case]; a.validate(value)
            value['options']['queue_editor_enabled'] = False; a.validate(value)
        for case in a.ROW_CANCEL_CASES:
            value = selection(); value['cases'] = [case]; a.validate(value)
            value['options']['queue_editor_enabled'] = False
            with self.assertRaises(ValueError):
                a.validate(value)

    def test_stop_preserves_actual_native_debit_including_zero(self):
        for case in a.STOP_CASES:
            for no_debit in (True, False):
                seed, result, row = stopped_receipt(case, no_debit=no_debit)
                self.assertEqual([], v.seed_errors(seed))
                self.assertEqual([], v.result_errors(seed, result, authority=True))
                self.assertEqual([], v.cancellation_errors(row, seed, selection()))
                row['editor'] = False
                self.assertEqual([], v.cancellation_errors(row, seed, selection()))
                # A changed final input cannot be justified by the unrelated drink.
                row['after']['items'][0]['weight'] += .1
                self.assertTrue(v.cancellation_errors(row, seed, selection()))

    def test_stop_rejects_restoration_missing_native_stop_or_reused_old_tail(self):
        for case in a.STOP_CASES:
            seed, result, row = stopped_receipt(case)
            for mutate in (
                lambda r: r['cancellation'].update(requested=False),
                lambda r: r['cancellation'].update(completions=1),
                lambda r: r['cancellation'].update(returnStarts=1),
                lambda r: r['cancellation'].update(terminal='completed'),
                lambda r: r['cancellation'].update(terminalMissing=True),
                lambda r: r['cancellation']['wireTerminal'].update(transaction=5),
                lambda r: r['cancellation']['wireTerminal'].update(token='99999999-2222-3333-4444-555555555555'),
                lambda r: r['cancellation']['wireTerminal'].update(player=8),
                lambda r: r['cancellation'].update(progress=.99),
                lambda r: r['cancellation'].update(oldTailStarted=True),
                lambda r: r['cancellation'].update(originalTailRemoved=False),
                lambda r: r['cancellation'].update(newTailRef='old-tail'),
                lambda r: r['cancellation']['pickup'].update(succeeded=False),
                lambda r: r['cancellation']['pickup']['snapshot']['items'][0].update(container='bag'),
                lambda r: r['cancellation']['newTailBoundary'].update(afterAuthorityIdle=False),
                lambda r: r['cancellation']['clientIdle']['items'][-1].update(amount=0),
                lambda r: r['cancellation']['authorityIdle']['items'][0].update(container='bag'),
            ):
                value = copy.deepcopy(row); mutate(value)
                self.assertTrue(v.cancellation_errors(value, seed, selection()), (case, value))
            for mutate in (
                lambda r: r['items'][0].update(container='bag'),
                lambda r: r['items'][0].update(id=2),
                lambda r: r['items'][1].update(container='bag'),
                lambda r: r['items'][-1].update(amount=1),
                lambda r: r.update(primary=1),
            ):
                value = copy.deepcopy(result); mutate(value)
                self.assertTrue(v.result_errors(seed, value, authority=True))
        seed, result, row = stopped_receipt('fluid-empty-stop')
        row['cancellation']['authorityIdle']['items'][0]['amount'] = .7
        self.assertTrue(v.cancellation_errors(row, seed, selection()))

    def test_failed_stop_keeps_next_independent_case_evidence(self):
        selected = selection(); selected['cases'] = list(a.STOP_CASES)
        records = []
        for case in selected['cases']:
            seed, result, row = stopped_receipt(case)
            row.update(case=case, producer=a.PRODUCERS[case], inputId=seed['inputId'],
                before=seed['baseline'], editorTicks=2, bodyProgress=True, tailProgress=True,
                bodyItemId=seed['inputId'], bodyType='ISEatFoodAction' if case == 'food-stop' else 'ISFluidEmptyAction',
                bodyDuration=232, actions=[dict(type='ISInventoryTransferAction')], authority=result)
            if case == 'food-stop': row['cancellation']['completions'] = 1
            records.append((seed, result, row))
        def line(kind, value): return v.PREFIX + kind + ' ' + json.dumps(value) + '\n'
        owner = ''.join(line('EVIDENCE', row) for _, _, row in records) + line('COMPLETE', dict(cases=selected['cases']))
        server = ''.join(line('PREPARED', seed) + line('STOPPED_AUTHORITY', row['cancellation']['authorityIdle'])
                         + line('AUTHORITY', result) for seed, result, row in records)
        with tempfile.TemporaryDirectory() as root:
            Path(root, 'client1-launch.log').write_text(owner)
            Path(root, 'server-launch.log').write_text(server)
            result = v.verify(root, selected, {})
            self.assertTrue(result['issues'])
            self.assertEqual(['failed', 'passed'], [row['status'] for row in result['outcomes']])
            # The authority copy inside client evidence cannot replace the server log.
            Path(root, 'server-launch.log').write_text(server.replace('STOPPED_AUTHORITY', 'UNTRUSTED_COPY'))
            self.assertTrue(v.verify(root, selected, {})['issues'])

    def test_real_native_stop_waits_for_paid_fetch_and_authority_idle_before_new_command(self):
        from lupa.lua51 import LuaRuntime
        lua = LuaRuntime(unpack_returned_tuples=True)
        lua.execute("""
observer=nil;stopped=0;submitted=0;root={};storage={};native={};token={};client=false;clock=1000
ack={state='started',native=native,kind='ISEatFoodAction',token='11111111-2222-3333-4444-555555555555',transaction=4}
Events={OnServerCommand={Add=function(callback)wire=callback end}}
function getTimestampMs()return clock end
function isClient()return client end
function getFilenameOfClosure()return '/native/ISEatFoodAction.lua'end
input={getID=function()return 1 end,getContainer=function()return root end}
actor={getOnlineID=function()return 7 end,getInventory=function()return root end,hasTimedActions=function()return not removed end,
 getCharacterActions=function()return{contains=function(_,value)return value==native and not removed end}end,
 StopAllActionQueue=function()stopped=stopped+1;removed=true;q.queue={};q.current=nil end}
body={Type='ISEatFoodAction',character=actor,action=native,toolkitQueueOperation=token,
 isStarted=function()return true end,getJobDelta=function()return .4 end}
fetch={Type='ISInventoryTransferAction',character=actor,action={},item=input,srcContainer=storage,destContainer=root,toolkitQueueOperation=token}
tailItem={getID=function()return 4 end}
tail={Type='ISDrinkFluidAction',character=actor,item=tailItem,toolkitQueueOperation={}}
q={queue={fetch,body,tail},current=body,indexOf=function(_,action)for i,value in ipairs(q.queue)do if value==action then return i end end;return -1 end}
ISTimedActionQueue={getTimedActionQueue=function()return q end}
PZSurvivorToolkit={ActionQueueLifecycle={registerObserver=function(_,value)observer=value;return true end},ActionQueueSettlement={blockedReturns=function()return{}end},ActionQueueAcknowledgements={capture=function()return ack end,observe=function()return not removed and ack.state or nil end}}
snapshot={items={{id=1,container='root',hunger=-.4},{id=4,amount=1}},primary=false,secondary=false}
F={stopCase=function(case)return case=='food-stop'end,rowCancel=function()return false end,
 find=function(_,id)return id==1 and input or tailItem end,
 snapshot=function()return snapshot end,same=function(a,b)return a.items==b.items end}
package.preload.QueueConsumableRestoration=function()return F end
state={player=actor,bag={getItemContainer=function()return storage end},ids={case='food-stop',inputId=1,tailId=4,baseline=snapshot}}
evidence={bodyType='ISEatFoodAction'}
ISInventoryPaneContextMenu={onDrinkFluid=function(item,amount,player)
 assert(removed and item==tailItem and amount==1 and player==actor);submitted=submitted+1
 newTail={Type='ISDrinkFluidAction',character=actor,item=tailItem};q.queue={newTail};q.current=newTail
 observer.started(newTail)
end}
""")
        source = Path(__file__).resolve().parent / 'native_queue/consumable-restoration/client/QueueConsumableStops.lua'
        lua.globals().S = lua.execute(source.read_text())
        lua.execute("""
S.begin(state,evidence);S.tick(q);assert(stopped==0,'unpaid pickup allowed native Stop')
observer.begin(fetch,'perform');observer.finish(fetch,'perform',true)
assert(S.tick(q)=='waiting' and stopped==1 and submitted==0)
assert(S.tick(q)=='observe-stop' and submitted==0)
assert(S.tick(q)=='waiting' and submitted==0,'new command before authority idle')
S.receiveAuthority({case='food-stop',authority=true,items=snapshot.items})
assert(S.tick(q)=='waiting' and submitted==1)
assert(evidence.cancellation.oldTailStarted==false and evidence.cancellation.originalTailRemoved)
assert(evidence.cancellation.newTailBoundary.independent and evidence.cancellation.newTailBoundary.afterAuthorityIdle)
q.queue={};q.current=nil;S.finish(q);assert(evidence.cancellation.nativeDrained)
client=true;removed=false;q.queue={fetch,body,tail};q.current=body;evidence={bodyType='ISEatFoodAction'}
S.begin(state,evidence);observer.begin(fetch,'perform');observer.finish(fetch,'perform',true)
packet={protocol=1,player=7,kind='ISEatFoodAction',token=ack.token,transaction=4,state='started'}
wire('PZSurvivorToolkitActions','State',packet)
assert(S.tick(q)=='waiting' and stopped==2)
assert(S.tick(q)=='waiting','Host idle authority requested before terminal packet')
packet.state='canceled';packet.transaction=5;wire('PZSurvivorToolkitActions','State',packet)
assert(S.tick(q)=='waiting','foreign transaction supplied a terminal')
packet.transaction=4;wire('PZSurvivorToolkitActions','State',packet)
assert(S.tick(q)=='observe-stop','real terminal lost after editor epoch reset')
assert(evidence.cancellation.wireTerminal.state=='canceled')
-- Missing packets produce a bounded diagnostic, never a synthetic canceled receipt.
removed=false;q.queue={fetch,body,tail};q.current=body;evidence={bodyType='ISEatFoodAction'}
S.begin(state,evidence);observer.begin(fetch,'perform');observer.finish(fetch,'perform',true)
packet.state='started';wire('PZSurvivorToolkitActions','State',packet)
assert(S.tick(q)=='waiting');clock=7000
assert(S.tick(q)=='observe-stop' and evidence.cancellation.terminalMissing)
assert(not evidence.cancellation.wireTerminal)
""")

    def test_endpoint_only_cleanup_preserves_failed_stop_without_accepting_unsafe_ownership(self):
        from lupa.lua51 import LuaRuntime, LuaError
        lua = LuaRuntime(unpack_returned_tuples=True)
        lua.execute("package.preload.QueueEnergyPlacement=function()return{}end;function isClient()return false end")
        source = Path(__file__).resolve().parent / 'native_queue/consumable-restoration/shared/QueueConsumableRestoration.lua'
        lua.globals().F = lua.execute(source.read_text())
        lua.execute("""
seed={case='food-stop',bagId=90,inputId=1,inputType='Base.Cereal',decoyId=2,neighborId=3,tailId=4}
seed.baseline={items={{id=1,type='Base.Cereal',container='bag',favorite=true},
{id=2,type='Base.Cereal',container='root',favorite=true},{id=3,type='Base.Cereal',container='bag',favorite=true},
{id=4,type='Base.WaterBottle',container='root',favorite=true,weight=1,amount=1,capacity=1,water=true}}}
actual={case='food-stop',bagId=90,worn=true,primary=false,secondary=false,items={seed.baseline.items[2],seed.baseline.items[3],seed.baseline.items[4]}}
F.snapshot=function()return actual end
F.find=function()return{getItemContainer=function()return{getItems=function()return{size=function()return 1 end,get=function()return{getID=function()return 3 end}end}end}end}end
state={ids=seed,player={}}
assert(F.observeStopped(state)==actual and state.cleanupSafe and not state.verified)
""")
        with self.assertRaises(LuaError): lua.execute("actual.primary=1;F.observeStopped(state)")
        with self.assertRaises(LuaError): lua.execute("actual.primary=false;actual.items[1]={id=2,type='Base.Cereal',container='other',favorite=true};F.observeStopped(state)")


if __name__ == '__main__':
    unittest.main()
