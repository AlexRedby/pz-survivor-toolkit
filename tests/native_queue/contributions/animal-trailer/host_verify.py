"""Verify native menu-Host owner, observer and exact fixture cleanup receipts."""
import importlib.util
from pathlib import Path
import re


def _require(value, reason):
    if not value:
        raise ValueError(reason)


def verify_logs(logs):
    path = Path(__file__).with_name('verify.py')
    spec = importlib.util.spec_from_file_location('animal_retained_verifier', path)
    retained = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(retained)
    server, owner, observer = [logs[role] for role in ('server', 'client1', 'client2')]
    _require('[QUEUE_TEST] HOST_REQUEST name=queue-smoke' in owner, 'Missing normal menu Host request')
    _require('CLIENT ORDER_ORDINARY index=1' in owner, 'Missing ordinary native delivery case')
    retained.verify(server, owner, 'equipment', controlled_grants=2)
    exact = re.findall(r'SERVER EXACT_HELD index=(\d+) item=(\d+) animal=(\d+) online=(\d+) bothHands=true inventory=true owner=(\d+)', server)
    _require([row[0] for row in exact] == ['1', '2', '3'] and len({row[1] for row in exact}) == 3,
             'Missing exact server item/both-hand inventory state')
    seeded = re.findall(r'SERVER SEEDED kind=\w+ animal=(\d+) online=(\d+)', server)
    _require([(row[2], row[3]) for row in exact] == seeded and len({row[4] for row in exact}) == 1,
             'Exact authoritative hands refer to another player or animal')
    for index, item, animal, online, actor in exact:
        for role, label in [('server', 'SERVER'), ('client1', 'CLIENT')]:
            audits = re.findall(label + r' WHERE index=' + index + r' inventory=(\S*) groundAlive=\S* groundItems=\S* handsEmpty=false scannedSquares=121 primaryID=' + item + ' secondaryID=' + item + r'(?=\s|$)', logs[role])
            _require(len(audits) == 1 and audits[0].split(',').count(item + '/' + animal) == 1,
                     role + ': exact owner inventory/both-hand IDs differ')
    expected = [(index, phase, item, animal, online) for index, item, animal, online, _ in exact for phase in ('held', 'dropped')]
    acknowledgements = re.findall(r'SERVER OBSERVER_ACK index=(\d+) phase=(held|dropped) item=(\d+) animal=(\d+) online=(\d+)', server)
    observations = re.findall(r'OBSERVER STATE index=(\d+) phase=(held|dropped) owner=\d+ item=(\d+) animal=(\d+) online=(\d+) exactHands=true localUnchanged=true', observer)
    observer_owners = re.findall(r'OBSERVER STATE[^\n]* owner=(\d+) ', observer)
    _require(observer_owners == [exact[0][4]] * len(expected), 'Observer resolved another player')
    _require(observations == acknowledgements == expected, 'Observer state/ACK identity or gameplay order differs')
    _require(re.findall(r'RELEASE_AFTER item=(\d+) inventoryHas=true', owner) == [row[1] for row in exact[1:]],
             'Retained grant IDs differ from exact authoritative animal items')
    for _, item, _, _, _ in exact[1:]:
        markers = [r'DEFER item=' + item + r' animal=', r'EQUIP_CLIENT_ECHO wireAnimal=' + item + r' ',
                   r'RELEASE_BEFORE item=' + item + r' ', r'RELEASE_AFTER item=' + item + r' inventoryHas=true']
        positions = []
        for marker in markers:
            matches = list(re.finditer(marker, owner))
            _require(len(matches) == 1, 'Missing/duplicate actual decoded grant or equipment callback')
            positions.append(matches[0].start())
        _require(positions == sorted(set(positions)), 'Retained grant was not released after real Equip handler exit')
    for role, text in logs.items():
        _require('KahluaException' not in text and '[QUEUE_SESSION] QUARANTINE ' not in text, role + ': runtime failure')
        actor = role
        events = [('BEGIN', actor), ('START', actor)] if role != 'server' else [('BEGIN', 'server'), ('PREPARE', 'client1'), ('START', 'server')]
        if role == 'server':
            events += [('FINISH', 'client1'), ('CLEANUP', 'server'), ('JOINT_CLEAN', 'server'), ('COMPLETE', 'server')]
        else:
            events += [(event, actor) for event in ('FINISH', 'LOCAL_CLEAN', 'CLEANUP', 'JOINT_CLEAN', 'COMPLETE')]
        positions = []
        for event, actor in events:
            suffix = ' ok=true' if event in ('FINISH', 'LOCAL_CLEAN', 'CLEANUP', 'JOINT_CLEAN') else ' cases=1' if event == 'COMPLETE' else ''
            pattern = re.escape('[QUEUE_SESSION] ' + event + ' case=equipment-host epoch=1 actor=' + actor + suffix) + r'(?:\s|$)'
            matches = list(re.finditer(pattern, text))
            _require(len(matches) == 1, role + ': missing/duplicate/failed ' + event)
            positions.append(matches[0].start())
        _require(positions == sorted(set(positions)), role + ': reordered session lifecycle')
    for event in ('PREPARE', 'FINISH', 'CLEANUP'):
        _require(len(re.findall(r'\[QUEUE_SESSION\] ' + event + r' case=equipment-host epoch=1 actor=client2(?: ok=true)?(?=\s|$)', server)) == 1,
                 'Server missing joint observer ' + event)
    for role, label in [('server', 'SERVER'), ('client1', 'CLIENT'), ('client2', 'OBSERVER')]:
        marker = label + ' OWNED_RESET animals=3 items=4 trailer=1'
        _require(logs[role].count(marker) == 1, role + ': missing exact fixture cleanup')
    _require(observer.count('OBSERVER RETURN nativeTeleport=true localUnchanged=true') == 1,
             'Observer original position/equipment was not restored')
    return {'native_connection_player': True, 'ordinary_delivery': True, 'retained_delivery': True,
            'observer_exact_state': True, 'joint_cleanup': True}


def verify(root, selection):
    try:
        logs = {role: (Path(root) / (role + '-launch.log')).read_text(errors='replace') for role in ('server', 'client1', 'client2')}
        proof = verify_logs(logs)
        issues = []
    except (OSError, ValueError) as error:
        proof, issues = {}, [str(error)]
    return {'issues': issues, 'outcomes': [{'actor': role, 'case': 'equipment-host',
            'status': 'failed' if issues else 'passed', 'reason': '; '.join(issues)} for role in ('client1', 'client2')],
            'evidence': {'verification': proof, 'limits': ['Fresh local menu Host with a real joining observer; no WAN, existing-save, timer or ghost-decoder claim.']}}
