"""Shared evidence for a real primary menu request behind fire and reader."""
import math


def verify(result, prep, enabled, same):
    value = result.get('laterPrimary')
    if not enabled:
        return [] if value is None else ['Unexpected later primary evidence']
    if type(value) is not dict or set(value) != {'intent', 'releaseCount', 'releaseBeforeTail', 'explicitProgress', 'readerCompletedBeforeEquip'}:
        return ['Later primary sequence evidence absent']
    if not same({k: v for k, v in value.items() if k != 'intent'}, dict(releaseCount=1, releaseBeforeTail=True, explicitProgress=True, readerCompletedBeforeEquip=True)):
        return ['Later primary native release/read/equip sequence differs']
    intent = value['intent']
    if type(intent) is not dict or set(intent) != {'source', 'before', 'after', 'bodyDelta', 'bodyNative', 'ownedRows', 'exactPrefixRetained', 'readerUnallocated', 'explicitUnallocated', 'selected', 'queueBefore', 'queueAfter', 'snapshot', 'afterSnapshot'}:
        return ['Later primary admitted request evidence absent']
    if (intent['source'] != 'ISInventoryPaneContextMenu.OnPrimaryWeapon'
            or type(intent['before']) is not int or type(intent['after']) is not int or not 0 <= intent['before'] < intent['after']
            or type(intent['bodyDelta']) not in (int, float) or not math.isfinite(intent['bodyDelta']) or not 0 < intent['bodyDelta'] < 1
            or type(intent['ownedRows']) is not int or intent['ownedRows'] < 0 or intent['exactPrefixRetained'] is not True
            or intent['bodyNative'] is not True or intent['readerUnallocated'] is not True or intent['explicitUnallocated'] is not True
            or not same(intent['selected'], prep['replacement'])
            or not same(intent['queueBefore'], ['ISPutOutFire', 'ISReadABook'])
            or not same(intent['queueAfter'], ['ISPutOutFire', 'ISReadABook', 'ISEquipWeaponAction'])):
        return ['Later primary request revision, exact selection or native queue order differs']
    snapshot = intent['snapshot']
    expected = dict(prep['baseline'], primary=prep['tool'])
    if 'worn' in expected:
        expected['worn'] = dict(expected['worn'], slotItem=False, worn=False)
    if not same(snapshot, expected) or not same(snapshot, intent['afterSnapshot']):
        return ['Later primary request changed physical state or missed pre-effect progress']
    return []
