-- The stock conversion borrows two temporary grips and consumes only the scrap.
local Toolkit = PZSurvivorToolkit
local Proof = require 'PZSurvivorToolkit/SourceProof'
local Lamp = {}
local installed

local function reference(item)
    return {item=item, id=item:getID(), kind=item:getFullType(), source=item:getContainer()}
end

local function same(item, expected)
    return item and item:getID()==expected.id and item:getFullType()==expected.kind
        and (isClient() or item==expected.item)
end

local function rootItem(target, expected)
    local item=target.root:getItemById(expected.id)
    if same(item,expected) and item:getContainer()==target.root then return item end
end

local function preparation(action,target)
    if action.Type=='ISWalkToTimedAction' or action.Type=='ISPathFindAction'
        or action.Type=='ISQueueActionsAction' and Toolkit.ActionQueueOperations.isCommand(action) then return 'ignore' end
    local primary=same(action.item,target.driver)
    local selected=primary and target.driver or same(action.item,target.scrap) and target.scrap
    if not selected then return end
    if action.Type=='ISInventoryTransferAction' then
        if action.srcContainer==selected.source and action.destContainer==target.root then return 'gear' end
    elseif action.Type=='ISEquipWeaponAction' and action.primary==(selected==target.driver)
        and not action.twoHands and not action.fromHotbar and not action.alwaysTurnOn then
        return 'gear'
    end
end

local function selectedLamp(target)
    local lamp,square=target.object,target.square
    local index=lamp:getObjectIndex()
    return index>=0 and lamp:getSquare()==square and square:getObjects():get(index)==lamp
        and getCell():getGridSquare(square:getX(),square:getY(),square:getZ())==square
        and lamp:getCanBeModified()
end

local function matchesBody(action,target)
    return action.character==target.actor and action.mode=='ModifyLamp'
        and action.lightswitch==target.object and same(action.item,target.scrap)
end

local function funded(action,target)
    local driver,scrap=rootItem(target,target.driver),rootItem(target,target.scrap)
    return matchesBody(action,target) and selectedLamp(target) and not target.object:getUseBattery()
        and driver and not driver:isBroken() and scrap and target.actor:getPrimaryHandItem()==driver
        and target.actor:getSecondaryHandItem()==scrap
        and target.actor:getPerkLevel(Perks.Electricity)>=ISLightActions.perkLevel
end

local function observeStarted(action,target)
    if funded(action,target) then return {} end
end

local function observeCompleting(action,target,snapshot)
    snapshot.completing=funded(action,target)==true
end

local function converted(action,target)
    return matchesBody(action,target) and selectedLamp(target) and target.object:getUseBattery()
        and rootItem(target,target.driver) and not target.root:getItemWithIDRecursiv(target.scrap.id)
        and not same(target.actor:getPrimaryHandItem(),target.scrap)
        and not same(target.actor:getSecondaryHandItem(),target.scrap)
end

local function observeCompleted(action,target,snapshot,succeeded)
    if succeeded==true and snapshot.completing and converted(action,target) then snapshot.spent=target.scrap end
end

local function paid(action,target,snapshot,outcome)
    if not isClient() then return snapshot.spent==target.scrap,true end
    if outcome=='completed' and converted(action,target) then
        snapshot.spent=target.scrap
        return true,true
    end
    return false,false
end

function Lamp.install()
    if installed then return true end
    local menu,class=ISWorldObjectContextMenu,ISLightActions
    if not menu or not class or P4TidyUpMeister or getActivatedMods():contains('P4TidyUpMeister')
        or not Toolkit.ActionQueueRestoration.prepareOwnHandIntent() then return end
    local callback=Proof.own(menu,'onLightModify')
    if not Proof.closure(callback,'ISWorldObjectContextMenu.lua')
        or not Proof.closure(menu.equip,'ISWorldObjectContextMenu.lua')
        or not Proof.closure(menu.transferIfNeeded,'ISWorldObjectContextMenu.lua')
        or not Proof.matches('media/lua/client/ISUI/ISWorldObjectContextMenu.lua',3294329449,nil,true)
        or not Proof.matches('media/lua/shared/TimedActions/ISLightActions.lua',2565982779,nil,true) then return end
    local methods={'new','isValid','perform','complete','getDuration','isValidModifyLamp','completeModifyLamp'}
    for _,name in ipairs(methods) do
        if not Proof.closure(class[name],'ISLightActions.lua') then return end
    end
    local binding={callback=callback,class=class,body='ISLightActions',methods=methods,
        preparation=preparation,matchesBody=matchesBody,observeStarted=observeStarted,
        observeCompleting=observeCompleting,observeCompleted=observeCompleted,paid=paid}
    local wrapper,watch
    wrapper=function(objects,lamp,player,scrapItem)
        local actor,restoration=getSpecificPlayer(player),Toolkit.ActionQueueWorldScrap
        if not actor or not restoration or not lamp or not instanceof(lamp,'IsoLightSwitch')
            or not binding.current() or not Toolkit.Settings.automaticRestoration(actor) then
            return callback(objects,lamp,player,scrapItem)
        end
        local square,root=lamp:getSquare(),actor:getInventory()
        local driver=root:getFirstTagEvalRecurse(ItemTag.SCREWDRIVER,function(item) return not item:isBroken() end)
        local scrap=root:getFirstTypeRecurse('ElectronicsScrap')
        if not square or not driver or not scrap or not driver:getContainer() or not scrap:getContainer()
            or scrap:getFullType()~='Base.ElectronicsScrap' then return callback(objects,lamp,player,scrapItem) end
        local target={actor=actor,root=root,object=lamp,square=square,driver=reference(driver),scrap=reference(scrap)}
        if not selectedLamp(target) or lamp:getUseBattery() then return callback(objects,lamp,player,scrapItem) end
        return restoration.lamp(callback,actor,target,binding,objects,lamp,player,scrapItem)
    end
    menu.onLightModify=wrapper
    local keys={'perkLevel'}
    for _,name in ipairs(methods) do keys[#keys+1]=name end
    watch=Proof.captureBindings({
        {owner=_G,keys={'ISLightActions','ISWorldObjectContextMenu','P4TidyUpMeister','getCell','Perks'}},
        {owner=menu,keys={'onLightModify','equip','transferIfNeeded'}},{owner=class,keys=keys},
    })
    if not watch then menu.onLightModify=callback;return end
    binding.current=function() return menu.onLightModify==wrapper and watch() end
    installed=true
    return true
end

return Lamp
