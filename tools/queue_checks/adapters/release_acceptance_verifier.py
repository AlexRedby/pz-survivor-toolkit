"""Focused final acceptance: explicit music intent and exact delayed compost result."""
from . import consumable_restoration_verifier as consumable

MUSIC = ('music-explicit-equip', 'music-manual-transfer')


def music_evidence_errors(row, ids):
    from .mod_tool_restoration_verifier import NATIVE_TRANSFER_FIELDS, transfer_seen
    if row.get('explicitDeviceId') != ids['deviceId']:
        return ['Explicit music command selected a foreign device']
    transfers = row['diagnostics']['transfers']
    if (ids['case'] == 'music-manual-transfer' and row.get('bodyProgressSource') != 'exact-native-transfer-perform'
            or len(transfers) != 1 or transfers[0].get('itemId') != ids['deviceId']
            or not NATIVE_TRANSFER_FIELDS.issubset(transfers[0]) or not transfer_seen(transfers[0])
            or any(type(transfers[0].get(key)) is not str or not transfers[0][key] for key in ('source', 'destination'))
            or transfers[0]['source'] == transfers[0]['destination']):
        return ['Explicit music command needs one exact paid native transfer with no automatic return']
    return []


def compost_evidence_errors(row, ids, selection):
    from .mod_tool_restoration_verifier import NATIVE_TRANSFER_FIELDS, transfer_seen, row_map
    errors = consumable.evidence_errors(row, ids, selection)
    moves = row['diagnostics']['transfers']
    added = set(row_map(row['after'])) - set(row_map(ids['baseline']))
    if len(added) != 1:
        return errors + ['Collect compost did not identify exactly its paid new output']
    output = next(iter(added))
    if (len(moves) != 2 or [move.get('itemId') for move in moves] != [ids['inputId'], output]
            or any(not NATIVE_TRANSFER_FIELDS.issubset(move) or not transfer_seen(move) for move in moves)
            or any(type(move.get(key)) is not str or not move[key] for move in moves for key in ('source', 'destination'))
            or moves[0]['source'] == moves[0]['destination']
            or moves[0]['source'] != moves[1]['destination'] or moves[0]['destination'] != moves[1]['source']
            or row['diagnostics']['blocked']):
        errors.append('Collect compost needs exact paid empty-sack pickup and new-output reverse transfer')
    delayed = selection.get('options', {}).get('compost_confirmation_delay', False)
    if delayed:
        delay = row['compostDelay']; held = delay['held']; released = delay['released']; samples = delay['samples']; delivered = delay['delivered']
        if (selection['kind'] != 'mp' or delay['milliseconds'] != 1000 or delay['observed'] is not True
                or held['case'] != 'compost' or held['inputId'] != ids['inputId'] or held['outputId'] != output
                or delivered['inputId'] != ids['inputId'] or delivered['outputId'] != output or delivered['actor'] != held['actor']
                or held['container'] != 'root' or not held['nativeCompleteSource'].endswith('ISGetCompost.lua')
                or type(held['actor']) is not int or held['actor'] < 0
                or any(released[key] != held[key] for key in ('case', 'inputId', 'outputId', 'actor', 'capturedAt'))
                or released['bindingRestored'] is not True or released['releasedAt'] - held['capturedAt'] < 1000
                or released['observed'] != dict(case='compost', inputId=ids['inputId'], outputId=output,
                                               container='root', tailStarted=False, nativeCompleted=True)
                or not samples or not any(sample['bodyGone'] is True and sample['nativeDrained'] is True
                                          and sample['performed'] is True for sample in samples)):
            errors.append('Exact paid compost confirmation was not genuinely held past native completion')
        for sample in samples:
            if (sample['outputId'] != output or sample['container'] != 'root' or sample['tailStarted'] is not False
                    or type(sample['nativeRef']) is not str or sample['nativeRef'] in ('', 'nil')):
                errors.append('Compost returned or independent tail advanced before the delayed exact confirmation')
    elif row.get('compostDelay'):
        errors.append('Unexpected compost confirmation intervention')
    return errors
