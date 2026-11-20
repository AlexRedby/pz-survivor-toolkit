"""Source-backed Open Jackets/native/Toolkit contract; no game or Host launch.

Run with PZ_GAME, PZ_P4_SOURCE, PZ_OPEN_JACKETS_BASE and PZ_OPEN_JACKETS set
(to the game Java directory and the corresponding complete Workshop mod roots).
Engine objects and authoritative delivery are modeled, so this is not a live
appearance, insulation or network synchronization check.
"""
import os
from pathlib import Path
import unittest

from lupa.lua51 import LuaRuntime
from tools.queue_checks.mod_selection import game_version, mod_layers

ROOT = Path(__file__).resolve().parents[1]
INPUTS = ('PZ_GAME', 'PZ_P4_SOURCE', 'PZ_OPEN_JACKETS_BASE', 'PZ_OPEN_JACKETS')


def source(root, relative, version):
    return next(layer / relative for layer in reversed(mod_layers(root, version))
                if (layer / relative).is_file()).read_text()


@unittest.skipUnless(all(os.environ.get(key) for key in INPUTS),
                     'Requires ' + ', '.join(INPUTS))
class ClothingTransformTests(unittest.TestCase):
    def test_selected_open_choice_survives_original_and_replacement_providers(self):
        game = Path(os.environ['PZ_GAME'])
        version = game_version(game)
        self.assertTrue(version[:2] == (42, 22), 'Review the native contract for another game branch')
        for p4, editor in ((True, True), (False, True), (False, False)):
            with self.subTest(p4=p4, editor=editor):
                lua = LuaRuntime(unpack_returned_tuples=True)
                values = dict(ProjectRoot=str(ROOT), NativeActionRoot=str(game / 'media/lua'),
                              P4Enabled=p4, QueueEnabled=editor)
                for name, relative in (('P4TidySource', 'media/lua/client/P4TidyUpMeister.lua'),
                                       ('P4RestoreSource', 'media/lua/shared/TimedActions/P4RestoreAction.lua'),
                                       ('P4RestoreFloorSource', 'media/lua/shared/TimedActions/P4RestoreFloorAction.lua')):
                    values[name] = source(Path(os.environ['PZ_P4_SOURCE']), relative, version)
                values['NativeClothingScript'] = (game / 'media/scripts/generated/items/clothing.txt').read_text()
                values['OpenJacketsJacketScript'] = source(Path(os.environ['PZ_OPEN_JACKETS']),
                    'media/scripts/clothing/SpongieOpenJackets/Jackets.txt', version)
                values['OpenJacketsTweakerSource'] = source(Path(os.environ['PZ_OPEN_JACKETS_BASE']),
                    'media/lua/shared/SpongieOpenJackets/OpenJackets_ItemTweaker.lua', version)
                values['OpenJacketsVanillaSource'] = source(Path(os.environ['PZ_OPEN_JACKETS']),
                    'media/lua/shared/SpongieOpenJackets/VanillaItems.lua', version)
                for key, value in values.items():
                    lua.globals()[key] = value
                lua.execute((ROOT / 'tests/support/clothing_transform.lua').read_text())
