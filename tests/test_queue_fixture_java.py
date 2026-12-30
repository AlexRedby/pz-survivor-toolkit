"""Verify disposable observers against the installed game's method signatures."""
import os
from pathlib import Path
import subprocess
import tempfile
import unittest


class FixtureBindings(unittest.TestCase):
    @unittest.skipUnless(os.environ.get('PZ_GAME') and os.environ.get('PZ_JDK'),
                         'Set PZ_GAME and PZ_JDK for the installed receiver check')
    def test_lua_exports_and_strict_advice_bind_the_installed_receivers(self):
        source = Path(__file__).parent
        game, jdk = Path(os.environ['PZ_GAME']), Path(os.environ['PZ_JDK']) / 'bin'
        with tempfile.TemporaryDirectory() as output:
            classpath = os.pathsep.join((output, str(game / 'projectzomboid.jar'), str(game / 'ZombieBuddy.jar')))
            for command in ([jdk / 'javac', '--release', '25', '-cp', classpath, '-d', output,
                             source / 'native_queue/device-target-loss/encoded/java/WorldDeviceSlot.java',
                             source / 'native_queue/queue-recovery/java/DrinkProgress.java',
                             source / 'native_queue/mod-tool-restoration/java/MilkPeerActions.java',
                             source / 'native_queue/washing/java/ReplicaGate.java',
                             source / 'support/QueueFixtureBindingChecks.java'],
                            [jdk / 'java', '-cp', classpath, 'QueueFixtureBindingChecks']):
                result = subprocess.run(command, capture_output=True, text=True, timeout=60)
                self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
