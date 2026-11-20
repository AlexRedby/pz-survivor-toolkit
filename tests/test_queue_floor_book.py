"""R06 verifier rejects identity, pose, ownership, range and authority substitutions."""
import copy
import json
from pathlib import Path
import sys
import tempfile
import unittest

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / 'tools'))
from queue_checks.adapters import floor_book as a


def selection(kind='sp', editor=True):
    return dict(suite=a.SUITE, cases=list(a.CASES), kind=kind, mode='toolkit', clients=1,
                languages=['EN'], mods=list(a.MODS), options=dict(queue_editor_enabled=editor, mp_host=kind == 'mp'))


def evidence(case='return-success', kind='sp', editor=True):
    ids = dict(case=case, actor=7, placement=dict(x=100, y=200, z=0), escape=dict(x=105, y=205, z=0), items={})
    baseline = dict(case=case, actor=7, primary=False, secondary=False,
                    position=dict(x=100.5, y=200.5, z=0), items={})
    for n, name in enumerate(('front', 'decoy', 'tail'), 11):
        typ = 'Base.BookCooking1' if name == 'tail' else 'Base.BookCarpentry1'
        initial = 0 if name == 'decoy' else 198
        ids['items'][name] = dict(id=n, type=typ, x=100, y=200, z=0, total=200, initial=initial)
        pose = False if name == 'tail' else dict(x=100, y=200, z=0, offX=.23 if name == 'front' else .76,
                                               offY=.34, offZ=0, rx=23 if name == 'front' and case == 'return-success' else 0,
                                               ry=17 if name == 'front' and case == 'return-success' else 0,
                                               rz=37 if name == 'front' else 149, extended=name == 'front', ignoreRemove=name == 'decoy')
        if name == 'front' and case == 'return-success': pose['offX'] = 0
        baseline['items'][name] = dict(id=n, type=typ, root=name == 'tail', pose=pose,
                                      condition=10, count=1, favorite=False, pages=initial,
                                      characterPages=False if name == 'decoy' else initial, total=200)
    ids['baseline'] = copy.deepcopy(baseline)
    borrowed = copy.deepcopy(baseline)
    borrowed['items']['front'].update(root=True, pose=False)
    final = copy.deepcopy(baseline)
    for name in ('front', 'tail'):
        final['items'][name].update(pages=200, characterPages=200)
    if case == 'out-of-range':
        final['items']['front'].update(root=True, pose=False)
        final['position'].update(x=105.5, y=205.5)
    final['authority'] = kind == 'sp'
    borrowed_authority = dict(at=1, authority=True, snapshot=copy.deepcopy(borrowed))
    server = dict(copy.deepcopy(final), authority=True, borrowedAuthority=borrowed_authority)
    if kind == 'sp': final['borrowedAuthority'] = copy.deepcopy(borrowed_authority)
    actions = []
    for role, typ, name, token, at in [('pickup', 'ISInventoryTransferAction', 'front', 1, 1),
            ('front', 'ISReadABook', 'front', 1, 2),
            *([('walk', 'ISWalkToTimedAction', None, 1, 3)] if case == 'out-of-range' else
              [('returned', 'PZSurvivorToolkitReturnFloorBook', 'front', 1, 3)]),
            ('tail', 'ISReadABook', 'tail', 2, 4)]:
        actions.append(dict(role=role, type=typ, ref=role, token=token, itemId=ids['items'][name]['id'] if name else False,
                            allocated=True, started=True, progress=True, startedAt=at, duration=5, native='native-'+role,
                            events=[dict(boundary='finish', succeeded=True)]))
    tail = copy.deepcopy(final)
    tail.pop('authority')
    tail['items']['tail'].update(pages=198, characterPages=198)
    debts = [dict(itemId=11, state='blocked')] if case == 'out-of-range' else []
    ev = dict(producer='ISInventoryPaneContextMenu.readItem', queueIdle=True, callbacksUntouched=True,
              before=baseline, borrowed=dict(snapshot=borrowed), after=copy.deepcopy(final), actions=actions,
              frontRef='front', tailRef='tail', tailBoundary=dict(snapshot=tail), debts=debts,
              editor=[dict(boundary=b, option=editor, setting=editor) for b in
                      ('before-producer', 'native-admission', 'after-completion')])
    if case == 'out-of-range':
        ev['walk'] = dict(source='ISWalkToTimedAction:new/addAfter', after='front', ref='walk', duration=-1, target=ids['escape'])
    row = dict(case=case, ids=ids, client=final, server=server, evidence=ev)
    return row, ids, server


class FloorBookTests(unittest.TestCase):
    def test_selection_and_editor_modes(self):
        for kind in ('sp', 'mp'):
            for editor in (True, False):
                s = selection(kind, editor)
                a.validate(s)
                for case in a.CASES:
                    row, ids, server = evidence(case, kind, editor)
                    self.assertEqual(a.case_errors(row, ids, server, s), [])
        for mutate in (lambda s: s['mods'].append('P4TidyUpMeister'),
                       lambda s: s.update(clients=True),
                       lambda s: s['options'].update(queue_editor_enabled=0),
                       lambda s: s['options'].update(mp_host=False),
                       lambda s: s.update(cases=list(reversed(a.CASES)))):
            s = selection('mp'); mutate(s)
            with self.assertRaises(ValueError): a.validate(s)

    def test_rejects_ordinary_floor_identity_pose_and_retention_substitution(self):
        for case in a.CASES:
            mutations = [
                lambda r: r['client']['items']['front'].update(id=12),
                lambda r: r['client']['items']['front'].update(root=True, pose=False),
                lambda r: r['client']['items']['decoy'].update(condition=9),
                lambda r: r['evidence']['borrowed']['snapshot']['items']['front'].update(root=False),
                lambda r: r['client']['items']['tail'].update(pages=199),
                lambda r: r['evidence']['actions'][-1].update(token=1),
                lambda r: r['evidence']['actions'][-1].update(progress=False),
                lambda r: r['server'].update(authority=False),
                lambda r: r['server']['borrowedAuthority']['snapshot']['items']['front'].update(root=False),
                lambda r: r['evidence']['editor'][1].update(setting=False),
            ]
            if case == 'out-of-range':
                mutations[1] = lambda r: r['client']['position'].update(x=100.5, y=200.5)
                mutations += [lambda r: r['evidence'].update(debts=[dict(itemId=12, state='blocked')]),
                              lambda r: r['evidence']['actions'][2].update(started=False)]
            else:
                mutations += [lambda r: r['client']['items']['front']['pose'].update(rz=149),
                              lambda r: r['client']['items']['front']['pose'].update(rx=0),
                              lambda r: r['client']['items']['front']['pose'].update(offX=.5),
                              lambda r: r['client']['items']['front']['pose'].update(ignoreRemove=True),
                              lambda r: r['client']['items']['front']['pose'].update(extended=False)]
            for mutate in mutations:
                row, ids, server = evidence(case)
                mutate(row)
                self.assertTrue(a.case_errors(row, ids, server, selection()), mutate)

    def test_stock_sp_admission_before_complete_requires_physical_before_real_start(self):
        def trace():
            row, ids, server = evidence()
            ev = row['evidence']
            ev['tailBoundary']['snapshot']['items']['front'].update(root=True, pose=False)
            returned = next(value for value in ev['actions'] if value['role'] == 'returned')
            returned['events'] = [dict(boundary='finish', phase='complete', succeeded=True, at=3.5)]
            diagnostic = dict(case='return-success', role='returned', boundary='finish', phase='complete',
                succeeded=True, ref=returned['ref'], nativeRef=returned['native'], itemId=ids['items']['front']['id'],
                rootPresent=False, worldPresent=True, actorSame=True, queueSame=True, sourceSame=True,
                destinationSame=True, at=3.25)
            return row, ids, server, diagnostic
        row, ids, server, diagnostic = trace()
        self.assertTrue(a.case_errors(row, ids, server, selection()))
        self.assertEqual(a.case_errors(row, ids, server, selection(), [diagnostic]), [])
        for mutate in (lambda r, d: d.update(nativeRef='foreign'),
                       lambda r, d: d.update(itemId=12),
                       lambda r, d: d.update(rootPresent=True),
                       lambda r, d: d.update(worldPresent=False),
                       lambda r, d: d.update(actorSame=False),
                       lambda r, d: d.update(sourceSame=False),
                       lambda r, d: d.update(at=5),
                       lambda r, d: next(value for value in r['evidence']['actions'] if value['role'] == 'tail').update(startedAt=3)):
            row, ids, server, diagnostic = trace(); mutate(row, diagnostic)
            self.assertTrue(a.case_errors(row, ids, server, selection(), [diagnostic]))
        row, ids, server, diagnostic = trace()
        self.assertTrue(a.case_errors(row, ids, server, selection(), [diagnostic, diagnostic]))

    def test_missing_duplicate_or_client_authority_fails(self):
        for kind in ('sp', 'mp'):
            with tempfile.TemporaryDirectory() as tmp:
                root = Path(tmp); s = selection(kind)
                authority, client = '', ''
                for case in a.CASES:
                    row, ids, server = evidence(case, kind)
                    authority += a.PREFIX + 'PREPARED ' + json.dumps(ids) + '\n'
                    authority += a.PREFIX + 'VERIFIED ' + json.dumps(server) + '\n'
                    client += a.PREFIX + 'CASE ' + json.dumps(row) + '\n'
                    client += a.PREFIX + 'COMPLETE ' + json.dumps(dict(case=case)) + '\n'
                path = root / 'client1-launch.log'
                path.write_text(client + (authority if kind == 'sp' else ''))
                if kind == 'mp': (root / 'server-launch.log').write_text(authority)
                self.assertEqual(a.verify(root, s, {})['issues'], [])
                path.write_text(path.read_text() + a.PREFIX + 'COMPLETE {"case":"return-success"}\n')
                self.assertTrue(a.verify(root, s, {})['issues'])
                path.write_text(client + authority)
                if kind == 'mp': self.assertTrue(a.verify(root, s, {})['issues'])


if __name__ == '__main__':
    unittest.main()
