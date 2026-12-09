"""Verify native radio ownership, settled display and returned shared-source broadcasts."""
from pathlib import Path
import math

from .. import receipts

RADIO = '[DASHBOARD_RADIO] '
RADIO_CASE = 'dashboard-radio-media'
PHASES = ['ready', 'insert', 'stop-eject', 'eject', 'stop-insert', 'manual-insert']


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
        if [row['phase'] for row in states] != PHASES:
            raise ValueError('Native radio checkpoint order differs')
        ready, inserted, stop_eject, ejected, stop_insert, manual_insert = [row['state'] for row in states]
        original = {'id': seed['discId'], 'index': seed['index']}
        common = dict(vehicleId=seed['vehicleId'], radioId=seed['radioId'], occupied=True,
                      spareId=seed['spareId'], spareIndex=seed['spareIndex'], spareInBag=True, bagWorn=True)
        if (seed['index'] == seed['spareIndex']
                or ready != dict(common, media=-1, hasMedia=False, originalPresent=True, discs=[original], water=1)
                or inserted != dict(common, media=seed['index'], hasMedia=True, originalPresent=False, discs=[], water=0)
                or stop_eject != inserted or manual_insert != inserted):
            raise ValueError('Exact selection, authoritative debit, spare, cancellation or queued tail differs')
        ejected_disc, = ejected['discs']
        if (ejected_disc['id'] in (seed['discId'], seed['spareId']) or ejected_disc['index'] != seed['index']
                or ejected != dict(common, media=-1, hasMedia=False, originalPresent=False, discs=[ejected_disc], water=0)
                or ejected != stop_insert):
            raise ValueError('Ejection did not create an exact new disc or interruption changed ownership')
        actions = receipts.records(owner, RADIO, 'ACTION')
        expected = [dict(phase=phase, type='PZSTVehicleRadioMediaAction', radioId=seed['radioId'],
                         index=seed['index'], discId=disc, remove=phase in ('eject', 'stop-eject'))
                    for phase, disc in [('insert', seed['discId']), ('stop-eject', 0), ('eject', 0),
                                        ('stop-insert', ejected_disc['id']), ('manual-insert', ejected_disc['id'])]]
        durations = [action.pop('duration') for action in actions]
        stops = receipts.records(owner, RADIO, 'STOP')
        if (actions != expected or any(type(value) not in (int, float) or not math.isfinite(value) or value <= 1
                                       for value in durations)
                or [row['phase'] for row in stops] != ['stop-eject', 'stop-insert']
                or any(not .12 < row['progress'] < 1 for row in stops)):
            raise ValueError('Menu did not queue the intended native action and active stops')
        displays = receipts.records(owner, RADIO, 'UI')
        if [row['phase'] for row in displays] != PHASES:
            raise ValueError('Missing ordered settled radio displays')
        displays = [row['state'] for row in displays]
        peer_counts = [1, 2, 2, 3, 3, 5] if selection['kind'] == 'mp' else [0] * len(PHASES)
        sources = ['radio', 'cd', 'cd', 'radio', 'radio', 'radio']
        caches = [False, seed['name'], seed['name'], False, False, seed['name']]
        for display, source, cache, count in zip(displays, sources, caches, peer_counts):
            if (display['source'] != source or display['shared'] != source or display['cache'] != cache
                    or display['powered'] is not True or display['peerCount'] != count):
                raise ValueError('Settled local/shared source, cache or returned broadcast differs')
            if source == 'cd':
                if display['right'] != 'CD' or display['middle'] not in ('PAUSED', 'CD PAUSED') or not display['loaded']:
                    raise ValueError('Loaded disc display differs')
            elif not display['right'] or display['right'] == 'CD':
                raise ValueError('Radio display still shows CD')
        if (displays[0]['loaded'] is not False or displays[3]['loaded'] is not False
                or displays[4]['loaded'] is not False or displays[1]['loaded'] != displays[5]['loaded']):
            raise ValueError('Displayed recording identity differs from observed media')
        if displays[1] != displays[2] or displays[3] != displays[4]:
            raise ValueError('Cancelled insertion or ejection changed the settled display')
        keys = ('source', 'shared', 'cache', 'middle', 'right', 'peerCount')
        submits, active = receipts.records(owner, RADIO, 'SUBMIT'), receipts.records(owner, RADIO, 'ACTIVE')
        if [row['phase'] for row in submits] != PHASES[1:] or [row['phase'] for row in active] != PHASES[1:]:
            raise ValueError('Missing submission or progressing radio observations')
        for before, submitted, running in zip(displays, submits, active):
            if (any(submitted['state'][key] != before[key] or running['state'][key] != before[key] for key in keys)
                    or not .12 < running['progress'] < 1):
                raise ValueError('Radio display, cache or broadcast changed before the media action completed')
        manual, = receipts.records(owner, RADIO, 'MANUAL')
        if (manual['phase'] != 'manual-insert' or manual['state']['source'] != 'radio'
                or manual['state']['shared'] != 'radio' or manual['state']['cache'] is not False):
            raise ValueError('Manual source switch did not preserve the pending display state')
        expected_peers = [dict(vehicleId=seed['vehicleId'], source=source)
                          for source in ('radio', 'cd', 'radio', 'cd', 'radio')] if selection['kind'] == 'mp' else []
        if receipts.records(owner, RADIO, 'PEER') != expected_peers:
            raise ValueError('RealisticDash returned source broadcasts differ')
    except (OSError, KeyError, TypeError, ValueError) as error:
        issues.append(str(error))
    return {'issues': issues, 'outcomes': [{'actor': 'client1', 'case': RADIO_CASE,
            'status': 'failed' if issues else 'passed', 'reason': '; '.join(issues)}]}
