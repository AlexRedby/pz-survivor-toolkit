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
                                  endurance=index == 1, ammo=index == 2, god=index == 1, noclip=index == 2)
                        for index, name in enumerate(('client1', 'client2'), 1)}

    def write(self):
        def event(lines, name, kind, details=''):
            row = self.players[name]
            flags = ' '.join(f'{key}={str(row[key]).lower()}' for key in ('role', 'endurance', 'ammo', 'god', 'noclip'))
            lines.append(f'[EXTRA_INFO_JOIN] EVENT seq={len(lines) + 1} event={kind} id={row["id"]} name={name} {flags}{details}')

        server = []
        for name in self.players:
            event(server, name, 'SEEDED')
            event(server, name, 'WRITTEN', ' reply=true')
            event(server, name, 'WRITTEN', ' reply=false')
        server.append('[EXTRA_INFO_JOIN] AUTHORITY ' + json.dumps(dict(players=self.players)))
        (self.root / 'server-launch.log').write_text('\n'.join(server) + '\n')
        for actor in self.players:
            lines = []
            for name in self.players:
                registered = ' registered=true remote=' + str(name != actor).lower()
                event(lines, name, 'CONNECTED', registered)
                event(lines, name, 'VALIDATED', registered + ' consistent=true')
            lines.extend(('[EXTRA_INFO_JOIN] OBSERVED ' + json.dumps(dict(actor=actor, players=self.players)),
                          '[EXTRA_INFO_JOIN] COMPLETE case=ordinary-join'))
            (self.root / (actor + '-launch.log')).write_text('\n'.join(lines) + '\n')

    def verify(self):
        return adapter.verify(self.root, self.selection, {})['issues']

    def test_native_registration_and_nondefault_state_for_both_actor_replicas(self):
        adapter.validate(self.selection)
        self.write()
        self.assertEqual(self.verify(), [])

    def test_later_matching_flags_cannot_hide_a_bad_native_join(self):
        for actor in self.players:
            for index, before, after in (
                    (0, 'registered=true', 'registered=false'),
                    (1, 'consistent=true', 'consistent=false'),
                    (0, 'endurance=true', 'endurance=false'),
                    (2, 'ammo=true', 'ammo=false'),
                    (0, 'god=true', 'god=false'),
                    (2, 'noclip=true', 'noclip=false'),
                    (0, 'role=queue_join_client1', 'role=queue_join_client2'),
                    (2, 'id=8', 'id=4'),
                    (0, 'remote=' + str(actor != 'client1').lower(), 'remote=' + str(actor == 'client1').lower()),
                    (0, 'event=CONNECTED', 'event=ABSENT'),
                    (3, 'event=VALIDATED', 'event=CONNECTED'),
                    (1, 'seq=2', 'seq=1')):
                with self.subTest(actor=actor, change=before):
                    self.write()
                    path = self.root / (actor + '-launch.log')
                    lines = path.read_text().splitlines()
                    self.assertIn(before, lines[index])
                    lines[index] = lines[index].replace(before, after)
                    path.write_text('\n'.join(lines) + '\n')
                    self.assertTrue(self.verify())

    def test_validation_must_follow_registration_exactly_once(self):
        for change in ('before', 'duplicate'):
            with self.subTest(change=change):
                self.write()
                path = self.root / 'client1-launch.log'
                lines = path.read_text().splitlines()
                if change == 'before':
                    lines[0], lines[1] = lines[1].replace('seq=2', 'seq=1'), lines[0].replace('seq=1', 'seq=2')
                else:
                    lines.insert(4, lines[1].replace('seq=2', 'seq=5'))
                path.write_text('\n'.join(lines) + '\n')
                self.assertTrue(self.verify())

    def test_only_the_known_remote_replay_matches_a_second_server_write(self):
        self.write()
        server = self.root / 'server-launch.log'
        lines = server.read_text().splitlines()
        lines.insert(6, lines[2].replace('seq=3', 'seq=7'))
        server.write_text('\n'.join(lines) + '\n')
        self.assertTrue(self.verify())
        client = self.root / 'client2-launch.log'
        lines = client.read_text().splitlines()
        replay = lines[1].replace('seq=2', 'seq=5').replace('event=VALIDATED', 'event=REPLAY')
        for change in (None, 'event=CONNECTED', 'consistent=false', 'registered=false', 'god=false'):
            with self.subTest(change=change):
                row = replay
                if change:
                    key = change.split('=')[0]
                    row = ' '.join(change if token.startswith(key + '=') else token for token in row.split())
                client.write_text('\n'.join(lines[:4] + [row] + lines[4:]) + '\n')
                self.assertEqual(bool(self.verify()), change is not None)

    def test_native_writes_must_follow_the_seed_and_match_both_replicas(self):
        for index, before, after in ((1, 'reply=true', 'reply=false'), (5, 'reply=false', 'reply=true'),
                                     (1, 'god=true', 'god=false'), (5, 'noclip=true', 'noclip=false')):
            with self.subTest(index=index, change=before):
                self.write()
                path = self.root / 'server-launch.log'
                lines = path.read_text().splitlines()
                self.assertIn(before, lines[index])
                lines[index] = lines[index].replace(before, after)
                path.write_text('\n'.join(lines) + '\n')
                self.assertTrue(self.verify())

    def test_missing_prejoin_seed_or_client_authority_disagreement_cannot_pass(self):
        for mutate in ('seed', 'identity', 'flags', 'extra', 'completion'):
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
                elif mutate == 'extra':
                    text = text.replace('"noclip": true', '"noclip": false')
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
