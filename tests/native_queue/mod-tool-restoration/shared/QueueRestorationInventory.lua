local Inventory = {}

function Inventory.find(player, id)
    return player:getInventory():getItemById(id)
end

function Inventory.same(a, b)
    if type(a) ~= type(b) then return false end
    if type(a) ~= 'table' then return a == b end
    for key, value in pairs(a) do
        if not Inventory.same(value, b[key]) then return false end
    end
    for key in pairs(b) do
        if a[key] == nil then return false end
    end
    return true
end

return Inventory
