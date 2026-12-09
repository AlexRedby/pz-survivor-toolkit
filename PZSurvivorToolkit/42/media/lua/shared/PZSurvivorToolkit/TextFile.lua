local TextFile = {}

local function useHandle(handle, operation)
    local ok, result = pcall(operation, handle)
    local closed, closeError = pcall(function() handle:close() end)
    if not ok then error(result) end
    if not closed then error(closeError) end
    return result
end

function TextFile.withReader(path, create, read)
    local reader = getFileReader(path, create)
    -- For non-creating reads, let the caller distinguish absence from an open failure.
    if not reader and not create then return nil end
    if not reader then error("Cannot read file: " .. path) end
    return useHandle(reader, read)
end

function TextFile.withWriter(path, append, write)
    local writer = getFileWriter(path, true, append == true)
    if not writer then error("Cannot write file: " .. path) end
    return useHandle(writer, write)
end

function TextFile.readLines(path, limit, maxLine)
    return TextFile.withReader(path, true, function(reader)
        local values, size = {}, 0
        while true do
            local line = reader:readLine()
            if line == nil then break end
            if type(line) ~= "string" or (maxLine and #line > maxLine) then error("Invalid line in " .. path) end
            size = size + #line + 1
            if size > limit then error("File exceeds storage limit: " .. path) end
            values[#values + 1] = line
        end
        return values
    end)
end

function TextFile.write(path, text, append)
    TextFile.withWriter(path, append, function(writer) writer:write(text) end)
end

return TextFile
