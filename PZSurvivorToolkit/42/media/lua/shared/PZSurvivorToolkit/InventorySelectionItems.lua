local Selection = {}

function Selection.visit(rows, visitItem)
    for _, row in ipairs(rows or {}) do
        if type(row) ~= "table" then
            visitItem(row)
        elseif row.type ~= "separator" then
            if row.items then
                -- Native stacks include a representative before the actual items.
                local first = row.cleanUILargeStackOptimized and 1 or row.cleanUIFirstActualIndex or 2
                for index = first, #row.items do visitItem(row.items[index]) end
            else
                visitItem(row)
            end
        end
    end
end

function Selection.items(rows)
    local items, seen = {}, {}
    Selection.visit(rows, function(item)
        if instanceof(item, "InventoryItem") and not seen[item] then
            items[#items + 1], seen[item] = item, true
        end
    end)
    return items
end

return Selection
