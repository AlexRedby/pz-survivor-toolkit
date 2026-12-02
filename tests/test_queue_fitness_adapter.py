"""Falsify native fitness evidence: client completion alone never proves effects."""
import copy
import json
import os
from pathlib import Path
import sys
import tempfile
import unittest

from tests.lua_fixture_events import OFFLINE_FIXTURE_EVENTS

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / 'tools'))
from queue_checks.adapters import fitness


def clinical(xp=0, endurance=1, regularity=0, stiffness=0):
    return dict(fitnessXP=xp, strengthXP=xp, endurance=endurance,
                regularity=dict(squats=regularity, pushups=regularity, bicepscurl=regularity, burpees=regularity),
                stiffness=dict(legs=stiffness, arms=stiffness, chest=stiffness, abs=stiffness),
                timers=dict(legs=100, arms=100, chest=100, abs=100))


def storage_snapshot(ids, inventory, endpoint='root', fetched=False):
    return dict(id=ids['bag'], kind='Base.Bag_Schoolbag', favorite=True, endpoint=endpoint, occurrences=1,
        contents=[dict(row) for row in inventory['items'] if row['container']==ids['bag'] and (not fetched or row['id']!=ids['dumbbell'])],
        world=dict(x=1,y=2,z=0,linked=True) if endpoint=='world' else False)


def ground_inventory(ids, inventory):
    value=copy.deepcopy(inventory)
    value['items']=[dict(row,container='root') if row['id']==ids['dumbbell'] else row for row in value['items']
        if row['id']!=ids['bag'] and (row['container']!=ids['bag'] or row['id']==ids['dumbbell'])]
    value.update(primary=False,secondary=False,worn=[row for row in value['worn'] if row['id']!=ids['bag']])
    return value


class FitnessAdapterTests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.addCleanup(self.temp.cleanup)
        self.root = Path(self.temp.name)
        self.selection = dict(suite='fitness', kind='sp', mode='toolkit', cases=[case for case in fitness.CASES if case not in ('multi-storage','multi-storage-closed','storage-walk-away','storage-peer-pickup')],
                              clients=1, languages=['EN'], mods=list(fitness.MODS), options={})

    def evidence(self):
        cases, mode, mp = self.selection['cases'], self.selection['mode'], self.selection['kind']=='mp'
        rows = [dict(event='setup', cases=cases, expected=len(cases), nativeDurations=True, queueEnabled=mode=='toolkit')]
        raw, peers = [], []
        for n, case in enumerate(cases):
            ids = dict(zip(('front', 'tail', 'bag', 'hammer', 'screwdriver', 'dumbbell'), range(100+n*10, 106+n*10)))
            inventory = dict(items=[dict(id=value, kind=key, container='root') for key, value in ids.items()],
                             primary=False, secondary=False, worn=[])
            if case in fitness.BORROWED_CASES:
                inventory.update(primary=ids['hammer'], secondary=ids['screwdriver'], worn=[dict(id=ids['bag'], location='Back')])
                next(row for row in inventory['items'] if row['id']==ids['dumbbell'])['container']=ids['bag']
            if case in fitness.RESTORATION_CASES:
                next(row for row in inventory['items'] if row['id']==ids['front'])['container']=ids['bag']
            if case in fitness.BORROWED_CASES:
                types = dict(front='Base.BookCarpentry1', tail='Base.BookFirstAid1', bag='Base.Bag_Schoolbag',
                             hammer='Base.Torch' if case in fitness.RESTORATION_CASES else 'Base.Hammer', screwdriver='Base.Screwdriver', dumbbell='Base.DumbBell')
                for item in inventory['items']:item['kind']=types[next(key for key,value in ids.items() if value==item['id'])]
            prep = dict(case=case, items=ids, inventory=inventory, before=clinical())
            if case in fitness.BORROWED_CASES:
                prep['activation']=[]
                prep['storage']=storage_snapshot(ids,inventory);prep['storage']['favorite']=case in fitness.RESTORATION_CASES
            if case in fitness.RESTORATION_CASES:
                prep['activation']={str(ids['hammer']):True};prep['storage']=storage_snapshot(ids,inventory)
            if mp:
                prep.update(peerBook=1000+n, peerOnlineID=2)
                peers.append(dict(event='case', suite='fitness', kind='mp', mode=mode, actor='client2',
                                  id=case, book=prep['peerBook'], read=True, queueDrained=True))
            final = copy.deepcopy(inventory)
            if case == 'missing-dumbbell':
                final['items'] = [row for row in final['items'] if row['id'] != ids['dumbbell']]
            exercises = fitness._expected_exercises(case, mode)
            minutes = (60 if mp else 30) if case=='late-exhaustion' else 30 if case in ('burpees-30','squats-30') else 10
            records = []
            for i, exercise in enumerate(exercises):
                start = i*700000
                end = start + (100000 if case in ('active-cancel', 'active-cancel-restore') else minutes * 60000 + 1)
                records.append(dict(exercise=exercise, minutes=minutes, maxTime=5000000, reps=10,
                    startMS=start, stopMS=end, durationStartMS=start, durationStopMS=end,
                    durationStartFrameGameMS=1000,durationStartFrameRealMS=40,
                    durationStopFrameGameMS=1000,durationStopFrameRealMS=40,
                    lastRepMS=start+1000, before=clinical(), after=clinical(10,.9,1,1),
                    minEndurance=.8, lastRep=clinical(10,.8,1,1), currentExerciseCleared=True,
                    serverStopReturned=True, previousStopSettled=True))
            if case=='empty-restore':
                records[0].update(startMS=120000,stopMS=720001,lastRepMS=121000,nativeClock=dict(constructorStartMS=120000,deadlineMS=720000,
                    constructorStartAtStopMS=120000,deadlineAtStopMS=720000,observedBodyStartMS=120000,
                    source='ISFitnessAction.serverStart' if mp else 'SP first started sample'))
                records[0].update(durationStartMS=120000,durationStopMS=720001)
                if mp:records[0]['stopCallbacks']=dict(serverStop=1)
            if case in fitness.BORROWED_CASES:
                for record in records:
                    start_inventory=copy.deepcopy(inventory)
                    start_inventory.update(primary=ids['dumbbell'],secondary=False,worn=[])
                    next(row for row in start_inventory['items'] if row['id']==ids['dumbbell'])['container']='root'
                    if case in (*fitness.RESTORATION_CASES,'empty-restore'):
                        start_inventory=ground_inventory(ids,inventory);start_inventory.update(primary=ids['dumbbell'])
                        record['startStorage']=dict(storage_snapshot(ids,inventory,'world',True),favorite=prep['storage']['favorite'])
                    record['startEquipment']=start_inventory
            receipt = dict(case=case, inventory=final, before=prep['before'], clinical=clinical(10,.9,1,1) if records else clinical(),
                records=records, violations=[], tailRead=True, frontRead=case not in fitness.IMMEDIATE_CASES, currentExerciseCleared=True,
                serverStopSettled=True, peerConnected=True, removed=ids['dumbbell'] if case=='missing-dumbbell' else False,
                serverSettleMilliseconds=2000)
            if mp:
                receipt.update(peerRead=True, peerBook=prep['peerBook'], peerOnlineID=prep['peerOnlineID'])
            command = dict(menuDispatched=True, nativeDurations=True, minutes=minutes, frontMinutes=0 if case in fitness.IMMEDIATE_CASES else 12,
                waitingNoExercise=True, waitingNoClinicalEffects=True, waitMS=720000,
                activeObserved=bool(exercises), activeCancelled=case in ('active-cancel','active-cancel-restore'), pendingCancelled=mode=='toolkit' and case=='pending-cancel',
                reordered=mode=='toolkit' and case=='pending-reorder', closedUI=case=='closed-ui-restore',
                queueDrained=True, clientCurrentExerciseCleared=True, clientInventory=final, startedOrder=exercises,
                activeAcks=['token'+str(i) for i in range(len(exercises))],
                terminalAcks=[dict(token='token'+str(i), state='canceled') for i in range(len(exercises))])
            command['initialClinical']=copy.deepcopy(prep['before'])
            if case=='empty-restore':
                command.update(nativeStopCalls=1,nativeStopReturns=1)
                command['nativeWorkoutClock']=dict(constructorStartMS=120000,deadlineMS=720000,constructorStartAtRemovalMS=120000,deadlineAtRemovalMS=720000,
                    observedBodyStartMS=120000,observedRemovalMS=720001,source='actual started ISFitnessAction')
                if mode=='native':command['requestNativeClock']=dict(constructorStartMS=0,deadlineMS=600000)
            command['progressSamples']=[dict(exercise=exercise,total=minutes,elapsed=2,fraction=2/minutes,
                startMS=i*700000,sampleMS=i*700000+120000,label=f'2.0 / {minutes} minutes') for i,exercise in enumerate(exercises)] if mode=='toolkit' else []
            command['durationStops']=[dict(startMS=i*700000,endMS=i*700000+minutes*60000,
                stopMS=i*700000+(100000 if case in ('active-cancel','active-cancel-restore') else minutes*60000),confirmed=True)
                for i,exercise in enumerate(exercises)]
            if case=='empty-restore':
                command['durationStops'][0].update(startMS=120000,endMS=720000,stopMS=720001)
                if mode=='toolkit':command['progressSamples'][0].update(startMS=120000,sampleMS=240000)
            if case in ('burpees-30','squats-30'):
                command['durationStopDelayMilliseconds']=0
                command['durationStops'][0]['stopMS']=1800001
                command['durationContinuation']=dict(workoutStartMS=0,workoutEndMS=1800000,
                    reachedNativeClock=1800001,stopNativeClock=1800001,reachedTimestampMilliseconds=1000,
                    continuationNativeClock=1800002,continuationTimestampMilliseconds=1100,delayMilliseconds=100,
                    callback='ISBaseTimedAction.begin',tailId=ids['tail'],nativeAbsent=True,
                    terminalState='canceled' if mp else 'singleplayer',token='token0' if mp else False)
            if case=='late-exhaustion':
                end=1620000
                state=dict(clinical=clinical(10,.243,1,1),enduranceMoodle=3,threshold=2,
                    pressedMovement=False,moving=False,aiming=False,climbing=False,sittingFurniture=False,
                    vehicle=False,dead=False,asleep=False,pressedCancel=False,exerciseStarted=False,exerciseEnded=True,
                    calendarMS=end,durationMS=end,started=True,type='ISFitnessAction',exercise='burpees',minutes=minutes)
                record=records[0]
                record.update(stopMS=end,durationStopMS=end,lastRepMS=end-1000,lastRepDurationMS=end-1000,
                    lastRep=clinical(10,.243,1,1),lastRepBefore=clinical(9,.262,.99,.99),minEndurance=.243,
                    repObservationSource='server exeLooped' if mp else 'SP adjacent native samples',repSampleDelta=1,lastRepEnduranceMoodle=2,
                    postStopXP=dict(baseline=copy.deepcopy(state['clinical']),events=[]),afterXPEventCount=0,
                    after=clinical(10,.243,1,1),stopEntry=copy.deepcopy(state),
                    stopMethod='serverStop' if mp else 'observed-native-removal')
                if mp:record['stopEntry']['threshold']=False;record['stopCallbacks']=dict(serverStop=1)
                receipt.update(tailRead=mode!='native',clinical=copy.deepcopy(record['after']),receiptCalendarMS=end+1000,receiptDurationMS=end+1000)
                command.update(nativeStopCalls=1,nativeStopReturns=1,durationStopDelayMilliseconds=50,
                    tailInitiallyQueued=True,tailPagesAtRequest=99,tailTotalPages=100,tailPagesAtFinish=99 if mode=='native' else 100)
                command['durationStops'][0]['stopMS']=end
                command['exhaustionStop']=dict(state=state,timestampMilliseconds=1000,timing=dict(
                    startMS=0,endMS=minutes*60000,stopMS=end,worldSampleMS=end,stopTimestampMS=1000,confirmed=True,stopping=mp and mode=='toolkit',total=minutes))
                if mode=='toolkit':
                    command['durationContinuation']=dict(workoutStartMS=0,workoutEndMS=minutes*60000,
                        reachedNativeClock=end,stopNativeClock=end,reachedTimestampMilliseconds=1000,
                        continuationNativeClock=end+100,continuationTimestampMilliseconds=1100,delayMilliseconds=100,
                        callback='ISBaseTimedAction.begin',tailId=ids['tail'],nativeAbsent=True,
                        terminalState='canceled' if mp else 'singleplayer',token='token0' if mp else False)
            if case=='pending-reorder' and mode=='toolkit':command['reorderedTailBeforeStart']=True
            if case in fitness.BORROWED_CASES and mode=='toolkit':
                command.update(borrowedTransferProgress=True,borrowedTool=ids['dumbbell'],borrowedSourceBag=ids['bag'])
            if case in fitness.BORROWED_CASES:
                command.update(beforeTail=dict(inventory=copy.deepcopy(final),activation=copy.deepcopy(prep['activation']),nativeClock=1000000,callback='ISBaseTimedAction.begin'),
                               clientActivation=copy.deepcopy(prep['activation']),clientStorage=copy.deepcopy(prep['storage']))
                if case in fitness.RESTORATION_CASES:command['cancelCallback']='ISFitnessUI:CANCEL' if mode=='native' else 'ActionQueue.cancelOperation'
                receipt['activation']=copy.deepcopy(prep['activation']);receipt['storage']=copy.deepcopy(prep['storage'])
                command['beforeTail']['storage']=copy.deepcopy(prep['storage'])
                placed=mode=='native' or case!='pickup-cancel-restore'
                receipt['placements']=[dict(callback='ISDropWorldItemAction.complete',succeeded=True,nativeClock=800000,
                    storage=dict(storage_snapshot(ids,inventory,'world',True),favorite=prep['storage']['favorite']),inventory=ground_inventory(ids,inventory))] if placed else []
                if mode=='native' and case!='empty-restore':
                    # Explicit native cancellation controls retain their observed boundary.
                    boundary=command['beforeTail']
                    boundary['inventory']=ground_inventory(ids,inventory);boundary['inventory'].update(primary=ids['dumbbell'])
                    boundary['storage']=dict(storage_snapshot(ids,inventory,'world',True),favorite=prep['storage']['favorite'])
                    if case in fitness.RESTORATION_CASES:boundary['activation'][str(ids['hammer'])]=False
                if mode=='toolkit':
                    command.update(confirmedPickup=True,confirmedReturn=True,returnCount=1,propEquipObserved=case not in fitness.EARLY_CANCEL_CASES,confirmedPreparation=case=='active-cancel-restore',
                        settlement=dict(phase='cleanup',steps=[dict(phase='prepare',state='earned',started=True,kind='ISDropWorldItemAction',
                            itemId=ids['bag'],itemType='Base.Bag_Schoolbag',observedPreparation=True)] if placed else [],
                            borrowings=[dict(id=ids['dumbbell'],fullType='Base.DumbBell',state='completed')]))
                if mode=='toolkit':
                    command['returnStarts']=[dict(ordinal=1,id=ids['dumbbell'],kind='Base.DumbBell',source='root',
                        destination=ids['bag'],callback='ISBaseTimedAction.begin',nativeClock=900000)]
                if mode=='toolkit':
                    command['recoveryStarts']=[dict(ordinal=1,id=ids['bag'],kind='Base.Bag_Schoolbag',source='world',destination='root',
                        callback='ISBaseTimedAction.begin',nativeClock=850000,storage=dict(storage_snapshot(ids,inventory,'world',True),favorite=prep['storage']['favorite']),
                        inventory=ground_inventory(ids,inventory))] if placed else []
                    command['recoverySettlements']=[dict(steps=[dict(plannedTransfer=True,transferDirection='pickup',kind='ISInventoryTransferAction',
                        itemId=ids['bag'],itemType='Base.Bag_Schoolbag',state='earned',started=True,phase='cleanup')])] if placed else []
                if case=='active-cancel-restore' and mode=='toolkit':
                    command['preparationAtCancel']=dict(steps=[dict(observedPreparation=True,kind=kind,itemId=ids[name],
                        itemType=types[name],state='earned',started=True) for kind,name in (('ISInventoryTransferAction','dumbbell'),('ISUnequipAction','hammer'),
                        ('ISUnequipAction','screwdriver'),('ISUnequipAction','bag'),('ISDropWorldItemAction','bag'),('ISEquipWeaponAction','dumbbell'))])
                if case=='pickup-cancel-restore':
                    command.update(pickupCancelInventory=copy.deepcopy(inventory),pickupCancelStorage=copy.deepcopy(prep['storage']))
                    command.update(pickupCancelled=True,pickupCancel=dict(id=ids['dumbbell'],kind='Base.DumbBell',source=ids['bag'],
                        destination='root',started=True,progress=.25,transaction=5 if mp else 0))
                if case=='placement-cancel-restore':
                    cancel_inventory=copy.deepcopy(inventory)
                    next(row for row in cancel_inventory['items'] if row['id']==ids['dumbbell'])['container']='root'
                    cancel_inventory.update(primary=False,secondary=False,worn=[])
                    command.update(placementCancelled=True,placementCancel=dict(id=ids['bag'],kind='Base.Bag_Schoolbag',started=True,isPlaceItem=True,
                        progress=.25,square=dict(x=1,y=2,z=0),storage=storage_snapshot(ids,inventory,'root',True),inventory=cancel_inventory))
                if mp:
                    receipt['tailStart']=dict(id=ids['tail'],kind='Base.BookFirstAid1',callback='ISReadABook.serverStart',
                        workouts=len(exercises),observerActive=False,inventory=copy.deepcopy(command['beforeTail']['inventory']),
                        activation=copy.deepcopy(command['beforeTail']['activation']),storage=copy.deepcopy(command['beforeTail']['storage']))
            if mode=='native' and case in fitness.ACTIVE_CANCEL_CASES:
                receipt['tailRead']=False;receipt.pop('tailStart',None)
                command.pop('beforeTail',None)
                command.update(cancelCallback='ISFitnessUI:CANCEL',durationStops=[],nativeStopCalls=1,nativeStopReturns=1,
                    nativeTailPagesAtFinish=99,nativeActiveCancel=dict(callback='ISFitnessUI:CANCEL',kind='ISFitnessAction',started=True,
                        at=1000,nativeClock=100000,actionRef='fitness'+str(n),nativeRef='native-fitness'+str(n),
                        tailId=ids['tail'],tailRetained=True,tailPages=99,tailTotalPages=100))
            variant = self.selection.get('options', {}).get('fitness_editor_toggles', {}).get(case)
            if variant:
                command.update(editorTransitions=[],editorEnabled=False)
                if mode=='toolkit':
                    kind,item,item_type={'active-cancel-restore':('ISFitnessAction',False,False),
                        'pickup-cancel-restore':('ISInventoryTransferAction',ids['dumbbell'],'Base.DumbBell'),
                        'placement-cancel-restore':('ISDropWorldItemAction',ids['bag'],'Base.Bag_Schoolbag')}[case]
                    cancel=dict(case=case,boundary='accepted-cancel',at=20,nativeClock=800000,actionRef='cancel'+str(n),
                        currentRef='cancel'+str(n),nativeRef='native-cancel'+str(n),kind=kind,itemId=item,itemType=item_type,
                        token='owner'+str(n),generation=5,tailRef='tail'+str(n),tailId=ids['tail'],tailRetained=True,
                        requestRetained=True,drainingAction=True,requiredStep=False)
                    command['editorCancelBoundary']=cancel
                    command['editorTransitions']=[dict(cancel,enabled=False,generationBefore=5,generationAfter=6)]
                    if variant=='reenable-during-cleanup':
                        cleanup=dict(cancel,boundary='cleanup-current',at=30,nativeClock=850000,actionRef='cleanup'+str(n),
                            currentRef='cleanup'+str(n),nativeRef='native-cleanup'+str(n),kind='ISInventoryTransferAction',
                            itemId=ids['dumbbell'],itemType='Base.DumbBell',token='cleanup-owner'+str(n),generation=6,
                            requestRetained=False,drainingAction=True,requiredStep=True)
                        command['editorCleanupBoundary']=cleanup
                        command['editorTransitions'].append(dict(cleanup,enabled=True,generationBefore=6,generationAfter=6))
                        command['editorEnabled']=True
            if variant:
                command['settledLedgers']=[]
                if mode=='toolkit':
                    command['settlement']['generation']=5
                    if command['recoverySettlements']:command['recoverySettlements'][0]['generation']=6
                    roles=['borrowed-return'] if case=='pickup-cancel-restore' else ['carrier-recovery','borrowed-return']
                    for ordinal,role in enumerate(roles,1):
                        carrier=role=='carrier-recovery'
                        original=copy.deepcopy(command['settlement'])
                        if carrier:original['borrowings'][0]['state']='active'
                        action_state=copy.deepcopy(command['recoverySettlements'][0]) if carrier else dict(generation=6,phase='cleanup',borrowings=[],
                            steps=[dict(plannedTransfer=True,kind='ISInventoryTransferAction',itemId=ids['dumbbell'],itemType='Base.DumbBell',
                                        state='earned',started=True,phase='cleanup')])
                        command['settledLedgers'].append(dict(case=case,ordinal=ordinal,boundary='Lifecycle.settled',source='Settlement.operationState',
                            at=40 if carrier else 50,nativeClock=860000 if carrier else 950000,role=role,kind='ISInventoryTransferAction',
                            itemId=ids['bag'] if carrier else ids['dumbbell'],itemType='Base.Bag_Schoolbag' if carrier else 'Base.DumbBell',
                            actionRef=role+str(n),currentRef=role+str(n),nativeRef='native-'+role+str(n),token='settled-token-'+role+str(n),
                            generation=6,requiredStep=True,drainingAction=True,completionState='ready',originalState=original,actionState=action_state))
                    boundary=command.get('editorCleanupBoundary',{})
                    if boundary.get('kind')=='ISInventoryTransferAction':
                        row=next(row for row in command['settledLedgers'] if row['itemId']==boundary['itemId'])
                        row['nativeRef']=boundary['nativeRef']
            raw.append(('PREPARED', prep))
            if case in ('missing-dumbbell', 'exhaustion'):
                mutation = dict(case=case, removed=ids['dumbbell'] if case=='missing-dumbbell' else False,
                                endurance=.01 if case=='exhaustion' else 1)
                command.update(mutationObserved=True, mutation=mutation);raw.append(('MUTATED',mutation))
            raw.append(('VERIFIED',receipt))
            rows.append(dict(event='case', id=case, status='passed', reason=None, command=command, receipt=receipt))
        rows.append(dict(event='complete', cases=cases, expected=len(cases), performed=len(cases), failed=0, skipped=0))
        rows = [dict(row, suite='fitness', actor='client1', kind=self.selection['kind'], mode=mode) for row in rows]
        return rows, raw, peers


    def test_native_active_ui_cancel_discards_tail_with_partial_effects_and_exact_final_restoration(self):
        for kind in ('sp','mp'):
            self.selection.update(mode='native',kind=kind,cases=list(fitness.ACTIVE_CANCEL_CASES),clients=2 if kind=='mp' else 1,
                languages=['EN','RU'] if kind=='mp' else ['EN'],options={'mp_host':True} if kind=='mp' else {})
            report=self.verify();self.assertEqual(report['issues'],[])
            self.assertTrue(all(row['outcome']['nativeTailCancelledVerified'] and not row['outcome']['independentTailPreservedVerified']
                                for row in report['outcomes']))
            for case in fitness.ACTIVE_CANCEL_CASES:
                self.selection['cases']=[case]
                changes={
                    'missing witness':lambda c,r:c.pop('nativeActiveCancel'),
                    'tail survived':lambda c,r:r.update(tailRead=True),
                    'tail started':lambda c,r:c.update(beforeTail={}),
                    'authority tail started':lambda c,r:r.update(tailStart={}),
                    'tail pages consumed':lambda c,r:c.update(nativeTailPagesAtFinish=100),
                    'tail not originally present':lambda c,r:c['nativeActiveCancel'].update(tailRetained=False),
                    'wrong tail':lambda c,r:c['nativeActiveCancel'].update(tailId=999),
                    'wrong callback':lambda c,r:c['nativeActiveCancel'].update(callback='forceComplete'),
                    'early witness':lambda c,r:c['nativeActiveCancel'].update(nativeClock=-1),
                    **({'late witness':lambda c,r:c['nativeActiveCancel'].update(nativeClock=100001)} if kind=='sp' else {}),
                    'missing stop':lambda c,r:c.update(nativeStopCalls=0),
                    'extra stop':lambda c,r:c.update(nativeStopCalls=2),
                    'missing stop return':lambda c,r:c.update(nativeStopReturns=0),
                    'extra stop return':lambda c,r:c.update(nativeStopReturns=2),
                    'queue not empty':lambda c,r:c.update(queueDrained=False),
                    'unrestored hands':lambda c,r:r['inventory'].update(primary=999),
                    'no repetitions':lambda c,r:r['records'][0].update(reps=0),
                    'full workout':lambda c,r:r['records'][0].update(durationStopMS=600000),
                    'invented timer stop':lambda c,r:c.update(durationStops=[{}]),
                }
                for label,change in changes.items():
                    evidence=copy.deepcopy(self.evidence());row=evidence[0][1];change(row['command'],row['receipt'])
                    with self.subTest(kind=kind,case=case,change=label):self.assertTrue(self.verify(evidence)['issues'])
        self.selection.update(mode='toolkit',kind='sp',clients=1,languages=['EN'],options={},cases=['active-cancel-restore'])
        evidence=self.evidence();evidence[0][1]['receipt']['tailRead']=False
        self.assertTrue(self.verify(evidence)['issues'],'Toolkit cancellation must still preserve the independent tail')
        self.selection.update(mode='native',cases=list(fitness.EARLY_CANCEL_CASES))
        self.assertEqual(self.verify()['issues'],[])
        for case in fitness.EARLY_CANCEL_CASES:
            self.selection['cases']=[case];evidence=self.evidence();evidence[0][1]['receipt']['tailRead']=False
            with self.subTest(early_case=case):self.assertTrue(self.verify(evidence)['issues'])

    def test_source_native_ui_cancel_keeps_callbacks_and_reaches_real_base_queue_reset(self):
        try:
            from lupa.lua51 import LuaRuntime
        except ImportError:
            self.skipTest('Lupa is required for real native callback checks')
        game=os.environ.get('PZ_GAME')
        if not game or not (Path(game)/'media/lua/client/ISUI/ISFitnessUI.lua').is_file():
            self.skipTest('PZ_GAME with current native Lua sources is required')
        source=(ROOT/'tests/test_action_queue_fitness.lua').read_text()
        prefix=source[:source.index(' -- B42.21 SyncClockPacket.processClient')]
        lua=LuaRuntime();lua.globals().ProjectRoot=str(ROOT);lua.globals().NativeActionRoot=str(Path(game)/'media/lua')
        lua.globals()['print']=lambda *values:None
        lua.execute(prefix+"""
            reset();enabled=false;client=false;item('DumbBell')
            local body,reader=nativeWorkout('bicepscurl',10)
            local click,stop,baseStop=ISFitnessUI.onClick,ISFitnessAction.stop,ISBaseTimedAction.stop
            body:update();now=now+3500;body:update()
            local stops=nativeStops
            window:onClick({internal='CANCEL'})
            assert(nativeStops==stops+1,'actual UI CANCEL did not call its captured native forceStop')
            local timing=assert(fitnessQueue.timing(body))
            assert(timing.stopMS==nil and timing.activeMS>0 and timing.activeMS<600000,
                'direct native object stop fabricated a full class-level timer stop')
            body:stop();activeNative=nil
            assert(#q.queue==0 and q.current==nil and q.queue[1]~=reader,
                'actual Base.stop failed to reset the independent native tail')
            assert(ISFitnessUI.onClick==click and ISFitnessAction.stop==stop and ISBaseTimedAction.stop==baseStop,
                'native cancellation check replaced the callbacks under test')
        end
        """)

    def test_settled_ledger_requires_exact_terminal_dtos_and_before_tail_order(self):
        for case in fitness.RESTORATION_CASES:
            self.selection.update(cases=[case],options={'fitness_editor_toggles':{case:'reenable-during-cleanup'}})
            self.assertEqual(self.verify()['issues'],[])
            changes={
                'missing rows':lambda c:c.pop('settledLedgers'),
                'missing return row':lambda c:c['settledLedgers'].pop(),
                'fabricated completed flag':lambda c:c['settledLedgers'][-1]['originalState']['borrowings'][0].update(state='active'),
                'unearned action':lambda c:c['settledLedgers'][-1]['actionState']['steps'][0].update(state='pending'),
                'wrong item':lambda c:c['settledLedgers'][-1].update(itemId=999),
                'wrong native':lambda c:c['settledLedgers'][-1].update(nativeRef='foreign-native'),
                'wrong current':lambda c:c['settledLedgers'][-1].update(currentRef='foreign'),
                'wrong source':lambda c:c['settledLedgers'][-1].update(source='inventory-inference'),
                'wrong boundary':lambda c:c['settledLedgers'][-1].update(boundary='Lifecycle.started'),
                'not ready':lambda c:c['settledLedgers'][-1].update(completionState='waiting'),
                'not draining':lambda c:c['settledLedgers'][-1].update(drainingAction=False),
                'not required':lambda c:c['settledLedgers'][-1].update(requiredStep=False),
                'before cancel':lambda c:c['settledLedgers'][-1].update(at=19),
                'after tail':lambda c:c['settledLedgers'][-1].update(nativeClock=1000001),
                'wrong generation':lambda c:c['settledLedgers'][-1].update(generation=7),
                'duplicate row':lambda c:c['settledLedgers'].append(copy.deepcopy(c['settledLedgers'][-1])),
            }
            if case!='pickup-cancel-restore':
                changes.update({'missing recovery DTO':lambda c:c.update(recoverySettlements=[False]),
                    'unearned recovery DTO':lambda c:c['settledLedgers'][0]['actionState']['steps'][0].update(state='pending'),
                    'reversed order':lambda c:c['settledLedgers'].reverse()})
                # An immutable raw mismatch, rather than a same-item reenable witness,
                # detects foreign native identities on off-only terminal rows below.
                changes.pop('wrong native')
            for label,change in changes.items():
                evidence=copy.deepcopy(self.evidence());change(evidence[0][1]['command'])
                with self.subTest(case=case,change=label):self.assertTrue(self.verify(evidence)['issues'])

    def test_real_settled_lifecycle_captures_completed_return_and_earned_recovery_before_retirement(self):
        try:
            from lupa.lua51 import LuaRuntime
        except ImportError:
            self.skipTest('Lupa is required for real settled-ledger topology')
        game=os.environ.get('PZ_GAME')
        if not game or not (Path(game)/'media/lua/client/ISUI/ISFitnessUI.lua').is_file():
            self.skipTest('PZ_GAME with current native Lua sources is required')
        fixture=(ROOT/'tests/test_action_queue_fitness.lua').read_text()
        prefix=fixture[:fixture.index('-- Queue-off Fitness restores each original hand')]
        # Keep the fixture's production Queue completion wrapper with its modeled
        # native advancement; Java action construction is outside this regression.
        start=fixture.index('local coreSource=read(')
        prefix+=fixture[start:fixture.index('ISInventoryPaneContextMenu.getContainers=',start)]
        start=fixture.index('local function runCurrent(q)')
        executor=fixture[start:fixture.index('local function expand(',start)].replace('local function runCurrent(q)','local function runSettled(q)',1)
        # Reuse its native transfer/receipt model, then exercise production
        # Lifecycle advancement instead of the old fixture's manual removal.
        executor=executor.replace('action.action=nativeAction()', 'action.action=nativeAction();nativePresent[action.action]=true',1)
        executor=executor.replace('lifecycle.reset(q) -- The fixture advances only after the modeled native removal.\n    removeCurrent(q);return action',
            "if not client then assert(lifecycle.begin(action,'complete'));lifecycle.finish(action,'complete',true)end\n"
            "    assert(lifecycle.deferCompletion(q,action))\n"
            "    assert(lifecycle.flush(q)=='waiting','native Java removal was not required')\n"
            "    nativePresent[action.action]=nil\n"
            "    assert(lifecycle.flush(q)=='completed','paid native transfer did not reach settled observation')\n"
            "    return action")
        lua=LuaRuntime();lua.globals().ProjectRoot=str(ROOT);lua.globals().NativeActionRoot=str(Path(game)/'media/lua')
        lua.globals()['print']=lambda *values:None
        lua.execute(prefix+"\ndo\nlocal nativePresent={}\n"+executor+"""
            reset()
            local held=item('Axe',nil,nil,true);local carrier=item('Bag_Schoolbag',nil,'BACK');local prop=item('DumbBell',carrier.inner)
            player.primary,player.secondary=held,held;player.worn.BACK=carrier
            local requestAction,owner=request('bicepscurl',10);expand(requestAction,owner);local body=reachExercise(owner)
            local ending=head();ISTimedActionQueue.add(ending)
            local optionalScope=settlement.deferred(player,body.toolkitQueueOperation)
            assert(settlement.remember(optionalScope,body,{knownInputs=true,items={}}))
            local optionalContext=assert(settlement.context(optionalScope))
            -- Only a genuinely completed workout earns automatic restoration.
            endNaturally(body)
            player.getCharacterActions=function()return {contains=function(_,a)return nativePresent[a]==true end}end
            local snapshots={}
            local recovery
            assert(lifecycle.registerObserver('fitness-terminal-proof-regression',{
                started=function(a)
                    if a.Type=='ISInventoryTransferAction'and a.item==carrier then recovery=a end
                end,
                settled=function(a)
                    assert(owner.current==a and owner.queue[1]==a and not nativePresent[a.action])
                    if a.Type~='ISInventoryTransferAction'or (a.item~=carrier and a.item~=prop)then return end
                    assert(settlement.completionState(owner,a)=='ready','unconfirmed native effect reached settled')
                    local original=assert(settlement.operationState(requestAction))
                    local completed=assert(settlement.operationState(a))
                    snapshots[#snapshots+1]={role=a.item==carrier and 'carrier-recovery'or 'borrowed-return',
                        originalState=original,actionState=completed}
                end}))
            removeCurrent(owner) -- Model the stopped workout leaving the native queue.
            for _=1,20 do
                local action=assert(owner.current);if action==ending then break end
                if action.Type=='ISInventoryTransferAction'then runSettled(owner)else runCurrent(owner)end
            end
            assert(owner.current==ending and prop:getContainer()==carrier.inner and player.worn.BACK==carrier)
            assert(#snapshots==2,'real terminal DTOs were not captured before cleanup retirement')
            assert(snapshots[1].role=='carrier-recovery'and snapshots[2].role=='borrowed-return')
            local returned=snapshots[2].originalState.borrowings
            assert(#returned==1 and returned[1].id==prop:getID()and returned[1].fullType=='Base.DumbBell'
                and returned[1].state=='completed','completed loan was fabricated from an inventory snapshot')
            local earned=0
            for _,step in ipairs(snapshots[1].actionState.steps)do
                if step.plannedTransfer and step.transferDirection=='pickup'and step.itemId==carrier:getID()
                    and step.state=='earned'and step.started then earned=earned+1 end
            end
            assert(earned==1,'exact native carrier receipt was not earned before snapshot')
            -- Invalidate only after all naturally earned work has completed.
            enabled=false;settlement.invalidateEditor(owner);owner.toolkitOperationsInvalid=true
            assert(settlement.operationState(requestAction)==nil and settlement.operationState(recovery)==nil,
                'regression did not cross the old live-API retirement boundary')
            enabled=true;assert(not settlement.isLive(optionalContext),'terminal observation revived stale optional permission')
            assert(returned[1].state=='completed'and snapshots[1].actionState.steps~=nil,
                'immutable value snapshots disappeared with their live capabilities')
        end
        """)

    def test_settled_raw_evidence_cannot_be_missing_duplicated_foreign_or_after_publication(self):
        self.selection.update(cases=list(fitness.RESTORATION_CASES),options={'fitness_editor_toggles':{
            case:'off-after-cancel' for case in fitness.RESTORATION_CASES}})
        self.assertEqual(self.verify()['issues'],[])
        original=(self.root/'client1-launch.log').read_text();lines=original.splitlines()
        rows=[line for line in lines if '[FITNESS_TEST] SETTLED_LEDGER 'in line]
        variants=[original.replace(rows[0]+'\n',''),original.replace(rows[0],rows[0]+'\n'+rows[0]),
            original.replace(rows[0],rows[0].replace('native-carrier-recovery','foreign-native')),
            '\n'.join([line for line in lines if line not in rows]+rows),
            original.replace(rows[0],rows[0].replace('Lifecycle.settled','Lifecycle.started'))]
        for ordinal,text in enumerate(variants):
            (self.root/'client1-launch.log').write_text(text)
            with self.subTest(change=ordinal):self.assertTrue(fitness.verify(self.root,self.selection,{})['issues'])
        self.selection.update(mode='native')
        evidence=self.evidence();evidence[0][1]['command']['settledLedgers']=[{}]
        self.assertTrue(self.verify(evidence)['issues'],'native controls cannot borrow Toolkit terminal proof')

    def test_p4_free_storage_requires_exact_pack_and_runtime_absence(self):
        pick = dict(self.selection, cases=['empty-restore'], options={'fitness_restoration_provider': 'native-returns'})
        with self.assertRaises(ValueError):
            fitness.validate(pick)
        pick['mods'] = [mod for mod in fitness.MODS if mod != 'P4TidyUpMeister']
        fitness.validate(pick)
        for changes in (dict(mods=pick['mods'][1:]), dict(cases=['storage-peer-pickup'])):
            with self.assertRaises(ValueError):
                fitness.validate(dict(pick, **changes))

    def test_p4_free_interrupted_workout_preserves_native_gear_without_returns(self):
        self.selection.update(cases=['active-cancel-restore'])
        rows, raw, _ = self.evidence()
        row = rows[1]
        prep = next(value for marker, value in raw if marker == 'PREPARED')
        command, receipt = row['command'], row['receipt']
        expected = ground_inventory(prep['items'], prep['inventory'])
        expected['primary'] = prep['items']['dumbbell']
        ground = storage_snapshot(prep['items'], prep['inventory'], 'world', True)
        activation = {str(prep['items']['hammer']): False}
        receipt.update(inventory=expected, storage=ground, activation=activation)
        command.update(clientInventory=expected, clientStorage=ground, clientActivation=activation,
                       returnStarts=[], recoveryStarts=[], recoverySettlements=[], returnCount=0, confirmedReturn=False)
        command['beforeTail'].update(inventory=copy.deepcopy(expected), storage=copy.deepcopy(ground), activation=activation)
        selection = {**self.selection, 'options': {'fitness_restoration_provider': 'native-returns'}}
        self.assertEqual([], fitness._case('active-cancel-restore', row, prep, receipt, selection))
        for field in ('clientStorage', 'clientInventory'):
            broken = copy.deepcopy(row)
            broken['command'][field] = copy.deepcopy(prep['storage'] if field == 'clientStorage' else prep['inventory'])
            with self.subTest(field=field):
                self.assertTrue(fitness._case('active-cancel-restore', broken, prep, broken['receipt'], selection))
        broken = copy.deepcopy(row)
        broken['command']['returnStarts'] = [{}]
        self.assertTrue(fitness._case('active-cancel-restore', broken, prep, broken['receipt'], selection))

        for path, wrong in [
                (('command', 'confirmedPreparation'), False),
                (('command', 'confirmedPickup'), False),
                (('command', 'propEquipObserved'), False),
                (('command', 'preparationAtCancel', 'steps'), []),
                (('command', 'preparationAtCancel', 'steps', 0, 'itemId'), prep['items']['bag']),
                (('command', 'preparationAtCancel', 'steps', 0, 'state'), 'waiting'),
                (('command', 'cancelCallback'), 'ISFitnessUI:CANCEL'),
                (('command', 'beforeTail', 'callback'), 'synthetic'),
                (('receipt', 'placements'), []),
                (('receipt', 'placements', 0, 'succeeded'), False),
                (('receipt', 'placements', 0, 'callback'), 'synthetic')]:
            broken = copy.deepcopy(row)
            target = broken
            for key in path[:-1]:
                target = target[key]
            target[path[-1]] = wrong
            with self.subTest(evidence=path):
                self.assertTrue(fitness._case('active-cancel-restore', broken, prep, broken['receipt'], selection))
        broken_prep = copy.deepcopy(prep)
        broken_prep['activation'][str(prep['items']['hammer'])] = False
        self.assertTrue(fitness._case('active-cancel-restore', row, broken_prep, receipt, selection),
                        'final Torch off cannot replace the original lit Torch setup')

        selection['options']['fitness_switch_off_during_pickup'] = True
        self.assertTrue(fitness._case('active-cancel-restore', row, prep, receipt, selection),
                        'final Torch off cannot replace the requested explicit Turn Off witness')
        command['switchOff'] = dict(item=prep['items']['hammer'], pickup=prep['items']['dumbbell'],
                                    progress=.5, held=True, active=False)
        self.assertEqual([], fitness._case('active-cancel-restore', row, prep, receipt, selection))
        for field, wrong in [('item', prep['items']['screwdriver']), ('pickup', prep['items']['bag']),
                             ('progress', 0), ('progress', 1.1), ('held', False), ('active', True)]:
            broken = copy.deepcopy(row)
            broken['command']['switchOff'][field] = wrong
            with self.subTest(switchOff=field, value=wrong):
                self.assertTrue(fitness._case('active-cancel-restore', broken, prep, broken['receipt'], selection))

    def test_editor_toggle_selection_is_explicit_and_restricted(self):
        self.selection['cases']=list(fitness.RESTORATION_CASES)
        self.selection['options']['fitness_editor_toggles']={case:'off-after-cancel' for case in fitness.RESTORATION_CASES}
        fitness.validate(self.selection)
        for value in ({}, [], {'empty':'off-after-cancel'}, {'active-cancel-restore':'off'},
                      {'pickup-cancel-restore':True}, {'absent':'reenable-during-cleanup'}):
            with self.subTest(value=value),self.assertRaises(ValueError):
                candidate=copy.deepcopy(self.selection);candidate['options']['fitness_editor_toggles']=value
                fitness.validate(candidate)
        self.selection['cases']=['active-cancel-restore']
        with self.assertRaises(ValueError):fitness.validate(self.selection)

    def test_editor_toggle_variants_keep_all_three_existing_case_oracles(self):
        for mode in ('toolkit','native'):
            for kind in ('sp','mp'):
                for variant in ('off-after-cancel','reenable-during-cleanup'):
                    self.selection.update(mode=mode,kind=kind,cases=list(fitness.RESTORATION_CASES),
                        clients=2 if kind=='mp' else 1,languages=['EN','RU'] if kind=='mp' else ['EN'],
                        options=dict(fitness_editor_toggles={case:variant for case in fitness.RESTORATION_CASES},
                                     **({'mp_host':True} if kind=='mp' else {})))
                    with self.subTest(mode=mode,kind=kind,variant=variant):
                        fitness.validate(self.selection)
                        self.assertEqual(self.verify()['issues'],[])

    def test_editor_toggles_allow_mixed_variants_and_selected_subsets_in_one_session(self):
        self.selection.update(cases=list(fitness.RESTORATION_CASES),options={'fitness_editor_toggles':{
            'active-cancel-restore':'off-after-cancel','pickup-cancel-restore':'reenable-during-cleanup',
            'placement-cancel-restore':'off-after-cancel'}})
        fitness.validate(self.selection);self.assertEqual(self.verify()['issues'],[])
        self.selection['options']['fitness_editor_toggles']={'pickup-cancel-restore':'reenable-during-cleanup'}
        fitness.validate(self.selection);self.assertEqual(self.verify()['issues'],[])

    def test_editor_toggle_rejects_missing_early_foreign_and_lost_cleanup_evidence(self):
        for case in fitness.RESTORATION_CASES:
            for variant in ('off-after-cancel','reenable-during-cleanup'):
                self.selection.update(cases=[case],options={'fitness_editor_toggles':{case:variant}})
                changes={
                    'missing transitions':lambda c:c.pop('editorTransitions'),
                    'missing cancel':lambda c:c.pop('editorCancelBoundary'),
                    'wrong action':lambda c:c['editorTransitions'][0].update(actionRef='foreign'),
                    'wrong native':lambda c:c['editorTransitions'][0].update(nativeRef='foreign'),
                    'wrong token':lambda c:c['editorTransitions'][0].update(token='foreign'),
                    'not current':lambda c:c['editorCancelBoundary'].update(currentRef='foreign'),
                    'early toggle':lambda c:c['editorTransitions'][0].update(at=19),
                    'late toggle':lambda c:c['editorTransitions'][0].update(at=71),
                    'lost tail':lambda c:c['editorTransitions'][0].update(tailRetained=False),
                    'lost request':lambda c:c['editorCancelBoundary'].update(requestRetained=False),
                    'lost drain':lambda c:c['editorCancelBoundary'].update(drainingAction=False),
                    'wrong cancel item':lambda c:c['editorCancelBoundary'].update(itemId=999),
                    'generation revoked':lambda c:c['editorTransitions'][0].update(generationAfter=4),
                    'generation skipped':lambda c:c['editorTransitions'][0].update(generationAfter=7),
                    'extra transition':lambda c:c['editorTransitions'].append(copy.deepcopy(c['editorTransitions'][0])),
                    'wrong final setting':lambda c:c.update(editorEnabled=variant!='reenable-during-cleanup'),
                    'late restoration':lambda c:c['beforeTail']['inventory'].update(primary=False),
                }
                if variant=='reenable-during-cleanup':
                    changes.update({
                        'missing cleanup':lambda c:c.pop('editorCleanupBoundary'),
                        'missing reenable':lambda c:c['editorTransitions'].pop(),
                        'wrong cleanup action':lambda c:c['editorTransitions'][1].update(actionRef='foreign'),
                        'not required':lambda c:c['editorCleanupBoundary'].update(requiredStep=False),
                        'not draining':lambda c:c['editorCleanupBoundary'].update(drainingAction=False),
                        'foreign cleanup item':lambda c:c['editorCleanupBoundary'].update(itemId=999),
                        'early cleanup':lambda c:c['editorCleanupBoundary'].update(at=20),
                        'changed generation':lambda c:c['editorTransitions'][1].update(generationAfter=7),
                        'request retained':lambda c:c['editorCleanupBoundary'].update(requestRetained=True),
                    })
                for name,change in changes.items():
                    evidence=copy.deepcopy(self.evidence());change(evidence[0][1]['command'])
                    with self.subTest(case=case,variant=variant,change=name):self.assertTrue(self.verify(evidence)['issues'])

    def test_editor_immediate_disable_generation_can_be_unchanged_or_invalidated_once(self):
        for case in fitness.RESTORATION_CASES:
            for variant in ('off-after-cancel','reenable-during-cleanup'):
                self.selection.update(cases=[case],options={'fitness_editor_toggles':{case:variant}})
                for generation in (5,6):
                    evidence=self.evidence();command=evidence[0][1]['command']
                    command['editorTransitions'][0]['generationAfter']=generation
                    with self.subTest(case=case,variant=variant,generation=generation):
                        self.assertEqual(self.verify(evidence)['issues'],[])
                if variant=='reenable-during-cleanup':
                    for generation in (5,7):
                        evidence=self.evidence();command=evidence[0][1]['command']
                        command['editorCleanupBoundary']['generation']=generation
                        command['editorTransitions'][1].update(generation=generation,generationBefore=generation,generationAfter=generation)
                        with self.subTest(case=case,cleanup_generation=generation):
                            self.assertTrue(self.verify(evidence)['issues'])

    def test_lua_editor_toggle_waits_for_accepted_cancel_and_required_current_cleanup(self):
        try:
            from lupa import LuaRuntime
        except ImportError:
            self.skipTest('Lupa is required for editor-toggle boundary checks')
        source=(ROOT/'tests/native_queue/fitness/client/ZZFitnessQueue.lua').read_text()
        lua=LuaRuntime()
        lua.execute('assert(load(...))',source)
        lua.execute("""
            native=false;now=20;clock=800000;case=function()return 'active-cancel-restore'end
            config={options={fitness_editor_toggles={['active-cancel-restore']='reenable-during-cleanup'}}}
            command={editorTransitions={}};tail={};state={ids={items={tail=100}}}
            item={getID=function()return 104 end,getFullType=function()return 'Base.DumbBell'end}
            action={Type='ISFitnessAction',action={},toolkitQueueOperation={}}
            current=action;q={current=action,queue={action,tail},toolkitOperationGeneration=5,
                indexOf=function(self,value)for i,row in ipairs(self.queue)do if row==value then return i end end;return -1 end}
            queue=function()return q end;getTimestampMs=function()return now end;O={clock=function()return clock end}
            Settlement={drainingAction=function(a)return a.draining==true end,requiredStep=function(a)return a.required==true end}
            enabled=true;setCount=0
            option={setValue=function(self,value)setCount=setCount+1;enabled=value end}
            PZAPI={ModOptions={getOptions=function()return {getOption=function()return option end}end}}
            T={Settings={actionQueue=function()return enabled end}}
            API={cancelOperation=function(queue,a)assert(a==current);q.toolkitGroupCancel={};a.draining=true;return true end}
            raw=function()end
        """)
        start=source.index('local function editorToggle()');end=source.index('local function run(',start)
        lua.execute(source[start:end].replace('local function ','function '))
        lua.execute("""
            editorCleanup(current);assert(setCount==0 and enabled)
            cancel(action,'rejected');assert(setCount==1 and not enabled and #command.editorTransitions==1)
            local off=command.editorTransitions[1]
            assert(off.actionRef==tostring(action)and off.nativeRef==tostring(action.action)
                and off.token==tostring(action.toolkitQueueOperation)and off.requestRetained and off.tailRetained
                and off.generationBefore==5 and off.generationAfter==5)
            cleanup={Type='ISInventoryTransferAction',item=item,action={},toolkitQueueOperation={},draining=true,
                isStarted=function(self)return self.started==true end}
            -- The next native begin/tick observes the disabled option and invalidates once.
            q.toolkitOperationGeneration=6
            now=30;clock=850000;q.current=cleanup;q.queue={cleanup,tail};q.toolkitGroupCancel=nil
            editorCleanup(cleanup);assert(setCount==1)
            cleanup.started=true;editorCleanup(cleanup);assert(setCount==1)
            cleanup.required=true;q.current=action;editorCleanup(cleanup);assert(setCount==1)
            q.current=cleanup;editorCleanup(cleanup);assert(setCount==2 and enabled and #command.editorTransitions==2)
            local on=command.editorTransitions[2]
            assert(on.drainingAction and on.requiredStep and not on.requestRetained and on.tailRetained
                and on.generationBefore==6 and on.generationAfter==6 and on.actionRef==tostring(cleanup))
            editorCleanup(cleanup);assert(setCount==2)
            native=true;command.editorTransitions={};editorCleanup(cleanup);assert(setCount==2)
        """)

    def test_lua_editor_reenable_accepts_real_inherited_cleanup_without_root_marker(self):
        try:
            from lupa.lua51 import LuaRuntime
        except ImportError:
            self.skipTest('Lupa is required for the actual settlement cleanup topology')
        lua=LuaRuntime();lua.globals().ProjectRoot=str(ROOT)
        settlement_test=(ROOT/'tests/test_action_queue_settlement.lua').read_text()
        # Reuse the real Settlement fixture, then retain an actual command and
        # inherit its private proof into a native child through production code.
        lua.execute(settlement_test[:settlement_test.index('-- Deferred native producers')]+"""
            s=setup(false);T=PZSurvivorToolkit;Settlement=s.settlement
            s.current.Type='ISFitnessAction'
            T.ActionQueuePolicy.inspect=function()return {}end
            T.ActionQueuePolicy.editUnchanged=function(q,snapshot)return q==s.queue and snapshot==s.queue end
            T.ActionQueueOperations.invalidateQueue=function(q)
                q.toolkitOperationGeneration=(q.toolkitOperationGeneration or 0)+1
                for _,a in ipairs(q.queue)do a.toolkitQueueOperation.toolkitCancelled=true end
            end
            parent={Type='ISQueueActionsAction',character=s.player,toolkitQueueOperation=s.token,action={}}
            s.settlement.register('test-earned-command',{retain=function(a)return a==parent end})
            s.queue.queue={s.current,parent,s.tail}
            local request={action=s.current,token=s.token}
            assert(s.settlement.admitCancellation(s.queue,request,{allowed=true,first=1,snapshot=s.queue}))
            s.queue.toolkitGroupCancel=request;s.token.toolkitCancelled=true;s.player.queueEnabled=false
            s.settlement.invalidateEditor(s.queue)
            assert(s.settlement.finish(s.queue,request,s.discard))
            assert(s.settlement.isCleanup(parent)and s.settlement.requiredStep(parent))
            s.settlement.completeCancellation(s.queue,s.current)
            table.remove(s.queue.queue,1);s.queue.current=parent;s.queue.toolkitGroupCancel=nil
            s.settlement.bindCancellation(parent)
            child={Type='ISEquipWeaponAction',character=s.player,toolkitQueueOperation=parent.toolkitQueueOperation,
                item=s.item(104,s.root),action={},isStarted=function()return true end}
            assert(s.settlement.inheritCleanup(child,parent))
            table.insert(s.queue.queue,2,child)
            s.settlement.completeCancellation(s.queue,parent)
            table.remove(s.queue.queue,1);s.queue.current=child;s.settlement.bindCancellation(child)
            assert(not s.settlement.isCleanup(child)and s.settlement.requiredStep(child)and s.settlement.drainingAction(child),
                'regression must exercise a real inherited child without its root cleanup marker')
            native=false;tail=s.tail;state={ids={items={tail=100}}};command={editorTransitions={{}}}
            case=function()return 'active-cancel-restore'end
            config={options={fitness_editor_toggles={['active-cancel-restore']='reenable-during-cleanup'}}}
            queue=function()return s.queue end
            s.queue.indexOf=function(self,value)for i,a in ipairs(self.queue)do if a==value then return i end end;return -1 end
            O={clock=function()return 1000 end};setCount=0
            PZAPI={ModOptions={getOptions=function()return {getOption=function()return {
                setValue=function(self,value)s.player.queueEnabled=value;setCount=setCount+1 end}end}end}}
            raw=function()end
        """)
        source=(ROOT/'tests/native_queue/fitness/client/ZZFitnessQueue.lua').read_text()
        start=source.index('local function editorToggle()');end=source.index('local function cancel(',start)
        lua.execute(source[start:end].replace('local function ','function '))
        lua.execute("""
            editorCleanup(child)
            assert(setCount==1 and s.player.queueEnabled and #command.editorTransitions==2,
                'real inherited native cleanup failed to reenable the requested editor')
            local witness=command.editorCleanupBoundary
            assert(witness.requiredStep and witness.drainingAction and witness.actionRef==tostring(child)
                and witness.nativeRef==tostring(child.action)and witness.tailRetained and not witness.requestRetained)
            editorCleanup(child);assert(setCount==1,'one cleanup child toggled twice')
        """)

    def test_editor_raw_logs_must_match_and_precede_the_published_case(self):
        self.selection.update(cases=['active-cancel-restore'],options={'fitness_editor_toggles':{'active-cancel-restore':'reenable-during-cleanup'}})
        self.assertEqual(self.verify()['issues'],[])
        original=(self.root/'client1-launch.log').read_text()
        lines=original.splitlines();markers=[line for line in lines if '[FITNESS_TEST] EDITOR_'in line]
        variants=[original.replace(markers[1]+'\n',''), original.replace(markers[1],markers[1]+'\n'+markers[1]),
                  original.replace(markers[1],markers[1].replace('native-cancel','foreign')),
                  '\n'.join([line for line in lines if line not in markers]+markers),
                  original.replace(markers[0]+'\n'+markers[1],markers[1]+'\n'+markers[0])]
        for n,text in enumerate(variants):
            (self.root/'client1-launch.log').write_text(text)
            with self.subTest(variant=n):self.assertTrue(fitness.verify(self.root,self.selection,{})['issues'])

    def test_native_editor_option_never_toggles_and_unrequested_cases_have_no_editor_fields(self):
        self.selection.update(mode='native',cases=['active-cancel-restore'],options={'fitness_editor_toggles':{'active-cancel-restore':'off-after-cancel'}})
        evidence=self.evidence();evidence[0][1]['command']['editorEnabled']=True
        self.assertTrue(self.verify(evidence)['issues'])
        self.selection.update(mode='toolkit',options={})
        evidence=self.evidence();evidence[0][1]['command']['editorTransitions']=[]
        self.assertTrue(self.verify(evidence)['issues'])

    def test_borrowed_cancel_requires_native_progress_confirmed_return_and_tail_boundary(self):
        for case in fitness.RESTORATION_CASES:
            self.selection['cases']=[case]
            for change in ('pickup','return','borrowing','return-count','duplicate-return','boundary-hands','boundary-container','activation','cancel-callback'):
                evidence=copy.deepcopy(self.evidence());command=evidence[0][1]['command']
                if change=='pickup':command['confirmedPickup']=False
                elif change=='return':command['confirmedReturn']=False
                elif change=='borrowing':command['settlement']['borrowings'][0]['state']='active'
                elif change=='return-count':command['settlement']['borrowings']*=2
                elif change=='duplicate-return':command['returnCount']=2
                elif change=='boundary-hands':command['beforeTail']['inventory']['primary']=False
                elif change=='boundary-container':command['beforeTail']['inventory']['items'][-1]['container']='root'
                elif change=='activation':command['beforeTail']['activation']={}
                else:command['cancelCallback']='fixture-synthetic-cancel'
                with self.subTest(case=case,change=change):self.assertTrue(self.verify(evidence)['issues'])

    def test_closed_ui_normal_cleanup_requires_shared_return_before_reader(self):
        for kind in ('sp','mp'):
            self.selection.update(kind=kind,clients=2 if kind=='mp' else 1,languages=['EN','RU'] if kind=='mp' else ['EN'],
                options={'mp_host':True} if kind=='mp' else {},cases=['closed-ui-restore'])
            self.assertEqual(self.verify()['issues'],[])
            for change in ('late-prop','late-start','missing-start','duplicate-return','wrong-bag','unconfirmed-return','active-loan',
                           'wrong-content-type','missing-recovery-receipt','wrong-drop','authority-late-prop','authority-content'):
                if change.startswith('authority-') and kind!='mp':continue
                evidence=copy.deepcopy(self.evidence());row=evidence[0][1];command=row['command'];prep=evidence[1][0][1]
                final=copy.deepcopy(row['receipt']['inventory'])
                if change=='late-prop':
                    next(value for value in command['beforeTail']['inventory']['items'] if value['id']==prep['items']['dumbbell'])['container']='root'
                    command['beforeTail']['storage']['contents']=[]
                elif change=='late-start':command['returnStarts'][0]['nativeClock']=command['beforeTail']['nativeClock']+1
                elif change=='missing-start':command['returnStarts']=[]
                elif change=='duplicate-return':command['returnCount']=2;command['returnStarts']*=2
                elif change=='wrong-bag':command['returnStarts'][0]['destination']+=100
                elif change=='unconfirmed-return':command['confirmedReturn']=False
                elif change=='active-loan':command['settlement']['borrowings'][0]['state']='active'
                elif change=='wrong-content-type':command['beforeTail']['storage']['contents'][0]['kind']='Base.Pencil'
                elif change=='missing-recovery-receipt':command['recoverySettlements']=[]
                elif change=='wrong-drop':row['receipt']['placements'][0]['storage']['id']+=100
                elif change=='authority-late-prop':
                    next(value for value in row['receipt']['tailStart']['inventory']['items'] if value['id']==prep['items']['dumbbell'])['container']='root'
                else:row['receipt']['tailStart']['storage']['contents']=[]
                with self.subTest(kind=kind,change=change):
                    self.assertEqual(row['receipt']['inventory'],final,'regression must retain exact late final restoration')
                    self.assertTrue(self.verify(evidence)['issues'])

    def test_closed_ui_native_control_retains_real_pre_reader_differences(self):
        for kind in ('sp','mp'):
            self.selection.update(mode='native',kind=kind,clients=2 if kind=='mp' else 1,languages=['EN','RU'] if kind=='mp' else ['EN'],
                options={'mp_host':True} if kind=='mp' else {},cases=['closed-ui-restore'])
            evidence=self.evidence();self.assertEqual(self.verify(evidence)['issues'],[])
            row=evidence[0][1];prep=evidence[1][0][1]
            self.assertEqual(next(value for value in prep['inventory']['items'] if value['id']==prep['items']['hammer'])['kind'],'Base.Hammer')
            self.assertFalse(prep['storage']['favorite']);self.assertEqual(row['command']['frontMinutes'],12)
            self.assertNotEqual(row['command']['beforeTail']['inventory'],prep['inventory'])
            self.assertEqual(row['receipt']['inventory'],prep['inventory'])
            row['receipt']['records'][0]['stopMS']=row['receipt']['records'][0]['startMS']+1
            self.assertTrue(self.verify(evidence)['issues'],'native constructor/duration failure must remain failed')

    def test_empty_restore_is_natural_full_duration_borrowed_workout_with_no_front_or_ui_cancel(self):
        for mode in ('native','toolkit'):
            for kind in ('sp','mp'):
                self.selection.update(mode=mode,kind=kind,cases=['empty-restore'],clients=2 if kind=='mp' else 1,
                    languages=['EN','RU'] if kind=='mp' else ['EN'],options={'mp_host':True} if kind=='mp' else {})
                evidence=self.evidence();result=self.verify(evidence);row=evidence[0][1];prep=evidence[1][0][1]
                with self.subTest(mode=mode,kind=kind):
                    self.assertEqual(result['issues'],[])
                    self.assertEqual(row['command']['frontMinutes'],0);self.assertFalse(row['receipt']['frontRead'])
                    self.assertFalse(row['command']['closedUI']);self.assertFalse(row['command']['activeCancelled'])
                    self.assertNotIn('cancelCallback',row['command']);self.assertEqual(row['command']['startedOrder'],['bicepscurl'])
                    self.assertEqual(next(value for value in prep['inventory']['items'] if value['id']==prep['items']['hammer'])['kind'],'Base.Hammer')
                    self.assertFalse(prep['storage']['favorite']);self.assertEqual(row['receipt']['records'][0]['minutes'],10)
                    self.assertTrue(all(value['status']=='passed' for value in result['outcomes']))

    def test_empty_restore_uses_confirmed_active_deadline_without_spending_preparation(self):
        for mode in ('native','toolkit'):
            for kind in ('sp','mp'):
                self.selection.update(mode=mode,kind=kind,cases=['empty-restore'],clients=2 if kind=='mp' else 1,
                    languages=['EN','RU'] if kind=='mp' else ['EN'],options={'mp_host':True} if kind=='mp' else {})
                evidence=self.evidence();record=evidence[0][1]['receipt']['records'][0]
                self.assertGreaterEqual(record['stopMS']-record['startMS'],600000)
                self.assertEqual(self.verify(evidence)['issues'],[])
                if mode=='native':
                    command=evidence[0][1]['command']
                    self.assertLess(command['requestNativeClock']['constructorStartMS'],command['nativeWorkoutClock']['constructorStartMS'])
                unavailable=copy.deepcopy(evidence);telemetry=unavailable[0][1]['receipt']['records'][0]['nativeClock']
                for key in ('constructorStartMS','deadlineMS','constructorStartAtStopMS','deadlineAtStopMS'):telemetry.pop(key)
                self.assertEqual(bool(self.verify(unavailable)['issues']),kind!='mp')
                for change in ('missing','span','request-span','request-after-active','changed-start','changed-deadline','expired-start',
                               'early-stop','missing-body-clock','authority-reset','spent-preparation','local-early','local-unconfirmed'):
                    evidence=self.evidence();command=evidence[0][1]['command'];record=evidence[0][1]['receipt']['records'][0]
                    clock=command['nativeWorkoutClock']
                    if change=='missing':command.pop('nativeWorkoutClock')
                    elif change=='span':clock['deadlineMS']-=60000;clock['deadlineAtRemovalMS']-=60000
                    elif change=='request-span':
                        if mode!='native':continue
                        command['requestNativeClock']['constructorStartMS']+=60000
                    elif change=='request-after-active':
                        if mode!='native':continue
                        command['requestNativeClock']=dict(constructorStartMS=180000,deadlineMS=780000)
                    elif change=='changed-start':clock['constructorStartAtRemovalMS']+=60000
                    elif change=='changed-deadline':clock['deadlineAtRemovalMS']+=60000
                    elif change=='expired-start':clock['observedBodyStartMS']=clock['deadlineMS']
                    elif change=='early-stop':clock['observedRemovalMS']=clock['deadlineMS']-1
                    elif change=='missing-body-clock':record.pop('nativeClock')
                    elif change=='authority-reset':record['nativeClock']['deadlineAtStopMS']+=60000
                    elif change=='spent-preparation':
                        # Old constructor timer expires after only eight body minutes.
                        clock.update(constructorStartMS=0,deadlineMS=600000,constructorStartAtRemovalMS=0,
                                     deadlineAtRemovalMS=600000,observedRemovalMS=600001)
                        record.update(stopMS=600001,durationStopMS=600001)
                        record['nativeClock'].update(constructorStartMS=0,deadlineMS=600000,
                            constructorStartAtStopMS=0,deadlineAtStopMS=600000)
                        command['durationStops'][0].update(startMS=0,endMS=600000,stopMS=600001)
                    elif change=='local-early':command['durationStops'][0]['stopMS']=719999
                    else:command['durationStops'][0]['confirmed']=False
                    with self.subTest(mode=mode,kind=kind,change=change):self.assertTrue(self.verify(evidence)['issues'])
                equality=self.evidence();command=equality[0][1]['command'];record=equality[0][1]['receipt']['records'][0]
                clock=command['nativeWorkoutClock'];clock['observedRemovalMS']=clock['deadlineMS'];record['stopMS']=clock['deadlineMS']
                with self.subTest(mode=mode,kind=kind,boundary='exact-deadline'):
                    self.assertEqual(self.verify(equality)['issues'],[])
        self.selection.update(kind='mp',mode='native',cases=['closed-ui-restore'],clients=2,languages=['EN','RU'],options={'mp_host':True})
        evidence=self.evidence();record=evidence[0][1]['receipt']['records'][0];record['stopMS']=record['startMS']+480000
        self.assertTrue(any('full duration' in issue for issue in self.verify(evidence)['issues']))

    def test_empty_restore_native_tail_requires_restored_inventory_activation_and_storage(self):
        for kind in ('sp','mp'):
            self.selection.update(mode='native',kind=kind,cases=['empty-restore'],clients=2 if kind=='mp' else 1,
                languages=['EN','RU'] if kind=='mp' else ['EN'],options={'mp_host':True} if kind=='mp' else {})
            for boundary in ('beforeTail','tailStart') if kind=='mp' else ('beforeTail',):
                for change in ('hands','prop','activation','storage'):
                    evidence=self.evidence();row=evidence[0][1];prep=evidence[1][0][1]
                    witness=row['command']['beforeTail'] if boundary=='beforeTail' else row['receipt']['tailStart']
                    if change=='hands':witness['inventory']['primary']=False
                    elif change=='prop':
                        next(item for item in witness['inventory']['items'] if item['id']==prep['items']['dumbbell'])['container']='root'
                    elif change=='activation':witness['activation']={'foreign':True}
                    else:witness['storage']['contents']=[]
                    with self.subTest(kind=kind,boundary=boundary,change=change):
                        self.assertEqual(row['receipt']['inventory'],prep['inventory'])
                        self.assertTrue(self.verify(evidence)['issues'])

    def test_empty_restore_requires_one_native_stop_and_no_authoritative_completion_replay(self):
        for mode in ('native','toolkit'):
            for kind in ('sp','mp'):
                self.selection.update(mode=mode,kind=kind,cases=['empty-restore'],clients=2 if kind=='mp' else 1,
                    languages=['EN','RU'] if kind=='mp' else ['EN'],options={'mp_host':True} if kind=='mp' else {})
                for field in ('nativeStopCalls','nativeStopReturns'):
                    for value in (None,False,0,2):
                        evidence=self.evidence();command=evidence[0][1]['command']
                        if value is None:command.pop(field)
                        else:command[field]=value
                        with self.subTest(mode=mode,kind=kind,field=field,value=value):self.assertTrue(self.verify(evidence)['issues'])
                if kind=='mp':
                    for callbacks in ({},{'serverStop':0},{'serverStop':2},{'serverStop':1,'complete':1},{'serverStop':True}):
                        evidence=self.evidence();evidence[0][1]['receipt']['records'][0]['stopCallbacks']=callbacks
                        with self.subTest(mode=mode,callbacks=callbacks):self.assertTrue(self.verify(evidence)['issues'])

    def test_empty_restore_actual_dispatch_enqueues_only_one_workout_and_tail(self):
        try:
            from lupa import LuaRuntime
        except ImportError:
            self.skipTest('Lupa is required for natural borrowed-workout dispatch checks')
        lua=LuaRuntime()
        lua.execute("""
            package.preload['QueueFitnessObservation']=function()return {}end
            case=function()return 'empty-restore'end;minutes=function()return 10 end
            editorToggle=function()return nil end
            getTimestampMs=function()return 1000 end;getPlayer=function()return {}end
            O={clock=function()return 1000 end,clinical=function()return {}end}
            state={items={front={},tail={}}};enqueues=0;reads=0
            enqueue=function(exercise)assert(exercise=='bicepscurl');enqueues=enqueues+1;return {}end
            read=function(book)assert(book==state.items.tail,'natural empty-start dispatch ran the front reader');reads=reads+1;return {}end
            ui={onClick=function()error('natural empty-start dispatch clicked UI close/cancel')end}
            API={cancelOperation=function()error('unexpected cancel')end,move=function()error('unexpected reorder')end}
            request=function()error('unexpected mutation request')end
        """)
        lua.globals().F=lua.execute((ROOT/'tests/native_queue/fitness/shared/QueueFitnessFixture.lua').read_text())
        source=(ROOT/'tests/native_queue/fitness/client/ZZFitnessQueue.lua').read_text()
        for name in ('negativeCase','multiCase','immediate','exerciseForCase'):
            line=next(line for line in source.splitlines() if line.startswith('local function '+name+'('))
            lua.execute(line.replace('local function ','function ',1))
        start=source.index('local function dispatch()');end=source.index('local function observe()',start)
        lua.execute(source[start:end].replace('local function dispatch()','function dispatch()',1))
        lua.execute("""
            assert(F.borrowedCase('empty-restore')and not F.restorationCase('empty-restore'))
            for _,mode in ipairs({true,false})do
             native=mode;front=nil;enqueues=0;reads=0;dispatch()
             assert(enqueues==1 and reads==1 and phase=='running'and command.minutes==10 and command.frontMinutes==0)
             assert(not command.closedUI and not command.activeCancelled and not command.pendingCancelled and command.returnCount==0)
            end
        """)

    def test_empty_restore_rejects_shortened_canceled_and_late_cleanup_even_with_exact_final_inventory(self):
        for mode in ('native','toolkit'):
            for kind in ('sp','mp'):
                self.selection.update(mode=mode,kind=kind,cases=['empty-restore'],clients=2 if kind=='mp' else 1,
                    languages=['EN','RU'] if kind=='mp' else ['EN'],options={'mp_host':True} if kind=='mp' else {})
                changes=['shortened','active-cancel','pickup-cancel','placement-cancel','cancel-callback','front-reader','ui-close','no-world-bag']
                if mode=='toolkit':changes+=['late-return','late-start','unconfirmed-return','authority-late-return'] if kind=='mp' else ['late-return','late-start','unconfirmed-return']
                for change in changes:
                    evidence=copy.deepcopy(self.evidence());row=evidence[0][1];command=row['command'];receipt=row['receipt'];prep=evidence[1][0][1]
                    final=copy.deepcopy(receipt['inventory'])
                    if change=='shortened':
                        receipt['records'][0]['stopMS']=599999;command['nativeWorkoutClock']['observedRemovalMS']=599999
                    elif change=='active-cancel':command['activeCancelled']=True
                    elif change=='pickup-cancel':command['pickupCancelled']=True
                    elif change=='placement-cancel':command['placementCancelled']=True
                    elif change=='cancel-callback':command['cancelCallback']='ISFitnessUI:CANCEL'
                    elif change=='front-reader':command['frontMinutes']=12;receipt['frontRead']=True
                    elif change=='ui-close':command['closedUI']=True
                    elif change=='no-world-bag':receipt['records'][0]['startStorage']['endpoint']='root'
                    elif change=='late-return':
                        next(value for value in command['beforeTail']['inventory']['items'] if value['id']==prep['items']['dumbbell'])['container']='root'
                        command['beforeTail']['storage']['contents']=[]
                    elif change=='late-start':command['returnStarts'][0]['nativeClock']=command['beforeTail']['nativeClock']+1
                    elif change=='unconfirmed-return':command['settlement']['borrowings'][0]['state']='active'
                    else:
                        next(value for value in receipt['tailStart']['inventory']['items'] if value['id']==prep['items']['dumbbell'])['container']='root'
                    with self.subTest(mode=mode,kind=kind,change=change):
                        self.assertEqual(receipt['inventory'],final)
                        self.assertTrue(self.verify(evidence)['issues'])

    def test_active_borrowed_cancel_requires_all_exact_native_preparation_effects(self):
        self.selection['cases']=['active-cancel-restore']
        for change in ('unearned','missing-step','wrong-id','wrong-type','unstarted','not-observed'):
            evidence=copy.deepcopy(self.evidence());steps=evidence[0][1]['command']['preparationAtCancel']['steps']
            if change=='unearned':steps[0]['state']='pending'
            elif change=='missing-step':steps.pop()
            elif change=='wrong-id':steps[0]['itemId']+=99
            elif change=='wrong-type':steps[0]['itemType']='Base.Hammer'
            elif change=='unstarted':steps[0]['started']=False
            else:steps[0]['observedPreparation']=False
            with self.subTest(change=change):self.assertTrue(self.verify(evidence)['issues'])

    def test_pickup_cancel_rejects_nonstarted_transaction_replayed_workout_and_prop_equip(self):
        self.selection.update(kind='mp',clients=2,languages=['EN','RU'],options={'mp_host':True},cases=['pickup-cancel-restore'])
        for change in ('progress','started','transaction','wrong-id','prop-equip','workout','authority-tail'):
            evidence=copy.deepcopy(self.evidence());command=evidence[0][1]['command']
            if change=='progress':command['pickupCancel']['progress']=0
            elif change=='started':command['pickupCancel']['started']=False
            elif change=='transaction':command['pickupCancel']['transaction']=0
            elif change=='wrong-id':command['pickupCancel']['id']+=1
            elif change=='prop-equip':command['propEquipObserved']=True
            elif change=='workout':command['startedOrder']=['bicepscurl']
            else:evidence[1][-1][1]['tailStart']['inventory']['primary']=False
            with self.subTest(change=change):self.assertTrue(self.verify(evidence)['issues'])

    def test_native_borrowed_controls_restore_after_reader_and_keep_native_boundary_differences(self):
        for kind in ('sp','mp'):
            self.selection.update(mode='native',kind=kind,clients=2 if kind=='mp' else 1,
                languages=['EN','RU'] if kind=='mp' else ['EN'],options={'mp_host':True} if kind=='mp' else {},
                cases=list(fitness.RESTORATION_CASES))
            evidence=self.evidence();result=self.verify(evidence)
            with self.subTest(kind=kind):
                self.assertEqual(result['issues'],[])
                self.assertEqual([len(row['outcome']['receipt']['records']) for row in result['outcomes'][:3]],[1,1,1])
                for row in evidence[0][1:-1]:
                    command=row['command'];prep=next(value for marker,value in evidence[1] if marker=='PREPARED' and value['case']==row['id'])
                    self.assertEqual(command['cancelCallback'],'ISFitnessUI:CANCEL')
                    self.assertEqual(row['receipt']['inventory'],prep['inventory'])
                    self.assertEqual(row['receipt']['activation'],prep['activation'])
                    if row['id']=='active-cancel-restore':
                        self.assertNotIn('beforeTail',command)
                        self.assertFalse(row['receipt']['tailRead'])
                    else:
                        self.assertNotEqual(command['beforeTail']['inventory'],prep['inventory'])
                        self.assertNotEqual(command['beforeTail']['activation'],prep['activation'])

    def test_native_borrowed_controls_reject_unreturned_final_prop_or_wrong_activation(self):
        for case in fitness.RESTORATION_CASES:
            self.selection.update(mode='native',cases=[case])
            for change in ('prop-root','authority-activation','client-activation'):
                evidence=copy.deepcopy(self.evidence());row=evidence[0][1]
                prep=evidence[1][0][1]
                if change=='prop-root':
                    for inventory in (row['receipt']['inventory'],row['command']['clientInventory']):
                        next(item for item in inventory['items'] if item['id']==prep['items']['dumbbell'])['container']='root'
                elif change=='authority-activation':row['receipt']['activation'][str(prep['items']['hammer'])]=False
                else:row['command']['clientActivation'][str(prep['items']['hammer'])]=False
                with self.subTest(case=case,change=change):
                    issues=self.verify(evidence)['issues']
                    self.assertTrue(any(('exact inventory' if change=='prop-root' else 'settled equipment activation') in issue for issue in issues))

    def test_return_start_witness_rejects_wrong_identity_endpoint_duplicates_and_late_start(self):
        self.selection.update(kind='mp',clients=2,languages=['EN','RU'],options={'mp_host':True},cases=['pickup-cancel-restore'])
        for change in ('absent','duplicate','wrong-id','wrong-type','wrong-source','wrong-bag','wrong-callback','late','nonfinite'):
            evidence=copy.deepcopy(self.evidence());command=evidence[0][1]['command'];starts=command['returnStarts']
            if change=='absent':command.pop('returnStarts')
            elif change=='duplicate':starts.append(dict(starts[0],ordinal=2))
            elif change=='wrong-id':starts[0]['id']+=99
            elif change=='wrong-type':starts[0]['kind']='Base.Hammer'
            elif change=='wrong-source':starts[0]['source']='floor'
            elif change=='wrong-bag':starts[0]['destination']+=99
            elif change=='wrong-callback':starts[0]['callback']='fixture-poll'
            elif change=='late':starts[0]['nativeClock']=command['beforeTail']['nativeClock']+1
            else:starts[0]['nativeClock']=float('nan')
            with self.subTest(change=change):self.assertTrue(self.verify(evidence)['issues'])

    def test_lua_native_return_begin_observes_recreated_host_items_without_polling_or_completing(self):
        try:
            from lupa import LuaRuntime
        except ImportError:
            self.skipTest('Lupa is required for native return begin checks')
        lua=LuaRuntime()
        lua.execute("""
            package.preload['QueueFitnessObservation']=function()return {clock=function()return 900000 end}end
            ISInventoryTransferAction={};root={items={}}
            function root:getItemById(id)return self.items[id]end
            player={getInventory=function()return root end}
            function item(id,kind,container)
             return {getID=function()return id end,getFullType=function()return kind end,getContainer=function()return container end}
            end
            local oldBagContainer={};local liveBagContainer={}
            oldProp=item(10,'Base.DumbBell',root);liveProp=item(10,'Base.DumbBell',root)
            oldBag=item(20,'Base.Bag_Schoolbag',root);oldBag.getItemContainer=function()return oldBagContainer end
            liveBag=item(20,'Base.Bag_Schoolbag',root);liveBag.getItemContainer=function()return liveBagContainer end
            root.items[10]=liveProp;root.items[20]=liveBag
            state={player=player,ids={items={dumbbell=10,bag=20}},items={dumbbell=oldProp,bag=oldBag}}
            function action()
             return setmetatable({Type='ISInventoryTransferAction',character=player,item=item(10,'Base.DumbBell',root),
              srcContainer=root,destContainer=liveBagContainer,isStarted=function()error('must not poll native start')end},ISInventoryTransferAction)
            end
        """)
        lua.globals().fixture=lua.execute((ROOT/'tests/native_queue/fitness/shared/QueueFitnessFixture.lua').read_text())
        lua.execute("""
            local seen={};local first=action();local witness=fixture.observeReturnStart(state,first,seen)
            assert(witness and witness.id==10 and witness.destination==20 and witness.callback=='ISBaseTimedAction.begin')
            assert(first.item~=state.items.dumbbell and root.items[20]~=state.items.bag,'test needs replaced Host replicas')
            -- A native transfer may complete before the next fixture tick. The start
            -- witness remains true; this helper never fabricates its completion.
            root.items[10]=nil
            assert(not fixture.observeReturnStart(state,first,seen))
            assert(seen[first] and witness.nativeClock==900000 and root.items[10]==nil)
            root.items[10]=liveProp
            local second=action();assert(fixture.observeReturnStart(state,second,seen),'distinct second native begin must be observable')
            assert(seen[first] and seen[second],'a duplicate distinct return cannot collapse into one witness')
            for _,change in ipairs({
             function(a)a.character={}end,function(a)a.item=item(11,'Base.DumbBell',root)end,
             function(a)a.item=item(10,'Base.Hammer',root)end,function(a)a.srcContainer={}end,
             function(a)a.destContainer=state.items.bag:getItemContainer()end,function(a)setmetatable(a,{})end
            })do local candidate=action();change(candidate)
             assert(not fixture.observeReturnStart(state,candidate,{}),'wrong actor/identity/type/endpoint/class counted')
            end
        """)

    def test_lua_world_bag_witness_uses_actual_linked_object_contents_and_recreated_recovery_item(self):
        try:
            from lupa import LuaRuntime
        except ImportError:
            self.skipTest('Lupa is required for world-bag recovery checks')
        lua=LuaRuntime()
        lua.execute("""
            package.preload['QueueFitnessObservation']=function()return {clock=function()return 100 end}end
            ISInventoryTransferAction={}
            function list(values)return {values=values,size=function(self)return #self.values end,get=function(self,i)return self.values[i+1]end}end
            function item(id,kind,container)
             return {getID=function()return id end,getFullType=function()return kind end,getContainer=function()return container end}
            end
            instanceof=function(value,kind)return value and value.class==kind end
            root={items=list({})};function root:getItems()return self.items end
            function root:getItemById(id)for _,value in ipairs(self.items.values)do if value:getID()==id then return value end end end
            floor={getType=function()return 'floor'end};bagContainer={items=list({})}
            function bagContainer:getItems()return self.items end
            local bagParent=floor
            bag=item(20,'Base.Bag_Schoolbag',floor);bag.class='InventoryContainer'
            bag.getContainer=function()return bagParent end;bag.getItemContainer=function()return bagContainer end
            bag.isFavorite=function()return true end
            book=item(30,'Base.BookCarpentry1',bagContainer);bagContainer.items.values={book}
            prop=item(10,'Base.DumbBell',root);root.items.values={prop}
            objects=list({});square={getX=function()return 5 end,getY=function()return 6 end,getZ=function()return 0 end,
             getWorldObjects=function()return objects end}
            world={class='IsoWorldInventoryObject',getItem=function()return bag end,getSquare=function()return square end}
            bag.getWorldItem=function()return bagParent==floor and world or nil end;objects.values={world}
            player={getInventory=function()return root end,getCurrentSquare=function()return square end,
             getPrimaryHandItem=function()end,getSecondaryHandItem=function()end,getWornItems=function()return list({})end}
            state={player=player,ids={items={bag=20,dumbbell=10}},items={bag={oldReplica=true}}}
            function recover()
             return setmetatable({Type='ISInventoryTransferAction',character=player,item=item(20,'Base.Bag_Schoolbag',floor),
              srcContainer=floor,destContainer=root,isStarted=function()error('no polling')end},ISInventoryTransferAction)
            end
            function finishPickup()objects.values={};root.items.values={prop,bag};bagParent=root end
        """)
        lua.globals().fixture=lua.execute((ROOT/'tests/native_queue/fitness/shared/QueueFitnessFixture.lua').read_text())
        lua.execute("""
            local snapshot=fixture.storage(player,20)
            assert(snapshot.endpoint=='world' and snapshot.occurrences==1 and snapshot.favorite and snapshot.world.linked)
            assert(#snapshot.contents==1 and snapshot.contents[1].id==30 and snapshot.contents[1].container==20)
            local seen={};local action=recover();local witness=fixture.observeRecoveryStart(state,action,seen)
            assert(witness and witness.id==20 and witness.storage.world.linked and witness.storage.favorite)
            assert(action.item~=bag and #witness.inventory.items==1 and witness.inventory.items[1].id==10)
            world.getSquare=function()return {}end
            assert(not fixture.storage(player,20).world.linked)
            world.getSquare=function()return square end;objects.values={world,world}
            assert(fixture.storage(player,20).occurrences==2 and not fixture.observeRecoveryStart(state,recover(),{}))
            objects.values={};assert(fixture.storage(player,20).occurrences==0)
            objects.values={world};finishPickup()
            assert(not fixture.observeRecoveryStart(state,action,seen),'same action counted twice')
            assert(fixture.storage(player,20).endpoint=='root' and fixture.storage(player,20).favorite)
            assert(#fixture.storage(player,20).contents==1 and fixture.storage(player,20).contents[1].id==30)
        """)

    def test_native_sp_placement_observer_accepts_real_lifecycle_begin_with_queue_disabled(self):
        try:
            from lupa import LuaRuntime
        except ImportError:
            self.skipTest('Lupa is required for queue-disabled placement observation')
        source=(ROOT/'tests/native_queue/fitness/client/ZZFitnessQueue.lua').read_text()
        start=source.index('local function sampleDurationStop(action)')
        end=source.index("),'fitness native reader boundary observer unavailable')",start)+len("),'fitness native reader boundary observer unavailable')")
        lua=LuaRuntime()
        lua.execute("""
            package.preload['TimedActions/ISQueueActionsAction']=function()return {}end
            -- These observer-only harnesses register no transfer-aggregation listener.
            package.preload['PZSurvivorToolkit/ActionQueueTransfers']=function()
             return {dispatch=function()return false end}
            end
            package.preload['PZSurvivorToolkit/ActionQueueOperations']=function()
             operationsDependencyLoads=(operationsDependencyLoads or 0)+1
             local operations={expandCommand=function()error('observer must not expand commands')end,
              runWith=function()error('observer must not execute commands')end,
              adoptCommandLifecycle=function(phase,previous,replacement)
               assert(phase=='start'and type(previous)=='function'and ISQueueActionsAction.start==replacement)
               return true
              end}
             PZSurvivorToolkit.ActionQueueOperations=operations;return operations
            end
            ISQueueActionsAction={start=function()end};ISDropWorldItemAction={}
            queueEnabled=false;PZSurvivorToolkit={Settings={actionQueue=function()return queueEnabled end}}
            ISTimedActionQueue={queues={}};isClient=function()return false end;isServer=function()return false end
            player={};state={player=player,ids={items={bag=20}}};command={};O={placements={}}
            F={borrowedCase=function(id)return id=='placement-cancel-restore'or id=='closed-ui-restore'end,
             placement=function(_,id,callback,succeeded)return {id=id,callback=callback,succeeded=succeeded}end}
            caseID='placement-cancel-restore';case=function()return caseID end
            function action()
             return setmetatable({Type='ISDropWorldItemAction',character=player,item={
              getID=function()return 20 end,getFullType=function()return 'Base.Bag_Schoolbag'end}},ISDropWorldItemAction)
            end
        """)
        lua.globals().T=lua.globals().PZSurvivorToolkit
        lua.execute((ROOT/'PZSurvivorToolkit/42/media/lua/client/PZSurvivorToolkit/ActionQueueLifecycle.lua').read_text())
        lua.execute('assert(operationsDependencyLoads==1)')
        lua.execute(next(line for line in source.splitlines() if line.startswith('local function multiCase(')).replace('local function ','function ',1))
        lua.execute("negativeCase=function(id)return id=='storage-walk-away'or id=='storage-peer-pickup'end")
        lua.execute(source[start:end])
        lua.execute("""
            local lifecycle=T.ActionQueueLifecycle
            for _,id in ipairs({'placement-cancel-restore','closed-ui-restore'})do caseID=id;O.placements={}
            for _,enabled in ipairs({false,true})do
             queueEnabled=enabled;local exact=action();local before=#O.placements
             assert(lifecycle.begin(exact,'perform'),'native perform finish observation must remain active with queue disabled')
             lifecycle.finish(exact,'perform',true);assert(#O.placements==before,'perform is not completed placement')
             assert(lifecycle.begin(exact,'complete'),'native complete finish observation must remain active with queue disabled')
             lifecycle.finish(exact,'complete',true)
            end
            assert(#O.placements==2 and O.placements[1].id==20 and O.placements[1].succeeded)
            queueEnabled=false
            for _,change in ipairs({function(a)a.character={}end,function(a)a.item.getID=function()return 21 end end,
             function(a)a.item.getFullType=function()return 'Base.Pencil'end end,
             function(a)setmetatable(a,{})end,function(a)a.Type='ISUnequipAction'end})do
             local wrong=action();change(wrong);assert(not lifecycle.begin(wrong,'complete'),'unrelated callback accepted')
            end
            assert(not lifecycle.begin(action(),'stop')and not lifecycle.begin(nil,'complete'))
            end
            for _,id in ipairs({'multi-storage','multi-storage-closed'})do
             caseID=id;state.ids.multiStorage={bags={{id=20,kind='Base.Bag_Schoolbag'},{id=21,kind='Base.Bag_Satchel'},{id=22,kind='Base.Bag_FannyPackFront'}}}
             local paid={};O.multiDrop=function(a,callback,succeeded)paid[#paid+1]={id=a.item:getID(),callback=callback,succeeded=succeeded}end
             for _,ref in ipairs(state.ids.multiStorage.bags)do
              local exact=action();exact.item.getID=function()return ref.id end;exact.item.getFullType=function()return ref.kind end
              assert(lifecycle.begin(exact,'perform'));lifecycle.finish(exact,'perform',true)
              assert(lifecycle.begin(exact,'complete'));lifecycle.finish(exact,'complete',true)
             end
             assert(#paid==3 and paid[3].id==22 and paid[3].callback=='ISDropWorldItemAction.complete'and paid[3].succeeded)
             local foreign=action();foreign.item.getID=function()return 999 end
             assert(not lifecycle.begin(foreign,'complete'))
            end
        """)

    def test_world_bag_and_contents_require_exact_native_effect_and_completed_recovery(self):
        self.selection.update(kind='mp',clients=2,languages=['EN','RU'],options={'mp_host':True},cases=['placement-cancel-restore'])
        for change in ('no-placement','failed-callback','unlinked-world','wrong-world-bag','duplicate-bag','lost-content','changed-content-type',
                       'lost-root-prop','favourite-cleared','duplicate-recovery','no-receipt','unearned-recovery','wrong-direction','wrong-recovery-id',
                       'drop-not-earned','early-recovery','prop-equip','replayed-workout'):
            evidence=copy.deepcopy(self.evidence());command=evidence[0][1]['command'];receipt=evidence[0][1]['receipt']
            if change=='no-placement':receipt['placements']=[]
            elif change=='failed-callback':receipt['placements'][0]['succeeded']=False
            elif change=='unlinked-world':receipt['placements'][0]['storage']['world']['linked']=False
            elif change=='wrong-world-bag':receipt['placements'][0]['storage']['id']+=99
            elif change=='duplicate-bag':receipt['placements'][0]['storage']['occurrences']=2
            elif change=='lost-content':receipt['placements'][0]['storage']['contents']=[]
            elif change=='changed-content-type':receipt['placements'][0]['storage']['contents'][0]['kind']='Base.Pencil'
            elif change=='lost-root-prop':receipt['placements'][0]['inventory']['items'].pop()
            elif change=='favourite-cleared':command['beforeTail']['storage']['favorite']=False
            elif change=='duplicate-recovery':command['recoveryStarts']*=2
            elif change=='no-receipt':command['recoverySettlements']=[]
            elif change=='unearned-recovery':command['recoverySettlements'][0]['steps'][0]['state']='pending'
            elif change=='wrong-direction':command['recoverySettlements'][0]['steps'][0]['transferDirection']='return'
            elif change=='wrong-recovery-id':command['recoverySettlements'][0]['steps'][0]['itemId']+=99
            elif change=='drop-not-earned':command['settlement']['steps'][0]['state']='pending'
            elif change=='early-recovery':command['recoveryStarts'][0]['nativeClock']=receipt['placements'][0]['nativeClock']-1
            elif change=='prop-equip':command['propEquipObserved']=True
            else:command['startedOrder']=['bicepscurl']
            with self.subTest(change=change):self.assertTrue(self.verify(evidence)['issues'])

    def test_placement_cancel_requires_actual_positive_native_progress_exact_square_and_favourite(self):
        self.selection['cases']=['placement-cancel-restore']
        for change in ('not-canceled','progress','not-started','not-place','wrong-square','wrong-bag','favourite','missing-source-content'):
            evidence=copy.deepcopy(self.evidence());command=evidence[0][1]['command'];placement=command['placementCancel']
            if change=='not-canceled':command['placementCancelled']=False
            elif change=='progress':placement['progress']=0
            elif change=='not-started':placement['started']=False
            elif change=='not-place':placement['isPlaceItem']=False
            elif change=='wrong-square':placement['square']['x']+=1
            elif change=='wrong-bag':placement['id']+=1
            elif change=='favourite':placement['storage']['favorite']=False
            else:placement['storage']['contents']=[]
            with self.subTest(change=change):self.assertTrue(self.verify(evidence)['issues'])

    def test_pickup_cancel_precedes_hand_removal_and_bag_placement(self):
        self.selection['cases']=['pickup-cancel-restore']
        for change in ('hand','worn','placed','recovery'):
            evidence=copy.deepcopy(self.evidence());command=evidence[0][1]['command']
            if change=='hand':command['pickupCancelInventory']['primary']=False
            elif change=='worn':command['pickupCancelInventory']['worn']=[]
            elif change=='placed':evidence[0][1]['receipt']['placements']=[{}]
            else:command['recoveryStarts']=[{}]
            with self.subTest(change=change):self.assertTrue(self.verify(evidence)['issues'])

    def test_squats_30_requires_full_selected_body_and_exact_terminal_continuation_in_both_modes(self):
        self.assertEqual(fitness.CASES[fitness.CASES.index('burpees-30')+1], 'squats-30')
        for mode in ('native', 'toolkit'):
            for kind in ('sp', 'mp'):
                self.selection.update(cases=['squats-30'], mode=mode, kind=kind, clients=2 if kind=='mp' else 1,
                    languages=['EN','RU'] if kind=='mp' else ['EN'], options={'mp_host':True} if kind=='mp' else {})
                fitness.validate(self.selection)
                evidence=self.evidence();command=evidence[0][1]['command'];record=evidence[0][1]['receipt']['records'][0]
                with self.subTest(mode=mode,kind=kind):
                    self.assertEqual(self.verify(evidence)['issues'], [])
                    self.assertEqual(command['minutes'],30);self.assertEqual(command['frontMinutes'],0)
                    self.assertEqual(command['startedOrder'],['squats']);self.assertEqual(record['exercise'],'squats')
                    self.assertEqual(record['minutes'],30)
                    self.assertGreaterEqual(record['durationStopMS']-record['durationStartMS'],1800000)
                    self.assertEqual(command['durationStops'][0]['endMS']-command['durationStops'][0]['startMS'],1800000)
                    self.assertEqual(bool(command['progressSamples']),mode=='toolkit')
                for change in ('short-body','short-local','unconfirmed','short-selection','changed-deadline',
                               'missing-continuation','early-continuation','late-continuation','wrong-workout','wrong-terminal'):
                    evidence=self.evidence();command=evidence[0][1]['command'];record=evidence[0][1]['receipt']['records'][0]
                    if change=='short-body':record['durationStopMS']=record['durationStartMS']+1798999
                    elif change=='short-local':command['durationStops'][0]['stopMS']=1799999
                    elif change=='unconfirmed':command['durationStops'][0]['confirmed']=False
                    elif change=='short-selection':command['minutes']=10;record['minutes']=10
                    elif change=='changed-deadline':command['durationStops'][0]['endMS']-=60000
                    elif change=='missing-continuation':command.pop('durationContinuation')
                    elif change=='early-continuation':command['durationContinuation']['continuationNativeClock']=1799999
                    elif change=='late-continuation':command['durationContinuation'].update(delayMilliseconds=5000,continuationTimestampMilliseconds=6000)
                    elif change=='wrong-workout':record['exercise']='burpees';command['startedOrder']=['burpees']
                    else:command['durationContinuation']['terminalState']='started'
                    with self.subTest(mode=mode,kind=kind,change=change):self.assertTrue(self.verify(evidence)['issues'])

    def test_burpees_native_exhaustion_before_thirty_minutes_remains_failed(self):
        self.selection.update(cases=['burpees-30'],mode='native')
        evidence=self.evidence();row=evidence[0][1];record=row['receipt']['records'][0]
        record.update(reps=39,minEndurance=.243,stopMS=1620000,durationStopMS=1620000)
        row['command']['durationStops'][0]['stopMS']=1620000
        row.update(status='failed',reason='independent-tail-not-preserved')
        result=self.verify(evidence)
        self.assertTrue(result['issues'])
        self.assertTrue(any('full duration' in issue or 'actual local stop' in issue for issue in result['issues']))
        self.assertFalse(any(outcome.get('status')=='passed' for outcome in result['outcomes']))

    def test_burpees_duration_stop_rejects_missing_or_delayed_native_removal(self):
        self.selection['cases'] = ['burpees-30']
        for delay in (None, -1, 5000, 30000, float('nan')):
            with self.subTest(delay=delay):
                evidence = self.evidence()
                evidence[0][1]['command']['durationStopDelayMilliseconds'] = delay
                self.assertTrue(any('stop remained active' in issue for issue in self.verify(evidence)['issues']))

    def test_burpees_continuation_requires_same_deadline_short_delay_and_exact_terminal(self):
        for kind in ('sp', 'mp'):
            self.selection.update(cases=['burpees-30'], kind=kind, clients=2 if kind=='mp' else 1,
                languages=['EN','RU'] if kind=='mp' else ['EN'], options={'mp_host': True} if kind=='mp' else {})
            self.assertEqual(self.verify()['issues'], [])
            for change in ('missing', 'missing-time', 'negative', 'five-seconds', 'thirty-seconds', 'nonfinite',
                           'wrong-difference', 'wrong-workout', 'wrong-end', 'early-anchor', 'early-continuation',
                           'wrong-tail', 'native-present', 'synthetic-callback', 'wrong-terminal', 'wrong-token'):
                evidence = self.evidence()
                command = evidence[0][1]['command']
                proof = command['durationContinuation']
                if change=='missing': command.pop('durationContinuation')
                elif change=='missing-time': proof.pop('continuationTimestampMilliseconds')
                elif change=='negative': proof.update(delayMilliseconds=-1,continuationTimestampMilliseconds=999)
                elif change in ('five-seconds','thirty-seconds'):
                    delay = 5000 if change=='five-seconds' else 30000
                    proof.update(delayMilliseconds=delay,continuationTimestampMilliseconds=1000+delay)
                elif change=='nonfinite': proof['delayMilliseconds']=float('nan')
                elif change=='wrong-difference': proof['delayMilliseconds']=1
                elif change=='wrong-workout': proof['workoutStartMS']=1
                elif change=='wrong-end': proof['workoutEndMS']=1800001
                elif change=='early-anchor': proof['reachedNativeClock']=1799999
                elif change=='early-continuation': proof['continuationNativeClock']=1800000
                elif change=='wrong-tail': proof['tailId']+=1
                elif change=='native-present': proof['nativeAbsent']=False
                elif change=='synthetic-callback': proof['callback']='fixture-synthetic-start'
                elif change=='wrong-terminal': proof['terminalState']='started'
                else: proof['token']='foreign-token'
                with self.subTest(kind=kind,change=change):
                    self.assertTrue(any('continuation' in issue for issue in self.verify(evidence)['issues']))
            # Same native-removal success must still fail when the queue waits 30s.
            evidence=self.evidence();proof=evidence[0][1]['command']['durationContinuation']
            proof.update(delayMilliseconds=4999,continuationTimestampMilliseconds=5999)
            self.assertEqual(self.verify(evidence)['issues'], [])

    def test_lua_peer_reader_boolean_seen_is_safe_for_server_commands_and_lifecycle_observation(self):
        try:
            from lupa import LuaRuntime
        except ImportError:
            self.skipTest('Lupa is required for fitness peer reader observation')
        source=(ROOT/'tests/native_queue/fitness/client/ZZFitnessQueue.lua').read_text()
        helpers_start=source.index('local function sampleDurationStop(action)')
        observer_end=source.index("),'fitness native reader boundary observer unavailable')",helpers_start)
        observer_end+=len("),'fitness native reader boundary observer unavailable')")
        server_start=source.index('Events.OnServerCommand.Add(function(module,name,value)')
        server_end=source.index("require('QueuePreflight').onGameStart(",server_start)
        lua=LuaRuntime()
        lua.execute("""
            native=false;seen=true;state=nil;command=nil
            case=function()return 'burpees-30'end
            F={borrowedCase=function()return false end}
            T={ActionQueueLifecycle={registerObserver=function(id,observer)
                assert(id=='fitness-independent-tail');lifecycleObserver=observer;return true end},
                ActionQueueFitness={progress=function()error('peer must not sample a primary workout')end}}
            Events={OnServerCommand={Add=function(callback)serverCommand=callback end}}
        """)
        lua.execute(source[helpers_start:observer_end]+'\n'+source[server_start:server_end])
        lua.execute("""
            local peerReader={Type='ISReadABook'}
            for _,hasCommand in ipairs({false,true})do
                command=hasCommand and {}or nil
                lifecycleObserver.started(peerReader)
                -- Custom action receipts reach every client, including the independent peer.
                for index=1,10 do serverCommand('PZSurvivorToolkitActions','State',{})end
                serverCommand('FitnessQueueTest','Peer',{case='burpees-30',book=42})
                serverCommand('FitnessQueueTest','PeerComplete',{})
                assert(seen==true and state==nil and peerCase=='burpees-30'and peerBook==42 and peerComplete)
                assert(not command or next(command)==nil,'peer observation created a primary workout witness')
            end
        """)

    def test_lua_burpees_timer_retains_workout_after_head_removal_and_observes_tail_begin(self):
        try:
            from lupa import LuaRuntime
        except ImportError:
            self.skipTest('Lupa is required for continuation boundary checks')
        source=(ROOT/'tests/native_queue/fitness/client/ZZFitnessQueue.lua').read_text()
        start=source.index('local function sampleDurationStop(action)')
        end=source.index('-- The shared native begin boundary',start)
        for network in (False,True):
            lua=LuaRuntime()
            lua.globals().network=network
            lua.execute("""
                native=false;case=function()return 'burpees-30'end;command={};now=1000;gameClock=1800001
                getTimestampMs=function()return now end;O={clock=function()return gameClock end,durationClock=function()return gameClock end}
                isClient=function()return network end;nativePresent=true;stopReached={};seen={};ack={}
                player={getCharacterActions=function()return {contains=function()return nativePresent end}end}
                workout={Type='ISFitnessAction',character=player,action={},startMS=0,endMS=1800000};seen[workout]=true
                ISReadABook={};state={player=player,ids={items={tail=42}}}
                reader=setmetatable({Type='ISReadABook',character=player,item={getID=function()return 42 end,
                    getFullType=function()return 'Base.BookFirstAid1'end}},ISReadABook)
                ack[workout]={token='exact-token',state='started'}
                T={ActionQueueFitness={timing=function(action)return {startMS=action.startMS,endMS=action.endMS,sampleMS=gameClock,
                  stopMS=gameClock>=action.endMS and 1800001 or nil,stopTimestampMS=1000,confirmed=true}end},
                 ActionQueueAcknowledgements={observe=function(action,record)
                    assert(action==workout and record==ack[workout]);return record.state end}}
            """)
            lua.execute(source[start:end]+'\nsampleStop=sampleDurationStop;observeTail=observeDurationContinuation')
            lua.execute("""
                sampleStop(workout);assert(not command.durationStopDelayMilliseconds)
                -- The workout is absent/head changed, but keep its original stopwatch.
                now=1020;nativePresent=false;sampleStop(workout)
                assert(command.durationStopDelayMilliseconds==20)
                local timing=T.ActionQueueFitness.timing
                T.ActionQueueFitness.timing=function()return nil end -- private workout record was pruned
                now=1200;ack[workout].state='canceled';observeTail(reader)
                local proof=command.durationContinuation
                assert(proof.delayMilliseconds==200 and proof.reachedTimestampMilliseconds==1000
                    and proof.continuationTimestampMilliseconds==1200 and proof.workoutEndMS==1800000
                    and proof.nativeAbsent and proof.callback=='ISBaseTimedAction.begin')
                assert(proof.terminalState==(network and 'canceled'or 'singleplayer'))
                now=10000;sampleStop(workout);observeTail(reader)
                assert(command.durationContinuation==proof and proof.delayMilliseconds==200)
                T.ActionQueueFitness.timing=timing
                -- A wrong actor/tail/class or early reader earns no continuation proof.
                command={};stopReached={};gameClock=1799999;observeTail(reader)
                assert(not command.durationContinuation)
                gameClock=1800001;local item=reader.item;reader.item={getID=function()return 43 end,
                    getFullType=function()return 'Base.BookFirstAid1'end};observeTail(reader)
                assert(not command.durationContinuation);reader.item=item
                reader.character={};observeTail(reader);assert(not command.durationContinuation)
                reader.character=player;setmetatable(reader,{});observeTail(reader);assert(not command.durationContinuation)
            """)

    def test_both_modes_require_precise_full_body_with_only_observed_native_frame_uncertainty(self):
        for kind in ('sp', 'mp'):
            self.selection.update(cases=['burpees-30'],kind=kind,clients=2 if kind=='mp' else 1,
                languages=['EN','RU'] if kind=='mp' else ['EN'],options={'mp_host':True} if kind=='mp' else {})
            for change in ('missing-start','missing-stop','short','reversed','nonfinite'):
                evidence=self.evidence();record=evidence[0][1]['receipt']['records'][0]
                if change=='missing-start':record.pop('durationStartMS')
                elif change=='missing-stop':record.pop('durationStopMS')
                elif change=='short':record['durationStopMS']=record['durationStartMS']+1800000-1000.001
                elif change=='reversed':record['durationStopMS']=record['durationStartMS']-1
                else:record['durationStopMS']=float('nan')
                with self.subTest(kind=kind,change=change):
                    self.assertTrue(any('full duration' in issue for issue in self.verify(evidence)['issues']))
            # Calendar telemetry can span 29 minutes while the precise body ran all 30.
            evidence=self.evidence();record=evidence[0][1]['receipt']['records'][0]
            record.update(stopMS=1740000,durationStopMS=1800000)
            self.assertEqual(self.verify(evidence)['issues'],[])
            for shortfall in (0.001,503.54,1000):
                evidence=self.evidence();record=evidence[0][1]['receipt']['records'][0]
                record['durationStopMS']=record['durationStartMS']+1800000-shortfall
                with self.subTest(kind=kind,shortfall=shortfall):self.assertEqual(self.verify(evidence)['issues'],[])
            for field in ('durationStartFrameGameMS','durationStartFrameRealMS','durationStopFrameGameMS','durationStopFrameRealMS'):
                for value in (None,0,-1,float('nan'),float('inf'))+( (60000,100000) if 'Game' in field else ()):
                    evidence=self.evidence();record=evidence[0][1]['receipt']['records'][0]
                    if value is None:record.pop(field)
                    else:record[field]=value
                    with self.subTest(kind=kind,field=field,value=value):
                        self.assertTrue(any('full duration' in issue for issue in self.verify(evidence)['issues']))
            for change in ('missing','early','unconfirmed','different-start','changed-span','nonfinite'):
                evidence=self.evidence();command=evidence[0][1]['command'];stop=command['durationStops'][0]
                if change=='missing':command.pop('durationStops')
                elif change=='early':stop['stopMS']=stop['endMS']-0.001
                elif change=='unconfirmed':stop['confirmed']=False
                elif change=='different-start':stop['startMS']+=1
                elif change=='changed-span':stop['endMS']-=1
                else:stop['stopMS']=float('nan')
                with self.subTest(kind=kind,change=change):
                    self.assertTrue(any('actual local stop' in issue for issue in self.verify(evidence)['issues']))
            self.selection['cases']=['active-cancel']
            evidence=self.evidence();record=evidence[0][1]['receipt']['records'][0]
            record['durationStopMS']=record['durationStartMS']+600000
            self.assertTrue(any('full duration' in issue for issue in self.verify(evidence)['issues']))
            self.selection.update(mode='native',cases=['burpees-30'])
            evidence=self.evidence();record=evidence[0][1]['receipt']['records'][0]
            record.pop('durationStartMS');record.pop('durationStopMS')
            self.assertTrue(any('full duration' in issue for issue in self.verify(evidence)['issues']))
            evidence=self.evidence();record=evidence[0][1]['receipt']['records'][0]
            record['durationStopMS']=record['durationStartMS']+1798999
            self.assertTrue(any('full duration' in issue for issue in self.verify(evidence)['issues']))
            evidence=self.evidence();command=evidence[0][1]['command'];command['durationStops'][0]['stopMS']=command['durationStops'][0]['endMS']-1
            self.assertTrue(any('actual local stop' in issue for issue in self.verify(evidence)['issues']))
            self.selection['mode']='toolkit'

    def test_late_exhaustion_preserves_earned_work_and_native_tail_difference(self):
        for mode in ('native','toolkit'):
            for kind in ('sp','mp'):
                self.selection.update(mode=mode,kind=kind,cases=['late-exhaustion'],clients=2 if kind=='mp' else 1,
                    languages=['EN','RU'] if kind=='mp' else ['EN'],options={'mp_host':True} if kind=='mp' else {})
                with self.subTest(mode=mode,kind=kind):self.assertEqual(self.verify()['issues'],[])
                for change in ('healthy','moodle','movement','deadline','unconfirmed','no-authority','no-cost','no-xp',
                               'duplicate-stop','wrong-stop','tail','skipped-reps','wrong-continuation','late-removal','stop-xp','unexplained-xp'):
                    evidence=self.evidence();command=evidence[0][1]['command'];record=evidence[0][1]['receipt']['records'][0]
                    if change=='healthy':command['exhaustionStop']['state']['clinical']['endurance']=.8
                    elif change=='moodle':command['exhaustionStop']['state']['enduranceMoodle']=2
                    elif change=='movement':command['exhaustionStop']['state']['pressedMovement']=True
                    elif change=='deadline':command['exhaustionStop']['timing']['stopMS']=command['exhaustionStop']['timing']['endMS']
                    elif change=='unconfirmed':command['exhaustionStop']['timing']['confirmed']=False
                    elif change=='no-authority':record.pop('stopEntry')
                    elif change=='no-cost':record['lastRepBefore']['endurance']=.243
                    elif change=='no-xp':record['lastRepBefore']['fitnessXP']=10;record['lastRepBefore']['strengthXP']=10
                    elif change=='duplicate-stop':command['nativeStopCalls']=2
                    elif change=='wrong-stop':record['stopMethod']='complete'
                    elif change=='tail':command['tailPagesAtFinish']=100 if mode=='native' else 99
                    elif change=='skipped-reps':record['repSampleDelta']=2
                    elif change=='late-removal':command['durationStopDelayMilliseconds']=5000
                    elif change=='stop-xp':record['stopEntry']['clinical']['fitnessXP']+=1
                    elif change=='unexplained-xp':evidence[0][1]['receipt']['clinical']['fitnessXP']+=1
                    elif mode=='toolkit':command['durationContinuation']['nativeAbsent']=False
                    else:command['durationContinuation']={}
                    with self.subTest(mode=mode,kind=kind,change=change):self.assertTrue(self.verify(evidence)['issues'])

    def test_late_exhaustion_keeps_raw_and_active_clock_domains_separate(self):
        for kind in ('sp','mp'):
            self.selection.update(mode='toolkit',kind=kind,cases=['late-exhaustion'],clients=2 if kind=='mp' else 1,
                languages=['EN','RU'] if kind=='mp' else ['EN'],options={'mp_host':True} if kind=='mp' else {})
            for offset in (-1000,1000):
                evidence=self.evidence();local=evidence[0][1]['command']['exhaustionStop']
                local['state']['durationMS']+=offset;local['timing']['worldSampleMS']+=offset
                with self.subTest(kind=kind,offset=offset):self.assertEqual(self.verify(evidence)['issues'],[])
            for change in ('missing','nonfinite','wrong-type','stale','authority-drift'):
                evidence=self.evidence();local=evidence[0][1]['command']['exhaustionStop']
                if change=='missing':local['timing'].pop('worldSampleMS')
                elif change=='nonfinite':local['timing']['worldSampleMS']=float('nan')
                elif change=='wrong-type':local['timing']['worldSampleMS']='1620000'
                elif change=='stale':local['timing']['worldSampleMS']-=1
                else:
                    local['state']['durationMS']+=60000;local['timing']['worldSampleMS']+=60000
                with self.subTest(kind=kind,change=change):self.assertTrue(self.verify(evidence)['issues'])

    def test_host_cached_server_moodle_is_telemetry_not_the_local_stop_cause(self):
        for mode in ('native','toolkit'):
            self.selection.update(mode=mode,kind='mp',cases=['late-exhaustion'],clients=2,languages=['EN','RU'],options={'mp_host':True})
            for cached in (0,1,2,3,4):
                evidence=self.evidence();record=evidence[0][1]['receipt']['records'][0]
                record['stopEntry']['enduranceMoodle']=cached
                with self.subTest(mode=mode,cached=cached):self.assertEqual(self.verify(evidence)['issues'],[])
                for change in ('healthy-server','healthy-client','client-moodle','bad-cache','early-horizon'):
                    changed=copy.deepcopy(evidence);receipt=changed[0][1]['receipt'];entry=receipt['records'][0]['stopEntry']
                    if change=='healthy-server':entry['clinical']['endurance']=.5
                    elif change=='healthy-client':changed[0][1]['command']['exhaustionStop']['state']['clinical']['endurance']=.5
                    elif change=='client-moodle':changed[0][1]['command']['exhaustionStop']['state']['enduranceMoodle']=2
                    elif change=='bad-cache':entry['enduranceMoodle']=-1
                    else:receipt['receiptDurationMS']=receipt['records'][0]['durationStopMS']-1
                    with self.subTest(mode=mode,cached=cached,change=change):self.assertTrue(self.verify(changed)['issues'])

    def test_late_exhaustion_accounts_each_post_stop_xp_event_without_claiming_its_caller(self):
        for kind in ('sp','mp'):
            self.selection.update(mode='toolkit',kind=kind,cases=['late-exhaustion'],clients=2 if kind=='mp' else 1,
                languages=['EN','RU'] if kind=='mp' else ['EN'],options={'mp_host':True} if kind=='mp' else {})
            for prefix in ((1,) if kind=='mp' else (0,1)):
                evidence=self.evidence();receipt=evidence[0][1]['receipt'];record=receipt['records'][0]
                end=record['stopMS'];sample=copy.deepcopy(record['postStopXP']['baseline']);sample['fitnessXP']+=1
                event=dict(perk='Fitness',amount=1,clinical=sample,calendarMS=end+prefix*100,
                    durationMS=end+prefix*100,currentExerciseCleared=True,observerActive=prefix==0,
                    nativeAbsent=True,reps=record['reps'],enduranceWarning=.25)
                record['postStopXP']['events']=[event]
                record['afterXPEventCount']=1-prefix
                if prefix==0:record['after']['fitnessXP']+=1
                receipt['clinical']['fitnessXP']+=1
                with self.subTest(kind=kind,prefix=prefix):self.assertEqual(self.verify(evidence)['issues'],[])
                for change in ('missing','duplicate','amount','strength','native-present','exercise','healthy','reps','source-error',
                               'wrong-prefix','after-horizon','unexplained','extra-regularity','stop-cost'):
                    changed=copy.deepcopy(evidence);r=changed[0][1]['receipt'];rec=r['records'][0];ledger=rec['postStopXP'];e=ledger['events'][0]
                    if change=='missing':ledger['events']=[];rec['afterXPEventCount']=0
                    elif change=='duplicate':ledger['events']*=2
                    elif change=='amount':e['amount']=2
                    elif change=='strength':e['perk']='Strength'
                    elif change=='native-present':
                        if kind=='mp':e['observerActive']=True
                        else:e['nativeAbsent']=False
                    elif change=='exercise':e['currentExerciseCleared']=False
                    elif change=='healthy':e['clinical']['endurance']=.5
                    elif change=='reps':e['reps']+=1
                    elif change=='source-error':ledger['error']='observation failed'
                    elif change=='wrong-prefix':rec['afterXPEventCount']=prefix
                    elif change=='after-horizon':e['durationMS']=r['receiptDurationMS']+1
                    elif change=='unexplained':r['clinical']['fitnessXP']+=1
                    elif change=='extra-regularity':e['clinical']['regularity']['burpees']+=1
                    else:rec['stopEntry']['clinical']['strengthXP']+=1
                    with self.subTest(kind=kind,prefix=prefix,change=change):self.assertTrue(self.verify(changed)['issues'])

    def test_original_regularity_receipts_remain_valid_for_existing_cases(self):
        self.selection['cases'] = ['empty']
        evidence = self.evidence()
        def legacy(value):
            if isinstance(value, dict):
                if 'regularity' in value:
                    value['regularity'].pop('burpees', None)
                for child in value.values():legacy(child)
            elif isinstance(value, list):
                for child in value:legacy(child)
        legacy(evidence[0]);legacy(evidence[1])
        self.assertEqual(self.verify(evidence)['issues'], [])

    def verify(self, evidence=None):
        rows, raw, peers = evidence or self.evidence()
        authority = '\n'.join('[FITNESS_TEST] '+marker+' '+json.dumps(value) for marker,value in raw)
        client_lines=[]
        for row in rows:
            command=row.get('command',{})
            transitions=command.get('editorTransitions',[])
            if 'editorCancelBoundary'in command:
                client_lines.append('[FITNESS_TEST] EDITOR_CANCEL '+json.dumps(command['editorCancelBoundary']))
                if transitions:client_lines.append('[FITNESS_TEST] EDITOR_TRANSITION '+json.dumps(transitions[0]))
            if 'editorCleanupBoundary'in command:
                client_lines.append('[FITNESS_TEST] EDITOR_CLEANUP '+json.dumps(command['editorCleanupBoundary']))
                if len(transitions)>1:client_lines.append('[FITNESS_TEST] EDITOR_TRANSITION '+json.dumps(transitions[1]))
            client_lines.extend('[FITNESS_TEST] SETTLED_LEDGER '+json.dumps(entry) for entry in command.get('settledLedgers',[]))
            client_lines.append('[QUEUE_CHECK] '+json.dumps(row))
        client = '\n'.join(client_lines)+'\n[FITNESS_TEST] COMPLETE\n'
        if self.selection['kind']=='mp':
            (self.root/'server-launch.log').write_text(authority)
            (self.root/'client2-launch.log').write_text('\n'.join('[QUEUE_CHECK] '+json.dumps(row) for row in peers)+'\n[FITNESS_TEST] COMPLETE\n')
        else:
            client += authority
        (self.root/'client1-launch.log').write_text(client)
        return fitness.verify(self.root, self.selection, {})

    def test_complete_toolkit_sp_and_real_host_evidence(self):
        for kind in ('sp','mp'):
            self.selection.update(kind=kind, clients=2 if kind=='mp' else 1,
                                  languages=['EN','RU'] if kind=='mp' else ['EN'], options={'mp_host':True} if kind=='mp' else {})
            with self.subTest(kind=kind):
                fitness.validate(self.selection)
                result = self.verify()
                self.assertEqual(result['issues'], [])
                self.assertTrue(all(row['status']=='passed' for row in result['outcomes']))
                self.assertEqual([(row['actor'],row['case']) for row in result['outcomes']],
                    [(actor,case) for actor in (('client1','client2') if kind=='mp' else ('client1',)) for case in self.selection['cases']])

    def test_native_control_success_keeps_exact_contract(self):
        self.selection.update(mode='native',cases=['empty','active-cancel'])
        self.assertEqual(self.verify()['issues'], [])

    def test_rejects_non_host_single_client_mp_partial_pack_and_reordered_cases(self):
        for changes in ({'mods':fitness.MODS[:-1]}, {'cases':['queued','empty']}, {'cases':['empty','empty']},
                        {'clients':True}, {'kind':'mp','clients':1,'languages':['EN']},
                        {'options':{'world_template':'/tmp/save'}}, {'kind':'mp','clients':2,'languages':['EN','RU'],'options':{}}):
            with self.subTest(changes=changes), self.assertRaises(ValueError):
                fitness.validate(dict(self.selection,**changes))

    def test_rejects_fake_real_repetition_and_clinical_proofs(self):
        self.selection['cases']=['empty']
        for field,value in (('reps',0),('reps',True),('minEndurance',1),('lastRepMS',700000),
                            ('lastRep',clinical()),('after',{}),('durationStopMS',100000),
                            ('previousStopSettled',False),('serverStopReturned',False),('currentExerciseCleared',False)):
            evidence=copy.deepcopy(self.evidence())
            evidence[0][1]['receipt']['records'][0][field]=value
            evidence[1][-1][1]['records'][0][field]=value
            with self.subTest(field=field,value=value):
                self.assertTrue(self.verify(evidence)['issues'])

    def test_host_cancel_within_one_calendar_tick_still_requires_elapsed_world_time(self):
        self.selection.update(mode='toolkit', kind='mp', clients=2, languages=['EN','RU'],
                              cases=['active-cancel-restore'])
        events, authority, peers = self.evidence()
        for row in [events[1]['receipt'], dict(authority)['VERIFIED']]:
            record = row['records'][0]
            record['lastRepMS'] = record['stopMS'] = record['startMS']
        self.assertEqual(self.verify((events, authority, peers))['issues'], [])
        for row in [events[1]['receipt'], dict(authority)['VERIFIED']]:
            record = row['records'][0]
            record['durationStopMS'] = record['durationStartMS']
        self.assertTrue(self.verify((events, authority, peers))['issues'])

    def test_rejects_forged_inventory_and_lost_closed_ui_equipment(self):
        self.selection['cases']=['closed-ui-restore']
        for mutate in (
            lambda row: row.update(primary=False),
            lambda row: row.update(worn=[]),
            lambda row: row['items'][0].update(container=102),
            lambda row: row['items'].append(dict(row['items'][0])),
        ):
            evidence=copy.deepcopy(self.evidence())
            mutate(evidence[0][1]['receipt']['inventory']);mutate(evidence[1][-1][1]['inventory'])
            self.assertTrue(self.verify(evidence)['issues'])

    def test_rejects_queue_wait_timer_expiration_and_constructor_side_effect(self):
        self.selection['cases']=['queued']
        for field,value in (('waitMS',599999),('waitingNoExercise',False),('waitingNoClinicalEffects',False),('minutes',1)):
            evidence=copy.deepcopy(self.evidence());evidence[0][1]['command'][field]=value
            with self.subTest(field=field):self.assertTrue(self.verify(evidence)['issues'])

    def test_rejects_sequential_server_overlap_and_absent_second_workout(self):
        self.selection['cases']=['sequential']
        for overlap in (True,False):
            evidence=copy.deepcopy(self.evidence())
            for receipt in (evidence[0][1]['receipt'],evidence[1][-1][1]):
                if overlap:receipt['records'][1]['startMS']=500000
                else:receipt['records'].pop()
            self.assertTrue(self.verify(evidence)['issues'])

    def test_rejects_lost_or_stale_real_peer_receipt_and_terminal_ack(self):
        self.selection.update(kind='mp',clients=2,languages=['EN','RU'],options={'mp_host':True},cases=['empty'])
        for change in ('peer','book','terminal','tail'):
            evidence=copy.deepcopy(self.evidence())
            if change=='peer':evidence[2].clear()
            elif change=='book':evidence[2][0]['book']=9999
            elif change=='terminal':evidence[0][1]['command']['terminalAcks']=[]
            else:
                evidence[0][1]['receipt']['tailRead']=False;evidence[1][-1][1]['tailRead']=False
            with self.subTest(change=change):self.assertTrue(self.verify(evidence)['issues'])

    def test_rejects_missing_item_that_still_awards_exercise_xp(self):
        self.selection['cases']=['missing-dumbbell']
        evidence=copy.deepcopy(self.evidence())
        for receipt in (evidence[0][1]['receipt'],evidence[1][-1][1]):receipt['clinical']=clinical(2,.9,1,1)
        self.assertTrue(self.verify(evidence)['issues'])

    def test_native_failures_are_never_reported_as_toolkit_pass(self):
        self.selection.update(mode='native',cases=['queued'])
        evidence=copy.deepcopy(self.evidence());evidence[0][1]['command']['waitingNoExercise']=False
        result=self.verify(evidence)
        self.assertEqual(result['outcomes'][0]['status'],'failed')
        self.assertFalse(result['outcomes'][0]['outcome']['effectsVerified'])

    def test_source_guards_remain_unmodified_on_sp_and_clients(self):
        source=(ROOT/'tests/native_queue/fitness/shared/QueueFitnessObservation.lua').read_text()
        guard=source.index('if not isServer()then return O end')
        self.assertGreater(source.index('ISFitnessAction[begin]='),guard)
        self.assertGreater(source.index('ISReadABook.serverStart='),guard)
        self.assertGreater(source.index('ISDropWorldItemAction.complete='),guard)
        self.assertGreater(source.index('ISFitnessAction.exeLooped='),guard)
        self.assertGreater(source.index('ISFitnessAction[method]='),guard)
        self.assertNotIn('setGameSpeed(',source)
        self.assertNotIn('AddXP(',source)
        self.assertNotIn(':exerciseRepeat(',source)

    def test_lua_observer_preserves_client_callbacks_and_counts_real_server_calls(self):
        try:
            from lupa import LuaRuntime
        except ImportError:
            self.skipTest('Lupa is required for Lua observer checks')
        source=(ROOT/'tests/native_queue/fitness/shared/QueueFitnessObservation.lua').read_text()
        for server in (False,True):
            lua=LuaRuntime()
            lua.globals().server_mode=server
            lua.execute("""
                isServer=function()return server_mode end;isClient=function()return false end
                local now=0
                function advance()now=now+1000 end
                getGameTime=function()return {getCalender=function()return {getTimeInMillis=function()return now end}end,
                 getNightsSurvived=function()return 0 end,getTimeOfDay=function()return 7+now/3600000 end,
                 getGameWorldSecondsSinceLastUpdate=function()return .8 end,
                 getRealworldSecondsSinceLastUpdate=function()return .033 end}end
                calls={start=0,loop=0,stop=0,xp=0}
                fit={current=nil,getCurrentExe=function(self)return self.current end}
                player={getFitness=function()return fit end}
                ISFitnessAction={
                 serverStart=function(self)calls.start=calls.start+1;fit.current=self.exeDataType end,
                 exeLooped=function(self)calls.loop=calls.loop+1;calls.xp=calls.xp+5 end,
                 serverStop=function(self)calls.stop=calls.stop+1;fit.current=nil end,
                 complete=function()return true end,
                 start=function()return 'original' end,
                 stop=function()return 'original' end,
                 perform=function()return 'original' end}
                ISDropWorldItemAction={complete=function()calls.dropComplete=(calls.dropComplete or 0)+1;return true end};package.preload['TimedActions/ISDropWorldItemAction']=function()return ISDropWorldItemAction end
                ISReadABook={serverStart=function()calls.readStart=(calls.readStart or 0)+1;return 'native-reader-result'end};package.preload['TimedActions/ISReadABook']=function()return ISReadABook end
                originalStart,originalLoop,originalStop=ISFitnessAction.start,ISFitnessAction.exeLooped,ISFitnessAction.stop
                package.preload['TimedActions/ISFitnessAction']=function()return ISFitnessAction end
            """)
            lua.execute('Events={AddXP={Add=function()end}}')
            observation=lua.execute(source)
            lua.globals().observer=observation
            lua.execute("""
                observer.clinical=function()return {fitnessXP=calls.xp,endurance=1-calls.xp/100}end
                observer.reset(player,'probe')
                action={character=player,exeDataType='squats',timeToExe=10,repnb=0,startMS=0,
                 Type='ISFitnessAction',getDuration=function()return 5000000 end,isStarted=function()return true end}
                assert(ISFitnessAction.start==originalStart and ISFitnessAction.stop==originalStop)
                if server_mode then
                 ISFitnessAction.serverStart(action);advance()
                 ISFitnessAction.exeLooped(action);advance();ISFitnessAction.exeLooped(action);advance()
                 ISFitnessAction.serverStop(action)
                 local receipt=observer.receipt(player)
                 assert(calls.start==1 and calls.loop==2 and calls.stop==1 and calls.xp==10)
                 assert(#receipt.records==1 and receipt.records[1].reps==2)
                 assert(receipt.records[1].before.fitnessXP==0 and receipt.records[1].after.fitnessXP==10)
                 assert(receipt.records[1].durationStartMS==0 and math.abs(receipt.records[1].durationStopMS-3000)<.00001)
                 assert(receipt.records[1].durationStartFrameGameMS==800 and receipt.records[1].durationStartFrameRealMS==33
                  and receipt.records[1].durationStopFrameGameMS==800 and receipt.records[1].durationStopFrameRealMS==33)
                 assert(receipt.serverStopSettled and receipt.currentExerciseCleared)
                 observer.tailID=42;observer.inventory=function()return {exact='inventory'}end
                 observer.activation=function()return {exact='activation'}end
                 local book={getID=function()return 42 end,getFullType=function()return 'Base.BookFirstAid1'end}
                 assert(ISReadABook.serverStart({character=player,item=book})=='native-reader-result')
                 assert(calls.readStart==1 and observer.tailStart.id==42 and observer.tailStart.workouts==1
                  and not observer.tailStart.observerActive and observer.tailStart.inventory.exact=='inventory'
                  and observer.tailStart.activation.exact=='activation')
                 observer.captureStorage=true;observer.bagID=55
                 observer.placement=function(_,callback,succeeded)return {callback=callback,succeeded=succeeded}end
                 assert(ISDropWorldItemAction.complete({character=player,item={getID=function()return 55 end}})==true)
                 assert(calls.dropComplete==1 and #observer.placements==1 and observer.placements[1].succeeded
                  and observer.placements[1].callback=='ISDropWorldItemAction.complete')
                else
                 assert(ISFitnessAction.exeLooped==originalLoop)
                 PZSurvivorToolkit={ActionQueueFitness={timing=function()return {startMS=-600000,stopMS=0,source='active-native-frames'}end}}
                 advance()
                 observer.sample(action);action.repnb=2;calls.xp=10;advance();observer.sample(action)
                 fit.current=nil;advance();observer.durationStop(action,PZSurvivorToolkit.ActionQueueFitness.timing(action));observer.sample(nil)
                 local receipt=observer.receipt(player)
                 assert(calls.start==0 and calls.loop==0 and calls.stop==0 and calls.xp==10)
                 assert(#receipt.records==1 and receipt.records[1].reps==2)
                 assert(math.abs(receipt.records[1].durationStartMS-1000)<.00001 and math.abs(receipt.records[1].durationStopMS-3000)<.00001,
                  'SP duration must remain independent of a false production timer')
                 assert(receipt.records[1].timerStartMS==-600000 and receipt.records[1].timerStopMS==0
                  and receipt.records[1].timerSource=='active-native-frames','runtime timer diagnostics lost')
                 assert(receipt.serverStopSettled and receipt.currentExerciseCleared)
                end
                PZSurvivorToolkit=nil
                observer.captureStorage=false;observer.reset(player,'empty-restore');action.fitnessWitness=nil;action.startMS=-60000;action.endMS=540000
                if server_mode then ISFitnessAction.serverStart(action)else observer.sample(action)end
                local natural=observer.records[1]
                assert(natural.nativeClock.constructorStartMS==-60000 and natural.nativeClock.deadlineMS==540000
                 and natural.startMS==natural.nativeClock.observedBodyStartMS and natural.startMS~=action.startMS,
                 'observer conflated constructor and actual body start')
                advance()
                if server_mode then ISFitnessAction.serverStop(action)else observer.sample(nil)end
                assert(natural.nativeClock.constructorStartAtStopMS==-60000 and natural.nativeClock.deadlineAtStopMS==540000)
            """)
        lua=LuaRuntime()
        for path in (ROOT/'tests/native_queue/fitness').rglob('*.lua'):
            lua.compile(path.read_text())

    def test_precise_observer_clock_advances_within_calendar_minute_and_preserves_long_world_precision(self):
        try:
            from lupa import LuaRuntime
        except ImportError:
            self.skipTest('Lupa is required for precise fitness clock checks')
        lua=LuaRuntime()
        lua.execute("""
            package.preload['TimedActions/ISFitnessAction']=function()return {}end
            nights=0;hour=7
            getGameTime=function()return {getNightsSurvived=function()return nights end,
                getTimeOfDay=function()return hour end,
                getCalender=function()return {getTimeInMillis=function()return 0 end}end}end
            isServer=function()return false end
        """)
        lua.execute('Events={AddXP={Add=function()end}}')
        lua.globals().observer=lua.execute((ROOT/'tests/native_queue/fitness/shared/QueueFitnessObservation.lua').read_text())
        lua.execute("""
            assert(observer.durationClock()==0 and observer.clock()==0)
            hour=7+1/120;assert(math.abs(observer.durationClock()-30000)<.00001 and observer.clock()==0)
            nights=1000000;hour=7;local before=observer.durationClock()
            hour=7.5;assert(observer.durationClock()-before==1800000,'long-world clock lost selected minute precision')
            nights=0;hour=6.999;local previous=observer.durationClock()
            nights=1;hour=7;assert(observer.durationClock()>previous and observer.durationClock()==86400000)
        """)

    def test_native_hidden_get_up_action_extraction_is_exact_and_read_only(self):
        try:
            from lupa import LuaRuntime
        except ImportError:
            self.skipTest('Lupa is required for native callback shape checks')
        lua=LuaRuntime()
        lua.execute("""
            package.preload['QueueFitnessObservation']=function()return {}end
            ISTimedActionQueue={add=function()return 'original' end}
        """)
        fixture=lua.execute((ROOT/'tests/native_queue/fitness/shared/QueueFitnessFixture.lua').read_text())
        lua.globals().fixture=fixture
        lua.execute("""
            local player={};local panel={player=player,exeTime={getInternalText=function()return '10'end}}
            local action={Type='ISFitnessAction',character=player,fitnessUI=panel,exercise='bicepscurl',timeToExe=10}
            local wrapper={Type='ISWaitWhileGettingUp',onCompleteFunc=ISTimedActionQueue.add,onCompleteArgs={p1=action}}
            local found,deferred=fixture.requestedAction(wrapper,panel,true,'bicepscurl')
            assert(found==action and deferred and wrapper.onCompleteFunc==ISTimedActionQueue.add and wrapper.onCompleteArgs.p1==action)
            assert(fixture.requestedAction(wrapper,panel,false,'bicepscurl')==nil)
            assert(fixture.requestedAction(wrapper,panel,true,'squats')==nil)
            wrapper.onCompleteFunc=function()end
            assert(fixture.requestedAction(wrapper,panel,true,'bicepscurl')==nil)
            wrapper.onCompleteFunc=ISTimedActionQueue.add;wrapper.onCompleteArgs={p2=action}
            assert(fixture.requestedAction(wrapper,panel,true,'bicepscurl')==nil)
            wrapper.onCompleteArgs={p1=action};action.timeToExe=1
            assert(fixture.requestedAction(wrapper,panel,true,'bicepscurl')==nil)
        """)

    def test_borrowed_dumbbell_requires_transfer_progress_and_authoritative_start_hand(self):
        self.selection['cases']=['closed-ui-restore']
        for mutation in ('progress','source','start-hand','start-container','bag-worn'):
            evidence=copy.deepcopy(self.evidence())
            command=evidence[0][1]['command']
            if mutation=='progress':command['borrowedTransferProgress']=False
            elif mutation=='source':command['borrowedSourceBag']=99999
            else:
                for receipt in (evidence[0][1]['receipt'],evidence[1][-1][1]):
                    start=receipt['records'][0]['startEquipment']
                    if mutation=='start-hand':start['primary']=False
                    elif mutation=='start-container':start['items'][-1]['container']=102
                    else:start['worn']=[dict(id=102,location='Back')]
            with self.subTest(mutation=mutation):self.assertTrue(self.verify(evidence)['issues'])

    def test_visible_progress_rejects_wrong_total_elapsed_fraction_and_nonfinite_values(self):
        self.selection['cases']=['empty']
        for key,value in (('total',1),('elapsed',0),('elapsed',11),('fraction',0),('fraction',1.1),
                          ('fraction',float('inf')),('elapsed',float('nan')),('sampleMS',1),('label','')):
            evidence=copy.deepcopy(self.evidence());evidence[0][1]['command']['progressSamples'][0][key]=value
            with self.subTest(key=key,value=value):
                self.assertTrue(any('visible progress' in issue for issue in self.verify(evidence)['issues']))

    def exhaustion_passive_evidence(self):
        self.selection['cases']=['exhaustion']
        evidence=copy.deepcopy(self.evidence())
        evidence[0][1]['command']['waitingNoClinicalEffects']=False
        for receipt in (evidence[0][1]['receipt'],evidence[1][-1][1]):receipt['clinical']['fitnessXP']=10
        return evidence

    def test_exhaustion_native_passive_fitness_xp_is_not_an_exercise_replay(self):
        result=self.verify(self.exhaustion_passive_evidence())
        self.assertEqual(result['issues'],[])
        self.assertEqual(result['outcomes'][0]['status'],'passed')
        self.assertFalse(result['outcomes'][0]['outcome']['command']['waitingNoClinicalEffects'])
        self.assertEqual(result['outcomes'][0]['outcome']['receipt']['clinical']['fitnessXP'],10)

    def test_exhaustion_rejects_strength_regularity_stiffness_repetitions_and_xp_decrease(self):
        for mutation in ('strength','regularity','stiffness','records','started-order','fitness-decrease','initial-missing','initial-changed','flag-missing'):
            evidence=self.exhaustion_passive_evidence()
            for receipt in (evidence[0][1]['receipt'],evidence[1][-1][1]):
                if mutation=='strength':receipt['clinical']['strengthXP']=1
                elif mutation=='regularity':receipt['clinical']['regularity']['squats']=.08
                elif mutation=='stiffness':receipt['clinical']['stiffness']['legs']=1
                elif mutation=='records':receipt['records']=[{'exercise':'squats','reps':1}]
                elif mutation=='fitness-decrease':receipt['clinical']['fitnessXP']=-1
            command=evidence[0][1]['command']
            if mutation=='started-order':command['startedOrder']=['squats']
            elif mutation=='initial-missing':command.pop('initialClinical')
            elif mutation=='initial-changed':command['initialClinical']['strengthXP']=1
            elif mutation=='flag-missing':command.pop('waitingNoClinicalEffects')
            with self.subTest(mutation=mutation):self.assertTrue(self.verify(evidence)['issues'])

    def test_missing_dumbbell_and_pending_cancel_still_reject_any_unstarted_xp(self):
        for case in ('pending-cancel','missing-dumbbell'):
            self.selection['cases']=[case]
            evidence=copy.deepcopy(self.evidence())
            for receipt in (evidence[0][1]['receipt'],evidence[1][-1][1]):receipt['clinical']['fitnessXP']=1
            with self.subTest(case=case):
                self.assertTrue(any('rejected workout changed XP' in issue for issue in self.verify(evidence)['issues']))

    def ghost_evidence(self):
        self.selection.update(mode='native',cases=['missing-dumbbell','closed-ui-restore'])
        evidence=copy.deepcopy(self.evidence())
        failed=evidence[0][1]
        failed.update(status='failed',reason='independent-tail-not-preserved')
        failed['receipt'].update(records=[],tailRead=False,currentExerciseCleared=False)
        failed['command'].update(startedOrder=[],activeObserved=False,clientCurrentExerciseCleared=False)
        receipt=next(row for marker,row in evidence[1] if marker=='VERIFIED' and row['case']=='missing-dumbbell')
        receipt.update(records=[],tailRead=False,currentExerciseCleared=False)
        evidence[0][-1]['failed']=1
        recovery=dict(case='missing-dumbbell',mode='native',actor='client1',failedCaseRecorded=True,
            queueEmpty=True,nativeActions=0,observerRecords=0,observerActive=False,exactObjectMatched=True,cleared=True,
            before=clinical(),after=clinical(),inventoryBefore=copy.deepcopy(receipt['inventory']),inventoryAfter=copy.deepcopy(receipt['inventory']))
        insertion=next(i+1 for i,(marker,row) in enumerate(evidence[1]) if marker=='VERIFIED' and row['case']=='missing-dumbbell')
        evidence[1].insert(insertion,('RECOVERY',recovery))
        return evidence

    def test_recorded_native_ghost_stays_failed_but_later_control_is_retained(self):
        result=self.verify(self.ghost_evidence())
        self.assertEqual([row['status'] for row in result['outcomes']],['failed','passed'])
        self.assertEqual(len(result['evidence']['recoveries']),1)
        self.assertFalse(result['outcomes'][0]['outcome']['receipt']['currentExerciseCleared'])
        self.assertFalse(result['outcomes'][0]['outcome']['receipt']['tailRead'])

    def test_recovery_witness_rejects_nonfinite_changed_or_active_state(self):
        for key,value in (('nativeActions',1),('observerRecords',1),('observerActive',True),('queueEmpty',False),
                          ('failedCaseRecorded',False),('exactObjectMatched',False),('cleared',False),
                          ('mode','toolkit'),('before',clinical(float('inf'))),('after',clinical(100))):
            evidence=self.ghost_evidence()
            witness=next(row for marker,row in evidence[1] if marker=='RECOVERY')
            witness[key]=value
            with self.subTest(key=key):
                result=self.verify(evidence)
                self.assertTrue(any('recovery' in issue for issue in result['issues']))
        evidence=self.ghost_evidence()
        witness=next(row for marker,row in evidence[1] if marker=='RECOVERY')
        witness['inventoryAfter']['items'].pop()
        self.assertTrue(any('recovery' in issue for issue in self.verify(evidence)['issues']))

    def test_recovery_must_follow_published_failed_case(self):
        self.verify(self.ghost_evidence())
        path=self.root/'client1-launch.log';text=path.read_text()
        line=next(line for line in text.splitlines() if '[FITNESS_TEST] RECOVERY ' in line)
        path.write_text(line+'\n'+text.replace(line+'\n',''))
        result=fitness.verify(self.root,self.selection,{})
        self.assertTrue(any('recovery preceded' in issue for issue in result['issues']))

    def isolation_evidence(self, case='closed-ui-restore'):
        self.selection.update(kind='mp', mode='native', cases=[case], clients=2, languages=['EN','RU'], options={'mp_host':True})
        evidence=self.evidence();rows,raw,_=evidence;row=rows[1];prep=raw[0][1];ids=prep['items']
        initial=ground_inventory(ids,prep['inventory']);storage=storage_snapshot(ids,prep['inventory'],'world',True)
        storage['favorite']=prep['storage']['favorite'];activation={str(ids['hammer']):False}
        row.update(status='failed',reason='independent-tail-not-preserved')
        row['command'].update(queueDrained=True,activeObserved=False,startedOrder=[],clientCurrentExerciseCleared=False,clientInventory=initial)
        row['receipt'].update(tailRead=False,records=[],violations=[],inventory=initial,clinical=clinical(),currentExerciseCleared=True,serverStopSettled=True)
        rows[-1]['failed']=1
        context=dict(case=case,actor='client1',mode='native',kind='mp',failedCaseRecorded=True,failedRowUnchanged=True,
                     queueEmpty=True,nativeActions=0,observerActive=False,localRecords=0)
        authority=dict(case=case,phase='before',items=ids,serverIdle=True,currentExerciseCleared=True,records=0,
            observerActive=False,nativeActions=0,failedCaseRecorded=True,inventory=initial,storage=storage,clinical=clinical(),activation=activation)
        start=dict(context,phase='started',exactObjectMatched=True,cleared=True,authority=authority,before=clinical(),after=clinical(),
            inventoryBefore=initial,inventoryAfter=initial,activationBefore=activation,activationAfter=activation,storageBefore=storage,recoveryRequired=True)
        final=copy.deepcopy(prep['inventory']);final.update(primary=False,secondary=ids['screwdriver'],worn=[])
        next(value for value in final['items'] if value['id']==ids['dumbbell'])['container']='root'
        carried=copy.deepcopy(storage);carried.update(endpoint='root',world=False)
        settled_authority=dict(authority,phase='after',inventory=final,storage=carried)
        end=dict(context,phase='settled',currentExerciseCleared=True,nativeBegins=[dict(kind='ISInventoryTransferAction',id=ids['bag'],callback='ISBaseTimedAction.begin')],
            recoveryRequired=True,recoveryCallbacks=1,recoveryCallbackSucceeded=True,recoveryTransaction=17,recoveryAuthorityCompleted=True,
            recoveryStart=dict(id=ids['bag'],kind='Base.Bag_Schoolbag',source='world',destination='root',callback='ISBaseTimedAction.begin',
                storage=storage,inventory=initial,nativeClock=2000),authority=settled_authority,clinical=clinical(),inventory=final,activation=activation,storage=carried)
        return evidence,start,end

    def verify_isolation(self,evidence,start,end,order='normal',ready_order='normal'):
        self.verify(evidence);rows,raw,_=evidence
        marker=lambda key,value:'[FITNESS_TEST] '+key+' '+json.dumps(value)+'\n'
        line=lambda value:'[QUEUE_CHECK] '+json.dumps(value)+'\n'
        started=marker('ISOLATION_STARTED',start);settled=marker('ISOLATION_SETTLED',end)
        middle=started+line(rows[1])+settled if order=='before-failure' else line(rows[1])+started+settled
        if order=='next-overlap':middle=line(rows[1])+started+'[FITNESS_TEST] MENU_READY {}\n'+settled
        if order=='duplicate':middle+=started+settled
        client=line(rows[0])+middle+line(rows[-1])+'[FITNESS_TEST] COMPLETE\n'
        authority=''.join(marker(key,value) for key,value in raw)
        ready=marker('ISOLATION_READY',start['authority'])+marker('ISOLATION_READY',end['authority'])
        authority=ready+authority if ready_order=='early' else authority+ready
        (self.root/'client1-launch.log').write_text(client);(self.root/'server-launch.log').write_text(authority)
        return fitness.verify(self.root,self.selection,{})

    def test_native_isolation_keeps_failed_rows_and_native_equipment_differences(self):
        for case in fitness.BORROWED_CASES:
            with self.subTest(case=case):
                evidence,start,end=self.isolation_evidence(case)
                result=self.verify_isolation(evidence,start,end)
                self.assertEqual([issue for issue in result['issues'] if 'isolation' in issue],[])
                self.assertEqual(len(result['evidence']['isolations']),2)
                self.assertTrue(all(value['status']=='failed' for value in result['outcomes']))
                self.assertEqual(evidence[0][1]['status'],'failed')
                self.assertNotEqual(end['inventory'],evidence[1][0][1]['inventory'])

    def test_native_isolation_rejects_order_live_workouts_loss_and_unconfirmed_recovery(self):
        for change in ('before-failure','next-overlap','duplicate','authority-early','mode','not-failed','workout','local-active','server-active',
                       'wrong-ids','lost','duplicate-item','type','favorite','bag-world','effects','authority-effects','callback','transaction','fake-start','no-start','repeat-start','row-mutated'):
            evidence,start,end=self.isolation_evidence();order='normal';ready_order='normal'
            if change in ('before-failure','next-overlap','duplicate'):order=change
            elif change=='authority-early':ready_order='early'
            elif change=='mode':self.selection['mode']='toolkit'
            elif change=='not-failed':evidence[0][1]['status']='passed'
            elif change=='workout':evidence[0][1]['receipt']['records']=[{}]
            elif change=='local-active':start['observerActive']=True
            elif change=='server-active':end['authority']['nativeActions']=1
            elif change=='wrong-ids':end['authority']['items']=dict(end['authority']['items'],bag=999)
            elif change=='lost':end['inventory']['items'].pop()
            elif change=='duplicate-item':end['inventory']['items'].append(end['inventory']['items'][0])
            elif change=='type':end['inventory']['items'][0]['kind']='Base.Pencil'
            elif change=='favorite':end['storage']['favorite']=not end['storage']['favorite']
            elif change=='bag-world':end['storage'].update(endpoint='world',world=dict(x=1,y=2,z=0,linked=True))
            elif change=='effects':end['clinical']['strengthXP']+=1
            elif change=='authority-effects':end['authority']['clinical']=clinical(xp=1)
            elif change=='callback':end['recoveryCallbackSucceeded']=False
            elif change=='transaction':end['recoveryAuthorityCompleted']=False
            elif change=='fake-start':end['recoveryStart']['callback']='fixture-poll'
            elif change=='no-start':end['nativeBegins']=[]
            elif change=='repeat-start':end['nativeBegins']*=2
            else:end['failedRowUnchanged']=False
            with self.subTest(change=change):
                self.assertTrue(any('isolation' in issue for issue in self.verify_isolation(evidence,start,end,order,ready_order)['issues']))

    def test_lua_native_isolation_exact_object_gates_and_real_disabled_lifecycle_receipt(self):
        try:
            from lupa import LuaRuntime
        except ImportError:
            self.skipTest('Lupa is required for native isolation ownership checks')
        lua=LuaRuntime()
        lua.execute("""
            function copy(value)if type(value)~='table'then return value end local result={}
             for key,entry in pairs(value)do result[key]=copy(entry)end return result end
            selection={mode='native',kind='mp'};observer={records={},clock=function()return 1000 end}
            package.preload['QueueFitnessObservation']=function()return observer end
            package.preload['QueueTestSelection']=function()return selection end
            package.preload['TimedActions/ISQueueActionsAction']=function()return {}end
            -- These observer-only harnesses register no transfer-aggregation listener.
            package.preload['PZSurvivorToolkit/ActionQueueTransfers']=function()
             return {dispatch=function()return false end}
            end
            package.preload['PZSurvivorToolkit/ActionQueueOperations']=function()
             operationsDependencyLoads=(operationsDependencyLoads or 0)+1
             local operations={expandCommand=function()error('observer must not expand commands')end,
              runWith=function()error('observer must not execute commands')end,
              adoptCommandLifecycle=function(phase,previous,replacement)
               assert(phase=='start'and type(previous)=='function'and ISQueueActionsAction.start==replacement)
               return true
              end}
             PZSurvivorToolkit.ActionQueueOperations=operations;return operations
            end
            ISQueueActionsAction={start=function()end};ISInventoryTransferAction={}
            isClient=function()return true end;isServer=function()return false end;getTimestampMs=function()return 1000 end
            PZSurvivorToolkit={Settings={actionQueue=function()return false end}}
            q={queue={}};ISTimedActionQueue={queues={},getTimedActionQueue=function()return q end}
            nativeCount=0;clearCalls=0;root={};ghost={}
            fit={current=ghost,getCurrentExe=function(self)return self.current end,
             setCurrentExercise=function(self,value)clearCalls=clearCalls+1;self.current=value end}
            player={getFitness=function()return fit end,getInventory=function()return root end,
             hasTimedActions=function()return nativeCount>0 end,getCharacterActions=function()return {isEmpty=function()return nativeCount==0 end}end}
            clinical={fitnessXP=0,strengthXP=0,endurance=1,regularity={bicepscurl=0},stiffness={arms=0}}
            observer.clinical=function()return copy(clinical)end
            original={items={{id=10,kind='Base.BookCarpentry1',container=12},{id=11,kind='Base.BookFirstAid1',container='root'},
             {id=12,kind='Base.Bag_Schoolbag',container='root'},{id=13,kind='Base.Torch',container='root'},
             {id=14,kind='Base.Screwdriver',container='root'},{id=15,kind='Base.DumbBell',container=12}},primary=13,secondary=14,worn={{id=12,location='Back'}}}
            initialStorage={id=12,kind='Base.Bag_Schoolbag',favorite=true,endpoint='root',occurrences=1,
             contents={copy(original.items[1]),copy(original.items[6])},world=false}
            function reset()
             selection.mode='native';selection.kind='mp';nativeCount=0;clearCalls=0;fit.current=ghost
             q.queue={};q.current=nil;observer.records={};observer.active=nil;clinical.fitnessXP=0;clinical.strengthXP=0
             inventory={items={copy(original.items[2]),copy(original.items[4]),copy(original.items[5]),copy(original.items[6])},primary=false,secondary=14,worn={}}
             inventory.items[4].container='root'
             storage=copy(initialStorage);storage.endpoint='world';storage.world={x=1,y=2,z=0,linked=true};storage.contents={copy(original.items[1])}
             state={case='placement-cancel-restore',player=player,requestedCurrent=ghost,strandedCurrent=ghost,failedCaseRecorded=true,
              ids={items={front=10,tail=11,bag=12,hammer=13,screwdriver=14,dumbbell=15},inventory=copy(original),storage=copy(initialStorage)}}
             state.lastReceipt={currentExerciseCleared=true,serverStopSettled=true,records={},violations={}}
             state.failedRow={id=state.case,status='failed',receipt=state.lastReceipt,command={queueDrained=true,clientCurrentExerciseCleared=false,activeObserved=false,startedOrder={}}}
             state.failedRowEncoding=JSON.encode(state.failedRow)
             authority={case=state.case,phase='before',items=state.ids.items,serverIdle=true,currentExerciseCleared=true,records=0,
              observerActive=false,nativeActions=0,failedCaseRecorded=true,inventory=copy(inventory),storage=copy(storage),clinical=copy(clinical)}
            end
        """)
        lua.globals().JSON=lua.execute((ROOT/'tests/native_queue/health/shared/QueueHealthEvents.lua').read_text())
        lua.execute("package.preload['QueueHealthEvents']=function()return JSON end")
        lua.globals().fixture=lua.execute((ROOT/'tests/native_queue/fitness/shared/QueueFitnessFixture.lua').read_text())
        lua.execute("""
            fixture.inventory=function()return copy(inventory)end;fixture.storage=function()return copy(storage)end
            fixture.activation=function()return {['13']=false}end
            local changes={function()selection.mode='toolkit'end,function()selection.kind='sp'end,
             function()state.case='empty'end,function()state.failedCaseRecorded=false end,
             function()state.failedRow.status='passed'end,function()state.failedRow.command.activeObserved=true end,
             function()state.failedRow.command.startedOrder={'bicepscurl'}end,function()state.lastReceipt.records={{}}end,
             function()state.requestedCurrent={}end,function()state.strandedCurrent={}end,
             function()q.queue={{}}end,function()q.current={}end,function()nativeCount=1 end,
             function()observer.active={}end,function()observer.records={{}}end,
             function()authority.records=1 end,function()authority.currentExerciseCleared=false end,
             function()authority.items=copy(authority.items);authority.items.bag=999 end,
             function()authority.case='closed-ui-restore'end,function()storage.favorite=false end,
             function()inventory.items[1].kind='Base.Pencil'end,function()storage.contents={}end}
            for _,change in ipairs(changes)do
             reset();change();local old=fit.current
             assert(not pcall(fixture.beginNativeIsolation,state,authority),'unsafe native isolation accepted')
             assert(clearCalls==0 and fit.current==old,'rejected gate changed live constructor')
            end
            reset();local witness=fixture.beginNativeIsolation(state,authority)
            assert(clearCalls==1 and fit.current==nil and witness.cleared and witness.exactObjectMatched)
            assert(not pcall(fixture.beginNativeIsolation,state,authority)and clearCalls==1,'isolation repeated clear')
            assert(not pcall(fixture.finishNativeIsolation,state,authority),'queue disappearance fabricated cleanup')
            F=fixture;O=observer;T=PZSurvivorToolkit;command={};case=function()return state.case end
        """)
        lua.execute((ROOT/'PZSurvivorToolkit/42/media/lua/client/PZSurvivorToolkit/ActionQueueLifecycle.lua').read_text())
        lua.execute('assert(operationsDependencyLoads==1)')
        source=(ROOT/'tests/native_queue/fitness/client/ZZFitnessQueue.lua').read_text()
        start=source.index('local function sampleDurationStop(action)')
        end=source.index("),'fitness native reader boundary observer unavailable')",start)+len("),'fitness native reader boundary observer unavailable')")
        lua.execute("negativeCase=function(id)return id=='storage-walk-away'or id=='storage-peer-pickup'end")
        lua.execute(source[start:end])
        lua.execute("""
            isItemTransactionDone=function(id)return id==17 end;isItemTransactionRejected=function()return false end
            local action=setmetatable({Type='ISInventoryTransferAction',character=player,transactionId=17,
             srcContainer={getType=function()return 'floor'end},destContainer=root,item={getID=function()return 12 end,
             getFullType=function()return 'Base.Bag_Schoolbag'end}},ISInventoryTransferAction)
            local lifecycle=T.ActionQueueLifecycle;lifecycle.started(action)
            assert(lifecycle.begin(action,'perform'),'queue-disabled recovery did not opt into actual finish observation')
            lifecycle.finish(action,'perform',true)
            assert(state.isolation.callbacks==1 and state.isolation.authority and clearCalls==1)
            -- Emulate separately completed native replication. The observer never moves or equips an item.
            inventory=copy(original);inventory.primary=false;inventory.secondary=14;inventory.worn={};inventory.items[6].container='root'
            storage=copy(initialStorage);storage.contents={copy(original.items[1])}
            local final=copy(authority);final.phase='after';final.inventory=copy(inventory);final.storage=copy(storage)
            local saved=state.failedRowEncoding
            local result=fixture.finishNativeIsolation(state,final)
            assert(result.recoveryCallbacks==1 and result.recoveryTransaction==17 and result.recoveryAuthorityCompleted)
            assert(result.inventory.primary==false and result.activation['13']==false,'native baseline differences were repaired')
            assert(JSON.encode(state.failedRow)==saved and state.failedRow.status=='failed'and clearCalls==1)
            assert(not pcall(fixture.finishNativeIsolation,state,final),'settled isolation was repeated')
        """)

    def test_lua_recovery_refuses_live_or_unrecorded_or_unowned_state(self):
        try:
            from lupa import LuaRuntime
        except ImportError:
            self.skipTest('Lupa is required for recovery ownership checks')
        lua=LuaRuntime()
        lua.execute("""
            observer={records={},active=nil,clinical=function()return {xp=0}end}
            selection={mode='native'}
            package.preload['QueueFitnessObservation']=function()return observer end
            package.preload['QueueTestSelection']=function()return selection end
            isServer=function()return false end
            q={queue={},current=nil};ISTimedActionQueue={getTimedActionQueue=function()return q end}
            nativeCount=0;clearCalls=0
            ghost={};fit={current=ghost,getCurrentExe=function(self)return self.current end,
             setCurrentExercise=function(self,value)clearCalls=clearCalls+1;self.current=value end}
            player={getFitness=function()return fit end,hasTimedActions=function()return nativeCount>0 end,
             getCharacterActions=function()return {isEmpty=function()return nativeCount==0 end}end}
        """)
        fixture=lua.execute((ROOT/'tests/native_queue/fitness/shared/QueueFitnessFixture.lua').read_text())
        lua.globals().fixture=fixture
        lua.execute("""
            fixture.inventory=function()return {same='exact identities'}end
            local function reset()
             state={case='missing-dumbbell',player=player,verified=true,failedCaseRecorded=true,
              lastReceipt={currentExerciseCleared=false,records={}},strandedCurrent=ghost}
             fit.current=ghost;clearCalls=0;nativeCount=0;q.queue={};q.current=nil
             observer.active=nil;observer.records={};selection.mode='native'
            end
            local changes={
             function()state.verified=false end,function()state.failedCaseRecorded=false end,
             function()state.lastReceipt.currentExerciseCleared=true end,function()state.lastReceipt.records={{}}end,
             function()state.case='queued'end,function()selection.mode='toolkit'end,
             function()observer.active={}end,function()observer.records={{}}end,
             function()nativeCount=1 end,function()q.queue={{}}end,function()q.current={}end,
             function()fit.current={}end}
            for _,change in ipairs(changes)do
             reset();change();local before=fit.current
             assert(not pcall(fixture.recoverStranded,state),'unsafe recovery was accepted')
             assert(clearCalls==0 and fit.current==before,'rejected recovery changed native state')
            end
            reset();local witness=fixture.recoverStranded(state)
            assert(clearCalls==1 and fit.current==nil and witness.cleared and witness.exactObjectMatched)
            assert(state.lastReceipt.currentExerciseCleared==false and #state.lastReceipt.records==0)
        """)

    def test_host_startup_waits_for_tick_ready_identity_and_times_out_without_passing(self):
        try:
            from lupa import LuaRuntime
        except ImportError:
            self.skipTest('Lupa is required for startup callback checks')
        source=(ROOT/'tests/native_queue/fitness/client/ZZFitnessQueue.lua').read_text()
        for kind,role,timeout in (('mp','client1',False),('mp','client2',False),('sp','client1',False),('mp','client1',True),('mp','client1','peer')):
            lua=LuaRuntime()
            lua.globals().test_kind, lua.globals().test_role=kind,role
            lua.execute("""
                now=0;network=false;ingame=false;squareReady=false;onlineID=-1;username='temporary-name'
                optionCalls=0;usernameReads=0;rows={};logs={};handlers={};sent={};player=nil
                print=function(line)logs[#logs+1]=line end
                Events={}
                for _,name in ipairs({'OnGameStart','OnTick','OnServerCommand'})do
                 local event=name;Events[name]={Add=function(fn)handlers[event]=fn end}
                end
                PZSurvivorToolkit={ActionQueue={},ActionQueueOperations={},ActionQueueLifecycle={registerObserver=function()return true end},Settings={actionQueue=function()return true end}}
                PZAPI={ModOptions={getOptions=function()return {getOption=function()return {
                 setValue=function()optionCalls=optionCalls+1 end}end}end}}
                local config={kind=test_kind,mode='toolkit',cases={'empty'}}
                package.preload['QueueTestSelection']=function()return config end
                package.preload['QueueFitnessDiagnostics']=function()return {install=function()return nil end}end
                package.preload['QueueHealthEvents']=function()return {
                 emit=function(row)rows[#rows+1]=row end,encode=function()return '{}'end}end
                for _,name in ipairs({'PZSurvivorToolkit/ActionQueuePanel','ISUI/ISFitnessUI',
                 'Definitions/FitnessExercises','TimedActions/ISFitnessAction','QueueFitnessFixture','QueueFitnessObservation','PZSurvivorToolkit/ActionQueueSettlement'})do
                 package.preload[name]=function()return {}end
                end
                getTimestampMs=function()return now end;isClient=function()return network end
                isIngameState=function()return ingame end;getPlayer=function()return player end
                getFileReader=function()return {readLine=function()return test_role end,close=function()end}end
                getCore=function()return {setOptionPauseOnFocusloss=function()end}end
                sendClientCommand=function(module,name,args)sent[#sent+1]={name=name,args=args}end
                local q={queue={}}
                ISTimedActionQueue={getTimedActionQueue=function()return q end}
                function installPlayer()
                 player={getSquare=function()return squareReady and {}or nil end,isDead=function()return false end,
                  getOnlineID=function()return onlineID end,getUsername=function()usernameReads=usernameReads+1;return username end,
                  isTimedActionInstant=function()return false end,setGhostMode=function()end,setAutoDrink=function()end,
                  hasTimedActions=function()return false end,tooDarkToRead=function()return true end}
                end
            """)
            lua.execute(OFFLINE_FIXTURE_EVENTS)
            lua.execute(source)
            lua.execute("""
                handlers.OnGameStart()
                assert(usernameReads==0 and #rows==0 and optionCalls==0,'OnGameStart touched incomplete network player')
                now=10;handlers.OnTick();assert(#rows==0 and optionCalls==0)
                installPlayer();now=20;handlers.OnTick();assert(#rows==0 and optionCalls==0)
                ingame=true;squareReady=true
            """)
            if timeout is True:
                lua.execute("""
                    network=true;onlineID=1;now=90001;handlers.OnTick()
                    assert(#rows==1 and rows[1].event=='error' and optionCalls==0)
                    for _,line in ipairs(logs)do assert(not line:find('COMPLETE'),'unready client falsely completed')end
                """)
            else:
                if kind=='mp':
                    lua.execute("""
                        now=30;handlers.OnTick();assert(optionCalls==0)
                        network=true;now=40;handlers.OnTick();assert(optionCalls==0)
                        onlineID=1;now=50;handlers.OnTick();assert(optionCalls==0)
                        username=test_role=='client1'and 'client2'or 'client1';now=60;handlers.OnTick();assert(optionCalls==0)
                        username=test_role
                    """)
                lua.execute("""
                    now=70;handlers.OnTick();assert(optionCalls==1,'ready actor was not initialized')
                    if test_role=='client1'then assert(#rows==1 and rows[1].event=='setup' and rows[1].actor==test_role)
                    else assert(#rows==0)end
                    now=80;handlers.OnTick();assert(optionCalls==1,'setup repeated')
                    for _,row in ipairs(rows)do assert(row.event~='error' and row.event~='complete')end
                    if test_kind=='mp'then
                     assert(#sent==1 and sent[1].name=='Ready' and sent[1].args.actor==test_role and sent[1].args.onlineID==onlineID)
                    end
                """)
                if kind=='mp' and timeout=='peer':
                    lua.execute("""
                        now=90071;handlers.OnTick()
                        assert(rows[#rows].event=='error' and rows[#rows].reason:find('peer readiness deadline'))
                        for _,line in ipairs(logs)do assert(not line:find('COMPLETE'))end
                    """)
                elif kind=='mp':
                    lua.execute("""
                        player.tooDarkToRead=function()return false end
                        for i=1,12 do now=100+i;handlers.OnTick()end
                        assert(#sent==1,'client prepared before server peers-ready acknowledgement')
                        local ids=test_role=='client1'and {client1=onlineID,client2=onlineID+1}or {client1=onlineID+1,client2=onlineID}
                        handlers.OnServerCommand('FitnessQueueTest','PeersReady',ids)
                        for i=1,12 do now=200+i;handlers.OnTick()end
                        if test_role=='client1'then assert(#sent==2 and sent[2].name=='Prepare')
                        else assert(#sent==1)end
                    """)

    def test_optional_native_diagnostics_preserve_callbacks_arguments_results_errors_and_queue_effects(self):
        try:
            from lupa import LuaRuntime
        except ImportError:
            self.skipTest('Lupa is required for read-only native diagnostics checks')
        lua=LuaRuntime()
        lua.globals().JSON=lua.execute((ROOT/'tests/native_queue/health/shared/QueueHealthEvents.lua').read_text())
        lua.execute("""
            package.preload['QueueHealthEvents']=function()return JSON end
            function pack(...)return {n=select('#',...),...}end
            now=0;rows={};handlers={};registered=0;gateCalls=0;resetCalls=0;cancelCalls=0;captureCalls=0;emitError=false;caseID='pickup-cancel-restore'
            getTimestampMs=function()return now end
            Events={OnServerCommand={Add=function(fn)handlers[#handlers+1]=fn end}}
            root={};player={getInventory=function()return root end,getOnlineID=function()return 7 end}
            queue={character=player,queue={},toolkitOperationGeneration=2};ISTimedActionQueue={queues={[player]=queue}}
            sentinel={};argument={};native={};failure={}
            originalGate=function(...)
             gateCalls=gateCalls+1;gateArguments=pack(...);if shouldError then error(failure)end
             return true,nil,sentinel
            end
            originalReset=function(...)
             resetCalls=resetCalls+1;resetArguments=pack(...);if resetError then error(failure)end
             queue.queue={};queue.current=nil;return false,nil,sentinel
            end
            originalCancel=function(...)
             cancelCalls=cancelCalls+1;cancelArguments=pack(...);queue.queue={};queue.current=nil;return nil,sentinel
            end
            ISTimedActionQueue.resetQueue=originalReset;ISTimedActionQueue.cancelQueue=originalCancel
            L={allowNativeCompletion=originalGate,registerObserver=function(id,value)registered=registered+1;observer=value;return true end}
            PZSurvivorToolkit={ActionQueueLifecycle=L,ActionQueueAcknowledgements={
             capture=function()captureCalls=captureCalls+1;error('diagnostics must not grant receipt observation')end,
             state=function()captureCalls=captureCalls+1;error('diagnostics must not recapture receipt')end}}
            context={case=function()return caseID end,player=function()return player end,active=function()return true end,
             emit=function(marker,row)if emitError then error('log failure')end rows[#rows+1]={marker=marker,row=row}end}
            ISBaseTimedAction={stop=function()return 'native stop'end,isValid=function()return true end}
            originalStop,originalValid=ISBaseTimedAction.stop,ISBaseTimedAction.isValid
        """)
        lua.globals().D=lua.execute((ROOT/'tests/native_queue/fitness/client/QueueFitnessDiagnostics.lua').read_text())
        lua.execute("""
            assert(D.install({},context)==nil and D.install({options={fitness_diagnostics=false}},context)==nil)
            assert(registered==0 and #handlers==0 and L.allowNativeCompletion==originalGate
             and ISTimedActionQueue.resetQueue==originalReset and ISTimedActionQueue.cancelQueue==originalCancel)
            diagnostics=D.install({options={fitness_diagnostics=true}},context)
            assert(registered==1 and #handlers==1)
            item={getID=function()return 12 end,getFullType=function()return 'Base.Bag_Schoolbag'end}
            action={Type='ISDropWorldItemAction',character=player,item=item,toolkitNativeTransaction=3,toolkitNativeKind='ISDropWorldItemAction'}
            queue.queue={action};queue.current=action
            observer.started(action)
            assert(rows[#rows].row.action.nativeRef==false,'start must retain the pre-allocation boundary')
            action.action=native
            local gateResult=pack(L.allowNativeCompletion(action,native,argument,nil))
            assert(gateCalls==1 and gateArguments.n==4 and gateArguments[1]==action and gateArguments[2]==native and gateArguments[3]==argument)
            assert(gateResult.n==3 and gateResult[1]==true and gateResult[2]==nil and gateResult[3]==sentinel)
            local decision=rows[#rows].row
            assert(decision.boundary=='Lifecycle.allowNativeCompletion'and decision.detail.returned
             and decision.detail.nativeArgumentMatches and decision.detail.queueOwnsAction and not decision.detail.nativeDoneRead)
            assert(not decision.detail.genericAck.sealed and decision.detail.genericAck.candidate==false and captureCalls==0)
            handlers[1]('PZSurvivorToolkitActions','State',{player=99,transaction=3,state='completed'});local before=#rows
            handlers[1]('PZSurvivorToolkitActions','State',{protocol=1,player=7,transaction=3,kind='ISDropWorldItemAction',token='real-wire-token',state='started'})
            handlers[1]('PZSurvivorToolkitActions','State',{protocol=1,player=7,transaction=3,kind='ISDropWorldItemAction',token='real-wire-token',state='completed'})
            assert(#rows==before+2 and rows[#rows].row.boundary=='WIRE_STATE'and not rows[#rows].row.detail.sealed)
            L.allowNativeCompletion(action,native)
            assert(rows[#rows].row.detail.genericAck.candidate.state=='completed'and captureCalls==0)
            local count=#rows;L.allowNativeCompletion(action,native);assert(#rows==count,'same action/state trace repeated')
            isItemTransactionDone=function(id)return id==11 end;isItemTransactionRejected=function()return false end
            action.transactionId=11;diagnostics.poll();local poll=rows[#rows].row
            assert(poll.action.transaction==11 and poll.action.transactionDone and not poll.action.transactionRejected)
            assert(observer.begin(action,'perform')and queue.current==action and #queue.queue==1)
            observer.finish(action,'perform',true)
            assert(rows[#rows].row.boundary=='Lifecycle.finish.perform'and rows[#rows].row.detail.succeeded)
            before=#rows;local resetResult=pack(ISTimedActionQueue.resetQueue(queue,argument,nil))
            assert(resetCalls==1 and resetArguments.n==3 and resetArguments[1]==queue and resetArguments[2]==argument)
            assert(resetResult.n==3 and resetResult[1]==false and resetResult[2]==nil and resetResult[3]==sentinel)
            assert(#queue.queue==0 and queue.current==nil and rows[before+1].row.boundary=='ISTimedActionQueue.resetQueue.before'
             and rows[before+1].row.queue.ordered[1].itemId==12,'pre-clear receipt lost original ordered queue')
            queue.current=action;queue.queue={action};emitError=true
            local cancelResult=pack(ISTimedActionQueue.cancelQueue(queue,argument,nil))
            assert(cancelCalls==1 and cancelArguments.n==3 and cancelArguments[2]==argument and cancelResult.n==2
             and cancelResult[1]==nil and cancelResult[2]==sentinel and #queue.queue==0,'diagnostic failure changed native effects')
            shouldError=true;local ok,problem=pcall(L.allowNativeCompletion,action,native,argument)
            assert(not ok and problem==failure,'native error object was replaced or swallowed')
            resetError=true;ok,problem=pcall(ISTimedActionQueue.resetQueue,queue,argument)
            assert(not ok and problem==failure and resetCalls==2)
            assert(ISBaseTimedAction.stop==originalStop and ISBaseTimedAction.isValid==originalValid and captureCalls==0)
            emitError=false;shouldError=false;resetError=false;caseID='placement-cancel-restore'
            queue.current=action;queue.queue={action};diagnostics.poll();assert(rows[#rows].row.case==caseID)
            local beforeLimit=#rows
            for i=1,600 do action.transactionId=i;diagnostics.poll()end
            assert(#rows-beforeLimit<=512 and rows[#rows].marker=='NATIVE_TRACE_LIMIT','trace failed to bound a case')
        """)

    def test_receipt_order_fault_requires_explicit_diagnostic_host_and_bounded_delay(self):
        self.selection.update(kind='mp',clients=2,languages=['EN','RU'],options={
            'mp_host':True,'fitness_diagnostics':True,'fitness_receipt_delay_ms':250})
        fitness.validate(self.selection)
        for delay in (True,0,49,1001,250.5,'250'):
            candidate=copy.deepcopy(self.selection);candidate['options']['fitness_receipt_delay_ms']=delay
            with self.subTest(delay=delay),self.assertRaises(ValueError):fitness.validate(candidate)
        candidate=copy.deepcopy(self.selection);candidate['options']['fitness_diagnostics']=False
        with self.assertRaises(ValueError):fitness.validate(candidate)
        candidate=copy.deepcopy(self.selection);candidate.update(kind='sp',clients=1,languages=['EN'])
        with self.assertRaises(ValueError):fitness.validate(candidate)

    def test_receipt_order_fault_releases_the_same_real_packet_once_without_effects(self):
        try:
            from lupa.lua51 import LuaRuntime
        except ImportError:
            self.skipTest('Lupa is required for receipt ordering checks')
        lua=LuaRuntime()
        lua.execute(OFFLINE_FIXTURE_EVENTS)
        lua.execute("""
            package.preload['QueueHealthEvents']=function()return {encode=function(row)return tostring(row)end}end
            now=0;logs={};dispatched={};ticks={};getTimestampMs=function()return now end
            Events={OnServerCommand={Add=function()end},OnTick={Add=function(fn)ticks[#ticks+1]=fn end}}
            root={};player={getInventory=function()return root end,getOnlineID=function()return 7 end}
            native={};action={Type='ISDropWorldItemAction',character=player,action=native,
              toolkitNativeTransaction=3,toolkitNativeKind='ISDropWorldItemAction'}
            queue={character=player,current=action,queue={action}}
            ISTimedActionQueue={queues={[player]=queue},resetQueue=function()end,cancelQueue=function()end}
            L={allowNativeCompletion=function()return false end,registerObserver=function()return true end}
            PZSurvivorToolkit={ActionQueueLifecycle=L}
            context={case=function()return 'empty-restore'end,player=function()return player end,active=function()return true end,
              emit=function(marker,row)logs[#logs+1]=row end}
            triggerEvent=function(event,module,command,args)
              assert(event=='OnServerCommand'and not L.delayNativeReceipt(module,command,args),'release recaptured its own packet')
              dispatched[#dispatched+1]={module,command,args}
            end
        """)
        lua.globals().D=lua.execute((ROOT/'tests/native_queue/fitness/client/QueueFitnessDiagnostics.lua').read_text())
        lua.execute("""
            D.install({kind='mp',options={fitness_diagnostics=true,fitness_receipt_delay_ms=250}},context)
            local args={protocol=1,player=7,transaction=3,kind='ISDropWorldItemAction',token='real-wire-token',state='completed'}
            for _,change in ipairs({{player=99},{transaction=4},{kind='ISReadABook'},{state='started'}})do
              local other={};for k,v in pairs(args)do other[k]=v end;for k,v in pairs(change)do other[k]=v end
              assert(not L.delayNativeReceipt('PZSurvivorToolkitActions','State',other),'unrelated packet was retained')
            end
            assert(not L.delayNativeReceipt('Other','State',args)and not L.delayNativeReceipt('PZSurvivorToolkitActions','Other',args))
            assert(L.delayNativeReceipt('PZSurvivorToolkitActions','State',args))
            assert(not L.delayNativeReceipt('PZSurvivorToolkitActions','State',args),'same receipt retained twice')
            now=249;ticks[1]();assert(#dispatched==0)
            now=250;ticks[1]();assert(#dispatched==1 and dispatched[1][3]==args,'real packet identity was replaced')
            now=1000;ticks[1]();assert(#dispatched==1 and not L.delayNativeReceipt('PZSurvivorToolkitActions','State',args))
            assert(args.protocol==1 and args.player==7 and args.transaction==3 and args.kind=='ISDropWorldItemAction'
              and args.token=='real-wire-token'and args.state=='completed','delayed packet contents changed')
            assert(queue.current==action and queue.queue[1]==action and action.action==native,'fault changed native work')
        """)

    def test_prepared_refresh_uses_exact_live_replicas_without_reinitializing_or_forcing_state(self):
        try:
            from lupa import LuaRuntime
        except ImportError:
            self.skipTest('Lupa is required for initial fixture readiness checks')
        lua=LuaRuntime()
        lua.execute("""
            package.preload['QueueFitnessObservation']=function()return {}end
            now=0;bookWrites=0;clinicalWrites=0;opened=0;logs={};preparedInitialized=false
            CharacterStat={ENDURANCE='endurance',FATIGUE='fatigue'}
            local types={front='Base.BookCarpentry1',tail='Base.BookFirstAid1',bag='Base.Bag_Schoolbag',
             hammer='Base.Torch',screwdriver='Base.Screwdriver',dumbbell='Base.DumbBell'}
            ids={case='pickup-cancel-restore',litTorch=true,items={front=10,tail=11,bag=12,hammer=13,screwdriver=14,dumbbell=15}}
            function replicas()
             local items={}
             for name,id in pairs(ids.items)do
              local value={id=id,kind=types[name],activated=name=='hammer',favorite=name=='bag'}
              function value:getID()return self.id end;function value:getFullType()return self.kind end
              function value:getContainer()return root end
              function value:isActivated()return self.activated end;function value:isFavorite()return self.favorite end
              function value:getCurrentUses()return 100 end;function value:getMaxUses()return 100 end
              function value:canBeEquipped()return 'Back'end;function value:getNumberOfPages()return 200 end
              function value:setAlreadyReadPages()bookWrites=bookWrites+1 end
              items[id]=value
             end
             return items
            end
            live=replicas();root={getItemById=function(_,id)return live[id]end}
            local stats={set=function()clinicalWrites=clinicalWrites+1 end}
            player={getInventory=function()return root end,getPrimaryHandItem=function()return primary end,
             getSecondaryHandItem=function()return secondary end,getWornItem=function()return worn end,
             getStats=function()return stats end,setAlreadyReadPages=function()bookWrites=bookWrites+1 end,
             getFitness=function()return {getCurrentExe=function()return nil end}end,
             getCharacterActions=function()return {size=function()return 0 end}end}
            getPlayer=function()return player end;getTimestampMs=function()return now end;since=0
            q={queue={}};ISTimedActionQueue={queues={[player]=q},getTimedActionQueue=function()error('diagnostic must not allocate a queue')end}
            case=function()return ids.case end;raw=function(marker,row)logs[#logs+1]={marker=marker,row=row}end
        """)
        lua.globals().F=lua.execute((ROOT/'tests/native_queue/fitness/shared/QueueFitnessFixture.lua').read_text())
        source=(ROOT/'tests/native_queue/fitness/client/ZZFitnessQueue.lua').read_text()
        start=source.index("  elseif phase=='prepared'then")+len("  elseif phase=='prepared'then")
        end=source.index("   open();ui.selectedExe",start)
        lua.execute('function preparedTick()'+source[start:end]+'\nopened=opened+1 end')
        lua.execute("""
            -- All IDs arrive before worn/held replication; initialize the books and stats once.
            preparedTick();assert(opened==0 and bookWrites==4 and clinicalWrites==2 and #logs==1)
            local stale=state;live=replicas();primary=live[13];secondary=live[14];worn=live[12]
            assert(not F.prepareReady(stale),'old cached replicas should expose the test defect')
            live[13].activated=false;now=1000;preparedTick()
            assert(opened==0 and bookWrites==4 and clinicalWrites==2 and #logs==1,'not-ready tick repeated initialization')
            now=5000;preparedTick();assert(#logs==2 and logs[2].marker=='PREPARE_WAIT')
            local diagnostic=F.prepareDiagnostic(player,ids,stale,ids.case,5000)
            assert(diagnostic.items.hammer.live.id==13 and diagnostic.items.hammer.cached.id==13
             and not diagnostic.items.hammer.sameReplica and diagnostic.torch.primaryMatchesLive
             and not diagnostic.torch.liveActivated and diagnostic.torch.cachedActivated
             and diagnostic.torch.liveUses==100 and diagnostic.bag.liveFavorite and diagnostic.bag.wornMatchesLive)
            live[13].activated=true;live[12].favorite=false;now=6000;preparedTick();assert(opened==0)
            live[12].favorite=true;local prop=live[15];live[15]=nil;now=7000;preparedTick();assert(opened==0)
            live[15]=prop;prop.id=999;now=8000;preparedTick();assert(opened==0,'wrong live ID accepted')
            prop.id=15;now=9000;preparedTick();assert(opened==1 and state.items.hammer==live[13])
            assert(bookWrites==4 and clinicalWrites==2,'replica refresh reset book pages or clinical state')
            assert(F.prepareReady(state)and live[13].activated and live[12].favorite)
        """)
        fixture_source=(ROOT/'tests/native_queue/fitness/shared/QueueFitnessFixture.lua').read_text()
        start=fixture_source.index(' if isServer()then\n  -- InventoryContainer serialization')
        end=fixture_source.index('\n return state',start)
        lua.execute("""
            isServer=function()return true end;syncCalls=0;seedEvents={}
            sendAddItemToContainer=function()seedEvents[#seedEvents+1]='add'end
            sendClothing=function()seedEvents[#seedEvents+1]='clothing'end
            sendEquip=function(actor)assert(actor==player);seedEvents[#seedEvents+1]='equip'end
            syncItemActivated=function(actor,item)
             assert(actor==player and item==state.items.hammer and item:isActivated(),'activation sync changed exact actor/item')
             assert(seedEvents[#seedEvents]=='equip','native activation sync must follow initial equipment replication')
             seedEvents[#seedEvents+1]='activation';syncCalls=syncCalls+1
            end
        """)
        lua.execute('function seedServer(litTorch)'+fixture_source[start:end]+'\nend')
        lua.execute("""
            seedServer(true);assert(syncCalls==1)
            seedServer(false);assert(syncCalls==1,'non-Torch fixture unexpectedly synced activation')
            assert(bookWrites==4 and clinicalWrites==2 and F.prepareReady(state))
        """)

    def test_menu_readiness_waits_for_cached_moodle_without_changing_stats_or_enabling_button(self):
        try:
            from lupa import LuaRuntime
        except ImportError:
            self.skipTest('Lupa is required for native menu readiness checks')
        lua=LuaRuntime()
        lua.execute("""
            package.preload['QueueFitnessObservation']=function()return {}end
            CharacterStat={ENDURANCE='endurance'}
            MoodleType={ENDURANCE='endurance',HEAVY_LOAD='heavy',PAIN='pain'}
            endurance=1;cachedEndurance=4;cachedHeavy=0;cachedPain=0;updates=0;mutations=0
            local moodles={getMoodleLevel=function(self,kind)
             if kind=='endurance'then return cachedEndurance elseif kind=='heavy'then return cachedHeavy else return cachedPain end end}
            local stats={get=function()return endurance end,set=function()mutations=mutations+1 end}
            player={getMoodles=function()return moodles end,getStats=function()return stats end,
             getVariableBoolean=function()return false end,isSittingOnFurniture=function()return false end,
             getVehicle=function()return nil end,isClimbing=function()return false end,
             getFitness=function()return {getCurrentExe=function()return nil end}end}
            panel={player=player,selectedExe='bicepscurl',ok={enable=false},updateButtons=function(self)
             updates=updates+1;self.ok.enable=cachedEndurance<=2 and cachedHeavy<=2 and cachedPain<=3
             self.ok.tooltip=not self.ok.enable and 'Too exhausted for fitness' or nil
            end}
        """)
        fixture=lua.execute((ROOT/'tests/native_queue/fitness/shared/QueueFitnessFixture.lua').read_text())
        lua.globals().fixture=fixture
        lua.execute("""
            local gate={since=0}
            assert(fixture.menuReady(panel,nil,gate,0)=='waiting' and not panel.ok.enable)
            local blocked=fixture.menuDiagnostic(panel,'closed-ui-restore',0)
            assert(blocked.endurance==1 and blocked.enduranceMoodle==4 and blocked.tooltip=='Too exhausted for fitness'and blocked.status=='waiting')
            assert(fixture.menuReady(panel,nil,gate,100)=='waiting' and not panel.ok.enable)
            cachedEndurance=0
            assert(fixture.menuReady(panel,nil,gate,200)=='waiting' and panel.ok.enable)
            cachedPain=4
            assert(fixture.menuReady(panel,nil,gate,300)=='waiting' and not panel.ok.enable)
            cachedPain=0
            assert(fixture.menuReady(panel,nil,gate,400)=='waiting')
            assert(fixture.menuReady(panel,nil,gate,500)=='ready')
            assert(endurance==1 and mutations==0 and updates==6,'readiness changed clinical state or bypassed native update')
            cachedEndurance=4;gate={since=0}
            assert(fixture.menuReady(panel,nil,gate,15000)=='expired' and not panel.ok.enable)
            assert(endurance==1 and mutations==0)
        """)

    def test_server_waits_for_delayed_ready_peer_before_creating_books_and_diagnoses_peer_timeout(self):
        try:
            from lupa import LuaRuntime
        except ImportError:
            self.skipTest('Lupa is required for server peer readiness checks')
        lua=LuaRuntime()
        lua.execute("""
            now=0;created=0;prepared=0;peerPages=0;packets={};logs={};diagnostics={};handlers={}
            isServer=function()return true end;getTimestampMs=function()return now end
            print=function(line)logs[#logs+1]=line end
            Events={}
            for _,name in ipairs({'OnServerStarted','OnClientCommand','OnTick'})do
             local event=name;Events[name]={Add=function(fn)handlers[event]=fn end}
            end
            observer={records={},active=nil}
            local config={kind='mp',mode='toolkit',cases={'empty'}}
            package.preload['QueueTestSelection']=function()return config end
            package.preload['QueueFitnessObservation']=function()return observer end
            package.preload['QueueHealthEvents']=function()return {encode=function(row)diagnostics[#diagnostics+1]=row;return '{}'end}end
            package.preload['QueueFitnessFixture']=function()return {
             prepare=function(player,id)prepared=prepared+1;return {player=player,case=id,ids={case=id}}end,
             receipt=function(state)return {case=state.case,records={},currentExerciseCleared=true,serverStopSettled=true,tailRead=true}end}end
            Perks={Mechanics={}}
            local book={getID=function()return 123 end,getNumberOfPages=function()return 200 end,
             getFullType=function()return 'Base.BookMechanic1'end,setAlreadyReadPages=function()end}
            local inventory={AddItem=function()created=created+1;return book end}
            local function player(name,id)return {
             getUsername=function()return name end,getOnlineID=function()return id end,
             getCurrentSquare=function()return {}end,isDead=function()return false end,
             getInventory=function()return inventory end,setPerkLevelDebug=function()end,
             setAlreadyReadPages=function(self,kind,value)peerPages=value end,getAlreadyReadPages=function()return peerPages end,
             hasTimedActions=function()return false end,getCharacterActions=function()return {size=function()return 0 end,isEmpty=function()return true end}end,
             getFitness=function()return {getCurrentExe=function()return nil end}end}end
            actor=player('client1',1);peer=player('client2',2)
            getOnlinePlayers=function()return {size=function()return 2 end,get=function(self,i)return i==0 and actor or peer end}end
            sendServerCommand=function(player,module,name,args)packets[#packets+1]={actor=player:getUsername(),name=name,args=args}end
            sendAddItemToContainer=function()end
        """)
        lua.execute((ROOT/'tests/native_queue/fitness/server/ZZFitnessQueueServer.lua').read_text())
        lua.execute("""
            handlers.OnClientCommand('FitnessQueueTest','Ready',actor,{actor='client1',onlineID=1})
            handlers.OnTick();assert(created==0 and prepared==0 and #packets==0)
            handlers.OnClientCommand('FitnessQueueTest','Prepare',actor,{case='empty'})
            assert(created==0 and prepared==0 and packets[#packets].name=='Failed')
            handlers.OnClientCommand('FitnessQueueTest','Ready',peer,{actor='client1',onlineID=2})
            assert(packets[#packets].name=='Failed' and created==0)
            handlers.OnClientCommand('FitnessQueueTest','Ready',peer,{actor='client2',onlineID=3})
            assert(packets[#packets].name=='Failed' and created==0)
            now=400;handlers.OnClientCommand('FitnessQueueTest','Ready',peer,{actor='client2',onlineID=2})
            handlers.OnTick();assert(created==0 and prepared==0)
            assert(packets[#packets].name=='PeersReady' and packets[#packets-1].name=='PeersReady')
            assert(packets[#packets].args.client1==1 and packets[#packets].args.client2==2)
            handlers.OnClientCommand('FitnessQueueTest','Prepare',actor,{case='empty'})
            assert(created==1 and prepared==1 and packets[#packets].name=='Peer' and packets[#packets].actor=='client2')
            now=500;handlers.OnClientCommand('FitnessQueueTest','Verify',actor,{case='empty',clientQuiescent=true})
            now=600;handlers.OnTick();now=2700;handlers.OnTick()
            assert(packets[#packets].name~='Verified','peer reader was bypassed')
            now=30501;handlers.OnTick()
            assert(packets[#packets].name=='Failed')
            local report=diagnostics[#diagnostics]
            assert(report.waitingFor=='peer-reader' and report.peerRead==false and report.peerConnected==true)
            assert(report.hasTimedActions==false and report.characterActions==0 and report.currentExercise==false)
            assert(report.observerActive==false and report.observerRecords==0)
        """)

    def test_stage_freezes_shared_json_and_bootstrap_for_all_roles(self):
        runtime={'roles':{role:{'cache':str(self.root/role)} for role in ('server','client1','client2')}}
        self.selection.update(kind='mp',clients=2,languages=['EN','RU'],options={'mp_host':True})
        fitness.stage(ROOT,self.root,'/unused/game','/unused/jdk',self.selection,{},runtime)
        for role in runtime['roles']:
            lua=self.root/role/'mods/ActionQueueTest/42/media/lua'
            self.assertEqual((lua/'shared/QueueHealthEvents.lua').read_bytes(),(ROOT/'tests/native_queue/health/shared/QueueHealthEvents.lua').read_bytes())
            self.assertTrue((lua/'client/ZZStartup.lua').is_file())
        self.assertEqual(runtime['fixture']['server_ready'],'[FITNESS_TEST] SERVER_READY')


if __name__=='__main__':unittest.main()
