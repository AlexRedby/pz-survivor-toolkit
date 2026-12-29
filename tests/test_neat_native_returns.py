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

from tools.check_source_compatibility import reader_lines
from tools.queue_checks.mod_selection import game_version, mod_layers

ROOT = Path(__file__).resolve().parents[1]
DROP_SOURCE = 'media/lua/shared/TimedActions/ISDropWorldItemAction.lua'
HANDCRAFT_SOURCE = 'shared/Entity/TimedActions/ISHandcraftAction.lua'
HANDCRAFT_SHA256 = 'f00613e1f2fb8b0f2b1297fa5aada0935ef22ecda104243a2f2364ec0c67b4c7'
SOURCES = {
    'client/Neat_Crafting/NC_CraftActionPanel.lua': '5fd1d990edf98061dbd6be203140b9920b83cf4468ea0c789b847ed4d59a3d0a',
    'client/Neat_Crafting/NC_VanillaInputTransfer.lua': 'e4faf5017b147a8f36e7f05269f7d1d6acae06cafd82e7748d9fafc9ab71a6ec',
    'client/Neat_Crafting/NC_BatchInputSelection.lua': '32e680a995d571a0be79b4436fd5a8a0f68e479a91f5f15b58e09c057d273a97',
    'client/Neat_Crafting/NC_InputUseFilter.lua': 'b2885b21468eb806664994c98cc6579c365c9a08727681e9d04f38db6845644d',
    'client/Neat_Crafting/NC_OutputDestination.lua': 'fd0c76e73e73e55e7d68014e8cf653f3eb0f577b2b5824187231ae316b7fb49a',
    'client/Neat_Crafting/NC_ReturnToPlace.lua': '8989f28e0bdebe9f410be546772b681ac49ba25903e7aee0281ea7db96d6f08f',
    'shared/Neat_Crafting/NC_ReturnPlacedItemAction.lua': '0a9eb12be8fc90ecbfee4a4f55edb99c0601f11a10f13fd60eb55162c9fc4088',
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
    adapter_bootstrap = False

    def setUp(self):
        version = game_version(Path(os.environ['PZ_GAME']))
        self.assertEqual(version[:2], (42, 23), 'Review native return ownership on another game branch')
        layers = mod_layers(Path(os.environ['PZ_NEAT_CRAFTING_SOURCE']), version)

        def effective(path):
            result = next((layer / path for layer in reversed(layers) if (layer / path).is_file()), None)
            self.assertIsNotNone(result, 'Missing effective Neat source: ' + path)
            return result

        sources = {key: reviewed_source(key, effective('media/lua/' + key).read_bytes()) for key in SOURCES}
        self.lua = LuaRuntime(unpack_returned_tuples=True)
        self.lua.globals().selectedSource = sources.__getitem__
        self.lua.globals().neatAdapterBootstrap = self.adapter_bootstrap
        if self.adapter_bootstrap:
            game = Path(os.environ['PZ_GAME'])
            self.drop_source = (game / DROP_SOURCE).read_text(encoding='utf-8')

            def source_reader(path, mod=None):
                if mod == 'Neat_Crafting':
                    text = effective(path).read_text(encoding='utf-8')
                elif mod is None:
                    text = self.drop_source if path == DROP_SOURCE else (game / path).read_text(encoding='utf-8')
                elif mod == 'PZSurvivorToolkit':
                    text = (ROOT / 'PZSurvivorToolkit/42' / path).read_text(encoding='utf-8')
                else:
                    raise ValueError(f'Unexpected return source {mod!r} {path}')
                lines = iter(reader_lines(text))
                return self.lua.table(readLine=lambda _: next(lines, None), close=lambda _: None)

            self.lua.globals().neatSourceReader = source_reader
            self.lua.execute("function getFilenameOfClosure(fn) return debug.getinfo(fn, 'S').source end")
            self.lua.globals().neatProof = self.lua.execute(
                (ROOT / 'PZSurvivorToolkit/42/media/lua/shared/PZSurvivorToolkit/SourceProof.lua').read_text()
            )
            self.lua.globals().neatTransferOutcomeSource = (
                ROOT / 'PZSurvivorToolkit/42/media/lua/shared/PZSurvivorToolkit/ActionQueueTransferOutcome.lua'
            ).read_text()
            self.lua.globals().neatTransferObserversSource = (
                ROOT / 'PZSurvivorToolkit/42/media/lua/client/PZSurvivorToolkit/ActionQueueTransfers.lua'
            ).read_text()
        self.lua.execute((ROOT / 'tests/support/neat_native_returns.lua').read_text())

    def test_actual_transfer_capture_and_completion_worker_own_exact_returns(self):
        self.lua.globals().completionReturns()

    def test_smart_store_keeps_output_when_storage_fills_or_disappears(self):
        for unavailable in ('full', 'lost'):
            with self.subTest(unavailable=unavailable):
                self.setUp()
                native = self.lua.globals().selectedSource('client/Neat_Crafting/NC_OutputDestination.lua')
                self.lua.globals().stockSmartStoreFallback(native, unavailable)

    def test_explicit_craft_and_transfer_abort_after_pickup_do_not_start_returns(self):
        self.lua.globals().explicitAbort()

    def test_unrelated_queue_and_unavailable_placement_preserve_recovery(self):
        self.lua.globals().delayedAndUnavailable()

    def test_server_constructor_fields_and_exact_id_replacement(self):
        self.lua.globals().placementFields()

    def test_explicit_native_rejection_preserves_placement_hint(self):
        self.lua.globals().placementRejection()

    def test_start_handcraft_single_all_off_creates_action_only_after_native_barrier(self):
        self.lua.globals().singleCraftBarrier()

    def test_single_transfer_stop_after_pickup_resets_native_panel_once_without_returns(self):
        self.lua.globals().singleTransferStop()

    def test_single_native_completion_returns_surviving_inputs(self):
        self.lua.globals().singleCraftCompletion()


@unittest.skipUnless(os.environ.get('PZ_GAME') and os.environ.get('PZ_NEAT_CRAFTING_SOURCE'),
                     'Requires PZ_GAME and PZ_NEAT_CRAFTING_SOURCE')
class NeatSingleAdapterBehaviorTests(unittest.TestCase):
    # Check the adapter's source pins against the installed files. Closure
    # metadata, live bindings and queue integration are still modeled here.
    adapter_bootstrap = True
    setUp = NeatNativeReturnTests.setUp

    def test_native_pickup_stop_is_released_after_cancel(self):
        source = ROOT / 'PZSurvivorToolkit/42/media/lua/client/PZSurvivorToolkit/ActionQueueNeatCraft.lua'
        self.lua.globals().adapterReleasesPickupStop(source.read_text())

    def test_adapter_binds_native_single_and_enrolls_continuation_before_reader(self):
        source = ROOT / 'PZSurvivorToolkit/42/media/lua/client/PZSurvivorToolkit/ActionQueueNeatCraft.lua'
        self.lua.globals().adapterSingleBehavior(source.read_text())

    def test_native_first_refresh_cannot_grant_edits_for_a_reselected_root_item(self):
        source = ROOT / 'PZSurvivorToolkit/42/media/lua/client/PZSurvivorToolkit/ActionQueueNeatCraft.lua'
        self.lua.globals().adapterInitialReselection(source.read_text())

    def test_waiting_and_ready_barriers_recheck_root_inputs_without_pickups(self):
        source = ROOT / 'PZSurvivorToolkit/42/media/lua/client/PZSurvivorToolkit/ActionQueueNeatCraft.lua'
        self.lua.execute('''
            local behavior = NeatNativeFixture.installAdapter(...)
            PZSurvivorToolkit.ActionQueueCraft.plainHandcraftResources = function(recipe) return recipe end
            local fixture = NeatNativeFixture.startWaitingSingle(false, true)
            local queue, wait = fixture.player.queue, fixture.barrier
            local original = fixture.bagTool
            local id = original:getID()
            local replacement = {}
            for key, value in pairs(original) do replacement[key] = value end

            local function assertProtected(reason)
                local contract = behavior.inspect(wait, {movePlanning = true})
                assert(not (contract.cancelOperation or contract.waitingOrder or contract.interrupt), reason)
            end

            local pending = behavior.inspect(wait, {movePlanning = true})
            assert(pending.cancelOperation and pending.waitingOrder)
            fixture.root.items[id], original.container = nil, nil
            assertProtected('missing root input retained pending edit permission')
            fixture.root.items[id], original.container = replacement, fixture.root
            assertProtected('replacement at the same ID retained pending edit permission')
            assert(queue.queue[1] == fixture.independent and queue.queue[2] == wait)

            table.remove(queue.queue, 1)
            queue.current = wait
            assertProtected('replacement at the same ID retained ready-barrier edit permission')
            fixture.root.items[id] = original
            assert(behavior.inspect(wait).interrupt == 'audited-stop')
            local released = setmetatable({fixture.panel.ncIterationInputs}, {__mode = 'v'})
            assert(NeatNativeFixture.crossBarrier(fixture).Type == 'ISHandcraftAction')
            collectgarbage('collect')
            assert(released[1] == nil, 'native barrier retained its spent iteration snapshot')
        ''', source.read_text())

    def test_exact_book_return_keeps_native_putback_job_while_unrelated_tail_spends_grace(self):
        source = ROOT / 'PZSurvivorToolkit/42/media/lua/client/PZSurvivorToolkit/ActionQueueNeatCraft.lua'
        self.lua.globals().adapterShelfReturnDeferral(source.read_text())

    def batch_cancellation(self, client):
        source = ROOT / 'PZSurvivorToolkit/42/media/lua/client/PZSurvivorToolkit/ActionQueueNeatCraft.lua'
        self.lua.globals().adapterBatchCancellation(source.read_text(), client)

    def test_batch_cancel_before_payment_and_after_one_paid_iteration(self):
        self.batch_cancellation(False)

    def test_host_batch_finish_current_keeps_the_native_receipt_live(self):
        self.batch_cancellation(True)

    def test_later_iteration_uses_new_concrete_inputs_and_preserves_paid_results(self):
        source = ROOT / 'PZSurvivorToolkit/42/media/lua/client/PZSurvivorToolkit/ActionQueueNeatCraft.lua'
        self.lua.globals().adapterLaterBatchCancellation(source.read_text(), False)

    def test_all_iteration_uses_compatible_types_and_keeps_exact_stop_scope(self):
        source = ROOT / 'PZSurvivorToolkit/42/media/lua/client/PZSurvivorToolkit/ActionQueueNeatCraft.lua'
        self.lua.globals().adapterLaterBatchCancellation(source.read_text(), True)

    def test_moved_batch_retains_native_resolver_pickup_confirmation_and_craft_position(self):
        source = (ROOT / 'PZSurvivorToolkit/42/media/lua/client/PZSurvivorToolkit/ActionQueueNeatCraft.lua').read_text()
        for all_compatible in (False, True):
            with self.subTest(all_compatible=all_compatible):
                self.setUp()
                self.lua.globals().adapterLaterBatchCancellation(source, all_compatible, True)

    def test_keep_materialized_return_requires_unpaid_exact_worker_entry(self):
        source = ROOT / 'PZSurvivorToolkit/42/media/lua/client/PZSurvivorToolkit/ActionQueueNeatCraft.lua'
        self.lua.globals().adapterStopMaterializedPutBack(source.read_text(), False)

    def test_keep_materialized_placement_requires_exact_unspent_stock_target(self):
        source = ROOT / 'PZSurvivorToolkit/42/media/lua/client/PZSurvivorToolkit/ActionQueueNeatCraft.lua'
        self.lua.globals().adapterStopMaterializedPlacement(source.read_text())

    def test_unreviewed_native_drop_keeps_active_placement_protected(self):
        self.drop_source += '\n-- changed drop handler\n'
        source = ROOT / 'PZSurvivorToolkit/42/media/lua/client/PZSurvivorToolkit/ActionQueueNeatCraft.lua'
        self.lua.globals().adapterStopMaterializedPlacement(source.read_text(), None, None, True)

    def test_host_placed_keep_only_skips_exact_slot_on_confirmed_cancellation(self):
        source = (ROOT / 'PZSurvivorToolkit/42/media/lua/client/PZSurvivorToolkit/ActionQueueNeatCraft.lua').read_text()
        for outcome in ('canceled', 'completed', 'rejected', 'unknown'):
            with self.subTest(outcome=outcome):
                self.setUp()
                self.lua.globals().neatAcknowledgementsSource = (
                    ROOT / 'PZSurvivorToolkit/42/media/lua/client/PZSurvivorToolkit/ActionQueueAcknowledgements.lua'
                ).read_text()
                self.lua.globals().adapterStopMaterializedPlacement(source, outcome)

    def test_deferred_placement_rechecks_the_exact_stock_entry_and_floor(self):
        source = (ROOT / 'PZSurvivorToolkit/42/media/lua/client/PZSurvivorToolkit/ActionQueueNeatCraft.lua').read_text()
        for floor in ('available', 'full-after'):
            with self.subTest(floor=floor):
                self.setUp()
                self.lua.globals().adapterStopMaterializedPlacement(source, None, floor)

    def test_host_deferred_placement_uses_sealed_outcomes_before_stock_redispatch(self):
        source = (ROOT / 'PZSurvivorToolkit/42/media/lua/client/PZSurvivorToolkit/ActionQueueNeatCraft.lua').read_text()
        for outcome in ('canceled', 'completed', 'rejected', 'unknown'):
            with self.subTest(outcome=outcome):
                self.setUp()
                self.lua.globals().neatAcknowledgementsSource = (
                    ROOT / 'PZSurvivorToolkit/42/media/lua/client/PZSurvivorToolkit/ActionQueueAcknowledgements.lua'
                ).read_text()
                self.lua.globals().adapterStopMaterializedPlacement(source, outcome, 'available')

    def test_fixed_furniture_putback_preserves_the_original_shelf_and_capacity(self):
        source = (ROOT / 'PZSurvivorToolkit/42/media/lua/client/PZSurvivorToolkit/ActionQueueNeatCraft.lua').read_text()
        for moved in (False, True):
            with self.subTest(moved=moved):
                self.setUp()
                self.lua.globals().adapterStopMaterializedPutBack(source, moved, True)

    def test_exact_deferred_putback_survives_captured_tail_but_unrelated_activity_spends_grace(self):
        source = ROOT / 'PZSurvivorToolkit/42/media/lua/client/PZSurvivorToolkit/ActionQueueNeatCraft.lua'
        self.lua.globals().adapterStopMaterializedPutBack(source.read_text(), True)

    def test_pending_putback_edits_preserve_live_native_submission_and_exact_origins(self):
        source = ROOT / 'PZSurvivorToolkit/42/media/lua/client/PZSurvivorToolkit/ActionQueueNeatCraft.lua'
        self.lua.globals().adapterPendingPutBackEdits(source.read_text())

    def test_pending_nested_and_cargo_returns_check_topology_shared_room_and_dispatch(self):
        source = ROOT / 'PZSurvivorToolkit/42/media/lua/client/PZSurvivorToolkit/ActionQueueNeatCraft.lua'
        self.lua.globals().adapterExtendedPendingPutBack(source.read_text())

    def test_keep_pending_placed_tool_proves_original_manual_hint_without_issuing_drop(self):
        source = ROOT / 'PZSurvivorToolkit/42/media/lua/client/PZSurvivorToolkit/ActionQueueNeatCraft.lua'
        self.lua.globals().adapterPendingPlacedPutBack(source.read_text())

    def waiting_preparation(self, approach=False, root_inputs=False):
        source = ROOT / 'PZSurvivorToolkit/42/media/lua/client/PZSurvivorToolkit/ActionQueueNeatCraft.lua'
        self.lua.globals().adapterWaitingPreparationBehavior(source.read_text(), approach, root_inputs)

    def test_waiting_native_pickups_and_barrier_cancel_without_paying_inputs(self):
        self.waiting_preparation()

    def test_waiting_approach_transfer_wait_group_preserves_current_and_tail(self):
        self.waiting_preparation(approach=True)

    def test_wait_only_native_preparation_cancels_without_constructing_a_craft(self):
        self.waiting_preparation(root_inputs=True)

    def test_routed_output_exposes_only_untouched_waiting_cancellation(self):
        source = ROOT / 'PZSurvivorToolkit/42/media/lua/client/PZSurvivorToolkit/ActionQueueNeatCraft.lua'
        for mode in ('bag', 'external', 'ground'):
            for let_complete in (False, True):
                with self.subTest(mode=mode, let_complete=let_complete):
                    self.setUp()
                    self.lua.globals().adapterWaitingCancelOnly(source.read_text(), mode, let_complete)

    def test_item_fluid_input_exposes_only_untouched_waiting_cancellation(self):
        source = ROOT / 'PZSurvivorToolkit/42/media/lua/client/PZSurvivorToolkit/ActionQueueNeatCraft.lua'
        for let_continue in (False, True):
            with self.subTest(let_continue=let_continue):
                self.setUp()
                self.lua.globals().adapterWaitingCancelOnly(source.read_text(), 'inventory', let_continue, 'Fluid')

    def test_routed_output_waits_for_the_exact_reader_before_returning_tools(self):
        source = ROOT / 'PZSurvivorToolkit/42/media/lua/client/PZSurvivorToolkit/ActionQueueNeatCraft.lua'
        self.lua.globals().adapterRoutedReturnDeferral(source.read_text())

    def test_waiting_routed_output_move_requires_the_exact_worn_bag_and_space(self):
        source = ROOT / 'PZSurvivorToolkit/42/media/lua/client/PZSurvivorToolkit/ActionQueueNeatCraft.lua'
        self.lua.globals().adapterWaitingRoutedBagMove(source.read_text())

    def test_exact_carried_fluid_move_requires_the_original_waiting_allocation(self):
        source = ROOT / 'PZSurvivorToolkit/42/media/lua/client/PZSurvivorToolkit/ActionQueueNeatCraft.lua'
        self.lua.globals().adapterWaitingFluidMove(source.read_text())

    def test_other_consume_from_item_resources_remain_protected(self):
        source = ROOT / 'PZSurvivorToolkit/42/media/lua/client/PZSurvivorToolkit/ActionQueueNeatCraft.lua'
        self.lua.globals().adapterWaitingCancelOnly(source.read_text(), 'inventory', False, 'Energy')

    def test_fixed_world_waiting_move_preserves_storage_identity_and_no_walk(self):
        source = ROOT / 'PZSurvivorToolkit/42/media/lua/client/PZSurvivorToolkit/ActionQueueNeatCraft.lua'
        self.lua.globals().adapterWaitingFixedWorldMove(source.read_text())

    def test_cancel_started_fixed_fluid_body_preserves_unspent_fluid(self):
        source = ROOT / 'PZSurvivorToolkit/42/media/lua/client/PZSurvivorToolkit/ActionQueueNeatCraft.lua'
        for client in (False, True):
            with self.subTest(client=client):
                self.setUp()
                self.lua.globals().adapterCancelStartedFluidBody(source.read_text(), client)

    def test_cancel_routed_or_fluid_preparation_after_the_exact_pickup_settles(self):
        source = ROOT / 'PZSurvivorToolkit/42/media/lua/client/PZSurvivorToolkit/ActionQueueNeatCraft.lua'
        for mode, fluid in (('inventory', True), ('bag', False)):
            for client in (False, True):
                with self.subTest(mode=mode, client=client):
                    self.setUp()
                    self.lua.globals().adapterFinishSpecialPickup(source.read_text(), mode, fluid, client)

    def test_started_waiting_only_preparation_keeps_stock_pickup_cleanup(self):
        source = ROOT / 'PZSurvivorToolkit/42/media/lua/client/PZSurvivorToolkit/ActionQueueNeatCraft.lua'
        for mode, consume_fluid in (('inventory', True), ('bag', False)):
            with self.subTest(mode=mode):
                self.setUp()
                self.lua.globals().adapterWaitingOnlyStockStop(source.read_text(), mode, consume_fluid)

    def test_exact_placed_input_supports_only_untouched_waiting_cancellation(self):
        source = ROOT / 'PZSurvivorToolkit/42/media/lua/client/PZSurvivorToolkit/ActionQueueNeatCraft.lua'
        for let_continue in (False, True):
            with self.subTest(let_continue=let_continue):
                self.setUp()
                self.lua.globals().adapterWaitingPlacedInput(source.read_text(), let_continue)

    def test_exact_active_pickup_finishes_before_native_suffix_cleanup(self):
        source = ROOT / 'PZSurvivorToolkit/42/media/lua/client/PZSurvivorToolkit/ActionQueueNeatCraft.lua'
        self.lua.globals().adapterActivePickupBehavior(source.read_text(), False)

    def test_host_active_pickup_requires_live_native_transaction(self):
        source = ROOT / 'PZSurvivorToolkit/42/media/lua/client/PZSurvivorToolkit/ActionQueueNeatCraft.lua'
        self.lua.globals().adapterActivePickupBehavior(source.read_text(), True)

    def test_all_first_pickup_finishes_only_the_original_transfer(self):
        source = ROOT / 'PZSurvivorToolkit/42/media/lua/client/PZSurvivorToolkit/ActionQueueNeatCraft.lua'
        for client in (False, True):
            with self.subTest(client=client):
                self.setUp()
                self.lua.globals().adapterActivePickupBehavior(source.read_text(), client, True)

    def test_all_world_pickup_preserves_original_source_slot_and_pending_transfer(self):
        source = ROOT / 'PZSurvivorToolkit/42/media/lua/client/PZSurvivorToolkit/ActionQueueNeatCraft.lua'
        for client in (False, True):
            for approach in (False, True):
                with self.subTest(client=client, approach=approach):
                    self.setUp()
                    self.lua.globals().adapterAllWorldPickup(source.read_text(), client, approach)

    def test_all_later_pickup_requires_native_payment_for_the_original_prefix(self):
        source = ROOT / 'PZSurvivorToolkit/42/media/lua/client/PZSurvivorToolkit/ActionQueueNeatCraft.lua'
        for client in (False, True):
            with self.subTest(client=client):
                self.setUp()
                self.lua.globals().adapterAllPaidPreparation(source.read_text(), client)

    def merged_pickup_sources(self):
        source = ROOT / 'PZSurvivorToolkit/42/media/lua/client/PZSurvivorToolkit/ActionQueueNeatCraft.lua'
        native = Path(os.environ['PZ_GAME']) / 'media/lua/client/TimedActions/ISInventoryTransferAction.lua'
        merge = native.read_text(encoding='utf-8-sig').split('function ISInventoryTransferAction:canMergeAction', 1)[1]
        merge = 'function ISInventoryTransferAction:canMergeAction' + merge.split(
            '-- This is to support returning crafting ingredients', 1
        )[0]
        return source.read_text(), merge

    def test_moved_all_preserves_cancellation_at_the_original_merged_pickup(self):
        source, merge = self.merged_pickup_sources()
        for client in (False, True):
            with self.subTest(client=client):
                self.setUp()
                self.lua.globals().adapterMergedPreparation(source, merge, client, False, True, None, None, True)

    def test_all_merged_pickups_keep_the_active_payload_and_cut_the_pending_group(self):
        source, merge = self.merged_pickup_sources()
        for client in (False, True):
            for final_group, multi in ((False, False), (True, False), (False, True), (True, True)):
                with self.subTest(client=client, final_group=final_group, multi=multi):
                    self.setUp()
                    self.lua.globals().adapterMergedPreparation(source, merge, client, final_group, multi)

    def test_later_pickups_from_distinct_sources_require_paid_prefix_and_exact_suffix(self):
        source, merge = self.merged_pickup_sources()
        for client in (False, True):
            for outcome in ('cancel', 'continue'):
                with self.subTest(client=client, outcome=outcome):
                    self.setUp()
                    self.lua.globals().adapterMergedPreparation(source, merge, client, False, False, outcome, 'separate')

    def test_mixed_later_pickups_keep_each_run_at_its_native_boundary(self):
        source, merge = self.merged_pickup_sources()
        for client in (False, True):
            for outcome in (None, 'continue'):
                with self.subTest(client=client, outcome=outcome):
                    self.setUp()
                    self.lua.globals().adapterMergedPreparation(source, merge, client, False, True, outcome, 'mixed')

    def test_later_ready_wait_requires_every_paid_mixed_or_separate_pickup(self):
        source, merge = self.merged_pickup_sources()
        for client in (False, True):
            for layout in ('separate', 'mixed'):
                for outcome in ('cancel-ready', 'unproved-ready'):
                    with self.subTest(client=client, layout=layout, outcome=outcome):
                        self.setUp()
                        self.lua.globals().adapterMergedPreparation(source, merge, client, False,
                                                                   layout == 'mixed', outcome, layout)

    def test_later_world_pickup_requires_fixed_origin_until_settlement(self):
        source, merge = self.merged_pickup_sources()
        for client in (False, True):
            for outcome in (None, 'cancel', 'continue'):
                with self.subTest(client=client, outcome=outcome):
                    self.setUp()
                    self.lua.globals().adapterMergedPreparation(source, merge, client, False, True, outcome, True)

    def test_all_input_ready_wait_preserves_paid_pickups_and_owns_only_its_continuation(self):
        source, merge = self.merged_pickup_sources()
        for client, outcomes in ((False, ('cancel', 'continue', 'failed')),
                                 (True, ('cancel', 'continue', 'failed', 'rejected'))):
            for outcome in outcomes:
                with self.subTest(client=client, outcome=outcome):
                    self.setUp()
                    self.lua.globals().adapterMergedPreparation(source, merge, client, False, True, outcome)

    def test_routed_host_stop_selects_one_stock_callback_after_native_receipt(self):
        client = ROOT / 'PZSurvivorToolkit/42/media/lua/client/PZSurvivorToolkit'
        adapter = (client / 'ActionQueueNeatCraft.lua').read_text()
        lifecycle = (client / 'ActionQueueLifecycle.lua').read_text()
        diagnostics = (client.parents[1] / 'shared/PZSurvivorToolkit/CompatibilityDiagnostics.lua').read_text()
        native = (Path(os.environ['PZ_GAME']) / 'media/lua' / HANDCRAFT_SOURCE).read_bytes()
        self.assertEqual(hashlib.sha256(native).hexdigest(), HANDCRAFT_SHA256)
        for mode, outcome in (('external', 'completed'), ('ground', 'native-completed'),
                              ('ground', 'canceled'), ('external', 'rejected'), ('ground', 'unknown')):
            with self.subTest(mode=mode, outcome=outcome):
                self.setUp()
                self.lua.globals().adapterRoutedCraftStop(
                    adapter, native.decode('utf-8-sig'), lifecycle, diagnostics, mode, outcome,
                )

    def active_craft(self, client):
        source = ROOT / 'PZSurvivorToolkit/42/media/lua/client/PZSurvivorToolkit/ActionQueueNeatCraft.lua'
        native = (Path(os.environ['PZ_GAME']) / 'media/lua' / HANDCRAFT_SOURCE).read_bytes()
        self.assertEqual(hashlib.sha256(native).hexdigest(), HANDCRAFT_SHA256,
                         'Review native Handcraft stop ordering on changed source')
        self.lua.globals().adapterActiveCraftBehavior(source.read_text(), native.decode('utf-8-sig'), client)

    def test_active_single_craft_requires_started_paid_inputs_and_native_cancel_order(self):
        self.active_craft(False)

    def test_host_active_single_craft_requires_exact_started_receipt(self):
        self.active_craft(True)
