-- These tests exercise stock Neat callbacks outside a captured progressive
-- batch. test_action_queue_compat checks real adapter installation and guards.
local batch = ...
local function loadModule(name, source)
    assert(loadstring(source, '@client/Neat_Crafting/' .. name .. '.lua'))()
end
if batch then
    local events = Events
    Events = {OnTick = {Add = function() end}}
    loadModule('NC_VanillaInputTransfer', NativeNeatTransferSource)
    loadModule('NC_OutputDestination', NativeNeatOutputSource)
    loadModule('NC_BatchGameSpeed', NativeNeatSpeedSource)
    Events = events
end
loadModule('NC_CraftActionPanel', NativeNeatCraftPanelSource)
assert(NC_CraftActionPanel)
