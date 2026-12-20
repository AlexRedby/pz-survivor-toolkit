-- The in-game menu starts hidden but still updates its settings tree.
-- Its native Esc and controller handlers reattach it on first use, as does ToggleButton.
local pending

local function detachInitialMenu()
    Events.OnTickEvenPaused.Remove(detachInitialMenu)
    local root = pending
    pending = nil
    if not root or not MainScreen or root ~= MainScreenInstance or root ~= MainScreen.instance
        or getmetatable(root) ~= MainScreen or not root.inGame or not root.javaObject
        or root:isRemoved() or root:isVisible() then return end

    local options = root.mainOptions
    if not options or not MainOptions or options ~= MainOptions.instance
        or getmetatable(options) ~= MainOptions or options.parent ~= root
        or not options.javaObject or options:isVisible() or options.modal
        or MainOptions.setKeybindDialog or not JoypadState or not JoypadState.joypads or JoypadState.controllerTest then return end
    for _, data in pairs(JoypadState.joypads) do
        if not data.isFocusOnElementOrDescendant or data:isFocusOnElementOrDescendant(root) then return end
    end

    -- Keep the Lua objects alive and leave the removed flag and input state untouched.
    if UIManager.getUI():contains(root.javaObject) then
        UIManager.RemoveElement(root.javaObject)
    end
end

local function cancel()
    if pending then
        Events.OnTickEvenPaused.Remove(detachInitialMenu)
        pending = nil
    end
end

Events.OnLoad.Add(function()
    cancel()
    local root = MainScreen and MainScreen.instance
    if root and getmetatable(root) == MainScreen and root.inGame and root.javaObject and not root:isVisible() then
        pending = root
        Events.OnTickEvenPaused.Add(detachInitialMenu)
    end
end)

Events.OnMainMenuEnter.Add(cancel)
