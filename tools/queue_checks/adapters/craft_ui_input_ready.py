"""Original ready-wait cancellation after all late native world pickups settle."""
import re

from . import craft


def verify_case(selection, row, prep, receipt):
    from . import craft_ui as ui
    if not ui._merged_prepared(prep) or prep['case'] not in ui.LATER_INPUT_READY_CASES:
        return ['Neat later input-ready fixture identity or source anchors differ']
    separate = prep['case'] == ui.ALL_LATER_SEPARATE_INPUT_READY_CASE
    host = selection['kind'] == 'mp'
    prior = 3 if separate else 5
    count = 3 if separate else 4
    p = row.get('inputReadyPickup')
    expected = dict(allButtonNative=True, selectedTypeCount=1, compatibleCount=3, stockSnapshot=True, stockDiscovery=True,
                    firstCraftProgress=True, continuationScopeAbsent=True, walkingStarts=0, deferredApproachStarts=0,
                    priorInputIds=prep['materials'][:prior], sourceSequence=[1, 2, 1] if separate else [1, 1, 1, 2],
                    waitType='NC_InputTransferWait', waitWasCurrent=True, waitAllocated=True, allPickupsSettledBeforeClick=True,
                    waitNativeRetained=True, readerRetained=True, craftPerform=1, craftComplete=0 if host else 1,
                    tailStarts=1, tailFinish=1, tailProgress=True, originalAllocations=True, waitNativeFinished=True,
                    waitNativeSame=True, panelCleared=True, waitRetired=True, noSecondCraft=True, noAutoPutBack=True)
    expected.update(dict(transferStarts=[1, 1, 1]) if separate else dict(executorStarts=1, separateStarts=1))
    extra = {'chosenIds', 'pendingIds', 'priorOutputId', 'waitNativeStarted', 'operationClick', 'nativeTrace',
             'finalRootIds', 'finalSourceIds', 'authorityRootIds', 'authoritySourceIds'} | (set() if separate else {'nativeGroups'})
    if (type(p) is not dict or set(p) != set(expected) | extra or not craft._matches(p, expected)
            or type(p.get('waitNativeStarted')) is not bool
            or not craft._same(p.get('operationClick'), dict(source='ActionQueuePanel.operation', header=False,
                                                            pressCaptured=True, releaseAccepted=True))
            or not craft._ids(p.get('chosenIds'), prior)
            or not set(p['chosenIds']) <= set(prep['materials'][prior:])
            or not craft._same(p.get('pendingIds'), p['chosenIds'])):
        return ['Neat later input-ready original allocation, exact wait row or settled pending IDs differ']
    chosen = p['chosenIds']
    kinds = {m['id']: m['kind'] for m in prep['materialMeta']}
    expected_kinds = ['Base.TreeBranch2', 'Base.Nails', 'Base.Screws'] if separate else ['Base.TreeBranch2', 'Base.Nails', 'Base.Nails', 'Base.Screws', 'Base.Rope']
    if [kinds[identity] for identity in chosen] != expected_kinds:
        return ['Neat later input-ready original stock selected order or types differ']
    groups = [[identity] for identity in chosen] if separate else [[chosen[0]], chosen[1:3], chosen[3:4], chosen[4:5]]
    root_ids = sorted(chosen)
    source_ids = sorted(set(prep['materials'][prior:]) - set(chosen))
    issues = []
    if (any(not craft._same(p[key], root_ids) for key in ('finalRootIds', 'authorityRootIds'))
            or any(not craft._same(p[key], source_ids) for key in ('finalSourceIds', 'authoritySourceIds'))
            or not separate and not craft._same(p['nativeGroups'], groups[:3])):
        issues.append('Neat later input-ready exact root/source IDs or native merged payloads differ')
    states = [dict(id=m['id'], kind=m['kind'], state='spent' if i < prior else 'surviving',
                   sourceCount=int(i >= prior and m['id'] not in chosen), rootCount=int(m['id'] in chosen), totalCount=int(i >= prior))
              for i, m in enumerate(prep['materialMeta'])]
    sources = []
    for slot, spec in enumerate(prep['worldSources']):
        assigned = {identity for i, identity in enumerate(prep['materials'][prior:])
                    if (int(i % 3 == 1) if separate else int(i % 5 == 4)) == slot}
        sources.append(dict(spec, direct=True, adjacent=True, unlocked=True, reachable=True,
                            rootIds=sorted(assigned & set(chosen)), sourceIds=sorted(assigned - set(chosen))))
    expected_row = dict(status='passed', requested=3, actions=1, interrupted=True, playerId=prep['playerId'], tokenCancelled=True,
                        stock=dict(p4Absent=True, progressive=True, direct=False, all=True, returnWorker=False),
                        materialIds=prep['materials'], materialStates=states, consumed=prior, outputIds=[p['priorOutputId']], outputs=1,
                        resources=[dict(m, sourceCount=0, rootCount=1) for m in prep['toolMeta']], toolsReturned=0,
                        bookId=prep['book'], tailRead=True, worldSources=sources, unspentIds=sorted(prep['materials'][prior:]))
    if (not craft._matches(row, expected_row) or row.get('reason') is not None or not craft._ids(row.get('outputIds'), 1)
            or not craft._ids(prep['materials'] + prep['bags'] + [prep['book']] + [m['id'] for m in prep['toolMeta']]
                              + prep['baselineOutputIds'] + [m['id'] for m in prep['sparePlanks']] + row.get('outputIds', []))):
        issues.append('Neat later input-ready paid/unspent endpoints, prior output or independent reading differ')
    keys = ui._receipt_keys(prep['case'])
    if (set(receipt) != keys | {'case'} or receipt.get('case') != prep['case']
            or not craft._matches(row, {key: receipt.get(key) for key in keys})):
        issues.append('Neat later input-ready authority differs from exact client receipt')
    trace = p['nativeTrace']
    begins = trace.get('begins') if type(trace) is dict else None
    finishes = trace.get('finishes') if type(trace) is dict else None
    if (type(trace) is not dict or set(trace) != {'begins', 'finishes'} or type(begins) is not list or len(begins) != count
            or type(finishes) is not list or len(finishes) != count):
        issues.append('Neat later input-ready native paid boundaries missing or replayed')
    else:
        transactions = [entry.get('transaction') if type(entry) is dict else None for entry in begins]
        for i, payload in enumerate(groups):
            begin = dict(id=payload[0], done=host, rejected=False)
            finish = dict(id=payload[0], inRoot=True, succeeded=True, remainingGroups=0, transactionAfter=0)
            if separate:
                begin.update(index=i+1, sourceIndex=2 if i == 1 else 1)
                finish.update(index=i+1, sourceIndex=2 if i == 1 else 1)
            else:
                begin.update(groups=(3 if host else 1) if i == 0 else 3-i if i < 3 else 1, payloadIds=payload)
                finish.update(remainingGroups=2-i if i < 3 else 0,
                              transactionAfter=transactions[i+1] if i < 2 else 0, payloadIds=payload)
            entry = begins[i]
            if (type(entry) is not dict or set(entry) != set(begin) | {'transaction'} or not craft._matches(entry, begin)
                    or type(entry.get('transaction')) is not int or (entry['transaction'] == 0) != (not host)):
                issues.append('Neat later input-ready original payload or successful Host receipt differs')
            if not craft._same(finishes[i], finish):
                issues.append('Neat later input-ready original native pickup did not settle once at root')
        if host and (not all(type(t) is int for t in transactions) or len(set(transactions)) != count):
            issues.append('Neat later input-ready Host transfer receipt reused')
    outcomes = row.get('outcomeTrace')
    if not host:
        if outcomes != [] or prep['playerId'] != 0:
            issues.append('Neat later input-ready SP fixture claimed remote authority')
    elif type(outcomes) is not list or len(outcomes) != 2 or prep['playerId'] < 0:
        issues.append('Neat later input-ready first paid craft Host lifecycle missing')
    else:
        for entry, state in zip(outcomes, ('started', 'completed')):
            if (type(entry) is not dict or set(entry) != craft.STATE_KEYS
                    or not craft._matches(entry, dict(protocol=1, player=prep['playerId'], kind='ISHandcraftAction', state=state))
                    or type(entry.get('transaction')) is not int or not -128 <= entry['transaction'] <= 127 or entry['transaction'] == 0
                    or type(entry.get('token')) is not str
                    or not re.fullmatch(r'[0-9a-fA-F]{8}(?:-[0-9a-fA-F]{4}){3}-[0-9a-fA-F]{12}', entry['token'])):
                issues.append('Neat later input-ready first craft Host lifecycle identity differs')
        if all(type(entry) is dict for entry in outcomes) and any(outcomes[0].get(key) != outcomes[1].get(key) for key in craft.STATE_KEYS - {'state'}):
            issues.append('Neat later input-ready first paid craft Host lifecycle replaced')
    return issues
