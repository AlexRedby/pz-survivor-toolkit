-- Behavioural tests: the world and UI are doubles, not an in-game render test.
local luaRoot = ProjectRoot .. "/PZSurvivorToolkit/42/media/lua/"
local client = luaRoot .. "client/"
local useModOptionsFile = dofile(ProjectRoot .. "/tests/support/mod_options_file.lua")
local count = 0

local function equal(actual, expected, message)
    assert(actual == expected, (message or "values differ") .. ": " .. tostring(actual) .. " ~= " .. tostring(expected))
end

local function changed(before, after)
    if type(before) == "table" and type(after) == "table" then
        return before.r ~= after.r or before.g ~= after.g or before.b ~= after.b or before.a ~= after.a
    end
    return before ~= after
end

-- Exercise the installed game's actual changed-value gates and commit order.
local nativeApply = {}
if NativeMainOptionsSource then
    for _, kind in ipairs({"tickbox", "combobox", "colorpicker"}) do
        local branch = assert(NativeMainOptionsSource:match('elseif option.type == "' .. kind .. '" then(.-)elseif option.type'))
        local body = assert(branch:match('(function gameOption.apply%(self%).-)\n%s*function gameOption.onChange'))
        nativeApply[kind] = assert(loadstring("return function(option) local gameOption = {}\n" .. body .. "\nreturn gameOption end"))()
    end
end

local function setup(savedFile, mediaActive, medicineActive, navigatorActive, extraMods)
    local world = { now = 0, squares = {}, objects = {}, saves = 0, file = savedFile or "",
        itemReads = 0, inspections = 0, maxItemReads = 0, maxInspections = 0, gridReads = 0 }
    local function event()
        local handlers = {}
        return { Add = function(handler) handlers[#handlers + 1] = handler end,
            fire = function(...) for _, handler in ipairs(handlers) do handler(...) end end }
    end
    Events = { OnTick = event(), OnTickEvenPaused = event(), OnGameStart = event(), OnPlayerDeath = event(),
        OnMainMenuEnter = event(), OnKeyPressed = event() }
    Keyboard = { KEY_F8 = 66 }
    PZSurvivorToolkit = {}
    PZSurvivorWishlist = nil
    toolkitGroundHighlightDistance, toolkitGroundHighlightMatches = nil, nil
    getActivatedMods = function()
        return {contains = function(_, id) return mediaActive == true and id == "TVRadio_ReInvented"
            or medicineActive == true and id == "MoodleFramework"
            or navigatorActive == true and id == "Navigator"
            or extraMods and extraMods[id] == true end}
    end
    getText = function(key) return key end
    getTimestampMs = function() return world.now end
    world.player = { x = 0.5, y = 0.5, z = 0, num = 0, dead = false }
    function world.player:getX() return self.x end
    function world.player:getY() return self.y end
    function world.player:getZ() return self.z end
    function world.player:getPlayerNum() return self.num end
    function world.player:isDead() return self.dead end
    getPlayer = function() return world.player end
    local function key(x, y, z) return x .. ":" .. y .. ":" .. z end
    world.cell = { getGridSquare = function(_, x, y, z)
        world.gridReads = world.gridReads + 1
        return world.squares[key(x, y, z)]
    end }
    getCell = function() return world.cell end
    local core = { isDoingTextEntry = function(self)
        assert(self ~= nil, "Core.isDoingTextEntry is an instance method")
        return world.typing == true
    end }
    getCore = function() return core end
    Core, UIManager = nil, nil
    MainOptions = { instance = { isVisible = function() return world.optionsVisible == true end } }
    if NativeModOptionsSource then useModOptionsFile(world) end
    luautils = { split = function(text, separator)
        local parts = {}
        for part in text:gmatch("[^" .. separator .. "]+") do parts[#parts + 1] = part end
        return parts
    end }

    local loaded = {}
    require = function(name)
        if loaded[name] then return end
        loaded[name] = true
        if name == "PZSurvivorToolkit" then return end
        if name == "ISUI/ISButton" then assert(ISButton); return end
        if name == "ISUI/ISContextMenu" then return end
        if name == "PZSurvivorToolkit/SourceProof" then return dofile(luaRoot .. "shared/" .. name .. ".lua") end
        if name == "PZAPI/ModOptions" then
            if NativeModOptionsSource then
                assert(loadstring(NativeModOptionsSource))()
            else
                -- Small option API double. Persistence integration uses extracted vanilla code.
                PZAPI = { ModOptions = { Dict = {} } }
                function PZAPI.ModOptions:create(id)
                    local options = { dict = {}, data = {} }
                    function options:addTitle(text) self.data[#self.data + 1] = {type = "title", name = text} end
                    function options:addButton(optionID, _, _, callback)
                        self.dict[optionID] = { onclick = callback }
                    end
                    local function add(optionID, value)
                        local option = { value = value }
                        function option:getValue() return self.value end
                        function option:setValue(newValue) self.value = newValue end
                        options.dict[optionID] = option
                        return option
                    end
                    function options:addTickBox(optionID, _, value) return add(optionID, value) end
                    function options:addKeyBind(optionID, _, value) return add(optionID, value) end
                    function options:addColorPicker(optionID, _, r, g, b, a)
                        return add(optionID, { r = r, g = g, b = b, a = a })
                    end
                    function options:addComboBox(optionID)
                        local option = add(optionID, 1)
                        option.items = 0
                        function option:addItem(_, selected)
                            self.items = self.items + 1
                            if selected then self.value = self.items end
                        end
                        return option
                    end
                    self.Dict[id] = options
                    return options
                end
                function PZAPI.ModOptions:save() world.saves = world.saves + 1 end
            end
            return
        end
        return dofile(client .. name .. ".lua")
    end
    require("PZSurvivorToolkit/Highlighter")
    require("PZSurvivorToolkit/Input")
    if NativeModOptionsSource then PZAPI.ModOptions:load() end
    world.options = PZAPI.ModOptions.Dict.PZSurvivorToolkit
    world.highlighter = PZSurvivorToolkit.Highlighter
    world.settings = PZSurvivorToolkit.Settings

    function world:add(x, y, z, name, zoff)
        local squareKey = key(math.floor(x), math.floor(y), z)
        local square = self.squares[squareKey]
        if not square then
            square = { x = math.floor(x), y = math.floor(y), z = z, items = {} }
            function square:getX() return self.x end
            function square:getY() return self.y end
            function square:getZ() return self.z end
            square.visible = {}
            function square:isCanSee(player) return self.visible[player] ~= false end
            function square:isSeen() return true end -- explored is deliberately not enough
            function square:isCouldSee() return true end -- LOS/FOV is the engine decision
            function square:getWorldObjects()
                return { size = function() return #self.items end,
                    get = function(_, index)
                        world.itemReads = world.itemReads + 1
                        return self.items[index + 1]
                    end }
            end
            function square:getObjects() error("must not scan containers") end
            function square:getStaticMovingObjects() error("must not scan corpses") end
            self.squares[squareKey] = square
        end
        local object = { square = square, x = x, y = y, name = name,
            flags = {}, colours = {}, attached = {}, zoff = zoff or 0 }
        object.item = { object = object }
        function object.item:getWorldItem()
            world.inspections = world.inspections + 1
            return self.object
        end
        function object.item:getFullType() error("must not filter by item type") end
        function object.item:getInventory() error("must not scan nested inventory") end
        function object:getSquare() return self.square end
        function object:getItem() return self.item end
        function object:getWorldPosX() return self.x end
        function object:getWorldPosY() return self.y end
        function object:getOffZ() return self.zoff end
        function object:getDoRender() return self.doRender ~= false end
        function object:getTargetAlpha(player) return self.targetAlpha == nil and 1 or self.targetAlpha end
        function object.item:getScriptItem()
            return { isWorldRender = function() return object.worldRender ~= false end }
        end
        object.modelFlags, object.modelColours = {}, {}
        function object:isHighlighted(player) return self.modelFlags[player] == true end
        function object:setHighlighted(player, enabled, once)
            self.modelFlags[player] = enabled
            self:setOutlineHighlight(player, enabled)
            self:setHighlightColor(player, 0.2, 0.3, 0.4, 1)
            self:setOutlineHighlightCol(player, 0.2, 0.3, 0.4, 1)
        end
        function object:getHighlightColor(player)
            local value = self.modelColours[player]
            -- Java ColorInfo exposes getters to Lua, not its public fields.
            return { getR = function() return value.r end, getG = function() return value.g end,
                getB = function() return value.b end, getA = function() return value.a end }
        end
        function object:setHighlightColor(player, r, g, b, a)
            self.modelColours[player] = { r=r, g=g, b=b, a=a }
        end
        function object:isOutlineHighlight(player) return self.flags[player] == true end
        function object:setOutlineHighlight(player, enabled) self.flags[player] = enabled end
        function object:isOutlineHlAttached(player) return self.attached[player] == true end
        function object:setOutlineHlAttached(player, attached) self.attached[player] = attached end
        function object:getOutlineHighlightCol(player) return self.colours[player] end
        function object:setOutlineHighlightCol(player, r, g, b, a)
            -- Opaque key: tests intentionally do not assume native colour bit packing.
            self.colours[player] = r .. ":" .. g .. ":" .. b .. ":" .. a
        end
        square.items[#square.items + 1] = object
        self.objects[#self.objects + 1] = object
        return object
    end
    function world:advance(ticks)
        for _ = 1, ticks do
            self.now = self.now + 17
            self.itemReads, self.inspections = 0, 0
            Events.OnTickEvenPaused.fire()
            Events.OnTick.fire()
            self.maxItemReads = math.max(self.maxItemReads, self.itemReads)
            self.maxInspections = math.max(self.maxInspections, self.inspections)
            equal(self.highlighter.getStatus().lastError, nil, "unexpected engine API error")
        end
    end
    function world:commit(id, value, group)
        local option = (group or self.options).dict[id]
        if nativeApply[option.type] then
            local adapter = nativeApply[option.type](option)
            adapter.control = {isSelected = function() return value end, selected = value, backgroundColor = value}
            adapter:apply()
            return
        end
        -- MainOptions invokes onChangeApply BEFORE storing the new value.
        if option.onChangeApply and changed(option:getValue(), value) then option:onChangeApply(value) end
        option:setValue(value)
    end
    function world:apply(id, value, group)
        self:commit(id, value, group)
        local options = group or self.options
        options:apply()
    end
    function world:loadWishlist()
        PZSurvivorWishlist = {}
        loaded.PZSurvivorWishlist = true
        require("PZSurvivorWishlist/Settings")
        require("PZSurvivorWishlist/Ground")
        if NativeModOptionsSource then PZAPI.ModOptions:load() end
        return PZAPI.ModOptions.Dict.PZSurvivorWishlist
    end
    function world:pickup(object)
        local items = object.square.items
        for i, candidate in ipairs(items) do
            if candidate == object then table.remove(items, i); break end
        end
        object.item.object = nil
        -- Leave square non-nil to exercise stale references, not just the easy case.
    end
    return world
end

local function test(name, body)
    body()
    count = count + 1
    print("PASS " .. name)
end

test("all world items including mod items and floor stacks, no type or container traversal", function()
    local w = setup()
    local objects = { w:add(0.3, 0.4, 0, "Base.Hammer"), w:add(1.2, 0.6, 0, "AnotherMod.StrangeItem"),
        w:add(0.5, 1.5, 0, "Base.Plank", 0.06) }
    local far = w:add(20.5, 0.5, 0, "Base.Axe")
    local upstairs = w:add(0.5, 0.5, 1, "Base.Nails")
    w:advance(70)
    for _, object in ipairs(objects) do equal(object.flags[0], true) end
    equal(far:isOutlineHighlight(0), false)
    equal(upstairs:isOutlineHighlight(0), false)
end)

test("new drop appears and pickup clears even with a stale square", function()
    local w = setup()
    w:advance(50)
    local object = w:add(0.5, 0.5, 0, "Base.Hammer")
    w:advance(70)
    equal(object.flags[0], true)
    w:pickup(object)
    w:advance(1)
    equal(object.flags[0], false)
    equal(w.highlighter.getStatus().highlightedObjects, 0)
end)

test("movement changes range, floor changes clear old contours", function()
    local w = setup()
    local behind = w:add(-14, 0.5, 0, "Base.Hammer")
    local ahead = w:add(17, 0.5, 0, "Base.Hammer")
    local above = w:add(2.5, 0.5, 1, "Base.Hammer")
    w:advance(70)
    equal(behind.flags[0], true)
    w.player.x = 3.5
    w:advance(70)
    equal(behind.flags[0], false)
    equal(ahead.flags[0], true)
    w.player.z = 1
    w:advance(1)
    equal(ahead.flags[0], false)
    w:advance(70)
    equal(above.flags[0], true)
end)

test("chunk unload clears, reload finds items again", function()
    local w = setup()
    local object = w:add(0.5, 0.5, 0, "Base.Hammer")
    w:advance(70)
    local square = object.square
    w.squares["0:0:0"] = nil
    w:advance(1)
    equal(object.flags[0], false)
    w.squares["0:0:0"] = square
    w:advance(70)
    equal(object.flags[0], true)
end)

test("menu disabled immediately clears; reenable applies new colour and radius", function()
    local w = setup()
    local object = w:add(0.5, 0.5, 0, "Base.Hammer")
    local edge = w:add(12, 0.5, 0, "Base.Axe")
    w:advance(70)
    w:apply("Enabled", false)
    equal(object.flags[0], false)
    w:advance(70)
    equal(object.flags[0], false)
    w:apply("Color", { r = 0, g = 1, b = 0, a = 1 })
    w:apply("Radius", 1)
    w:apply("Enabled", true)
    w:advance(70)
    equal(object.colours[0], "0:1:0:1")
    equal(object.flags[0], true)
    equal(edge.flags[0], false)
end)

test("unseen or explored-only tiles never acquire highlights; visible tiles do", function()
    local w = setup()
    local hidden = w:add(1.5, 0.5, 0, "Base.Hammer")
    hidden.square.visible[0] = false
    local visible = w:add(0.5, 0.5, 0, "Base.Plank")
    w:advance(70)
    equal(hidden.modelFlags[0], nil)
    equal(hidden.flags[0], nil)
    equal(visible.flags[0], true)
    hidden.square.visible[0] = true -- the engine resolves a window/open door
    w:advance(70)
    equal(hidden.flags[0], true)
    hidden.square.visible[0] = false -- wall or turning away
    w:advance(1)
    equal(hidden.modelFlags[0], false)
    equal(hidden.flags[0], false)
end)

test("render-disabled and fully transparent world items remain unhighlighted", function()
    local w = setup()
    local disabled = w:add(0.5, 0.5, 0, "Base.Hammer")
    local transparent = w:add(0.6, 0.5, 0, "Base.Plank")
    local scriptHidden = w:add(0.7, 0.5, 0, "Mod.InvisibleItem")
    disabled.doRender, transparent.targetAlpha, scriptHidden.worldRender = false, 0, false
    w:advance(70)
    equal(disabled.flags[0], nil)
    equal(transparent.flags[0], nil)
    equal(scriptHidden.flags[0], nil)
    disabled.doRender, transparent.targetAlpha, scriptHidden.worldRender = true, 0.5, true
    w:advance(70)
    equal(disabled.flags[0], true)
    equal(transparent.flags[0], true)
    equal(scriptHidden.flags[0], true)
    disabled.doRender, transparent.targetAlpha, scriptHidden.worldRender = false, 0, false
    w:advance(1)
    equal(disabled.flags[0], false)
    equal(transparent.flags[0], false)
    equal(scriptHidden.flags[0], false)
end)

test("visibility uses the local player slot and preserves foreign highlights", function()
    local w = setup()
    w.player.num = 1
    local object = w:add(0.5, 0.5, 0, "Base.Hammer")
    object.square.visible[0], object.square.visible[1] = true, false
    w:advance(70)
    equal(object.flags[1], nil)
    object.square.visible[1] = true
    w:advance(70)
    equal(object.flags[1], true)
    object.modelColours[1] = { r=0, g=0, b=1, a=1 }
    object.square.visible[1] = false
    w:advance(1)
    equal(object.flags[1], true)
end)

test("scanner owns both model and outline highlights with the configured colour", function()
    local w = setup()
    local object = w:add(0.5, 0.5, 0, "Base.Hammer")
    w:advance(70)
    equal(object.modelFlags[0], true)
    equal(object.flags[0], true)
    equal(object.modelColours[0].r, 1.0)
    equal(object.modelColours[0].g, 0.55)
    equal(object.modelColours[0].b, 0.05)
    equal(object.modelColours[0].a, 1.0)
end)

test("native cleanup clears both model and outline highlights", function()
    local w = setup()
    local object = w:add(0.5, 0.5, 0, "Base.Hammer")
    w:advance(70)
    w.settings.toggle()
    equal(object.modelFlags[0], false)
    equal(object.flags[0], false)
end)

test("foreign model colour takeover survives cleanup", function()
    local w = setup()
    local object = w:add(0.5, 0.5, 0, "Base.Hammer")
    w:advance(70)
    object.modelColours[0] = { r = 0.8, g = 0.1, b = 0.2, a = 1.0 }
    w.settings.toggle()
    equal(object.modelFlags[0], true)
    equal(object.flags[0], true)
    equal(object.modelColours[0].r, 0.8)
    equal(object.modelColours[0].g, 0.1)
    equal(object.modelColours[0].b, 0.2)
end)

test("existing model highlight is respected and not claimed", function()
    local w = setup()
    local object = w:add(0.5, 0.5, 0, "Base.Hammer")
    object.modelFlags[0] = true
    object.modelColours[0] = { r = 0.3, g = 0.4, b = 0.5, a = 1.0 }
    object.flags[0] = true
    object.colours[0] = "foreign-outline"
    w:advance(70)
    w.settings.toggle()
    equal(object.modelFlags[0], true)
    equal(object.flags[0], true)
    equal(object.modelColours[0].r, 0.3)
    equal(object.modelColours[0].g, 0.4)
    equal(object.modelColours[0].b, 0.5)
    equal(object.colours[0], "foreign-outline")
end)

test("existing foreign contour, different colour takeover and attached takeover survive cleanup", function()
    local w = setup()
    local existing = w:add(0.5, 0.5, 0, "Base.Hammer")
    existing.flags[0], existing.colours[0] = true, "foreign"
    local takeover = w:add(1.5, 0.5, 0, "Base.Hammer")
    local attached = w:add(2.5, 0.5, 0, "Base.Hammer")
    w:advance(70)
    takeover.colours[0] = "another mod"
    attached.attached[0] = true
    w.settings.toggle()
    equal(existing.flags[0], true)
    equal(existing.colours[0], "foreign")
    equal(takeover.flags[0], true)
    equal(attached.flags[0], true)
end)

test("vanilla clearing a contour allows it to be reapplied", function()
    local w = setup()
    local object = w:add(0.5, 0.5, 0, "Base.Hammer")
    w:advance(70)
    object:setHighlighted(0, false, false)
    w:advance(1)
    equal(object.flags[0], true)
end)

test("hotkey toggles, wrong key and text/key capture do not", function()
    local w = setup()
    equal(w.settings.getToggleKey(), Keyboard.KEY_F8)
    Events.OnKeyPressed.fire(1)
    equal(w.settings.isEnabled(), true)
    w.typing = true
    Events.OnKeyPressed.fire(Keyboard.KEY_F8)
    equal(w.settings.isEnabled(), true)
    w.typing = false
    w.optionsVisible = true
    Events.OnKeyPressed.fire(Keyboard.KEY_F8)
    equal(w.settings.isEnabled(), true)
    w.optionsVisible = false
    Events.OnKeyPressed.fire(Keyboard.KEY_F8)
    equal(w.settings.isEnabled(), false)
    equal(w.saves, 1)
    w:apply("ToggleKey", 12)
    Events.OnKeyPressed.fire(Keyboard.KEY_F8)
    equal(w.settings.isEnabled(), false)
    Events.OnKeyPressed.fire(12)
    equal(w.settings.isEnabled(), true)
end)

test("sidebar button shares settings with menu and rebound key, survives sidebar replacement", function()
    local w = setup()
    local object = w:add(0.5, 0.5, 0, "Base.Hammer")
    local ui = {}
    ISButton = {}
    function ISButton:derive() return setmetatable({}, { __index = self }) end
    function ISButton:new(x, y, width, height, title, target, onclick)
        self.__index = self
        return setmetatable({x = x, y = y, width = width, height = height, title = title,
            target = target, onclick = onclick, isButton = true, visible = true}, self)
    end
    function ISButton:initialise() end
    function ISButton:setEnable(value)
        self.enable = value
        local channel = value and 1 or .3
        self.textureColor = {r=channel,g=channel,b=channel,a=1}
    end
    function ISButton:setTitle(value) self.title = value end
    function ISButton:setTooltip(value) self.tooltip = value end
    function ISButton:getBottom() return self.y + self.height end
    function ISButton:getRight() return self.x + self.width end
    function ISButton:getWidth() return self.width end
    function ISButton:getHeight() return self.height end
    function ISButton:getX() return self.x end
    function ISButton:getY() return self.y end
    function ISButton:getKeepOnScreen() return true end
    function ISButton:getIsVisible() return self.visible end
    function ISButton:setVisible(value) self.visible = value end
    function ISButton:addToUIManager() ui[self] = true end
    function ISButton:removeFromUIManager() ui[self] = nil end
    function ISButton:setX(value) self.x = value end
    function ISButton:setY(value) self.y = value end
    function ISButton:setWidth(value) self.width = value end
    function ISButton:setHeight(value) self.height = value end
    function ISButton:setImage(value) self.image = value end
    function ISButton:forceImageSize(width, height)
        self.imageWidth, self.imageHeight = width, height
        self.forcedWidthImage, self.forcedHeightImage = width, height
    end
    function ISButton:ignoreWidthChange() self.ignoreWidth = true end
    function ISButton:ignoreHeightChange() self.ignoreHeight = true end
    function ISButton:forceClick() if self.enable then self.onclick(self.target, self) end end
    getTexture = function(path) return path end
    getPlayerScreenTop = function() return 0 end
    getPlayerScreenHeight = function() return 1080 end
    getCore().getScreenWidth = function() return 1920 end
    getCore().getScreenHeight = function() return 1080 end
    UIFont = { Small = 1 }
    getKeyName = function(key) return "KEY_" .. key end
    getText = function(key, value) return value and key .. ":" .. value or key end
    getTextManager = function() return {
        MeasureStringX = function(_, font, text) return #text * 6 end,
        getFontHeight = function() return 14 end,
    } end
    local function sidebar()
        return { width = 48, height = 500, children = {},
            getWidth = function(self) return self.width end,
            getHeight = function(self) return self.height end,
            setWidth = function(self, value) self.width = value end,
            setHeight = function(self, value) self.height = value end,
            getChildren = function(self) return self.children end,
            getAbsoluteX = function() return 0 end,
            getAbsoluteY = function() return 0 end,
            getIsVisible = function() return true end,
            addChild = function(self, child) self.children[#self.children + 1] = child end,
            removeChild = function(self, child)
                for i, current in ipairs(self.children) do
                    if current == child then table.remove(self.children, i); return end
                end
            end }
    end
    local data = { equipped = sidebar() }
    getPlayerData = function() return data end
    require("PZSurvivorToolkit/ToggleButton")
    w:advance(70)
    local button = data.equipped.toolkitHighlightButton
    equal(#data.equipped.children, 0)
    assert(ui[button] and ui[data.equipped.toolkitToolsButton])
    equal(button.parent, nil); equal(data.equipped.width, 48)
    equal(button.title, "")
    equal(button.highlightEnabled, true)
    button:forceClick()
    equal(w.settings.isEnabled(), false)
    equal(object.flags[0], false)
    equal(button.title, "")
    equal(button.highlightEnabled, false)
    equal(w.saves, 1)
    Events.OnKeyPressed.fire(Keyboard.KEY_F8)
    button:update()
    equal(button.title, "")
    equal(button.highlightEnabled, true)
    w:apply("ToggleKey", 12)
    button:update()
    equal(button.tooltip, "UI_PZSurvivorToolkit_button_on\nUI_PZSurvivorToolkit_button_tooltip:KEY_12")
    Events.OnKeyPressed.fire(Keyboard.KEY_F8)
    equal(w.settings.isEnabled(), true)
    Events.OnKeyPressed.fire(12)
    button:update()
    equal(button.title, "")
    equal(button.highlightEnabled, false)
    w:apply("ToggleKey", 0)
    button:update()
    equal(button.tooltip, "UI_PZSurvivorToolkit_button_off\nUI_PZSurvivorToolkit_button_tooltip:UI_PZSurvivorToolkit_no_shortcut")
    Events.OnKeyPressed.fire(0)
    equal(w.settings.isEnabled(), false)
    button:forceClick()
    equal(w.settings.isEnabled(), true)
    w:apply("Enabled", false)
    button:update()
    equal(button.title, "")
    equal(button.highlightEnabled, false)
    w:apply("ShowHighlightButton", false)
    w:advance(2)
    equal(data.equipped.toolkitHighlightButton, nil)
    equal(#data.equipped.children, 0)
    equal(ui[button], nil)
    equal(data.equipped.width, 48, "controls must not widen the native sidebar")
    equal(data.equipped.height, 500)
    assert(data.equipped.toolkitToolsButton)
    w:apply("ToggleKey", 12)
    Events.OnKeyPressed.fire(12)
    equal(w.settings.isEnabled(), true, "hidden button must not disable the shortcut")
    w:apply("ShowHighlightButton", true)
    w:advance(2)
    equal(#data.equipped.children, 0)
    local expandedWidth, expandedHeight = data.equipped.width + 10, data.equipped.height + 10
    data.equipped:setWidth(expandedWidth)
    data.equipped:setHeight(expandedHeight)
    w:apply("ShowHighlightButton", false)
    w:advance(2)
    equal(data.equipped.width, expandedWidth, "do not overwrite another mod's layout")
    equal(data.equipped.height, expandedHeight)
    local oldHub = data.equipped.toolkitToolsButton
    data.equipped = sidebar()
    w:advance(2)
    equal(ui[oldHub], nil)
    equal(data.equipped.toolkitHighlightButton, nil, "replaced sidebar respects hidden setting")
    w:apply("ShowHighlightButton", true)
    w:apply("Enabled", false)
    w:advance(2)
    local replacement = data.equipped.toolkitHighlightButton
    assert(replacement ~= button)
    equal(#data.equipped.children, 0); assert(ui[replacement])
    equal(replacement.title, "")
    equal(replacement.highlightEnabled, false)
    w.player.dead = true
    replacement:update()
    replacement:forceClick()
    equal(w.settings.isEnabled(), false)
    equal(replacement.enable, false)
    w:apply("ShowHighlightButton", false)
    w:advance(2)
    equal(data.equipped.toolkitHighlightButton, nil, "hidden setting also removes a disabled death-screen button")
end)

test("death, player replacement and main menu release the correct player index", function()
    local w = setup()
    local object = w:add(0.5, 0.5, 0, "Base.Hammer")
    w.player.num = 2
    w:advance(70)
    equal(object.flags[2], true)
    w.player.num = 0
    w:advance(1)
    equal(object.flags[2], false)
    w:advance(70)
    equal(object.flags[0], true)
    w.player.dead = true
    w:advance(1)
    equal(object.flags[0], false)
    Events.OnKeyPressed.fire(Keyboard.KEY_F8)
    equal(w.settings.isEnabled(), true)
    w.player.dead = false
    w:advance(70)
    Events.OnMainMenuEnter.fire()
    equal(object.flags[0], false)
end)

test("dense pile has bounded per-tick work, all items eventually covered", function()
    local w = setup()
    local pile = {}
    for i = 1, 3000 do pile[i] = w:add(0.5, 0.5, 0, "Mod.Item" .. i) end
    w:advance(150)
    for _, object in ipairs(pile) do equal(object.flags[0], true) end
    assert(w.maxItemReads <= 128, "unbounded discovery work")
    assert(w.maxInspections <= 256, "unbounded maintenance work")
    w:pickup(pile[2500])
    w:advance(30)
    equal(pile[2500].flags[0], false)
    w.settings.toggle()
    w:advance(30)
    for _, object in ipairs(pile) do equal(object.flags[0], false) end
end)

test("a drop appended while checking the last item in a slice is still discovered", function()
    local w, last, dropped = setup()
    for i = 1, 16 do last = w:add(0.5, 0.5, 0, "Mod.Item" .. i) end
    local getWorldItem = last.item.getWorldItem
    function last.item:getWorldItem()
        if not dropped then dropped = w:add(0.5, 0.5, 0, "Mod.NewDrop") end
        return getWorldItem(self)
    end
    w:advance(1)
    equal(dropped:isHighlighted(0), true)
    equal(w.itemReads, 17, "resuming the slice must not reread its prefix")
    equal(w.highlighter.getStatus().pendingSquares, 0)
end)

test("emptying an unfinished pile releases its cursor on the next visit", function()
    local w, pile = setup(), {}
    for i = 1, 150 do pile[i] = w:add(0.5, 0.5, 0, "Mod.Item" .. i) end
    w:advance(1)
    equal(w.highlighter.getStatus().pendingSquares, 1)
    for _, object in ipairs(pile) do w:pickup(object) end
    w.player.x = 1.5
    w:advance(1)
    equal(w.highlighter.getStatus().pendingSquares, 0)
    equal(w.itemReads, 0)
    equal(pile[1]:isHighlighted(0), false)
end)

test("movement beside a dense pile discovers the new nearest tile immediately", function()
    local w = setup()
    for i = 1, 3000 do w:add(0.5, 0.5, 0, "Mod.Item" .. i) end
    w:advance(1)
    w.player.x = 1.5
    local nearby = w:add(1.5, 0.5, 0, "Mod.NewDrop")
    w:advance(1)
    equal(nearby.flags[0], true)
end)

local function movingWorld(mode)
    local w = setup()
    if mode ~= "normal" then
        PZSurvivorWishlist = {
            Client = {hasWanted = function() return true end,
                isWanted = function(_, fullType) return fullType == "Base.Wanted" end},
            Settings = {groundEnabled = function() return true end,
                color = function() return {r=.25, g=.85, b=.75, a=1} end},
        }
    end
    if mode == "wishlist" then w:apply("Enabled", false) end
    function w:addWanted(x, y, z, fullType)
        local object = self:add(x, y, z, fullType or "Base.Wanted")
        object.item.getFullType = function() return object.name end
        return object
    end
    function w:walk(steps, ticksPerTile, originX)
        for step = 1, steps do
            self.player.x = (originX or .5) + (step % 2 == 0 and 0 or 1)
            self:advance(ticksPerTile or 12)
        end
    end
    function w:checkBudgets()
        assert(self.maxItemReads <= 128, "movement exceeded the shared discovery budget")
        assert(self.maxInspections <= 256, "movement exceeded discovery plus maintenance budgets")
    end
    return w
end

for _, mode in ipairs({"normal", "wishlist", "both"}) do
    test(mode .. " moving discovery reaches the visible edge without stopping", function()
        local w = movingWorld(mode)
        -- Both route endpoints keep this object within the fixed fifteen-tile
        -- radius, visible and rendered. Repeating a short route must not repeat
        -- only the nearest offsets forever.
        local edge = w:addWanted(14.5, .5, 0)
        w:advance(1)
        equal(edge:isHighlighted(0), false, "control must still be awaiting the far offsets")
        w:walk(22)
        equal(edge:isHighlighted(0), true, "ongoing movement starved a continuously eligible square")
        w:checkBudgets()
    end)

    test(mode .. " moving discovery finishes a dense pile without stopping", function()
        local w, pile = movingWorld(mode), {}
        for index = 1, 3000 do
            local fullType = mode == "both" and index % 2 == 0 and "Base.Ordinary" or "Base.Wanted"
            pile[index] = w:addWanted(.5, .5, 0, fullType)
        end
        w:advance(1)
        assert(w.highlighter.getStatus().highlightedObjects < #pile, "control must leave pending pile work")
        w:walk(22)
        for _, object in ipairs(pile) do
            equal(object:isHighlighted(0), true, "ongoing movement discarded the remaining dense-pile cursor")
            local wanted = mode ~= "normal" and object.name == "Base.Wanted"
            equal(object:getHighlightColor(0):getG(), wanted and .85 or .55)
        end
        w:checkBudgets()
    end)
end

test("moving pending piles survive pickup, append, unload and a newly entered search area", function()
    local w, pile = movingWorld("both"), {}
    for index = 1, 3000 do pile[index] = w:addWanted(.5, .5, 0) end
    local unloaded = w:addWanted(.5, 1.5, 0)
    for _ = 1, 300 do w:addWanted(.5, 1.5, 0) end
    local hidden = w:addWanted(13.5, .5, 0)
    hidden.square.visible[0] = false
    local behind = w:addWanted(-14.5, .5, 0)
    local newArea = w:addWanted(17.5, .5, 0)
    w:advance(1)
    local removed = {pile[1], pile[70], pile[2000]}
    for _, object in ipairs(removed) do w:pickup(object) end
    local appended = w:addWanted(.5, .5, 0)
    -- Remove a pending square without clearing its references. Queue removal
    -- must not lose a different square that occupies the vacated slot.
    w.squares["0:1:0"] = nil
    local foreign = pile[500]
    foreign:setHighlighted(0, true, false)
    foreign:setHighlightColor(0, .1, .2, .3, 1)
    foreign:setOutlineHighlightCol(0, .1, .2, .3, 1)
    -- The old sweep starts at x=.5. This route needs a later sweep to reach
    -- x=17.5, while x=-14.5 has moved outside the live eligibility radius.
    w:walk(40, 12, 2.5)
    for _, object in ipairs(pile) do
        if object.item.object then equal(object:isHighlighted(0), true) end
    end
    for _, object in ipairs(removed) do equal(object:isHighlighted(0), false) end
    equal(appended:isHighlighted(0), true, "pending list mutation lost an appended item")
    equal(unloaded:isHighlighted(0), false, "unloaded pending square was outlined")
    equal(hidden:isHighlighted(0), false, "old sweep bypassed current FOV")
    equal(behind:isHighlighted(0), false, "old sweep bypassed the current position")
    equal(newArea:isHighlighted(0), true, "a later sweep did not cover the current search area")
    equal(foreign:getHighlightColor(0):getG(), .2, "movement claimed a foreign outline")
    w:checkBudgets()
end)

test("per-tick tile movement still completes dense and distant discovery", function()
    local w = movingWorld("both")
    for _ = 1, 3000 do w:addWanted(.5, .5, 0) end
    local edge = w:addWanted(14.5, .5, 0)
    w:walk(150, 1)
    equal(w.highlighter.getStatus().highlightedObjects, 3001)
    equal(edge:isHighlighted(0), true)
    w:checkBudgets()
end)

for _, mode in ipairs({"normal", "wishlist", "both"}) do
    test(mode .. " walking away from a large pile releases discovery for the current area", function()
        local w = movingWorld(mode)
        for _ = 1, 30000 do w:addWanted(.5, .5, 0) end
        local current = w:addWanted(38.5, .5, 0)
        w:advance(1)
        -- Every step is an ordinary one-tile move, below the teleport reset.
        -- The old pile becomes wholly irrelevant; the new edge is outside the
        -- old sweep and too far away for nearest-square priority discovery.
        for tile = 1, 24 do w.player.x = tile + .5; w:advance(1) end
        w:advance(80)
        equal(current:isHighlighted(0), true, "out-of-range pending items blocked the current area")
        equal(w.highlighter.getStatus().highlightedObjects, 1, "walk-away retained old owned highlights")
        w:checkBudgets()
    end)
end

test("pending squares intersecting or touching the live radius retain their remaining items", function()
    for _, mode in ipairs({"normal", "wishlist", "both"}) do
        for _, boundary in ipairs({"overlap", "tangent"}) do
            local w, pile = movingWorld(mode), {}
            local x = boundary == "overlap" and .9 or 0
            for index = 1, 3000 do pile[index] = w:addWanted(x, .5, 0) end
            w:advance(1)
            for tile = 1, 15 do
                w.player.x = .5 + (boundary == "overlap" and tile or -tile)
                w:advance(1)
            end
            if boundary == "tangent" then w.player.x = -15; w:advance(1) end
            -- At x=15.5 the tile origin is outside, but its right edge and all
            -- physical x=.9 items remain inside. At x=-15 the x=0 items are
            -- exactly on the radius, so equality must not discard their square.
            assert(not pile[#pile]:isHighlighted(0), "control needs an unfinished dense-square cursor")
            w:advance(100)
            for _, object in ipairs(pile) do
                equal(object:isHighlighted(0), true, boundary .. " discarded an eligible pending item")
            end
            w:checkBudgets()
        end
    end
end)

test("unclamped native world offsets remain eligible inside the discovery lattice", function()
    for _, mode in ipairs({"normal", "wishlist", "both"}) do
        local w = movingWorld(mode)
        local displaced = w:addWanted(-14.5, -14.5, 0)
        -- Native AddWorldInventoryItem forwards raw offsets to the world object;
        -- getWorldPosX/Y add them to the square coordinates without clamping.
        -- Its square is in the sweep's corner, outside the radius circle, but
        -- the actual object is nearby. A tile-AABB exclusion would lose it.
        displaced.x, displaced.y = -5, -5
        w:advance(100)
        equal(displaced:isHighlighted(0), true)
        w:checkBudgets()
    end
end)

test("overlapping dense-square cursors are shared across multiple completed sweeps", function()
    local w, pile = movingWorld("both"), {}
    for index = 1, 30000 do pile[index] = w:addWanted(.5, .5, 0) end
    local square, lastIndex = pile[1].square, -1
    local objects = square:getWorldObjects()
    square.getWorldObjects = function()
        return {size = function() return objects:size() end, get = function(_, index)
            assert(index > lastIndex, "a new sweep duplicated or restarted a pending square's cursor")
            lastIndex = index
            return objects:get(index)
        end}
    end
    local query, firstCorner, newCorner = w.cell.getGridSquare, 0, false
    w.cell.getGridSquare = function(cell, x, y, z)
        if x == -15 and y == -15 then firstCorner = firstCorner + 1 end
        if x == 16 and y == 15 then newCorner = true end
        return query(cell, x, y, z)
    end
    w:advance(1)
    w.player.x = 1.5; w:advance(60)
    w.player.x = .5; w:advance(60)
    assert(newCorner and firstCorner >= 2, "control must finish sweeps from both route centers")
    equal(w.highlighter.getStatus().pendingSquares, 1)
    assert(lastIndex < #pile - 1, "control must keep a live dense-square cursor across the sweeps")
    w:checkBudgets()
end)

test("pending cursors stay inside a bounded discovery domain over a long dense corridor", function()
    local w = movingWorld("normal")
    -- Lazy huge lists isolate cursor cardinality without allocating millions of
    -- physical doubles. Actual distinct items are exercised by the pile tests.
    for x = 0, 1199 do
        local object = w:addWanted(x + .5, .5, 0)
        object.square.getWorldObjects = function()
            return {size = function() return 1000000 end, get = function()
                w.itemReads = w.itemReads + 1
                return object
            end}
        end
    end
    for tile = 1, 1100 do
        w.player.x = tile + .5; w:advance(1)
        -- Only one row contains piles: each retained sweep domain has at most
        -- 31 squares, even though the whole route crosses over a thousand.
        assert(w.highlighter.getStatus().pendingSquares <= 31, "old sweep domains accumulated pending cursors")
    end
    w:apply("Enabled", false); w:advance(16)
    equal(w.highlighter.getStatus().pendingSquares, 0)
    equal(w.highlighter.getStatus().highlightedObjects, 0)
    w:checkBudgets()
end)

test("pending moving sweeps reset on radius, floor, teleport and cell changes", function()
    for _, transition in ipairs({"radius", "floor", "teleport", "cell"}) do
        local w, old = movingWorld("normal"), {}
        for index = 1, 3000 do old[index] = w:addWanted(10.5, .5, 0) end
        w:advance(18)
        assert(w.highlighter.getStatus().highlightedObjects > 128, "control needs batched cleanup")
        assert(w.highlighter.getStatus().scanning, "control needs an unfinished sweep")
        local x, z = .5, 0
        if transition == "radius" then w:apply("Radius", 1); x = 4.5 end
        if transition == "floor" then w.player.z = 1; z = 1 end
        if transition == "teleport" then w.player.x = 100.5; x = 100.5 end
        if transition == "cell" then
            w.squares = {}
            w.cell = {getGridSquare = function(_, sx, sy, sz)
                return w.squares[sx .. ":" .. sy .. ":" .. sz]
            end}
        end
        local current = w:addWanted(x, .5, z)
        w:advance(100)
        for _, object in ipairs(old) do
            equal(object:isHighlighted(0), false, transition .. " retained an old outline or pending write")
        end
        equal(current:isHighlighted(0), true, transition .. " did not restart current discovery")
        w:checkBudgets()
    end
end)

test("session cleanup discards pending movement work and preserves foreign ownership", function()
    local w, pile = movingWorld("both"), {}
    for index = 1, 3000 do pile[index] = w:addWanted(.5, .5, 0) end
    w:walk(2, 1)
    local foreign = pile[1]
    foreign:setHighlightColor(0, .1, .2, .3, 1)
    foreign:setOutlineHighlightCol(0, .1, .2, .3, 1)
    Events.OnMainMenuEnter.fire()
    for _ = 1, 30 do Events.OnTickEvenPaused.fire() end
    for _, object in ipairs(pile) do equal(object:isHighlighted(0), object == foreign) end
    equal(w.highlighter.getStatus().highlightedObjects, 0)
    equal(w.highlighter.getStatus().scanning, false)
    equal(w.highlighter.getStatus().clearing, false)
    w.squares = {}
    Events.OnGameStart.fire()
    local current = w:addWanted(.5, .5, 0)
    w:walk(20)
    equal(current:isHighlighted(0), true)
    for _, object in ipairs(pile) do equal(object:isHighlighted(0), object == foreign) end
    w:checkBudgets()
end)

test("cleanup makes progress while the game is paused", function()
    local w = setup()
    local pile = {}
    for i = 1, 1000 do pile[i] = w:add(0.5, 0.5, 0, "Mod.Item" .. i) end
    w:advance(100)
    w.settings.toggle()
    for _ = 1, 10 do Events.OnTickEvenPaused.fire() end
    for _, object in ipairs(pile) do equal(object.flags[0], false) end
    equal(w.highlighter.getStatus().clearing, false)
end)

test("highlight toggle leaves unrelated inventory, media and menu state alone", function()
    local w = setup(nil, true)
    local notifications = {highlight = 0, inventory = 0, media = 0, menu = 0}
    w.highlighter.settingsChanged = function() notifications.highlight = notifications.highlight + 1 end
    for feature, key in pairs({InventoryFilter = "inventory", TVRadio = "media", ContextMenus = "menu"}) do
        local name = key
        PZSurvivorToolkit[feature] = {settingsChanged = function()
            notifications[name] = notifications[name] + 1
        end}
    end
    w.settings.toggle()
    equal(w.settings.isEnabled(), false)
    equal(w.saves, 1)
    equal(notifications.highlight, 1)
    equal(notifications.inventory, 0)
    equal(notifications.media, 0)
    equal(notifications.menu, 0)
    w.options:apply()
    equal(notifications.highlight, 1)
    equal(notifications.inventory, 0)
    equal(notifications.media, 0)
    equal(notifications.menu, 0)
end)

test("Apply dispatches only affected consumers, once after commit", function()
    local w = setup(nil, true)
    local notifications = {}
    for _, feature in ipairs({"Highlighter", "InventoryFilter", "TVRadio", "ContextMenus"}) do
        local name = feature
        PZSurvivorToolkit[feature] = PZSurvivorToolkit[feature] or {}
        PZSurvivorToolkit[feature].settingsChanged = function()
            notifications[name] = (notifications[name] or 0) + 1
        end
    end
    local cases = {
        { { {"ToggleKey", 12}, {"ActionQueue", false}, {"ImproveVHSControls", false} }, {} },
        { { {"Enabled", false}, {"Radius", 4}, {"Color", {r=.2, g=.3, b=.4, a=.5}} }, {Highlighter=1} },
        { { {"InventoryFilters", false} }, {InventoryFilter=1} },
        { { {"ItemTags", false} }, {InventoryFilter=1, ContextMenus=1} },
        { { {"ContextMenus", false} }, {ContextMenus=1} },
        { { {"KeepMediaWindowOpen", false} }, {TVRadio=1} },
    }
    for _, case in ipairs(cases) do
        notifications = {}
        for _, change in ipairs(case[1]) do w:commit(change[1], change[2]) end
        equal(next(notifications), nil, "control callbacks must not notify before commit")
        w.options:apply()
        for _, feature in ipairs({"Highlighter", "InventoryFilter", "TVRadio", "ContextMenus"}) do
            equal(notifications[feature] or 0, case[2][feature] or 0, feature)
        end
        w.options:apply()
        for feature, amount in pairs(notifications) do equal(amount, case[2][feature], "no-op Apply") end
    end
end)

test("unrelated and unchanged Apply preserves a large ground pile even while paused", function()
    local w = setup()
    local pile = {}
    for i = 1, 1000 do pile[i] = w:add(.5, .5, 0, "Mod.Item" .. i) end
    w:advance(100)
    w:apply("ToggleKey", 12)
    w:apply("ShowHighlightButton", false)
    w:apply("Color", w.settings.getColor()) -- equal RGBA in a different table
    w:apply("Radius", w.options.dict.Radius:getValue())
    for _ = 1, 10 do Events.OnTickEvenPaused.fire() end
    equal(w.highlighter.getStatus().clearing, false)
    for _, object in ipairs(pile) do equal(object:isHighlighted(0), true) end
    w:apply("Enabled", false)
    for _ = 1, 10 do Events.OnTickEvenPaused.fire() end
    for _, object in ipairs(pile) do equal(object:isHighlighted(0), false) end
end)

test("Wishlist Apply leaves the shared scanner alone except for ground settings", function()
    local w = setup()
    local options = w:loadWishlist()
    local notifications = 0
    w.highlighter.settingsChanged = function() notifications = notifications + 1 end
    w:apply("Rows", false, options)
    w:apply("Crafting", false, options)
    w:apply("OpenKey", 12, options)
    w:apply("Color", {r=.25, g=.85, b=.75, a=1}, options)
    equal(notifications, 0)
    for _, channel in ipairs({"r", "g", "b", "a"}) do
        local color = options.dict.Color:getValue()
        local value = {r=color.r, g=color.g, b=color.b, a=color.a}
        value[channel] = value[channel] / 2
        w:apply("Color", value, options)
    end
    equal(notifications, 4, "each RGBA component invalidates the scanner")
    w:commit("Ground", false, options)
    equal(notifications, 4, "ground callback only marks the pending update")
    options:apply()
    equal(notifications, 5)
    options:apply()
    equal(notifications, 5)
end)

test("both settings groups commit before shared ground cleanup while paused", function()
    local w = setup()
    local options = w:loadWishlist()
    PZSurvivorWishlist.Client = {hasWanted = function() return true end, isWanted = function() return true end}
    local pile = {}
    for i = 1, 1000 do
        pile[i] = w:add(.5, .5, 0, "Base.Hammer")
        pile[i].item.getFullType = function() return "Base.Hammer" end
    end
    w:advance(100)
    local clear = w.highlighter.settingsChanged
    w.highlighter.settingsChanged = function()
        equal(w.settings.isEnabled(), false)
        equal(PZSurvivorWishlist.Settings.groundEnabled(), false)
        clear()
    end
    w:commit("Enabled", false)
    w:commit("Ground", false, options)
    w.options:apply()
    options:apply()
    for _ = 1, 10 do Events.OnTickEvenPaused.fire() end
    for _, object in ipairs(pile) do equal(object:isHighlighted(0), false) end
    equal(w.highlighter.getStatus().clearing, false)
end)

test("settings Apply notifies once after all option values are committed", function()
    local w = setup(nil, true)
    local observed = {}
    w.highlighter.settingsChanged = function()
        observed[#observed + 1] = {
            enabled = w.settings.isEnabled(), color = w.settings.getColor(),
            radius = w.settings.getRadius(), key = w.settings.getToggleKey(),
            mediaWindow = w.settings.keepMediaWindowOpen(),
        }
    end
    local changes = {
        { "Enabled", false }, { "Color", { r = 0.2, g = 0.4, b = 0.6, a = 0.8 } },
        { "Radius", 4 }, { "ToggleKey", 12 }, { "KeepMediaWindowOpen", false },
    }
    -- MainOptions commits each control, then applies the options group once.
    for _, change in ipairs(changes) do
        w:commit(change[1], change[2])
    end
    equal(#observed, 0, "individual controls must not expose partial settings")
    w.options:apply()
    equal(#observed, 1, "one Apply must produce one settings notification")
    equal(observed[1].enabled, false)
    equal(observed[1].color.r, 0.2)
    equal(observed[1].color.g, 0.4)
    equal(observed[1].color.b, 0.6)
    equal(observed[1].color.a, 0.8)
    equal(observed[1].radius, 20)
    equal(observed[1].key, 12)
    equal(observed[1].mediaWindow, false)
end)

if NativeModOptionsSource then
    test("saved nondefault settings do not dirty consumers on load or unrelated Apply", function()
        local w = setup("tickbox|PZSurvivorToolkit|Enabled|false\ncombobox|PZSurvivorToolkit|Radius|4\n"
            .. "colorpicker|PZSurvivorToolkit|Color|0.2 0.3 0.4 0.5\n"
            .. "tickbox|PZSurvivorWishlist|Ground|false\ncolorpicker|PZSurvivorWishlist|Color|0.4 0.5 0.6 0.7\n")
        local options = w:loadWishlist()
        local notifications = 0
        w.highlighter.settingsChanged = function() notifications = notifications + 1 end
        equal(w.settings.isEnabled(), false)
        equal(w.settings.getRadius(), 20)
        equal(w.settings.getColor().a, .5)
        equal(PZSurvivorWishlist.Settings.groundEnabled(), false)
        equal(PZSurvivorWishlist.Settings.color().a, .7)
        w.options:apply()
        options:apply()
        w:apply("ToggleKey", 12)
        w:apply("OpenKey", 12, options)
        equal(notifications, 0)
        w.settings.toggle()
        w.options:apply()
        equal(notifications, 1, "immediate F8 notification must not be replayed by Apply")
    end)
    test("native queue defaults on when an older settings file has no queue entry", function()
        local w = setup("tickbox|PZSurvivorToolkit|Enabled|false\n", true)
        equal(w.settings.actionQueue(), true)
    end)
    test("native ModOptions saves and reloads highlight and media-window settings", function()
        local w = setup(nil, true)
        w:apply("Color", { r = 0.2, g = 0.4, b = 0.6, a = 0.8 })
        w:apply("Radius", 4)
        w:apply("ToggleKey", 12)
        w:apply("KeepMediaWindowOpen", false)
        w:apply("ImproveVHSControls", false)
        w:apply("ShowHighlightButton", false)
        w:apply("NeutralClothingComparisons", false)
        w:apply("BulkDismantle", false)
        w:apply("BulkCutClothing", false)
        w:apply("BulkRemoveBatteries", false)
        w:apply("BulkUnload", false)
        w:apply("BulkRemoveAttachments", false)
        w:apply("QuantityTransfers", false)
        w:apply("UninstallToGround", false)
        equal(w.settings.actionQueue(), true)
        w:apply("ActionQueue", false)
        equal(w.settings.craftChains(), true)
        w:apply("CraftChains", false)
        w:apply("ContextMenus", false)
        w.settings.toggle()
        local reloaded = setup(w.file, true)
        equal(reloaded.settings.isEnabled(), false)
        equal(reloaded.settings.getRadius(), 20)
        equal(reloaded.settings.getToggleKey(), 12)
        equal(reloaded.settings.getColor().g, 0.4)
        equal(reloaded.settings.keepMediaWindowOpen(), false)
        equal(reloaded.settings.improveVHSControls(), false)
        equal(reloaded.settings.showHighlightButton(), false)
        equal(reloaded.settings.neutralClothingComparisons(), false)
        equal(reloaded.settings.bulkDismantle(), false)
        equal(reloaded.settings.bulkCutClothing(), false)
        equal(reloaded.settings.bulkRemoveBatteries(), false)
        equal(reloaded.settings.bulkUnload(), false)
        equal(reloaded.settings.bulkRemoveAttachments(), false)
        equal(reloaded.settings.quantityTransfers(), false)
        equal(reloaded.settings.uninstallToGround(), false)
        equal(reloaded.settings.actionQueue(), false)
        equal(reloaded.settings.craftChains(), false)
        equal(reloaded.settings.contextMenus(), false)
    end)
end

test("inactive TV mod leaves no media settings, even with a saved option", function()
    local saved = "tickbox|PZSurvivorToolkit|KeepMediaWindowOpen|false\n"
    local w = setup(saved, false)
    equal(w.options.dict.KeepMediaWindowOpen, nil)
    equal(w.options.dict.ImproveVHSControls, nil)
    equal(w.settings.improveVHSControls(), false)
    equal(w.settings.keepMediaWindowOpen(), false)
    for _, entry in ipairs(w.options.data) do
        assert(entry.name ~= "UI_options_PZSurvivorToolkit_media_title", "inactive mod title is visible")
    end
    w.options:apply()
    if NativeModOptionsSource then
        PZAPI.ModOptions:save()
        saved = w.file
    end
    local enabled = setup(nil, true)
    equal(enabled.settings.keepMediaWindowOpen(), true)
    equal(enabled.settings.improveVHSControls(), true)
    assert(enabled.options.dict.KeepMediaWindowOpen, "active mod option missing")
    local found = false
    for _, entry in ipairs(enabled.options.data) do
        if entry.name == "UI_options_PZSurvivorToolkit_media_title" then found = true end
    end
    assert(found, "active mod section missing")
    if NativeModOptionsSource then
        local reenabled = setup(saved, true)
        equal(reenabled.settings.keepMediaWindowOpen(), false, "disabling the mod must preserve its saved option")
    end
end)

test("navigator option is hidden without the mod, toggleable and persisted", function()
    local absent = setup(nil, false, false, false)
    equal(absent.options.dict.NavigatorDashboard, nil)
    equal(absent.settings.navigatorDashboard(), false)
    local active = setup(nil, false, false, true)
    equal(active.settings.navigatorDashboard(), true)
    active:apply("NavigatorDashboard", false)
    equal(active.settings.navigatorDashboard(), false)
    if NativeModOptionsSource then
        PZAPI.ModOptions:save()
        local reloaded = setup(active.file, false, false, true)
        equal(reloaded.settings.navigatorDashboard(), false)
    end
end)

test("legacy quantity and medicine mods suppress duplicate settings", function()
    local w = setup(nil, false, true, false, {TakeAnyAmount = true, MedicineMoodlesB42 = true})
    equal(w.options.dict.QuantityTransfers, nil)
    equal(w.settings.quantityTransfers(), false)
    equal(w.options.dict.MedicineMoodleSync, nil)
    equal(w.options.dict.MedicineHerbs, nil)
    equal(w.settings.medicineMoodleSync(), false)
    equal(w.settings.medicineHerbs(), false)
end)

test("context menu defaults and editor are suppressed by external organizers", function()
    local w = setup()
    equal(w.settings.contextMenus(), true)
    assert(w.options.dict.ContextMenuEditor.onclick)
    w:apply("ContextMenus", false)
    equal(w.settings.contextMenus(), false)
    for _, id in ipairs({"ContextMenuOrganizer", "ContextMenuOrganizerWorld"}) do
        local external = setup(nil, false, false, false, {[id] = true})
        equal(external.options.dict.ContextMenus, nil)
        equal(external.options.dict.ContextMenuEditor, nil)
        equal(external.settings.contextMenus(), false)
    end
end)

test("medicine options are conditional, independently toggleable and persisted", function()
    local absent = setup("tickbox|PZSurvivorToolkit|MedicineHerbs|true\n", false, false)
    equal(absent.options.dict.MedicineMoodleSync, nil)
    equal(absent.options.dict.MedicineHerbs, nil)
    equal(absent.settings.medicineMoodleSync(), false)
    equal(absent.settings.medicineHerbs(), false)
    for _, entry in ipairs(absent.options.data) do
        assert(entry.name ~= "UI_options_PZSurvivorToolkit_medicine_title", "inactive medicine section visible")
    end
    local active = setup(nil, false, true)
    equal(active.settings.medicineMoodleSync(), true)
    equal(active.settings.medicineHerbs(), true)
    active:apply("MedicineMoodleSync", false)
    equal(active.settings.medicineMoodleSync(), false)
    equal(active.settings.medicineHerbs(), true)
    active:apply("MedicineHerbs", false)
    equal(active.settings.medicineHerbs(), false)
    if NativeModOptionsSource then
        PZAPI.ModOptions:save()
        local reloaded = setup(active.file, false, true)
        equal(reloaded.settings.medicineMoodleSync(), false)
        equal(reloaded.settings.medicineHerbs(), false)
    end
end)

test("media windows keep outside clicks, native close and live option rollback", function()
    local w = setup(nil, true)
    local active = false
    getActivatedMods = function() return {contains = function(_, id) return active and id == "TVRadio_ReInvented" end} end
    local button = {visible = false, width = 18}
    function button:setVisible(value) self.visible = value end
    function button:setX(value) self.x = value end
    function button:setY(value) self.y = value end
    function button:getWidth() return self.width end
    function button:bringToTop() self.top = true end
    local window = {closeButton = button, width = 283, visible = true}
    function window:getWidth() return self.width end
    function window:close() self.visible = false end
    ISRadioWindow = {instances = {}, instancesIso = {[0] = window}, activate = function()
        window.visible = true
        button:setVisible(false)
        return window
    end, prerender = function(self) self.width = 366 end,
    onMouseDownOutside = function(self, x, y)
        if x < 0 or y < 0 or x > self.width or y > 300 then self:close() end
        return "upstream"
    end, update = function() end}
    local original, update = ISRadioWindow.onMouseDownOutside, ISRadioWindow.update
    require("PZSurvivorToolkit/TVRadio")
    Events.OnGameStart.fire()
    equal(ISRadioWindow.onMouseDownOutside, original, "inactive mod must stay untouched")
    active = true
    Events.OnGameStart.fire()
    local hooked = ISRadioWindow.activate
    Events.OnGameStart.fire()
    equal(ISRadioWindow.activate, hooked, "repeated start must not stack wrappers")
    equal(ISRadioWindow.activate(), window)
    equal(button.visible, true)
    equal(button.x, 262)
    equal(button.top, true)
    ISRadioWindow.prerender(window)
    equal(button.x, 345, "close button follows the device layout")
    ISRadioWindow.onMouseDownOutside(window, -20, 20)
    equal(window.visible, true)
    window:close()
    equal(window.visible, false, "native close remains usable")
    ISRadioWindow.activate()
    w:apply("KeepMediaWindowOpen", false)
    equal(button.visible, false, "applying options updates an already open window")
    equal(ISRadioWindow.onMouseDownOutside(window, -20, 20), "upstream")
    equal(window.visible, false)
    w:apply("KeepMediaWindowOpen", true)
    ISRadioWindow.activate()
    equal(button.visible, true)
    equal(ISRadioWindow.update, update, "range and device cleanup must remain native")
end)

test("wear comparisons keep zero neutral and preserve gains, losses and replacement items", function()
    local w = setup()
    local previousRequire = require
    require = function() end
    local replaced = { "Base.Tshirt_DefaultTEXTURE_TINT" }
    local description
    ISInventoryPaneContextMenu = { doWearClothingTooltip = function(player, item, current, option)
        equal(player, 1); equal(item, 2); equal(current, 3)
        option.toolTip = description and { description = description } or nil
        return replaced
    end }
    dofile(client .. "PZSurvivorToolkit/WearComparison.lua")
    require = previousRequire
    for _, enabled in ipairs({true, false, true}) do
      w:apply("NeutralClothingComparisons", enabled)
      for _, delta in ipairs({ "+0", "-0", "0", "+10", "-5" }) do
        local color = delta == "-5" and "<RGB:1.00,0.00,0.00>" or "<RGB:0.00,1.00,0.00>"
        local row = " Bite defense: <SETX:110> 10 (" .. delta .. ") <LINE> "
        description = "Replace: Shirt <LINE> " .. color .. row
        local option = {}
        equal(ISInventoryPaneContextMenu.doWearClothingTooltip(1, 2, 3, option), replaced)
        local expectedColor = enabled and delta:match("^[+-]?0$") and "<RGB:0.8,0.8,0.8>" or color
        equal(option.toolTip.description, "Replace: Shirt <LINE> " .. expectedColor .. row)
      end
    end
    description = nil
    equal(ISInventoryPaneContextMenu.doWearClothingTooltip(1, 2, 3, {}), replaced)
end)

test("wishlist highlights only wanted visible loose items and cooperates with Toolkit", function()
    local w = setup()
    local wanted, enabled = true, true
    PZSurvivorWishlist = {
        Client = { hasWanted = function() return wanted end,
            isWanted = function(_, fullType) return wanted and fullType == "Base.Hammer" end },
        Settings = { groundEnabled = function() return enabled end,
            color = function() return {r = 0.25, g = 0.85, b = 0.75, a = 1} end },
    }
    local oldRequire = require
    require = function() end
    dofile(client .. "PZSurvivorWishlist/Ground.lua")
    require = oldRequire
    equal(PZSurvivorWishlist.Highlighter, w.highlighter, "settings retain the shared scanner alias")
    local visible = w:add(0.3, 0.4, 0, "Base.Hammer")
    local hidden = w:add(1.3, 0.4, 0, "Base.Hammer")
    local other = w:add(0.3, 1.4, 0, "Base.Nails")
    for _, object in ipairs({visible, hidden, other}) do
        object.item.getFullType = function() return object.name end
    end
    hidden.square.visible[0] = false
    w:advance(70)
    equal(PZSurvivorWishlist.Highlighter.getStatus().lastError, nil)
    equal(visible:getHighlightColor(0):getG(), 0.85, "wishlist colour wins over Toolkit")
    equal(hidden:isHighlighted(0), false, "walls and FOV still apply")
    equal(other:getHighlightColor(0):getG(), 0.55, "Toolkit keeps other loose highlights")
    w:apply("Enabled", false)
    w:advance(70)
    equal(other:isHighlighted(0), false)
    equal(visible:isHighlighted(0), true, "wishlist works with Toolkit scanner disabled")
    wanted = false
    w:advance(70)
    equal(visible:isHighlighted(0), false, "completed or revoked goal releases highlight")
    wanted = true
    w:advance(70)
    equal(visible:isHighlighted(0), true)
    enabled = false
    w:advance(70)
    equal(visible:isHighlighted(0), false, "wishlist toggle releases existing outlines")
    PZSurvivorWishlist = nil
end)

test("wishlist revisions, colour and enable changes reclassify owned outlines", function()
    local w = setup()
    local object = w:add(0.5, 0.5, 0, "Base.Hammer")
    object.item.getFullType = function() return object.name end
    w:advance(70)
    equal(object:getHighlightColor(0):getG(), 0.55)
    local list = {revision = 1, entries = { ["Base.Hammer"] = {done = false} }}
    local enabled, colour = true, {r = 0.25, g = 0.85, b = 0.75, a = 1}
    PZSurvivorWishlist = {
        Client = {hasWanted = function()
            for _, entry in pairs(list.entries) do if not entry.done then return true end end
            return false
        end, isWanted = function(_, fullType)
            return list.entries[fullType] and not list.entries[fullType].done
        end},
        Settings = {groundEnabled = function() return enabled end, color = function() return colour end},
    }
    w:advance(1)
    equal(object:getHighlightColor(0):getG(), 0.85, "a late Wishlist load takes over our normal outline")
    list = {revision = 2, entries = { ["Base.Hammer"] = {done = true} }}
    w:advance(1)
    equal(object:getHighlightColor(0):getG(), 0.55, "a completed entry returns to normal highlighting")
    list = {revision = 3, entries = { ["Base.Hammer"] = {done = false} }}
    w:advance(1)
    equal(object:getHighlightColor(0):getG(), 0.85)
    colour.g = 0.4
    w:advance(1)
    equal(object:getHighlightColor(0):getG(), 0.4, "changed wanted colour replaces only our own colour")
    enabled = false
    w:advance(1)
    equal(object:getHighlightColor(0):getG(), 0.55, "disabling wanted highlighting restores the normal colour")
    enabled = true
    w:advance(1)
    object:setHighlightColor(0, 0.1, 0.2, 0.3, 1)
    object:setOutlineHighlightCol(0, 0.1, 0.2, 0.3, 1)
    list = {revision = 4, entries = {}}
    w:advance(1)
    equal(object:getHighlightColor(0):getG(), 0.2, "revision changes preserve foreign takeover")
    w.highlighter.settingsChanged()
    equal(object:isHighlighted(0), true)
    equal(object:getHighlightColor(0):getG(), 0.2)
end)

test("one scanner retains the separate normal and wanted radii", function()
    local w = setup()
    local enabled = true
    PZSurvivorWishlist = {
        Client = {hasWanted = function() return true end,
            isWanted = function(_, fullType) return fullType == "Base.Hammer" end},
        Settings = {groundEnabled = function() return enabled end,
            color = function() return {r = 0.25, g = 0.85, b = 0.75, a = 1} end},
    }
    local wanted = w:add(12.5, 0.5, 0, "Base.Hammer")
    local normal = w:add(12.5, 1.5, 0, "Base.Nails")
    local farWanted = w:add(18.5, 0.5, 0, "Base.Hammer")
    local farNormal = w:add(18.5, 1.5, 0, "Base.Nails")
    for _, object in ipairs({wanted, normal, farWanted, farNormal}) do
        object.item.getFullType = function() return object.name end
    end
    w:apply("Radius", 1)
    w:advance(70)
    equal(wanted:isHighlighted(0), true, "wanted radius remains fifteen with normal radius five")
    equal(normal:isHighlighted(0), false)
    w:apply("Radius", 4)
    w:advance(100)
    equal(farNormal:isHighlighted(0), true)
    equal(farWanted:isHighlighted(0), false, "wanted items outside fifteen do not fall back to normal")
    enabled = false
    w:advance(100)
    equal(farWanted:isHighlighted(0), true, "disabling wanted highlighting restores the normal radius")
    enabled = true
    w:advance(1)
    equal(farWanted:isHighlighted(0), false)
    w:pickup(wanted)
    w:advance(1)
    equal(wanted:isHighlighted(0), false, "the shared scanner releases stale wanted world items")
end)

test("wanted and normal items share the same dense-pile budget", function()
    local w = setup()
    PZSurvivorWishlist = {
        Client = {hasWanted = function() return true end,
            isWanted = function(_, fullType) return fullType == "Base.Hammer" end},
        Settings = {groundEnabled = function() return true end,
            color = function() return {r = 0.25, g = 0.85, b = 0.75, a = 1} end},
    }
    local pile = {}
    for i = 1, 1000 do
        local object = w:add(0.5, 0.5, 0, i % 2 == 0 and "Base.Hammer" or "Base.Nails")
        object.item.getFullType = function() return object.name end
        pile[i] = object
    end
    w:advance(100)
    for i, object in ipairs(pile) do
        equal(object:getHighlightColor(0):getG(), i % 2 == 0 and 0.85 or 0.55)
    end
    assert(w.maxItemReads <= 128, "wanted items must not start a second discovery pass")
    assert(w.maxInspections <= 256, "wanted items must not start a second maintenance pass")
end)

test("movement discovery reuses successful maintenance only within the current tick", function()
    local w = setup()
    local pile = {}
    for i = 1, 16 do pile[i] = w:add(0.5, 0.5, 0, "Base.Hammer") end
    w:advance(5)
    for i = 1, 10 do
        w.player.x = i % 2 == 0 and 0.5 or 1.5
        w:advance(1)
        equal(w.itemReads, 16, "movement still discovers the nearby pile on this tick")
        equal(w.inspections, 16, "overlapping discovery must not re-inspect maintained objects")
    end
    pile[1].square.visible[0] = false
    w:advance(1)
    for _, object in ipairs(pile) do equal(object:isHighlighted(0), false, "next-tick FOV remains live") end
    pile[1].square.visible[0] = true
    w.player.x = 2.5
    w:advance(1)
    for _, object in ipairs(pile) do equal(object:isHighlighted(0), true) end
    pile[1]:setHighlightColor(0, 0.1, 0.2, 0.3, 1)
    pile[1]:setOutlineHighlightCol(0, 0.1, 0.2, 0.3, 1)
    w:advance(1)
    pile[1].square.visible[0] = false
    w:advance(1)
    equal(pile[1]:isHighlighted(0), true, "next-tick foreign takeover is never claimed or cleared")
end)

test("empty authoritative Wishlist does no world work while moving and wakes for new goals", function()
    local w = setup()
    w:apply("Enabled", false)
    w:loadWishlist()
    Events.OnServerCommand = {Add = function() end}
    getSpecificPlayer = function(num) if w.player and num == w.player.num then return w.player end end
    getNumActivePlayers = function() return 1 end
    isClient = function() return true end
    sendClientCommand = function() end
    PZSurvivorWishlist.Service = {username = function() return "local" end}
    local originalRequire = require
    require = function() end
    dofile(client .. "PZSurvivorWishlist/Client.lua")
    require = originalRequire
    local C = PZSurvivorWishlist.Client
    local function snapshot(entries, shared)
        C.receive(0, {lists = shared and {{id = "shared", owner = "other", entries = entries}}
            or {{id = "local", owner = "local", entries = entries}}})
    end
    local pile = {}
    for i = 1, 500 do
        local object = w:add(0.5, 0.5, 0, "Base.Hammer")
        object.item.getFullType = function() return object.name end
        pile[i] = object
    end
    snapshot({})
    for i = 1, 120 do
        w.player.x = i % 2 == 0 and 0.5 or 1.5
        w:advance(1)
    end
    equal(w.gridReads, 0, "empty wanted membership must not query world squares")
    equal(w.maxItemReads, 0, "empty wanted membership must not discover loose items")
    equal(w.maxInspections, 0, "empty wanted membership must not inspect items")
    snapshot({["Base.Hammer"] = {done = false}})
    w:advance(100)
    for _, object in ipairs(pile) do equal(object:isHighlighted(0), true) end
    assert(w.maxItemReads <= 128 and w.maxInspections <= 256, "new goals retain dense-pile budgets")
    snapshot({["Base.Hammer"] = {done = true}})
    w:advance(8)
    equal(w.highlighter.getStatus().highlightedObjects, 0, "completed final goal clears every owned highlight")
    local reads = w.gridReads
    w:advance(60)
    equal(w.gridReads, reads, "completed goals return to idle world workload")
    snapshot({["Base.Hammer"] = {done = false}}, true)
    w:advance(100)
    equal(pile[1]:isHighlighted(0), true, "shared goals wake the scanner without movement")
    snapshot({}) -- the shared list was revoked
    w:advance(8)
    equal(w.highlighter.getStatus().highlightedObjects, 0)
    reads = w.gridReads
    w:advance(30)
    equal(w.gridReads, reads, "revoked final goal returns to idle")
    local query, outsideNormalRadius = w.cell.getGridSquare, false
    w.cell.getGridSquare = function(cell, x, y, z)
        if math.abs(x - math.floor(w.player.x)) > 5 or math.abs(y - math.floor(w.player.y)) > 5 then
            outsideNormalRadius = true
        end
        return query(cell, x, y, z)
    end
    w:apply("Radius", 1)
    w:apply("Enabled", true)
    w:advance(100)
    equal(pile[1]:isHighlighted(0), true, "normal highlighting remains independent of empty Wishlist")
    equal(outsideNormalRadius, false, "empty Wishlist must not expand normal discovery to radius fifteen")
    w:apply("Enabled", false)
    w:advance(8)
    snapshot({["Base.Hammer"] = {done = false}})
    w:advance(100)
    Events.OnMainMenuEnter.fire()
    w:advance(8)
    equal(C.hasWanted(0), false, "reconnect cannot retain previous-session goals")
    reads = w.gridReads
    w:advance(30)
    equal(w.gridReads, reads)
    Events.OnGameStart.fire()
    w:advance(1)
    equal(C.hasWanted(0), false)
    snapshot({["Base.Hammer"] = {done = false}})
    w:advance(100)
    equal(pile[1]:isHighlighted(0), true, "new session snapshots resume highlighting")
end)

test("native highlighter results own eligibility and foreign-highlight decisions", function()
    local w = setup()
    local object = w:add(0.5, 0.5, 0, "Base.Hammer")
    object.getSquare = function() error("native eligibility must not repeat Lua getters") end
    local distance, distanceCalls, matchesCalls = -1, 0, 0
    toolkitGroundHighlightDistance = function(candidate, cell, playerNum, z, x, y, radius)
        equal(candidate, object)
        equal(cell, w.cell)
        equal(playerNum, 0)
        equal(z, 0)
        equal(x, w.player.x)
        equal(y, w.player.y)
        equal(radius, 15)
        distanceCalls = distanceCalls + 1
        return distance
    end
    local matches = true
    toolkitGroundHighlightMatches = function(candidate, playerNum, outline, attached, r, g, b, a)
        equal(candidate, object)
        equal(playerNum, 0)
        equal(outline, "1:0.55:0.05:1")
        equal(attached, false)
        equal(r, 1); equal(g, 0.55); equal(b, 0.05); equal(a, 1)
        matchesCalls = matchesCalls + 1
        return matches
    end
    w:advance(70)
    assert(distanceCalls > 0)
    equal(object:isHighlighted(0), false, "negative native distance is final rejection")
    distance = 0 -- zero is a valid squared distance, not rejection
    w:advance(70)
    equal(object:isHighlighted(0), true)
    assert(matchesCalls > 0, "stable owned highlights use native matching")
    object:setHighlightColor(0, 0, 0, 1, 1)
    matches = false
    w:advance(1)
    w:apply("Enabled", false)
    equal(object:isHighlighted(0), true, "foreign takeover must survive native mismatch and cleanup")
    equal(object:getHighlightColor(0):getB(), 1)
end)

test("unsupported native highlighter falls back for refresh and cleanup", function()
    local w = setup()
    local object = w:add(0.5, 0.5, 0, "Base.Hammer")
    local distanceCalls, matchesCalls = 0, 0
    toolkitGroundHighlightDistance = function() distanceCalls = distanceCalls + 1; return nil end
    toolkitGroundHighlightMatches = function() matchesCalls = matchesCalls + 1; return nil end
    w:advance(70)
    equal(object:isHighlighted(0), true)
    assert(distanceCalls > 0 and matchesCalls > 0)
    object.square.visible[0] = false
    w:advance(1)
    equal(object:isHighlighted(0), false, "fallback keeps live visibility and clears owned state")
    object.square.visible[0] = true
    w:advance(70)
    equal(object:isHighlighted(0), true)
    w:apply("Enabled", false)
    equal(object:isHighlighted(0), false)
end)

test("wishlist-only rejects other types before native eligibility work", function()
    local w = setup()
    w:apply("Enabled", false)
    PZSurvivorWishlist = {
        Client = { hasWanted = function() return true end,
            isWanted = function(_, fullType) return fullType == "Base.Hammer" end },
        Settings = { groundEnabled = function() return true end,
            color = function() return {r = 0.25, g = 0.85, b = 0.75, a = 1} end },
    }
    local wanted = w:add(0.5, 0.5, 0, "Base.Hammer")
    wanted.item.getFullType = function() return "Base.Hammer" end
    for index = 1, 200 do
        local other = w:add(0.5, 0.5, 0, "Base.Nails")
        other.item.getFullType = function() return "Base.Nails" end
        other.getSquare = function() error("unwanted item must not enter native eligibility") end
    end
    w:advance(100)
    equal(wanted:isHighlighted(0), true)
    equal(w.highlighter.getStatus().highlightedObjects, 1)
    assert(w.maxItemReads <= 128 and w.maxInspections <= 256)
end)

print("Passed " .. count .. " behavioural tests (Lua 5.1; game rendering remains untested).")
