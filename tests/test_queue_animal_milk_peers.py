"""Two real Host actor receipts distinguish networked doses from local flags."""
import copy
import json
from pathlib import Path
import tempfile
import unittest
from unittest.mock import patch

from lupa.lua51 import LuaRuntime

from tests.test_queue_recovery_adapter import placement_proof
from queue_checks import report, scenarios
from queue_checks.adapters import animal_restoration_verifier as verifier
from queue_checks.adapters import mod_tool_restoration as adapter


def centered(target, mode):
    proof = placement_proof(target, mode)
    proof.update(centered=True, centers=int(mode == 'local'))
    proof['actual'].update(x=target['x']+.5, y=target['y']+.5)
    return proof


def fixture(variant='full', mode='toolkit', held=False, released=False):
    case = adapter.MILK_PEER_CASE
    roles = ('client1', 'client2')
    host, guest = (dict(x=x, y=20, z=0) for x in (10,12))
    ids = dict(case=case, variant=variant, placement=host, targetId=9, online=18, fluid='Milk',
               actors=dict(zip(roles, [1,2])), tools=dict(zip(roles,[101,102])),
               localProof={r:centered(p,'local') for r,p in zip(roles,(host,guest))},
               replicaProof={r:centered(p,'replica') for r,p in zip(roles,(host,guest))})
    full, feed = variant == 'full', variant == 'feed'
    def animal(blocked):
        return dict(blocked=blocked, x=11.5, y=20.5, z=0, running=False)
    def fluid(role, amount, capacity):
        return dict(id=ids['tools'][role],present=True,amount=amount,capacity=capacity,full=amount==capacity,milk=amount)
    def food(eaten):
        return dict(id=ids['tools']['client1'],present=not eaten,hunger=False if eaten else -.1)
    def authority(at, block, host_gain, guest_gain, fed=False):
        seed = .95 if full else 0
        return dict(targetId=ids['targetId'], at=at, pose=animal(block), milk=3-host_gain-guest_gain,
                    cowHunger=(.5 if fed else .8) if feed else False,
                    client1=food(fed) if feed else fluid('client1', seed+host_gain, 1 if full else 3),
                    client2=fluid('client2', guest_gain, 3))
    gain = 0 if feed else .05 if full else .1
    initial = authority(0, False, 0, 0)
    late = variant == 'late'
    guest_first = authority(100, True, gain if late else 0, .1)
    host_done = authority(300, held, gain, .2, feed)
    overlap = authority(400, held, gain, .3, feed)
    before_stop = authority(500, held, gain, .4, feed)
    guest_done = authority(600, False, gain, .4, feed)
    final = authority(1850, False, gain, .4, feed)
    authority_row = dict(ids=ids, initial=initial, guestFirst=guest_first, afterHost=host_done, overlap=overlap,
                         beforeStop=before_stop, guestEnded=guest_done, final=final,
                         stopSent=authority(200, True, gain, .2) if variant in ('stop', 'late') else False,
                         started={}, ended={}, canceled={}, observations={}, connection=False,
                         firstAuthorityUnblocked=False if held else host_done['at'])
    doses = []
    for before, after in zip((0, .1, .2, .3), (.1, .2, .3, .4)):
        stock = 3 - (0 if before == 0 and not late else gain)
        doses.append(dict(amountBefore=before, amountAfter=after, milkBefore=stock-before,
                          milkAfter=stock-after, afterHost=before>=.2))
    authority_row['actions'] = dict(targetId=9, doses=doses, outsideReleases=0,
        beforePeerReleases=0, bothActionsReleases=0,
        beforePeerUnblocked=False, bothActionsUnblocked=False, afterHostUnblocked=False,
        client1=dict(actor=1, item=101, body='ISFeedAnimalFromHand' if feed else 'ISMilkAnimal',
                     start=1 if late else 2, finish=3, terminal='stop' if variant in ('stop', 'late') else 'perform',
                     startedBlocked=True, before=True, after=held, releases=int(not held), guestAmount=.2,
                     releaseWrite=not held, cleared=not held),
        client2=dict(actor=2, item=102, body='ISMilkAnimal', start=2 if late else 1, finish=4, terminal='stop',
                     startedBlocked=True, before=held, after=False, releases=1, guestAmount=.4,
                     releaseWrite=True, cleared=held))
    if late:
        authority_row['connection'] = dict(oldActor=33, newActor=2, actorReplaced=True, disconnectedAt=40,
            hostAtExit=authority(30, True, .05, 0), hostAtJoin=authority(70, True, .085, 0),
            oldLocalProof=centered(guest, 'local'), oldReplicaProof=centered(guest, 'replica'))
    clients = {}
    for role in roles:
        host_role = role == 'client1'
        kind = 'ISFeedAnimalFromHand' if feed and host_role else 'ISMilkAnimal'
        def sample(at, active, block, item, idle=False, body_type=kind):
            return dict(actor=ids['actors'][role], targetId=ids['targetId'], pose=animal(block),
                        active=active, idle=idle, at=at, item=copy.deepcopy(item), body=body_type)
        before_at = (10 if late else 110) if host_role else (80 if late else 10)
        values = dict(variant=variant, queueEnabled=mode=='toolkit', optionRestored=True,
                      sameNative=True, firstLocalUnblocked=False,
                      before=sample(before_at, False, False, initial[role], idle=True, body_type=False),
                      queued=sample(before_at+1, False, True, initial[role]),
                      started=sample(before_at+2, True, True, initial[role]),
                      ended=sample(290 if host_role else 560, False, host_role and not released, final[role], idle=True),
                      overlap=sample(410, not host_role, not host_role or not released, overlap[role], idle=host_role))
        if mode == 'toolkit':
            values['denial'] = 'edit_animal_care' if feed and host_role else 'edit_unknown'
        if not host_role or variant in ('stop', 'late'):
            values['cancel'] = sample(210 if host_role else 520, True, True, before_stop[role])
            authority_row['canceled'][role] = copy.deepcopy(values['cancel'])
        if late and host_role:
            values['atGuestJoin'] = sample(75, True, True, authority_row['connection']['hostAtJoin'][role])
            authority_row['connection']['hostClientAtJoin'] = copy.deepcopy(values['atGuestJoin'])
        if late and not host_role:
            values['rejoined'] = sample(79, False, False, initial[role], idle=True, body_type=False)
        if host_role:
            for phase in ('cancel' if late else 'started', 'overlap'):
                values[phase]['guestReplica'] = dict(actor=ids['actors']['client2'], state='milkanimal',
                                                    milking=True, sameActor=True, firstGap=False)
            if late:
                authority_row['canceled'][role] = copy.deepcopy(values['cancel'])
        clients[role] = values
        for client, server in (('started', 'started'), ('ended', 'ended'), ('overlap', 'observations')):
            authority_row[server][role] = copy.deepcopy(values[client])
    selection = dict(suite=adapter.SUITE,cases=[case],kind='mp',mode=mode,clients=2,languages=['EN','RU'],
                     mods=list(adapter.MODS),options=dict(mp_host=True,milk_peer_variant=variant))
    return selection,authority_row,clients


class MilkPeersTests(unittest.TestCase):
    def write(self, root, selection, authority, clients):
        prefix=adapter.PREFIX
        complete=prefix+'COMPLETE '+json.dumps(dict(cases=selection['cases']))
        (root/'server-launch.log').write_text(prefix+'MILK_PEER_AUTHORITY '+json.dumps(authority)+'\n')
        for role, value in clients.items():
            events=[]
            if role=='client2' and selection['options']['milk_peer_variant']=='late':
                events += [('MILK_PEER_EXIT', dict(role=role, actor=authority['connection']['oldActor'], at=35, nativeExit=True)),
                           ('MILK_PEER_CONNECT', dict(role=role, at=50, nativeConnectToServer=True)),
                           ('MILK_PEER_REJOIN', dict(role=role, actor=2, at=65, nativeConnect=True))]
            events.append(('MILK_PEER_CLIENT',value))
            (root/(role+'-launch.log')).write_text(''.join(prefix+name+' '+json.dumps(row)+'\n'
                for name,row in events)+complete+'\n')
        return verifier.verify_milk_peers(root,selection)

    def test_outcome_records_conflicting_flags_without_claiming_release(self):
        for variant in adapter.MILK_PEER_VARIANTS:
            for mode in ('native','toolkit'):
                with self.subTest(variant=variant,mode=mode), tempfile.TemporaryDirectory() as temporary:
                    root=Path(temporary)
                    for held, released in ((False, False), (False, True), (True, False), (True, True)):
                        s,a,c=fixture(variant,mode,held,released)
                        adapter.validate(s)
                        result=self.write(root,s,a,c)
                        self.assertEqual(result['issues'],[])
                        self.assertTrue(result['evidence']['authorityHeldBeforeOverlap'])
                        self.assertTrue(result['evidence']['authorityHeldDuringBothActions'])
                        self.assertIs(result['evidence']['authorityHeldThroughOverlap'], held)
                        self.assertIs(result['evidence']['ownerLocalReleased'],released)
                        self.assertTrue(result['evidence']['guestLocalHeldDuringOverlap'])
                        self.assertTrue(result['evidence']['guestVisibleOnHost'])

    def test_host_must_see_the_same_milking_guest_across_its_own_terminal(self):
        for variant, phase, key in (('full', 'started', 'started'), ('late', 'cancel', 'canceled'),
                                   ('stop', 'overlap', 'observations'), ('feed', 'overlap', 'observations')):
            for change in (None, dict(actor=33), dict(actor=True), dict(sameActor=False), dict(state='idle'),
                           dict(milking=False), dict(firstGap=290), dict(firstGap=0)):
                with self.subTest(variant=variant, change=change), tempfile.TemporaryDirectory() as temporary:
                    selection, authority, clients = fixture(variant)
                    host = clients['client1'][phase]
                    if change is None:
                        del host['guestReplica']
                    else:
                        host['guestReplica'].update(change)
                    authority[key]['client1'] = copy.deepcopy(host)
                    self.assertTrue(self.write(Path(temporary), selection, authority, clients)['issues'])

    def test_overlap_evidence_is_specific_to_both_actors_and_the_selected_variant(self):
        suite = adapter.definitions()[adapter.SUITE]
        catalog = {'suites': {adapter.SUITE: suite}}
        with tempfile.TemporaryDirectory() as temporary, patch.object(report, 'execution_issues', return_value=[]):
            root = Path(temporary)
            for variant in adapter.MILK_PEER_VARIANTS:
                selection, authority, clients = fixture(variant, held=False)
                result = self.write(root, selection, authority, clients)
                self.assertEqual(result['issues'], [])
                coverage = [dict(row, suite=adapter.SUITE, kind='mp', mode='toolkit') for row in result['outcomes']]
                recorded = dict(status='passed', functional={'status': 'passed'}, selection=selection,
                                provenance={'verified': True}, coverage=coverage)
                action = 'milking-' + variant
                cases, _ = scenarios.select(suite, 'multiplayer-contention', action, 'mp', 'toolkit', selection['options'])
                self.assertEqual(cases, [adapter.MILK_PEER_CASE])

                def states():
                    return {(row['action'], row['scenario']): row['status']
                            for row in report.matrix(catalog, [recorded])['scenarios']
                            if row['kind'] == 'mp' and row['mode'] == 'toolkit'}

                rows = states()
                self.assertIs(coverage[1]['outcome']['authorityHeldThroughOverlap'], False)
                self.assertEqual(rows[action, 'multiplayer-contention'], 'passed')
                self.assertEqual(rows[action, 'disconnect'], 'passed' if variant == 'late' else 'unimplemented')
                self.assertEqual(rows[action, 'cancel-active'], 'unimplemented')
                for other in set(adapter.MILK_PEER_VARIANTS) - {variant}:
                    self.assertEqual(rows['milking-' + other, 'server-authority'], 'not-run')
                if variant == 'full':
                    options = selection['options']
                    del options['milk_peer_variant']
                    adapter.validate(selection)
                    self.assertEqual(states()[action, 'server-authority'], 'passed')
                    self.assertEqual(states()['milking-late', 'server-authority'], 'not-run')
                    self.assertEqual(scenarios.select(suite, 'server-authority', action, 'mp', 'toolkit',
                                                      options)[0], [adapter.MILK_PEER_CASE])
                    options['milk_peer_variant'] = None
                    self.assertEqual(states()[action, 'server-authority'], 'not-run')
                    options['milk_peer_variant'] = variant
                coverage[1]['outcome'].pop('guestDoseAfterHostVerified')
                self.assertEqual(states()[action, 'server-authority'], 'missing-evidence')
                coverage.pop()
                self.assertEqual(states()[action, 'multiplayer-contention'], 'partial')

    def test_missing_overlap_replay_or_authority_identity_fails(self):
        mutations=(
            lambda a,c:a['overlap'].update(client2=copy.deepcopy(a['afterHost']['client2']),milk=a['afterHost']['milk']),
            lambda a,c:a['final'].update(milk=2),
            lambda a,c:c['client2']['overlap'].update(active=False),
            lambda a,c:c['client1']['started'].update(actor=2),
            lambda a,c:c['client2'].pop('cancel'),
            lambda a,c:a.update(stopSent=True),
            lambda a,c:a['canceled']['client2'].update(actor=1),
            lambda a,c:c['client1'].update(denial='unavailable'),
            lambda a,c:a['final'].update(at=601),
        )
        with tempfile.TemporaryDirectory() as temporary:
            for mutate in mutations:
                s,a,c=fixture()
                mutate(a,c)
                self.assertTrue(self.write(Path(temporary),s,a,c)['issues'])

    def test_physical_rejoin_cannot_be_replaced_by_a_late_local_action(self):
        with tempfile.TemporaryDirectory() as temporary:
            root=Path(temporary)
            selection, authority, clients=fixture('late')
            self.assertEqual(self.write(root,selection,authority,clients)['issues'],[])
            log=root/'client2-launch.log'
            log.write_text('\n'.join(line for line in log.read_text().splitlines() if 'MILK_PEER_REJOIN' not in line)+'\n')
            self.assertTrue(verifier.verify_milk_peers(root,selection)['issues'])
            authority['connection']['actorReplaced']=False
            self.assertTrue(self.write(root,selection,authority,clients)['issues'])

    def test_server_lifetimes_and_client_bodies_must_actually_overlap(self):
        mutations = (
            lambda a,c:a['actions']['client1'].update(finish=2),
            lambda a,c:a['actions']['client2'].update(terminal='perform'),
            lambda a,c:a['actions']['client2'].update(item=101),
            lambda a,c:a['actions']['client1'].update(guestAmount=.3),
            lambda a,c:a['actions']['client2'].update(guestAmount=.33),
            lambda a,c:a['actions'].update(doses=[]),
            lambda a,c:a['actions']['doses'][1].update(afterHost=True),
            lambda a,c:a['actions'].update(targetId=10),
            lambda a,c:a['actions']['client1'].update(releases=0),
            lambda a,c:c['client2'].update(sameNative=False),
            lambda a,c:c['client2'].update(firstLocalUnblocked=810),
        )
        with tempfile.TemporaryDirectory() as temporary:
            for mutate in mutations:
                s,a,c = fixture()
                mutate(a,c)
                self.assertTrue(self.write(Path(temporary),s,a,c)['issues'])
            s,a,c = fixture('late')
            c['client2']['rejoined']['at'] = 85
            self.assertTrue(self.write(Path(temporary),s,a,c)['issues'])

    def test_release_inside_callback_is_not_hidden_by_reblocked_snapshots(self):
        with tempfile.TemporaryDirectory() as temporary:
            s,a,c = fixture(held=True)
            a['actions']['client1'].update(releases=1, releaseWrite=True, cleared=True)
            result = self.write(Path(temporary),s,a,c)
            self.assertEqual(result['issues'], [])
            self.assertTrue(result['evidence']['hostTerminalReleased'])
            self.assertFalse(result['evidence']['authorityHeldThroughOverlap'])
            self.assertTrue(result['evidence']['guestLocalHeldDuringOverlap'])
            a['actions']['client1'].update(releases=0, releaseWrite=False, cleared=False)
            a['actions']['outsideReleases'] = 1
            result = self.write(Path(temporary),s,a,c)
            self.assertFalse(result['evidence']['hostTerminalReleased'])
            self.assertFalse(result['evidence']['authorityHeldThroughOverlap'])

    def test_terminal_false_write_does_not_claim_a_transition_if_already_unblocked(self):
        with tempfile.TemporaryDirectory() as temporary:
            selection, authority, clients = fixture()
            authority['actions']['client1'].update(before=False, cleared=False)
            authority['actions'].update(bothActionsUnblocked=True)
            result = self.write(Path(temporary), selection, authority, clients)
            self.assertEqual(result['issues'], [])
            evidence = result['evidence']
            self.assertFalse(evidence['authorityHeldDuringBothActions'])
            self.assertFalse(evidence['hostTerminalReleased'])
            self.assertTrue(evidence['hostTerminalReleaseWriteObserved'])

    def test_guest_update_requires_contiguous_vessel_credits_and_matching_cow_debits(self):
        mutations = (
            lambda doses: doses[1].update(amountBefore=.11, milkBefore=doses[1]['milkBefore']-.01),
            lambda doses: doses[1].update(milkAfter=doses[1]['milkAfter']+.01),
            lambda doses: doses[2].update(amountAfter=doses[2]['amountBefore']),
            lambda doses: doses[2].update(afterHost=1),
            lambda doses: doses[3].update(afterHost=False),
        )
        with tempfile.TemporaryDirectory() as temporary:
            for mutate in mutations:
                selection, authority, clients = fixture(held=True)
                mutate(authority['actions']['doses'])
                result = self.write(Path(temporary), selection, authority, clients)
                self.assertTrue(result['issues'])
                self.assertIsNone(result['outcomes'][0]['outcome']['authorityHeldThroughOverlap'])

    def test_authority_hold_windows_preserve_earlier_releases_even_if_reblocked(self):
        cases = (
            ('beforePeerReleases', 1, 'authorityHeldBeforeOverlap'),
            ('beforePeerUnblocked', True, 'authorityHeldBeforeOverlap'),
            ('bothActionsReleases', 1, 'authorityHeldDuringBothActions'),
            ('bothActionsUnblocked', True, 'authorityHeldDuringBothActions'),
            ('afterHostUnblocked', True, 'authorityHeldThroughOverlap'),
        )
        with tempfile.TemporaryDirectory() as temporary:
            for field, value, changed in cases:
                with self.subTest(field=field):
                    selection, authority, clients = fixture(held=True)
                    authority['actions'][field] = value
                    result = self.write(Path(temporary), selection, authority, clients)
                    self.assertEqual(result['issues'], [])
                    for _, _, outcome in cases:
                        self.assertIs(result['evidence'][outcome], outcome != changed)

    def test_rejoined_guest_must_wait_for_the_cow_position_before_using_the_menu(self):
        with tempfile.TemporaryDirectory() as temporary:
            selection, authority, clients = fixture('late')
            guest = clients['client2']
            guest['rejoined']['pose'].update(x=11, y=20)
            self.assertEqual(self.write(Path(temporary), selection, authority, clients)['issues'], [])
            guest['before']['pose'].update(x=11.04, y=20.04)
            self.assertTrue(self.write(Path(temporary), selection, authority, clients)['issues'])

    def test_late_reports_authority_and_local_flags_before_guest_admission(self):
        with tempfile.TemporaryDirectory() as temporary:
            selection, authority, clients = fixture('late', held=True, released=False)
            authority['connection']['hostAtJoin']['pose']['blocked'] = False
            clients['client1']['atGuestJoin']['pose']['blocked'] = False
            authority['connection']['hostClientAtJoin'] = copy.deepcopy(clients['client1']['atGuestJoin'])
            self.assertTrue(self.write(Path(temporary), selection, authority, clients)['issues'])
            clients['client1']['firstLocalUnblocked'] = clients['client1']['atGuestJoin']['at']
            result = self.write(Path(temporary), selection, authority, clients)
            self.assertEqual(result['issues'], [])
            evidence = result['evidence']
            self.assertFalse(evidence['authorityHeldBeforeOverlap'])
            self.assertFalse(evidence['authorityHeldOnGuestReturn'])
            self.assertFalse(evidence['ownerLocalHeldOnGuestReturn'])
            self.assertTrue(evidence['authorityHeldDuringBothActions'])
            self.assertTrue(evidence['authorityHeldThroughOverlap'])

    def test_local_unblocked_at_start_is_an_observation_with_a_matching_sample(self):
        with tempfile.TemporaryDirectory() as temporary:
            selection, authority, clients = fixture(held=True)
            guest = clients['client2']
            guest['started']['pose']['blocked'] = False
            authority['started']['client2'] = copy.deepcopy(guest['started'])
            root = Path(temporary)
            self.assertTrue(self.write(root, selection, authority, clients)['issues'])
            guest['firstLocalUnblocked'] = guest['started']['at']
            result = self.write(root, selection, authority, clients)
            self.assertEqual(result['issues'], [])
            self.assertFalse(result['evidence']['guestLocalHeldDuringOverlap'])
            self.assertTrue(result['evidence']['authorityHeldThroughOverlap'])

    def test_active_command_samples_cannot_hide_a_local_release_between_ticks(self):
        for phase, key in (('overlap', 'observations'), ('cancel', 'canceled')):
            with self.subTest(phase=phase), tempfile.TemporaryDirectory() as temporary:
                root = Path(temporary)
                selection, authority, clients = fixture(held=True)
                guest = clients['client2']
                sample = guest[phase]
                sample['pose']['blocked'] = False
                authority[key]['client2'] = copy.deepcopy(sample)
                for missing in (False, sample['at'] + 1):
                    guest['firstLocalUnblocked'] = missing
                    self.assertTrue(self.write(root, selection, authority, clients)['issues'])
                guest['firstLocalUnblocked'] = sample['at']
                result = self.write(root, selection, authority, clients)
                self.assertEqual(result['issues'], [])
                self.assertFalse(result['evidence']['guestLocalHeldDuringOverlap'])
                self.assertTrue(result['evidence']['authorityHeldThroughOverlap'])

    def test_tick_observation_reports_transient_authority_release_between_receipts(self):
        with tempfile.TemporaryDirectory() as temporary:
            selection, authority, clients = fixture(held=True, released=False)
            authority['firstAuthorityUnblocked'] = authority['afterHost']['at'] + 1
            result = self.write(Path(temporary), selection, authority, clients)
            self.assertEqual(result['issues'], [])
            self.assertFalse(result['evidence']['authorityHeldThroughOverlap'])
            self.assertTrue(result['evidence']['guestLocalHeldDuringOverlap'])

    def test_post_stop_replay_fails_even_when_the_extra_dose_balances(self):
        with tempfile.TemporaryDirectory() as temporary:
            selection, authority, clients = fixture()
            authority['final']['milk'] -= .1
            authority['final']['client2']['amount'] += .1
            authority['final']['client2']['milk'] += .1
            self.assertTrue(self.write(Path(temporary), selection, authority, clients)['issues'])

    def test_full_and_stop_require_host_effect_at_termination(self):
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            selection, authority, clients = fixture()
            authority['afterHost']['client1'] = copy.deepcopy(authority['initial']['client1'])
            authority['afterHost']['milk'] += .05
            self.assertTrue(self.write(root, selection, authority, clients)['issues'])
            selection, authority, clients = fixture('stop')
            authority['stopSent']['client1'] = copy.deepcopy(authority['initial']['client1'])
            authority['stopSent']['milk'] += .1
            self.assertTrue(self.write(root, selection, authority, clients)['issues'])

    def test_feed_receipt_requires_cow_effect_with_the_food_consumption(self):
        with tempfile.TemporaryDirectory() as temporary:
            selection, authority, clients = fixture('feed')
            authority['afterHost']['cowHunger'] = authority['guestFirst']['cowHunger']
            self.assertTrue(self.write(Path(temporary), selection, authority, clients)['issues'])

    def test_late_join_requires_host_native_body_on_return_and_allows_online_id_reuse(self):
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            selection, authority, clients = fixture('late')
            authority['connection']['oldActor'] = authority['connection']['newActor']
            self.assertEqual(self.write(root, selection, authority, clients)['issues'], [])
            authority['connection']['hostClientAtJoin']['active'] = False
            clients['client1']['atGuestJoin']['active'] = False
            self.assertTrue(self.write(root, selection, authority, clients)['issues'])

    def test_only_late_selects_second_guest_native_start(self):
        from queue_checks.report import window_size_evidence

        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            start = '[QUEUE_TEST] WINDOW_SIZE width=1600 height=900\n'
            (root/'client1-launch.log').write_text(start)
            (root/'client2-launch.log').write_text(start*2)
            selection, _, _ = fixture('late')
            selection['window_size'] = [1600, 900]
            self.assertEqual(window_size_evidence(root, selection)['issues'], [])
            selection['options']['milk_peer_variant'] = 'full'
            self.assertTrue(window_size_evidence(root, selection)['issues'])

    def test_late_guest_renews_preflight_only_after_owned_native_exit_and_connect(self):
        from queue_checks.preflight import ClientPreflight, PREFIX

        token, roles = 'a' * 32, ['client1', 'client2']
        complete = adapter.PREFIX + 'COMPLETE ' + json.dumps(dict(cases=[adapter.MILK_PEER_CASE])) + '\n'
        leaving = '[MOD_TOOL_RESTORATION] MILK_PEER_NATIVE_EXIT client2\n'
        joining = '[MOD_TOOL_RESTORATION] MILK_PEER_NATIVE_RECONNECT client2\n'

        def receipt(role, event, **fields):
            return PREFIX + json.dumps(dict(role=role, event=event, token=token, **fields)) + '\n'

        def setup(role):
            return receipt(role, 'setup-started', paused=False) + receipt(role, 'setup-ready')

        for variant in ('late', 'full'):
            with self.subTest(variant=variant), tempfile.TemporaryDirectory() as temporary:
                root = Path(temporary)
                for role in roles:
                    (root/role/'Lua').mkdir(parents=True)
                runtime = dict(roles={role: dict(cache=str(root/role)) for role in roles}, fixture=dict(preflight=dict(
                    version=2, token=token, roles=roles, setup_timeout_seconds=120)))
                selection, _, _ = fixture(variant)
                monitor = ClientPreflight(root, runtime, selection)
                logs = {role: receipt(role, 'ready') for role in roles}
                monitor.check(logs, {})
                for role in roles:
                    logs[role] += setup(role)
                self.assertTrue(monitor.check(logs, {}))
                if variant == 'full':
                    self.assertTrue(monitor.check(dict(logs, client2=logs['client2']+complete), {}))
                restart = receipt('client2', 'ready') + setup('client2')
                invalid_rejoins = [joining+restart, restart+complete]
                if variant == 'late':
                    invalid_rejoins.append(leaving+joining+complete)
                for invalid in invalid_rejoins:
                    with self.assertRaises(RuntimeError):
                        monitor.check(dict(logs, client2=logs['client2']+invalid), {})
                resumed = dict(logs, client2=logs['client2']+leaving+joining+restart+complete)
                if variant == 'late':
                    execution = {}
                    self.assertTrue(monitor.check(resumed, execution))
                    self.assertIn('setup-ready', execution['preflight']['rejoin']['client2'])
                else:
                    with self.assertRaises(RuntimeError):
                        monitor.check(resumed, {})

    def test_selection_rejects_nonmatching_mode_and_no_guest(self):
        s,_,_=fixture()
        for change in (dict(clients=1),dict(kind='sp'),dict(options=dict(mp_host=True,milk_peer_variant='other')),
                       dict(options=dict(mp_host=True,milk_peer_variant='full',queue_editor_enabled=False))):
            with self.assertRaises(ValueError):
                adapter.validate(dict(s,**change))


class InitialPeerJoinTests(unittest.TestCase):
    source = Path(__file__).resolve().parent / 'native_queue/mod-tool-restoration'

    def test_server_waits_for_both_loaders_and_keeps_real_placement_deadline(self):
        lua = LuaRuntime()
        lua.execute("""
            now, sent, errors, snapshots = 0, {}, {}, 0
            Events={OnClientCommand={Add=function(f) join=f end},OnTick={Add=function(f) tick=f end}}
            function isServer() return true end
            function getTimestampMs() return now end
            function print(line) errors[#errors+1]=line end
            function sendServerCommand(player,module,command,args)
                sent[player:getUsername()]={module=module,command=command,args=args}
            end
            package.loaded.QueueTestSelection={cases={'animal-milk-peers'}}
            package.loaded.QueueAnimalMilkPeers={
                module='AnimalMilkPeers',
                raw=function(event,value) assert(event=='MILK_PEER_DIAGNOSTIC'); diagnostic=value end,
                snapshot=function(state) snapshots=snapshots+1; error('snapshot before fixture setup') end,
            }
            package.loaded.QueueEnergyPlacement={target=function(args) return args end}
        """)
        lua.execute((self.source / 'server/QueueAnimalMilkPeerServer.lua').read_text())
        lua.execute("""
            local function player(name) return {getUsername=function() return name end} end
            now=120000; tick()
            assert(#errors==0 and snapshots==0 and next(sent)==nil)
            join('AnimalMilkPeers','Join',player('client1'),{origin={x=10,y=20,z=0}})
            now=240000; tick()
            assert(#errors==0 and snapshots==0 and next(sent)==nil)
            join('AnimalMilkPeers','Join',player('client2'),{origin=false})
            assert(sent.client1.command=='Place' and sent.client1.args.x==10)
            assert(sent.client2.command=='Place' and sent.client2.args.x==12)
            now=329999; tick()
            assert(#errors==0)
            now=330000; tick(); tick()
            assert(#errors==1 and snapshots==0 and errors[1]:find('placing peer fixture timed out'))
            assert(diagnostic.phase=='placing' and diagnostic.snapshot==false
                and diagnostic.joined.client1 and diagnostic.joined.client2)
        """)

    def test_first_client_waits_for_partner_in_both_animal_fixtures(self):
        for case, file, module in (
                ('animal-milk-peers', 'QueueAnimalMilkPeerClient.lua', 'AnimalMilkPeers'),
                ('animal-care-peers', 'QueueAnimalPeerClient.lua', 'AnimalCarePeers')):
            with self.subTest(case=case):
                lua = LuaRuntime()
                lua.globals().case = case
                lua.globals().moduleName = module
                lua.execute("""
                    now, sent, errors=0, {}, {}
                    local player={
                        getUsername=function() return 'client1' end, setGodMod=function() end,
                        setGhostMode=function() end, setAutoDrink=function() end,
                        isTimedActionInstant=function() return false end, getModData=function() return {} end,
                    }
                    local option={getValue=function() return true end, setValue=function() end}
                    function getPlayer() return player end
                    function getTimestampMs() return now end
                    function isClient() return true end
                    function print(line) errors[#errors+1]=line end
                    function sendClientCommand(module,command,args)
                        sent[#sent+1]=command; assert(module==moduleName)
                    end
                    function getCell() return {getGridSquare=function()
                        return {isFree=function() return true end, getRoom=function() return nil end}
                    end} end
                    Events={OnServerCommand={Add=function(f) receive=f end}}
                    ISTimedActionQueue={getTimedActionQueue=function() return {} end}
                    PZAPI={ModOptions={getOptions=function() return {getOption=function() return option end} end}}
                    PZSurvivorToolkit={Settings={actionQueue=function() return true end,
                                                automaticRestoration=function() return true end}}
                    package.loaded.QueueTestSelection={cases={case},mode='toolkit'}
                    package.loaded.QueueAnimalMilkPeers={module=moduleName,variant='full'}
                    package.loaded.QueueAnimalRestoration={}
                    package.loaded.QueueHealthEvents={}
                    package.loaded.QueueEnergyPlacement={
                        choose=function(player,accept)
                            local point={x=10,y=20,z=0}
                            assert(not accept or accept(point)); return point
                        end,
                        beginCentered=function() return {} end, poll=function() return nil end,
                    }
                    package.loaded.QueuePreflight={onGameStart=function(_,f) start=f end,
                                                   onTick=function(_,f) tick=f end}
                    package.loaded['ISUI/Animal/ISAnimalContextMenu']=true
                    package.loaded['PZSurvivorToolkit/ActionQueuePanel']=true
                    package.loaded['ISUI/ISInventoryPaneContextMenu']=true
                """)
                lua.execute((self.source / 'client' / file).read_text())
                lua.execute("""
                    start(); tick()
                    assert(#sent==1 and sent[1]=='Join')
                    now=120000; tick()
                    assert(#errors==0 and #sent==1)
                    receive(moduleName,'Place',{x=10,y=20,z=0})
                    now=209999; tick()
                    assert(#errors==0)
                    now=210000; tick(); tick()
                    assert(#errors==1 and errors[1]:find('placing') and errors[1]:find('timed? ?out'))
                """)


if __name__ == '__main__':
    unittest.main()
