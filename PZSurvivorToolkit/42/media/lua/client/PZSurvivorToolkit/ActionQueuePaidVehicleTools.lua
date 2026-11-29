-- These VRO producers dispatch payment from perform(). Keep their physical
-- equipment available until the selected native result and exact debit arrive.
local Toolkit=PZSurvivorToolkit
local Proof=require 'PZSurvivorToolkit/SourceProof'
local Paid={}
local installed={}
local function ref(item)
    return item and {item=item,id=item:getID(),kind=item:getFullType()} or false
end
local function same(item,saved)
    return item and saved and item:getID()==saved.id and item:getFullType()==saved.kind or not item and not saved
end
local function root(actor,saved)
    if not saved then return end
    local item=actor:getInventory():getItemById(saved.id)
    if same(item,saved) and item:getContainer()==actor:getInventory() and (isClient() or item==saved.item) then return item end
end
local function selectedTorch(item)
    return item and item:getFullType()=='Base.BlowTorch' and type(item.getCurrentUses)=='function'
end
local function weldingMask(item)
    if not item or not item:IsClothing() then return false end
    local tag='WeldingMask'
    if ItemTag and ItemTag.get and ResourceLocation then
        local location=ResourceLocation.of and ResourceLocation.of('base:WeldingMask')
            or ResourceLocation.new and ResourceLocation.new('base','WeldingMask')
        if location then
            local ok,value=pcall(ItemTag.get,location)
            if ok and value then tag=value end
        end
    end
    return item:hasTag(tag)
end
local function methodsMatch(action,binding)
    if getmetatable(action)~=binding.class then return false end
    for _,key in ipairs(binding.methods) do if action[key]~=binding.class[key] then return false end end
    return true
end
local function gear(action,target)
    local kind,item=action.Type,action.item
    if kind~='ISInventoryTransferAction' and kind~='ISEquipWeaponAction' and kind~='ISWearClothing' then return 'ignore' end
    if not item then return false end
    if selectedTorch(item) then
        if target.torch and not same(item,target.torch) then return false end
        target.torch=target.torch or ref(item)
        if kind=='ISWearClothing' or kind=='ISEquipWeaponAction' and (not action.primary or action.twoHands
            or action.fromHotbar or action.alwaysTurnOn) then return false end
    elseif weldingMask(item) then
        if target.mask and not same(item,target.mask) then return false end
        target.mask=target.mask or ref(item)
        if kind=='ISEquipWeaponAction' then return false end
    else return false end
    return 'gear'
end
local function capture(action,target)
    local actor=action.character
    local torch=root(actor,target.torch)
    if not torch or actor:getPrimaryHandItem()~=torch or torch:getCurrentUses()<10
        or not target.binding.matchesBody(action,target) then return end
    if target.mask and not actor:getWornItems():contains(root(actor,target.mask)) then return end
    local snapshot={torch=target.torch,uses=torch:getCurrentUses(),materials={}}
    if target.binding.mode=='heaterRepair' then
        if target.object:getCondition()==target.condition then return end
        for fullType,count in pairs(target.parts) do
            if count>0 then
                local values=ArrayList.new()
                actor:getInventory():getAllTypeRecurse(fullType,values)
                if values:size()<count then return end
                local ids={}
                for index=0,count-1 do ids[values:get(index):getID()]=true end
                snapshot.materials[fullType]=ids
            end
        end
    end
    return snapshot
end
local function paid(action,target,snapshot)
    if not target.binding.current() or not target.binding.matchesBody(action,target) then return false end
    local actor=action.character
    local torch=root(actor,snapshot.torch)
    if not torch or torch:getCurrentUses()~=snapshot.uses-10 then return false end
    if target.binding.mode=='vehicleSalvage' then return target.object:isRemovedFromWorld()==true end
    if target.object:getCondition()~=target.condition then return false end
    -- A delayed outcome must not rescan carried containers for each consumed
    -- sheet on every poll. Once fuel and part state agree, scan each type once
    -- and reject any still-carried canonical ID from that selected paid batch.
    for fullType,ids in pairs(snapshot.materials) do
        local values=ArrayList.new()
        actor:getInventory():getAllTypeRecurse(fullType,values)
        for index=0,values:size()-1 do if ids[values:get(index):getID()] then return false end end
    end
    return true
end
local function install(mode,owner,key,class,mod,menuFile,line,menuHash,bodyHash,serverFile,serverHash)
    if installed[mode] or not owner or not class or P4TidyUpMeister or type(getFirstLineOfClosure)~='function' then return end
    local mods=getActivatedMods()
    if not mods or not mods:contains(mod) or mods:contains('P4TidyUpMeister') then return end
    local callback=Proof.own(owner,key)
    local bodyFile=class.Type..'.lua'
    if not Proof.closure(callback,menuFile) or getFirstLineOfClosure(callback)~=line
        or not Proof.matches('media/lua/client/Vehicles/ISUI/'..menuFile,menuHash,mod,true)
        or not Proof.matches('media/lua/shared/TimedActions/'..bodyFile,bodyHash,mod,true)
        or not Proof.matches('media/lua/server/'..serverFile,serverHash,mod,true)
        or not Proof.matches('media/lua/client/ISUI/ISWorldObjectContextMenu.lua',3294329449,nil,true)
        or not Proof.matches('media/lua/client/Vehicles/ISUI/ISVehiclePartMenu.lua',1482031535,nil,true) then return end
    local methods={'new','isValid','start','update','stop','perform'}
    if mode=='heaterRepair' then methods[#methods+1]='waitToStart' end
    if mode=='vehicleSalvage' then methods[#methods+1]='checkAddItem' end
    for _,method in ipairs(methods) do if not Proof.closure(class[method],bodyFile) then return end end
    local binding={callback=callback,class=class,methods=methods,body=class.Type,mode=mode,
        preparation=gear,observeStarted=capture,paid=paid}
    binding.matchesBody=function(action,target)
        if action.character~=target.actor or not methodsMatch(action,binding) then return false end
        if mode=='vehicleSalvage' then
            return action.vehicle==target.object and (not action.item or same(action.item,target.torch))
        end
        if action.part~=target.object or action.vehicle~=target.object:getVehicle() or not same(action.blowtorch,target.torch)
            or not same(action.mask,target.mask) or action.targetCondition~=target.requestedCondition then return false end
        for fullType,count in pairs(action.requiredParts or {}) do
            local name=tostring(fullType)
            if not name:find('%.') then name='Base.'..name end
            if target.parts[name]~=(tonumber(count) or 0) then return false end
        end
        for fullType,count in pairs(target.parts) do
            if (action.requiredParts or {})[fullType]~=count and (action.requiredParts or {})[fullType:gsub('^Base%.','')]~=count then return false end
        end
        return true
    end
    local wrapper
    wrapper=function(actor,object,...)
        local target={actor=actor,object=object}
        if mode=='heaterRepair' then
            local parts,torch,mask,condition=...
            if not selectedTorch(torch) or mask and not weldingMask(mask) then return callback(actor,object,...) end
            target.torch,target.mask,target.requestedCondition=ref(torch),ref(mask),condition
            target.parts={}
            for name,count in pairs(parts or {}) do
                local full=tostring(name);if not full:find('%.') then full='Base.'..full end
                local n=tonumber(count)
                if not n or n<0 or n~=math.floor(n) then return callback(actor,object,...) end
                target.parts[full]=(target.parts[full] or 0)+n
            end
            local maximum
            if object.getConditionMax then
                local ok,value=pcall(object.getConditionMax,object)
                if ok and type(value)=='number' and value>0 then maximum=value end
            end
            local partItem=object:getInventoryItem()
            if not maximum and partItem and partItem.getConditionMax then
                local ok,value=pcall(partItem.getConditionMax,partItem)
                if ok and type(value)=='number' and value>0 then maximum=value end
            end
            maximum=maximum or 100
            target.condition=math.min(maximum,tonumber(condition) or maximum)
        else
            local held=actor:getPrimaryHandItem()
            if selectedTorch(held) then target.torch=ref(held) end
        end
        return Toolkit.ActionQueueWorldScrap.vroRepair(callback,actor,target,binding,actor,object,...)
    end
    owner[key]=wrapper
    local watch=Proof.captureBindings({{owner=owner,keys={key}},{owner=class,keys=methods},
        {owner=_G,keys={'P4TidyUpMeister','ISVehicleMechanics','ISVehicleMenu','ISVehiclePartMenu','ISWorldObjectContextMenu',class.Type}},
        {owner=ISVehiclePartMenu,keys={'toPlayerInventory'}},{owner=ISWorldObjectContextMenu,keys={'equip'}},
        {owner=Toolkit,keys={'ActionQueueWorldScrap'}},{owner=Toolkit.ActionQueueWorldScrap,keys={'vroRepair'}}})
    binding.current=function() return owner[key]==wrapper and watch and watch() end
    installed[mode]=binding
end
function Paid.installHeater()
    install('heaterRepair',ISVehicleMechanics,'EHR_onRepairHeater',EHRRepairHeater,'VehicleRepairOverhaul',
        'EHR_ISVehicleMechanics_AddContextMenu.lua',272,550967297,2269636731,'EHR_VehicleCommands.lua',1687625806)
end
function Paid.installSalvage()
    install('vehicleSalvage',ISVehicleMenu,'onVehicleSalvage',ISVehicleSalvage,'VehicleSalvageOverhaulB42',
        'VRO Vehicle Salvage.lua',127,2282896360,3081257077,'VRO_SalvageCommands.lua',3924307176)
end
return Paid
