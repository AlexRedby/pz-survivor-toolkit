local Proof = require "PZSurvivorToolkit/SourceProof"
local TextFile = require "PZSurvivorToolkit/TextFile"
local Snapshots = {}
local MAX_GENERATION = 2147483646

local function footer(lines, count, generation, limit)
    local index = 0
    local hash = Proof.checksum({readLine = function()
        index = index + 1
        if index <= count then return lines[index] end
    end}, false, limit)
    if hash then return string.format("END|%d|%.0f", generation, hash) end
end

function Snapshots.sealed(lines, generation, limit)
    if not generation or generation < 1 or generation > MAX_GENERATION then return false end
    local expected = footer(lines, #lines - 1, generation, limit)
    return expected ~= nil and lines[#lines] == expected
end

function Snapshots.sameLines(a, b)
    if type(a) ~= "table" or type(b) ~= "table" or #a ~= #b then return false end
    for index, line in ipairs(a) do if line ~= b[index] then return false end end
    for index, line in pairs(b) do if line ~= a[index] then return false end end
    return true
end

local function read(store, slot)
    return TextFile.readLines(store.files[slot], store.limit, store.maxLine)
end

-- Read both slots before selecting one. I/O and unsupported-format errors
-- propagate, even when the opposite slot holds a valid snapshot.
function Snapshots.load(store)
    local a, b = read(store, 1), read(store, 2)
    local first, second = store.parse(a, 1), store.parse(b, 2)
    if first and second and first.generation == second.generation and not Snapshots.sameLines(a, b) then
        error(store.conflict)
    end
    if first and (not second or first.generation >= second.generation) then return first end
    if second then return second end
    if #a > 0 and #b > 0 then error(store.corrupt) end
    return nil, #a > 0 or #b > 0
end

function Snapshots.nextGeneration(current, message)
    if current.generation >= MAX_GENERATION then error(message) end
    return current.generation + 1
end

function Snapshots.save(store, current, generation, body)
    local seal = footer(body, #body, generation, store.limit)
    if not seal then error(store.invalidText) end
    body[#body + 1] = seal
    local text = table.concat(body, "\n") .. "\n"
    if #text > store.limit then error(store.tooLarge) end
    local slot = 3 - current.slot
    TextFile.write(store.files[slot], text)
    local saved = read(store, slot)
    if not Snapshots.sameLines(body, saved) then error(store.verificationFailed) end
    local result = store.parse(saved, slot)
    if not result then error(store.verificationFailed) end
    return result
end

return Snapshots
