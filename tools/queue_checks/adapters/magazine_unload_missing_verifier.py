"""Verify the opt-in lost pending magazine control against physical receipts."""
from pathlib import Path

from .. import report
from ..placement import validate as validate_placement
from .magazine_unload import AMMO, LOADS, _raw, complete
from .magazine_unload_verifier import ammo_rows, integer, preserved_and_outputs, require, snapshot


def one(rows, label):
    require(len(rows) == 1, 'missing or repeated ' + label)
    return rows[0]


def check_state(value, initial, front, tail, *, missing):
    margins = {'front': front, 'tail': tail}
    if missing:
        target = initial['magazines']['target']
        require(value['magazines']['target'] == dict(id=target['id'], present=False, type=False,
            **{'class': False}, loaded=-1, maxAmmo=-1, ammoType=False, factoryCount=-1,
            condition=-1, actorCount=0, rootCount=0, equipped=False, favorite=False), 'B survived or changed identity')
    expected = {name: dict(row, loaded=margins.get(name, row['loaded']))
                for name, row in initial['magazines'].items() if not missing or name != 'target'}
    actual = {name: row for name, row in value['magazines'].items() if not missing or name != 'target'}
    require(actual == expected and value['firearms'] == initial['firearms'] and value['hands'] == initial['hands'],
            'unrelated item or hand changed')
    ids = {row['id'] for group in ('magazines', 'firearms') for row in initial[group].values()}
    original = ammo_rows(initial['ammo'], ids)
    outputs = preserved_and_outputs(ammo_rows(value['ammo'], ids), original)
    paid = initial['magazines']['front']['loaded'] - front + initial['magazines']['tail']['loaded'] - tail
    removed = initial['magazines']['target']['loaded'] if missing else 0
    require(len(outputs) == paid and all(row['type'] == AMMO for row in outputs.values()), 'native round payment differs')
    require(value['totalUnits'] == initial['totalUnits'] - removed
            and value['looseUnits'] == initial['looseUnits'] + paid
            and value['loadedUnits'] == initial['loadedUnits'] - paid - removed
            and value['units'] == dict(initial['units'], **{AMMO: initial['units'][AMMO] - removed}),
            'physical conservation differs')
    return outputs


def command_episode(row, loaded, expected, kind):
    require(row['callbacksUntouched'] is True, 'native callback changed')
    events = row['lifecycle']
    require(type(events) is list, 'lifecycle evidence missing')
    if not expected:
        require(not events, 'unsubmitted body entered native lifecycle')
        return
    admission = one([event for event in events if event['event'] == 'admission'], 'native admission')
    perform = one([event for event in events if event['event']=='finish' and event['phase']=='perform'], 'native perform')
    episode = perform['nativeEpisode']
    require(integer(episode, 1) and perform['nativeClass']=='LuaTimedActionNew' and perform['startAmmo']==loaded
            and perform['loaded']==0 and perform['succeeded'] is True
            and admission['sequence'] < perform['sequence']
            and not any(event['phase']=='stop' or event['nativeEpisode'] not in (False, episode) for event in events),
            'native execution stopped, replayed or failed')
    if kind=='sp':
        completed = one([event for event in events if event['event']=='finish' and event['phase']=='complete'], 'native SP complete')
        require(completed['succeeded'] is True and completed['nativeEpisode']==episode, 'SP complete failed')
    return admission['sequence'], perform['sequence']


def check_case(row, selection, prepared, withdrawn, verified, absence):
    mode, kind = selection['mode'], selection['kind']
    enabled = mode == 'toolkit'
    require(row['id']=='bulk' and row['status']=='passed' and row['actor']=='client1'
            and row['kind']==kind and row['mode']==mode and row['queueIdle'] is True and row['settleMilliseconds']>=1000,
            'lost magazine case did not settle')
    ids, initial = row['ids'], row['input']
    require(ids == prepared and ids['case']=='bulk' and ids['mode']==mode and ids['noP4'] is True
            and row['withdrawn']==withdrawn and row['absence']==absence and row['client']==row['server']==verified,
            'authority/client receipts differ')
    validate_placement(row['clientPlacement'],ids['origin'],'local',centered=True)
    validate_placement(ids['placementProof'],ids['origin'],'replica' if kind=='mp' else 'local',centered=True)
    snapshot(initial,ids,'input',enabled,dict(LOADS,between=2))
    names = ('front','target','tail')
    front, target, tail = (ids['magazines'][name]['id'] for name in names)
    require(absence == dict(front=front,target=target,tail=tail,targetPending=True,tailPending=True,targetAbsent=True),
            'B absence did not precede B and C admission')
    paid = withdrawn['paid']
    require(withdrawn['case']=='bulk' and withdrawn['target']==target and withdrawn['loaded']==LOADS['target']
            and integer(paid,1) and paid<LOADS['front'], 'withdrawal did not follow partial native payment')
    partial = check_state(withdrawn['before'],initial,LOADS['front']-paid,LOADS['tail'],missing=False)
    final = check_state(verified,initial,0,0 if enabled else LOADS['tail'],missing=True)
    require(all(final.get(key)==value for key,value in partial.items()), 'first paid rounds were lost or replayed')
    rows = row['commands']
    require([(command['name'],command['item']) for command in rows]==list(zip(names,(front,target,tail))),
            'native producer command order or ownership differs')
    first = command_episode(rows[0],LOADS['front'],True,kind)
    command_episode(rows[1],LOADS['target'],False,kind)
    last = command_episode(rows[2],LOADS['tail'],enabled,kind)
    require(not enabled or first[1] < last[0], 'C entered before A finished')
    return dict(effectsVerified=True,serverAuthorityVerified=True,tailCompleted=enabled)


def verify(root, selection, catalog):
    root = Path(root)
    try:
        text = (root/'client1-launch.log').read_text(errors='replace')
        authority = (root/'server-launch.log').read_text(errors='replace') if selection['kind']=='mp' else text
        events = [row for row in report.events(text) if row.get('suite')=='magazine-unload']
        setup = one([row for row in events if row['event']=='setup'],'setup')
        row = one([row for row in events if row['event']=='case'],'case')
        end = one([row for row in events if row['event']=='complete'],'completion')
        enabled = selection['mode']=='toolkit'
        require(setup['unloadMissingPending'] is True and setup['cases']==['bulk'] and setup['queueEnabled'] is enabled
                and (not enabled or setup['adapterInstalled'] is True) and end['cases']==['bulk']
                and end['performed']==1 and end['failed']==0 and end['skipped']==0, 'incorrect opt-in setup')
        markers = ['PREPARED','WITHDRAWN','VERIFIED']
        positions = [authority.find('[MAGAZINE_UNLOAD] '+marker+' ') for marker in markers]
        require(positions[0]>=0 and positions[0]<positions[1]<positions[2], 'authority did not prepare, remove and verify in order')
        prepared, withdrawn, verified = [one(_raw(authority,marker),marker) for marker in markers]
        absence = one(_raw(text,'PENDING_ABSENCE'),'pending absence')
        require(one(_raw(text,'CLIENT_PLACEMENT'),'placement') == dict(case='bulk',proof=row['clientPlacement']), 'client placement differs')
        result = check_case(row,selection,prepared,withdrawn,verified,absence)
        require(complete(selection,'client1',text), 'completion marker missing')
        for marker in ('VOICE_DISABLED','DISPLAY_READY','PREFLIGHT_COMPLETE','NATIVE_CONNECTED' if selection['kind']=='mp' else 'TRUE_SP'):
            require('[QUEUE_TEST] '+marker in text,'missing client readiness '+marker)
        if selection['kind']=='mp':
            require('[STARTUP_TEST] SERVER_READY' in authority,'missing native Host readiness')
        return dict(issues=[],outcomes=[dict(actor='client1',case='bulk',status='passed',outcome=result)],
                    evidence=dict(unloadMissingPending=True),limits=['Exact unsubmitted root bulk magazine removed after a distinct native payment.'])
    except (OSError,ValueError,TypeError,KeyError,IndexError) as error:
        return dict(issues=[str(error)],outcomes=[],evidence={},limits=[])
