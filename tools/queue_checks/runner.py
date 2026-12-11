"""One guarded native game lifecycle; only processes created here are stopped."""
from optimizer_profile import client_classpath
import os
from pathlib import Path
import re
import signal
import subprocess
import sys
import time

from .report import events, execution_issues, read_json, verify_manifest, write_json
from . import adapters, admission, pack, worlds, coop, desktop, glfw, provenance, setup_diagnostics, progress
from .native import font_preload, mode_mod_options
from .fixture_errors import FixtureLoadMonitor, check_fixture_loading
from .preflight import ClientPreflight, check_loading_deadline, fail as setup_failure
from .world_loading import WorldLoadingProgress
from .case_stages import CaseStages, GameplayFailure


LOCK = Path("/tmp/pz-queue-native-launch.lock")
INHERITED_ENV_EXCLUSIONS = ('JAVA_TOOL_OPTIONS', 'JDK_JAVA_OPTIONS', '_JAVA_OPTIONS', 'PZ_CART_INVENTORY_EQUIP', 'PZ_CART_TIMELINE', 'PZ_CART_TIME_ALIGNMENT', 'PZ_CART_LEASE_CONTROL', 'PZ_CART_LEASE_LIFETIME', 'PZ_CART_ACTION_ADMISSION', 'PZ_CART_OBSERVER_ASSOCIATION', 'PZ_CART_ACTION_INVALIDATION', 'PZ_CART_SPEED_PARITY')


def _live_stages(stages, logs, execution, preflight, processes, guard, window_action):
    try:
        stages.check(logs, execution)
    except GameplayFailure as failure:
        # A log found after a crash, isolation failure or during final teardown
        # cannot establish that the gameplay verdict actually stopped the run.
        if not preflight.pending() and all(process.poll() is None for process in processes.values()):
            for role in stages.roles:
                window_action(role, 'check')
            if guard.poll() is None and all(process.poll() is None for process in processes.values()):
                execution['gameplay_failure'] = str(failure)
        raise


def _fixture_environment(selection, role, cache, extra_env):
    """Admit adapter-owned values independently of the staged runtime dictionary."""
    # These three historical baseline inputs also work with synthetic health
    # fixtures. Keep that compatibility separate from suite-specific admission.
    paths = {'PZ_CART_RUNTIME_FILE', 'PZ_CART_COMMAND_FILE'}
    adapter = adapters.get(selection.get('suite'))
    resolver = getattr(adapter, 'environment', None)
    expected = resolver(selection, role, cache) if resolver else {}
    if set(extra_env) - (paths | {'PZ_CART_TEST_PAD'} | expected.keys()):
        raise ValueError('Invalid fixture-owned client environment')
    for name, value in extra_env.items():
        valid = isinstance(value, str)
        if name in paths:
            valid = valid and Path(value).is_absolute()
        elif name == 'PZ_CART_TEST_PAD':
            valid = valid and value in ('true', 'false')
        else:
            allowed = expected[name]
            # Adapter-owned cache values are Paths; diagnostic flags are exact
            # strings. Admission never derives permission from extra_env itself.
            valid = valid and value == str(allowed) and (not isinstance(allowed, Path) or Path(value).is_absolute())
        if not valid or name in ('JAVA_TOOL_OPTIONS', 'JDK_JAVA_OPTIONS', '_JAVA_OPTIONS'):
            raise ValueError('Invalid fixture-owned client environment')
    environment = {key: value for key, value in os.environ.items() if key not in INHERITED_ENV_EXCLUSIONS}
    environment.update(extra_env)
    return environment


def stop(process, owned_host_group=False):
    if process.poll() is not None and not owned_host_group:
        return
    try:
        os.killpg(process.pid, signal.SIGTERM)
    except ProcessLookupError:
        pass  # The child may exit between poll and kill; still reap it.
    try:
        process.wait(timeout=10)
    except subprocess.TimeoutExpired:
        try:
            os.killpg(process.pid, signal.SIGKILL)
        except ProcessLookupError:
            pass
        process.wait(timeout=10)
    if owned_host_group:
        # The client may exit before a TERM-resistant CoopServer in its original group.
        deadline = time.monotonic() + 5
        while True:
            try:
                os.killpg(process.pid, 0)
            except ProcessLookupError:
                break
            if time.monotonic() >= deadline:
                try:
                    os.killpg(process.pid, signal.SIGKILL)
                except ProcessLookupError:
                    pass
                break
            time.sleep(0.1)


def _verify_initial_settings(root, selection, runtime):
    manifest = root / 'initial-settings.json'
    if manifest.is_symlink() or not manifest.is_file():
        raise ValueError('Prepared initial settings are missing or symlinked')
    expected = read_json(manifest)
    roles = adapters.roles(selection)
    required = {role + '/options.ini' for role in roles}
    if selection['kind'] == 'mp':
        name = runtime.get('server_name')
        if not isinstance(name, str) or not re.fullmatch('[A-Za-z0-9_.-]+', name) or name in ('.', '..'):
            raise ValueError('Invalid prepared server name')
        required.update('server/Server/' + name + suffix for suffix in ('.ini', '_SandboxVars.lua'))
        if coop.enabled(selection):
            required.update('client1/Server/' + name + suffix for suffix in ('.ini', '_SandboxVars.lua'))
    mode_settings = mode_mod_options(selection)
    required.update(mode_settings)
    if not isinstance(expected, dict) or not required <= expected.keys():
        raise ValueError('Prepared initial settings are missing or invalid')
    if any(expected[name] != text for name, text in mode_settings.items()):
        raise ValueError('Prepared mod options differ from the selected mode')
    for name, text in expected.items():
        if not isinstance(name, str) or not isinstance(text, str):
            raise ValueError('Invalid prepared initial settings entry')
        path = Path(name)
        if path.is_absolute() or '..' in path.parts or path.as_posix() != name or not (
                name in required or selection['kind'] == 'mp' and len(path.parts) == 3 and path.parts[:2] in (
                    [('server', 'Server'), ('client1', 'Server')] if coop.enabled(selection) else [('server', 'Server')])):
            raise ValueError('Prepared initial settings path escapes owned settings: ' + name)
        if any((root / Path(*path.parts[:index])).is_symlink() for index in range(1, len(path.parts) + 1)):
            raise ValueError('Prepared initial settings cannot contain symlinks: ' + name)
        if not (root / path).is_file() or (root / path).read_bytes() != text.encode('utf-8'):
            raise ValueError('Prepared initial settings changed before launch: ' + name)


def _verify_live_inputs(root, selection, runtime):
    symlink_issues = provenance.prepared_runtime_symlink_issues(root)
    if symlink_issues:
        raise ValueError('\n'.join(symlink_issues))
    _verify_initial_settings(root, selection, runtime)
    locked = selection.get('options', {}).get('pack_lock')
    if locked:
        pack.validate(locked, runtime['project'], runtime['game'], selection['mods'])
    template = selection.get('options', {}).get('world_template')
    if template:
        _path, state = worlds.validate(template, selection, Path(runtime['game']))
        if worlds._state(root, adapters.roles(selection)) != state['files']:
            raise ValueError('Restored world changed before its first launch; prepare a fresh copy')
    return {'pack_lock': bool(locked), 'world_template': bool(template)}


def run(root, resource_wait=300):
    if sys.platform == 'win32':
        from .windows import run as run_windows
        return run_windows(root, resource_wait)
    if sys.platform != "darwin":
        raise ValueError("Native GUI launch currently supports macOS; reports/matrix work on any platform")
    root = Path(root).resolve()
    selection, runtime = read_json(root / "selection.json"), read_json(root / "runtime.json")
    hosted = coop.enabled(selection)
    adapter = adapters.get(selection['suite'])
    changed = verify_manifest(root, "source-manifest.json", True) + verify_manifest(root, "snapshot-hashes.json")
    if changed:
        raise ValueError("\n".join(changed))
    if list(root.glob("*-launch.log")) or (root / "execution.json").exists():
        raise ValueError("Run directory has already launched; prepare a fresh snapshot")
    if adapter:
        adapter.validate(selection)
    _verify_live_inputs(root, selection, runtime)
    gui_access = desktop.require_gui_access()
    glfw_args = glfw.arguments(root, runtime.get('glfw'))
    with admission.acquire(root, selection, runtime, resource_wait, legacy_lock=LOCK) as resources:
        changed = verify_manifest(root, 'source-manifest.json', True) + verify_manifest(root, 'snapshot-hashes.json')
        if changed:
            raise ValueError('Inputs changed while waiting for resources:\n' + '\n'.join(changed))
        input_guards = _verify_live_inputs(root, selection, runtime)
        window_manager = desktop.prepare(selection)
        window_manager.evidence['gui_access'] = gui_access
        window_manager.evidence['glfw'] = runtime['glfw']
        processes, streams, displayed = {}, [], set()
        execution = {"status": "running", "platform": "darwin", "processes": {}, "peer_disconnected": False, 'attachments': [],
                     'resources': resources, 'input_guards': input_guards, 'desktop': window_manager.evidence}
        fixture_monitor = FixtureLoadMonitor(root, runtime, selection)
        preflight = ClientPreflight(root, runtime, selection)
        case_stages = CaseStages(runtime, selection)
        clients = adapters.roles(selection, False)
        fixture_progress = progress.Fixture(selection)
        game = Path(runtime["game"])
        base = [runtime["java"], "-Djava.awt.headless=true", "--enable-native-access=ALL-UNNAMED",
                "--add-exports=java.base/jdk.internal.misc=ALL-UNNAMED", "-Dzomboid.steam=0",
                "-Djava.library.path=.", "-Xmx" + str(resources["budget"]["heap_mib"]) + "m", "-XX:+UseZGC", "-XX:-OmitStackTraceInFastThrow"]

        def text(role):
            if hosted and role == 'server':
                coop.mirror_logs(root)
            path = root / (role + "-launch.log")
            return path.read_text(errors="replace") if path.is_file() else ""

        def record_window_failure(role, error, phase):
            """Persist the incident before probe shutdown or process termination."""
            try:
                window_manager.capture_incident(processes[role], error, phase)
            except Exception as diagnostic_error:
                execution.setdefault('diagnostic_errors', []).append(str(diagnostic_error))
            try:
                write_json(root / 'desktop-incident.json', {
                    'role': role, 'phase': phase, 'error': str(error),
                    'desktop': window_manager.evidence,
                    'diagnostic_errors': execution.get('diagnostic_errors', [])})
            except Exception as diagnostic_error:
                execution.setdefault('diagnostic_errors', []).append('Incident persistence: ' + str(diagnostic_error))

        def window_action(role, phase, *args):
            try:
                return getattr(window_manager, phase)(processes[role], *args)
            except Exception as error:
                record_window_failure(role, error, phase)
                if preflight.pending():
                    setup_failure(execution, 'client-readiness', role, 'readiness', str(error), operation=phase)
                raise

        def launch(role):
            config = runtime["roles"][role]
            cache = Path(config["cache"])
            if not re.search(r"^voiceEnable=false$", (cache / "options.ini").read_text(), re.M):
                raise ValueError("VOIP must be disabled before launch: " + role)
            if hosted and role == 'client1' and not re.search(r'^VoiceEnable=false$',
                    (cache / 'Server' / (runtime['server_name'] + '.ini')).read_text(), re.M):
                raise ValueError('Host server VOIP must be disabled')
            loader = []
            if "ZombieBuddy" in selection["mods"]:
                loader = ["-javaagent:" + str(game / "ZombieBuddy.jar") + "=config_dir=" + str(cache / "zombie-buddy") + ",policy=deny-new,verbosity=1" + (font_preload(cache, selection) if role != "server" else "")]
            if role == "server":
                settings = (cache / "Server" / (runtime["server_name"] + ".ini")).read_text()
                if not re.search(r"^VoiceEnable=false$", settings, re.M):
                    raise ValueError("Server VOIP must be disabled")
                arguments = ["-cp", "projectzomboid.jar", "zombie.network.GameServer", "-servername", runtime["server_name"], "-adminpassword", "smoke-local-only"]
            else:
                arguments = ["-XstartOnFirstThread", "-cp", client_classpath(config), "ToolkitSmokeLauncher"]
            window_args = (glfw_args + window_manager.arguments(cache, config["classes"])) if role != "server" else []
            host_owner = hosted and role == 'client1'
            inherit_loader = host_owner and not selection.get('options', {}).get('host_client_only_loader', False)
            host_args = ['-Dtoolkit.test.hostCache=' + str(cache)] if host_owner else []
            road_jfr_args = []
            if selection.get('options', {}).get('road_jfr', False) or runtime.get('fixture', {}).get('road_jfr'):
                from .adapters import loot_demand_drive
                road_jfr_args = loot_demand_drive.jfr_arguments(selection, role, cache, runtime)
            command = base + road_jfr_args + window_args + host_args + ([] if inherit_loader else loader) + arguments + ["-nosteam", "-novoip", "-cachedir=" + str(cache)]
            if role != "server":
                command = ["launchctl", "asuser", str(os.getuid())] + command
            stream = (root / (role + "-launch.log")).open("w")
            streams.append(stream)
            environment = _fixture_environment(selection, role, cache, config.get('env', {}))
            if inherit_loader and loader:
                environment['JDK_JAVA_OPTIONS'] = coop.loader_options(loader[0])
            try:
                process = subprocess.Popen(command, cwd=game, env=environment, stdout=stream, stderr=subprocess.STDOUT, stdin=subprocess.PIPE, text=True, start_new_session=True)
            except (OSError, subprocess.SubprocessError) as error:
                setup_failure(execution, 'native-launch', role, 'readiness', str(error))
            processes[role] = process
            execution["processes"][role] = {"pid": process.pid}
            print(role + " PID " + str(process.pid), flush=True)
            if role != "server":
                window_action(role, 'route', cache, root / (role + "-launch.log"))

        attached = {}
        def probe(role, spec, argument):
            process = processes[role]
            if process.poll() is not None:
                raise RuntimeError('Owned client exited before probe attachment: ' + role)
            # Attachment always targets this invocation's Popen object, never a discovered/read PID.
            with (root / (role + '-probes.log')).open('a') as log:
                subprocess.run([runtime['java'], '--enable-native-access=ALL-UNNAMED', '-cp', spec['classpath'],
                                spec.get('class', 'AttachWoodenWheelProbe'), str(process.pid), spec['jar'], argument],
                               check=True, stdout=log, stderr=subprocess.STDOUT, timeout=20,
                               env={key: value for key, value in os.environ.items() if key not in INHERITED_ENV_EXCLUSIONS})

        cleaning = False
        def interrupted(signum, frame):
            message = "Native run interrupted by signal " + str(signum)
            execution.update(status='failed', interrupted=True)
            if not cleaning:
                raise KeyboardInterrupt(message)
            execution['error'] = '; '.join(filter(None, (execution.get('error'), message)))

        previous = {}
        guard = None
        cleaning = False
        try:
            for sig in (signal.SIGINT, signal.SIGTERM):
                previous[sig] = signal.getsignal(sig)
                signal.signal(sig, interrupted)
            guard = subprocess.Popen(["/usr/bin/caffeinate", "-i", "-w", str(os.getpid())])
            if selection["kind"] == "mp":
                owner = 'client1' if hosted else 'server'
                launch(owner)
                server_loading = WorldLoadingProgress('server', time.monotonic())
                wait_seconds = 180 if hosted else 120
                while True:
                    current = {role: text(role) for role in processes}
                    if hosted:
                        current['server'] = text('server')
                    launcher_failure = re.search(r'\[QUEUE_TEST\] FAIL native launcher ([^\r\n]+)', current.get('client1', '')) if hosted else None
                    if launcher_failure:
                        setup_failure(execution, 'host-child-startup', 'client1', 'readiness', launcher_failure[1])
                    check_fixture_loading(fixture_monitor, current, execution, 'readiness')
                    preflight.check(current, execution, release=False)
                    now = time.monotonic()
                    server_loading.observe(current['server'], now)
                    execution['world_loading'] = {'server': server_loading.evidence(now)}
                    if processes[owner].poll() is not None:
                        setup_failure(execution, 'server-readiness', owner, 'readiness',
                                      'Owned process exited before server readiness: ' + owner)
                    if (runtime.get('fixture', {}).get('server_ready', '[QUEUE_TEST] SERVER_READY') in current['server']
                            and (not hosted or '[QUEUE_TEST] HOST_CHILD ' in current['client1'])):
                        break
                    check_loading_deadline(execution, owner, 'server', wait_seconds, server=True)
                    time.sleep(1)
                if hosted:
                    execution['processes']['server'] = {'pid': coop.child(text('client1'), processes['client1'].pid),
                                                        'parent_role': 'client1', 'cache': str(root / 'client1')}
            for index, role in enumerate(clients):
                if index:
                    time.sleep(runtime.get('fixture', {}).get('client_launch_stagger_seconds', 0))
                if role not in processes:
                    launch(role)
            preflight.begin(selection['timeout_seconds'])
            while True:
                current = {role: text(role) for role in adapters.roles(selection)}
                check_fixture_loading(fixture_monitor, current, execution, 'execution')
                preflight.check(current, execution, release=False)
                _live_stages(case_stages, current, execution, preflight, processes, guard, window_action)
                for role in clients:
                    if processes[role].poll() is None:
                        window_action(role, 'check')
                # A writer may be halfway through its final JSON line; final audit remains strict.
                records = {role: events(current[role] if current[role].endswith("\n") else current[role].rsplit("\n", 1)[0] if "\n" in current[role] else "") for role in clients}
                for role in clients:
                    for event in records[role]:
                        key = (role, str(event))
                        if key not in displayed:
                            displayed.add(key)
                            print(role + " " + str(event), flush=True)
                failure_markers = ['[QUEUE_TEST] FAIL ', *runtime.get('fixture', {}).get('failure_markers', [])]
                if any(marker in value for value in current.values() for marker in failure_markers):
                    raise RuntimeError("Native fixture failed; see complete log audit")
                if preflight.pending():
                    for role, process in processes.items():
                        if process.poll() is not None:
                            setup_failure(execution, 'client-readiness' if role in clients else 'server-readiness',
                                          role, 'readiness', 'Owned process exited before fixture readiness: ' + role)
                    if guard.poll() is not None:
                        setup_failure(execution, 'display-readiness', clients[0], 'readiness', 'Display guard stopped before fixture readiness')
                preflight.check(current, execution)
                fixture_progress.update(current, execution)
                for role, specs in runtime.get('fixture', {}).get('attach', {}).items():
                    if role not in clients:
                        raise RuntimeError('Probe target is not an owned client: ' + role)
                    if role in attached or not all(spec['ready'] in current[role] for spec in specs):
                        continue
                    attached[role] = []
                    for spec in specs:
                        probe(role, spec, spec['output'])
                        attached[role].append(spec)
                        execution['attachments'].append({'role': role, 'jar': spec['jar']})
                    (root / role / 'Lua/queue-probes-ready.txt').write_text('ready\n')
                if "client2" in current and "PATIENT_DISCONNECT_REQUEST patient=client1 doctor=client2" in current["client2"] and not execution["peer_disconnected"]:
                    completed = [event for event in records["client1"] if event["event"] == "complete"]
                    actual = [event.get("id") for event in records["client1"] if event["event"] == "case"]
                    if len(completed) != 1 or completed[0].get("failed") != 0 or actual != selection["cases"]:
                        raise RuntimeError("Patient may disconnect only after completing its doctor checks")
                    stop(processes["client1"])
                    execution["peer_disconnected"] = True
                finished = not preflight.pending() and all(adapter.complete(selection, role, current[role]) if adapter else any(event["event"] == "complete" for event in records[role]) for role in clients)
                if not preflight.pending() and runtime.get('fixture', {}).get('manual') and all(process.poll() == 0 for process in processes.values()):
                    execution.update(status='completed', manual=True)
                    break
                if finished and not preflight.pending():
                    execution["status"] = "completed"
                    break
                for role, process in processes.items():
                    if process.poll() is not None and not (role == "client1" and execution["peer_disconnected"]):
                        error = desktop.IsolationError('process-exited', "Game process stopped unexpectedly: " + role)
                        if role in clients:
                            record_window_failure(role, error, 'process-exit')
                        if preflight.pending():
                            setup_failure(execution, 'client-readiness', role, 'readiness', str(error))
                        raise error
                if guard.poll() is not None:
                    raise RuntimeError("Display guard stopped")
                time.sleep(2)
        except (Exception, KeyboardInterrupt) as error:
            preflight.record_exception(execution, error)
            execution.update(status="failed", error=str(error), interrupted=isinstance(error, KeyboardInterrupt))
            setup_diagnostics.capture(root, runtime, processes, execution)
        finally:
            fixture_progress.finish(execution['status'])
            # Cleanup signals record failure without interrupting bounded waits or losing the report.
            cleaning = True
            try:
                for role, specs in attached.items():
                    for spec in specs:
                        if processes[role].poll() is None:
                            try:
                                probe(role, spec, 'stop')
                            except (OSError, subprocess.SubprocessError, RuntimeError) as error:
                                execution.setdefault('cleanup_errors', []).append('Probe close failed: ' + str(error))
                for role, process in reversed(list(processes.items())):
                    if hosted and role == 'client1' and 'server' in execution['processes'] and not execution.get('fixture_load_error') and not execution.get('setup_failure'):
                        try:
                            saved = coop.save_host(process, execution['processes']['server']['pid'], lambda: text('client1'))
                            execution['host_save'] = saved
                            execution['processes']['server']['exit_code'] = saved['exit_code']
                        except (OSError, RuntimeError) as error:
                            execution.setdefault('cleanup_errors', []).append('Host save: ' + str(error))
                    if role == 'server' and process.poll() is None and not execution.get('fixture_load_error') and not execution.get('setup_failure'):
                        try:
                            process.stdin.write('save\nquit\n'); process.stdin.flush()
                            process.wait(timeout=30)
                        except (AttributeError, BrokenPipeError, OSError, subprocess.TimeoutExpired):
                            pass
                    try:
                        stop(process, owned_host_group=hosted and role == 'client1')
                    except (OSError, subprocess.SubprocessError) as error:
                        execution.setdefault('cleanup_errors', []).append(role + ': ' + str(error))
                    execution["processes"][role]["exit_code"] = process.returncode
                for stream in streams:
                    try:
                        stream.close()
                    except OSError as error:
                        execution.setdefault('cleanup_errors', []).append('launch log: ' + str(error))
                if hosted:
                    try:
                        coop.mirror_logs(root)
                        remaining = admission.owned({'caches': [str(root / 'client1')]}, admission.host.sample())
                        execution['host_cleanup'] = {'remaining_pids': [row['pid'] for row in remaining]}
                        if remaining:
                            execution.setdefault('cleanup_errors', []).append('Owned Host processes survived group cleanup')
                    except OSError as error:
                        execution.setdefault('cleanup_errors', []).append('Host log capture: ' + str(error))
                    except RuntimeError as error:
                        execution.setdefault('cleanup_errors', []).append('Host cleanup audit: ' + str(error))
                if guard is not None:
                    try:
                        guard.terminate(); guard.wait(timeout=5)
                    except subprocess.TimeoutExpired:
                        try:
                            guard.kill(); guard.wait(timeout=5)
                        except (OSError, subprocess.SubprocessError) as error:
                            execution.setdefault('cleanup_errors', []).append('display guard: ' + str(error))
                    except (OSError, subprocess.SubprocessError) as error:
                        execution.setdefault('cleanup_errors', []).append('display guard: ' + str(error))
                if execution.get('cleanup_errors'):
                    execution.update(status='failed', error='; '.join([execution.get('error', ''), *execution['cleanup_errors']]))
                try:
                    preflight.check({role: text(role) for role in clients}, execution, release=False)
                except RuntimeError as error:
                    execution.update(status='failed', error=str(error))
                try:
                    case_stages.check({role: text(role) for role in clients}, execution, final=True)
                except RuntimeError as error:
                    execution.update(status='failed', error=str(error))
                if execution['status'] == 'completed':
                    issues = execution_issues(root, selection, execution)
                    if issues:
                        execution.update(status='failed', error='; '.join(issues))
                write_json(root / "execution.json", execution)
                provenance.seal_execution(root)
            finally:
                for sig, handler in previous.items():
                    signal.signal(sig, handler)
        return execution
