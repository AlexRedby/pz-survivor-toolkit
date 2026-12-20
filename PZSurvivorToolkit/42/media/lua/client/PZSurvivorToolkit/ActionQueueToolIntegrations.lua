-- Menu and source checks for tools borrowed by Workshop actions. Only the
-- reviewed callback and its live binding cross into WorldScrap's queue logic.
local Proof = require 'PZSurvivorToolkit/SourceProof'
local firstLine = getFirstLineOfClosure
local vroSource = 'ActionQueueVRORepair.lua'
local paidSource = 'ActionQueuePaidVehicleTools.lua'
local Integrations = {vroSource=vroSource}

-- The paid producers own their action and result checks. Authenticate all
-- hooks against the same producer before calling any of them.
function Integrations.matchesPaidVehicle(binding, callback)
    if not binding or binding.callback~=callback then return false end
    -- VRO builds a new binding for each selected repair target.
    local source=Proof.closure(binding.matchesBody,vroSource,'transient') and vroSource
        or Proof.closure(binding.matchesBody,paidSource) and paidSource
    if not source then return false end
    local lifetime=source==vroSource and 'transient' or nil
    for _,key in ipairs({'current','preparation','observeStarted','paid'}) do
        if not Proof.closure(binding[key],source,lifetime) then return false end
    end
    if binding.worldSource and not Proof.closure(binding.worldSource,source,lifetime) then return false end
    local nativeFile=binding.mode=='heaterRepair' and 'EHR_ISVehicleMechanics_AddContextMenu.lua'
        or binding.mode=='vehicleSalvage' and 'VRO Vehicle Salvage.lua' or 'zzz_VRO_Fixing.lua'
    return Proof.closure(callback,nativeFile,lifetime) and binding.current()
end

function Integrations.installHeater()
    return require('PZSurvivorToolkit/ActionQueuePaidVehicleTools').installHeater()
end

function Integrations.installSalvage()
    return require('PZSurvivorToolkit/ActionQueuePaidVehicleTools').installSalvage()
end

local function installMenu(owner, key, binding, current, wrap)
    local selectTool=wrap(binding)
    binding.current=function() return owner[key]==selectTool and current() end
    owner[key]=selectTool
    return binding
end

-- Both VRO menus pass the selected tool to the native transfer and the body.
-- Their server handlers debit separate parts, so cleanup can follow perform.
local function vehicleMenu(spec)
    return function(body, wrap)
        local menu,class,parts=ISVehicleMechanics,_G[body],ISVehiclePartMenu
        if not menu or not class or not parts then return end
        local mods=getActivatedMods()
        if not mods or not mods:contains('VehicleRepairOverhaul') then return end
        local callback=Proof.own(menu,spec.method)
        local bodyFile=body..'.lua'
        if not Proof.closure(callback,spec.file) or type(firstLine)~='function' or firstLine(callback)~=spec.line
            or not Proof.closure(parts.toPlayerInventory,'ISVehiclePartMenu.lua') or firstLine(parts.toPlayerInventory)~=106
            or not Proof.matches('media/lua/client/Vehicles/ISUI/'..spec.file,spec.menuHash,'VehicleRepairOverhaul',true)
            or not Proof.matches('media/lua/shared/TimedActions/'..bodyFile,spec.actionHash,'VehicleRepairOverhaul',true)
            or not Proof.matches('media/lua/server/'..spec.serverFile,spec.serverHash,'VehicleRepairOverhaul',true)
            or not Proof.matches('media/lua/client/Vehicles/ISUI/ISVehiclePartMenu.lua',2036010437,nil,true) then return end
        local methods={'new','isValid','waitToStart','start','update','stop','perform'}
        for _,key in ipairs(methods) do if not Proof.closure(class[key],bodyFile) then return end end
        local watch=Proof.captureBindings({{owner=_G,keys={'ISVehicleMechanics',body,'ISVehiclePartMenu'}},
            {owner=class,keys=methods},{owner=parts,keys={'toPlayerInventory'}}})
        if not watch then return end
        return installMenu(menu,spec.method,{callback=callback,class=class,methods=methods},watch,wrap)
    end
end

Integrations.bindEngineRebuild=vehicleMenu({
    method='EER_onRebuildEngine', file='EER_ISVehicleMechanics_AddContextMenu.lua', line=150,
    menuHash=2292290525, actionHash=631547034, serverFile='EER_VehicleCommands.lua', serverHash=485784527,
})
Integrations.bindLightbarRepair=vehicleMenu({
    method='ELR_onRepairLightbar', file='ELR_ISVehicleMechanics_AddContextMenu.lua', line=233,
    menuHash=77207576, actionHash=1377435348, serverFile='ELR_VehicleCommands.lua', serverHash=45601078,
})

-- Both the inventory and world device menus call this shared producer.
function Integrations.bindMusicDisassembly(body, wrap)
    local env,class,selector=NMContextMenusEnv,_G[body],NMDeviceDisassembly
    if not env or not class or not selector then return end
    local mods=getActivatedMods()
    if not mods or not mods:contains('NewMusic') then return end
    local callback=Proof.own(env,'queueDeviceDisassembleAction')
    local methods={'new','isValid','start','update','stop','perform'}
    if not Proof.closure(callback,'NMContextMenusHelpers.lua') or firstLine(callback)~=279
        or not Proof.closure(selector.resolveScrewdriver,'NMDeviceDisassembly.lua')
        or not Proof.matches('media/lua/client/ui/shared/NMContextMenusHelpers.lua',881722739,'NewMusic',true)
        or not Proof.matches('media/lua/shared/slot/NMDeviceDisassembly.lua',2866481540,'NewMusic',true)
        or not Proof.matches('media/lua/client/timedactions/NMDisassembleDeviceAction.lua',2029698374,'NewMusic',true) then return end
    for _,key in ipairs(methods) do if not Proof.closure(class[key],'NMDisassembleDeviceAction.lua') then return end end
    local watch=Proof.captureBindings({{owner=_G,keys={'NMContextMenusEnv',body,'NMDeviceDisassembly'}},
        {owner=class,keys=methods},{owner=selector,keys={'resolveScrewdriver','findScrewdriverInInventory','findNearbyWorldScrewdriver'}}})
    if not watch then return end
    local function current()
        return watch() and env.NMDisassembleDeviceAction==class and env.NMDeviceDisassembly==selector
            and env.ISInventoryPaneContextMenu==ISInventoryPaneContextMenu and env.ISTimedActionQueue==ISTimedActionQueue
    end
    return installMenu(env,'queueDeviceDisassembleAction',{callback=callback,class=class,methods=methods},current,wrap)
end

return Integrations
