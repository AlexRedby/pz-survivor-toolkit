"""Exercise production vehicle-part producer registration in installed Kahlua.

Source proof and engine boundaries are stubs except the actual stock vehicle
source pin checked with DataInputStream.readLine. The production startup loop
and native standard library execute unchanged. This catches VM semantics that differ
from the offline Lua source fixture, without claiming native gameplay coverage.
"""
import os
from pathlib import Path
import subprocess
import unittest


ROOT = Path(__file__).resolve().parents[1]


class VehiclePartsKahluaContractTests(unittest.TestCase):
    def test_both_stock_menu_producers_are_registered(self):
        game_value, jdk_value = os.environ.get('PZ_GAME'), os.environ.get('PZ_JDK')
        if not game_value or not jdk_value:
            self.skipTest('PZ_GAME and PZ_JDK are required for installed-Kahlua execution')
        game, jdk = Path(game_value), Path(jdk_value)
        result = subprocess.run([
            str(jdk / 'bin/java'), '-cp', str(game / 'projectzomboid.jar'),
            str(ROOT / 'tests/native_queue/vehicle-part-restoration/java/VehiclePartsBindingChecks.java'),
            str(game / 'stdlib.lbc'),
            str(ROOT / 'PZSurvivorToolkit/42/media/lua/client/PZSurvivorToolkit/ActionQueueVehicleParts.lua'),
        ], capture_output=True, text=True, timeout=60)
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        self.assertIn('Native Kahlua stock install and uninstall producer binding passed', result.stdout)
        self.assertIn('Stock DataInputStream vehicle source pin passed', result.stdout)


if __name__ == '__main__':
    unittest.main()
