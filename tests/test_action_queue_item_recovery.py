"""Require matching native stop, exact item effects and independent authority evidence."""
import copy
import json
from pathlib import Path
import tempfile
import unittest

from lupa.lua51 import LuaRuntime

from tests.test_queue_recovery_adapter import a, placement_proof


def fixture(case, kind, mode, inventory_menu=False, loss=False):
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
        if craft:
            final['items']['craft'] = False
            final['carried'].remove(identities['craft']['id'])
            if not loss:
                final['output'] = dict(id=19, type='Base.SheetRope')
                final['carried'].append(19)
        elif not craft:
            final['items']['food']['remaining'] = -.3
            final['items']['drink']['amount'] = .375
        final['items']['tail'].update(pages=220, characterPages=220)
        recovery.update(duplicateRejected=True, count=len(actions)-1, skipped=1)
        names = ['active', 'tail'] if loss else list(actions)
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
    if kind == 'mp' and not craft:
        row['drinkDebit'] = dict(actor='client1', id=identities['drink']['id'], initial=.5, actions=int(enabled),
                                 events=75 if enabled else 0, portion=.25 if enabled else 0,
                                 peak=.96 if enabled else 0, after=.38 if enabled else .5)
    if inventory_menu:
        selection['options'][a.HANDCRAFT_INVENTORY_MENU] = True
        if loss:
            selection['options'][a.HANDCRAFT_INVENTORY_LOSS] = loss
        rebind = enabled and loss != 'before-rebind'
        started = rebind and not loss
        sheet_id, decoy_id = identities['craft']['id'], identities['decoy']['id']
        row['inventoryMenu'] = dict(pending=dict(
            method='ISInventoryPaneContextMenu.createMenu+ISContextMenu.onMouseUp', cleanUI=True,
            builderLine=3830, completionLine=3946, producer='TorchRefillReturn.lua', actualSlot=2,
            recipe='Base.CraftSheetRope', sheetId=identities['craft']['id'], nativeTime=250, exactOwner=True,
            waiting=True, rootSelection=True, recovery='inventory-handcraft' if enabled else 'unsupported',
            independentTail=True), cleanup=dict(oldOwnerInactive=True, oldOwnerSlotCleared=True,
            oldOwnerRetired=True, originalBodyUnallocated=True, stops=1), recoveryCrafts=int(rebind),
            rebound=dict(sheetId=sheet_id, distinctOwner=True, distinctOperation=True, exactOwner=True,
                         unallocated=True, independentTail=True, rootOnly=True, nativeTime=250) if rebind else False,
            freshCleanup=dict(inactive=True, slotCleared=True, stops=1, started=started, nativeLogicDistinct=started,
                              cancelledBeforeAllocation=not started) if rebind else False,
            loss=dict(case=case, boundary=loss, sheetId=sheet_id, decoyId=decoy_id, exactRemoval=True) if loss else False)
    return selection, row, spec, baseline, final


class ItemRecoveryEvidence(unittest.TestCase):
    def test_sp_sheet_loss_mutates_one_shared_inventory_exactly_once(self):
        source = Path(__file__).parent / 'native_queue/queue-recovery/shared/QueueRecoveryItems.lua'
        lua = LuaRuntime()
        lua.execute("""
            options={handcraft_inventory_menu=true}
            require=function()return {options=options}end
            isClient=function()return false end
            isServer=isClient
        """)
        lua.globals().fixture = lua.execute(source.read_text())
        lua.execute("""
            for _,boundary in ipairs({'before-rebind','before-allocation'})do
                options.handcraft_inventory_loss=boundary
                local root={removed=0}
                local function sheet()
                    return {getContainer=function()return root end,getFullType=function()return 'Base.Sheet' end}
                end
                root[1],root[2]=sheet(),sheet()
                local decoy=root[2]
                function root:getItemById(id)return self[id]end
                function root:Remove(item)
                    assert(item and item==self[1])
                    self[1]=nil
                    self.removed=self.removed+1
                end
                local actor={getInventory=function()return root end}
                local ids={case='untouched-handcraft',items={craft={id=1},decoy={id=2}}}
                local client={player=actor,ids=ids,baseline={count=2}}
                local authority={player=actor,ids=ids,baseline={count=1}}
                assert(not pcall(fixture.loseSheet,client,boundary,authority) and root.removed==0)
                authority.baseline.count=2
                local first,second=fixture.loseSheet(client,boundary,authority)
                assert(first==client.loss and second==authority.loss and first~=second)
                assert(fixture.same(first,second) and first.boundary==boundary and first.sheetId==1)
                assert(not pcall(fixture.loseSheet,client,boundary,authority))
                assert(root.removed==1 and not root[1] and root[2]==decoy)
            end
        """)

    def test_scenario_matrix_keeps_each_recovery_and_queue_off_control_separate(self):
        from queue_checks import scenarios
        suite = a.definitions()['queue-recovery']
        for case in a.ITEM_CASES:
            for mode in ('native', 'toolkit'):
                selected, mods = scenarios.select(suite, 'cancel-active', case, 'mp', mode)
                self.assertEqual(selected, [case])
                self.assertEqual(set(mods), set(a.MODS))
            self.assertIs(suite['scenario_actions'][case]['checks']['cancel-active'][case]['tailCompleted'], True)

    def test_inventory_menu_is_explicit_and_distinguishes_queue_off_and_restored_context(self):
        from queue_checks import scenarios
        suite = a.definitions()['queue-recovery']
        for kind in ('sp', 'mp'):
            for mode in ('native', 'toolkit'):
                with self.subTest(kind=kind, mode=mode):
                    selection,row,spec,baseline,final=fixture(a.HANDCRAFT,kind,mode,inventory_menu=True)
                    a.validate(selection)
                    with self.assertRaisesRegex(ValueError, 'requires suite options'):
                        scenarios.select(suite, 'cancel-active', a.HANDCRAFT, kind, mode, selection['options'])
                    self.assertEqual(scenarios.select(suite, 'cancel-active', 'inventory-handcraft', kind, mode,
                                                      selection['options'])[0], [a.HANDCRAFT])
                    self.assertEqual(a.check_item_recovery(row,a.HANDCRAFT,selection,spec,baseline,final,[]),[])
        for case, flag in ((a.CONSUMPTION, True), (a.HANDCRAFT, 1)):
            selection,_,_,_,_=fixture(case,'mp','toolkit')
            selection['options'][a.HANDCRAFT_INVENTORY_MENU]=flag
            with self.assertRaisesRegex(ValueError, 'Inventory menu craft observation'):
                a.validate(selection)

    def test_inventory_loss_requires_the_declared_stage_and_toolkit(self):
        from queue_checks import scenarios
        suite = a.definitions()['queue-recovery']
        for loss in a.HANDCRAFT_LOSS_BOUNDARIES:
            action = 'inventory-handcraft-' + loss
            options = {a.HANDCRAFT_INVENTORY_MENU: True, a.HANDCRAFT_INVENTORY_LOSS: loss}
            self.assertEqual(scenarios.select(suite, 'lost-before-start', action, 'mp', 'toolkit', options)[0],
                             [a.HANDCRAFT])
            with self.assertRaisesRegex(ValueError, 'no native'):
                scenarios.select(suite, 'lost-before-start', action, 'mp', 'native', options)
            with self.assertRaisesRegex(ValueError, 'requires suite options'):
                scenarios.select(suite, 'cancel-active', 'inventory-handcraft', 'mp', 'toolkit', options)
            other, = set(a.HANDCRAFT_LOSS_BOUNDARIES) - {loss}
            options[a.HANDCRAFT_INVENTORY_LOSS] = other
            with self.assertRaisesRegex(ValueError, 'requires suite options'):
                scenarios.select(suite, 'lost-before-start', action, 'mp', 'toolkit', options)

    def test_inventory_menu_requires_exact_click_owner_cleanup_and_no_replay(self):
        for change in (
            lambda row: row['inventoryMenu']['pending'].update(sheetId=3),
            lambda row: row['inventoryMenu']['pending'].update(method='direct constructor'),
            lambda row: row['inventoryMenu']['cleanup'].update(oldOwnerSlotCleared=False),
            lambda row: row['inventoryMenu'].update(recoveryCrafts=2),
            lambda row: row['inventoryMenu']['rebound'].update(distinctOwner=False),
            lambda row: row['inventoryMenu']['freshCleanup'].update(stops=2),
            lambda row: row['recovery'].update(skipped=2, count=1),
        ):
            selection,row,spec,baseline,final=fixture(a.HANDCRAFT,'mp','toolkit',inventory_menu=True)
            change(row)
            self.assertTrue(a.check_item_recovery(row,a.HANDCRAFT,selection,spec,baseline,final,[]))

    def test_inventory_menu_raw_receipts_and_public_modes_verify_end_to_end(self):
        for mode, loss in (('native', False), ('toolkit', False),
                           *((('toolkit', loss) for loss in a.HANDCRAFT_LOSS_BOUNDARIES))):
            with self.subTest(mode=mode, loss=loss), tempfile.TemporaryDirectory() as destination:
                selection,row,spec,baseline,final=fixture(a.HANDCRAFT,'mp',mode,inventory_menu=True,loss=loss)
                a.validate(selection)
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
                if row['inventoryMenu']['rebound']:
                    menu.append((a.PREFIX+'MENU_REBOUND ',row['inventoryMenu']['rebound']))
                if loss:
                    menu.append((a.PREFIX+'CLIENT_SHEET_LOST ',row['inventoryMenu']['loss']))
                if row['inventoryMenu']['freshCleanup']:
                    menu.append((a.PREFIX+'MENU_FRESH_CLEANED ',row['inventoryMenu']['freshCleanup']))
                authority=[(a.PREFIX+marker+' ',value) for marker,value in
                           (('PREPARED',spec),('BASELINE',baseline),('VERIFIED',final))]
                if loss:
                    authority.insert(2,(a.PREFIX+'AUTHORITY_SHEET_LOST ',row['inventoryMenu']['loss']))
                root=Path(destination)
                def write(role, events):
                    (root/(role+'-launch.log')).write_text(''.join(marker+json.dumps(event)+'\n'
                                                                  for marker,event in events))
                write('server',authority)
                write('client1',prefix+menu+suffix)
                result=a.verify(root,selection,{})
                self.assertEqual(result['issues'],[])
                self.assertIs(result['outcomes'][0]['outcome']['tailCompleted'],mode=='toolkit')
                self.assertIs(result['outcomes'][0]['outcome']['craftRecoveryUnavailable'],mode=='native')
                self.assertEqual(result['outcomes'][0]['outcome'].get('sheetLossBoundary'),loss or None)
                if loss:
                    write('server',authority[:2]+authority[3:])
                    self.assertTrue(a.verify(root,selection,{})['issues'])
                    write('server',authority)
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

    def test_host_drink_requires_measured_native_peak_and_exact_identity(self):
        case = a.CONSUMPTION
        selection, row, spec, baseline, final = fixture(case, 'mp', 'toolkit')
        def verify():
            return a.check_item_recovery(row, case, selection, spec, baseline, final, [])

        row['drinkDebit'].update(peak=1.0013043880462646, after=.3748369514942169)
        self.assertTrue(verify())  # A nominal .375 no longer agrees with the event.
        for snapshot in (row['client'], row['server'], final):
            snapshot['items']['drink']['amount'] = .3748369514942169
        self.assertEqual(verify(), [])
        valid = row['drinkDebit']
        for changes in (dict(id=12), dict(actor='client2'), dict(portion=.5), dict(actions=2), dict(actions=True),
                        dict(events=0), dict(peak=float('nan')), dict(after=.375), dict(peak=1.2, after=.35),
                        dict(peak=1, after=.375), dict(initial=.501)):
            with self.subTest(changes=changes):
                row['drinkDebit'] = dict(valid, **changes)
                self.assertTrue(verify())
        del row['drinkDebit']
        self.assertTrue(verify())
        selection, row, spec, baseline, final = fixture(case, 'mp', 'native')
        row['drinkDebit'].update(events=1)
        self.assertTrue(verify())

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
            if case == a.CONSUMPTION:
                server.insert(2, a.PREFIX+'DRINK_DEBIT '+json.dumps(row['drinkDebit']))
            with tempfile.TemporaryDirectory() as destination:
                root=Path(destination)
                (root/'client1-launch.log').write_text('\n'.join(client))
                (root/'server-launch.log').write_text('\n'.join(server))
                self.assertEqual(a.verify(root,selection,{})['issues'],[])
                if case == a.CONSUMPTION:
                    for bad in (server[:2]+server[3:], server+[server[2]], server[:2]+server[:1:-1],
                                server[:2]+[server[2].replace('client1','client2'),server[3]]):
                        (root/'server-launch.log').write_text('\n'.join(bad))
                        self.assertTrue(a.verify(root,selection,{})['issues'])
                (root/'server-launch.log').write_text('\n'.join(reversed(server)))
                self.assertTrue(a.verify(root,selection,{})['issues'])


if __name__ == '__main__':
    unittest.main()
