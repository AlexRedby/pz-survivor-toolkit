import copy
import json
from pathlib import Path
import unittest

from lupa.lua51 import LuaRuntime

from tools.queue_checks.adapters import device_target_loss as adapter
from tools.queue_checks.adapters import device_target_loss_encoded as encoded
from tools.queue_checks.report import MARKER


class EncodedDeviceEvidence(unittest.TestCase):
    def test_generator_receives_only_one_square_argument(self):
        source = Path(__file__).parent / 'native_queue/device-target-loss/encoded/shared/QueueEncodedWorldDevice.lua'
        lua = LuaRuntime(unpack_returned_tuples=True)
        lua.globals().fixture = lua.execute(source.read_text())
        lua.execute("""
            local cell, square = {}, {}
            function getCell() return cell end
            function cell:getGridSquare(x, y, z) if x == 1 and y == 2 and z == 0 then return square end end
            local function constructor(...)
                assert(select('#', ...) == 3 and select(3, ...) == square)
            end
            constructor({}, getCell(), fixture.square({x=1,y=2,z=0}))
            assert(not pcall(fixture.square, {x=2,y=2,z=0}))
        """)

    def setUp(self):
        origin = dict(x=101, y=102, z=0)
        actual = dict(x=101.5, y=102.5, z=0, square=origin, currentSquare=origin)
        local = dict(mode='local', target=origin, teleports=1, centers=1, centered=True,
                     stableMs=500, quietMs=500, elapsedMs=1500,
                     actual=dict(actual, queued=0, timed=False, moving=False, hasPath=False, deferredX=0, deferredY=0))
        replica = dict(mode='replica', target=origin, teleports=0, centers=0, centered=True,
                       stableMs=500, quietMs=0, elapsedMs=700, actual=actual)
        key = 'encoded-world-device:123'
        prepared = dict(placement=replica, spec=dict(origin=origin, key=key, index=1, bookId=4, bookPages=10,
            target=dict(origin, x=100), control=dict(origin, x=102), generator=dict(origin, y=103)))
        self.baseline = dict(key=key, index=1, sameReceiver=True, swapped=False, intact=True, originalVolume=.25,
                             replacementVolume=.125, controlVolume=.5, originalIndex=1, replacementIndex=-1)
        self.race = dict(self.baseline, swapped=True, replacementVolume=.75, originalIndex=-1, replacementIndex=1)
        cleanup = dict(key=key, devicesRemoved=True, bookRemoved=True, bookPages=10)
        self.arm = [dict(key=key, swapped=False), dict(key=key, swapped=True)]
        self.effects = dict(key=key, index=1, replicaVolume=.75, controlVolume=.5, senderVolume=.75,
                            differentReplica=True, nativeCallbacks=True, independentBook=True, bookPages=10)
        self.row = dict(event='case', suite='device-target-loss', id=encoded.CASE, actor='client1',
                        mode='native', kind='mp', status='captured', clientPlacement=local, prepared=prepared,
                        baseline=self.baseline, race=self.race, cleanup=cleanup, queueEnabled=False, clientCleanup=True)

    def logs(self):
        def line(marker, value):
            return encoded.PREFIX + marker + ' ' + json.dumps(value) + '\n'

        client = (MARKER + json.dumps(self.row) + '\n'
                  + line('CLIENT_RECEIVED', self.baseline) + line('CLIENT_RECEIVED', self.race)
                  + line('CLIENT_EFFECT', self.effects) + encoded.PREFIX + 'COMPLETE\n')
        authority = (line('PREPARED', self.row['prepared']) + ''.join(line('ARMED', value) for value in self.arm)
                     + line('RECEIVED', self.baseline) + line('RECEIVED', self.race) + line('CLEANED', self.row['cleanup']))
        return client, authority

    def test_exact_receiver_and_independent_effects_pass(self):
        encoded.check_receipts(*self.logs(), 'native')

    def test_corner_placement_on_either_peer_does_not_prove_a_stable_control(self):
        for proof in (self.row['clientPlacement'], self.row['prepared']['placement']):
            with self.subTest(role=proof['mode']):
                proof['actual']['x'] = proof['target']['x']
                with self.assertRaisesRegex(ValueError, 'placement proof'):
                    encoded.check_receipts(*self.logs(), 'native')
                proof['actual']['x'] += .5

    def test_wrong_boundary_topology_or_off_target_effect_fails(self):
        expected = copy.copy(self.race)
        for field, value in (('sameReceiver', False), ('replacementIndex', 2), ('originalIndex', 1),
                             ('originalVolume', .75), ('replacementVolume', .125), ('controlVolume', .75)):
            with self.subTest(field=field):
                self.race.update(expected)
                self.race[field] = value
                with self.assertRaisesRegex(ValueError, 'Different-object slot reuse'):
                    encoded.check_receipts(*self.logs(), 'native')

    def test_match_slot_case_requires_opt_in_host_capture(self):
        selection = dict(cases=[encoded.CASE], kind='mp', mode='toolkit', mods=adapter.MODS,
                         languages=['EN'], clients=1, options={'mp_host': True})
        adapter.validate(selection)
        for overrides in (dict(kind='sp'), dict(options={}), dict(cases=['tv-remove', encoded.CASE]),
                          dict(options={'mp_host': True, 'device_target_loss_expect': 'safe'})):
            with self.subTest(overrides=overrides), self.assertRaises(ValueError):
                adapter.validate(dict(selection, **overrides))
