-- Placement-only qualification. Smart eating retains PackagedFood's narrower
-- contract; native callbacks still own fluids, random food and knife effects.
require 'PZSurvivorToolkit'
local Toolkit=PZSurvivorToolkit
if Toolkit.CanOpeningOutputs then return Toolkit.CanOpeningOutputs end
local Can={}
Toolkit.CanOpeningOutputs=Can
local recipes={
    OpenWaterRationCan={length=286,hash=3051187491,callback='openWaterCan',extra=true},
    OpenUnlabeledCan={length=282,hash=255617990,callback='openMysteryCan',extra=true},
    OpenDentedUnlabeledCan={length=286,hash=2381737160,callback='openDentedCan',extra=true},
    OpenWaterRationCanWithKnifeOrSharpStoneFlake={length=360,hash=1982106252,callback='openWaterCanKnife',extra=true},
    OpenUnlabeledCanWithKnifeOrSharpStoneFlake={length=351,hash=2971567938,callback='openMysteryCan',extra=true},
    OpenDentedUnlabeledCanWithKnifeOrSharpStoneFlake={length=360,hash=1067747889,callback='openDentedCanKnife',extra=true},
    OpenCannedFoodWithKnifeOrSharpStoneFlake={length=1351,hash=2871588929,callback='openCan'},
}
for _,entry in pairs(recipes) do
    local callback=RecipeCodeOnCreate and RecipeCodeOnCreate[entry.callback]
    local class=callback and getClassSimpleName and getClassSimpleName(callback)
    if class=='LuaJavaInvoker' or class=='MultiLuaJavaInvoker' then entry.original=callback end
end
local function qualified(recipe)
    if not recipe then return end
    local name=recipe:getName()
    local entry=recipes[name]
    if not entry or recipe:getScriptObjectFullType()~='Base.'..name or not entry.original
        or not RecipeCodeOnCreate or RecipeCodeOnCreate[entry.callback]~=entry.original
        or type(toolkitRecipeOnCreate)~='function'
        or toolkitRecipeOnCreate(recipe)~='RecipeCodeOnCreate.'..entry.callback then return end
    if entry.extra and (type(toolkitBeginCanOpeningReceipt)~='function' or type(toolkitFinishCanOpeningReceipt)~='function') then return end
    local bodies=recipe:getLoadedScriptBodies()
    if not bodies or bodies:size()~=2 or bodies:get(0)~='pz-vanilla' then return end
    local source=bodies:get(1)
    if source~=entry.verified then
        local body=source:gsub('%s+','')
        if #body~=entry.length then return end
        local a,b=1,0
        for i=1,#body do a=(a+body:byte(i))%65521;b=(b+a)%65521 end
        if b*65536+a~=entry.hash then return end
        entry.verified=source
    end
    return entry
end
function Can.supports(recipe)
    local ok,entry=pcall(qualified,recipe)
    return ok and entry~=nil
end
function Can.callback(recipe)
    local ok,entry=pcall(qualified,recipe)
    if ok and entry and entry.extra then return 'RecipeCodeOnCreate.'..entry.callback end
end
-- Host item replication preserves NoLabel/models but reconstructs the icon
-- from the food script. Vanilla's command only searches the direct root and
-- cannot repair a later destination replica. Restore only the icon earned by
-- this exact stock recipe receipt; retain native models, poison and mod data.
function Can.texture(recipe)
    if not isClient() then return end
    local ok,entry=pcall(qualified,recipe)
    if not ok or not entry then return end
    if entry.callback=='openMysteryCan' then return 'Item_CannedUnlabeled_Open' end
    if entry.callback=='openDentedCan' or entry.callback=='openDentedCanKnife' then return 'Item_CannedUnlabeled_Gross' end
end
function Can.restoreTexture(textureName,item,id,fullType)
    if not isClient() or not item or item:getID()~=id or item:getFullType()~=fullType
        or textureName~='Item_CannedUnlabeled_Open' and textureName~='Item_CannedUnlabeled_Gross' then return false end
    local noLabel=item:getModData().NoLabel
    if noLabel~=true and noLabel~='true' then return false end
    local texture=getTexture(textureName)
    if not texture then return false end
    item:setTexture(texture)
    if ISInventoryPage then ISInventoryPage.renderDirty=true end
    return true
end
return Can
