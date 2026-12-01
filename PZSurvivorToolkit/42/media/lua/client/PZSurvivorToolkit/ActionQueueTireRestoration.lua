-- Observe the stock pump preparation and exact pressure result. The native
-- producer/body retain their pressure, duration and cancellation semantics.
local Toolkit=PZSurvivorToolkit
local Proof=require 'PZSurvivorToolkit/SourceProof'
local Tire={}
Toolkit.ActionQueueTireRestoration=Tire
local installed

local function choose(target,item)
    if not item or item:getFullType()~='Base.TirePump' then return false end
    if target.pump then return item:getID()==target.id and (isClient() or item==target.pump) end
    target.pump=item
    target.id=item:getID()
    return true
end

local function preparation(action,target)
    if action.Type=='ISPathFindAction' or action.Type=='ISQueueActionsAction' then return 'ignore' end
    if action.Type~='ISInventoryTransferAction' and action.Type~='ISEquipWeaponAction'
        or not choose(target,action.item) then return end
    if action.Type=='ISInventoryTransferAction' then
        local policy=Toolkit.ActionQueuePolicy
        if action.destContainer~=target.actor:getInventory() or not policy.isOrdinaryTransfer(action)
            or not policy.isCarriedContainer(action.srcContainer,target.actor) then return end
    elseif action.primary~=true or action.twoHands or action.fromHotbar or action.alwaysTurnOn then return end
    return 'gear'
end

local function mounted(target)
    return target.object:getVehicle()==target.vehicle
        and target.vehicle:getPartById(target.partId)==target.object
        and target.object:getInventoryItem()==target.tire
end

local function matchesBody(action,target)
    if action.character~=target.actor or action.part~=target.object or action.vehicle~=target.vehicle
        or not choose(target,action.item) then return false end
    if not target.body then
        -- The authenticated stock producer constructed this body. Bind its
        -- chosen pressure instead of duplicating the menu's target rule.
        target.body,target.start,target.pressure=action,action.psiStart,action.psiTarget
    end
    return action==target.body and action.psiStart==target.start and action.psiTarget==target.pressure
end

local function currentPump(target)
    local root=target.actor:getInventory()
    local item=target.id and root:getItemById(target.id)
    if item and item:getFullType()=='Base.TirePump' and item:getContainer()==root
        and (isClient() or item==target.pump) then return item end
end

local function observeStarted(action,target)
    local item=currentPump(target)
    if item and target.actor:getPrimaryHandItem()==item and mounted(target)
        and matchesBody(action,target) then return {item=item} end
end

local function paid(action,target,snapshot)
    return target.binding.current() and matchesBody(action,target) and mounted(target)
        and currentPump(target)~=nil
        and target.object:getContainerContentAmount()==target.pressure
end

function Tire.install()
    if installed then return true end
    local menu,class,world=ISVehiclePartMenu,ISInflateTire,ISWorldObjectContextMenu
    if P4TidyUpMeister or getActivatedMods():contains('P4TidyUpMeister')
        or not menu or not class or not world or not Toolkit.ActionQueueRestoration.prepareOwnHandIntent() then return end
    local callback=Proof.own(menu,'onInflateTire')
    if not Proof.closure(callback,'ISVehiclePartMenu.lua')
        or not Proof.matches('media/lua/client/Vehicles/ISUI/ISVehiclePartMenu.lua',1482031535,nil,true)
        or not Proof.matches('media/lua/shared/Vehicles/TimedActions/ISInflateTire.lua',1937308995,nil,true)
        or not Proof.matches('media/lua/client/ISUI/ISWorldObjectContextMenu.lua',3294329449,nil,true)
        or not Proof.closure(world.equip,'ISWorldObjectContextMenu.lua')
        or not Proof.closure(world.transferIfNeeded,'ISWorldObjectContextMenu.lua') then return end
    local methods={'new','isValid','start','update','stop','perform','complete','getDuration'}
    for _,key in ipairs(methods) do if not Proof.closure(class[key],'ISInflateTire.lua') then return end end
    local binding={callback=callback,class=class,body='ISInflateTire',methods=methods,
        preparation=preparation,matchesBody=matchesBody,observeStarted=observeStarted,paid=paid}
    local wrapper
    wrapper=function(actor,part,...)
        local scrap=Toolkit.ActionQueueWorldScrap
        if not scrap or not actor or not part or not binding.current()
            or not Toolkit.Settings.automaticRestoration(actor) then return callback(actor,part,...) end
        local tire=part:getInventoryItem()
        if not tire then return callback(actor,part,...) end
        local target={actor=actor,object=part,vehicle=part:getVehicle(),partId=part:getId(),tire=tire}
        return scrap.tire(callback,actor,target,binding,actor,part,...)
    end
    menu.onInflateTire=wrapper
    local watch=Proof.captureBindings({
        {owner=_G,keys={'P4TidyUpMeister','ISVehiclePartMenu','ISInflateTire','ISWorldObjectContextMenu'}},
        {owner=menu,keys={'onInflateTire'}},{owner=world,keys={'equip','transferIfNeeded'}},
        {owner=class,keys=methods},
    })
    binding.current=function() return menu.onInflateTire==wrapper and watch and watch() end
    if not watch then menu.onInflateTire=callback;return end
    installed=true
    return true
end

Events.OnGameStart.Add(Tire.install)
return Tire
