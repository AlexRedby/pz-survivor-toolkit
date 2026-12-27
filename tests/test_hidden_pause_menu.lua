local function event()
    local handlers = {}
    return {
        Add = function(f) handlers[#handlers+1] = f end,
        Remove = function(f) for i, v in ipairs(handlers) do if v == f then table.remove(handlers, i) return end end end,
        count = function() return #handlers end,
        fire = function()
            local current = {}
            for i, fn in ipairs(handlers) do current[i] = fn end
            for _, fn in ipairs(current) do fn() end
        end,
    }
end

local removed, member
local function newMenu()
    local function panel(class)
        class.__index = class
        local obj = setmetatable({javaObject = {}}, class)
        function obj:isVisible() return self.visible end
        function obj:isRemoved() return self.removed end
        class.instance = obj
        return obj
    end
    local root = panel(MainScreen)
    root.inGame = true
    local options = panel(MainOptions)
    root.mainOptions = options
    options.parent = root
    MainScreenInstance = root
    member = root.javaObject
    return root, options
end

local function init()
    Events = {OnTickEvenPaused = event(), OnLoad = event(), OnMainMenuEnter = event()}
    MainScreen, MainOptions = {}, {}
    JoypadState = {joypads = {{isFocusOnElementOrDescendant = function(self, ui)
        local f = self.focus
        while f do if f == ui then return true end f = f.parent end
        return false
    end}}}
    removed = {}
    UIManager = {
        getUI = function() return {contains = function(_, element) return member == element end} end,
        RemoveElement = function(element)
            assert(element and element == member)
            removed[#removed + 1] = element
            member = nil
        end,
    }
    dofile(ProjectRoot .. "/PZSurvivorToolkit/42/media/lua/client/PZSurvivorToolkit/Performance/HiddenPauseMenu.lua")
    return newMenu()
end

local first = init()
Events.OnLoad.fire()
Events.OnLoad.fire()
assert(Events.OnTickEvenPaused.count() == 1)
Events.OnTickEvenPaused.fire()
assert(removed[1] == first.javaObject and not first.removed and not first.visible)
member = first.javaObject
Events.OnTickEvenPaused.fire()
assert(#removed == 1 and member == first.javaObject and Events.OnTickEvenPaused.count() == 0)
local second = newMenu()
Events.OnLoad.fire()
Events.OnTickEvenPaused.fire()
assert(removed[2] == second.javaObject and not second.removed)

local cases = {
    replaced = newMenu,
    changedInstance = function() MainScreenInstance = nil end,
    noLongerInGame = function(root) root.inGame = false end,
    opening = function(root) root.visible = true end,
    removed = function(root) root.removed = true end,
    detached = function() member = nil end,
    oldOptions = function() MainOptions.instance = {} end,
    foreignOptions = function(_, options) options.parent = {} end,
    visibleOptions = function(_, options) options.visible = true end,
    modal = function(_, options) options.modal = {} end,
    keyCapture = function() MainOptions.setKeybindDialog = {} end,
    controllerTest = function() JoypadState.controllerTest = true end,
    childFocus = function(_, options) JoypadState.joypads[1].focus = {parent = options} end,
    mainMenu = function() Events.OnMainMenuEnter.fire() end,
}
for name, change in pairs(cases) do
    local root, options = init()
    Events.OnLoad.fire()
    change(root, options)
    Events.OnTickEvenPaused.fire()
    assert(#removed == 0 and Events.OnTickEvenPaused.count() == 0, name)
end
print("PASS hidden pause menu only detaches a new idle in-game root once")
