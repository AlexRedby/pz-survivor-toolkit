import json
import tempfile
import unittest
from copy import deepcopy
from pathlib import Path

from tests.test_queue_vehicle_part_restoration import proof
from tools.queue_checks.adapters import vehicle_part_restoration as adapter
from tools.queue_checks.adapters.vehicle_repair_identity_verifier import check_swap


RUNTIME = dict(game='/fixture/game', roles={'client1': {'cache': '/fixture/client'}})


def selection(source='cleanui', mode='toolkit', kind='mp'):
    options = {adapter.REPAIR_SOURCE: source}
    if kind == 'mp':
        options['mp_host'] = True
    return dict(cases=[adapter.REPAIR_IDENTITY], kind=kind, clients=1, mode=mode, languages=['EN'],
                mods=adapter.REPAIR_MODS[source], options=options)


def evidence(source, mode, kind):
    case = adapter.REPAIR_IDENTITY
    editor = mode == 'toolkit'
    items = dict(old='Base.EngineDoor1', replacement='Base.EngineDoor1',
                 materialA='Base.SheetMetal', materialB='Base.SheetMetal', torch='Base.BlowTorch',
                 wrench='Base.Wrench', bag='Base.Bag_Military', front='Base.BookCarpentry1',
                 between='Base.BookForaging1', gate='Base.BookCooking1', cross='Base.BookFarming1')
    ids = {key: i for i, key in enumerate(items, 10)}
    rows = {key: dict(id=ids[key], type=item, condition=100, repairs=0, count=1, uses=1,
                      copies=1, source='root') for key, item in items.items()}
    rows['old'].update(condition=45, source='vehicle')
    rows['replacement']['condition'] = 80
    rows['torch']['uses'] = 6
    readers = {key: dict(id=ids[key], pages=pages, total=100) for key, pages in
               dict(front=98, between=98, gate=94, cross=98).items()}
    baseline = dict(case=case, vehicleId=5, part='EngineDoor', script='Base.CarNormal',
                    fitted=ids['old'], partCondition=45, items=rows, readers=readers)
    fitted = deepcopy(baseline)
    fitted['readers']['front']['pages'] = 99
    swap = deepcopy(baseline)
    swap.update(fitted=ids['replacement'], partCondition=80)
    swap['items']['old']['source'] = 'root'
    swap['items']['replacement']['source'] = 'vehicle'
    swap['readers']['front']['pages'] = 100
    swap['readers']['between']['pages'] = 100
    swap['readers']['gate']['pages'] = 95
    final = deepcopy(swap)
    for book in final['readers'].values():
        book['pages'] = 100
    game = '/fixture/game/media/lua/'
    toolkit = '/fixture/client/mods/PZSurvivorToolkit/42/media/lua/client/'
    repair = '/fixture/client/mods/CleanUI/42.23/media/lua/' if source == 'cleanui' else game
    part_actions = game + 'shared/Vehicles/TimedActions/'
    action_file = repair + 'shared/Vehicles/TimedActions/ISFixVehiclePartAction.lua'
    build = repair + 'client/ISUI/ISInventoryPaneContextMenu.lua'
    callback = toolkit + 'PZSurvivorToolkit/ActionQueueInventoryRepair.lua' if source == 'cleanui' else build
    constructor_line, complete_line = (69, 47) if source == 'cleanui' else (68, 46)
    seed = dict(case=case, items=ids, baseline=baseline, chance=100, vehicleId=5, script='Base.CarNormal',
                repairSource=source, repairConstructor=action_file, repairCompletion=action_file,
                repairConstructorLine=constructor_line, repairCompletionLine=complete_line,
                placement=dict(x=100, y=100, z=0), placementProof=proof('replica' if kind == 'mp' else 'local'))
    menu = dict(source=toolkit + 'PZSurvivorWishlist/Vehicles.lua', callback=callback,
                constructor=action_file, completion=action_file, build=build,
                constructorLine=constructor_line, completionLine=complete_line,
                lookup=repair + 'shared/CleanUI/CleanUI_FixingHelper.lua' if source == 'cleanui' else False, enabled=True,
                item=ids['old'], vehicleId=5, part='EngineDoor', recipe='Fix Hood Welding', fixingNum=0, fixerNum=0,
                actionFixingNum=0, actionFixerNum=0, requiredCount=2,
                material=dict(id=ids['materialA'], type='Base.SheetMetal', uses=1),
                donor=dict(id=ids['materialB'], type='Base.SheetMetal'), fuel=dict(id=ids['torch'], type='Base.BlowTorch', uses=2))
    original = 'front,uninstall,between,install,gate,approach,repair,cross,donor'
    moved = 'front,uninstall,between,install,gate,approach,cross,repair,donor'
    stale = 'gate,approach,repair,cross,donor'
    reason = 'move_craft_inputs' if editor else 'unavailable'

    def edit(target, before, after, denied=False):
        return dict(target=target, before=before, after=after, allowed=not denied, unchanged=before == after, exactOrder=True,
                    reason=reason if denied else False)

    def pending(order):
        return {action: dict(index=order.index(action) + 1, native=False) for action in ('approach', 'repair', 'donor')}

    cut = dict(case=case, stale=edit('cross', stale, stale, denied=True), retained='gate,approach,cross',
               cancellation=dict(method='editor' if editor else 'fixture', accepted=True, reason=False),
               gate=dict(id=ids['gate'], current=True, delta=.955, elapsed=.25),
               pendingAtCut=pending(stale.split(',')), cutSnapshot=deepcopy(swap),
               repairStarts=0, repairBegins=0, repairEffects=0, donorStarts=0, donorBegins=0, donorEffects=0)
    submitted = ['front', 'uninstall:ISPathFindAction', 'uninstall', 'between', 'install:ISPathFindAction',
                 'install', 'gate', 'approach', 'repair', 'cross', 'donor']
    trace = []
    mechanics = []
    for action in ('uninstall', 'install'):
        trace.extend([dict(action=action, event='started'), dict(action=action, event='perform-begin'),
                      dict(action=action, event='perform-finish', succeeded=True)])
        if kind == 'sp':
            trace.extend([dict(action=action, event='complete-begin'), dict(action=action, event='complete-finish', succeeded=True)])
        mechanics.append(dict(success=True, current=action, traceIndex=len(trace)))
        if action == 'uninstall':
            trace.append(dict(action='between', event='started'))
    trace.append(dict(action='gate', event='started'))
    approach_trace = [dict(phase='tail', event='started'), dict(phase='tail', event='perform-begin'),
                      dict(phase='tail', event='perform-finish', succeeded=True)]
    if kind == 'sp':
        approach_trace.extend([dict(phase='tail', event='complete-begin'),
                               dict(phase='tail', event='complete-finish', succeeded=True)])
    part_menu = toolkit + 'PZSurvivorToolkit/ActionQueueVehicleParts.lua'
    row = dict(cut, editor=editor, repairSource=source, noP4=True, automaticRestoration=False,
               placement=proof('local'), baseline=deepcopy(baseline), fittedSnapshot=fitted, menu=menu,
               wrench=dict(id=ids['wrench'], equip=game + 'shared/TimedActions/ISEquipWeaponAction.lua',
                           primary=True, noQueuedEquip=True),
               reader=dict(id=ids['cross'], type='Base.BookFarming1', source=game + 'shared/TimedActions/ISReadABook.lua', independent=True),
               producers=dict(install=part_menu, uninstall=part_menu, installBody=part_actions + 'ISInstallVehiclePart.lua',
                              uninstallBody=part_actions + 'ISUninstallVehiclePart.lua'),
               donorTransfer=dict(id=ids['materialB'], type='ISInventoryTransferAction', source='root', destination=ids['bag']),
               submitted=submitted, pendingAtSubmit=pending(submitted), swapTrace=trace,
               approach=dict(vehicleId=5, area='Engine', standalone=True,
                             constructor=game + 'client/Vehicles/TimedActions/ISPathFindAction.lua'),
               vacancy=dict(vehicleId=5, part='EngineDoor', reader=ids['between'], old=ids['old'],
                            replacement=ids['replacement'], installPending=True), approachTrace=approach_trace,
               donor=edit('donor', original, original, denied=True), staleItem=ids['old'],
               fitted=edit('cross', original, moved if editor else original, denied=not editor),
               after=deepcopy(final), authority=deepcopy(final), swap=swap, mechanics=mechanics,
               progress={'front': True, 'cross': True})
    if editor:
        row['restore'] = edit('cross', moved, original)
    if kind == 'mp':
        identity = dict(case=case, actor='client1', onlineId=1, vehicleId=5, part='EngineDoor',
                        old=ids['old'], replacement=ids['replacement'])
        seed['hostIdentity'] = identity
        row['hostIdentity'], row['authorityIdentity'] = dict(identity), dict(identity)
    return seed, row, deepcopy(cut), final


def events(**values):
    return ''.join(f'{adapter.PREFIX}{key} {json.dumps(value)}\n' for key, value in values.items())


def streams(selected, seed, row, cut, final):
    layout = {key: seed[key] for key in ('case', 'vehicleId', 'script', 'placement')}
    finish = events(EVIDENCE=row, COMPLETE={'cases': selected['cases']})
    if selected['kind'] == 'sp':
        return events(LAYOUT=layout, PREPARED=seed, CUT=cut, AUTHORITY=final) + finish, ''
    identity = seed['hostIdentity']
    swap = dict(identity=identity, snapshot=row['swap'], beforeVerify=True, vacancyObserved=True)
    authority = dict(identity=identity, snapshot=final)
    return events(CUT=cut) + finish, events(LAYOUT=layout, PREPARED=seed, AUTHORITY_SWAP=swap, AUTHORITY=authority)


def verify_streams(root, selected, client, server, authority_cache='/fixture/client'):
    root = Path(root)
    (root / 'runtime.json').write_text(json.dumps(RUNTIME))
    (root / 'execution.json').write_text(json.dumps(dict(processes={'server': {'cache': authority_cache}})))
    (root / 'client1-launch.log').write_text(client)
    (root / 'server-launch.log').write_text(server)
    return adapter.verify(root, selected, {})


class RepairIdentityTests(unittest.TestCase):
    def test_scenario_selects_only_the_declared_source_and_its_matching_control(self):
        from tools.queue_checks import scenarios
        suite = adapter.definitions()[adapter.SUITE]
        for source in ('stock', 'cleanui'):
            action = adapter.REPAIR_IDENTITY + '-' + source
            for mode in ('native', 'toolkit'):
                selected = selection(source, mode)
                cases, mods = scenarios.select(suite, 'replaced-target', action, 'mp', mode, selected['options'])
                self.assertEqual(cases, selected['cases'])
                self.assertEqual(set(mods), set(selected['mods']))
                with self.assertRaisesRegex(ValueError, 'requires suite options'):
                    scenarios.select(suite, 'replaced-target', action, 'mp', mode, {})
                other = 'cleanui' if source == 'stock' else 'stock'
                with self.assertRaisesRegex(ValueError, 'requires suite options'):
                    scenarios.select(suite, 'replaced-target', action, 'mp', mode, selection(other)['options'])

    def test_repair_is_isolated_from_the_ordinary_restoration_pack(self):
        case = adapter.REPAIR_IDENTITY
        spec = next(c for c in adapter.definitions()[adapter.SUITE]['cases'] if c['id'] == case)
        self.assertEqual(spec['capability'], 'effect')
        for source in ('stock', 'cleanui'):
            selected = selection(source)
            adapter.validate(selected)
            with self.assertRaises(ValueError):
                adapter.validate(dict(selected, cases=['install-bag', case]))
            with self.assertRaises(ValueError):
                adapter.validate(dict(selected, mods=adapter.MODS))
            with self.assertRaises(ValueError):
                adapter.validate(dict(selected, options={adapter.REPAIR_SOURCE: source}))
            self.assertEqual('CleanUI' in selected['mods'], source == 'cleanui')
        ordinary = dict(selection(), cases=['install-bag'], mods=adapter.MODS, options={'mp_host': True})
        adapter.validate(ordinary)
        with self.assertRaises(ValueError):
            adapter.validate(dict(ordinary, mods=adapter.REPAIR_MODS['cleanui']))

    def test_complete_native_and_toolkit_effect_receipts_in_both_runner_modes(self):
        for source in ('stock', 'cleanui'):
            for mode in ('native', 'toolkit'):
                for kind in ('sp', 'mp'):
                    with self.subTest(source=source, mode=mode, kind=kind), tempfile.TemporaryDirectory() as tmp:
                        selected = selection(source, mode, kind)
                        adapter.validate(selected)
                        client, server = streams(selected, *evidence(source, mode, kind))
                        report = verify_streams(tmp, selected, client, server)
                        self.assertEqual(report['issues'], [])
                        outcome = report['outcomes'][0]['outcome']
                        self.assertIs(outcome['authoritySwapVerified'], kind == 'mp')
                        for flag in ('staleMoveDenied', 'donorMoveDenied', 'fittedMoveReversed'):
                            self.assertIs(outcome[flag], mode == 'toolkit')
                        for flag in ('replacementUntouched', 'unpaidRepairRemoved', 'inputsPreserved',
                                     'approachCompleted', 'readerCompleted'):
                            self.assertIs(outcome[flag], True)
                        self.assertEqual(report['outcomes'][0]['status'], 'passed')
                        self.assertNotIn('requires_review', report['evidence'])

    def test_missing_receipts_cannot_supply_authority(self):
        selected = selection()
        for copy_to_client in (False, True):
            with tempfile.TemporaryDirectory() as tmp:
                client, server = streams(selected, *evidence('cleanui', 'toolkit', 'mp'))
                report = verify_streams(tmp, selected, client + (server if copy_to_client else ''), '')
                self.assertEqual(report['outcomes'][0]['status'], 'failed')
                self.assertTrue(report['issues'])

    def test_receipt_order_and_host_identity_must_match(self):
        selected = selection()
        client, server = streams(selected, *evidence('cleanui', 'toolkit', 'mp'))
        layout, prepared, swap, authority = server.splitlines(keepends=True)
        foreign_swap = swap.replace('"onlineId": 1', '"onlineId": 2')
        for invalid in (layout + swap + prepared + authority, layout + prepared + foreign_swap + authority,
                        layout + prepared + swap + swap + authority,
                        server.replace('"vacancyObserved": true', '"vacancyObserved": false'),
                        server.replace('"beforeVerify": true', '"beforeVerify": false')):
            with tempfile.TemporaryDirectory() as tmp:
                report = verify_streams(tmp, selected, client, invalid)
                self.assertEqual(report['outcomes'][0]['status'], 'failed')

    def test_cleanui_host_sources_follow_the_executed_authority_cache(self):
        selected = selection()
        seed, row, cut, final = evidence('cleanui', 'toolkit', 'mp')
        for key in ('repairConstructor', 'repairCompletion'):
            seed[key] = seed[key].replace('/fixture/client/', '/fixture/authority/')
        client, server = streams(selected, seed, row, cut, final)
        with tempfile.TemporaryDirectory() as tmp:
            self.assertEqual(verify_streams(tmp, selected, client, server, '/fixture/authority')['issues'], [])
            report = verify_streams(tmp, selected, client, server)
            self.assertEqual(report['outcomes'][0]['status'], 'failed')

    def test_missing_item_field_cannot_be_hidden_by_matching_snapshots(self):
        seed, row, cut, final = evidence('cleanui', 'toolkit', 'mp')
        for snapshot in (seed['baseline'], final, cut['cutSnapshot'], row['baseline'], row['fittedSnapshot'],
                         row['swap'], row['cutSnapshot'], row['after'], row['authority']):
            del snapshot['items']['materialA']['repairs']
        with self.assertRaisesRegex(ValueError, 'physical state: materialA'):
            check_swap(seed, row, cut, final, True, 'cleanui', RUNTIME, True)

    def test_mechanics_completion_cannot_be_replayed_or_replaced_by_a_success_flag(self):
        for kind, boundary in (('mp', 'perform-finish'), ('sp', 'complete-finish')):
            for change in ('missing', 'replayed', 'failed'):
                with self.subTest(kind=kind, change=change):
                    seed, row, cut, final = evidence('cleanui', 'toolkit', kind)
                    trace = row['swapTrace']
                    index = next(i for i, event in enumerate(trace) if event['event'] == boundary)
                    if change == 'missing':
                        trace.pop(index)
                    elif change == 'replayed':
                        trace.insert(index, trace[index])
                    else:
                        trace[index]['succeeded'] = False
                    with self.assertRaisesRegex(ValueError, 'uninstall did not complete once'):
                        check_swap(seed, row, cut, final, True, 'cleanui', RUNTIME, kind == 'mp')

    def test_unrelated_success_event_cannot_supply_a_native_part_result(self):
        for field, value in (('traceIndex', 0), ('traceIndex', 6), ('current', 'gate')):
            seed, row, cut, final = evidence('cleanui', 'toolkit', 'mp')
            row['mechanics'][0][field] = value
            with self.assertRaisesRegex(ValueError, 'Mechanic success event'):
                check_swap(seed, row, cut, final, True, 'cleanui', RUNTIME, True)

    def test_swapped_hood_and_materials_must_stay_exact(self):
        for path, value in ((('wrench', 'noQueuedEquip'), False), (('menu', 'constructorLine'), 68),
                            (('menu', 'constructor'), '/fixture/foreign/media/lua/shared/Vehicles/TimedActions/ISFixVehiclePartAction.lua'),
                            (('menu', 'actionFixingNum'), 1), (('menu', 'requiredCount'), 3),
                            (('menu', 'material', 'id'), 999), (('menu', 'fuel', 'uses'), 1),
                            (('donorTransfer', 'destination'), 999), (('pendingAtSubmit', 'repair', 'native'), True),
                            (('approach', 'area'), 'TruckBed'), (('approach', 'vehicleId'), 99),
                            (('vacancy', 'replacement'), 999), (('vacancy', 'installPending'), False),
                            (('approachTrace', 0, 'phase'), 'swap'), (('approachTrace', 2, 'succeeded'), False),
                            (('pendingAtCut', 'approach', 'native'), True), (('retained',), 'gate,cross'),
                            (('pendingAtCut', 'donor', 'index'), 3), (('submitted', 1), 'uninstall:ISEquipWeaponAction'),
                            (('cutSnapshot', 'items', 'torch', 'uses'), 4), (('donorStarts',), 1),
                            (('swap', 'items', 'old', 'repairs'), 1), (('after', 'items', 'replacement', 'condition'), 81),
                            (('authority', 'items', 'torch', 'uses'), 4), (('fitted', 'unchanged'), True),
                            (('fitted', 'exactOrder'), False), (('stale', 'reason'), 'unavailable')):
            with self.subTest(path=path):
                seed, row, cut, final = evidence('cleanui', 'toolkit', 'mp')
                field = row
                for key in path[:-1]:
                    field = field[key]
                field[path[-1]] = value
                with self.assertRaises(ValueError):
                    check_swap(seed, row, cut, final, True, 'cleanui', RUNTIME, True)
