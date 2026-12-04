"""One two-client menu-Host bank; exact native fire debit and victim state."""
from pathlib import Path
import re
import shutil
from .. import placement, receipts
from . import fire_extinguisher as E
from .razor_restoration import MODS

CASES = ['shared-fire-contention', 'player-only-burning-victim']
ROLES = ('client1', 'client2')
PREFIX = '[FIRE_PEERS] '
CORE = ('fire', 'resources', 'primary', 'secondary', 'tailRead')


def definitions():
    return {'fire-peers': dict(status='ready', clients=2, default_mods=list(MODS), game_inputs=[
        'media/lua/shared/TimedActions/ISPutOutFire.lua',
        'media/lua/server/FireFighting/ISExtinguishCursor.lua',
        'media/lua/server/FireFighting/FireFighting.lua'],
        cases=[dict(id=case, producer='fixture', capability='effect', kinds=['mp'],
                    modes=['toolkit'], languages=['EN', 'RU']) for case in CASES])}


def validate(selection):
    cases = selection.get('cases')
    if (type(cases) is not list or not cases or cases != [c for c in CASES if c in cases]
            or selection.get('kind') != 'mp' or selection.get('mode') != 'toolkit'
            or type(selection.get('clients')) is not int or selection['clients'] != 2
            or selection.get('languages') != ['EN', 'RU'] or selection.get('mods') != MODS
            or selection.get('options', {}).get('mp_host') is not True
            or selection.get('options', {}).get('world_template')):
        raise ValueError('Fire peers require ordered cases, two EN/RU clients, fresh menu Host and full pack without P4')


def sources(project, selection):
    root = Path(project) / 'tests/native_queue'
    return [Path(__file__).with_name('fire_extinguisher.py'), Path(__file__).with_name('razor_restoration.py'),
            Path(__file__).parents[1] / 'placement.py', Path(__file__).parents[1] / 'receipts.py',
            root / 'fire/shared/QueueFireExtinguisher.lua', root / 'fire/shared/QueueFirePlacement.lua',
            root / 'fire/shared/QueueFireNativeSequence.lua', root / 'support/QueueEnergyPlacement.lua',
            root / 'health/shared/QueueHealthEvents.lua', *sorted((root / 'startup').rglob('*.lua'))]


def stage(project, output, game, jdk, selection, locations, runtime):
    validate(selection)
    root = Path(project) / 'tests/native_queue'
    for role in runtime['roles'].values():
        lua = Path(role['cache']) / 'mods/ActionQueueTest/42/media/lua'
        for path in [root / 'fire/shared/QueueFireExtinguisher.lua', root / 'fire/shared/QueueFirePlacement.lua',
                     root / 'fire/shared/QueueFireNativeSequence.lua', root / 'health/shared/QueueHealthEvents.lua',
                     root / 'startup/client/ZZStartup.lua', root / 'startup/server/ZZStartupServer.lua']:
            target = lua / path.parent.name / path.name
            target.parent.mkdir(parents=True, exist_ok=True)
            shutil.copy2(path, target)
    runtime.setdefault('fixture', {}).update(server_ready='[STARTUP_TEST] SERVER_READY',
        failure_markers=['[QUEUE_TEST] FAIL fire-peers'],
        sandbox={'Zombies': 6, 'MinutesPerPage': 2.0, 'FireSpread': False})


def raw(text, event):
    return receipts.records(text, PREFIX, event)


def complete(selection, role, text):
    return role in ('server', *ROLES) and raw(text, 'COMPLETE') == [dict(cases=selection['cases'], performed=len(selection['cases']))]


def integer(value):
    return type(value) is int


def identity(value, seed, role=None):
    return (type(value) is dict and value.get('case') == seed['case']
            and type(value.get('index')) is int and value['index'] == seed['index']
            and value.get('token') == seed['token'] and (role is None or value.get('role') == role))


def _area(value, seed, burning):
    wanted = []
    for y in range(seed['origin']['y'], seed['origin']['y'] + 2):
        for x in range(seed['origin']['x'], seed['origin']['x'] + 2):
            fire = burning and x == seed['x'] and y == seed['y']
            wanted.append(dict(x=x, y=y, z=seed['z'], burning=fire, objects=int(fire)))
    return E.same(value, wanted)


def snapshot(value, ids, seed, uses, burning, primary, read, victim_fire=None):
    if type(value) is not dict or set(value) != {*CORE, 'area', 'victim'}:
        return False
    if not E._snapshot({k: value[k] for k in CORE}, ids, uses, burning, primary, read):
        return False
    victim = value['victim']
    return (_area(value['area'], seed, burning) and type(victim) is dict
            and set(victim) == {'id', 'present', 'onFire'} and type(victim['id']) is int
            and victim['id'] == seed['victim'] and type(victim['present']) is bool
            and victim['present'] is (seed['case'] == CASES[1]) and type(victim['onFire']) is bool
            and (victim_fire is None or victim['onFire'] is victim_fire))


def _resources(ids):
    rows = ids.get('resources')
    return (type(rows) is list and len(rows) == len(E.ROLES)
            and all(type(row) is dict and set(row) == {'role', 'kind', 'id', 'condition', 'initialUses'}
                    and row['role'] == role and row['kind'] == kind and integer(row['id'])
                    and row['id'] == ids.get(role) and integer(row['condition']) and row['condition'] > 0
                    and integer(row['initialUses']) and row['initialUses'] == (3 if n == 0 else 0)
                    for n, (row, (role, kind)) in enumerate(zip(rows, E.ROLES))))


def check_case(seed, authority, clients, starts):
    errors = []
    require = lambda condition, message: errors.append(message) if not condition else None
    if type(seed) is not dict or seed.get('case') not in CASES or not integer(seed.get('index')) or not isinstance(seed.get('token'), str):
        return ['missing exact authority seed'], 'invalid'
    shared = seed['case'] == CASES[0]
    if (type(seed.get('origin')) is not dict or set(seed['origin']) != {'x', 'y', 'z'}
            or any(not integer(v) for v in seed['origin'].values())
            or any(not integer(seed.get(k)) for k in ('x', 'y', 'z', 'victim'))
            or (seed['x'], seed['y'], seed['z']) != (seed['origin']['x'] + int(shared), seed['origin']['y'] + 1, seed['origin']['z'])
            or seed.get('nativeDuration') != 50 or seed.get('noP4') is not True):
        return ['invalid exact fire square/native profile'], 'invalid'
    actors = seed.get('actors')
    if (type(actors) is not list or len(actors) != 2 or [a.get('role') for a in actors] != list(ROLES)
            or any(not _resources(a) or not integer(a.get('onlineId')) for a in actors)
            or len({a['onlineId'] for a in actors}) != 2 or actors[1]['onlineId'] != seed['victim']):
        return ['missing distinct native actors or exact resource profiles'], 'invalid'
    all_ids = [r['id'] for a in actors for r in a['resources']]
    require(len(set(all_ids)) == len(all_ids), 'shared/duplicate actor resource identities')
    if (not identity(authority, seed) or authority.get('authority') is not True
            or authority.get('replicated') is not True or type(authority.get('snapshots')) is not dict
            or set(authority['snapshots']) != set(ROLES) or not E.same(authority.get('clients'), clients)):
        return errors + ['missing final independent authority/client pairing'], 'invalid'
    debits = []
    player_outcome = 'completed'
    for ids in actors:
        role = ids['role']; row = clients.get(role)
        if not identity(row, seed, role) or row.get('onlineId') != ids['onlineId']:
            errors.append(role + ': missing exact actor result'); continue
        active = shared or role == 'client1'
        before, after = row.get('before'), row.get('after')
        require(snapshot(ids.get('baseline'), ids, seed, 3, shared, ids['oldPrimary'], False, not shared), role + ': initial authority snapshot differs')
        require(E.same(before, ids.get('baseline')), role + ': initial owner snapshot differs')
        require(row.get('queueEmpty') is True and row.get('timed') is False, role + ': native work did not drain')
        require(row.get('noP4') is True and row.get('noWalk') is True, role + ': ownership/position control differs')
        require(type(row.get('elapsed')) in (int, float) and 0 <= row['elapsed'] <= 45000, role + ': native terminal deadline differs')
        if not active:
            require(row.get('menu') is False and row.get('cursor') is False and row.get('bodyStarted') is False
                    and row.get('bodyProgress') is False and row.get('tailProgress') is False
                    and row.get('receipt') is False and row.get('tailSnapshot') is False
                    and row.get('restoreCount') == 0 and row.get('restoreBeforeTail') is False,
                    role + ': victim executed an invented action/receipt/return')
            require(snapshot(after, ids, seed, 3, False, ids['oldPrimary'], False, False), role + ': victim owner still burns or resources changed')
            require(snapshot(authority['snapshots'][role], ids, seed, 3, False, ids['oldPrimary'], False), role + ': victim authority resources differ')
            continue
        require(row.get('menu') is True and row.get('cursor') is True and row.get('nativeDuration') == 50
                and row.get('bodyProgress') is True and row.get('tailProgress') is True, role + ': actual stock cursor/body/reader missing')
        begun = row.get('bodyStarted')
        if type(begun) is dict:
            begun = dict(begun); delta = begun.pop('delta', None)
            require(type(delta) in (int, float) and 0 < delta < 1 and snapshot(begun, ids, seed, 3, shared, ids['tool'], False, not shared),
                    role + ': body did not start on the same live target')
        else:
            errors.append(role + ': missing real body start')
        receipt = row.get('receipt')
        if (type(receipt) is not dict or set(receipt) != {'transaction', 'kind', 'token', 'outcome', 'payment', 'nativeRemoved'}
                or not integer(receipt.get('transaction')) or not -128 <= receipt['transaction'] <= 127 or receipt['transaction'] == 0
                or receipt.get('kind') != 'ISPutOutFire' or not isinstance(receipt.get('token'), str)
                or not re.fullmatch(r'[0-9a-fA-F]{8}(?:-[0-9a-fA-F]{4}){3}-[0-9a-fA-F]{12}', receipt['token'])
                or receipt.get('nativeRemoved') is not True):
            errors.append(role + ': missing exact native completion receipt'); continue
        rows = after.get('resources') if type(after) is dict else None
        if type(rows) is not list or not rows or not integer(rows[0].get('uses')):
            errors.append(role + ': missing exact final tool uses'); continue
        debit = 3 - rows[0]['uses'];debits.append(debit)
        require(debit in (0, 1), role + ': unexpected/multiple native debit')
        paid = debit == 1
        completed = receipt['outcome'] == 'completed'
        require(not completed or paid, role + ': unpaid no-op claimed completed effect')
        require(receipt['outcome'] in ('completed', 'unfinished'), role + ': unknown native effect outcome')
        if completed:
            require(E.same(receipt['payment'], dict(itemId=ids['tool'], fullType='Base.Extinguisher', kind='uses',
                                                   usesPerSquare=1, squares=1, remainingUses=2)), role + ': paid debit not bound to exact receipt')
        else:
            require(receipt['payment'] is False, role + ': unfinished effect received synthetic payment')
            require(not (shared and paid), role + ': paid ground fire lacked an authority receipt')
        restored = paid and completed
        primary = ids['oldPrimary'] if restored else ids['tool']
        require(type(row.get('restoreCount')) is int and row['restoreCount'] == int(restored)
                and row.get('restoreBeforeTail') is restored, role + ': restoration not earned before reader')
        require(snapshot(after, ids, seed, 3-debit, False, primary, True, False if shared else None), role + ': final exact debit/grips/reader differs')
        require(snapshot(row.get('tailSnapshot'), ids, seed, 3-debit, False, primary, False, False if shared else None), role + ': reader began before exact earned restoration/debit')
        require(snapshot(authority['snapshots'][role], ids, seed, 3-debit, False, primary, True, False if shared else None), role + ': authority exact debit/grips/reader differs')
        require(E.same({k: after[k] for k in CORE}, {k: authority['snapshots'][role][k] for k in CORE}), role + ': final physical client/server state differs')
        boundaries = row.get('boundaries')
        require(E.same(boundaries, [dict(phase='perform', succeeded=True)]), role + ': native lifecycle boundaries differ')
        if not shared and (not completed or authority['snapshots'][role]['victim']['onFire']):
            player_outcome = 'player-effect-unfinished'
    wanted = list(ROLES) if shared else ['client1']
    require([s.get('role') for s in starts] == wanted or shared and sorted(s.get('role', '') for s in starts) == sorted(wanted), 'missing/duplicate actual authority body-start witnesses')
    for start in starts:
        role = start.get('role'); ids = next((a for a in actors if a['role'] == role), None)
        require(ids is not None and identity(start, seed, role)
                and snapshot(start.get('snapshot'), ids, seed, 3, shared, ids['tool'], False, not shared),
                'authority did not observe both native bodies on the same live target')
        require(ids is not None and E.same(start.get('clientSnapshot'), clients.get(role, {}).get('bodyStarted')), 'start witness differs between authority and owner')
    require(sorted(debits) == ([0, 1] if shared else [1]), 'native total debit differs: require one paid winner')
    if not shared:
        owner = clients.get('client2', {}).get('after', {}).get('victim', {})
        if owner.get('onFire') is not False:
            player_outcome = 'player-effect-unfinished'
        server_victim = authority['snapshots']['client2'].get('victim', {})
        require(owner.get('onFire') is False and server_victim.get('onFire') is False,
                'player effect did not converge on owner and authority')
        # A paid native action may settle before the victim's owner packet
        # reaches authority. Retain the safe unfinished outcome even after
        # convergence, because the later burn state has no action token.
    return errors, player_outcome


def verify(root, selection, catalog):
    issues, results, errors = [], {}, {case: [] for case in selection['cases']}
    try:
        validate(selection)
        texts = {role: (Path(root) / (role + '-launch.log')).read_text(errors='replace') for role in ('server', *ROLES)}
        for role, text in texts.items():
            if not complete(selection, role, text):
                issues.append(role + ': missing unique grouped completion')
            if '[QUEUE_TEST] FAIL ' in text:
                issues.append(role + ': native fixture failed')
        if texts['server'].count('[STARTUP_TEST] SERVER_READY') != 1:
            issues.append('missing unique native menu Host server')
        for role in ROLES:
            for marker in ('[QUEUE_TEST] PREFLIGHT_COMPLETE mods=' + str(len(selection['mods'])) + ' mode=toolkit', '[QUEUE_TEST] NATIVE_CONNECTED'):
                if texts[role].count(marker) != 1:
                    issues.append(role + ': missing actual native readiness')
        seeds = raw(texts['server'], 'SEED'); finals = raw(texts['server'], 'RESULT')
        for event, rows in [('SEED', seeds), ('RESULT', finals), ('LAYOUT', raw(texts['server'], 'LAYOUT')), ('GO', raw(texts['server'], 'GO'))]:
            if [r.get('case') for r in rows] != selection['cases']:
                issues.append('authority ' + event + ' missing, duplicated or reordered')
        if len({s.get('token') for s in seeds}) != len(seeds):
            issues.append('authority case token reused')
        for role in ROLES:
            if [r.get('case') for r in raw(texts[role], 'CASE')] != selection['cases']:
                issues.append(role + ': missing ordered actor results')
        for index, case in enumerate(selection['cases'], 1):
            def one(role, event):
                rows = [r for r in raw(texts[role], event) if r.get('case') == case]
                return rows[0] if len(rows) == 1 else None
            seed = one('server', 'SEED')
            clients = {role: one(role, 'CASE') for role in ROLES}
            starts = [s for s in raw(texts['server'], 'AUTHORITY_STARTED') if s.get('case') == case]
            errors[case], results[case] = check_case(seed, one('server', 'RESULT'), clients, starts)
            if seed is None:
                continue
            if seed.get('index') != index:
                errors[case].append('seed case order/index differs')
            for role in ROLES:
                local = one(role, 'CLIENT_PLACEMENT')
                remote = [r for r in raw(texts['server'], 'AUTHORITY_PLACEMENT') if r.get('case') == case and r.get('role') == role]
                if not identity(local, seed, role) or len(remote) != 1 or not identity(remote[0], seed, role):
                    errors[case].append(role + ': missing paired owner/authority placement');continue
                target = seed['targets'][role]
                if not E.same(local['target'], target) or not E.same(remote[0]['target'], target) or not E.same(local['proof'], remote[0]['clientProof']):
                    errors[case].append(role + ': authority placement target/proof differs')
                placement.validate(local['proof'], target, 'local', centered=True)
                placement.validate(remote[0]['proof'], target, 'replica', centered=True)
    except (OSError, ValueError, TypeError, KeyError, AttributeError) as error:
        issues.append('fire peers verifier ' + type(error).__name__ + ': ' + str(error))
    global_errors = list(issues)
    issues.extend(case + ': ' + error for case, values in errors.items() for error in values)
    outcomes = [dict(actor=role, case=case, status='failed' if global_errors or errors[case] else 'passed',
                     reason='; '.join(global_errors + errors[case]), outcome=dict(
                         effectsVerified=not (global_errors or errors[case]),
                         serverAuthorityVerified=not (global_errors or errors[case]), nativeEffect=results.get(case, 'invalid')))
                for role in ROLES for case in selection['cases']]
    return dict(issues=issues, outcomes=outcomes, evidence={'limits': [
        'Two real macOS menu-Host clients, selected pack without P4; no WAN, Windows or dedicated-server qualification.',
        'Only native cursor/body effects extinguish targets. Player flags may finish later than the exact paid receipt; unfinished is reported without replay or authority repair.']})
