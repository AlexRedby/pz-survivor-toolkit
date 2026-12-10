-- Stock attachment menus choose the items and the timed actions. Settlement
-- only returns their earned preparations after the exact native part effect.
require 'TimedActions/ISUpgradeWeapon'
require 'TimedActions/ISRemoveWeaponUpgrade'
local Toolkit = PZSurvivorToolkit
local Proof = require 'PZSurvivorToolkit/SourceProof'
local Upgrades = {}
Toolkit.ActionQueueWeaponUpgrades = Upgrades
local removalBinding
local menuFile = 'ISInventoryPaneContextMenu.lua'
local menuPath = 'media/lua/client/ISUI/' .. menuFile
local registrations = {}
local pendingUpgrades = setmetatable({}, {__mode='k'})
local pendingEditsRegistered
local profiles = {
    {'onUpgradeWeapon', 'ISUpgradeWeapon', 37636863, 3772, 4308},
    {'onRemoveUpgradeWeapon', 'ISRemoveWeaponUpgrade', 2368176394, 3763, 4299},
}

local function ref(item)
    return {item=item, id=item:getID(), kind=item:getFullType()}
end

local function same(item, saved)
    return item and saved and item:getID()==saved.id and item:getFullType()==saved.kind
        and (item==saved.item or isClient())
end

local function rootItem(target, saved)
    if not saved then return end
    local item=target.inventory:getItemById(saved.id)
    if same(item,saved) and item:getContainer()==target.inventory then return item end
end

local function selectTool(action, target)
    local item=action.item
    if not item or not instanceof(item,'InventoryItem') then return end
    if same(item,target.weapon) or target.weapons and same(item,target.weapons[item:getID()]) then return 'weapon' end
    if target.install and same(item,target.part) then return 'part' end
    if not item:hasTag(ItemTag.SCREWDRIVER) or item:isBroken() then return end
    if not target.tool then target.tool=ref(item) end
    if same(item,target.tool) then return 'tool' end
end

local function preparation(action, target)
    local kind=action.Type
    if kind=='ISQueueActionsAction' and Toolkit.ActionQueueOperations.isCommand(action) then return 'ignore' end
    if kind=='ISInventoryTransferAction' then
        local policy=Toolkit.ActionQueuePolicy
        if not policy.isOrdinaryTransfer(action) or action.destContainer~=target.inventory
            or not policy.isCarriedContainer(action.srcContainer,target.actor) then return end
    elseif kind~='ISEquipWeaponAction' or action.twoHands or action.fromHotbar or action.alwaysTurnOn then
        return
    end
    local role=selectTool(action,target)
    if not role then return end
    if kind=='ISEquipWeaponAction' and not (role=='tool' and action.primary or role=='part' and not action.primary) then return end
    return 'gear'
end

local function selected(action,target)
    return target.bodies and target.bodies[action] or not target.bodies and target
end

local function matchesBody(action, target)
    target=selected(action,target)
    if not target then return false end
    if not same(action.weapon,target.weapon) then return false end
    if target.install then return same(action.part,target.part) end
    return action.partType==target.partType
end

local function observeStarted(action, target)
    target=selected(action,target)
    if not target then return end
    local weapon=rootItem(target,target.weapon)
    if not weapon then return end
    local attached=weapon:getWeaponPart(target.partType)
    if target.install then
        if attached or not rootItem(target,target.part) then return end
        return {spent=target.part}
    end
    if same(attached,target.part) then return {} end
end

local function paid(action, target, snapshot)
    target=selected(action,target)
    if not target then return false end
    local weapon=rootItem(target,target.weapon)
    if not weapon then return false end
    local attached=weapon:getWeaponPart(target.partType)
    if target.install then
        return same(attached,snapshot.spent) and not target.inventory:getItemWithIDRecursiv(snapshot.spent.id)
            and not target.actor:getSecondaryHandItem()
    end
    return not attached and rootItem(target,target.part)~=nil
end

local function admit(action,target)
    local spec=selected(action,target)
    local weapon=spec and rootItem(spec,spec.weapon)
    if not weapon or not Toolkit.BulkActions.safeItem(spec.actor,weapon) then return false end
    local attached=weapon:getWeaponPart(spec.partType)
    if not same(attached,spec.part) or not attached:canDetach(spec.actor,weapon) then return false end
    -- Host may replace the inventory proxy without changing its physical ID.
    action.weapon=weapon
    return true
end

local function carried(actor, item, inventory)
    if item:getWorldItem() then return false end
    local source=item:getContainer()
    return source==inventory or source and Toolkit.ActionQueuePolicy.isCarriedContainer(source,actor)
end

local function screwdriverReady(item)
    return not item:isBroken()
end

local function atSource(saved, source, target)
    local item=saved.item
    return source and item:getContainer()==source and source:getItemById(saved.id)==item and item:getFullType()==saved.kind
        and (source==target.inventory or target.policy.isCarriedContainer(source,target.actor))
end

local function upgradeCurrent(target)
    local actor,root=target.actor,target.inventory
    if not (target.binding.current() and Toolkit.ActionQueuePolicy==target.policy
        and Toolkit.ActionQueueOperations==target.operations and Toolkit.ActionQueueWorldScrap==target.scrap
        and Toolkit.Settings.actionQueue() and Toolkit.Settings.automaticRestoration(actor)
        and getSpecificPlayer(actor:getPlayerNum())==actor and not actor:isDead() and not actor:isAsleep()
        and actor:getInventory()==root and ISTimedActionQueue.queues[actor]==target.queue
        and atSource(target.weapon,target.weaponSource,target) and atSource(target.tool,target.toolSource,target)
        and not target.tool.item:isBroken() and target.tool.item:hasTag(ItemTag.SCREWDRIVER)) then return false end
    local part=target.part.item
    local attached=target.weapon.item:getWeaponPart(target.partType)
    if part:getPartType()~=target.partType then return false end
    if target.install then return attached==nil and atSource(target.part,target.partSource,target) end
    return attached==part and part:getID()==target.part.id and part:getFullType()==target.part.kind
end

local function inspectPendingUpgrade(action)
    local target=pendingUpgrades[action]
    if not target or action.character~=target.actor or action.addActionsFunction~=target.start
        or action.weapon~=target.weapon.item or action.partType~=target.partType or action.toolkitWorldOperation~=target.kind
        or action.action or action.started or action._isAddingActions or action.onFailFunc
        or action.additionalTest or action.additionalContext or action.retriggerLastAction or action.toolkitQueueLinked
        or target.queue.current==action or not target.operations.isCommand(action)
        or not upgradeCurrent(target) then return end
    local items,itemTypes={},{}
    for _,saved in ipairs({target.weapon,target.tool,target.part}) do
        items[saved.id],itemTypes[saved.kind]=true,true
    end
    local actor=target.actor
    local contract={knownInputs=true,items=items,itemTypes=itemTypes,targets={},
        hands=actor,equipment=actor,deferred=true,cancelWaiting=true,waitingOrder=true}
    if not target.install then contract.outputTypes={[target.part.kind]=true} end
    target.policy.addContainerResources(contract,target.weaponSource)
    if target.toolSource~=target.weaponSource then target.policy.addContainerResources(contract,target.toolSource) end
    local partSource=target.partSource
    if partSource and partSource~=target.weaponSource and partSource~=target.toolSource then
        target.policy.addContainerResources(contract,partSource)
    end
    return contract
end

local function deferUpgrade(target, binding, scrap)
    local actor,root=target.actor,target.inventory
    local queue=ISTimedActionQueue.queues[actor]
    local operations,policy=Toolkit.ActionQueueOperations,Toolkit.ActionQueuePolicy
    if not pendingEditsRegistered or not Toolkit.Settings.actionQueue() or not queue or #queue.queue==0
        or not operations.commandConstructionTrusted() then return false end
    -- The reviewed native menu uses this selector and does not change inventory
    -- synchronously. Check it again at admission before letting it enqueue gear.
    local tool=root:getFirstTagEvalRecurse(ItemTag.SCREWDRIVER,screwdriverReady)
    if not tool then return false end
    local nativeTarget=target
    target={actor=actor,inventory=root,binding=binding,scrap=scrap,operations=operations,policy=policy,queue=queue,
        weapon=nativeTarget.weapon,part=nativeTarget.part,partType=nativeTarget.partType,tool=ref(tool),
        toolSource=tool:getContainer(),weaponSource=nativeTarget.weapon.item:getContainer(),
        install=nativeTarget.install,kind=nativeTarget.install and 'installWeaponUpgrade' or 'removeWeaponUpgrade'}
    if target.install then target.partSource=target.part.item:getContainer() end
    if not upgradeCurrent(target) then return false end
    local function start(player)
        local action=queue.current
        if player~=actor or not action or action~=queue.queue[1] or pendingUpgrades[action]~=target
            or not action._isAddingActions or action.addActionsFunction~=target.start then return end
        pendingUpgrades[action]=nil
        if not upgradeCurrent(target) or root:getFirstTagEvalRecurse(ItemTag.SCREWDRIVER,screwdriverReady)~=tool then return end
        local part,weapon=target.part.item,target.weapon.item
        if target.install then
            if not part:canAttach(actor,weapon) then return end
        elseif not part:canDetach(actor,weapon) then return end
        scrap.weaponUpgrade(binding.callback,actor,nativeTarget,binding,weapon,part,actor)
    end
    target.start=start
    operations.run(function()
        local action=operations.command(actor,start,{}, {fields={toolkitWorldOperation=target.kind,
            weapon=target.weapon.item,partType=target.partType}})
        pendingUpgrades[action]=target
        ISTimedActionQueue.add(action)
    end)
    return true
end

local function bind(menu, profile, role)
    local name,body=profile[1],profile[2]
    local class,callback=_G[body],menu[name]
    if registrations[name] or not class or not Proof.closure(callback,menuFile)
        or getFirstLineOfClosure(callback)~=profile[role]
        or not Proof.matches('media/lua/shared/TimedActions/'..body..'.lua',profile[3],nil,true) then return end
    local methods={'new','isValid','start','stop','perform','complete'}
    for _,key in ipairs(methods) do
        if not Proof.closure(class[key],body..'.lua') then return end
    end
    local watch=Proof.captureBindings({
        {owner=_G,keys={'ISInventoryPaneContextMenu',body,'getSpecificPlayer','ItemTag'}},
        {owner=menu,keys={'transferIfNeeded','equipWeapon'}},
        {owner=class,keys=methods},
    })
    if not watch then return end
    local binding={class=class,body=body,callback=callback,methods=methods,
        preparation=preparation,matchesBody=matchesBody,observeStarted=observeStarted,paid=paid,admit=admit}
    local install=body=='ISUpgradeWeapon'
    local function wrapper(weapon, part, actor)
        local scrap=Toolkit.ActionQueueWorldScrap
        local inventory=actor and actor:getInventory()
        if not scrap or not inventory or not Toolkit.Settings.automaticRestoration(actor) or not binding.current()
            or not instanceof(weapon,'HandWeapon') or not instanceof(part,'WeaponPart')
            or not carried(actor,weapon,inventory) or (install and not carried(actor,part,inventory))
            or Proof.closure(ISTimedActionQueue.add,'BulkFirearms.lua') then return callback(weapon,part,actor) end
        local target={object=weapon,weapon=ref(weapon),part=ref(part),partType=part:getPartType(),
            install=install,inventory=inventory,actor=actor}
        if deferUpgrade(target,binding,scrap) then return end
        return scrap.weaponUpgrade(callback,actor,target,binding,weapon,part,actor)
    end
    binding.current=function() return menu[name]==wrapper and watch() end
    registrations[name]=wrapper
    menu[name]=wrapper
    if not install then removalBinding=binding end
end

-- Bulk keeps the original native producer and bodies. The adapter only shares
-- identical preparations and records the exact selected part for slot admission.
function Upgrades.queueAttachments(actor,entries)
    local binding,scrap=removalBinding,Toolkit.ActionQueueWorldScrap
    local inventory=actor and actor:getInventory()
    if not binding or not binding.current() or not scrap or not scrap.weaponUpgradeBatch
        or not inventory or not Toolkit.Settings.automaticRestoration(actor) then return false end
    local target={actor=actor,inventory=inventory,weapons={},bodies={}}
    local selectedParts,seen={},{}
    for _,entry in ipairs(entries) do
        local weapon=entry.item
        if instanceof(weapon,'HandWeapon') and Toolkit.BulkActions.safeItem(actor,weapon) then
            if not carried(actor,weapon,inventory) then return false end
            local weaponRef=ref(weapon)
            for _,part in ipairs(entry.parts) do
                local partType=part:getPartType()
                local attached=weapon:getWeaponPart(partType)
                local key=tostring(weaponRef.id)..':'..partType
                if not seen[key] and same(attached,ref(part)) and attached:canDetach(actor,weapon) then
                    seen[key]=true
                    target.weapons[weaponRef.id]=weaponRef
                    target.object=target.object or weapon
                    selectedParts[#selectedParts+1]={weapon=weaponRef,part=ref(attached),partType=partType,
                        actor=actor,inventory=inventory}
                end
            end
        end
    end
    if #selectedParts==0 then return true,0 end
    local function producer()
        local add=ISTimedActionQueue.add
        local preparations={}
        local spec
        ISTimedActionQueue.add=function(action)
            if action.Type==binding.body then
                target.bodies[action]=spec
                action.toolkitIndependentBulk=true
            elseif preparation(action,target)=='gear' then
                local itemSteps=preparations[action.item]
                if not itemSteps then itemSteps={};preparations[action.item]=itemSteps end
                for _,prior in ipairs(itemSteps) do
                    if action.Type==prior.Type and action.character==prior.character
                        and action.srcContainer==prior.srcContainer and action.destContainer==prior.destContainer
                        and action.primary==prior.primary and action.twoHands==prior.twoHands
                        and action.fromHotbar==prior.fromHotbar and action.alwaysTurnOn==prior.alwaysTurnOn then return end
                end
                itemSteps[#itemSteps+1]=action
                if action.Type=='ISInventoryTransferAction' then
                    Toolkit.BulkActions.guardTransfer(action,true)
                end
            end
            return add(action)
        end
        local ok,result=pcall(function()
            for _,selection in ipairs(selectedParts) do
                spec=selection
                binding.callback(selection.weapon.item,selection.part.item,actor)
            end
            return #selectedParts
        end)
        ISTimedActionQueue.add=add
        if not ok then error(result,0) end
        return result
    end
    return scrap.weaponUpgradeBatch(binding.callback,actor,target,binding,producer)
end

function Upgrades.install()
    if not Toolkit.ActionQueueRestoration.prepareOwnHandIntent() then return end
    local menu=ISInventoryPaneContextMenu
    local role
    if Proof.matches(menuPath,3980587789) then role=4
    elseif Proof.matches(menuPath,1708080922) then role=5 end
    if not role or not Proof.closure(menu.equipWeapon,menuFile) or not Proof.closure(menu.transferIfNeeded,menuFile) then return end
    if not pendingEditsRegistered and Toolkit.ActionQueueDefinitions then
        Toolkit.ActionQueueDefinitions.registerBehavior('toolkit.weapon-part-upgrade',{
            types={'ISQueueActionsAction'},
            matches=function(action) return pendingUpgrades[action]~=nil end,
            inspect=inspectPendingUpgrade,
        })
        pendingEditsRegistered=true
    end
    for _,profile in ipairs(profiles) do bind(menu,profile,role) end
end

Events.OnGameStart.Add(Upgrades.install)
return Upgrades
