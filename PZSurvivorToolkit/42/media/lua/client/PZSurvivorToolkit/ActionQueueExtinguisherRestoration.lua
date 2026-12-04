require 'TimedActions/ISPutOutFire'

local Toolkit=PZSurvivorToolkit
local Proof=require 'PZSurvivorToolkit/SourceProof'
local Extinguisher={}
Toolkit.ActionQueueExtinguisherRestoration=Extinguisher
local installed

local emptySack='Base.EmptySandbag'
local sacks={['Base.Sandbag']=true,['Base.Gravelbag']=true,['Base.Dirtbag']=true}

local function sameTool(item,target)
    return item and item:getID()==target.input.id and item:getFullType()==target.input.kind
        and (isClient() or item==target.input.item)
end

local function waterAmount(fluid)
    if not fluid then return end
    local amount=fluid:getAmount()
    if amount==0 then return amount end
    local primary=fluid:getPrimaryFluid()
    local kind=primary and primary:getFluidTypeString()
    if (kind=='Water' or kind=='TaintedWater') and amount>0 and amount<math.huge then return amount end
end

local function toolProfile(item)
    if not item then return end
    if instanceof(item,'DrainableComboItem') then
        local kind=item:getFullType()
        if item:isWaterSource() or item:getFluidContainer() then return end
        if kind=='Base.Extinguisher' and not item:getReplaceOnDeplete() then return 1 end
        if sacks[kind] and item:getReplaceOnDepleteFullType()==emptySack then return 1,emptySack end
    elseif item:isWaterSource() and ZomboidGlobals.fireFightingFluidContainerMillilitresPerUse==100
        and waterAmount(item:getFluidContainer()) then
        return 10
    end
end

local wornWaterSources={
    ['Base.CanteenCowboy']='Clothing',['Base.Bag_LeatherWaterBag']='Clothing',
    ['Base.Bag_HydrationBackpack']='InventoryContainer',['Base.Bag_HydrationBackpack_Camo']='InventoryContainer',
    ['Base.KnapsackSprayer_Stowed']='Clothing',
}

local function waterSlot(target,item)
    if target.uses~=10 or not sameTool(item,target) or item:getContainer()~=target.root
        or item:isBroken() or item:getAttachedSlot()~=-1 or item:isForceDropHeavyItem() then return end
    local class=wornWaterSources[target.input.kind]
    if not class or getClassSimpleName(item)~=class or item:hasTag(ItemTag.REPLACE_PRIMARY) then return end
    if class=='Clothing' then
        local slot=target.input.kind=='Base.KnapsackSprayer_Stowed' and ItemBodyLocation.BACK or ItemBodyLocation.SATCHEL
        if item:getCategory()=='Clothing' and not item:hasTag(ItemTag.WEARABLE)
            and item:getBodyLocation()==slot then return slot end
    elseif item:canBeEquipped()==ItemBodyLocation.BACK then return ItemBodyLocation.BACK end
end

local function captureWorn(action,target,item)
    local actor=target.actor
    local slot=waterSlot(target,item)
    local back=actor:getClothingItem_Back()
    if not slot or actor:getPrimaryHandItem()==item or actor:getSecondaryHandItem()==item
        or back and back:hasTag(ItemTag.REPLACE_PRIMARY) then return end
    local inspect=Toolkit.ActionQueueClothing.clothingWornState
    if not Proof.closure(inspect,'ActionQueueClothing.lua') then return end
    local safe,worn=inspect(action,slot)
    if safe and worn==item then return slot end
end

local function mayRestoreWorn(action,target,item,slot)
    local actor=target.actor
    if waterSlot(target,item)~=slot or actor:getPrimaryHandItem()==item or actor:getSecondaryHandItem()==item then return false end
    local inspect=Toolkit.ActionQueueClothing.clothingWornState
    if not Proof.closure(inspect,'ActionQueueClothing.lua') then return false end
    local safe,worn=inspect(action,slot)
    return safe and not worn
end

local function preparation(action,target)
    if action.Type=='ISEquipWeaponAction' and action.primary==true and not action.twoHands
        and not action.fromHotbar and not action.alwaysTurnOn and sameTool(action.item,target) then return 'gear' end
end

local function matchesBody(action,target,replacement)
    if action.character~=target.actor or action.usesPerSquare~=target.uses
        or not (sameTool(action.item,target) or replacement and action.item==replacement)
        or type(action.squares)~='table' then return false end
    for index,square in ipairs(target.area) do
        if action.squares[index]~=square then return false end
    end
    local count=0
    for index,square in pairs(action.squares) do
        if target.area[index]~=square then return false end
        count=count+1
    end
    return count==#target.area
end

local function rootTool(target)
    local item=target.root:getItemById(target.input.id)
    if sameTool(item,target) and item:getContainer()==target.root then return item end
end

local function heldTool(target)
    if sameTool(target.actor:getPrimaryHandItem(),target) then return rootTool(target) end
end

local function observeStarted(action,target)
    local item=heldTool(target)
    if not item or not matchesBody(action,target) then return end
    local uses,replacement=toolProfile(item)
    if uses~=target.uses or replacement~=target.replacementType then return end
    if uses==10 then
        local fluid=item:getFluidContainer()
        local before=waterAmount(fluid)
        if before and before>=1 then return {before=before,fluid=fluid} end
        return
    end
    local before=item:getCurrentUses()
    if before<1 then return end
    return {before=before,disappears=before==1 and (replacement or item:isDisappearOnUse()) and not item:isKeepOnDeplete()}
end

local function heldAmount(item,snapshot)
    if not item then return end
    if not snapshot.fluid then return item:getCurrentUses() end
    local fluid=item:getFluidContainer()
    if fluid==snapshot.fluid or isClient() then return waterAmount(fluid) end
end

local function observeCompleting(action,target,snapshot)
    local item=heldTool(target)
    if not target.binding.current() or not matchesBody(action,target)
        or heldAmount(item,snapshot)~=snapshot.before then return end
    local watched={}
    for _,square in ipairs(target.area) do
        if getCell():getGridSquare(square:getX(),square:getY(),square:getZ())~=square then return end
        local characters={}
        local moving=square:getMovingObjects()
        for index=0,moving:size()-1 do
            local character=moving:get(index)
            if instanceof(character,'IsoGameCharacter') and character:isOnFire() then
                characters[#characters+1]=character
            end
        end
        local burning=square:has(IsoFlagType.burning)
        if burning or #characters>0 then watched[#watched+1]={square=square,burning=burning,characters=characters} end
    end
    snapshot.watched=watched
    if snapshot.disappears and target.replacementType then
        local previous={}
        local items=target.root:getItemsFromFullType(target.replacementType,false)
        for index=0,items:size()-1 do previous[items:get(index):getID()]=true end
        snapshot.previous=previous
    end
end

local function squaresPutOut(watched)
    local count=0
    for _,row in ipairs(watched) do
        local square=row.square
        if getCell():getGridSquare(square:getX(),square:getY(),square:getZ())~=square then return end
        local changed=row.burning and not square:has(IsoFlagType.burning)
        if not changed then
            local occupants=square:getMovingObjects()
            for _,character in ipairs(row.characters) do
                if occupants:contains(character) and not character:isOnFire() then changed=true;break end
            end
        end
        if changed then count=count+1 end
    end
    return count
end

local function waterDebit(snapshot,squares,after)
    if type(after)~='number' or squares<1 or squares>4 or after>=snapshot.before then return false end
    -- Stock useItem reads the rounded float after every adjustment and can
    -- stop inside a square. A full 1 L bottle spends nine doses in B42.22.2.
    local expected=snapshot.before
    for _=1,squares do
        if math.floor(expected*1000/100)<10 then return false end
        for _=1,10 do
            expected=PZMath.clampFloat(expected-0.1,0,snapshot.before)
            if math.floor(expected*1000/100)<1 then break end
        end
    end
    local tolerance=math.min(0.01,math.max(0.000001,expected*0.000004))
    return math.abs(after-expected)<tolerance
end

local function sourceGone(action,target,snapshot)
    return snapshot.disappears and not target.root:getItemWithIDRecursiv(target.input.id)
        and not sameTool(target.actor:getPrimaryHandItem(),target) and not sameTool(target.actor:getSecondaryHandItem(),target)
        and (isClient() or action.item:getCurrentUses()==0)
end

local function exactReplacement(target,id)
    local item=id and target.root:getItemById(id)
    if item and item:getFullType()==target.replacementType and item:getContainer()==target.root then return item end
end

local function newReplacement(target,previous)
    if not previous then return end
    local items=target.root:getItemsFromFullType(target.replacementType,false)
    local output
    for index=0,items:size()-1 do
        local id=items:get(index):getID()
        if not previous[id] then
            if output then return end
            output=exactReplacement(target,id)
        end
    end
    return output
end

local function drained(action,target,snapshot,replacement)
    local item=rootTool(target)
    if item then
        return not replacement and (not target.replacementType or snapshot.before>1)
            and item:getCurrentUses()==snapshot.before-1
    end
    if target.replacementType and not replacement then return false end
    if not sourceGone(action,target,snapshot) then return false end
    snapshot.spent,snapshot.replacement=target.input,replacement
    return true
end

local function observeCompleted(action,target,snapshot,succeeded)
    local watched,previous=snapshot.watched,snapshot.previous
    snapshot.watched,snapshot.previous=nil,nil
    if not watched or succeeded~=true or not matchesBody(action,target) then return end
    local squares=squaresPutOut(watched)
    if not squares or squares<1 then return end
    if snapshot.fluid then
        snapshot.paid=waterDebit(snapshot,squares,heldAmount(rootTool(target),snapshot))
    elseif squares==1 then
        snapshot.paid=drained(action,target,snapshot,newReplacement(target,previous))
    end
end

local function paid(action,target,snapshot,outcome,receipt)
    if not isClient() then return snapshot.paid==true,true end
    local ack=Toolkit.ActionQueueAcknowledgements
    if outcome~='completed' or not ack or not ack.extinguishOutcome
        or ack.extinguishOutcome(action,receipt)~='completed' then return false,outcome=='completed' end
    if not snapshot.fluid and not target.replacementType then
        if not matchesBody(action,target) then return false,true end
        return drained(action,target,snapshot)
    end
    local payment=ack.extinguishPayment(action,receipt)
    if not payment or payment.itemId~=target.input.id or payment.fullType~=target.input.kind
        or payment.usesPerSquare~=target.uses or payment.squares>#target.area then return false,true end
    if snapshot.fluid then
        if not matchesBody(action,target) or payment.kind~='fluid'
            or not waterDebit(snapshot,payment.squares,payment.remainingAmount) then return false,true end
        local after=heldAmount(rootTool(target),snapshot)
        if after and math.abs(after-payment.remainingAmount)<0.00001 then return true,true end
        return false
    end
    if payment.kind~='uses' or payment.squares~=1 or payment.remainingUses~=snapshot.before-1
        or (payment.replacementType~=nil)~=(snapshot.before==1)
        or payment.replacementType and payment.replacementType~=target.replacementType then return false,true end
    local replacement=exactReplacement(target,payment.replacementId)
    -- ReplaceInventoryItemInContainer rewrites the queued body's item field.
    -- Only the canonical output with the receipt's exact ID may stand for it.
    if payment.replacementId and not replacement then return false end
    if not matchesBody(action,target,replacement) then return false,true end
    if drained(action,target,snapshot,replacement) then return true,true end
    return false
end

local function resultVisible(action,target,snapshot)
    if action:isValid() then return false end
    if snapshot.fluid then
        local after=heldAmount(rootTool(target),snapshot)
        return matchesBody(action,target) and after and waterDebit(snapshot,math.floor(snapshot.before-after+0.5),after)
    end
    if snapshot.before~=1 then return false end
    local absent=sourceGone(action,target,snapshot)
    local replacement
    if isClient() and absent and target.replacementType and action.item then
        replacement=exactReplacement(target,action.item:getID())
    end
    -- Before Done this only preserves the admitted native action. The exact
    -- replacement receipt is still required before anything is restored.
    return matchesBody(action,target,replacement) and (absent
        or not target.replacementType and heldAmount(rootTool(target),snapshot)==0),replacement
end

function Extinguisher.install()
    if installed then return true end
    local cursor,class,menu,fire=ISExtinguishCursor,ISPutOutFire,ISWorldObjectContextMenu,FireFighting
    if not cursor or not class or not menu or not fire or P4TidyUpMeister or getActivatedMods():contains('P4TidyUpMeister')
        or not Toolkit.ActionQueueRestoration.prepareOwnHandIntent() then return end
    local ack=Toolkit.ActionQueueAcknowledgements
    if not ack or not Proof.closure(ack.extinguishOutcome,'ActionQueueAcknowledgements.lua')
        or not Proof.closure(ack.extinguishPayment,'ActionQueueAcknowledgements.lua') then return end
    local callback=Proof.own(cursor,'create')
    local cursorMethods={'getSquares','getTopLeftOfSquares'}
    local fireMethods={'isExtinguisher','getExtinguisher','getExtinguisherUses','getWaterUsesInteger'}
    local methods={'new','isValid','start','stop','update','perform','complete','useItem','getDuration'}
    if not Proof.closure(callback,'ISExtinguishCursor.lua')
        or not Proof.matches('media/lua/server/FireFighting/ISExtinguishCursor.lua',3874491681,nil,true)
        or not Proof.matches('media/lua/server/FireFighting/FireFighting.lua',360413207,nil,true)
        or not Proof.matches('media/lua/shared/TimedActions/ISPutOutFire.lua',1716731087,nil,true)
        or not Proof.matches('media/lua/client/ISUI/ISWorldObjectContextMenu.lua',3294329449,nil,true)
        or not Proof.closure(menu.equip2,'ISWorldObjectContextMenu.lua') then return end
    for _,key in ipairs(cursorMethods) do if not Proof.closure(cursor[key],'ISExtinguishCursor.lua') then return end end
    for _,key in ipairs(fireMethods) do if not Proof.closure(fire[key],'FireFighting.lua') then return end end
    for _,key in ipairs(methods) do if not Proof.closure(class[key],'ISPutOutFire.lua') then return end end

    local binding={callback=callback,class=class,body='ISPutOutFire',methods=methods,
        preparation=preparation,matchesBody=matchesBody,observeStarted=observeStarted,
        captureWorn=captureWorn,mayRestoreWorn=mayRestoreWorn,
        observeCompleting=observeCompleting,observeCompleted=observeCompleted,paid=paid,resultVisible=resultVisible}
    local wrapper,watch
    wrapper=function(self,x,y,z,...)
        local actor,scrap=self.character,Toolkit.ActionQueueWorldScrap
        if not actor or not scrap or not binding.current() or not Toolkit.Settings.automaticRestoration(actor)
            or self.getTopLeftOfSquares~=cursor.getTopLeftOfSquares or self.getSquares~=cursor.getSquares then
            return callback(self,x,y,z,...)
        end
        local root,tool=actor:getInventory(),self.extinguisher
        if not fire.isExtinguisher(tool) or not root:contains(tool) then tool=fire.getExtinguisher(actor) end
        local uses,replacement=toolProfile(tool)
        if not uses or tool:getContainer()~=root or actor:getPrimaryHandItem()==tool then
            return callback(self,x,y,z,...)
        end
        local area=self:getSquares(self:getTopLeftOfSquares(x,y,z))
        if #area==0 then return callback(self,x,y,z,...) end
        local target={actor=actor,root=root,object=area[1],square=area[1],area=area,
            uses=uses,replacementType=replacement,input={item=tool,id=tool:getID(),kind=tool:getFullType()}}
        if uses==10 and actor:isEquippedClothing(tool) and not waterSlot(target,tool) then
            return callback(self,x,y,z,...)
        end
        return scrap.extinguisher(callback,actor,target,binding,self,x,y,z,...)
    end
    cursor.create=wrapper
    cursorMethods[#cursorMethods+1]='create'
    watch=Proof.captureBindings({
        {owner=_G,keys={'ISExtinguishCursor','ISPutOutFire','FireFighting','ISWorldObjectContextMenu',
            'P4TidyUpMeister','convertToPZNetTable'}},
        {owner=cursor,keys=cursorMethods},{owner=class,keys=methods},
        {owner=menu,keys={'equip2'}},{owner=fire,keys=fireMethods},
        {owner=Toolkit,keys={'ActionQueueAcknowledgements'}},{owner=ack,keys={'extinguishOutcome','extinguishPayment'}},
    })
    if not watch then cursor.create=callback;return end
    binding.current=function() return cursor.create==wrapper and watch() end
    function Extinguisher.nativeCursorCreate(candidate)
        if candidate==wrapper and binding.current() then return callback end
    end
    installed=true
    return true
end

return Extinguisher
