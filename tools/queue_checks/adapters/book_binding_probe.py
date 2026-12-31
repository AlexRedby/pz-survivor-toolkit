"""Validate the live binding probe independently of timing and functional verdicts."""
import json
import re


SITES = ('BC', 'Fridge', 'Class', 'ClassLifecycle', 'Carts', 'Radio', 'NativeHelpers', 'NativeLifecycle')
WORK = ('evaluateMove', 'evaluateCancel', 'previewMove', 'previewCancel', 'panelUpdate', 'observeActiveEdit')
SOURCES = ('transferSource', 'cartStatus')
ENVIRONMENT = ('exactTable', 'linkedHashMap', 'noRewrite', 'noMetatable', 'globalSelf', 'canonicalPairs',
               'canonicalIpairs', 'canonicalGetmetatable', 'debugDisabled')
COUNTS = ('factoryCalls', 'hits', 'fallbacks', 'eligible', 'environmentRejected', 'inputRejected')
BOUNDARY_KEYS = ('case', 'kind', 'mode', 'queueCount', 'current', 'currentNative', 'beforeTiming', 'readOnly')
MARKER = re.compile(r'\[BOOK_CONTROLS\] (NATIVE_BINDING_PROBE|ACTIVE_EDIT_OBSERVATION|PERFORMANCE|BOUNDARY) ([^\n]+)')


def _reference(value):
    if not isinstance(value, str) or not value:
        return None
    action = re.match(r'^([A-Za-z_]\w* 0x[0-9a-fA-F]+)', value)
    return action.group(1) if action else value


def _check_receipt(value, case, selection, boundary, performance):
    if not isinstance(value, dict) or set(value) != set(BOUNDARY_KEYS) | {
            'schema', 'scope', 'restored', 'environmentBefore', 'environmentAfter', 'factorySites', 'entrypoints'}:
        return ['Malformed disposable native binding probe receipt']
    if (type(value['schema']) is not int or value['schema'] != 2
            or value['scope'] != 'disposable-same-frame-native-checkers'
            or any(value[field] is not True for field in ('restored', 'readOnly', 'beforeTiming'))
            or value['case'] != case or value['kind'] != selection['kind'] or value['mode'] != selection['mode']):
        return ['Native binding scope, case, or restoration evidence differs']
    if (type(value['queueCount']) is not int or not 1 <= value['queueCount'] <= 32
            or not isinstance(boundary, dict) or not isinstance(boundary.get('queue'), list)
            or not isinstance(performance, dict) or performance.get('queueCount') != value['queueCount']
            or value['queueCount'] != len(boundary['queue'])
            or not _reference(value['current']) or _reference(value['current']) != _reference(boundary.get('reader'))
            or not _reference(value['currentNative']) or value['currentNative'] != boundary.get('native')):
        return ['Native binding probe does not match the natural progressed reader timing boundary']
    errors = []
    for key in ('environmentBefore', 'environmentAfter'):
        env = value[key]
        if not isinstance(env, dict) or set(env) != set(ENVIRONMENT) or any(v is not True for v in env.values()):
            errors.append(f'Strict native-table or environment eligibility differs ({key})')
    sites = value['factorySites']
    if not isinstance(sites, dict) or set(sites) != set(SITES) or any(v is not True for v in sites.values()):
        errors.append('Missing source-owned native binding factory sites')
        return errors
    scopes = value['entrypoints']
    if not isinstance(scopes, dict) or set(scopes) != set(WORK + SOURCES):
        return errors + ['Missing or unexpected native binding entrypoint counters']
    for name in WORK + SOURCES:
        group = scopes[name]
        if not isinstance(group, dict) or set(group) != set(SITES):
            errors.append(f'Missing or unexpected native binding sites ({name})')
            continue
        for site in SITES:
            count = group[site]
            keys = set(COUNTS)
            if site == 'NativeLifecycle':
                keys.add('transferStopFallbacks')
            if (not isinstance(count, dict) or set(count) != keys
                    or any(type(v) is not int or not 0 <= v <= 1_000_000 for v in count.values())
                    or count['hits'] + count['fallbacks'] != count['eligible'] + count['environmentRejected'] + count['inputRejected']
                    or count['hits'] > count['eligible'] or count['factoryCalls'] > count['hits'] + count['fallbacks']):
                errors.append(f'Inconsistent native checker counts ({name}/{site})')
            elif site == 'NativeLifecycle' and count['transferStopFallbacks'] > count['eligible'] - count['hits']:
                errors.append(f'Transfer stop difference lacks an eligible lifecycle fallback ({name})')
            elif site == 'Fridge' and any(count.values()):
                errors.append(f'Inactive fridge binding ran in the selected pack ({name})')
    return errors


def analyze(text, selection, cases):
    events = [(marker, json.loads(payload)) for marker, payload in MARKER.findall(text)]
    if any(not isinstance(value, dict) for _, value in events):
        return ['Malformed native binding probe log record'], {}
    receipts = [value for marker, value in events if marker == 'NATIVE_BINDING_PROBE']
    if selection.get('options', {}).get('native_binding_probe') is not True:
        return (['Unrequested native binding probe evidence'] if receipts else []), {}
    if [value.get('case') for value in receipts] != cases:
        return ['Native binding probe receipts missing, duplicated, foreign or reordered'], {}
    issues, observations = [], []
    for case, receipt in zip(cases, receipts):
        rows = [(marker, value) for marker, value in events if value.get('case') == case]
        expected = ['NATIVE_BINDING_PROBE'] + (['ACTIVE_EDIT_OBSERVATION'] if any(
            marker == 'ACTIVE_EDIT_OBSERVATION' for marker, _ in rows) else []) + ['PERFORMANCE', 'BOUNDARY']
        if [marker for marker, _ in rows] != expected:
            issues.append(case + ': Native checker probe must finish before the measured calls and gesture')
            continue
        timing, boundary = rows[-2][1], rows[-1][1]
        errors = _check_receipt(receipt, case, selection, boundary, timing)
        issues.extend(case + ': ' + error for error in errors)
        if errors:
            continue
        scopes = receipt['entrypoints']
        metrics = timing.get('metrics', [])
        for name in WORK + SOURCES:
            metric = next((m for m in metrics if isinstance(m, dict) and m.get('name') == name), {})
            observations.append(dict(case=case, entrypoint=name,
                workload='source-diagnostic' if name in SOURCES else 'natural-queue',
                timedDecision=metric.get('decisionClass'), sites=scopes[name]))
    def hits(site, work):
        return any(row['entrypoint'] in work and row['sites'][site]['hits'] > 0 for row in observations)
    evidence = dict(scope='untimed checker observation before the natural entrypoint bank',
                    assessment='not-assessed', observations=observations,
                    naturalHits=[site for site in SITES if hits(site, WORK)],
                    sourceDiagnosticHits=[site for site in SITES if hits(site, SOURCES)],
                    sitesWithoutHits=[site for site in SITES if not hits(site, WORK + SOURCES)])
    return issues, evidence
