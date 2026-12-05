"""Opt-in real NSGL regression; no visible window, physical display change or game."""
from contextlib import ExitStack
import json
import os
from pathlib import Path
import subprocess
import sys
import tempfile
import time
import unittest
from unittest.mock import patch
import zipfile

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / 'tools'))
from queue_checks import desktop, glfw


@unittest.skipUnless(sys.platform == 'darwin' and os.environ.get('PZ_NATIVE_GLFW_CHECK') == '1',
                     'opt-in native framebuffer check: PZ_NATIVE_GLFW_CHECK=1, PZ_GAME, PZ_JDK; outside sandbox')
class NativeGlfwTests(unittest.TestCase):
    def test_sleep_safe_framebuffer_and_two_client_recovery(self):
        game, jdk = Path(os.environ['PZ_GAME']), Path(os.environ['PZ_JDK'])
        probe_before = desktop.require_gui_access()
        with tempfile.TemporaryDirectory(prefix='pz-glfw-regression-') as directory:
            root = Path(directory)
            metadata = glfw.prepare(game, root / 'native', jdk / 'bin/java')
            support = ROOT / 'tests/native_queue/support'
            environment = {key: value for key, value in os.environ.items()
                           if key not in ('JAVA_TOOL_OPTIONS', 'JDK_JAVA_OPTIONS', '_JAVA_OPTIONS', 'DYLD_INSERT_LIBRARIES')}
            subprocess.run([str(jdk / 'bin/javac'), '--release', '25', '-cp', str(game / 'projectzomboid.jar'),
                            '-d', str(root), str(support / 'ToolkitGlfwProbe.java'),
                            str(support / 'ToolkitWindowBootstrap.java')], check=True,
                           capture_output=True, text=True, timeout=30, env=environment)
            stub = root / 'sleep-stub.dylib'
            subprocess.run(['/usr/bin/clang', '-arch', metadata['architecture'], '-dynamiclib', '-framework', 'CoreGraphics',
                            '-o', str(stub), str(support / 'ToolkitDisplaySleepStub.c')], check=True,
                           capture_output=True, text=True, timeout=30, env=environment)
            original = root / 'original.dylib'
            with zipfile.ZipFile(game / 'projectzomboid.jar') as archive:
                original.write_bytes(archive.read(metadata['source_entry']))

            def java(library):
                return [str(jdk / 'bin/java'), '-XstartOnFirstThread', '--enable-native-access=ALL-UNNAMED',
                        '-Dorg.lwjgl.glfw.libname=' + str(library),
                        '-Dorg.lwjgl.system.SharedLibraryExtractPath=' + str(root / 'extracted'),
                        '-cp', str(root) + os.pathsep + str(game / 'projectzomboid.jar')]

            def launch(library, sleeping):
                env = dict(environment)
                if sleeping:
                    env['DYLD_INSERT_LIBRARIES'] = str(stub)
                return subprocess.run(java(library) + ['ToolkitGlfwProbe'], cwd=game, env=env, capture_output=True,
                                      text=True, timeout=30)

            baseline = launch(original, True)
            self.assertNotEqual(baseline.returncode, 0, baseline.stdout + baseline.stderr)
            self.assertIn('Connected display/video mode unavailable', baseline.stderr)
            for simulated_sleep in (False, True):
                result = launch(metadata['library'], simulated_sleep)
                self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
                self.assertIn('GLFW_FRAMEBUFFER_READY', result.stdout)
                self.assertIn('GLFW_VIEWPORT_RECOVERY_READY', result.stdout)
                print(json.dumps({'simulated_sleep': simulated_sleep, 'probe': result.stdout.strip(),
                                  'physical_display': desktop.display_state()}))
            self.check_routing_recovery(root, java(metadata['library']), game, environment)
            # These observations are real, separate from the child-only model;
            # natural physical sleep/wake is allowed while the regression runs.
            print(json.dumps({'physical_before': probe_before, 'physical_after': desktop.display_state()}))

    def check_routing_recovery(self, root, java, game, environment):
        # A modeled AeroSpace CLI, with real Popen identities and real gate files.
        windows, floating = {}, set()

        def aerospace(*args):
            if args == ('--version',):
                return '1.0.0'
            if args[0] == 'list-windows':
                pid = args[args.index('--pid') + 1]
                row = windows.get(pid)
                return f'{row[0]}|{pid}|{row[1]}\n' if row else ''
            self.assertEqual(args[1], '--window-id')
            row = next(row for row in windows.values() if row[0] == args[2])
            if args[0] == 'layout':
                self.assertEqual(args[3], 'floating')
                floating.add(row[0])
            else:
                self.assertEqual(args[0], 'move-node-to-workspace')
                self.assertIn(row[0], floating)
                row[1] = args[3]
            return ''

        def wait_for(process, log, marker):
            deadline = time.monotonic() + 10
            while True:
                contents = log.read_text()
                if marker in contents:
                    return contents
                if process.poll() is not None or time.monotonic() >= deadline:
                    self.fail(f'Missing {marker} from routing probe:\n{contents}')
                time.sleep(0.02)

        def stop(process):
            process.stdin.close()
            try:
                process.wait(timeout=5)
            except subprocess.TimeoutExpired:
                process.kill()
                process.wait(timeout=5)

        with zipfile.ZipFile(root / 'test-window-agent.jar', 'w') as archive:
            archive.writestr('META-INF/MANIFEST.MF', 'Manifest-Version: 1.0\nPremain-Class: ToolkitWindowBootstrap\n\n')
            for path in root.glob('ToolkitWindowBootstrap*.class'):
                archive.write(path, path.name)

        with ExitStack() as stack, patch.object(desktop.shutil, 'which', return_value='modeled-aerospace'), \
                patch.object(desktop.Desktop, 'call', side_effect=aerospace), patch.object(desktop, 'display_state') as display:
            manager = desktop.prepare({'window_size': [1600, 900]})

            def launch_client(role):
                cache = root / role
                (cache / 'Lua').mkdir(parents=True)
                log = cache / 'launch.log'
                with log.open('w') as stream:
                    process = subprocess.Popen(java + manager.arguments(cache, root) + ['ToolkitGlfwProbe', role],
                                               cwd=game, env=environment, stdin=subprocess.PIPE, stdout=stream,
                                               stderr=subprocess.STDOUT)
                stack.callback(stop, process)
                wait_for(process, log, 'WINDOW_ROUTING_READY')
                return process, cache, log

            display.return_value = {'state': 'asleep'}
            owner, owner_cache, owner_log = launch_client('owner')
            owner_pid = str(owner.pid)
            with patch.object(desktop.time, 'monotonic', side_effect=[0, 0, 31]):
                manager.route(owner, owner_cache, owner_log)
            fallback = wait_for(owner, owner_log, 'WINDOW_REDUCED 864x900')
            self.assertIn('mode=current transparent=true', fallback)
            self.assertNotIn('WINDOW_VISIBLE', fallback)

            display.return_value = {'state': 'awake'}
            windows[owner_pid] = ['101', 'source']
            peer, peer_cache, peer_log = launch_client('peer')
            peer_pid = str(peer.pid)
            windows[peer_pid] = ['102', 'source']
            manager.route(peer, peer_cache, peer_log)
            manager.check(owner)
            manager.check(peer)

            owner_output = wait_for(owner, owner_log, 'WINDOW_SIZE ')
            peer_output = wait_for(peer, peer_log, 'WINDOW_SIZE ')
            self.assertIn('WINDOW_SIZE 1600x900', owner_output)
            self.assertIn('WINDOW_SIZE 1600x900', peer_output)
            owner_token = owner_pid + ':' + manager.evidence['glfw_handles'][owner_pid]
            self.assertEqual((owner_cache / 'Lua/test-window-routed.txt').read_text(), owner_token + ':current\n')
            self.assertEqual((owner_cache / 'Lua/test-window-visible.txt').read_text(), owner_token + '\n')
            self.assertIn('WINDOW_VISIBLE pid=' + owner_pid, owner_output)
            self.assertIn('viewport=1600x900', owner_output)
            self.assertIn('mode=aerospace', peer_output)
            self.assertEqual(manager.evidence['client_modes'], {owner_pid: 'aerospace', peer_pid: 'aerospace'})
            self.assertEqual({pid: item['windows'] for pid, item in manager.evidence['last_verified'].items()},
                             {owner_pid: {'101': 'PZ-TEST'}, peer_pid: {'102': 'PZ-TEST'}})
            print('Modeled wake: owner recovered 864x900 to 1600x900; both clients verified in PZ-TEST at 1600x900')


if __name__ == '__main__':
    unittest.main()
