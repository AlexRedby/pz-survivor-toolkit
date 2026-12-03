"""Healthy Host speed oracle: native measurements, authority and refusal boundaries."""
import copy
import importlib.util
import json
import math
from pathlib import Path
import tempfile
import unittest
from unittest.mock import patch

from tests import test_queue_cart_adapters as adapter_fixture

ROOT=Path(__file__).resolve().parents[1]
MP=ROOT/'tests/native_queue/contributions/wooden_cart_multiplayer'
spec=importlib.util.spec_from_file_location('host_speed',MP/'analyze-speed-parity.py')
speed=importlib.util.module_from_spec(spec);spec.loader.exec_module(speed)


def capture(root,variant='wooden-wheelbarrow',ratio=1,female=False,cruise_ms=5000):
    duration=5200+cruise_ms
    phases=(('idle',0,1200,0),('acceleration',1200,3200,1),('cruise',3200,3200+cruise_ms,1),('braking',3200+cruise_ms,duration,0))
    root=Path(root);selection=dict(suite='wooden_cart_multiplayer',cases=['speed-parity'],kind='mp',mode='toolkit',clients=2,languages=['EN','RU'],options=dict(mp_host=True,cart_variant=variant))
    (root/'selection.json').write_text(json.dumps(selection));logs={r:[] for r in speed.ROLES}
    def emit(role,event,wall,**row):logs[role].append(dict(row,actor=role,event=event,version=1,wall=wall))
    area=dict(minX=-31,minY=-31,size=63,margin=2,z=7,bankVersion=7,owner=dict(x=16.5,y=16.5,z=7),observer=dict(x=18.5,y=19.5,z=7))
    emit('server','PAD',100000,**area)
    emit('client1','CONNECTED',100500,username='client1',onlineID=4,female=female)
    now=101000
    for scene_index,suffix in enumerate(speed.SCENES):
        scene=('female-' if female else 'male-')+suffix
        base=scene_index*8+1;full='-full-' in scene
        sp=dict(scene=scene,sceneIndex=scene_index+1,request=base,ownerID=4,observerID=7,cartID=50+scene_index,
                female=scene.startswith('female-'),full=full,cartType=speed.SCALAR.TYPES[variant],sandboxSpeedPenaltyMultiplier=100,cartScriptRunSpeedModifier=.7,
                clothes=[10,11,12],cargoID=100+scene_index if full else -1,cargoCount=int(full),cargoWeight=25 if full else 0,area=area)
        for role in speed.ROLES:emit(role,'SCENE',now,**sp)
        emit('server','TARGET',now+500,scene=scene,targetWeight=8,targetMax=12)
        routes=['inventory','release','pickup','release','pickup','release','pickup','release']
        def menu(route,request,wall):
            args=dict(scene=scene,request=request,route=route,cartID=sp['cartID'],ownerID=4,nativeStarted=True,nativeProgress=True,nativeMaxTime=30,nativeTime=18,nativeTerminalProgress=.6,nativeState='completed',receiptToken=f'00000000-0000-0000-0000-{request:012x}',receiptTransaction=7,receiptGeneration=1,elapsed=1000)
            types='ISCartEquipAction' if route=='inventory' else 'ToolkitWoodCartPickup' if route=='pickup' else 'ToolkitWoodCartSetdown'
            emit('client1','MENU_DONE',wall,actionTypes=types,**args);emit('server','MENU_DONE',wall+10,**args)
        menu('inventory',base,now+600);now+=2000
        for trial in range(1,7):
            request=base+trial;mode='bare' if trial%2 else 'cart';gait=(trial-1)//2
            menu(routes[trial],request,now);epoch=now+2000
            native=dict(sp,request=request,trial=trial,gait=gait,targetWeight=8,targetMax=12)
            if mode=='bare':native['ballastID']=200+trial
            pose=dict(x=16.5,y=16.5,z=7,heading=-3*math.pi/4,moving=False)
            for actor in ('client1','client2'):
                arm=dict(scene=scene,request=request,state=dict(pose),positionHold=300)
                emit(actor,'ARMED',epoch-1200,**arm);emit('server','ARMED',epoch-1100,receivedActor=actor,**arm)
            start=dict(scene=scene,request=request,trial=trial,epoch=epoch,duration=duration,spec=native,state=dict(pose))
            for role in speed.ROLES:emit(role,'START',epoch-1000,**start)
            for role in speed.ROLES:
                distance=0
                for elapsed in range(0,duration,50):
                    phase,begin,end,drive=next(p for p in phases if p[1]<=elapsed<p[2])
                    if drive:distance+=.05*(1+gait)*(ratio if mode=='cart' else 1)
                    row=dict(scene=scene,request=request,trial=trial,mode=mode,gait=gait,phase=phase,epoch=epoch,elapsed=elapsed,mono=epoch+elapsed,gameMultiplier=2,trueMultiplier=1,fastForward=False,
                             ownerID=4,ownerUser='client1',localOwner=role=='client1',cartID=sp['cartID'],cartType=sp['cartType'],cartScriptRunSpeedModifier=.7,
                             toolkitCartPose=f"1,{sp['cartID']},3,1,0,0,0,-1,0,0,0,0,0" if mode=='cart' else '',toolkitCartPoseCartID=sp['cartID'] if mode=='cart' else -1,
                             cargoID=sp['cargoID'],cargoCount=sp['cargoCount'],cargoWeight=sp['cargoWeight'],female=sp['female'],wornCount=3,
                             nativeActions=0,primaryID=sp['cartID'] if mode=='cart' else -1,secondaryID=sp['cartID'] if mode=='cart' else -1,
                             worldCount=int(mode=='bare'),x=16.5+distance*math.cos(-3*math.pi/4),y=16.5+distance*math.sin(-3*math.pi/4),z=7,heading=-3*math.pi/4,
                             run=bool(drive and gait==1),sprint=bool(drive and gait==2),inventoryScope='remote-hands-and-world' if role=='client2' else 'owner-inventory')
                    if role!='client2':
                        row.update(cartCount=int(mode=='cart'),inventoryWeight=8,capacityWeight=8,maxWeight=12,ballastID=native.get('ballastID',-1),outfitIDs='10,11,12',
                                   god=False,unlimitedCarry=False,unlimitedEndurance=False,skill=10,endurance=1,injury=0,leftScratch=0,rightScratch=0,leftFracture=0,rightFracture=0,
                                   walkSpeed=.8,runSpeed=.9,slowFactor=0,thermalMovement=1,nativeRunSpeedModifier=1,heavyLoad=0,enduranceMoodle=0,painMoodle=0,
                                   **dict.fromkeys(speed.STATS,0))
                    if role=='client1':row.update(drive=drive,runKey=bool(drive and gait==1),sprintKey=bool(drive and gait==2),motion=mode=='cart',steering=mode=='cart',tracks='Bob_Walk=1@1;',heldModels='Cart|none' if mode=='cart' else 'none|none',nativeWeapon='twohanded' if mode=='cart' else 'barehand')
                    emit(role,'SAMPLE',epoch+elapsed,**row)
                if role!='server':emit(role,'DONE',epoch+duration,scene=scene,request=request,trial=trial,inputReleased=True)
            emit('server','TRIAL_END',epoch+duration+100,scene=scene,request=request,trial=trial,inputReleased=True)
            now=epoch+duration+300
        menu('release',base+7,now)
        emit('server','SCENE_CLEANUP',now+100,scene=scene,request=base+7,worldCount=0)
        now+=1000
    emit('server','CLEANUP',now,request=len(speed.SCENES)*8+1,floors=3969,worldCount=0)
    for role in speed.ROLES:emit(role,'COMPLETE',now+100,request=len(speed.SCENES)*8+1,ownerID=4,inputReleased=True,floors=0,worldCount=0)
    return {role:'\n'.join('[CART_MP_SPEED] '+json.dumps(r) for r in rows) for role,rows in logs.items()}


def mutate(logs,role,event,change):
    logs=copy.deepcopy(logs);rows=[]
    for line in logs[role].splitlines():
        row=json.loads(line.split('[CART_MP_SPEED] ',1)[1])
        if row['event']==event:change(row)
        rows.append('[CART_MP_SPEED] '+json.dumps(row))
    logs[role]='\n'.join(rows);return logs


class HostSpeedTests(unittest.TestCase):
    def setUp(self):
        temp=tempfile.TemporaryDirectory();self.addCleanup(temp.cleanup);self.root=Path(temp.name);self.logs=capture(self.root)

    def verify_streams(self, logs):
        for role, stream in logs.items():
            (self.root / (role + '-launch.log')).write_text(stream + '\n[QUEUE_CHECK] {"event":"complete"}\n')
        selection = json.loads((self.root / 'selection.json').read_text())
        return adapter_fixture.carts.verify(self.root, selection, {})

    def test_all_variants_measure_native_gaits_and_keep_no_video_scope(self):
        for variant in speed.SCALAR.TYPES:
            report=speed.analyze(self.root,capture(self.root,variant));self.assertTrue(report['speedParityVerified'],report['failures'])
            server_cart=report['scenes'][0]['trials']['server'][1]['cartPoseObservation']
            self.assertTrue(server_cart['captured']);self.assertGreater(server_cart['matchingCartSamples'],0)
            self.assertTrue(report['healthyControlsOnly']);self.assertFalse(report['videoCaptured']);self.assertFalse(report['animationEquivalencePass'])
        for female in (False,True):
            report=speed.analyze(self.root,capture(self.root,female=female));self.assertTrue(report['speedParityVerified'])
            self.assertEqual(report['observedCharacterSex'],'female' if female else 'male')
        for name in ('speed-parity-client.lua','speed-parity-server.lua'):
            self.assertNotIn(':setFemale(', (MP/name).read_text())

    def test_original_default_policy_capture_retains_its_sealed_shorter_phase_bank(self):
        report=speed.analyze(self.root,capture(self.root,cruise_ms=3000))
        self.assertTrue(report['speedParityVerified']);self.assertEqual(report['cruiseDurationMillis'],3000)
        self.assertEqual(report['speedPolicy']['comparison'],'modpack-default')
        with self.assertRaisesRegex(ValueError,'phase bank'):speed.analyze(self.root,capture(self.root,cruise_ms=1000))

    def test_fixed_ratio_oracle_detects_actual_native_speed_difference(self):
        report=speed.analyze(self.root,capture(self.root,ratio=1.04));self.assertFalse(report['speedParityVerified']);self.assertEqual(report['tolerance'],.03)

    def test_native_network_fit_handles_stepped_delivery_and_refuses_acceleration(self):
        def samples(acceleration=0,stepped=False):
            rows=[]
            for i in range(61):
                now=i*.05
                delivered=math.floor((now+1e-9)/.2)*.2 if stepped else now
                distance=2*delivered+.5*acceleration*delivered*delivered
                rows.append(dict(mono=now*1000,x=distance*math.cos(-3*math.pi/4),y=distance*math.sin(-3*math.pi/4)))
            return rows
        for stepped in (False,True):
            fit=speed.cruise_fit(samples(stepped=stepped),-3*math.pi/4)
            self.assertTrue(fit['constantSpeedCompatible']);self.assertAlmostEqual(fit['speedTilesPerSecond'],2,delta=.03)
            fit=speed.cruise_fit(samples(acceleration=.7,stepped=stepped),-3*math.pi/4)
            self.assertFalse(fit['constantSpeedCompatible']);self.assertGreater(fit['relativeSpeedChange'],.03)
        changed=mutate(self.logs,'client1','SAMPLE',lambda r:r.update(x=r['x']-.3*((r['elapsed']-3200)/1000)**2,y=r['y']-.3*((r['elapsed']-3200)/1000)**2) if r['phase']=='cruise' else None)
        report=speed.analyze(self.root,changed)
        self.assertFalse(report['speedParityVerified']);self.assertEqual(report['roleVerdicts']['client1']['status'],'inconclusive')
        self.assertFalse(report['ownerSpeedParityEvaluated'])

    def test_missing_native_identity_weight_stats_and_cleanup_cannot_pass(self):
        for role,event,change in [
            ('server','SAMPLE',dict(ownerID=99)),('server','SAMPLE',dict(cartScriptRunSpeedModifier=.8)),('server','SCENE',dict(sandboxSpeedPenaltyMultiplier=0)),('client1','CONNECTED',dict(female=True)),('client2','SAMPLE',dict(female=True)),('client1','SAMPLE',dict(trueMultiplier=2)),('server','SAMPLE',dict(fastForward=True)),('client1','SAMPLE',dict(inventoryWeight=7)),
            ('server','SAMPLE',dict(endurance=.9)),('client2','SAMPLE',dict(inventoryWeight=8)),
            ('client1','MENU_DONE',dict(nativeProgress=False)),('client1','MENU_DONE',dict(nativeMaxTime=0)),('client1','MENU_DONE',dict(nativeState='started')),('client1','MENU_DONE',dict(receiptToken='invented')),
            ('client1','MENU_DONE',dict(actionTypes='FakeEquip')),('server','CLEANUP',dict(floors=0)),
            ('client2','COMPLETE',dict(inputReleased=False)),('client1','SAMPLE',dict(tracks='ToolkitCartWalk=1@1;'))]:
            with self.subTest(role=role,event=event,change=change),self.assertRaises(ValueError):
                speed.analyze(self.root,mutate(self.logs,role,event,lambda row:row.update(change)))

    def test_unreached_gait_refuses_evidence_and_native_scalar_difference_fails_parity(self):
        logs=mutate(self.logs,'client1','SAMPLE',lambda r:r.update(run=False,sprint=False) if r['mode']=='cart' else None)
        with self.assertRaisesRegex(ValueError,'gait not reached'):speed.analyze(self.root,logs)
        logs=mutate(self.logs,'client1','SAMPLE',lambda r:r.update(walkSpeed=.7) if r['mode']=='cart' else None)
        self.assertFalse(speed.analyze(self.root,logs)['speedParityVerified'])
        result = self.verify_streams(logs)
        self.assertTrue(result['issues'])
        owner, observer = result['outcomes']
        self.assertEqual(owner['status'], 'failed')
        self.assertEqual(observer['outcome']['speedParityStatus'], 'passed')

    def test_network_verdicts_preserve_differences_and_incomparability_independently(self):
        logs=mutate(self.logs,'client2','SAMPLE',lambda r:r.update(run=False,sprint=False) if r['mode']=='cart' else None)
        report=speed.analyze(self.root,logs)
        self.assertTrue(report['ownerSpeedParityVerified']);self.assertEqual(report['decisiveActor'],'client1')
        self.assertEqual(report['roleVerdicts']['client2']['status'],'inconclusive')
        self.assertFalse(report['roleVerdicts']['client2']['allPairsComparable'])
        self.assertTrue(all(pair['pass_'] is None for scene in report['scenes'] for pair in scene['pairs'] if pair['actor']=='client2' and pair['gait']!='walk'))
        result = self.verify_streams(logs)
        self.assertFalse(result['issues'])
        owner, observer = [row['outcome'] for row in result['outcomes']]
        self.assertTrue(owner['speedParityVerified'])
        self.assertFalse(observer['speedParityVerified'])
        self.assertEqual(observer['speedParityStatus'], 'inconclusive')
        logs=mutate(self.logs,'server','SAMPLE',lambda r:r.update(walkSpeed=.7) if r['mode']=='cart' else None)
        report=speed.analyze(self.root,logs)
        self.assertTrue(report['ownerSpeedParityVerified']);self.assertEqual(report['roleVerdicts']['server']['status'],'failed')
        self.assertTrue(report['roleVerdicts']['server']['differences'])

    def test_absent_phase_or_stale_request_refuses_incomplete_capture(self):
        for change in (lambda r:r.update(request=0),lambda r:r.update(phase='not-cruise') if r['phase']=='cruise' else None):
            with self.assertRaises(ValueError):speed.analyze(self.root,mutate(self.logs,'server','SAMPLE',change))

    def test_observer_stale_ground_pose_and_native_pickup_heading_cannot_arm_measurement(self):
        for change in (dict(z=0),dict(heading=1.8672125339508057),dict(x=17.1)):
            with self.subTest(change=change),self.assertRaisesRegex(ValueError,'start pose'):
                speed.analyze(self.root,mutate(self.logs,'client2','ARMED',lambda row:row['state'].update(change)))

    def test_auxiliary_diagnostic_completion_time_does_not_reorder_native_samples(self):
        rows=self.logs['server'].splitlines()
        sample=next(i for i,line in enumerate(rows) if json.loads(line.split('[CART_MP_SPEED] ',1)[1])['event']=='SAMPLE')
        wall=json.loads(rows[sample].split('[CART_MP_SPEED] ',1)[1])['wall']
        rows.insert(sample,'[CART_MP_SPEED] '+json.dumps(dict(actor='server',event='DIAGNOSTIC',version=1,wall=wall+5)))
        logs=dict(self.logs,server='\n'.join(rows));self.assertTrue(speed.analyze(self.root,logs)['speedParityVerified'])
        bad=mutate(self.logs,'server','SAMPLE',lambda row:row.update(wall=row['wall']+5) if row['elapsed']==0 else None)
        with self.assertRaises(ValueError):speed.analyze(self.root,bad)

    def test_sealed_launch_stream_survives_native_console_rollover(self):
        selection=json.loads((self.root/'selection.json').read_text())
        for role,text in self.logs.items():
            (self.root/(role+'-launch.log')).write_text(text+'\n[QUEUE_CHECK] {"event":"complete"}\n')
            if role!='server':
                (self.root/role).mkdir();(self.root/role/'console.txt').write_text(text.splitlines()[-1])
        self.assertTrue(speed.analyze(self.root)['speedParityVerified'])
        self.assertFalse(adapter_fixture.carts.verify(self.root,selection,{})['issues'])
        self.assertNotIn("P.standard(role,'check'",(MP/'speed-parity-client.lua').read_text())

    def test_fixture_refusal_and_measured_parity_failure_have_distinct_outcomes(self):
        selection=json.loads((self.root/'selection.json').read_text())
        for role in ('client1','client2'):
            row=dict(actor=role,event='ERROR',reason='native fixture witness unavailable',version=1,wall=100000)
            (self.root/(role+'-launch.log')).write_text('[CART_MP_SPEED] '+json.dumps(row))
        result=adapter_fixture.carts.verify(self.root,selection,{})
        self.assertFalse(result['evidence']['speedParityEvaluated']);self.assertEqual(result['evidence']['failureStage'],'fixture')
        self.assertNotIn('speedParity',result['evidence'])
        logs=mutate(capture(self.root),'client1','SAMPLE',lambda r:r.update(run=False,sprint=False) if r['mode']=='cart' else None)
        result=self.verify_streams(logs)
        self.assertFalse(result['evidence']['speedParityEvaluated']);self.assertEqual(result['evidence']['failureStage'],'evidence-validation')
        self.assertIn('gait not reached',' '.join(result['issues']))
        logs=mutate(capture(self.root),'client1','SAMPLE',lambda r:r.update(x=r['x']-.3*((r['elapsed']-3200)/1000)**2,y=r['y']-.3*((r['elapsed']-3200)/1000)**2) if r['phase']=='cruise' else None)
        result=self.verify_streams(logs)
        self.assertFalse(result['evidence']['speedParityEvaluated']);self.assertEqual(result['evidence']['failureStage'],'measurement')
        self.assertEqual(result['evidence']['speedParity']['roleVerdicts']['client1']['status'],'inconclusive')
        logs=capture(self.root,ratio=1.04)
        result=self.verify_streams(logs)
        self.assertTrue(result['evidence']['speedParityEvaluated']);self.assertEqual(result['evidence']['failureStage'],'parity')
        self.assertFalse(result['evidence']['speedParity']['speedParityVerified'])

    def test_actual_lua_menu_keeps_indefinite_native_approach_and_requires_real_cart_completion(self):
        from lupa.lua51 import LuaRuntime
        lua=LuaRuntime(unpack_returned_tuples=True)
        lua.execute(r"""
receipt={token='00000000-0000-0000-0000-000000000001',transaction=7,generation=1};ackState='started'
package.preload['PZSurvivorToolkit/ActionQueueAcknowledgements']=function()return {
 capture=function(a)assert(a==body);return receipt end,
 observe=function(a,r)assert(a==body and r==receipt);return ackState end}end
""")
        menu=lua.execute((MP/'speed-menu.lua').read_text());lua.globals().menu=menu
        lua.execute(r"""
p={};state={route='pickup',types={},started=false,progress=false,maxTime=0}
walk={character=p,Type='ISWalkToTimedActionF',action={getTime=function()error('Indefinite walk duration is not a cart-action receipt')end}}
body={character=p,Type='ToolkitWoodCartPickup'}
menu.observe(state,p,{queue={walk,body}})
assert(not state.started and not state.progress)
progress=.4;current=12
native={getTime=function()return 30 end,getJobDelta=function()return progress end,getCurrentTime=function()return current end,finished=function()return false end,isForceComplete=function()return false end}
body.action=native;menu.observe(state,p,{queue={body},current=body})
assert(state.started and state.progress and state.maxTime==30)
assert(menu.terminal(state)==nil)
ackState='completed';assert(menu.terminal(state).nativeProgress==.4 and menu.terminal(state).nativeTime==12)
ackState='canceled';assert(not pcall(menu.terminal,state));ackState='completed'
progress=1;current=30;assert(menu.terminal(state).nativeProgress==1)
local saved=body.action;body.action={};assert(not pcall(menu.terminal,state));body.action=saved
body.character={};assert(not pcall(menu.observe,state,p,{queue={body}}))
""")

    def test_actual_lua_pad_prevalidates_all_owned_floors_before_removing_any(self):
        from lupa.lua51 import LuaRuntime
        lua=LuaRuntime(unpack_returned_tuples=True)
        lua.execute(r"""
package.preload.CartMPSpeed=function()return {}end
local function list(a)return {size=function()return #a end,isEmpty=function()return #a==0 end,get=function(self,i)return a[i+1] end}end
local empty=list({})
removed=0;cached=0;grid={}
cartMPSpeedHost=function()return true end
local ground={getX=function()return 0 end,getY=function()return 0 end,getZ=function()return 0 end}
actor={getCurrentSquare=function()return ground end}
cell={getChunkForGridSquare=function()return ground end,setCacheGridSquare=function()end,setCacheChunk=function()cached=cached+1 end}
function cell:getGridSquare(x,y,z)if z==0 then return ground end;return grid[x..','..y]end
function cell:createNewGridSquare(x,y,z)
 local sq={}
 function sq:getFloor()return self.floor end
 function sq:getObjects()return list(self.floor and (self.foreign and {self.floor,{}} or {self.floor}) or {})end
 function sq:getSpecialObjects()return empty end
 function sq:getStaticMovingObjects()return empty end
 function sq:getMovingObjects()return empty end
 function sq:getWorldObjects()return empty end
 function sq:getRoom()return nil end
 function sq:isVehicleIntersecting()return false end
 function sq:addFloor(sprite)self.floor={getSpriteName=function()return sprite end};return self.floor end
 function sq:transmitRemoveItemFromSquare(object)assert(self.floor==object and not self.foreign);self.floor=nil;removed=removed+1;return 0 end
 grid[x..','..y]=sq;return sq
end
getCell=function()return cell end
""")
        pad=lua.execute((MP/'speed-pad.lua').read_text());area=pad.create(lua.globals().actor)
        self.assertEqual(area['size'],63);self.assertEqual(lua.globals().cached,1)
        lua.execute("grid['0,0'].foreign=true")
        with self.assertRaisesRegex(Exception,'Foreign object or actor'):pad.cleanup()
        self.assertEqual(lua.globals().removed,0)
        lua.execute("grid['0,0'].foreign=false")
        self.assertEqual(pad.cleanup(),63*63);self.assertEqual(lua.globals().removed,63*63)

    def test_adapter_stages_isolated_native_input_without_video_geometry_or_old_mp_probes(self):
        f=adapter_fixture.CartAdapterTests();f.setUp();self.addCleanup(f.doCleanups)
        f.selection.update(suite='wooden_cart_multiplayer',cases=['speed-parity'],kind='mp',languages=['EN','RU'],clients=2)
        f.options.update(mp_host=True,cart_variant='shopping-cart')
        for key in ('ffmpeg','ffprobe','mesh_fbx'):f.options.pop(key)
        f.role('server');f.role('client2')
        with patch.object(adapter_fixture.carts,'_speed_check') as native_check:
            compiler=f.stage()
        native_check.assert_called_once()
        self.assertEqual(compiler.call_count,1)
        sources=compiler.call_args.args[3];self.assertIn(MP/'SpeedParity.kt',sources)
        self.assertFalse(any(p.name=='Multiplayer.kt' for p in sources))
        for role in speed.ROLES:
            folder=f.output/role/'mods/ActionQueueTest/42/media/lua'
            self.assertTrue((folder/'shared/CartMPSpeed.lua').is_file());self.assertFalse((folder/'client/ZZCartMP.lua').exists())
            self.assertEqual(f.runtime['roles'][role]['env']['PZ_CART_SPEED_PARITY'],'true')
            if role!='server':self.assertEqual(f.runtime['fixture']['attach'][role],[])
        for key,value in [('cart_injury',True),('mp_host',False),('cart_variant','invalid')]:
            original=dict(f.options);f.options[key]=value
            with self.subTest(key=key),self.assertRaises(ValueError):f.stage()
            f.options.clear();f.options.update(original)


if __name__=='__main__':unittest.main()
