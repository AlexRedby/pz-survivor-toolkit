"""Opt-in Kahlua check of the selected handcraft constructors, without a game launch.

Set PZ_GAME to the game's Java directory, PZ_JDK to JDK 25, PZ_SHORTCUT_SOURCE
to the selected Workshop Lua file and PZ_PATCH_JAR to an existing patch JAR.
"""

import os
from pathlib import Path
import shutil
import subprocess
import tempfile
import unittest


ROOT = Path(__file__).resolve().parents[1]
INPUTS = ('PZ_GAME', 'PZ_JDK', 'PZ_SHORTCUT_SOURCE', 'PZ_PATCH_JAR')


class HandcraftConstructorTests(unittest.TestCase):
    def test_native_and_shortcut_recovery_binding(self):
        missing = [key for key in INPUTS if not os.environ.get(key)]
        if missing:
            self.skipTest('Set ' + ', '.join(missing) + ' for the actual Kahlua check')
        game, jdk, shortcut, patch_jar = (Path(os.environ[key]).resolve() for key in INPUTS)
        java = jdk / 'bin' / ('java.exe' if os.name == 'nt' else 'java')
        jars = (game / 'projectzomboid.jar', game / 'ZombieBuddy.jar', patch_jar)
        stdlib = game / 'stdlib.lua'
        for path in (java, shortcut, stdlib, *jars):
            self.assertTrue(path.is_file(), f'Required file missing: {path}')

        with tempfile.TemporaryDirectory(prefix='pz-handcraft-constructor-') as home:
            shutil.copyfile(stdlib, Path(home) / stdlib.name)
            env = {key: value for key, value in os.environ.items()
                   if key not in ('JAVA_TOOL_OPTIONS', 'JDK_JAVA_OPTIONS', '_JAVA_OPTIONS', 'DYLD_INSERT_LIBRARIES')}
            env.update(HOME=home, USERPROFILE=home)
            result = subprocess.run([
                str(java), '-Djava.awt.headless=true', f'-Duser.home={home}',
                '-cp', os.pathsep.join(map(str, jars)),
                str(ROOT / 'tests/support/HandcraftConstructorChecks.java'), str(game), str(shortcut), str(ROOT),
            ], cwd=home, env=env, capture_output=True, text=True, timeout=60)
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        self.assertIn('HANDCRAFT_CONSTRUCTOR_CHECKS_PASS', result.stdout)
