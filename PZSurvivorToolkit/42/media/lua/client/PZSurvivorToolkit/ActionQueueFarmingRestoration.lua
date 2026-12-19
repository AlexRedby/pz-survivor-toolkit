-- The stock menu selects the input. Settlement owns the resulting equipment
-- and transfer observations. This binding only identifies the selected crop
-- and verifies its native effect and exact resource debit.
local Toolkit = PZSurvivorToolkit
local Proof = require 'PZSurvivorToolkit/SourceProof'
local Preparation = require 'PZSurvivorToolkit/ActionQueueToolPreparation'
local choose = Preparation.choose
local root, classify = Preparation.root, Preparation.classifyFixed
local Farming = {}
Toolkit.ActionQueueFarmingRestoration = Farming

local bindings = {}
local farmMenuPath = 'media/lua/client/Farming/ISUI/ISFarmingMenu.lua'
local bodyProof = {
    ISShovelAction = 4126964165,
    ISCurePlantAction = 1500698128,
    ISFertilizeAction = 4070090576,
    ISWaterPlantAction = 3729096942,
    ISPlowAction = 1284234546,
    ISAddCompost = 3422330463,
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

local function farmingGrip(action, target)
    return action.primary and (action.twoHands==true)==(target.effect=='dig' and action.item:isTwoHandWeapon())
end

local function preparation(action, target)
    return classify(action,target,farmingGrip,choose)
end

local function matchesBody(action, target)
    if not choose(target,action.item) then return false end
    local field = target.effect
    if field=='dig' then return action.gridSquare==target.square end
    if field=='fill-composter' then return action.compost==target.object end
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

-- A stock adjacent application with the package already in hand queues
-- only the body. The last dose can remove or replace the item.
local function reusesFertilizer(action, target, path, item, primary)
    local prior=target.previousPayment
    if path or not primary or action.item~=item or action.uses or item:getFullType()~='Base.Fertilizer'
        or not item:IsDrainable() or not prior or prior.remainder<=1 or item:getCurrentUses()~=prior.remainder then return false end
    local square=target.actor:getCurrentSquare()
    local plant=cropAt(target.square,false)
    local adjacent=target.binding.adjacent
    return square and adjacent and adjacent==AdjacentFreeTileFinder.isTileOrAdjacent and adjacent(square,target.square)
        and plant==target.object and plant:getIsoObject()~=nil and plant.state~='plow'
        and plant:isAlive() and type(plant.fertilizer)=='number'
end

local function worldValue(plant, field)
    if field=='water' then return plant.waterLvl end
    if field=='compost' then return plant.compost==true end
    return plant[field]
end

local function watchFinalUse(actor, snapshot)
    if snapshot.remainder==0 and type(toolkitWatchFarmSupply)=='function' then
        snapshot.ticket=toolkitWatchFarmSupply(actor,snapshot.input)
    end
    return snapshot
end

local function observeStarted(action, target)
    local item = Preparation.heldPrimary(target)
    if not item or target.previousPayment and not reusesFertilizer(action,target,target.path,item,true) then return end
    local field = target.effect
    if field=='fill-composter' then
        local composter=target.object
        if not item:IsDrainable() or composter:getSquare()~=target.square
            or composter:getObjectIndex()<0 then return end
        local script=ScriptManager.instance:FindItem('Base.CompostBag')
        local unit=script and 10/(1/script:getUseDelta())
        if not unit or unit<=0 then return end
        local amount,available=composter:getCompost(),item:getCurrentUses()
        local doses=math.min(available,math.floor((100-amount)/unit))
        if doses<=0 then return end
        return watchFinalUse(target.actor,{input=item, expected=amount+doses*unit, remainder=available-doses})
    end
    local plant = cropAt(target.square,not isClient())
    if field=='dig' then return {plant=plant,input=item} end
    if not plant then return end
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
    return watchFinalUse(target.actor,snapshot)
end

local function paid(action, target, snapshot)
    local field = target.effect
    local plant
    if field=='fill-composter' then
        if target.object:getSquare()~=target.square or target.object:getObjectIndex()<0
            or target.object:getCompost()~=snapshot.expected then return false end
    else
        plant=cropAt(target.square,not isClient())
        if field=='dig' then
            return plant and plant~=snapshot.plant and plant.state=='plow' and root(target)~=nil
        end
        if field=='remove' then return plant==nil end
        if plant~=snapshot.plant then return false end
    end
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
    if plant and worldValue(plant,field)~=expected then return false end
    if not snapshot.fluid and remainder==0 then
        -- A failed root match does not prove consumption. Look for the ID
        -- even if its type changed or the item moved into another bag.
        local id=target.input.id
        if target.inventory:getItemById(id) or target.inventory:getItemWithIDRecursiv(id) then return false end
        if snapshot.ticket then
            local output=toolkitFarmSupplyOutput(snapshot.ticket)
            if not output then return false end
            snapshot.replacement=output
            return true
        end
        return snapshot.input:getContainer()==nil
    end
    local item = root(target)
    if not item then return false end
    if snapshot.fluid then
        local fluid = item:getFluidContainer()
        return fluid and math.abs(fluid:getAmount()-remainder)<0.00001
    end
    return item:getCurrentUses()==remainder
end

local function dispatch(binding, actor, square, selected, object, ...)
    local scrap = Toolkit.ActionQueueWorldScrap
    if not scrap or not actor or not square or not binding.current() then return binding.callback(...) end
    object=object or cropAt(square,false)
    if not object then return binding.callback(...) end
    local target = {actor=actor, inventory=actor:getInventory(), object=object, square=square, effect=binding.effect}
    if selected and not choose(target,selected) then return binding.callback(...) end
    return scrap.farming(binding.callback,actor,target,binding,...)
end

local function bind(owner, method, profile, source, selector)
    if bindings[method] then return end
    local callback, class = Proof.own(owner,method), _G[profile[1]]
    local file = profile[1]..'.lua'
    local bodyPath=profile[1]=='ISAddCompost' and 'media/lua/shared/TimedActions/'
        or 'media/lua/shared/Farming/TimedActions/'
    if not class or not Proof.closure(callback,source)
        or not Proof.matches(bodyPath..file,bodyProof[profile[1]],nil,true) then return end
    local methods = {'new','isValid','start','stop','perform','complete'}
    for _, key in ipairs(methods) do
        if not Proof.closure(class[key],file) then return end
    end
    local binding = {class=class, body=profile[1], effect=profile[2], callback=callback, methods=methods,
        inputField='item',
        preparation=preparation, matchesBody=matchesBody, observeStarted=observeStarted, paid=paid}
    if profile[2]=='fertilizer' and AdjacentFreeTileFinder then
        binding.reuses,binding.consumable=reusesFertilizer,true
        binding.adjacent=AdjacentFreeTileFinder.isTileOrAdjacent
    end
    local wrapper=function(...)
        local actor,square,item,object=selector(profile,...)
        return dispatch(binding,actor,square,item,object,...)
    end
    local watch=Proof.captureBindings({
        {owner=_G,keys={'ISFarmingMenu','farmingPlot','ISWorldObjectContextMenu',
            profile[1],'CFarmingSystem','SFarmingSystem'}},
        {owner=ISFarmingMenu,keys={'walkToPlant','getShovel','getWaterUsesInteger'}},
        {owner=ISInventoryPaneContextMenu,keys={'equipWeapon','transferIfNeeded'}},
        {owner=class,keys=methods},
    })
    if not watch then return end
    binding.current=function() return owner[method]==wrapper and watch() end
    binding.wrapper=wrapper
    bindings[method]=binding
    owner[method]=wrapper
end

local function selectCrop(profile,...)
    local actor,square=select(profile[3],...),select(profile[4],...)
    local item
    if profile[5] then item=select(profile[5],...) end
    return actor,square,item
end

local function selectCropCursor(profile)
    local selection=ISFarmingMenu.cursor
    if selection then
        return selection.character,selection.sq,profile[2]=='water' and selection.handItem or nil
    end
end

local function selectDig(_,plot,x,y,z)
    if getmetatable(plot)~=farmingPlot or not plot.handItem then return end
    local square=getWorld():getCell():getGridSquare(x,y,z)
    return plot.character,square,plot.handItem,square
end

local function selectComposter(_,object,item,actor)
    if instanceof(object,'IsoCompost') then
        return actor,object:getSquare(),item,object
    end
end

function Farming.install()
    local menu, world=ISFarmingMenu,ISWorldObjectContextMenu
    if not menu or not world or not Toolkit.ActionQueueRestoration.prepareOwnHandIntent()
        or not Proof.matches(farmMenuPath,3613608424,nil,true)
        or not Proof.matches('media/lua/client/ISUI/ISWorldObjectContextMenu.lua',249023046,nil,true)
        or not Proof.closure(world.equip,'ISWorldObjectContextMenu.lua')
        or not Proof.closure(world.transferIfNeeded,'ISWorldObjectContextMenu.lua') then return end
    for method,profile in pairs(menuProfiles) do bind(menu,method,profile,'ISFarmingMenu.lua',selectCrop) end
    for method,profile in pairs(cursorProfiles) do bind(menu,method,profile,'ISFarmingMenu.lua',selectCropCursor) end
    if farmingPlot and Proof.matches('media/lua/server/Farming/BuildingObjects/farmingPlot.lua',1296180041,nil,true)
        and Proof.closure(ISInventoryPaneContextMenu.equipWeapon,'ISInventoryPaneContextMenu.lua') then
        bind(farmingPlot,'create',{'ISPlowAction','dig'},'farmingPlot.lua',selectDig)
    end
    bind(world,'onAddCompost',{'ISAddCompost','fill-composter'},'ISWorldObjectContextMenu.lua',selectComposter)
end

function Farming.original(method, callback)
    local binding = bindings[method]
    if binding and binding.wrapper==callback and binding.current() then return binding.callback end
end

Events.OnGameStart.Add(Farming.install)
return Farming
