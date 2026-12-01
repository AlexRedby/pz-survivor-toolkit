-- Observe stock mechanics preparation and its paid result. The selected part
-- belongs to the native body; only the tools it actually borrowed are loans.
local Toolkit=PZSurvivorToolkit
local Proof=require 'PZSurvivorToolkit/SourceProof'
local Parts={}
Toolkit.ActionQueueVehicleParts=Parts
local installed
local methods={'new','isValid','waitToStart','update','start','stop','perform','complete','getDuration'}

local function saved(item)
    return item and {item=item,id=item:getID(),kind=item:getFullType(),condition=item:getCondition()}
end
local function same(item,reference)
    return item and reference and item:getID()==reference.id and item:getFullType()==reference.kind
        and (isClient() or item==reference.item)
end
local function selected(target)
    return target.object:getVehicle()==target.vehicle
        and target.vehicle:getPartById(target.partId)==target.object
end
local function rootItem(target,reference)
    local root=target.actor:getInventory()
    local item=root:getItemById(reference.id)
    if same(item,reference) and item:getContainer()==root then return item end
end
local function preparation(action,target)
    local kind=action.Type
    if kind=='ISPathFindAction' or kind=='ISQueueActionsAction' then return 'ignore' end
    if kind=='ISOpenVehicleDoor' or kind=='ISCloseVehicleDoor' then
        local cover=target.cover
        if cover and action.vehicle==target.vehicle and action.part==cover then return 'ignore' end
        return
    end
    local item=action.item
    if kind=='ISInventoryTransferAction' then
        local policy=Toolkit.ActionQueuePolicy
        if action.destContainer~=target.actor:getInventory() or not policy.isOrdinaryTransfer(action) then return end
        -- Installing this input consumes it into the vehicle or returns it on
        -- a failed mechanics roll. Its world/bag source grants no tool debt.
        if target.installing and same(item,target.input) then return 'ignore' end
        if not policy.isCarriedContainer(action.srcContainer,target.actor) then return end
    elseif kind~='ISEquipWeaponAction' or action.fromHotbar or action.alwaysTurnOn then return end
    if not item or same(item,target.input) then return end
    if target.toolTypes[item:getFullType()]~=true then
        if kind=='ISInventoryTransferAction' then return 'ignore' end
        return
    end
    local reference=target.tools[item:getID()]
    if reference and not same(item,reference) then return end
    target.tools[item:getID()]=reference or saved(item)
    if kind=='ISEquipWeaponAction' then
        if action.twoHands then target.primary,target.secondary=item,item
        elseif action.primary then
            target.primary=item
            if target.secondary==item then target.secondary=false end
        else
            target.secondary=item
            if target.primary==item then target.primary=false end
        end
    end
    return 'gear'
end
local function matchesBody(action,target)
    if action.character~=target.actor or action.part~=target.object or action.vehicle~=target.vehicle
        or target.installing and not same(action.item,target.input) then return false end
    if not target.body then target.body=action end
    return action==target.body
end
local function observeStarted(action,target)
    if not matchesBody(action,target) or not selected(target) then return end
    if target.installing then
        if target.object:getInventoryItem() or not rootItem(target,target.input) then return end
    elseif not same(target.object:getInventoryItem(),target.input) then return end
    for _,reference in pairs(target.tools) do if not rootItem(target,reference) then return end end
    if target.primary and not same(target.actor:getPrimaryHandItem(),saved(target.primary))
        or target.secondary and not same(target.actor:getSecondaryHandItem(),saved(target.secondary)) then return end
    local input=target.installing and rootItem(target,target.input) or target.object:getInventoryItem()
    return {condition=input:getCondition(),square=target.actor:getCurrentSquare()}
end
-- SP can identify an unchanged failed roll at the exact native complete
-- boundary. Host instead requires a replicated changed endpoint or damage;
-- an unchanged pre-attempt snapshot cannot distinguish delayed success.
local function observeCompleted(action,target,snapshot)
    if not isClient() and matchesBody(action,target) and selected(target) then snapshot.nativeCompleted=true end
end
local function groundOutput(target,snapshot)
    local objects=snapshot.square and snapshot.square:getWorldObjects()
    if not objects then return end
    for index=0,objects:size()-1 do
        local item=objects:get(index):getItem()
        if same(item,target.input) then return item end
    end
end
local function paid(action,target,snapshot)
    if not target.binding.current() or not matchesBody(action,target) or not selected(target) then return false end
    local mounted=target.object:getInventoryItem()
    local returned=rootItem(target,target.input)
    if target.installing then
        if same(mounted,target.input) and not returned then return true end
        return mounted==nil and returned~=nil
            and (snapshot.nativeCompleted==true or returned:getCondition()<snapshot.condition)
    end
    if not mounted and (returned or groundOutput(target,snapshot)) then return true end
    return same(mounted,target.input) and not returned
        and (snapshot.nativeCompleted==true or mounted:getCondition()<snapshot.condition)
end
local function currentHelpers(menu,world)
    local vehicleUtils=VehicleUtils
    local getItems=vehicleUtils and vehicleUtils.getItems
    if not vehicleUtils or not Proof.closure(vehicleUtils.getItemScripts,'Vehicles.lua')
        or not (Proof.closure(getItems,'Vehicles.lua') or Proof.closure(getItems,'VehicleMechanics.lua')) then return end
    return Proof.captureBindings({{owner=vehicleUtils,keys={'getItems'}}})
end
local function toolTypes(part,installing)
    local result={}
    local requirements=part:getTable(installing and 'install' or 'uninstall')
    for _,entry in ipairs(VehicleUtils.getItemScripts(requirements and requirements.items)) do
        local item=entry.item
        local tool=item.keep==true or item.keep=='true'
            or item.equip=='primary' or item.equip=='secondary' or item.equip=='both'
        for _,candidate in ipairs(entry.scripts) do
            if candidate.script then
                local name=candidate.script:getFullName()
                -- An ambiguous material/tool type never gains a loan.
                if not tool then result[name]=false
                elseif result[name]~=false then result[name]=true end
            end
        end
    end
    return result
end
function Parts.install()
    if installed then return true end
    local menu,world=ISVehiclePartMenu,ISWorldObjectContextMenu
    if P4TidyUpMeister or getActivatedMods():contains('P4TidyUpMeister') or not menu or not world
        or not Toolkit.ActionQueueRestoration.prepareOwnHandIntent() then return end
    if not Proof.matches('media/lua/client/Vehicles/ISUI/ISVehiclePartMenu.lua',1482031535,nil,true)
        or not Proof.matches('media/lua/client/ISUI/ISWorldObjectContextMenu.lua',3294329449,nil,true)
        or not Proof.matches('media/lua/server/Vehicles/Vehicles.lua',1453260668,nil,true)
        or not Proof.matches('media/lua/client/PZSurvivorToolkit/VehicleMechanics.lua',2240980800,'PZSurvivorToolkit',true) then return end
    for _,key in ipairs({'transferRequiredItems','equipRequiredItems','toPlayerInventory'}) do
        if not Proof.closure(menu[key],'ISVehiclePartMenu.lua') then return end
    end
    if not Proof.closure(world.equip,'ISWorldObjectContextMenu.lua')
        or not Proof.closure(world.transferIfNeeded,'ISWorldObjectContextMenu.lua') then return end
    local bindings={}
    -- Native Kahlua ipairs stops at false, so iterate the class names.
    for _,name in ipairs({'ISInstallVehiclePart','ISUninstallVehiclePart'}) do
        local installing=name=='ISInstallVehiclePart'
        local file=name..'.lua'
        local class=_G[name]
        local key=installing and 'onInstallPart' or 'onUninstallPart'
        local callback=Proof.own(menu,key)
        if not class or not Proof.closure(callback,'ISVehiclePartMenu.lua')
            or not Proof.matches('media/lua/shared/Vehicles/TimedActions/'..file,installing and 3612014455 or 2505695703,nil,true) then return end
        for _,method in ipairs(methods) do if not Proof.closure(class[method],file) then return end end
        bindings[#bindings+1]={class=class,key=key,callback=callback,installing=installing,body=name}
    end
    for _,spec in ipairs(bindings) do
        local wrapper
        wrapper=function(actor,part,item,...)
            local callback=spec.callback
            -- The optional uninstall-to-ground menu substitutes the constructor
            -- synchronously. Its different body keeps its existing behavior.
            if not actor or not part or actor:getVehicle() or not spec.watch()
                or not Toolkit.Settings.automaticRestoration(actor) then return callback(actor,part,item,...) end
            local helperWatch=currentHelpers(menu,world)
            if not helperWatch then return callback(actor,part,item,...) end
            local input=spec.installing and item or part:getInventoryItem()
            if not input then return callback(actor,part,item,...) end
            local keyvalues=part:getTable('install')
            local cover=keyvalues and keyvalues.door and part:getVehicle():getPartById(keyvalues.door)
            local binding={callback=callback,class=spec.class,body=spec.body,methods=methods,
                preparation=preparation,matchesBody=matchesBody,observeStarted=observeStarted,paid=paid,
                observeCompleted=observeCompleted}
            binding.current=function() return spec.watch() and helperWatch() end
            local target={actor=actor,object=part,vehicle=part:getVehicle(),partId=part:getId(),
                input=saved(input),installing=spec.installing,tools={},cover=cover,toolTypes=toolTypes(part,spec.installing)}
            return Toolkit.ActionQueueWorldScrap.vehiclePart(callback,actor,target,binding,actor,part,item,...)
        end
        menu[spec.key]=wrapper
    end
    for _,spec in ipairs(bindings) do
        spec.watch=Proof.captureBindings({
            {owner=_G,keys={'P4TidyUpMeister','ISVehiclePartMenu',spec.body,'ISWorldObjectContextMenu','VehicleUtils','ISVehicleMechanics'}},
            {owner=menu,keys={'onInstallPart','onUninstallPart','transferRequiredItems','equipRequiredItems','toPlayerInventory'}},
            {owner=spec.class,keys=methods},{owner=world,keys={'equip','transferIfNeeded'}},
            {owner=VehicleUtils,keys={'getItemScripts'}},
        })
        if not spec.watch then
            for _,entry in ipairs(bindings) do menu[entry.key]=entry.callback end
            return
        end
    end
    installed=true
    return true
end
Events.OnGameStart.Add(Parts.install)
return Parts
