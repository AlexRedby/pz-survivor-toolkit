-- Recovery stores constructor intent, never an executable canceled action or its token.
require "TimedActions/ISReadABook"
require "TimedActions/WalkToTimedAction"
require "RadioCom/ISRadioAction"
require "TimedActions/ISDeviceMediaAction"
require "TimedActions/ISDeviceBatteryAction"
require "TimedActions/ISTrimBeard"
require "PZSurvivorToolkit/ActionQueueOperations"
require "Entity/ISEntityUI"
local Proof = require "PZSurvivorToolkit/SourceProof"
local Toolkit = PZSurvivorToolkit
local Grooming = Toolkit.ActionQueueGrooming
local recoverTrim = Grooming and Grooming.canRecoverTrim
local Recovery = {}
Toolkit.ActionQueueRecoveryAdapters = Recovery
local pins = {}
local enqueueRead,enqueueConsumption,enqueueHandcraft,enqueueMenuHandcraft,plainRecord,copy
local ItemAdapters = Toolkit.ActionQueueItemEditAdapters
local foodEdit = ItemAdapters and ItemAdapters.food
local drinkEdit = ItemAdapters and ItemAdapters.drink
local consumeClasses = {food=ISEatFoodAction, drink=ISDrinkFluidAction}
local utensilEatType = {Can=true,Candrink=true,["2hand"]=true,Plate=true,["2handbowl"]=true}
local base=ISBaseTimedAction
local baseBegin,baseStop=base.begin,base.stop
local Craft=Toolkit.ActionQueueCraft
local craftBinding=Craft and Craft.recoveryBinding
local watchInventoryStop=Craft and Craft.watchInventoryStop
local handcraftClass=ISHandcraftAction
local menu=ISInventoryPaneContextMenu
local menuProducer=menu and menu.OnNewCraft
local menuCompletion=menu and menu.OnNewCraftComplete
local entity=ISEntityUI
local menuStart=entity and entity.HandcraftStart
local logicClass=HandcraftLogic
local logicNew=logicClass and logicClass.new
local lineOf=getFirstLineOfClosure
local queueClass=ISTimedActionQueue
local menuMarker={}
local menuWrapper,menuAdd
local sourceMenu="ISInventoryPaneContextMenu.lua"
local menuPath="media/lua/client/ISUI/"..sourceMenu
local sheetRopeScript="craftRecipeCraftSheetRope{timedAction=Making,time=50,Tags=InHandCraft;CanBeDoneInDark,inputs{item1[Base.Sheet],}outputs{item1Base.SheetRope,}}"
local lifecycle = {"new", "begin", "create", "adjustMaxTime", "isValid", "isValidStart", "waitToStart", "start", "update",
    "stop", "perform", "complete", "getDuration", "serverStart", "serverStop", "animEvent", "forceComplete", "forceStop",
    "forceCancel", "invoke", "interruptWaitToStart"}
local own = {
    read = {"isValid", "isUsingTimeout", "update", "doHaloText", "checkMultiplier", "checkLevel", "start", "stop", "perform",
        "startLoadingPrintMediaTextures", "displayPrintMedia", "revealPrintMediaLocationsOnMap", "complete", "animEvent",
        "isBook", "serverStart", "getDuration", "new"},
    walk = {"isValid", "update", "start", "stop", "perform", "setOnComplete", "new"},
}
local files = {read = "ISReadABook.lua", walk = "WalkToTimedAction.lua"}
local classes = {read = ISReadABook, walk = ISWalkToTimedAction}
local modes = {ToggleOnOff=true, SetVolume=true, SetChannel=true, MuteVolume=true, UnMuteVolume=true,
    MuteMicrophone=true, TogglePlayMedia=true}
local function finite(value) return type(value)=="number" and value==value and value>-math.huge and value<math.huge end
local function integer(value) return finite(value) and value%1==0 end
local function pinned(path, value, mod)
    local key = (mod or "")..":"..path
    if pins[key] == nil then pins[key] = Proof.matches(path,value,mod,true) end
    return pins[key]
end
local function clearCallbacks(action,inventoryContext)
    return not action.onStartFunc and (not action.onCompleteFunc or inventoryContext and action.onCompleteFunc==menuCompletion)
        and not action.onCancelFunc and not action.onFailFunc
        and not action.additionalTest and not action.additionalContext and not action.retriggerLastAction
        and not action._isAddingActions and not action.toolkitQueueLinked
end
local function nativeClass(action, kind)
    local class = classes[kind]
    if _G[kind=="read" and "ISReadABook" or "ISWalkToTimedAction"]~=class or getmetatable(action)~=class
        or action.Type~=class.Type or not clearCallbacks(action) or ISBaseTimedAction~=base
        or not pinned("media/lua/shared/TimedActions/ISBaseTimedAction.lua",3104185167)
        or not pinned(kind=="read" and "media/lua/shared/TimedActions/ISReadABook.lua"
            or "media/lua/client/TimedActions/WalkToTimedAction.lua",kind=="read" and 422821682 or 2037641019) then return false end
    local baseSeen={}
    for name,callback in pairs(base) do
        if type(callback)=="function" and name~="derive" then
            if baseSeen[callback] then return false end
            baseSeen[callback]=true
            if not Proof.closure(callback,"ISBaseTimedAction.lua") then
                local policy=Toolkit.ActionQueuePolicy
                if (name~="begin" and name~="stop") or not Proof.closure(callback,"ActionQueue.lua")
                    or not policy or not policy.matchesNative(action) then return false end
            end
        end
    end
    if not Proof.closure(base.new,"ISBaseTimedAction.lua") then return false end
    -- Kahlua rawget searches ancestors; only this own-field pass proves
    -- child ownership and distinguishes inherited lifecycle callbacks.
    local methods={}
    for name,callback in pairs(class) do if type(callback)=="function" then methods[name]=callback end end
    local seen = {}
    for _, name in ipairs(own[kind]) do
        local callback=methods[name]
        if type(callback)~="function" or seen[callback] or action[name]~=callback then return false end
        seen[callback]=true
        if not Proof.closure(callback,files[kind]) then
            local policy=Toolkit.ActionQueuePolicy
            local allowed=false
            if kind=="read" and name=="animEvent" and Proof.closure(callback,"MPFastForward_ReadFix.lua") then
                allowed=pinned("media/lua/server/MPFastForward_ReadFix.lua",598888215,"MPFastForward")
            elseif kind=="read" and name=="complete" and Proof.closure(callback,"CustomLightSwitch_ReadFix.lua") then
                -- This exact wrapper always delegates native completion; its
                -- additional recipe/sync/halo branch belongs only to this magazine.
                allowed=instanceof(action.item,"InventoryItem") and action.item:getFullType()~="Base.Mag_LightSwitch"
                    and pinned("media/lua/shared/TimedActions/CustomLightSwitch_ReadFix.lua",3025062156,"CustomLightSwitch")
            end
            if not allowed or not policy or not policy.matchesNative(action) then return false end
        end
    end
    for name,callback in pairs(methods) do
        if name~="derive" and not seen[callback] then return false end
    end
    for _,name in ipairs(lifecycle) do
        local callback=class[name]
        if action[name]~=callback then return false end
        if callback and not methods[name] and not Proof.closure(callback,"ISBaseTimedAction.lua") then
            local policy=Toolkit.ActionQueuePolicy
            if (name~="begin" and name~="stop") or not Proof.closure(callback,"ActionQueue.lua")
                or not policy or not policy.matchesNative(action) then return false end
        end
    end
    for name,callback in pairs(action) do if type(callback)=="function" and callback~=class[name] then return false end end
    return true
end
local function probe(kind, character, item)
    return setmetatable({Type=classes[kind].Type,character=character,item=item},classes[kind])
end
local function itemIntent(record,item)
    if not instanceof(item,"InventoryItem") or not integer(item:getID()) or type(item:getFullType())~="string"
        or not instanceof(item:getContainer(),"ItemContainer") then return false end
    record.itemId,record.itemType,record.container=item:getID(),item:getFullType(),item:getContainer()
    return record.container:getItemById(record.itemId)==item and item:getContainer()==record.container
end
local function pageBook(item,character,active)
    if not instanceof(item,"InventoryItem") or not finite(item:getNumberOfPages()) or item:getNumberOfPages()<=0
        or item:getIsCraftingConsumed() or item:getFullType()=="Base.Mag_LightSwitch" then return false end
    local pages=character:getAlreadyReadPages(item:getFullType())
    if not finite(pages) or pages<0 or pages>=item:getNumberOfPages() then return false end
    -- Only skill books have an audited continuously persisted active resume here.
    -- Generic literature may reveal maps or pay its effects at completion.
    return not active or SkillBook and SkillBook[item:getSkillTrained()]~=nil
end
local function target(record,device,data)
    if not (instanceof(device,"IsoTelevision") or instanceof(device,"IsoRadio")) or not instanceof(data,"DeviceData")
        or device:getObjectIndex()<0 or not device:getSquare() or device:getDeviceData()~=data
        or data:getParent()~=device or not data:isIsoDevice() or data:isVehicleDevice() then return false end
    record.device,record.data,record.square=device,data,device:getSquare()
    return true
end
local function liveTarget(record)
    local device,data=record.device,record.data
    return device and data and device:getSquare()==record.square and device:getObjectIndex()>=0
        and device:getDeviceData()==data and data:getParent()==device and data:isIsoDevice() and not data:isVehicleDevice()
        and record.square:getObjects():contains(device)
end
local function radioTrusted(action)
    local adapters=Toolkit.ActionQueueEditAdapters
    return adapters and adapters.radioCallbacksTrusted and adapters.radioCallbacksTrusted(action)
end
local function mediaTrusted(action)
    local media=Toolkit.ActionQueueMedia
    return media and media.isInstalled and media.isInstalled()
        and (action.isRemove and media.matchesEject(action) or not action.isRemove and media.matches(action))
end
local function transferTrusted(action)
    local adapters=Toolkit.ActionQueueItemEditAdapters
    return adapters and adapters.transfer and adapters.transfer(action)~=nil
end
local function trimTrusted(action)
    return Grooming and Toolkit.ActionQueueGrooming==Grooming and Grooming.canRecoverTrim==recoverTrim
        and type(recoverTrim)=="function" and Proof.closure(recoverTrim,"ActionQueueGrooming.lua")
        and recoverTrim(action)==true
end
-- Only directly carried native bodies without preparation/return or an
-- unmodeled replacement are eligible. Reuse the edit adapters' source and
-- wrapper proofs without authorizing any new in-flight edits.
local function consumptionState(action,kind)
    local class=consumeClasses[kind]
    local actor,item=action.character,action.item
    local root=actor:getInventory()
    if not class or getmetatable(action)~=class or action.Type~=class.Type or not clearCallbacks(action)
        or not instanceof(item,"InventoryItem") or item:getContainer()~=root
        or action.useUtensil~=false or action.stopOnWalk~=false or action.stopOnRun~=true
        or action.stopOnAim~=false or action.ignoreHandsWounds~=true or action.eatAudio~=0
        or action.fromRelaunch or not finite(action.percentage) or action.percentage<=0 or action.percentage>1
        or not finite(action.maxTime) or action.maxTime<=0 or not ItemAdapters
        or Toolkit.ActionQueueItemEditAdapters~=ItemAdapters then return end
    if kind=="food" then
        local eatType=item:getEatType()
        if action.container~=root or utensilEatType[eatType] or ItemAdapters.food~=foodEdit
            or not Proof.closure(foodEdit,"ActionQueueItemEditAdapters.lua") then return end
        local edit,output=foodEdit(action)
        if not edit or output or item:getReplaceOnUse() or item:getScriptItem():getReplaceOnUse() then return end
        return {portion=action.percentage,hunger=item:getHungChange(),baseHunger=item:getBaseHunger(),
            eatType=eatType,cooked=item:isCooked()}
    end
    local fluid=item:getFluidContainer()
    if ItemAdapters.drink~=drinkEdit or not Proof.closure(drinkEdit,"ActionQueueItemEditAdapters.lua")
        or not drinkEdit(action) or fluid:getFilledRatio()~=action.startRatio then return end
    return {portion=action.percentage,fluidAmount=fluid:getAmount(),fluidCapacity=fluid:getCapacity(),startRatio=action.startRatio}
end

local function consumptionKind(kind)
    return kind=="food" or kind=="drink"
end

local function consumptionCandidate(character,item,record)
    local class=consumeClasses[record.kind]
    if not class or record.singleton~=true or record.container~=character:getInventory()
        or not item or item:getContainer()~=record.container then return end
    local candidate=setmetatable({Type=class.Type,character=character,item=item,container=record.container,
        maxTime=1,percentage=record.portion,eatAudio=0,useUtensil=false,stopOnWalk=false,stopOnRun=true,
        stopOnAim=false,ignoreHandsWounds=true},class)
    if record.kind=="drink" then
        if not finite(record.startRatio) or not finite(record.portion) then return end
        candidate.fluidContainer=item:getFluidContainer()
        candidate.startRatio=record.startRatio
        candidate.endRatio=record.startRatio*(1-record.portion)
        candidate.targetConsumedRatio=candidate.startRatio-candidate.endRatio
        candidate.consumedRatio=0
    end
    local state=consumptionState(candidate,record.kind)
    if not state or state.hunger~=record.hunger or state.baseHunger~=record.baseHunger or state.cooked~=record.cooked
        or state.eatType~=record.eatType or state.fluidAmount~=record.fluidAmount
        or state.fluidCapacity~=record.fluidCapacity or state.startRatio~=record.startRatio then return end
    if record.kind=="food" or Proof.closure(class.isValidStart,"ISDrinkFluidAction.lua") then
        if character:getMoodles():getMoodleLevel(MoodleType.FOOD_EATEN)>=3 then return end
    end
    return class
end

local function handcraftRecipe()
    local recipe=getScriptManager():getCraftRecipe("CraftSheetRope")
    if not instanceof(recipe,"CraftRecipe") or recipe:getScriptObjectFullType()~="Base.CraftSheetRope"
        or recipe:isCanBeDoneFromFloor() or recipe:isAnySurfaceCraft() then return end
    local bodies=recipe:getLoadedScriptBodies()
    if not bodies or bodies:size()~=2 or bodies:get(0)~="pz-vanilla"
        or bodies:get(1):gsub("%s+","")~=sheetRopeScript then return end
    local input=recipe:getInputs():get(0)
    local index=recipe:getIndexForIO(input)
    if not integer(index) or index<0 or recipe:getIOForIndex(index)~=input then return end
    return recipe,input,index
end

local function handcraftItem(character,item,input)
    local root=character:getInventory()
    if not instanceof(item,"InventoryItem") or item:getFullType()~="Base.Sheet"
        or item:getContainer()~=root or item:getWorldItem() or item:getIsCraftingConsumed() or item:isFavorite()
        or item:getCurrentUses()~=1 or item:getFluidContainer() or item:isBroken()
        or character:isEquipped(item) or item:getEquipParent() or item:getAttachedSlot()>=0 then return false end
    local script=item:getScriptItem()
    return instanceof(script,"Item") and tostring(script:getItemType())=="base:normal" and input:containsItem(script)
        and not script:getReplaceOnUse() and not script:getReplaceOnDeplete() and not script:getOnBreak()
        and not script:hasComponents()
end

local function handcraftTrusted(action,inventoryContext)
    if not Craft or Toolkit.ActionQueueCraft~=Craft or Craft.recoveryBinding~=craftBinding
        or not Proof.closure(craftBinding,"ActionQueueCraft.lua") or ISHandcraftAction~=handcraftClass
        or not handcraftClass or not clearCallbacks(action,inventoryContext) or action.craftStarted~=false
        or action.logic or action.force or action.craftBench or action.isoObject or action.recipeItem
        or action.eatPercentage~=0 or action.variableInputRatio~=1
        or action.stopOnWalk~=true or action.stopOnRun~=true or action.stopOnAim~=false
        or not finite(action.maxTime) or action.maxTime<=0 or ISBaseTimedAction~=base
        or base.begin~=baseBegin or base.stop~=baseStop or action.begin~=baseBegin
        or not (Proof.closure(baseBegin,"ActionQueue.lua") or Proof.closure(baseBegin,"ISBaseTimedAction.lua"))
        or not (Proof.closure(baseStop,"ActionQueue.lua") or Proof.closure(baseStop,"ISBaseTimedAction.lua"))
        or not pinned("media/lua/shared/TimedActions/ISBaseTimedAction.lua",3104185167)
        or not craftBinding(action,inventoryContext) then return false end
    for _, name in ipairs({"new","create","adjustMaxTime","beginAddingActions","endAddingActions",
        "setOverrideHandModels","setActionAnim","setAnimVariable","getJobDelta"}) do
        if not Proof.closure(base[name],"ISBaseTimedAction.lua")
            or name~="new" and action[name]~=base[name] then return false end
    end
    return true
end

local function fixedHandcraftItem(action,inventoryContext)
    if not handcraftTrusted(action,inventoryContext) then return end
    local recipe,input,index=handcraftRecipe()
    local actor,containers=action.character,action.containers
    if not recipe or action.craftRecipe~=recipe or action.actionScript~=recipe:getTimedActionScript()
        or not instanceof(containers,"List") then return end
    local root=actor:getInventory()
    if inventoryContext then
        if not containers:contains(root) then return end
    elseif containers:size()~=1 or containers:get(0)~=root then return end
    local selected=action.manualInputs
    if type(selected)~="table" or getmetatable(selected) then return end
    for key in pairs(selected) do if key~=index then return end end
    local values=selected[index]
    if not instanceof(values,"List") or values:size()~=1 then return end
    local item=values:get(0)
    if (inventoryContext or action.items) and (not instanceof(action.items,"List") or action.items:size()~=1
        or action.items:get(0)~=item) then return end
    if handcraftItem(actor,item,input) then return item end
end

local function menuBindings(wrapper)
    if not menu or ISInventoryPaneContextMenu~=menu or not entity or ISEntityUI~=entity
        or not watchInventoryStop or Craft.watchInventoryStop~=watchInventoryStop
        or not wrapper or menu.OnNewCraft~=wrapper or not Proof.closure(wrapper,"TorchRefillReturn.lua")
        or ISTimedActionQueue~=queueClass or menuWrapper and (menuWrapper~=wrapper or queueClass.add~=menuAdd)
        or HandcraftLogic~=logicClass or not logicNew or logicClass.new~=logicNew
        or not lineOf or getFirstLineOfClosure~=lineOf or entity.HandcraftStart~=menuStart
        or menu.OnNewCraftComplete~=menuCompletion
        or not Proof.closure(menuStart,"ISEntityUI.lua") or lineOf(menuStart)~=108
        or not pinned("media/lua/client/Entity/ISEntityUI.lua",1804788353)
        or not Proof.closure(menuProducer,sourceMenu) or not Proof.closure(menuCompletion,sourceMenu) then return false end
    local line=lineOf(menuProducer)
    if line==3927 then
        return lineOf(menuCompletion)==3977 and pinned(menuPath,3915068916)
    end
    -- Keep stock and effective CleanUI bindings separate.
    return line==3421 and lineOf(menuCompletion)==3471 and pinned(menuPath,2963565921)
end

local function menuOwner(action,owner)
    return action.force==false and action.onCompleteFunc==menuCompletion and action.onCompleteTarget==owner
        and not action.onCompleteArgs and not action.onStartTarget and not action.onCancelTarget
        and instanceof(owner,"HandcraftLogic") and owner:getPlayer()==action.character
        and owner:getRecipe()==action.craftRecipe and not owner:getIsoObject() and not owner:getCraftBench()
        and owner:getContainers()==action.containers and owner:isManualSelectInputs()
        and owner:isCraftActionInProgress() and owner:getCraftActionTable()==action
end

local function bindMenuOwner(action,owner,itemId,container)
    local binding={owner=owner,itemId=itemId,container=container,itemType="Base.Sheet"}
    local retired=watchInventoryStop(action,owner,binding)
    binding[menuMarker]=function(candidate,handle)
        if candidate==action and handle==binding and handle.owner==owner and handle.itemId==itemId
            and handle.container==container and handle.itemType=="Base.Sheet" then return retired end
    end
    return binding
end

local function menuStopReceipt(action,binding)
    if type(binding)~="table" or getmetatable(binding) then return end
    local check=binding[menuMarker]
    if Proof.closure(check,"ActionQueueRecoveryAdapters.lua","transient") then return check(action,binding) end
end

local function menuItem(action)
    local binding=action.toolkitInventoryCraft or action.toolkitRecoveredInventoryCraft
    local retired=menuStopReceipt(action,binding)
    if not retired or not menuBindings(menuWrapper) or not menuOwner(action,binding.owner) then return end
    local item=fixedHandcraftItem(action,true)
    if item and item:getID()==binding.itemId then return item,retired end
end

local function watchMenu(wrapper,native,item,recipe,playerNum,all)
    if not Toolkit.Settings.actionQueue() or all~=false or native~=menuProducer or not menuBindings(wrapper) then return end
    local add=queueClass.add
    if not (Proof.closure(add,"ActionQueueOperations.lua") or Proof.closure(add,"ActionQueueTidyIntent.lua")) then return end
    local player=getSpecificPlayer(playerNum)
    local expected,input=handcraftRecipe()
    if not player or not expected or recipe~=expected or not handcraftItem(player,item,input)
        or player:getInventory():getItemById(item:getID())~=item then return end
    local queue=queueClass.queues[player]
    local list=queue and queue.queue
    local current=queue and queue.current
    if current and list[1]==current then return queue,list,current,#list,add end
end

local function bindMenu(queue,list,current,count,item,wrapper,add)
    if queueClass.queues[queue.character]~=queue or queue.queue~=list or queue.current~=current
        or list[1]~=current or #list~=count+1 or queueClass.add~=add or not menuBindings(wrapper) then return end
    local action=list[count+1]
    if action.character~=queue.character or action.action or action.started or action.force~=false
        or fixedHandcraftItem(action,true)~=item then return end
    local owner=action.onCompleteTarget
    if not menuOwner(action,owner) then return end
    local first,last=Toolkit.ActionQueueOperations.bounds(queue,action)
    if first==count+1 and last==first then
        menuWrapper,menuAdd=wrapper,add
        action.toolkitInventoryCraft=bindMenuOwner(action,owner,item:getID(),item:getContainer())
    end
end

-- The wrapper calls the ordinary producer exactly once. It may add a single
-- waiting body before it registers the context owner and returns.
function Recovery.runInventoryHandcraft(wrapper,native,item,recipe,playerNum,all,...)
    local ok,queue,list,current,count,add=pcall(watchMenu,wrapper,native,item,recipe,playerNum,all)
    local result=native(item,recipe,playerNum,all,...)
    if ok and queue then pcall(bindMenu,queue,list,current,count,item,wrapper,add) end
    return result
end

-- A record cannot be retargeted to a different Sheet or copied to shed its
-- pending cleanup. A validated command gets its own, already released intent.
local function bindMenuRecord(record,retired)
    local actor,root,id=record.character,record.container,record.itemId
    record.inventoryCraftIntent=function(candidate)
        return candidate==record and candidate.character==actor and candidate.container==root
            and candidate.itemId==id and candidate.itemType=="Base.Sheet" and candidate.singleton==true
            and candidate.kind=="inventory-handcraft" and (not retired or retired()) and menuMarker
    end
end

local function liveHandcraft(character,item,record)
    local recipe,input,index=handcraftRecipe()
    if not recipe or record.singleton~=true or record.container~=character:getInventory()
        or not handcraftItem(character,item,input) then return end
    -- The inventory producer asks HandcraftStart to validate the fresh logic.
    -- Only the direct constructor needs the extra empty-hand restriction.
    if record.kind~="inventory-handcraft" and (character:getPrimaryHandItem() or character:getSecondaryHandItem()) then return end
    local candidate=setmetatable({Type="ISHandcraftAction",character=character,craftRecipe=recipe,
        craftStarted=false,variableInputRatio=1,eatPercentage=0,stopOnWalk=true,stopOnRun=true,stopOnAim=false,
        maxTime=1},handcraftClass)
    if handcraftTrusted(candidate) then return recipe,index end
end

local function capture(action,active)
    if type(action)~="table" or not instanceof(action.character,"IsoPlayer") then return nil,"unsupported" end
    local context=action.Type=="ISHandcraftAction" and action.onCompleteFunc==menuCompletion and menuCompletion~=nil
    if not clearCallbacks(action,context) then return nil,"unsupported" end
    local record={version=1,character=action.character}
    if action.Type=="ISQueueActionsAction" and not active and not action.action then
        local operations=Toolkit.ActionQueueOperations
        local command=action.toolkitQueueCommand
        if operations and operations.isCommand(action) and plainRecord(command.snapshot,action.character) then
            local kind=command.snapshot.kind
            if (kind=="read" and command.callback==enqueueRead)
                or (consumptionKind(kind) and command.callback==enqueueConsumption)
                or (kind=="handcraft" and command.callback==enqueueHandcraft)
                or (kind=="inventory-handcraft" and command.callback==enqueueMenuHandcraft) then return copy(command.snapshot) end
        end
        local approach=Toolkit.ActionQueueApproach
        local intent=approach and approach.capture(action)
        if intent then record.kind,record.approach="approach",intent;return record end
        return nil,"unsupported"
    end
    if action.Type=="ISReadABook" then
        if not active and (action.action or action.started) then return nil,"active" end
        if not nativeClass(action,"read") or not itemIntent(record,action.item)
            or not pageBook(action.item,action.character,active) then return nil,"unsupported" end
        if action.ignoreHandsWounds~=true or action.forceProgressBar~=true or action.caloriesModifier~=0.5 then return nil,"unsupported" end
        record.kind,record.active="read",active==true
    else
        if active or action.action or action.started then return nil,"active" end
        if action.Type=="ISEatFoodAction" or action.Type=="ISDrinkFluidAction" then
            local kind=action.Type=="ISEatFoodAction" and "food" or "drink"
            local state=consumptionState(action,kind)
            if not state or not itemIntent(record,action.item) then return nil,"unsupported" end
            record.kind,record.singleton=kind,true
            for key,value in pairs(state) do record[key]=value end
        elseif action.Type=="ISHandcraftAction" then
            local item,retired
            if context then item,retired=menuItem(action) else item=fixedHandcraftItem(action) end
            if not itemIntent(record,item) then return nil,"unsupported" end
            record.kind,record.singleton=context and "inventory-handcraft" or "handcraft",true
            if context then bindMenuRecord(record,retired) end
        elseif action.Type=="ISTrimBeard" then
            if not trimTrusted(action) or not itemIntent(record,action.item) then return nil,"unsupported" end
            record.kind,record.beardStyle,record.singleton="trim",action.beardStyle,true
        elseif action.Type=="ISWalkToTimedAction" then
            if not nativeClass(action,"walk") or not instanceof(action.location,"IsoGridSquare") or action.maxTime~=-1
                or action.stopOnWalk~=false or action.stopOnRun~=false or action.allowedWhileDraggingCorpses~=true then return nil,"unsupported" end
            record.kind,record.square="walk",action.location
            record.x,record.y,record.z=action.location:getX(),action.location:getY(),action.location:getZ()
        elseif action.Type=="ISRadioAction" then
            if not radioTrusted(action) or not modes[action.mode] or action.maxTime~=30
                or not target(record,action.device,action.deviceData) then return nil,"unsupported" end
            local mode,value=action.mode,action.secondaryItem
            if (mode=="SetVolume" or mode=="UnMuteVolume") and not finite(value)
                or mode=="SetChannel" and (not integer(value) or value < -2147483648 or value > 2147483647)
                or mode=="MuteMicrophone" and type(value)~="boolean" then return nil,"unsupported" end
            if mode=="ToggleOnOff" and (not instanceof(record.device,"IsoTelevision") or record.data:getIsBatteryPowered()~=false) then return nil,"unsupported" end
            record.kind,record.mode="radio",mode
            if mode=="SetVolume" or mode=="UnMuteVolume" or mode=="SetChannel" or mode=="MuteMicrophone" then record.value=value end
        elseif action.Type=="ISDeviceMediaAction" then
            if not mediaTrusted(action) or not target(record,action.deviceData:getParent(),action.deviceData)
                or not instanceof(record.device,"IsoTelevision") then return nil,"unsupported" end
            record.kind,record.parameter="media",action.parameter
            record.remove=action.isRemove
            if record.remove then
                record.mediaIndex=record.data:hasMedia() and record.data:getMediaIndex() or false
                if record.mediaIndex~=false and (not integer(record.mediaIndex) or record.mediaIndex<0) then return nil,"unsupported" end
            else
                local tape=action.secondaryItem
                if not itemIntent(record,tape) or not tape:isRecordedMedia() or tape:getMediaType()~=1 then return nil,"unsupported" end
                record.mediaIndex=tape:getRecordedMediaIndex()
                if not integer(record.mediaIndex) or record.mediaIndex<0 then return nil,"unsupported" end
            end
        elseif action.Type=="ISInventoryTransferAction" then
            if not transferTrusted(action) or not itemIntent(record,action.item) or action.onCompleteFunc
                or action.srcContainer:getContainingItem() or action.destContainer:getContainingItem()
                or not finite(action.maxTime) or action.transactionId~=0 then return nil,"unsupported" end
            record.kind,record.source,record.destination="transfer",action.srcContainer,action.destContainer
            record.allowMissing=action.allowMissingItems
        else return nil,"unsupported" end
    end
    return record
end
function Recovery.capture(action,active)
    local ok,record,reason=pcall(capture,action,active==true)
    if ok then return record,reason end
    return nil,"unavailable"
end

local fields={version=true,character=true,kind=true,approach=true,itemId=true,itemType=true,container=true,active=true,
    device=true,data=true,square=true,parameter=true,x=true,y=true,z=true,mode=true,value=true,remove=true,mediaIndex=true,
    source=true,destination=true,allowMissing=true,beardStyle=true,singleton=true,portion=true,hunger=true,baseHunger=true,
    eatType=true,cooked=true,fluidAmount=true,fluidCapacity=true,startRatio=true,inventoryCraftIntent=true}
plainRecord=function(record,character)
    if type(record)~="table" or getmetatable(record) or record.version~=1 or record.character~=character then return false end
    for key in pairs(record) do if not fields[key] then return false end end
    local check=record.inventoryCraftIntent
    if record.kind=="inventory-handcraft" then
        return Proof.closure(check,"ActionQueueRecoveryAdapters.lua","transient") and check(record)==menuMarker
    end
    return check==nil
end
local function array(records)
    if type(records)~="table" or getmetatable(records) then return false end
    local count=0
    for key in pairs(records) do if not integer(key) or key<1 or key>#records then return false end;count=count+1 end
    return count==#records
end
local function localPlayer(character)
    return instanceof(character,"IsoPlayer") and getSpecificPlayer(character:getPlayerNum())==character
        and not character:isDead() and not character:isAsleep()
end
copy=function(record)
    local result={}
    for key,value in pairs(record) do result[key]=value end
    if record.kind=="inventory-handcraft" then bindMenuRecord(result) end
    return result
end
-- Native reading construction calls getDuration(), which writes saved pages.
-- Keep that constructor at execution, after real preparation, rather than during planning.
enqueueRead=function(character,record)
    if not localPlayer(character) then return end
    local root=character:getInventory()
    local item=root:getItemById(record.itemId)
    if not item or item:getFullType()~=record.itemType or item:getContainer()~=root
        or not pageBook(item,character,record.active) or not nativeClass(probe("read",character,item),"read") then return end
    ISTimedActionQueue.add(ISReadABook:new(character,item))
end
-- Mirror getItemById's item-before-descendants traversal. The first recursive
-- match can hide a later direct child, so a flat direct-item map is insufficient.
-- Each projection owns its index; no inventory identity survives into Restore.
local function inventoryIndex(container,requested,remaining,strict)
    local first,visiting={},{}
    local ambiguous
    local function visit(current)
        if visiting[current] then ambiguous=true;return end
        visiting[current]=true
        local values=current:getItems()
        for index=0,values:size()-1 do
            local item=values:get(index)
            local id=item:getID()
            if requested[id] then
                if first[id]==nil then first[id]=item;remaining=remaining-1
                elseif requested[id]=="unique" then ambiguous=true;break end
            end
            if remaining==0 and not strict then break end
            if instanceof(item,"InventoryContainer") then
                local nested=item:getItemContainer()
                if nested then visit(nested) end
            end
            -- Later duplicates cannot change any first match already found.
            if ambiguous or remaining==0 and not strict then break end
        end
        visiting[current]=nil
    end
    visit(container)
    if not ambiguous then return first end
end
local function deferredCommand(character,callback,record,construct)
    if not pinned("media/lua/client/TimedActions/ISQueueActionsAction.lua",687313299)
        or not Proof.closure(ISQueueActionsAction.new,"ISQueueActionsAction.lua")
        or not Proof.closure(base.new,"ISBaseTimedAction.lua") then return end
    local operations=Toolkit.ActionQueueOperations
    if not operations.commandConstructionTrusted() then return end
    if not construct then return true end
    local snapshot=copy(record)
    local action=operations.command(character,callback,snapshot)
    if operations.isCommand(action) then return action end
end
enqueueConsumption=function(character,record)
    if not localPlayer(character) or not Toolkit.Settings.actionQueue() then return end
    -- Recheck after earlier actions actually complete. If the exact resource
    -- changed after Restore, the empty command completes without resetting
    -- the independent remainder.
    local ok,action=pcall(function()
        local found=inventoryIndex(record.container,{[record.itemId]="unique"},1,true)
        local item=found and found[record.itemId]
        if not item or item:getFullType()~=record.itemType then return end
        local class=consumptionCandidate(character,item,record)
        if not class then return end
        local fresh=class:new(character,item,record.portion)
        if consumptionState(fresh,record.kind) then return fresh end
    end)
    if ok and action then ISTimedActionQueue.add(action) end
end

enqueueHandcraft=function(character,record)
    if not localPlayer(character) or not Toolkit.Settings.actionQueue() then return end
    local ok,action=pcall(function()
        local found=inventoryIndex(record.container,{[record.itemId]="unique"},1,true)
        local item=found and found[record.itemId]
        if not item or item:getFullType()~=record.itemType then return end
        local recipe,index=liveHandcraft(character,item,record)
        if not recipe then return end
        local containers,materials=ArrayList.new(),ArrayList.new()
        containers:add(record.container)
        materials:add(item)
        local fresh=handcraftClass:new(character,recipe,containers,nil,nil,{[index]=materials},nil,nil,1,0)
        if fixedHandcraftItem(fresh)==item then return fresh end
    end)
    if ok and action then ISTimedActionQueue.add(action) end
end

local function menuMaterial(character,record)
    local found=inventoryIndex(record.container,{[record.itemId]="unique"},1,true)
    local item=found and found[record.itemId]
    if item and item:getFullType()==record.itemType then return item end
end

local function newMenuCraft(character,record)
    local item=menuMaterial(character,record)
    if not item or not menuBindings(menuWrapper) then return end
    local recipe=liveHandcraft(character,item,record)
    if not recipe then return end
    local containers=ArrayList.new()
    containers:add(record.container)
    local owner=logicNew(character,nil,nil)
    owner:setContainers(containers)
    local ownedContainers=owner:getContainers()
    owner:setRecipeFromContextClick(recipe,item)
    local action=menuStart(character,owner,false,false,0)
    if not action or action.force~=false or fixedHandcraftItem(action)~=item or not action.items
        or action.containers~=ownedContainers or owner:getContainers()~=ownedContainers
        or owner:isCraftActionInProgress() or owner:getCraftActionTable() then return end
    return action,owner
end

enqueueMenuHandcraft=function(character,record)
    if not localPlayer(character) or not Toolkit.Settings.actionQueue() or queueClass~=ISTimedActionQueue then return end
    if not plainRecord(record,character) or record.kind~="inventory-handcraft" then return end
    local queue=queueClass.queues[character]
    local current=queue and queue.current
    local operations=Toolkit.ActionQueueOperations
    if not current or queue.queue[1]~=current or not operations.isCommand(current)
        or current.toolkitQueueCommand.callback~=enqueueMenuHandcraft or current.toolkitQueueCommand.snapshot~=record
        or current._isAddingActions~=true or current._numAddedActions~=0 then return end
    local ok,action,owner=pcall(newMenuCraft,character,record)
    if not ok or not action or queueClass.add~=menuAdd or not queue:isCurrentActionAddingOtherActions()
        or not plainRecord(record,character) or record.kind~="inventory-handcraft" then return end
    local admitted=menuAdd(action)
    if admitted==queue and queueClass.queues[character]==queue and queue.current==current
        and queue.queue[1]==current and queue.queue[2]==action and current._numAddedActions==1
        and not action.action and not action.started then
        action:setOnComplete(menuCompletion,owner)
        action.toolkitRecoveredInventoryCraft=bindMenuOwner(action,owner,record.itemId,record.container)
        owner:startCraftAction(action)
    end
end

-- The normal queue completion path consults this before allocating the body.
-- Keep the physical guard independent of a native recipe validity call.
function Recovery.rejectMenuCraftBeforeStart(queue,action)
    if not queue or queueClass~=ISTimedActionQueue or queueClass.queues[action.character]~=queue
        or queue.current~=action or queue.queue[1]~=action
        or action.action or action.started or action.craftStarted~=false then return false end
    local binding=action.toolkitRecoveredInventoryCraft
    if not menuStopReceipt(action,binding) then return false end
    local ok,missing=pcall(function()
        if not menuBindings(menuWrapper) or not menuOwner(action,binding.owner) or not handcraftTrusted(action,true) then return end
        local recipe,input,index=handcraftRecipe()
        if not recipe or action.craftRecipe~=recipe or action.containers:size()~=1
            or action.containers:get(0)~=binding.container then return end
        local selected=action.manualInputs[index]
        if not instanceof(selected,"List") or selected:size()~=1 or selected:get(0):getID()~=binding.itemId
            or action.items:size()~=1 or action.items:get(0)~=selected:get(0) then return end
        for key in pairs(action.manualInputs) do if key~=index then return end end
        local item=menuMaterial(action.character,binding)
        return not item or not handcraftItem(action.character,item,input) or not isClient() and item~=selected:get(0)
    end)
    if ok and missing then return Craft.cancelWaiting(action) end
    return false
end

local function project(records,character,construct)
    if not array(records) or not localPlayer(character) then return nil,"unavailable" end
    local root=character:getInventory()
    if not instanceof(root,"ItemContainer") then return nil,"unavailable" end
    local containers,containerSet,items,locations,devices,loads,incoming={root},{[root]=true},{},{},{},{},{}
    local requested,requestedCount,strict={},0,false
    local function container(value)
        if not instanceof(value,"ItemContainer") or not value:isExistYet() then return false end
        if containerSet[value] then return true end
        containerSet[value]=true
        containers[#containers+1]=value
        return true
    end
    for _,record in ipairs(records) do
        if not plainRecord(record,character) then return nil,"unavailable" end
        if record.itemId~=nil then
            if not integer(record.itemId) or type(record.itemType)~="string" or not container(record.container) then return nil,"unavailable" end
            if not requested[record.itemId] then
                requested[record.itemId]=true;requestedCount=requestedCount+1
            end
            if consumptionKind(record.kind) or record.kind=="handcraft" or record.kind=="inventory-handcraft" then
                requested[record.itemId],strict="unique",true
            end
        end
        if record.kind=="transfer" and (not container(record.source) or not container(record.destination)) then return nil,"unavailable" end
    end
    -- Native MP pickup can replace an item object. Resolve each distinct ID once,
    -- requiring one direct-root witness among the captured endpoints/current inventory.
    if requestedCount>0 then
        for _,candidate in ipairs(containers) do
            local scanned=inventoryIndex(candidate,requested,requestedCount,strict)
            if not scanned then return nil,"unavailable" end
            for id,found in pairs(scanned) do
                if found:getContainer()==candidate then
                    if items[id] and items[id]~=found then return nil,"unavailable" end
                    items[id],locations[id]=found,candidate
                end
            end
        end
    end
    for _,record in ipairs(records) do
        if record.itemId~=nil and record.kind~="inventory-handcraft" then
            local item=items[record.itemId]
            if not item or item:getID()~=record.itemId or item:getFullType()~=record.itemType
                or item:getIsCraftingConsumed() then return nil,"unavailable" end
        end
    end
    local function deviceState(record)
        if not liveTarget(record) then return end
        local state=devices[record.device]
        if not state then
            local data=record.data
            local on,power,volume,channel,mic=data:getIsTurnedOn(),data:getPower(),data:getDeviceVolume(),data:getChannel(),data:getMicIsMuted()
            local hasMedia=data:hasMedia()
            if type(on)~="boolean" or not finite(power) or not finite(volume) or volume<0 or volume>1
                or not integer(channel) or type(mic)~="boolean" or type(hasMedia)~="boolean" then return end
            local media=hasMedia and data:getMediaIndex() or false
            if media~=false and (not integer(media) or media<0) then return end
            state={on=on,power=power,volume=volume,channel=channel,mic=mic,media=media}
            devices[record.device]=state
        end
        return state
    end
    local function fits(destination,item)
        local weights=Toolkit.ActionQueueWeights
        if not weights or not weights.factoryFree(item) or not weights.factoryFree(destination) then return false end
        local weight=weights.unequipped(item)
        if not finite(weight) or weight<0 then return false end
        if not loads[destination] then
            local load=weights.capacity(destination,character)
            local capacity=destination:getEffectiveCapacity(character)
            if not finite(load) or load<0 or not finite(capacity) or capacity<0
                or destination:getAcceptItemFunction()~=nil or destination:getOnlyAcceptCategory()~=nil then return false end
            loads[destination]={load,capacity}
        end
        incoming[destination]=(incoming[destination] or 0)+weight
        -- Never spend space from a merely planned return or media debit.
        return loads[destination][1]+incoming[destination]+0.01<=loads[destination][2]
    end
    local actions={}
    local unmodeledRootOutput=false
    for _,record in ipairs(records) do
        local action
        if consumptionKind(record.kind) then
            local item=items[record.itemId]
            if locations[record.itemId]~=root or not consumptionCandidate(character,item,record) then return nil,"unavailable" end
            action=deferredCommand(character,enqueueConsumption,record,construct)
            if not action then return nil,"unsupported" end
            -- A later record cannot rely on a dose or an item that this
            -- native action may already have consumed at its turn.
            locations[record.itemId]=false
        elseif record.kind=="handcraft" or record.kind=="inventory-handcraft" then
            local item=items[record.itemId]
            local context=record.kind=="inventory-handcraft"
            if context then
                if not plainRecord(record,character) or not menuBindings(menuWrapper)
                    or record.container~=root or record.itemType~="Base.Sheet"
                    or record.singleton~=true or locations[record.itemId]==false then return nil,"unavailable" end
            elseif locations[record.itemId]~=root or not liveHandcraft(character,item,record) then return nil,"unavailable" end
            action=deferredCommand(character,context and enqueueMenuHandcraft or enqueueHandcraft,record,construct)
            if not action then return nil,"unsupported" end
            locations[record.itemId]=false
            unmodeledRootOutput=true
        elseif record.kind=="trim" then
            local item=items[record.itemId]
            if record.singleton~=true or type(record.beardStyle)~="string" or locations[record.itemId]~=root then return nil,"unavailable" end
            local candidate=setmetatable({Type="ISTrimBeard",character=character,item=item,
                beardStyle=record.beardStyle,maxTime=300},ISTrimBeard)
            if not trimTrusted(candidate) then return nil,"unsupported" end
            if construct then
                action=ISTrimBeard:new(character,record.beardStyle,item)
                if not trimTrusted(action) then return nil,"unsupported" end
            end
        elseif record.kind=="read" then
            local item=items[record.itemId]
            if locations[record.itemId]~=root or not pageBook(item,character,record.active)
                or not nativeClass(probe("read",character,item),"read") then return nil,"unavailable" end
            action=deferredCommand(character,enqueueRead,record,construct)
            if not action then return nil,"unsupported" end
        elseif record.kind=="approach" then
            local approach=Toolkit.ActionQueueApproach
            if not approach or not approach.validate(character,record.approach) then return nil,"unavailable"end
            if construct then
                action=approach.rebuild(character,record.approach)
                if not action then return nil,"unavailable"end
            end
        elseif record.kind=="walk" then
            local square=record.square
            if not instanceof(square,"IsoGridSquare") or not integer(record.x) or not integer(record.y) or not integer(record.z)
                or square:getX()~=record.x or square:getY()~=record.y or square:getZ()~=record.z
                or getCell():getGridSquare(record.x,record.y,record.z)~=square or character:getVehicle() then return nil,"unavailable" end
            if not nativeClass(probe("walk",character),"walk") then return nil,"unsupported" end
            if construct then
                action=ISWalkToTimedAction:new(character,square)
                if not nativeClass(action,"walk") then return nil,"unsupported" end
            end
        elseif record.kind=="radio" then
            local state=deviceState(record)
            if not state or not modes[record.mode] then return nil,"unavailable" end
            local mode,value=record.mode,record.value
            if mode=="ToggleOnOff" then
                if not instanceof(record.device,"IsoTelevision") or record.data:getIsBatteryPowered()~=false
                    or record.data:canBePoweredHere()~=true then return nil,"unavailable" end
                state.on=not state.on
            else
                if not state.on or mode~="TogglePlayMedia" and state.power<=0 then return nil,"unavailable" end
                if mode=="TogglePlayMedia" then
                    if state.media==false then return nil,"unavailable" end
                elseif mode=="SetChannel" then
                    local minimum,maximum=record.data:getMinChannelRange(),record.data:getMaxChannelRange()
                    if not integer(value) or value < -2147483648 or value > 2147483647 or not finite(minimum)
                        or not finite(maximum) or value<minimum or value>maximum then return nil,"unavailable" end
                    state.channel=value
                elseif mode=="MuteMicrophone" then
                    if type(value)~="boolean" then return nil,"unavailable" end
                    state.mic=value
                elseif mode=="MuteVolume" then
                    if state.volume<=0 then return nil,"unavailable" end
                    state.volume=0
                else
                    if not finite(value) or mode=="UnMuteVolume" and state.volume>0 then return nil,"unavailable" end
                    state.volume=math.max(0,math.min(1,value))
                end
            end
            local candidate=setmetatable({character=character,mode=mode,device=record.device,deviceData=record.data,
                secondaryItem=value,stopOnWalk=false,stopOnRun=true,ignoreHandsWounds=true},ISRadioAction)
            if not radioTrusted(candidate) then return nil,"unsupported" end
            if construct then
                action=ISRadioAction:new(mode,character,record.device,value)
                if not radioTrusted(action) then return nil,"unsupported" end
            end
        elseif record.kind=="media" then
            local state=deviceState(record)
            if not state or not instanceof(record.device,"IsoTelevision")
                or record.data:getMediaType()~=1 then return nil,"unavailable" end
            local tape
            if record.remove==true then
                if state.media==false or record.mediaIndex~=false and state.media~=record.mediaIndex
                    or record.mediaIndex==false and not state.inserted then return nil,"unavailable" end
                state.media,state.inserted=false,false
                -- Native ejection creates a new item. Its factory-free output weight
                -- is not proven here, so later pickups cannot spend that root capacity.
                unmodeledRootOutput=true
            elseif record.remove==false then
                tape=items[record.itemId]
                if state.media~=false or locations[record.itemId]~=root or not tape:isRecordedMedia() or tape:getMediaType()~=1
                    or tape:getRecordedMediaIndex()~=record.mediaIndex then return nil,"unavailable" end
                locations[record.itemId]=false
                state.media,state.inserted=record.mediaIndex,true
            else return nil,"unavailable" end
            local candidate=setmetatable({character=character,isRemove=record.remove,secondaryItem=tape,parameter=record.parameter,
                deviceData=record.data,maxTime=30,stopOnWalk=false,stopOnRun=true,ignoreHandsWounds=true},ISDeviceMediaAction)
            if not mediaTrusted(candidate) then return nil,"unsupported" end
            if construct then
                action=ISDeviceMediaAction:new(character,record.remove,tape,record.parameter)
                if not mediaTrusted(action) then return nil,"unsupported" end
            end
        elseif record.kind=="transfer" then
            local item=items[record.itemId]
            if locations[record.itemId]~=record.source or record.source==record.destination or record.source:getContainingItem()
                or record.destination:getContainingItem()
                or unmodeledRootOutput and record.destination==root then return nil,"unavailable" end
            local candidate=setmetatable({character=character,item=item,srcContainer=record.source,destContainer=record.destination,
                maxTime=0,started=false,transactionId=0,allowMissingItems=record.allowMissing,
                queueList={{items={item},time=0,type=record.itemType}}},ISInventoryTransferAction)
            if not transferTrusted(candidate) then return nil,"unsupported" end
            -- Recompute native duration from current state. A derived maxTime from
            -- the canceled instance is not an explicit user-selected time override.
            if construct then
                action=ISInventoryTransferAction:new(character,item,record.source,record.destination)
                action.allowMissingItems=record.allowMissing
                if not transferTrusted(action) then return nil,"unsupported" end
            end
            if not record.source:isRemoveItemAllowed(item) or not record.destination:isItemAllowed(item)
                or not fits(record.destination,item) then return nil,"unavailable" end
            locations[record.itemId]=record.destination
        else return nil,"unsupported" end
        if construct then actions[#actions+1]=action end
    end
    return construct and actions or true
end
function Recovery.validate(records,character)
    local ok,valid,reason=pcall(project,records,character,false)
    if ok then return valid,reason end
    return nil,"unavailable"
end
function Recovery.plan(records,character)
    local ok,actions,reason=pcall(project,records,character,true)
    if ok then return actions,reason end
    return nil,"unavailable"
end
return Recovery
