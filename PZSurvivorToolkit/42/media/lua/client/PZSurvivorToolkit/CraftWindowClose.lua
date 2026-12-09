local WindowClose = {}
local hooked = {}
local beforeClose, afterClose

local function finish(window, neat, ...)
    if afterClose then
        local panel = window
        if neat then panel = window.HandCraftPanel end
        afterClose(panel)
    end
    return ...
end

local function hook(class, method, neat)
    local original = class and class[method]
    if type(original) ~= "function" then return end
    local methods = hooked[class] or {}
    hooked[class] = methods
    if methods[method] == original then return end

    local function close(window, ...)
        -- A later mod can wrap our old callback. Only the current hook runs cleanup.
        if methods[method] ~= close then return original(window, ...) end
        if beforeClose then beforeClose(neat and window.HandCraftPanel or window) end
        return finish(window, neat, original(window, ...))
    end
    class[method], methods[method] = close, close
end

local function install()
    hook(ISHandCraftPanel, "OnCloseWindow")
    hook(NC_HandcraftWindow, "close", true)
    hook(NC_EntityWindow, "close", true)
end

function WindowClose.before(callback)
    beforeClose = callback
    install()
end

function WindowClose.after(callback)
    afterClose = callback
    install()
end

return WindowClose
