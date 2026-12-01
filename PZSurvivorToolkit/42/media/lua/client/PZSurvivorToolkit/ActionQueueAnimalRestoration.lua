-- Observe knives selected by stock butchery producers. Native bodies retain
-- their yields, duration and cancellation; Settlement owns earned restoration.
local Toolkit=PZSurvivorToolkit
local Proof=require 'PZSurvivorToolkit/SourceProof'
local Animal={}
Toolkit.ActionQueueAnimalRestoration=Animal
local bindings={}
local profiles={
    onButcherAnimal={'ISButcherAnimal',2471846387,'ground'},
    onRemoveLeather={'ISRemoveLeatherFromAnimal',3806359305,'leather'},
    onRemoveHead={'ISRemoveHeadFromAnimal',337905824,'head'},
    onRemoveMeat={'ISRemoveMeatFromAnimal',1825732104,'meat'},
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
local function preparation(action,target)
    local kind=action.Type
    if kind=='ISWalkToTimedAction' or kind=='ISPathFindAction' or kind=='ISQueueActionsAction' then return 'ignore' end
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
    return scrap.animal(binding.callback,actor,target,binding,...)
end
local function bridgeOriginal(candidate)
    local bridge=Toolkit.ActionQueueAnimals
    if bridge and Proof.closure(bridge.original,'ActionQueueAnimals.lua') then return bridge.original(candidate) end
end
local function bind(owner,method,profile,source)
    if bindings[method] then return end
    local selected=Proof.own(owner,method)
    local callback=method=='onButcherAnimal' and bridgeOriginal(selected) or selected
    callback=callback or selected
    local class=_G[profile[1]]
    if not class or not Proof.closure(callback,source)
        or not Proof.matches('media/lua/shared/TimedActions/Animals/'..profile[1]..'.lua',profile[2],nil,true) then return end
    local methods={'new','isValid','waitToStart','update','start','stop','perform','complete','getDuration','stopSound'}
    if profile[3]~='ground' then
        methods[#methods+1]='serverStart';methods[#methods+1]='serverStop'
        if profile[3]~='meat' then methods[#methods+1]='updateCorpse' end
    else methods[#methods+1]='isLargeAnimal' end
    for _,key in ipairs(methods) do if not Proof.closure(class[key],profile[1]..'.lua') then return end end
    local binding={callback=callback,class=class,body=profile[1],effect=profile[3],methods=methods,
        preparation=preparation,matchesBody=matchesBody,observeStarted=observeStarted,paid=paid}
    local wrapper
    if profile[3]=='ground' then
        wrapper=function(body,actor,knife,...) return invoke(binding,actor,body,knife,nil,body,actor,knife,...) end
    else
        wrapper=function(ui,...) return invoke(binding,ui.chr,ui.animal3D,ui.knife,ui,ui,...) end
    end
    local utilityMethods={'butcherAnimalFromGround','getAnimalDef','getCarcassName','getAllPartsDef',
        'getHead','getSkull','getLeather','addAnimalPart','getAnimalBones','updateCorpseDatas',
        'isHookUsingSameCharacter','setUsingPlayerForHook'}
    local watch=Proof.captureBindings({
        {owner=_G,keys={'P4TidyUpMeister','AnimalContextMenu','ISButcherHookUI',profile[1],
            'ISWorldObjectContextMenu','ButcheringUtil','AnimalDefinitions','AnimalPartsDefinitions','ItemTag'}},
        {owner=Toolkit,keys={'ActionQueueAnimals','ActionQueueAnimalRestoration'}},
        {owner=ISWorldObjectContextMenu,keys={'equip','transferIfNeeded'}},
        {owner=ButcheringUtil,keys=utilityMethods},{owner=AnimalDefinitions,keys={'getDef'}},
        {owner=class,keys=methods},{owner=luautils,keys={'walkAdj'}},
    })
    if not watch then return end
    binding.current=function()
        return watch() and (owner[method]==wrapper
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
