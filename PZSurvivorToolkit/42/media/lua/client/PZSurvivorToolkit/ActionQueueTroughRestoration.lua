-- The Java world menu chooses a root vessel. Native pouring owns every fluid
-- transfer; only the preparation grip is restored after normal completion.
local Toolkit=PZSurvivorToolkit
local Proof=require 'PZSurvivorToolkit/SourceProof'
local Trough={}
Toolkit.ActionQueueTroughRestoration=Trough
local installed
local methods={'new','isValid','waitToStart','update','serverStart','animEvent','updateAdd',
    'start','stop','perform','complete','getDuration','stopSound'}
local function same(item,input)
    return item and item:getID()==input.id and item:getFullType()==input.kind
        and (isClient() or item==input.item)
end
local function root(target)
    local item=target.inventory:getItemById(target.input.id)
    if same(item,target.input) and item:getContainer()==target.inventory then return item end
end
local function object(target)
    local value=target.object
    if value:getSquare()==target.square and value:getObjectIndex()~=-1
        and value:getFluidContainer()==target.fluid then return value end
end
local function matchesBody(action,target)
    return action.character==target.actor and action.objectTo==object(target)
        and same(action.itemFrom,target.input)
end
local function preparation(action,target)
    local kind=action.Type
    if kind=='ISWalkToTimedAction' or kind=='ISWalkToTimedActionF'
        or kind=='ISPathFindAction' or kind=='ISQueueActionsAction' then return 'ignore' end
    if kind=='ISEquipWeaponAction' and same(action.item,target.input) and action.primary==true
        and action.twoHands~=true and not action.fromHotbar and not action.alwaysTurnOn then return 'gear' end
    -- Java's stock menu enumerates the main inventory only. No vessel pickup,
    -- inventory return, replacement or fluid output becomes a borrowing here.
end
local function close(a,b)return type(a)=='number' and type(b)=='number' and math.abs(a-b)<.0001 end
local function observeStarted(action,target)
    local item= root(target)
    local destination=object(target)
    if not item or not destination or not matchesBody(action,target)
        or target.actor:getPrimaryHandItem()~=item then return end
    local source=item:getFluidContainer()
    if source~=target.source or not source or action.addUnits<=0
        or not close(source:getAmount(),action.itemFromStartAmount)
        or not close(action.itemFromEndingAmount,action.itemFromStartAmount-action.addUnits)
        or not close(action.addUnits,math.min(source:getAmount(),destination:getFluidCapacity()-destination:getFluidAmount())) then return end
    return {amount=source:getAmount(),destination=destination:getFluidAmount(),units=action.addUnits,
        ending=action.itemFromEndingAmount,capacity=destination:getFluidCapacity()}
end
local function paid(action,target,snapshot)
    local item,destination=root(target),object(target)
    if not target.binding.current() or not item or not destination or not matchesBody(action,target)
        or item:getFluidContainer()~=target.source or action.addUnits~=snapshot.units
        or action.itemFromEndingAmount~=snapshot.ending or destination:getFluidCapacity()~=snapshot.capacity then return false end
    -- A terminal receipt alone cannot earn restoration when either endpoint's
    -- exact native debit/credit is missing. Never replay a partial pour.
    return close(item:getFluidContainer():getAmount(),snapshot.ending)
        and close(destination:getFluidAmount(),snapshot.destination+snapshot.units)
        and close(snapshot.amount-snapshot.ending,snapshot.units)
end
function Trough.install()
    if installed then return true end
    if P4TidyUpMeister or getActivatedMods():contains('P4TidyUpMeister')
        or not Toolkit.ActionQueueRestoration.prepareOwnHandIntent() then return end
    local owner,class=ISWorldObjectContextMenu,ISAddFluidFromItemAction
    if not owner or not class or not ISInventoryPaneContextMenu
        or not Proof.matches('media/lua/client/ISUI/ISWorldObjectContextMenu.lua',3294329449,nil,true)
        or not Proof.matches('media/lua/shared/TimedActions/ISAddFluidFromItemAction.lua',4145177734,nil,true) then return end
    local callback=Proof.own(owner,'onAddFluidFromItem')
    if not Proof.closure(callback,'ISWorldObjectContextMenu.lua')
        or not Proof.closure(owner.equip,'ISWorldObjectContextMenu.lua')
        or not Proof.closure(owner.transferIfNeeded,'ISWorldObjectContextMenu.lua') then return end
    for _,key in ipairs(methods) do if not Proof.closure(class[key],'ISAddFluidFromItemAction.lua') then return end end
    local binding={callback=callback,class=class,body='ISAddFluidFromItemAction',effect='trough',methods=methods,
        matchesBody=matchesBody,preparation=preparation,observeStarted=observeStarted,paid=paid}
    local wrapper
    wrapper=function(worldobjects,destination,item,actor,...)
        local scrap=Toolkit.ActionQueueWorldScrap
        if not actor or not destination or not item or not scrap or not scrap.animalCare
            or not binding.current() or not Toolkit.Settings.automaticRestoration(actor)
            or not instanceof(destination,'IsoFeedingTrough') or destination:getObjectIndex()==-1
            or item:getContainer()~=actor:getInventory() or not item:getFluidContainer()
            or not destination:getFluidContainer() then return callback(worldobjects,destination,item,actor,...) end
        local target={actor=actor,inventory=actor:getInventory(),object=destination,square=destination:getSquare(),
            fluid=destination:getFluidContainer(),source=item:getFluidContainer(),effect='trough',
            input={item=item,id=item:getID(),kind=item:getFullType()}}
        return scrap.animalCare(callback,actor,target,binding,worldobjects,destination,item,actor,...)
    end
    local watch=Proof.captureBindings({
        {owner=_G,keys={'ISWorldObjectContextMenu','ISInventoryPaneContextMenu','ISAddFluidFromItemAction','luautils'}},
        {owner=owner,keys={'equip','transferIfNeeded'}},
        {owner=ISInventoryPaneContextMenu,keys={'equipWeapon','transferIfNeeded'}},
        {owner=luautils,keys={'walkAdjObject'}},
        {owner=class,keys=methods},
    })
    if not watch then return end
    binding.current=function()return owner.onAddFluidFromItem==wrapper and watch()end
    binding.wrapper=wrapper
    owner.onAddFluidFromItem=wrapper
    installed=binding
    return true
end
return Trough
