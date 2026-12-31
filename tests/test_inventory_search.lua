local Search = dofile(ProjectRoot .. '/PZSurvivorToolkit/42/media/lua/client/PZSurvivorToolkit/InventorySearch.lua')
local player = {}
getSpecificPlayer = function(index) assert(index == 0);return player end
local labels = {Food = 'Fresh food', Tool = 'Tools'}
getText = function(key) return labels[key:gsub('^IGUI_ItemCat_', '')] or key end
local item = {
    getName = function(_, owner) assert(owner == player);return 'My [special] hammer' end,
    getDisplayName = function() return 'Display hammer' end,
    getType = function() return 'HammerType' end,
    getDisplayCategory = function() return 'Tool' end,
    getCategory = function() return 'Weapon' end,
}
local function matches(mode, name, category)
    return Search.matches(Search.forPane({player=0, searchMode=mode, searchText=name, searchCategoryText=category}), item)
end
assert(matches('name', '[SPECIAL]') and not matches('name', '.*'), 'Search must remain literal and case insensitive')
assert(matches('name', 'display') and matches('name', 'hammertype'), 'Display name and script type fallbacks lost')
assert(matches('category', 'ignored', 'TOOLS') and matches('category', nil, 'Weapon'), 'Localized or base category lost')
assert(matches('both', 'hammer', 'tool') and not matches('both', 'hammer', 'food'), 'Combined search must match both fields')
assert(matches('name', '', 'ignored') and matches('category', 'ignored', ''), 'Inactive search field must be ignored')
assert(not Search.forPane({player=0}), 'Empty query should not activate the filter')

do
    local originalGetText, reads = getText, {}
    getText = function(key)
        reads[key] = (reads[key] or 0) + 1
        return originalGetText(key)
    end
    local category = 'Tool'
    local sample = {getDisplayCategory=function() return category end, getCategory=function() return category end}
    local pane = {player=0, searchMode='category', searchCategoryText='fresh'}
    local query = Search.forPane(pane)
    assert(not Search.matches(query, sample) and not Search.matches(query, sample))
    assert(reads.IGUI_ItemCat_Tool == 1, 'one filter pass must reuse a category translation miss')
    category = 'Food'
    assert(Search.matches(query, sample) and Search.matches(query, sample), 'item category must remain live')
    assert(reads.IGUI_ItemCat_Food == 1, 'one filter pass must reuse a category translation match')
    category, labels.Tool = 'Tool', 'Fresh tools'
    assert(Search.matches(Search.forPane(pane), sample), 'a new pass must read the current translation')
    labels.Tool, getText = 'Tools', originalGetText
end

local bc = dofile(ProjectRoot .. '/tests/support/bc_category.lua')
local inventoryCategory, categoryStore = bc.category, bc.store
local activeMods = bc.activatedMods(inventoryCategory and {'EURY_CONTAINERS'} or {})
if inventoryCategory then
    local originalRequire=require
    require=function(name)
        if name=='BetterContainers/Categorize/InventoryCategory'then return inventoryCategory end
        return originalRequire(name)
    end
    getActivatedMods=function() return activeMods end
end
if CleanUIInventoryPaneSource then
    -- Compare the selected provider's actual search helpers, without loading its
    -- entire UI. Singleton groups must retain its public search behavior.
    local first = assert(CleanUIInventoryPaneSource:find('local function CleanUI_normalizeSearchText', 1, true))
    local last = assert(CleanUIInventoryPaneSource:find('function ISInventoryPane:searchContainer', first, true))
    local helpers = ''
    local categoryStart = CleanUIInventoryPaneSource:find('local function CleanUI_getCachedCategoryText',1,true)
    if CleanUIInventoryPaneSource:find('local function CleanUI_getRowPresentationCategory',1,true) then
        local categoryEnd = assert(CleanUIInventoryPaneSource:find('local function CleanUI_getCachedTruncatedText',categoryStart,true))
        helpers = 'local CLEANUI_CATEGORY_TEXT_CACHE = {}\n' .. CleanUIInventoryPaneSource:sub(categoryStart,categoryEnd-1)
    end
    local source = helpers .. CleanUIInventoryPaneSource:sub(first, last-1) ..
        '\nreturn CleanUI_normalizeSearchText, CleanUI_itemMatchesNameSearch, CleanUI_itemMatchesCategorySearch'
    local function loadSearch(mods, activeID)
        local chunk = assert(loadstring(source))
        setfenv(chunk, setmetatable({
            getActivatedMods=function() return mods end,
            CleanUI_isActiveID=activeID,
            CleanUI_getCachedCategoryText=function(key) return getText('IGUI_ItemCat_'..key) end,
        }, {__index=_G}))
        return chunk()
    end
    local activeID = bc.loadCleanUIActiveIDs(CleanUIInventoryPaneSource, activeMods)
    local normalize, nameMatches, categoryMatches = loadSearch(activeMods, activeID)
    local group = {name=item:getName(player), cat=item:getDisplayCategory(), items={item,item}}
    for _, query in ipairs({'', 'HAMMER', '[special]', '.*', 'display', 'HammerType', 'missing'}) do
        assert(matches('name',query) == nameMatches(group,normalize(query)), 'Name search differs from CleanUI: '..query)
    end
    for _, query in ipairs({'', 'tool', 'TOOLS', 'food', '.*'}) do
        assert(matches('category',nil,query) == categoryMatches(group,normalize(query)), 'Category search differs from CleanUI: '..query)
    end
    -- Toolkit also retains base-category searches for physical items; the new
    -- upstream presentation resolver deliberately selects only one fallback category.
    if helpers ~= '' then
        assert(matches('category',nil,'Weapon') and not categoryMatches(group,'weapon'),
            'base-category search compatibility or actual new fallback contract changed')
    end
    if inventoryCategory then
        categoryStore.setDefaults({['Base.Hammer']='CustomTools'})
        categoryStore.definitions.CustomTools={displayName='Workshop implements'}
        local custom={};for key,value in pairs(item)do custom[key]=value end
        custom.getFullType=function()return 'Base.Hammer'end
        local row={cat='Tool',items={custom,custom}}
        assert(categoryMatches(row,'workshop implements'),'native BC presentation search control failed')
        if activeID then
            local inactiveMods = bc.activatedMods({'OtherMod'})
            -- Simulate alias resolution finding an installed mod outside the active list.
            inactiveMods.contains=function(_, id) return id=='EURY_CONTAINERS' end
            local _, _, inactiveCategoryMatches = loadSearch(inactiveMods,
                bc.loadCleanUIActiveIDs(CleanUIInventoryPaneSource, inactiveMods))
            local inactiveRow={cat='Tool',items={custom,custom}}
            assert(not inactiveCategoryMatches(inactiveRow,'workshop implements') and inactiveCategoryMatches(inactiveRow,'tools'),
                'CleanUI search used an installed BC alias absent from the active mod IDs')
        end
        local query=Search.forPane({player=0,searchMode='category',searchCategoryText='Workshop implements'})
        assert(Search.matches(query,custom),'physical search lost the displayed BC category label')
        categoryStore.definitions.CustomTools.displayName='Changed label'
        assert(not Search.matches(query,custom),'BC label changes must take effect on the next match')
        categoryStore.definitions.CustomTools.displayName='Workshop implements'
        assert(Search.matches(query,custom),'a cached native miss must not hide a matching BC label')
        assert(Search.matches(Search.forPane({player=0,searchMode='both',searchText='hammer',
            searchCategoryText='customtools'}),custom),'combined physical search lost canonical BC category')
        local realGet=inventoryCategory.get
        inventoryCategory.get=function()error('resolver failure')end
        assert(not Search.matches(query,custom) and matches('category',nil,'Tool'),
            'failed optional resolver blocked physical fallback or fabricated a custom match')
        inventoryCategory.get=realGet
        inventoryCategory.setEnabled(false)
        assert(not Search.matches(query,custom),'physical search retained a disabled BC assignment')
        inventoryCategory.setEnabled(true)
        assert(Search.matches(query,custom) and custom:getDisplayCategory()=='Tool',
            'BC presentation search mutated physical category or cached disabled state')
        local fluidType = 'Water'
        local fluid = {getFluidTypeString=function() return fluidType end}
        local vessel = {getFullType=function() return 'Base.WaterBottle' end,
            getDisplayCategory=function() return 'Container' end,
            getCategory=function() return 'Item' end,
            getFluidContainer=function() return {isEmpty=function() return false end,
                isMixture=function() return false end, getPrimaryFluid=function() return fluid end} end}
        local fluidQuery = Search.forPane({player=0,searchMode='category',searchCategoryText='BeverageWater'})
        assert(inventoryCategory.get(vessel)=='BeverageWater' and Search.matches(fluidQuery,vessel),
            'physical search lost the category from the actual BC fluid resolver')
        fluidType = 'Bleach'
        assert(inventoryCategory.get(vessel)=='Clean' and not Search.matches(fluidQuery,vessel),
            'physical search retained a category for replaced fluid contents')
        if TestCoverage then TestCoverage('bc-presentation-category','passed')end
    end
    local food = {
        getName=function() return 'Food parcel' end, getDisplayName=function() return 'Food parcel' end,
        getType=function() return 'FoodParcel' end, getDisplayCategory=function() return 'Food' end,
        getCategory=function() return 'Food' end,
    }
    local mixed = {name=group.name,cat=group.cat,items={item,item,food}}
    assert(nameMatches(mixed,'hammer') and categoryMatches(mixed,'food'),
        'Actual upstream mixed-group search no longer reproduces the cross-item AND')
    local query = Search.forPane({player=0, searchMode='both',searchText='hammer',searchCategoryText='food'})
    assert(not Search.matches(query,item) and not Search.matches(query,food),
        'Different children must not satisfy the two halves of one query')
    print('Actual CleanUI search contract and mixed-group false-positive reproduction passed.')
end
print('Physical-item inventory search checks passed.')
