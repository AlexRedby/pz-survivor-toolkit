"""Verify the premium dashboard menu and exact native CD ownership."""
from pathlib import Path
import math

from .. import receipts

RADIO = '[DASHBOARD_RADIO] '
RADIO_CASE = 'dashboard-radio-media'


def verify(root, selection, catalog):
    root = Path(root)
    issues = []
    try:
        owner = (root / 'client1-launch.log').read_text(errors='replace')
        server = (root / 'server-launch.log').read_text(errors='replace') if selection['kind'] == 'mp' else owner
        seed, = receipts.records(server, RADIO, 'SEED')
        if receipts.records(owner, RADIO, 'SEED') != [seed]:
            raise ValueError('Owner and authority seed differ')
        states = receipts.records(server, RADIO, 'AUTHORITY')
        if (receipts.records(owner, RADIO, 'COMPLETE') != [{'case': RADIO_CASE}]
                or states != receipts.records(owner, RADIO, 'OWNER')):
            raise ValueError('Missing or divergent native authority checkpoints')
        if [row['phase'] for row in states] != ['ready', 'insert', 'eject', 'stop']:
            raise ValueError('Native radio checkpoint order differs')
        ready, inserted, ejected, stopped = [row['state'] for row in states]
        original = {'id': seed['discId'], 'index': seed['index']}
        common = dict(vehicleId=seed['vehicleId'], radioId=seed['radioId'], occupied=True,
                      spareId=seed['spareId'], spareIndex=seed['spareIndex'], spareInBag=True, bagWorn=True)
        if (seed['index'] == seed['spareIndex']
                or ready != dict(common, media=-1, hasMedia=False, originalPresent=True, discs=[original], water=1)
                or inserted != dict(common, media=seed['index'], hasMedia=True, originalPresent=False, discs=[], water=0)):
            raise ValueError('Exact selection, authoritative debit, spare or queued tail differs')
        ejected_disc, = ejected['discs']
        if (ejected_disc['id'] in (seed['discId'], seed['spareId']) or ejected_disc['index'] != seed['index']
                or ejected != dict(common, media=-1, hasMedia=False, originalPresent=False, discs=[ejected_disc], water=0)
                or ejected != stopped):
            raise ValueError('Ejection did not create an exact new disc or interruption changed ownership')
        actions = receipts.records(owner, RADIO, 'ACTION')
        expected = [dict(phase=phase, type='PZSTVehicleRadioMediaAction', radioId=seed['radioId'],
                         index=seed['index'], discId=disc, remove=phase == 'eject')
                    for phase, disc in [('insert', seed['discId']), ('eject', 0), ('stop', ejected_disc['id'])]]
        stop, = receipts.records(owner, RADIO, 'STOP')
        durations = [action.pop('duration') for action in actions]
        if (actions != expected or any(type(value) not in (int, float) or not math.isfinite(value) or value <= 1
                                       for value in durations)
                or not .12 < stop['progress'] < 1):
            raise ValueError('Menu did not queue the intended native action and active stop')
    except (OSError, KeyError, TypeError, ValueError) as error:
        issues.append(str(error))
    return {'issues': issues, 'outcomes': [{'actor': 'client1', 'case': RADIO_CASE,
            'status': 'failed' if issues else 'passed', 'reason': '; '.join(issues)}]}
