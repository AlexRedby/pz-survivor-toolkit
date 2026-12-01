-- Native menus own target selection and world effects. Only their observed
-- tool preparation enters the shared equipment/loan restoration pipeline.
local Toolkit = PZSurvivorToolkit
local Proof = require 'PZSurvivorToolkit/SourceProof'
local Ground = {}
Toolkit.ActionQueueGroundActions = Ground
local bindings = {}
local profiles = {
    onFillGrave = {'ISFillGrave', 500650589, 'grave'},
    onRemoveGroundCoverItemStump = {'ISPickAxeGroundCoverItem', 2255455180, 'cover'},
    onRemoveGroundCoverItemPickAxe = {'ISPickAxeGroundCoverItem', 2255455180, 'cover'},
    onRemoveGroundCoverItemHammerOrPickAxe = {'ISPickAxeGroundCoverItem', 2255455180, 'cover'},
}
local function choose(target, item)
    if not item or not instanceof(item,'InventoryItem') then return false end
    local saved=target.input
    if saved then
        return item:getID()==saved.id and item:getFullType()==saved.kind
            and (isClient() or item==saved.item)
    end
    target.input={item=item,id=item:getID(),kind=item:getFullType()}
    return true
end
local function preparation(action,target)
    local kind=action.Type
    if kind=='ISWalkToTimedAction' or kind=='ISPathFindAction' or kind=='ISQueueActionsAction' then return 'ignore' end
    if kind~='ISInventoryTransferAction' and kind~='ISEquipWeaponAction' then return end
    if not choose(target,action.item) then return end
    if kind=='ISInventoryTransferAction' then
        local policy=Toolkit.ActionQueuePolicy
        if action.destContainer~=target.inventory or not policy.isOrdinaryTransfer(action)
            or not policy.isCarriedContainer(action.srcContainer,target.actor) then return end
    elseif not action.primary or not action.twoHands or action.fromHotbar or action.alwaysTurnOn then return end
    return 'gear'
end
local function matchesBody(action,target)
    if target.effect=='grave' then
        return action.graves==target.object and choose(target,action.item)
    end
    -- The stock constructor reads primary before queued equip executes. Its
    -- validity checks the actual primary, not the captured pickAxe field.
    return action.item==target.object and action.objectType==target.object:getProperty('CustomName')
        and (target.input~=nil or choose(target,target.actor:getPrimaryHandItem()))
end
local function present(target)
    return target.object:getSquare()==target.square and target.object:getObjectIndex()>=0
        and getCell():getGridSquare(target.square:getX(),target.square:getY(),target.square:getZ())==target.square
end
local function graveHalf(square)
    if not square then return end
    local objects=square:getSpecialObjects()
    for i=0,objects:size()-1 do
        local object=objects:get(i)
        if object:getName()=='EmptyGraves' then return object end
    end
end
local function observeStarted(action,target)
    local saved=target.input
    local item=saved and target.inventory:getItemById(saved.id)
    if not choose(target,item) or item:getContainer()~=target.inventory
        or target.actor:getPrimaryHandItem()~=item or not present(target) then return end
    if target.effect=='cover' then
        if not action:predicatePickAxe(item) then return end
        return {input=item}
    end
    if target.actor:getSecondaryHandItem()~=item then return end
    local square,grave=target.square,target.object
    local direction=grave:getModData().spriteType=='sprite1' and -1 or 1
    local other=getCell():getGridSquare(square:getX()+(grave:getNorth() and 0 or direction),
        square:getY()+(grave:getNorth() and direction or 0),square:getZ())
    local second=graveHalf(other)
    if graveHalf(square)~=grave or not second or grave:getModData().filled or second:getModData().filled then return end
    return {input=item,second=second,secondSquare=other,
        sprite=grave:getSprite():getName(),secondSprite=second:getSprite():getName()}
end
local function paid(action,target,snapshot,outcome)
    if isClient() and outcome~='completed' then return false end
    local item=target.inventory:getItemById(target.input.id)
    if not choose(target,item) or item:getContainer()~=target.inventory then return false end
    if target.effect=='cover' then
        return action.item==target.object and target.object:getObjectIndex()==-1
            and not target.square:getObjects():contains(target.object)
    end
    local grave,second=target.object,snapshot.second
    return present(target) and graveHalf(snapshot.secondSquare)==second
        and grave:getModData().filled==true and second:getModData().filled==true
        and grave:getSprite():getName()~=snapshot.sprite and second:getSprite():getName()~=snapshot.secondSprite
end
local function bind(menu,method,profile)
    if bindings[method] then return end
    local callback,class=Proof.own(menu,method),_G[profile[1]]
    if not class or not Proof.closure(callback,'ISWorldObjectContextMenu.lua')
        or not Proof.matches('media/lua/shared/TimedActions/'..profile[1]..'.lua',profile[2],nil,true) then return end
    local methods={'new','isValid','start','stop','perform','complete'}
    if profile[3]=='cover' then methods[#methods+1]='predicatePickAxe' end
    for _,key in ipairs(methods) do if not Proof.closure(class[key],profile[1]..'.lua') then return end end
    local binding={callback=callback,class=class,body=profile[1],methods=methods,
        preparation=preparation,matchesBody=matchesBody,observeStarted=observeStarted,paid=paid}
    local wrapper=function(first,player,third,...)
        local actor,object=getSpecificPlayer(player),profile[3]=='grave' and first or third
        local scrap=Toolkit.ActionQueueWorldScrap
        if not actor or not object or not object:getSquare() or not scrap or not binding.current() then
            return callback(first,player,third,...)
        end
        local target={actor=actor,inventory=actor:getInventory(),object=object,square=object:getSquare(),effect=profile[3]}
        if profile[3]=='grave' and not choose(target,third) then return callback(first,player,third,...) end
        return scrap.groundAction(callback,actor,target,binding,first,player,third,...)
    end
    local watch=Proof.captureBindings({{owner=_G,keys={'ISWorldObjectContextMenu',profile[1],'getCell','getSpecificPlayer'}},
        {owner=menu,keys={'equip','transferIfNeeded'}},
        {owner=ISInventoryPaneContextMenu,keys={'equipWeapon','transferIfNeeded'}},{owner=class,keys=methods}})
    if not watch then return end
    binding.current=function() return menu[method]==wrapper and watch() end
    bindings[method]=binding
    menu[method]=wrapper
end
function Ground.install()
    if P4TidyUpMeister or getActivatedMods():contains('P4TidyUpMeister') then return end
    local menu=ISWorldObjectContextMenu
    if not menu or not Toolkit.ActionQueueRestoration.prepareOwnHandIntent()
        or not Proof.matches('media/lua/client/ISUI/ISWorldObjectContextMenu.lua',3294329449,nil,true)
        or not Proof.closure(menu.equip,'ISWorldObjectContextMenu.lua')
        or not Proof.closure(menu.transferIfNeeded,'ISWorldObjectContextMenu.lua')
        or not Proof.closure(ISInventoryPaneContextMenu.equipWeapon,'ISInventoryPaneContextMenu.lua') then return end
    for method,profile in pairs(profiles) do bind(menu,method,profile) end
end
Events.OnGameStart.Add(Ground.install)
return Ground
