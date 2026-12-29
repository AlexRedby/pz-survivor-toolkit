local Proof = require 'PZSurvivorToolkit/SourceProof'
local KeepPicker = {}
local pickerFile = 'NC_InputSwitch_Panel.lua'
local slotFile = 'NC_CraftInput_Slot.lua'
local pickerMethod = 'onItemGroupDoubleClick'
local pickerPrototype = {
    fingerprint = 'a5eaa6857ca05b0ecb21b33af786cd632a29b2b8416808555e5b25519075d9ee',
    parameters = 4, upvalues = 0, captures = {},
}
local craftChainPicker = {
    fingerprint = '3e846b73fe85c6cb1b386339023dbbe2c2c411a24d24f6d0fd7b3a79a628b330',
    parameters = 1, vararg = true, upvalues = 3,
    captures = {{slot = 1, test = 'closure', recipe = pickerPrototype}},
}

local function checkedCallback(picker)
    local callback = picker[pickerMethod]
    assert(type(callback) == 'function' and callback == Proof.own(NC_InputSwitch_Panel, pickerMethod),
        'Neat Keep picker double-click is not bound to the panel class')
    local wrapped = Proof.closure(callback, 'CraftChainRecipes.lua')
    local source = getFilenameOfClosure(callback)
    assert(wrapped or Proof.closure(callback, pickerFile),
        'Neat Keep picker double-click has an unexpected source: ' .. tostring(source))
    -- Craft Chains records explicit picker choices even when the queue is off.
    -- Keep its wrapper in the invocation and verify the native body it captures.
    assert(type(toolkitLuaCaptureFactsApiMatches) == 'function' and type(toolkitLuaCaptureFactsMatch) == 'function'
        and toolkitLuaCaptureFactsApiMatches(toolkitLuaCaptureFactsMatch) == true,
        'Neat Keep picker cannot verify the loaded callback with the native capture API')
    assert(toolkitLuaCaptureFactsMatch(callback, wrapped and craftChainPicker or pickerPrototype) == true,
        wrapped and 'Neat Keep picker Craft Chains wrapper or captured Neat callback differs'
            or 'Neat Keep picker loaded Neat callback differs')
    return callback
end

function KeepPicker.select(panel, input, item)
    assert(input:isKeep() and not input:hasConsumeFromItem() and not input:hasCreateToItem(),
        'Neat picker fixture input is not a pure Keep slot')
    local id, fullType = item:getID(), item:getFullType()
    assert(fullType == 'Base.Hammer', 'Neat Keep picker fixture expected a Hammer')
    local slot
    for _, candidate in ipairs(panel.craftInputPanel.inputItems) do
        if candidate.inputScript == input then slot = candidate; break end
    end
    assert(slot, 'Neat Keep picker cannot find the slot for the recipe input')
    assert(getmetatable(slot) == NC_CraftInput_Slot, 'Neat Keep picker slot class differs')
    assert(slot.logic == panel.logic, 'Neat Keep picker slot has a different crafting logic owner')
    assert(Proof.closure(slot.onMouseDown, slotFile), 'Neat Keep picker slot click source differs')
    assert(slot:onMouseDown(slot:getWidth() / 2, slot:getHeight() / 2) == true,
        'Neat Keep slot rejected the opening click')

    local picker = assert(panel.InputSwitchPanel, 'Neat Keep slot did not open the picker')
    assert(getmetatable(picker) == NC_InputSwitch_Panel, 'Neat Keep picker class differs')
    assert(picker.HandCraftPanel == panel and picker.logic == panel.logic,
        'Neat Keep picker has a different crafting logic or panel owner')
    assert(picker.logic:getManualSelectInputScriptFilter() == input, 'Neat Keep picker opened for a different input')
    assert(Proof.matches('media/lua/client/Neat_Crafting/' .. pickerFile, 2446036398, 'Neat_Crafting', true),
        'Neat Keep picker file checksum differs: ' .. pickerFile)
    local selectItem = checkedCallback(picker)
    assert(Proof.closure(picker.loadInputscriptItems, pickerFile), 'Neat Keep picker row loader source differs')
    picker:loadInputscriptItems()
    local groupIndex
    for index, row in ipairs(picker.InputscriptItems) do
        for _, available in ipairs(row.AvailableItems or {}) do
            if available == item then groupIndex = index; break end
        end
        if groupIndex then break end
    end
    assert(groupIndex, 'Neat Keep picker has no live row for the exact Hammer ID ' .. tostring(id))
    assert(NC_InputUseFilter.getPreferredKeepSelection(panel.logic, input) == nil,
        'Neat Keep picker already had an explicit Hammer selection before the double-click')
    assert(selectItem(picker, groupIndex, item, false) == true,
        'Neat Keep picker double-click rejected the exact Hammer ID ' .. tostring(id))

    local preferred = assert(NC_InputUseFilter.getPreferredKeepSelection(panel.logic, input),
        'Neat Keep picker did not record an explicit Hammer selection')
    assert(preferred.id == id and preferred.keepIds and preferred.keepIds[id],
        'Neat Keep picker recorded a different Hammer ID: ' .. tostring(preferred.id))
    assert(preferred.keepTypes[fullType], 'Neat Keep picker recorded a different tool type')
    local applied = assert(panel.logic:getRecipeData():getDataForInputScript(input),
        'Neat Keep picker has no applied data for the Hammer slot')
    assert(applied:getAppliedItemsCount() == 1, 'Neat Keep picker did not apply exactly one Hammer')
    assert(applied:getAppliedItem(0) == item, 'Neat Keep picker applied a different Hammer')
    slot:onMouseDown(slot:getWidth() / 2, slot:getHeight() / 2)
    assert(not panel.InputSwitchPanel and not panel.logic:getManualSelectInputScriptFilter(),
        'Neat Keep slot click did not close the picker and clear its input filter')
    return {callback = 'NC_InputSwitch_Panel.onItemGroupDoubleClick', id = id, kind = fullType, iterationIds = {}}
end

local function forInput(entries, input)
    for _, entry in ipairs(entries or {}) do
        if entry.script == input then return entry end
    end
end

function KeepPicker.capture(proof, owner, batch)
    local input = owner.logic:getRecipe():getInputs():get(1)
    local lock = assert(forInput(batch.keepLocks, input), 'Neat batch has no Keep lock for the Hammer slot')
    assert(lock.explicit == true, 'Neat batch did not retain the explicit Hammer selection')
    assert(lock.preferredId == proof.id and lock.ids[proof.id],
        'Neat batch Keep lock has a different Hammer ID: ' .. tostring(lock.preferredId))
    assert(lock.types[proof.kind], 'Neat batch Keep lock has a different tool type')
    local entry = assert(forInput(owner.ncIterationInputs, input), 'Neat first iteration has no Hammer snapshot')
    assert(#entry.items == 1, 'Neat first iteration snapshot did not select exactly one Hammer')
    assert(entry.items[1].id == proof.id,
        'Neat first iteration snapshot changed the Hammer ID: ' .. tostring(entry.items[1].id))
    proof.snapshotId = entry.items[1].id
end

function KeepPicker.observe(proof, action)
    local recipe = action.craftRecipe
    local input = recipe:getInputs():get(1)
    local index = recipe:getIndexForIO(input)
    local iteration = #proof.iterationIds + 1
    local prefix = 'Neat Keep iteration ' .. tostring(iteration) .. ' '
    local chosen = assert(action.manualInputs and action.manualInputs[index], prefix .. 'has no manual Hammer selection')
    assert(chosen:size() == 1, prefix .. 'did not request exactly one Hammer')
    local item = assert(chosen:get(0), prefix .. 'has no requested Hammer')
    assert(item:getID() == proof.id and item:getFullType() == proof.kind,
        prefix .. 'requested a different tool ID or type: ' .. tostring(item:getID()) .. ' ' .. item:getFullType())
    local logic = assert(action.logic, prefix .. 'has no started crafting logic')
    assert(logic:getRecipe() == recipe and logic:getPlayer() == action.character, prefix .. 'has a different crafting owner')
    local applied = assert(logic:getRecipeData():getDataForInputScript(input), prefix .. 'has no applied Hammer slot')
    assert(applied:getAppliedItemsCount() == 1, prefix .. 'did not apply exactly one Hammer')
    local actual = assert(applied:getAppliedItem(0), prefix .. 'has no applied Hammer')
    assert(actual:getID() == proof.id and actual:getFullType() == proof.kind,
        prefix .. 'applied a different tool ID or type: ' .. tostring(actual:getID()) .. ' ' .. actual:getFullType())
    proof.iterationIds[iteration] = actual:getID()
end

return KeepPicker
