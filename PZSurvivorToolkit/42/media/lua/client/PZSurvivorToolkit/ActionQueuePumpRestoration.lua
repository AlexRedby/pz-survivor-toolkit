require 'TimedActions/ISTakeFuel'
require 'TimedActions/ISInventoryTransferUtil'

local Toolkit=PZSurvivorToolkit
local Proof=require 'PZSurvivorToolkit/SourceProof'
local Pump={}
local installed
local lastFuel={}
local methods={'new','isValid','waitToStart','update','updateUse','start','stop','perform','complete',
    'serverStart','animEvent','getDuration'}

local function sameCan(item,target)
    return item and item:getID()==target.id and item:getFullType()==target.kind
        and (isClient() or item==target.can)
end

local function preparation(action,target)
    if action.Type=='ISPathFindAction' or action.Type=='ISWalkToTimedAction' or action.Type=='ISQueueActionsAction' then
        return 'ignore'
    end
    if not sameCan(action.item,target) then return end
    if action.Type=='ISInventoryTransferAction' and Toolkit.ActionQueuePolicy.isOrdinaryTransfer(action) then
        if target.source~=target.root and action.srcContainer==target.root and action.destContainer==target.source then
            return 'native-return'
        end
        if action.srcContainer==target.source and action.destContainer==target.root then return 'gear' end
    elseif action.Type=='ISEquipWeaponAction' and action.primary==false
        and not action.twoHands and not action.fromHotbar and not action.alwaysTurnOn then
        return 'gear'
    end
end

local function matchesBody(action,target)
    return action.character==target.actor and action.fuelStation==target.object and action.square==target.square
        and sameCan(action.petrolCan,target)
end

local function amountInHand(target)
    if target.object:getObjectIndex()<0 or target.object:getSquare()~=target.square then return end
    local item=target.root:getItemById(target.id)
    if not sameCan(item,target) or item:getContainer()~=target.root
        or not sameCan(target.actor:getSecondaryHandItem(),target) then return end
    local fluid=item:getFluidContainer()
    return fluid and fluid:getAmount(),fluid
end

local function observeStarted(action,target)
    local amount,fluid=amountInHand(target)
    if not matchesBody(action,target) or type(amount)~='number' or type(action.amount)~='number' or action.amount<=0
        or amount~=action.itemStart or type(action.itemTarget)~='number' or action.itemTarget<=amount or action.itemTarget>fluid:getCapacity() then return end
    local snapshot={start=amount,finish=action.itemTarget}
    if not isClient() and not isServer() and action.amount==target.object:getPipedFuelAmount() then
        action[lastFuel]={target=target,snapshot=snapshot}
    end
    return snapshot
end

local function paid(action,target,snapshot)
    local amount,fluid=amountInHand(target)
    return matchesBody(action,target) and action.itemStart==snapshot.start and action.itemTarget==snapshot.finish
        and amount~=nil and math.abs(amount-snapshot.finish)<0.000001 and fluid:contains(Fluid.Petrol)
end

local function observeDepletion(update)
    return function(action)
        local watched,native=action[lastFuel],action.action
        if not watched or not native then return update(action) end
        local target=watched.target
        local wasFueled=target.object:getPipedFuelAmount()>0
        local result=update(action)
        if wasFueled and target.object:getPipedFuelAmount()==0 and action.action==native
            and action.toolkitQueueOperation and not action.toolkitQueueOperation.toolkitCancelled
            and target.binding.current() and paid(action,target,watched.snapshot) then
            local queue=ISTimedActionQueue.queues[action.character]
            if queue and queue.current==action and queue.queue[1]==action
                and not queue.toolkitCancel and not queue.toolkitGroupCancel and not queue.toolkitStopIntent then
                -- The engine is still executing the paid update. Without a
                -- terminal flag its next validity check stops on the empty pump.
                action[lastFuel]=nil
                native:forceComplete()
            end
        end
        return result
    end
end

local function resultVisible(action,target,snapshot)
    return snapshot and paid(action,target,snapshot) and not action:isValid()
end

local function batchEligible(actor,pump,can)
    local fluid=can:getFluidContainer()
    return fluid and pump:getPipedFuelAmount()>0 and not actor:hasFullInventory()
        and (fluid:isEmpty() and not fluid:isInputLocked()
            or fluid:contains(Fluid.Petrol) and fluid:getFreeCapacity()>0 and not can:isBroken())
end

function Pump.install()
    if installed then return true end
    local menu,class=ISWorldObjectContextMenu,ISTakeFuel
    if not menu or not class or P4TidyUpMeister or getActivatedMods():contains('P4TidyUpMeister')
        or not Toolkit.ActionQueueRestoration.prepareOwnHandIntent() then return end
    local callback=Proof.own(menu,'onTakeFuelNew')
    if not Proof.closure(callback,'ISWorldObjectContextMenu.lua')
        or not Proof.matches('media/lua/client/ISUI/ISWorldObjectContextMenu.lua',3294329449,nil,true)
        or not Proof.matches('media/lua/shared/TimedActions/ISTakeFuel.lua',2320098383,nil,true)
        or not Proof.closure(menu.transferIfNeeded,'ISWorldObjectContextMenu.lua') then return end
    for _,key in ipairs(methods) do if not Proof.closure(class[key],'ISTakeFuel.lua') then return end end
    local binding={callback=callback,class=class,body='ISTakeFuel',methods=methods,
        preparation=preparation,matchesBody=matchesBody,observeStarted=observeStarted,paid=paid,resultVisible=resultVisible,batchEligible=batchEligible}
    local wrapper
    wrapper=function(worldobjects,object,list,item,player)
        local actor=getSpecificPlayer(player)
        local scrap=Toolkit.ActionQueueWorldScrap
        if actor and scrap and list and #list>1 and instanceof(object,'IsoObject') and object:getSquare()
            and binding.current() and Toolkit.Settings.automaticRestoration(actor) then
            return scrap.deviceFuelBatch(callback,actor,object,binding,worldobjects,list,item,player)
        end
        local can=(not list or #list==0) and item or list and #list==1 and list[1]
        local source=can and can:getContainer()
        if not actor or not scrap or not source or not source:isInCharacterInventory(actor)
            or not can:getFluidContainer() or not instanceof(object,'IsoObject') or not object:getSquare()
            or not binding.current() or not Toolkit.Settings.automaticRestoration(actor) then
            return callback(worldobjects,object,list,item,player)
        end
        local target={actor=actor,object=object,square=object:getSquare(),root=actor:getInventory(),
            can=can,id=can:getID(),kind=can:getFullType(),source=source}
        return scrap.deviceFuel(callback,actor,target,binding,worldobjects,object,list,item,player)
    end
    local update=class.update
    if not isClient() and not isServer() then class.update=observeDepletion(update) end
    menu.onTakeFuelNew=wrapper
    local watch=Proof.captureBindings({
        {owner=_G,keys={'P4TidyUpMeister','ISWorldObjectContextMenu','ISTakeFuel','ISInventoryPaneContextMenu',
            'ISInventoryTransferUtil','luautils'}},
        {owner=menu,keys={'onTakeFuelNew','transferIfNeeded'}},
        {owner=ISInventoryPaneContextMenu,keys={'equipWeapon','transferIfNeeded'}},
        {owner=ISInventoryTransferUtil,keys={'newInventoryTransferAction'}},
        {owner=luautils,keys={'walkAdj'}},
        {owner=class,keys=methods},
    })
    if not watch then menu.onTakeFuelNew,class.update=callback,update;return end
    binding.current=function() return menu.onTakeFuelNew==wrapper and watch() end
    installed=true
    return true
end

return Pump
