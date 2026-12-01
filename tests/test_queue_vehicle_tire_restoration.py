from copy import deepcopy
from pathlib import Path
import sys
import unittest

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "tools"))
from queue_checks.adapters import vehicle_tire_restoration as adapter
from queue_checks.adapters.vehicle_tire_restoration_verifier import check_case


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


if __name__ == "__main__":
    unittest.main()
