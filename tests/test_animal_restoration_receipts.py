"""Host visual wool may lag; authoritative payment and exact identities may not."""
import copy
import json
from pathlib import Path
import sys
import tempfile
import unittest

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / 'tools'))
from queue_checks.adapters import animal_restoration_verifier as animal
from queue_checks.adapters import mod_tool_restoration as adapter
from queue_checks.adapters import mod_tool_restoration_verifier as common


def fixture(case='animal-shear'):
    interrupted = case != 'animal-shear'
    ids = dict(case=case, host=True, bagId=1, tailId=2, primaryId=3, secondaryId=4, toolId=5)
    before = dict(case=case, present=True, wool=5 if interrupted else 2, parts=False,
                  primary=3, secondary=4, worn=True, tool=5, type='Base.SheepShears',
                  condition=10, food=False, amount=False, source='bag', tailAmount=1, products=[])
    ids['baseline'] = before
    result = copy.deepcopy(before)
    count = 0 if case == 'animal-shear-stop' else 1 if interrupted else 2
    result.update(authority=True, wool=before['wool']-count,
                  products=[dict(id=10+i, type='Base.WoolRaw', root=False) for i in range(count)])
    if interrupted:
        result.update(primary=5, source='root')
    if animal.expects_tail(ids):
        result['tailAmount'] = 0
    after = {key: value for key, value in result.items() if key != 'authority'}
    after['wool'] = before['wool'] if interrupted else 1
    before_tail = copy.deepcopy(after)
    before_tail['tailAmount'] = 1
    transfers = [dict(itemId=5, source='bag', destination='root', progress=True)]
    if not interrupted:
        transfers.append(dict(itemId=5, source='root', destination='bag', progress=False))
    evidence = dict(case=case, producer='onShearAnimal', bodyType='ISShearAnimal', bodyDuration=200,
                    before=before, after=after, beforeTail=before_tail, authority=result,
                    editor=True, bodyProgress=True, tailProgress=animal.expects_tail(ids),
                    movement=dict(before=False, queued=True, afterPreview=True, active=True,
                                  settled=case != 'animal-shear-stop'),
                    usedTarget=True, usedTool=5, stoppedByPlayer=case == 'animal-shear-stop',
                    shearTerminal='canceled' if case == 'animal-shear-stop' else 'completed',
                    shearOutcome=False if case == 'animal-shear-stop' else 'unfinished' if interrupted else 'completed',
                    diagnostics=dict(transfers=transfers))
    evidence['wireTerminal'] = evidence['shearTerminal']
    evidence['wireOutcome'] = evidence['shearOutcome']
    return ids, result, evidence



def supply_fixture(case, *, host, editor):
    grain_first = case != adapter.CARRIED_MILK
    grain, bottle, carrier, target = 7, 9, 31, 27
    first_tool, second_tool = (grain, bottle) if grain_first else (bottle, grain)
    uses = {adapter.CARRIED_GRAIN: 1, adapter.CARRIED_MILK: 10,
            adapter.CARRIED_REMAINDER: 7, adapter.CARRIED_MILK_LEFT: 7}[case]
    milk = {adapter.CARRIED_GRAIN: 1, adapter.CARRIED_MILK_LEFT: .17}.get(case, .01)
    before = dict(case=case, carrier=False, animal=False, grain=grain, bottle=bottle,
                  uses=uses, milk=milk,
                  pure=True, empty=0, outputs=0, hunger=False, thirst=False)
    ids = dict(case=case, host=host, grainId=grain, bottleId=bottle, toolId=first_tool, nextId=second_tool,
               targetId=target, initialHunger=.56, initialThirst=.56, baseline=before)
    picked = dict(before, carrier=carrier, animal=target, hunger=.56, thirst=.56)
    if case == adapter.CARRIED_GRAIN:
        first = dict(picked, grain=False, uses=0, outputs=1, empty=41, hunger=.36)
        final = dict(first, hunger=0, thirst=0, milk=.864)
    elif case == adapter.CARRIED_MILK:
        first = dict(picked, milk=0, pure=False, hunger=.36, thirst=.36)
        final = dict(first, hunger=0, uses=6)
    else:
        first = dict(picked, uses=1, hunger=0)
        if case == adapter.CARRIED_MILK_LEFT:
            final = dict(first, milk=.07, thirst=0)
        else:
            final = dict(first, milk=0, pure=False, thirst=.36)
    after = dict(final, first=first)
    authority = dict(final, first=copy.deepcopy(first), authority=True)
    walk, feed = 'ISWalkToTimedAction', 'ISFeedAnimalFromHand'
    row = dict(case=case, before=before, picked=picked, after=after, second=copy.deepcopy(first), authority=authority,
               producer='onFeedAnimalFood', bodyType=feed, bodyDuration=150,
               menu='ISInventoryPaneContextMenu.createMenu+ISContextMenu.onMouseUp',
               pickupStarted=True, bodyProgress=True, betweenProgress=True, tailProgress=True, tailQueued=True,
               usedAnimal=target, usedTool=first_tool, usedSecond=second_tool, editor=editor,
               denial='edit_unknown' if editor else None, nextDenial='edit_unknown' if editor else None,
               diagnostics=dict(transfers=[], blocked=[]), actions=[dict(type=t) for t in (walk, feed, walk, feed, walk)],
               finished=[1, 2], terminals=['completed', 'completed'] if host else None)
    if case == adapter.CARRIED_MILK_LEFT and host:
        row['milkCompletion'] = dict(online=11, hunger=0, thirst=0,
                                     server=dict(online=11, carrier=carrier, animal=target, tool=bottle,
                                                 kind='Base.FeedingBottle', hunger=0, thirst=0, milk=final['milk']))
    return ids, row


class AnimalRestorationReceipts(unittest.TestCase):
    def test_carried_bag_keeps_the_selected_food_and_both_hands(self):
        for case in (animal.BAG_FEED, animal.BAG_REPEAT, animal.BAG_LOST):
            repeat = case == animal.BAG_REPEAT
            before = dict(case=case, carrier=False, animal=False, fed=False, tool=7, food=-.08,
                          bag=23, contents=1, inBag=True, worn=False)
            ids = dict(case=case, baseline=before, toolId=7, targetId=27, bagId=23, host=True)
            picked = dict(before, carrier=31, animal=27, worn=True)
            after = dict(picked, fed=True, food=False, tool=False, contents=0, inBag=False)
            evidence = dict(producer='onFeedAnimalFood', bodyType='PZSurvivorToolkitFeedFromBag', bodyDuration=150,
                            menu='ISInventoryPaneContextMenu.createMenu+ISContextMenu.onMouseUp',
                            before=before, picked=picked, bodyProgress=True, tailProgress=True,
                            usedAnimal=27, usedTool=7, editor=True, diagnostics=dict(transfers=[]),
                            denial='edit_unknown', finished=[1], terminals=['completed'])
            if case == animal.BAG_LOST:
                before.update(inRoot=False, hunger=False, husbandry=0)
                picked.update(inRoot=False, hunger=1, husbandry=0)
                evidence.update(movedAt=.1)
                after = dict(picked, inRoot=True, contents=0, inBag=False)
            if repeat:
                ids['initialHunger'] = .54
                before.update(husbandry=0)
                picked.update(husbandry=0)
                first = dict(picked, fed=True, food=-.02, husbandry=1)
                after = dict(first, first=first)
                evidence.update(second=first, nextDenial='edit_unknown', finished=[1, 2],
                                terminals=['completed', 'completed'])
            evidence['after'] = after
            self.assertEqual([], animal.seed_errors(ids))
            self.assertTrue(animal.seed_errors(dict(ids, baseline=dict(before, inBag=False))))
            self.assertEqual([], animal.evidence_errors(evidence, ids, {}))
            for change in (dict(bodyType='ISFeedAnimalFromHand'), dict(menu='onFeedAnimalFood'),
                           dict(picked=dict(picked, bag=25)),
                           dict(picked=dict(picked, worn=False)), dict(tailProgress=False),
                           dict(diagnostics=dict(transfers=[dict(itemId=7)])), dict(terminals=[])):
                self.assertTrue(animal.evidence_errors(dict(evidence, **change), ids, {}), change)
            for authority in (False, True):
                result = dict(after, authority=authority)
                self.assertEqual([], animal.result_errors(ids, result, authority=authority))
                for change in (dict(bag=27), dict(contents=not repeat), dict(contents=2),
                               dict(inBag=not repeat), dict(worn=False), dict(tool=10)):
                    self.assertTrue(animal.result_errors(ids, dict(result, **change), authority=authority), change)
                if case == animal.BAG_LOST:
                    for change in (dict(inRoot=False), dict(hunger=.28), dict(husbandry=1), dict(food=False, tool=False)):
                        self.assertTrue(animal.result_errors(ids, dict(result, **change), authority=authority), change)
                    for delta in (0, 1, True):
                        self.assertTrue(animal.evidence_errors(dict(evidence, movedAt=delta), ids, {}))
                if repeat:
                    for change in (dict(husbandry=2), dict(husbandry=0), dict(food=-.0199), dict(fed=False)):
                        self.assertTrue(animal.result_errors(ids, dict(result, **change), authority=authority), change)
                    self.assertFalse(animal.result_errors(ids, dict(result, food=-.0199, husbandry=2), authority=authority))
                    bad = dict(result, first=dict(first, inBag=False))
                    self.assertTrue(animal.result_errors(ids, bad, authority=authority))

    def test_adjacent_bag_feeds_require_one_payment_and_skip_before_native_meal_start(self):
        case = animal.BAG_ADJACENT
        walk, feed = 'ISWalkToTimedAction', 'PZSurvivorToolkitFeedFromBag'
        before = dict(case=case, carrier=False, animal=False, fed=False, tool=7, food=-.08,
                      bag=23, contents=1, inBag=True, worn=False, husbandry=0)
        picked = dict(before, carrier=31, animal=27, worn=True)
        first = dict(picked, fed=True, food=-.02, husbandry=1)
        after = dict(first, first=first)
        first_start = dict(luaTime=150, nativeTime=150, startedMeal=True, sound=True)
        skip = dict(luaTime=1, nativeTime=1, startedMeal=False, sound=False)
        for host in (False, True):
            with self.subTest(host=host):
                ids = dict(case=case, baseline=before, toolId=7, targetId=27, bagId=23, host=host, initialHunger=.54)
                phases = ('perform',) if host else ('perform', 'complete')
                observed = [f'{action}-{phase}' for action in ('first', 'second') for phase in phases] + ['tail-perform']
                authority = dict(after, authority=True)
                row = dict(case=case, before=before, picked=picked, after=after, authority=authority,
                           producer='onFeedAnimalFood', bodyType=feed, bodyDuration=150,
                           menu='ISInventoryPaneContextMenu.createMenu+ISContextMenu.onMouseUp',
                           bodyProgress=True, tailProgress=True, tailArrived=True, usedAnimal=27, usedTool=7,
                           editor=True, denial='edit_unknown', nextDenial='edit_unknown', finished=[1, 2],
                           diagnostics=dict(transfers=[]), actions=[dict(type=t) for t in (walk, feed, feed, walk)],
                           adjacentPhases=observed, firstStart=first_start, secondStart=skip)
                if host:
                    row['terminals'] = ['completed', 'completed']
                else:
                    row['second'] = first
                selection = dict(cases=[case], kind='mp' if host else 'sp', mode='toolkit', clients=1,
                                 languages=['EN'], mods=adapter.MODS, options={'mp_host': host})
                adapter.validate(selection)
                with self.assertRaises(ValueError):
                    adapter.validate(dict(selection, cases=[case, animal.BAG_REPEAT]))
                self.assertEqual([], animal.seed_errors(ids))
                self.assertEqual([], animal.evidence_errors(row, ids, selection))
                extra_walk = [dict(type=t) for t in (walk, feed, walk, feed, walk)]
                for change in (dict(actions=extra_walk), dict(adjacentPhases=observed[1:]),
                               dict(tailArrived=False), dict(firstStart=dict(first_start, startedMeal=False)),
                               *(dict(secondStart=dict(skip, **bad)) for bad in (
                                   dict(luaTime=150), dict(nativeTime=150), dict(startedMeal=True),
                                   dict(sound=True), dict(nativeTime=True)))):
                    self.assertTrue(animal.evidence_errors(dict(row, **change), ids, selection), change)
                if host:
                    self.assertTrue(animal.evidence_errors(dict(row, terminals=['completed', 'rejected']), ids, selection))
                else:
                    self.assertTrue(animal.evidence_errors(dict(row, second=picked), ids, selection))
                for is_authority in (False, True):
                    result = dict(after, authority=is_authority)
                    self.assertEqual([], animal.result_errors(ids, result, authority=is_authority))
                    for change in (dict(food=-.0199), dict(husbandry=2), dict(food=-.0199, husbandry=2)):
                        self.assertTrue(animal.result_errors(ids, dict(result, **change), authority=is_authority))
                with tempfile.TemporaryDirectory() as directory:
                    def write(role, records):
                        (Path(directory) / (role + '-launch.log')).write_text(''.join(
                            common.PREFIX + name + ' ' + json.dumps(value) + '\n' for name, value in records))

                    authority_log = [('PREPARED', ids), ('AUTHORITY', authority)]
                    completion = ('COMPLETE', dict(cases=[case]))
                    if host:
                        write('server', authority_log)
                        authority_log = []
                    write('client1', [*authority_log, ('EVIDENCE', row), completion])
                    self.assertEqual([], common.verify(directory, selection, {})['issues'])

                    # The owner may sample after both ACKs, so compare its
                    # observed debit/XP to the separately sampled authority.
                    wrong_payment = dict(first, husbandry=2)
                    wrong_after = dict(wrong_payment, first=wrong_payment)
                    wrong = dict(row, after=wrong_after)
                    if not host:
                        wrong['second'] = wrong_payment
                    write('client1', [*authority_log, ('EVIDENCE', wrong), completion])
                    self.assertIn(f'{case}: Owner and authority physical receipts differ',
                                  common.verify(directory, selection, {})['issues'])

    def test_carried_feed_requires_the_entire_exact_fresh_carrot(self):
        case = animal.CARRIED_FEED
        before = dict(case=case, carrier=False, animal=False, fed=False, tool=7, food=-.07999999821186066)
        ids = dict(case=case, baseline=before, toolId=7, targetId=27)
        picked = dict(before, carrier=31, animal=27)
        after = dict(picked, fed=True, tool=False, food=False)
        evidence = dict(case=case, before=before, picked=picked, after=after, producer='onFeedAnimalFood',
                        bodyType='ISFeedAnimalFromHand', bodyProgress=True, bodyDuration=150,
                        usedAnimal=27, usedTool=7, editor=True, denial='edit_carried_feed',
                        diagnostics=dict(transfers=[]))
        self.assertEqual([], animal.seed_errors(ids))
        self.assertEqual([], animal.evidence_errors(evidence, ids, {}))
        for change in (dict(food=-.04), dict(food=-.2), dict(tool=7.0)):
            self.assertTrue(animal.seed_errors(dict(ids, baseline=dict(before, **change))), change)
        self.assertTrue(animal.seed_errors(dict(ids, initialHunger=.36)))
        for authority in (False, True):
            result = dict(after, authority=authority)
            self.assertEqual([], animal.result_errors(ids, result, authority=authority))
            for change in (dict(tool=7, food=-.04), dict(tool=7, food=-.001), dict(tool=7, food=before['food']),
                           dict(tool=-1, food=False), dict(tool=0, food=0), dict(tool=8), dict(food=0),
                           dict(fed=False), dict(animal=28), dict(animal=27.0),
                           dict(carrier=False), dict(carrier=-31), dict(carrier=7)):
                self.assertTrue(animal.result_errors(ids, dict(result, **change), authority=authority), change)
        for change in (dict(usedAnimal=28), dict(usedTool=8), dict(denial='edit_animal_care'), dict(picked=False),
                       dict(usedTool=7.0), dict(picked=dict(picked, animal=27.0)),
                       dict(picked=dict(picked, carrier=32)), dict(picked=dict(picked, food=-.04))):
            self.assertTrue(animal.evidence_errors(dict(evidence, **change), ids, {}), change)

    def test_saved_grip_and_native_feed_must_survive_host_reload(self):
        before = dict(case=animal.SEED, carrier=False, animal=False, online=False, registered=False,
                      tool=7, food=-.08, carrot=True, fed=False)
        ids = dict(case=animal.SEED, host=True, baseline=before, toolId=7, targetId=27)
        held = dict(before, carrier=31, animal=27, online=4, registered=True)
        self.assertEqual([], animal.seed_errors(ids))
        self.assertEqual([], animal.result_errors(ids, dict(held, authority=True), authority=True))
        restored = dict(held, case=animal.RELOAD, online=11)
        ids.update(case=animal.RELOAD, carrierId=31, baseline=restored)
        after = dict(restored, tool=False, food=False, carrot=False, fed=True)
        row = dict(before=restored, picked=restored, after=after, producer='onFeedAnimalFood',
                   bodyType='ISFeedAnimalFromHand', bodyDuration=150, bodyProgress=True,
                   usedTool=7, usedAnimal=27, denial='edit_carried_feed', editor=True,
                   diagnostics=dict(transfers=[]), terminals=['completed'])
        self.assertEqual([], animal.seed_errors(ids))
        self.assertEqual([], animal.evidence_errors(row, ids, {}))
        self.assertEqual([], animal.result_errors(ids, dict(after, authority=True), authority=True))
        for change in (dict(registered=False), dict(carrier=32), dict(animal=28), dict(tool=8), dict(food=-.04)):
            self.assertTrue(animal.seed_errors(dict(ids, baseline=dict(restored, **change))))
            self.assertTrue(animal.result_errors(ids, dict(after, authority=False, **change), authority=False))
        for change in (dict(pickupStarted=True), dict(terminals=['started']), dict(picked=held)):
            self.assertTrue(animal.evidence_errors(dict(row, **change), ids, {}))

    def test_two_feeds_require_one_partial_debit_and_two_ordered_completions(self):
        before = dict(case=animal.REPEAT, carrier=False, animal=False, fed=False, tool=7, food=-.08)
        ids = dict(case=animal.REPEAT, baseline=before, toolId=7, targetId=27, host=True, initialHunger=.36)
        picked = dict(before, carrier=31, animal=27)
        first = dict(picked, fed=True, food=-.04)
        after = dict(first, first=first)
        evidence = dict(producer='onFeedAnimalFood', bodyType='ISFeedAnimalFromHand', bodyDuration=150,
                        before=before, picked=picked, after=after, second=first, bodyProgress=True,
                        usedAnimal=27, usedTool=7, editor=True, diagnostics=dict(transfers=[]),
                        denial='edit_carried_feed', nextDenial='edit_carried_feed', finished=[1, 2],
                        terminals=['completed', 'completed'])
        self.assertEqual([], animal.seed_errors(ids))
        self.assertEqual([], animal.evidence_errors(evidence, ids, {}))
        self.assertTrue(animal.seed_errors(dict(ids, initialHunger=1)))
        for authority in (False, True):
            result = dict(after, authority=authority)
            self.assertEqual([], animal.result_errors(ids, result, authority=authority))
            self.assertEqual([], animal.result_errors(ids, dict(result, food=-.0398), authority=authority))
            for change in (dict(first=None), dict(first=dict(first, carrier=32)), dict(first=dict(first, food=-.08)),
                           dict(first=dict(first, tool=8)), dict(first=dict(first, fed=False)),
                           dict(first=dict(first, tool=7.0)), dict(tool=7.0), dict(tool=8),
                           dict(food=-.05), dict(food=-.02), dict(food=False, tool=False)):
                self.assertTrue(animal.result_errors(ids, dict(result, **change), authority=authority), change)
        for change in (dict(second=dict(first, tool=8)), dict(nextDenial='edit_unknown'),
                       dict(finished=[1, 1]), dict(finished=[2, 1]), dict(terminals=['completed', 'canceled'])):
            self.assertTrue(animal.evidence_errors(dict(evidence, **change), ids, {}), change)
        offline = dict(evidence, editor=False, denial=None, nextDenial=None, terminals=None)
        self.assertEqual([], animal.evidence_errors(offline, dict(ids, host=False),
                                                   dict(options=dict(queue_editor_enabled=False))))

    def test_supply_feeds_are_isolated_and_require_both_real_walks(self):
        for case in adapter.CARRIED_SUPPLIES:
            for host, editor in ((True, True), (False, False)):
                with self.subTest(case=case, host=host):
                    options = dict(queue_editor_enabled=editor)
                    if host:
                        options['mp_host'] = True
                    selection = dict(cases=[case], kind='mp' if host else 'sp', mode='toolkit', clients=1,
                                     languages=['EN'], mods=adapter.MODS, options=options)
                    adapter.validate(selection)
                    with self.assertRaises(ValueError):
                        adapter.validate(dict(selection, cases=[case, animal.CARRIED_FEED]))
                    ids, row = supply_fixture(case, host=host, editor=editor)
                    self.assertEqual([], animal.seed_errors(ids))
                    self.assertTrue(animal.seed_errors(dict(ids, toolId=ids['nextId'])))
                    self.assertTrue(animal.seed_errors(dict(ids, baseline=dict(ids['baseline'], outputs=1))))
                    if case in (adapter.CARRIED_REMAINDER, adapter.CARRIED_MILK_LEFT):
                        for change in (dict(uses=6), dict(milk=1), dict(pure=False)):
                            self.assertTrue(animal.seed_errors(dict(ids, baseline=dict(ids['baseline'], **change))))
                    self.assertEqual([], animal.evidence_errors(row, ids, selection))
                    for change in (dict(betweenProgress=False), dict(tailProgress=False), dict(actions=row['actions'][1:]),
                                   dict(nextDenial='edit_carried_feed'), dict(usedSecond=row['usedTool']),
                                   dict(finished=[2, 1]), dict(second=dict(row['second'], thirst=.99))):
                        self.assertTrue(animal.evidence_errors(dict(row, **change), ids, selection), change)

    def test_supply_receipts_keep_the_original_inputs_and_first_debit_on_both_sides(self):
        for case in adapter.CARRIED_SUPPLIES:
            ids, row = supply_fixture(case, host=True, editor=True)
            after = row['after']
            first_changes = ()
            if case == adapter.CARRIED_GRAIN:
                final_changes = (dict(empty=42), dict(outputs=2), dict(grain=ids['grainId']),
                                 dict(pure=False), dict(milk=1))
            elif case == adapter.CARRIED_MILK:
                final_changes = (dict(outputs=1), dict(grain=42), dict(uses=7), dict(uses=5), dict(milk=.01))
            else:
                first_changes = (dict(uses=2), dict(grain=42), dict(milk=0, pure=False), dict(thirst=.36))
                final_changes = (dict(grain=42), dict(uses=0), dict(uses=2), dict(empty=41, outputs=1),
                                 dict(pure=case == adapter.CARRIED_REMAINDER), dict(thirst=.56))
                if case == adapter.CARRIED_REMAINDER:
                    final_changes += (dict(milk=.01),)
                else:
                    final_changes += (dict(milk=0), dict(milk=.003), dict(milk=.104), dict(thirst=1e-8))
            for authority in (False, True):
                result = dict(after, authority=authority)
                self.assertEqual([], animal.result_errors(ids, result, authority=authority))
                bad_first = [dict(first=dict(after['first'], **change)) for change in first_changes]
                for change in (*final_changes, *bad_first, dict(bottle=55), dict(first=None),
                               dict(first=dict(after['first'], hunger=.56)), dict(hunger=.36)):
                    self.assertTrue(animal.result_errors(ids, dict(result, **change), authority=authority),
                                    (case, authority, change))

    def test_supply_report_rejects_stale_owner_stats_even_when_authority_and_final_match(self):
        for case in adapter.CARRIED_SUPPLIES:
            ids, row = supply_fixture(case, host=True, editor=True)
            selection = dict(cases=[case], kind='mp')
            with tempfile.TemporaryDirectory() as directory:
                def write(role, records):
                    path = Path(directory) / (role + '-launch.log')
                    path.write_text(''.join(common.PREFIX + name + ' ' + json.dumps(value) + '\n'
                                            for name, value in records))

                write('server', [('PREPARED', ids), ('AUTHORITY', row['authority'])])
                complete = ('COMPLETE', dict(cases=[case]))
                write('client1', [('EVIDENCE', row), complete])
                self.assertEqual([], common.verify(directory, selection, {})['issues'])

                stale = copy.deepcopy(row)
                stale['after']['first'].update(hunger=.56, thirst=.56)
                stale['second'] = copy.deepcopy(stale['after']['first'])
                write('client1', [('EVIDENCE', stale), complete])
                issues = common.verify(directory, selection, {})['issues']
                self.assertIn(f'{case}: First feed hunger or thirst differs', issues)
                self.assertIn(f'{case}: Owner and authority physical receipts differ', issues)

                if case == adapter.CARRIED_MILK_LEFT:
                    stale = copy.deepcopy(row)
                    stale['milkCompletion']['thirst'] = .56
                    write('client1', [('EVIDENCE', stale), complete])
                    issues = common.verify(directory, selection, {})['issues']
                    self.assertIn(f'{case}: Hunger or thirst is nonzero at the second feed’s first accepted Host completion',
                                  issues)

                if case in (adapter.CARRIED_REMAINDER, adapter.CARRIED_MILK_LEFT):
                    server = dict(row['authority'], thirst=.56)
                    write('server', [('PREPARED', ids), ('AUTHORITY', server)])
                    write('client1', [('EVIDENCE', dict(row, authority=server)), complete])
                    issues = common.verify(directory, selection, {})['issues']
                    self.assertIn(f'{case}: Final hunger or thirst differs', issues)
                    self.assertIn(f'{case}: Owner and authority physical receipts differ', issues)

    def test_partial_milk_host_requires_matching_zero_stats_at_first_completion(self):
        ids, row = supply_fixture(adapter.CARRIED_MILK_LEFT, host=True, editor=True)
        completion = row['milkCompletion']
        self.assertEqual([], animal.evidence_errors(row, ids, {}))
        sp_ids, sp_row = supply_fixture(adapter.CARRIED_MILK_LEFT, host=False, editor=True)
        self.assertTrue(animal.evidence_errors(sp_row, sp_ids, dict(kind='mp')))
        for change in (None, {}, dict(completion, server=False), dict(completion, online=12),
                       dict(completion, hunger=1e-8), dict(completion, thirst=.56)):
            self.assertTrue(animal.evidence_errors(dict(row, milkCompletion=change), ids, {}), change)
        for change in (dict(carrier=32), dict(animal=28), dict(tool=7), dict(online=12),
                       dict(kind='Base.AnimalFeedBag'), dict(milk=.071), dict(milk=0), dict(milk=None),
                       dict(thirst=.56), dict(hunger=1e-8)):
            wrong = dict(completion, server=dict(completion['server'], **change))
            self.assertTrue(animal.evidence_errors(dict(row, milkCompletion=wrong), ids, {}), change)

    def test_partial_milk_agreement_allows_float_rounding_with_exact_identity(self):
        ids, row = supply_fixture(adapter.CARRIED_MILK_LEFT, host=True, editor=True)
        after = copy.deepcopy(row['after'])
        after['milk'] += 1e-8
        after['first']['milk'] -= 1e-8
        original = copy.deepcopy(after)
        self.assertTrue(common.same_physical_rows(ids, after, row['authority']))
        self.assertEqual(original, after)
        for changed in (dict(after, milk=.071), dict(after, bottle=88),
                        dict(after, first=dict(after['first'], milk=.169))):
            self.assertFalse(common.same_physical_rows(ids, changed, row['authority']))

    def test_require_menu_hold_untouched_by_preview_and_local_stop_release(self):
        for key in ('before', 'queued', 'afterPreview', 'active', 'settled'):
            ids, _, evidence = fixture('animal-shear-stop')
            evidence['movement'][key] = not evidence['movement'][key]
            self.assertTrue(animal.evidence_errors(evidence, ids, {}), key)
        ids, _, evidence = fixture()
        del evidence['movement']['settled']
        self.assertTrue(animal.evidence_errors(evidence, ids, {}))

    def test_only_host_visual_wool_is_reconciled_without_mutating_raw_evidence(self):
        for case in ('animal-shear', 'animal-shear-stress', 'animal-shear-stop'):
            ids, authority, evidence = fixture(case)
            original = copy.deepcopy(evidence)
            self.assertEqual([], animal.seed_errors(ids))
            self.assertEqual([], animal.result_errors(ids, authority, authority=True))
            self.assertEqual([], animal.result_errors(ids, dict(evidence['after'], authority=False), authority=False))
            self.assertEqual([], animal.evidence_errors(evidence, ids, {}))
            self.assertTrue(common.same_physical_rows(ids, evidence['after'], authority))
            self.assertEqual(original, evidence)
        ids, authority, evidence = fixture()
        ids['host'] = False
        self.assertFalse(common.same_physical_rows(ids, evidence['after'], authority))
        self.assertTrue(animal.result_errors(ids, dict(evidence['after'], authority=False), authority=False))

    def test_authority_payment_and_both_sides_exact_floor_and_gear_stay_strict(self):
        ids, authority, evidence = fixture()
        for edit in (lambda row: row.update(wool=1),
                     lambda row: row['products'].pop(),
                     lambda row: row['products'].append(copy.deepcopy(row['products'][0]))):
            changed = copy.deepcopy(authority)
            edit(changed)
            self.assertTrue(animal.result_errors(ids, changed, authority=True))
        for edit in (lambda row: row['products'][0].update(id=999),
                     lambda row: row.update(condition=9),
                     lambda row: row.update(primary=5),
                     lambda row: row.update(source='root')):
            changed = copy.deepcopy(evidence['after'])
            edit(changed)
            self.assertFalse(common.same_physical_rows(ids, changed, authority))
        self.assertTrue(animal.result_errors(ids, dict(evidence['after'], authority=False, wool=float('nan')), authority=False))

    def test_host_natural_timer_can_end_after_a_paid_portion(self):
        ids, authority, evidence = fixture()
        authority['products'].pop()
        authority['wool'] = 1
        self.assertEqual([], animal.result_errors(ids, authority, authority=True))
        authority['wool'] = 0
        self.assertTrue(animal.result_errors(ids, authority, authority=True))

    def test_explicit_stop_revokes_local_receipt_and_requires_server_cancellation(self):
        ids, _, evidence = fixture('animal-shear-stop')
        evidence['shearTerminal'] = False
        self.assertEqual([], animal.evidence_errors(evidence, ids, {}))
        for change in (dict(wireTerminal=False), dict(wireTerminal='completed'), dict(wireOutcome='completed')):
            self.assertTrue(animal.evidence_errors(dict(evidence, **change), ids, {}))

    def test_normal_and_stress_require_their_exact_terminal_classification(self):
        for case in ('animal-shear', 'animal-shear-stress'):
            ids, _, evidence = fixture(case)
            for edit in (lambda row: row.pop('shearTerminal'),
                         lambda row: row.update(shearTerminal='canceled'),
                         lambda row: row.pop('shearOutcome'),
                         lambda row: row.update(shearOutcome='unavailable'),
                         lambda row: row.update(shearOutcome='unfinished' if case == 'animal-shear' else 'completed')):
                changed = copy.deepcopy(evidence)
                edit(changed)
                self.assertTrue(animal.evidence_errors(changed, ids, {}))


if __name__ == '__main__':
    unittest.main()
