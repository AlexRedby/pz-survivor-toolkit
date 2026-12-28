from copy import deepcopy
import json
from pathlib import Path
import sys
from tempfile import TemporaryDirectory
import unittest

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "tools"))
from queue_checks import report, scenarios
from queue_checks.adapters import vehicle_tire_restoration as adapter
from queue_checks.adapters.vehicle_tire_restoration_verifier import check_case, verify


def proof(mode):
    target = dict(x=100, y=100, z=0)
    actual = dict(x=100.5, y=100.5, z=0, square=target, currentSquare=target)
    if mode == "local":
        actual.update(
            queued=0, timed=False, moving=False, hasPath=False, deferredX=0, deferredY=0
        )
    return dict(
        mode=mode,
        target=target,
        actual=actual,
        teleports=int(mode == "local"),
        centers=int(mode == "local"),
        centered=True,
        stableMs=500,
        quietMs=500 if mode == "local" else 0,
        elapsedMs=1100,
    )


def evidence(inflate=True, kind="sp"):
    case = "inflate-bag" if inflate else "deflate-bare"
    items = [
        dict(
            id=i,
            type=t,
            condition=10,
            container="bag" if i == 1 else "root",
            pages=99 if i == 4 else False,
            totalPages=100 if i == 4 else False,
        )
        for i, t in enumerate(
            ["Base.TirePump", "Base.Pen", "Base.Pencil", "Base.BookMechanic1"], 1
        )
    ]
    seed = dict(
        case=case,
        inflate=inflate,
        pumpId=1,
        bagId=9,
        oldPrimaryId=2 if inflate else False,
        oldSecondaryId=3 if inflate else False,
        bookId=4,
        itemIds=[1, 2, 3, 4],
        vehicleId=7,
        part="TireFrontLeft",
        placement=dict(x=100, y=100, z=0),
        placementProof=proof("replica" if kind == "mp" else "local"),
    )
    before = dict(
        case=case,
        vehicleId=7,
        script="Base.CarNormal",
        part=seed["part"],
        pressure=28 if inflate else 2,
        capacity=30,
        partCondition=100,
        tireId=19,
        tireType="Base.ModernTire1",
        wheelIndex=0,
        engine=False,
        items=items,
        bagId=9,
        bagWorn=True,
        primary=seed["oldPrimaryId"],
        secondary=seed["oldSecondaryId"],
    )
    seed["baseline"] = before
    after = deepcopy(before)
    after["pressure"] = 30 if inflate else 0
    after["items"][-1]["pages"] = 100
    tail = deepcopy(after)
    tail["items"][-1]["pages"] = 99
    authority = dict(after, authority=True)
    body = dict(
        type="ISInflateTire" if inflate else "ISDeflateTire",
        duration=200 if inflate else 100,
        owner=1,
        itemId=1 if inflate else False,
        vehicleId=7,
        part=seed["part"],
        psiStart=28 if inflate else 2,
        psiTarget=30 if inflate else 0,
        pumpSource="root" if inflate else "bag",
        primary=1 if inflate else False,
        secondary=seed["oldSecondaryId"],
    )
    actions = (
        [
            dict(
                type="ISInventoryTransferAction",
                itemId=1,
                source="bag",
                destination="root",
                primary=False,
            ),
            dict(
                type="ISEquipWeaponAction",
                itemId=1,
                source=False,
                destination=False,
                primary=True,
            ),
            dict(
                type="ISInventoryTransferAction",
                itemId=1,
                source="root",
                destination="bag",
                primary=False,
            ),
        ]
        if inflate
        else []
    )
    actions.append(
        dict(
            type=body["type"],
            itemId=body["itemId"],
            owner=body["owner"],
            duration=body["duration"],
        )
    )
    observed = dict(
        case=case,
        producer="onInflateTire" if inflate else "onDeflateTire",
        clientPlacement=proof("local"),
        after=after,
        authority=authority,
        body=body,
        tailStart=dict(snapshot=tail, nativeBodies=1),
        editor=True,
        noP4=True,
        bodyProgress=True,
        tailProgress=True,
        independentTail=True,
        bodyOwner=1,
        tailOwner=2,
        actions=actions,
        boundaries=[dict(phase="complete", succeeded=True)],
    )
    observed["menu"] = dict(
        callback=observed["producer"], enabled=True, part=seed["part"], playerNum=0
    )
    return seed, authority, observed


def adjacent_evidence(kind="sp", editor=True):
    seed, authority, observed = evidence(kind=kind)
    case = "inflate-adjacent"
    seed.update(case=case, adjacentPart="TireFrontRight")
    before = seed["baseline"]
    before.update(case=case, adjacent=dict(
        part=seed["adjacentPart"], pressure=24, capacity=30, partCondition=100,
        tireId=20, tireType="Base.ModernTire1", wheelIndex=1,
    ))
    after, tail = observed["after"], observed["tailStart"]["snapshot"]
    final_tire = dict(before["adjacent"], pressure=30)
    for snapshot in (authority, after, tail):
        snapshot.update(case=case, adjacent=final_tire.copy())
    observed.update(case=case, editor=editor, boundaries=[
        dict(slot=slot, phase="complete", succeeded=True, itemId=1)
        for slot in (1, 2)
    ])
    observed["tailStart"]["nativeBodies"] = 2
    submitted = deepcopy(before)
    submitted.update(primary=1, pressure=29)
    submitted["items"][0]["container"] = "root"
    approach = deepcopy(submitted)
    approach["pressure"] = 30
    returning = deepcopy(approach)
    returning["adjacent"]["pressure"] = 30
    body = dict(observed["body"], part=seed["adjacentPart"], tireId=20, delta=.25,
                owner=3, duration=600, psiStart=24, psiTarget=30, pressure=25)
    pump_return = observed["actions"].pop(2)
    observed["actions"].extend([
        dict(type="ISInflateTire", itemId=1, owner=3, duration=600),
        pump_return,
    ])
    observed["followup"] = dict(
        editor=editor, menu=dict(observed["menu"], part=seed["adjacentPart"]), submitted=submitted,
        firstDelta=.3, approaches=[dict(vehicleId=7, area=seed["adjacentPart"],
                                       firstDrained=True, snapshot=approach)],
        body=body, returnStarts=[dict(afterBody=True, snapshot=returning)],
    )
    observed["followup"]["moveGuard"] = dict(
        case=case, reason="edit_unknown", vehicleId=7, firstPart=seed["part"], firstTireId=19,
        secondPart=seed["adjacentPart"], secondTireId=20, pumpId=1, bookId=4, firstOwner=1,
        secondOwner=3, tailOwner=2, firstDelta=.3, currentIndex=1, approachIndex=2, pendingIndex=3,
        tailIndex=4, queueSize=4, queueAndStateUnchanged=True, snapshot=deepcopy(submitted),
    ) if editor else False
    if kind == "mp":
        returning["adjacent"]["pressure"] = 28
        tail["adjacent"]["pressure"] = 29
    return seed, authority, observed


def stopped_evidence(force=False, kind="sp"):
    seed, authority, observed = evidence(True, kind)
    case = "inflate-stop-force-on" if force else "inflate-stop-force-off"
    seed.update(case=case, interrupted=True, forceReequip=False)
    for snapshot in (seed["baseline"], authority, observed["after"], observed["tailStart"]["snapshot"]):
        snapshot["case"] = case
    seed["baseline"]["pressure"] = 24
    observed["body"].update(psiStart=24, duration=600)
    observed["actions"][-1]["duration"] = 600
    observed.update(case=case, forceReequip=False, canceled=True, nativeDrained=True,
                    nativeStopCleanup=True, nativeStop=True, bodyCommitted=False,
                    tailAfterNativeStop=True, cancelEntrypoint="ISBaseTimedAction.forceStop",
                    cancelStopSource="Vehicles/TimedActions/ISInflateTire.lua", cancelDelta=.6,
                    cancelNativeRef="native-pump-body", cancelReceipts=[],
                    boundaries=[dict(phase="stop", succeeded=True)])
    observed["actions"].pop(2)
    observed["body"]["pressure"] = 27.1
    stopped = deepcopy(seed["baseline"])
    stopped.update(pressure=27.1, primary=seed["pumpId"])
    stopped["items"][0]["container"] = "root"
    observed["cancelBefore"] = stopped
    for snapshot in (authority, observed["after"], observed["tailStart"]["snapshot"]):
        snapshot.update(pressure=27 if kind == "mp" else 27.1,
                        primary=seed["pumpId"])
        snapshot["items"][0]["container"] = "root"
    observed["stopped"] = deepcopy(observed["tailStart"]["snapshot"])
    if kind == "mp":
        begun = dict(protocol=1, player=0, transaction=1, kind="ISInflateTire",
                     token="00000000-0000-0000-0000-000000000001", state="started")
        observed["serverStop"] = dict(case=case, player=0, vehicleId=7, part=seed["part"], pumpId=1, psiStart=24, psiTarget=30, progress=.6, expected=27, pressure=27, source="Vehicles/TimedActions/ISInflateTire.lua")
        observed["cancelStarted"] = begun
        observed["cancelReceipts"] = [dict(begun, state="canceled")]
    return seed, authority, observed


class TireEvidence(unittest.TestCase):
    def test_real_effect_and_control_in_sp_and_host(self):
        for kind in ("sp", "mp"):
            for inflate in (True, False):
                self.assertEqual(check_case(*evidence(inflate, kind), kind), [])

    def reject(self, mutate, inflate=True):
        rows = evidence(inflate)
        mutate(*rows)
        self.assertTrue(check_case(*rows, "sp"))

    def test_wrong_pressure_rejected(self):
        self.reject(lambda s, a, e: e["after"].update(pressure=29))

    def test_deflation_final_packet_can_follow_the_independent_host_tail(self):
        rows = evidence(False, "mp")
        rows[2]["body"]["pressure"] = 0.99
        rows[2]["tailStart"]["snapshot"]["pressure"] = 0.99
        self.assertEqual(check_case(*rows, "mp"), [])
        rows[2]["after"]["pressure"] = 0.99
        self.assertTrue(check_case(*rows, "mp"))
        rows[2]["after"]["pressure"] = 0
        rows[2]["tailStart"]["snapshot"]["pressure"] = 1.5
        self.assertTrue(check_case(*rows, "mp"))
        rows = evidence(False, "sp")
        rows[2]["tailStart"]["snapshot"]["pressure"] = 0.99
        self.assertTrue(check_case(*rows, "sp"))

    def test_missing_or_duplicate_return_is_rejected(self):
        self.reject(lambda s, a, e: e["actions"].pop(2))
        self.reject(lambda s, a, e: e["actions"].append(e["actions"][2]))

    def test_adjacent_tire_uses_held_pump_until_both_inflates_finish(self):
        for kind in ("sp", "mp"):
            for editor in (True, False):
                self.assertEqual(
                    check_case(*adjacent_evidence(kind, editor), kind, expected_editor=editor),
                    [],
                )
        self.assertTrue(check_case(*adjacent_evidence(editor=False), "sp"))

    def test_adjacent_tire_rejects_early_pump_return(self):
        rows = adjacent_evidence()
        rows[2]["followup"]["returnStarts"][0]["afterBody"] = False
        self.assertIn("Exact pump return must start once after the adjacent inflate drains",
                      check_case(*rows, "sp"))

    def test_adjacent_approach_rejects_a_pump_put_back_in_the_bag(self):
        rows = adjacent_evidence()
        approach = rows[2]["followup"]["approaches"][0]["snapshot"]
        approach["items"][0]["container"] = "bag"
        self.assertIn("Exact pump was not held from the second menu through the adjacent approach",
                      check_case(*rows, "sp"))

    def test_move_guard_binds_the_running_tire_pending_tire_and_reader(self):
        mutations = dict(vehicleId=8, firstPart="TireRearLeft", firstTireId=20, secondTireId=19, pumpId=2,
                         bookId=3, firstOwner=3, tailOwner=3, firstDelta=0, tailIndex=3, approachIndex=3,
                         queueSize=3, queueAndStateUnchanged=False, reason="move_active")
        for field, value in mutations.items():
            with self.subTest(field=field):
                rows = adjacent_evidence()
                rows[2]["followup"]["moveGuard"][field] = value
                self.assertTrue(check_case(*rows, "sp"))
        rows = adjacent_evidence()
        rows[2]["followup"]["moveGuard"]["snapshot"]["pressure"] = 30
        self.assertTrue(check_case(*rows, "sp"))
        rows = adjacent_evidence(editor=False)
        rows[2]["followup"]["moveGuard"] = adjacent_evidence()[2]["followup"]["moveGuard"]
        self.assertIn("Queue-disabled control attempted a protected edit", check_case(*rows, "sp", expected_editor=False))

    def test_exact_pump_must_return_before_tail(self):
        self.reject(
            lambda s, a, e: e["tailStart"]["snapshot"]["items"][0].update(
                container="root"
            )
        )

    def test_grip_must_restore_before_tail(self):
        self.reject(lambda s, a, e: e["tailStart"]["snapshot"].update(primary=1))

    def test_foreign_authority_and_tire_rejected(self):
        self.reject(lambda s, a, e: a.update(tireId=20))

    def test_independent_tail_owner_required(self):
        self.reject(lambda s, a, e: e.update(tailOwner=e["bodyOwner"]))

    def test_native_pump_progress_cannot_be_faked_by_only_final_snapshot(self):
        self.reject(lambda s, a, e: e.update(bodyProgress=False))

    def test_real_enabled_menu_required(self):
        self.reject(lambda s, a, e: e["menu"].update(enabled=False))

    def test_bare_deflation_cannot_borrow_pump(self):
        self.reject(
            lambda s, a, e: e["actions"].append(
                dict(
                    type="ISInventoryTransferAction",
                    itemId=1,
                    source="bag",
                    destination="root",
                )
            ),
            False,
        )

    def test_bare_deflation_requires_empty_hands(self):
        self.reject(lambda s, a, e: e["body"].update(primary=1), False)

    def test_host_can_clear_secondary_during_native_pump_equip(self):
        rows = evidence(True, "mp")
        rows[2]["body"]["secondary"] = False
        self.assertEqual(check_case(*rows, "mp"), [])
        rows[2]["tailStart"]["snapshot"]["secondary"] = False
        self.assertTrue(check_case(*rows, "mp"))

    def test_duration_must_be_native(self):
        self.reject(lambda s, a, e: e["actions"][-1].update(duration=2))
        self.reject(lambda s, a, e: e["body"].update(duration=1))
        rows = evidence()
        rows[2]["body"]["duration"] = 200.00009536743164
        self.assertEqual(check_case(*rows, "sp"), [])

    def test_one_real_page_must_finish(self):
        self.reject(lambda s, a, e: e["after"]["items"][-1].update(pages=99))

    def test_native_interrupted_inflate_force_off_on_in_sp_and_host(self):
        for kind in ("sp", "mp"):
            for force in (False, True):
                self.assertEqual(check_case(*stopped_evidence(force, kind), kind), [])

    def reject_stop(self, mutate, force=False, kind="sp"):
        rows = stopped_evidence(force, kind)
        mutate(*rows)
        self.assertTrue(check_case(*rows, kind))

    def test_stop_requires_partial_native_progress_and_actual_stop(self):
        self.reject_stop(lambda s, a, e: e.update(cancelDelta=0))
        self.reject_stop(lambda s, a, e: e["cancelBefore"].update(pressure=24))
        self.reject_stop(lambda s, a, e: e.update(nativeDrained=False))
        self.reject_stop(lambda s, a, e: e.update(bodyCommitted=True))
        self.reject_stop(lambda s, a, e: e.update(nativeStopCleanup=False))
        self.reject_stop(lambda s, a, e: e.update(nativeStop=False))
        for phase in ("complete", "perform"):
            self.reject_stop(lambda s, a, e: e.update(boundaries=[dict(phase=phase, succeeded=True)]))
        self.reject_stop(lambda s, a, e: e.update(boundaries=[dict(phase="stop", succeeded=False)]))
        self.reject_stop(lambda s, a, e: e.update(tailAfterNativeStop=False))

    def test_engine_can_drain_the_stopped_action_without_a_lua_boundary(self):
        for kind in ("sp", "mp"):
            rows = stopped_evidence(kind=kind)
            rows[2]["boundaries"] = []
            self.assertEqual(check_case(*rows, kind), [])

    def test_stopped_native_body_and_pump_must_never_replay(self):
        self.reject_stop(lambda s, a, e: e["actions"].append(e["actions"][-1]))
        self.reject_stop(lambda s, a, e: e["after"].update(pressure=30))
        self.reject_stop(lambda s, a, e: e["tailStart"]["snapshot"]["items"][0].update(container="bag"))
        self.reject_stop(lambda s, a, e: e["body"].update(itemId=99))
        self.reject_stop(lambda s, a, e: e["body"].update(part="TireRearLeft"))

    def test_all_cancellations_keep_prepared_hands(self):
        self.reject_stop(lambda s, a, e: e["after"].update(primary=s["oldPrimaryId"]))
        self.reject_stop(lambda s, a, e: e["after"].update(primary=s["oldPrimaryId"]), force=True)
        self.reject_stop(lambda s, a, e: e.update(forceReequip=True), force=True)

    def test_host_stop_requires_matching_cancellation_actor_transaction_and_token(self):
        for key, value in (("player", 9), ("transaction", 2), ("token", "foreign"), ("state", "completed")):
            self.reject_stop(lambda s, a, e, k=key, v=value: e["cancelReceipts"][0].update({k: v}), kind="mp")
        self.reject_stop(lambda s, a, e: e.update(cancelReceipts=[]), kind="mp")

    def test_host_uses_authoritative_server_stop_rounding_not_client_estimate(self):
        rows = stopped_evidence(kind="mp")
        self.assertNotEqual(rows[1]["pressure"], rows[2]["cancelBefore"]["pressure"])
        self.assertEqual(check_case(*rows, "mp"), [])
        self.reject_stop(lambda s, a, e: e["after"].update(pressure=29.1), kind="mp")
        self.reject_stop(lambda s, a, e: e["after"].update(pressure=24), kind="mp")
        self.reject_stop(lambda s, a, e: e["after"].update(pressure=27), kind="sp")

    def test_authoritative_server_stop_cannot_be_reset_or_wrong_integer(self):
        for pressure in (24, 28):
            rows = stopped_evidence(kind="mp")
            seed, authority, observed = rows
            for snapshot in (authority, observed["after"], observed["stopped"], observed["tailStart"]["snapshot"]):
                snapshot["pressure"] = pressure
            self.assertTrue(check_case(*rows, "mp"))
        self.reject_stop(lambda s, a, e: e["serverStop"].update(pumpId=99), kind="mp")
        self.reject_stop(lambda s, a, e: e["serverStop"].update(expected=28), kind="mp")
        rows = stopped_evidence(kind="mp")
        foreign = dict(rows[2]["serverStop"], progress=.7)
        self.assertTrue(check_case(*rows, "mp", foreign))

    def test_selection_rejects_pack_and_non_menu_host(self):
        selection = dict(
            suite=adapter.SUITE,
            cases=adapter.CASES,
            kind="mp",
            mode="toolkit",
            clients=1,
            languages=["EN"],
            mods=adapter.MODS,
            options=dict(mp_host=True),
        )
        adapter.validate(selection)
        selection["options"] = {}
        with self.assertRaises(ValueError):
            adapter.validate(selection)
        selection["options"] = dict(mp_host=True)
        selection["mods"] = [*adapter.MODS, "P4TidyUpMeister"]
        with self.assertRaises(ValueError):
            adapter.validate(selection)


class TireScenarios(unittest.TestCase):
    def selection(self, kind, mode):
        return dict(suite=adapter.SUITE, cases=[adapter.ADJACENT], kind=kind, mode=mode, clients=1,
                    languages=["EN"], mods=adapter.MODS, options={"mp_host": True} if kind == "mp" else {})

    def verify_log(self, root, selection, rows, guard_rows):
        seed, authority, result = rows

        def lines(event, records):
            return "".join(adapter.PREFIX + event + " " + json.dumps(row) + "\n" for row in records)

        server = lines("PREPARED", [seed]) + lines("AUTHORITY", [authority])
        client = (lines("FOLLOWUP_MOVE_GUARD", guard_rows) + lines("EVIDENCE", [result])
                  + lines("COMPLETE", [dict(cases=selection["cases"])]))
        if selection["kind"] == "sp":
            client += server
        else:
            (root / "server-launch.log").write_text(server)
        (root / "client1-launch.log").write_text(client)
        return verify(root, selection, {})

    def test_outcome_requires_real_guard_receipt_only_with_queue_enabled(self):
        for kind in ("sp", "mp"):
            for mode in ("toolkit", "native"):
                with self.subTest(kind=kind, mode=mode), TemporaryDirectory() as temp:
                    root, editor = Path(temp), mode == "toolkit"
                    selection = self.selection(kind, mode)
                    rows = adjacent_evidence(kind, editor)
                    guard = adjacent_evidence(kind)[2]["followup"]["moveGuard"]
                    actual = self.verify_log(root, selection, rows, [guard] if editor else [])
                    self.assertEqual(actual["issues"], [])
                    self.assertEqual(actual["outcomes"][0]["outcome"], dict(sharedPumpVerified=True,
                        pumpReturnVerified=True, protectedMoveVerified=editor, serverAuthorityVerified=kind == "mp"))
                    bad = ([], [guard, guard], [dict(guard, vehicleId=8)]) if editor else ([guard],)
                    for forged in bad:
                        result = self.verify_log(root, selection, rows, forged)
                        self.assertTrue(result["issues"])
                        self.assertEqual(result["outcomes"][0]["outcome"], {})

    def test_matrix_requires_outcomes_and_resolves_matching_controls(self):
        catalog = {"suites": adapter.definitions()}
        suite = catalog["suites"][adapter.SUITE]
        action = "adjacent-tire-inflate"
        request = "repeat-same,return-items,move-dependent"
        for kind in ("sp", "mp"):
            for mode in ("toolkit", "native"):
                selection = self.selection(kind, mode)
                adapter.validate(selection)
                self.assertIn("|" + str(mode == "toolkit").lower(), adapter.mode_mod_options(selection))
                self.assertEqual(scenarios.select(suite, request, action, kind, mode),
                                 ([adapter.ADJACENT], sorted(adapter.MODS)))
        self.assertEqual(scenarios.select(suite, "server-authority", action, "mp", "native")[0], [adapter.ADJACENT])
        with self.assertRaisesRegex(ValueError, "requires MP"):
            scenarios.select(suite, "server-authority", action, "sp", "toolkit")
        with self.assertRaisesRegex(ValueError, "not implemented"):
            scenarios.select(suite, "return-unavailable", action, "sp", "toolkit")
        with self.assertRaises(ValueError):
            adapter.validate(dict(self.selection("sp", "native"), cases=["inflate-bag"]))
        with self.assertRaises(ValueError):
            adapter.validate(dict(self.selection("sp", "native"), options={"queue_editor_enabled": True}))

        def status(name, mode, reports):
            matrix = report.matrix(catalog, reports)["scenarios"]
            return next(row["status"] for row in matrix if row["action"] == action and row["scenario"] == name
                        and row["mode"] == mode and row["kind"] == "sp")

        with TemporaryDirectory() as temp:
            root = Path(temp)
            selection = self.selection("sp", "toolkit")
            rows = adjacent_evidence()
            guard = rows[2]["followup"]["moveGuard"]
            verified = self.verify_log(root, selection, rows, [guard])
            coverage = [dict(verified["outcomes"][0], suite=adapter.SUITE, kind="sp", mode="toolkit")]
            record = dict(run=temp, selection=selection, status="passed", functional={"status": "passed"},
                          provenance={"verified": True}, coverage=coverage, execution=dict(status="completed",
                          processes={"client1": {"pid": 1, "exit_code": 0}}))
            self.assertEqual(status("move-dependent", "toolkit", []), "not-run")
            self.assertEqual(status("move-dependent", "toolkit", [record]), "passed")
            self.assertEqual(status("return-items", "toolkit", [record]), "passed")
            self.assertEqual(status("move-dependent", "native", [record]), "not-applicable")
            del coverage[0]["outcome"]["protectedMoveVerified"]
            self.assertEqual(status("move-dependent", "toolkit", [record]), "missing-evidence")


if __name__ == "__main__":
    unittest.main()
