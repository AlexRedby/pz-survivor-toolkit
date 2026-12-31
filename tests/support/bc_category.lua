local Fixture = {}

function Fixture.activatedMods(ids)
    return {
        size = function() return #ids end,
        get = function(_, index) return ids[index + 1] end,
        contains = function(_, id)
            for _, activeID in ipairs(ids) do
                if activeID == id then return true end
            end
            return false
        end,
    }
end

function Fixture.loadCleanUIActiveIDs(paneSource, mods)
    if not paneSource:find('CleanUI/CleanUI_ActiveIDs', 1, true) then return end
    local event = {Add = function(callback) assert(type(callback) == 'function') end}
    local env = {
        getActivatedMods = function() return mods end,
        Events = {OnGameBoot = event, OnGameStart = event, OnMainMenuEnter = event, OnModsModified = event},
    }
    local source = assert(CleanUIActiveIDsSource, 'CleanUI pane requires the actual CleanUI_ActiveIDs source')
    local chunk = assert(loadstring(source, '@CleanUI/CleanUI_ActiveIDs.lua'))
    setfenv(chunk, setmetatable(env, {__index = _G}))
    return chunk()
end

if not (NativeBCInventoryCategorySource or NativeBCCategoryStoreSource or NativeBCFluidCategoriesSource) then
    return Fixture
end

local modules = {}
local env = setmetatable({
    require = function(name)
        assert(modules[name], 'unexpected BC category fixture require: ' .. name)
        return modules[name]
    end,
    getTextOrNull = function(key) return getText and getText(key) end,
}, {__index = _G})

local function loadModule(name, source)
    local chunk = assert(loadstring(assert(source, 'missing BC source: ' .. name), '@' .. name .. '.lua'))
    setfenv(chunk, env)
    local module = chunk()
    modules[name] = module
    return module
end

-- Empty in-memory persistence for the actual category store.
modules['BetterContainers/_IO/IniWriter'] = {makeFeature = function()
    return {loadAll = function() return {} end}
end}
Fixture.store = loadModule('BetterContainers/Categorize/CategoryStore', NativeBCCategoryStoreSource)
loadModule('BetterContainers/Categorize/FluidCategories', NativeBCFluidCategoriesSource)
Fixture.category = loadModule('BetterContainers/Categorize/InventoryCategory', NativeBCInventoryCategorySource)
Fixture.category.setEnabled(true)
return Fixture
