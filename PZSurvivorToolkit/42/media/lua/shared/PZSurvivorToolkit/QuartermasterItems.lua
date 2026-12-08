-- Exact rules carry stable script IDs. Unmarked keys retain the original
-- display-name semantics of old worlds/imports; never infer an ID from a label.
local Items = {}
local PREFIX = "__PZST_ITEM_TYPE__:"

function Items.key(fullType)
    if type(fullType) ~= "string" or fullType == "" then return nil end
    return PREFIX .. fullType
end

function Items.fullType(key)
    if type(key) == "string" and key:sub(1, #PREFIX) == PREFIX then
        local id = key:sub(#PREFIX + 1)
        if id ~= "" then return id end
    end
end

function Items.matches(set, fullType, legacyName)
    if not set then return false end
    local key = Items.key(fullType)
    return (key and set[key]) or (legacyName and not Items.fullType(legacyName) and set[legacyName]) or false
end

return Items
