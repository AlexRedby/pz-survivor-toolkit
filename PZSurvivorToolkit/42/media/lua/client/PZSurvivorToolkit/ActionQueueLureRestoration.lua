-- Stock luring owns attraction and bait consumption. Restore only preparation
-- earned by its natural successful end; interrupted bait stays where it is.
local Toolkit=PZSurvivorToolkit
local Proof=require 'PZSurvivorToolkit/SourceProof'
local Lure={}
Toolkit.ActionQueueLureRestoration=Lure
local installed
local running,stops={},{}
local methods={'new','isValid','waitToStart','update','luredAnimal','start','stopSound','stop',
    'perform','serverStop','complete','animEvent','serverStart','getDuration','forceStop'}
local function same(item,input)
    return item and item:getID()==input.id and item:getFullType()==input.kind
        and (isClient() or item==input.item)
end
local function root(target)
    local item=target.inventory:getItemById(target.input.id)
    if same(item,target.input) and item:getContainer()==target.inventory then return item end
end
local function matchesBody(action,target)
    return action.character==target.actor and action.animal==target.object and same(action.item,target.input)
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
local function resource(item)
    local fluid=item:getFluidContainer()
    if fluid then return {input=item,fluid=fluid:getAmount()} end
    if instanceof(item,'Food') then return {input=item,food=item:getHungerChange()} end
    if item:IsDrainable() then return {input=item,uses=item:getCurrentUses()} end
end
local function debit(target,snapshot)
    local item=root(target)
    if item then
        if snapshot.fluid then
            local fluid=item:getFluidContainer()
            return fluid and fluid:getAmount()<snapshot.fluid
        end
        if snapshot.food then return item:getHungerChange()>snapshot.food end
        return snapshot.uses and item:getCurrentUses()<snapshot.uses
    end
    -- Depleted food/feed may leave a native replacement bowl or bag. Neither
    -- that output nor the consumed item acquires an inventory return.
    local original=snapshot.input
    if not snapshot.fluid and original:getContainer()==nil and original:getWorldItem()==nil
        and not target.inventory:getItemWithIDRecursiv(target.input.id) then
        snapshot.spent=target.input
        return true
    end
    return false
end
local function observeStarted(action,target)
    local item=root(target)
    if not item or target.actor:getPrimaryHandItem()~=item or not matchesBody(action,target) then return end
    local snapshot=resource(item)
    if snapshot and not isClient() and not isServer() then
        stops[target.actor]=nil
        running[target.actor]={action=action,actor=target.actor,target=target,snapshot=snapshot,
            queue=ISTimedActionQueue.queues[target.actor],native=action.action}
    end
    return snapshot
end
local function paid(action,target,snapshot,outcome,receipt)
    if not target.binding.current() or not matchesBody(action,target) then return false end
    if isClient() then
        local result=Toolkit.ActionQueueAcknowledgements.lureOutcome(action,receipt)
        if result~='completed' then return false,result~=nil end
    end
    return debit(target,snapshot)
end
local function interrupted(actor)
    return actor:isDead() or actor:isAsleep() or actor:isPlayerMoving()
        or actor:pressedMovement(false) or actor:pressedCancelAction()
end
local function normalStop(action,target,snapshot,queue)
    local proof=stops[target.actor]
    stops[target.actor]=nil
    if not proof or proof.action~=action or proof.queue~=queue or proof.native~=action.action
        or queue.current~=action or queue.queue[1]~=action or interrupted(target.actor)
        or not snapshot or not paid(action,target,snapshot) then return false end
    return true
end
local function boundary(binding)
    local class=binding.class
    local start,update,luredAnimal,stop,perform,forceStop=class.start,class.update,class.luredAnimal,
        class.stop,class.perform,class.forceStop
    local updating,luring
    local function retire(action)
        local actor=action.character
        if running[actor] and running[actor].action==action then running[actor]=nil end
        if stops[actor] and stops[actor].action==action then stops[actor]=nil end
    end
    local function current(entry)
        return entry and binding.current() and entry.action.action==entry.native
            and getmetatable(entry.action)==class and matchesBody(entry.action,entry.target)
            and ISTimedActionQueue.queues[entry.actor]==entry.queue
            and entry.queue.current==entry.action and entry.queue.queue[1]==entry.action
            and not interrupted(entry.actor)
    end
    class.start=function(action,...)
        local ok,result=pcall(start,action,...)
        if not ok then retire(action);error(result,0)end
        local entry=running[action.character]
        if entry and entry.action==action and entry.native==nil and action.action
            and action.action:getTable()==action and action.action:isStarted() then entry.native=action.action end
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
    class.luredAnimal=function(action,animal,...)
        local previous=luring
        local entry=updating
        local bait=entry and root(entry.target)
        luring=nil
        if entry and bait and entry.action==action and current(entry) and bait==entry.actor:getPrimaryHandItem() then
            -- The menu's animal may differ from the closest attracted animal.
            -- Match the exact stock selection without granting a public call
            -- to luredAnimal() normal-stop authority.
            local animals=entry.actor:getLuredAnimals()
            local closest,distance
            for i=0,animals:size()-1 do
                local candidate=animals:get(i)
                local value=candidate:DistTo(entry.actor)
                if not closest or value<distance then closest,distance=candidate,value end
            end
            if animal==closest and distance<=2 then
                luring={entry=entry,before=resource(bait)}
            end
        end
        local ok,result=pcall(luredAnimal,action,animal,...)
        luring=previous
        if not ok then retire(action);error(result,0)end
        return result
    end
    class.stop=function(action,...)
        local witness=luring
        if witness and witness.entry.action==action and current(witness.entry)
            and witness.before and debit(witness.entry.target,witness.before)
            and paid(action,witness.entry.target,witness.entry.snapshot) then
            local entry=witness.entry
            stops[entry.actor]={action=action,queue=entry.queue,native=entry.native}
        end
        local ok,result=pcall(stop,action,...)
        retire(action)
        if not ok then error(result,0)end
        return result
    end
    class.forceStop=function(action,...)
        -- The stock update calls this after its direct successful stop. A
        -- manual forceStop before that branch revokes the private episode.
        retire(action)
        return forceStop(action,...)
    end
    class.perform=function(action,...)
        local ok,result=pcall(perform,action,...);retire(action)
        if not ok then error(result,0)end
        return result
    end
    return function()
        class.start,class.update,class.luredAnimal,class.stop,class.perform,class.forceStop=
            start,update,luredAnimal,stop,perform,forceStop
    end
end
function Lure.install()
    if installed then return true end
    local owner,class=AnimalContextMenu,ISLureAnimal
    if not owner or not class or not ISWorldObjectContextMenu or not ISInventoryPaneContextMenu
        or P4TidyUpMeister or getActivatedMods():contains('P4TidyUpMeister')
        or not Toolkit.ActionQueueRestoration.prepareOwnHandIntent() then return end
    local callback=Proof.own(owner,'onLure')
    if not Proof.closure(callback,'ISAnimalContextMenu.lua')
        or not Proof.matches('media/lua/client/ISUI/Animal/ISAnimalContextMenu.lua',767223807,nil,true)
        or not Proof.matches('media/lua/shared/TimedActions/Animals/ISLureAnimal.lua',2594680686,nil,true)
        or not Proof.matches('media/lua/client/ISUI/ISWorldObjectContextMenu.lua',3294329449,nil,true)
        or not Proof.closure(ISWorldObjectContextMenu.equip,'ISWorldObjectContextMenu.lua')
        or not Proof.closure(ISWorldObjectContextMenu.transferIfNeeded,'ISWorldObjectContextMenu.lua') then return end
    for _,key in ipairs(methods)do
        if key~='forceStop' and not Proof.closure(class[key],'ISLureAnimal.lua') then return end
    end
    if not Proof.closure(class.forceStop,'ISBaseTimedAction.lua') then return end
    local binding={callback=callback,class=class,body='ISLureAnimal',effect='lure',methods=methods,
        matchesBody=matchesBody,preparation=preparation,observeStarted=observeStarted,paid=paid,normalStop=normalStop}
    local wrapper=function(animal,actor,item,...)
        local scrap=Toolkit.ActionQueueWorldScrap
        if not actor or not animal or not item or not scrap or not scrap.animalCare
            or not binding.current() or not Toolkit.Settings.automaticRestoration(actor) then return callback(animal,actor,item,...)end
        local target={actor=actor,inventory=actor:getInventory(),object=animal,effect='lure',
            input={item=item,id=item:getID(),kind=item:getFullType()}}
        return scrap.animalCare(callback,actor,target,binding,animal,actor,item,...)
    end
    local undo=not isClient() and not isServer() and boundary(binding)
    local watch=Proof.captureBindings({{owner=_G,keys={'AnimalContextMenu','ISLureAnimal','ISWorldObjectContextMenu','ISInventoryPaneContextMenu','ISBaseTimedAction'}},
        {owner=class,keys=methods},{owner=ISBaseTimedAction,keys={'forceStop'}},{owner=ISWorldObjectContextMenu,keys={'equip','transferIfNeeded'}},
        {owner=ISInventoryPaneContextMenu,keys={'equipWeapon','transferIfNeeded'}}})
    if not watch then if undo then undo()end;return end
    binding.current=function()return owner.onLure==wrapper and watch()end
    owner.onLure=wrapper;installed=binding
    return true
end
if Events.OnMainMenuEnter then Events.OnMainMenuEnter.Add(function()running,stops={},{}end)end
return Lure
