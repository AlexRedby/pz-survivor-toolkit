"""Fresh, role-bound client readiness receipts and the fixture start barrier."""
import json
from pathlib import Path
import re
import time

from . import adapters
from .report import STAMP
from .world_loading import WorldLoadingProgress


PREFIX = '[QUEUE_PREFLIGHT] '
RELEASE = 'queue-preflight-release.txt'
SETUP = 'queue-preflight-setup.txt'
LUA_LOG = re.compile(r'^\s*LOG\s*:\s*Lua\b[^>\r\n]*>\s*')
DEFAULT_SETUP_TIMEOUT_SECONDS = 120


def setup_timeout(selection):
    value = selection.get('options', {}).get('fixture_setup_timeout_seconds', DEFAULT_SETUP_TIMEOUT_SECONDS)
    if type(value) is not int or value <= 0:
        raise ValueError('fixture_setup_timeout_seconds must be a positive integer')
    return value


def fail(execution, kind, role, phase, reason, **evidence):
    """Preserve the first setup failure, including when later cleanup also fails."""
    finding = dict(kind=kind, role=role, phase=phase, reason=str(reason))
    if evidence:
        finding['evidence'] = evidence
    execution.setdefault('setup_failure', finding)
    raise RuntimeError(str(reason))


def check_loading_deadline(execution, role, log_role, timeout, *, server=False):
    observed = execution['world_loading'][log_role]
    idle = observed['idle_seconds']
    if idle < timeout:
        return
    phase = observed['phase']
    label = 'Server' if server else 'Required client'
    reason = (f'{label} readiness deadline expired. Last observed loading phase: {phase or "none"}. '
              f'No loading progress for {idle:.1f}s.')
    fail(execution, 'server-readiness' if server else 'client-preflight', role,
         'readiness' if server else 'preflight', reason, deadline_exceeded=True,
         log_role=log_role, last_phase=phase, last_progress_at=observed['last_progress_at'],
         elapsed_seconds=observed['elapsed_seconds'], idle_seconds=idle, timeout_seconds=timeout)


class ClientPreflight:
    def __init__(self, root, runtime, selection, *, clock=None):
        self.root, self.runtime = Path(root), runtime
        config = runtime.get('fixture', {}).get('preflight')
        if (not isinstance(config, dict) or type(config.get('version')) is not int or config['version'] != 2
                or not isinstance(config.get('token'), str)
                or not re.fullmatch('[a-f0-9]{32}', config['token'])
                or config.get('roles') != adapters.roles(selection, False)
                or type(config.get('setup_timeout_seconds')) is not int
                or config['setup_timeout_seconds'] != setup_timeout(selection)):
            raise ValueError('Prepared client preflight barrier is missing or invalid; prepare a fresh snapshot')
        self.token, self.roles = config['token'], config['roles']
        self.selection = selection
        self.adapter = adapters.get(selection.get('suite'))
        rejoin_markers = getattr(self.adapter, 'preflight_rejoin', None)
        self.rejoin_markers = rejoin_markers(selection) if rejoin_markers else getattr(self.adapter, 'PREFLIGHT_REJOIN', {})
        self.setup_released, self.released = False, False
        self.clock = clock or time.monotonic
        self.setup_timeout_seconds = config['setup_timeout_seconds']
        self.loading = {}
        self.setup_at = self.gameplay_at = None
        self.run_timeout_seconds = None
        for role in self.roles:
            for name in (SETUP, RELEASE):
                path = self.release_path(role, name)
                if path.exists() or path.is_symlink():
                    raise ValueError('Prepared client preflight release already exists: ' + role)

    def release_path(self, role, name=RELEASE):
        cache = Path(self.runtime['roles'][role]['cache'])
        if (cache.resolve() != (self.root / role).resolve() or cache.is_symlink() or (cache / 'Lua').is_symlink()
                or not (cache / 'Lua').is_dir()):
            raise ValueError('Client preflight cache must belong to its run role: ' + role)
        return cache / 'Lua' / name

    def begin(self, timeout_seconds, *, host_server=False):
        """Start bounded readiness after launch; gameplay gets its own complete budget."""
        if self.loading:
            raise RuntimeError('Client readiness deadline already started')
        if type(timeout_seconds) is not int or timeout_seconds <= 0:
            raise ValueError('Client readiness/gameplay timeout must be a positive integer')
        self.run_timeout_seconds = timeout_seconds
        now = self.clock()
        self.loading = {role: WorldLoadingProgress('client', now) for role in self.roles}
        if host_server:
            self.loading['server'] = WorldLoadingProgress('server', now)

    def check(self, logs, execution, *, release=True):
        ready, setup, started = {}, {}, {}
        execution['preflight'] = {'required_roles': self.roles, 'ready': ready, 'fixture_setup': setup,
                                  'setup_started': started, 'setup_released': self.setup_released, 'released': self.released}
        # Inspect all roles before granting any release. Failure always wins over
        # a successful receipt or fixture completion in the same log snapshot.
        for role in self.roles:
            complete = logs.get(role, '').rsplit('\n', 1)[0].splitlines() if '\n' in logs.get(role, '') else []
            markers = self.rejoin_markers.get(role)
            exited = False
            rejoin = None
            for number, raw in enumerate(complete, 1):
                line = LUA_LOG.sub('', STAMP.sub('', raw))
                # An explicit menu reconnect reloads Lua in the same process. Keep the original
                # barrier and gameplay deadline, and validate the new receipts separately.
                if markers and line in markers:
                    if (not self.released or role not in setup or role not in started
                            or rejoin is not None or line != (markers[1] if exited else markers[0])):
                        fail(execution, 'preflight-protocol', role, 'preflight', 'Unexpected fixture reconnect', line=number)
                    if exited:
                        rejoin = {}
                        execution['preflight'].setdefault('rejoin', {})[role] = rejoin
                    exited = True
                    continue
                if not line.startswith(PREFIX):
                    # Historical release preflight failures remain fatal even
                    # if a fixture prints completion later in the same dispatch.
                    if '[QUEUE_TEST] FAIL release preflight ' in line:
                        fail(execution, 'client-preflight', role, 'preflight',
                             line.split('[QUEUE_TEST] FAIL release preflight ', 1)[1], line=number)
                    continue
                try:
                    row = json.loads(line[len(PREFIX):])
                except (ValueError, TypeError):
                    fail(execution, 'preflight-protocol', role, 'preflight', 'Malformed client preflight receipt', line=number)
                if (not isinstance(row, dict) or row.get('token') != self.token
                        or row.get('role') != role or row.get('event') not in ('ready', 'setup-started', 'setup-ready', 'failed')):
                    fail(execution, 'preflight-protocol', role, 'preflight', 'Mismatched client preflight receipt', line=number)
                if row['event'] == 'failed':
                    if row.get('phase') not in ('preflight', 'fixture-setup') or not isinstance(row.get('reason'), str) or not row['reason'].strip():
                        fail(execution, 'preflight-protocol', role, 'preflight', 'Invalid client preflight failure', line=number)
                    fail(execution, 'client-preflight' if row['phase'] == 'preflight' else 'fixture-setup', role,
                         row['phase'], row['reason'], line=number)
                if row['event'] == 'setup-started' and (
                        'paused' not in row or row['paused'] is not None and type(row['paused']) is not bool):
                    fail(execution, 'preflight-protocol', role, 'fixture-setup', 'Invalid fixture setup-started receipt', line=number)
                if rejoin is not None:
                    sequence = ('ready', 'setup-started', 'setup-ready')
                    if len(rejoin) == len(sequence) or row['event'] != sequence[len(rejoin)]:
                        fail(execution, 'preflight-protocol', role, 'preflight', 'Invalid reconnect receipt order', line=number)
                    rejoin[row['event']] = {'line': number}
                    if row['event'] == 'setup-started':
                        rejoin[row['event']]['paused'] = row['paused']
                    continue
                if row['event'] == 'setup-started':
                    if role not in ready or not self.setup_released or role in started:
                        fail(execution, 'preflight-protocol', role, 'fixture-setup', 'Invalid fixture setup-started receipt', line=number)
                    started[role] = {'line': number, 'paused': row['paused']}
                elif row['event'] == 'setup-ready':
                    if role not in ready or not self.setup_released:
                        fail(execution, 'preflight-protocol', role, 'fixture-setup', 'Fixture setup preceded required preflights', line=number)
                    setup[role] = {'line': number}
                else:
                    ready[role] = {'line': number}
            if (markers and (rejoin is None or 'setup-ready' not in rejoin)
                    and self.adapter.complete(self.selection, role, logs.get(role, ''))):
                fail(execution, 'preflight-protocol', role, 'fixture-setup', 'Incomplete guest reconnect')
        if release:
            self.check_deadline(execution, logs, ready)
        if release and not self.setup_released and len(ready) == len(self.roles):
            self.grant(SETUP)
            self.setup_at = self.clock()
            self.setup_released = True
            execution['preflight']['setup_released'] = True
        if release and not self.released and len(setup) == len(self.roles):
            self.grant(RELEASE)
            self.gameplay_at = self.clock()
            self.released = True
            execution['preflight']['released'] = True
        now = self.clock()
        execution['preflight']['timing'] = dict(
            setup_timeout_seconds=self.setup_timeout_seconds,
            setup_elapsed_seconds=None if self.setup_at is None else (self.gameplay_at if self.released else now) - self.setup_at,
            gameplay_elapsed_seconds=None if self.gameplay_at is None else now - self.gameplay_at)
        return self.released

    def check_deadline(self, execution, logs, ready):
        now = self.clock()
        if self.released:
            if self.run_timeout_seconds is not None and now - self.gameplay_at >= self.run_timeout_seconds:
                raise RuntimeError('Bounded native gameplay deadline expired')
        elif self.setup_released:
            elapsed = now - self.setup_at
            if elapsed >= self.setup_timeout_seconds:
                barrier = execution.get('preflight', {})
                missing = [role for role in self.roles if role not in barrier.get('fixture_setup', {})]
                fail(execution, 'fixture-setup', (missing or self.roles)[0], 'fixture-setup',
                     'Fixture setup deadline expired', deadline_exceeded=True,
                     elapsed_seconds=elapsed, timeout_seconds=self.setup_timeout_seconds,
                     pending_roles=missing, setup_started=barrier.get('setup_started', {}))
        elif self.loading:
            observations = execution.setdefault('world_loading', {})
            for role, tracker in self.loading.items():
                if role in logs:
                    tracker.observe(logs[role], now)
                observations[role] = tracker.evidence(now)
            for role in self.roles:
                if role in ready:
                    continue
                log_role = role
                # Windows waits for the owner's preflight while its proven child loads.
                if (role == 'client1' and 'server' in self.loading and 'server' in logs
                        and observations['server']['idle_seconds'] < observations[role]['idle_seconds']):
                    log_role = 'server'
                check_loading_deadline(execution, role, log_role, self.run_timeout_seconds)

    def grant(self, name):
        # The Lua readers require the complete token line. Atomic rename
        # prevents observation of a partial grant while native callbacks run.
        for role in self.roles:
            target = self.release_path(role, name)
            temporary = target.with_suffix('.tmp')
            if target.exists() or target.is_symlink():
                raise RuntimeError('Client preflight grant appeared before runner release: ' + role)
            with temporary.open('x', encoding='utf-8') as stream:
                stream.write(self.token + '\n')
            temporary.replace(target)

    def pending(self):
        return not self.released

    def record_exception(self, execution, error):
        if not self.pending() or isinstance(error, KeyboardInterrupt) or execution.get('fixture_load_error'):
            return
        phase = 'fixture-setup' if self.setup_released else 'readiness'
        receipts = execution.get('preflight', {}).get('fixture_setup' if self.setup_released else 'ready', {})
        role = next((role for role in self.roles if role not in receipts), self.roles[0])
        execution.setdefault('setup_failure', {'kind': 'fixture-setup' if self.setup_released else 'native-readiness',
                                              'role': role, 'phase': phase, 'reason': str(error)})
