"""Accept real tire pressure and exact borrowed pump settlement before native reading."""
from math import floor, isfinite
from pathlib import Path
from .. import placement, receipts

PREFIX = '[VEHICLE_TIRE_RESTORATION] '


def check_case(seed, authority, evidence, kind, native_stop=None):
    issues = []
    interrupted = seed['case'] in ('inflate-stop-force-off', 'inflate-stop-force-on')
    force = seed['case'] == 'inflate-stop-force-on'
    inflate = seed['case'] != 'deflate-bare'
    before, after, body, tail = seed['baseline'], evidence['after'], evidence['body'], evidence['tailStart']['snapshot']
    target = before['capacity'] if inflate else 0
    start = before['capacity'] - (6 if interrupted else 2) if inflate else 2
    if (evidence['menu'] != dict(callback=evidence['producer'], enabled=True, part=seed['part'], playerNum=0)):
        issues.append('Actual mechanics menu callback was missing or disabled')
    if seed['inflate'] is not inflate or evidence['producer'] != ('onInflateTire' if inflate else 'onDeflateTire'):
        issues.append('Wrong stock tire callback')
    placement.validate(seed['placementProof'], seed['placement'], 'replica' if kind == 'mp' else 'local', centered=True)
    placement.validate(evidence['clientPlacement'], seed['placement'], 'local', centered=True)
    if authority != dict(after, authority=True) or evidence['authority'] != authority:
        issues.append('Client pressure/items differ from independent authority readback')
    # Bare-handed deflation has no cleanup to wait for. The Host client may
    # begin the next action before it receives the server's final zero.
    tail_pressure_ok = tail['pressure'] == target
    if not tail_pressure_ok and kind == 'mp' and not inflate:
        tail_pressure_ok = target < tail['pressure'] <= body['pressure'] < start
    if interrupted:
        tail_pressure_ok = tail['pressure'] == after['pressure']
    if (before['pressure'] != start or (not interrupted and after['pressure'] != target) or not tail_pressure_ok
            or before['capacity'] <= 5 or evidence['tailStart']['nativeBodies'] != 1):
        issues.append('Tire pressure at preparation, handover or authoritative completion differs')
    for snapshot in (before, tail, after):
        if (snapshot['vehicleId'] != seed['vehicleId'] or snapshot['script'] != 'Base.CarNormal'
                or snapshot['part'] != 'TireFrontLeft' or snapshot['engine']
                or snapshot['bagId'] != seed['bagId'] or not snapshot['bagWorn']
                or any(snapshot[k] != before[k] for k in ('capacity', 'partCondition', 'tireId', 'tireType', 'wheelIndex'))):
            issues.append('Exact target tire, worn source bag or condition changed')
        hands = (seed['oldPrimaryId'], seed['oldSecondaryId'])
        if interrupted and snapshot is not before and not force:
            hands = (seed['pumpId'], evidence['cancelBefore']['secondary'])
        if (snapshot['primary'], snapshot['secondary']) != hands:
            issues.append('Original hands were not restored before independent tail')
    if not inflate and (seed['oldPrimaryId'] is not False or seed['oldSecondaryId'] is not False):
        issues.append('Bare-handed deflation started with occupied hands')
    # create() adjusts maxTime for the character after the row is submitted.
    # Check the stock nominal duration on the queued body and observe its running instance separately.
    body_type = 'ISInflateTire' if inflate else 'ISDeflateTire'
    queued = [r for r in evidence['actions'] if r['type'] == body_type]
    if (len(queued) != 1 or queued[0]['duration'] != (600 if interrupted else 200 if inflate else 100)
            or queued[0]['owner'] != body['owner'] or queued[0]['itemId'] != body['itemId']):
        issues.append('Selected native tire body or its nominal duration differs')
    if (not all(evidence[k] is True for k in ('editor', 'noP4', 'bodyProgress', 'tailProgress', 'independentTail'))
            or not isfinite(body['duration']) or body['duration'] <= 1 or body['type'] != body_type
            or body['vehicleId'] != seed['vehicleId'] or body['part'] != seed['part']
            or body['psiStart'] != start or body['psiTarget'] != target):
        issues.append('Actual native tire body, target, progress or independent tail absent')
    if (type(evidence['bodyOwner']) is not int or type(evidence['tailOwner']) is not int
            or evidence['bodyOwner'] == evidence['tailOwner'] or body['owner'] != evidence['bodyOwner']):
        issues.append('Tire body and later independent tail do not have distinct stable owners')
    if (body['itemId'] != (seed['pumpId'] if inflate else False)
            or body['pumpSource'] != ('root' if inflate else 'bag')
            or body['primary'] != (seed['pumpId'] if inflate else False)
            or body['secondary'] not in ((False, seed['oldSecondaryId']) if inflate and kind == 'mp' else (seed['oldSecondaryId'],))):
        issues.append('Native pump preparation or bare-handed deflation differs')
    initial = {r['id']: r for r in before['items']}
    if len(initial) != len(seed['itemIds']) or set(initial) != set(seed['itemIds']):
        issues.append('Seed item IDs missing or duplicated')
    for snapshot in (tail, after):
        current = {r['id']: r for r in snapshot['items']}
        if len(current) != len(initial) or set(current) != set(initial) or len(snapshot['items']) != len(initial):
            issues.append('Exact pump/grip/reader identities changed')
            continue
        for item_id, old in initial.items():
            row = current[item_id]
            initial_source = 'bag' if item_id == seed['pumpId'] else 'root'
            source = 'root' if interrupted else initial_source
            if any(row[k] != old[k] for k in ('type', 'condition')) or old['container'] != initial_source or row['container'] != source:
                issues.append('Exact source item was not returned before independent tail')
        if current[seed['pumpId']]['type'] != 'Base.TirePump':
            issues.append('Stock pump identity differs')
    if initial[seed['bookId']]['totalPages'] - initial[seed['bookId']]['pages'] != 1:
        issues.append('Reader was not seeded to one remaining native page')
    final_book = next(r for r in after['items'] if r['id'] == seed['bookId'])
    if final_book['type'] != 'Base.BookMechanic1' or final_book['pages'] != final_book['totalPages']:
        issues.append('Independent native reader did not complete')
    prep = [r for r in evidence['actions'] if r['type'] in ('ISInventoryTransferAction', 'ISEquipWeaponAction') and r['itemId'] == seed['pumpId']]
    if inflate:
        sequence = [(r['type'], r.get('source'), r.get('destination'), r.get('primary')) for r in prep]
        expected = [
            ('ISInventoryTransferAction', 'bag', 'root', False),
            ('ISEquipWeaponAction', False, False, True),
            ('ISInventoryTransferAction', 'root', 'bag', False),
        ]
        if interrupted:
            expected.pop()
        if sequence != expected:
            issues.append('Exact pump pickup/equip/return differs or stopped work replayed')
    elif prep:
        issues.append('Bare-handed deflation introduced non-native pump preparation')
    if interrupted:
        issues.extend(check_stop(seed, evidence, kind, start, target))
        if native_stop is not None and evidence.get('serverStop') != native_stop:
            issues.append('Client stop observation differs from independent serverStop evidence')
    if not interrupted and kind == 'sp' and not any(r['phase'] == 'complete' and r['succeeded'] is True for r in evidence['boundaries']):
        issues.append('Native SP tire completion absent')
    return issues


def check_stop(seed, evidence, kind, start, target):
    """Stock SP keeps its last update; Host serverStop floors its own progress."""
    issues = []
    before, after = evidence['cancelBefore'], evidence['after']
    if (seed['interrupted'] is not True or evidence['forceReequip'] is not seed['forceReequip']
            or seed['forceReequip'] is not seed['case'].endswith('-on')
            or any(evidence[key] is not True for key in ('canceled', 'nativeDrained', 'nativeStopCleanup', 'nativeStop', 'tailAfterNativeStop'))
            or evidence['bodyCommitted'] is not False
            or evidence['cancelEntrypoint'] != 'ISBaseTimedAction.forceStop'
            or not evidence['cancelStopSource'].endswith('ISInflateTire.lua')
            or type(evidence['cancelNativeRef']) is not str or evidence['cancelNativeRef'] in ('', 'nil')
            or not .55 <= evidence['cancelDelta'] < .85
            or not start < before['pressure'] < target
            or before['pressure'] != evidence['body']['pressure']
            or before['primary'] != seed['pumpId']
            or before['secondary'] not in (False, seed['oldSecondaryId'])
            # Java can drain forceStop without publishing a Lua lifecycle boundary.
            or any(row['phase'] in ('complete', 'perform') or (row['phase'] == 'stop' and row['succeeded'] is not True)
                   for row in evidence['boundaries'])):
        issues.append('Exact native partial inflate stop, actor/pump preparation, force setting or drain absent')
    if kind == 'sp':
        if after['pressure'] != before['pressure']:
            issues.append('SP stopped tire pressure changed after its last native update')
    elif not (start < after['pressure'] < target and after['pressure'] == int(after['pressure'])):
        issues.append('Host stopped tire differs from stock serverStop pressure bounds/rounding')
    stopped = evidence['stopped']
    tail = evidence['tailStart']['snapshot']
    if stopped != tail:
        issues.append('Stopped pressure/items changed before the independent native reader')
    # The book is the only permitted later effect; no pressure or pump loan replays.
    expected = dict(stopped, items=[dict(row, pages=row['totalPages']) if row['id'] == seed['bookId'] else row
                                    for row in stopped['items']])
    if after != expected:
        issues.append('Stopped native work or equipment replayed during independent later work')
    receipts = evidence['cancelReceipts']
    if kind == 'mp':
        begun = evidence['cancelStarted']
        native = evidence['serverStop']
        if (native['case'] != seed['case'] or native['player'] != begun['player']
                or native['vehicleId'] != seed['vehicleId'] or native['part'] != seed['part'] or native['pumpId'] != seed['pumpId']
                or native['psiStart'] != start or native['psiTarget'] != target
                or not isfinite(native['progress']) or not 0 < native['progress'] < 1
                or native['expected'] != floor(start + (target - start) * native['progress'])
                or native['pressure'] != native['expected'] or after['pressure'] != native['pressure']
                or not native['source'].endswith('ISInflateTire.lua')):
            issues.append('Exact authoritative stock serverStop interpolation/result differs')
        if (begun['protocol'] != 1 or begun['state'] != 'started' or begun['kind'] != 'ISInflateTire'
                or type(begun['player']) is not int or begun['player'] < 0
                or type(begun['transaction']) is not int or not -128 <= begun['transaction'] <= 127 or begun['transaction'] == 0
                or type(begun['token']) is not str or len(begun['token']) != 36
                or len(receipts) != 1 or receipts[0]['state'] != 'canceled'
                or any(receipts[0][key] != begun[key] for key in ('protocol', 'player', 'kind', 'transaction', 'token'))):
            issues.append('Stopped Host pump lacks one matching actor/native transaction cancellation receipt')
    elif receipts or 'cancelStarted' in evidence:
        issues.append('SP pump stop contains Host receipts')
    return issues


def verify(root, selection, catalog):
    cases, issues, outcomes, streams = selection['cases'], [], [], {}
    try:
        client = (Path(root) / 'client1-launch.log').read_text(errors='replace')
        authority = (Path(root) / 'server-launch.log').read_text(errors='replace') if selection['kind'] == 'mp' else client
        if receipts.records(client, PREFIX, 'COMPLETE') != [dict(cases=cases)]:
            issues.append('Completion absent or duplicated')
        if '[QUEUE_TEST] FAIL vehicle-tire-restoration' in client + authority:
            issues.append('Native tire fixture failed')
        native_stops = receipts.records(authority, PREFIX, 'NATIVE_STOP')
        expected_stops = [case for case in cases if case.startswith('inflate-stop-')] if selection['kind'] == 'mp' else []
        if [row.get('case') for row in native_stops] != expected_stops:
            issues.append('Native serverStop cases missing, duplicated or out of order')
        streams['NATIVE_STOP'] = native_stops
        for event, log in [('PREPARED', authority), ('AUTHORITY', authority), ('EVIDENCE', client)]:
            entries = receipts.records(log, PREFIX, event)
            if [r.get('case') for r in entries] != cases:
                issues.append(f'{event} cases missing, duplicated or out of order')
            streams[event] = entries
    except (OSError, ValueError, TypeError) as error:
        issues.append(f'Cannot read native tire evidence: {error}')
    for case in cases:
        data, problems = [], []
        for event in ('PREPARED', 'AUTHORITY', 'EVIDENCE'):
            rows = [r for r in streams.get(event, []) if r.get('case') == case]
            if len(rows) != 1:
                problems.append(f'Expected one {event} record')
            else:
                data.append(rows[0])
        if not problems:
            try:
                stops = [row for row in streams.get('NATIVE_STOP', []) if row.get('case') == case]
                native = stops[0] if len(stops) == 1 else False if selection['kind'] == 'mp' and case.startswith('inflate-stop-') else None
                problems = check_case(*data, selection['kind'], native)
            except (KeyError, ValueError, TypeError, StopIteration) as error:
                problems.append(f'Malformed native tire evidence: {error}')
        issues.extend(f'{case}: {problem}' for problem in problems)
        outcomes.append(dict(actor='client1', case=case, status='failed' if problems else 'passed', reason='; '.join(problems)))
    return dict(issues=issues, outcomes=outcomes)
