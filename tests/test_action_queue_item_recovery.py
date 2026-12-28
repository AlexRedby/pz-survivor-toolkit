"""Require matching native stop, exact item effects and independent authority evidence."""
import copy
import json
from pathlib import Path
import tempfile
import unittest

from tests.test_queue_recovery_adapter import a, placement_proof


def fixture(case, kind, mode, inventory_menu=False):
    craft = case == a.HANDCRAFT
    enabled = mode == 'toolkit'
    types = a.CRAFT_TYPES if craft else a.CONSUMABLE_TYPES
    actions = a.CRAFT_ACTIONS if craft else a.CONSUMABLE_ACTIONS
    identities = {name: dict(id=index, type=kind) for index, (name, kind) in enumerate(types.items(), 1)}
    initial = dict(case=case, carried=[item['id'] for item in identities.values()], hands=dict(primary=False, secondary=False),
                   items={name: dict(item, favorite=False) for name, item in identities.items()})
    for name, item in initial['items'].items():
        if item['type'] == 'Base.Cereal':
            item.update(remaining=-.4, base=-.4)
        elif name == 'drink':
            item.update(amount=.5, capacity=1)
        elif name == 'tail':
            item.update(pages=219, total=220, characterPages=219)
    if craft:
        initial['output'] = False
    baseline = copy.deepcopy(initial)
    baseline['items']['active']['remaining'] = -.36
    final = copy.deepcopy(baseline)
    recovery = dict(available=enabled, restored=enabled, historyAbsent=True)
    names = ['active']
    if enabled:
        if craft and not inventory_menu:
            final['items']['craft'] = False
            final['output'] = dict(id=19, type='Base.SheetRope')
            final['carried'].remove(identities['craft']['id'])
            final['carried'].append(19)
        elif not craft:
            final['items']['food']['remaining'] = -.3
            final['items']['drink']['amount'] = .375
        final['items']['tail'].update(pages=220, characterPages=220)
        recovery.update(duplicateRejected=True, count=1 if inventory_menu else len(actions)-1,
                        skipped=2 if inventory_menu else 1)
        names = ['active', 'tail'] if inventory_menu else list(actions)
    target = dict(x=10,y=20,z=0)
    spec = dict(case=case, mode=mode, origin=target, input=initial, items=identities,
                placementProof=placement_proof(target, 'replica' if kind == 'mp' else 'local'))
    row = dict(suite='queue-recovery', event='case', actor='client1', kind=kind, mode=mode, id=case, status='passed',
               ids=copy.deepcopy(spec), clientPlacement=placement_proof(target, 'local'), queueIdle=True,
               baseline=copy.deepcopy(baseline), client=copy.deepcopy(final), server=copy.deepcopy(final), recovery=recovery,
               cancellation=dict(entrypoint='ISTimedActionQueue.clear', nativeProgress=.25, drained=True),
               order=[dict(name=name, id=identities[name]['id'], type=actions[name], progress=True, duration=240,
                           portion=False if name in ('craft','tail') else .25) for name in names])
    selection = dict(suite='queue-recovery', cases=[case], kind=kind, mode=mode, clients=1, languages=['EN'], mods=list(a.MODS),
                     options={'mp_host': True} if kind == 'mp' else {})
    if inventory_menu:
        selection['options'][a.HANDCRAFT_INVENTORY_MENU] = True
        row['inventoryMenu'] = dict(pending=dict(
            method='ISInventoryPaneContextMenu.createMenu+ISContextMenu.onMouseUp', cleanUI=True,
            builderLine=3830, completionLine=3946, producer='TorchRefillReturn.lua', actualSlot=2,
            recipe='Base.CraftSheetRope', sheetId=identities['craft']['id'], nativeTime=250, exactOwner=True,
            waiting=True, rootSelection=True, protectedReason='unsupported', independentTail=True),
            cleanup=dict(oldOwnerInactive=True, oldOwnerSlotCleared=True, oldOwnerRetired=True,
                         originalBodyUnallocated=True), recoveryCrafts=0)
    return selection, row, spec, baseline, final


class ItemRecoveryEvidence(unittest.TestCase):
    def test_scenario_matrix_keeps_each_recovery_and_queue_off_control_separate(self):
        from queue_checks import scenarios
        suite = a.definitions()['queue-recovery']
        for case in a.ITEM_CASES:
            for mode in ('native', 'toolkit'):
                selected, mods = scenarios.select(suite, 'cancel-active', case, 'mp', mode)
                self.assertEqual(selected, [case])
                self.assertEqual(set(mods), set(a.MODS))
            self.assertIs(suite['scenario_actions'][case]['checks']['cancel-active'][case]['tailCompleted'], True)

    def test_inventory_menu_is_an_explicit_observation_and_keeps_craft_protected(self):
        from queue_checks import scenarios
        suite = a.definitions()['queue-recovery']
        for kind in ('sp', 'mp'):
            for mode in ('native', 'toolkit'):
                with self.subTest(kind=kind, mode=mode):
                    selection,row,spec,baseline,final=fixture(a.HANDCRAFT,kind,mode,inventory_menu=True)
                    a.validate(selection)
                    with self.assertRaisesRegex(ValueError, 'requires suite options'):
                        scenarios.select(suite, 'cancel-active', a.HANDCRAFT, kind, mode, selection['options'])
                    self.assertEqual(a.check_item_recovery(row,a.HANDCRAFT,selection,spec,baseline,final,[]),[])
        for case, flag in ((a.CONSUMPTION, True), (a.HANDCRAFT, 1)):
            selection,_,_,_,_=fixture(case,'mp','toolkit')
            selection['options'][a.HANDCRAFT_INVENTORY_MENU]=flag
            with self.assertRaisesRegex(ValueError, 'Inventory menu craft observation'):
                a.validate(selection)

    def test_inventory_menu_requires_exact_click_owner_cleanup_and_no_replay(self):
        for change in (
            lambda row: row['inventoryMenu']['pending'].update(sheetId=3),
            lambda row: row['inventoryMenu']['pending'].update(method='direct constructor'),
            lambda row: row['inventoryMenu']['cleanup'].update(oldOwnerSlotCleared=False),
            lambda row: row['inventoryMenu'].update(recoveryCrafts=1),
            lambda row: row['recovery'].update(skipped=1, count=2),
        ):
            selection,row,spec,baseline,final=fixture(a.HANDCRAFT,'mp','toolkit',inventory_menu=True)
            change(row)
            self.assertTrue(a.check_item_recovery(row,a.HANDCRAFT,selection,spec,baseline,final,[]))

    def test_inventory_menu_raw_receipts_and_public_modes_verify_end_to_end(self):
        for mode in ('native','toolkit'):
            with self.subTest(mode=mode), tempfile.TemporaryDirectory() as destination:
                selection,row,spec,baseline,final=fixture(a.HANDCRAFT,'mp',mode,inventory_menu=True)
                setup=dict(suite='queue-recovery',event='setup',cases=[a.HANDCRAFT],queueEnabled=mode=='toolkit',
                           nativeDurations=True)
                completion=dict(suite='queue-recovery',event='complete',cases=[a.HANDCRAFT],performed=1,
                                failed=0,skipped=0)
                prefix=[('[QUEUE_CHECK] ',setup)]
                prefix.append((a.PREFIX+'CLIENT_PLACEMENT ',dict(case=a.HANDCRAFT,proof=row['clientPlacement'])))
                suffix=[('[QUEUE_CHECK] ',row),('[QUEUE_CHECK] ',completion),
                        (a.PREFIX+'COMPLETE ',dict(cases=[a.HANDCRAFT]))]
                menu=[(a.PREFIX+'MENU_PENDING ',row['inventoryMenu']['pending']),
                      (a.PREFIX+'MENU_OWNER_CLEANED ',row['inventoryMenu']['cleanup'])]
                authority=[(a.PREFIX+marker+' ',value) for marker,value in
                           (('PREPARED',spec),('BASELINE',baseline),('VERIFIED',final))]
                root=Path(destination)
                def write(role, events):
                    (root/(role+'-launch.log')).write_text(''.join(marker+json.dumps(event)+'\n'
                                                                  for marker,event in events))
                write('server',authority)
                write('client1',prefix+menu+suffix)
                result=a.verify(root,selection,{})
                self.assertEqual(result['issues'],[])
                self.assertIs(result['outcomes'][0]['outcome']['tailCompleted'],mode=='toolkit')
                self.assertIs(result['outcomes'][0]['outcome']['craftRecoveryUnavailable'],True)
                write('client1',prefix+list(reversed(menu))+suffix)
                self.assertTrue(a.verify(root,selection,{})['issues'])

    def test_exact_native_and_toolkit_authority_in_each_mode(self):
        for case in a.ITEM_CASES:
            for kind in ('sp', 'mp'):
                for mode in ('native', 'toolkit'):
                    with self.subTest(case=case, kind=kind, mode=mode):
                        selection, row, spec, baseline, final = fixture(case,kind,mode)
                        a.validate(selection)
                        self.assertEqual(a.check_item_recovery(row,case,selection,spec,baseline,final,[]),[])

    def test_item_effect_mutations_rejected_even_with_matching_authority(self):
        changes = {
            a.CONSUMPTION: (
                lambda result: result['items']['active'].update(remaining=-.25),
                lambda result: result['items']['food'].update(remaining=-.2),
                lambda result: result['items']['drink'].update(amount=.25),
                lambda result: result['items']['decoy'].update(remaining=-.3),
            ),
            a.HANDCRAFT: (
                lambda result: result['carried'].append(20),
                lambda result: result['output'].update(type='Base.Twine'),
                lambda result: result['carried'].insert(1,2),
            ),
        }
        for case, mutations in changes.items():
            for mutate in mutations:
                selection,row,spec,baseline,final=fixture(case,'mp','toolkit')
                mutate(final)
                row['client'],row['server']=copy.deepcopy(final),copy.deepcopy(final)
                self.assertTrue(a.check_item_recovery(row,case,selection,spec,baseline,final,[]))

    def test_single_case_raw_receipts_must_be_unique_and_ordered(self):
        for case in a.ITEM_CASES:
            selection,row,spec,baseline,final=fixture(case,'mp','toolkit')
            setup=dict(suite='queue-recovery',event='setup',cases=[case],queueEnabled=True,nativeDurations=True)
            completion=dict(suite='queue-recovery',event='complete',cases=[case],performed=1,failed=0,skipped=0)
            client=['[QUEUE_CHECK] '+json.dumps(value) for value in (setup,row,completion)]
            client += [a.PREFIX+'CLIENT_PLACEMENT '+json.dumps(dict(case=case,proof=row['clientPlacement'])),
                       a.PREFIX+'COMPLETE '+json.dumps(dict(cases=[case]))]
            server=[a.PREFIX+marker+' '+json.dumps(value) for marker,value in
                    (('PREPARED',spec),('BASELINE',baseline),('VERIFIED',final))]
            with tempfile.TemporaryDirectory() as destination:
                root=Path(destination)
                (root/'client1-launch.log').write_text('\n'.join(client))
                (root/'server-launch.log').write_text('\n'.join(server))
                self.assertEqual(a.verify(root,selection,{})['issues'],[])
                (root/'server-launch.log').write_text('\n'.join(reversed(server)))
                self.assertTrue(a.verify(root,selection,{})['issues'])


if __name__ == '__main__':
    unittest.main()
