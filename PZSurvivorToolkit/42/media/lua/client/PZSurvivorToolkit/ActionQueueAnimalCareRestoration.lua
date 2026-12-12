-- The stock menu selects care supplies and the stock body owns every debit,
-- yield and stress response. Only earned tool/container preparation is returned.
local Toolkit=PZSurvivorToolkit
local Proof=require 'PZSurvivorToolkit/SourceProof'
local Preparation=require 'PZSurvivorToolkit/ActionQueueToolPreparation'
local reference,root=Preparation.reference,Preparation.root
local classify,matches=Preparation.classify,Preparation.matches
local Care={}
Toolkit.ActionQueueAnimalCareRestoration=Care
local bindings={}
local waterStops,watering={},{}
local profiles={
    onFeedAnimalFood={body='ISFeedAnimalFromHand',field='food',effect='feed',hash=1504298650,
        methods={'new','isValid','update','start','forceStop','stop','perform','complete','getDuration','stopSound'}},
    onGiveWater={body='ISGiveWaterToAnimal',field='item',effect='water',hash=484325931,
        methods={'new','isValid','waitToStart','update','start','forceStop','stop','perform','complete',
            'animEvent','serverStart','getDuration','stopSound'}},
    onShearAnimal={body='ISShearAnimal',field='shear',effect='shear',hash=3579477921,
        methods={'new','isValid','waitToStart','stress','update','start','forceStop','stop','serverStop',
            'perform','complete','animEvent','serverStart','getDuration','stopSound'}},
    create={body='ISPickupDung',field='item',effect='dung',hash=4224934822,
        methods={'new','isValid','update','start','stop','perform','complete','getDuration','pickUpDung'}},
}
local function careGrip(action,target)
    return action.primary==true and (action.twoHands==true)==(target.effect=='dung')
end
local function preparation(action,target)
    return classify(action,target,careGrip)
end
local function matchesBody(action,target)
    local profile=target.profile
    if action.character~=target.actor or not matches(action[profile.field],target.input) then return false end
    if target.effect=='dung' then return action.sq==target.square and action.radius==target.radius end
    return action.animal==target.object
end
local function stats(animal)
    local values=animal:getStats()
    return values:get(CharacterStat.HUNGER),values:get(CharacterStat.THIRST)
end
local function observeStarted(action,target)
    local item=root(target)
    if not item or target.actor:getPrimaryHandItem()~=item or not matchesBody(action,target) then return end
    if target.effect=='dung' then
        if target.actor:getSecondaryHandItem()~=item then return end
        local squares,dirty={},false
        for x=target.square:getX(),target.square:getX()+target.radius-1 do
            for y=target.square:getY(),target.square:getY()+target.radius-1 do
                local square=getSquare(x,y,target.square:getZ())
                if square then squares[#squares+1]=square;dirty=dirty or square:checkHaveDung() end
            end
        end
        if dirty then return {input=item,squares=squares} end
        return
    end
    local hunger,thirst=stats(target.object)
    local snapshot={input=item,hunger=hunger,thirst=thirst}
    if target.effect=='shear' then snapshot.wool=target.object:getData():getWoolQuantity()
    else
        local fluid=item:getFluidContainer()
        if fluid then snapshot.fluid=fluid:getAmount()
        elseif instanceof(item,'Food') then snapshot.food=item:getHungerChange()
        elseif item:IsDrainable() then snapshot.uses=item:getCurrentUses()
        else return end
    end
    if target.effect=='water' and not isClient() and not isServer() then
        local actor=target.actor
        waterStops[actor]=nil
        watering[actor]={action=action,actor=actor,item=item,animal=target.object,
            queue=ISTimedActionQueue.queues[actor],native=action.action,target=target,snapshot=snapshot}
    end
    return snapshot
end
local function paid(action,target,snapshot,outcome,receipt)
    if not target.binding.current() or not matchesBody(action,target) then return false end
    local item=root(target)
    if target.effect=='dung' then
        if not item then return false end
        for _,square in ipairs(snapshot.squares) do
            if getSquare(square:getX(),square:getY(),square:getZ())~=square or square:checkHaveDung() then return false end
        end
        return true
    end
    if target.effect=='shear' then
        if isClient() then
            local earned=Toolkit.ActionQueueAcknowledgements.shearOutcome(action,receipt)
            return item~=nil and earned=='completed',earned~=nil
        end
        -- Native shearAnimal owns durability, electric charge and wool on the
        -- ground. No wool output or replacement tool becomes a borrowing.
        local wool=target.object:getData():getWoolQuantity()
        return item~=nil and wool<1 and wool<snapshot.wool
    end
    local hunger,thirst=stats(target.object)
    if snapshot.fluid then
        local fluid=item and item:getFluidContainer()
        return fluid and fluid:getAmount()<snapshot.fluid
            and (target.effect~='water' or thirst<=0 or fluid:isEmpty())
            and (hunger<snapshot.hunger or thirst<snapshot.thirst)
    end
    if item then
        if snapshot.food then return hunger<snapshot.hunger and item:getHungerChange()>snapshot.food end
        return snapshot.uses and hunger<snapshot.hunger and item:getCurrentUses()<snapshot.uses
    end
    -- Consumed food/feed is spent input. Native replacement bowls/bags stay
    -- where the game put them and never acquire the consumed item's return.
    local original=snapshot.input
    if target.effect=='feed' and hunger<snapshot.hunger and original:getContainer()==nil
        and original:getWorldItem()==nil and not target.inventory:getItemWithIDRecursiv(target.input.id) then
        snapshot.spent=target.input
        return true
    end
    return false
end
-- SP reports successful final watering through forceStop rather than perform.
-- Preserve the exact stock update's final debit privately; a manual forceStop
-- with identical public fields cannot manufacture this completion proof.
local function normalStop(action,target,snapshot,queue)
    local proof=waterStops[target.actor]
    if proof and proof.action==action then
        -- The queue consumes this classifier once at the native stop entry.
        waterStops[target.actor],watering[target.actor]=nil,nil
    end
    if not proof then return false,'no-proof' end
    if target.effect~='water' or isClient() or isServer() or not target.binding.current() then return false,'binding' end
    if proof.action~=action or proof.queue~=queue or queue.current~=action or queue.queue[1]~=action
        or proof.native~=action.action then return false,'queue' end
    if proof.actor~=target.actor or proof.animal~=target.object or proof.item~=root(target)
        or not matchesBody(action,target) then return false,'body' end
    if proof.item:getFluidContainer():getAmount()~=proof.amount
        or proof.animal:getStats():get(CharacterStat.THIRST)~=proof.thirst then return false,'resource' end
    if not snapshot or not paid(action,target,snapshot) then return false,'payment' end
    if target.actor:isDead() or target.actor:isAsleep() or target.actor:isPlayerMoving()
        or target.actor:pressedMovement(false) or target.actor:pressedCancelAction() then return false,'actor' end
    return true
end
local function waterBoundary(binding)
    local class=binding.class
    local start,update,forceStop,stop,perform=class.start,class.update,class.forceStop,class.stop,class.perform
    local scope
    local function retire(action)
        local actor=action.character
        if watering[actor] and watering[actor].action==action then watering[actor]=nil end
        if waterStops[actor] and waterStops[actor].action==action then waterStops[actor]=nil end
    end
    class.start=function(action,...)
        local ok,result=pcall(start,action,...)
        if not ok then retire(action);error(result,0)end
        local entry=watering[action.character]
        -- Queue.started captures paid preparation before Java allocates the
        -- native action. Its real start supplies that episode's exact identity.
        if entry and entry.action==action and entry.native==nil and binding.current()
            and action.action and action.action:getTable()==action and action.action:isStarted()
            and getmetatable(action)==class and ISTimedActionQueue.queues[entry.actor]==entry.queue
            and entry.queue.current==action and entry.queue.queue[1]==action
            and action.item==entry.item and action.animal==entry.animal and root(entry.target)==entry.item then
            entry.native=action.action
        end
        return result
    end
    class.update=function(action,...)
        local actor=action.character
        local entry=watering[actor]
        local previous=scope
        scope=entry and entry.action==action and entry or nil
        if scope then scope.lastTimer=action.lastTimer end
        -- The reviewed native update has no return values. Keep its failure
        -- visible while clearing the scope without allocating a table per tick.
        local ok,result=pcall(update,action,...)
        scope=previous
        if not ok then watering[actor],waterStops[actor]=nil,nil;error(result,0)end
        return result
    end
    class.forceStop=function(action,...)
        local entry=scope
        local actor=action.character
        watering[actor],waterStops[actor]=nil,nil
        if entry and entry.action==action and binding.current() and action.action==entry.native
            and action.character==entry.actor and action.item==entry.item and action.animal==entry.animal
            and ISTimedActionQueue.queues[entry.actor]==entry.queue and entry.queue.current==action
            and action.lastTimer>entry.lastTimer and root(entry.target)==entry.item
            and entry.actor:getPrimaryHandItem()==entry.item
            and not entry.actor:pressedCancelAction() and not entry.actor:isPlayerMoving()
            and not entry.actor:pressedMovement(false) and paid(action,entry.target,entry.snapshot) then
            local fluid=entry.item:getFluidContainer()
            local amount,thirst=fluid:getAmount(),entry.animal:getStats():get(CharacterStat.THIRST)
            if amount<entry.snapshot.fluid and (thirst<=0 or fluid:isEmpty()) then
                waterStops[entry.actor]={action=action,actor=entry.actor,item=entry.item,animal=entry.animal,queue=entry.queue,
                    native=entry.native,amount=amount,thirst=thirst}
            end
        end
        return forceStop(action,...)
    end
    class.stop=function(action,...)
        -- Base.stop consumes any normal-end proof before the native callback
        -- returns. Explicit interruption retires its unused target as well.
        local ok,result=pcall(stop,action,...)
        retire(action)
        if not ok then error(result,0)end
        return result
    end
    class.perform=function(action,...)
        local ok,result=pcall(perform,action,...)
        retire(action)
        if not ok then error(result,0)end
        return result
    end
    return function()class.start,class.update,class.forceStop,class.stop,class.perform=start,update,forceStop,stop,perform end
end
-- Inventory-menu feeding has no approach and does not equip the food.
-- The actual target is the animal inside the item held in both hands.
-- Capture only direct, solid food. No amount is reserved by the menu.
local function carriedMeal(target)
    local actor,animal,food=target.actor,target.object,target.input.item
    local holder=actor:getPrimaryHandItem()
    if not holder or holder~=actor:getSecondaryHandItem() or not instanceof(holder,'AnimalInventoryItem')
        or holder:getContainer()~=target.inventory or target.inventory:getItemById(holder:getID())~=holder
        or holder:getAnimal()~=animal
        or not instanceof(animal,'IsoAnimal') or animal:isDead() or animal:isExistInTheWorld() or animal:getVehicle()
        or not instanceof(food,'Food') or food:getContainer()~=target.inventory or food:getFluidContainer()
        or root(target)~=food then return end
    local amount=food:getHungerChange()
    if not (amount<0) then return end
    return holder,animal:getAnimalID(),amount
end

local function carriedCurrent(target)
    local holder,id,amount=carriedMeal(target)
    local saved=target.carrier
    return holder and holder==saved.item and matches(holder,saved)
        and id==saved.animalId and amount==saved.amount
end

local function dispatch(binding,actor,object,item,square,radius,...)
    local scrap=Toolkit.ActionQueueWorldScrap
    if not scrap or not scrap.animalCare or not actor or not object or not item or not binding.current()
        or not Toolkit.Settings.automaticRestoration(actor) then return binding.callback(...) end
    local target={actor=actor,inventory=actor:getInventory(),object=object,square=square,radius=radius,
        input=reference(item),effect=binding.effect,profile=binding.profile}
    if binding.effect=='feed' and Toolkit.Settings.actionQueue() then
        local holder,id,amount=carriedMeal(target)
        if holder and id then
            target.carrier=reference(holder)
            target.carrier.animalId,target.carrier.amount=id,amount
        end
    end
    return scrap.animalCare(binding.callback,actor,target,binding,...)
end
local function bind(owner,key,source)
    if bindings[key] then return true end
    local profile=profiles[key]
    local callback,class=Proof.own(owner,key),_G[profile.body]
    local path=profile.effect=='dung' and 'media/lua/shared/TimedActions/'
        or 'media/lua/shared/TimedActions/Animals/'
    if not class or not Proof.closure(callback,source)
        or not Proof.matches(path..profile.body..'.lua',profile.hash,nil,true) then return end
    for _,method in ipairs(profile.methods) do if not Proof.closure(class[method],profile.body..'.lua') then return end end
    local binding={callback=callback,class=class,body=profile.body,methods=profile.methods,profile=profile,effect=profile.effect,
        inputField=profile.field,carriedCurrent=profile.effect=='feed' and carriedCurrent or nil,
        preparation=preparation,matchesBody=matchesBody,observeStarted=observeStarted,paid=paid,normalStop=normalStop}
    local wrapper
    if key=='create' then
        wrapper=function(cursor,x,y,z,...)
            if getmetatable(cursor)~=owner or type(cursor.radius)~='number'
                or cursor.radius%1~=0 or cursor.radius<1 or cursor.radius>3 then return callback(cursor,x,y,z,...) end
            local square=getSquare(x,y,z)
            return dispatch(binding,cursor.character,square,cursor.rake,square,cursor.radius,cursor,x,y,z,...)
        end
    elseif key=='onFeedAnimalFood' or key=='onGiveWater' then
        wrapper=function(actor,animal,item,...)return dispatch(binding,actor,animal,item,nil,nil,actor,animal,item,...)end
    else
        wrapper=function(animal,actor,item,...)return dispatch(binding,actor,animal,item,nil,nil,animal,actor,item,...)end
    end
    local undo=profile.effect=='water' and waterBoundary(binding)
    local watch=Proof.captureBindings({
        {owner=_G,keys={'AnimalContextMenu','ISPickDungCursor',profile.body,'CharacterStat','getSquare'}},
        {owner=class,keys=profile.methods},
        {owner=ISWorldObjectContextMenu,keys={'equip','transferIfNeeded'}},
        {owner=ISInventoryPaneContextMenu,keys={'equipWeapon','transferIfNeeded'}},
    })
    if not watch then if undo then undo()end;return end
    binding.current=function()return owner[key]==wrapper and watch()end
    binding.wrapper=wrapper
    bindings[key]=binding;owner[key]=wrapper
    return true
end
function Care.install()
    if not Toolkit.ActionQueueRestoration.prepareOwnHandIntent() then return end
    if not ISWorldObjectContextMenu or not ISInventoryPaneContextMenu
        or not Proof.matches('media/lua/client/ISUI/ISWorldObjectContextMenu.lua',3294329449,nil,true)
        or not Proof.closure(ISWorldObjectContextMenu.equip,'ISWorldObjectContextMenu.lua')
        or not Proof.closure(ISWorldObjectContextMenu.transferIfNeeded,'ISWorldObjectContextMenu.lua') then return end
    if ISAddFluidFromItemAction and ISWorldObjectContextMenu.onAddFluidFromItem then
        require('PZSurvivorToolkit/ActionQueueTroughRestoration').install()
    end
    if ISHutchUI and ISHutchCleanFloor then
        require('PZSurvivorToolkit/ActionQueueHutchRestoration').install()
    end
    if AnimalContextMenu and Proof.matches('media/lua/client/ISUI/Animal/ISAnimalContextMenu.lua',767223807,nil,true) then
        if ISLureAnimal and AnimalContextMenu.onLure then
            require('PZSurvivorToolkit/ActionQueueLureRestoration').install()
        end
        if ISKillAnimal and AnimalContextMenu.onKillAnimalConfirm then
            require('PZSurvivorToolkit/ActionQueueKillRestoration').install()
        end
        bind(AnimalContextMenu,'onFeedAnimalFood','ISAnimalContextMenu.lua')
        bind(AnimalContextMenu,'onGiveWater','ISAnimalContextMenu.lua')
        bind(AnimalContextMenu,'onShearAnimal','ISAnimalContextMenu.lua')
    end
    if ISPickDungCursor and Proof.matches('media/lua/server/Animal/ISPickDungCursor.lua',213390027,nil,true)
        and Proof.closure(ISInventoryPaneContextMenu.equipWeapon,'ISInventoryPaneContextMenu.lua') then
        bind(ISPickDungCursor,'create','ISPickDungCursor.lua')
    end
end
Events.OnGameStart.Add(Care.install)
if Events.OnMainMenuEnter then Events.OnMainMenuEnter.Add(function()waterStops,watering={},{}end)end
return Care
