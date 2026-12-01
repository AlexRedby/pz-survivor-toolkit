from copy import deepcopy
from pathlib import Path
import sys
import unittest

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / 'tools'))
from queue_checks.adapters import vehicle_part_restoration as adapter
from queue_checks.adapters.vehicle_part_restoration_verifier import check_case, verify


def proof(mode):
    target = dict(x=100, y=100, z=0)
    actual = dict(x=100.5, y=100.5, z=0, square=target, currentSquare=target)
    if mode == 'local':
        actual.update(queued=0, timed=False, moving=False, hasPath=False, deferredX=0, deferredY=0)
    return dict(mode=mode, target=target, actual=actual, teleports=int(mode == 'local'),
                centers=int(mode == 'local'), centered=True, stableMs=500,
                quietMs=500 if mode == 'local' else 0, elapsedMs=1100)


def evidence(install=False, kind='sp'):
    case = 'install-bag' if install else 'uninstall-bag'
    items = [dict(id=i, type=item_type, condition=10, count=1,
                  container='bag' if i == 1 else 'root',
                  pages=99 if i == 4 else False, totalPages=100 if i == 4 else False)
             for i, item_type in enumerate(['Base.Screwdriver', 'Base.Pen', 'Base.Pencil', 'Base.BookMechanic1'], 1)]
    seed = dict(case=case, install=install, toolId=1, batteryId=19, bagId=9,
                oldPrimaryId=2, oldSecondaryId=3, bookId=4, itemIds=[1, 2, 3, 4],
                vehicleId=7, part='Battery', mechanicsLevel=0,
                placement=dict(x=100, y=100, z=0), placementProof=proof('replica' if kind == 'mp' else 'local'))
    before = dict(case=case, vehicleId=7, script='Base.CarNormal', part='Battery',
                  partItemId=False if install else 19, partCondition=100, batteryId=19,
                  batteryType='Base.CarBattery1', batteryCondition=100, batteryCharge=1,
                  batterySource='bag' if install else 'vehicle', batteryInventoryCount=1 if install else 0,
                  batteryTotalCount=1, engine=False, hoodOpen=False, driverDoorUnlocked=True, items=items,
                  bagId=9, bagWorn=True, primary=2, secondary=3)
    seed['baseline'] = before
    after = deepcopy(before)
    after.update(batterySource='vehicle' if install else 'root', partItemId=19 if install else False,
                 batteryInventoryCount=0 if install else 1)
    after['items'][-1]['pages'] = 100
    tail = deepcopy(after)
    tail['items'][-1]['pages'] = 99
    authority = dict(after, authority=True)
    native_type = 'ISInstallVehiclePart' if install else 'ISUninstallVehiclePart'
    actions = [dict(type='ISInventoryTransferAction', itemId=1, source='bag', destination='root', primary=False),
               dict(type='ISEquipWeaponAction', itemId=1, source=False, destination=False, primary=True),
               dict(type='ISOpenVehicleDoor', itemId=False),
               dict(type=native_type, itemId=19 if install else False, owner=1, duration=100),
               dict(type='ISCloseVehicleDoor', itemId=False),
               dict(type='ISInventoryTransferAction', itemId=1, source='root', destination='bag', primary=False)]
    if install:
        actions.insert(0, dict(type='ISInventoryTransferAction', itemId=19, source='bag', destination='root', primary=False))
    body = dict(type=native_type, duration=100, owner=1, itemId=19 if install else False,
                vehicleId=7, part='Battery', toolId=1, toolSource='root', primary=1, secondary=3)
    callback = 'onInstallPart' if install else 'onUninstallPart'
    observed = dict(case=case, producer=callback, clientPlacement=proof('local'), after=after, authority=authority,
                    body=body, tailStart=dict(snapshot=tail, nativeBodies=1), editor=True, noP4=True,
                    bodyProgress=True, tailProgress=True, independentTail=True, bodyOwner=1, tailOwner=2,
                    actions=actions, boundaries=[dict(phase='complete', succeeded=True)],
                    menu=dict(callback=callback, enabled=True, part='Battery', playerNum=0, itemId=19 if install else False))
    return seed, authority, observed


class VehiclePartEvidence(unittest.TestCase):
    def reject(self, mutate, install=False, kind='sp'):
        rows = evidence(install, kind)
        mutate(*rows)
        self.assertTrue(check_case(*rows, kind))

    def test_exact_native_uninstall_and_install_in_sp_and_host(self):
        for kind in ('sp', 'mp'):
            for install in (False, True):
                self.assertEqual(check_case(*evidence(install, kind), kind), [])

    def test_no_final_snapshot_only_pass(self):
        self.reject(lambda s, a, e: e.update(bodyProgress=False))
        self.reject(lambda s, a, e: e.update(tailProgress=False))
        self.reject(lambda s, a, e: next(row for row in e['actions'] if row['type'] == e['body']['type']).update(duration=1))

    def test_wrong_menu_callback_or_install_item_rejected(self):
        self.reject(lambda s, a, e: e['menu'].update(enabled=False))
        self.reject(lambda s, a, e: e['menu'].update(itemId=20), install=True)
        self.reject(lambda s, a, e: e.update(producer='onUninstallPart'), install=True)

    def test_removed_item_must_be_exact_and_present_before_tail(self):
        self.reject(lambda s, a, e: e['tailStart']['snapshot'].update(batterySource='vehicle'))
        self.reject(lambda s, a, e: e['tailStart']['snapshot'].update(batteryId=20))
        self.reject(lambda s, a, e: e['after'].update(batteryCondition=90))

    def test_installed_item_consumed_from_inventory_without_duplicate(self):
        self.reject(lambda s, a, e: e['tailStart']['snapshot'].update(batteryInventoryCount=1), install=True)
        self.reject(lambda s, a, e: e['after'].update(batteryTotalCount=2), install=True)
        self.reject(lambda s, a, e: e['actions'].append(dict(type='ISInventoryTransferAction', itemId=19,
                                                         source='root', destination='bag')), install=True)

    def test_bagged_battery_requires_one_pickup(self):
        self.reject(lambda s, a, e: e['actions'].pop(0), install=True)
        self.reject(lambda s, a, e: e['actions'].append(deepcopy(e['actions'][0])), install=True)

    def test_exact_tool_return_and_hands_required_before_tail(self):
        self.reject(lambda s, a, e: e['tailStart']['snapshot']['items'][0].update(container='root'))
        self.reject(lambda s, a, e: e['tailStart']['snapshot']['items'][0].update(count=2))
        self.reject(lambda s, a, e: e['tailStart']['snapshot'].update(primary=1))
        self.reject(lambda s, a, e: e['actions'].pop())

    def test_host_can_receive_the_close_hood_packet_after_handover(self):
        rows = evidence(True, 'mp')
        rows[2]['tailStart']['snapshot']['hoodOpen'] = True
        self.assertEqual(check_case(*rows, 'mp'), [])
        rows[2]['after']['hoodOpen'] = rows[1]['hoodOpen'] = True
        self.assertTrue(check_case(*rows, 'mp'))
        self.reject(lambda s, a, e: e['tailStart']['snapshot'].update(hoodOpen=True))
        self.reject(lambda s, a, e: e['actions'].pop(-2), kind='mp')

    def test_exact_authority_and_independent_owner_required(self):
        self.reject(lambda s, a, e: a.update(partItemId=20), install=True)
        self.reject(lambda s, a, e: e.update(tailOwner=e['bodyOwner']))

    def test_host_body_can_have_secondary_cleared_but_tail_must_restore(self):
        rows = evidence(True, 'mp')
        rows[2]['body']['secondary'] = False
        self.assertEqual(check_case(*rows, 'mp'), [])
        rows[2]['tailStart']['snapshot']['secondary'] = False
        self.assertTrue(check_case(*rows, 'mp'))

    def test_selection_rejects_non_menu_host_and_foreign_pack(self):
        selection = dict(suite=adapter.SUITE, cases=adapter.CASES, kind='mp', mode='toolkit',
                         clients=1, languages=['EN'], mods=adapter.MODS, options=dict(mp_host=True))
        adapter.validate(selection)
        selection['options'] = {}
        with self.assertRaises(ValueError):
            adapter.validate(selection)
        selection['options'] = dict(mp_host=True)
        selection['mods'] = [*adapter.MODS, 'P4TidyUpMeister']
        with self.assertRaises(ValueError):
            adapter.validate(selection)


if __name__ == '__main__':
    unittest.main()
