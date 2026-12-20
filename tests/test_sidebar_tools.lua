-- Sidebar contract doubles; native rendering is covered separately.
local toolkit = ProjectRoot .. "/PZSurvivorToolkit/42/media/lua/client/PZSurvivorToolkit/"
local wishlist = ProjectRoot .. "/PZSurvivorToolkit/42/media/lua/client/PZSurvivorWishlist/"
local count = 0
local function equal(actual, expected, message)
    assert(actual == expected, (message or "values differ") .. ": " .. tostring(actual) .. " ~= " .. tostring(expected))
end
local function test(name, body)
    body(); count = count + 1; print("PASS " .. name)
end
local function setup()
    local w = {height = 720, top = 0, screenWidth = 1280, screenHeight = 1080,
        show = true, enabled = true, context = true, writes = {},
        mods = {PZSurvivorToolkit = true}, ui = {}, added = {}, removed = {}}
    local function event()
        local handlers = {}
        return {Add = function(fn) handlers[#handlers+1] = fn end,
            fire = function(...) for _, fn in ipairs(handlers) do fn(...) end end,
            count = function() return #handlers end}
    end
    Events = {OnTickEvenPaused = event(), OnGameStart = event(), OnKeyPressed = event(), OnMainMenuEnter = event()}
    w.player = {getPlayerNum = function() return 2 end, isDead = function() return w.dead == true end}
    getPlayer = function() return w.player end
    getPlayerData = function() return w.data end
    getPlayerScreenTop = function() return w.top end
    getPlayerScreenHeight = function() return w.height end
    getActivatedMods = function() return {contains = function(_, name) return w.mods[name] == true end} end
    getTexture = function(path) return path end
    getKeyName = function(key) return "KEY_" .. key end
    getText = function(key, arg) return arg and key .. ":" .. arg or key end
    getCore = function() return {isDoingTextEntry = function() return w.typing end,
        getScreenWidth = function() return w.screenWidth end,
        getScreenHeight = function() return w.screenHeight end} end
    w.mainAttached = true
    MainScreen = {instance = {
        setVisible = function(_, value) w.mainVisible = value end,
        addToUIManager = function() w.mainAttached = true end}}
    MainOptions = {instance = {
        isVisible = function() return w.optionsVisible end,
        setVisible = function(_, value) w.optionsVisible = value end,
        toUI = function() w.optionsLoaded = true end,
        tabs = {activateView = function(_, name) w.optionsTab = name end}}}
    w.optionY = 1200
    local control = {
        getHeight = function() return 20 end, getY = function() return w.optionY end,
        parent = {setYScroll = function(_, value) w.optionsScroll = value end}}
    PZAPI = {ModOptions = {Dict = {PZSurvivorToolkit = {getOption = function(_, name)
        equal(name, "Enabled")
        equal(w.optionsTab, "UI_mainscreen_mods", "native Mods view must create controls before lookup")
        return {element = control}
    end}}}}
    local settings = {
        isEnabled = function() return w.enabled end, showHighlightButton = function() return w.show end,
        getToggleKey = function() return 66 end, contextMenus = function() return w.context end,
        getColor = function() return {r = .1, g = .2, b = .3, a = 1} end,
        toggle = function() w.enabled = not w.enabled end}
    PZSurvivorToolkit = {Settings = settings, ContextMenus = {openEditor = function() w.editorOpened = true end}}
    PZSurvivorWishlist = nil
    ISButton = {}
    function ISButton:derive() return setmetatable({}, {__index = self}) end
    function ISButton:new(x, y, width, height, title, target, onclick)
        self.__index = self
        return setmetatable({x=x, y=y, width=width, height=height, title=title,
            target=target, onclick=onclick, Type="ISButton", isButton=true, visible=true,
            backgroundColor={r=0,g=0,b=0,a=1}}, self)
    end
    function ISButton:initialise() self.initialised = true end
    function ISButton:instantiate() self.instantiated = true end
    function ISButton:setEnable(value)
        self.enable = value
        local channel = value and 1 or .3
        self.textureColor = {r=channel,g=channel,b=channel,a=1}
    end
    function ISButton:setTitle(value) self.title = value end
    function ISButton:setTooltip(value) self.tooltip = value end
    function ISButton:setDisplayBackground(value) self.displayBackground = value end
    function ISButton:setImage(value) self.image = value end
    function ISButton:ignoreWidthChange() self.ignoreWidth = true end
    function ISButton:ignoreHeightChange() self.ignoreHeight = true end
    function ISButton:forceImageSize(width, height)
        self.imageWidth, self.imageHeight = width, height
        self.forcedWidthImage, self.forcedHeightImage = width, height
    end
    function ISButton:getX() return self.x end
    function ISButton:getWidth() return self.width end
    function ISButton:getHeight() return self.height end
    function ISButton:getY() return self.y end
    function ISButton:getRight() return self.x+self.width end
    function ISButton:getBottom() return self.y+self.height end
    function ISButton:getIsVisible() return self.visible end
    function ISButton:getAbsoluteX() return (self.parent and self.parent.x or 0)+self.x end
    function ISButton:getAbsoluteY() return (self.parent and self.parent.y or 0)+self.y end
    function ISButton:setVisible(value) self.visible = value end
    function ISButton:addToUIManager()
        if not self.instantiated then self:instantiate() end
        self.id = self.id or #w.added+1
        w.added[#w.added+1] = self.id
        w.ui[self.id] = self
    end
    function ISButton:removeFromUIManager()
        w.removed[#w.removed+1] = self.id
        w.ui[self.id] = nil
    end
    function ISButton:setX(value) self.x = value end
    function ISButton:setY(value) self.y = value end
    function ISButton:setWidth(value) self.width = value end
    function ISButton:setHeight(value) self.height = value end
    function ISButton:getKeepOnScreen() return self.keepOnScreen ~= false and self.parent == nil end
    -- Use actual native setters when available: setWidth/Height also clamp position.
    if NativeActionRoot then
        local file = assert(io.open(NativeActionRoot .. "/client/ISUI/ISUIElement.lua"))
        local source = file:read("*a"):gsub("\r\n", "\n"); file:close()
        for _, name in ipairs({"setX", "setY", "setWidth", "setHeight"}) do
            local body = assert(source:match("function ISUIElement:" .. name .. "%b().-\nend"))
            local loader = assert(loadstring(body))
            setfenv(loader, setmetatable({ISUIElement=ISButton}, {__index=_G})); loader()
        end
    end
    for _, name in ipairs({"setEnable", "setX", "setY", "setWidth", "setHeight", "forceImageSize", "setVisible"}) do
        local original = ISButton[name]
        ISButton[name] = function(self, ...)
            w.writes[name] = (w.writes[name] or 0) + 1
            return original(self, ...)
        end
    end
    function ISButton:render() self.nativeRenders = (self.nativeRenders or 0)+1 end
    function ISButton:drawTextureScaledAspect(texture, x, y, width, height)
        self.tickDraw = {texture=texture, x=x, y=y, width=width, height=height}
    end
    function ISButton:click() self.onclick(self.target, self) end
    ISContextMenu = {get = function(num, x, y)
        w.menu = {num=num, x=x, y=y, options={}}
        function w.menu:addOption(name, target, callback)
            self.options[#self.options+1] = {name=name, target=target, callback=callback}
        end
        return w.menu
    end}
    function w:sidebar(bottom, panelHeight)
        local side = {x=10, y=70, width=48, height=panelHeight or 980, children={}, chr=self.player, visible=true}
        function side:getWidth() return self.width end
        function side:getHeight() return self.height end
        function side:getAbsoluteY() return self.y end
        function side:getAbsoluteX() return self.x end
        function side:getIsVisible() return self.visible end
        function side:setWidth(value) self.width = value end
        function side:setHeight(value) self.height = value end
        function side:getChildren() return self.children end
        function side:addChild(child) self.children[#self.children+1] = child; child.parent = self end
        function side:removeChild(child)
            for i, current in ipairs(self.children) do
                if current == child then table.remove(self.children, i); child.parent=nil; return end
            end
        end
        function side:addMouseOverToolTipItem(child, text) child.nativeTooltip = text end
        function side:shrinkWrap() self.wrapped = true end
        local inv = ISButton:new(0, 12, 48, 24, "Inventory")
        side.invBtn = inv; side:addChild(inv)
        local image = ISButton:new(0, (bottom or 600)-24, 48, 24, "")
        image.Type, image.isButton = "ISImage", nil
        side:addChild(image)
        local admin = ISButton:new(0, 960, 48, 24, "Admin")
        admin.visible=false; side:addChild(admin)
        local decoration = ISButton:new(0, 940, 48, 24, "")
        decoration.Type, decoration.isButton = "ISLabel", nil
        side:addChild(decoration)
        return side
    end
    w.data = {equipped=w:sidebar()}
    require = function(name)
        if name == "PZSurvivorToolkit/UIStyle" then return dofile(toolkit .. "UIStyle.lua") end
    end
    function w:tick(times) for _=1,times or 1 do Events.OnTickEvenPaused.fire() end end
    function w:loadToolkit() dofile(toolkit .. "ToggleButton.lua"); self:tick() end
    function w:loadWishlist()
        PZSurvivorWishlist = {UI = {toggle=function(num) w.wishlistPlayer = num end}, Settings={key=function() return 67 end}}
        ISEquippedItem = {initialise=function(panel) panel.children={panel.invBtn}; return "native" end}
        dofile(wishlist .. "Sidebar.lua")
    end
    return w
end

test("idle sidebar ticks do not repeat writes and live geometry repairs remain immediate", function()
    local w=setup(); w:loadToolkit()
    local side=w.data.equipped
    local light, hub=side.toolkitHighlightButton, side.toolkitToolsButton
    w.writes={}; w:tick(600)
    equal(next(w.writes), nil, "unchanged sidebar must not write UI properties")
    side.x,side.y=40,110; w:tick()
    equal(light.x,94); equal(light.y,122); equal(hub.x,122)
    equal(w.writes.setX,2); equal(w.writes.setY,2)
    equal(w.writes.setWidth,nil); equal(w.writes.setEnable,nil)
    side.invBtn.width=84; w:tick()
    equal(light.width,40); equal(light.height,40); equal(hub.x,138)
    equal(light.forcedWidthImage,36)
    -- A viewport resize can clamp top-level controls without changing the sidebar.
    w.screenWidth,w.screenHeight=120,130; w:tick()
    equal(light.x,80); equal(hub.x,80); equal(light.y,90)
    w.writes={}; w:tick(120)
    equal(next(w.writes),nil,"stable screen-edge clamps must not trigger repeated writes")
    w.screenWidth,w.screenHeight=1280,1080; w:tick()
    equal(light.x,94); equal(hub.x,138); equal(light.y,122)
    light.x,light.width,light.visible=1,7,false
    light.forcedWidthImage=1; w:tick()
    equal(light.x,94); equal(light.width,40); equal(light.visible,true); equal(light.forcedWidthImage,36)
    local tooltipRemovals=0
    hub.tooltipUI={visible=true,setVisible=function(self,value) self.visible=value end,
        getIsVisible=function(self) return self.visible end,
        removeFromUIManager=function() tooltipRemovals=tooltipRemovals+1 end}
    side.visible=false; w:tick(); equal(tooltipRemovals,1)
    w.writes={}; w:tick(120)
    equal(next(w.writes),nil); equal(tooltipRemovals,1,"hidden tooltip cleanup must not repeat")
    hub.tooltipUI.visible=true; w:tick(); equal(tooltipRemovals,2,"newly shown tooltip must still be cleaned")
    w.dead=true; w:tick(); equal(light.enable,false); equal(hub.enable,false)
    w.writes={}; w:tick(120); equal(next(w.writes),nil)
    w.dead=false; side.visible=true; w:tick(); equal(light.enable,true); equal(hub.enable,true)
end)

test("compact icons sit beside inventory and show status, shortcut and tick", function()
    local w=setup(); w:loadToolkit()
    local side=w.data.equipped
    local light, hub=side.toolkitHighlightButton, side.toolkitToolsButton
    equal(light.title, ""); equal(hub.title, "")
    equal(light.y, 82, "inventory row ignores distant native and hidden admin controls")
    equal(light.x, 64); equal(light.width, 24); equal(hub.x, 92)
    equal(light.parent, nil); equal(hub.parent, nil)
    equal(w.ui[light.id], light); equal(w.ui[hub.id], hub)
    equal(light.image, "Item_Flashlight2")
    equal(hub.image, "media/ui/Entity/Icon_Tools_48x48.png")
    equal(light.imageWidth, 20); equal(hub.imageHeight, 20)
    equal(light.backgroundColor.a, 0); equal(light.isBaseBackgroundVisible, false); equal(light.isBorderVisible, false)
    assert(light.ignoreWidth and light.ignoreHeight and hub.ignoreWidth and hub.ignoreHeight)
    w:tick(20)
    equal(#w.added, 2, "ticks must not register duplicate controls")
    equal(light.textureColor.r, 1); equal(light.textureColor.g, .72); equal(light.textureColor.b, .36)
    equal(light.tooltip, "UI_PZSurvivorToolkit_button_on\nUI_PZSurvivorToolkit_button_tooltip:KEY_66")
    equal(hub.tooltip, "UI_PZSurvivorToolkit_tools_tooltip")
    light:render()
    equal(light.nativeRenders, 1); equal(light.tickDraw.texture, "media/ui/inventoryPanes/Tickbox_Tick.png")
    equal(light.tickDraw.width, 9)
    light:click(); equal(w.enabled, false)
    w:tick(20)
    equal(light.textureColor.r, .55); equal(light.textureColor.g, .55); equal(light.textureColor.b, .55)
    equal(light.tooltip, "UI_PZSurvivorToolkit_button_off\nUI_PZSurvivorToolkit_button_tooltip:KEY_66")
    light.tickDraw=nil; light:render(); equal(light.tickDraw, nil)
    light:click(); w.dead=true; w:tick(20)
    equal(light.enable, false); equal(light.textureColor.r, .55)
    light:click(); equal(w.enabled, true, "death must disable toggling")
    w.dead=false; w:tick(20)
    equal(light.enable, true)
    equal(light.textureColor.r, 1); equal(light.textureColor.g, .72); equal(light.textureColor.b, .36)
    light:click(); w.dead=true; w:tick(20); w.dead=false; w:tick(20)
    equal(light.enable, true); equal(light.textureColor.r, .55)
end)

test("720p icons preserve sidebar bounds and leave the Cooking flyout reachable", function()
    local w=setup(); w.data.equipped=w:sidebar(700); w:loadToolkit()
    local side=w.data.equipped
    -- Cooking is the second flyout cell beside the lower Crafting row.
    local cookX, cookY = side.x+72, side.y+200
    local function covers(control)
        return cookX>=control:getAbsoluteX() and cookX<control:getAbsoluteX()+control:getWidth()
            and cookY>=control:getAbsoluteY() and cookY<control:getAbsoluteY()+control:getHeight()
    end
    assert(not covers(side), "native sidebar must not cover Cooking")
    for _, control in pairs(w.ui) do assert(not covers(control), "Toolkit controls must not cover Cooking") end
    equal(side.toolkitHighlightButton.x, 64); equal(side.toolkitHighlightButton.y, 82)
    equal(side.toolkitToolsButton.x, 92); equal(side.width, 48); equal(#side.children, 4)
    assert(side.toolkitToolsButton:getAbsoluteY()+side.toolkitToolsButton:getHeight()<=720)
    w:tick(20); equal(side.width, 48); equal(side.height, 980)
    side.width, side.height=130, 1100
    w.show=false; w:tick(20)
    equal(side.width, 130, "foreign resize must stay foreign across subsequent ticks")
    equal(side.height, 1100); equal(side.toolkitHighlightButton, nil)
    assert(side.toolkitToolsButton)
    w.show=true; w:tick(20); equal(side.width, 130); equal(side.height, 1100)
    w.data.equipped=w:sidebar(580, 620); w:tick()
    assert(w.data.equipped.toolkitToolsButton~=side.toolkitToolsButton)
    equal(w.data.equipped.toolkitHighlightButton.y, 82)
    equal(w.data.equipped.toolkitHighlightButton.x, 64)
    equal(w.data.equipped.width, 48)
    w.data.equipped.y=680; w:tick()
    equal(w.data.equipped.toolkitHighlightButton.y, 690, "icon must fit its player viewport")
    assert(w.data.equipped.toolkitToolsButton:getAbsoluteY()+24<=w.top+w.height)
end)

test("icons follow their owner and release UI controls and tooltips", function()
    local w=setup(); w:loadToolkit()
    local side=w.data.equipped
    local light, hub=side.toolkitHighlightButton, side.toolkitToolsButton
    side.x, side.y=40, 110; w:tick()
    equal(light.x, 94); equal(light.y, 122)
    local removedTooltip=false
    hub.tooltipUI={visible=true, removeFromUIManager=function() removedTooltip=true end,
        setVisible=function(self, value) self.visible=value end, getIsVisible=function(self) return self.visible end}
    side.visible=false; w:tick(); equal(light.visible, false); equal(hub.visible, false)
    assert(removedTooltip); equal(hub.tooltipUI.visible, false, "hidden owner must also hide its tooltip")
    side.visible=true; w:tick(); equal(light.visible, true); equal(hub.visible, true)
    removedTooltip=false
    w.data.equipped=w:sidebar(); w:tick()
    equal(w.ui[light.id], nil); equal(w.ui[hub.id], nil)
    equal(side.toolkitHighlightButton, nil); equal(side.toolkitToolsButton, nil)
    assert(removedTooltip, "owner replacement must release its tooltip")
    local replacement=w.data.equipped.toolkitToolsButton
    w.player=nil; w:tick()
    equal(w.ui[replacement.id], nil); equal(w.data.equipped.toolkitToolsButton, nil)
    w.player=w.data.equipped.chr; w:tick()
    replacement=w.data.equipped.toolkitToolsButton
    Events.OnMainMenuEnter.fire()
    equal(w.ui[replacement.id], nil); equal(w.data.equipped.toolkitToolsButton, nil)
end)

test("tools hub remains with highlight hidden and opens optional tools and settings", function()
    local w=setup(); w.show=false; w:loadToolkit()
    local side=w.data.equipped
    equal(side.toolkitHighlightButton, nil); equal(side.toolkitToolsButton.x, 64)
    side.toolkitToolsButton:click()
    equal(#w.menu.options, 2); equal(w.menu.num, 2)
    equal(w.menu.x, side.x+54+24); equal(w.menu.y, side.y+12)
    equal(w.menu.options[1].name, "UI_PZSurvivorToolkit_context_editor")
    w.menu.options[1].callback(w.menu.options[1].target); equal(w.editorOpened, true)
    w.menu.options[2].callback(w.menu.options[2].target)
    assert(w.mainVisible and w.optionsVisible and w.optionsLoaded)
    equal(w.optionsTab, "UI_mainscreen_mods")
    equal(w.optionsScroll, -1140, "settings must reveal the Toolkit controls")
    -- Closing the in-game Esc menu detaches the root of MainOptions.
    w.mainVisible, w.mainAttached, w.optionsVisible = false, false, false
    w.optionY=30
    side.toolkitToolsButton:click()
    w.menu.options[2].callback(w.menu.options[2].target)
    assert(w.mainAttached and w.mainVisible and w.optionsVisible, "settings must reopen after Esc")
    equal(w.optionsScroll, 0, "settings near the top must not scroll past the start")
    side.toolkitToolsButton:click(); equal(#w.menu.options, 2, "Wishlist UI is unavailable before initialization")
    w:loadWishlist(); side.toolkitToolsButton:click()
    equal(#w.menu.options, 3); equal(w.menu.options[1].name, "UI_PZSW_Open")
    w.menu.options[1].callback(w.menu.options[1].target); equal(w.wishlistPlayer, 2)
    side.toolkitToolsButton:click(); equal(#w.menu.options, 3, "Wishlist availability must not depend on a separate mod ID")
    PZSurvivorWishlist=nil; side.toolkitToolsButton:click(); equal(#w.menu.options, 2)
    w.context=false; side.toolkitToolsButton:click(); equal(#w.menu.options, 1)
    w.context=true; PZSurvivorToolkit.ContextMenus=nil; side.toolkitToolsButton:click(); equal(#w.menu.options, 1)
    local last=w.menu; w.dead=true; w:tick(); equal(side.toolkitToolsButton.enable, false)
    side.toolkitToolsButton:click(); equal(w.menu, last)
    w.player=nil; side.toolkitToolsButton:click(); equal(w.menu, last)
end)

test("warehouse entry passes the owning player to the shared window", function()
    local w = setup()
    local previous = LootSorter
    LootSorter = {toggleManifest = function(num) w.warehousePlayer = num end}
    w:loadToolkit()
    w.data.equipped.toolkitToolsButton:click()
    equal(w.menu.options[1].name, "UI_PZST_Manifest_Open")
    w.menu.options[1].callback(w.menu.options[1].target)
    equal(w.warehousePlayer, 2)
    LootSorter = previous
end)

test("Wishlist hotkey works without registering a separate sidebar callback", function()
    local w=setup(); w:loadWishlist()
    local side=w.data.equipped
    equal(side.pzswButton, nil)
    equal(Events.OnTickEvenPaused:count(), 0)
    equal(Events.OnGameStart:count(), 0)
    equal(Events.OnMainMenuEnter:count(), 0)
    equal(Events.OnKeyPressed:count(), 1)
    w.wishlistPlayer=nil; Events.OnKeyPressed.fire(67); equal(w.wishlistPlayer, 0)
    w.wishlistPlayer=nil; w.typing=true; Events.OnKeyPressed.fire(67); equal(w.wishlistPlayer, nil)
    w.typing=false; w.optionsVisible=true; Events.OnKeyPressed.fire(67); equal(w.wishlistPlayer, nil)
    w.optionsVisible=false; w.dead=true; Events.OnKeyPressed.fire(67); equal(w.wishlistPlayer, nil)
    w.dead=false; Events.OnKeyPressed.fire(0); equal(w.wishlistPlayer, nil)
    Events.OnKeyPressed.fire(66); equal(w.wishlistPlayer, nil)
end)
print("Sidebar checks passed: " .. count)
