"""Join evidence must prove native registration, delivery and nondefault state in both directions."""
from pathlib import Path
import json
import sys
import tempfile
import unittest

sys.path.insert(0, str(Path(__file__).resolve().parent.parent / 'tools'))
from queue_checks.adapters import extra_info_join as adapter


class ExtraInfoJoinTests(unittest.TestCase):
    def setUp(self):
        temporary = tempfile.TemporaryDirectory()
        self.addCleanup(temporary.cleanup)
        self.root = Path(temporary.name)
        self.selection = dict(suite='extra-info-join', cases=['ordinary-join'], kind='mp', mode='native',
                              clients=2, languages=['EN', 'RU'], mods=list(adapter.MODS), options={'mp_host': True})
        self.players = {name: dict(name=name, id=index * 4, role='queue_join_' + name,
                                  endurance=index == 1, ammo=index == 2)
                        for index, name in enumerate(('client1', 'client2'), 1)}

    def write(self):
        seeds = []
        for index, row in enumerate(self.players.values(), 1):
            seeds.append(f'[EXTRA_INFO_JOIN] EVENT seq={index} event=SEEDED id={row["id"]} name={row["name"]}'
                         f' role={row["role"]} endurance={str(row["endurance"]).lower()} ammo={str(row["ammo"]).lower()}')
        (self.root / 'server-launch.log').write_text('\n'.join(seeds) + '\n[EXTRA_INFO_JOIN] AUTHORITY '
                                                    + json.dumps(dict(players=self.players)) + '\n')
        for actor in self.players:
            lines, sequence = [], 0
            for row in self.players.values():
                for event in ('CONNECTED', 'EXTRA_PARSED', 'EXTRA_VALIDATED', 'EXTRA_APPLIED'):
                    sequence += 1
                    details = ('registered=true' if event == 'CONNECTED' else 'resolved=true forced=true')
                    if event == 'EXTRA_VALIDATED':
                        details += ' consistent=true'
                    details += f' role={row["role"]} endurance={str(row["endurance"]).lower()} ammo={str(row["ammo"]).lower()}'
                    if event != 'CONNECTED':
                        details += f' actualRole={row["role"]} actualEndurance={str(row["endurance"]).lower()} actualAmmo={str(row["ammo"]).lower()}'
                    lines.append(f'[EXTRA_INFO_JOIN] EVENT seq={sequence} event={event} id={row["id"]} name={row["name"]} {details}')
            lines.extend(('[EXTRA_INFO_JOIN] OBSERVED ' + json.dumps(dict(actor=actor, players=self.players)),
                          '[EXTRA_INFO_JOIN] COMPLETE case=ordinary-join'))
            (self.root / (actor + '-launch.log')).write_text('\n'.join(lines) + '\n')

    def verify(self):
        return adapter.verify(self.root, self.selection, {})['issues']

    def test_native_registration_and_nondefault_state_for_both_actor_replicas(self):
        adapter.validate(self.selection)
        self.write()
        self.assertEqual(self.verify(), [])
        for role in self.players:
            for change in ('unresolved', 'rejected', 'defaulted', 'payload', 'unforced', 'role',
                           'missing-connected', 'missing-applied', 'duplicate-sequence', 'duplicate-snapshot'):
                with self.subTest(role=role, change=change):
                    self.write()
                    path = self.root / (role + '-launch.log')
                    lines = path.read_text().splitlines()
                    if change == 'unresolved':
                        lines[1] = lines[1].replace('resolved=true', 'resolved=false')
                    elif change == 'rejected':
                        lines[2] = lines[2].replace('consistent=true', 'consistent=false')
                    elif change == 'defaulted':
                        lines[3] = lines[3].replace('actualEndurance=true', 'actualEndurance=false')
                    elif change == 'payload':
                        lines[3] = lines[3].replace('endurance=true', 'endurance=false')
                    elif change == 'unforced':
                        lines[3] = lines[3].replace('forced=true', 'forced=false')
                    elif change == 'role':
                        lines[3] = lines[3].replace('actualRole=queue_join_client1', 'actualRole=queue_join_client2')
                    elif change == 'missing-connected':
                        lines[0] = lines[0].replace('event=CONNECTED', 'event=ABSENT')
                    elif change == 'missing-applied':
                        lines[7] = lines[7].replace('event=EXTRA_APPLIED', 'event=ABSENT')
                    elif change == 'duplicate-sequence':
                        lines[1] = lines[1].replace('seq=2', 'seq=1')
                    else:
                        lines.insert(8, lines[3].replace('seq=4', 'seq=9'))
                    path.write_text('\n'.join(lines) + '\n')
                    self.assertTrue(self.verify())

    def test_extra_before_connected_cannot_pass_even_when_later_flags_match(self):
        self.write()
        path = self.root / 'client1-launch.log'
        lines = path.read_text().splitlines()
        lines[0], lines[1] = lines[1].replace('seq=2', 'seq=1'), lines[0].replace('seq=1', 'seq=2')
        path.write_text('\n'.join(lines) + '\n')
        self.assertTrue(self.verify())

    def test_missing_prejoin_seed_or_client_authority_disagreement_cannot_pass(self):
        for mutate in ('seed', 'identity', 'flags', 'completion'):
            with self.subTest(mutate=mutate):
                self.write()
                path = self.root / ('server-launch.log' if mutate == 'seed' else 'client2-launch.log')
                text = path.read_text()
                if mutate == 'seed':
                    text = text.replace('event=SEEDED', 'event=ABSENT', 1)
                elif mutate == 'identity':
                    text = text.replace('"id": 4', '"id": 12')
                elif mutate == 'flags':
                    text = text.replace('"endurance": true', '"endurance": false')
                else:
                    text = text.replace('COMPLETE case=ordinary-join', 'WAITING')
                path.write_text(text)
                self.assertTrue(self.verify())

    def test_only_disposable_native_host_topology_is_accepted(self):
        for patch in ({'kind': 'sp'}, {'clients': 1}, {'mode': 'toolkit'}, {'options': {}},
                      {'options': {'mp_host': True, 'world_template': '/template'}}, {'mods': ['ZombieBuddy']}):
            with self.subTest(patch=patch), self.assertRaises(ValueError):
                adapter.validate(dict(self.selection, **patch))


if __name__ == '__main__':
    unittest.main()
