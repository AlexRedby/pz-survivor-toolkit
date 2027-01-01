"""Bind borrowed-return equipment measurements to the unchanged live action trajectory."""
import json
import re
from statistics import median


MARKERS = re.compile(r'\[BOOK_CONTROLS\] (EQUIPMENT_PROFILE|PERFORMANCE|BOUNDARY) ([^\n]+)')
FRAME_SOURCE = '5262c43f69d463803a0dc1605e4e0edb8a6ae4d768b62c58feaab141a1c3c890'
ENTRYPOINTS = ('evaluateMove', 'previewMove')
ROLES = dict(policyInspect='ActionQueuePolicy.lua', definitionsInspect='ActionQueueDefinitions.lua',
             matchesNative='ActionQueuePolicy.lua', executionInspect='ActionQueueExecution.lua',
             capacityDeferred='ActionQueueExecution.lua', returnExecutionSupported='ActionQueueSettlement.lua',
             cartInvolvement='ActionQueueCarts.lua', compatTransferPerform='ActionQueueCompat.lua')
# The selected 42.23 pack exposes these outer callbacks after SaucedCarts' OnGameStart hooks.
PRODUCERS = dict(
    equip=dict(source='ISInventoryPaneContextMenu.lua', mod='CleanUI'),
    read=dict(source='ActionQueueOperations.lua', mod='PZSurvivorToolkit'),
    transfer=dict(source='TransferRestrictions.lua', mod='SaucedCarts'),
    transferPerform=dict(source='VisualUpdateQueue.lua', mod='SaucedCarts'),
    cleanPane=dict(source='ISInventoryPane.lua', mod='CleanUI'),
)
DECISION = {'allowed', 'reason', 'to', 'first', 'last', 'preempt', 'demote'}


def _reference(value):
    if not isinstance(value, str) or not value:
        return None
    action = re.match(r'^([A-Za-z_]\w* 0x[0-9a-fA-F]+)', value)
    return action.group(1) if action else value


def _count(value):
    return type(value) is int and 0 <= value <= 1_000_000


def _milliseconds(value):
    return type(value) in (int, float) and 0 <= value < 1_000_000


def _timing(value):
    if (type(value) is not dict or set(value) != {'decision', 'samples'}
            or type(value['decision']) is not dict or set(value['decision']) != DECISION):
        return None
    decision, samples = value['decision'], value['samples']
    allowed = decision['allowed']
    if (type(allowed) is not bool or allowed != (decision['reason'] is False)
            or not allowed and (not isinstance(decision['reason'], str) or not decision['reason'])
            or any(type(decision[field]) is not bool for field in ('preempt', 'demote'))
            or any(decision[field] is not False and (not _count(decision[field]) or decision[field] < 1)
                   for field in ('to', 'first', 'last'))
            or type(samples) is not list or len(samples) != 20):
        return None
    elapsed, allocations, cpu_times = [], [], []
    for sample in samples:
        if type(sample) is not dict or set(sample) != {'elapsedMs', 'allocatedBytes', 'cpuMs'}:
            return None
        time, allocation, cpu = sample['elapsedMs'], sample['allocatedBytes'], sample['cpuMs']
        if (not _milliseconds(time) or (cpu is not False and not _milliseconds(cpu))
                or (allocation is not False and (type(allocation) is not int or allocation < 0))):
            return None
        elapsed.append(time)
        if allocation is not False:
            allocations.append(allocation)
        if cpu is not False:
            cpu_times.append(cpu)
    if any(values and len(values) != len(samples) for values in (allocations, cpu_times)):
        return None
    return dict(decision=decision, medianMs=median(elapsed), allocatedMedianBytes=median(allocations) if allocations else None,
                cpuMedianMs=median(cpu_times) if cpu_times else None)


def _match_trajectory(receipt, row):
    boundary, ids, records = row.get('boundary', {}), row.get('ids', {}), row.get('records', [])
    if not isinstance(boundary.get('queue'), list) or len(boundary['queue']) < 3 or type(records) is not list:
        return False
    by_sequence = {entry.get('sequence'): entry for entry in records}
    pickup = by_sequence.get(receipt['pickupSequence'], {})
    returned = by_sequence.get(receipt['returnSequence'], {})
    equip = by_sequence.get(receipt['equipSequence'], {})
    return (receipt['itemId'] == ids.get('front', {}).get('id') and receipt['source'] == ids.get('source')
            and receipt['queueCount'] == len(boundary['queue'])
            and _reference(receipt['current']) == _reference(boundary.get('reader'))
            and receipt['currentNative'] == boundary.get('native')
            and pickup.get('role') == 'pickup' and pickup.get('item') == receipt['itemId']
            and type(pickup.get('performedAt')) is int and pickup['performedAt'] <= boundary.get('at', 0)
            and returned.get('role') == 'return' and returned.get('item') == receipt['itemId']
            and _reference(returned.get('actionRef')) == _reference(receipt['returned'])
            and equip.get('role') == 'equip' and equip.get('item') == ids.get('pen', {}).get('id')
            and _reference(equip.get('actionRef')) == _reference(receipt['equip'])
            and all(entry.get('sequence') == sequence and entry.get('nativeRef') is False
                    for entry, sequence in zip(boundary['queue'][1:3], (receipt['returnSequence'], receipt['equipSequence']))))


def _validate(receipt, row, selection):
    expected = dict(schema=2, scope='live-borrowed-return-equipment-decision', kind=selection['kind'], mode=selection['mode'],
        readOnly=True, trajectoryUnchanged=True, observerRestoredBeforeTiming=True, timer='System.nanoTime',
        allocationScope='current-jvm-thread-lua-invocation', cpuTimer='ThreadMXBean.getCurrentThreadCpuTime',
        cpuScope='current-jvm-thread-lua-invocation', warmup=3, measuredSamples=20, assessment='not-assessed')
    if (set(receipt) != set(expected) | {'case', 'current', 'currentNative', 'equip', 'returned', 'pickupSequence',
            'returnSequence', 'equipSequence', 'itemId', 'queueCount', 'source', 'loan', 'sourceEvidence', 'trace', 'timing'}
            or any(type(receipt.get(k)) is not type(v) or receipt[k] != v for k, v in expected.items())
            or any(not _count(receipt[key]) or receipt[key] == 0 for key in ('pickupSequence', 'returnSequence', 'equipSequence', 'queueCount'))
            or any(not _reference(receipt[key]) for key in ('current', 'currentNative', 'equip', 'returned'))
            or not _match_trajectory(receipt, row)):
        return ['Equipment profile does not match the live native pickup/reader/return/equip trajectory'], {}
    enabled = selection['mode'] == 'toolkit'
    expected_loan = dict(id=receipt['itemId'], fullType=row['ids']['front']['type'], state='active', sourceExact=True,
                         destinationExact=True, earnedPreparation=True)
    loan = receipt['loan']
    if (enabled and (type(loan) is not dict or set(loan) != set(expected_loan) | {'plannedReturnExact'}
            or type(loan['plannedReturnExact']) is not bool
            or any(type(loan[k]) is not type(value) or loan[k] != value for k, value in expected_loan.items()))
            or not enabled and loan is not False):
        return ['Equipment profile private earned borrowing evidence differs'], {}
    exact_sources = dict(cleanUI=True, betterContainers=True, carts=True, legacyFridge=False,
                         nativeReturn=True, returnType='ISInventoryTransferAction')
    if (type(receipt['sourceEvidence']) is not dict or set(receipt['sourceEvidence']) != set(exact_sources)
            or any(type(receipt['sourceEvidence'][k]) is not type(v) or receipt['sourceEvidence'][k] != v for k, v in exact_sources.items())):
        return ['Equipment profile selected source adoption differs'], {}
    trace = receipt['trace']
    if (type(trace) is not dict or set(trace) != {'restored', 'scope', 'frameSource', 'roles', 'producers', 'counts'}
            or trace['scope'] != 'disposable-native-lua-frame-entry' or trace['restored'] is not True
            or trace['frameSource'] != FRAME_SOURCE
            or trace['roles'] != {name: dict(source=filename, mod='PZSurvivorToolkit') for name, filename in ROLES.items()}):
        return ['Equipment profile frame restoration or source-owned role bindings differ'], {}
    if trace['producers'] != PRODUCERS:
        return ['Equipment profile active callback provenance differs'], {}
    scopes, timing = trace['counts'], receipt['timing']
    if (type(scopes) is not dict or set(scopes) != set(ENTRYPOINTS)
            or type(timing) is not dict or set(timing) != set(ENTRYPOINTS)):
        return ['Missing exact authoritative/advisory equipment measurements'], {}
    issues, results = [], {}
    metrics = {m['name']: m for m in row.get('performance', {}).get('metrics', [])}
    for name in ENTRYPOINTS:
        call = scopes[name]
        if (type(call) is not dict or set(call) != {'roles', 'sources'} or type(call['roles']) is not dict
                or set(call['roles']) != set(ROLES) or any(not _count(v) for v in call['roles'].values())
                or type(call['sources']) is not dict or not call['sources'] or any(not _count(v) or v == 0 for v in call['sources'].values())):
            issues.append(f'Malformed actual Lua call counts ({name})')
            continue
        measured = _timing(timing[name])
        if not measured:
            issues.append(f'Malformed or incomplete clean equipment samples ({name})')
            continue
        normal = metrics.get(name, {}).get('firstDecision', {})
        if any(measured['decision'][key] != normal.get(key) for key in ('allowed', 'reason')):
            issues.append(f'Clean equipment timing differs from the original natural bank ({name})')
            continue
        count = call['roles']
        # A permitted no-op or a move behind the reader measures a different path.
        if enabled and (measured['decision'] != dict(allowed=True, reason=False, first=3, last=3, to=1, preempt=True, demote=False)
                        or not count['executionInspect'] or not count['capacityDeferred'] or count['returnExecutionSupported'] < 2):
            issues.append(f'Expected the pending equipment move before reading and both live private eligibility observations ({name})')
            continue
        # A legacy move can have the same verdict and loan checks while
        # skipping both the hand event proof and the projected edit.
        if (enabled and selection['kind'] == 'sp'
                and not {'ActionQueueHandEvents.lua', 'ActionQueueEditModel.lua'} <= call['sources'].keys()):
            issues.append(f'Missing single-player hand event checks or equipment projection ({name})')
            continue
        if not enabled and (measured['decision'] != dict(allowed=False, reason='unavailable', first=False, last=False,
                                                        to=False, preempt=False, demote=False)
                            or count['executionInspect'] or count['capacityDeferred'] or count['returnExecutionSupported']):
            issues.append(f'Queue-off equipment decision exceeded its disabled scope ({name})')
            continue
        results[name] = dict(measured, counts=call)
    if len({result['cpuMedianMs'] is None for result in results.values()}) > 1:
        return issues + ['Incomplete calling-thread CPU samples across equipment entry points'], {}
    return issues, results


def analyze(text, selection, rows):
    events = [(marker, json.loads(payload)) for marker, payload in MARKERS.findall(text)]
    if any(type(value) is not dict for _, value in events):
        return ['Malformed equipment profile log record'], {}
    receipts = [value for marker, value in events if marker == 'EQUIPMENT_PROFILE']
    if selection.get('options', {}).get('equipment_loan_profile') is not True:
        return (['Unrequested live equipment profile'] if receipts else []), {}
    if [value.get('case') for value in receipts] != selection.get('cases'):
        return ['Missing, duplicate, foreign or reordered live equipment profiles'], {}
    issues, evidence = [], []
    for receipt in receipts:
        case = receipt['case']
        markers = [marker for marker, value in events if value.get('case') == case]
        row = next((value for value in rows if value.get('id') == case), {})
        if markers != ['EQUIPMENT_PROFILE', 'PERFORMANCE', 'BOUNDARY']:
            issues.append(f'{case}: Equipment trace and clean samples must precede the natural bank and real gesture')
            continue
        errors, summary = _validate(receipt, row, selection)
        issues.extend(case + ': ' + error for error in errors)
        evidence.append(dict(receipt=receipt, observations=summary))
    return issues, dict(assessment='not-assessed', measurementScope='live-equipment-decision-with-earned-return', cases=evidence)
