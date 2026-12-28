package.path = ProjectRoot .. '/PZSurvivorToolkit/42/media/lua/shared/?.lua;'
    .. ProjectRoot .. '/PZSurvivorToolkit/42/media/lua/client/?.lua;' .. package.path
local function list(values)
    return {size=function() return #values end, get=function(_,i) return values[i+1] end}
end
string.contains = function(text, part) return text:find(part, 1, true) ~= nil end
ItemType = {FOOD='Food', CLOTHING='Clothing', LITERATURE='Literature', WEAPON='Weapon', NORMAL='Normal'}
ComponentType = {FluidContainer='FluidContainer'}
FluidCategory = {Medical='Medical', Alcoholic='Alcoholic', Beverage='Beverage', Fuel='Fuel', HairDyes='HairDyes',
    Dyes='Dyes', Paint='Paint', Water='Water', Hazardous='Hazardous'}
WeaponCategory = {FIREARM='Firearm', SMALL_BLADE='SmallBlade', LONG_BLADE='LongBlade',
    SMALL_BLUNT='SmallBlunt', BLUNT='Blunt', AXE='Axe', SPEAR='Spear'}
ItemBodyLocation = {}
SkillBook = {Carpentry={}}
ItemTag = {IS_SEED='IsSeed'}
OrganizedCategories = setmetatable({}, {__index=function() error('removed runtime provider accessed') end})
local Categories = require 'PZSurvivorToolkit/ItemCategories'
local function script(name, category, kind)
    return {name=name, category=category, kind=kind or ItemType.NORMAL,
        getFullName=function(self) return self.name end,
        getDisplayCategory=function(self) return self.category end,
        getItemType=function(self) return self.kind end,
        containsComponent=function(self) return self.fluidScript~=nil end,
        getComponentScriptFor=function(self) return self.fluidScript end,
        getBodyLocation=function(self) return self.body end,
        getDaysTotallyRotten=function(self) return self.rotten or 100000000 end,
        hasTag=function(self) return self.seed==true end,
        isRanged=function(self) return self.ranged==true end,
        getAmmoType=function(self) return self.ammo end,
        containsWeaponCategory=function(self, value) return self.weapon==value end,
        getSkillTrained=function(self) return self.skill end,
        getLearnedRecipes=function(self) return list(self.recipes or {}) end,
        getStressChange=function(self) return self.stress or 0 end,
        getBoredomChange=function() return 0 end, getUnhappyChange=function() return 0 end,
        DoParam=function() error('classification modified a ScriptItem loot category') end}
end
local function item(source)
    return {source=source, category=source.category, md={},
        getScriptItem=function(self) return self.source end,
        getDisplayCategory=function(self) return self.category end,
        setDisplayCategory=function(self,value) self.category=value end,
        getModData=function(self) return self.md end, hasModData=function() return true end,
        isFluidContainer=function(self) return self.fluid~=nil end,
        getFluidContainer=function(self) return self.fluid end,
        getItemType=function(self) return self.source.kind end,
        getDaysTotallyRotten=function(self) return self.source:getDaysTotallyRotten() end,
        getMediaData=function(self) return self.media end}
end
for _, vector in ipairs({{'Base.Thread','Material','craftingTailoring_material'},
    {'base.Primitive_Bow','Weapon','weaponRanged'}, {'Base.VHS_Retail','Entertainment','entertainmentVideo'},
    {'Base.Axe','Weapon','weaponAxe'}, {'Base.CarrotBagSeed2_Empty','RecipeResource','farmingSeed'},
    {'Base.Book','Literature','literatureReadable'}, {'Base.Bullets9mm','Ammo','ammunitionFirearm'},
    {'Base.Revolver_Long','Weapon','weaponFirearm_P357'}, {'Base.Mov_BrownDishwasher','Furniture','furniturePlumbing'},
    {'Mod.Unknown','NewModCategory','NewModCategory'}, {'Mod.Tool','Tool','toolSurvival'},
    {'Mod.Preserved','customOpaque_category','customOpaque_category'}}) do
    local source=script(vector[1],vector[2])
    assert(Categories.forScript(source)==vector[3], vector[1] .. ' classification changed')
    local live=item(source)
    Categories.prepareContainer({getItems=function() return list({live}) end})
    assert(live.category==vector[3] and source.category==vector[2], 'instance/script boundary broken')
end
local food=script('Example.NewFood','Food',ItemType.FOOD);food.rotten=10
assert(Categories.forScript(food)=='foodPerishable')
food.rotten=100000000;assert(Categories.forScript(food)=='foodNonPerishable')
food.seed=true;assert(Categories.forScript(food)=='farmingSeed','plantable food lost seed classification')
food.seed=false;food.body='Jacket';assert(Categories.forScript(food)=='clothingOuterwear','malformed clothing fell into food')
local firearm=script('Example.Gun','Weapon',ItemType.WEAPON);firearm.ammo='Base.308Bullets';firearm.weapon=WeaponCategory.BLUNT
assert(Categories.forScript(firearm)=='weaponFirearm','gun bashing displaced firearm classification')
local literature=script('Example.Recipe','Literature',ItemType.LITERATURE);literature.recipes={'MakeSomething'}
assert(Categories.forScript(literature)=='literatureRecipe')
literature.skill='Carpentry';assert(Categories.forScript(literature)=='literatureExperience')

local Rules=require 'PZSurvivorToolkit/ItemCategoryRules'
local lateBook=script('WPANC.BookArchery1','SkillBook',ItemType.LITERATURE);lateBook.skill='WPANCArchery'
getAllItems=function()return list({lateBook})end
Rules.snapshotScripts()
SkillBook.WPANCArchery={}
assert(Categories.forScript(lateBook)=='literatureWriteable','late SkillBook registration reclassified a boot-time claim')
getAllItems=nil

local furniture=script('Base.FridgeOpen2','Furniture')
local closed=Categories.forScript(script('Base.Fridge','Furniture'))
assert(Categories.forScript(furniture)==closed,'open furniture lost precise closed category')
local override=item(script('Base.Thread','Material'));override.md.OC_DisplayCategory='My.ExactSavedCategory'
assert(Categories.prepareItem(override)=='My.ExactSavedCategory','saved per-instance category lost')

local function fluid(name, category)
    return {getFluidTypeString=function() return name end,isCategory=function(_,value) return value==category end}
end
local fuel, water, medical = fluid('Petrol','Fuel'), fluid('Water','Water'), fluid('RubbingAlcohol','Medical')
-- Preview fixed/ranged defaults without sampling a starting amount. Missing
-- native metadata retains the script category rather than assuming it is empty.
local previousAmounts = toolkitScriptFluidInitialAmounts
toolkitScriptFluidInitialAmounts = function(component) return component.amounts end
local preview = script('Example.FluidPreview', 'Junk')
preview.fluidScript = {
    amounts={min=1,max=1}, name='Bottle',
    choices=list({{getFluid=function() return fuel end}}),
    getInitialFluids=function(self) return self.choices end,
    getContainerName=function(self) return self.name end,
    getInitialAmount=function() error('category preview consumed game RNG') end,
}
for _, vector in ipairs({
    {{min=1,max=1}, 'mechanicsFuel'}, -- Default-full or fixed positive amount.
    {{min=0.2,max=0.2}, 'mechanicsFuel'},
    {{min=0.1,max=0.9}, 'mechanicsFuel'},
    {{min=0,max=1}, 'mechanicsFuel'},
    {{min=0,max=0}, 'containerLiquid'},
}) do
    preview.fluidScript.amounts=vector[1]
    for _=1,20 do
        assert(Categories.forScript(preview)==vector[2], 'fluid default category changed')
    end
end
preview.fluidScript.name='CookingPot'
assert(Categories.forScript(preview)=='containerCooking', 'explicitly empty cooking container changed')
preview.fluidScript.amounts=nil
assert(Categories.forScript(preview)=='Junk', 'unknown amount was treated as empty or full')
toolkitScriptFluidInitialAmounts=nil
assert(Categories.forScript(preview)=='Junk', 'missing bridge did not retain native category')
preview.fluidScript.choices=list({})
assert(Categories.forScript(preview)=='containerCooking', 'empty fluid list required amount metadata')
preview.fluidScript.choices=nil
assert(Categories.forScript(preview)=='containerCooking', 'absent fluid list required amount metadata')
preview.category='Water'
assert(Categories.forScript(preview)=='foodBeverage', 'native Water-category exception changed')
toolkitScriptFluidInitialAmounts=previousAmounts
local container={entries={{fluid=fuel,amount=1}}, amount=1}
function container:getAmount() return self.amount end
function container:isEmpty() return self.amount<=0 end
function container:getPrimaryFluid() return self.entries[1] and self.entries[1].fluid end
function container:getContainerName() return 'Bottle' end
function container:getSpecificFluidAmount(value)
    for _,entry in ipairs(self.entries) do if entry.fluid==value then return entry.amount end end
    return 0
end
function container:createFluidSample()
    local entries=self.entries
    return {size=function() return #entries end,getFluid=function(_,index) return entries[index+1].fluid end,release=function() end}
end
local bottle=item(script('Base.WaterBottle','Water'));bottle.fluid=container
Categories.prepareItem(bottle);assert(bottle.category=='mechanicsFuel','live fuel kept bottle category')
container.entries={{fluid=fuel,amount=1},{fluid=water,amount=1}};container.amount=2
Categories.prepareItem(bottle);assert(bottle.category=='containerLiquid','even mix did not choose newly added water')
container.entries={{fluid=fuel,amount=3},{fluid=water,amount=1}};container.amount=4
Categories.prepareItem(bottle);assert(bottle.category=='mechanicsFuel','majority did not win fluid mixture')
bottle.category='Water';Categories.prepareItem(bottle);assert(bottle.category=='mechanicsFuel','save reload lost cached fluid category')
container.amount=0;container.entries={}
Categories.prepareItem(bottle);assert(bottle.category==Categories.forScript(bottle.source),'empty container retained old fluid category')
container.amount=1;container.entries={{fluid=medical,amount=1}}
Categories.prepareItem(bottle);assert(bottle.category=='medicalFirstAid')
bottle.md.OC_DisplayCategory='My.FluidOverride'
container.entries={{fluid=fuel,amount=2}};container.amount=2
Categories.prepareItem(bottle);assert(bottle.category=='My.FluidOverride','fluid sorter replaced migrated instance override')

local function media(id, codes)
    return {getId=function() return id end,getLineCount=function() return #codes end,
        getLine=function(_,index) return {getCodes=function() return codes[index+1] end} end}
end
for fullType, base in pairs({
    ['Base.VHS_Retail'] = 'entertainmentVideo',
    ['Base.Disc_Retail'] = 'entertainmentAudio_cd',
}) do
    local carrier=item(script(fullType,'Entertainment'))
    carrier.media=media('recipe',{'BOR-1,RCP=MakeSushi'})
    assert(Categories.prepareItem(carrier)==base..'_recipe', 'recipe recording lost its category')
    carrier.media=media('skill',{'RCP=MakeSushi,CRP+1'})
    assert(Categories.prepareItem(carrier)==base..'_experience', 'recipe displaced XP media classification')
    carrier.media=nil
    assert(Categories.prepareItem(carrier)==base, 'changed media binding stayed refined')
    assert(carrier.source.category=='Entertainment')
end

-- An existing vanilla-defaults preference preserves shipped categories while
-- explicit saved assignments still take precedence. Filled fluids stay native.
local Legacy = require 'PZSurvivorToolkit/LegacyItemCategories'
local saved = {['ModOptions.ini']={'tickbox|organizedCategories_core|useVanillaDefaults|true\r'},
 ['organizedCategories_displayOverrides.txt']={'T=Base.Thread=MySavedThread'}}
cacheFileExists=function(name) return saved[name]~=nil end
getFileReader=function(name)
    local lines=saved[name];if not lines then return end
    local index=0
    return {readLine=function() index=index+1;return lines[index] end,close=function() end}
end
Legacy.reset()
assert(Categories.forScript(script('Base.Axe','Weapon'))=='Weapon','saved vanilla-defaults mode lost')
assert(Categories.forScript(lateBook)=='SkillBook','boot snapshot hid the chosen defaults mode')
assert(Categories.forScript(script('Base.Thread','Material'))=='MySavedThread','native mode dropped manual type category')
bottle.md.OC_DisplayCategory=nil
Categories.prepareItem(bottle);assert(bottle.category=='Water','native mode autosorted a filled fluid')
assert(Rules.fluidCategory(bottle)==nil,'direct fluid resolver ignored vanilla defaults')
local blank=item(script('Example.Blank',nil));blank.category='oldOCcategory'
blank.getCategory=function() return 'Normal' end
Categories.prepareItem(blank);assert(blank.category=='Normal','blank native category kept a saved OC stamp')
Categories.prepareItem(override);assert(override.category=='My.ExactSavedCategory','native mode dropped instance override')
getFileReader=nil;cacheFileExists=nil;Legacy.reset()

-- The product hook prepares before native grouping and also installs on a new
-- CleanUI class created by an inventory-mode toggle.
local callbacks, toggles={}, {}
Events={}
for _,name in ipairs({'OnGameBoot','OnGameStart','OnCreatePlayer'}) do
    Events[name]={Add=function(fn) callbacks[name]=fn end}
end
CleanUI_RegisterInventoryUiToggleCallback=function(fn) toggles[#toggles+1]=fn end
local expectedCategory='Material'
local function paneClass()
    return {refreshContainer=function(pane)
        assert(pane.inventory:getItems():get(0).category==expectedCategory,'native grouping saw the wrong category')
        pane.called=true;return 'native-result'
    end}
end
ISInventoryPane=paneClass()
local requireLua=require
local presentation
require=function(name)
    if name=='ISUI/ISInventoryPane' or name=='ISUI/ISInventoryPage' then return end
    if name=='PZSurvivorToolkit/InventoryPresentation' then return presentation end
    return requireLua(name)
end
local loadPresentation=assert(loadfile(ProjectRoot..'/tests/support/inventory_presentation.lua'))()
presentation=loadPresentation(_G)
dofile(ProjectRoot..'/PZSurvivorToolkit/42/media/lua/client/ToolkitItemCategories.lua')
local liveThread=item(script('Base.Thread','Material'))
local pane=setmetatable({inventory={getItems=function() return list({liveThread}) end}},{__index=ISInventoryPane})
assert(pane:refreshContainer()=='native-result' and pane.called)
callbacks.OnGameBoot();callbacks.OnGameStart()
expectedCategory='craftingTailoring_material'
assert(pane:refreshContainer()=='native-result')
CleanUI_Clean_ISInventoryPane=paneClass()
for _, toggle in ipairs(toggles) do toggle() end
liveThread.category='Material'
local clean=setmetatable({inventory=pane.inventory},{__index=CleanUI_Clean_ISInventoryPane})
assert(clean:refreshContainer()=='native-result' and clean.called)
CleanUI_Vanilla_ISInventoryPane=paneClass()
callbacks.OnCreatePlayer()
liveThread.category='Material'
local vanilla=setmetatable({inventory=pane.inventory},{__index=CleanUI_Vanilla_ISInventoryPane})
assert(vanilla:refreshContainer()=='native-result' and vanilla.called)
print('ItemCategories: owned exact/fallback classifications, migrated overrides, mixtures, media, loot invariance and native/CleanUI refresh passed.')
