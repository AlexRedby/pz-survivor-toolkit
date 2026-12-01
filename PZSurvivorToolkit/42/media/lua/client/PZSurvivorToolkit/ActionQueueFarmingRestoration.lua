-- The stock menu selects the input. Settlement owns the resulting equipment
-- and transfer observations. This binding only identifies the selected crop
-- and verifies its native effect and exact resource debit.
local Toolkit = PZSurvivorToolkit
local Proof = require 'PZSurvivorToolkit/SourceProof'
local Farming = {}
Toolkit.ActionQueueFarmingRestoration = Farming

local bindings = {}
local farmMenuPath = 'media/lua/client/Farming/ISUI/ISFarmingMenu.lua'
local bodyProof = {
    ISShovelAction = 4126964165,
    ISCurePlantAction = 1500698128,
    ISFertilizeAction = 4070090576,
    ISWaterPlantAction = 3729096942,
}
local menuProfiles = {
    onShovel = {'ISShovelAction', 'remove', 3, 4},
    onFertilize = {'ISFertilizeAction', 'fertilizer', 5, 4},
    onCompost = {'ISFertilizeAction', 'compost', 5, 4},
    onWater = {'ISWaterPlantAction', 'water', 4, 6, 3},
    onMildewCure = {'ISCurePlantAction', 'mildewLvl', 4, 3},
    onFliesCure = {'ISCurePlantAction', 'fliesLvl', 4, 3},
    onSlugsCure = {'ISCurePlantAction', 'slugsLvl', 4, 3},
    onAphidsCure = {'ISCurePlantAction', 'aphidLvl', 4, 3},
}
local cursorProfiles = {
    onShovelSquareSelected = {'ISShovelAction', 'remove'},
    onFertilizeSquareSelected = {'ISFertilizeAction', 'fertilizer'},
    onCompostSquareSelected = {'ISFertilizeAction', 'compost'},
    onWaterSquareSelected = {'ISWaterPlantAction', 'water'},
    onMildewCureSquareSelected = {'ISCurePlantAction', 'fliesLvl'},
    onFliesCureSquareSelected = {'ISCurePlantAction', 'fliesLvl'},
    onSlugsCureSquareSelected = {'ISCurePlantAction', 'slugsLvl'},
    onAphidsCureSquareSelected = {'ISCurePlantAction', 'aphidLvl'},
}
local cures = {mildewLvl='Mildew', fliesLvl='Flies', slugsLvl='Slugs', aphidLvl='Aphids'}

local function cropAt(square, authority)
    local class
    if authority then class = SFarmingSystem else class = CFarmingSystem end
    return class and class.instance and class.instance:getLuaObjectAt(square:getX(), square:getY(), square:getZ())
end

local function ref(item)
    return {item=item, id=item:getID(), fullType=item:getFullType()}
end

local function isItem(item, saved)
    return item and item:getID()==saved.id and item:getFullType()==saved.fullType
        and (isClient() or item==saved.item)
end

local function choose(target, item)
    if not item or not instanceof(item,'InventoryItem') then return false end
    if target.input then return isItem(item,target.input) end
    target.input=ref(item)
    return true
end

local function preparation(action, target)
    local kind = action.Type
    if kind=='ISWalkToTimedAction' or kind=='ISPathFindAction' or kind=='ISQueueActionsAction' then return 'ignore' end
    if kind~='ISInventoryTransferAction' and kind~='ISEquipWeaponAction' then return end
    if not choose(target,action.item) then return end
    if kind=='ISInventoryTransferAction' then
        local policy = Toolkit.ActionQueuePolicy
        if not policy.isOrdinaryTransfer(action) or action.destContainer~=target.inventory
            or not policy.isCarriedContainer(action.srcContainer,target.actor) then return end
    elseif not action.primary or action.twoHands or action.fromHotbar or action.alwaysTurnOn then
        return
    end
    return 'gear'
end

local function matchesBody(action, target)
    if not choose(target,action.item) then return false end
    local field = target.effect
    if field=='water' then return action.sq==target.square and type(action.uses)=='number' and action.uses>0 end
    if action.plant~=target.object then return false end
    if field=='fertilizer' or field=='compost' then
        return action.item:hasTag(ItemTag.COMPOST)==(field=='compost')
    end
    if cures[field] then
        return action.cure==cures[field] and type(action.uses)=='number' and action.uses>0
    end
    return field=='remove'
end

local function worldValue(plant, field)
    if field=='water' then return plant.waterLvl end
    if field=='compost' then return plant.compost==true end
    return plant[field]
end

local function observeStarted(action, target)
    local item = target.inventory:getItemById(target.input.id)
    if not isItem(item,target.input) or item:getContainer()~=target.inventory
        or target.actor:getPrimaryHandItem()~=item then return end
    local plant = cropAt(target.square,not isClient())
    if not plant then return end
    local field = target.effect
    local snapshot = {plant=plant, before=worldValue(plant,field), input=item}
    if field=='remove' then return snapshot end
    local doses = action.uses or 1
    if field=='water' then
        if type(snapshot.before)~='number' then return end
        local fluid=item:getFluidContainer()
        snapshot.available=fluid and fluid:getAmount() or item:IsDrainable() and item:getCurrentUses()
        if type(snapshot.available)~='number' then return end
        snapshot.fluid=fluid~=nil
        snapshot.requested=doses
        return snapshot
    elseif cures[field] then
        if type(snapshot.before)~='number' then return end
        snapshot.expected=math.max(0,snapshot.before-doses*(10+target.actor:getPerkLevel(Perks.Farming)))
    elseif field=='fertilizer' then
        if type(snapshot.before)~='number' then return end
        snapshot.expected=snapshot.before+1
    else
        snapshot.expected=true
    end
    if not item:IsDrainable() then return end
    snapshot.remainder=math.max(0,item:getCurrentUses()-doses)
    return snapshot
end

local function paid(action, target, snapshot)
    local field = target.effect
    local plant = cropAt(target.square,not isClient())
    if field=='remove' then return plant==nil end
    if plant~=snapshot.plant then return false end
    local expected,remainder=snapshot.expected,snapshot.remainder
    if field=='water' then
        local doses=snapshot.requested
        if isClient() then
            -- The Host complete() owns the original request. The client
            -- update() can separately send water commands before Done.
            local incremental=action.usesUsed
            if type(incremental)~='number' or incremental%1~=0
                or incremental<0 or incremental>doses then return false end
            doses=doses+incremental
        end
        doses=math.min(doses,math.ceil((100-snapshot.before)/10))
        expected=math.min(100,snapshot.before+10*doses)
        local unit=snapshot.fluid and ZomboidGlobals.farmingFluidContainerMillilitresPerUse/1000 or 1
        remainder=math.max(0,snapshot.available-unit*doses)
    end
    if worldValue(plant,field)~=expected then return false end
    local item = target.inventory:getItemById(target.input.id)
    if snapshot.fluid then
        local fluid = isItem(item,target.input) and item:getContainer()==target.inventory and item:getFluidContainer()
        return fluid and math.abs(fluid:getAmount()-remainder)<0.00001
    end
    if remainder==0 then
        return not item and snapshot.input:getContainer()==nil
            and not target.inventory:getItemWithIDRecursiv(target.input.id)
    end
    return isItem(item,target.input) and item:getContainer()==target.inventory
        and item:getCurrentUses()==remainder
end

local function dispatch(binding, actor, square, selected, ...)
    local scrap = Toolkit.ActionQueueWorldScrap
    if not scrap or not actor or not square or not binding.current() then return binding.callback(...) end
    local object = cropAt(square,false)
    if not object then return binding.callback(...) end
    local target = {actor=actor, inventory=actor:getInventory(), object=object, square=square, effect=binding.effect}
    if selected and not choose(target,selected) then return binding.callback(...) end
    return scrap.farming(binding.callback,actor,target,binding,...)
end

local function bind(menu, method, profile, cursor)
    if bindings[method] then return end
    local callback, class = Proof.own(menu,method), _G[profile[1]]
    local file = profile[1]..'.lua'
    if not class or not Proof.closure(callback,'ISFarmingMenu.lua')
        or not Proof.matches('media/lua/shared/Farming/TimedActions/'..file,bodyProof[profile[1]],nil,true) then return end
    local methods = {'new','isValid','start','stop','perform','complete'}
    for _, key in ipairs(methods) do
        if not Proof.closure(class[key],file) then return end
    end
    local binding = {class=class, body=profile[1], effect=profile[2], callback=callback, methods=methods,
        preparation=preparation, matchesBody=matchesBody, observeStarted=observeStarted, paid=paid}
    local wrapper
    if cursor then
        wrapper=function(...)
            local selection=menu.cursor
            if not selection then return callback(...) end
            return dispatch(binding,selection.character,selection.sq,
                profile[2]=='water' and selection.handItem or nil,...)
        end
    else
        wrapper=function(...)
            local actor,square=select(profile[3],...),select(profile[4],...)
            local item
            if profile[5] then item=select(profile[5],...) end
            return dispatch(binding,actor,square,item,...)
        end
    end
    local watch=Proof.captureBindings({
        {owner=_G,keys={'ISFarmingMenu',profile[1],'CFarmingSystem','SFarmingSystem'}},
        {owner=menu,keys={'walkToPlant','getShovel','getWaterUsesInteger'}},
        {owner=class,keys=methods},
    })
    if not watch then return end
    binding.current=function() return menu[method]==wrapper and watch() end
    binding.wrapper=wrapper
    bindings[method]=binding
    menu[method]=wrapper
end

function Farming.install()
    if P4TidyUpMeister or getActivatedMods():contains('P4TidyUpMeister') then return end
    local menu, world=ISFarmingMenu,ISWorldObjectContextMenu
    if not menu or not world or not Toolkit.ActionQueueRestoration.prepareOwnHandIntent()
        or not Proof.matches(farmMenuPath,3613608424,nil,true)
        or not Proof.matches('media/lua/client/ISUI/ISWorldObjectContextMenu.lua',3294329449,nil,true)
        or not Proof.closure(world.equip,'ISWorldObjectContextMenu.lua')
        or not Proof.closure(world.transferIfNeeded,'ISWorldObjectContextMenu.lua') then return end
    for method,profile in pairs(menuProfiles) do bind(menu,method,profile,false) end
    for method,profile in pairs(cursorProfiles) do bind(menu,method,profile,true) end
end

function Farming.original(method, callback)
    local binding = bindings[method]
    if binding and binding.wrapper==callback and binding.current() then return binding.callback end
end

Events.OnGameStart.Add(Farming.install)
return Farming
