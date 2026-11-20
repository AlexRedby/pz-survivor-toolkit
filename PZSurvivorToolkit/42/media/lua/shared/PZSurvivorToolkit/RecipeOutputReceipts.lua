-- The native transaction owns the consumed/created lists. This observer never
-- discovers results by scanning inventory or invoking a recipe callback.
require 'PZSurvivorToolkit'
require 'Entity/TimedActions/ISHandcraftAction'
local Proof = require 'PZSurvivorToolkit/SourceProof'
local Toolkit = PZSurvivorToolkit
if Toolkit.RecipeOutputReceipts then return Toolkit.RecipeOutputReceipts end
local Receipts = {}
Toolkit.RecipeOutputReceipts = Receipts
-- P4 remains the sole owner while selected. In particular, do not change the
-- methods it snapshots just because Toolkit's placement settings are disabled.
if P4TidyUpMeister~=nil or getActivatedMods():contains('P4TidyUpMeister') then
    Receipts.supported=function() return false end
    return Receipts
end
local Floor = require 'PZSurvivorToolkit/RecipeFloorAuthority'
local Packaged = require 'PZSurvivorToolkit/PackagedFood'
local Can = require 'PZSurvivorToolkit/CanOpeningOutputs'
local watches,watchSerial={},0
local function empty(value)
    for _ in pairs(value) do return false end
    return true
end

local class, native = ISHandcraftAction, ISHandcraftAction.performRecipe
local source, wrapper, startWrapper
local traceKey={}
local cookSource,cookOwner
local nativeStart,nativeServerStart=class.start,class.serverStart
local opening = {OpenBottleOfBeer=true,OpenBottleOfWine=true,OpenCanOfBeverage=true,
    OpenJarOfFood=true,OpenCannedFood=true,OpenCannedFood2=true,OpenCannedFoodWithKnifeOrSharpStoneFlake=true,
    OpenDentedUnlabeledCan=true,OpenDentedUnlabeledCanWithKnifeOrSharpStoneFlake=true,
    OpenUnlabeledCan=true,OpenUnlabeledCanWithKnifeOrSharpStoneFlake=true,
    OpenWaterRationCan=true,OpenWaterRationCanWithKnifeOrSharpStoneFlake=true}

local function integer(value)
    return type(value)=='number' and value==value and value%1==0 and value>=-2147483648 and value<=2147483647
end
local function entriesMatch(expected,actual)
    if #expected~=#actual then return false end
    local ids={}
    for _,entry in ipairs(expected) do ids[entry.id]=entry.fullType end
    for _,entry in ipairs(actual) do
        if ids[entry.id]~=entry.fullType then return false end
        ids[entry.id]=nil
    end
    return empty(ids)
end
local function forgetWatch(actor,id)
    local bucket=watches[actor]
    if bucket and bucket[id] then
        bucket[id]=nil
        if empty(bucket) then watches[actor]=nil end
    end
end
if isServer() then
    if Events.OnDisconnect then Events.OnDisconnect.Add(function() watches={} end) end
    if Events.OnPlayerDeath then Events.OnPlayerDeath.Add(function(actor) watches[actor]=nil end) end
    Events.OnClientCommand.Add(function(module,command,actor,args)
        if module~='PZSurvivorToolkitRecipes' or type(args)~='table' or not actor
            or not instanceof(actor,'IsoPlayer') or not integer(args.watchID) or args.watchID<=0 then return end
        if command=='Cancel' then forgetWatch(actor,args.watchID);return end
        if command~='Watch' or type(args.recipe)~='string'
            or type(args.consumed)~='table' or #args.consumed==0 or #args.consumed>64 then return end
        -- Registration is also the bounded cleanup boundary; there is no
        -- server tick observer or global quota that a departed player can fill.
        for prior in pairs(watches) do
            if prior:isDead() or getPlayerByOnlineID(prior:getOnlineID())~=prior then watches[prior]=nil end
        end
        if actor:isDead() or getPlayerByOnlineID(actor:getOnlineID())~=actor then return end
        local root,seen,copy=actor:getInventory(),{},{}
        for _,entry in ipairs(args.consumed) do
            if type(entry)~='table' or not integer(entry.id) or seen[entry.id] then return end
            local item=root:getItemById(entry.id)
            if not item or item:getFullType()~=entry.fullType then return end
            seen[entry.id]=true;copy[#copy+1]={id=entry.id,fullType=entry.fullType}
        end
        local bucket=watches[actor]
        if not bucket then bucket={};watches[actor]=bucket end
        if not bucket[args.watchID] then
            local count,oldest,stamp=0,nil,nil
            for id,watch in pairs(bucket) do
                count=count+1
                if not stamp or watch.serial<stamp then oldest,stamp=id,watch.serial end
            end
            if count>=64 then bucket[oldest]=nil end
        end
        watchSerial=watchSerial+1
        local floor = args.floorWatch and Floor.bind(actor, args.floorWatch, copy)
        bucket[args.watchID]={recipe=args.recipe,consumed=copy,serial=watchSerial,floor=floor}
    end)
end
local function wanted(action)
    if isClient() then return false end
    if isServer() then
        local bucket=watches[action.character]
        if not bucket then return false end
        local recipe=action.craftRecipe and action.craftRecipe:getScriptObjectFullType()
        for _,watch in pairs(bucket) do if watch.recipe==recipe then return true end end
        return false
    end
    return type(Receipts.shouldObserve)=='function' and Receipts.shouldObserve(action)==true
end
local function watchedReceipt(actor,args)
    local bucket=watches[actor]
    if not bucket then return end
    local found
    for id,watch in pairs(bucket) do
        if watch.recipe==args.recipe and entriesMatch(watch.consumed,args.consumed) then
            if found then forgetWatch(actor,found);forgetWatch(actor,id);return end
            found=id
        end
    end
    if found then
        local floor = bucket[found].floor
        forgetWatch(actor,found);args.watchID=found
        return true, floor
    end
end

local function nativeMethod(callback,line)
    return Proof.closure(callback,'ISHandcraftAction.lua') and getFirstLineOfClosure(callback)==line
end
local function cookMethod(callback,method,delegate)
    local owner=PJCK_FrozenCooking
    if type(owner)~='table' or getmetatable(owner)~=nil or cookOwner and cookOwner~=owner
        or not Proof.closure(callback,'PJCK_FrozenCooking.lua')
        or getFirstLineOfClosure(callback)~=(method=='start' and 274 or method=='serverStart' and 283 or 296)
        or owner[method=='start' and '_originalHandcraftStart' or method=='serverStart' and '_originalHandcraftServerStart' or '_originalHandcraftPerformRecipe']~=delegate then return false end
    if cookSource==nil then
        cookSource=Proof.matches('media/lua/shared/Project_Cook/PJCK_FrozenCooking.lua',3756381974,'Project_Cook',true)
    end
    if cookSource then cookOwner=owner end
    return cookSource==true
end
local function delegatedNative(callback,method,line)
    if nativeMethod(callback,line) then return true end
    local owner=PJCK_FrozenCooking
    local delegate=owner and owner[method=='start' and '_originalHandcraftStart' or method=='serverStart' and '_originalHandcraftServerStart' or '_originalHandcraftPerformRecipe']
    return delegate~=callback and nativeMethod(delegate,line) and cookMethod(callback,method,delegate)
end
local function publicMethod(callback,method,own)
    return callback==own or cookMethod(callback,method,own)
end
local function live()
    if P4TidyUpMeister~=nil or getActivatedMods():contains('P4TidyUpMeister') then return false,'p4-selected' end
    if class~=ISHandcraftAction or type(getFirstLineOfClosure)~='function' then return false,'native-class' end
    -- Project Cook's unmarked branch forwards to its live public predecessor.
    -- Support both reviewed load orders; neither a filename nor an imitation
    -- original pointer alone can qualify a changed third-party provider.
    if not delegatedNative(nativeStart,'start',91) or not delegatedNative(nativeServerStart,'serverStart',72)
        or not delegatedNative(native,'performRecipe',226) then
        return false,'native-delegate'
    end
    if not publicMethod(class.start,'start',startWrapper)
        or not publicMethod(class.serverStart,'serverStart',nativeServerStart)
        or not publicMethod(class.performRecipe,'performRecipe',wrapper) then return false,'public-wrapper' end
    if source==nil then source=Proof.matches('media/lua/shared/Entity/TimedActions/ISHandcraftAction.lua',3110931611,nil,true) end
    return source==true,source and 'ready' or 'native-source'
end
function Receipts.supported()
    local supported=live()
    return supported
end
local function unmarked(action)
    return action.pjckAllowFrozenCooking~=true and not (type(action.name)=='string'
        and action.name:sub(1,21)=='__PJCK_ALLOW_FROZEN__')
end
local function callbackMetadata(callback)
    if type(callback)~='function' then return {kind=type(callback)} end
    local ok,filename=pcall(getFilenameOfClosure,callback)
    local lineOK,line=pcall(getFirstLineOfClosure,callback)
    return {kind='function',source=ok and filename or false,line=lineOK and line or false}
end
function Receipts.diagnostics(action)
    local supported,reason=live()
    local trace=action and action[traceKey]
    return {supported=supported,reason=reason,cookQualified=cookSource==true,
        phase=trace and trace.phase or 'unobserved',detail=trace and trace.detail or false,
        captured={start=callbackMetadata(nativeStart),serverStart=callbackMetadata(nativeServerStart),performRecipe=callbackMetadata(native)},
        public={start=callbackMetadata(class.start),serverStart=callbackMetadata(class.serverStart),performRecipe=callbackMetadata(class.performRecipe)},
        cookOriginal=type(PJCK_FrozenCooking)=='table' and {start=callbackMetadata(PJCK_FrozenCooking._originalHandcraftStart),
            serverStart=callbackMetadata(PJCK_FrozenCooking._originalHandcraftServerStart),
            performRecipe=callbackMetadata(PJCK_FrozenCooking._originalHandcraftPerformRecipe)} or false}
end

local jarBody
local function stockJar(recipe)
    if recipe:getScriptObjectFullType()~='Base.OpenJarOfFood' then return false end
    local bodies=recipe:getLoadedScriptBodies()
    if not bodies or bodies:size()~=2 or bodies:get(0)~='pz-vanilla' then return false end
    local source=bodies:get(1)
    if source==jarBody then return true end
    local body=source:gsub('%s+','')
    if #body~=732 then return false end
    local a,b=1,0
    for i=1,#body do a=(a+body:byte(i))%65521;b=(b+a)%65521 end
    if b*65536+a~=3199210215 then return false end
    jarBody=source;return true
end

function Receipts.kind(recipe)
    if not recipe or not instanceof(recipe,'CraftRecipe') then return end
    local name=tostring(recipe:getName())
    local lower=name:lower()
    local kind
    if opening[name] then kind='opening'
    elseif lower:find('dismantle',1,true) or lower:find('disassemble',1,true) then kind='dismantle'
    else
        local outputs,multiple=recipe:getOutputs(),false
        for i=0,outputs:size()-1 do multiple=multiple or outputs:get(i):getIntAmount()>1 end
        if multiple and (tostring(recipe:getCategory()):lower()=='packing' or lower:find('open',1,true)==1
            or lower:find('unpack',1,true)==1 or lower:find('unbundle',1,true)==1) then kind='opening' end
    end
    if not kind then return end
    -- Arbitrary OnCreate callbacks can manufacture outputs outside the native
    -- result list. OpenJarOfFood's separate lid needs its own native receipt.
    local known=Packaged.supports(recipe) or Can and Can.supports(recipe)
    local jar=name=='OpenJarOfFood' and stockJar(recipe) and type(toolkitBeginJarLidReceipt)=='function'
        and type(toolkitFinishJarLidReceipt)=='function'
        and type(toolkitRecipeOnCreate)=='function' and toolkitRecipeOnCreate(recipe)=='RecipeCodeOnCreate.applyLidCondition'
    if name=='OpenJarOfFood' and not jar then return end
    local lines=recipe:getScriptLines()
    if not lines or lines:size()==0 then return end
    for i=0,lines:size()-1 do
        for key in lines:get(i):lower():gmatch('([%w_]+)%s*[:=]') do
            if (key:sub(1,2)=='on' or key:sub(1,3)=='lua') and not (key=='oncreate' and (known or jar)) then return end
        end
    end
    return kind
end

-- This is a placement source gate, independent of smart-eating support.
function Receipts.supportsFoodSource(recipe)
    return Packaged.supports(recipe) or Can and Can.supports(recipe) or false
end

function Receipts.matchesMethod(action,name,expected)
    if name~='start' and name~='serverStart' and name~='performRecipe' or getmetatable(action)~=class
        or not unmarked(action) or not Receipts.kind(action.craftRecipe) or not live() then return false end
    local own=name=='start' and startWrapper or name=='serverStart' and nativeServerStart or wrapper
    local current=class[name]
    return expected==own and action[name]==current and current~=own and cookMethod(current,name,own)
end

local function receipt(action,data,lid,canOutput)
    if not live() or not data or action.logic:getRecipeData()~=data or data:getRecipe()~=action.craftRecipe
        or not Receipts.kind(action.craftRecipe) or (action.eatPercentage or 0)>0 then return end
    local consumed,created=data:getAllConsumedItems(),data:getAllCreatedItems()
    if consumed:size()==0 or consumed:size()>64 or created:size()>256 then return end
    local canCallback=Can and Can.callback(action.craftRecipe)
    if canCallback and (created:size()~=0 or not canOutput or not instanceof(canOutput,'InventoryItem')) then return end
    if created:size()==0 and not canCallback then return end
    local jar=action.craftRecipe:getName()=='OpenJarOfFood'
    if jar and (not lid or not instanceof(lid,'InventoryItem') or lid:getFullType()~='Base.JarLid') then return end
    local args={recipe=action.craftRecipe:getScriptObjectFullType(),consumed={},outputs={}}
    local seen={}
    for i=0,consumed:size()-1 do
        local item=consumed:get(i)
        local id=item:getID()
        -- Full-instance placement never treats a use debit as deletion. The
        -- same exact source ID must have left the actor's recursive inventory.
        if not integer(id) or seen[id] or action.character:getInventory():getItemById(id) then return end
        seen[id]=true
        args.consumed[#args.consumed+1]={id=id,fullType=item:getFullType()}
    end
    for i=0,created:size()-1 do
        local item=created:get(i)
        local id=item:getID()
        if not integer(id) or seen[id] then return end
        seen[id]=true
        args.outputs[#args.outputs+1]={id=id,fullType=item:getFullType()}
    end
    if canCallback then
        local id=canOutput:getID()
        if not integer(id) or seen[id] or canOutput:getContainer()~=action.character:getInventory()
            or action.character:getInventory():getItemWithID(id)~=canOutput then return end
        seen[id]=true
        args.outputs[#args.outputs+1]={id=id,fullType=canOutput:getFullType()}
    end
    if jar then
        local id=lid:getID()
        if not integer(id) or seen[id] then return end
        args.outputs[#args.outputs+1]={id=id,fullType=lid:getFullType()}
    end
    return args
end
local function pack(...) return {n=select('#',...),...} end
wrapper=function(action,...)
    -- No native data/recipe inspection for SP actions without a captured source
    -- or Host actors that did not opt in with exact selected input identities.
    if not wanted(action) or not unmarked(action) then return native(action,...) end
    action[traceKey]={phase='native-begin'}
    local data=action.logic and action.logic:getRecipeData()
    local observe=not isClient() and live() and data and data:getAllCreatedItems():size()==0
        and getmetatable(action)==class and action.character and instanceof(action.character,'IsoPlayer')
    action[traceKey].detail=observe and 'empty-native-output-list' or 'native-observation-unavailable'
    local handle,canHandle
    local canCallback=observe and Can and Can.callback(action.craftRecipe)
    if canCallback then
        local ok,value=pcall(toolkitBeginCanOpeningReceipt,data,action.character,canCallback)
        if ok then canHandle=value end
    end
    if observe and action.craftRecipe:getName()=='OpenJarOfFood' and type(toolkitBeginJarLidReceipt)=='function' then
        local ok,value=pcall(toolkitBeginJarLidReceipt,data,action.character)
        if ok then handle=value end
    end
    local result=pack(pcall(native,action,...))
    local lid,canOutput
    if canHandle then
        local ok,value=pcall(toolkitFinishCanOpeningReceipt,canHandle)
        if ok and result[1] then canOutput=value end
    end
    if handle then
        local ok,value=pcall(toolkitFinishJarLidReceipt,handle)
        if ok and result[1] then lid=value end
    end
    if not result[1] then action[traceKey]={phase='native-error',detail=tostring(result[2])};error(result[2],0) end
    action[traceKey].phase='native-complete'
    if observe then
        local ok,args=pcall(receipt,action,data,lid,canOutput)
        action[traceKey].detail=ok and (args and 'receipt-built' or 'receipt-rejected') or tostring(args)
        if ok and args then
            if isServer() then
                local watched, floor = watchedReceipt(action.character, args)
                if watched then
                    if floor then
                        local issued, ticket = pcall(Floor.paid, action.character, floor, data, lid or canOutput)
                        if issued then args.floorWatch = ticket end
                    end
                    args.onlineID=action.character:getOnlineID()
                    action[traceKey].phase='emitted'
                    pcall(sendServerCommand,action.character,'PZSurvivorToolkitRecipes','Created',args)
                end
            elseif type(Receipts.onCreated)=='function' then action[traceKey].phase='emitted';pcall(Receipts.onCreated,action,args) end
        end
    end
    return unpack(result,2,result.n)
end
startWrapper=function(action,...)
    if isServer() or type(Receipts.hasCapture)~='function' or not Receipts.hasCapture(action) then
        return nativeStart(action,...)
    end
    local result=pack(nativeStart(action,...))
    if not isServer() and type(Receipts.onStarted)=='function' then pcall(Receipts.onStarted,action) end
    return unpack(result,1,result.n)
end
class.start=startWrapper
class.performRecipe=wrapper
return Receipts
