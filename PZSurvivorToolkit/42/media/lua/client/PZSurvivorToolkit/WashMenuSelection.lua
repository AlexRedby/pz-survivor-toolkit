-- Capture what the verified WashFix menu actually offered. An unchanged
-- selection can own clothing completion. A changed endpoint may still use
-- the native approach without discarding its sibling actions.
local Proof = require "PZSurvivorToolkit/SourceProof"
local BagSoap = require "PZSurvivorToolkit/WashBagSoap"
local Selection = {}

local washClothingCapability, washBatchCapability = {}, {}
local function empty(values)
    for _ in pairs(values) do return false end
    return true
end

local function items(args)
    if args.n == 6 and args[4] == nil and type(args[5]) == "boolean" then
        return args[3]
    end
    local data = args[3]
    if args.n ~= 5 or type(args[4]) ~= "boolean" or type(data) ~= "table" or getmetatable(data)
        or type(data.washYourself) ~= "boolean" or type(data.bandageItems) ~= "table"
        or getmetatable(data.bandageItems) then return end
    for key in pairs(data) do
        if key ~= "washYourself" and key ~= "regularItems" and key ~= "bandageItems" then return end
    end
    if type(data.regularItems) ~= "table"
        or #data.regularItems + #data.bandageItems + (data.washYourself and 1 or 0) < 2 then return end
    return data.regularItems, data
end
function Selection.capture(callback, character, sink, args, label)
    if not Proof.closure(callback, "WMI_WashingSubmenus.lua") or not instanceof(character, "IsoGameCharacter")
        or not instanceof(sink, "IsoObject") or args[1] ~= sink then return end
    local selected, aggregate = items(args)
    if type(selected) ~= "table" or getmetatable(selected) then return end
    local group = aggregate ~= nil or BagSoap.group(label, selected)
    local root, fromBag = character:getInventory(), false
    local count, inputs, ordinary = 0, {}, not aggregate or empty(aggregate.bandageItems)
    for key, item in pairs(selected) do
        if type(key) ~= "number" or key < 1 or key % 1 ~= 0 or key > #selected
            or not instanceof(item, "InventoryItem") or not item.getItemAfterCleaning then return end
        local after = item:getItemAfterCleaning()
        local clothing = instanceof(item, "Clothing") and (after == nil or after == "")
        if not group and not clothing then return end
        if not clothing then ordinary = false end
        local id, fullType, container = item:getID(), item:getFullType(), item:getContainer()
        if inputs[id] or not container then return end
        if container ~= root then fromBag = true end
        inputs[id] = {item = item, fullType = fullType, source = container, position = key, afterType = after}
        count = count + 1
    end
    if count == 0 or count ~= #selected then return end
    -- No regular items means every native approach keeps prior work; do not declare replacement.
    return {capability = ordinary and washClothingCapability or washBatchCapability, character = character, sink = sink,
        root = root, inputs = inputs, count = count, arguments = args, selected = selected,
        bagGroup = group and fromBag, noSoap = args[aggregate and 4 or 5],
        aggregate = aggregate, washYourself = aggregate and aggregate.washYourself,
        bandageItems = aggregate and aggregate.bandageItems, transfers = {}}
end

-- Check both decisions in the same pass. Only the second permits ownership
-- of item effects, including the late soap choice on a bag pickup.
function Selection.match(origin, args)
    if not origin or args.n < origin.arguments.n + 1 or args.n > 11 or args[1] ~= origin.character
        or origin.character:getInventory() ~= origin.root then return false end
    for i = 1, origin.arguments.n do if args[i + 1] ~= origin.arguments[i] then return false end end
    -- Native ISContextMenu invokes all ten parameter slots, including trailing nils.
    for i = origin.arguments.n + 2, args.n do if args[i] ~= nil then return false end end
    local selected, aggregate = items(origin.arguments)
    if selected ~= origin.selected or aggregate ~= origin.aggregate or getmetatable(selected)
        or aggregate and (aggregate.washYourself ~= origin.washYourself or aggregate.bandageItems ~= origin.bandageItems) then return false end
    local count, exact = 0, not Selection.clothing(origin) or not aggregate or empty(aggregate.bandageItems)
    for key, item in pairs(selected) do
        if type(key) ~= "number" or key < 1 or key % 1 ~= 0 or key > #selected
            or not instanceof(item, "InventoryItem") or not item.getItemAfterCleaning then return false end
        local expected, after = origin.inputs[item:getID()], item:getItemAfterCleaning()
        if not expected or expected.item ~= item or expected.position ~= key or expected.fullType ~= item:getFullType() then return false end
        if expected.source ~= item:getContainer() or after ~= expected.afterType then exact = false end
        count = count + 1
    end
    if count ~= origin.count then return false end
    return true, exact
end

function Selection.clothing(origin)
    return origin and origin.capability == washClothingCapability
end

function Selection.clothingAction(origin, action, class)
    if not Selection.clothing(origin) or action.character ~= origin.character
        or action.character:getInventory() ~= origin.root then return false end
    if class.Type == "WMI_WaitForInvUpdate" then return origin.transfers[action.wmiTransferAction] == true end
    if class ~= ISInventoryTransferAction and class ~= ISWashClothing then return false end
    local item = action.item
    if not instanceof(item, "Clothing") or not item.getItemAfterCleaning then return false end
    local expected, after = origin.inputs[item:getID()], item:getItemAfterCleaning()
    if not expected or item:getFullType() ~= expected.fullType or after ~= nil and after ~= "" then return false end
    if class == ISWashClothing then
        return action.sink == origin.sink and action.wmiReturnContainer == nil and action.wmiWaterOverride == nil
    end
    local pickup = action.srcContainer == expected.source and action.destContainer == origin.root
    local returning = action.srcContainer == origin.root and action.destContainer == expected.source
    if not pickup and not returning then return false end
    return true
end

return Selection
