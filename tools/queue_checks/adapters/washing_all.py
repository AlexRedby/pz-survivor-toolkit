"""Current WashFix All evidence for exact inputs, mutations and paid progress."""

from . import washing as w


def check_all(selection, row, prep, receipt):
    case = prep['case']
    if (not w.prepared(prep, case) or not w.matches(prep, {'washFixAllSourceVerified': True})
            or not w.matches(row, {'washFixAllSourceVerified': True})):
        return ['Current WashFix All source or preparation differs']
    changed = case == 'all-changed-endpoint'
    bandage_reset = case == 'all-bandage-reset'
    delayed = case in w.DELAY_CASES
    delayed_reset = case == 'all-delayed-replica-reset'
    reset = case == 'all-reset-after-first' or bandage_reset or delayed_reset
    capacity = case == 'all-bandage-capacity'
    competing = capacity and selection.get('options', {}).get('washing_bandage_competing_result') is True
    lost_destination = case == 'all-bandage-lost-destination'
    bandage_mode = capacity or bandage_reset or lost_destination
    enabled = w.editor_enabled(selection, case)
    garments = prep['garments']
    shirt = garments[0]
    expected_endpoints = ['root'] if bandage_mode else ['root', 'bag']
    transfer = row.get('endpointTransfer')
    detached = changed and w.matches(transfer, dict(sameReference=False, capturedDetached=True))
    paid = garments[:1] if reset or detached else garments
    soap = prep['soap']
    bandage = prep.get('bandage')
    bandages = {}
    menu = row.get('menu')
    bandage_ids = menu.get('bandageInputIds') if bandage_mode and isinstance(menu, dict) else []
    if bandage_mode:
        if (not isinstance(bandage, dict) or not w.number(bandage.get('waterOverride'))
                or not 0.5 <= bandage['waterOverride'] <= 10 or not w.ids(bandage_ids)):
            return ['Transforming All preparation differs']
        seeded = bandage.get('inputs') if bandage_reset else [bandage]
        if (type(seeded) is not list or len(seeded) != (2 if bandage_reset else 1)
                or not all(w.matches(item, dict(kind='Base.BandageDirty', afterType='Base.Bandage'))
                           and type(item.get('id')) is int and item['id'] in prep['allIds']
                           and type(item.get('favorite')) is bool for item in seeded)
                or {item['favorite'] for item in seeded} != ({True, False} if bandage_reset else {True})):
            return ['Physical dirty bandage IDs or favorites differ']
        bandages = {item['id']: item for item in seeded}
        if set(bandage_ids) != set(bandages):
            return ['Native All selected a duplicate, absent or foreign bandage']
    input_ids = [item['id'] for item in garments]
    if (not w.matches(row, dict(editor=enabled, sourceMethodsUnchanged=True, tailIndependent=True,
                                tailProgress=True, reset=reset, originalTailStarted=not reset))
            or not w.matches(menu, dict(method='WS.WMI_BuildWashMenu+ISContextMenu.onMouseUp', choice='all',
                                        requested=len(garments), exactArguments=True, noSoap=False, bagWorn=True,
                                        inputIds=input_ids, washYourself=False, cleanBandages=bandage_mode,
                                        soapId=soap['id'], soapUses=soap['uses'],
                                        soapList=dict(shape='java-list', count=1, ownOnly=True, items=[soap]),
                                        endpointsAtBuild=[dict(id=item_id, endpoint=endpoint)
                                                          for item_id, endpoint in zip(input_ids, expected_endpoints)]))
            or not isinstance(menu.get('callback'), str) or not menu['callback']
            or [item.get('initialEndpoint') for item in garments] != expected_endpoints):
        return ['Current All menu, worn bag, editor or independent reader differs']
    issues = []
    change = receipt.get('inventoryChange')
    controls = receipt.get('interveningItems')
    control_ids = []
    if changed or capacity:
        if (not w.matches(change, dict(case=case, actorId=prep['actorId'], bagId=prep['bagId']))
                or not w.same(change, row.get('inventoryChangeObserved'))):
            return ['Inventory change was not independently observed on both peers']
        before = change.get('intervening')
        if (not isinstance(before, list) or len(before) != 1 or not isinstance(before[0], dict)
                or type(before[0].get('id')) is not int or before[0]['id'] in prep['allIds']):
            return ['Intervening physical item identity differs']
        control = before[0]
        control_ids = [control['id']]
        if changed:
            if (not w.matches(transfer, dict(id=input_ids[1], progress=True, fromBag=True, toRoot=True,
                                             menuReferenceHeld=True))
                    or not (detached or w.matches(transfer, dict(sameReference=True, capturedDetached=False)))
                    or selection['kind'] == 'mp' and (not w.number(transfer.get('transactionDuration'))
                                                       or transfer['transactionDuration'] <= 1)):
                issues.append('The public menu endpoint did not change through the exact native transfer')
            if (not w.matches(change, dict(movedId=input_ids[1], before='bag', after='root'))
                    or not w.matches(control, {k: v for k, v in garments[1].items() if k not in ('id', 'initialEndpoint')})
                    or not w.same(controls, [{k: v for k, v in control.items() if not k.startswith('required')}
                                            | dict(rootCount=0, sourceCount=1, totalCount=1)])):
                issues.append('Selected item changed endpoint or intervening same-type item was washed')
        elif competing:
            capacity_before = change.get('capacityBefore')
            if (not w.number(capacity_before) or capacity_before <= 0
                    or not w.matches(change, dict(competingResult=True, capacityAfter=capacity_before,
                                                   roomBefore=True, roomAfter=True))
                    or not w.matches(control, dict(kind='Base.Bandage', favorite=True, blood=0))
                    or not w.same(controls, [dict(control, rootCount=1, sourceCount=0, totalCount=1)])
                    or not w.matches(receipt, dict(destinationCapacity=capacity_before, destinationWorn=True,
                                                   destinationRoomForResult=True))):
                issues.append('The competing clean or the live roomy destination differs')
        elif (not w.matches(change, dict(capacityAfter=0, roomBefore=True, roomAfter=False))
              or not w.number(change.get('capacityBefore')) or change['capacityBefore'] <= 0
              or not w.matches(control, dict(kind='Base.Bandage', favorite=False, blood=0))
              or not w.same(controls, [dict(control, rootCount=1, sourceCount=0, totalCount=1)])
              or not w.matches(receipt, dict(destinationCapacity=0, destinationWorn=True, destinationRoomForResult=False))):
            issues.append('Full live destination or competing clean bandage changed')
    elif delayed:
        held, released = receipt.get('replicaHeld'), receipt.get('replicaRelease')
        selected = garments[1]
        if not w.matches(held, dict(case=case, actorId=prep['actorId'], bagId=prep['bagId'], selectedId=selected['id'],
                                    selectedKind=selected['kind'], selectedRoot=True, selectedSourceAbsent=True,
                                    soapUses=soap['uses'] - shirt['requiredSoap'],
                                    waterAmount=prep['sink']['amount'] - shirt['requiredWater'])):
            return issues + ['Authority did not hold the exact original pickup add after its paid transaction']
        rival = held.get('rival')
        if (not w.clothing(rival) or rival['id'] in prep['allIds']
                or not w.matches(rival, {k: v for k, v in selected.items() if k not in ('id', 'initialEndpoint')})):
            return issues + ['Authority rival is not a new dirty item of the selected type']
        control_ids = [rival['id']]
        expected_rival = {k: v for k, v in rival.items() if not k.startswith('required')}
        if not w.same(controls, [dict(expected_rival, rootCount=1, sourceCount=0, totalCount=1)]):
            issues.append('The captured same-type rival did not stay dirty in root')
        if (not w.matches(released, dict(case=case, actorId=prep['actorId'], selectedId=selected['id'],
                                        rivalId=rival['id'], reset=delayed_reset))
                or not all(type(value) is int for value in (held.get('heldAt'), released.get('releasedAt')))
                or held['heldAt'] > released['releasedAt']):
            issues.append('Native replica release was missing, reordered or correlated with another input')
        gap = row.get('replicaGap')
        wait_count = row.get('replicaWaitCount')
        waits = [entry for entry in row['records'] if entry.get('kind') == 'WMI_WaitForInvUpdate']
        if (not w.matches(gap, dict(id=selected['id'], rivalId=rival['id'], selectedRootAbsent=True,
                                   selectedBagAbsent=True, rivalRoot=True, waitRecorded=True))
                or type(wait_count) is not int or not 1 <= wait_count <= 20
                or not all(type(gap.get(k)) is int and 1 <= gap[k] <= 20 for k in ('attempt', 'waitCount'))
                or not gap['waitCount'] <= wait_count <= len(waits) <= 20
                or any(not w.matches(entry, dict(id=selected['id'], wmiSelectedId=selected['id'], methodsUnchanged=True))
                       for entry in waits)
                or not w.matches(row.get('replicaArrived'), dict(id=selected['id'], root=True, sourceAbsent=True, afterReset=delayed_reset))):
            issues.append('Original WMI retry did not see the same-type rival before the exact late replica arrived')
    elif change is not None or not w.same(controls, []):
        issues.append('Unrequested inventory mutation occurred')
    new_ids = []
    consumed = set()
    if bandage_mode:
        outcome = receipt.get('bandage')
        paid_id = bandage_ids[0]
        consumed.add(paid_id)
        spent_input = dict(id=paid_id, kind=False, favorite=False, blood=False,
                           rootCount=0, sourceCount=0, totalCount=0)
        if (not w.matches(row, dict(bandageMode=True, newBandageTransfers=0))
                or not w.matches(menu, dict(bandageWater=bandage['waterOverride'])) or not isinstance(outcome, dict)):
            return issues + ['Bandage input, native cost or direct return differs']
        if bandage_reset:
            remaining = bandages[bandage_ids[1]]
            unpaid_input = {k: remaining[k] for k in ('id', 'kind', 'favorite', 'blood')}
            unpaid_input.update(rootCount=1, sourceCount=0, totalCount=1)
            expected_inputs = [spent_input if item_id == paid_id else unpaid_input for item_id in bandages]
            if not w.same(outcome.get('inputs'), expected_inputs):
                issues.append('The paid bandage disappeared or the unfinished bandage left the root')
        elif not w.same(outcome.get('input'), spent_input):
            issues.append('The original dirty bandage survived the transformation')
        baseline, created = outcome.get('baselineClean'), outcome.get('created')
        retained = capacity and not competing or lost_destination
        if (not w.same(baseline, bandage.get('baselineClean')) or type(created) is not list or len(created) != 1
                or not w.matches(created[0], dict(kind='Base.Bandage', favorite=bandages[paid_id]['favorite'], blood=0,
                                                  rootCount=int(retained), sourceCount=int(not retained), totalCount=1))
                or type(created[0].get('id')) is not int or created[0]['id'] in prep['allIds'] + control_ids):
            return issues + ['New clean bandage ID, favorite or destination differs']
        new_ids = [created[0]['id']]
    uses = soap['uses'] - sum(item['requiredSoap'] for item in paid)
    water = prep['sink']['amount'] - sum(item['requiredWater'] for item in paid)
    if bandage_mode:
        water -= bandage['waterOverride']
    if competing:
        event = receipt.get('bandageCompetition')
        if not w.matches(event, dict(case=case, actorId=prep['actorId'], bagId=prep['bagId'],
                                     method='OnWaterAmountChange', inputId=bandage_ids[0], outputId=new_ids[0],
                                     controlId=control_ids[0], before=water + bandage['waterOverride'], after=water,
                                     outputInBag=True, controlInRoot=True, roomForControl=True)):
            issues.append('The exact output and competing clean were not exchanged inside the paid native water event')
    elif receipt.get('bandageCompetition') is not None:
        issues.append('Unexpected paid bandage competition event')
    if lost_destination:
        consumed.add(prep['bagId'])
        if (not w.matches(receipt.get('destinationLoss'), dict(case=case, actorId=prep['actorId'], bagId=prep['bagId'],
                                                               inputId=bandage_ids[0], bagAbsent=True, unworn=True,
                                                               inputRoot=True, destinationEmpty=True, soapBefore=uses,
                                                               waterBefore=water + bandage['waterOverride']))
                or not w.matches(receipt, dict(detachedBagEmpty=True))
                or row.get('destinationLossObserved') is not True
                or not w.number(row.get('destinationLossProgress')) or not 0 < row['destinationLossProgress'] < .25):
            issues.append('The original destination was not removed on both peers during the unpaid native wash')
    final_ids = sorted((set(prep['allIds']) - consumed) | set(control_ids + new_ids))
    if (not w.matches(receipt, dict(case=case, actorId=prep['actorId'], bagId=prep['bagId'], bagType=prep['bagType'],
                                   bagRootCount=int(not lost_destination), bookId=prep['book'], tailRead=True, allIds=final_ids,
                                   soap=dict(soap, uses=uses, rootCount=1, totalCount=1),
                                   sink=dict(source=prep['sink'], amount=water, fluidAmount=water, pureWater=water > 0,
                                             moved=True, usesExternalWaterSource=False, canBeWaterPiped=True, inputLocked=True)))
            or not w.matches(row, {k: v for k, v in receipt.items() if k != 'case'})):
        issues.append('Authoritative All resource cost, tail or physical inventory differs')
    actual = receipt.get('garments')
    client = row.get('actualResources')
    if (type(actual) is not list or len(actual) != len(garments) or not all(w.clothing(item) for item in actual)
            or not w.matches(client, {k: v for k, v in receipt.items() if k != 'garments'})):
        return issues + ['Garment authority evidence or client resource snapshot differs']
    client_garments = client.get('garments')
    if (type(client_garments) is not list or len(client_garments) != len(actual)
            or any(not w.matches(local, {k: v for k, v in remote.items() if k != 'wetness'})
                   for local, remote in zip(client_garments, actual))):
        issues.append('Client garment endpoint/effect differs from authority')
    for i, (before, after) in enumerate(zip(garments, actual)):
        root_count = int(i == 0 or changed or reset)
        cleaned = i == 0 or not (reset or detached)
        expected = dict(id=before['id'], kind=before['kind'], totalCount=1, rootCount=root_count,
                        sourceCount=1 - root_count, blood=0 if cleaned else before['blood'],
                        dirt=0 if cleaned else before['dirt'],
                        parts=[dict(v, blood=0, dirt=0) for v in before['parts']] if cleaned else before['parts'])
        if not w.matches(after, expected) or cleaned != (after['wetness'] > 0):
            issues.append('First paid and remaining garment state or live endpoint differs')
    progression = [dict(kind='wash', id=input_ids[0])]
    if bandage_mode:
        progression += [dict(kind=kind, id=item_id) for item_id in bandage_ids for kind in ('pickup', 'wash')]
    elif changed:
        if not detached:
            progression += [dict(kind='wash', id=input_ids[1])]
    else:
        if delayed_reset:
            phases = ('pickup',)
        elif reset:
            phases = ('pickup', 'wash')
        else:
            phases = ('pickup', 'wash', 'return')
        progression += [dict(kind=kind, id=input_ids[1]) for kind in phases]
    if not w.same(row.get('progression'), progression):
        issues.append('Progress did not follow the exact native pickup, wash and return chain')
    records = row['records']
    expected_steps = {(step['kind'], step['id']) for step in progression}
    progress_records = {}
    invalid_progress = False
    # The producer may admit all pickups before a pickup callback inserts its wash.
    # The separate progression trace records starts, while records keep admission order.
    for record in records:
        source, ident = record.get('kind'), record.get('id')
        if 'completedPickup' in record:
            proof = record['completedPickup']
            if (selection['kind'] != 'mp' or source != 'ISInventoryTransferAction'
                    or record.get('progress') is not False or record.get('pickup') is not True
                    or not w.matches(proof, dict(id=ident, done=True, rejected=False, finished=True))
                    or type(proof.get('transaction')) is not int or proof['transaction'] == 0):
                invalid_progress = True
                continue
        elif record.get('progress') is not True or source == 'WMI_WaitForInvUpdate':
            continue
        if source == 'ISWashClothing':
            phase = 'wash'
        elif source == 'ISInventoryTransferAction':
            phase = 'pickup' if record.get('pickup') is True else 'return'
        else:
            invalid_progress = True
            continue
        key = (phase, ident)
        if type(ident) is not int or key not in expected_steps or key in progress_records:
            invalid_progress = True
            continue
        progress_records[key] = record
    if invalid_progress or progress_records.keys() != expected_steps:
        issues.append('Progressed source actions are missing, foreign or duplicated')
    for (kind, ident), record in progress_records.items():
        if not w.matches(record, dict(id=ident, methodsUnchanged=True)) or record.get('failedBoundary'):
            issues.append('Native action record identity or callback differs')
        if kind == 'wash':
            original = next((item for item in garments if item['id'] == ident), bandages.get(ident))
            base_duration = max(100, min(500, (original['blood'] + original.get('dirt', 0)) * 15))
            if (not w.matches(record, dict(kind='ISWashClothing', inputRoot=True, sinkMatches=True,
                                           bloodAmount=original['blood'], dirtAmount=original.get('dirt', 0)))
                    or not w.started_timer(record, base_duration)):
                issues.append('Exact physical input or native Java washing duration differs')
            if ident in bandage_ids and not w.matches(record, dict(afterType=bandages[ident]['afterType'],
                                                                   favorite=bandages[ident]['favorite'], waterOverride=bandage['waterOverride'],
                                                                   returnContainerMatches=True)):
                issues.append('Transforming wash lost native charge, favorite or original destination')
            if ident not in bandage_ids and record.get('noSoap') is not False:
                issues.append('Garment wash stopped using available native soap')
        elif (not w.matches(record, dict(kind='ISInventoryTransferAction', endpointsMatch=True, pickup=kind == 'pickup',
                                         returned=kind == 'return'))
                or kind == 'pickup' and not w.matches(record, dict(nativePickup=True, wmiSelectedId=ident,
                                                                  allowMissingItems=False))
                or selection['kind'] == 'mp' and (not w.number(record.get('transactionDuration'))
                                                   or record['transactionDuration'] <= 1)):
            issues.append('Native transfer endpoint, exact selected ID or timing differs')
    if any(entry.get('behavior') == w.BEHAVIOR for entry in records) and (changed or bandage_mode or not enabled):
        issues.append('Changed, transforming or queue-off All claimed shared clothing completion')
    if not reset and row.get('returnsBeforeRead') is not True:
        issues.append('Live returns did not precede the independent reader')
    if reset:
        proof = row.get('resetProof')
        paid_proof = dict(id=shirt['id'], soapUses=uses, waterAmount=water)
        if bandage_reset:
            paid_proof.update(consumedBandageId=bandage_ids[0], cleanBandageId=new_ids[0])
        reset_id = bandage_ids[1] if bandage_reset else input_ids[1]
        expected = (dict(waitingForReplica=True) if delayed_reset else dict(rootObserved=True, paid=paid_proof))
        if (not w.matches(proof, dict(method='ISTimedActionQueue.clear', id=reset_id, oldTailRemoved=True,
                                      freshIndependent=True, **expected))
                or not all(type(proof.get(key)) is int for key in ('beforeGeneration', 'afterGeneration', 'freshGeneration'))
                or not proof['beforeGeneration'] < proof['afterGeneration'] == proof['freshGeneration']
                or not delayed_reset and (not w.number(proof.get('progress')) or not 0 < proof['progress'] < .25)
                or not w.number(row.get('lateObservedMs')) or row['lateObservedMs'] < 3000):
            issues.append('Reset missed the paid first wash, active wash or retry boundary, or retired queue generation')
    return issues
