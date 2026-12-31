-- CleanUI retains the native fixing roll and donor selection. A completed
-- repair only releases the exact items its menu actually fetched.
local Toolkit = PZSurvivorToolkit
local Proof = require 'PZSurvivorToolkit/SourceProof'
local Pending = require 'PZSurvivorToolkit/ActionQueuePendingCommands'
local Floor = require 'PZSurvivorToolkit/ActionQueueFloorReturn'
local Placement = require 'PZSurvivorToolkit/FloorRepairPlacement'
local Preparation = require 'PZSurvivorToolkit/ActionQueueToolPreparation'
local fromSource, matches, inRoot = Preparation.fromSource, Preparation.matches, Preparation.inRoot
local Repair = {}
local installed
local menuFile = 'ISInventoryPaneContextMenu.lua'
local methods = {'new','isValid','start','update','stop','perform','complete','getDuration'}

local function costs(fixing, fixer)
    local result = {}
    local function add(entry)
        local kind, amount = entry:getFixerName(), entry:getNumberOfUse()
        if type(kind) ~= 'string' or not kind:find('.',1,true) or type(amount) ~= 'number' or amount <= 0 then return false end
        result[kind] = (result[kind] or 0) + amount
        return true
    end
    local global = fixing:getGlobalItem()
    if add(fixer) and (not global or add(global)) then return result end
end

local function totals(root, target)
    local result, targetID = {}, target.selected.id
    for kind in pairs(target.costs) do result[kind] = 0 end
    -- FixingManager.useFixer scans direct inventory again at completion.
    local items = root:getItems()
    for i=0,items:size()-1 do
        local item = items:get(i)
        local kind = item:getFullType()
        if item:getID() ~= targetID and result[kind] ~= nil then
            local amount = instanceof(item,'DrainableComboItem') and item:getCurrentUses() or 1
            result[kind] = result[kind] + amount
        end
    end
    return result
end

-- A later repair may select this material by type at completion.
local function keepItem(pending, target, saved)
    local kind = saved.kind
    if not target.costs[kind] or (pending.Type ~= 'ISFixAction' and pending.Type ~= 'ISFixVehiclePartAction') then return false end
    if not pending.fixing or not pending.fixer then return true end
    local global = pending.fixing:getGlobalItem()
    return pending.fixer:getFixerName() == kind or global and global:getFixerName() == kind
end

-- A waiting repair may consume a simple drainable. Kept empties, attached
-- items and replacements have additional effects outside the waiting row.
local function finalDose(item, dose)
    return item and item:getCurrentUses() == dose and item:isDisappearOnUse()
        and not item:isKeepOnDeplete() and not item:getReplaceOnDeplete()
        and not item:getEquipParent() and item:getAttachedSlot() < 0
end

local function bindingFor(callback, current, class, target, fixedStorage)
    local selected = target.selected
    local binding = {callback=callback,current=current,class=class,body='ISFixAction',methods=methods,keepItem=keepItem}
    binding.worldSource = function(source, actor)
        if source == selected.source then return fixedStorage(source, actor) end
    end
    binding.floorTarget = function(action)
        local source = selected.source
        return action.Type == 'ISInventoryTransferAction' and action.item == selected.item
            and source and action.srcContainer == source and source:getType() == 'floor'
    end
    binding.floorPickup = function(action, handle)
        if Placement:accepts(action.item) then return Floor.trackPickup(action, handle) end
    end
    binding.floorReturn = function(actor, ticket, pickup)
        return Floor.placement(actor, ticket, Placement, pickup)
    end
    binding.preparation = function(action)
        if action.Type == 'ISQueueActionsAction' then
            local approach = Toolkit.ActionQueueApproach
            for source in pairs(target.sources) do
                if approach and approach.isContainer(action,source,action.character) then return 'ignore' end
            end
            return false
        end
        local item = action.item
        if action.Type ~= 'ISInventoryTransferAction' or not item then return false end
        return target.sources[action.srcContainer] and (matches(item,selected) or target.inputs[item])
            and 'gear' or false
    end
    binding.matchesBody = function(action)
        return matches(action.item,selected) and action.fixing == target.fixing and action.fixer == target.fixer
            and action.fixingNum == target.fixingNum and action.fixerNum == target.fixerNum
    end
    binding.observeStarted = function(action)
        local root = action.character:getInventory()
        local item = inRoot(root,selected)
        if not item or not binding.matchesBody(action) then return end
        local supply = target.finalSupply
        if supply and not finalDose(inRoot(root,supply), target.costs[supply.kind]) then return end
        local amounts = totals(root,target)
        for kind, amount in pairs(target.costs) do if amounts[kind] < amount then return end end
        return {root=root,condition=item:getCondition(),repairs=item:getHaveBeenRepaired(),amounts=amounts}
    end
    binding.paid = function(action, _, snapshot)
        if not binding.matchesBody(action) or action.character:getInventory() ~= snapshot.root then return false end
        local item = inRoot(snapshot.root,selected)
        if not item then return false end
        local condition, repairs = item:getCondition(), item:getHaveBeenRepaired()
        local succeeded = condition > snapshot.condition and repairs == snapshot.repairs + 1
        local failed = repairs == snapshot.repairs and condition == math.max(0,snapshot.condition - 1)
        if not succeeded and not failed then return false end
        -- A zero-use replica or a move back to the bag can look like the
        -- required debit. Wait for removal of the selected ID as well.
        if target.finalSupply and snapshot.root:getItemById(target.finalSupply.id) then return false end
        local amounts = totals(snapshot.root,target)
        for kind, amount in pairs(target.costs) do
            if amounts[kind] ~= snapshot.amounts[kind] - amount then return false end
        end
        return true
    end
    return binding
end

local function deferRepair(actor, target, binding, scrap, helper, player)
    local queue=Pending.waitingQueue(actor)
    if not queue or target.fixing:getGlobalItem() or target.required:size()~=1 then return false end
    local selected=target.selected
    local item,root=selected.item,actor:getInventory()
    local donor=target.required:get(0)
    if not donor or donor==item or not instanceof(donor,'DrainableComboItem') then return false end
    local policy=Toolkit.ActionQueuePolicy
    local supply=fromSource(donor)
    local kind=supply.kind
    local dose=target.costs[kind]
    if not dose then return false end
    -- A later change in the balance must not switch a waiting repair
    -- between returning a remainder and consuming the whole supply.
    local depletes=donor:getCurrentUses()==dose
    local function eligible()
        if not binding.current() or Toolkit.ActionQueuePolicy~=policy
            or not Preparation.atCarriedSource(actor,root,selected,policy)
            or not Preparation.atCarriedSource(actor,root,supply,policy)
            or item:getCondition()>=item:getConditionMax()
            or actor:isEquipped(item) or actor:isEquipped(donor) then return false end
        if depletes then return finalDose(donor,dose) end
        return donor:getCurrentUses()>dose
    end
    local function resources()
        -- FixingManager chooses the root donor by full type at completion.
        local contract=Pending.resources(policy,{selected,supply})
        contract.dynamicInputs=target.costs
        return contract
    end
    local function recipeMatches()
        local fixing=helper.getSafeFixing(item,target.fixingNum)
        if fixing~=target.fixing or fixing:getGlobalItem() or fixing:getFixers():get(target.fixerNum)~=target.fixer
            or target.fixer:getFixerName()~=kind or target.fixer:getNumberOfUse()~=dose
            or fixing:countUses(actor,target.fixer,item)<dose then return false end
        local required=fixing:getRequiredItems(actor,target.fixer,item)
        return required and required:size()==1 and required:get(0)==donor
    end
    local function run()
        if depletes then target.finalSupply=supply end
        scrap.inventoryRepair(binding.callback,actor,target,binding,item,player,target.fixingNum,target.fixerNum,nil)
    end
    return Pending.enqueue(queue,{toolkitWorldOperation='inventoryRepair',item=item},eligible,resources,run,recipeMatches)
end

function Repair.install()
    if installed then return installed() end
    local menu, class, helper, scrap = ISInventoryPaneContextMenu, ISFixAction, CleanUI_FixingHelper, Toolkit.ActionQueueWorldScrap
    local callback, approach = menu and menu.onFix, Toolkit.ActionQueueApproach
    local adapters = Toolkit.ActionQueueItemEditAdapters
    local fixedStorage = adapters and adapters.fixedStorage
    if not class or not helper or not scrap or not Proof.closure(callback,menuFile)
        or type(getFirstLineOfClosure) ~= 'function' or getFirstLineOfClosure(callback) ~= 2947
        or not Proof.closure(menu.transferIfNeeded,menuFile) or getFirstLineOfClosure(menu.transferIfNeeded) ~= 2299
        or not Proof.closure(helper.getSafeFixing,'CleanUI_FixingHelper.lua')
        or not Proof.closure(scrap.inventoryRepair,'ActionQueueWorldScrap.lua')
        or not approach or not Proof.closure(approach.isContainer,'ActionQueueApproach.lua')
        or not Proof.closure(fixedStorage,'ActionQueueItemEditAdapters.lua')
        or not Proof.closure(adapters.worldContainer,'ActionQueueItemEditAdapters.lua')
        or not getActivatedMods():contains('CleanUI') then return false end
    for _, key in ipairs(methods) do if not Proof.closure(class[key],'ISFixAction.lua') then return false end end
    for _, entry in ipairs({
        {'client/ISUI/'..menuFile,3915068916},{'shared/TimedActions/ISFixAction.lua',2160413402},
        {'shared/CleanUI/CleanUI_FixingHelper.lua',3476685851},
    }) do
        if not Proof.matches('media/lua/'..entry[1],entry[2],'CleanUI',true) then return false end
    end
    local watch = Proof.captureBindings({
        {owner=_G,keys={'ISInventoryPaneContextMenu','ISFixAction','CleanUI_FixingHelper','getSpecificPlayer','getActivatedMods'}},
        {owner=class,keys=methods},{owner=helper,keys={'getSafeFixing','getSafeFixes'}},
        {owner=menu,keys={'transferIfNeeded'}},
        {owner=Toolkit,keys={'ActionQueueWorldScrap','ActionQueueApproach','ActionQueueItemEditAdapters'}},
        {owner=adapters,keys={'fixedStorage','worldContainer'}},
        {owner=Floor,keys={'trackPickup','placement'}},
        {owner=Placement,keys={'accepts','isValid','complete','new'}},
        {owner=approach,keys={'isContainer'}},
        {owner=scrap,keys={'inventoryRepair'}},
    })
    if not watch then return false end
    local wrapper
    local function current()
        return menu.onFix == wrapper and watch()
    end
    local function selectRepair(actor, item, fixingNum, fixerNum)
        local fixing = helper.getSafeFixing(item,fixingNum)
        local fixers = fixing and fixing:getFixers()
        if not fixers or type(fixerNum) ~= 'number' or fixerNum < 0 or fixerNum >= fixers:size() then return end
        local fixer = fixers:get(fixerNum)
        local amounts = costs(fixing,fixer)
        if not amounts then return end
        local sources, inputs, root, hasSource = {}, {}, actor:getInventory(), false
        local required = fixing:getRequiredItems(actor,fixer,item)
        if not required then return end
        local function collect(value)
            local source = value:getContainer()
            if source and source ~= root then sources[source],inputs[value],hasSource = true,true,true end
        end
        collect(item)
        for i=0,required:size()-1 do
            local value=required:get(i)
            if value and amounts[value:getFullType()] then collect(value) end
        end
        if not hasSource then return end
        return {object=item,selected=fromSource(item),fixing=fixing,fixer=fixer,
            fixingNum=fixingNum,fixerNum=fixerNum,costs=amounts,sources=sources,inputs=inputs,required=required}
    end
    wrapper = function(item, player, fixingNum, fixerNum, vehiclePart, ...)
        local actor = getSpecificPlayer(player)
        if not vehiclePart and item and actor and Toolkit.Settings.automaticRestoration(actor) and current() then
            local ok, target = pcall(selectRepair,actor,item,fixingNum,fixerNum)
            if ok and target then
                local binding=bindingFor(callback,current,class,target,fixedStorage)
                if deferRepair(actor,target,binding,scrap,helper,player) then return end
                return scrap.inventoryRepair(callback,actor,target,binding,item,player,fixingNum,fixerNum,vehiclePart,...)
            end
        end
        return callback(item,player,fixingNum,fixerNum,vehiclePart,...)
    end
    menu.onFix, installed = wrapper, current
    return true
end

return Repair
