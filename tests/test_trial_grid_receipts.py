"""Opt-in offline check against the pinned B42.23 and installed ZombieBuddy JVM classes."""
import hashlib
import json
import os
from pathlib import Path
import subprocess
import tempfile
import unittest
import zipfile

INPUTS = ('PZ_GAME', 'PZ_JDK')
SOURCE = Path(__file__).resolve().parent / 'optimizer_trial/current'


@unittest.skipUnless(all(os.environ.get(name) for name in INPUTS), 'requires installed game and JDK')
class NativeGridReceiptChecks(unittest.TestCase):
    def test_receipt_with_real_game_and_zombiebuddy_classes(self):
        game, jdk = (Path(os.environ[name]).resolve() for name in INPUTS)
        stock, buddy = game / 'projectzomboid.jar', game / 'ZombieBuddy.jar'
        guards = json.loads((SOURCE / 'current-trial-manifest.json').read_bytes())['native_guards']
        with zipfile.ZipFile(stock) as installed:
            for name, expected in guards.items():
                self.assertEqual(hashlib.sha256(installed.read(name)).hexdigest(), expected, name)
        classpath = os.pathsep.join(map(str, (stock, buddy)))
        with tempfile.TemporaryDirectory(prefix='grid-receipts-') as directory:
            work = Path(directory)
            classes = work / 'classes'
            classes.mkdir()
            subprocess.run([jdk / 'bin/javac', '--release', '25', '-cp', classpath, '-d', classes,
                            SOURCE / 'Main.java', SOURCE / 'DriveEvents.java',
                            SOURCE / 'checks/GridReceiptChecks.java', SOURCE / 'checks/DriveEventsChecks.java'],
                           cwd=work, check=True, timeout=30)
            for arm, process_role in (('Control', 'client'), ('Optimized', 'client'), ('Control', 'server'),
                                      ('unknown', 'unknown'), (None, 'unarmed')):
                with self.subTest(arm=arm, role=process_role):
                    home = work / process_role
                    home.mkdir(exist_ok=True)
                    vm = [f'-javaagent:{buddy}=config_dir={home},policy=deny-new',
                          f'-Duser.home={home}', f'-Djava.io.tmpdir={home}', '-Djava.awt.headless=true']
                    if arm is not None:
                        vm.append(f'-Dpz.optimizerTrial.arm={arm}')
                    run = subprocess.run([jdk / 'bin/java', *vm, '-cp', str(classes) + os.pathsep + classpath,
                                          'GridReceiptChecks', process_role], cwd=home, stdout=subprocess.PIPE,
                                         stderr=subprocess.STDOUT, text=True, timeout=30)
                    self.assertEqual(run.returncode, 0, run.stdout)
                    self.assertIn('GRID_RECEIPT_CHECKS_PASS', run.stdout)
