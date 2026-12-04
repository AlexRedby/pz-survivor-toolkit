"""Receipt falsification only: synthetic logs never establish native gameplay passes."""
import copy
from pathlib import Path
import sys
import unittest

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / 'tools'))
from queue_checks.adapters import fire_peers as F


def evidence(case='shared-fire-contention'):
    shared = case == F.CASES[0]
    seed = dict(case=case, index=1, token='native-case-token', origin=dict(x=10, y=20, z=0),
                x=11 if shared else 10, y=21, z=0, victim=72, nativeDuration=50, noP4=True, actors=[],
                targets=dict(client1=dict(x=10, y=20, z=0), client2=dict(x=10, y=21, z=0)))
    for n, role in enumerate(F.ROLES):
        ids = dict(role=role, onlineId=71+n, x=seed['x'], y=21, z=0, resources=[])
        for k, (name, kind) in enumerate(F.E.ROLES):
            value = 101 + n*10 + k
            ids[name] = value
            ids['resources'].append(dict(role=name, kind=kind, id=value, condition=100, initialUses=3 if k == 0 else 0))
        seed['actors'].append(ids)

    def snapshot(ids, uses, burning, primary, read, victim_fire):
        area = []
        for y in range(20, 22):
            for x in range(10, 12):
                burns = burning and x == seed['x'] and y == 21
                area.append(dict(x=x, y=y, z=0, burning=burns, objects=int(burns)))
        return dict(fire=dict(burning=burning, objects=int(burning)), area=area,
                    victim=dict(id=72, present=not shared, onFire=victim_fire),
                    primary=primary, secondary=ids['oldSecondary'], tailRead=read,
                    resources=[dict(id=r['id'], kind=r['kind'], count=1, root=True, condition=100,
                                    uses=uses if i == 0 else 0) for i, r in enumerate(ids['resources'])])
    clients, starts = {}, []
    for n, ids in enumerate(seed['actors']):
        active = shared or n == 0
        paid = n == 0
        ids['baseline'] = snapshot(ids, 3, shared, ids['oldPrimary'], False, not shared)
        after = snapshot(ids, 2 if paid else 3, False, ids['oldPrimary'] if paid or not active else ids['tool'], active, False)
        tail = copy.deepcopy(after);tail['tailRead'] = False
        begun = snapshot(ids, 3, shared, ids['tool'], False, not shared);begun['delta'] = .01
        receipt = dict(transaction=1, kind='ISPutOutFire', token='12345678-1234-1234-1234-123456789ab'+str(n),
                       outcome='completed' if paid else 'unfinished', nativeRemoved=True,
                       payment=dict(itemId=ids['tool'], fullType='Base.Extinguisher', kind='uses',
                                    usesPerSquare=1, squares=1, remainingUses=2) if paid else False)
        row = dict(case=case, index=1, token=seed['token'], role=ids['role'], onlineId=ids['onlineId'],
                   before=copy.deepcopy(ids['baseline']), after=after, bodyStarted=begun if active else False,
                   menu=active, cursor=active, noWalk=True, noP4=True, nativeDuration=50 if active else False,
                   bodyProgress=active, tailProgress=active, tailSnapshot=tail if active else False,
                   receipt=receipt if active else False, restoreCount=int(paid), restoreBeforeTail=paid,
                   boundaries=[dict(phase='perform', succeeded=True)] if active else [],
                   queueEmpty=True, timed=False, elapsed=10000)
        clients[ids['role']] = row
        if active:
            server = copy.deepcopy(begun);server.pop('delta')
            starts.append(dict(case=case, index=1, token=seed['token'], role=ids['role'],
                               snapshot=server, clientSnapshot=copy.deepcopy(begun)))
    authority = dict(case=case, index=1, token=seed['token'], authority=True, replicated=True,
                     snapshots={role: copy.deepcopy(row['after']) for role, row in clients.items()},
                     clients=copy.deepcopy(clients))
    return seed, authority, clients, starts


class FirePeersReceiptsTests(unittest.TestCase):
    def errors(self, values):
        return F.check_case(*values)[0]

    def test_exact_native_receipt_shapes(self):
        for case in F.CASES:
            with self.subTest(case=case):
                self.assertEqual(self.errors(evidence(case)), [])

    def test_same_live_fire_requires_both_actor_and_authority_start(self):
        for change in ('missing', 'already-out', 'other-square', 'missing-client'):
            with self.subTest(change=change):
                values = evidence();seed, authority, clients, starts = values
                if change == 'missing': starts.pop()
                elif change == 'already-out':
                    starts[1]['snapshot']['fire'] = dict(burning=False, objects=0)
                elif change == 'other-square': starts[1]['snapshot']['area'][3]['x'] += 1
                else: starts[1]['clientSnapshot'] = False
                self.assertTrue(self.errors(values))

    def test_double_debit_noop_return_and_synthetic_receipt_rejected(self):
        for change in ('double', 'return', 'payment', 'completed', 'wrong-tool', 'native-present'):
            with self.subTest(change=change):
                values = evidence();seed, authority, clients, starts = values
                loser = clients['client2']
                if change == 'double': loser['after']['resources'][0]['uses'] = 2
                elif change == 'return': loser['restoreCount'] = 1
                elif change == 'payment': loser['receipt']['payment'] = copy.deepcopy(clients['client1']['receipt']['payment'])
                elif change == 'completed': loser['receipt']['outcome'] = 'completed'
                elif change == 'wrong-tool': clients['client1']['receipt']['payment']['itemId'] = seed['actors'][1]['tool']
                else: loser['receipt']['nativeRemoved'] = False
                authority['clients'] = copy.deepcopy(clients)
                self.assertTrue(self.errors(values))

    def test_exact_victim_and_no_ground_fire_are_required(self):
        for change in ('victim-id', 'not-burning', 'ground-fire', 'owner-burning', 'missing'):
            with self.subTest(change=change):
                values = evidence(F.CASES[1]);seed, authority, clients, starts = values
                if change == 'victim-id': seed['victim'] += 1
                elif change == 'not-burning': clients['client1']['bodyStarted']['victim']['onFire'] = False
                elif change == 'ground-fire': clients['client1']['bodyStarted']['area'][0]['burning'] = True
                elif change == 'owner-burning': clients['client2']['after']['victim']['onFire'] = True
                else: clients['client1']['bodyStarted']['victim']['present'] = False
                authority['clients'] = copy.deepcopy(clients)
                self.assertTrue(self.errors(values))

    def test_unfinished_paid_player_never_earns_restoration(self):
        values = evidence(F.CASES[1]);seed, authority, clients, starts = values
        actor = clients['client1'];actor['receipt']['outcome'] = 'unfinished';actor['receipt']['payment'] = False
        actor['restoreCount'] = 0;actor['restoreBeforeTail'] = False
        actor['after']['primary'] = seed['actors'][0]['tool'];actor['tailSnapshot']['primary'] = seed['actors'][0]['tool']
        authority['clients'] = copy.deepcopy(clients);authority['snapshots']['client1'] = copy.deepcopy(actor['after'])
        errors, outcome = F.check_case(*values)
        self.assertIn('unfinished', outcome)
        self.assertFalse(any('paid debit not bound' in error for error in errors), errors)
        actor['restoreCount'] = 1;authority['clients'] = copy.deepcopy(clients)
        self.assertTrue(self.errors(values))

    def test_selection_rejects_dedicated_missing_peer_and_p4(self):
        selection = dict(cases=list(F.CASES), kind='mp', mode='toolkit', clients=2,
                         languages=['EN', 'RU'], mods=list(F.MODS), options={'mp_host': True})
        F.validate(selection)
        for change in ('dedicated', 'one', 'p4'):
            bad = copy.deepcopy(selection)
            if change == 'dedicated': bad['options']['mp_host'] = False
            elif change == 'one': bad['clients'] = 1
            else: bad['mods'].append('P4TidyUpMeister')
            with self.assertRaises(ValueError): F.validate(bad)


if __name__ == '__main__':
    unittest.main()
