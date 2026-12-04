"""Bind later real stock transfer/Wear admission to reader order and exact state."""
import math


def verify(result, prep, spec, same, snapshot):
    transfer, wear = bool(spec.get('laterTransfer')), bool(spec.get('laterWear'))
    value = result.get('laterWorn')
    if not transfer and not wear:
        return [] if value is None else ['Unexpected later worn request evidence']
    if (type(value) is not dict or set(value) != {'intent', 'explicitProgress', 'readerCompletedBeforeExplicit', 'manualUnequipProgress', 'manualUnequipSnapshot', 'explicitSnapshot'}
            or value.get('explicitProgress') is not True or value.get('readerCompletedBeforeExplicit') is not True
            or value.get('manualUnequipProgress') is not transfer):
        return ['Later worn native reader/explicit progress differs']
    intent = value['intent']
    if type(intent) is not dict or set(intent) != {'source', 'bodyDelta', 'bodyNative', 'bodyIndex', 'readerIndex', 'exactPrefixRetained', 'readerUnallocated', 'explicitUnallocated', 'selected', 'queueBefore', 'queueAfter', 'snapshot', 'afterSnapshot', 'destination'}:
        return ['Later worn admitted native request evidence absent']
    if (intent['source'] != ('ISInventoryPaneContextMenu.onMoveItemsTo' if transfer else 'ISInventoryPaneContextMenu.onWearItems')
            or type(intent['bodyDelta']) not in (int, float) or not math.isfinite(intent['bodyDelta']) or not 0 < intent['bodyDelta'] < 1
            or any(intent[k] is not True for k in ('bodyNative', 'exactPrefixRetained', 'readerUnallocated', 'explicitUnallocated'))
            or not same(intent['selected'], prep['tool'] if transfer else prep['choice'])):
        return ['Later worn request producer/progress/exact selection differs']
    before, after = intent['queueBefore'], intent['queueAfter']
    if (type(before) is not list or type(after) is not list or type(intent['bodyIndex']) is not int
            or type(intent['readerIndex']) is not int or not 1 <= intent['bodyIndex'] < intent['readerIndex'] == len(before)
            or len(after) != len(before)+(2 if transfer else 1) or not same(before, after[:len(before)])):
        return ['Later worn request changed admitted prefix or independent reader order']
    if (any(type(row) is not dict or set(row) != {'type', 'item', 'ref'} or type(row.get('type')) is not str
            or type(row.get('ref')) is not str or not row['ref'] or not (row.get('item') is False or type(row.get('item')) is int) for row in after)
            or len({row['ref'] for row in after}) != len(after)):
        return ['Later worn queue lacks unique native row identities']
    body, reader = before[intent['bodyIndex']-1], before[-1]
    appended = [('ISUnequipAction', prep['tool']), ('ISInventoryTransferAction', prep['tool'])] if transfer else [('ISWearClothing', prep['choice'])]
    if (body['type'] != 'ISPutOutFire' or body['item'] != prep['tool'] or reader['type'] != 'ISReadABook' or reader['item'] != prep['book']
            or [(row['type'], row['item']) for row in after[len(before):]] != appended):
        return ['Later worn real queued action/item or reader differs']
    expected = dict(prep['baseline'], primary=prep['tool'], worn=dict(prep['baseline']['worn'], worn=False, slotItem=False))
    if wear:
        expected['choice'] = dict(expected['choice'], slotItem=False)
    if not same(intent['snapshot'], expected) or not same(intent['afterSnapshot'], expected):
        return ['Later worn admission changed physical state or missed pre-effect progress']
    destination = dict(id=prep.get('destination'), root=True, worn=True, available=True, allowed=True, room=True, empty=True)
    if not same(intent['destination'], destination if transfer else False):
        return ['Later transfer destination not verified available/carried/allowed/with capacity']
    if transfer:
        if not snapshot(value['manualUnequipSnapshot'], prep, spec, True, False, prep['tool'], True, None, worn=False):
            return ['Later transfer original manual Unequip did not retain reader and exact tool']
        if not snapshot(value['explicitSnapshot'], prep, spec, True, False, False, True, None, worn=False):
            return ['Later transfer lacks native release before exact paid move']
    elif value['manualUnequipSnapshot'] is not False or not snapshot(value['explicitSnapshot'], prep, spec, True, False, prep['oldPrimary'], True, None, worn=False):
        return ['Later exact Wear ran before reader or automatic worn restoration intervened']
    return []
