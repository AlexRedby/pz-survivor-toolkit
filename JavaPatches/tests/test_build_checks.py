"""Check selection and timeout handling without the game; use a JDK for helper resolution."""
import contextlib
import io
import importlib.util
import json
import runpy
import os
import socket
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile
import unittest
from unittest.mock import patch
import zipfile

sys.path.insert(0, str(Path(__file__).resolve().parents[2]))
from JavaPatches import build


CLEANUI = 'net.alexredby.pztoolkitjavapatches.CleanUIFoodAgeChecks'


def coverage_output(*, skipped=()):
    return '\n'.join(build.COVERAGE_PREFIX + json.dumps(dict(
        id=identifier, outcome='skipped' if identifier in skipped else 'passed',
        input='generated fixture', reason='External fixture is unavailable' if identifier in skipped else '',
    )) for identifier in build.COVERAGE_CONTRACTS[CLEANUI])


class CoverageReceipts(unittest.TestCase):
    def test_receipts_determine_coverage_independently_of_console_messages(self):
        for prefix in ('SKIP ordinary diagnostic\n', 'CLEANUI_FOOD_AGE_CHECKS_PASS\n'):
            report = build.check_coverage(CLEANUI, prefix + coverage_output(), completed=True)
            self.assertEqual(report['status'], 'passed')
            self.assertTrue(all(check['input'] and not check['reason'] for check in report['checks']))
        report = build.check_coverage(CLEANUI, 'CLEANUI_FOOD_AGE_CHECKS_PASS', completed=True)
        self.assertEqual(report['status'], 'failed')
        self.assertTrue(all(check['outcome'] == 'missing' and check['reason'] for check in report['checks']))

    def test_invalid_receipts_cannot_be_hidden_by_complete_receipts(self):
        valid = dict(id='source-ownership', outcome='passed', input='fixture', reason='')
        invalid = [
            '{broken', [], dict(valid, id='unknown'), dict(valid, outcome='unknown'),
            dict(valid, input=''), dict(valid, reason='unexpected'), dict(valid, input=None),
            dict(valid, outcome='skipped', reason=' '), dict(valid, extra=True),
            dict(valid, id=[]), valid,
        ]
        for receipt in invalid:
            with self.subTest(receipt=receipt):
                encoded = receipt if isinstance(receipt, str) else json.dumps(receipt)
                report = build.check_coverage(CLEANUI, coverage_output() + '\n' + build.COVERAGE_PREFIX + encoded, completed=True)
                self.assertEqual(report['status'], 'failed')
                self.assertTrue(report['errors'])

    def test_incomplete_process_cannot_pass_even_after_all_receipts(self):
        report = build.check_coverage(CLEANUI, coverage_output(), completed=False)
        self.assertEqual(report['status'], 'failed')
        self.assertFalse(report['completed'])


class BuildEntryPoint(unittest.TestCase):
    def test_import_exposes_build_data_without_parsing_cli_or_starting_work(self):
        spec = importlib.util.spec_from_file_location('imported_build', build.__file__)
        module = importlib.util.module_from_spec(spec)
        with patch.object(sys, 'argv', ['build.py', '--not-a-build-option']), \
                patch('subprocess.run') as run, patch('subprocess.check_output') as output, \
                patch.object(Path, 'mkdir') as mkdir, patch('tempfile.mkdtemp') as temporary:
            spec.loader.exec_module(module)
        run.assert_not_called()
        output.assert_not_called()
        mkdir.assert_not_called()
        temporary.assert_not_called()
        self.assertEqual(module.CHECKS, build.CHECKS)
        self.assertEqual(module.MOD_INFO, build.MOD_INFO)
        self.assertTrue(callable(module.main))

    def test_script_entry_point_keeps_help_available_without_dependencies(self):
        with patch.object(sys, 'argv', [build.__file__, '--help']), \
                patch('subprocess.run') as run, contextlib.redirect_stdout(io.StringIO()) as output, \
                self.assertRaises(SystemExit) as result:
            runpy.run_path(build.__file__, run_name='__main__')
        self.assertEqual(result.exception.code, 0)
        self.assertIn('--test-timeout', output.getvalue())
        self.assertIn('MediaChecks', output.getvalue())
        self.assertIn('PZ_TEST_WORKSHOP', output.getvalue())
        run.assert_not_called()

    def test_registered_checks_have_unique_cli_names_and_existing_source_files(self):
        self.assertEqual(len(build.TEST_NAMES), len(build.CHECKS))
        for name in build.CHECKS:
            with self.subTest(name=name):
                self.assertEqual(build.TEST_NAMES[name.rsplit('.', 1)[-1]], name)
                source = build.ROOT / 'tests' / name.replace('.', '/')
                self.assertEqual(sum(source.with_suffix(suffix).is_file() for suffix in ('.java', '.kt')), 1)


class BuildChecks(unittest.TestCase):
    def setUp(self):
        cache = tempfile.TemporaryDirectory()
        self.addCleanup(cache.cleanup)
        self.root = Path(cache.name).resolve()
        self.game = self.root / 'game'
        self.game.mkdir()
        for name in ('projectzomboid.jar', 'ZombieBuddy.jar'):
            (self.game / name).touch()
        self.markers = '\n'.join(build.CHECKS.values())
        self.markers += '\n' + coverage_output()
        self.markers += '\n[ZB] Transformed: zombie.core.skinnedmodel.ModelManager (retransformed)'
        self.sentinel = self.root / 'build/PZToolkitJavaPatches/previous.txt'
        self.sentinel.parent.mkdir(parents=True)
        self.sentinel.write_text('previous Java mod')
        self.timing_tokens = []
        self.register_timing = True

    def run_build(self, *args, java_result=None):
        def run(command, **kwargs):
            if Path(command[0]).name == 'java':
                provided = java_result(command) if callable(java_result) else java_result
                output = self.markers if provided is None else provided.stdout or ''
                properties = dict(part[2:].split('=', 1) for part in command if part.startswith('-D') and '=' in part)
                if 'pz.timing.port' in properties and self.register_timing:
                    # This runner is a double; separate JVM/service tests prove
                    # actual descendant ownership and direct-main rejection.
                    self.timing_tokens.append(properties['pz.timing.token'])
                    with socket.create_connection(('127.0.0.1', int(properties['pz.timing.port'])), timeout=2) as client:
                        client.sendall(('PZ_TIMING_V1\t%s\t%s\t%d\n' % (
                            properties['pz.timing.token'], properties['pz.timing.bank'], os.getpid())).encode())
                        reply = client.makefile('r').readline().rstrip('\n').split('\t')
                    self.assertEqual(reply[0], 'PZ_TIMING_OK')
                    marker = 'TIMING_ADMISSION %s %s pid=%d\n' % (reply[1], properties['pz.timing.bank'], os.getpid())
                    output = marker.encode() + output if isinstance(output, bytes) else marker + output
                stream = kwargs['stdout']
                stream.flush()
                stream.buffer.write(output if isinstance(output, bytes) else output.encode())
                stream.flush()
                if isinstance(provided, Exception):
                    raise provided
                return provided or subprocess.CompletedProcess(command, 0)
            if '-sourcepath' in command:
                classes = Path(command[command.index('-d') + 1])
                bootstrap = classes / 'net/alexredby/javapatchfixture/CartBootstrapCheck.class'
                bootstrap.parent.mkdir(parents=True)
                bootstrap.touch()
            if '--create' in command:
                Path(command[command.index('--file') + 1]).write_bytes(b'new JAR')
            return subprocess.CompletedProcess(command, 0, stdout='javac 25.0.1')

        self.error = io.StringIO()
        self.output = io.StringIO()
        with patch.object(build, 'ROOT', self.root), \
             patch('subprocess.run', side_effect=run) as mocked, \
             contextlib.redirect_stdout(self.output), contextlib.redirect_stderr(self.error):
            self.run = mocked
            return build.main(['--game', str(self.game), '--jdk', str(self.root / 'jdk'), *args])

    def java_calls(self):
        return [call for call in self.run.call_args_list if Path(call.args[0][0]).name == 'java']

    def test_optional_coverage_is_partial_and_strict_coverage_rejects_it(self):
        skipped = ('reviewed-enhanced-renderer', 'reviewed-vanilla-renderer',
                   'reviewed-vanilla-dispatch', 'unreviewed-renderer')
        output = build.CHECKS[CLEANUI] + '\n' + coverage_output(skipped=skipped)
        result = subprocess.CompletedProcess(['java'], 0, stdout=output)
        self.run_build('--test', 'CleanUIFoodAgeChecks', java_result=result)
        path = self.root / 'build/CleanUIFoodAgeChecks.coverage.json'
        report = json.loads(path.read_text())
        self.assertEqual(report['status'], 'partial')
        self.assertTrue(report['completed'])
        self.assertEqual([check['id'] for check in report['checks'] if check['outcome'] == 'skipped'], list(skipped))
        self.assertIn('coverage: partial', self.output.getvalue())
        self.assertIn('External fixture is unavailable', self.output.getvalue())
        self.sentinel.write_text('previous Java mod')
        with self.assertRaisesRegex(RuntimeError, 'incomplete required coverage'):
            self.run_build('--test', 'CleanUIFoodAgeChecks', '--require-full-coverage', java_result=result)
        self.assertEqual(json.loads(path.read_text())['status'], 'partial')
        self.assertEqual(self.sentinel.read_text(), 'previous Java mod')
        self.assertFalse(list((self.root / 'build').glob('.build-*')))

    def test_malformed_receipt_prefix_cannot_be_hidden_by_complete_receipts(self):
        output = build.CHECKS[CLEANUI] + '\n' + coverage_output() + '\nJVM_COVERAGE malformed'
        with self.assertRaisesRegex(RuntimeError, 'malformed coverage receipt prefix'):
            self.run_build('--test', 'CleanUIFoodAgeChecks', java_result=subprocess.CompletedProcess(['java'], 0, stdout=output))

    def test_strict_coverage_requires_enrollment_and_accepts_complete_receipts(self):
        with self.assertRaises(SystemExit) as error:
            self.run_build('--test', 'MediaChecks', '--require-full-coverage')
        self.assertEqual(error.exception.code, 2)
        self.run.assert_not_called()
        self.run_build('--test', 'CleanUIFoodAgeChecks', '--require-full-coverage')
        report = json.loads((self.root / 'build/CleanUIFoodAgeChecks.coverage.json').read_text())
        self.assertEqual(report['status'], 'passed')

    def test_missing_receipts_fail_despite_success_marker_and_preserve_previous_mod(self):
        with self.assertRaisesRegex(RuntimeError, 'missing contract receipt'):
            self.run_build('--test', 'CleanUIFoodAgeChecks', java_result=subprocess.CompletedProcess(
                ['java'], 0, stdout=build.CHECKS[CLEANUI]))
        report = json.loads((self.root / 'build/CleanUIFoodAgeChecks.coverage.json').read_text())
        self.assertEqual(report['status'], 'failed')
        self.assertEqual(self.sentinel.read_text(), 'previous Java mod')
        self.assertFalse(list((self.root / 'build').glob('.build-*')))

    def test_failed_or_timed_out_process_retains_failed_coverage_report(self):
        output = build.CHECKS[CLEANUI] + '\n' + coverage_output()
        for result, exception in (
                (subprocess.CompletedProcess(['java'], 1, stdout=output), subprocess.CalledProcessError),
                (subprocess.CompletedProcess(['java'], 0, stdout=coverage_output()), RuntimeError),
                (subprocess.CompletedProcess(['java'], 0, stdout=output + '\nERROR transforming fixture'), RuntimeError),
                (subprocess.TimeoutExpired(['java'], 7, output=output), RuntimeError)):
            with self.subTest(result=result), self.assertRaises(exception):
                self.run_build('--test', 'CleanUIFoodAgeChecks', java_result=result)
            report = json.loads((self.root / 'build/CleanUIFoodAgeChecks.coverage.json').read_text())
            self.assertEqual(report['status'], 'failed')
            self.assertFalse(report['completed'])
            self.assertEqual(self.sentinel.read_text(), 'previous Java mod')

    def test_launch_failure_replaces_previous_successful_coverage_report(self):
        self.run_build('--test', 'CleanUIFoodAgeChecks')
        report = self.root / 'build/CleanUIFoodAgeChecks.coverage.json'
        self.assertEqual(json.loads(report.read_text())['status'], 'passed')
        self.sentinel.write_text('previous Java mod')
        with patch.object(build, 'run_check', side_effect=OSError('Cannot start JVM')), \
                self.assertRaisesRegex(OSError, 'Cannot start JVM'):
            self.run_build('--test', 'CleanUIFoodAgeChecks')
        self.assertEqual(json.loads(report.read_text())['status'], 'failed')
        self.assertFalse(json.loads(report.read_text())['completed'])
        self.assertEqual(self.sentinel.read_text(), 'previous Java mod')

    def test_coverage_report_rejects_symlink_before_build(self):
        report = self.root / 'build/CleanUIFoodAgeChecks.coverage.json'
        target = self.root / 'untouched.json'
        target.write_text('untouched')
        report.symlink_to(target)
        with self.assertRaises(SystemExit) as error:
            self.run_build('--test', 'CleanUIFoodAgeChecks')
        self.assertEqual(error.exception.code, 2)
        self.assertFalse(self.java_calls())
        self.assertEqual(target.read_text(), 'untouched')

    def test_relative_game_and_jdk_remain_valid_after_regression_changes_cwd(self):
        previous = Path.cwd()
        try:
            os.chdir(self.root)
            self.run_build('--game', 'game', '--jdk', 'jdk', '--test', 'MediaChecks')
        finally:
            os.chdir(previous)
        call = self.java_calls()[0]
        command = call.args[0]
        self.assertEqual(self.root / 'jdk/bin/java', Path(command[0]))
        self.assertEqual(self.game, call.kwargs['cwd'])
        self.assertIn('-javaagent:' + str(self.game / 'ZombieBuddy.jar') + '=', command[1])
        classpath = command[command.index('-cp') + 1].split(os.pathsep)
        self.assertIn(str(self.game / 'projectzomboid.jar'), classpath)
        self.assertIn(str(self.game / 'ZombieBuddy.jar'), classpath)

    def test_relative_custom_output_keeps_regressions_and_reported_jar_in_that_root(self):
        output = self.root / 'candidate builds/nested'
        stale = output / 'test-classes/RemovedHelper.class'
        stale.parent.mkdir(parents=True)
        stale.write_bytes(b'stale class')
        previous = Path.cwd()
        try:
            os.chdir(self.root)
            self.run_build('--output', 'candidate builds/nested', '--test', 'MediaChecks')
        finally:
            os.chdir(previous)

        jar = output / 'PZToolkitJavaPatches/42/media/java/PZToolkitJavaPatches.jar'
        self.assertEqual(jar.read_bytes(), b'new JAR')
        self.assertEqual(self.output.getvalue().strip().splitlines()[-1], str(jar))
        self.assertEqual((output / 'MediaChecks.log').read_text(), self.markers)
        compilation = next(call.args[0] for call in self.run.call_args_list if '-sourcepath' in call.args[0])
        classes = Path(compilation[compilation.index('-d') + 1])
        command = self.java_calls()[0].args[0]
        classpath = command[command.index('-cp') + 1].split(os.pathsep)
        self.assertEqual(classpath[0], str(classes))
        self.assertEqual(classes.parent.parent, output)
        self.assertNotIn(str(stale.parent), classpath)
        candidate_jar = Path(next(arg.split('=', 1)[1] for arg in command if arg.startswith('-Dpz.test.patch.jar=')))
        self.assertTrue(candidate_jar.is_relative_to(output))
        self.assertIn(str(candidate_jar), classpath)
        self.assertEqual(self.java_calls()[0].kwargs['cwd'], self.game)
        self.assertFalse(list(output.glob('.build-*')))
        self.assertEqual(stale.read_bytes(), b'stale class')
        self.assertEqual(self.sentinel.read_text(), 'previous Java mod')
        self.assertEqual([path for path in (self.root / 'build').rglob('*') if path.is_file()], [self.sentinel])

    def test_custom_output_failed_checks_retain_logs_and_both_previous_mods(self):
        cases = [
            (subprocess.TimeoutExpired(['java'], 7, output=b'MEDIA_CHECKS_PASS\npartial \xff'), RuntimeError),
            (subprocess.CompletedProcess(['java'], 1, stdout='MEDIA_CHECKS_PASS'), subprocess.CalledProcessError),
            (subprocess.CompletedProcess(['java'], 0, stdout='incomplete'), RuntimeError),
        ]
        for index, (result, failure) in enumerate(cases):
            with self.subTest(result=result):
                output = self.root / 'candidate builds' / str(index)
                custom_previous = output / 'PZToolkitJavaPatches/previous.txt'
                custom_previous.parent.mkdir(parents=True)
                custom_previous.write_text('previous custom mod')
                with self.assertRaises(failure) as error:
                    self.run_build('--output', str(output), '--test', 'MediaChecks',
                                   '--test-timeout', '7', java_result=result)
                expected = result.stdout if isinstance(result, subprocess.CompletedProcess) else result.output
                expected = expected if isinstance(expected, bytes) else expected.encode()
                log = output / 'MediaChecks.log'
                self.assertEqual(log.read_bytes(), expected)
                if isinstance(result, subprocess.TimeoutExpired):
                    self.assertIn(str(log), str(error.exception))
                self.assertEqual(custom_previous.read_text(), 'previous custom mod')
                self.assertEqual([path for path in custom_previous.parent.rglob('*') if path.is_file()], [custom_previous])
                self.assertFalse(list(output.glob('.build-*')))
                self.assertEqual(self.sentinel.read_text(), 'previous Java mod')
                self.assertEqual([path for path in (self.root / 'build').rglob('*') if path.is_file()], [self.sentinel])

    def test_named_selection_overrides_groups_and_deduplicates(self):
        self.run_build('--check', '--check-video', '--test', 'MediaChecks', '--test', 'AnimalChecks', '--test', 'MediaChecks')
        calls = self.java_calls()
        self.assertEqual([call.args[0][-1] for call in calls], ['net.alexredby.pztoolkitjavapatches.MediaChecks', 'net.alexredby.pztoolkitjavapatches.AnimalChecks'])
        self.assertTrue(all(call.kwargs['timeout'] == 120 for call in calls))
        self.assertTrue(all(call.kwargs['cwd'] == self.game for call in calls))
        compilation = next(call.args[0] for call in self.run.call_args_list if '-sourcepath' in call.args[0])
        self.assertEqual([Path(arg).name for arg in compilation if arg.endswith('.java')], ['MediaChecks.java', 'AnimalChecks.java'])

    @unittest.skipUnless(shutil.which('javac') and shutil.which('java'), 'requires a local JDK')
    def test_selected_source_compiles_referenced_helper_without_unrelated_checks(self):
        self.run_build('--test', 'MediaChecks')
        command = next(call.args[0] for call in self.run.call_args_list if '-sourcepath' in call.args[0])
        package = self.root / 'tests/net/alexredby/pztoolkitjavapatches'
        package.mkdir(parents=True)
        (package / 'MediaChecks.java').write_text('package net.alexredby.pztoolkitjavapatches; public class MediaChecks { public static void main(String[] args) { System.out.println(MediaHelper.marker()); } }')
        (package / 'MediaHelper.java').write_text('package net.alexredby.pztoolkitjavapatches; class MediaHelper { static String marker() { return "MEDIA_CHECKS_PASS"; } }')
        (package / 'UnrelatedChecks.java').write_text('This must not be compiled.')
        for jar in self.game.glob('*.jar'):
            with zipfile.ZipFile(jar, 'w'):
                pass
        command[0] = shutil.which('javac')
        classes = self.root / 'probe-classes'
        command[command.index('-d') + 1] = str(classes)
        subprocess.run(command, check=True, capture_output=True, text=True, timeout=20)
        self.assertTrue((classes / 'net/alexredby/pztoolkitjavapatches/MediaHelper.class').is_file())
        result = subprocess.run([shutil.which('java'), '-cp', str(classes), 'net.alexredby.pztoolkitjavapatches.MediaChecks'], check=True, capture_output=True, text=True, timeout=10)
        self.assertEqual(result.stdout.strip(), 'MEDIA_CHECKS_PASS')

    def test_default_and_group_selection_remain_compatible(self):
        workshop = {'net.alexredby.pztoolkitjavapatches.AnimalMeatDelegateChecks',
                    'net.alexredby.pztoolkitjavapatches.DamnLibraryBatteryRecipeChecks',
                    'net.alexredby.pztoolkitjavapatches.WashWaterRuleChecks',
                    'net.alexredby.pztoolkitjavapatches.QueueOwnershipChecks',
                    'net.alexredby.pztoolkitjavapatches.VehicleSalvageSandboxChecks',
                    'net.alexredby.pztoolkitjavapatches.WashFixSourceChecks',
                    'net.alexredby.pztoolkitjavapatches.GridScanChecks',
                    'net.alexredby.pztoolkitjavapatches.CartShoppingLayoutChecks',
                    'net.alexredby.pztoolkitjavapatches.QueueHandEventFactsChecks',
                    'net.alexredby.pztoolkitjavapatches.HandEventRecipeSourceChecks'}
        self.assertEqual(build.EXPLICIT_ONLY_CHECKS, workshop)
        grouped = [name for name in build.CHECKS if name not in workshop]
        ordinary = [name for name in grouped if not name.endswith('.VideoChecks')]
        video = 'net.alexredby.pztoolkitjavapatches.VideoChecks'
        for flags, selected in [((), []), (('--check',), ordinary), (('--check-video',), [video]),
                                (('--check', '--check-video'), grouped)]:
            with self.subTest(flags=flags):
                self.run_build(*flags)
                expected = [name for name in selected
                            for _ in range(2 if name.endswith('.VehicleTraceChecks') else 1)]
                self.assertEqual([call.args[0][-1] for call in self.java_calls()], expected)
                compilations = [call.args[0] for call in self.run.call_args_list if '-sourcepath' in call.args[0]]
                if selected:
                    sources = [str(self.root / 'tests' / (name.replace('.', '/') + '.java')) for name in selected]
                    self.assertEqual(len(compilations), 1)
                    self.assertEqual([arg for arg in compilations[0] if arg.endswith('.java')], sources)
                else:
                    self.assertEqual(compilations, [])

    def test_workshop_source_check_remains_explicitly_selectable(self):
        for name in ('DamnLibraryBatteryRecipeChecks', 'WashWaterRuleChecks', 'QueueOwnershipChecks',
                     'GridScanChecks', 'CartShoppingLayoutChecks'):
            with self.subTest(name=name):
                self.run_build('--check', '--test', name)
                self.assertEqual([call.args[0][-1] for call in self.java_calls()],
                                 ['net.alexredby.pztoolkitjavapatches.' + name])

    def test_ownership_umbrella_has_a_separate_bounded_default(self):
        self.run_build('--test', 'MediaChecks', '--test', 'QueueOwnershipChecks')
        self.assertEqual([call.kwargs['timeout'] for call in self.java_calls()], [120, 240])
        self.run_build('--test', 'MediaChecks', '--test', 'QueueOwnershipChecks', '--test-timeout', '9')
        self.assertEqual([call.kwargs['timeout'] for call in self.java_calls()], [9, 9])

    def test_ownership_default_timeout_preserves_partial_output_and_previous_mod(self):
        failure = subprocess.TimeoutExpired(['java'], 240, output='partial ownership variant')
        with self.assertRaisesRegex(RuntimeError, 'timed out after 240 seconds'):
            self.run_build('--test', 'QueueOwnershipChecks', java_result=failure)
        self.assertIn('partial ownership variant', self.output.getvalue())
        self.assertEqual(self.sentinel.read_text(), 'previous Java mod')
        self.assertFalse(list((self.root / 'build').glob('.build-*')))

    def test_cart_selection_retains_markers_and_isolates_cold_bootstrap(self):
        self.run_build('--test', 'CartTransitionMathTest', '--test', 'CartBootstrapCheck')
        calls = self.java_calls()
        self.assertEqual([call.args[0][-1] for call in calls],
                         ['net.alexredby.pztoolkitjavapatches.CartTransitionMathTest',
                          'net.alexredby.javapatchfixture.CartBootstrapCheck'])
        paths = [call.args[0][call.args[0].index('-cp') + 1].split(os.pathsep) for call in calls]
        self.assertNotEqual(paths[0][0], paths[1][0])
        self.assertEqual(paths[0][1:], paths[1][1:])

    def test_cart_checks_reject_transform_errors_and_missing_bootstrap_recovery(self):
        for name, output, error in (
                ('CartSteeringMathTest', 'CART_STEERING_MATH_PASS\nERROR transforming target', 'bytecode transformation failed'),
                ('CartBootstrapCheck', 'CART_BOOTSTRAP_PASS', 'cold bootstrap did not apply the model recovery patch')):
            with self.subTest(name=name), self.assertRaisesRegex(RuntimeError, error):
                self.run_build('--test', name, java_result=subprocess.CompletedProcess(['java'], 0, stdout=output))
            self.assertEqual(self.sentinel.read_text(), 'previous Java mod')
            self.assertFalse(list((self.root / 'build').glob('.build-*')))

    def test_single_selection_retains_trace_and_cold_font_setup(self):
        self.run_build('--test', 'VehicleTraceChecks', '--test', 'FontColdChecks', '--test-timeout', '9')
        calls = self.java_calls()
        self.assertEqual(len(calls), 3)
        self.assertIn('-Dpz.vehicle.trace=false', calls[0].args[0])
        self.assertIn('-Dpz.vehicle.trace=true', calls[1].args[0])
        self.assertTrue(all(call.kwargs['timeout'] == 9 for call in calls))
        cold_command = calls[2].args[0]
        self.assertIn(',patches_jar=', cold_command[1])
        self.assertNotIn('PZToolkitFonts.jar', cold_command[cold_command.index('-cp') + 1])

    def test_invalid_arguments_fail_before_build_and_help_lists_names(self):
        sentinel = self.root / 'build/classes/keep.txt'
        sentinel.parent.mkdir(parents=True)
        sentinel.write_text('previous build')
        for flags, code in [(('--test', 'MissingChecks'), 2), (('--test-timeout', '0'), 2), (('--test-timeout', '-1'), 2), (('--test-timeout', '1.5'), 2), (('--help',), 0)]:
            with self.subTest(flags=flags), self.assertRaises(SystemExit) as error:
                self.run_build(*flags)
            self.assertEqual(error.exception.code, code)
            self.run.assert_not_called()
            self.assertEqual(sentinel.read_text(), 'previous build')
        self.assertIn('MediaChecks', self.output.getvalue())
        self.assertIn('VideoChecks', self.output.getvalue())

    def test_timeout_keeps_partial_output_even_if_pass_marker_was_printed(self):
        for output in (b'MEDIA_CHECKS_PASS\npartial \xff', 'MEDIA_CHECKS_PASS\npartial', None):
            with self.subTest(output=output):
                timeout = subprocess.TimeoutExpired(['java'], 7, output=output)
                with self.assertRaisesRegex(RuntimeError, r'net.alexredby.pztoolkitjavapatches.MediaChecks timed out after 7 seconds; output saved to .*MediaChecks.log'):
                    self.run_build('--test', 'MediaChecks', '--test-timeout', '7', java_result=timeout)
                expected = output if isinstance(output, bytes) else (output or '').encode()
                self.assertEqual((self.root / 'build/MediaChecks.log').read_bytes(), expected)
                self.assertEqual(len(self.java_calls()), 1)
                self.assertEqual(self.sentinel.read_text(), 'previous Java mod')
                self.assertFalse(list((self.root / 'build').glob('.build-*')))

    def test_completed_checks_still_require_successful_exit_and_marker(self):
        for result, failure in [(subprocess.CompletedProcess(['java'], 1, stdout='MEDIA_CHECKS_PASS'), subprocess.CalledProcessError), (subprocess.CompletedProcess(['java'], 0, stdout='incomplete'), RuntimeError)]:
            with self.subTest(result=result), self.assertRaises(failure):
                self.run_build('--test', 'MediaChecks', java_result=result)
            self.assertEqual((self.root / 'build/MediaChecks.log').read_text(), result.stdout)
            self.assertEqual(self.sentinel.read_text(), 'previous Java mod')
            self.assertFalse(list((self.root / 'build').glob('.build-*')))

    def test_selected_checks_use_a_fresh_classpath_each_run(self):
        stale = self.root / 'build/test-classes/RemovedHelper.class'
        stale.parent.mkdir(parents=True)
        stale.write_bytes(b'stale class')
        paths = []
        for _ in range(2):
            self.run_build('--test', 'MediaChecks')
            compilation = next(call.args[0] for call in self.run.call_args_list if '-sourcepath' in call.args[0])
            classes = Path(compilation[compilation.index('-d') + 1])
            command = self.java_calls()[0].args[0]
            self.assertEqual(command[command.index('-cp') + 1].split(os.pathsep)[0], str(classes))
            self.assertNotEqual(classes, stale.parent)
            self.assertFalse(classes.exists())
            paths.append(classes)
        self.assertNotEqual(*paths)
        self.assertEqual(stale.read_bytes(), b'stale class')


if __name__ == '__main__':
    unittest.main()
