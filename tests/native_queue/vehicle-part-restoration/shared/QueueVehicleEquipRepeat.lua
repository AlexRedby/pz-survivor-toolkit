local Json = require 'QueueHealthEvents'
local E = {case='equip-repeated-wrench', module='VehicleEquipRepeatTest'}
local types = {bag='Base.Bag_Military', paid='Base.Pen', wrench='Base.Wrench', tail='Base.Pencil'}

function E.raw(event, value)
    print('[VEHICLE_PART_RESTORATION] ' .. event .. ' ' .. Json.encode(value))
end

function E.snapshot(player, ids)
    local root = player:getInventory()
    local result, matches = {case=E.case, items={}}, {}
    local keys = {}
    for key, id in pairs(ids) do
        keys[id] = key
        result.items[key] = {id=id, copies=0, type=false, source='missing'}
    end
    local function scan(container, source)
        local inventory = container:getItems()
        for index = 0, inventory:size() - 1 do
            local item = inventory:get(index)
            local key = keys[item:getID()]
            if key then
                local row = result.items[key]
                row.copies = row.copies + 1
                row.source, row.type, matches[key] = source, item:getFullType(), item
            end
            if instanceof(item, 'InventoryContainer') then
                scan(item:getItemContainer(), source == 'root' and key == 'bag' and 'bag' or 'other')
            end
        end
    end
    scan(root, 'root')
    local primary, secondary = player:getPrimaryHandItem(), player:getSecondaryHandItem()
    result.primary = primary and primary:getID() or false
    result.secondary = secondary and secondary:getID() or false
    result.exactPrimary = primary ~= nil and primary == matches.wrench and result.items.wrench.copies == 1
    return result, matches
end

function E.prepare(player)
    local ids, owned, root = {}, {}, player:getInventory()
    for _, key in ipairs({'bag', 'paid', 'wrench', 'tail'}) do
        local item = assert(root:AddItem(types[key]))
        ids[key], owned[#owned + 1] = item:getID(), item
    end
    local baseline = E.snapshot(player, ids)
    if isServer() then
        for _, item in ipairs(owned) do sendAddItemToContainer(root, item) end
    end
    return {case=E.case, ids=ids, baseline=baseline, player=player:getOnlineID()}
end

return E
