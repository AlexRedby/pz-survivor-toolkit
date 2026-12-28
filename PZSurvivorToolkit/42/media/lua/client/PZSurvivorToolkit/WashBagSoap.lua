-- WashFix chooses one noSoap flag while building the menu. A bag batch
-- can outlive that stock. Only follow the selected garment through its own
-- pickup and WMI inventory waits. The native wash owns all physical effects.
local Bag = {}

function Bag.group(label, selected)
    -- The same WMI callback handles individual items. Even one item can be
    -- an aggregate when the water budget cuts the selection short.
    if type(label) ~= "string" then return false end
    local prefix, count, total = label:match("^(.*) %((%d+)/(%d+)%)$")
    return prefix ~= nil and tonumber(count) == #selected and tonumber(total) >= #selected
        and (prefix == getText("IGUI_ItemCat_Clothing")
            or prefix == getText("ContextMenu_All") .. " " .. getText("IGUI_PlayerStats_Type"))
end

-- WashFix's clothing category and the native covered-parts soap branch
-- both include a spare bag. This does not grant clothing edit permissions.
local function garment(item)
    if not (instanceof(item, "Clothing") or instanceof(item, "InventoryContainer"))
        or not item.getItemAfterCleaning then return false end
    local after = item:getItemAfterCleaning()
    return after == nil or after == ""
end

function Bag.pickup(origin, action)
    local item = action.item
    -- All recomputes noSoap from the live water plan before making its pickup.
    if not garment(item) or action.character ~= origin.character or action.destContainer ~= origin.root
        or action.wmiWillTransform or type(action.wmiNoSoap) ~= "boolean"
        or not origin.aggregate and action.wmiNoSoap ~= origin.noSoap then return end
    local expected = origin.inputs[item:getID()]
    if not expected or item ~= expected.item or item:getFullType() ~= expected.fullType
        or action.srcContainer ~= expected.source or action.wmiOriginalContainer ~= expected.source then return end
    local bag = expected.source:getContainingItem()
    if not instanceof(bag, "InventoryContainer") or not origin.character:isEquipped(bag)
        or bag:getInventory() ~= expected.source then return end
    return {transfer = action, character = origin.character, root = origin.root, sink = origin.sink,
        id = item:getID(), fullType = expected.fullType}
end

function Bag.matches(pickup, action)
    local item = action.item
    return action.character == pickup.character and action.sink == pickup.sink and garment(item)
        and item:getID() == pickup.id and item:getFullType() == pickup.fullType
        and pickup.character:getInventory() == pickup.root and item:getContainer() == pickup.root
        and not action.wmiReturnContainer and not action.wmiWaterOverride
end

function Bag.refresh(action, soaps)
    -- Vanilla uses the last available dose even if it cannot cover every stain.
    local noSoap = ISWashClothing.GetSoapRemaining(soaps) <= 0
    action.soaps = soaps
    if action.noSoap ~= noSoap then
        action.noSoap = noSoap
        action.maxTime = action:getDuration()
    end
end

return Bag
