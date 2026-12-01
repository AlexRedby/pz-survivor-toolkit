from copy import deepcopy
from pathlib import Path
import json
import sys
import tempfile
import unittest

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / 'tools'))
from queue_checks.adapters import vehicle_fuel_restoration as adapter
from queue_checks.adapters.vehicle_fuel_restoration_verifier import check_case, verify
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
