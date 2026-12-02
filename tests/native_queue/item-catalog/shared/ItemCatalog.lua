-- Test-only planning and native item preparation; no world writes in this module.
local Catalog = {world = 'PZSTItemCatalog', version = 1, perCrate = 80}

function Catalog.list(scripts)
    local result, seen, skipped = {}, {}, 0
    for i = 0, scripts:size() - 1 do
        local script = scripts:get(i)
        local fullType = script:getFullName()
        if script:isHidden() or script:getObsolete() then
            skipped = skipped + 1
        elseif not seen[fullType] then
            seen[fullType] = true
            result[#result + 1] = {fullType = fullType, name = script:getDisplayName()}
        end
    end
    table.sort(result, function(a, b)
        return a.name == b.name and a.fullType < b.fullType or a.name < b.name
    end)
    return result, skipped
end

function Catalog.pack(groups, label)
    local categories, crates = {}, {}
    for category in pairs(groups) do categories[#categories + 1] = category end
    table.sort(categories, function(a, b)
        local left, right = label(a), label(b)
        return left == right and a < b or left < right
    end)
    for _, category in ipairs(categories) do
        local items = groups[category]
        local pages = math.ceil(#items / Catalog.perCrate)
        for page = 1, pages do
            local crate = {category = category, label = label(category), items = {}}
            if pages > 1 then crate.label = crate.label .. ' (' .. page .. '/' .. pages .. ')' end
            for i = (page - 1) * Catalog.perCrate + 1, math.min(page * Catalog.perCrate, #items) do
                crate.items[#crate.items + 1] = items[i]
            end
            crates[#crates + 1] = crate
        end
    end
    assert(#crates > 0, 'No playable items in the loaded scripts')
    local columns = math.ceil(math.sqrt(#crates))
    local rows = math.ceil(#crates / columns)
    assert(columns <= 40 and rows <= 40, 'Catalogue exceeds the loaded test platform')
    for index, crate in ipairs(crates) do
        crate.dx, crate.dy = 2 + ((index - 1) % columns) * 2, 2 + math.floor((index - 1) / columns) * 2
    end
    return crates, columns * 2 + 3, rows * 2 + 3
end

function Catalog.tsv(value)
    return tostring(value or ''):gsub('[\t\r\n]', ' ')
end

function Catalog.scriptType(item)
    -- Moveable.load may replace the instance type with a world sprite on reload.
    local script = item:getScriptItem()
    return script and script:getFullName() or item:getFullType()
end

function Catalog.itemForCrate(fullType, crate)
    local ok, item = pcall(instanceItem, fullType)
    if not ok or not item then return nil, tostring(item) end
    -- AddItem bypasses the native transfer rules. A bare live-animal carrier,
    -- for example, cannot go in a crate and cannot serialize without its animal.
    if not crate:isItemAllowed(item) then return nil, 'native crate rejects item' end
    -- A bare native corpse is a runtime placeholder, not a complete saved item.
    -- Food.load initializes animal icons by loading its corpse byteData. Without
    -- it, that loader creates a new animal and calls Lua setAnimalBodyData on the
    -- World Streamer thread. Materialize native corpse state here on the main
    -- fixture tick. A nil square keeps the body out of the world. The native
    -- predicates cover human placeholders too, without hardcoding full types.
    if (item:isAnimalCorpse() or item:isHumanCorpse()) and not item:getByteData() then
        local prepared, body = pcall(item.createAndStoreDefaultDeadBody, item, nil)
        if not prepared or not body or not item:getByteData() then
            return nil, 'native corpse initialization failed: ' .. tostring(body)
        end
    end
    return item
end

-- Cardinal connectivity uses the engine's actual standing/collision checks.
-- The adapter also lets offline tests reject disconnected, apparently free aisles.
function Catalog.access(record, startX, startY, squareAt)
    local function key(x, y) return x .. ',' .. y end
    local function inside(x, y)
        return x >= record.minX and y >= record.minY
            and x < record.minX + record.width and y < record.minY + record.height
    end
    local start = assert(squareAt(startX, startY), 'Catalogue start tile absent')
    assert(start:canStand() and start:isFree(false), 'Catalogue start tile blocked')
    local visited, queue, cursor = {[key(startX, startY)] = true}, {{x = startX, y = startY, square = start}}, 1
    local offsets = {{1, 0}, {-1, 0}, {0, 1}, {0, -1}}
    while queue[cursor] do
        local point = queue[cursor]; cursor = cursor + 1
        for _, offset in ipairs(offsets) do
            local x, y = point.x + offset[1], point.y + offset[2]
            if inside(x, y) and not visited[key(x, y)] then
                local square = squareAt(x, y)
                if square and square:canStand() and square:isFree(false)
                    and not point.square:isBlockedTo(square) and not square:isBlockedTo(point.square) then
                    visited[key(x, y)] = true
                    queue[#queue + 1] = {x = x, y = y, square = square}
                end
            end
        end
    end
    local targets = {}
    for i, crate in ipairs(record.crates) do
        for _, offset in ipairs(offsets) do
            local x, y = crate.x + offset[1], crate.y + offset[2]
            if visited[key(x, y)] then targets[i] = {x = x, y = y}; break end
        end
        assert(targets[i], 'Catalogue crate has no connected aisle: ' .. tostring(crate.name))
    end
    return targets, #queue
end

return Catalog
