-- Own restoration producers schedule cleanup; Settlement alone proves and pays debt.
local Toolkit = PZSurvivorToolkit
local Settlement = require "PZSurvivorToolkit/ActionQueueSettlement"
local Proof = require "PZSurvivorToolkit/SourceProof"
local Restoration = {}
Toolkit.ActionQueueRestoration = Restoration
local enqueue = Settlement.enqueueBorrowedReturn
local capture, origin = Proof.captureBindings, Proof.closure
local borrowedReturns
local function enabled(actor)
    local settings=Toolkit.Settings
    return settings and type(settings.automaticRestoration)=='function' and settings.automaticRestoration(actor)==true
end
-- Settlement alone identifies an exact already-executing optional return.
-- This phase preserves its proof; every new admission still reads preference.
local function optionalEnabled(actor,phase)
    return phase=='executing' or enabled(actor)
end

-- Snapshot before any source checks, native constructors or family callbacks.
-- Handles remain opaque: neither copied fields nor a producer flag earn a loan.
local function handlesSnapshot(handles)
    if type(handles) ~= "table" or getmetatable(handles) ~= nil then return end
    local size, result, seen = #handles, {}, {}
    for key in pairs(handles) do
        if type(key) ~= "number" or key % 1 ~= 0 or key < 1 or key > size then return end
    end
    for index = 1, size do
        local handle = handles[index]
        if type(handle) ~= "table" or getmetatable(handle) ~= nil then return end
        if not seen[handle] then
            seen[handle] = true
            result[#result + 1] = handle
        end
    end
    return result
end

local function sourceLease()
    if PZSurvivorToolkit ~= Toolkit or Toolkit.ActionQueueRestoration ~= Restoration
        or Restoration.borrowedReturns ~= borrowedReturns or Toolkit.ActionQueueSettlement ~= Settlement
        or Proof.captureBindings ~= capture or Proof.closure ~= origin
        or Settlement.enqueueBorrowedReturn ~= enqueue then return end
    local watch = capture({
        {owner = _G, keys = {"PZSurvivorToolkit"}},
        {owner = Toolkit, keys = {"ActionQueueRestoration", "ActionQueueSettlement"}},
        {owner = Proof, keys = {"captureBindings", "closure"}},
        {owner = Restoration, keys = {"borrowedReturns"}},
        {owner = Settlement, keys = {"enqueueBorrowedReturn"}},
    })
    if watch and origin(enqueue, "ActionQueueSettlement.lua") and watch() then return watch end
end

-- Call inside the family's existing required cleanup expansion. Native enqueue
-- retains its ordering and ownership rules. The callback annotates each queued
-- child at the same boundary as the old family loop; it grants no authority.
-- No actionQueue setting gate: admitted cleanup can outlive disabling the editor.
borrowedReturns = function(handles, onEnqueued)
    local snapshot = handlesSnapshot(handles)
    if not snapshot or onEnqueued ~= nil and type(onEnqueued) ~= "function" then return nil, "invalid_batch" end
    if #snapshot == 0 then return 0 end
    local watch = sourceLease()
    if not watch then return nil, "source_changed" end
    local count = 0
    for _, handle in ipairs(snapshot) do
        if not watch() then return count, "source_changed" end
        -- Rechecks the exact native loan, current cleanup parent/dependencies,
        -- source identity/accessibility and prior planned return for every item.
        local action, reason = enqueue(handle)
        if reason ~= nil then return count, reason end
        if action then
            count = count + 1
            if onEnqueued then onEnqueued(action) end
        end
    end
    return count
end

-- Native readItem retains its existing optional return. Source-proven wringing
-- may plan a missing optional return through the shared private loan owner.
local observeNative, nativeSources, nativeReadRole, nativeWringRole, nativeDryRole
local independentWring, wringEpisodeMarker = nil, {}
local independentFluid, fluidEpisodeMarker = nil, {}
local independentDry, dryEpisodeMarker = nil, {}
local dryBodies = setmetatable({}, {__mode="k"})
local dryWatch,dryOutput,dryNativeName=toolkitWatchDryTowel,toolkitDryTowelOutput,getClassSimpleName
local function dryNativeBinding()
    if toolkitWatchDryTowel~=dryWatch or toolkitDryTowelOutput~=dryOutput
        or getClassSimpleName~=dryNativeName or type(dryNativeName)~="function"
        or type(dryWatch)~="function" or type(dryOutput)~="function" then return false end
    local ok,watchName=pcall(dryNativeName,dryWatch)
    local read,outputName=pcall(dryNativeName,dryOutput)
    return ok and read and (watchName=="LuaJavaInvoker" or watchName=="MultiLuaJavaInvoker")
        and (outputName=="LuaJavaInvoker" or outputName=="MultiLuaJavaInvoker")
end
local function dryProof(body)
    local seal=dryBodies[body]
    dryBodies[body]=nil
    return seal
end
Restoration.dryProof=dryProof
local beginIndependent = Settlement.beginIndependentRestoration
local prepare = Settlement.observePreparation
local remember = Settlement.rememberPreparation
local planOptional = Settlement.planOptionalReturn
local activatedMods = getActivatedMods
local firstLine = getFirstLineOfClosure
local filename = getFilenameOfClosure
local sourceMatches = Proof.matches
local nativeOperations = Toolkit.ActionQueueOperations
local nativeProducer = nativeOperations and nativeOperations.producer
local nativeProducerVerified
-- This pointer is live only during our authenticated synchronous native pickup.
local function ownsWringPreparation(episode, action)
    if episode ~= independentWring or not episode or action ~= episode.pickup then return false end
    local callback, owner, method = nativeProducer(action)
    return callback == episode.callback and owner == ISInventoryPaneContextMenu
        and method == "onWringClothing" and episode.watch()
end
local ownIntentInstalled, independentHandIntent
local selectorOwn,selectorMeta,selectorRaw,selectorEqual=Proof.own,toolkitLuaMetatableMatches,rawget,rawequal
Restoration.ownsWringPreparation = ownsWringPreparation
local function installOwnIntent(saved)
    if ownIntentInstalled then return end
    local intent, menu = Toolkit.ActionQueueTidyIntent, ISInventoryPaneContextMenu
    local install,poll = intent and intent.install,intent and intent.pollOwn
    local pane,panel,element,object=ISInventoryPane,ISPanel,ISUIElement,ISBaseObject
    if not selectorEqual(Proof.own,selectorOwn)or not selectorEqual(toolkitLuaMetatableMatches,selectorMeta)
        or not selectorEqual(rawget,selectorRaw)or not selectorEqual(rawequal,selectorEqual)
        or type(selectorOwn)~='function'or type(selectorMeta)~='function'then return end
    local actual=selectorOwn(pane,'getActualItems') -- One own-field read at installation only.
    local utils,foodAge=ISInventoryTransferUtil,CleanUI_ToolkitFoodAge
    if type(install) ~= "function" or type(poll) ~= "function" or type(menu) ~= "table" or getmetatable(menu) ~= nil
        or type(pane) ~= "table" or type(actual) ~= "function"or type(utils)~='table'
        or not selectorMeta(utils,nil)or foodAge~=nil and(type(foodAge)~='table'or not selectorMeta(foodAge,nil))then return end
    -- Use the same exact selected context source already qualified by the own
    -- producer. CleanUI's public callbacks retain native equipment execution.
    local cleanContext=nativeReadRole==3229
    local callbacks = {OnPrimaryWeapon = {menu.OnPrimaryWeapon,cleanContext and 4138 or 3623},
        OnSecondWeapon = {menu.OnSecondWeapon,cleanContext and 4205 or 3689},
        OnTwoHandsEquip = {menu.OnTwoHandsEquip,cleanContext and 4183 or 3667},
        equipWeapon = {menu.equipWeapon,cleanContext and 4221 or 3705},
        transferIfNeeded = {menu.transferIfNeeded,cleanContext and 2263 or 1911}}
    if cleanContext then
        callbacks.cleanUIResetStaleTimedActionRetrigger={menu.cleanUIResetStaleTimedActionRetrigger,4036}
        callbacks.cleanUILogTimedActionFix={menu.cleanUILogTimedActionFix,4030}
    end
    local bindings={{owner = _G, keys = {"PZSurvivorToolkit","P4TidyUpMeister","ISInventoryPaneContextMenu","ISEquipWeaponAction",
            "ISInventoryTransferAction","ISInventoryPane","ISPanel","ISUIElement","ISBaseObject","ISInventoryTransferUtil",
            "CleanUI_ToolkitFoodAge","toolkitLuaMetatableMatches","rawget","rawequal","getActivatedMods","getFirstLineOfClosure","getFilenameOfClosure"}},
        {owner = Toolkit, keys = {"ActionQueueRestoration","ActionQueueTidyIntent","ActionQueuePolicy","Settings"}},
        {owner = Proof, keys = {"closure","matches","captureBindings","own"}},
        {owner = menu, keys = {"cleanUIResetStaleTimedActionRetrigger","cleanUILogTimedActionFix"}},
        {owner = utils, keys = {"newInventoryTransferAction"}},
        {owner = intent, keys = {"install","pollOwn"}}, {owner = saved.policy, keys = {"matchesNative"}},
        {owner = saved.settings, keys = {"actionQueue"}}}
    if foodAge then bindings[#bindings+1]={owner=foodAge,keys={'protocol','enhancedSourceSha256','updateCollapsedStack'}}end
    local watch=capture(bindings)
    local function selectorBinding()
        if not watch or not watch()then return false end
        -- Native UI ancestry is fixed depth. Prove roots and __index before
        -- inherited rawget, then prove this selector cannot come from a parent.
        return type(object)=='table'and type(element)=='table'and type(panel)=='table'
            and selectorMeta(object,nil)and selectorEqual(selectorRaw(object,'__index'),object)
            and selectorMeta(element,object)and selectorEqual(selectorRaw(element,'__index'),element)
            and selectorMeta(panel,element)and selectorEqual(selectorRaw(panel,'__index'),panel)
            and selectorMeta(pane,panel)and selectorRaw(panel,'getActualItems')==nil
            and selectorEqual(selectorRaw(pane,'getActualItems'),actual)
    end
    local function selectedSelector()
        local line=firstLine(actual)
        if line==916 then return sourceMatches('media/lua/client/ISUI/ISInventoryPane.lua',3795077573,nil,true)end
        local path='media/lua/client/ISUI/ISInventoryPane.lua'
        local original=sourceMatches(path,2870025445,'CleanUI',true)
        if line==4014 then
            -- CleanUI added a Has Been Read drawing callback after the selector.
            return foodAge==nil and (original or sourceMatches(path,338662150,'CleanUI',true))
        end
        if not original then return false end
        -- Exact reviewed Java compiler output (d3824561...), not a line range.
        local update=foodAge and foodAge.updateCollapsedStack
        return line==4016 and foodAge and foodAge.protocol==1
            and foodAge.enhancedSourceSha256=='34e7b696f17417b0e93cbb6b4d31e49b70bf5d2efa9e7975b362dd42df32ca0a'
            and type(update)=='function'and origin(update,'ISInventoryPane.lua')and firstLine(update)==955
    end
    if not watch or not origin(install,"ActionQueueTidyIntent.lua") or not origin(poll,"ActionQueueTidyIntent.lua")
        or firstLine(install) ~= 584 or firstLine(poll) ~= 444
        or not sourceMatches("media/lua/client/PZSurvivorToolkit/ActionQueueTidyIntent.lua",2938826591,"PZSurvivorToolkit",true)
        or not selectorBinding()or not origin(actual,"ISInventoryPane.lua")or not selectedSelector()
        or not sourceMatches("media/lua/client/ISUI/ISInventoryPaneContextMenu.lua",cleanContext and 1708080922 or 3980587789) then return end
    for name, entry in pairs(callbacks) do
        if type(entry[1]) ~= "function" or not origin(entry[1],"ISInventoryPaneContextMenu.lua")
            or firstLine(entry[1]) ~= entry[2] or not selectorBinding()
            or not selectorEqual(selectorRaw(menu,name),entry[1]) then return end
    end
    for name, entry in pairs(callbacks) do if not selectorEqual(selectorRaw(menu,name),entry[1]) then return end end
    local function valid(action)
        if not selectorBinding() or P4TidyUpMeister ~= nil or not independentHandIntent and saved.enabled() ~= true then return false end
        local ok,mods = pcall(activatedMods)
        if not ok or not mods or type(mods.contains) ~= "function" then return false end
        local checked,selected = pcall(mods.contains,mods,"P4TidyUpMeister")
        if not checked or selected ~= false or not selectorBinding() then return false end
        -- This installs observation, never queue/edit authority. Other explicit
        -- intent kinds remain outside the own optional-equipment slice.
        local accepted=action==nil or(selectorEqual(getmetatable(action),ISEquipWeaponAction)
            or selectorEqual(getmetatable(action),ISInventoryTransferAction))and saved.matches(action)
        return accepted and selectorBinding()
    end
    if not valid() then return end
    if install(valid,nil,nil,true)~=true then return end
    Events.OnPlayerUpdate.Add(function(player)
        poll(player) -- Captured authenticated callback clears its private state on guard loss.
    end)
    ownIntentInstalled = true
end
local function nativeDependencies()
    local policy, definitions, settings, operations = Toolkit.ActionQueuePolicy, Toolkit.ActionQueueDefinitions,
        Toolkit.Settings, Toolkit.ActionQueueOperations
    if type(policy) ~= "table" or getmetatable(policy) ~= nil
        or type(definitions) ~= "table" or getmetatable(definitions) ~= nil
        or type(settings) ~= "table" or getmetatable(settings) ~= nil
        or type(operations) ~= "table" or getmetatable(operations) ~= nil
        or type(settings.actionQueue) ~= "function" then return end
    -- Capture references before invoking metadata. nativeLease authenticates
    -- this candidate only after its source/export watch has been prepared.
    local saved = nativeSources or {policy = policy, definitions = definitions, settings = settings, operations = operations,
        matches = policy.matchesNative, ordinary = policy.isOrdinaryTransfer, carried = policy.isCarriedContainer,
        inspect = definitions.inspect, enabled = settings.actionQueue, producer = operations.producer}
    if policy ~= saved.policy or definitions ~= saved.definitions or settings ~= saved.settings or operations ~= saved.operations
        or policy.matchesNative ~= saved.matches or policy.isOrdinaryTransfer ~= saved.ordinary
        or policy.isCarriedContainer ~= saved.carried or definitions.inspect ~= saved.inspect
        or settings.actionQueue ~= saved.enabled or operations.producer ~= saved.producer then return end
    return saved
end
local function nativeLease()
    if P4TidyUpMeister ~= nil or PZSurvivorToolkit ~= Toolkit or Toolkit.ActionQueueRestoration ~= Restoration
        or Restoration.observeNative ~= observeNative or Restoration.ownsWringPreparation ~= ownsWringPreparation
        or Toolkit.ActionQueueSettlement ~= Settlement
        or Settlement.observePreparation ~= prepare or Settlement.rememberPreparation ~= remember
        or Settlement.planOptionalReturn ~= planOptional or Settlement.beginIndependentRestoration ~= beginIndependent
        or Proof.captureBindings ~= capture or Proof.closure ~= origin or Proof.matches ~= sourceMatches
        or getActivatedMods ~= activatedMods or type(activatedMods) ~= "function"
        or getFirstLineOfClosure ~= firstLine or type(firstLine) ~= "function"
        or getFilenameOfClosure ~= filename or type(filename) ~= "function" then return end
    local saved = nativeDependencies()
    if not saved then return end
    local watch = capture({
        {owner = _G, keys = {"PZSurvivorToolkit", "P4TidyUpMeister", "getActivatedMods", "getFirstLineOfClosure", "getFilenameOfClosure", "ISInventoryPaneContextMenu"}},
        {owner = Toolkit, keys = {"ActionQueueRestoration", "ActionQueueSettlement", "ActionQueuePolicy", "ActionQueueDefinitions", "ActionQueueOperations", "Settings"}},
        {owner = Restoration, keys = {"observeNative", "ownsWringPreparation"}},
        {owner = Settlement, keys = {"observePreparation", "rememberPreparation", "planOptionalReturn", "beginIndependentRestoration"}},
        {owner = Proof, keys = {"captureBindings", "closure", "matches"}},
        {owner = saved.policy, keys = {"matchesNative", "isOrdinaryTransfer", "isCarriedContainer"}},
        {owner = saved.definitions, keys = {"inspect"}},
        {owner = saved.operations, keys = {"producer"}},
        {owner = saved.settings, keys = {"actionQueue"}},
    })
    if not watch then return end
    if not nativeSources then
        if not origin(saved.matches, "ActionQueuePolicy.lua")
            or not origin(saved.ordinary, "ActionQueuePolicy.lua")
            or not origin(saved.carried, "ActionQueuePolicy.lua")
            or not origin(saved.inspect, "ActionQueueDefinitions.lua")
            or not origin(saved.producer, "ActionQueueOperations.lua")
            or not origin(prepare, "ActionQueueSettlement.lua")
            or not origin(remember, "ActionQueueSettlement.lua")
            or not origin(planOptional, "ActionQueueSettlement.lua") or not watch() then return end
        nativeSources = saved
    end
    return watch, saved
end
local function selectMenuRoles(watch)
    if nativeReadRole == nil then
        local path = "media/lua/client/ISUI/ISInventoryPaneContextMenu.lua"
        local role = false
        if sourceMatches(path, 3980587789) then role, nativeWringRole, nativeDryRole = 2799, 2560, 2738
        elseif sourceMatches(path, 1708080922) then role, nativeWringRole, nativeDryRole = 3229, 2959, 3168 end
        if not watch() then return false end
        nativeReadRole = role
    end
    return nativeReadRole and watch()
end

function Restoration.prepareOwnHandIntent()
    local watch,saved=nativeLease()
    if not watch or not selectMenuRoles(watch) then return false end
    independentHandIntent = true
    installOwnIntent(saved)
    return ownIntentInstalled == true and watch()
end

-- The pour action owns a FluidContainer wrapper, not an item field. Never
-- invent a replacement or search for a similar vessel after native emptying.
local fluidOwn = Proof.own
local function fluidItem(body)
    if Proof.own ~= fluidOwn or type(body) ~= "table" or getmetatable(body) ~= ISFluidEmptyAction
        or body.Type ~= "ISFluidEmptyAction" then return end
    local box = fluidOwn(body, "container")
    if type(box) ~= "table" or getmetatable(box) ~= ISFluidContainer
        or fluidOwn(box, "isFluidResource") ~= false or fluidOwn(box, "fluidResource") ~= nil
        or fluidOwn(box, "isInventoryItem") ~= true or fluidOwn(box, "isoPanel") ~= false then return end
    local fluid = fluidOwn(box, "fluidContainer")
    if not instanceof(fluid, "FluidContainer") or fluidOwn(body, "containerObject") ~= fluid then return end
    local item = fluid:getOwner()
    if instanceof(item, "InventoryItem") and item:getFluidContainer() == fluid then return item end
end
Restoration.fluidItem = fluidItem
local function ownsFluidPreparation(episode, action)
    if not episode or episode ~= independentFluid or action ~= episode.pickup then return false end
    local callback, owner, method = nativeProducer(action)
    return callback == episode.callback and owner == ISFluidContainerMenu
        and method == "emptyFluidContainer" and episode.watch()
end
Restoration.ownsFluidPreparation = ownsFluidPreparation

local function observeFluid(action, callback)
    if not enabled(action.character) then return false end
    local watch, saved = nativeLease()
    if not watch or not origin(callback, "ISFluidContainerMenu.lua") or firstLine(callback) ~= 51
        or not sourceMatches("media/lua/client/ISUI/ISFluidContainerMenu.lua",2426256310,nil,true) then return false end
    local menu, resolve = ISFluidContainerMenu, fluidItem
    local bodyWatch = capture({
        {owner = _G, keys = {"ISFluidContainerMenu","ISFluidEmptyAction","ISFluidContainer"}},
        {owner = menu, keys = {"emptyFluidContainer"}},
        {owner = Proof, keys = {"own"}},
        {owner = Restoration, keys = {"fluidItem","ownsFluidPreparation"}},
    })
    local function live()
        if not watch() or not bodyWatch or not bodyWatch() or P4TidyUpMeister ~= nil then return false end
        local ok, mods = pcall(activatedMods)
        if not ok or not mods or type(mods.contains) ~= "function" then return false end
        local checked, selected = pcall(mods.contains,mods,"P4TidyUpMeister")
        return checked and selected == false and watch() and bodyWatch()
    end
    if not live() then return false end
    local token, actor = action.toolkitQueueOperation, action.character
    if type(token) ~= "table" or getmetatable(token) ~= nil then return false end
    if action.Type == "ISFluidEmptyAction" then
        local seal = rawget(token,fluidEpisodeMarker)
        local episode = type(seal) == "function" and origin(seal,"ActionQueueRestoration.lua") and seal(token)
        token[fluidEpisodeMarker] = nil
        if not episode or episode.actor ~= actor or not live() then return false end
        local item, pickup = resolve(action), episode.pickup
        if not item or pickup.item ~= item or not saved.matches(action) then return false end
        episode.body = action
        local contract = saved.inspect(action)
        if type(contract) ~= "table" or contract.knownInputs == false or not live() then return false end
        local id, kind = item:getID(), item:getFullType()
        local function lease(preparation, body, phase)
            if not live() or preparation ~= pickup or body ~= action or body.character ~= actor
                or pickup.character ~= actor or pickup.toolkitQueueOperation ~= token or body.toolkitQueueOperation ~= token
                or not saved.matches(body) then return false end
            local current = resolve(body)
            if not current or current:getID() ~= id or current:getFullType() ~= kind
                or current ~= item and not isClient() or actor:isEquipped(current)
                or not saved.carried(pickup.srcContainer,actor) then return false end
            if not optionalEnabled(actor,phase) then return false,'opted-out' end
            return live()
        end
        return planOptional(action,lease,contract,resolve) == true
    end
    local source, item = action.srcContainer, action.item
    if action.Type ~= "ISInventoryTransferAction" or not saved.matches(action) or not saved.ordinary(action)
        or not item or not instanceof(item,"InventoryItem") or not item:getFluidContainer()
        or actor:isEquipped(item) or action.destContainer ~= actor:getInventory()
        or not saved.carried(source,actor) or source == actor:getInventory() or not live() then return false end
    if rawget(token,fluidEpisodeMarker) ~= nil then return false end
    local episode = {actor=actor,pickup=action,callback=callback,watch=live}
    -- Independent restoration must also work when queue editing was disabled
    -- before loading the game. Settlement authenticates this synchronous owner.
    if saved.enabled() ~= true then
        independentFluid = episode
        local opened, accepted = pcall(beginIndependent,episode,action)
        independentFluid = nil
        if not opened or accepted ~= true or not live() then return false end
    end
    local handle = prepare(action, {
        guard = function(value)
            return value == action and value.character == actor and value.srcContainer == source
                and value.destContainer == actor:getInventory() and saved.matches(value) and saved.ordinary(value)
                and saved.carried(source,actor) and live()
        end,
        capture = function() return {source=source} end,
        observed = function() return false end,
    })
    if not handle or not live() then return false end
    token[fluidEpisodeMarker] = function(candidate) if candidate == token then return episode end end
    return true
end

local function ownsDryPreparation(episode, action)
    if not episode or episode ~= independentDry or action ~= episode.pickup then return false end
    local callback, owner, method = nativeProducer(action)
    return callback == episode.callback and owner == ISInventoryPaneContextMenu
        and method == "dryMyself" and episode.watch()
end
Restoration.ownsDryPreparation = ownsDryPreparation
local function dryItem(item)
    return instanceof(item,"DrainableComboItem")
        and (item:getFullType()=="Base.BathTowel" or item:getFullType()=="Base.DishCloth")
end
local function observeDry(action,callback)
    local actor=action.character
    if not enabled(actor) then return false end
    local watch,saved=nativeLease()
    if not watch or not selectMenuRoles(watch) or not origin(callback,"ISInventoryPaneContextMenu.lua")
        or firstLine(callback)~=nativeDryRole then return false end
    local bodyWatch=capture({{owner=_G,keys={"ISDryMyself","ISInventoryPaneContextMenu"}},
        {owner=ISInventoryPaneContextMenu,keys={"dryMyself"}},
        {owner=Restoration,keys={"ownsDryPreparation","dryProof"}}})
    local function live()
        if not watch() or not bodyWatch or not bodyWatch() or P4TidyUpMeister~=nil
            or Restoration.dryProof~=dryProof then return false end
        local ok,mods=pcall(activatedMods)
        if not ok or not mods or type(mods.contains)~="function" then return false end
        local checked,selected=pcall(mods.contains,mods,"P4TidyUpMeister")
        return checked and selected==false and watch() and bodyWatch()
    end
    local token=action.toolkitQueueOperation
    if type(token)~="table" or getmetatable(token)~=nil or not live() then return false end
    if action.Type=="ISDryMyself" then
        local seal=rawget(token,dryEpisodeMarker)
        local episode=type(seal)=="function" and origin(seal,"ActionQueueRestoration.lua") and seal(token)
        token[dryEpisodeMarker]=nil
        if not episode or episode.actor~=actor or not saved.matches(action) or not dryItem(action.item)
            or action.item~=episode.pickup.item or not live() then return false end
        episode.body=action
        local item,id,kind=action.item,action.item:getID(),action.item:getFullType()
        local proof={}
        if dryNativeBinding() then
            proof.watch=function(body)
                if body~=action or not live() or not dryNativeBinding() then return end
                local root=actor:getInventory()
                local current=root:getItemById(id)
                if not current or not body.item or current~=body.item and not isClient()
                    or body.item:getID()~=id or body.item:getFullType()~=kind
                    or current:getContainer()~=root or current:getFullType()~=kind then return end
                return dryWatch(actor,current)
            end
            proof.output=function(ticket)
                if not live() or not dryNativeBinding() then return end
                local current=dryOutput(ticket)
                local expected=kind=="Base.BathTowel" and "Base.BathTowelWet" or "Base.DishClothWet"
                if instanceof(current,"InventoryItem") and current:getFullType()==expected then return current end
            end
        end
        local ticket
        dryBodies[action]=function(phase,value)
            if phase=="watch" and value==action then
                local queue=ISTimedActionQueue.queues[actor]
                if not queue or queue.current~=action or queue.queue[1]~=action then return end
                if not ticket and proof.watch then ticket=proof.watch(action) end
                return ticket
            end
            if phase=="output" and value==ticket and ticket and proof.output then return proof.output(ticket) end
        end
        local function lease(pickup,body,phase)
            if not live() or body~=action or pickup~=episode.pickup or body.character~=actor
                or not saved.matches(body) then return false,"binding" end
            if actor:isEquipped(body.item) then return false,"equipped" end
            if not saved.carried(pickup.srcContainer,actor) then return false,"destination" end
            local current=body.item
            if not current then return false end
            local original=current:getID()==id and current:getFullType()==kind and (current==item or isClient())
            local output=ticket and proof.output and proof.output(ticket)
            if not original and current~=output then return false,"output" end
            if not optionalEnabled(actor,phase) then return false,"opted-out" end
            return live()
        end
        -- Native drying consumes only this exact towel and character wetness.
        -- The general hygiene row stays conservative about its wet output;
        -- this private producer claim grants no queue edit authority.
        local planned=planOptional(action,lease,{knownInputs=true,items={[id]=true}})==true
        dryBodies[action]=nil
        return planned
    end
    local source,item=action.srcContainer,action.item
    if action.Type~="ISInventoryTransferAction" or not saved.matches(action) or not saved.ordinary(action)
        or not dryItem(item) or actor:isEquipped(item) or action.destContainer~=actor:getInventory()
        or source==actor:getInventory() or not saved.carried(source,actor)
        or rawget(token,dryEpisodeMarker)~=nil or not live() then return false end
    local episode={actor=actor,pickup=action,callback=callback,watch=live}
    if saved.enabled()~=true then
        local previous=independentDry
        independentDry=episode
        local opened,accepted=pcall(beginIndependent,episode,action)
        independentDry=previous
        if not opened or accepted~=true or not live() then return false end
    end
    local handle=prepare(action,{guard=function(value)
        return value==action and value.character==actor and value.srcContainer==source
            and value.destContainer==actor:getInventory() and saved.matches(value) and saved.ordinary(value)
            and saved.carried(source,actor) and live()
    end,capture=function()return {source=source}end,observed=function()return false end})
    if not handle or not live() then return false end
    token[dryEpisodeMarker]=function(candidate)if candidate==token then return episode end end
    return true
end

-- Hand-only restoration is observation, not the generic editor's projected
-- equip permission. A passive book/map/food can occupy a native hand even
-- though the projection helper intentionally admits fewer Java item classes.
function Restoration.passiveHands(actor,inventory)
    local function row(item)
        if not item then return false end
        if not instanceof(item,'InventoryItem')or item:getContainer()~=inventory
            or inventory:getItemById(item:getID())~=item or item:getAttachedSlot()~=-1
            or item:isForceDropHeavyItem()or item:canBeActivated()or item:getWorldItem()
            or item:getIsCraftingConsumed()or item:hasTag(ItemTag.REPLACE_PRIMARY)
            or item:hasTag(ItemTag.WEARABLE)or actor:isEquippedClothing(item)
            or item:isRequiresEquippedBothHands()then return end
        local weapon=instanceof(item,'HandWeapon')
        if weapon and item:getSwingAnim()=='Handgun'then return end
        return {item=item,requiresBoth=false,handWeapon=weapon,handgun=false}
    end
    local primary,secondary=actor:getPrimaryHandItem(),actor:getSecondaryHandItem()
    local left,right=row(primary),row(secondary)
    if left==nil or right==nil or primary and primary==secondary
        or actor:getPrimaryHandItem()~=primary or actor:getSecondaryHandItem()~=secondary then return end
    return {primary=left,secondary=right}
end
require "PZSurvivorToolkit/ActionQueueFarmingRestoration"
require "PZSurvivorToolkit/ActionQueueGroundActions"
require "PZSurvivorToolkit/ActionQueueAnimalCareRestoration"
require "PZSurvivorToolkit/ActionQueueAnimalRestoration"
require "PZSurvivorToolkit/ActionQueueConstruction"
require "PZSurvivorToolkit/ActionQueueTireRestoration"
require "PZSurvivorToolkit/ActionQueueVehicleParts"
require "PZSurvivorToolkit/ActionQueueWeaponUpgrades"
require "PZSurvivorToolkit/ActionQueueFirearmRestoration"
local radialAlarm = require "PZSurvivorToolkit/ActionQueueRadialAlarm"
local fishingRestoration = require "PZSurvivorToolkit/ActionQueueFishingRestoration"
observeNative = function(action)
    fishingRestoration.observe(action)
    if (action.Type == "ISInventoryTransferAction" and action.onCompleteFunc or action.Type == "ISStopAlarmClockAction")
        and not P4TidyUpMeister then radialAlarm.observe(action) end
    local scrap = Toolkit.ActionQueueWorldScrap
    if scrap and scrap.observeNative then scrap.observeNative(action) end
    -- Existing P4 runs pay only this cheap check. Selection is checked separately
    -- below, so a selected mod with a delayed/missing global never enables us.
    if P4TidyUpMeister ~= nil or PZSurvivorToolkit ~= Toolkit
        or Toolkit.ActionQueueRestoration ~= Restoration or Restoration.observeNative ~= observeNative
        or Toolkit.ActionQueueOperations ~= nativeOperations
        or not nativeOperations or nativeOperations.producer ~= nativeProducer
        or Proof.closure ~= origin or getFilenameOfClosure ~= filename then return false end
    if not nativeProducerVerified then
        if not origin(nativeProducer, "ActionQueueOperations.lua") or P4TidyUpMeister ~= nil
            or PZSurvivorToolkit ~= Toolkit or Toolkit.ActionQueueRestoration ~= Restoration
            or Restoration.observeNative ~= observeNative or Toolkit.ActionQueueOperations ~= nativeOperations
            or nativeOperations.producer ~= nativeProducer or getFilenameOfClosure ~= filename
            or Proof.closure ~= origin then return false end
        nativeProducerVerified = true -- Immutable callback metadata only.
    end
    local callback, owner, method = nativeProducer(action)
    if owner == ISFluidContainerMenu and method == "emptyFluidContainer" then return observeFluid(action,callback) end
    if owner == ISInventoryPaneContextMenu and method == "dryMyself" then return observeDry(action,callback) end
    -- Unrelated enqueues do no source-file, mod-list or contract inspection.
    if owner ~= ISInventoryPaneContextMenu or (method ~= "readItem" and method ~= "onWringClothing") then return false end
    local watch, saved = nativeLease()
    if not watch or saved.producer ~= nativeProducer
        or not origin(callback, "ISInventoryPaneContextMenu.lua") or not watch() then return false end
    local lineOk, line = pcall(firstLine, callback)
    if not lineOk or (method == "readItem" and line ~= 2799 and line ~= 3229)
        or (method == "onWringClothing" and line ~= 2560 and line ~= 2959) or not watch() then return false end
    local ok, mods = pcall(activatedMods)
    if not ok or not mods or type(mods.contains) ~= "function" then return false end
    local selected, present = pcall(mods.contains, mods, "P4TidyUpMeister")
    if not selected or present ~= false or method == "readItem" and saved.enabled() ~= true or not watch() then return false end
    -- Cache immutable source qualification only, after the cheap provider and
    -- setting gates. Unsupported source is not reread for every book click.
    if not selectMenuRoles(watch) then return false end
    if line ~= (method == "readItem" and nativeReadRole or nativeWringRole) or not watch() then return false end
    installOwnIntent(saved)
    if method=="onWringClothing" and not enabled(action.character) then return false end
    if method ~= "onWringClothing" or action.Type ~= "ISWringClothing" then remember(action, saved.inspect) end
    if method == "onWringClothing" and action.Type == "ISWringClothing" then
        local token = action.toolkitQueueOperation
        local seal = type(token) == "table" and getmetatable(token) == nil and rawget(token, wringEpisodeMarker)
        local independent = type(seal) == "function" and origin(seal, "ActionQueueRestoration.lua") and seal(token) or nil
        if independent then
            token[wringEpisodeMarker] = nil
            if independent.actor ~= action.character or independent.pickup.item ~= action.item then return false end
            independent.body = action
        end
        if saved.enabled() ~= true and not independent then return false end
        local wring, item, actor = Toolkit.ActionQueueWring, action.item, action.character
        if type(wring) ~= "table" or getmetatable(wring) ~= nil or not item
            or not instanceof(item, "Clothing") or actor:isEquipped(item)
            or type(wring.callbacksTrusted) ~= "function" or type(wring.inspectPrepared) ~= "function"
            or type(wring.matchesPrepared) ~= "function" then return false end
        local matches, inspector, binding = wring.callbacksTrusted, wring.inspectPrepared, wring.matchesPrepared
        local bodyWatch = capture({{owner = Toolkit, keys = {"ActionQueueWring"}},
            {owner = wring, keys = {"callbacksTrusted", "inspectPrepared", "matchesPrepared"}}, {owner = owner, keys = {method}}})
        if not bodyWatch or not origin(matches, "ActionQueueWring.lua")
            or not origin(inspector, "ActionQueueWring.lua") or not origin(binding, "ActionQueueWring.lua")
            or not sourceMatches("media/lua/client/PZSurvivorToolkit/ActionQueueWring.lua",2590770586,"PZSurvivorToolkit",true)
            or not bodyWatch() or not watch() then return false end
        local contract = inspector(action)
        if not contract or not contract.edit or contract.edit.complete ~= true
            or not matches(action) or not watch() or not bodyWatch() then return false end
        -- This lease survives the synchronous producer. No later completion can
        -- reconstruct producer authority from public action fields.
        local function lease(pickup, body, phase)
            if not watch() or not bodyWatch() or P4TidyUpMeister ~= nil then return false,"source" end
            local listed, currentMods = pcall(activatedMods)
            if not listed or not currentMods or type(currentMods.contains) ~= "function" then return false,"mod-list" end
            local checked, selected = pcall(currentMods.contains, currentMods, "P4TidyUpMeister")
            if not checked or selected ~= false or not watch() or not bodyWatch() then return false,"provider" end
            if not body or binding(body) ~= true then return false,"body-binding" end
            if body ~= action or saved.enabled() ~= true and not independent then return false,"body-owner" end
            if item ~= body.item then
                local canonical = body.item
                if not isClient() or not canonical or canonical:getID() ~= item:getID()
                    or canonical:getFullType() ~= item:getFullType() then return false,"body-item" end
                local root = actor:getInventory()
                if canonical:getContainer() ~= root or root:getItemById(item:getID()) ~= canonical then return false,"body-canonical" end
            end
            if body.character ~= actor or not instanceof(item,"Clothing") then return false,"actor-item" end
            if actor:isEquipped(body.item) then return false,"equipped" end
            if not (pickup.item == item or isClient() and pickup.item and pickup.item:getID() == item:getID()
                and pickup.item:getFullType() == item:getFullType()) then return false,"pickup-item" end
            if pickup.character ~= actor or not matches(body) then return false,"callback" end
            if not optionalEnabled(actor,phase) then return false,'opted-out' end
            return watch() and bodyWatch()
        end
        return planOptional(action, lease, contract) == true
    end
    local source, actor = action.srcContainer, action.character
    local shelfWatch, worldContainer
    local function eligibleSource()
        if saved.carried(source, actor) then return true end
        if method ~= "readItem" then return false end
        if not shelfWatch then
            local adapters = Toolkit.ActionQueueItemEditAdapters
            if type(adapters) ~= "table" or getmetatable(adapters) ~= nil
                or type(adapters.worldContainer) ~= "function" then return false end
            local member = adapters.worldContainer
            local lease = capture({{owner = Toolkit, keys = {"ActionQueueItemEditAdapters"}},
                {owner = adapters, keys = {"worldContainer"}}})
            if not lease or not origin(member, "ActionQueueItemEditAdapters.lua") or not lease() or not watch() then return false end
            shelfWatch, worldContainer = lease, member
        end
        if not shelfWatch() then return false end
        -- Only the exact fixed world container is eligible. Nested world bags,
        -- unloaded/replaced storage and a shelf outside current reach stay closed.
        local chain = worldContainer(source, actor)
        return type(chain) == "table" and #chain == 1 and chain[1] == source and shelfWatch()
    end
    if not watch() or action.Type ~= "ISInventoryTransferAction" or not saved.matches(action)
        or not saved.ordinary(action) or not action.item
        or action.destContainer ~= action.character:getInventory()
        or not eligibleSource() or not watch() then return false end
    if method == "onWringClothing" and (not instanceof(action.item, "Clothing")
        or action.character:isEquipped(action.item)) then return false end
    if method == "onWringClothing" and saved.enabled() ~= true then
        local token = action.toolkitQueueOperation
        if type(token) ~= "table" or getmetatable(token) ~= nil or rawget(token, wringEpisodeMarker) ~= nil then return false end
        local episode = {actor = action.character, pickup = action, callback = callback, watch = watch}
        local previous = independentWring
        independentWring = episode
        local opened, accepted = pcall(beginIndependent, episode, action)
        independentWring = previous
        if not opened or accepted ~= true or not watch() then return false end
        token[wringEpisodeMarker] = function(candidate) if candidate == token then return episode end end
    end
    local function guard(value)
        return value == action and watch() and value.character == actor and value.srcContainer == source
            and saved.matches(value) and saved.ordinary(value) and eligibleSource() and watch()
    end
    local handle = prepare(action, {guard = guard,
        capture = function(value) return {source = value.srcContainer} end,
        observed = function() return false end})
    return handle ~= nil and watch()
end
Restoration.observeNative = observeNative

-- Native perform advances the Lua queue before complete consumes food. Keep
-- that exact native episode until complete/removal even with the editor off;
-- otherwise a newly missing zero-time return can reset the independent tail.
local nativeReturn = nativeOperations and nativeOperations.isNativeReturn
local nativeReturnCompletion, skipMissingNativeReturns
local nativeFoodReturnMarker = {}
local function returnSources()
    local watch,saved = nativeLease()
    if not watch or nativeOperations.isNativeReturn ~= nativeReturn
        or not origin(nativeReturn,"ActionQueueOperations.lua")
        or Restoration.nativeReturnCompletion ~= nativeReturnCompletion
        or Restoration.skipMissingNativeReturns ~= skipMissingNativeReturns then return end
    local ok,mods = pcall(activatedMods)
    if not ok or not mods or type(mods.contains) ~= "function" then return end
    local checked,selected = pcall(mods.contains,mods,"P4TidyUpMeister")
    if checked and selected == false and watch() then return watch,saved end
end
local function singletonReturn(value,actor)
    if type(value) ~= "table" or value.character ~= actor or value.action or value.started
        or (value.transactionId or 0) ~= 0 or value.onCompleteFunc or value.toolkitTransferGuard
        or not nativeReturn(value) then return false end
    local groups = value.queueList
    if type(groups) ~= "table" or getmetatable(groups) ~= nil or #groups ~= 1 then return false end
    for key in pairs(groups) do if key ~= 1 then return false end end
    local group = groups[1]
    if type(group) ~= "table" or getmetatable(group) ~= nil then return false end
    local items = group.items
    if type(items) ~= "table" or getmetatable(items) ~= nil or #items ~= 1 or items[1] ~= value.item then return false end
    for key in pairs(items) do if key ~= 1 then return false end end
    return true
end
nativeReturnCompletion = function(action)
    if isClient() or Toolkit.Settings.actionQueue() or not action
        or action.Type ~= "ISEatFoodAction" or getmetatable(action) ~= ISEatFoodAction then return false end
    local watch,saved = returnSources()
    if not watch or not saved.matches(action) or not instanceof(action.item,"InventoryItem") then return false end
    local actor,token = action.character,action.toolkitQueueOperation
    local queue = ISTimedActionQueue.queues[actor]
    if not queue or queue.current ~= action or queue.queue[1] ~= action or #queue.queue > 32 then return false end
    local id,kind = action.item:getID(),action.item:getFullType()
    for index=2,#queue.queue do
        local member = queue.queue[index]
        if member.character ~= actor or member.toolkitQueueOperation ~= token or member.action or member.started then return false end
        if singletonReturn(member,actor) and member.item:getID() == id and member.item:getFullType() == kind then
            if not watch() then return false end
            local receipt = {body=action,native=action.action,actor=actor,token=token,queue=queue,list=queue.queue,
                generation=queue.toolkitOperationGeneration or 0,root=actor:getInventory(),item=action.item,
                id=id,kind=kind,returned=member,destination=member.destContainer}
            action[nativeFoodReturnMarker] = function(body,key)
                if body == action and key == nativeFoodReturnMarker then return receipt end
            end
            return true
        end
        if not saved.matches(member) then return false end
    end
    return false
end
skipMissingNativeReturns = function(queue,current)
    if not current or current.Type ~= "ISEatFoodAction" or isClient() or Toolkit.Settings.actionQueue() then return end
    local seal = fluidOwn(current,nativeFoodReturnMarker)
    if type(seal) ~= "function" or not origin(seal,"ActionQueueRestoration.lua") then return end
    local receipt = seal(current,nativeFoodReturnMarker)
    current[nativeFoodReturnMarker] = nil -- One completed body consumes only its own captured return.
    local watch = returnSources()
    if not watch or type(receipt) ~= "table" or receipt.body ~= current or receipt.queue ~= queue
        or not receipt.native or current.action ~= receipt.native or current.character ~= receipt.actor or current.toolkitQueueOperation ~= receipt.token
        or queue.queue ~= receipt.list or (queue.toolkitOperationGeneration or 0) ~= receipt.generation
        or queue.current ~= current or queue.queue[1] ~= current or #queue.queue > 32
        or ISTimedActionQueue.queues[current.character] ~= queue or queue.toolkitCancel or queue.toolkitGroupCancel then return end
    local root,pending = receipt.root,receipt.returned
    local index = queue:indexOf(pending)
    if not index or index <= 1 or current.character:getInventory() ~= root or current.item ~= receipt.item
        or current.item:getID() ~= receipt.id or current.item:getFullType() ~= receipt.kind
        or pending.toolkitQueueOperation ~= receipt.token or not singletonReturn(pending,current.character)
        or pending.item:getID() ~= receipt.id or pending.item:getFullType() ~= receipt.kind
        or pending.srcContainer ~= root or pending.destContainer ~= receipt.destination
        or root:getItemById(receipt.id) ~= nil or root:containsID(receipt.id)
        or current.character:getCharacterActions():contains(receipt.native) or not watch() then return end
    for position=2,index do
        local member=queue.queue[position]
        if member.toolkitQueueOperation ~= receipt.token or member.character ~= receipt.actor or member.action or member.started then return end
    end
    -- Retire only the exact source-proven auto-return captured before this
    -- food's native perform; its actual completed physical ID is now absent.
    table.remove(queue.queue,index)
    Toolkit.ActionQueueAcknowledgements.retireEditorMember(queue,pending)
end
Restoration.nativeReturnCompletion = nativeReturnCompletion
Restoration.skipMissingNativeReturns = skipMissingNativeReturns

Restoration.borrowedReturns = borrowedReturns
return Restoration
