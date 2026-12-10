"""Exact attachment disposition and native borrowed-gear restoration receipts."""
from copy import deepcopy
from math import isfinite

BODY = {'upgrade-install': 'ISUpgradeWeapon', 'upgrade-remove': 'ISRemoveWeaponUpgrade'}
CALLBACK = {'upgrade-install': 'onUpgradeWeapon', 'upgrade-remove': 'onRemoveUpgradeWeapon'}


def seed_errors(ids):
    if ids.get('case') not in BODY:
        from .weapon_upgrade_lifecycle_verifier import seed_errors as check
        return check(ids)
    from .mod_tool_restoration_verifier import row_map
    try:
        case = ids['case']; before = ids['baseline']; rows = row_map(before)
        names = ('bagId', 'otherBagId', 'gunId', 'toolId', 'partId', 'primaryId', 'secondaryId', 'tailId')
        values = [ids[name] for name in names]
        if (case not in BODY or any(type(value) is not int or value <= 0 for value in values)
                or len(set(values)) != len(values) or before['case'] != case
                or before['bagId'] != ids['bagId'] or before['otherBagId'] != ids['otherBagId']
                or before['worn'] is not True or before['otherWorn'] is not True
                or before['primary'] != ids['primaryId'] or before['secondary'] != ids['secondaryId']
                or ids['partType'] != 'Scope'):
            return ['Weapon upgrade exact seed identities, bags or hands differ']
        for name, kind, container in (
                ('gunId', 'Base.HuntingRifle', 'bag'), ('toolId', 'Base.Screwdriver', 'other'),
                ('primaryId', 'Base.Book', 'root'), ('secondaryId', 'Base.Pencil', 'root'),
                ('tailId', 'Base.WaterBottle', 'root')):
            item = rows[ids[name]]
            if item['type'] != kind or item['container'] != container or item['favorite'] is not True:
                return ['Weapon upgrade native input source or prior hand seed differs']
        part = ids['part']
        if (part['id'] != ids['partId'] or part['type'] != 'Base.x2Scope' or part['favorite'] is not True
                or type(part['condition']) is not int or part['condition'] <= 0
                or rows[ids['tailId']]['amount'] != 1):
            return ['Exact upgrade part or independent drink seed differs']
        if case == 'upgrade-install':
            if before['attachment'] is not False or rows.get(ids['partId']) != dict(part, container='root'):
                return ['Installation requires the exact loose part and empty weapon slot']
        elif before['attachment'] != part or ids['partId'] in rows:
            return ['Removal requires the exact attached part outside inventory']
        expected_ids = {ids[key] for key in ('gunId', 'toolId', 'primaryId', 'secondaryId', 'tailId')}
        if case == 'upgrade-install': expected_ids.add(ids['partId'])
        if rows.keys() != expected_ids:
            return ['Upgrade inventory contains unexpected watched inputs']
        ammo = before['ammunition']
        if (ammo['count'] != 0 or ammo['spentRoundCount'] != 0
                or any(ammo[key] is not False for key in ('roundChambered', 'spentRoundChambered', 'containsClip', 'jammed'))):
            return ['Upgrade control gun must start empty and unjammed']
        return []
    except (KeyError, TypeError, ValueError):
        return ['Malformed weapon upgrade seed']


def result_errors(ids, result, *, authority):
    if ids.get('case') not in BODY:
        from .weapon_upgrade_lifecycle_verifier import result_errors as check
        return check(ids, result, authority=authority)
    try:
        expected = deepcopy(ids['baseline']); expected['authority'] = authority
        rows = expected['items']
        for item in rows:
            if item['id'] == ids['tailId']: item['amount'] = 0
        if ids['case'] == 'upgrade-install':
            expected['items'] = [item for item in rows if item['id'] != ids['partId']]
            expected['attachment'] = ids['part']
        elif ids['case'] == 'upgrade-remove':
            expected['attachment'] = False
            rows.append(dict(ids['part'], container='root')); rows.sort(key=lambda item: item['id'])
        else:
            return ['Unknown weapon upgrade case']
        if result != expected:
            return ['Exact native part disposition, gear return, hands, ammunition or independent tail differs']
        return []
    except (KeyError, TypeError, ValueError):
        return ['Malformed weapon upgrade result']


def evidence_errors(row, ids, selection):
    if ids.get('case') not in BODY:
        from .weapon_upgrade_lifecycle_verifier import evidence_errors as check
        return check(row, ids, selection)
    from .mod_tool_restoration_verifier import loan_transfer_errors
    try:
        case = ids['case']; duration = row['bodyDuration']
        if (row['case'] != case or row['before'] != ids['baseline']
                or row['producer'] != 'ISInventoryPaneContextMenu.createMenu/' + CALLBACK[case]
                or row['bodyType'] != BODY[case] or row['bodyItemId'] != ids['gunId']
                or row['selectedGunId'] != ids['gunId'] or row['selectedPartId'] != ids['partId']
                or row['menuExact'] is not True or row['noP4'] is not True
                or not row['menuSource'].endswith('ActionQueueWeaponUpgrades.lua')
                or not row['bodySource'].endswith(BODY[case] + '.lua')
                or row['bodyProgress'] is not True or row['tailProgress'] is not True
                or type(duration) not in (int, float) or not isfinite(duration) or duration <= 1
                or row['editor'] is not selection.get('options', {}).get('queue_editor_enabled', True)
                or type(row['editorTicks']) is not int or row['editorTicks'] <= 0
                or row['diagnostics']['blocked']):
            return ['Upgrade actual menu, native body progress, editor, independent tail or no-P4 evidence differs']
        errors = loan_transfer_errors(row, ids, [ids['gunId'], ids['toolId']])
        options = selection.get('options', {})
        pending = options.get('upgrade_pending_edits', False) or case == 'upgrade-remove' and options.get('upgrade_remove_pending', False)
        if pending:
            first, second = ids['readers']
            readers = [first, second]
            if ([book['type'] for book in readers] != ['Base.BookCarpentry1', 'Base.BookFirstAid1']
                    or any(type(book['id']) is not int or book['id'] <= 0 or type(book['pages']) is not int
                           or book['pages'] <= 1 for book in readers)
                    or first['id'] == second['id']):
                return ['Pending attachment reader identities differ']
            editing = row['editor']
            expected = dict(queueOn=editing, canceled=editing, moved=editing,
                            activeReader=first['id'], waitingReader=second['id'], selectedPart=ids['partId'],
                            selectedTool=ids['toolId'], readerPages=[first['pages'], second['pages']],
                            readerAtBody=[first['pages'], second['pages'] - int(editing)])
            if editing: expected['nativeExpanded'] = True
            if row.get('pendingEdit') != expected:
                errors.append('Pending attachment move/cancel or native read order differs')
        elif 'pendingEdit' in row or 'readers' in ids:
            errors.append('Unexpected pending attachment evidence')
        if any(transfer['itemId'] == ids['partId'] for transfer in row['diagnostics']['transfers']):
            errors.append('Root/attached upgrade part unexpectedly transferred or returned')
        actions = row['actions']
        if sum(action['type'] == BODY[case] for action in actions) != 1:
            errors.append('Exact native upgrade body missing or duplicated')
        equips = [action for action in actions if action['type'] == 'ISEquipWeaponAction']
        if (sum(action['itemId'] == ids['toolId'] for action in equips) != 1
                or sum(action['itemId'] == ids['partId'] for action in equips) != (case == 'upgrade-install')):
            errors.append('Native install/remove preparation distinction missing')
        return errors
    except (KeyError, TypeError, ValueError):
        return ['Malformed weapon upgrade evidence']
