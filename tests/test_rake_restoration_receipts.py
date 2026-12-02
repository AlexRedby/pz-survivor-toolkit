"""Reject substituted pickups and any payment or return after an early rake stop."""
from copy import deepcopy
from pathlib import Path
import sys
import unittest

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / 'tools'))
from queue_checks.adapters import rake_restoration_verifier as rake


def fixture(stopped=False, host=False):
    case = 'animal-rake-stop' if stopped else 'animal-rake'
    seeds = [dict(id=10, type='Base.Dung_Cow', source='floor', x=9, y=19, z=0, role='pickup'),
             dict(id=11, type='Base.Dung_Chicken', source='floor', x=11, y=21, z=0, role='pickup'),
             dict(id=12, type='Base.Stone2', source='floor', x=10, y=19, z=0, role='inside-control'),
             dict(id=13, type='Base.Dung_Cow', source='floor', x=8, y=19, z=0, role='outside-control')]
    ids = dict(case=case, host=host, actor=0, bagId=1, primaryId=2, secondaryId=3, tailId=4, toolId=5,
               rake=dict(area=dict(x=9, y=19, z=0), radius=3, seeds=seeds))
    before = dict(case=case, primary=2, secondary=3, worn=True, tool=5, type='Base.Rake', condition=4,
                  jobDelta=0, source='bag', tailAmount=1, items=list(rake._seed_map(ids).values()), dirty=rake._dirty(ids, False))
    ids['baseline'] = deepcopy(before)
    running = deepcopy(before); running.update(primary=5, secondary=5, source='root', jobDelta=.2)
    final = deepcopy(before)
    if stopped:
        final.update(primary=5, secondary=5, source='root')
    else:
        for item in final['items']:
            if item['id'] in (10, 11):
                item.update(source='root', x=False, y=False, z=False)
        final.update(dirty=rake._dirty(ids, True), tailAmount=0)
    authority = dict(final, authority=True)
    before_tail = deepcopy(final); before_tail['tailAmount'] = 1
    transfers = [dict(itemId=5, source='bag', destination='root', progress=True)]
    if not stopped:
        transfers.append(dict(itemId=5, source='root', destination='bag', progress=True))
    row = dict(case=case, before=before, after=deepcopy(final), authority=authority,
               producer=rake.PRODUCER, bodyType='ISPickupDung', bodyProgress=True, bodyItemId=5,
               expectedBodyItemId=5, usedTool=5, usedTarget=True, bodyHands=dict(primary=5, secondary=5),
               bodyDuration=250, nativeRef='native-rake', nativeMethodsUnchanged=True, editor=True, editorTicks=2,
               running=running, tailProgress=not stopped, diagnostics=dict(blocked=[], transfers=transfers),
               menu=dict(exact=True, getUp=True, inputId=5, source='media/lua/client/ISUI/ISWorldObjectContextMenu.lua',
                         getUpSource='media/lua/client/ISUI/ISContextMenu.lua'),
               cursor=dict(type='ISPickDungCursor', inputId=5, valid=True, radius=3, x=9, y=19, z=0,
                           entrypoint='ISBuildingObject.tryBuild', source='media/lua/client/PZSurvivorToolkit/ActionQueueWorld.lua',
                           owner=True, skipBuildAction=True, cheat=False, dispatch='toolkit-skip-build', delegateGuard=True,
                           delegateSource='media/lua/server/BuildingObjects/ISBuildingObject.lua'))
    if stopped:
        row.update(stoppedByPlayer=True, stopDelta=.2, beforeStop=deepcopy(running))
    else:
        row['beforeTail'] = before_tail
    if host:
        record = dict(kind='ISPickupDung', transaction=1, token='00000000-0000-0000-0000-000000000001')
        terminal = 'canceled' if stopped else 'completed'
        row.update(rakeReceipt=record, rakeTerminal=False if stopped else terminal,
                   rakeReceipts=[dict(record, protocol=1, player=0, state=state) for state in ('started', terminal)])
    return ids, authority, row


class RakeRestorationReceipts(unittest.TestCase):
    def test_exact_native_pickup_and_early_stop_for_sp_and_host(self):
        for stopped in (False, True):
            for host in (False, True):
                ids, authority, row = fixture(stopped, host)
                self.assertEqual([], rake.seed_errors(ids))
                self.assertEqual([], rake.result_errors(ids, authority, authority=True))
                self.assertEqual([], rake.result_errors(ids, dict(row['after'], authority=False), authority=False))
                self.assertEqual([], rake.evidence_errors(row, ids, {}))

    def test_drink_can_pay_on_its_first_observed_tick(self):
        ids, _, row = fixture()
        row['beforeTail']['tailAmount'] = .998
        self.assertEqual([], rake.evidence_errors(row, ids, {}))
        for invalid in (0, 1.01, float('nan'), True):
            with self.subTest(invalid=invalid):
                row['beforeTail']['tailAmount'] = invalid
                self.assertTrue(rake.evidence_errors(row, ids, {}))
        row['beforeTail']['tailAmount'] = .998
        row['running']['tailAmount'] = .998
        self.assertTrue(rake.evidence_errors(row, ids, {}))

    def test_pickup_identity_and_both_controls_are_strict(self):
        ids, authority, _ = fixture()
        for edit in (lambda r: r['items'][0].update(id=999),
                     lambda r: r['items'].append(deepcopy(r['items'][0])),
                     lambda r: r['items'][2].update(source='root'),
                     lambda r: r['items'].pop(),
                     lambda r: r.update(condition=3),
                     lambda r: r.update(primary=5),
                     lambda r: r['dirty'][0].update(dung=False)):
            changed = deepcopy(authority); edit(changed)
            self.assertTrue(rake.result_errors(ids, changed, authority=True))

    def test_cancellation_cannot_earn_pickup_return_or_independent_tail(self):
        ids, authority, row = fixture(True, True)
        for edit in (lambda r: r['items'][0].update(source='root', x=False, y=False, z=False),
                     lambda r: r.update(source='bag'),
                     lambda r: r.update(primary=2, secondary=3),
                     lambda r: r.update(tailAmount=0),
                     lambda r: r.update(condition=3)):
            changed = deepcopy(authority); edit(changed)
            self.assertTrue(rake.result_errors(ids, changed, authority=True))
        for edit in (lambda r: r.update(stopDelta=.9),
                     lambda r: r.update(tailProgress=True),
                     lambda r: r['rakeReceipts'][-1].update(state='completed'),
                     lambda r: r['rakeReceipts'][-1].update(token='foreign'),
                     lambda r: r['diagnostics']['transfers'].append(dict(itemId=5))):
            changed = deepcopy(row); edit(changed)
            self.assertTrue(rake.evidence_errors(changed, ids, {}))

    def test_exact_native_delegate_fallback_retains_physical_requirements(self):
        ids, _, row = fixture()
        row['cursor'].update(dispatch='native', source=row['cursor']['delegateSource'])
        self.assertEqual([], rake.evidence_errors(row, ids, {}))
        row['cursor']['delegateGuard'] = False
        self.assertTrue(rake.evidence_errors(row, ids, {}))

    def test_missing_seed_or_physical_payment_is_rejected(self):
        ids, authority, row = fixture()
        for edit in (lambda value: value['baseline'].update(primary=5),
                     lambda value: value['rake'].update(radius=1),
                     lambda value: value['rake']['seeds'][0].update(id=11),
                     lambda value: value['baseline'].pop('items')):
            changed = deepcopy(ids); edit(changed)
            self.assertTrue(rake.seed_errors(changed))
        unpaid = dict(deepcopy(ids['baseline']), authority=True)
        self.assertTrue(rake.result_errors(ids, unpaid, authority=True))
        for field in ('items', 'dirty', 'authority'):
            changed = deepcopy(authority); changed.pop(field)
            self.assertTrue(rake.result_errors(ids, changed, authority=True))
        for field in ('bodyProgress', 'menu', 'running', 'beforeTail'):
            changed = deepcopy(row); changed.pop(field)
            self.assertTrue(rake.evidence_errors(changed, ids, {}))

    def test_real_menu_and_native_two_hand_body_are_required(self):
        ids, _, row = fixture()
        for edit in (lambda r: r['menu'].update(exact=False),
                     lambda r: r['cursor'].update(radius=1),
                     lambda r: r['cursor'].update(owner=False),
                     lambda r: r['cursor'].update(delegateGuard=False),
                     lambda r: r['cursor'].update(dispatch='foreign'),
                     lambda r: r['cursor'].update(skipBuildAction=False),
                     lambda r: r['cursor'].update(cheat=True),
                     lambda r: r['cursor'].update(source='media/lua/server/BuildingObjects/ISBuildingObject.lua'),
                     lambda r: r['bodyHands'].update(secondary=3),
                     lambda r: r.update(bodyProgress=False),
                     lambda r: r['running']['items'][0].update(source='root'),
                     lambda r: r.update(nativeMethodsUnchanged=False)):
            changed = deepcopy(row); edit(changed)
            self.assertTrue(rake.evidence_errors(changed, ids, {}))


if __name__ == '__main__':
    unittest.main()
