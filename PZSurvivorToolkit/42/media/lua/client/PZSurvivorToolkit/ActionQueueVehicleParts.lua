-- Observe stock mechanics preparation and its paid result. The selected part
-- belongs to the native body; only the tools it actually borrowed are loans.
local Toolkit=PZSurvivorToolkit
local Proof=require 'PZSurvivorToolkit/SourceProof'
local Preparation=require 'PZSurvivorToolkit/ActionQueueToolPreparation'
local itemReference,same,inRoot=Preparation.reference,Preparation.matches,Preparation.inRoot
local Parts={}
Toolkit.ActionQueueVehicleParts=Parts
local installed
local methods={'isValid','waitToStart','update','start','stop','perform','complete','getDuration'}

local function selected(target)
    return target.object:getVehicle()==target.vehicle
        and target.vehicle:getPartById(target.partId)==target.object
end
local function preparation(action,target)
    local kind=action.Type
    if kind=='ISPathFindAction' then
        target.path,target.token=action,action.toolkitQueueOperation
        return 'ignore'
    end
    if kind=='ISQueueActionsAction' then return 'ignore' end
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
        -- Ground tiles and virtual inventory views have no physical return address.
        if not policy.isCarriedContainer(action.srcContainer,target.actor)
            and not target.binding.worldSource(action.srcContainer,target.actor) then return end
    elseif kind~='ISEquipWeaponAction' or action.fromHotbar or action.alwaysTurnOn then return end
    if not item or same(item,target.input) then return end
    if target.toolTypes[item:getFullType()]~=true then
        if kind=='ISInventoryTransferAction' then return 'ignore' end
        return
    end
    local reference=target.tools[item:getID()]
    if reference then
        if not same(item,reference) then return end
    else
        reference=itemReference(item)
        target.tools[reference.id]=reference
    end
    if kind=='ISEquipWeaponAction' then
        if action.twoHands then target.primary,target.secondary=reference,reference
        elseif action.primary then
            target.primary=reference
            if target.secondary==reference then target.secondary=false end
        else
            target.secondary=reference
            if target.primary==reference then target.primary=false end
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
local function preparedInput(target,inventory)
    if not selected(target) then return end
    local input=target.object:getInventoryItem()
    if target.installing then
        if not input then return inRoot(inventory,target.input) end
    elseif same(input,target.input) then return input end
end
local function reuses(action,target,path)
    local goal=path.goal
    return not target.ground and action.Type==target.binding.body and matchesBody(action,target)
        and path.Type=='ISPathFindAction' and path.character==target.actor and not path.runActionsAfterFailing
        and goal and goal[1]=='VehicleArea' and goal[2]==target.vehicle and goal[3]==target.area
        and Toolkit.ActionQueuePolicy.matchesNative(path)
        and preparedInput(target,target.actor:getInventory())~=nil
end
local function observeStarted(action,target)
    if not matchesBody(action,target) then return end
    local inventory=target.actor:getInventory()
    local input=preparedInput(target,inventory)
    if not input then return end
    for _,reference in pairs(target.tools) do if not inRoot(inventory,reference) then return end end
    if target.primary and not same(target.actor:getPrimaryHandItem(),target.primary)
        or target.secondary and not same(target.actor:getSecondaryHandItem(),target.secondary) then return end
    return {condition=input:getCondition(),square=target.actor:getCurrentSquare()}
end
-- The stock install completes on either roll. Its tool has the same debt on
-- both branches. Host Done is emitted only after that native complete returned
-- true; the actor's input can be physically unchanged after a failed roll.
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
local function paid(action,target,snapshot,serverOutcome)
    if not target.binding.current() or not matchesBody(action,target) or not selected(target) then return false end
    local mounted=target.object:getInventoryItem()
    local returned=inRoot(target.actor:getInventory(),target.input)
    if target.installing then
        if same(mounted,target.input) and not returned then return true end
        return mounted==nil and returned~=nil
            and (snapshot.nativeCompleted==true or returned:getCondition()<snapshot.condition
                or isClient() and serverOutcome=='completed')
    end
    if not mounted then
        if target.ground then return returned==nil and groundOutput(target,snapshot)~=nil end
        return returned~=nil or groundOutput(target,snapshot)~=nil
    end
    return same(mounted,target.input) and not returned
        and (snapshot.nativeCompleted==true or mounted:getCondition()<snapshot.condition)
end
local function worldSource(source,actor)
    local adapters=Toolkit.ActionQueueItemEditAdapters
    if not adapters or not adapters.worldContainer then return end
    local chain=adapters.worldContainer(source,actor)
    return chain and #chain==1 and source:getParent()
end
local function currentHelpers()
    local vehicleUtils=VehicleUtils
    local getItems=vehicleUtils and vehicleUtils.getItems
    if not vehicleUtils or not Proof.closure(vehicleUtils.getItemScripts,'Vehicles.lua')
        or not (Proof.closure(getItems,'Vehicles.lua') or Proof.closure(getItems,'VehicleMechanics.lua')) then return end
    return Proof.captureBindings({{owner=vehicleUtils,keys={'getItems'}}})
end
local function tools(part,installing)
    local result,request={}
    local requirements=part:getTable(installing and 'install' or 'uninstall')
    local entries=VehicleUtils.getItemScripts(requirements and requirements.items)
    for _,entry in ipairs(entries) do
        if #entries==1 and (entry.item.equip=='primary' or entry.item.equip=='secondary') then request=entry end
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
    return result,request,request and (requirements.area or part:getArea())
end
-- getItems runs once for transfers, then again between the native path
-- and equip. Keep only the actual first candidate of the latter selection.
local function selection(target,byType)
    local request=target.request
    if not request then target.held=nil;return end
    target.request=nil
    local primary=request.item.equip=='primary'
    for _,candidate in ipairs(request.scripts) do
        local items=candidate.script and byType[candidate.script:getFullName()]
        if items then
            local item=items[1]
            if item and item==Preparation.hand(target.actor,primary) and item:getContainer()==target.actor:getInventory()
                and target.toolTypes[item:getFullType()] and not same(item,target.input) then
                target.held,target.hand=itemReference(item),primary
            end
            return
        end
    end
end
function Parts.install()
    if installed then return true end
    local menu,world=ISVehiclePartMenu,ISWorldObjectContextMenu
    if not menu or not world
        or not Toolkit.ActionQueueRestoration.prepareOwnHandIntent() then return end
    if not Proof.matches('media/lua/client/Vehicles/ISUI/ISVehiclePartMenu.lua',2036010437,nil,true)
        or not Proof.matches('media/lua/client/ISUI/ISWorldObjectContextMenu.lua',249023046,nil,true)
        or not Proof.matches('media/lua/server/Vehicles/Vehicles.lua',3801535657,nil,true)
        or not Proof.matches('media/lua/client/PZSurvivorToolkit/VehicleMechanics.lua',2834476252,'PZSurvivorToolkit',true) then return end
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
        if not Proof.closure(class.new,file) then return end
        for _,method in ipairs(methods) do if not Proof.closure(class[method],file) then return end end
        bindings[#bindings+1]={class=class,key=key,callback=callback,installing=installing,body=name,new=class.new}
    end
    local groundClass,groundRequest=PZSTUninstallToGround,Toolkit.isGroundUninstallRequest
    local groundWatch
    if groundClass and Proof.closure(groundRequest,'VehicleMechanics.lua')
        and Proof.matches('media/lua/shared/PZSurvivorToolkit/UninstallToGround.lua',662562756,'PZSurvivorToolkit',true)
        and Proof.closure(groundClass.new,'UninstallToGround.lua') and Proof.closure(groundClass.complete,'UninstallToGround.lua')
        and Proof.closure(groundClass.isValid,'UninstallToGround.lua') then
        groundWatch=Proof.captureBindings({{owner=_G,keys={'PZSTUninstallToGround'}},
            {owner=Toolkit,keys={'isGroundUninstallRequest'}},{owner=groundClass,keys={'new','complete','isValid','start','stop','perform','waitToStart','update','getDuration'}}})
    end
    for _,spec in ipairs(bindings) do
        local wrapper
        wrapper=function(actor,part,item,...)
            local callback=spec.callback
            if not actor or not part or actor:getVehicle() or not spec.watch()
                or not Toolkit.Settings.automaticRestoration(actor) then return callback(actor,part,item,...) end
            local ground=not spec.installing and groundWatch and groundWatch() and groundRequest(actor,part,spec.new)
            if spec.class.new~=spec.new and not ground then return callback(actor,part,item,...) end
            local helperWatch=currentHelpers()
            if not helperWatch then return callback(actor,part,item,...) end
            local input=spec.installing and item or part:getInventoryItem()
            if not input then return callback(actor,part,item,...) end
            local keyvalues=part:getTable('install')
            local cover=keyvalues and keyvalues.door and part:getVehicle():getPartById(keyvalues.door)
            local binding={callback=callback,class=ground and groundClass or spec.class,
                body=ground and 'PZSTUninstallToGround' or spec.body,methods=methods,worldSource=worldSource,
                preparation=preparation,matchesBody=matchesBody,observeStarted=observeStarted,paid=paid,
                observeCompleted=observeCompleted,selection=selection,reuses=reuses}
            binding.current=function()
                return spec.watch() and helperWatch() and (not ground or groundWatch())
                    and (spec.class.new==spec.new or ground and groundRequest(actor,part,spec.new))
            end
            local target={actor=actor,object=part,vehicle=part:getVehicle(),partId=part:getId(),
                input=itemReference(input),installing=spec.installing,ground=ground,tools={},cover=cover}
            target.toolTypes,target.request,target.area=tools(part,spec.installing)
            return Toolkit.ActionQueueWorldScrap.vehiclePart(callback,actor,target,binding,actor,part,item,...)
        end
        menu[spec.key]=wrapper
    end
    for _,spec in ipairs(bindings) do
        spec.watch=Proof.captureBindings({
            {owner=_G,keys={'ISVehiclePartMenu',spec.body,'ISWorldObjectContextMenu','VehicleUtils','ISVehicleMechanics'}},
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
