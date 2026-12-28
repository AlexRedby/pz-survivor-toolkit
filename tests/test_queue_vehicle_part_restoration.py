from copy import deepcopy
from pathlib import Path
import sys
import json
import tempfile
import unittest

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / 'tools'))
from queue_checks.adapters import vehicle_part_restoration as adapter
from queue_checks.adapters.vehicle_part_restoration_verifier import check_case, check_trials, verify


def proof(mode):
    target = dict(x=100, y=100, z=0)
    actual = dict(x=100.5, y=100.5, z=0, square=target, currentSquare=target)
    if mode == 'local':
        actual.update(queued=0, timed=False, moving=False, hasPath=False, deferredX=0, deferredY=0)
    return dict(mode=mode, target=target, actual=actual, teleports=int(mode == 'local'),
                centers=int(mode == 'local'), centered=True, stableMs=500,
                quietMs=500 if mode == 'local' else 0, elapsedMs=1100)


def evidence(install=False, kind='sp', case=None):
    case = case or ('install-bag' if install else 'uninstall-bag')
    failed = case == 'install-failed-host'
    install = install or failed
    part = 'EngineDoor' if failed else 'Battery'
    ground = case == 'uninstall-ground'
    nearby = case == 'uninstall-nearby'
    source = 'nearby' if nearby else 'bag'
    items = [dict(id=i, type=item_type, condition=10, count=1,
                  container=source if i == 1 else 'root',
                  pages=99 if i == 4 else False, totalPages=100 if i == 4 else False)
             for i, item_type in enumerate(['Base.Wrench' if failed else 'Base.Screwdriver', 'Base.Pen', 'Base.Pencil', 'Base.BookMechanic1'], 1)]
    seed = dict(case=case, install=install, toGround=ground, toolSource=source, toolId=1, batteryId=19, bagId=9,
                oldPrimaryId=2, oldSecondaryId=3, bookId=4, itemIds=[1, 2, 3, 4],
                vehicleId=7, part=part, mechanicsLevel=1 if failed else 0,
                placement=dict(x=100, y=100, z=0), placementProof=proof('replica' if kind == 'mp' else 'local'))
    before = dict(case=case, vehicleId=7, script='Base.CarNormal', part=part,
                  partItemId=False if install else 19, partCondition=100, batteryId=19,
                  batteryType='Base.EngineDoor1' if failed else 'Base.CarBattery1', batteryCondition=100, batteryCharge=1,
                  batterySource='bag' if install else 'vehicle', batteryInventoryCount=1 if install else 0,
                  batteryTotalCount=1, engine=False, hoodOpen=False, driverDoorUnlocked=True, items=items,
                  bagId=9, bagWorn=True, primary=2, secondary=3)
    if failed:
        seed.update(failedAttempt=True, attempt=1, maxAttempts=24, workTime=300,
                    failurePerks='Mechanics:3', basicMechanics=True, successChance=50, damageChance=50)
    if ground:
        before.update(batteryWorld=False, batteryWorldCount=0)
    if nearby:
        seed['storage'] = dict(x=101, y=100, z=0, index=2, containerIndex=0, type='shelves')
        before['storage'] = deepcopy(seed['storage'])
    seed['baseline'] = before
    after = deepcopy(before)
    after.update(batterySource='vehicle' if install else 'root', partItemId=19 if install else False,
                 batteryInventoryCount=0 if install else 1)
    if failed:
        after.update(batterySource='root', partItemId=False, batteryInventoryCount=1,
                     nativeOutcome='undamaged-failure', decidedAttempt=1, successChance=50, damageChance=50)
    if ground:
        after.update(batterySource='ground', batteryInventoryCount=0,
                     batteryWorld=dict(x=100, y=100, z=0, index=3), batteryWorldCount=1)
    after['items'][-1]['pages'] = 100
    tail = deepcopy(after)
    tail['items'][-1]['pages'] = 99
    authority = dict(after, authority=True)
    native_type = 'PZSTUninstallToGround' if ground else 'ISInstallVehiclePart' if install else 'ISUninstallVehiclePart'
    actions = [dict(type='ISInventoryTransferAction', itemId=1, source=source, destination='root', primary=False),
               dict(type='ISEquipWeaponAction', itemId=1, source=False, destination=False, primary=True),
               dict(type='ISOpenVehicleDoor', itemId=False),
               dict(type=native_type, itemId=19 if install else False, owner=1, duration=280 if failed else 100),
               dict(type='ISCloseVehicleDoor', itemId=False),
               dict(type='ISInventoryTransferAction', itemId=1, source='root', destination=source, primary=False)]
    if failed:
        actions = [row for row in actions if row['type'] not in ('ISOpenVehicleDoor', 'ISCloseVehicleDoor')]
    if install:
        actions.insert(0, dict(type='ISInventoryTransferAction', itemId=19, source='bag', destination='root', primary=False))
    body = dict(type=native_type, duration=100, owner=1, itemId=19 if install else False,
                vehicleId=7, part=part, toolId=1, toolSource='root', primary=1, secondary=3)
    callback = 'uninstallToGround' if ground else 'onInstallPart' if install else 'onUninstallPart'
    observed = dict(case=case, attempt=1, ownerBeforeTail=1, producer=callback, clientPlacement=proof('local'), after=after, authority=authority,
                    body=body, tailStart=dict(snapshot=tail, nativeBodies=1), editor=True, noP4=True,
                    bodyProgress=True, tailProgress=True, independentTail=True, bodyOwner=1, tailOwner=2,
                    actions=actions, boundaries=[dict(phase='complete', succeeded=True)],
                    menu=dict(callback=callback, enabled=True, part=part, playerNum=0, pzstCategory=False, pzstKey=False, itemId=19 if install else False))
    if failed:
        observed['mechanicResults'] = [dict(attempt=1, playerNum=0, success=False,
                                          bodyType='ISInstallVehiclePart', bodyOwner=1, bodyProgress=True, beforeTail=True)]
    if ground:
        body['square'] = dict(x=100, y=100, z=0)
        observed['menu'].update(pzstCategory='vehicle', pzstKey='uninstallGround')
    return seed, authority, observed


def failed_trial(outcome='undamaged-failure', attempt=1):
    seed, authority, observed = evidence(kind='mp', case='install-failed-host')
    seed['attempt'] = observed['attempt'] = attempt
    observed['after']['decidedAttempt'] = attempt
    observed['after']['nativeOutcome'] = outcome
    observed['mechanicResults'] = [dict(attempt=attempt, playerNum=0, success=outcome == 'installed',
                                      bodyType='ISInstallVehiclePart', bodyOwner=1, bodyProgress=True, beforeTail=True)]
    snapshots = (observed['tailStart']['snapshot'], observed['after'])
    for snapshot in snapshots:
        if outcome == 'installed':
            snapshot.update(batterySource='vehicle', partItemId=seed['batteryId'], batteryInventoryCount=0)
        elif outcome == 'damaged-failure':
            snapshot['batteryCondition'] = seed['baseline']['batteryCondition'] - 6
    authority.clear()
    authority.update(observed['after'], authority=True)
    return seed, authority, observed


def trial_stream():
    first = failed_trial('installed', 1)
    second = failed_trial('damaged-failure', 2)
    final = failed_trial(attempt=3)
    retries = [dict(case=s['case'], attempt=s['attempt'], prepared=s, authority=a, evidence=e)
               for s, a, e in (first, second)]
    return [first[0], second[0], final[0]], [first[1], second[1], final[1]], final[2], retries


class VehiclePartEvidence(unittest.TestCase):
    def reject(self, mutate, install=False, kind='sp', case=None):
        rows = evidence(install, kind, case)
        mutate(*rows)
        self.assertTrue(check_case(*rows, kind))

    def test_exact_native_uninstall_and_install_in_sp_and_host(self):
        for kind in ('sp', 'mp'):
            for install in (False, True):
                self.assertEqual(check_case(*evidence(install, kind), kind), [])

    def test_ground_and_nearby_restore_the_exact_tool_and_grip(self):
        for kind in ('sp', 'mp'):
            for case in ('uninstall-ground', 'uninstall-nearby'):
                self.assertEqual(check_case(*evidence(kind=kind, case=case), kind), [])
                self.reject(lambda s, a, e: e['tailStart']['snapshot']['items'][0].update(container='root'),
                            kind=kind, case=case)
                self.reject(lambda s, a, e: e['tailStart']['snapshot'].update(primary=1),
                            kind=kind, case=case)
                self.reject(lambda s, a, e: e['actions'].pop(), kind=kind, case=case)

    def test_ground_requires_the_exact_menu_body_and_world_identity(self):
        case = 'uninstall-ground'
        self.reject(lambda s, a, e: e['menu'].update(pzstKey='uninstall'), case=case)
        self.reject(lambda s, a, e: e['body'].update(type='ISUninstallVehiclePart'), case=case)
        self.reject(lambda s, a, e: e['tailStart']['snapshot'].update(batteryWorldCount=2), case=case)
        self.reject(lambda s, a, e: e['tailStart']['snapshot']['batteryWorld'].update(x=101), case=case)
        self.reject(lambda s, a, e: e['tailStart']['snapshot']['batteryWorld'].update(index=4), case=case)
        self.reject(lambda s, a, e: e['tailStart']['snapshot'].update(batterySource='root', batteryInventoryCount=1), case=case)
        self.reject(lambda s, a, e: s.update(toGround=False), case=case)

    def test_nearby_requires_a_bound_external_source_and_one_exact_return(self):
        case = 'uninstall-nearby'
        self.reject(lambda s, a, e: e['tailStart']['snapshot']['storage'].update(index=3), case=case)
        self.reject(lambda s, a, e: s['storage'].update(x=103), case=case)
        self.reject(lambda s, a, e: s.update(toolSource='bag'), case=case)
        rows = evidence(case=case)
        for storage in (rows[0]['storage'], rows[0]['baseline']['storage'], rows[1]['storage'],
                        rows[2]['after']['storage'], rows[2]['tailStart']['snapshot']['storage']):
            storage['type'] = 'proximity'
        self.assertTrue(check_case(*rows, 'sp'))
        self.reject(lambda s, a, e: e['actions'][0].update(source='bag'), case=case)
        self.reject(lambda s, a, e: e['actions'][-1].update(destination='bag'), case=case)
        self.reject(lambda s, a, e: e['actions'].append(deepcopy(e['actions'][-1])), case=case)

    def test_failed_install_keeps_undamaged_input_root_and_returns_only_the_tool(self):
        rows = failed_trial()
        self.assertEqual(check_case(*rows, 'mp'), [])
        self.reject(lambda s, a, e: e['tailStart']['snapshot'].update(batterySource='bag'),
                    case='install-failed-host', kind='mp')
        self.reject(lambda s, a, e: e['tailStart']['snapshot'].update(batteryCondition=94),
                    case='install-failed-host', kind='mp')
        self.reject(lambda s, a, e: e['after'].update(nativeOutcome='installed'),
                    case='install-failed-host', kind='mp')
        self.reject(lambda s, a, e: e['actions'].append(dict(type='ISInventoryTransferAction', itemId=s['batteryId'],
                                                         source='root', destination='bag')),
                    case='install-failed-host', kind='mp')
        self.reject(lambda s, a, e: s.update(successChance=0, damageChance=100),
                    case='install-failed-host', kind='mp')
        self.reject(lambda s, a, e: e.update(ownerBeforeTail=False),
                    case='install-failed-host', kind='mp')

    def test_unchanged_failure_requires_the_actual_stock_failure_result(self):
        rows = failed_trial()
        rows[2]['mechanicResults'] = []
        self.assertTrue(check_case(*rows, 'mp'))
        rows = failed_trial()
        rows[2]['mechanicResults'] = [False]
        self.assertTrue(check_case(*rows, 'mp'))
        for field, value in (('success', True), ('attempt', 2), ('playerNum', 1),
                             ('bodyOwner', 2), ('bodyProgress', False)):
            rows = failed_trial()
            rows[2]['mechanicResults'][0][field] = value
            self.assertTrue(check_case(*rows, 'mp'))
        rows = failed_trial()
        rows[2]['mechanicResults'][0]['beforeTail'] = False
        self.assertEqual(check_case(*rows, 'mp'), [])

    def test_all_real_trials_require_ordered_native_evidence_and_authority(self):
        self.assertEqual(check_trials(*trial_stream(), 'mp'), [])
        rows = trial_stream()
        rows[0][1]['attempt'] = 3
        self.assertTrue(check_trials(*rows, 'mp'))
        rows = trial_stream()
        rows[3].pop()
        self.assertTrue(check_trials(*rows, 'mp'))
        rows = trial_stream()
        rows[3][0]['evidence']['bodyProgress'] = False
        self.assertTrue(check_trials(*rows, 'mp'))
        rows = trial_stream()
        rows[3][1]['evidence']['tailStart']['snapshot']['batteryCondition'] = 100
        self.assertTrue(check_trials(*rows, 'mp'))
        rows = trial_stream()
        rows[0][-1]['batteryId'] = 20
        self.assertTrue(check_trials(*rows, 'mp'))
        rows = trial_stream()
        rows[3][0]['authority']['nativeOutcome'] = 'undamaged-failure'
        self.assertTrue(check_trials(*rows, 'mp'))

    def test_native_logs_allow_only_the_bounded_retry_case_to_repeat(self):
        prepared, authorities, observed, retries = trial_stream()
        case = 'install-failed-host'
        selection = dict(cases=[case], kind='mp')
        def line(event, row):
            return adapter.PREFIX + event + ' ' + json.dumps(row) + '\n'
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            client = ''.join(line('MECHANIC_RESULT', dict(case=case, result=row['evidence']['mechanicResults'][0]))
                             + line('ATTEMPT', row) for row in retries)
            client += line('MECHANIC_RESULT', dict(case=case, result=observed['mechanicResults'][0]))
            client += line('EVIDENCE', observed) + line('COMPLETE', dict(cases=[case]))
            server = ''.join(line('PREPARED', row) + line('AUTHORITY', authority)
                             for row, authority in zip(prepared, authorities))
            (root / 'client1-launch.log').write_text(client)
            (root / 'server-launch.log').write_text(server)
            self.assertEqual(verify(root, selection, {})['issues'], [])
            (root / 'client1-launch.log').write_text(client + line('ATTEMPT', retries[0]))
            self.assertTrue(verify(root, selection, {})['issues'])
            (root / 'client1-launch.log').write_text(client)
            missing_result = client.replace(line('MECHANIC_RESULT', dict(case=case, result=observed['mechanicResults'][0])), '')
            (root / 'client1-launch.log').write_text(missing_result)
            self.assertTrue(verify(root, selection, {})['issues'])
            (root / 'client1-launch.log').write_text(client)
            (root / 'server-launch.log').write_text(server + line('PREPARED', prepared[-1]))
            self.assertTrue(verify(root, selection, {})['issues'])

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
        selection = dict(suite=adapter.SUITE, cases=adapter.RESTORATION_CASES, kind='mp', mode='toolkit',
                         clients=1, languages=['EN'], mods=adapter.MODS, options=dict(mp_host=True))
        adapter.validate(selection)
        selection['options'] = {}
        with self.assertRaises(ValueError):
            adapter.validate(selection)
        selection['options'] = dict(mp_host=True)
        selection['mods'] = [*adapter.MODS, 'P4TidyUpMeister']
        with self.assertRaises(ValueError):
            adapter.validate(selection)
        selection.update(mods=adapter.MODS, kind='sp', cases=['install-failed-host'])
        with self.assertRaises(ValueError):
            adapter.validate(selection)


if __name__ == '__main__':
    unittest.main()
