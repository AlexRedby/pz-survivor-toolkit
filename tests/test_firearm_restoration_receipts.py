"""Reject early restoration or false physical evidence for an actual combined SRM gesture."""
import copy
import json
from pathlib import Path
import sys
import tempfile
import unittest
sys.path.insert(0, str(Path(__file__).resolve().parents[1] / 'tools'))
from queue_checks.adapters import firearm_restoration_verifier as v


def sample():
    ids = dict(case='firearm-smart-reload', bagId=90, otherBagId=91, gunId=1, decoyId=2,
               primaryId=3, secondaryId=4, tailId=5, magazineId=6, bulletIds=[],
               gunType='Base.Pistol', ammoType='Base.Bullets9mm', magazineType='Base.9mmClip')
    def item(ident, kind, container, **extra):
        return dict(id=ident, type=kind, container=container, favorite=True, condition=10, **extra)
    gun = dict(v.EMPTY, count=1, containsClip=True)
    ids['baseline'] = dict(case=ids['case'], bagId=90, otherBagId=91, worn=True, otherWorn=True,
                           primary=3, secondary=4, items=[
        item(1, 'Base.Pistol', 'bag', ammunition=gun), item(2, 'Base.Pistol', 'other', ammunition=dict(v.EMPTY)),
        item(3, 'Base.Book', 'root'), item(4, 'Base.Pencil', 'root'),
        item(5, 'Base.WaterBottle', 'root', amount=1), item(6, 'Base.9mmClip', 'other', count=3)])
    result = copy.deepcopy(ids['baseline']); result['authority'] = True
    result['items'].pop(); result['items'][0]['ammunition'].update(count=2, roundChambered=True)
    result['items'][4]['amount'] = 0
    result['items'].append(dict(id=7, type='Base.9mmClip', container='root', favorite=False, condition=10, count=1))
    def native(kind, at):
        return dict(type=kind, itemId=1, nativeSource='media/lua/shared/TimedActions/' + kind + '.lua',
                    started=True, completed=True, nativeRef=kind, performRef=kind, runningTicks=3,
                    startedAt=at, finishedAt=at+10, elapsedMs=10,
                    handsAtStart=dict(primary=1, secondary=4, canonicalPrimary=True),
                    handsAtFinish=dict(primary=1, secondary=4, canonicalPrimary=True))
    def transfer(ident, source, dest):
        return dict(itemId=ident, source=source, destination=dest, progress=True, nativeRef='native-transfer',
                    performed=True, startedSourceCount=1, startedDestinationCount=0, finishSourceCount=0, finishDestinationCount=1)
    row = dict(case=ids['case'], before=ids['baseline'], after={k:val for k,val in result.items() if k != 'authority'},
               authority=result, producer='SRMRadialMenu.weaponAction/Reload', bodyType='ISInsertMagazine', bodyItemId=1,
               selectedGunId=1, selectedMagazineId=6, jamMultiplier=0, menuExact=True, noP4=True,
               menuSource='SRMSliceActions.lua', builderSource='SRMSliceActions.lua', bodySource='ISInsertMagazine.lua',
               bodyProgress=True, bodyDuration=-1, tailProgress=True, editor=True, editorTicks=3,
               bodyNative=native('ISInsertMagazine', 30), ejectNative=dict(native('ISEjectMagazine', 10), sameOperation=True),
               childNative=dict(native('ISRackFirearm', 50), sameOperation=True, initiallyQueued=False),
               tailGate=dict(at=80, gunReturned=True, childCompleted=True,
                             hands=dict(primary=3, secondary=4, canonicalPrimary=True)),
               returnGate=dict(at=70, childCompleted=True, source='root-container', destination='bag-container'),
               equipStarts=[dict(itemId=1, primary=True, twoHands=False, at=1),
                            dict(itemId=3, primary=True, twoHands=False, at=65)],
               actions=[dict(type='ISEjectMagazine', itemId=1),dict(type='ISInsertMagazine', itemId=1)],
               diagnostics=dict(blocked=[], transfers=[transfer(1,'bag-container','root-container'),
                   transfer(6,'other-container','root-container'), transfer(1,'root-container','bag-container')]))
    return ids, result, row


def grouped_sample(*, host=False):
    ids, _, row = sample()
    ids['case'] = 'firearm-rack-eject-rack'; ids.pop('magazineId')
    before = ids['baseline']; before['case'] = ids['case']; before['items'].pop()
    before['items'][0]['ammunition'].update(count=3)
    result = copy.deepcopy(before); result['authority'] = True
    result['items'][0]['ammunition'].update(count=0, containsClip=False)
    result['items'][4]['amount'] = 0
    clip = dict(id=7, type='Base.9mmClip', container='root', favorite=False, condition=10, count=2)
    result['items'].extend([clip, dict(id=8, type='Base.Bullets9mm', container='root', favorite=False, condition=10)])
    row.update(case=ids['case'], before=before, after={k:val for k,val in result.items() if k != 'authority'},
               authority=result, producer='ISInventoryPaneContextMenu.createMenu/onRackGun,onEjectMagazine,onRackGun',
               bodyType='ISRackFirearm', selectedMagazineId=False, menuSource='ActionQueueFirearmRestoration.lua',
               bodySource='ISRackFirearm.lua', returnGate=dict(at=70, allCompleted=True, source='root-container', destination='bag-container'))
    natives = [row.pop('ejectNative'), row.pop('bodyNative'), row.pop('childNative')]
    row.pop('builderSource')
    row['groupedNative'] = natives; row['menuChoices'] = []
    row['actions'] = []
    kinds = ['ISRackFirearm', 'ISEjectMagazine', 'ISRackFirearm']
    callbacks = ['onRackGun', 'onEjectMagazine', 'onRackGun']
    row['diagnostics']['transfers'].pop(1)
    for ordinal, (native, kind, callback) in enumerate(zip(natives, kinds, callbacks), 1):
        native.pop('sameOperation', None); native.pop('initiallyQueued', None)
        native.update(ordinal=ordinal, type=kind, nativeSource=kind+'.lua', performSource=kind+'.lua',
                      actionRef='lua-action-'+str(ordinal), operationRef='operation-'+str(ordinal),
                      nativeRef='native-'+str(ordinal), performRef='native-'+str(ordinal))
        snapshot = copy.deepcopy(before); snapshot.update(primary=1)
        gun = snapshot['items'][0]; gun['container'] = 'root'
        gun['ammunition'].update(count=3 if ordinal == 1 else 2 if ordinal == 2 else 0,
                                  roundChambered=ordinal > 1, containsClip=ordinal < 3)
        if ordinal == 3: snapshot['items'].append(copy.deepcopy(clip))
        native['paidRunning'] = dict(at=native['startedAt']+1, current=True, started=True, nativeRef=native['nativeRef'], snapshot=snapshot)
        if host:
            native['paidRunning']['receipt'] = dict(protocol=1, player=0, transaction=ordinal, kind=kind,
                token='00000000-0000-0000-0000-00000000000'+str(ordinal), state='started')
            native['authorityPaid'] = dict(case=ids['case'], ordinal=ordinal, at=native['startedAt'], authority=True, snapshot=copy.deepcopy(snapshot))
        row['menuChoices'].append(dict(ordinal=ordinal, callback=callback, type=kind, itemId=1,
            actionRef=native['actionRef'], available=True, before=copy.deepcopy(before), menuSource='ActionQueueFirearmRestoration.lua'))
        row['actions'].append(dict(type=kind, itemId=1))
    return ids, result, row


def chamber_sample(*, host=False):
    ids, _, row = sample()
    ids.update(case=v.CHAMBER, gunType='Base.Shotgun', ammoType='Base.ShotgunShells',
               reloadLevel=5, reloadXP=1000, tubeCapacity=5, bulletIds=[6, 7])
    ids.pop('magazineId')
    before = ids['baseline']; before['case'] = v.CHAMBER
    before['items'][0].update(type=ids['gunType'], ammunition=dict(v.EMPTY, count=4))
    before['items'][1]['type'] = ids['gunType']
    before['items'].pop()
    before['items'].extend(dict(id=ident, type=ids['ammoType'], container='root', favorite=True, condition=10)
                           for ident in ids['bulletIds'])
    after = copy.deepcopy(before); after['items'] = after['items'][:-2]
    after['items'][0]['ammunition'].update(count=5, roundChambered=True)
    after['items'][4]['amount'] = 0
    result = dict(after, authority=True)
    row.update(case=v.CHAMBER, after=after, authority=result,
               producer='ISInventoryPaneContextMenu.createMenu/onLoadBulletsIntoFirearm', bodyType='ISReloadWeaponAction',
               selectedMagazineId=False, menuSource='ActionQueueFirearmRestoration.lua', bodySource='ISReloadWeaponAction.lua',
               chamberXP=dict(case=v.CHAMBER, level=5, before=1000, after=1001))
    row['bodyNative'].update(type='ISReloadWeaponAction', nativeSource='ISReloadWeaponAction.lua')
    row['childNative'].update(type='ISChamberRound', nativeSource='ISChamberRound.lua',
                              tubeAtStart=5, chamberedAtStart=False, spareAtStart=7)
    for action in (row['bodyNative'], row['childNative']):
        for boundary in ('handsAtStart', 'handsAtFinish'):
            action[boundary] = dict(primary=ids['gunId'], secondary=ids['gunId'], canonicalPrimary=True)
    row['actions'] = [dict(type='ISReloadWeaponAction', itemId=1)]
    row['diagnostics']['transfers'].pop(1)
    if host:
        started = dict(protocol=1, player=0, transaction=-21, kind='ISChamberRound',
                       token='00000000-0000-0000-0000-000000000001', state='started')
        row['childNative'].update(startedReceipt=started, terminalReceipt=dict(started, state='completed'))
        row['returnGate']['childTerminal'] = 'completed'
    return ids, result, row


def reselection_sample(case, *, host=False):
    ids, result, row = chamber_sample(host=host)
    ids['case'] = ids['baseline']['case'] = row['case'] = result['case'] = row['chamberXP']['case'] = case
    ident = ids['gunId']
    gun_hands = dict(primary=ident, secondary=ident, canonicalPrimary=True)
    unload = case == v.RETURN_UNLOAD
    transfers = row['diagnostics']['transfers']
    transfers.append(dict(transfers[0]))
    if unload:
        transfers.append(dict(transfers[1]))
    for ordinal, transfer in enumerate(transfers):
        transfer['nativeRef'] = f'native-transfer-{ordinal}'
    transfer = transfers[1]
    row['reselection'] = dict(callback='onUnloadBulletsFromFirearm' if unload else 'OnTwoHandsEquip',
                              itemId=ident, at=75, delta=.5, source=transfer['source'],
                              destination=transfer['destination'], nativeRef=transfer['nativeRef'])
    row['secondEquip'] = dict(row['bodyNative'], type='ISEquipWeaponAction', nativeSource='ISEquipWeaponAction.lua',
                             nativeRef='equip-again', performRef='equip-again', startedAt=110, finishedAt=120,
                             handsAtStart=dict(row['tailGate']['hands']),
                             handsAtFinish=gun_hands if host else dict(row['tailGate']['hands']))
    row['tailGate']['at'] = 180
    if unload:
        row['secondUnload'] = dict(row['bodyNative'], type='ISUnloadBulletsFromFirearm',
                                  nativeSource='ISUnloadBulletsFromFirearm.lua', nativeRef='unload', performRef='unload',
                                  startedAt=130, finishedAt=140, handsAtStart=dict(gun_hands), handsAtFinish=dict(gun_hands))
        result['items'][0]['ammunition']['count'] = 0
        result['items'].extend(dict(id=ident, type=ids['ammoType'], container='root', favorite=False, condition=10)
                               for ident in range(8, 8 + ids['tubeCapacity']))
    else:
        result.update(primary=ident, secondary=ident)
        result['items'][0]['container'] = 'root'
        row['tailGate'].update(gunReturned=False, hands=dict(gun_hands))
    row['after'] = {key: value for key, value in result.items() if key != 'authority'}
    return ids, result, row


def refusal_sample(case, *, transaction=-2):
    waiting = {v.REFUSED: False, v.REFUSED_EQUIP: 'ISEquipWeaponAction',
               v.REFUSED_UNLOAD: 'ISUnloadBulletsFromFirearm'}[case]
    if case == v.REFUSED:
        ids, result, row = chamber_sample(host=True)
    else:
        previous = v.RETURN_EQUIP if case == v.REFUSED_EQUIP else v.RETURN_UNLOAD
        ids, result, row = reselection_sample(previous, host=True)
        row['reselection'].update(at=row['returnGate']['at'], delta=0, transaction=transaction, pending=True)
    ids['case'] = ids['baseline']['case'] = row['case'] = result['case'] = row['chamberXP']['case'] = case
    result['items'][0]['container'] = 'root'
    row['after'] = {key: value for key, value in result.items() if key != 'authority'}
    row['tailGate']['gunReturned'] = False
    transfers = row['diagnostics']['transfers']
    del transfers[2:]
    rejected = transfers[1]
    for key in ('performed', 'finishSourceCount', 'finishDestinationCount'):
        rejected.pop(key)
    rejected.update(nativeRef='refused-transfer', progress=False)
    if waiting:
        row['reselection']['nativeRef'] = rejected['nativeRef']
    row['refusal'] = dict(
        capacity=dict(case=case, item=ids['gunId'], bag=ids['bagId'], before=18, after=0, denied=True),
        entry=dict(at=75, tx=transaction, nativeRef=rejected['nativeRef'], current=True, rejected=True,
                   done=False, root=True, waiting=waiting, tail=ids['tailId']),
        returned=dict(at=80, tx=0, nativeRef=rejected['nativeRef'], ok=True),
        blocked=dict(itemId=ids['gunId'], itemType=ids['gunType'], state='blocked', reason='server'))
    return ids, result, row


class FirearmRestorationReceipts(unittest.TestCase):
    def test_exact_native_combined_reload(self):
        ids, result, row = sample()
        self.assertEqual([], v.seed_errors(ids))
        self.assertEqual([], v.result_errors(ids, result, authority=True))
        self.assertEqual([], v.evidence_errors(row, ids, {}))

    def test_seed_requires_borrowed_exact_gun_and_better_magazine(self):
        for mutate in (lambda s:s['baseline']['items'][0].update(container='root'),
                       lambda s:s['baseline']['items'][0]['ammunition'].update(containsClip=False),
                       lambda s:s['baseline']['items'][0]['ammunition'].update(count=3),
                       lambda s:s['baseline']['items'][-1].update(count=1)):
            ids, _, _ = sample(); mutate(ids); self.assertTrue(v.seed_errors(ids))

    def test_results_require_paid_magazine_native_rounds_exact_return_and_untouched_decoy(self):
        for mutate in (lambda r:r['items'][0].update(container='root'),
                       lambda r:r['items'][0]['ammunition'].update(count=3),
                       lambda r:r['items'][0]['ammunition'].update(roundChambered=False),
                       lambda r:r['items'][1]['ammunition'].update(count=1),
                       lambda r:r['items'][-1].update(count=3),
                       lambda r:r['items'][-1].update(container='bag'),
                       lambda r:r['items'].pop(),
                       lambda r:r['items'].append(dict(id=6,type='Base.9mmClip',container='other',favorite=True,condition=10,count=3)),
                       lambda r:r.update(primary=1), lambda r:r['items'][4].update(amount=1)):
            ids, result, _ = sample(); mutate(result); self.assertTrue(v.result_errors(ids,result,authority=True))

    def test_chain_rejects_split_operations_early_restore_duplicates_or_false_native_child(self):
        mutations = (
            lambda r:r['ejectNative'].update(sameOperation=False),
            lambda r:r['ejectNative'].update(completed=False),
            lambda r:r['ejectNative'].update(performRef='foreign'),
            lambda r:r['ejectNative'].update(runningTicks=0),
            lambda r:r['ejectNative'].update(finishedAt=45,elapsedMs=35),
            lambda r:r['bodyNative']['handsAtStart'].update(primary=3),
            lambda r:r['bodyNative']['handsAtStart'].update(secondary=False),
            lambda r:r['childNative']['handsAtFinish'].update(canonicalPrimary=False),
            lambda r:r['childNative'].update(sameOperation=False),
            lambda r:r['childNative'].update(initiallyQueued=True),
            lambda r:r['returnGate'].update(at=45),
            lambda r:r['returnGate'].update(childCompleted=False),
            lambda r:r['returnGate'].update(destination='foreign'),
            lambda r:r['equipStarts'][-1].update(at=35),
            lambda r:r['equipStarts'].append(dict(r['equipStarts'][-1])),
            lambda r:r['equipStarts'].append(dict(r['equipStarts'][0])),
            lambda r:r['tailGate']['hands'].update(primary=1),
            lambda r:r['tailGate'].update(at=55),
            lambda r:r['actions'].reverse(),
            lambda r:r['actions'].append(dict(type='ISRackFirearm',itemId=1)),
            lambda r:r['diagnostics']['transfers'].append(dict(r['diagnostics']['transfers'][-1])),
            lambda r:r['diagnostics']['transfers'][0].update(performed=False),
            lambda r:r['diagnostics']['transfers'][1].update(destination='other-container'),
            lambda r:r.update(menuSource='fixture.lua'), lambda r:r.pop('returnGate'))
        for mutate in mutations:
            ids, _, row = sample(); mutate(row)
            with self.subTest(mutation=mutate): self.assertTrue(v.evidence_errors(row,ids,{}))

    def test_grouped_real_menu_receipts_in_sp_and_host(self):
        for host in (False, True):
            ids, result, row = grouped_sample(host=host)
            self.assertEqual([], v.seed_errors(ids))
            self.assertEqual([], v.result_errors(ids, result, authority=True))
            self.assertEqual([], v.evidence_errors(row, ids, {'kind': 'mp' if host else 'sp'}))

    def test_chamber_requires_paid_spare_round_and_exact_host_terminal_before_return(self):
        for host in (False, True):
            ids, result, row = chamber_sample(host=host)
            self.assertEqual([], v.seed_errors(ids))
            self.assertEqual([], v.result_errors(ids, result, authority=True))
            self.assertEqual([], v.evidence_errors(row, ids, {'kind': 'mp' if host else 'sp'}))
        for mutate in (
                lambda row: row['bodyNative']['handsAtStart'].update(secondary=False),
                lambda row: row['childNative']['handsAtFinish'].update(secondary=4),
                lambda row: row['tailGate']['hands'].update(primary=1),
                lambda row: row['tailGate']['hands'].update(secondary=1),
                lambda row: row['childNative'].update(tubeAtStart=4),
                lambda row: row['childNative'].update(spareAtStart=8),
                lambda row: row['childNative']['terminalReceipt'].update(state='canceled'),
                lambda row: row['childNative']['terminalReceipt'].update(transaction=22),
                lambda row: row['returnGate'].update(childTerminal='started'),
                lambda row: row['chamberXP'].update(after=1004)):
            ids, _, row = chamber_sample(host=True)
            mutate(row)
            self.assertTrue(v.evidence_errors(row, ids, {'kind': 'mp'}))

    def test_return_reselection_preserves_exact_native_effects_in_sp_and_host(self):
        for case in v.RETURN_CASES:
            for kind in ('sp', 'mp'):
                with self.subTest(case=case, kind=kind):
                    ids, result, row = reselection_sample(case, host=kind == 'mp')
                    self.assertEqual([], v.seed_errors(ids))
                    self.assertEqual([], v.evidence_errors(row, ids, {'kind': kind}))
                    self.assertEqual([], v.result_errors(ids, result, authority=True))
                    gun = result['items'][0]
                    gun['ammunition']['roundChambered'] = False
                    self.assertTrue(v.result_errors(ids, result, authority=True))
                    gun['ammunition']['roundChambered'] = True
                    if case == v.RETURN_UNLOAD:
                        result['items'].pop()
                    else:
                        result['secondary'] = ids['secondaryId']
                    self.assertTrue(v.result_errors(ids, result, authority=True))

    def test_return_reselection_requires_live_exact_transfer_and_second_actions(self):
        mutations = (
            lambda row: row['reselection'].update(callback='OnTwoHandsEquip'),
            lambda row: row['reselection'].update(itemId=2),
            lambda row: row['reselection'].update(delta=1),
            lambda row: row['reselection'].update(at=row['returnGate']['at']),
            lambda row: row['reselection'].update(nativeRef=row['diagnostics']['transfers'][0]['nativeRef']),
            lambda row: row['diagnostics']['transfers'].reverse(),
            lambda row: row['diagnostics']['transfers'][2].update(itemId=2),
            lambda row: row['diagnostics']['transfers'][2].update(performed=False),
            lambda row: row['secondEquip'].update(nativeSource='fixture.lua'),
            lambda row: row['secondEquip'].pop('handsAtStart'),
            lambda row: row['secondEquip']['handsAtFinish'].update(secondary=1),
            lambda row: row['secondUnload'].update(startedAt=110, finishedAt=120),
            lambda row: row['tailGate'].update(at=row['secondUnload']['startedAt']),
            lambda row: row['tailGate'].update(gunReturned=False),
        )
        for mutate in mutations:
            ids, _, row = reselection_sample(v.RETURN_UNLOAD)
            mutate(row)
            with self.subTest(mutation=mutate):
                self.assertTrue(v.evidence_errors(row, ids, {'kind': 'sp'}))

    def test_native_refused_return_keeps_exact_owner_and_tail_effects(self):
        for case in v.REFUSAL_CASES:
            with self.subTest(case=case):
                ids, result, row = refusal_sample(case)
                self.assertEqual([], v.seed_errors(ids))
                self.assertEqual([], v.evidence_errors(row, ids, {'kind': 'mp'}))
                self.assertEqual([], v.result_errors(ids, result, authority=True))
                gun = result['items'][0]
                gun['container'] = 'bag'
                self.assertTrue(v.result_errors(ids, result, authority=True))
                gun['container'] = 'root'
                result['items'][4]['amount'] = 1
                self.assertTrue(v.result_errors(ids, result, authority=True))
                result['items'][4]['amount'] = 0
                result['primary'] = ids['primaryId'] if case == v.REFUSED_EQUIP else ids['gunId']
                self.assertTrue(v.result_errors(ids, result, authority=True))

    def test_native_refusal_requires_the_live_rejected_transfer_and_exact_block(self):
        mutations = (
            lambda row: row['refusal']['capacity'].update(bag=91),
            lambda row: row['refusal']['capacity'].update(after=1),
            lambda row: row['refusal']['entry'].update(rejected=False),
            lambda row: row['refusal']['entry'].update(done=True),
            lambda row: row['refusal']['entry'].update(root=False),
            lambda row: row['refusal']['entry'].update(tail=1),
            lambda row: row['refusal']['entry'].update(waiting='ISEquipWeaponAction'),
            lambda row: row['refusal']['returned'].update(nativeRef='foreign'),
            lambda row: row['refusal']['returned'].update(tx=-2),
            lambda row: row['refusal']['returned'].update(at=row['secondEquip']['startedAt'] + 1),
            lambda row: row['refusal']['blocked'].update(reason='capacity'),
            lambda row: row['diagnostics']['blocked'].append(row['refusal']['blocked']),
            lambda row: row['diagnostics']['transfers'][0].update(performed=False),
            lambda row: row['diagnostics']['transfers'][1].update(performed=False),
            lambda row: row['diagnostics']['transfers'][1].update(finishDestinationCount=1),
            lambda row: row['diagnostics']['transfers'][1].update(startedSourceCount=0),
            lambda row: row['diagnostics']['transfers'].append(dict(row['diagnostics']['transfers'][0])),
            lambda row: row['reselection'].update(pending=False),
            lambda row: row['reselection'].update(transaction=2),
            lambda row: row['reselection'].update(at=row['refusal']['entry']['at'] + 1),
        )
        for mutate in mutations:
            ids, _, row = refusal_sample(v.REFUSED_UNLOAD)
            with self.subTest(mutation=mutate):
                mutate(row)
                self.assertTrue(v.evidence_errors(row, ids, {'kind': 'mp'}))
        ids, _, row = refusal_sample(v.REFUSED)
        self.assertTrue(v.evidence_errors(row, ids, {'kind': 'sp'}))
        row['reselection'] = {'callback': 'OnTwoHandsEquip'}
        self.assertTrue(v.evidence_errors(row, ids, {'kind': 'mp'}))
        ids, _, row = reselection_sample(v.RETURN_EQUIP, host=True)
        row['reselection']['delta'] = 0
        self.assertTrue(v.evidence_errors(row, ids, {'kind': 'mp'}))

    def test_host_refusal_requires_independent_ordered_server_denials(self):
        from queue_checks.adapters import mod_tool_restoration_verifier as bank

        selection = dict(kind='mp', cases=list(v.REFUSAL_CASES))
        samples = [refusal_sample(case, transaction=index) for index, case in enumerate(v.REFUSAL_CASES, 2)]

        def record(name, value):
            return bank.PREFIX + name + ' ' + json.dumps(value) + '\n'

        owner = ''.join(record('EVIDENCE', row) for _, _, row in samples)
        owner += record('COMPLETE', dict(cases=selection['cases']))
        server = ''.join(record('PREPARED', ids) + record('AUTHORITY', result) + record('CHAMBER_XP', row['chamberXP'])
                         for ids, result, row in samples)
        witnesses = [row['refusal']['capacity'] for _, _, row in samples]
        with tempfile.TemporaryDirectory() as root:
            Path(root, 'client1-launch.log').write_text(owner)
            path = Path(root, 'server-launch.log')
            path.write_text(server + ''.join(record('DENIED', witness) for witness in witnesses))
            self.assertEqual([], bank.verify(root, selection, {})['issues'])
            for malformed in (witnesses[:-1], list(reversed(witnesses)), witnesses + witnesses[:1],
                              [*witnesses[:-1], dict(witnesses[-1], item=2)],
                              [*witnesses[:-1], dict(witnesses[-1], denied=1)]):
                path.write_text(server + ''.join(record('DENIED', witness) for witness in malformed))
                self.assertTrue(bank.verify(root, selection, {})['issues'])

    def test_host_chamber_xp_receipts_are_checked_per_case_in_run_order(self):
        from queue_checks.adapters import mod_tool_restoration as bank

        selection = dict(kind='mp', cases=[v.CHAMBER, *v.RETURN_CASES], mode='toolkit', clients=1,
                         languages=['EN'], mods=bank.MODS, options={'mp_host': True})
        bank.validate(selection)
        samples = [chamber_sample(host=True), *(reselection_sample(case, host=True) for case in v.RETURN_CASES)]

        def record(name, value):
            return bank.PREFIX + name + ' ' + json.dumps(value) + '\n'

        owner = ''.join(record('EVIDENCE', row) for _, _, row in samples)
        owner += record('COMPLETE', dict(cases=selection['cases']))
        server = ''.join(record('PREPARED', ids) + record('AUTHORITY', result) for ids, result, _ in samples)
        witnesses = [dict(row['chamberXP'], after=1002) for _, _, row in samples]
        with tempfile.TemporaryDirectory() as root:
            Path(root, 'client1-launch.log').write_text(owner)
            path = Path(root, 'server-launch.log')
            path.write_text(server + ''.join(record('CHAMBER_XP', witness) for witness in witnesses))
            self.assertEqual([], bank.verify(root, selection, {})['issues'])
            for malformed in (witnesses[:-1], list(reversed(witnesses)), witnesses + witnesses[:1],
                              [*witnesses[:-1], dict(witnesses[-1], after=1003)]):
                path.write_text(server + ''.join(record('CHAMBER_XP', witness) for witness in malformed))
                self.assertTrue(bank.verify(root, selection, {})['issues'])

    def test_grouped_exact_native_outputs_and_untouched_inventory(self):
        mutations = (
            lambda r:r['items'][0]['ammunition'].update(roundChambered=True),
            lambda r:r['items'][0]['ammunition'].update(count=1),
            lambda r:r['items'][0]['ammunition'].update(containsClip=True),
            lambda r:r['items'][0].update(container='root'),
            lambda r:r['items'][1]['ammunition'].update(count=1),
            lambda r:r['items'][-2].update(count=3),
            lambda r:r['items'][-2].update(container='bag'),
            lambda r:r['items'][-1].update(type='Base.9mmClip', count=2),
            lambda r:r['items'][-1].update(container='other'),
            lambda r:r['items'].pop(),
            lambda r:r.update(primary=1),
            lambda r:r.update(otherWorn=False))
        for mutate in mutations:
            ids, result, _ = grouped_sample(); mutate(result)
            with self.subTest(mutation=mutate): self.assertTrue(v.result_errors(ids, result, authority=True))

    def test_grouped_rejects_fake_menus_reused_actions_early_restore_or_unpaid_running_states(self):
        mutations = (
            lambda r:r['menuChoices'][2].update(available=False),
            lambda r:r['menuChoices'][2].update(callback='onEjectMagazine'),
            lambda r:r['menuChoices'][2]['before']['items'][0].update(container='root'),
            lambda r:r['menuChoices'][2].update(actionRef='lua-action-1'),
            lambda r:r['groupedNative'][2].update(actionRef='lua-action-1'),
            lambda r:r['groupedNative'][2].update(nativeRef='native-1',performRef='native-1'),
            lambda r:r['groupedNative'][1].update(completed=False),
            lambda r:r['groupedNative'][2].update(runningTicks=0),
            lambda r:r['groupedNative'][2].update(performSource='fixture.lua'),
            lambda r:r['groupedNative'][1]['handsAtStart'].update(primary=3),
            lambda r:r['groupedNative'][1]['paidRunning']['snapshot']['items'][0]['ammunition'].update(count=3),
            lambda r:r['groupedNative'][2]['paidRunning']['snapshot']['items'][0]['ammunition'].update(roundChambered=False),
            lambda r:r['groupedNative'][2]['paidRunning']['snapshot']['items'][-1].update(id=9),
            lambda r:r['groupedNative'][2]['paidRunning'].update(current=False),
            lambda r:r['groupedNative'][2]['paidRunning'].update(nativeRef='foreign'),
            lambda r:r['groupedNative'][2]['paidRunning'].update(at=65),
            lambda r:r['groupedNative'][1].update(startedAt=15, elapsedMs=25),
            lambda r:r['returnGate'].update(at=35),
            lambda r:r['returnGate'].update(allCompleted=False),
            lambda r:r['equipStarts'].append(dict(r['equipStarts'][0])),
            lambda r:r['equipStarts'][-1].update(at=35),
            lambda r:r['tailGate']['hands'].update(primary=1),
            lambda r:r['tailGate'].update(at=55),
            lambda r:r['actions'].pop(),
            lambda r:r['diagnostics']['transfers'].append(dict(r['diagnostics']['transfers'][0])),
            lambda r:r['diagnostics']['transfers'][0].update(performed=False))
        for mutate in mutations:
            ids, _, row = grouped_sample(); mutate(row)
            with self.subTest(mutation=mutate): self.assertTrue(v.evidence_errors(row, ids, {'kind':'sp'}))

    def test_grouped_host_requires_native_started_receipts_and_independent_physical_snapshots(self):
        mutations = (
            lambda r:r['groupedNative'][2].pop('authorityPaid'),
            lambda r:r['groupedNative'][2]['paidRunning'].pop('receipt'),
            lambda r:r['groupedNative'][2]['paidRunning']['receipt'].update(state='completed'),
            lambda r:r['groupedNative'][2]['paidRunning']['receipt'].update(kind='ISEjectMagazine'),
            lambda r:r['groupedNative'][2]['paidRunning']['receipt'].update(token='00000000-0000-0000-0000-000000000001'),
            lambda r:r['groupedNative'][2]['authorityPaid'].update(ordinal=2),
            lambda r:r['groupedNative'][2]['authorityPaid'].update(authority=False),
            lambda r:r['groupedNative'][2]['authorityPaid']['snapshot']['items'][-1].update(id=9))
        for mutate in mutations:
            ids, _, row = grouped_sample(host=True); mutate(row)
            with self.subTest(mutation=mutate): self.assertTrue(v.evidence_errors(row, ids, {'kind':'mp'}))

    def test_grouped_host_verifier_requires_the_independent_server_log(self):
        from queue_checks.adapters import mod_tool_restoration_verifier as bank
        ids, result, row = grouped_sample(host=True)
        selection = dict(kind='mp', cases=[ids['case']])
        def record(name, value): return bank.PREFIX + name + ' ' + json.dumps(value) + '\n'
        owner = record('EVIDENCE', row) + record('COMPLETE', dict(cases=selection['cases']))
        server = record('PREPARED', ids) + record('AUTHORITY', result)
        snapshots = [native['authorityPaid'] for native in row['groupedNative']]
        with tempfile.TemporaryDirectory() as root:
            Path(root, 'client1-launch.log').write_text(owner)
            path = Path(root, 'server-launch.log')
            path.write_text(server + ''.join(record('GROUPED_PAID', snapshot) for snapshot in snapshots))
            self.assertEqual([], bank.verify(root, selection, {})['issues'])
            for values in ([], snapshots[:2], list(reversed(snapshots)), snapshots + snapshots[:1]):
                path.write_text(server + ''.join(record('GROUPED_PAID', snapshot) for snapshot in values))
                self.assertTrue(bank.verify(root, selection, {})['issues'])

if __name__ == '__main__': unittest.main()
