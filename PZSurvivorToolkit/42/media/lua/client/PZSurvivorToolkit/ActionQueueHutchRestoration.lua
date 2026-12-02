-- The stock UI selects supplies; the native body owns dirt and fluid debits.
local Toolkit=PZSurvivorToolkit
local Proof=require 'PZSurvivorToolkit/SourceProof'
local Hutch={}
local installed
local running,stops={},{}
local methods={'new','isValid','waitToStart','clean','update','start','stop','perform','complete','animEvent','serverStart','getDuration'}
local function usableMop(item) return not item:isBroken() end
local function same(item,saved)
    return item and item:getID()==saved.id and item:getFullType()==saved.kind
        and (isClient() or item==saved.item)
end
local function root(target)
    local item=target.inventory:getItemById(target.input.id)
    if same(item,target.input) and item:getContainer()==target.inventory then return item end
end
local function matchesBody(action,target)
    return action.character==target.actor and action.hutch==target.object and same(action.mop,target.input)
end
local function preparation(action,target)
    local kind=action.Type
    if kind=='ISWalkToTimedAction' or kind=='ISWalkToTimedActionF'
        or kind=='ISPathFindAction' or kind=='ISQueueActionsAction' then return 'ignore' end
    if not same(action.item,target.input) then return end
    if kind=='ISInventoryTransferAction' then
        local policy=Toolkit.ActionQueuePolicy
        if action.destContainer==target.inventory and policy.isOrdinaryTransfer(action)
            and policy.isCarriedContainer(action.srcContainer,target.actor) then return 'gear' end
    elseif kind=='ISEquipWeaponAction' and action.primary==true and not action.twoHands
        and not action.fromHotbar and not action.alwaysTurnOn then return 'gear' end
end
local function observeStarted(action,target)
    local item=root(target)
    if not item or target.actor:getPrimaryHandItem()~=item or not matchesBody(action,target)
        or not action.water then return end
    local fluid=action.water:getFluidContainer()
    local dirt=target.object:getHutchDirt()
    if not fluid or fluid:isEmpty() or dirt<=0 then return end
    local snapshot={water=action.water,amount=fluid:getAmount(),dirt=dirt}
    if not isClient() and not isServer() then
        stops[target.actor]=nil
        running[target.actor]={action=action,actor=target.actor,target=target,snapshot=snapshot,
            queue=ISTimedActionQueue.queues[target.actor],native=action.action}
    end
    return snapshot
end
local function paid(action,target,snapshot,outcome,receipt)
    if not target.binding.current() or not matchesBody(action,target) or not root(target) then return false end
    if isClient() then
        local result=Toolkit.ActionQueueAcknowledgements.hutchOutcome(action,receipt)
        return result=='completed',result~=nil
    end
    local fluid=snapshot.water:getFluidContainer()
    return target.object:getHutchDirt()==0 and snapshot.dirt>0 and fluid
        and fluid:getAmount()<snapshot.amount
end
local function normalStop(action,target,snapshot,queue)
    local proof=stops[target.actor]
    stops[target.actor],running[target.actor]=nil,nil
    if not proof or proof.action~=action or proof.queue~=queue or queue.current~=action or queue.queue[1]~=action
        or proof.native~=action.action or proof.water~=action.water or not proof.water
        or proof.kind=='zero-branch' and proof.water:getFluidContainer():isEmpty()
        or not paid(action,target,snapshot) then return false end
    local actor=target.actor
    return not actor:isDead() and not actor:isAsleep() and not actor:isPlayerMoving()
        and not actor:pressedMovement(false) and not actor:pressedCancelAction()
end
local function boundary(binding)
    local class=binding.class
    local start,update,clean,forceStop,stop,perform=class.start,class.update,class.clean,class.forceStop,class.stop,class.perform
    local updating,cleaning
    local function retire(action)
        local actor=action.character
        if running[actor] and running[actor].action==action then running[actor]=nil end
        if stops[actor] and stops[actor].action==action then stops[actor]=nil end
    end
    class.start=function(action,...)
        local ok,result=pcall(start,action,...)
        if not ok then retire(action);error(result,0)end
        local entry=running[action.character]
        if entry and entry.action==action and not entry.native and binding.current() and action.action
            and action.action:getTable()==action and action.action:isStarted()
            and getmetatable(action)==class and ISTimedActionQueue.queues[entry.actor]==entry.queue
            and entry.queue.current==action and entry.queue.queue[1]==action then entry.native=action.action end
        return result
    end
    class.update=function(action,...)
        local previous=updating
        local entry=running[action.character]
        updating=entry and entry.action==action and entry or nil
        local ok,result=pcall(update,action,...)
        updating=previous
        if not ok then retire(action);error(result,0)end
        return result
    end
    class.clean=function(action,...)
        local previous=cleaning
        local entry=updating
        cleaning=nil
        -- Stock tests available water before testing dirt==0. Remember that
        -- exact branch, rather than treating a public zero-dirt field as an end.
        if entry and entry.action==action and binding.current() and action.hutch:getHutchDirt()==0 then
            local water=action.water
            if not water or water:getFluidContainer():isEmpty() then
                water=entry.actor:getInventory():getFirstWaterFluidSources(true,true)
            end
            if water and not water:getFluidContainer():isEmpty() then cleaning={entry=entry,water=water} end
        end
        local before=entry and entry.action==action and action.hutch:getHutchDirt()
        local water=before and action.water
        if before and (not water or water:getFluidContainer():isEmpty()) then
            water=entry.actor:getInventory():getFirstWaterFluidSources(true,true)
        end
        local amount=water and water:getFluidContainer():getAmount()
        local ok,result=pcall(clean,action,...)
        if ok and before and before>0 and water and action.water==water and amount
            and action.hutch:getHutchDirt()==0 and water:getFluidContainer():getAmount()<amount
            and binding.current() and action.action==entry.native
            and ISTimedActionQueue.queues[entry.actor]==entry.queue and entry.queue.current==action
            and entry.queue.queue[1]==action and root(entry.target)==entry.actor:getPrimaryHandItem()
            and paid(action,entry.target,entry.snapshot) then
            -- Java may reject isValid immediately after the final native debit,
            -- before a later clean() can reach its zero-dirt branch. An explicit
            -- forceStop below revokes this private successful-debit witness.
            stops[entry.actor]={action=action,queue=entry.queue,native=entry.native,water=water,kind='last-debit'}
        end
        cleaning=previous
        if not ok then retire(action);error(result,0)end
        return result
    end
    class.forceStop=function(action,...)
        local witness=cleaning
        stops[action.character]=nil
        if witness then
            local entry=witness.entry
            if entry.action==action and binding.current() and action.action==entry.native
                and ISTimedActionQueue.queues[entry.actor]==entry.queue and entry.queue.current==action
                and entry.queue.queue[1]==action and action.water==witness.water
                and root(entry.target)==entry.actor:getPrimaryHandItem()
                and paid(action,entry.target,entry.snapshot) then
                stops[entry.actor]={action=action,queue=entry.queue,native=entry.native,water=witness.water,kind='zero-branch'}
            end
        end
        return forceStop(action,...)
    end
    class.stop=function(action,...)
        local ok,result=pcall(stop,action,...);retire(action)
        if not ok then error(result,0)end
        return result
    end
    class.perform=function(action,...)
        local ok,result=pcall(perform,action,...);retire(action)
        if not ok then error(result,0)end
        return result
    end
    return function()class.start,class.update,class.clean,class.forceStop,class.stop,class.perform=start,update,clean,forceStop,stop,perform end
end
function Hutch.install()
    if installed or not ISHutchUI or not ISHutchCleanFloor or P4TidyUpMeister
        or getActivatedMods():contains('P4TidyUpMeister')
        or not Toolkit.ActionQueueRestoration.prepareOwnHandIntent() then return end
    local class=ISHutchCleanFloor
    local callback=Proof.own(ISHutchUI,'onCleanFloor')
    if not Proof.closure(callback,'ISHutchUI.lua')
        or not Proof.matches('media/lua/client/ISUI/Hutch/ISHutchUI.lua',850519001,nil,true)
        or not Proof.matches('media/lua/shared/TimedActions/Animals/ISHutchCleanFloor.lua',834386720,nil,true)
        or not Proof.matches('media/lua/client/ISUI/ISWorldObjectContextMenu.lua',3294329449,nil,true)
        or not Proof.closure(ISWorldObjectContextMenu.equip,'ISWorldObjectContextMenu.lua') then return end
    for _,method in ipairs(methods)do if not Proof.closure(class[method],'ISHutchCleanFloor.lua')then return end end
    local binding={callback=callback,class=class,body='ISHutchCleanFloor',methods=methods,effect='hutch',
        matchesBody=matchesBody,preparation=preparation,observeStarted=observeStarted,paid=paid,normalStop=normalStop}
    local wrapper=function(ui,...)
        local actor=ui.chr
        local scrap=Toolkit.ActionQueueWorldScrap
        if getmetatable(ui)~=ISHutchUI or not actor or not ui.hutch or not binding.current()
            or not Toolkit.Settings.automaticRestoration(actor) or not scrap or not scrap.animalCare then return callback(ui,...)end
        local inventory=actor:getInventory()
        local mop=inventory:getFirstTagEvalRecurse(ItemTag.CLEAN_STAINS,usableMop)
        if not mop then return callback(ui,...)end
        local target={actor=actor,inventory=inventory,object=ui.hutch,effect='hutch',
            input={item=mop,id=mop:getID(),kind=mop:getFullType()}}
        return scrap.animalCare(callback,actor,target,binding,ui,...)
    end
    -- Only SP uses a Lua stop witness. Host success comes from its exact
    -- server acknowledgement, so retain every original body callback there.
    local undo=not isClient() and not isServer() and boundary(binding)
    local keys={};for _,name in ipairs(methods)do keys[#keys+1]=name end;keys[#keys+1]='forceStop'
    local watch=Proof.captureBindings({{owner=_G,keys={'ISHutchUI','ISHutchCleanFloor','ItemTag'}},
        {owner=class,keys=keys},{owner=luautils,keys={'walkAdj'}},
        {owner=ISWorldObjectContextMenu,keys={'equip','transferIfNeeded'}}})
    if not watch then if undo then undo()end;return end
    binding.current=function()return ISHutchUI.onCleanFloor==wrapper and watch()end
    ISHutchUI.onCleanFloor=wrapper;installed=binding
end
if Events.OnMainMenuEnter then Events.OnMainMenuEnter.Add(function()running,stops={},{}end)end
return Hutch
