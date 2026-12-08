-- Selected upstream Lua runs unchanged. Java inventory/recipe state and GUI
-- construction are explicit doubles; live replication is a native-run gate.
if not NativeActionRoot or not (NativeCookEvoPanelSourcePath or NativeWishlistWorkshopRoot) then
    if TestCoverage then TestCoverage('source-contract','skipped','Project Cook evolved contracts require native and Workshop sources.')end
    return
end
TestProjectCookBalanceFixtureOnly=true
local setup=assert(loadfile(ProjectRoot..'/tests/test_project_cook_balance.lua'))()
TestProjectCookBalanceFixtureOnly=nil
local function list(values)
    return {size=function()return #values end,get=function(_,i)return values[i+1]end,
        contains=function(_,value)for _,candidate in ipairs(values)do if candidate==value then return true end end return false end}
end
local function fixture(change)
    local compat,_,f=setup(change,false,true)
    if change then return compat,f end
    assert(compat.isInstalled('Project_Cook_Balance'),'evolved installation lost independent handcraft balance')
    assert(compat.isInstalled('Project_Cook')and compat.isInstalled('Project_Cook_FirstAddition'),'current evolved source adapter not installed')
    assert(not compat.isCraftOwner('PJCK_CraftActionPanel',{},{}),'evolved qualification granted handcraft edit authority')
    for _,class in ipairs({PJCK_EvoPanel,PJCK_InputPanel,PJCK_CookingInfo})do class.__index=class end
    local nativeInstanceof=instanceof
    instanceof=function(value,name)return type(value)=='table'and(name=='InventoryItem'and value.item==true or nativeInstanceof(value,name))end
    Perks={Cooking='cooking'};isClient=function()return false end;isServer=function()return false end;getTimestampMs=function()return 100 end
    getTextOrNull=getText;getTexture=function()return {}end
    getTextManager=function()return {getFontHeight=function()return 12 end}end
    f.native('shared/TimedActions/ISInventoryTransferUtil.lua')
    local player=f.player
    CharacterTrait={DEXTROUS='dex',ALL_THUMBS='thumbs'}
    player.hasTrait=function()return false end;player.isWearingAwkwardGloves=function()return false end
    player.getPerkLevel=function()return 0 end;player.isRecipeActuallyKnown=function()return false end
    local function container()
        local value={values={}}
        function value:getItemById(id)for _,item in ipairs(self.values)do if item:getID()==id then return item end end end
        function value:contains(item)for _,candidate in ipairs(self.values)do if candidate==item then return true end end return false end
        function value:getItems()return list(self.values)end
        function value:getType()return 'container'end
        function value:isInCharacterInventory()return true end
        function value:getCapacityWeight()return 0 end
        function value:getMaxWeight()return 100 end
        function value:isVehicleSeat()return false end
        return value
    end
    local root,bag=container(),container();player.inventory=root
    local function food(id,kind,hunger)
        local value={item=true,class='Food',id=id,kind=kind,hunger=hunger or -.2,container=root,contained=0,spices=0}
        function value:getID()return self.id end
        function value:getType()return self.kind end
        function value:getFullType()return 'Base.'..self.kind end
        function value:getName()return self.kind end
        value.getDisplayName=value.getName
        function value:isFavorite()return false end
        function value:getContainer()return self.container end
        function value:getHungerChange()return self.hunger end
        value.getHungChange=value.getHungerChange
        function value:getActualWeight()return math.abs(self.hunger)*5 end
        function value:getScriptItem()return {getHungerChange=function()return 20 end,getActualWeight=function()return 1 end}end
        function value:getExtraItems()local values={};for i=1,self.contained do values[i]='Base.Cheese'end;return list(values)end
        function value:haveExtraItems()return self.contained>0 end
        function value:getSpices()local values={};for i=1,self.spices do values[i]='Base.Salt'end;return list(values)end
        function value:getFluidContainer()return self.fluid end
        for _,name in ipairs({'isRotten','isBurnt','isFrozen','isCooked','isSpice','IsDrainable','isNoRecipes'})do
            value[name]=function(self)return self.blocked==name end
        end
        value.isFresh=function()return true end
        return value
    end
    local base,a,b=food(101,'BreadSlices'),food(102,'Tomato',-.01),food(103,'Tomato')
    root.values={base,a,b}
    local recipe={getResultItem=function()return 'Sandwich'end,getMaxItems=function()return 4 end,
        getMinimumWater=function()return 0 end,isAllowFrozenItem=function()return false end,
        getItemRecipe=function()return{getUse=function()return 5 end}end}
    recipe.getItemsCanBeUse=function()local values={};for _,value in ipairs({a,b})do if not value.blocked then values[#values+1]=value end end;return list(values)end
    ISInventoryPaneContextMenu.getContainers=function()return list({root,bag})end
    RecipeManager={getEvolvedRecipe=function()return list({recipe})end}
    luautils={haveToBeTransfered=function(actor,item)return item:getContainer()~=actor:getInventory()end}
    local panel=setmetatable({player=player,baseItem=base,recipe=recipe,preCookItems={},switchItems={},
        showPossible={Ingredient=false,Seasoning=false},inputGroupCache={Ingredient={},Seasoning={}},
        inputGroupCacheValid={Ingredient=false,Seasoning=false},Window={getAllItems=function()return list({a,b})end}},PJCK_EvoPanel)
    local info=setmetatable({EvoPanel=panel,contentType='addOneFirst'},PJCK_CookingInfo);panel.cookingInfoPanel=info
    local input=setmetatable({EvoPanel=panel,panelType='Ingredient'},PJCK_InputPanel);panel.ingredientsPanel=input
    panel:getInputList('Ingredient')
    return compat,f,panel,input,base,a,b,recipe,root,bag
end
local compat,f,panel,input,base,a,b,recipe,root,bag=fixture()
base.contained=2
assert(input:canAddItem(a,true),'first new addition cannot inherit occupied ingredient slots')
local strict=assert(panel:addPreCookItems(a,'Ingredient',true))
assert(strict.strictInstance and strict.preferredItemId==a:getID(),'strict selection lost physical identity')
assert(not input:canAddItem(b),'first-result transition admits a second pending addition')
base.kind='Sandwich';panel.cookingInfoPanel.contentType='showNutrition'
assert(panel:getProjectedInstanceRemaining(a,'Ingredient')==0 and not input:canAddItem(a,true),
    'strict first-addition override bypassed the exhausted physical item')
assert(input:canAddItem(b,true),'group capacity incorrectly exhausted another physical member')
local logical=assert(panel:addPreCookItems(b,'Ingredient',false))
assert(not logical.strictInstance and logical.preferredItemId==nil,'logical group request became physically bound')
assert(panel:getSelectedUseCountForItem(a)==1 and panel:getSelectedUseCountForItem(b)==0,'logical request borrowed strict physical ownership')
panel:removePreCookItems(b,true)
assert(#panel.preCookItems==2,'strict removal deleted a logical request')
panel:removePreCookItems(a,true)
assert(#panel.preCookItems==1 and panel.preCookItems[1]==logical,'strict removal deleted a different request')
panel.preCookItems={}
local queue=f.queue()
panel:addIngredients({strict},recipe,base)
local command=assert(queue.queue[1]);assert(command.Type=='ISQueueActionsAction'and command.toolkitQueueOperation)
command:start()
assert(queue.queue[2].Type=='ISAddItemInRecipe'and queue.queue[2].usedItem==a,'strict execution selected a different group member')
PZSurvivorToolkit.ActionQueuePolicy={addContainerResources=function()end}
local contract=PZSurvivorToolkit.ActionQueueDefinitions.inspect(queue.queue[2])
assert(contract and contract.cancelOperation==false and contract.unknownOutputs==true,
    'ingredient application acquired cancellation or output edit authority')
local cleanup=PZSurvivorToolkit.ActionQueueDefinitions.inspect(queue.queue[3])
assert(cleanup and cleanup.deferred==true and cleanup.knownInputs==false and cleanup.cancelOperation==false,
    'required consumed-spice cleanup acquired independent cancellation or input edit authority')
assert(queue.queue[3].Type=='ISQueueActionsAction'and queue.queue[3].toolkitQueueOperation==command.toolkitQueueOperation,
    'post-use cleanup lost the original operation')
-- Projection can exhaust this physical item while another member keeps the
-- group available. The first-addition repair must preserve strict-instance refusal.
base.kind='BreadSlices';panel.cookingInfoPanel.contentType='addOneFirst';panel.preCookItems={}
a.hunger=0;panel:invalidateInputCaches();panel:getInputList('Ingredient')
assert(not input:canAddItem(a,true)and input:canAddItem(b,true),'first-addition repair borrowed a different physical member')
input.getSelectedCount=function()return 0 end
assert(not input:canAddItem(a,true),'unknown input instance dropped strictInstance when delegating to native')
input.getSelectedCount=nil
a.hunger=-.01;panel:invalidateInputCaches();panel:getInputList('Ingredient')
-- A missing exact source must yield even when its logical group still has food.
queue=f.queue();a.container=nil
panel:addIngredients({strict},recipe,base)
command=queue.queue[1];command:start()
assert(queue.queue[2].Type=='PJCK_SequenceWaitAction','missing strict physical source substituted a group member')
a.container=root
-- A logical request follows native full/partial preference rather than displayed identity.
queue=f.queue();panel:addIngredients({logical},recipe,base);command=queue.queue[1];command:start()
assert(queue.queue[2].usedItem==b,'logical group request ignored native full-first preference')
-- Automatic final return and manual return use the same selected physical dish,
-- original target and native callback; no handcraft edit authority is involved.
PJCK_Config.get().baseItemHandling='return_source';panel.baseItemOriginalContainer=bag
queue=f.queue();panel:addIngredients({logical},recipe,base)
local final=queue.queue[2];assert(final and final.Type=='ISQueueActionsAction')
queue.queue={final};queue.current=final;final:begin();final:start()
local returning=queue.queue[2]
assert(returning.Type=='ISInventoryTransferAction'and returning.item==base and returning.destContainer==bag
    and returning.toolkitQueueOperation==final.toolkitQueueOperation,'automatic dish return lost native destination or ownership')
-- The returned dish remains selected and remembers its origin for another addition.
panel.ingredientsPanel=nil;panel.seasoningsPanel=nil
base.container=bag;root.values={a,b};bag.values={base}
returning.onCompleteFunc(unpack(returning.onCompleteArgs))
assert(panel.baseItem==base and panel.baseItemOriginalContainer==bag and panel.recipe==recipe,
    'return callback cleared the selected dish, recipe or remembered target')
assert(not panel:canReturnBaseItem(),'return offered again after arriving at its source')
base.container=root;root.values={base,a,b};bag.values={};queue=f.queue()
assert(panel:returnBaseItemToOriginalContainer())
returning=queue.queue[1]
assert(returning.item==base and returning.srcContainer==root and returning.destContainer==bag,
    'manual return changed native physical dish selection')
-- Native source/closure refusal is separate from the independent balance repair.
for _,changed in ipairs({'PJCK_EvoPanel.lua','PJCK_Config.lua','PJCK_CookingEligibility.lua','PJCK_Compat.lua',
    'PJCK_EvolvedSpiceGuard.lua','foreign-evo','preloaded-evo'})do
    local selected,env=fixture(changed)
    assert(not selected.isInstalled('Project_Cook')and not selected.isInstalled('Project_Cook_FirstAddition'),
        'unknown evolved source acquired a contract: '..changed)
    if env.cookOriginal.addIngredients then assert(PJCK_EvoPanel.addIngredients==env.cookOriginal.addIngredients,
        'refused source producer was rewritten: '..changed)end
end
for _,changed in ipairs({'PJCK_InputPanel.lua','PJCK_CookingInfo.lua'})do
    local selected=fixture(changed)
    assert(selected.isInstalled('Project_Cook')and not selected.isInstalled('Project_Cook_FirstAddition'),
        'optional first-addition source weakened independent evolved producer proof')
end
for _,change in ipairs({'provider','global-helper'})do
    local selected,env,ui,slot,dish,small,full,selectedRecipe=fixture()
    if change=='provider'then PJCK_Compat.registerGroupProfileProvider('unreviewed',function()return {capacityLimit=99}end)
    else PJCK_CookingEligibility={}end
    dish.contained=2
    assert(not slot:canAddItem(small,true),'unknown helper retained first-addition permission: '..change)
    local group=ui:getItemGroupKey(small)
    local q=env.queue()
    ui:addIngredients({{groupKey=group,panelType='Ingredient',recipeCompatible=true,recipeUse=5}},selectedRecipe,dish)
    assert(q.queue[1].Type=='ISQueueActionsAction'and not PZSurvivorToolkit.ActionQueueDefinitions.behavior(q.queue[1]),
        'unknown helper acquired queue-edit authority: '..change)
end
do
    local selected,env,ui,slot,dish,small,full,selectedRecipe=fixture()
    PZSurvivorToolkit.Settings.actionQueue=function()return false end
    assert(slot:canAddItem(small,true),'queue-off lost independently verified first-addition repair')
    local pending=assert(ui:addPreCookItems(small,'Ingredient',true))
    local q=env.queue();ui:addIngredients({pending},selectedRecipe,dish)
    local native=q.queue[1]
    assert(native.Type=='ISQueueActionsAction'and not PZSurvivorToolkit.ActionQueueDefinitions.behavior(native),
        'queue-off acquired source queue-edit authority')
end
print('PASS selected evolved source: strict physical IDs, logical groups, first addition, native automatic/manual returns and refusal boundaries')
if TestCoverage then TestCoverage('source-contract','passed')end
