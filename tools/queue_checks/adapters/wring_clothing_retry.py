"""Select a fresh wring suffix after a sealed, classified gameplay failure."""
import json
from pathlib import Path

from .. import adapters, placement, provenance, report
from ..case_stages import CaseStages, GameplayFailure
from . import wring_clothing

# Only this explicit client verdict can constrain the failure to its own case.
# Exceptions, timeouts, missing receipts and infrastructure failures are not verdicts.
CASE = 'wear-swap'
REASON = 'native Wear/front boundary elapsed before freshness permission'
VERDICT = 'wear-window-elapsed'


def _require(condition, detail):
    if not condition:
        raise ValueError('Cannot reuse wring cases. ' + detail)


def _selection(value):
    wring_clothing.validate(value)
    _require(value['suite'] == 'wring-clothing' and value['expected_checks'] == len(value['cases']) + 2,
             'Expected the original wring case selection.')
    return dict(value, ports='<automatic-endpoint>') if value.get('ports_auto') else value


def _check_execution(value, roles):
    execution, audit = value['execution'], value['runtime']
    _require(value['provenance']['verified'] is True and value['status'] == 'failed'
             and execution['status'] == 'failed' and execution.get('interrupted') is False
             and execution.get('peer_disconnected') is False and execution.get('error') == REASON
             and execution.get('gameplay_failure') == REASON and not execution.get('cleanup_errors')
             and not execution.get('setup_failure') and not value.get('setup_failure')
             and execution.get('desktop', {}).get('incidents') == []
             and value['execution_issues'] == ['Execution is not completed', 'Case stage failure: ' + REASON],
             'The failure was not isolated to the expected gameplay stage.')
    ready = execution['preflight']
    _require(ready.get('required_roles') == ['client1'] and ready.get('released') is True
             and ready.get('setup_released') is True and all(set(ready[key]) == {'client1'}
             for key in ('ready', 'setup_started', 'fixture_setup')), 'Incomplete fixture startup.')
    lines = [ready[key]['client1'].get('line') for key in ('ready', 'setup_started', 'fixture_setup')]
    _require(all(type(line) is int for line in lines) and 0 < lines[0] < lines[1] < lines[2],
             'Startup markers are missing or out of order.')
    if 'server' in roles:
        server, save = execution['processes']['server'], execution.get('host_save', {})
        _require(save.get('pid') == server['pid'] and type(save.get('exit_code')) is int
                 and type(server.get('exit_code')) is int and save['exit_code'] == server['exit_code'] == 0,
                 'The owned Host child did not save and stop cleanly.')
    _require(audit['status'] == 'clean' and audit['microphone'] is False
             and set(audit['roles']) == set(roles) and all(row['available'] is True for row in audit['roles'].values()),
             'The runtime logs must be available and clean.')


def _failure_window(selection, logs, receipts):
    setup, play, failed = (row['line'] for row in receipts[-3:])
    evidence = {}
    authority = 'server' if selection['kind'] == 'mp' else 'client1'
    required = dict(CLIENT_PLACEMENT='client1', PREPARED=authority, WEAR_BASELINE=authority,
                    FAILED_STATE='client1', verdict='client1')

    def observe(role, line, name, row):
        _require(name in required and name not in evidence and required[name] == role,
                 'Unexpected or duplicate ' + name + ' on ' + role)
        evidence[name] = (line, row)

    for role, log in logs.items():
        _require('[QUEUE_TEST] FAIL ' not in log, 'Conflicting failure on ' + role)
        for line, raw in enumerate(log.splitlines(), 1):
            for event in report.events(raw):
                _require(event['event'] != 'error', 'Fixture error on ' + role)
                if event['event'] == 'case' and event.get('id') == CASE:
                    observe(role, line, 'verdict', event)
            if wring_clothing.PREFIX not in raw:
                continue
            name, _, data = raw.partition(wring_clothing.PREFIX)[2].partition(' ')
            if name in ('ADAPTER', 'PREPARED_WAIT', 'HOST_WITNESS'):
                continue
            row = json.loads(data)
            if name == 'FAILED_STATE' or row.get('case') == CASE:
                observe(role, line, name, row)
    _require(evidence.keys() == required.keys(), 'Missing Wear setup or failure evidence.')
    local, prepared, baseline, state, verdict = (evidence[name] for name in required)
    ids, before = prepared[1], baseline[1]
    placement.validate(local[1]['proof'], ids['origin'], 'local', centered=True)
    placement.validate(ids['placementProof'], ids['origin'], 'replica' if authority == 'server' else 'local', centered=True)
    _require(ids.get('wearSwap') is True and ids.get('nativeWearSetup') is True and ids['mode'] == selection['mode']
             and ids['source'] == before['source'] == dict(kind=CASE, bag=False, world=False)
             and set(before['items']) == set(ids['items']) == {'front', 'target', 'tail', 'incoming', 'displaced'}
             and all(item['id'] == ids['items'][name]['id'] and item['type'] == ids['items'][name]['type']
                     and item['worn'] is (name in ('target', 'displaced')) for name, item in before['items'].items()),
             'The failed case was not set up with the expected garments.')
    expected = dict(suite='wring-clothing', event='case', actor='client1', id=CASE, status='failed',
                    kind=selection['kind'], mode=selection['mode'], phase='swap-front', reason=REASON, verdict=VERDICT)
    # Client and Host child have distinct line clocks. Compare positions only within one log.
    _require(setup < local[0] < play < state[0] < verdict[0] < failed
             and prepared[0] < baseline[0] and (authority == 'server' or local[0] < prepared[0] < baseline[0] < play)
             and state[1].get('phase') == 'swap-front' and state[1].get('reason') == REASON
             and state[1].get('state', {}).get('case') == CASE and verdict[1] == expected,
             'Missing or conflicting gameplay verdict.')


def _prefix(value, runtime, logs):
    selection = value['selection']
    cases = selection['cases']
    _require(CASE in cases and cases[0] != CASE, 'There is no eligible prefix.')
    start = cases.index(CASE)
    previous = cases[:start]
    tracker = CaseStages(runtime, selection)
    _require(tracker.enabled, 'This capture predates independent cleanup receipts.')
    checked = {}
    try:
        tracker.check(logs, checked, final=True)
    except GameplayFailure as error:
        _require(str(error) == REASON and not checked.get('setup_failure'), 'The stage audit failed.')
    else:
        raise ValueError('Missing terminal gameplay failure')
    stages = checked['case_stages']
    terminal = stages['receipts']['client1'][-1]
    _require(stages == value['execution']['case_stages'] and terminal['case'] == CASE
             and terminal['stage'] == 'gameplay' and terminal['status'] == 'failed',
             'The sealed and observed failure boundaries differ.')
    _failure_window(selection, logs, stages['receipts']['client1'])
    functional = value['functional']
    _require(functional['status'] == 'failed' and functional['issues'] == [
        'Missing completion marker; wring session remains failed',
        'Uncompleted wring cases remain unverified', 'Wring fixture error event',
        'Case has no complete native evidence: ' + REASON,
        *['Case has no complete native evidence'] * (len(cases) - start - 1),
        'client1: failed scenarios'], 'Other functional failures also occurred.')
    prefix = functional['evidence']['completedPrefix']
    _require(prefix['cases'] == previous and prefix['uncompletedCases'] == cases[start:]
             and [boundary['case'] for boundary in prefix['boundaries']] == previous
             and [(row['actor'], row['case'], row['status']) for row in value['coverage']] ==
                 [('client1', case, 'passed' if i < start else 'failed') for i, case in enumerate(cases)],
             'The validated prefix is not contiguous.')
    for ordinal, boundary in enumerate(prefix['boundaries'], 1):
        disposal = boundary.get('disposal', {})
        _require(boundary.get('queueIdle') is True and boundary.get('authorityVerified') is True
                 and disposal.get('token') == tracker.token and disposal.get('ordinal') == ordinal
                 and disposal.get('blocked') is False,
                 'Missing run-bound disposal or a blocked return remained.')
    return previous


def _normalized_inputs(inputs, cases):
    selected = inputs['selection']
    _require(selected['cases'] == cases and selected['expected_checks'] == len(cases) + 2,
             'Unexpected case selection in the prepared settings.')
    # The native fingerprint already canonicalizes automatic endpoint ports.
    # Compare every other input, including the derived mod and game manifests.
    comparable = dict(inputs, selection={k: v for k, v in selected.items() if k not in ('cases', 'expected_checks')})
    return json.dumps(comparable, sort_keys=True, allow_nan=False)


class Retry:
    def __init__(self, path, catalog):
        self.root = Path(path).resolve()
        self.catalog = catalog

    def select(self, requested, output):
        root = self.root
        _require(not output.is_relative_to(root), 'Use a fresh output outside the original run.')
        _require(requested.get('suite') == 'wring-clothing', 'Only wring-clothing supports this retry.')
        _require(not provenance.observation_issues(root), 'The original observations are unsealed or changed.')
        self.seal = provenance.digest(root / provenance.EXECUTION_SEAL)
        original = report.read_json(root / 'selection.json')
        _require(json.dumps(_selection(requested), sort_keys=True) == json.dumps(_selection(original), sort_keys=True), 'Repeat the full original selection and options.')
        value = report.build_report(root, self.catalog)
        _require(value['selection'] == original, 'The original case selection changed during verification.')
        roles = adapters.roles(original)
        _check_execution(value, roles)
        logs = {role: (root / (role + '-launch.log')).read_text(errors='replace') for role in roles}
        runtime = report.read_json(root / 'runtime.json')
        self.prefix = _prefix(value, runtime, logs)
        self.environment = {key: runtime[key] for key in ('project', 'game', 'game_version', 'jdk')}
        self.sources = report.read_json(root / 'source-manifest.json')
        _require(self.sources and provenance.SOURCE_ROLES in report.read_json(root / 'snapshot-hashes.json')
                 and (root / provenance.SOURCE_ROLES).is_file()
                 and not provenance.prepared_runtime_symlink_issues(root),
                 'Current source and verifier inputs are required.')
        self.inputs = _normalized_inputs(report.read_json(root / 'settings-fingerprint.json')['inputs'], original['cases'])
        self.remaining = original['cases'][len(self.prefix):]
        selection = dict(requested, cases=self.remaining, expected_checks=len(self.remaining) + 2)
        wring_clothing.validate(selection)
        return selection

    def confirm(self, runtime, sources, inputs):
        # Called before writing snapshot-hashes. A rejected candidate cannot be resumed.
        _require(all(runtime[key] == v for key, v in self.environment.items()) and self.sources == sources
                 and self.inputs == _normalized_inputs(inputs, self.remaining),
                 'Pack, settings, game or source inputs changed.')
        _require(provenance.digest(self.root / provenance.EXECUTION_SEAL) == self.seal
                 and not provenance.observation_issues(self.root)
                 and not report.verify_manifest(self.root, 'snapshot-hashes.json'),
                 'The original run changed during preparation.')
        return dict(original=str(self.root), execution_seal=self.seal, verified_prefix=self.prefix,
                    cases=self.remaining, original_status='failed')
