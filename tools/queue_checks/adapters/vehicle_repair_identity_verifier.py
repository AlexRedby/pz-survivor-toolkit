"""Diagnostic only. A complete capture still requires review of native repair and edit receipts."""
from pathlib import Path

from .. import placement, receipts
from .vehicle_part_restoration import PREFIX, REPAIR_IDENTITY


def check_swap(seed, row, cut, final, editor):
    ids, baseline = seed['items'], seed['baseline']
    if (row['editor'] is not editor or row['case'] != REPAIR_IDENTITY or seed['case'] != REPAIR_IDENTITY
            or len(set(ids.values())) != len(ids) or ids['old'] != baseline['fitted']
            or row['baseline'] != baseline or row['menu']['item'] != ids['old']
            or row['staleItem'] != ids['old'] or row['swap']['fitted'] != ids['replacement']
            or row['after'] != final or row['authority'] != final or final['fitted'] != ids['replacement']
            or final['vehicleId'] != seed['vehicleId'] or final['part'] != 'EngineDoor'):
        raise ValueError('Repair target, installed hood or authority identity differs')
    expected = {key: dict(item) for key, item in baseline['items'].items()}
    expected['old']['source'] = 'root'
    expected['replacement']['source'] = 'vehicle'
    if (final['items'] != expected or row['swap']['items'] != expected
            or final['partCondition'] != expected['replacement']['condition']
            or any(item['id'] != ids[key] or item['copies'] != 1 for key, item in expected.items())):
        raise ValueError('Repair inputs changed or the replacement hood was modified')
    if (cut != {key: row[key] for key in ('case', 'gate', 'stale', 'cancellation', 'retained',
                                          'repairStarts', 'repairBegins', 'repairEffects')}
            or any(row[key] != 0 for key in ('repairStarts', 'repairBegins', 'repairEffects'))
            or row['retained'] != 'gate,cross' or row['progress']['cross'] is not True
            or row['mechanics'] != [True, True] or row['cancellation']['accepted'] is not True
            or any(row[key]['allowed'] is not False or row[key]['unchanged'] is not True
                   for key in ('donor', 'stale'))
            or row['fitted']['allowed'] is not editor
            or editor and row['restore']['allowed'] is not True):
        raise ValueError('Missing pending repair boundary or unexpected execution')


def verify(root, selection, catalog):
    issues, evidence = [], {}
    try:
        def one(text, event):
            values = receipts.records(text, PREFIX, event)
            if len(values) != 1:
                raise ValueError('Missing or duplicated repair event ' + event)
            return values[0]

        client = (Path(root) / 'client1-launch.log').read_text(errors='replace')
        host = selection['kind'] == 'mp'
        authority = (Path(root) / 'server-launch.log').read_text(errors='replace') if host else client
        if ('[QUEUE_TEST] FAIL ' in client + authority or PREFIX + 'FAILED ' in client + authority
                or one(client, 'COMPLETE') != {'cases': [REPAIR_IDENTITY]}):
            raise ValueError('Incomplete vehicle identity capture')
        seed, final = one(authority, 'PREPARED'), one(authority, 'AUTHORITY')
        row, cut = one(client, 'EVIDENCE'), one(client, 'CUT')
        placement.validate(seed['placementProof'], seed['placement'], 'replica' if host else 'local', centered=True)
        placement.validate(row['placement'], seed['placement'], 'local', centered=True)
        check_swap(seed, row, cut, final, selection['mode'] == 'toolkit')
        evidence = dict(prepared=seed, observation=row, cut=cut, authority=final, requires_review=True)
    except (OSError, KeyError, TypeError, ValueError, AttributeError) as error:
        issues.append(str(error))
    return dict(issues=issues, evidence=evidence, outcomes=[dict(
        actor='client1', case=REPAIR_IDENTITY, status='failed' if issues else 'captured', reason=', '.join(issues))])
