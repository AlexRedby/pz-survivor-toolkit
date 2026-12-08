local Proof = require "PZSurvivorToolkit/SourceProof"

local Identity = {}
local mod = "TVRadio_ReInvented"
local path = "media/lua/client/RadioCom/"
local window = {class = "ISRadioWindow", path = path, checksum = 3319232873}
local modules = {
    {class = "RWMMergedTV", checksum = 2528098317, media = "Base.TvAntique", comparison = "~="},
    {class = "RWMMergedRadio", checksum = 502777038, media = "Base.RadioRed"},
    {class = "RWMMergedCarRadio", checksum = 3759276947, media = "Base.RadioRed"},
    {class = "RWMMergedHAM", checksum = 1685015883, media = "Base.RadioRed", comparison = "~="},
    {class = "RWMMergedWalkieTalkie", checksum = 3419448227, media = "Base.RadioRed", comparison = "~="},
}

local function reviewedSource(target)
    local filename = target.class .. ".lua"
    local relative = (target.path or path .. "RadioWindowModules/") .. filename
    local opened, reader = pcall(getModFileReader, mod, relative, false)
    if not opened or not reader then return end
    local ok, lines = pcall(function()
        local lines, length = {}, 0
        while true do
            local line = reader:readLine()
            if line == nil then return lines end
            length = length + #line + 1
            if length > 65536 then return end
            lines[#lines + 1] = line
        end
    end)
    local closed = pcall(function() reader:close() end)
    if not ok or not closed or not lines then return end
    local index = 0
    local checksum = Proof.checksum({readLine = function()
        index = index + 1
        return lines[index]
    end}, true)
    if checksum == target.checksum then return "\n" .. table.concat(lines, "\n") .. "\n", filename end
end

local function replaceOnce(source, old, new)
    local first, last = source:find(old, 1, true)
    if not first or source:find(old, last + 1, true) then return end
    return source:sub(1, first - 1) .. new .. source:sub(last + 1)
end

-- Compile only a reviewed method body. These methods have no file-scope upvalues.
local function compile(source, target, method, old, new)
    local _, signature = source:find("\nfunction " .. target.class .. ":" .. method .. "(", 1, true)
    if not signature then return end
    local last = source:find("\nend\n", signature, true)
    local argsEnd = source:find(")", signature, true)
    if not last or not argsEnd or argsEnd >= last then return end
    local args = source:sub(signature + 1, argsEnd - 1)
    local body = replaceOnce(source:sub(argsEnd + 1, last - 1), old, new)
    if not body then return end
    local header = "return function(self, fullType"
        .. (args:match("%S") and ", " .. args or "") .. ")"
    local chunk = loadstring(header .. body .. "\nend", "Toolkit TVRadio " .. target.class .. "." .. method)
    if chunk then return chunk() end
end

function Identity.build(class, resolver)
    if not (Proof and type(getModFileReader) == "function" and type(loadstring) == "function") then return end
    local source, filename = reviewedSource(window)
    if not source or not Proof.closure(class.readFromObject, filename) or not Proof.closure(class.prerender, filename) then return end

    local old, new = "nameD == getItemNameFromFullType(name)", "fullType == name"
    local read = compile(source, window, "readFromObject", old, new)
    local render = compile(source, window, "prerender", old, new)
    if not read or not render then return end

    for _, target in ipairs(modules) do
        local owner = _G[target.class]
        local original = owner and owner.readFromObject
        if Proof.closure(original, target.class .. ".lua") then
            local moduleSource = reviewedSource(target)
            if moduleSource then
                local operator = " " .. (target.comparison or "==") .. " "
                local media = '"' .. target.media .. '"'
                local typed = compile(moduleSource, target, "readFromObject",
                    'self.deviceData:getDeviceName()' .. operator .. 'getItemNameFromFullType(' .. media .. ')',
                    'fullType' .. operator .. media)
                if typed then
                    local function read(self, player, device, data, kind, ...)
                        local fullType = resolver.fullType(device)
                        if fullType and data then return typed(self, fullType, player, device, data, kind, ...) end
                        return original(self, player, device, data, kind, ...)
                    end
                    owner.readFromObject = read
                end
            end
        end
    end
    return {read = read, render = render}
end

return Identity
