"""Reject plausible-looking snapshots which lost, duplicated or refunded a field loan."""
import copy
from pathlib import Path
import unittest

from tools.queue_checks.adapters import field_restoration_verifier as verifier


class FieldReceipts(unittest.TestCase):
    def test_ground_needs_one_new_funded_bag_in_the_original_backpack(self):
        before = dict(case='ground-fill', bagId=10, tailId=12, worn=True,
                      input=dict(id=11, type='Base.EmptySandbag', source='bag', uses=False),
                      tool=dict(id=13, type='Base.Shovel', source='bag', uses=False),
                      outputs=[], shovelled=False, tailAmount=1, primary=False, secondary=False)
        ids = dict(case=before['case'], bagId=10, inputId=11, tailId=12, toolId=13,
                   outputType='Base.Gravelbag', ground={'kind': 'gravel'}, baseline=before)
        after = dict(before, input=False, tailAmount=0, shovelled=True, authority=True,
                     outputs=[dict(id=14, type='Base.Gravelbag', uses=1, source='bag')])
        self.assertEqual([], verifier.seed_errors(ids))
        self.assertEqual([], verifier.result_errors(ids, after, authority=True))
        for changes in ({'id': 11}, {'source': 'root'}, {'uses': 4}):
            wrong = copy.deepcopy(after)
            wrong['outputs'][0].update(changes)
            self.assertTrue(verifier.result_errors(ids, wrong, authority=True))
        self.assertTrue(verifier.result_errors(ids, dict(after, outputs=after['outputs'] * 2), authority=True))

    def test_movement_stop_requires_a_paid_use_and_the_untouched_tail(self):
        towel = dict(id=11, type='Base.BathTowel', source='bag', uses=10)
        before = dict(case='towel-stop', bagId=10, tailId=12, worn=True, input=towel, tool=False,
                      outputs=[], shovelled=False, tailAmount=1, primary=False, secondary=False)
        ids = dict(case=before['case'], bagId=10, inputId=11, tailId=12, outputType='Base.BathTowelWet', baseline=before)
        after = dict(before, input=dict(towel, source='root', uses=8), authority=True,
                     terminal=dict(source='chosen-native-drying',outcome='stopped',nativeRef='native-dry',inputId=11,outputId=False,tailDisposition='removed',editor=True))
        self.assertEqual([], verifier.seed_errors(ids))
        self.assertEqual([], verifier.result_errors(ids, after, authority=True))
        for changes in ({'input': dict(towel, source='root')}, {'tailAmount': 0}, {'input': dict(towel, uses=8)}):
            self.assertTrue(verifier.result_errors(ids, dict(after, **changes), authority=True))


def towel_sample(case='towel-deplete', outcome='performed', disposition='retained', kind='sp', editor=True):
    towel=dict(id=11,type='Base.BathTowel',source='bag',uses=10 if case=='towel-stop'else 1)
    before=dict(case=case,bagId=10,tailId=12,worn=True,input=towel,tool=False,outputs=[],shovelled=False,
                tailAmount=1,primary=False,secondary=False,terminal=False)
    ids=dict(case=case,bagId=10,inputId=11,tailId=12,outputType='Base.BathTowelWet',baseline=before)
    terminal=dict(source='chosen-native-drying',outcome=outcome,nativeRef='native-dry',inputId=11,
                  outputId=False if case=='towel-stop'else 14,tailDisposition=disposition,editor=editor)
    after=dict(before,terminal=terminal,authority=True,tailAmount=0 if disposition=='retained'else 1)
    if case=='towel-stop':after['input']=dict(towel,source='root',uses=8)
    else:
        after.update(input=False,outputs=[dict(id=14,type='Base.BathTowelWet',source='bag'if outcome=='performed'else'root',uses=False)])
    trace=dict(type='ISDryMyself',inputId=11,nativeRef='native-dry',started=True,callbacksUntouched=True,nativeDrained=True,
               stopSource='/native/ISDryMyself.lua',performSource='/native/ISDryMyself.lua',
               stopRequest='IsoPlayer.StopAllActionQueueWalking'if case=='towel-stop'else False,
               performed=outcome=='performed',stopped=outcome=='stopped',tailDisposition=disposition,
               tailStarted=disposition=='retained',events=[],stops=[])
    if outcome=='performed':
        trace['events']=[dict(boundary=boundary,phase=phase,succeeded=boundary=='finish',nativeRef='native-dry')
                         for phase in (('perform','complete')if kind=='sp'else('perform',)) for boundary in ('begin','finish')]
    else:
        trace['stops']=[dict(boundary=boundary,phase='stop',succeeded=boundary=='returned',nativeRef='native-dry',
                           source='disposable-jvm-stop',probeClass='net.alexredby.fieldstopprobe.Main',
                           nativeClass='zombie.characters.CharacterTimedActions.LuaTimedActionNew',
                           callbackObserved=boundary=='returned',callbackSucceeded=boundary=='returned',callbackUnchanged=True)
                        for boundary in ('entry','returned')]
    row=dict(case=case,editor=editor,producer='ISInventoryPaneContextMenu.onDryMyself',bodyType='ISDryMyself',before=before,
             selectedInputId=11,bodyItemId=11,bodyProgress=True,bodyDuration=200,tailProgress=disposition=='retained',
             initialWetness=80,finalWetness=72,nativeDrying=trace,after={key:value for key,value in after.items()if key!='authority'})
    if case=='towel-stop':row['stoppedAfterUses']=8
    return ids,after,row,dict(kind=kind,options=dict(queue_editor_enabled=editor))


class FieldLifecycleReceipts(unittest.TestCase):
    def test_exact_native_terminal_selects_successor_location_and_actual_tail(self):
        for kind in ('sp','mp'):
            for outcome,disposition in (('performed','retained'),('stopped','removed'),('stopped','retained')):
                ids,after,row,selection=towel_sample(outcome=outcome,disposition=disposition,kind=kind,editor=disposition!='removed')
                self.assertEqual([],verifier.seed_errors(ids))
                self.assertEqual([],verifier.result_errors(ids,after,authority=True))
                self.assertEqual([],verifier.evidence_errors(row,ids,selection))
                wrong=copy.deepcopy(after);wrong['outputs'][0]['source']='root'if outcome=='performed'else'bag'
                self.assertTrue(verifier.result_errors(ids,wrong,authority=True))
                wrong=copy.deepcopy(after);wrong['tailAmount']=1 if disposition=='retained'else 0
                self.assertTrue(verifier.result_errors(ids,wrong,authority=True))
        ids,after,row,selection=towel_sample('towel-stop','stopped','removed')
        self.assertEqual([],verifier.evidence_errors(row,ids,selection))
        row['nativeDrying']['stopRequest']=False
        self.assertTrue(verifier.evidence_errors(row,ids,selection))

    def test_plausible_endpoint_never_substitutes_for_the_chosen_body_callback(self):
        for outcome in ('performed','stopped'):
            ids,after,row,selection=towel_sample(outcome=outcome)
            for mutate in (
                lambda r:r.pop('nativeDrying'),
                lambda r:r['nativeDrying'].update(inputId=13),
                lambda r:r['nativeDrying'].update(nativeRef='other-native'),
                lambda r:r['nativeDrying'].update(callbacksUntouched=False),
                lambda r:r['nativeDrying'].update(nativeDrained=False),
                lambda r:r['nativeDrying'].update(stopSource='/foreign/wrapper.lua'),
                lambda r:r['nativeDrying'].update(performed=not r['nativeDrying']['performed']),
                lambda r:r['nativeDrying'].update(tailStarted=False),
                lambda r:r['after']['terminal'].update(outcome='stopped'if outcome=='performed'else'performed'),
            ):
                wrong=copy.deepcopy(row);mutate(wrong)
                self.assertTrue(verifier.evidence_errors(wrong,ids,selection),(outcome,wrong))
        ids,after,row,selection=towel_sample(outcome='stopped')
        for mutate in (lambda r:r['nativeDrying']['stops'].pop(),
                       lambda r:r['nativeDrying']['stops'].extend(copy.deepcopy(r['nativeDrying']['stops'])),
                       lambda r:r['nativeDrying']['stops'][-1].update(callbackSucceeded=False),
                       lambda r:r['nativeDrying']['stops'][-1].update(nativeRef='other-native')):
            wrong=copy.deepcopy(row);mutate(wrong);self.assertTrue(verifier.evidence_errors(wrong,ids,selection))
        ids,after,row,selection=towel_sample()
        for mutate in (lambda r:r['nativeDrying']['events'].pop(),
                       lambda r:r['nativeDrying']['events'][-1].update(succeeded=False)):
            wrong=copy.deepcopy(row);mutate(wrong);self.assertTrue(verifier.evidence_errors(wrong,ids,selection))
        after.pop('terminal');self.assertTrue(verifier.result_errors(ids,after,authority=True))

    def test_native_methods_stay_unchanged_and_real_probe_owns_the_stop_outcome(self):
        from lupa.lua51 import LuaRuntime, LuaError
        lua=LuaRuntime(unpack_returned_tuples=True)
        lua.execute("""
function getFilenameOfClosure()return '/native/ISDryMyself.lua'end
CharacterStat={WETNESS='wet'}
methods={'new','isValid','update','useAndDry','start','stop','perform','complete','serverStart','animEvent','getDuration'}
ISDryMyself={};for _,name in ipairs(methods)do ISDryMyself[name]=function()end end
original={};for key,value in pairs(ISDryMyself)do original[key]=value end
native={};root={};item={getID=function()return 11 end}
p={getStats=function()return{get=function()return 72 end}end,
 getCharacterActions=function()return{contains=function(_,value)return not removed and value==native end}end}
body=setmetatable({Type='ISDryMyself',character=p,action=native,item=item,maxTime=200,
 isStarted=function()return true end,getJobDelta=function()return 0 end},{__index=ISDryMyself})
tail={Type='ISDrinkFluidAction',character=p,item={getID=function()return 12 end}}
queue={queue={body,tail},current=body,indexOf=function(_,wanted)for i,value in ipairs(queue.queue)do if value==wanted then return i end end;return -1 end}
ISTimedActionQueue={getTimedActionQueue=function()return queue end}
PZSurvivorToolkit={ActionQueueLifecycle={registerObserver=function(_,value)observer=value;return true end}}
snapshots=0
F={snapshot=function()snapshots=snapshots+1;return{input=false,outputs={{id=14}}}end,
 publishTerminal=function(s,terminal)published=terminal;s.towelTerminal=terminal end}
package.preload.QueueFieldRestoration=function()return F end
state={player=p,body=body,ids={case='towel-deplete',inputId=11,tailId=12,baseline={input={uses=1}}}}
evidence={initialWetness=80,tailProgress=true,editor=true}
function details(returned)return{source='disposable-jvm-stop',probeClass='net.alexredby.fieldstopprobe.Main',
 nativeClass='zombie.characters.CharacterTimedActions.LuaTimedActionNew',callbackObserved=returned,callbackSucceeded=returned,callbackUnchanged=true}end
""")
        source=Path(__file__).parent/'native_queue/mod-tool-restoration/client/QueueFieldLifecycle.lua'
        lua.globals().L=lua.execute(source.read_text())
        lua.execute("""
L.begin(state,evidence);L.tick(state,evidence)
assert(evidence.bodyProgress and evidence.nativeDrying.paidUseAtZeroDelta)
local count=snapshots;L.tick(state,evidence);assert(snapshots==count,'progressed drying repeatedly scanned inventory')
assert(observer.begin(tail,'perform')==false,'unrelated callback acquired lifecycle observation')
assert(observer.begin(body,'stop')==false,'unobserved phase acquired lifecycle observation')
""")
        with self.assertRaises(LuaError):lua.execute("L.done(state,evidence)")
        with self.assertRaises(LuaError):lua.execute("fieldRestorationNativeStop(body,{},'entry',false,details(false))")
        lua.execute("ISDryMyself.stop=function()end")
        with self.assertRaises(LuaError):lua.execute("L.tick(state,evidence)")
        lua.execute("ISDryMyself.stop=original.stop")
        lua.execute("""
fieldRestorationNativeStop(body,native,'entry',false,details(false))
queue.queue={tail};queue.current=tail
fieldRestorationNativeStop(body,native,'returned',true,details(true))
observer.started(tail);removed=true;queue.queue={};queue.current=nil
assert(L.done(state,evidence)and published.outcome=='stopped'and published.tailDisposition=='retained'and published.outputId==14)
for name,callback in pairs(original)do assert(ISDryMyself[name]==callback and body[name]==callback,'class callback replaced')end
ISDryMyself.stop=function()end
L.tick(state,evidence)
assert(L.done(state,evidence),'completed scene could not report its stored terminal')
assert(observer.begin(body,'perform')~=true,'finished scene still observed old action')
""")

    def test_authority_requires_terminal_fact_and_cleans_up_only_the_observed_outcome(self):
        from lupa.lua51 import LuaRuntime
        lua=LuaRuntime(unpack_returned_tuples=True)
        lua.execute("package.preload.QueueEnergyPlacement=function()return{}end;function isClient()return false end")
        source=Path(__file__).parent/'native_queue/mod-tool-restoration/shared/QueueFieldRestoration.lua'
        lua.globals().F=lua.execute(source.read_text())
        lua.execute("""
state={ids={case='towel-deplete',inputId=11,baseline={tailAmount=1}}}
actual={worn=true,primary=false,secondary=false,input=false,outputs={{id=14,source='bag'}},tailAmount=0}
F.snapshot=function()actual.terminal=state.towelTerminal or false;return actual end
assert(not F.verify(state),'plausible endpoints without native terminal were accepted')
state.towelTerminal={source='chosen-native-drying',nativeRef='native-dry',inputId=11,outcome='performed',outputId=14,tailDisposition='retained',editor=true}
assert(F.verify(state),'proved completion lost its returned exact output')
assert(F.acceptTerminal(state,{source='chosen-native-drying',nativeRef='native-dry',inputId=11,outcome='performed',outputId=14,tailDisposition='retained',editor=true})==false,'duplicate terminal was not idempotent')
local accepted=state.towelTerminal
assert(not pcall(F.acceptTerminal,state,{source='chosen-native-drying',nativeRef='other-native',inputId=11,outcome='stopped',outputId=14,tailDisposition='retained',editor=true}))
assert(state.towelTerminal==accepted,'conflicting receipt changed accepted native outcome')
state.towelTerminal={source='chosen-native-drying',nativeRef='native-dry',inputId=11,outcome='stopped',outputId=14,tailDisposition='retained',editor=true}
assert(not F.verify(state),'stopped drying accepted a bag return')
actual.outputs[1].source='root';assert(F.verify(state))
state.towelTerminal.tailDisposition='removed';assert(not F.verify(state),'removed tail was spent')
actual.tailAmount=1;assert(not F.verify(state),'enabled editor lost independent exhaustion tail')
state.towelTerminal.editor=false;assert(F.verify(state))
state.towelTerminal.outputId=15;assert(not F.verify(state),'authority accepted another wet replacement')
""")

    def test_enabled_depletion_stop_cannot_accept_a_lost_independent_tail(self):
        ids,after,row,selection=towel_sample(outcome='stopped',disposition='removed',editor=True)
        self.assertTrue(verifier.result_errors(ids,after,authority=True))
        self.assertTrue(verifier.evidence_errors(row,ids,selection))

    def test_native_filename_is_exact_basename_for_bare_unix_and_windows_paths(self):
        ids,after,row,selection=towel_sample()
        for source in ('ISDryMyself.lua','media/lua/shared/TimedActions/ISDryMyself.lua',r'C:\PZ\media\lua\shared\TimedActions\ISDryMyself.lua'):
            row['nativeDrying'].update(stopSource=source,performSource=source)
            self.assertEqual([],verifier.evidence_errors(row,ids,selection))
        row['nativeDrying']['stopSource']='myISDryMyself.lua'
        self.assertTrue(verifier.evidence_errors(row,ids,selection))
