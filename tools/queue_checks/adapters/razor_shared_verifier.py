"""R09 evidence contract for two real native consumers of one borrowed tool."""
from . import razor_restoration_verifier as base
from .claimed_return_verifier import number, operation_key


def check_case(row, selection, prepared, verified):
    errors = []
    try:
        ids, ev, case = row['ids'], row['evidence'], row['id']
        kind = selection['kind']; canceled = case in base.SHARED_CANCEL_CASES
        unavailable = 'unavailable' in case
        if (ids != prepared or ids['case'] != case or row.get('status') != 'passed'
                or row.get('actor') != 'client1' or row.get('kind') != kind or row.get('mode') != 'toolkit'):
            raise ValueError('shared case/process identity differs')
        base.validate_prepared(ids, selection)
        base.placement.validate(row['clientPlacement'], ids['placement'], 'local', centered=True)
        authority = dict(verified); authority.pop('transfers', None); authority.pop('heavyTransitions', None)
        if (row['server'] != verified or authority != base.expected(ids, True)
                or row['client'] != base.expected(ids, kind == 'sp') or ev['after'] != row['client']
                or ev['before'] != ids['baseline']):
            errors.append('Exact shared authority/client retained tool, appearance, hands or reader outcome differs')
        errors.extend(base.authority_transfer_errors(verified, ids))
        if verified.get('heavyTransitions') != []:
            errors.append('Unexpected shared heavy transition')
        if any(ev.get(key) != value for key, value in dict(producer='ISCharacterScreen.onTrimBeard',
                target='Moustache', installed=True, explicitRequested=False, nativeCallbacksUntouched=True, queueIdle=True).items()):
            errors.append('Shared native producer/callback/idle integrity differs')
        errors.extend(base.editor_errors(ev, selection)); errors.extend(base.hand_seed_errors(ev.get('handSeed'), ids))
        roles = {}
        for action in ev['actions']: roles.setdefault(action['role'], []).append(action)
        required = {'pickup', 'preparationEquip', 'trim', 'second', 'tail', 'command'}
        if not canceled:
            required.add('restore')
            if not unavailable: required.add('returned')
        if 'approach' in roles: required.add('approach')
        if set(roles) != required or any(len(values) != 1 for role, values in roles.items() if role != 'command'):
            raise ValueError('Shared native producer/cleanup topology differs')
        refs = [a['actionRef'] for a in ev['actions']]
        if len(set(refs)) != len(refs): raise ValueError('Shared native action identity duplicated')
        get = lambda role: roles[role][0]
        first, second, tail = (get(role) for role in ('trim', 'second', 'tail'))
        cleanup_start = tail['startedAt'] if canceled else get('restore')['startedAt']
        if canceled: errors.extend(base.canceled_cleanup_errors(roles))
        errors.extend(base.producer_errors(ev, roles, ids))
        for role in ('pickup', 'preparationEquip', 'trim', 'second', 'tail') + (() if canceled else ('restore',)):
            action = get(role)
            item = 'tail' if role == 'tail' else 'previous' if role == 'restore' else 'razor'
            if (action.get('type') != ('ISCutHair' if role == 'second' else base.ACTION_TYPES[role])
                    or action.get('itemId') != ids['items'][item]['id']
                    or any(action.get(key) is not True for key in ('allocated', 'started', 'progress'))
                    or not number(action.get('startedAt')) or not number(action.get('effectiveDuration'))
                    or action['effectiveDuration'] <= 1):
                errors.append('Shared exact native allocation/item/progress differs: '+role)
            errors.extend(base.lifecycle_errors(action, kind, canceled and role == 'trim'))
        errors.extend(base.transfer_errors(get('pickup'), ids, kind))
        shared, boundary = ev['shared'], ev['secondBoundary']
        if (shared.get('producer') != 'ISCharacterScreen.onCutHair' or shared.get('sameItem') is not True
                or shared.get('itemId') != ids['items']['razor']['id']
                or shared.get('firstRef') != first['actionRef'] or shared.get('secondRef') != second['actionRef']
                or shared.get('before') != shared.get('after') or not number(shared.get('at'))
                or not first['startedAt'] <= shared['at'] <= second['startedAt']
                or operation_key(shared.get('firstOperation')) != operation_key(first['operationRef'])
                or operation_key(shared.get('secondOperation')) != operation_key(second['operationRef'])
                or operation_key(first['operationRef']) == operation_key(second['operationRef'])
                or second['actionRef'] not in shared.get('added', [])):
            errors.append('Second native menu did not share exact paid tool in independent operation')
        if (second.get('hairStyle') != ids['targetHair'] or second.get('constructorDuration') != 300
                or boundary.get('actionRef') != second['actionRef'] or boundary.get('nativeRef') != second['nativeRef']
                or not number(boundary.get('delta')) or not 0 < boundary['delta'] < 1
                or boundary['snapshot']['primary'] != ids['items']['razor']['id']
                or boundary['snapshot']['appearance']['beard'] != (ids['initialBeard'] if canceled else ids['targetBeard'])
                or not second['startedAt'] <= boundary['at'] <= cleanup_start <= tail['startedAt']):
            errors.append('Shared tool was not held for admitted second consumer before cleanup')
        if canceled:
            cancel_evidence = {key: value for key, value in ev.items() if key not in ('origin', 'originReplica', 'blocked', 'keep')}
            errors.extend(base.control_errors(cancel_evidence, roles, ids, kind))
            if ev['control']['at'] >= second['startedAt']:
                errors.append('Shared first cancellation followed second admission')
        elif 'control' in ev:
            errors.append('Unrequested cancellation in ordinary completion control')
        origin = ev['origin']; before = origin['before']; after = origin['after']
        if (origin.get('authority') is not True or origin.get('case') != case
                or origin.get('kind') != ('unavailable' if unavailable else 'full')
                or origin.get('bagId') != ids['bag']['id'] or origin.get('itemId') != ids['items']['razor']['id']
                or origin.get('itemType') != 'Base.Scissors' or origin.get('requestedAt') != boundary['at']
                or not boundary['at'] <= origin['at'] <= cleanup_start
                or origin.get('roomBefore') is not True or origin.get('capacityBefore', 0) <= 0
                or before['primary'] != ids['items']['razor']['id']
                or before['appearance']['beard'] != (ids['initialBeard'] if canceled else ids['targetBeard'])):
            errors.append('Shared source intervention missed exact authoritative second consumer')
        if unavailable:
            if after['origin']['container'] != 'unavailable' or after['origin']['worn'] is not False:
                errors.append('Shared origin removal had no authoritative physical effect')
        elif origin.get('capacityAfter') != 0 or origin.get('roomAfter') is not False or before != after:
            errors.append('Shared origin capacity intervention differs')
        debts, blocked = ev['debts'], ev.get('blocked')
        if canceled:
            if debts != [] or blocked is not None or 'keep' in ev:
                errors.append('Canceled first consumer invented a blocked loan for its independent successor')
        else:
            if (len(debts) != 1 or debts != blocked['debts'] or debts[0].get('itemId') != ids['items']['razor']['id']
                    or debts[0].get('itemType') != 'Base.Scissors' or debts[0].get('state') != 'blocked'
                    or not debts[0].get('reason')):
                errors.append('Shared retained tool lacks exact blocked debt')
            if selection.get('options', {}).get('queue_editor_enabled', True):
                if (blocked['ui'].get('visible') is not True or blocked['ui'].get('id') != debts[0]['id']
                        or blocked['ui'].get('itemId') != ids['items']['razor']['id']
                        or blocked['ui'].get('reason') != debts[0]['reason'] or not blocked['ui'].get('tooltip')):
                    errors.append('Shared retained tool lacks exact visible blocked reason')
            elif blocked['ui'] != dict(source='disabled-editor', visible=False, id=False, itemId=False, reason=False, tooltip=False):
                errors.append('Disabled editor control invented visible blocked UI')
        if not unavailable:
            replica = ev.get('originReplica')
            if kind == 'mp':
                if (not isinstance(replica, dict) or replica.get('authorityAt') != origin['at']
                        or replica.get('requestedAt') != boundary['at'] or replica.get('trimRef') != second['actionRef']
                        or replica.get('trimNative') != second['nativeRef'] or replica.get('capacityAfter') != 0
                        or replica.get('roomAfter') is not False or replica.get('unchanged') is not True
                        or replica.get('before') != replica.get('after')):
                    errors.append('Shared Host capacity replica lacks exact authoritative second-consumer confirmation')
            elif replica is not None:
                errors.append('Shared SP invented capacity replica intervention')
            if not canceled: errors.extend(base.denied_return_errors(get('returned'), ev, ids, kind))
        at_tail = base.expected(ids, kind == 'sp'); at_tail.pop('authority')
        at_tail['tail']['pages'] = at_tail['tail']['characterPages'] = ids['items']['tail']['initial']
        if (ev['tailBoundary']['snapshot'] != at_tail or ev['tailBoundary']['debts'] != debts
                or operation_key(tail['operationRef']) in (operation_key(first['operationRef']), operation_key(second['operationRef']))):
            errors.append('Independent reader did not start after exact shared effects and blocked return')
    except (KeyError, TypeError, ValueError, IndexError, AttributeError) as error:
        errors.append('Malformed shared razor evidence: '+str(error))
    return errors
