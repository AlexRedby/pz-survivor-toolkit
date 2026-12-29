import json
import tempfile
import unittest
from copy import deepcopy
from pathlib import Path

from tools.queue_checks.adapters import vehicle_part_restoration as adapter
from tools.queue_checks.adapters.vehicle_equip_repeat_verifier import check_capture, check_delivery


def receipts(editor, host, tail_lost=False):
    case = adapter.REPEATED_EQUIP
    types = dict(bag='Base.Bag_Military', paid='Base.Pen', wrench='Base.Wrench', tail='Base.Pencil')
    ids = {key: index for index, key in enumerate(types, 101)}
    baseline = dict(case=case, primary=False, secondary=False, exactPrimary=False,
                    items={key: dict(id=ids[key], type=kind, copies=1, source='root') for key, kind in types.items()})
    paid = deepcopy(baseline)
    paid['items']['paid']['source'] = 'bag'
    held = deepcopy(paid)
    held.update(primary=ids['wrench'], exactPrimary=True)
    final = deepcopy(held)
    if not tail_lost:
        final['items']['tail']['source'] = 'bag'

    def row(kind, key):
        return dict(type=kind, item=ids[key], constructor=kind + '.lua', events=[], wire=[], nativeEnd=False)

    def event(label, time, effect, **fields):
        return dict(event=label, time=time, effect=deepcopy(effect), **fields)

    def complete(start, effects, succeeded=True):
        before, performed, completed = effects
        return [event('perform-begin', start, before), event('perform-finish', start + 2, performed, succeeded=True),
                event('complete-begin', start + 2, performed), event('complete-finish', start + 3, completed, succeeded=succeeded)]

    before = row('ISInventoryTransferAction', 'paid')
    before['events'].append(event('admit', 1, baseline))
    first = row('ISEquipWeaponAction', 'wrench')
    first.update(primary=True, twoHands=False, events=[event('admit', 3, paid)])
    repeated = row('ISEquipWeaponAction', 'wrench')
    repeated.update(primary=True, twoHands=False)
    tail = row('ISInventoryTransferAction', 'tail')
    if host:
        def finish(row, start, effect):
            row['events'] += [event('perform-begin', start, effect), event('perform-finish', start + 1, effect, succeeded=True)]

        finish(before, 2, paid)
        first_wire = dict(token='bbbbbbbb-2222-3333-4444-555555555555', transaction=-8, player=8)
        first['wire'] = [dict(first_wire, state=state) for state in ('started', 'completed')]
        finish(first, 4, held)
        wire = dict(token='11111111-2222-3333-4444-555555555555', transaction=-7, player=8)
        repeated['wire'] = [dict(wire, state=state) for state in ('started', 'rejected')]
        repeated['events'] = [event('admit', 5, held)]
        if tail_lost:
            repeated['events'].append(event('stop-begin', 6, held))
        else:
            finish(repeated, 6, held)
            tail['events'].append(event('admit', 7, held))
            finish(tail, 8, final)
    else:
        before['events'] += complete(2, (baseline, paid, paid))
        first['events'] += complete(6, (paid, paid, held))
        repeated['events'] = [event('admit', 10, held) if editor else event('admit', 7, paid)]
        repeated['events'] += complete(11, (held, held, held), succeeded=False)
        if not tail_lost:
            tail['events'] = [event('admit', 12, held), *complete(15, (held, final, final))]
    seed = dict(case=case, ids=ids, baseline=baseline, player=8 if host else -1)
    observed = dict(case=case, editor=editor, baseline=deepcopy(baseline), after=deepcopy(final), authority=deepcopy(final),
                    order=['paid', 'first', 'repeatEquip', 'tail'], producer='ISWorldObjectContextMenu.lua',
                    rows=dict(paid=before, first=first, repeatEquip=repeated, tail=tail))
    return seed, observed, final, deepcopy(final)


class RepeatedEquipTests(unittest.TestCase):
    def test_refused_complete_distinguishes_delivered_and_lost_tail(self):
        for lost in (False, True):
            kind = 'unadmitted' if lost else 'delivered'
            result = check_capture(*receipts(True, False, tail_lost=lost), True, False)
            self.assertTrue(result['alreadyHeld'])
            self.assertFalse(result['callback'])
            self.assertFalse(result['interrupted'])
            self.assertEqual(result['tail'], {'client': kind, 'authority': kind})

    def test_host_rejection_and_tool_loss_remain_distinct(self):
        seed, observed, local, authority = receipts(True, True, tail_lost=True)
        authority['items']['wrench'].update(type=False, copies=0, source='missing')
        authority.update(primary=False, exactPrimary=False)
        observed['authority'] = deepcopy(authority)
        result = check_capture(seed, observed, local, authority, True, True)
        self.assertEqual(result['wire'], 'rejected')
        self.assertTrue(result['interrupted'])
        self.assertEqual(result['wrenchMissing'], {'client': False, 'authority': True})
        observed['rows']['repeatEquip']['wire'][-1]['transaction'] = 7
        with self.assertRaisesRegex(ValueError, 'Foreign Host terminal'):
            check_capture(seed, observed, local, authority, True, True)

    def test_missing_paid_predecessor_cannot_supply_a_capture(self):
        seed, observed, local, authority = receipts(True, False)
        observed['rows']['first']['events'][0]['effect']['items']['paid']['source'] = 'root'
        with self.assertRaisesRegex(ValueError, 'No paid preceding transfer'):
            check_capture(seed, observed, local, authority, True, False)

    def test_host_requires_separate_transactions_on_the_two_requests(self):
        for field in ('transaction', 'token'):
            with self.subTest(field=field):
                seed, obs, local, authority = receipts(True, True)
                for event in obs['rows']['repeatEquip']['wire']:
                    event[field] = obs['rows']['first']['wire'][0][field]
                with self.assertRaisesRegex(ValueError, 'reused'):
                    check_delivery(seed, obs, local, authority)

    def test_host_refusal_cannot_be_inferred_from_client_perform(self):
        for state in ('completed', 'canceled', None):
            with self.subTest(state=state):
                seed, obs, local, authority = receipts(False, True)
                wire = obs['rows']['repeatEquip']['wire']
                if state:
                    wire[-1]['state'] = state
                else:
                    wire.pop()
                with self.assertRaisesRegex(ValueError, 'reject only'):
                    check_delivery(seed, obs, local, authority)

    def test_host_rejects_lost_grip_or_tail_despite_a_successful_client_end(self):
        seed, obs, local, authority = receipts(True, True)
        obs['rows']['repeatEquip']['events'][1]['effect'].update(exactPrimary=False, primary=False)
        with self.assertRaisesRegex(ValueError, 'Wrong physical effect for repeatEquip'):
            check_delivery(seed, obs, local, authority)
        seed, obs, local, authority = receipts(True, True)
        authority['items']['tail']['source'] = 'root'
        with self.assertRaisesRegex(ValueError, 'both independent transfers'):
            check_delivery(seed, obs, local, authority)

    def test_missing_stop_receipt_is_unknown_without_a_completion_boundary(self):
        seed, observed, local, authority = receipts(True, True, tail_lost=True)
        observed['rows']['repeatEquip']['events'].pop()
        result = check_capture(seed, observed, local, authority, True, True)
        self.assertEqual(result['interrupted'], 'unobserved')
        self.assertEqual(result['wire'], 'rejected')
        self.assertEqual(result['tail']['authority'], 'unadmitted')

    def test_sp_requires_each_callback_once_and_excludes_stop(self):
        for label, message in [('perform-finish', 'replayed'), ('stop-begin', 'was stopped')]:
            with self.subTest(label=label):
                seed, observed, local, _ = receipts(False, False)
                events = observed['rows']['tail']['events']
                events.insert(3, dict(events[2], event=label))
                with self.assertRaisesRegex(ValueError, message):
                    check_delivery(seed, observed, local)

    def test_sp_only_the_repeated_complete_may_return_false(self):
        for name in ('paid', 'first', 'repeatEquip', 'tail'):
            with self.subTest(name=name):
                seed, observed, local, _ = receipts(False, False)
                observed['rows'][name]['events'][-1]['succeeded'] = name == 'repeatEquip'
                with self.assertRaisesRegex(ValueError, f'Wrong native complete result for {name}'):
                    check_delivery(seed, observed, local)

    def test_sp_requires_exact_wrench_at_both_repeat_complete_boundaries(self):
        for index in (-2, -1):
            with self.subTest(index=index):
                seed, observed, local, _ = receipts(False, False)
                repeat = observed['rows']['repeatEquip']['events'][index]
                repeat['effect'].update(exactPrimary=False, primary=False)
                with self.assertRaisesRegex(ValueError, 'Wrong physical effect for repeatEquip at complete-'):
                    check_delivery(seed, observed, local)

    def test_sp_requires_one_exact_transfer_at_the_native_effect(self):
        for name in ('paid', 'tail'):
            for change in (dict(copies=2), dict(source='root')):
                with self.subTest(name=name, change=change):
                    seed, observed, local, _ = receipts(False, False)
                    performed = observed['rows'][name]['events'][2]
                    performed['effect']['items'][name].update(change)
                    with self.assertRaisesRegex(ValueError, f'Wrong physical effect for {name} at perform-finish'):
                        check_delivery(seed, observed, local)

    def test_verdict_reads_the_authority_log(self):
        for kind in ('sp', 'mp'):
            for mode in ('native', 'toolkit'):
                with self.subTest(kind=kind, mode=mode), tempfile.TemporaryDirectory() as tmp:
                    case = adapter.REPEATED_EQUIP
                    selection = dict(cases=[case], kind=kind, clients=1, mode=mode, languages=['EN'], mods=adapter.MODS,
                                     options={'mp_host': True} if kind == 'mp' else {})
                    adapter.validate(selection)
                    seed, observed, local, authority = receipts(mode == 'toolkit', kind == 'mp')
                    encode = lambda **events: ''.join(f'{adapter.PREFIX}{key} {json.dumps(value)}\n' for key, value in events.items())
                    client_log = encode(LOCAL=local, EVIDENCE=observed, COMPLETE={'cases': [case]})
                    authority_log = encode(PREPARED=seed, AUTHORITY=authority)
                    (Path(tmp) / 'client1-launch.log').write_text(client_log + (authority_log if kind == 'sp' else ''))
                    (Path(tmp) / 'server-launch.log').write_text(authority_log if kind == 'mp' else '')
                    report = adapter.verify(tmp, selection, {})
                    self.assertEqual(report['issues'], [])
                    self.assertEqual(report['outcomes'][0]['status'], 'passed')
                    terminal = (dict(firstReceipt='completed', repeatReceipt='rejected', authorityMatched=True)
                                if kind == 'mp' else dict(repeatComplete=False))
                    self.assertEqual(report['outcomes'][0]['outcome'], dict(
                        effectsVerified=True, exactPrimary=True, repeatDeclined=True, tailDelivered=True, **terminal))

    def test_sp_lost_tail_is_reported_as_a_failure(self):
        seed, observed, local, authority = receipts(True, False, tail_lost=True)
        records = dict(PREPARED=seed, LOCAL=local, AUTHORITY=authority, EVIDENCE=observed,
                       COMPLETE={'cases': [adapter.REPEATED_EQUIP]})
        selection = dict(cases=[adapter.REPEATED_EQUIP], kind='sp', mode='toolkit')
        with tempfile.TemporaryDirectory() as tmp:
            log = ''.join(f'{adapter.PREFIX}{key} {json.dumps(value)}\n' for key, value in records.items())
            (Path(tmp) / 'client1-launch.log').write_text(log)
            report = adapter.verify(tmp, selection, {})
        self.assertEqual(report['outcomes'][0]['status'], 'failed')
        self.assertEqual(report['issues'], ['Independent tail transfer was not admitted after the repeated equip'])
        self.assertEqual(report['evidence']['result']['tail'], {'client': 'unadmitted', 'authority': 'unadmitted'})
