"""Receipt integrity and an optional isolated native Kahlua retransform check."""
import copy
import json
import os
from pathlib import Path
import subprocess
import sys
import tempfile
import unittest
import zipfile

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / 'tools'))
from queue_checks.adapters import book_controls as adapter, book_equipment_profile as profile


class BookEquipmentProfileTests(unittest.TestCase):
    CASE = 'world.move-equip'

    def setUp(self):
        self.selection = dict(kind='sp', mode='toolkit', cases=[self.CASE], languages=['EN'], clients=1,
            mods=adapter.MODS, options={'book_controls': True, 'equipment_loan_profile': True, 'precise_timing': True})

    def evidence(self):
        current, returned, equip = 'ISReadABook 0x1234 {fields}', 'ISInventoryTransferAction 0x2345', 'ISEquipWeaponAction 0x3456'
        boundary = dict(case=self.CASE, reader=current, native='native-identity', at=110,
                        queue=[{}, dict(sequence=2, nativeRef=False), dict(sequence=3, nativeRef=False)])
        decision = dict(allowed=True, reason=False, to=1, first=3, last=3, preempt=True, demote=False)
        roles = {name: dict(source=filename, mod='PZSurvivorToolkit') for name, filename in profile.ROLES.items()}
        counts = dict.fromkeys(profile.ROLES, 1)
        counts['returnExecutionSupported'] = 2
        sources = {'ActionQueuePolicy.lua': 3, 'ActionQueueHandEffects.lua': 2,
                   'ActionQueueHandEvents.lua': 1, 'ActionQueueEditModel.lua': 1}
        receipt = dict(schema=2, scope='live-borrowed-return-equipment-decision', kind='sp', mode='toolkit', case=self.CASE,
            readOnly=True, trajectoryUnchanged=True, observerRestoredBeforeTiming=True, timer='System.nanoTime',
            allocationScope='current-jvm-thread-lua-invocation', cpuTimer='ThreadMXBean.getCurrentThreadCpuTime',
            cpuScope='current-jvm-thread-lua-invocation', warmup=3, measuredSamples=20, assessment='not-assessed',
            current=current, currentNative=boundary['native'], equip=equip, returned=returned, pickupSequence=1,
            returnSequence=2, equipSequence=3, itemId=16, queueCount=3, source='world',
            loan=dict(id=16, fullType='Base.BookCarpentry1', state='active', sourceExact=True, destinationExact=True,
                      plannedReturnExact=True, earnedPreparation=True),
            sourceEvidence=dict(cleanUI=True, betterContainers=True, carts=True, legacyFridge=False, nativeReturn=True,
                                returnType='ISInventoryTransferAction'),
            trace=dict(restored=True, scope='disposable-native-lua-frame-entry', frameSource=profile.FRAME_SOURCE,
                       roles=roles, producers=dict(equip=dict(source='ISInventoryPaneContextMenu.lua', mod='CleanUI'),
                       read=dict(source='ActionQueueOperations.lua', mod='PZSurvivorToolkit'),
                       transfer=dict(source='TransferRestrictions.lua', mod='SaucedCarts'),
                       transferPerform=dict(source='VisualUpdateQueue.lua', mod='SaucedCarts'),
                       cleanPane=dict(source='ISInventoryPane.lua', mod='CleanUI')),
                       counts={name: dict(roles=dict(counts), sources=dict(sources)) for name in profile.ENTRYPOINTS}),
            timing={name: dict(decision=dict(decision),
                               samples=[dict(elapsedMs=.5, allocatedBytes=20, cpuMs=index / 50) for index in range(20)])
                    for name in profile.ENTRYPOINTS})
        performance = dict(case=self.CASE, metrics=[dict(name=name, firstDecision=dict(allowed=True, reason=False))
                           for name in profile.ENTRYPOINTS])
        row = dict(id=self.CASE, boundary=boundary, performance=performance,
                   ids=dict(front=dict(id=16, type='Base.BookCarpentry1'), pen=dict(id=17), source='world'),
                   records=[dict(role='pickup', item=16, sequence=1, performedAt=99),
                            dict(role='return', item=16, sequence=2, actionRef=returned),
                            dict(role='equip', item=17, sequence=3, actionRef=equip)])
        return [('EQUIPMENT_PROFILE', receipt), ('PERFORMANCE', performance), ('BOUNDARY', boundary)], [row]

    def analyze(self, values, rows):
        text = '\n'.join('[BOOK_CONTROLS] ' + mark + ' ' + json.dumps(row) for mark, row in values)
        return profile.analyze(text, self.selection, rows)

    def test_exact_loan_and_complete_read_only_work(self):
        errors, summary = self.analyze(*self.evidence())
        self.assertEqual(errors, [])
        self.assertEqual(summary['assessment'], 'not-assessed')
        for observation in summary['cases'][0]['observations'].values():
            self.assertEqual(observation['medianMs'], .5)
            self.assertEqual(observation['allocatedMedianBytes'], 20)
            self.assertEqual(observation['cpuMedianMs'], .19)
        for mutate in (
                lambda receipt: receipt.update(schema=1),
                lambda receipt: receipt.pop('cpuScope'),
                lambda receipt: receipt.update(cpuTimer='System.nanoTime'),
                lambda receipt: receipt.update(cpuScope='process'),
                lambda receipt: receipt.update(observerRestoredBeforeTiming=False),
                lambda receipt: receipt.update(returnSequence=3),
                lambda receipt: receipt.update(loan=False),
                lambda receipt: receipt['loan'].update(earnedPreparation=1),
                lambda receipt: receipt['trace']['counts']['previewMove']['roles'].update(returnExecutionSupported=1),
                lambda receipt: receipt['timing']['evaluateMove']['decision'].update(allowed=False),
                lambda receipt: receipt['timing']['evaluateMove']['decision'].update(first=2, last=2),
                lambda receipt: receipt['timing']['previewMove']['decision'].update(preempt=False, to=3),
                lambda receipt: receipt['timing']['previewMove']['samples'].pop()):
            events, rows = self.evidence()
            mutate(events[0][1])
            self.assertTrue(self.analyze(events, rows)[0], mutate)

    def test_legacy_permission_cannot_stand_in_for_projected_single_player_equipment(self):
        # A stale hand recipe still allowed the move and checked the loan twice.
        for name in profile.ENTRYPOINTS:
            for source in ('ActionQueueHandEvents.lua', 'ActionQueueEditModel.lua'):
                events, rows = self.evidence()
                del events[0][1]['trace']['counts'][name]['sources'][source]
                errors, summary = self.analyze(events, rows)
                self.assertTrue(errors, (name, source))
                self.assertNotIn(name, summary['cases'][0]['observations'])
        self.selection['kind'] = 'mp'
        events, rows = self.evidence()
        receipt = events[0][1]
        receipt['kind'] = 'mp'
        for call in receipt['trace']['counts'].values():
            call['sources'] = {'ActionQueuePolicy.lua': 3}
        self.assertEqual(self.analyze(events, rows)[0], [])

    def test_return_and_equip_must_still_follow_the_reader_in_that_order(self):
        events, rows = self.evidence()
        queue = rows[0]['boundary']['queue']
        queue[1], queue[2] = queue[2], queue[1]
        self.assertTrue(self.analyze(events, rows)[0])

    def test_rejects_foreign_callback_owners_and_mixed_transfer_layers(self):
        for callback, replacement in (
                ('equip', dict(mod=False)),
                ('read', dict(mod='CleanUI')),
                ('transfer', dict(mod='EURY_CONTAINERS')),
                ('transferPerform', dict(mod='PZSurvivorToolkit')),
                ('cleanPane', dict(mod=False)),
                ('transfer', dict(source='VisualUpdateQueue.lua')),
                ('transferPerform', dict(source='TransferRestrictions.lua')),
                ('transfer', dict(source='CartTransferInterceptor.lua')),
                ('transferPerform', dict(source='Proximity_ISInventoryTransferAction.lua', mod='EURY_CONTAINERS'))):
            with self.subTest(callback=callback, replacement=replacement):
                events, rows = self.evidence()
                events[0][1]['trace']['producers'][callback].update(replacement)
                errors, summary = self.analyze(events, rows)
                self.assertEqual(errors, [f'{self.CASE}: Equipment profile active callback provenance differs'])
                self.assertEqual(summary['cases'][0]['observations'], {})

    def test_cpu_availability_and_zero_are_distinct(self):
        for cpu, expected in ((False, None), (0, 0)):
            with self.subTest(cpu=cpu):
                events, rows = self.evidence()
                for bank in events[0][1]['timing'].values():
                    for sample in bank['samples']:
                        sample['cpuMs'] = cpu
                errors, summary = self.analyze(events, rows)
                self.assertEqual(errors, [])
                for observation in summary['cases'][0]['observations'].values():
                    self.assertEqual(observation['cpuMedianMs'], expected)

    def test_rejects_missing_malformed_and_partly_available_cpu(self):
        for cpu in (False, None, True, '0', -1, 1_000_000, float('nan'), float('inf')):
            with self.subTest(cpu=cpu):
                events, rows = self.evidence()
                events[0][1]['timing']['previewMove']['samples'][0]['cpuMs'] = cpu
                errors, summary = self.analyze(events, rows)
                self.assertTrue(errors)
                self.assertNotIn('previewMove', summary['cases'][0]['observations'])
        events, rows = self.evidence()
        del events[0][1]['timing']['previewMove']['samples'][0]['cpuMs']
        self.assertTrue(self.analyze(events, rows)[0])
        events, rows = self.evidence()
        for sample in events[0][1]['timing']['previewMove']['samples']:
            sample['cpuMs'] = False
        errors, summary = self.analyze(events, rows)
        self.assertTrue(errors)
        self.assertEqual(summary['cases'][0]['observations'], {})

    def test_disabled_queue_receives_no_private_authority(self):
        self.selection['mode'] = 'native'
        events, rows = self.evidence()
        receipt = events[0][1]
        receipt.update(mode='native', loan=False)
        for name in profile.ENTRYPOINTS:
            receipt['trace']['counts'][name]['roles'].update(executionInspect=0, capacityDeferred=0, returnExecutionSupported=0)
            receipt['timing'][name]['decision'].update(allowed=False, reason='unavailable', to=False, first=False, last=False, preempt=False)
        for metric in rows[0]['performance']['metrics']:
            metric['firstDecision'].update(allowed=False, reason='unavailable')
        self.assertEqual(self.analyze(events, rows)[0], [])
        receipt['trace']['counts']['previewMove']['roles']['executionInspect'] = 1
        self.assertTrue(self.analyze(events, rows)[0])
        receipt['trace']['counts']['previewMove']['roles']['executionInspect'] = 0
        events.reverse()
        self.assertTrue(self.analyze(events, rows)[0])

    def test_selection_rejects_unpaired_controls_and_overlapping_instrumentation(self):
        adapter.validate(self.selection)
        for option in (dict(native_binding_probe=True), dict(precise_timing=False), dict(profileCounts=True)):
            invalid = copy.deepcopy(self.selection)
            invalid['options'].update(option)
            with self.assertRaises(ValueError):
                adapter.validate(invalid)
        with self.assertRaises(ValueError):
            adapter.validate(dict(self.selection, cases=['root.move-equip']))

    def test_exact_frame_retransformation_and_restoration_in_native_kahlua(self):
        paths = [os.environ.get(name) for name in ('PZ_GAME_JAVA_DIR', 'PZ_JDK_HOME')]
        if not all(paths):
            self.skipTest('Set PZ_GAME_JAVA_DIR and PZ_JDK_HOME for the optional stock Kahlua check')
        game, jdk = (Path(value).resolve() for value in paths)
        suffix = '.exe' if os.name == 'nt' else ''
        java, javac = (jdk / 'bin' / (name + suffix) for name in ('java', 'javac'))
        classpath = os.pathsep.join(str(game / name) for name in ('projectzomboid.jar', 'ZombieBuddy.jar'))
        source = ROOT / 'tests/native_queue/book-controls/java'
        with tempfile.TemporaryDirectory(prefix='book-equipment-profile-') as output:
            directory = Path(output)
            compile_result = subprocess.run([str(javac), '--release', '25', '-cp', classpath, '-d', output,
                str(source / 'EquipmentProfile.java'), str(source / 'EquipmentProfileChecks.java')],
                capture_output=True, text=True, timeout=60)
            self.assertEqual(compile_result.returncode, 0, compile_result.stdout + compile_result.stderr)
            agent = directory / 'probe.jar'
            with zipfile.ZipFile(agent, 'w') as archive:
                archive.writestr('META-INF/MANIFEST.MF', 'Manifest-Version: 1.0\n'
                                 'Premain-Class: net.alexredby.bookcontrolsprobe.EquipmentProfileChecks\n'
                                 'Can-Retransform-Classes: true\n\n')
            result = subprocess.run([str(java), '-javaagent:' + str(agent), '-cp', os.pathsep.join((output, classpath)),
                'net.alexredby.bookcontrolsprobe.EquipmentProfileChecks'], cwd=game, capture_output=True, text=True, timeout=30)
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        self.assertIn('BOOK_CONTROLS_EQUIPMENT_PROFILE_PASS', result.stdout)
