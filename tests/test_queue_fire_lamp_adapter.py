"""Lamp receipts reject fictitious conversion, cleanup and native output identity."""
import copy
import json
from pathlib import Path
import sys
import tempfile
import unittest

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / 'tools'))
from queue_checks.adapters import fire, fire_lamp as L
from queue_checks.adapters.razor_restoration import MODS
from tests.test_queue_fire_adapter import trial_placement


def evidence(case, kind='sp'):
    battery, stop = case == 'lamp-battery-control', case == 'lamp-modify-stop'
    prep = dict(case=case, trial=1, editor=case != 'lamp-modify-editor-off', actionType='ISLightActions',
                nativeDuration=60 if battery else 300, sprite='lighting_indoor_01_8', objectIndex=3, resources=[])
    if battery:
        prep.update(installedPower=.02800000086426735, batteryMaxUses=142)
    for n, (role, name) in enumerate(L.roles(case)):
        prep[role] = 100+n
        prep['resources'].append(dict(role=role, kind=name, id=100+n, condition=100, initialUses=4 if role == 'battery' else 0))
    outputs = [dict(id=200, kind='Base.Battery', condition=100, uses=3)] if battery else []
    def snap(stage):
        initial = stage == 'before'
        effect = stage in ('effect', 'insert-effect')
        value = dict(lamp=dict(objectIndex=3, sprite=prep['sprite'], canModify=True,
                        useBattery=battery or not initial and not stop, hasBattery=stage == 'insert-effect',
                        power=prep['installedPower'] if stage == 'insert-effect' else 0, bulb='Base.LightBulb'),
                     resources=[], outputs=copy.deepcopy(outputs) if battery and stage not in ('before', 'insert-effect') else [],
                     bagWorn=True, primary=prep['driver'] if not battery and not initial and (effect or stop) else prep['oldPrimary'],
                     secondary=(False if effect else prep['scrap']) if not battery and not initial and (effect or stop) else prep['oldSecondary'],
                     tailRead=stage == 'after' and not stop)
        for entry in prep['resources']:
            role = entry['role']
            spent = not initial and (role == 'battery' or role == 'scrap' and not stop)
            location = ('absent' if spent else 'bag' if role in ('driver', 'scrap', 'battery') and
                        (initial or role == 'driver' and not effect and not stop) else 'root')
            value['resources'].append(dict(id=entry['id'], kind=entry['kind'], count=0 if spent else 1,
                location=location, condition=False if spent else 100, uses=0 if spent else entry['initialUses']))
        return value
    prep['baseline'] = snap('before')
    receipt = dict(case=case, trial=1, before=snap('before'), after=snap('after'), authority=True)
    restore = 0 if battery or stop else 2
    result = dict(id=case, trial=1, status='passed', actionType='ISLightActions', nativeDuration=prep['nativeDuration'],
        editor=prep['editor'], menu=True, noWalk=True, noP4=True, tailProgress=not stop, authorityVerified=True,
        pickupCount=1 if battery else 2, equipCount=0 if battery else 2, restoreCount=restore,
        returnCount=0 if battery or stop else 1, cleanupBeforeTail=not stop and not battery,
        before=snap('before'), after=snap('after'), tailSnapshot=False if stop else snap('tail'),
        stopDelta=.01 if stop else False, stopSnapshot=snap('after') if stop else False, profiles=[], boundaries=[])
    modes = ['AddBattery', 'RemoveBattery'] if battery else ['ModifyLamp']
    for mode in modes:
        result['profiles'].append(dict(mode=mode, input=prep['battery'] if mode == 'AddBattery' else False if battery else prep['scrap'],
             progress=True, authorityCompletion=dict(transaction=1, kind='ISLightActions', token='12345678-1234-1234-1234-123456789abc',
               completed=True, nativeRemoved=True) if kind == 'mp' and not stop else False,
             bodyEffect=snap('insert-effect' if mode == 'AddBattery' else 'tail' if battery else 'effect') if kind == 'sp' and not stop else False))
        if not stop:
            result['boundaries'].extend(dict(mode=mode, phase=phase, succeeded=True) for phase in
                                        (['perform'] if kind == 'mp' else ['perform', 'complete']))
    diagnostic = '[FIRE_TEST] LAMP_DIAG ' + json.dumps(dict(case=case, trial=1, restoreCount=restore, returnCount=result['returnCount']))
    selection = dict(kind=kind, mode='toolkit', cases=[case], mods=list(MODS), options={'mp_host': kind == 'mp'})
    return selection, result, [prep], [receipt], diagnostic, ''


def verify(args):
    return L.verify_case(args[1]['id'], *args)[0]


class LampVerifierTests(unittest.TestCase):
    def test_exact_native_profiles(self):
        for case in L.CASES:
            for kind in ('sp', 'mp'):
                with self.subTest(case=case, kind=kind):
                    args = evidence(case, kind)
                    L.validate(args[0])
                    self.assertEqual(verify(args), [])

    def test_conversion_requires_exact_debit_and_pre_reader_cleanup(self):
        for mutation in ('unspent', 'wrong-scrap', 'wrong-driver', 'unconverted', 'nested-driver', 'wrong-grip', 'tail-before-return', 'host-incomplete', 'native-present'):
            args = list(evidence('lamp-modify', 'mp'))
            result = args[1]
            if mutation == 'unspent': result['after']['resources'][2]['count'] = 1
            elif mutation == 'wrong-scrap': result['profiles'][0]['input'] = 999
            elif mutation == 'wrong-driver': result['after']['resources'][1]['id'] = 999
            elif mutation == 'unconverted': result['after']['lamp']['useBattery'] = False
            elif mutation == 'nested-driver': result['after']['resources'][1]['location'] = 'root'
            elif mutation == 'wrong-grip': result['after']['secondary'] = result['before']['primary']
            elif mutation == 'tail-before-return': result['tailSnapshot']['resources'][1]['location'] = 'root'
            elif mutation == 'host-incomplete': result['profiles'][0]['authorityCompletion'] = False
            else: result['profiles'][0]['authorityCompletion']['nativeRemoved'] = False
            with self.subTest(mutation=mutation): self.assertTrue(verify(args))

    def test_stop_cannot_spend_or_restore_and_control_cannot_preserve_input(self):
        for mutation in ('debit', 'return', 'grip', 'completed', 'reader'):
            args = list(evidence('lamp-modify-stop'))
            if mutation == 'debit': args[1]['after']['resources'][2]['count'] = 0
            elif mutation == 'return': args[1]['returnCount'] = 1
            elif mutation == 'grip': args[1]['stopSnapshot']['primary'] = args[2][0]['oldPrimary']
            elif mutation == 'completed': args[1]['boundaries'] = [dict(mode='ModifyLamp', phase='perform', succeeded=True)]
            else: args[1]['tailProgress'] = True
            with self.subTest(mutation=mutation): self.assertTrue(verify(args))
        for mutation in ('identity', 'charge', 'input', 'grip'):
            args = list(evidence('lamp-battery-control', 'mp'))
            if mutation == 'identity': args[1]['after']['outputs'][0]['id'] = args[2][0]['battery']
            elif mutation == 'charge': args[1]['after']['outputs'][0]['uses'] = 4
            elif mutation == 'input': args[1]['after']['resources'][1]['count'] = 1
            else: args[1]['after']['primary'] = False
            with self.subTest(mutation=mutation): self.assertTrue(verify(args))

    def test_full_fire_report_binds_placement_and_authority(self):
        for case in L.CASES:
            for kind in ('sp', 'mp'):
                selection, result, preparations, receipts, diagnostic, _ = evidence(case, kind)
                selection.update(suite='fire', clients=1, languages=['EN'])
                target = dict(x=19, y=30, z=0)
                preparations[0].update(placement=target, x=20, y=30, z=0)
                local, remote, admission = trial_placement(case, 1, target, kind)
                client, server = [], []
                def emit(marker, row, authority=False):
                    (server if authority and kind == 'mp' else client).append(marker + json.dumps(row))
                context = dict(suite='fire', kind=kind, mode='toolkit', actor='client1')
                emit('[QUEUE_CHECK] ', dict(context, event='setup', cases=[case], expected=1, queueEnabled=True, nativeDurations=True))
                emit('[FIRE_TEST] CLIENT_PLACEMENT ', local)
                emit('[FIRE_TEST] AUTHORITY_PLACEMENT ', remote, True)
                emit('[FIRE_TEST] PREPARED ', preparations[0], True)
                emit('[FIRE_TEST] ADMITTED ', admission)
                emit('[FIRE_TEST] AUTHORITY ', receipts[0], True)
                client.append(diagnostic)
                emit('[QUEUE_CHECK] ', dict(result, **context, event='case'))
                emit('[QUEUE_CHECK] ', dict(context, event='complete', cases=[case], expected=1, performed=1, failed=0, skipped=0))
                with self.subTest(case=case, kind=kind), tempfile.TemporaryDirectory() as tmp:
                    root = Path(tmp)
                    (root/'client1-launch.log').write_text('\n'.join(client))
                    (root/'server-launch.log').write_text('\n'.join(server))
                    self.assertEqual(fire.verify(root, selection, {})['issues'], [])

    def test_profile_requires_pack_without_p4_and_menu_host(self):
        selection = evidence('lamp-modify')[0]
        for profile in (dict(selection, mode='native'), dict(selection, mods=MODS+['P4TidyUpMeister']), dict(selection, kind='mp', options={})):
            with self.assertRaises(ValueError): L.validate(profile)
