-- WMI temporarily replaces the class water rule, but skips restoration when
-- native completion throws. Keep its completion/effects and close that scope.
local Rule = {}
local Proof = require "PZSurvivorToolkit/SourceProof"
local matches, closure = Proof.matches, Proof.closure
local owner, methods, replacement
local nativeBase, nativeObject, nativeNew, nativeDerive
local lastInstallReason = "not-installed"
local ownMember = Proof.own
local function pack(...) return {n = select("#", ...), ...} end

local function named(prefix, name)
    return prefix .. (type(name) == "string" and name:sub(1, 64) or type(name))
end
local function refused(reason)
    lastInstallReason = reason
    return false, reason
end
local function hierarchy(class, base, object, constructor, derive, expectedType)
    if type(class) ~= "table" then return false, "hierarchy:wash-not-table" end
    if type(base) ~= "table" or ISBaseTimedAction ~= base then return false, "hierarchy:base-identity" end
    if type(object) ~= "table" or ISBaseObject ~= object then return false, "hierarchy:object-identity" end
    if getmetatable(class) ~= base then return false, "hierarchy:wash-metatable" end
    if ownMember(class, "SuperType") ~= base then return false, "hierarchy:wash-superclass" end
    if getmetatable(base) ~= object then return false, "hierarchy:base-metatable" end
    if ownMember(base, "SuperType") ~= object then return false, "hierarchy:base-superclass" end
    if getmetatable(object) ~= nil then return false, "hierarchy:object-metatable" end
    if ownMember(base, "Type") ~= "ISBaseTimedAction" then return false, "hierarchy:base-type" end
    if ownMember(object, "Type") ~= "ISBaseObject" then return false, "hierarchy:object-type" end
    if ownMember(class, "Type") ~= expectedType then return false, "hierarchy:wash-type" end
    if ownMember(base, "__index") ~= base then return false, "hierarchy:base-index" end
    if ownMember(object, "__index") ~= object then return false, "hierarchy:object-index" end
    if ownMember(base, "new") ~= constructor then return false, "hierarchy:constructor-changed" end
    if ownMember(object, "derive") ~= derive then return false, "hierarchy:derive-changed" end
    -- Observing source loaders can restore an inherited native callback into
    -- this own slot. Its exact reviewed identity, rather than its slot, matters.
    local baseDerive = ownMember(base, "derive")
    if baseDerive ~= nil and baseDerive ~= derive then return false, "hierarchy:base-own-derive" end
    if ownMember(class, "derive") ~= nil then return false, "hierarchy:wash-own-derive" end
    -- Native derive sets only its parent's index. Native base-action new sets
    -- this class's own index on first construction, after shared startup.
    local index = ownMember(class, "__index")
    if index ~= nil and index ~= class then return false, "hierarchy:wash-index" end
    return true
end
local function unchanged()
    if not owner then return false, lastInstallReason end
    if ISWashClothing ~= owner then return false, "class-identity-changed" end
    if owner._wmiPatchedReturnContainer ~= true then return false, "wmi-marker-changed" end
    if Proof.matches ~= matches or Proof.closure ~= closure or Proof.own ~= ownMember then return false, "proof-api-changed" end
    local valid, reason = hierarchy(owner, nativeBase, nativeObject, nativeNew, nativeDerive, "ISWashClothing")
    if not valid then return false, reason end
    for name, callback in pairs(methods) do
        if owner[name] ~= (name == "complete" and replacement or callback) then return false, named("method-changed:", name) end
    end
    for name, callback in pairs(owner) do
        if type(callback) == "function" and name ~= "derive" and not methods[name] then return false, named("method-added:", name) end
    end
    return true, "installed"
end

Rule.unchanged = unchanged

function Rule.matchesComplete(callback)
    if not owner then return false, lastInstallReason end
    if callback ~= replacement then return false, "completion-not-owned" end
    return unchanged()
end

-- The constructor takes a snapshot. Keep its order and only let native
-- completion spend items still eligible for this actor. A later addition
-- belongs to the next wash.
local function remainingSoap(character, soaps, fluids)
    if not instanceof(soaps, "List") or soaps:size() == 0 then return end
    local current = character:getInventory():getSoapList(nil, fluids)
    local filtered
    for i = 0, soaps:size() - 1 do
        local soap = soaps:get(i)
        if current:contains(soap) then
            if filtered then filtered:add(soap) end
        elseif not filtered then
            filtered = ArrayList.new()
            for j = 0, i - 1 do filtered:add(soaps:get(j)) end
        end
    end
    return filtered
end

local function carriedBag(root, destination)
    local bag = destination:getContainingItem()
    if bag and rawequal(bag:getItemContainer(), destination) and rawequal(root:getItemById(bag:getID()), bag) then return bag end
end

-- Defer only the dedicated WashFix return until the native wash creates the
-- actual clean item. Capacity checks need that item and the current bag.
local function deferReturn(action)
    local destination, item = action.wmiReturnContainer, action.item
    if isClient() or not destination or type(action.wmiWaterOverride) ~= "number"
        or not action.character or not item or not item.getItemAfterCleaning
        or instanceof(item, "Clothing") or instanceof(item, "InventoryContainer") then return end
    local afterType = item:getItemAfterCleaning()
    if not afterType or afterType == "" then return end
    local root = action.character:getInventory()
    if destination == root then return end
    local guard = {destination = destination, root = root, actor = action.character, input = item, afterType = afterType}
    guard.bag = carriedBag(root, destination)
    if guard.bag and item:getContainer() == root then
        local before, items = {}, root:getItems()
        for i = 0, items:size() - 1 do before[items:get(i)] = true end
        guard.before = before
    end
    return guard
end

local coroutineOf, frameTop, callframe = getCurrentCoroutine, getCallframeTop, getCoroutineCallframeStack
local frameFile, frameLine, javaName = getFilenameOfCallframe, getLineNumber, getClassSimpleName
local activeOutput

local function callWithOutput(guard, complete, ...)
    local previous, send = activeOutput, sendAddItemToContainer
    local delegate = previous and send == previous.callback and previous.delegate or send
    if not guard.before or type(coroutineOf) ~= "function" or type(frameTop) ~= "function"
        or type(callframe) ~= "function" or type(frameFile) ~= "function" or type(frameLine) ~= "function"
        or type(javaName) ~= "function" or type(delegate) ~= "function" or javaName(delegate) ~= "LuaJavaInvoker"
        or coroutineOf ~= getCurrentCoroutine or frameTop ~= getCallframeTop or callframe ~= getCoroutineCallframeStack
        or frameFile ~= getFilenameOfCallframe or frameLine ~= getLineNumber or javaName ~= getClassSimpleName then
        return pack(pcall(complete, ...))
    end
    local thread = coroutineOf()
    if not thread then return pack(pcall(complete, ...)) end
    local top = frameTop(thread)
    local caller = callframe(thread, top - 2)
    if not caller then return pack(pcall(complete, ...)) end
    local scope = {delegate = delegate}
    local function matching(frame, name)
        local file = frame and frameFile(frame)
        return type(file) == "string" and file:match("([^/\\]+)$") == name
    end
    local function observe(container, item)
        if container ~= guard.root or coroutineOf() ~= thread or frameTop(thread) ~= top + 6
            or not rawequal(callframe(thread, top - 2), caller) then return end
        -- The source-pinned WMI completion delegates directly to the pinned
        -- native function. Capture its AddItem result before water/equip events
        -- can move it or add another clean item.
        local native = callframe(thread, top + 1)
        if not matching(native, "ISWashClothing.lua") or frameLine(native) ~= 152
            or not matching(callframe(thread, top), "WMI_PatchWashClothing.lua") then return end
        if guard.observed or not item or guard.before[item] or item:getFullType() ~= guard.afterType
            or not rawequal(item:getContainer(), guard.root) then
            guard.output = nil
        else
            guard.output, guard.outputId = item, item:getID()
        end
        guard.observed = true
    end
    scope.callback = function(container, item, ...)
        local ok = pcall(observe, container, item)
        if not ok then guard.observed, guard.output = true, nil end
        return delegate(container, item, ...)
    end
    activeOutput, sendAddItemToContainer = scope, scope.callback
    local result = pack(pcall(complete, ...))
    activeOutput = previous
    if sendAddItemToContainer == scope.callback then
        sendAddItemToContainer = send
    else
        guard.output = nil
    end
    return result
end

local function finishReturn(guard)
    if not guard.before or not guard.output then return end
    local actor, root, destination = guard.actor, guard.root, guard.destination
    local output, items = nil, root:getItems()
    for i = 0, items:size() - 1 do
        local item = items:get(i)
        if not guard.before[item] and item:getFullType() == guard.afterType then
            if output then return end
            output = item
        end
    end
    if not rawequal(output, guard.output) then return end
    local id = guard.outputId
    local function canReturn()
        return rawequal(actor:getInventory(), root) and rawequal(carriedBag(root, destination), guard.bag)
            and not rawequal(guard.input:getContainer(), root) and rawequal(output:getContainer(), root)
            and output:getID() == id and output:getFullType() == guard.afterType
            and id ~= guard.input:getID() and rawequal(root:getItemWithID(id), output)
            and not destination:getItemById(id)
    end
    if not canReturn() or not destination:hasRoomFor(actor, output) or not canReturn() then return end
    -- AddItem removes the source instance on success. A rejected add leaves it in root.
    if rawequal(destination:AddItem(output), output) and rawequal(output:getContainer(), destination)
        and rawequal(destination:getItemWithID(id), output) and not rawequal(root:getItemWithID(id), output) then
        if sendRemoveItemFromContainer then sendRemoveItemFromContainer(root, output) end
        if sendAddItemToContainer then sendAddItemToContainer(destination, output) end
    end
end

function Rule.install()
    if owner then return unchanged() end
    if Proof.matches ~= matches or Proof.closure ~= closure or Proof.own ~= ownMember then return refused("proof-api-changed") end
    if not getActivatedMods or not getActivatedMods():contains("WashFix") then return refused("mod-inactive") end
    if not matches("media/lua/shared/ISBaseObject.lua", 3350606722, nil, true) then return refused("source:ISBaseObject.lua") end
    if not matches("media/lua/shared/TimedActions/ISBaseTimedAction.lua", 3104185167, nil, true) then return refused("source:ISBaseTimedAction.lua") end
    if not matches("media/lua/shared/TimedActions/ISWashClothing.lua", 2927023541, nil, true) then return refused("source:ISWashClothing.lua") end
    if not matches("media/lua/shared/TimedActions/WMI_PatchWashClothing.lua", 1510927675, "WashFix", true) then return refused("source:WMI_PatchWashClothing.lua") end
    require "TimedActions/ISWashClothing"
    require "TimedActions/WMI_PatchWashClothing"
    local class = ISWashClothing
    local base, object = ISBaseTimedAction, ISBaseObject
    local constructor = type(base) == "table" and ownMember(base, "new")
    local derive = type(object) == "table" and ownMember(object, "derive")
    local valid, reason = hierarchy(class, base, object, constructor, derive, "ISWashClothing")
    if not valid then return refused(reason) end
    if not closure(constructor, "ISBaseTimedAction.lua") then return refused("closure:ISBaseTimedAction.new") end
    if not closure(derive, "ISBaseObject.lua") then return refused("closure:ISBaseObject.derive") end
    if class._wmiPatchedReturnContainer ~= true then return refused("wmi-marker-missing") end
    local callbacks, seen = {}, {}
    for name, callback in pairs(class) do
        if type(callback) == "function" and name ~= "derive" then
            local file = (name == "complete" or name == "new" or name == "isValid")
                and "WMI_PatchWashClothing.lua" or "ISWashClothing.lua"
            if seen[callback] then return refused(named("method-aliased:", name)) end
            if not closure(callback, file) then return refused(named("method-source:", name)) end
            callbacks[name], seen[callback] = callback, true
        end
    end
    for _, name in ipairs({"new", "isValid", "complete", "GetRequiredWater", "GetRequiredSoap", "GetSoapRemaining",
        "update", "start", "stopSound", "stop", "useSoap", "perform", "getDuration", "animEvent"}) do
        if type(callbacks[name]) ~= "function" then return refused(named("method-missing:", name)) end
    end
    local original = callbacks.complete
    replacement = function(action, ...)
        -- WMI completion owns this temporary rule independently of observation
        -- wrappers on the instance's perform/start/stop lifecycle methods.
        if not unchanged() or type(action) ~= "table" or getmetatable(action) ~= owner
            or action.Type ~= owner.Type or action.complete ~= replacement then return original(action, ...) end
        local water = tonumber(action.wmiWaterOverride) and owner.GetRequiredWater
        local snapshot, item = action.soaps, action.item
        local filtered = action.noSoap == false and action.useSoap == methods.useSoap
            and (instanceof(item, "Clothing") or instanceof(item, "InventoryContainer"))
            and remainingSoap(action.character, snapshot, true)
        local deferred = deferReturn(action)
        if not water and not filtered and not deferred then return original(action, ...) end
        if filtered then action.soaps = filtered end
        if deferred then action.wmiReturnContainer = nil end
        local result = deferred and callWithOutput(deferred, original, action, ...) or pack(pcall(original, action, ...))
        local retainReturn = deferred and action.wmiReturnContainer == nil
        if retainReturn then action.wmiReturnContainer = deferred.destination end
        if filtered and action.soaps == filtered then action.soaps = snapshot end
        if not result[1] then
            -- Only the reviewed WMI temporary closure belongs to this scope.
            -- A foreign callback's replacement must remain untouched.
            if water and ISWashClothing == owner and owner.GetRequiredWater ~= water and not seen[owner.GetRequiredWater]
                and closure(owner.GetRequiredWater, "WMI_PatchWashClothing.lua") then owner.GetRequiredWater = water end
            error(result[2], 0)
        end
        if retainReturn and result[2] == true and rawequal(action.character, deferred.actor) then finishReturn(deferred) end
        return unpack(result, 2, result.n)
    end
    owner, methods = class, callbacks
    nativeBase, nativeObject, nativeNew, nativeDerive = base, object, constructor, derive
    owner.complete = replacement
    return true, "installed"
end

local function installBody()
    if Proof.matches ~= matches or Proof.closure ~= closure or Proof.own ~= ownMember
        or not getActivatedMods or not getActivatedMods():contains("WashFix") then return end
    if not matches("media/lua/shared/ISBaseObject.lua", 3350606722, nil, true)
        or not matches("media/lua/shared/TimedActions/ISBaseTimedAction.lua", 3104185167, nil, true)
        or not matches("media/lua/shared/TimedActions/ISWashYourself.lua", 1510864116, nil, true)
        or not matches("media/lua/shared/TimedActions/WMI_WashYourself.lua", 3094612012, "WashFix", true)
        or not pcall(require, "TimedActions/WMI_WashYourself") then return end

    local class, native, base, object = WMI_WashYourself, ISWashYourself, ISBaseTimedAction, ISBaseObject
    local constructor, derive = ownMember(base, "new"), ownMember(object, "derive")
    if not closure(constructor, "ISBaseTimedAction.lua") or not closure(derive, "ISBaseObject.lua") then return end
    local function bodyHierarchy()
        if WMI_WashYourself ~= class or ISWashYourself ~= native
            or not hierarchy(native, base, object, constructor, derive, "ISWashYourself")
            or getmetatable(class) ~= native or ownMember(class, "SuperType") ~= native
            or ownMember(class, "Type") ~= "WMI_WashYourself" then return false end
        local index = ownMember(class, "__index")
        return index == nil or index == class
    end
    if not bodyHierarchy() then return end
    local methods = {}
    for _, name in ipairs({"new", "complete", "isValid", "getDuration", "GetRequiredWater", "GetRequiredSoap"}) do
        local callback = ownMember(class, name)
        if not closure(callback, "WMI_WashYourself.lua") then return end
        methods[name] = callback
    end
    -- The server can independently publish native makeup removals. Its
    -- helper is reached after the WMI soap loop and keeps its own checks.
    local removeAllMakeup = ownMember(native, "removeAllMakeup")
    if not closure(removeAllMakeup, "ISWashYourself.lua") then return end
    local original = methods.complete
    local complete
    local function ownsBody(action)
        if Proof.matches ~= matches or Proof.closure ~= closure or Proof.own ~= ownMember
            or type(action) ~= "table" or getmetatable(action) ~= class or action.Type ~= class.Type
            or not action.character or not bodyHierarchy() or native.removeAllMakeup ~= removeAllMakeup
            or action.removeAllMakeup ~= removeAllMakeup then return false end
        for name, callback in pairs(methods) do
            local expected = name == "complete" and complete or callback
            if class[name] ~= expected or action[name] ~= expected then return false end
        end
        return true
    end
    -- The server also checks the native class and the item on both sides
    -- of removal. Only the reviewed WMI methods may differ from that class.
    function Rule.matchesBody(action)
        if not ownsBody(action) then return false end
        for name, callback in pairs(class) do
            if type(callback) == "function" and not methods[name] then return false end
        end
        for name, callback in pairs(native) do
            if type(callback) == "function" and not methods[name]
                and (class[name] ~= callback or action[name] ~= callback) then return false end
        end
        return true
    end
    complete = function(action, ...)
        if not ownsBody(action) then return original(action, ...) end
        local snapshot = action.soaps
        local filtered = remainingSoap(action.character, snapshot, false)
        if not filtered then return original(action, ...) end
        action.soaps = filtered
        local result = pack(pcall(original, action, ...))
        if action.soaps == filtered then action.soaps = snapshot end
        if not result[1] then error(result[2], 0) end
        return unpack(result, 2, result.n)
    end
    class.complete = complete
end

Rule.install()
installBody()
return Rule
