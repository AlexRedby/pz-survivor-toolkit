"""Exact native-result receipt rejection checks; these do not prove gameplay."""
import copy
from pathlib import Path
import re
import unittest
from tools.queue_checks.adapters import vro_engine_rebuild as A


def fixture(case):
    base = case.removesuffix('-editor-off')
    cancel = base == 'borrowed-heater-cancel-force'
    craft = base == 'detached-salvage-kept-tools'
    generic = base == 'borrowed-generic-repair'
    salvage = base == 'borrowed-whole-salvage'
    types = ['Base.NormalCarSeat1'] if craft else [] if salvage else ['Base.SheetMetal'] * 2 if generic else ['Base.SmallSheetMetal'] * 3
    seed = dict(case=case, vehicleId=55, bagId=1, toolId=2, primaryId=3, secondaryId=4, maskId=False if craft else 5,
                toolType='Base.Scissors' if craft else 'Base.BlowTorch', partIds=list(range(10, 10 + len(types))),
                partTypes=types, duration=3000 if craft else 1920 if salvage else 280 if generic else 150)
    before = dict(case=case, vehicleId=55, bagId=1, bagWorn=True, toolId=2, toolType=seed['toolType'], toolSource='bag',
                  toolUses=0 if craft else 100, toolCondition=100, maskId=seed['maskId'], maskType=False if craft else 'Base.WeldingMask',
                  maskSource=False if craft else 'bag', maskWorn=False, maskCondition=False if craft else 80,
                  primary=3, secondary=4, originalPrimaryPresent=True, removed=False, condition=40, installedId=90 if generic else False, hbr=0 if generic else False,
                  ground=[], outputs=[], parts=[dict(id=i, present=True, type=t) for i,t in zip(seed['partIds'], types)],
                  xp=dict(Mechanics=100, MetalWelding=100, Tailoring=100))
    after = copy.deepcopy(before)
    after.update(primary=seed['toolId'] if cancel else seed['primaryId'] if craft else False, toolSource='root' if cancel else 'bag', toolUses=before['toolUses'] - (0 if cancel or craft else 3 if generic else 10),
                 maskSource=False if craft else 'root' if cancel else 'bag', maskWorn=cancel, removed=salvage,
                 condition=40 if cancel else 76 if generic else 74, hbr=1 if generic else False,
                 parts=copy.deepcopy(before['parts']) if cancel else [dict(id=i,present=False,type=False) for i in seed['partIds']])
    if salvage: after['ground'] = [dict(id=110, fullType='Base.ScrapMetal')]
    if craft: after['outputs'] = [dict(id=111, fullType='Base.RippedSheets')]
    if not cancel:
        for name in ['Tailoring'] if craft else ['MetalWelding'] if salvage else ['Mechanics','MetalWelding']:
            after['xp'][name] += 5
    seed['baseline'] = before
    evidence = dict(case=case, after=after, authority=after, editor=not case.endswith('-editor-off'), forceReequip=False,
                    cancelled=cancel, bodyPerformed=not cancel, bodyStopped=cancel, nativeStopCleanup=cancel, constructorDuration=seed['duration'], nativeDuration=seed['duration'],
                    noP4=True, menuCallback=True, bodyProgress=True, borrowedAtStart=True,
                    nativePutBack=craft, nativeReturnStarted=craft, recipe='Base.SalvageVehicleSeats' if craft else False)
    return seed, after, evidence


class BorrowedEffectsTests(unittest.TestCase):
    def test_shared_stop_source_pins_and_direct_dependents_are_current(self):
        # A reviewed shared stop change must not silently disable the native
        # equip/wear bridge and paid VRO cleanup on the next live launch.
        from tools.queue_checks.adapters.magazine_unload import _source_adler
        root = Path(__file__).resolve().parents[1]
        code = root / 'PZSurvivorToolkit/42/media/lua/client/PZSurvivorToolkit'
        # Both consumers delegate the controller byte and hook checks to Lifecycle.
        for consumer in ('ActionQueueEquip.lua', 'ActionQueueClothing.lua'):
            source = (code / consumer).read_text()
            self.assertIn('lifecycle.isReviewedControllerHook', source, consumer)
            self.assertRegex(source, r'not\s+reviewed\(name,\s*replacement\)', consumer)
        for target, owner in {
            'ActionQueue.lua': 'ActionQueueLifecycle.lua',
            'ActionQueueLifecycle.lua': 'ActionQueueClothing.lua',
            'ActionQueueEquip.lua': 'ActionQueuePolicy.lua',
            'ActionQueueClothing.lua': 'ActionQueuePolicy.lua',
        }.items():
            actual = _source_adler((code / target).read_bytes())
            pins = re.findall(re.escape(target) + r"['\"],\s*(\d+),", (code / owner).read_text())
            self.assertTrue(pins, (owner, target))
            self.assertEqual({actual}, set(map(int, pins)), (owner, target))

    def test_registered_result_contract_and_exact_loan_endpoints(self):
        for base in A.EXTENDED:
            for suffix in ('', '-editor-off'):
                case = base + suffix
                self.assertIn(case, A.CASES)
                A.check(*fixture(case))
                for field, value in [('toolId',99), ('toolSource','other'), ('primary',999), ('bagWorn',False), ('toolUses',-1)]:
                    seed, after, evidence = fixture(case)
                    after[field] = value
                    with self.subTest(case=case, field=field), self.assertRaises(ValueError):
                        A.check(seed, after, evidence)

    def test_cancellation_cannot_claim_payment_or_return_to_bag(self):
        for field, value in [('condition',74), ('toolSource','bag'), ('maskWorn',False), ('hbr',1)]:
            seed, after, evidence = fixture('borrowed-heater-cancel-force')
            after[field] = value
            with self.assertRaises(ValueError): A.check(seed,after,evidence)
        seed, after, evidence = fixture('borrowed-heater-cancel-force')
        evidence['bodyPerformed'] = True
        with self.assertRaises(ValueError): A.check(seed,after,evidence)

    def test_detached_native_putback_and_salvage_effect_are_required(self):
        seed, after, evidence = fixture('detached-salvage-kept-tools')
        after['outputs'] = []
        A.check(seed,after,evidence)
        evidence['nativePutBack'] = False
        with self.assertRaises(ValueError): A.check(seed,after,evidence)
        seed, after, evidence = fixture('borrowed-whole-salvage')
        after['ground'] = []
        with self.assertRaises(ValueError): A.check(seed,after,evidence)
        seed, after, evidence = fixture('borrowed-generic-repair')
        after['parts'][0]['present'] = True
        with self.assertRaises(ValueError): A.check(seed,after,evidence)
