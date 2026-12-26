-- Reuse the existing behavior vectors with the game's table lookup contract.
-- This checks Lua ownership, not rendering, packets or live-game scheduling.
-- Native JVM checks retain the actual engine rawget. Only Lua 5.1 needs
-- this bounded emulation to expose the same inherited-member mistakes.
if not NativeFilenameOfClosure then
    local stockRawget=rawget
    rawget=function(value,key)
        local member=stockRawget(value,key)
        if member~=nil then return member end
        local parent=getmetatable(value)
        if type(parent)=="table" then return rawget(parent,key) end
        return nil
    end
end
NativeKahluaTableLookup=true
local cases={
    OwnershipEditLookup="test_action_queue_lookup.lua",
    OwnershipReturnSources="test_action_queue_deferred_sources.lua",
    OwnershipBulkTransfer="test_bulk_transfer_binding.lua",
    OwnershipTransferBindings="test_action_queue_transfer_bindings.lua",
    OwnershipCartTransfer="test_action_queue_cart_transfer_binding.lua",
    OwnershipRadio="test_action_queue_edit_adapters.lua",
    OwnershipItems="test_action_queue_item_edit_adapters.lua",
    OwnershipMedia="test_action_queue_media.lua",
    OwnershipRecovery="test_action_queue_recovery_adapters.lua",
    OwnershipGenerators="test_action_queue_generators.lua",
    OwnershipApproach="test_action_queue_vegetation.lua",
    OwnershipHealth="test_action_queue_health.lua",
    OwnershipLifecycle="test_action_queue_lifecycle.lua",
    OwnershipSettlement="test_action_queue_settlement.lua",
    OwnershipGrooming="test_action_queue_grooming.lua",
    OwnershipTextBinding="test_action_queue_text_binding.lua",
    OwnershipGroomingPending="test_action_queue_grooming_pending.lua",
    OwnershipGroomingCosts="test_action_queue_grooming_costs.lua",
    OwnershipGroomingRecovery="test_action_queue_grooming_recovery.lua",
    OwnershipMakeup="test_action_queue_makeup.lua",
    OwnershipMakeupSync="test_action_queue_makeup_sync.lua",
    OwnershipGroomingActive="test_action_queue_grooming_active.lua",
    OwnershipAnimalStops="test_action_queue_animal_stops.lua",
    OwnershipHands="test_action_queue_hands.lua",
    OwnershipHandRestoration="test_action_queue_hand_restoration.lua",
    OwnershipReturnSuccess="test_action_queue_return_success.lua",
    OwnershipRazorRestoration="test_action_queue_razor_restoration.lua",
    OwnershipCleanupFailure="test_action_queue_cleanup_failure.lua",
    OwnershipEquip="test_action_queue_equip.lua",
    OwnershipTidyIntent="test_action_queue_tidy_intent.lua",
    OwnershipHandEffects="test_action_queue_hand_effects.lua",
    OwnershipPreparationCancel="test_action_queue_preparation_cancel.lua",
    OwnershipProjectionCases="test_action_queue_edit_model.lua",
}
for flag,name in pairs(cases)do
    if _G[flag]then
        assert(NativeActionRoot,"ownership behavior vectors require native sources")
        assert(loadfile(ProjectRoot.."/tests/"..name))()
        if flag=="OwnershipProjectionCases"then
            assert(loadfile(ProjectRoot.."/tests/test_action_queue_deferred_model.lua"))()
            assert(loadfile(ProjectRoot.."/tests/test_action_queue_edit_transition.lua"))()
        end
        print("Kahlua ownership vectors passed: "..flag)
        return
    end
end
local Proof=assert(loadfile(ProjectRoot.."/PZSurvivorToolkit/42/media/lua/shared/PZSurvivorToolkit/SourceProof.lua"))()
local parent={callback=function()end,flag=true};parent.__index=parent
local child=setmetatable({value=false},parent)
assert(rawget(child,"callback")==parent.callback,"fixture does not model Kahlua inherited rawget")
assert(type(Proof.own)=="function","shared owned-member lookup missing")
assert(Proof.own(child,"callback")==nil and Proof.own(child,"flag")==nil,"inherited fields were treated as owned")
assert(Proof.own(child,"value")==false,"owned false value was lost")
assert(select("#",Proof.own(child,"absent"))==1,"absent owned field must return one explicit nil")
child.callback=parent.callback
assert(Proof.own(child,"callback")==parent.callback,"owned native alias was lost")
print("Kahlua owned-member lookup preserves absence, false and explicit aliases.")
