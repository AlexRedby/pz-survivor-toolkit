require 'TimedActions/ISPutOutFire'

local Toolkit=PZSurvivorToolkit
local Proof=require 'PZSurvivorToolkit/SourceProof'
local Extinguisher={}
Toolkit.ActionQueueExtinguisherRestoration=Extinguisher
local installed

local function sameExtinguisher(item,target)
    return item and item:getID()==target.input.id and item:getFullType()==target.input.kind
        and (isClient() or item==target.input.item)
end

local function preparation(action,target)
    if action.Type=='ISEquipWeaponAction' and action.primary==true and not action.twoHands
        and not action.fromHotbar and not action.alwaysTurnOn and sameExtinguisher(action.item,target) then return 'gear' end
end

local function matchesBody(action,target)
    if action.character~=target.actor or action.usesPerSquare~=1 or not sameExtinguisher(action.item,target)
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

local function heldExtinguisher(target)
    local item=target.root:getItemById(target.input.id)
    if sameExtinguisher(item,target) and item:getContainer()==target.root
        and sameExtinguisher(target.actor:getPrimaryHandItem(),target) then return item end
end

local function observeStarted(action,target)
    local item=heldExtinguisher(target)
    if not item or not matchesBody(action,target) or item:getReplaceOnDeplete() then return end
    local before=item:getCurrentUses()
    if before<1 then return end
    return {before=before,disappears=before==1 and item:isDisappearOnUse() and not item:isKeepOnDeplete()}
end

local function observeCompleting(action,target,snapshot)
    local item=heldExtinguisher(target)
    if not item or not target.binding.current() or not matchesBody(action,target)
        or item:getCurrentUses()~=snapshot.before then return end
    local burning={squares={},characters={}}
    for _,square in ipairs(target.area) do
        if getCell():getGridSquare(square:getX(),square:getY(),square:getZ())~=square then return end
        if square:has(IsoFlagType.burning) then burning.squares[#burning.squares+1]=square end
        local moving=square:getMovingObjects()
        for index=0,moving:size()-1 do
            local character=moving:get(index)
            if instanceof(character,'IsoGameCharacter') and character:isOnFire() then
                burning.characters[#burning.characters+1]=character
            end
        end
    end
    snapshot.burning=burning
end

local function putOut(burning)
    if not burning then return false end
    for _,square in ipairs(burning.squares) do
        if not square:has(IsoFlagType.burning) then return true end
    end
    for _,character in ipairs(burning.characters) do
        if not character:isOnFire() then return true end
    end
    return false
end

local function debited(action,target,snapshot)
    if not matchesBody(action,target) then return false end
    local item=target.root:getItemById(target.input.id)
    if item then return sameExtinguisher(item,target) and item:getContainer()==target.root
        and item:getCurrentUses()==snapshot.before-1 end
    return snapshot.disappears and not target.root:getItemWithIDRecursiv(target.input.id)
        and not sameExtinguisher(target.actor:getPrimaryHandItem(),target) and not sameExtinguisher(target.actor:getSecondaryHandItem(),target)
        and (isClient() or action.item:getCurrentUses()==0)
end

local function observeCompleted(action,target,snapshot,succeeded)
    snapshot.paid=succeeded==true and putOut(snapshot.burning) and debited(action,target,snapshot)
    if snapshot.paid and not target.root:getItemById(target.input.id) then snapshot.spent=target.input end
    snapshot.burning=nil
end

local function paid(action,target,snapshot,outcome,receipt)
    if not isClient() then return snapshot.paid==true,true end
    local ack=Toolkit.ActionQueueAcknowledgements
    if outcome~='completed' or not ack or not ack.extinguishOutcome
        or ack.extinguishOutcome(action,receipt)~='completed' then return false,outcome=='completed' end
    if not debited(action,target,snapshot) then return false end
    if not target.root:getItemById(target.input.id) then snapshot.spent=target.input end
    return true,true
end

local function resultVisible(action,target,snapshot)
    return snapshot.before==1 and not action:isValid() and debited(action,target,snapshot)
end

function Extinguisher.install()
    if installed then return true end
    local cursor,class,menu,fire=ISExtinguishCursor,ISPutOutFire,ISWorldObjectContextMenu,FireFighting
    if not cursor or not class or not menu or not fire or P4TidyUpMeister or getActivatedMods():contains('P4TidyUpMeister')
        or not Toolkit.ActionQueueRestoration.prepareOwnHandIntent() then return end
    local ack=Toolkit.ActionQueueAcknowledgements
    if not ack or not Proof.closure(ack.extinguishOutcome,'ActionQueueAcknowledgements.lua') then return end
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
        if not tool or not instanceof(tool,'DrainableComboItem') or tool:getFullType()~='Base.Extinguisher'
            or tool:getContainer()~=root or actor:getPrimaryHandItem()==tool or tool:getReplaceOnDeplete() then
            return callback(self,x,y,z,...)
        end
        local area=self:getSquares(self:getTopLeftOfSquares(x,y,z))
        if #area==0 then return callback(self,x,y,z,...) end
        local target={actor=actor,root=root,object=area[1],square=area[1],area=area,
            input={item=tool,id=tool:getID(),kind=tool:getFullType()}}
        return scrap.extinguisher(callback,actor,target,binding,self,x,y,z,...)
    end
    cursor.create=wrapper
    cursorMethods[#cursorMethods+1]='create'
    watch=Proof.captureBindings({
        {owner=_G,keys={'ISExtinguishCursor','ISPutOutFire','FireFighting','ISWorldObjectContextMenu',
            'P4TidyUpMeister','convertToPZNetTable'}},
        {owner=cursor,keys=cursorMethods},{owner=class,keys=methods},
        {owner=menu,keys={'equip2'}},{owner=fire,keys=fireMethods},
        {owner=Toolkit,keys={'ActionQueueAcknowledgements'}},{owner=ack,keys={'extinguishOutcome'}},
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
