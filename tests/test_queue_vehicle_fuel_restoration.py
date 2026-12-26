from copy import deepcopy
from pathlib import Path
import json
import sys
import tempfile
import unittest

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / 'tools'))
from queue_checks.adapters import vehicle_fuel_restoration as adapter
from queue_checks.adapters.vehicle_fuel_restoration_verifier import check_case, check_pump_payment, verify
from tests.test_queue_vehicle_tire_restoration import proof


def station_evidence(editor=True, kind='sp'):
    case = 'station-editor-on' if editor else 'station-editor-off'
    pump = dict(x=100, y=100, z=0, objectIndex=2, sprite='location_shop_fossoil_01_12')
    pump_state = dict(pump, fuel=16, powered=True, spriteFuelAmount=20000,
                      gridPower=False, generatorPower=True)
    items = [dict(id=i, type=item_type, condition=10, container='bag' if i == 1 else 'root',
                  amount=2 if i == 1 else False, capacity=10 if i == 1 else False,
                  petrol=i == 1, pages=99 if i == 4 else False, totalPages=100 if i == 4 else False)
             for i, item_type in enumerate(['Base.PetrolCan', 'Base.Pen', 'Base.Pencil', 'Base.BookMechanic1'], 1)]
    before = dict(case=case, vehicleId=7, script='Base.CarNormal', part='GasTank',
                  tank=28, tankCapacity=30, partCondition=100, engine=False, items=items,
                  bagWorn=True, primary=2, secondary=3, pump=pump_state)
    seed = dict(case=case, station=True, menu='station', siphon=False, batch=False,
                held=False, holdSlot=False, editor=editor, canType='Base.PetrolCan',
                canId=1, oldPrimaryId=2, oldSecondaryId=3, bookId=4, bagId=9,
                itemIds=[1, 2, 3, 4], vehicleId=7, part='GasTank', pump=pump,
                stockJerryCanLitres=10, fuelStationGasInfinite=False, baseline=before,
                placement=dict(x=100, y=100, z=0),
                placementProof=proof('replica' if kind == 'mp' else 'local'))
    after = deepcopy(before)
    after['tank'] = 30
    after['pump']['fuel'] = 15
    after['items'][-1]['pages'] = 100
    authority = dict(deepcopy(after), authority=True)
    tail = deepcopy(after)
    tail['items'][-1]['pages'] = 99
    running = deepcopy(before)
    running['tank'] = 29
    running['pump']['fuel'] = 15
    body = dict(type='ISRefuelFromGasPump', duration=100, owner=1, itemId=False,
                vehicleId=7, part='GasTank', fuelStation=pump, tankStart=28, tankTarget=30,
                pumpStart=16, pumpTarget=14.4, lastProgress=.9, amountSent=29, pumpFuel=15,
                primary=2, secondary=3, snapshot=running, borrowings=[] if editor else False)
    actions = [dict(type='ISPathFindAction', itemId=False, owner=1),
               dict(type='ISRefuelFromGasPump', itemId=False, owner=1, duration=100),
               dict(type='ISReadABook', itemId=4, owner=2)]
    observed = dict(case=case, producer='ISVehiclePartMenu.onPumpGasoline', borrowed='none',
                    menu=dict(callback='ISVehiclePartMenu.onPumpGasoline', enabled=True, part='GasTank', playerNum=0),
                    clientPlacement=proof('local'), after=after, authority=authority,
                    body=body, bodies=[body], actions=actions,
                    tailStart=dict(snapshot=tail, nativeBodies=1), editor=editor, noP4=True,
                    bodyProgress=True, tailProgress=True, independentTail=True, bodyOwner=1, tailOwner=2,
                    complete=True, boundaries=[dict(phase='complete', succeeded=True, itemId=False)])
    return seed, authority, observed


def pump_evidence(case='pump-can-residual', kind='sp'):
    seed, _, evidence = station_evidence(editor=not case.endswith('-editor-off'), kind=kind)
    before = seed['baseline']
    before['case'] = case
    before['items'][0]['amount'] = 0
    before['items'][0]['petrol'] = False
    seed.update(case=case, station=False, device='pump', stop=False, residual='residual' in case,
                menu='pump', canIds=[1], can2Id=False)
    after = deepcopy(before)
    after['items'][0].update(amount=10, petrol=True)
    after['items'][-1]['pages'] = 100
    after['pump']['fuel'] = 24 if case.endswith('-native') else 6
    authority = dict(deepcopy(after), authority=True)
    running = deepcopy(before)
    running.update(secondary=1)
    running['items'][0].update(amount=1, petrol=True, container='root')
    running['pump']['fuel'] = 15
    body = dict(type='ISTakeFuel', id=1, amount=1, progress=.21, duration=500,
                itemStart=0, itemTarget=10, snapshot=running, startSnapshot=running)
    tail = deepcopy(after)
    tail['items'][-1]['pages'] = 99
    evidence.update(case=case, producer='onTakeFuelNew', menu='pump', duration=500, after=after, authority=authority,
                    body=body, bodies=[body], tailStart=dict(snapshot=tail, nativeBodies=1),
                    finishRequest=dict(progress=.21, snapshot=deepcopy(running)),
                    actions=[dict(type='ISInventoryTransferAction', itemId=1, source='bag', destination='root'),
                             dict(type='ISTakeFuel', itemId=1),
                             dict(type='ISInventoryTransferAction', itemId=1, source='root', destination='bag')],
                    boundaries=[dict(phase='complete', succeeded=True, itemId=1)])
    return seed, authority, evidence


def manual_evidence(case, manual_id, primary):
    siphon = case.startswith('siphon-')
    item_types = ['Base.PetrolCan', 'Base.Pen', 'Base.Pencil', 'Base.BookMechanic1']
    if siphon:
        item_types.append('Base.RubberHose')
    tools = (1, 5) if siphon else (1,)
    amount, paid_amount, tank, paid_tank = (0, 2, 2, 0) if siphon else (2, 0, 5, 7)
    items = [dict(id=i, type=item_type, condition=10, container='bag' if i in tools else 'root',
                  amount=amount if i == 1 else False, capacity=10 if i == 1 else False,
                  petrol=i == 1 and not siphon, pages=99 if i == 4 else False,
                  totalPages=100 if i == 4 else False)
             for i, item_type in enumerate(item_types, 1)]
    before = dict(case=case, vehicleId=7, part='GasTank', script='Base.CarNormal', tank=tank,
                  tankCapacity=30, partCondition=100, engine=False, bagWorn=True,
                  primary=2, secondary=3, items=items)
    seed = dict(case=case, baseline=before, vehicleId=7, part='GasTank', held=False, holdSlot=False,
                menu='context', siphon=siphon, editor=False, canId=1, canType='Base.PetrolCan',
                oldPrimaryId=2, oldSecondaryId=3, bookId=4, hoseId=5 if siphon else False,
                itemIds=[row['id'] for row in items])
    after = deepcopy(before)
    after['tank'] = paid_tank
    after['primary' if primary else 'secondary'] = manual_id
    after['items'][manual_id - 1]['container'] = 'root'
    after['items'][0].update(amount=paid_amount, petrol=siphon)
    after['items'][3]['pages'] = 100
    authority = dict(deepcopy(after), authority=True)
    tail = deepcopy(after)
    tail['items'][3]['pages'] = 99
    body_type = 'ISTakeGasolineFromVehicle' if siphon else 'ISAddGasolineToVehicle'
    body = dict(type=body_type, itemId=1, vehicleId=7, part='GasTank', source='root',
                primary=5 if siphon else 1, secondary=1 if siphon else 3,
                hoseId=5 if siphon else False, hoseTagged=siphon, hoseSource='root' if siphon else False,
                tankStart=tank, tankTarget=paid_tank, itemStart=amount, itemTarget=paid_amount)
    equip_callback = 'OnPrimaryWeapon' if primary else 'OnSecondWeapon'
    fuel_callback = 'onTakeFuelNew' if siphon else 'onAddFuelNew'
    manual = dict(itemId=manual_id, primary=primary, source='bag', pending=True, canId=1, part='GasTank',
                  callback=f'ISInventoryPaneContextMenu.{equip_callback}',
                  fuelCallback=f'ISVehiclePartMenu.{fuel_callback}')
    actions = [dict(type='ISInventoryTransferAction', itemId=manual_id, source='bag', destination='root'),
               dict(type='ISEquipWeaponAction', itemId=manual_id, primary=primary)]
    borrowed = [item_id for item_id in tools if item_id != manual_id]
    actions.extend(dict(type='ISInventoryTransferAction', itemId=item_id, source='bag', destination='root')
                   for item_id in borrowed)
    actions.extend((dict(type=body_type, itemId=1), dict(type='ISReadABook', itemId=4)))
    actions.extend(dict(type='ISInventoryTransferAction', itemId=item_id, source='root', destination='bag')
                   for item_id in borrowed)
    evidence = dict(manual=manual, after=after, authority=authority, editor=False, menu='context',
                    noP4=True, bodyProgress=True, tailProgress=True, independentTail=True, duration=100,
                    complete=True, body=body, bodies=[body], actions=actions,
                    tailStart=dict(snapshot=tail, nativeBodies=1),
                    boundaries=[dict(phase='complete', succeeded=True, itemId=1)])
    return seed, authority, evidence


class ManualFuelEvidence(unittest.TestCase):
    def test_exact_manual_grip_survives_fuel_and_independent_reader(self):
        for case, item_id, primary in (('context-manual-can-editor-off', 1, True),
                                       ('siphon-context-manual-secondary-editor-off', 1, False),
                                       ('siphon-context-manual-hose-editor-off', 5, True),
                                       ('siphon-context-manual-primary-editor-off', 1, True)):
            for kind in ('sp', 'mp'):
                with self.subTest(case=case, kind=kind):
                    rows = manual_evidence(case, item_id, primary)
                    self.assertEqual(check_case(*rows, kind), [])

    def test_manual_primary_can_can_move_through_secondary_and_hose_cleanup(self):
        rows = manual_evidence('siphon-context-manual-primary-editor-off', 1, True)
        actions = rows[2]['actions']
        actions[3:3] = [dict(type='ISEquipWeaponAction', itemId=1, primary=False),
                        dict(type='ISEquipWeaponAction', itemId=5, primary=True)]
        actions[-1:-1] = [dict(type='ISUnequipAction', itemId=5),
                          dict(type='ISEquipWeaponAction', itemId=3, primary=False),
                          dict(type='ISEquipWeaponAction', itemId=1, primary=True)]
        self.assertEqual(check_case(*rows, 'sp'), [])
        actions.insert(-1, dict(type='ISUnequipAction', itemId=1))
        self.assertTrue(check_case(*rows, 'sp'))

    def test_reject_partial_or_replayed_preparation_and_wrong_handover(self):
        for mutate in (lambda e: e['manual'].update(pending=False),
                       lambda e: e['actions'].reverse(),
                       lambda e: e['actions'].append(deepcopy(e['actions'][0])),
                       lambda e: e['actions'].append(deepcopy(e['actions'][1])),
                       lambda e: e['actions'].pop(),
                       lambda e: e['actions'].append(dict(type='ISUnequipAction', itemId=1)),
                       lambda e: e['body'].update(secondary=3),
                       lambda e: e['tailStart']['snapshot']['items'][4].update(container='root'),
                       lambda e: e['tailStart']['snapshot'].update(secondary=3)):
            rows = manual_evidence('siphon-context-manual-secondary-editor-off', 1, False)
            mutate(rows[2])
            self.assertTrue(check_case(*rows, 'sp'))


class PumpConservationEvidence(unittest.TestCase):
    def test_exact_residual_payment_in_sp_and_host_with_editor_on_and_off(self):
        for kind in ('sp', 'mp'):
            for case in ('pump-can-residual', 'pump-can-residual-editor-off', 'pump-can-residual-native'):
                with self.subTest(kind=kind, case=case):
                    self.assertEqual(check_case(*pump_evidence(case, kind), kind), [])

    def test_native_credit_never_satisfies_toolkit_conservation(self):
        for kind in ('sp', 'mp'):
            seed, authority, evidence = pump_evidence(kind=kind)
            authority['pump']['fuel'] = evidence['after']['pump']['fuel'] = 24
            self.assertTrue(check_case(seed, authority, evidence, kind))
            seed['case'] = 'pump-can-bag'
            self.assertTrue(check_case(seed, authority, evidence, kind))

    def test_control_must_reproduce_the_credit_instead_of_accepting_fixed_payment(self):
        seed, authority, evidence = pump_evidence('pump-can-residual-native')
        authority['pump']['fuel'] = evidence['after']['pump']['fuel'] = 6
        self.assertTrue(check_case(seed, authority, evidence, 'mp'))

    def test_real_positive_unpaid_residual_and_timed_payment_required(self):
        for change in (lambda s, e: e.pop('finishRequest'),
                       lambda s, e: e['finishRequest'].update(progress=.9),
                       lambda s, e: e['finishRequest']['snapshot']['items'][0].update(amount=10),
                       lambda s, e: e['finishRequest']['snapshot']['pump'].update(fuel=16),
                       lambda s, e: s.update(residual=False)):
            seed, authority, evidence = pump_evidence()
            change(seed, evidence)
            self.assertTrue(check_case(seed, authority, evidence, 'sp'))

    def test_ordinary_single_and_batch_payment_cannot_accept_native_credit(self):
        self.assertEqual(check_pump_payment(dict(case='pump-can-bag'), {}, 10, 10, 'mp'), [])
        self.assertTrue(check_pump_payment(dict(case='pump-can-bag'), {}, 10, 8, 'mp'))
        self.assertTrue(check_pump_payment(dict(case='pump-fill-all-bag'), {}, 5, 3, 'mp'))

    def test_independent_authority_finish_request_is_mandatory(self):
        seed, authority, evidence = pump_evidence(kind='mp')
        def record(event, value):
            return adapter.PREFIX + event + ' ' + json.dumps(value) + '\n'
        with tempfile.TemporaryDirectory() as folder:
            root = Path(folder)
            client = record('EVIDENCE', evidence) + record('COMPLETE', dict(cases=[seed['case']]))
            (root / 'client1-launch.log').write_text(client)
            prepared = record('PREPARED', seed) + record('AUTHORITY', authority)
            (root / 'server-launch.log').write_text(prepared)
            selection = dict(kind='mp', cases=[seed['case']])
            self.assertTrue(verify(root, selection, {})['issues'])
            receipt = record('FINISH_REQUEST', dict(case=seed['case'], observation=evidence['finishRequest']))
            (root / 'server-launch.log').write_text(prepared + receipt)
            self.assertEqual(verify(root, selection, {})['issues'], [])



class StationEvidence(unittest.TestCase):
    def reject(self, mutate, kind='sp'):
        rows = station_evidence(kind=kind)
        mutate(*rows)
        self.assertTrue(check_case(*rows, kind))

    def test_native_station_control_with_editor_on_and_off_in_sp_and_host(self):
        for kind in ('sp', 'mp'):
            for editor in (True, False):
                with self.subTest(kind=kind, editor=editor):
                    self.assertEqual(check_case(*station_evidence(editor, kind), kind), [])

    def test_stock_floor_ceil_debit_is_not_invented_exact_litre_conservation(self):
        seed, authority, observed = station_evidence()
        self.assertNotEqual(seed['baseline']['tank'] + seed['baseline']['pump']['fuel'] * 10 / 8,
                            authority['tank'] + authority['pump']['fuel'] * 10 / 8)
        self.assertEqual(check_case(seed, authority, observed, 'sp'), [])
        for fuel in (16, 14, 14.4):
            rows = station_evidence()
            for snapshot in (rows[1], rows[2]['after']):
                snapshot['pump']['fuel'] = fuel
            self.assertTrue(check_case(*rows, 'sp'))

    def test_last_native_update_must_explain_the_observed_pump_debit(self):
        self.reject(lambda s, a, e: e['body'].update(lastProgress=.2))
        self.reject(lambda s, a, e: e['body'].update(amountSent=30))
        self.reject(lambda s, a, e: e['body'].update(pumpTarget=14))
        self.reject(lambda s, a, e: e['body']['snapshot']['pump'].update(fuel=16))
        self.reject(lambda s, a, e: e['body']['snapshot'].update(tank=28))
        self.reject(lambda s, a, e: e['body'].update(lastProgress=float('nan')))
        self.reject(lambda s, a, e: s.update(stockJerryCanLitres=0))

    def test_final_authority_must_match_exact_tank_and_pump(self):
        self.reject(lambda s, a, e: a['pump'].update(fuel=16), kind='mp')
        rows = station_evidence(kind='mp')
        rows[1]['tank'] = rows[2]['after']['tank'] = 29
        self.assertTrue(check_case(*rows, 'mp'))

    def test_real_native_producer_body_and_progress_required(self):
        self.reject(lambda s, a, e: e.update(producer='ISVehiclePartMenu.onAddGasoline'))
        self.reject(lambda s, a, e: e['menu'].update(enabled=False))
        self.reject(lambda s, a, e: e['body'].update(type='ISAddGasolineToVehicle'))
        self.reject(lambda s, a, e: e['body'].update(itemId=1))
        self.reject(lambda s, a, e: e.update(bodyProgress=False))
        self.reject(lambda s, a, e: e.update(complete=False))
        self.reject(lambda s, a, e: e.update(bodies=[]))

    def test_exact_powered_native_station_identity_and_finite_supply_required(self):
        self.reject(lambda s, a, e: e['body']['fuelStation'].update(objectIndex=3))
        self.reject(lambda s, a, e: e['body']['snapshot']['pump'].update(powered=False))
        self.reject(lambda s, a, e: e['after']['pump'].update(sprite='foreign-pump'))
        self.reject(lambda s, a, e: s.update(fuelStationGasInfinite=True))
        self.reject(lambda s, a, e: e['body']['snapshot']['pump'].update(gridPower=False, generatorPower=False))
        self.reject(lambda s, a, e: s['pump'].pop('objectIndex'))
        self.reject(lambda s, a, e: e['body']['snapshot']['pump'].update(spriteFuelAmount=0))

    def test_no_transfer_equip_cleanup_or_unobserved_extra_action(self):
        for native_type in ('ISInventoryTransferAction', 'ISEquipWeaponAction', 'ISWorldObjectAction'):
            self.reject(lambda s, a, e, t=native_type: e['actions'].insert(
                1, dict(type=t, itemId=1, source='bag', destination='root')))
        self.reject(lambda s, a, e: e.update(borrowed='can'))
        self.reject(lambda s, a, e: e['body'].update(borrowings=[dict(itemId=1)]))
        rows = station_evidence(editor=False)
        rows[2]['body']['borrowings'] = [dict(itemId=1)]
        self.assertTrue(check_case(*rows, 'sp'))
        self.reject(lambda s, a, e: e['actions'].insert(2, deepcopy(e['actions'][1])))

    def test_original_hands_and_exact_bagged_can_unchanged_during_body_tail_and_final(self):
        for phase in ('snapshot', 'tail', 'after'):
            def snapshot(e):
                return e['body']['snapshot'] if phase == 'snapshot' else e['tailStart']['snapshot'] if phase == 'tail' else e['after']
            self.reject(lambda s, a, e: snapshot(e).update(primary=1))
            self.reject(lambda s, a, e: snapshot(e)['items'][0].update(container='root'))
            self.reject(lambda s, a, e: snapshot(e)['items'][0].update(amount=0))
            self.reject(lambda s, a, e: snapshot(e)['items'][0].update(id=99))
        self.reject(lambda s, a, e: e['body'].update(secondary=False))

    def test_independent_native_tail_cannot_share_owner_or_precede_payment(self):
        self.reject(lambda s, a, e: e.update(tailOwner=e['bodyOwner']))
        self.reject(lambda s, a, e: e['actions'][-1].update(owner=1))
        self.reject(lambda s, a, e: e.update(tailProgress=False))
        self.reject(lambda s, a, e: e['tailStart'].update(nativeBodies=0))
        self.reject(lambda s, a, e: e['tailStart']['snapshot'].update(tank=28))
        self.reject(lambda s, a, e: e['after']['items'][-1].update(pages=99))

    def test_host_final_tank_packet_can_follow_native_reader_handover(self):
        rows = station_evidence(kind='mp')
        rows[2]['tailStart']['snapshot']['tank'] = 29
        self.assertEqual(check_case(*rows, 'mp'), [])
        self.reject(lambda s, a, e: e['tailStart']['snapshot'].update(tank=28), kind='mp')
        self.reject(lambda s, a, e: e['tailStart']['snapshot']['pump'].update(fuel=16), kind='mp')

    def test_only_queued_nominal_duration_is_fixed_by_stock_fuel_volume(self):
        rows = station_evidence()
        rows[2]['body']['duration'] = 400
        self.assertEqual(check_case(*rows, 'sp'), [])
        self.reject(lambda s, a, e: e['actions'][1].update(duration=2))
        self.reject(lambda s, a, e: e['body'].update(duration=1))

    def test_station_receipts_verify_in_client_and_independent_host_logs(self):
        for kind in ('sp', 'mp'):
            seed, authority, observed = station_evidence(kind=kind)
            cases = [seed['case']]
            def record(event, value):
                return adapter.PREFIX + event + ' ' + json.dumps(value) + '\n'
            prepared = record('PREPARED', seed) + record('AUTHORITY', authority)
            client = record('EVIDENCE', observed) + record('COMPLETE', dict(cases=cases))
            with tempfile.TemporaryDirectory() as folder:
                root = Path(folder)
                (root / 'client1-launch.log').write_text(client if kind == 'mp' else prepared + client)
                if kind == 'mp':
                    (root / 'server-launch.log').write_text(prepared)
                report = verify(root, dict(kind=kind, cases=cases), {})
                self.assertEqual(report['issues'], [])
                self.assertEqual(report['outcomes'][0]['status'], 'passed')

    def test_station_selection_remains_ordered_and_requires_menu_host(self):
        selected = dict(suite=adapter.SUITE, cases=['station-editor-on', 'station-editor-off'],
                        kind='mp', mode='toolkit', clients=1, languages=['EN'], mods=adapter.MODS,
                        options=dict(mp_host=True))
        adapter.validate(selected)
        selected['cases'].reverse()
        with self.assertRaises(ValueError):
            adapter.validate(selected)
        selected['cases'].reverse()
        selected['options'] = {}
        with self.assertRaises(ValueError):
            adapter.validate(selected)


if __name__ == '__main__':
    unittest.main()
