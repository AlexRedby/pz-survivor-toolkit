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
    player.getCurrentSquare=function()end
    local function container()
        local value={values={}}
        function value:getItemById(id)for _,item in ipairs(self.values)do if item:getID()==id then return item end end end
        function value:contains(item)for _,candidate in ipairs(self.values)do if candidate==item then return true end end return false end
        function value:getItems()return list(self.values)end
        function value:getType()return 'container'end
        function value:isInCharacterInventory()return not self.unreachable end
        function value:isExistYet()return not self.unavailable end
        function value:isItemAllowed()return true end
        function value:hasRoomFor()return not self.full end
        function value:getCapacityWeight()return 0 end
        function value:getMaxWeight()return 100 end
        function value:isVehicleSeat()return false end
        function value:Remove(item)
            for index,candidate in ipairs(self.values)do
                if candidate==item then table.remove(self.values,index);item.container=nil;return end
            end
            error('attempt to remove a noncanonical item')
        end
        return value
    end
    local root,bag=container(),container();player.inventory=root
    local function food(id,kind,hunger)
        local value={item=true,class='Food',id=id,kind=kind,hunger=hunger or -.2,container=root,contained=0,spices=0,modData={}}
        function value:getID()return self.id end
        function value:getType()return self.kind end
        function value:getFullType()return 'Base.'..self.kind end
        function value:getName()return self.kind end
        value.getDisplayName=value.getName
        function value:isFavorite()return false end
        function value:getContainer()return self.container end
        function value:getModData()return self.modData end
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
assert(contract and contract.cancelOperation==false and contract.knownInputs==false
    and contract.unknownOutputs==true and not contract.interrupt,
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
-- Another actor takes the selected member after enqueue. Its remaining
-- logical sibling cannot lend an edit or a paid serving to the strict request.
queue=f.queue()
panel:addIngredients({strict},recipe,base)
command=queue.queue[1]
assert(PZSurvivorToolkit.ActionQueueDefinitions.inspect(command).knownInputs==false)
a.container=nil;root.values={base,b}
command:start()
assert(queue.queue[2].Type=='PJCK_SequenceWaitAction','missing strict physical source substituted a group member')
a.container=root;root.values={base,a,b}
-- A logical request follows native full/partial preference rather than displayed identity.
queue=f.queue();panel:addIngredients({logical},recipe,base);command=queue.queue[1];command:start()
assert(queue.queue[2].usedItem==b,'logical group request ignored native full-first preference')
-- Both return paths recheck the selected dish and original target through the
-- stock queued container-transfer callback.
PJCK_Config.get().baseItemHandling='return_source';panel.baseItemOriginalContainer=bag
queue=f.queue();panel:addIngredients({logical},recipe,base)
local function expand(command)
    assert(command and command.Type=='ISQueueActionsAction')
    queue.queue={command};queue.current=command;command:begin();command:start()
    return queue.queue[2]
end
local final=queue.queue[3]
assert(queue.queue[2].Type=='ISQueueActionsAction'and final.toolkitQueueOperation==queue.queue[1].toolkitQueueOperation,
    'ingredient returns must stay in the original sequence ahead of the dish return')
final.toolkitQueueOperation.toolkitStarted=true
local checked=expand(final)
local returning=expand(checked)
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
returning=expand(queue.queue[1])
assert(returning.item==base and returning.srcContainer==root and returning.destContainer==bag,
    'manual return changed native physical dish selection')
queue=f.queue();assert(panel:returnBaseItemToOriginalContainer())
local pendingReturn=queue.queue[1];bag.unreachable=true
assert(expand(pendingReturn).Type=='PJCK_ReturnNoopAction'and base:getContainer()==root,
    'checked return transferred the dish to an unreachable destination')
bag.unreachable=nil;bag.full=true;queue=f.queue()
assert(not panel:returnBaseItemToOriginalContainer()and #queue.queue==0,'full destination acquired a transfer')
bag.full=nil

for _,host in ipairs({false,true})do
    local _,env,ui,_,dish,spice,other,selectedRecipe,inventory=fixture()
    PZSurvivorToolkit.ActionQueuePolicy={addContainerResources=function()end}
    dish.kind='Sandwich'
    ui.cookingInfoPanel.contentType='showNutrition'
    spice.isSpice=function()return true end
    other.isSpice=function()return true end
    ui:invalidateInputCaches();ui:getInputList('Seasoning')
    local request=assert(ui:addPreCookItems(spice,'Seasoning',true))
    local q=env.queue();ui:addIngredients({request},selectedRecipe,dish)
    local choose=q.queue[1];choose:begin();choose:start()
    local apply,post=q.queue[2],q.queue[3]
    assert(apply.Type=='ISAddItemInRecipe'and apply.usedItem==spice and post.Type=='ISQueueActionsAction')
    local deferred=q.queue[4];local token=post.toolkitQueueOperation
    token.toolkitStarted=true
    assert(PZSurvivorToolkit.ActionQueueDefinitions.inspect(deferred).cancelOperation==false,
        'active deferred returns acquired cancellation permission')
    -- Stand in for the native Java recipe effect. The real source cleanup
    -- must survive revoking the editor while that exact command is live.
    dish.spices=1;spice.hunger=.04;other.hunger=.04
    local removed=0
    env.player.removeFromHands=function(_,item)assert(item==spice);removed=removed+1 end
    local messages={}
    sendClientCommand=function(actor,module,command,args)
        assert(actor==env.player and module=='ProjectCook'and command=='removeInvalidConsumedSpice')
        messages[#messages+1]=args
    end
    isClient=function()return host end
    if host then
        PJCK_Compat.registerGroupProfileProvider('unreviewed',function()return {capacityLimit=99}end)
        assert(not PZSurvivorToolkit.ActionQueueDefinitions.inspect(post),'changed provider retained cleanup edit authority')
    else
        PZSurvivorToolkit.Settings.actionQueue=function()return false end
    end
    q.queue={post,deferred};q.current=post;post:begin();post:start();post:start()
    assert(q.queue[2].Type=='PJCK_SequenceWaitAction'and q.queue[3]==deferred,
        'required cleanup lost its native continuation ordering')
    if host then
        assert(removed==0 and #messages==1 and messages[1].itemId==spice.id
            and messages[1].fullType==spice:getFullType(),'Host cleanup did not request the exact paid spice')
        local handler
        Events.OnClientCommand={Add=function(callback)handler=callback end}
        require('Project_Cook/PJCK_EvolvedSpiceGuardServer')
        sendRemoveItemFromContainer=function(container,item)assert(container==inventory and item==spice)end
        isClient=function()return false end;isServer=function()return true end
        handler('ProjectCook','removeInvalidConsumedSpice',env.player,messages[1])
        handler('ProjectCook','removeInvalidConsumedSpice',env.player,messages[1])
    else
        assert(#messages==0,'SP cleanup issued a network command')
    end
    assert(removed==1 and inventory:getItemById(spice.id)==nil and inventory:getItemById(other.id)==other,
        'required cleanup did not remove exactly the consumed spice once')
end
-- Native source/closure refusal is separate from the independent balance repair.
for _,changed in ipairs({'PJCK_EvoPanel.lua','PJCK_Config.lua','PJCK_CookingEligibility.lua','PJCK_Compat.lua',
    'PJCK_EvolvedSpiceGuard.lua','PJCK_EvolvedSpiceGuardServer.lua','PJCK_ReturnToWorld.lua',
    'PJCK_ReturnPlacedItemAction.lua','foreign-evo','preloaded-evo'})do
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
