import copy
import unittest
from tools.queue_checks.adapters.fitness_worn_choice import verify


class WornChoiceTests(unittest.TestCase):
    def evidence(self, host=False):
        spec = dict(id=8, kind='Base.Bag_Schoolbag', slot='base:back')
        value = dict(**spec, slotItem=8, root=True, favorite=True)
        client = dict(value, autoWearPending=True, autoWearStarted=False, menuDispatched=True,
                      started=True, completed=True, effectState='completed', transaction=7 if host else 0, duration=60)
        authority = dict(value, serverCallbacks=1, serverSucceeded=True, serverSlot=8,
                         serverOriginalCallbacks=0, serverDuration=60)
        return dict(items=dict(bag=3), wornChoice=spec), dict(competingWornChoice=True, wornChoice=client), dict(wornChoice=authority), dict(kind='mp' if host else 'sp')

    def test_exact_paid_choice_and_authority(self):
        for host in (False, True):
            self.assertEqual(verify(*self.evidence(host)), [])

    def test_missing_receipt_or_old_autowear_cannot_pass(self):
        for field, wrong in [('effectState', 'waiting'), ('transaction', 0), ('autoWearStarted', True), ('slotItem', 3), ('menuDispatched', False)]:
            values = self.evidence(True)
            values[1]['wornChoice'][field] = wrong
            self.assertTrue(verify(*values), field)
        for field, wrong in [('serverCallbacks', 0), ('serverSucceeded', False), ('serverOriginalCallbacks', 1), ('serverSlot', 3)]:
            values = self.evidence(True)
            values[2]['wornChoice'][field] = wrong
            self.assertTrue(verify(*values), field)


class WornChoiceInitializationTests(unittest.TestCase):
    def test_shared_load_is_inert_and_client_install_is_explicit_once(self):
        from pathlib import Path
        from lupa.lua51 import LuaRuntime
        lua = LuaRuntime(unpack_returned_tuples=True)
        lua.execute("""
            local config={options={fitness_competing_worn_choice=true}}
            require=function(name)if name=='QueueTestSelection'then return config end;return {} end
            isServer=function()error('shared load must not select a runtime role')end
            PZSurvivorToolkit=nil
        """)
        source = (Path(__file__).resolve().parent / 'native_queue/fitness/shared/QueueFitnessWornChoice.lua').read_text()
        module = lua.execute(source)
        lua.globals().choice = module
        lua.execute("""
            local registered=0
            isServer=function()return false end
            PZSurvivorToolkit={ActionQueuePolicy={},ActionQueueSettlement={},ActionQueueLifecycle={registerObserver=function()registered=registered+1;return true end}}
            assert(choice.installClient()and choice.installClient()and registered==1)
        """)
