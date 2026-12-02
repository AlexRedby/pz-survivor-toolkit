import unittest
from host_verify import verify_logs
from test_verify import logs


def host_logs():
    server, owner = logs(engine='42.22.2')
    owner = owner.replace('RELEASE_AFTER item=301 inventoryHas=true\nCLIENT ORDER_STATUS releases=1\n', '')
    for item in (302, 303):
        owner = owner.replace(f'RELEASE_AFTER item={item}', f'DEFER item={item} animal=1\nEQUIP_CLIENT_ECHO wireAnimal={item} player=71\nRELEASE_BEFORE item={item} player=71\nRELEASE_AFTER item={item}')
    owner += '[QUEUE_TEST] HOST_REQUEST name=queue-smoke\nCLIENT ORDER_ORDINARY index=1\n'
    observer = ''
    for index in range(1, 4):
        item, animal, online = str(index + 300), str(index + 100), str(index + 200)
        server += f'SERVER EXACT_HELD index={index} item={item} animal={animal} online={online} bothHands=true inventory=true owner=71\n'
        for label in ('SERVER', 'CLIENT'):
            old = f'{label} WHERE index={index} inventory={item}/{animal} groundAlive= groundItems=\n'
            new = old.rstrip('\n') + f' handsEmpty=false scannedSquares=121 primaryID={item} secondaryID={item}\n'
            server, owner = server.replace(old, new), owner.replace(old, new)
        for phase in ('held', 'dropped'):
            values = f'index={index} phase={phase} item={item} animal={animal} online={online}'
            server += 'SERVER OBSERVER_ACK ' + values + '\n'
            observer += f'OBSERVER STATE index={index} phase={phase} owner=71 item={item} animal={animal} online={online} exactHands=true localUnchanged=true\n'
    result = dict(server=server, client1=owner, client2=observer)
    for role, label in [('server', 'SERVER'), ('client1', 'CLIENT'), ('client2', 'OBSERVER')]:
        events = [('BEGIN', role), ('START', role)]
        if role == 'server':
            events = [('BEGIN', 'server'), ('PREPARE', 'client1'), ('PREPARE', 'client2'), ('START', 'server')]
            events += [('FINISH', 'client1'), ('FINISH', 'client2'), ('CLEANUP', 'server'), ('CLEANUP', 'client1'), ('CLEANUP', 'client2')]
        else:
            events += [(event, role) for event in ('FINISH', 'LOCAL_CLEAN', 'CLEANUP')]
        events += [('JOINT_CLEAN', role), ('COMPLETE', role)]
        for event, actor in events:
            suffix = ' ok=true' if event in ('FINISH', 'LOCAL_CLEAN', 'CLEANUP', 'JOINT_CLEAN') else ' cases=1' if event == 'COMPLETE' else ''
            result[role] += f'[QUEUE_SESSION] {event} case=equipment-host epoch=1 actor={actor}{suffix}\n'
        result[role] += label + ' OWNED_RESET animals=3 items=4 trailer=1\n'
    result['client2'] += 'OBSERVER RETURN nativeTeleport=true localUnchanged=true\n'
    return result


class HostVerifierTests(unittest.TestCase):
    def test_exact_native_host_delivery_observer_and_joint_cleanup(self):
        self.assertTrue(verify_logs(host_logs())['joint_cleanup'])

    def test_rejects_wrong_observer_or_local_state_and_missing_cleanup(self):
        mutations = [
            ('client2', 'owner=71', 'owner=72'),
            ('client2', 'item=302', 'item=999'),
            ('client2', 'exactHands=true', 'exactHands=false'),
            ('client2', 'localUnchanged=true', 'localUnchanged=false'),
            ('client1', 'primaryID=302 secondaryID=302', 'primaryID=302 secondaryID=-1'),
            ('server', 'bothHands=true inventory=true', 'bothHands=true inventory=false'),
            ('client2', 'OBSERVER OWNED_RESET', 'MISSING'),
            ('server', 'CLEANUP case=equipment-host epoch=1 actor=client2 ok=true', 'MISSING'),
            ('client1', 'CLIENT ORDER_ORDINARY index=1', 'MISSING'),
        ]
        for role, old, new in mutations:
            values = host_logs();values[role] = values[role].replace(old, new)
            with self.subTest(role=role, value=old), self.assertRaises(ValueError):
                verify_logs(values)

    def test_rejects_duplicate_and_reordered_observation(self):
        values = host_logs()
        row = next(line for line in values['client2'].splitlines() if 'OBSERVER STATE' in line)
        for broken in (values['client2'] + row + '\n', values['client2'].replace('phase=held', 'phase=dropped', 1)):
            with self.assertRaises(ValueError):
                verify_logs(dict(values, client2=broken))
