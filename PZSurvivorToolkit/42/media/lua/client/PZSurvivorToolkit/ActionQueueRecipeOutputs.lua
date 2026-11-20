-- Placement is earned by the exact native transaction, never an inventory
-- difference. Capturing a source does not authorize moving a similarly typed item.
local Toolkit=PZSurvivorToolkit
local Receipts=require 'PZSurvivorToolkit/RecipeOutputReceipts'
local Proof=require 'PZSurvivorToolkit/SourceProof'
local Outputs={}
Toolkit.ActionQueueRecipeOutputs=Outputs
local receiptMethodMatches=Receipts.matchesMethod
function Outputs.matchesMethod(action,name,expected)
    return type(receiptMethodMatches)=='function' and receiptMethodMatches(action,name,expected)==true
end
local records,count,pending={},0,{}
local observerInstalled,watchSerial=nil,0
local MAX_RECORDS=64
local capturedKey,diagnosticKey={},{}
local function status(action,stage,reason)
    action[diagnosticKey]={stage=stage,reason=reason or false}
end
local function empty(value)
    for _ in pairs(value) do return false end
    return true
end

local function enabled(kind,actor)
    local settings=Toolkit.Settings
    local option=settings and (kind=='opening' and settings.restoreOpeningOutputs or settings.restoreDismantleOutputs)
    local state=actor:getModData().P4TidyUpMeister
    return type(option)=='function' and option()==true and not (state and state.doNotReequip==true)
        and P4TidyUpMeister==nil and getActivatedMods():contains('P4TidyUpMeister')==false
end
local function retire(action,reason)
    local record=records[action] or action[capturedKey]
    action[capturedKey]=nil
    status(action,'retired',reason)
    if record then
        if records[action] then records[action]=nil;count=count-1 end
        if record.watchID and isClient() and type(sendClientCommand)=='function' then
            pcall(sendClientCommand,record.actor,'PZSurvivorToolkitRecipes','Cancel',{watchID=record.watchID})
        end
        local bucket=pending[record.actor]
        if bucket then bucket[action]=nil;if empty(bucket) then pending[record.actor]=nil end end
    end
end
local function valid(record)
    local actor,queue=record.actor,record.queue
    if not Receipts.supported() then return false,'receipt-provider' end
    if actor:getInventory()~=record.root or actor:isDead() or actor:isAsleep()
        or getSpecificPlayer(actor:getPlayerNum())~=actor then return false,'actor-identity' end
    if ISTimedActionQueue.queues[actor]~=queue or (queue.toolkitOperationGeneration or 0)~=record.generation then
        return false,'queue-generation'
    end
    if not enabled(record.kind,actor) then return false,'setting-disabled' end
    if record.action.toolkitQueueOperation and record.action.toolkitQueueOperation.toolkitCancelled then return false,'operation-cancelled' end
    if not Toolkit.ActionQueueCraft.supportsRecipeOutputPlacement(record.action) then return false,'craft-contract' end
    return true
end

local function wake(record)
    local bucket=pending[record.actor]
    if not bucket then bucket={};pending[record.actor]=bucket end
    bucket[record.action]=record
end
local function observeLifecycle()
    if observerInstalled then return true end
    local lifecycle=Toolkit.ActionQueueLifecycle
    if not lifecycle or not Proof.closure(lifecycle.registerObserver,'ActionQueueLifecycle.lua') then return false end
    observerInstalled=lifecycle.registerObserver('toolkit.recipe-outputs',{
        begin=function(action) return records[action]~=nil or action[capturedKey]~=nil end,
        finish=function(action,phase,succeeded)
            local record=records[action] or action[capturedKey]
            if not record then return end
            if phase=='stop' or succeeded==false then retire(action)
            elseif phase=='complete' or phase=='perform' and isClient() then
                record.completed=true
                if not record.receipt then record.receiptDeadline=getTimestampMs()+30000 end
                wake(record)
            end
        end,
    })==true
    return observerInstalled
end
local function selectedInputs(action)
    local recipe,all,selected=action.craftRecipe,action.items,{}
    local inputs=recipe:getInputs()
    if inputs:size()==0 or inputs:size()>64 then return end
    for i=0,inputs:size()-1 do
        local input=inputs:get(i)
        if input:getResourceType()~=ResourceType.Item or input:isVariableAmount() or input:isApplyOnTick()
            or input:hasConsumeFromItem() or input:hasCreateToItem() or input:isReplace() then return end
        if not input:isKeep() and not input:isTool() then
            local items={}
            if action.manualInputs then
                local list=action.manualInputs[recipe:getIndexForIO(input)]
                if not list or not instanceof(list,'List') then return end
                for n=0,list:size()-1 do items[#items+1]=list:get(n) end
            else
                if not all or not instanceof(all,'List') then return end
                for n=0,all:size()-1 do
                    local item=all:get(n)
                    if input:containsItem(item:getScriptItem()) then items[#items+1]=item end
                end
            end
            if #items~=input:getIntAmount() or input:getAmount()~=#items then return end
            for _,item in ipairs(items) do
                -- ItemCount consumes a physical item: native processing passes
                -- all its current uses to ItemUser.UseItem. Other multi-use
                -- donors can participate again with the same ID and stay closed.
                local script,uses=item:getScriptItem(),item:getCurrentUses()
                local wholeItem=type(uses)=='number' and uses>0 and uses%1==0
                    and (uses==1 or input:isItemCount()==true)
                if not script or not wholeItem or input:getRelativeScale(item:getFullType())~=1
                    or script:isItemType(ItemType.DRAINABLE) or script:isItemType(ItemType.CONTAINER)
                    or script:getReplaceOnUse() or script:getReplaceOnDeplete() or script:getOnBreak()
                    or script:isItemType(ItemType.FOOD) and not Toolkit.PackagedFood.supports(recipe) and recipe:getName()~='OpenJarOfFood' then return end
                selected[#selected+1]=item
            end
        end
    end
    return #selected>0 and selected or nil
end
local function capture(action)
    local actor=action.character
    if not actor or not (enabled('opening',actor) or enabled('dismantle',actor)) then return end
    for prior,record in pairs(records) do
        if record.actor==actor and (record.queue~=ISTimedActionQueue.queues[actor]
            or record.generation~=(record.queue.toolkitOperationGeneration or 0)
            or prior.toolkitQueueOperation and prior.toolkitQueueOperation.toolkitCancelled) then retire(prior) end
    end
    status(action,'capture','entered')
    if count>=MAX_RECORDS then status(action,'capture-rejected','active-limit');return end
    if not Receipts.supported() then status(action,'capture-rejected','receipt-provider');return end
    if not observeLifecycle() then status(action,'capture-rejected','lifecycle-observer');return end
    if getmetatable(action)~=ISHandcraftAction or (action.eatPercentage or 0)>0 or action.craftRecipe:isCanBeDoneFromFloor() then
        status(action,'capture-rejected','unsupported-action');return
    end
    local kind=Receipts.kind(action.craftRecipe)
    if not kind or not actor or not enabled(kind,actor) then status(action,'capture-rejected','recipe-kind-or-option');return end
    local selected=selectedInputs(action)
    if not selected then status(action,'capture-rejected','selected-input-contract');return end
    local root,source,ids=actor:getInventory(),nil,{}
    local policy=Toolkit.ActionQueuePolicy
    if not policy or not Proof.closure(policy.isCarriedContainer,'ActionQueuePolicy.lua') then status(action,'capture-rejected','carried-source-provider');return end
    for _,item in ipairs(selected) do
        local location,id=item:getContainer(),item:getID()
        if type(id)~='number' or id%1~=0 or ids[id] or not location or location==root
            or not policy.isCarriedContainer(location,actor) or source and source~=location then status(action,'capture-rejected','source-identity-or-mixed');return end
        source=location;ids[id]=item:getFullType()
    end
    local queue=ISTimedActionQueue.getTimedActionQueue(actor)
    action[capturedKey]={action=action,actor=actor,queue=queue,generation=queue.toolkitOperationGeneration or 0,
        root=root,source=source,kind=kind,ids=ids,recipe=action.craftRecipe:getScriptObjectFullType()}
    status(action,'captured')
end
-- Unstarted captures live only on their own action; a removed pending row can
-- be collected without a stop callback and does not consume the active quota.
-- The constructor hook calls this before native transfers have changed the
-- original item location. A completed earlier pickup is conservatively omitted.
function Outputs.capture(action)
    local ok,reason=pcall(capture,action)
    if not ok then status(action,'capture-error',tostring(reason)) end
end
local function matches(record,args)
    if record.watchID and args.watchID~=record.watchID then return false end
    if args.recipe~=record.recipe or type(args.consumed)~='table' or #args.consumed==0 or #args.consumed>64
        or type(args.outputs)~='table' or #args.outputs==0 or #args.outputs>256 then return false end
    local seen,n={},0
    for _,entry in ipairs(args.consumed) do
        if type(entry)~='table' or record.ids[entry.id]~=entry.fullType or seen[entry.id] then return false end
        seen[entry.id]=true;n=n+1
    end
    local expected=0;for _ in pairs(record.ids) do expected=expected+1 end
    if expected~=n then return false end
    for _,entry in ipairs(args.outputs) do
        if type(entry)~='table' or type(entry.id)~='number' or entry.id%1~=0 or seen[entry.id]
            or type(entry.fullType)~='string' or not entry.fullType:match('^[%w_]+%.[%w_]+$') then return false end
        seen[entry.id]=true
    end
    return true
end
local function accept(action,args,actor)
    local found
    if action then
        local record=records[action]
        if record and valid(record) and matches(record,args) then found=record
        else status(action,'receipt-rejected',not record and 'no-active-record' or 'identity-or-provider') end
    else
        for _,record in pairs(records) do
            if record.actor==actor and valid(record) and matches(record,args) then
                if found then return end -- Even an exact repeated selection is ambiguous.
                found=record
            end
        end
    end
    if found and found.prepared and not found.receipt then
        local copy={}
        for _,entry in ipairs(args.outputs) do copy[#copy+1]={id=entry.id,fullType=entry.fullType} end
        found.receipt=copy;found.replicaDeadline=getTimestampMs()+30000;wake(found);status(found.action,'receipt-accepted')
    end
end
Receipts.hasCapture=function(action) return action[capturedKey]~=nil end
Receipts.shouldObserve=function(action)
    local record=records[action]
    return record~=nil and record.prepared==true and enabled(record.kind,record.actor)
end
Receipts.onStarted=function(action)
    local record=action[capturedKey]
    action[capturedKey]=nil
    if not record then return end
    if record.action~=action or count>=MAX_RECORDS or action.craftStarted~=true then
        status(action,'start-rejected','native-start-state');return
    end
    if action.pjckAllowFrozenCooking==true or type(action.name)=='string' and action.name:sub(1,21)=='__PJCK_ALLOW_FROZEN__' then
        status(action,'start-rejected','marked-frozen-cooking');return
    end
    local supported,reason=valid(record)
    if not supported then status(action,'start-rejected',reason);return end
    records[action]=record;count=count+1
    for id,fullType in pairs(record.ids) do
        local item=record.root:getItemWithID(id)
        if not item or item:getContainer()~=record.root or item:getFullType()~=fullType then retire(action,'unpaid-input');return end
    end
    record.prepared=true;status(action,'prepared')
    if isClient() and type(sendClientCommand)=='function' then
        watchSerial=watchSerial+1
        if watchSerial>2147483647 then retire(action);return end
        local consumed={}
        record.watchID=watchSerial
        for id,fullType in pairs(record.ids) do consumed[#consumed+1]={id=id,fullType=fullType} end
        sendClientCommand(record.actor,'PZSurvivorToolkitRecipes','Watch',
            {watchID=record.watchID,recipe=record.recipe,consumed=consumed})
    end
end
Receipts.onCreated=function(action,args) accept(action,args) end
Events.OnServerCommand.Add(function(module,command,args)
    if module~='PZSurvivorToolkitRecipes' or command~='Created' or type(args)~='table' then return end
    local actor=getPlayerByOnlineID(args.onlineID)
    if actor and getSpecificPlayer(actor:getPlayerNum())==actor then pcall(accept,nil,args,actor) end
end)
local function place(record)
    local actor,root,queue=record.actor,record.root,record.queue
    if not record.receipt then
        if record.completed and getTimestampMs()>=record.receiptDeadline then retire(record.action) end
        return
    end
    local supported,reason=valid(record)
    if not supported then retire(record.action,reason);return end
    local bulk=Toolkit.BulkFood
    -- Toolkit's open-then-eat command holds the result for the explicit meal.
    if bulk and bulk.isOpening(record.action) then retire(record.action,'explicit-meal');return end
    local policy,actions,operations=Toolkit.ActionQueuePolicy,Toolkit.BulkActions,Toolkit.ActionQueueOperations
    if not policy.isCarriedContainer(record.source,actor) then retire(record.action,'source-unavailable');return end
    for id in pairs(record.ids) do if root:getItemById(id) then retire(record.action,'input-not-consumed');return end end
    local pending,missing={},false
    for _,entry in ipairs(record.receipt) do
        local item=root:getItemWithID(entry.id)
        if item and item:getContainer()==root and item:getFullType()==entry.fullType
            and not actor:isEquipped(item) and record.source:hasRoomFor(actor,item) then pending[#pending+1]=item
        elseif not item then missing=true end
    end
    if missing and getTimestampMs()<record.replicaDeadline then return end
    -- Retire before constructors can reenter. A missing result belongs to its
    -- current owner; a late duplicate receipt cannot recreate this plan.
    retire(record.action,#pending==0 and 'no-owned-output-or-capacity' or 'native-transfers')
    if #pending==0 then return end
    operations.run(function()
        for _,item in ipairs(pending) do
            if item:getContainer()==root and root:getItemWithID(item:getID())==item
                and policy.isCarriedContainer(record.source,actor) and record.source:hasRoomFor(actor,item) then
                local transfer=ISInventoryTransferAction:new(actor,item,root,record.source)
                actions.guardTransfer(transfer)
                ISTimedActionQueue.add(transfer)
            end
        end
    end)
end
Events.OnPlayerUpdate.Add(function(actor)
    local bucket=pending[actor]
    if not bucket then return end
    -- No source/provider/recipe inspection while a recipe is merely queued or
    -- while native successors (including explicit meals) still own the queue.
    local queue=ISTimedActionQueue.queues[actor]
    if queue and (queue.current or #queue.queue>0) or actor:hasTimedActions()
        or actor:isPlayerMoving() or actor:pressedMovement(false) then return end
    for _,record in pairs(bucket) do
        local ok=pcall(place,record)
        if not ok then retire(record.action) end
    end
end)
function Outputs.diagnostics(action)
    if type(action)~='table' then return {stage='unavailable'} end
    local state=action[diagnosticKey]
    local record=records[action] or action[capturedKey]
    local supported,reason
    if record then supported,reason=valid(record) end
    return {stage=state and state.stage or 'untracked',reason=state and state.reason or false,
        captured=action[capturedKey]~=nil,active=records[action]~=nil,prepared=record and record.prepared==true or false,
        receipt=record and record.receipt~=nil or false,pending=pending[action.character] and pending[action.character][action]~=nil or false,
        currentValid=supported or false,invalidReason=reason or false,
        native=type(Receipts.diagnostics)=='function' and Receipts.diagnostics(action) or false}
end
return Outputs
