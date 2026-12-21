"""CLI and native evidence checks for independent pet and milking runs."""
import argparse
import copy
import json
from pathlib import Path
import sys
import unittest

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / 'tools'))
import check_action_queue as cli
from queue_checks.adapters import animal_terminal as animal


class AnimalSelectionTests(unittest.TestCase):
    def select(self, cases=None, scenarios=None, kind='sp', mode='toolkit'):
        args = argparse.Namespace(suite='animal-terminal', cases=cases, scenarios=scenarios,
                                  kind=kind, mode=mode, language=None, mods=None, mod_source=[],
                                  config=None, timeout=360, ports=None)
        return cli.selection(args, cli.load_catalog([args.suite]), options={'mp_host': kind == 'mp'})

    def test_default_and_pet_scenarios_select_the_whole_required_group(self):
        for scenario, kind in ((None, 'sp'), ('success-empty', 'sp'), ('cancel-active', 'mp'),
                               ('success-queued', 'mp'), ('server-authority', 'mp')):
            with self.subTest(scenario=scenario):
                selection = self.select(scenarios=scenario, kind=kind)
                animal.validate(selection)
                self.assertEqual(selection['cases'], animal.CASES)
                self.assertEqual(selection['expected_checks'], len(animal.CASES) + 2)

    def test_explicit_cases_are_never_expanded_or_mixed(self):
        selection = self.select('milk-full,milk-stop', kind='mp', mode='native')
        animal.validate(selection)
        self.assertEqual(selection['cases'], ['milk-full', 'milk-stop'])
        for cases in ('pet-success', 'pet-success,pet-cancel,pet-invalid,milk-yield',
                      'milk-stop,milk-yield', 'milk-stop,milk-stop'):
            with self.subTest(cases=cases), self.assertRaises(ValueError):
                animal.validate(self.select(cases))
        for kind in ('sp', 'mp'):
            all_cases = self.select(','.join(animal.MILK_ALL_CASES), kind=kind)
            animal.validate(all_cases)
            self.assertEqual(all_cases['cases'], animal.MILK_ALL_CASES)
        actions = animal.definitions()['animal-terminal']['scenario_actions']
        self.assertEqual(list(actions), ['native-pet'])
        for contract in actions['native-pet']['checks'].values():
            self.assertLessEqual(contract.keys(), set(animal.CASES))


class NativeMilkOrderTests(unittest.TestCase):
    def reading(self):
        # The reader is created inside perform in the stock queue and deferred
        # until perform returns when the editor is enabled.
        body = dict(type='ISMilkAnimal', startedAt=2, performEnteredAt=10,
                    finishes=[dict(phase='perform', at=12)])
        tail = dict(name='tail', type='ISReadABook', duration=400, started=True, starts=1,
                    beginAt=11, allocatedAt=14, startedAt=15, finishes=[dict(phase='perform')],
                    before=dict(book=dict(pages=99)))
        return dict(id='milk-yield', ids=dict(book=dict(initial=99, total=100)),
                    commands=dict(body=body, tail=tail, recovery=False),
                    terminal=dict(case='milk-yield', at=20, preserved=True,
                                  originalTailStarted=True, snapshot=dict(book=dict(pages=100))))

    def test_creation_may_nest_in_perform_but_not_precede_it_or_repeat(self):
        row = self.reading()
        animal._reading(row, True, True)
        row['commands']['tail']['beginAt'] = 13
        animal._reading(row, True, True)
        for override in (dict(beginAt=9), dict(allocatedAt=11, beginAt=10, startedAt=11),
                         dict(starts=2), dict(started=False)):
            changed = copy.deepcopy(row)
            changed['commands']['tail'].update(override)
            with self.subTest(override=override), self.assertRaises(AssertionError):
                animal._reading(changed, True, True)

    def test_sp_milking_reader_follows_the_native_stop_return(self):
        row = self.reading()
        body, reader = row['commands']['body'], row['commands']['tail']
        del body['performEnteredAt']
        body['finishes'] = [dict(phase='stop', at=12)]
        reader['finishes'].append(dict(phase='complete'))
        with self.assertRaises(AssertionError):
            animal._reading(row, False, True)
        reader['beginAt'] = 13
        animal._reading(row, False, True)

    def test_settled_receipt_does_not_replace_raw_milk_or_native_order(self):
        row = self.reading()
        change = dict(case='milk-yield', sequence=1)
        row['receipt'] = dict(final=dict(changes=[change]))

        def marker(name, value=None):
            return animal.PREFIX + name + ' ' + json.dumps(value or {}) + '\n'

        before = marker('PREPARED') + marker('BASELINE')
        milk, end = marker('MILK', change), marker('VERIFIED')
        body = marker('BEGIN', dict(case='milk-yield', name='body'))
        reader = marker('BEGIN', dict(case='milk-yield', name='tail'))
        enqueue = marker('ENQUEUED') + body
        entry = marker('NATIVE_PERFORM', dict(case='milk-yield', at=10))
        starts = marker('STARTS', dict(case='milk-yield', walk='ISWalkToTimedActionF',
                                       body='ISMilkAnimal', reader='ISReadABook'))
        tail = reader + marker('TERMINAL') + starts
        client, server = enqueue + entry + tail, before + milk + end
        self.assertEqual(animal._milk_ledger(client, server, [row], True), [change])
        for bad_client, bad_server in (
                (client, before + end), (client + milk, server), (client, before + end + milk),
                (client, before + milk * 2 + end), (client, server + tail),
                (client.replace(starts, ''), server), (client + starts, server),
                (marker('ENQUEUED') + reader + entry + body + marker('TERMINAL') + starts, server),
                (enqueue + tail + entry, server), (enqueue + entry * 2 + tail, server),
                (enqueue + tail, server), (client.replace('"at": 10', '"at": 1'), server)):
            with self.assertRaises(AssertionError):
                animal._milk_ledger(bad_client, bad_server, [row], True)


if __name__ == '__main__':
    unittest.main()
