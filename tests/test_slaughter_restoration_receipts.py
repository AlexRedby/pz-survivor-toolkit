"""Reject wrong-animal death, paid cancellation, fake YES and altered native grips."""
import copy
from pathlib import Path
import sys
import unittest

from lupa.lua51 import LuaRuntime

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / 'tools'))
from queue_checks.adapters import slaughter_restoration_verifier as slaughter


def fixture(case='animal-slaughter', *, host=False):
    stop = case == 'animal-slaughter-stop'; unarmed = case == 'animal-slaughter-unarmed'
    kind, breed = ('hen', 'rhodeisland') if unarmed else ('cow', 'holstein')
    ids = dict(case=case, host=host, actor=0, targetId=9, online=27,
               kind=kind, breed=breed, originalCorpses=[99], animalSquare=dict(x=1, y=0, z=0),
               bagId=1, tailId=2, primaryId=3, secondaryId=4, toolId=False if unarmed else 5)
    items = [dict(id=i, type=kind, condition=10, broken=False)
             for i, kind in ((1, 'Base.Bag_Military'), (2, 'Base.WaterBottle'), (3, 'Base.Screwdriver'), (4, 'Base.Pencil'))]
    if not unarmed:
        items.append(dict(id=5, type='Base.Crowbar' if stop else 'Base.HuntingKnife', condition=10, broken=False))
    before = dict(case=case, primary=3, secondary=4, worn=True, tool=False if unarmed else 5,
                  type=False if unarmed else 'Base.Crowbar' if stop else 'Base.HuntingKnife',
                  condition=False if unarmed else 10, broken=False, killTag=not unarmed, twoHands=stop,
                  source=False if unarmed else 'root', rootItems=items, bagItems=[], tailAmount=1,
                  livePresent=True, corpses=[],
                  animal=dict(id=9, online=ids['online'], kind=kind, breed=breed, health=1, dead=False, world=True, unarmed=unarmed,
                              registered=True, square=dict(ids['animalSquare'])))
    ids['baseline'] = copy.deepcopy(before)
    running = copy.deepcopy(before)
    if not unarmed:
        running['primary'] = 5
        if stop:
            running['secondary'] = 5
    after = copy.deepcopy(running)
    if not stop:
        after.update(primary=3, secondary=4, livePresent=False, tailAmount=0)
        after['animal'].update(health=0, dead=True, world=False, registered=False, square=False)
        after['corpses'] = [dict(id=100, online=ids['online'], animal=True, kind=kind, breed=breed, parts=True, x=1, y=0, z=0)]
    before_tail = copy.deepcopy(after); before_tail['tailAmount'] = 1
    authority = dict(copy.deepcopy(after), authority=True)
    evidence = dict(case=case, producer=slaughter.ENTRY, bodyType='ISKillAnimal', nativeDuration=80, bodyDuration=80.0416755676,
                    before=before, after=after, authority=authority, editor=True, editorTicks=300,
                    bodyProgress=True, tailProgress=not stop, usedTarget=True, usedTool=ids['toolId'],
                    bodyItemId=False, expectedBodyItemId=False, nativeRef='native-slaughter', nativeMethodsUnchanged=True,
                    bodyHands={key: running[key] for key in ('primary', 'secondary')}, running=running,
                    menu=dict(exact=True, nativeWorldMenu=True, entrypoint=slaughter.ENTRY,
                              source='media/lua/client/ISUI/Animal/ISAnimalContextMenu.lua',
                              confirmSource='media/lua/client/PZSurvivorToolkit/ActionQueueKillRestoration.lua',
                              targetId=9, inputId=ids['toolId'], root=not unarmed, confirmation='YES'),
                    diagnostics=dict(blocked=[], transfers=[]))
    if stop:
        evidence.update(stoppedByPlayer=True, beforeStop=copy.deepcopy(running), stopDelta=.01)
    else:
        evidence['beforeTail'] = before_tail
    if host:
        record = dict(kind='ISKillAnimal', transaction=1, token='12345678-1234-1234-1234-123456789abc')
        terminal = 'canceled' if stop else 'completed'
        evidence.update(slaughterReceipt=record, slaughterTerminal=False if stop else terminal,
                        slaughterReceipts=[dict(record, protocol=1, player=0, state='started'),
                                           dict(record, protocol=1, player=0, state=terminal)])
    return ids, authority, evidence


class SlaughterRestorationReceipts(unittest.TestCase):
    def test_exact_native_result_grip_and_tail_in_both_modes(self):
        for host in (False, True):
            for case in slaughter.CASES:
                with self.subTest(host=host, case=case):
                    ids, authority, evidence = fixture(case, host=host)
                    original = copy.deepcopy(evidence)
                    self.assertEqual([], slaughter.seed_errors(ids))
                    self.assertEqual([], slaughter.result_errors(ids, authority, authority=True))
                    self.assertEqual([], slaughter.result_errors(ids, dict(evidence['after'], authority=False), authority=False))
                    self.assertEqual([], slaughter.evidence_errors(evidence, ids, {}))
                    self.assertEqual(original, evidence)

    def test_seed_world_false_can_register_naturally_without_rewriting_the_seed(self):
        for host in (False, True):
            ids, _, evidence = fixture(host=host)
            ids['baseline']['animal']['world'] = False
            self.assertEqual([], slaughter.seed_errors(ids))
            self.assertEqual([], slaughter.evidence_errors(evidence, ids, {}))
            evidence['before']['animal']['health'] = .5
            self.assertTrue(slaughter.evidence_errors(evidence, ids, {}))

    def test_exact_square_membership_can_remain_native_without_moving_membership(self):
        for host in (False, True):
            ids, authority, evidence = fixture('animal-slaughter-stop', host=host)
            for row in (ids['baseline'], authority, evidence['before'], evidence['running'], evidence['beforeStop'], evidence['after']):
                row['animal']['world'] = False
            self.assertEqual([], slaughter.seed_errors(ids))
            self.assertEqual([], slaughter.result_errors(ids, authority, authority=True))
            self.assertEqual([], slaughter.evidence_errors(evidence, ids, {}))
            for edit in (lambda row: row['running']['animal'].update(registered=False),
                         lambda row: row['running']['animal']['square'].update(x=999)):
                changed = copy.deepcopy(evidence); edit(changed)
                self.assertTrue(slaughter.evidence_errors(changed, ids, {}))

    def test_another_corpse_or_absence_alone_cannot_pay_the_selected_reference(self):
        for host in (False, True):
            ids, authority, _ = fixture(host=host)
            for edit in (lambda row: row['animal'].update(health=1),
                         lambda row: row['animal'].update(dead=False),
                         lambda row: row['animal'].update(id=999),
                         lambda row: row.update(livePresent=True),
                         lambda row: row.update(corpses=[]),
                         lambda row: row['corpses'][0].update(id=99),
                         lambda row: row['corpses'][0].update(kind='hen'),
                         lambda row: row['corpses'][0].update(breed='other'),
                         lambda row: row['corpses'][0].update(z=1),
                         lambda row: row['corpses'][0].update(online=999),
                         lambda row: row['corpses'][0].update(parts=False)):
                changed = copy.deepcopy(authority); edit(changed)
                self.assertTrue(slaughter.result_errors(ids, changed, authority=True))
            authority['corpses'][0].update(x=2, y=-1)
            self.assertEqual([], slaughter.result_errors(ids, authority, authority=True))

    def test_native_world_menu_and_real_yes_are_required(self):
        ids, _, evidence = fixture()
        for edit in (lambda row: row['menu'].update(nativeWorldMenu=False),
                     lambda row: row['menu'].update(confirmation='NO'),
                     lambda row: row['menu'].update(targetId=999),
                     lambda row: row['menu'].update(inputId=999),
                     lambda row: row['menu'].update(root=False),
                     lambda row: row['menu'].update(confirmSource='native.lua'),
                     lambda row: row.update(bodyItemId=5),
                     lambda row: row.update(expectedBodyItemId=5),
                     lambda row: row.update(bodyDuration=1),
                     lambda row: row.update(nativeDuration=1),
                     lambda row: row.update(nativeMethodsUnchanged=False),
                     lambda row: row.update(tailProgress=False),
                     lambda row: row.update(beforeTail=False)):
            changed = copy.deepcopy(evidence); edit(changed)
            self.assertTrue(slaughter.evidence_errors(changed, ids, {}))

    def test_early_stop_keeps_crowbar_in_both_hands_and_living_target(self):
        ids, authority, evidence = fixture('animal-slaughter-stop')
        for edit in (lambda row: row.update(primary=3),
                     lambda row: row.update(secondary=4),
                     lambda row: row.update(tailAmount=0),
                     lambda row: row['animal'].update(health=0, dead=True),
                     lambda row: row.update(livePresent=False)):
            changed = copy.deepcopy(authority); edit(changed)
            self.assertTrue(slaughter.result_errors(ids, changed, authority=True))
        for edit in (lambda row: row.update(stopDelta=.5),
                     lambda row: row['beforeStop']['animal'].update(health=0),
                     lambda row: row['beforeStop'].update(tailAmount=0),
                     lambda row: row['bodyHands'].update(secondary=4),
                     lambda row: row.update(tailProgress=True)):
            changed = copy.deepcopy(evidence); edit(changed)
            self.assertTrue(slaughter.evidence_errors(changed, ids, {}))

    def test_unarmed_world_body_has_no_item_and_preserves_original_hand_pair(self):
        ids, authority, evidence = fixture('animal-slaughter-unarmed')
        for edit in (lambda row: row.update(tool=5),
                     lambda row: row.update(primary=False),
                     lambda row: row.update(secondary=False),
                     lambda row: row['animal'].update(unarmed=False)):
            changed = copy.deepcopy(authority); edit(changed)
            self.assertTrue(slaughter.result_errors(ids, changed, authority=True))
        for edit in (lambda row: row['running'].update(primary=False),
                     lambda row: row.update(usedTool=3),
                     lambda row: row.update(expectedBodyItemId=3)):
            changed = copy.deepcopy(evidence); edit(changed)
            self.assertTrue(slaughter.evidence_errors(changed, ids, {}))

    def test_exact_inventory_state_and_pocket_eligibility_cannot_drift(self):
        ids, authority, evidence = fixture()
        for edit in (lambda row: row.update(source='bag'),
                     lambda row: row.update(condition=9),
                     lambda row: row.update(broken=True),
                     lambda row: row.update(killTag=False),
                     lambda row: row.update(twoHands=True),
                     lambda row: row['rootItems'].pop(),
                     lambda row: row['rootItems'][0].update(condition=9)):
            changed = copy.deepcopy(authority); edit(changed)
            self.assertTrue(slaughter.result_errors(ids, changed, authority=True))
        evidence['diagnostics']['transfers'].append(dict(itemId=5, progress=True))
        self.assertTrue(slaughter.evidence_errors(evidence, ids, {}))

    def test_host_requires_exact_ordinary_started_and_terminal_episode(self):
        for case in slaughter.CASES:
            ids, _, evidence = fixture(case, host=True)
            for edit in (lambda row: row['slaughterReceipts'].pop(),
                         lambda row: row['slaughterReceipts'][1].update(transaction=2),
                         lambda row: row['slaughterReceipts'][1].update(player=1),
                         lambda row: row['slaughterReceipts'][1].update(state='rejected'),
                         lambda row: row['slaughterReceipts'][1].update(token='other'),
                         lambda row: row.update(slaughterTerminal='rejected')):
                changed = copy.deepcopy(evidence); edit(changed)
                self.assertTrue(slaughter.evidence_errors(changed, ids, {}))

    def test_host_unarmed_tail_can_precede_the_death_update(self):
        for case, host in [('animal-slaughter-unarmed', True), ('animal-slaughter-unarmed', False),
                           ('animal-slaughter', True)]:
            ids, _, evidence = fixture(case, host=host)
            evidence['beforeTail'].update(animal=copy.deepcopy(ids['baseline']['animal']), livePresent=True, corpses=[])
            issues = slaughter.evidence_errors(evidence, ids, {})
            self.assertEqual(not issues, host and case == 'animal-slaughter-unarmed')
            evidence['after'].update(animal=evidence['beforeTail']['animal'], livePresent=True)
            self.assertTrue(slaughter.evidence_errors(evidence, ids, {}))

    def test_late_corpse_is_allowed_at_tail_start_but_not_final_result(self):
        for host in (False, True):
            ids, authority, evidence = fixture(host=host)
            evidence['beforeTail']['corpses'] = []
            evidence['beforeTail']['animal'].update(registered=True, world=True, square=ids['animalSquare'])
            self.assertEqual([], slaughter.evidence_errors(evidence, ids, {}))
            authority['animal']['registered'] = True
            self.assertTrue(slaughter.result_errors(ids, authority, authority=True))
            authority['animal']['registered'] = False
            authority['corpses'] = []
            self.assertTrue(slaughter.result_errors(ids, authority, authority=True))
            evidence['after']['animal'].update(health=1, dead=False)
            self.assertTrue(slaughter.evidence_errors(evidence, ids, {}))

    def test_malformed_and_nonfinite_observations_fail_closed(self):
        ids, authority, evidence = fixture()
        for changed in ({}, dict(authority, animal=False), dict(authority, animal=dict(authority['animal'], health=float('nan')))):
            self.assertTrue(slaughter.result_errors(ids, changed, authority=True))
        for changed in ({}, dict(evidence, bodyDuration=float('inf')), dict(evidence, menu={})):
            self.assertTrue(slaughter.evidence_errors(changed, ids, {}))


class SlaughterNativeResolve(unittest.TestCase):
    """Exercise the actual fixture resolver with read-only engine-state doubles."""
    def resolver(self, *, world=False):
        lua = LuaRuntime(unpack_returned_tuples=True)
        lua.execute("""
            now=0;animal={};diagnostics={};lastDiagnostic=false
            local function same(a,b)
                if type(a)~=type(b)then return false end
                if type(a)~='table'then return a==b end
                for k,v in pairs(a)do if not same(v,b[k])then return false end end
                for k in pairs(b)do if a[k]==nil then return false end end
                return true
            end
            function require(name)
                if name=='QueueMedicalMusicRestoration'then return{same=same}end
                if name=='QueueHealthEvents'then return{encode=function(row)lastDiagnostic=row;return'encoded'end}end
                return{}
            end
            function getTimestampMs()return now end
            function print(line)diagnostics[#diagnostics+1]=line end
        """)
        source = (Path(__file__).resolve().parents[1] / 'tests/native_queue/mod-tool-restoration/shared/QueueSlaughterRestoration.lua').read_text()
        lua.globals().F = lua.execute(source)
        lua.execute('F.target=function()return animal or nil end;F.snapshot=function()return actual end')
        ids, _, evidence = fixture()
        ids['baseline']['animal']['world'] = False
        evidence['before']['animal']['world'] = world

        def table(value):
            if isinstance(value, dict):
                return lua.table_from({key: table(item) for key, item in value.items()})
            if isinstance(value, list):
                return lua.table_from([table(item) for item in value])
            return value

        lua.globals().ids = table(ids)
        lua.globals().actual = table(evidence['before'])
        resolve = lua.eval('function()return F.resolve({},ids)end')
        return lua, resolve

    def test_native_world_registration_does_not_deadlock_against_seed_false(self):
        lua, resolve = self.resolver(world=True)
        state = resolve()
        self.assertIsNotNone(state)
        self.assertFalse(state.ids.baseline.animal.world)
        self.assertTrue(lua.globals().actual.animal.world)

    def test_exact_square_membership_can_be_used_without_faking_world(self):
        lua, resolve = self.resolver()
        state = resolve()
        self.assertIsNotNone(state)
        self.assertFalse(lua.globals().actual.animal.world)
        self.assertFalse(state.ids.baseline.animal.world)

    def test_other_seed_drift_never_earns_registration_and_logs_are_bounded(self):
        for field in ('health', 'id', 'registered'):
            with self.subTest(field=field):
                lua, resolve = self.resolver(world=True)
                lua.globals().actual.animal[field] = False if field=='registered' else 999
                for moment in (0,100,3000,4000,15000,60000):
                    lua.globals().now = moment
                    self.assertIsNone(resolve())
                self.assertEqual(3, len(lua.globals().diagnostics))
                self.assertEqual('seed-state-differs', lua.globals().lastDiagnostic.reason)
        lua, resolve = self.resolver(world=True)
        lua.globals().actual.primary = 999
        self.assertIsNone(resolve())

    def test_missing_exact_target_reports_before_overall_timeout(self):
        lua, resolve = self.resolver()
        lua.globals().animal = False
        self.assertIsNone(resolve())
        self.assertEqual('exact-animal-missing', lua.globals().lastDiagnostic.reason)
        self.assertEqual(1, len(lua.globals().diagnostics))


if __name__ == '__main__':
    unittest.main()
