"""Verified gear and physical teardown must belong to the same native run."""
import json
from pathlib import Path
import tempfile
import unittest

from tests.test_queue_wring_partial import a, event, fixtures, raw, verifier
from queue_checks.case_stages import PREFIX

TOKEN = '1c' * 16


def stage(case, name, status='started', **extra):
    return PREFIX + json.dumps(dict(suite='wring-clothing', role='client1', case=case, stage=name,
                                    status=status, token=TOKEN, **extra))


def closed_case(kind='sp', next_case=None, blocked=False):
    row, selection, ids, verified = fixtures.evidence(kind, 'toolkit', 'root')
    cases = ['root'] + ([next_case] if next_case else [])
    selection.update(suite='wring-clothing', clients=1, cases=cases)
    gear = dict(worn=[dict(slot='base:shirt', id=97, type='Base.Shirt')], primary=False, secondary=False)
    ids.update(token=TOKEN, ordinal=1, initialEquipment=gear)
    disposal = dict(token=TOKEN, ordinal=1, clothes={k: v['id'] for k, v in ids['items'].items()},
                    case='root', source=ids['source'], before=gear, after=gear)
    local = dict(disposal, blocked=blocked, queueIdle=True)
    row.update(suite='wring-clothing', event='case', id='root', actor='client1', kind=kind, mode='toolkit',
               ids=ids, cleanup=dict(client=local, server=disposal))
    client = [stage('root', 'setup'), event(dict(suite='wring-clothing', event='setup', cases=cases,
              queueEnabled=True, adapterInstalled=True, nativeDurations=True)),
              raw('CLIENT_PLACEMENT', dict(case='root', proof=row['clientPlacement']))]
    authority = client if kind == 'sp' else []
    authority.append(raw('PREPARED', ids))
    client.append(stage('root', 'gameplay'))
    authority.append(raw('VERIFIED', verified))
    client.append(stage('root', 'cleanup'))
    authority.append(raw('CLEANED', disposal))
    client.extend([raw('CLIENT_CLEANED', local), stage('root', 'cleanup', 'passed'), event(row)])
    if next_case:
        client.append(stage(next_case, 'setup'))
    else:
        client.extend([event(dict(suite='wring-clothing', event='complete', cases=cases,
                             performed=1, failed=0, skipped=0)), raw('COMPLETE', dict(cases=cases))])
    return selection, client, authority


def check(selection, client, authority):
    with tempfile.TemporaryDirectory() as temporary:
        root = Path(temporary)
        (root / 'runtime.json').write_text(json.dumps(dict(fixture=dict(
            preflight=dict(token=TOKEN), case_stages=dict(version=1)))))
        (root / 'client1-launch.log').write_text('\n'.join(client) + '\n')
        if selection['kind'] == 'mp':
            (root / 'server-launch.log').write_text('\n'.join(authority) + '\n')
        return verifier.verify(root, selection, {})


class WringCleanupTests(unittest.TestCase):
    def test_completed_and_interrupted_banks_keep_their_actual_status(self):
        for kind in ('sp', 'mp'):
            for following in (None, 'worn'):
                selection, client, authority = closed_case(kind, following)
                result = check(selection, client, authority)
                self.assertEqual(bool(following), bool(result['issues']), result['issues'])
                prefix = result['evidence']['completedPrefix']
                self.assertEqual(['root'], prefix['cases'])
                self.assertEqual(dict(token=TOKEN, ordinal=1, blocked=False), prefix['boundaries'][0]['disposal'])
                if following:
                    authority.append(raw('PREPARED', dict(fixtures.evidence(kind, case=following)[2],
                                                          token=TOKEN, ordinal=2)))
                    # The second producer reused every retired garment ID.
                    self.assert_rejected((selection, client, authority))
                else:
                    del client[-2:]
                    observed = check(selection, client, authority)
                    self.assertTrue(observed['issues'])
                    self.assertEqual(['root'], observed['evidence']['completedPrefix']['cases'])

    def assert_rejected(self, capture):
        result = check(*capture)
        self.assertTrue(result['issues'])
        self.assertFalse(result['evidence']['completedPrefix']['cases'])

    def test_later_prepare_must_not_reequip_a_retired_item(self):
        for kind in ('sp', 'mp'):
            selection, client, authority = closed_case(kind, 'worn')
            ids = fixtures.evidence(kind, case='worn')[2]
            for item in ids['items'].values():
                item['id'] += 100
            ids.update(ordinal=2, token=TOKEN, initialEquipment=dict(
                worn=[], primary=dict(id=11, type='Base.Socks_Ankle'), secondary=False))
            client.append(raw('CLIENT_PLACEMENT', dict(case='worn', proof=ids['placementProof'])))
            authority.append(raw('PREPARED', ids))
            self.assert_rejected((selection, client, authority))
            ids['initialEquipment']['primary'] = False
            authority[-1] = raw('PREPARED', ids)
            self.assertEqual(['root'], check(selection, client, authority)['evidence']['completedPrefix']['cases'])

    def test_both_ordered_raw_receipts_and_the_completed_stage_are_required(self):
        for kind in ('sp', 'mp'):
            for marker in (a.PREFIX + 'CLEANED ', a.PREFIX + 'CLIENT_CLEANED ', PREFIX):
                for mutation in ('missing', 'duplicate', 'premature', 'foreign-token'):
                    with self.subTest(kind=kind, marker=marker, mutation=mutation):
                        selection, client, authority = closed_case(kind)
                        lines = authority if marker == a.PREFIX + 'CLEANED ' else client
                        offset = max(i for i, line in enumerate(lines) if line.startswith(marker))
                        if mutation == 'missing': lines.pop(offset)
                        elif mutation == 'duplicate': lines.insert(offset, lines[offset])
                        elif mutation == 'premature': lines.insert(1, lines.pop(offset))
                        else: lines[offset] = lines[offset].replace(TOKEN, 'ff' * 16)
                        self.assert_rejected((selection, client, authority))

    def test_matching_raw_and_summary_receipts_cannot_substitute_other_gear_or_items(self):
        for change in (lambda row: row['clothes'].update(target=98),
                       lambda row: row['after']['worn'].clear(),
                       lambda row: row['before'].update(primary=dict(id=10, type='Base.Socks_Ankle')),
                       lambda row: row.update(ordinal=True),
                       lambda row: row['after'].update(secondary=0),
                       lambda row: row.update(token='00' * 16),
                       lambda row: row['source'].update(bag=27)):
            selection, client, authority = closed_case('mp')
            offset = next(i for i, line in enumerate(client) if '"event": "case"' in line)
            event_row = json.loads(client[offset].split(' ', 1)[1])
            for role, lines, marker in [('client', client, 'CLIENT_CLEANED'), ('server', authority, 'CLEANED')]:
                receipt = event_row['cleanup'][role]
                change(receipt)
                pos = next(i for i, line in enumerate(lines) if line.startswith(a.PREFIX + marker + ' '))
                lines[pos] = raw(marker, receipt)
            client[offset] = event(event_row)
            self.assert_rejected((selection, client, authority))

    def test_an_observed_blocked_return_remains_visible_to_retry_selection(self):
        result = check(*closed_case('mp', blocked=True))
        self.assertTrue(result['evidence']['completedPrefix']['boundaries'][0]['disposal']['blocked'])
