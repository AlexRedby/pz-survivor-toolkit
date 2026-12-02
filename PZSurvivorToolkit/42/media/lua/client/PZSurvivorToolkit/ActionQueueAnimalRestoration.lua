-- Observe knives selected by stock butchery producers. Native bodies retain
-- their yields, duration and cancellation; Settlement owns earned restoration.
local Toolkit=PZSurvivorToolkit
local Proof=require 'PZSurvivorToolkit/SourceProof'
local Animal={}
Toolkit.ActionQueueAnimalRestoration=Animal
local bindings={}
local trackedGather={}
local profiles={
    onButcherAnimal={'ISButcherAnimal',2471846387,'ground'},
    onRemoveLeather={'ISRemoveLeatherFromAnimal',3806359305,'leather'},
    onRemoveHead={'ISRemoveHeadFromAnimal',337905824,'head'},
    onRemoveMeat={'ISRemoveMeatFromAnimal',1825732104,'meat'},
    onBleedAnimal={'ISCutAnimalOnHook',2667481974,'bleed'},
    onSelectBucketForBlood={'ISGatherBloodFromAnimal',2837740087,'gather'},
}
local function same(item,saved)
    return item and saved and item:getID()==saved.id and item:getFullType()==saved.kind
        and (isClient() or item==saved.item)
end
local function root(target)
    local saved=target.input
    local item=target.inventory:getItemById(saved.id)
    if same(item,saved) and item:getContainer()==target.inventory then return item end
end
local function selectedVessel(target)
    local saved=target.vessel
    local item=saved and target.inventory:getItemById(saved.id)
    if same(item,saved) and item:getContainer()==target.inventory then return item end
end
local function preparation(action,target)
    local kind=action.Type
    if kind=='ISWalkToTimedAction' or kind=='ISPathFindAction' or kind=='ISQueueActionsAction' then return 'ignore' end
    if target.effect=='gather' and kind=='ISCutAnimalOnHook' and action.character==target.actor
        and action.body==target.object and action.hook==target.hook and action.luaHook==target.ui
        and action.bucket==selectedVessel(target) and action.bucket and getmetatable(action)==ISCutAnimalOnHook
        and not action.onStartFunc and not action.onCancelFunc and not action.onCompleteFunc then return 'ignore' end
    if kind~='ISInventoryTransferAction' and kind~='ISEquipWeaponAction' or not same(action.item,target.input) then return end
    if kind=='ISInventoryTransferAction' then
        local policy=Toolkit.ActionQueuePolicy
        if action.destContainer~=target.inventory or not policy.isOrdinaryTransfer(action)
            or not policy.isCarriedContainer(action.srcContainer,target.actor) then return end
    elseif action.primary~=true or action.twoHands or action.fromHotbar or action.alwaysTurnOn then return end
    return 'gear'
end
local function matchesBody(action,target)
    return action.character==target.actor and action.body==target.object
        and (target.effect=='ground' or action.hook==target.hook and action.luaHook==target.ui)
end
local function present(target)
    if target.effect=='ground' then
        return target.object:getSquare()==target.square and target.object:getStaticMovingObjectIndex()>=0
    end
    return target.hook:getSquare()==target.square and target.hook:getObjectIndex()>=0
        and target.hook:getAnimal()==target.object
end
local function observeStarted(action,target)
    local knife=root(target)
    if not knife or target.actor:getPrimaryHandItem()~=knife or knife:isBroken()
        or not knife:hasTag(ItemTag.BUTCHER_ANIMAL) or not present(target) or not matchesBody(action,target) then return end
    local data=target.object:getModData()
    if target.effect=='ground' then
        local def=ButcheringUtil.getAnimalDef(ButcheringUtil.getCarcassName(target.object))
        local species=AnimalDefinitions.getDef(target.object:getAnimalType())
        if data.parts~=true or data.skeleton or not def or not species
            or not species:getBreedByName(target.object:getBreed()) then return end
        return {input=knife,noSkeleton=not not def.noSkeleton}
    end
    if target.effect=='bleed' or target.effect=='gather' then
        local blood=data.BloodQty
        if type(blood)~='number' or blood<=0 then return end
        if target.effect=='bleed' then
            if action.bucket or target.hook:isRemovingBlood() then return end
            return {input=knife,blood=blood}
        end
        local vessel=selectedVessel(target)
        if not vessel or action.bucket~=vessel then return end
        local fluid=vessel:getFluidContainer()
        if not fluid or fluid:isFull() then return end
        if not isClient() and not isServer() then action[trackedGather]=true end
        return {input=knife,blood=blood,collected=fluid:getSpecificFluidAmount(Fluid.AnimalBlood)}
    end
    if target.effect=='leather' and not data.leather
        or target.effect=='head' and data.headless
        or target.effect=='meat' and not data.parts then return end
    return {input=knife}
end
local function paid(action,target,snapshot)
    if not target.binding.current() or not matchesBody(action,target) or not root(target) then return false end
    local data=target.object:getModData()
    if target.effect=='ground' then
        if snapshot.noSkeleton then
            return target.object:getStaticMovingObjectIndex()<0
        end
        return target.object:getSquare()==target.square and target.object:getStaticMovingObjectIndex()>=0
            and data.parts==nil and data.skeleton=='true'
    end
    -- Final extraction can remove the animal from the hook and reset the UI.
    -- Keep the admitted body's exact reference; a replacement hook animal
    -- cannot pay this extraction, and no UI replica is an input substitute.
    local current=target.hook:getAnimal()
    if current~=nil and current~=target.object then return false end
    if target.effect=='bleed' then
        return present(target) and (target.hook:isRemovingBlood()
            or type(data.BloodQty)=='number' and data.BloodQty<snapshot.blood)
    end
    if target.effect=='gather' then
        local vessel=selectedVessel(target)
        local fluid=vessel and vessel:getFluidContainer()
        return present(target) and fluid and type(data.BloodQty)=='number' and data.BloodQty<snapshot.blood
            and fluid:getSpecificFluidAmount(Fluid.AnimalBlood)>snapshot.collected
    end
    if target.effect=='leather' then return data.leather==nil and data.skinned==true end
    if target.effect=='head' then return data.head==nil and data.headless==true end
    return data.parts==nil and data.BloodQty==0
end
local function invoke(binding,actor,body,knife,ui,...)
    local scrap=Toolkit.ActionQueueWorldScrap
    if not actor or not body or not knife or not scrap or not binding.current()
        or not Toolkit.Settings.automaticRestoration(actor) then return binding.callback(...) end
    local square=ui and ui.hook and ui.hook:getSquare() or body:getSquare()
    if not square then return binding.callback(...) end
    local target={actor=actor,inventory=actor:getInventory(),object=body,square=square,
        input={item=knife,id=knife:getID(),kind=knife:getFullType()},effect=binding.effect,
        ui=ui,hook=ui and ui.hook}
    if binding.effect=='gather' then
        local _,vessel=...
        if not vessel or vessel:getContainer()~=target.inventory then return binding.callback(...) end
        target.vessel={item=vessel,id=vessel:getID(),kind=vessel:getFullType()}
    end
    return scrap.animal(binding.callback,actor,target,binding,...)
end
local function bridgeOriginal(candidate)
    local bridge=Toolkit.ActionQueueAnimals
    if bridge and Proof.closure(bridge.original,'ActionQueueAnimals.lua') then return bridge.original(candidate) end
end
-- The stock SP gather body signals the final paid dose by calling stop from
-- updateBucket. Only that synchronous call can settle the knife and its tail.
local payingGather
local function gatherPayment(updateBucket,action,...)
    if not action[trackedGather] then return updateBucket(action,...) end
    local previous=payingGather
    local vessel=action.bucket
    local fluid=vessel and vessel:getFluidContainer()
    payingGather=fluid and {action=action,fluid=fluid,amount=fluid:getSpecificFluidAmount(Fluid.AnimalBlood),
        blood=action.body:getModData().BloodQty} or nil
    local ok,result=pcall(updateBucket,action,...)
    payingGather=previous
    if not ok then error(result,0) end
    return result
end
local function normalGatherStop(action,target,snapshot,queue)
    local actor=target.actor
    local dose=payingGather
    return dose and dose.action==action and not isClient() and not isServer() and snapshot
        and type(dose.blood)=='number' and type(target.object:getModData().BloodQty)=='number'
        and target.object:getModData().BloodQty<dose.blood
        and dose.fluid:getSpecificFluidAmount(Fluid.AnimalBlood)>dose.amount
        and not actor:pressedCancelAction() and not actor:isPlayerMoving() and not actor:pressedMovement(false)
        and queue.current==action and queue.queue[1]==action and action.action and action.action:getTable()==action
        and (target.object:getModData().BloodQty==0 or action.bucket==nil)
        and paid(action,target,snapshot)
end
local function bind(owner,method,profile,source)
    if bindings[method] then return end
    local selected=Proof.own(owner,method)
    local callback=method=='onButcherAnimal' and bridgeOriginal(selected) or selected
    callback=callback or selected
    local class=_G[profile[1]]
    if not class or not Proof.closure(callback,source)
        or not Proof.matches('media/lua/shared/TimedActions/Animals/'..profile[1]..'.lua',profile[2],nil,true) then return end
    local methods={'new','isValid','waitToStart','update','start','stop','perform','complete','getDuration'}
    local effect=profile[3]
    if effect=='gather' then
        for _,key in ipairs({'forceStop','animEvent','updateBucket'}) do methods[#methods+1]=key end
        if not Proof.matches('media/lua/shared/TimedActions/Animals/ISCutAnimalOnHook.lua',profiles.onBleedAnimal[2],nil,true)
            then return end
    elseif effect~='bleed' then methods[#methods+1]='stopSound' end
    if effect~='ground' then
        methods[#methods+1]='serverStart';methods[#methods+1]='serverStop'
        if effect=='head' or effect=='leather' then methods[#methods+1]='updateCorpse' end
    else methods[#methods+1]='isLargeAnimal' end
    local meatDelegate
    if effect=='meat' and not Proof.closure(class.complete,profile[1]..'.lua') then
        meatDelegate=require('PZSurvivorToolkit/ActionQueueAnimalMeatDelegate').capture(class)
        if not meatDelegate then return end
    end
    for _,key in ipairs(methods) do
        if not (key=='complete' and meatDelegate) and not Proof.closure(class[key],profile[1]..'.lua') then return end
    end
    local binding={callback=callback,class=class,body=profile[1],effect=profile[3],methods=methods,
        preparation=preparation,matchesBody=matchesBody,observeStarted=observeStarted,paid=paid}
    local stockUpdateBucket
    if effect=='gather' and not isClient() and not isServer() then
        stockUpdateBucket=class.updateBucket
        class.updateBucket=function(action,...) return gatherPayment(stockUpdateBucket,action,...) end
        binding.normalStop=normalGatherStop
    end
    local wrapper
    if profile[3]=='ground' then
        wrapper=function(body,actor,knife,...) return invoke(binding,actor,body,knife,nil,body,actor,knife,...) end
    else
        wrapper=function(ui,...) return invoke(binding,ui.chr,ui.animal3D,ui.knife,ui,ui,...) end
    end
    local utilityMethods={'butcherAnimalFromGround','getAnimalDef','getCarcassName','getAllPartsDef',
        'getHead','getSkull','getLeather','addAnimalPart','getAnimalBones','updateCorpseDatas',
        'isHookUsingSameCharacter','setUsingPlayerForHook'}
    local watched={
        {owner=_G,keys={'P4TidyUpMeister','AnimalContextMenu','ISButcherHookUI',profile[1],
            'ISWorldObjectContextMenu','ButcheringUtil','AnimalDefinitions','AnimalPartsDefinitions','ItemTag'}},
        {owner=Toolkit,keys={'ActionQueueAnimals','ActionQueueAnimalRestoration'}},
        {owner=ISWorldObjectContextMenu,keys={'equip','transferIfNeeded'}},
        {owner=ButcheringUtil,keys=utilityMethods},{owner=AnimalDefinitions,keys={'getDef'}},
        {owner=class,keys=methods},{owner=luautils,keys={'walkAdj'}},
    }
    if effect=='gather' then
        for _,name in ipairs({'ISCutAnimalOnHook','Fluid','FluidType'}) do
            table.insert(watched[1].keys,name)
        end
        watched[#watched+1]={owner=ISCutAnimalOnHook,keys={'new','start','stop','perform','complete','isValid','getDuration'}}
    end
    local watch=Proof.captureBindings(watched)
    if not watch then
        if stockUpdateBucket then class.updateBucket=stockUpdateBucket end
        return
    end
    binding.current=function()
        return watch() and (not meatDelegate or meatDelegate()) and (owner[method]==wrapper
            or profile[3]=='ground' and bridgeOriginal(owner[method])==callback)
    end
    binding.wrapper=wrapper
    bindings[method]=binding
    -- The known queue bridge dispatches after its deferred tool selection.
    if callback==selected then owner[method]=wrapper end
end
function Animal.install()
    if P4TidyUpMeister or getActivatedMods():contains('P4TidyUpMeister')
        or not AnimalContextMenu or not ISWorldObjectContextMenu or not ButcheringUtil or not AnimalDefinitions
        or not Toolkit.ActionQueueRestoration.prepareOwnHandIntent()
        or not Proof.matches('media/lua/client/ISUI/Animal/ISAnimalContextMenu.lua',767223807,nil,true)
        or not Proof.matches('media/lua/shared/Definitions/animal/ButcheringUtil.lua',3798452904,nil,true)
        or not Proof.matches('media/lua/client/ISUI/ISWorldObjectContextMenu.lua',3294329449,nil,true)
        or not Proof.closure(ISWorldObjectContextMenu.equip,'ISWorldObjectContextMenu.lua')
        or not Proof.closure(ISWorldObjectContextMenu.transferIfNeeded,'ISWorldObjectContextMenu.lua') then return end
    bind(AnimalContextMenu,'onButcherAnimal',profiles.onButcherAnimal,'ISAnimalContextMenu.lua')
    if ISButcherHookUI and Proof.matches('media/lua/client/ISUI/Animal/ISButcherHookUI.lua',1125701282,nil,true) then
        for method,profile in pairs(profiles) do
            if method~='onButcherAnimal' then bind(ISButcherHookUI,method,profile,'ISButcherHookUI.lua') end
        end
    end
    return bindings.onButcherAnimal~=nil
end
function Animal.original(method,candidate)
    local binding=bindings[method]
    if binding and binding.wrapper==candidate and binding.current() then return binding.callback end
end
function Animal.butcher(callback,body,actor,knife)
    if not bindings.onButcherAnimal then Animal.install() end
    local binding=bindings.onButcherAnimal
    if binding and binding.callback==callback and binding.current() then
        return invoke(binding,actor,body,knife,nil,body,actor,knife)
    end
    return callback(body,actor,knife)
end
Events.OnGameStart.Add(Animal.install)
return Animal
