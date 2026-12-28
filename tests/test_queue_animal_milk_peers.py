"""Two real Host actor receipts distinguish networked doses from local flags."""
import copy
import json
from pathlib import Path
import tempfile
import unittest

from lupa.lua51 import LuaRuntime

from tests.test_queue_recovery_adapter import placement_proof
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
        return dict(targetId=ids['targetId'],at=at,pose=animal(block),milk=3-host_gain-guest_gain,
                    client1=food(fed) if feed else fluid('client1',seed+host_gain,1 if full else 3),
                    client2=fluid('client2',guest_gain,3))
    gain = 0 if feed else .05 if full else .1
    initial = authority(0,False,0,0)
    late = variant == 'late'
    guest_first = authority(10,True,gain if late else 0,.1)
    host_done = authority(30,held,gain,.2,feed)
    overlap = authority(40,held,gain,.3,feed)
    before_stop = authority(50,held,gain,.4,feed)
    final = authority(60,False,gain,.4,feed)
    authority_row = dict(ids=ids,initial=initial,guestFirst=guest_first,afterHost=host_done,overlap=overlap,
                         beforeStop=before_stop,final=final,stopSent=authority(20,True,gain,.2) if variant in ('stop','late') else False,
                         started={},ended={},observations={},connection=False)
    if late:
        authority_row['connection'] = dict(oldActor=33,newActor=2,actorReplaced=True,disconnectedAt=4,
            hostAtExit=authority(3,True,.05,0),hostAtJoin=authority(7,True,.085,0))
    clients={}
    for role in roles:
        host_role = role=='client1'
        kind = 'ISFeedAnimalFromHand' if feed and host_role else 'ISMilkAnimal'
        def sample(at, active, block, item, idle=False, body_type=kind):
            return dict(actor=ids['actors'][role],targetId=ids['targetId'],pose=animal(block),
                        active=active,idle=idle,at=at,item=item,body=body_type)
        values=dict(variant=variant,queueEnabled=mode=='toolkit',optionRestored=True,
                    before=sample(1,False,False,initial[role],idle=True,body_type=False),
                    queued=sample(5,False,True,initial[role]),
                    started=sample(9,True,True,initial[role]),
                    ended=sample(31 if host_role else 56,False,host_role and not released,final[role],idle=True),
                    overlap=sample(41,not host_role,not host_role or not released,overlap[role],idle=host_role))
        if mode=='toolkit':
            values['denial']='edit_unknown'
        if not host_role or variant in ('stop','late'):
            values['cancel']=sample(29 if host_role else 52,True,True,before_stop[role])
        clients[role]=values
        for client,server in (('started','started'),('ended','ended'),('overlap','observations')):
            authority_row[server][role]=copy.deepcopy(values[client])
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
                events += [('MILK_PEER_EXIT',dict(role=role,actor=33,at=3,nativeExit=True)),
                           ('MILK_PEER_REJOIN',dict(role=role,actor=2,at=8,nativeConnect=True))]
            events.append(('MILK_PEER_CLIENT',value))
            (root/(role+'-launch.log')).write_text(''.join(prefix+name+' '+json.dumps(row)+'\n'
                for name,row in events)+complete+'\n')
        return verifier.verify_milk_peers(root,selection)

    def test_outcome_records_conflicting_flags_without_claiming_release(self):
        for variant in adapter.MILK_PEER_VARIANTS:
            for mode in ('native','toolkit'):
                with self.subTest(variant=variant,mode=mode), tempfile.TemporaryDirectory() as temporary:
                    root=Path(temporary)
                    for released in (False,True):
                        s,a,c=fixture(variant,mode,released,released)
                        adapter.validate(s)
                        result=self.write(root,s,a,c)
                        self.assertEqual(result['issues'],[])
                        self.assertIs(result['evidence']['authorityHeldThroughOverlap'],released)
                        self.assertIs(result['evidence']['ownerLocalReleased'],released)
                        self.assertTrue(result['evidence']['guestLocalHeldDuringOverlap'])

    def test_missing_overlap_replay_or_authority_identity_fails(self):
        mutations=(
            lambda a,c:a['overlap'].update(client2=copy.deepcopy(a['afterHost']['client2']),milk=a['afterHost']['milk']),
            lambda a,c:a['final'].update(milk=2),
            lambda a,c:c['client2']['overlap'].update(active=False),
            lambda a,c:c['client1']['started'].update(actor=2),
            lambda a,c:c['client2'].pop('cancel'),
            lambda a,c:a.update(stopSent=True),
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
