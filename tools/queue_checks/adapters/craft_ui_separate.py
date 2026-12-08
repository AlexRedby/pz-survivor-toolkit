"""Exact separate world-source executors during a later stock Neat ALL iteration."""
import re

from . import craft

CASE = 'neat-cancel-all-later-separate-pickups'
READY_CASE = 'neat-cancel-all-later-separate-input-ready'
KINDS = ['Base.Plank', 'Base.Paperclip', 'Base.Screwdriver'] + ['Base.TreeBranch2', 'Base.Nails', 'Base.Screws'] * 2
RECEIPT_KEYS = {'materialIds', 'materialStates', 'consumed', 'outputIds', 'outputs', 'resources', 'toolsReturned',
                'bookId', 'tailRead', 'worldSources'}


def prepared(prep):
    from .craft_ui import _metadata, _later_world_source
    keys = {'case', 'materials', 'materialMeta', 'bags', 'toolMeta', 'book', 'baselineOutputIds', 'sparePlanks', 'playerId', 'worldSources'}
    if (type(prep) is not dict or set(prep) != keys or prep.get('case') not in (CASE, READY_CASE)
            or not craft._ids(prep.get('materials'), 9) or not craft._ids(prep.get('bags'), 2)
            or not craft._ids(prep.get('baselineOutputIds')) or type(prep.get('book')) is not int
            or type(prep.get('playerId')) is not int or type(prep.get('materialMeta')) is not list
            or len(prep['materialMeta']) != 9 or type(prep.get('toolMeta')) is not list or len(prep['toolMeta']) != 2
            or type(prep.get('sparePlanks')) is not list or type(prep.get('worldSources')) is not list or len(prep['worldSources']) != 2):
        return False
    if (not all(_metadata(meta, kind) for meta, kind in zip(prep['materialMeta'], KINDS))
            or [meta['id'] for meta in prep['materialMeta']] != prep['materials']
            or not all(_metadata(meta, kind) for meta, kind in zip(prep['toolMeta'], ('Base.Hammer', 'Base.Saw')))
            or not all(_metadata(meta) for meta in prep['sparePlanks'])
            or not all(_later_world_source(spec, identity) for spec, identity in zip(prep['worldSources'], prep['materials'][3:5]))
            or len({tuple(spec[key] for key in ('x', 'y', 'z', 'index', 'slot')) for spec in prep['worldSources']}) != 2):
        return False
    spares = [meta['id'] for meta in prep['sparePlanks']]
    return spares == sorted(spares) and craft._ids(prep['materials'] + prep['bags'] + [prep['book']]
        + [meta['id'] for meta in prep['toolMeta']] + prep['baselineOutputIds'] + spares)


def verify_case(selection, row, prep, receipt):
    from .craft_ui import _number
    if not prepared(prep):
        return ['Neat separate ALL fixture identity, recipe metadata or source anchors differ']
    host = selection['kind'] == 'mp'
    proof = row.get('separatePickup')
    expected = dict(allButtonNative=True, selectedTypeCount=1, compatibleCount=3, stockSnapshot=True, stockDiscovery=True,
                    sourceSequence=[1, 2, 1], originalSingletons=True, firstCraftProgress=True, continuationScopeAbsent=True,
                    walkingStarts=0, deferredApproachStarts=0, nativeContinued=True, activeSingletonRetained=True,
                    deferredPruned=True, deferredRetainedUntilSettlement=True, workflowRetained=True, waitRetained=True, readerRetained=True,
                    craftPerform=1, craftComplete=0 if host else 1, tailStarts=1, tailFinish=1, tailProgress=True,
                    panelCleared=True, waitRetired=True, noSecondCraft=True, noAutoPutBack=True,
                    priorInputIds=prep['materials'][:3], transferStarts=[1, 1, 0])
    extra = {'chosenIds', 'priorOutputId', 'operationClick', 'nativeTrace', 'progress', 'transactionAtCancel', 'finalRootIds', 'finalSourceIds'}
    if (type(proof) is not dict or set(proof) != set(expected) | extra or not craft._matches(proof, expected)
            or not _number(proof.get('progress')) or not (0 <= proof['progress'] < 1 if host else 0 < proof['progress'] < 1)
            or not craft._same(proof.get('operationClick'), dict(source='ActionQueuePanel.operation', header=True,
                                                               pressCaptured=True, releaseAccepted=True))
            or not craft._ids(proof.get('chosenIds'), 3) or not set(proof['chosenIds']) <= set(prep['materials'][3:])):
        return ['Neat separate ALL stock allocation, real operation header or original executor proof differs']
    chosen = proof['chosenIds']
    kinds = {meta['id']: meta['kind'] for meta in prep['materialMeta']}
    if [kinds[identity] for identity in chosen] != KINDS[3:6]:
        return ['Neat separate ALL stock input order or selected identity differs']
    root_ids = sorted(chosen[:2]); source_ids = sorted(set(prep['materials'][3:]) - set(root_ids))
    issues = []
    if not craft._same(proof['finalRootIds'], root_ids) or not craft._same(proof['finalSourceIds'], source_ids):
        issues.append('Neat separate ALL exact final root/source identities differ')
    states = [dict(id=meta['id'], kind=meta['kind'], state='spent' if i < 3 else 'surviving',
                   sourceCount=int(i >= 3 and meta['id'] not in root_ids), rootCount=int(meta['id'] in root_ids), totalCount=int(i >= 3))
              for i, meta in enumerate(prep['materialMeta'])]
    sources = []
    for slot, spec in enumerate(prep['worldSources']):
        assigned = {identity for i, identity in enumerate(prep['materials'][3:]) if (1 if i % 3 == 1 else 0) == slot}
        sources.append(dict(spec, direct=True, adjacent=True, unlocked=True, reachable=True,
                            rootIds=sorted(assigned & set(root_ids)), sourceIds=sorted(assigned - set(root_ids))))
    expected_row = dict(status='passed', requested=3, actions=1, interrupted=True, playerId=prep['playerId'], tokenCancelled=True,
                        stock=dict(p4Absent=True, progressive=True, direct=False, all=True, returnWorker=False),
                        materialIds=prep['materials'], materialStates=states, consumed=3, outputIds=[proof['priorOutputId']], outputs=1,
                        resources=[dict(meta, sourceCount=0, rootCount=1) for meta in prep['toolMeta']],
                        toolsReturned=0, bookId=prep['book'], tailRead=True, worldSources=sources)
    if (not craft._matches(row, expected_row) or row.get('reason') is not None or not craft._ids(row.get('outputIds'), 1)
            or not craft._ids(prep['materials'] + prep['bags'] + [prep['book']] + [meta['id'] for meta in prep['toolMeta']]
                              + prep['baselineOutputIds'] + row.get('outputIds', []))):
        issues.append('Neat separate ALL paid/current/deferred shelf endpoints or prior output differ')
    if (set(receipt) != RECEIPT_KEYS | {'case'} or receipt.get('case') != CASE
            or not craft._matches(row, {key: receipt.get(key) for key in RECEIPT_KEYS})):
        issues.append('Neat separate ALL authority differs from the client receipt')
    trace = proof.get('nativeTrace')
    begins = trace.get('begins') if type(trace) is dict else None
    finishes = trace.get('finishes') if type(trace) is dict else None
    if (type(trace) is not dict or set(trace) != {'begins', 'finishes'} or type(begins) is not list or len(begins) != 2
            or type(finishes) is not list or len(finishes) != 2):
        issues.append('Neat separate ALL native singleton boundaries are missing or replayed')
    else:
        transactions = []
        for i, entry in enumerate(begins):
            wanted = dict(index=i+1, id=chosen[i], sourceIndex=i+1, done=host, rejected=False)
            if (type(entry) is not dict or set(entry) != set(wanted) | {'transaction'} or not craft._matches(entry, wanted)
                    or type(entry.get('transaction')) is not int or (entry['transaction'] == 0) != (not host)):
                issues.append('Neat separate ALL original singleton/Host Done transaction differs')
            transactions.append(entry.get('transaction') if type(entry) is dict else None)
            wanted_finish = dict(index=i+1, id=chosen[i], sourceIndex=i+1, inRoot=True, succeeded=True, remainingGroups=0, transactionAfter=0)
            if not craft._same(finishes[i], wanted_finish):
                issues.append('Neat separate ALL original singleton did not settle once at root')
        if proof.get('transactionAtCancel') != transactions[1] or host and transactions[0] == transactions[1]:
            issues.append('Neat separate ALL active Host transaction was reused or replaced')
    outcomes = row.get('outcomeTrace')
    if not host:
        if outcomes != [] or prep['playerId'] != 0:
            issues.append('Neat separate SP fixture claimed remote authority')
    elif type(outcomes) is not list or len(outcomes) != 2 or prep['playerId'] < 0:
        issues.append('Neat separate ALL first paid craft Host lifecycle missing')
    else:
        for entry, state in zip(outcomes, ('started', 'completed')):
            if (type(entry) is not dict or set(entry) != craft.STATE_KEYS
                    or not craft._matches(entry, dict(protocol=1, player=prep['playerId'], kind='ISHandcraftAction', state=state))
                    or type(entry.get('transaction')) is not int or not -128 <= entry['transaction'] <= 127 or entry['transaction'] == 0
                    or type(entry.get('token')) is not str
                    or not re.fullmatch(r'[0-9a-fA-F]{8}(?:-[0-9a-fA-F]{4}){3}-[0-9a-fA-F]{12}', entry['token'])):
                issues.append('Neat separate ALL first paid craft Host lifecycle identity differs')
        if all(type(entry) is dict for entry in outcomes) and any(outcomes[0].get(key) != outcomes[1].get(key) for key in craft.STATE_KEYS - {'state'}):
            issues.append('Neat separate ALL first paid craft Host lifecycle was replaced')
    return issues
