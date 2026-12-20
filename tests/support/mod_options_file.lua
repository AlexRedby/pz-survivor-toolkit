-- Run the game's ModOptions parser and serializer against an in-memory file.
return function(storage)
    local file = {}
    function file:lines()
        local lines = {}
        for line in storage.file:gmatch("[^\r\n]+") do lines[#lines + 1] = line end
        return lines
    end
    function file:writer()
        storage.saves = (storage.saves or 0) + 1
        storage.file = ""
        return { write = function(_, text) storage.file = storage.file .. text end,
            close = function() end }
    end
    GameFile = { MOD_OPTIONS = file }
    iter = ipairs
end
