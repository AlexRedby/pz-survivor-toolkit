"""Reject incorrect final-bank receipts; schema doubles are not native evidence."""
import copy
import json
from pathlib import Path
import sys
import tempfile
import unittest

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / 'tools'))
from queue_checks.adapters import mod_tool_restoration as adapter
from queue_checks.adapters import mod_tool_restoration_verifier as verifier
from tests.test_queue_consumable_restoration import compost_receipt

PROJECT = Path(__file__).resolve().parents[1]


def selection(case, *, delayed=False):
    return dict(suite=adapter.SUITE, cases=[case], kind='mp', mode='toolkit', clients=1,
                languages=['EN'], mods=list(adapter.MODS),
                options=dict(mp_host=True, compost_confirmation_delay=delayed))


def move(item, source, destination):
    return dict(itemId=item, source=source, destination=destination, nativeRef='native-' + str(item),
                performed=True, startedSourceCount=1, startedDestinationCount=0,
                finishSourceCount=0, finishDestinationCount=1, progress=False)


def compost_bank_receipt():
    ids, final = compost_receipt()
    after = {key: copy.deepcopy(value) for key, value in final.items() if key != 'authority'}
    held = dict(case='compost', inputId=1, outputId=5, actor=7, capturedAt=100,
                container='root', nativeCompleteSource='/native/ISGetCompost.lua')
    observed = dict(case='compost', inputId=1, outputId=5, container='root', tailStarted=False, nativeCompleted=True)
    released = dict(case='compost', inputId=1, outputId=5, actor=7, capturedAt=100,
                    releasedAt=1100, bindingRestored=True, observed=observed)
    row = dict(case='compost', producer='ISWorldObjectContextMenu.onGetCompost',
               bodyType='PZSurvivorToolkitCollectCompost', bodyItemId=1, inputId=1,
               before=ids['baseline'], after=after, authority=final, editor=True, editorTicks=2,
               bodyProgress=True, tailProgress=True, bodyDuration=50, actions=[dict(type='PZSurvivorToolkitCollectCompost')],
               diagnostics=dict(blocked=[], transfers=[move(1, 'bag', 'root'), move(5, 'root', 'bag')]),
               compostDelay=dict(milliseconds=1000, held=held, released=released, observed=True,
                   delivered=dict(inputId=1, outputId=5, actor=7, at=1110),
                   samples=[dict(at=500, outputId=5, container='root', tailStarted=False,
                                 bodyGone=True, nativeDrained=True, performed=True, nativeRef='actual-native')]))
    return ids, final, row


def run_receipt(ids, final, row, plan, *, legacy=(), held=None, released=None):
    def line(event, value): return verifier.PREFIX + event + ' ' + json.dumps(value) + '\n'
    owner = ''.join(line('LEGACY_PROFILE', value) for value in legacy)
    owner += line('EVIDENCE', row) + line('COMPLETE', dict(cases=plan['cases']))
    server = line('PREPARED', ids) + line('AUTHORITY', final)
    if held is not None: server += line('COMPOST_HELD', held)
    if released is not None: server += line('COMPOST_RELEASED', released)
    with tempfile.TemporaryDirectory() as root:
        Path(root, 'client1-launch.log').write_text(owner)
        Path(root, 'server-launch.log').write_text(server)
        return verifier.verify(root, plan, {})


class ReleaseAcceptanceChecks(unittest.TestCase):
    def test_portable_bank_selection_sources_and_full_pack_match_shipped_ini(self):
        plan = json.loads((PROJECT / 'tests/native_queue/plans/p4-release-acceptance.example.json').read_text())
        shipped = next(line[5:].split(';') for line in (PROJECT / 'SurvivorQoL-selected.ini').read_text().splitlines() if line.startswith('Mods='))
        self.assertEqual(shipped, adapter.MODS)
        self.assertNotIn('P4TidyUpMeister', shipped)
        for job in plan['jobs']:
            selected = selection('compost'); selected.update(kind=job['kind'], cases=job['case'].split(','))
            selected['options'] = dict(plan['options'], **job['options'])
            adapter.validate(selected)
            self.assertTrue(all(path.is_file() for path in adapter.sources(PROJECT, selected)))
            self.assertIn('P4TidyUpMeister|ForceReequip|true', adapter.mode_mod_options(selected))

    def test_delay_requires_menu_host_compost_and_boolean_options(self):
        for mutate in (lambda s: s.update(kind='sp'), lambda s: s.update(cases=['towel-stop']),
                       lambda s: s['options'].update(compost_confirmation_delay=1),
                       lambda s: s['options'].update(legacy_force_reequip=1)):
            plan = selection('compost', delayed=True); mutate(plan)
            with self.assertRaises(ValueError): adapter.validate(plan)

    def test_compost_requires_paid_new_output_and_real_delayed_confirmation(self):
        ids, final, row = compost_bank_receipt(); plan = selection('compost', delayed=True)
        def check(value, *, authority_held=True):
            delay = value.get('compostDelay', {})
            return run_receipt(ids, final, value, plan,
                held=delay.get('held') if authority_held else None, released=delay.get('released'))['issues']
        self.assertEqual([], check(row))
        self.assertTrue(check(row, authority_held=False))
        for mutate in (lambda r: r.pop('compostDelay'),
                       lambda r: r['compostDelay']['held'].update(outputId=2),
                       lambda r: r['compostDelay']['released'].update(releasedAt=1099),
                       lambda r: r['compostDelay']['released'].update(bindingRestored=False),
                       lambda r: r['compostDelay']['released']['observed'].update(nativeCompleted=False),
                       lambda r: r['compostDelay']['delivered'].update(outputId=2),
                       lambda r: r['compostDelay']['samples'][0].update(tailStarted=True),
                       lambda r: r['compostDelay']['samples'][0].update(container='bag'),
                       lambda r: r['compostDelay']['samples'][0].update(performed=False),
                       lambda r: r['diagnostics']['transfers'][1].update(itemId=2),
                       lambda r: r['diagnostics']['transfers'][1].update(finishDestinationCount=0),
                       lambda r: r['after']['items'][-1].update(id=2)):
            value = copy.deepcopy(row); mutate(value)
            self.assertTrue(check(value))

    def test_legacy_profile_requires_one_actual_migration_witness(self):
        ids, final, row = compost_bank_receipt()
        row.pop('compostDelay')
        plan = selection(ids['case'])
        plan['options']['legacy_force_reequip'] = True
        witness = dict(contextMenu=False, forceOptionRegistered=False)
        self.assertEqual([], run_receipt(ids, final, row, plan, legacy=[witness])['issues'])
        for legacy in ([], [witness, witness], [dict(witness, forceOptionRegistered=True)]):
            self.assertTrue(run_receipt(ids, final, row, plan, legacy=legacy)['issues'])
