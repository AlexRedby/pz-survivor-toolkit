"""Reject early restoration or false physical evidence for an actual combined SRM gesture."""
import copy
from pathlib import Path
import sys
import unittest
sys.path.insert(0, str(Path(__file__).resolve().parents[1] / 'tools'))
from queue_checks.adapters import firearm_restoration_verifier as v


def sample():
    ids = dict(case='firearm-smart-reload', bagId=90, otherBagId=91, gunId=1, decoyId=2,
               primaryId=3, secondaryId=4, tailId=5, magazineId=6, bulletIds=[],
               gunType='Base.Pistol', ammoType='Base.Bullets9mm', magazineType='Base.9mmClip')
    def item(ident, kind, container, **extra):
        return dict(id=ident, type=kind, container=container, favorite=True, condition=10, **extra)
    gun = dict(v.EMPTY, count=1, containsClip=True)
    ids['baseline'] = dict(case=ids['case'], bagId=90, otherBagId=91, worn=True, otherWorn=True,
                           primary=3, secondary=4, items=[
        item(1, 'Base.Pistol', 'bag', ammunition=gun), item(2, 'Base.Pistol', 'other', ammunition=dict(v.EMPTY)),
        item(3, 'Base.Book', 'root'), item(4, 'Base.Pencil', 'root'),
        item(5, 'Base.WaterBottle', 'root', amount=1), item(6, 'Base.9mmClip', 'other', count=3)])
    result = copy.deepcopy(ids['baseline']); result['authority'] = True
    result['items'].pop(); result['items'][0]['ammunition'].update(count=2, roundChambered=True)
    result['items'][4]['amount'] = 0
    result['items'].append(dict(id=7, type='Base.9mmClip', container='root', favorite=False, condition=10, count=1))
    def native(kind, at):
        return dict(type=kind, itemId=1, nativeSource='media/lua/shared/TimedActions/' + kind + '.lua',
                    started=True, completed=True, nativeRef=kind, performRef=kind, runningTicks=3,
                    startedAt=at, finishedAt=at+10, elapsedMs=10,
                    handsAtStart=dict(primary=1, secondary=4, canonicalPrimary=True),
                    handsAtFinish=dict(primary=1, secondary=4, canonicalPrimary=True))
    def transfer(ident, source, dest):
        return dict(itemId=ident, source=source, destination=dest, progress=True, nativeRef='native-transfer',
                    performed=True, startedSourceCount=1, startedDestinationCount=0, finishSourceCount=0, finishDestinationCount=1)
    row = dict(case=ids['case'], before=ids['baseline'], after={k:val for k,val in result.items() if k != 'authority'},
               authority=result, producer='SRMRadialMenu.weaponAction/Reload', bodyType='ISInsertMagazine', bodyItemId=1,
               selectedGunId=1, selectedMagazineId=6, jamMultiplier=0, menuExact=True, noP4=True,
               menuSource='SRMSliceActions.lua', builderSource='SRMSliceActions.lua', bodySource='ISInsertMagazine.lua',
               bodyProgress=True, bodyDuration=-1, tailProgress=True, editor=True, editorTicks=3,
               bodyNative=native('ISInsertMagazine', 30), ejectNative=dict(native('ISEjectMagazine', 10), sameOperation=True),
               childNative=dict(native('ISRackFirearm', 50), sameOperation=True, initiallyQueued=False),
               tailGate=dict(at=80, gunReturned=True, childCompleted=True,
                             hands=dict(primary=3, secondary=4, canonicalPrimary=True)),
               returnGate=dict(at=70, childCompleted=True, source='root-container', destination='bag-container'),
               equipStarts=[dict(itemId=1, primary=True, twoHands=False, at=1),
                            dict(itemId=3, primary=True, twoHands=False, at=65)],
               actions=[dict(type='ISEjectMagazine', itemId=1),dict(type='ISInsertMagazine', itemId=1)],
               diagnostics=dict(blocked=[], transfers=[transfer(1,'bag-container','root-container'),
                   transfer(6,'other-container','root-container'), transfer(1,'root-container','bag-container')]))
    return ids, result, row


class FirearmRestorationReceipts(unittest.TestCase):
    def test_exact_native_combined_reload(self):
        ids, result, row = sample()
        self.assertEqual([], v.seed_errors(ids))
        self.assertEqual([], v.result_errors(ids, result, authority=True))
        self.assertEqual([], v.evidence_errors(row, ids, {}))

    def test_seed_requires_borrowed_exact_gun_and_better_magazine(self):
        for mutate in (lambda s:s['baseline']['items'][0].update(container='root'),
                       lambda s:s['baseline']['items'][0]['ammunition'].update(containsClip=False),
                       lambda s:s['baseline']['items'][0]['ammunition'].update(count=3),
                       lambda s:s['baseline']['items'][-1].update(count=1)):
            ids, _, _ = sample(); mutate(ids); self.assertTrue(v.seed_errors(ids))

    def test_results_require_paid_magazine_native_rounds_exact_return_and_untouched_decoy(self):
        for mutate in (lambda r:r['items'][0].update(container='root'),
                       lambda r:r['items'][0]['ammunition'].update(count=3),
                       lambda r:r['items'][0]['ammunition'].update(roundChambered=False),
                       lambda r:r['items'][1]['ammunition'].update(count=1),
                       lambda r:r['items'][-1].update(count=3),
                       lambda r:r['items'][-1].update(container='bag'),
                       lambda r:r['items'].pop(),
                       lambda r:r['items'].append(dict(id=6,type='Base.9mmClip',container='other',favorite=True,condition=10,count=3)),
                       lambda r:r.update(primary=1), lambda r:r['items'][4].update(amount=1)):
            ids, result, _ = sample(); mutate(result); self.assertTrue(v.result_errors(ids,result,authority=True))

    def test_chain_rejects_split_operations_early_restore_duplicates_or_false_native_child(self):
        mutations = (
            lambda r:r['ejectNative'].update(sameOperation=False),
            lambda r:r['ejectNative'].update(completed=False),
            lambda r:r['ejectNative'].update(performRef='foreign'),
            lambda r:r['ejectNative'].update(runningTicks=0),
            lambda r:r['ejectNative'].update(finishedAt=45,elapsedMs=35),
            lambda r:r['bodyNative']['handsAtStart'].update(primary=3),
            lambda r:r['bodyNative']['handsAtStart'].update(secondary=False),
            lambda r:r['childNative']['handsAtFinish'].update(canonicalPrimary=False),
            lambda r:r['childNative'].update(sameOperation=False),
            lambda r:r['childNative'].update(initiallyQueued=True),
            lambda r:r['returnGate'].update(at=45),
            lambda r:r['returnGate'].update(childCompleted=False),
            lambda r:r['returnGate'].update(destination='foreign'),
            lambda r:r['equipStarts'][-1].update(at=35),
            lambda r:r['equipStarts'].append(dict(r['equipStarts'][-1])),
            lambda r:r['equipStarts'].append(dict(r['equipStarts'][0])),
            lambda r:r['tailGate']['hands'].update(primary=1),
            lambda r:r['tailGate'].update(at=55),
            lambda r:r['actions'].reverse(),
            lambda r:r['actions'].append(dict(type='ISRackFirearm',itemId=1)),
            lambda r:r['diagnostics']['transfers'].append(dict(r['diagnostics']['transfers'][-1])),
            lambda r:r['diagnostics']['transfers'][0].update(performed=False),
            lambda r:r['diagnostics']['transfers'][1].update(destination='other-container'),
            lambda r:r.update(menuSource='fixture.lua'), lambda r:r.pop('returnGate'))
        for mutate in mutations:
            ids, _, row = sample(); mutate(row)
            with self.subTest(mutation=mutate): self.assertTrue(v.evidence_errors(row,ids,{}))

if __name__ == '__main__': unittest.main()
