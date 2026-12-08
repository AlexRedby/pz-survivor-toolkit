require "ISUI/ISContextMenu"
require "PZSurvivorToolkit/Settings"
local Rules = require "PZSurvivorToolkit/ContextMenuRules"
local Layout = require "PZSurvivorToolkit/ContextMenuLayout"
local Native = require "PZSurvivorToolkit/ContextMenuNative"

if PZSurvivorToolkit.ContextMenus then return PZSurvivorToolkit.ContextMenus end
local Profile = require "PZSurvivorToolkit/ContextMenuProfile"
local Tags = require "PZSurvivorToolkit/ItemTags"
local Organizer = Profile.new(Rules, Tags)
PZSurvivorToolkit.ContextMenus = Organizer
local busy = false
local examples, previews = {}, {}
local capturing = false
local tagRevision
Organizer.captureRevision = 0

local function currentTagRevision() return Tags.revision and Tags.revision() or 0 end
local function refreshMenuTags(menu, context)
    if menu.toolkitContextTagItems then
        local sets = {}
        context = context or Tags.newProjectionContext()
        for _,item in ipairs(menu.toolkitContextTagItems) do sets[#sets+1]=Tags.forItem(item, context) end
        menu.toolkitContextTagSets=sets
    end
    menu.toolkitContextTagScopes=Tags.enabled() and Organizer.matchingTagProfiles(menu.toolkitContextTagSets or {}) or {}
    menu.toolkitContextTagRevision=currentTagRevision()
    return menu.toolkitContextTagSets
end

function Organizer.refreshTagSamples()
    local revision=currentTagRevision()
    if revision == tagRevision then return false end
    tagRevision,previews=revision,{}
    local context = Tags.newProjectionContext()
    for itemType,source in pairs(examples) do
        local sets=refreshMenuTags(source, context)
        local first=source.toolkitContextTagItems and source.toolkitContextTagItems[1]
        if first and sets and sets[1] then Organizer.rememberItem(itemType,Organizer.items[itemType] or itemType,sets[1]) end
    end
    -- Actual layouts and copied previews were evaluated against the previous world tags.
    Organizer.clearLayouts()
    return true
end

function Organizer.previewTagScopes(itemType)
    Organizer.refreshTagSamples()
    if not Tags.enabled() then return {} end
    local source=examples[itemType]
    local sets=source and source.toolkitContextTagSets or {Organizer.typeTags[itemType] or {}}
    return Organizer.matchingTagProfiles(sets)
end

function Organizer.previewMatches(profileId,itemType)
    for _,id in ipairs(Organizer.previewTagScopes(itemType)) do if id == profileId then return true end end
    return false
end

function Organizer.isCapturing() return capturing end
function Organizer.beginCapture()
    if capturing then return end
    capturing = true
end
function Organizer.endCapture()
    if not capturing then return end
    capturing = false
    examples, previews = {}, {}
    Organizer.lastItemType = nil
    Organizer.clearLayouts()
end

-- Keep a read-only menu snapshot for previews after the original options return to native pools.
local function captureMenu(source)
    local nodes, menus = {}, {}
    local function getSubMenu(_, index) return nodes[index] end
    local function clone(menu, parent)
        if menus[menu] then return menus[menu] end
        local node = {options = {}, parent = parent, player = source.player,
            getSubMenu = getSubMenu, subOptionNums = #nodes + 1}
        nodes[#nodes + 1], menus[menu] = node, node
        node.toolkitContextKind = menu.toolkitContextKind
        node.toolkitContextTagSets = menu.toolkitContextTagSets
        node.toolkitContextTagItems = menu.toolkitContextTagItems
        node.toolkitContextTagScopes = menu.toolkitContextTagScopes
        node.toolkitContextTagRevision = menu.toolkitContextTagRevision
        for _, option in ipairs(menu.options) do
            if not option.isDefaultOption then
                local copied = {}; for key, value in pairs(option) do copied[key] = value end
                if getmetatable(option) ~= nil then
                    -- Snapshot inherited fields without running a foreign __newindex on preview writes.
                    for key in ([[isDefaultOption isTitle name text notAvailable onSelect target subOption
                        pzstCategory pzstKey toolkitBulkAttachments toolkitBulkRecipe toolkitBulkUnload
                        toolkitContextGroup toolkitContextGroupId toolkitOriginalOnSelect]]):gmatch("%S+") do copied[key] = option[key] end
                    for index = 1, 10 do local key = "param" .. index; copied[key] = option[key] end
                    setmetatable(copied, {})
                end
                node.options[#node.options + 1] = copied
                if option.subOption then
                    local child = menu:getSubMenu(option.subOption)
                    copied.subOption = child and clone(child, node).subOptionNums or nil
                end
            end
        end
        return node
    end
    return clone(source)
end

local restore = Native.restore
Organizer.restore = restore

function Organizer.organize(root)
    if busy or not root or (root.parent and root.parent.options) or root.toolkitContextSkip then return end
    if not PZSurvivorToolkit.Settings.contextMenus() then
        restore(root)
        Native.removeEmptyRepairs(root, getText("ContextMenu_Repair"), {})
        return
    end
    if root.toolkitContextState then
        if root.toolkitContextTagRevision == currentTagRevision() then return end
        restore(root)
    end
    Native.removeEmptyRepairs(root, getText("ContextMenu_Repair"), {})
    Organizer.ensureLoaded()
    Organizer.refreshTagSamples()
    refreshMenuTags(root)
    local scope = root.toolkitContextItemType or "*"
    busy = true
    local tagScopes = Tags.enabled() and Organizer.matchingTagProfiles(root.toolkitContextTagSets or {}) or {}
    root.toolkitContextTagScopes = tagScopes
    local ok, error = pcall(function()
        local customized = Organizer.hasChanges(scope, tagScopes)
        if capturing then
            if scope ~= "*" then examples[scope] = captureMenu(root); previews[scope] = nil end
            local automatic = Layout.plan(root, Organizer, true, scope, tagScopes, true)
            local layout = Layout.snapshot(root, automatic)
            Organizer.captureLayout(scope, layout)
            if scope ~= "*" then Organizer.captureLayout("*", layout) end
            local pass = customized and Layout.plan(root, Organizer, false, scope, tagScopes) or automatic
            Native.apply(root, pass.plan)
            Organizer.captureActualLayout(scope, customized and Layout.snapshot(root, pass) or layout)
            if scope ~= "*" then
                Organizer.lastItemType = scope
                Organizer.captureRevision = Organizer.captureRevision + 1
            end
        else
            local pass = Layout.plan(root, Organizer, not customized, scope, tagScopes)
            Native.apply(root, pass.plan)
        end
    end)
    busy = false
    if not ok then
        restore(root)
        print("[PZSurvivorToolkit] Context menu organization failed: " .. tostring(error))
    end
end

function Organizer.renderPreview(editScope, itemType)
    if not capturing then return nil end
    Organizer.refreshTagSamples()
    local source = examples[itemType]
    if not source then return nil end
    local cached = previews[itemType]
    local tagsEnabled = Tags.enabled()
    if cached and cached.scope == editScope and cached.revision == Organizer.revision and cached.tagsEnabled == tagsEnabled
        and cached.tagRevision == currentTagRevision() then return cached.layout end
    local matches = tagsEnabled and Organizer.matchingTagProfiles(source.toolkitContextTagSets or {Organizer.typeTags[itemType] or {}}) or {}
    if Organizer.getTagProfile(editScope) then
        local found = false; for _, id in ipairs(matches) do if id == editScope then found = true; break end end
        if not found then return {} end
    end
    local pass = Layout.plan(source, Organizer, false, editScope, editScope ~= "*" and matches or {})
    local layout = Layout.snapshot(source, pass)
    previews[itemType] = {scope = editScope, revision = Organizer.revision, tagsEnabled = tagsEnabled,
        tagRevision = currentTagRevision(), layout = layout}
    return layout
end

-- Profile's persisted type samples cannot describe differently customized copies
-- of one item type. Captured examples retain the actual physical selection.
local getLayout,getEntries=Organizer.getLayout,Organizer.getEntries
function Organizer.getLayout(scope,parent,itemType)
    Organizer.refreshTagSamples()
    if itemType and examples[itemType] then
        if scope and scope ~= "*" and not Organizer.getTagProfile(scope) and scope ~= itemType then return {} end
        local layout=Organizer.renderPreview(scope or "*",itemType)
        if layout then
            local rows={}
            for _,row in ipairs(layout[parent or "root"] or {}) do
                rows[#rows+1]={key=row.key,label=row.label,kind=row.kind,category=row.category}
            end
            return rows
        end
    end
    return getLayout(scope,parent,itemType)
end

function Organizer.getEntries(scope)
    Organizer.refreshTagSamples()
    local profile=Organizer.getTagProfile(scope)
    if not profile then return getEntries(scope) end
    local entries={}
    for itemType in pairs(Organizer.typeTags) do
        if Organizer.previewMatches(scope,itemType) then
            for key,entry in pairs(Organizer.discovered[itemType] or {}) do entries[key]=entry end
        end
    end
    local rows={}
    for key,entry in pairs(entries) do
        rows[#rows+1]={key=key,label=entry.label,category=Organizer.getOverride(key,scope) or entry.category or "root"}
    end
    table.sort(rows,function(a,b) return a.label < b.label or a.label == b.label and a.key < b.key end)
    return rows
end

function Organizer.settingsChanged()
    if not PZSurvivorToolkit.Settings.contextMenus() then Organizer.endCapture() end
    for player = 0, getNumActivePlayers() - 1 do
        local menu = getPlayerContextMenu(player)
        if menu then
            local organized = menu.toolkitContextState ~= nil
            restore(menu); menu:hideAndChildren()
            if organized then Organizer.organize(menu) end
        end
    end
end

function Organizer.openEditor()
    local Editor = require "PZSurvivorToolkit/ContextMenuEditor"
    return Editor.show()
end

local prerender, clear = ISContextMenu.prerender, ISContextMenu.clear
ISContextMenu.prerender = function(self, ...)
    Organizer.organize(self)
    return prerender(self, ...)
end
ISContextMenu.clear = function(self, ...)
    if not busy then
        local root = self
        while root.parent and root.parent.options do root = root.parent end
        restore(root)
    end
    self.toolkitContextState, self.toolkitContextGroupMenu, self.toolkitContextSkip, self.toolkitContextKind,
        self.toolkitContextItemType, self.toolkitContextTagScopes, self.toolkitContextTagSets,
        self.toolkitContextTagItems, self.toolkitContextTagRevision = nil, nil, nil, nil, nil, nil, nil, nil, nil
    return clear(self, ...)
end
local function beforeMutation(menu)
    if busy then return end
    local root = menu
    while root.parent and root.parent.options do root = root.parent end
    restore(root)
end
for _, name in ipairs({"addOption", "addOptionOnTop", "insertOptionBefore", "insertOptionAfter", "removeLastOption", "removeOptionByName"}) do
    local native = ISContextMenu[name]
    if native then
        ISContextMenu[name] = function(self, ...)
            local ancestor = name == "addOptionOnTop" and ISContextMenu.displayAncestor
                and select(3, ...) == ISContextMenu.displayAncestor
            if not ancestor then beforeMutation(self) end
            return native(self, ...)
        end
    end
end

local function markContext(menu, kind, items)
    if type(menu) == "table" and menu.options then
        restore(menu)
        menu.toolkitContextKind, menu.toolkitContextItemType, menu.toolkitContextTagScopes,
            menu.toolkitContextTagSets, menu.toolkitContextTagItems = kind, nil, {}, {}, {}
        local itemType, mixed, tagSets,seen = nil, false, {},{}
        local tagContext = Tags.newProjectionContext()
        for _, selection in ipairs(items or {}) do
            local selected = type(selection) == "table" and selection.type == "separator" and {}
                or type(selection) == "table" and selection.items or {selection}
            local first = type(selection) == "table" and selection.items and
                (selection.cleanUILargeStackOptimized and 1 or selection.cleanUIFirstActualIndex or 2) or 1
            for index=first,#selected do
                local item=selected[index]
                if item and item.getFullType and not seen[item] then
                    seen[item]=true
                    menu.toolkitContextTagItems[#menu.toolkitContextTagItems+1]=item
                    local fullType = item:getFullType()
                    if itemType and itemType ~= fullType then mixed = true end
                    itemType = fullType
                    local tags = Tags.forItem(item, tagContext)
                    if capturing then
                        local script = item.getScriptItem and item:getScriptItem()
                        Organizer.rememberItem(fullType, script and script:getDisplayName() or fullType, tags)
                    end
                    tagSets[#tagSets + 1] = tags
                end
            end
        end
        menu.toolkitContextTagSets = tagSets
        menu.toolkitContextTagRevision = currentTagRevision()
        if Tags.enabled() then menu.toolkitContextTagScopes = Organizer.matchingTagProfiles(tagSets) end
        if itemType and not mixed then
            menu.toolkitContextItemType = itemType
        end
    end
    return menu
end

Events.OnGameStart.Add(function()
    if ISInventoryPaneContextMenu.toolkitContextOrder then return end
    ISInventoryPaneContextMenu.toolkitContextOrder = true
    local createMenu, noItems = ISInventoryPaneContextMenu.createMenu, ISInventoryPaneContextMenu.createMenuNoItems
    ISInventoryPaneContextMenu.createMenu = function(player, inInventory, items, ...)
        return markContext(createMenu(player, inInventory, items, ...), inInventory and "inventory" or "loot", items)
    end
    -- B42 triggers the no-items event without registering an Events object for subscribers.
    ISInventoryPaneContextMenu.createMenuNoItems = function(player, isLoot, ...)
        return markContext(noItems(player, isLoot, ...), isLoot and "loot" or "inventory")
    end
end)
Events.OnPreFillWorldObjectContextMenu.Add(function(_, menu)
    menu.toolkitContextKind, menu.toolkitContextItemType, menu.toolkitContextTagScopes,
        menu.toolkitContextTagSets, menu.toolkitContextTagItems, menu.toolkitContextTagRevision = "world", nil, {}, {}, {}, currentTagRevision()
end)

return Organizer
