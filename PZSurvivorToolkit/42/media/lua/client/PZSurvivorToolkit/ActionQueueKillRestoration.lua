-- Stock slaughter owns the animal and its death. Restore only the exact
-- selected pocket weapon after native completion and an observed dead target.
local Toolkit=PZSurvivorToolkit
local Proof=require 'PZSurvivorToolkit/SourceProof'
local Kill={}
Toolkit.ActionQueueKillRestoration=Kill
local installed
local methods={'new','isValid','waitToStart','update','start','stop','perform','complete','kill','canKillAnimal','getDuration'}
local function root(target)
    local saved=target.input
    if not saved then return end
    local item=target.inventory:getItemById(saved.id)
    if item and item:getID()==saved.id and item:getFullType()==saved.kind
        and (isClient() or item==saved.item) and item:getContainer()==target.inventory then return item end
end
local function matchesBody(action,target)
    local class=target.binding.class
    if action.character~=target.actor or action.animal~=target.object or action.weapon~=nil
        or action.Type~='ISKillAnimal' or getmetatable(action)~=class
        or action.onStartFunc or action.onCompleteFunc or action.onCancelFunc then return false end
    for _,key in ipairs(methods)do if action[key]~=class[key] then return false end end
    return true
end
local function preparation(action,target)
    local kind=action.Type
    if kind=='ISWalkToTimedAction' or kind=='ISPathFindAction' or kind=='ISQueueActionsAction' then return 'ignore' end
    if kind~='ISEquipWeaponAction' or action.primary~=true or action.fromHotbar or action.alwaysTurnOn then return end
    local item=action.item
    if not item or item:getContainer()~=target.inventory or item:isBroken() or not item:hasTag(ItemTag.KILL_ANIMAL)
        or (action.twoHands==true)~=(item:isTwoHandWeapon()==true) then return end
    if target.input then
        if item~=root(target) or (action.twoHands==true)~=target.twoHands then return end
    else
        -- Observe the stock producer's actual selection instead of scanning
        -- pockets again. Generic admission also authenticates this equip body.
        target.input={item=item,id=item:getID(),kind=item:getFullType()}
        target.twoHands=action.twoHands==true
    end
    return 'gear'
end
local function grip(target)
    local item=root(target)
    return item and target.actor:getPrimaryHandItem()==item
        and (not target.twoHands or target.actor:getSecondaryHandItem()==item)
end
local function observeStarted(action,target)
    if target.startObserved then return end
    target.startObserved=true
    local animal=target.object
    local item=root(target)
    if not item or item:isBroken() or not item:hasTag(ItemTag.KILL_ANIMAL)
        or not grip(target) or not matchesBody(action,target)
        or animal:getHealth()<=0 or not action:isValid() then return end
    local square=animal:getSquare()
    if not square then return end
    if not animal:isExistInTheWorld() then
        -- Native presence checks only movingObjects. A prepared animal can
        -- instead remain in its own square's animal list; inspect that exact
        -- identity once at Started, never as completion/payment evidence.
        local animals=square:getAnimals()
        if not animals or not animals:contains(animal) then return end
    end
    return {input=item}
end
local function paid(action,target,snapshot)
    if not target.binding.current() or not matchesBody(action,target) or not grip(target) then return false,true end
    -- Host may remove its live replica before Done. Absence, a new corpse, or
    -- another animal never authenticates this result: the admitted reference
    -- itself must carry the dead state. The shared owner also requires Done.
    return target.object:getHealth()<=0,not isClient()
end
function Kill.install()
    if installed then return true end
    local owner,class=AnimalContextMenu,ISKillAnimal
    if not owner or not class or not ISWorldObjectContextMenu
        or P4TidyUpMeister or getActivatedMods():contains('P4TidyUpMeister')
        or not Toolkit.ActionQueueRestoration.prepareOwnHandIntent() then return end
    local callback=Proof.own(owner,'onKillAnimalConfirm')
    if not Proof.closure(callback,'ISAnimalContextMenu.lua')
        or not Proof.matches('media/lua/client/ISUI/Animal/ISAnimalContextMenu.lua',767223807,nil,true)
        or not Proof.matches('media/lua/shared/TimedActions/Animals/ISKillAnimal.lua',3892989302,nil,true)
        or not Proof.matches('media/lua/client/ISUI/ISWorldObjectContextMenu.lua',3294329449,nil,true)
        or not Proof.closure(ISWorldObjectContextMenu.equip,'ISWorldObjectContextMenu.lua')
        or not Proof.closure(ISWorldObjectContextMenu.transferIfNeeded,'ISWorldObjectContextMenu.lua') then return end
    for _,key in ipairs(methods)do if not Proof.closure(class[key],'ISKillAnimal.lua') then return end end
    local binding={callback=callback,class=class,body='ISKillAnimal',effect='kill',methods=methods,
        matchesBody=matchesBody,preparation=preparation,observeStarted=observeStarted,paid=paid}
    local wrapper=function(self,button,...)
        local modal=button and button.parent
        local actor,animal=modal and modal.playerObj,modal and modal.animal
        local scrap=Toolkit.ActionQueueWorldScrap
        if not button or button.internal~='YES' or not actor or not animal or not instanceof(animal,'IsoAnimal')
            or animal:canBeKilledWithoutWeapon() or not scrap or not scrap.animalCare
            or not binding.current() or not Toolkit.Settings.automaticRestoration(actor) then return callback(self,button,...)end
        -- The unchanged callback selects the first root nonbroken tag match.
        -- No emitted equip means no hand debt, including an already held tool.
        local target={actor=actor,inventory=actor:getInventory(),object=animal,effect='kill'}
        return scrap.animalCare(callback,actor,target,binding,self,button,...)
    end
    local watch=Proof.captureBindings({{owner=_G,keys={'AnimalContextMenu','ISKillAnimal','ISWorldObjectContextMenu','ItemTag','P4TidyUpMeister'}},
        {owner=class,keys=methods},{owner=ISWorldObjectContextMenu,keys={'equip','transferIfNeeded'}}})
    if not watch then return end
    binding.current=function()
        return owner.onKillAnimalConfirm==wrapper and watch() and not P4TidyUpMeister
            and not getActivatedMods():contains('P4TidyUpMeister')
    end
    owner.onKillAnimalConfirm=wrapper;installed=binding
    return true
end
return Kill
