"""Current Neat return ownership without P4; no game or network effects.

Set PZ_GAME and PZ_NEAT_CRAFTING_SOURCE (complete Workshop mod root).
Runs unchanged selected Neat modules with explicit inventory/action/UI doubles.
This establishes source ownership only. Real recipe effects, stock UI selection,
precise placement and Host reconstruction remain live qualification gates.
"""
import hashlib
import os
from pathlib import Path
import unittest

from lupa.lua51 import LuaRuntime

from tools.queue_checks.mod_selection import game_version, mod_layers

ROOT = Path(__file__).resolve().parents[1]
SOURCES = {
    'client/Neat_Crafting/NC_CraftActionPanel.lua': 'd059c49a7f7f3d1dc09b4583ebed2b00ae8667d7155525a27954c667a898f430',
    'client/Neat_Crafting/NC_VanillaInputTransfer.lua': '1a52a453f68d4a7777860c2eee06e4f3dbb574188abcccf1004b980d829d330f',
    'client/Neat_Crafting/NC_ReturnToPlace.lua': '8989f28e0bdebe9f410be546772b681ac49ba25903e7aee0281ea7db96d6f08f',
    'shared/Neat_Crafting/NC_ReturnPlacedItemAction.lua': '3e5fe075b52175b1b106ec6ad0f4027fce8095b56cdc64a78c27a10dfc8b8215',
}


def reviewed_source(path, content):
    if hashlib.sha256(content).hexdigest() != SOURCES[path]:
        raise ValueError('Unreviewed Neat native return source: ' + path)
    return content.decode('utf-8-sig')


class NeatReturnProvenanceTests(unittest.TestCase):
    def test_changed_source_cannot_produce_reviewed_ownership_evidence(self):
        for path in SOURCES:
            with self.subTest(path=path), self.assertRaises(ValueError):
                reviewed_source(path, b'-- changed or wrong selected layer\n')


@unittest.skipUnless(os.environ.get('PZ_GAME') and os.environ.get('PZ_NEAT_CRAFTING_SOURCE'),
                     'Requires PZ_GAME and PZ_NEAT_CRAFTING_SOURCE')
class NeatNativeReturnTests(unittest.TestCase):
    def setUp(self):
        version = game_version(Path(os.environ['PZ_GAME']))
        self.assertEqual(version[:2], (42, 22), 'Review native return ownership on another game branch')
        layers = mod_layers(Path(os.environ['PZ_NEAT_CRAFTING_SOURCE']), version)
        sources = {}
        for relative in SOURCES:
            path = next((layer / 'media/lua' / relative for layer in reversed(layers)
                         if (layer / 'media/lua' / relative).is_file()), None)
            self.assertIsNotNone(path, 'Missing effective Neat source: ' + relative)
            sources[relative] = reviewed_source(relative, path.read_bytes())
        self.lua = LuaRuntime(unpack_returned_tuples=True)
        self.lua.globals().selectedSource = sources.__getitem__
        self.lua.execute((ROOT / 'tests/support/neat_native_returns.lua').read_text())

    def test_actual_transfer_capture_and_completion_worker_own_exact_returns(self):
        self.lua.globals().completionReturns()

    def test_explicit_craft_and_transfer_abort_after_pickup_do_not_start_returns(self):
        self.lua.globals().explicitAbort()

    def test_unrelated_queue_and_unavailable_placement_preserve_recovery(self):
        self.lua.globals().delayedAndUnavailable()

    def test_server_constructor_fields_and_exact_id_replacement(self):
        self.lua.globals().placementFields()
