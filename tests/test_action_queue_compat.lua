toolkitLuaMetatableMatches=assert(loadfile(ProjectRoot..'/tests/support/source_binding.lua'))()
if not NativeActionRoot or not NativeWishlistWorkshopRoot then
    if TestCoverage then TestCoverage('source-contract','skipped','Selected chain source checks skipped (pass native action and Workshop roots).')end
    return
end
-- The native Lua method models do not weave LuaTimedActionNew. Emit its generic
-- transfer and explicit-intent notifications separately, preserving their order.
local function beginNativeObservation(intent,action,phase)
    local transfers=PZSurvivorToolkit.ActionQueueTransfers
    local shared=phase=='perform'and transfers and transfers.dispatch('begin',action)
    local explicit=intent and intent.begin(action,phase)
    return shared or explicit
end
local function finishNativeObservation(intent,action,phase,succeeded)
    local transfers=PZSurvivorToolkit.ActionQueueTransfers
    if phase=='perform'and transfers then transfers.dispatch('finish',action,succeeded)end
    if intent then intent.finish(action,phase,succeeded)end
end

local function read(path)
    if NativeReadText then local source = NativeReadText(path):gsub('\r', ''); return source end
    local file = assert(io.open(path)); local source = file:read('*a'); file:close()
    source = source:gsub('\r', ''); return source
end
local function list(values)
    return {class = 'List', size = function() return #values end, get = function(_, i) return values[i + 1] end,
        contains=function(_, value) for _, candidate in ipairs(values) do if candidate==value then return true end end return false end,
        isEmpty=function()return #values==0 end}
end
local function derive(self, name)
    local class = {Type = name, derive = derive}; class.__index = class
    return setmetatable(class, {__index = self})
end
local craftContainers
require = function(name)
    if name == 'PZSurvivorToolkit/ActionQueueTransferRequests' then
        return PZSurvivorToolkit.ActionQueueTransferRequests or assert(loadfile(ProjectRoot .. '/PZSurvivorToolkit/42/media/lua/client/' .. name .. '.lua'))()
    end
    if name == 'PZSurvivorToolkit/ActionQueueTransferOutcome' then
        return assert(loadfile(ProjectRoot .. '/PZSurvivorToolkit/42/media/lua/shared/' .. name .. '.lua'))()
    end
    if name == 'PZSurvivorToolkit/ActionQueueClothing' then return PZSurvivorToolkit.ActionQueueClothing or dofile(ProjectRoot..'/PZSurvivorToolkit/42/media/lua/client/'..name..'.lua')end
    if name == 'PZSurvivorToolkit/SourceProof' then return dofile(ProjectRoot .. '/PZSurvivorToolkit/42/media/lua/shared/' .. name .. '.lua') end
    if name == 'PZSurvivorToolkit/ActionQueueSettlement' then
        return PZSurvivorToolkit.ActionQueueSettlement or dofile(ProjectRoot .. '/PZSurvivorToolkit/42/media/lua/client/PZSurvivorToolkit/ActionQueueSettlement.lua')
    end
    if name == "PZSurvivorToolkit/ActionQueueMembership" then
        return assert(loadfile(ProjectRoot .. "/PZSurvivorToolkit/42/media/lua/client/" .. name .. ".lua"))()
    end
    if name == 'PZSurvivorToolkit/InventoryClasses' then
        return dofile(ProjectRoot .. '/PZSurvivorToolkit/42/media/lua/client/' .. name .. '.lua')
    end
end
-- This fixture isolates other integrations; the owned Manifest handoff has its own suite.
LootSorter = {}
ISBaseObject = {derive = derive}
ISPanel = {derive = derive}
ISUIElement = {derive = derive}
ISTableLayout = {derive = derive}
UIFont = {Small = 'small', Medium = 'medium'}
getTextManager = function() return {getFontHeight = function() return 12 end} end
local events = {}
Events = setmetatable({}, {__index = function(self, name)
    local event = {Add = function(callback) events[name] = events[name] or {}; table.insert(events[name], callback) end,
        Remove = function() end}
    rawset(self, name, event); return event
end})
for _, name in ipairs({'ClimbState', 'ClimbDownState', 'ForceOpenState', 'ClimbThroughWindowState','ClimbOverFenceState','ClimbOverWallState','ClimbSheetRopeState',
    'ClimbDownSheetRopeState','CloseWindowState','OpenWindowState'}) do _G[name] = {instance = function() return {} end} end
instanceof = function(value, kind)
    return type(value) == 'table' and (value.class == kind or (kind == 'IsoGameCharacter' and value.class == 'IsoPlayer') or (kind == 'Clothing' and value.class == 'AlarmClockClothing') or (kind == 'InventoryItem' and value.item == true))
end
getClassSimpleName=function(value)return value.class end
ComponentType={Attributes={},Script={}}
table.wipe = function(value) for key in pairs(value) do value[key] = nil end end
getText = function(value) return value end
getTextOrNull = getText
getTexture=function() return {} end
isDebugEnabled=function() return false end
LuaEventManager={AddEvent=function() end}
isClient = function() return false end
isServer = function() return false end
isMultiplayer = function() return false end
getTimestampMs = function() return 100 end
getGameVersion = function() return '42.23.0' end
SandboxVars = {}
ArrayList = {new = function() return list({}) end}
Perks = {Cooking = 'cooking'}
ISLogSystem = {logAction = function() end}
DebugType = {Action = {warn = function() end}}
luautils = {getCorrectSquareForWall=function(_, square) return square end,
    haveToBeTransfered = function(character, item) return item:getContainer() ~= character:getInventory() end}
assert(loadstring(read(NativeActionRoot .. '/client/ISUI/ISXuiSkin.lua')))()
getFilenameOfClosure=function(callback)return debug.getinfo(callback,'S').source:gsub('^@','')end
assert(loadstring(read(NativeActionRoot .. '/shared/TimedActions/ISBaseTimedAction.lua'),'@media/lua/shared/TimedActions/ISBaseTimedAction.lua'))()
assert(loadstring(read(NativeActionRoot .. '/client/TimedActions/ISTimedActionQueue.lua'),'@media/lua/client/TimedActions/ISTimedActionQueue.lua'))()
assert(loadstring(read(NativeActionRoot .. '/client/TimedActions/ISQueueActionsAction.lua'),'@media/lua/client/TimedActions/ISQueueActionsAction.lua'))()
local walkSource=read(NativeActionRoot .. '/shared/luautils.lua')
assert(loadstring(assert(walkSource:match('(function luautils.walkAdj%(playerObj, square, keepActions, excludeList%).-\nend)')),'@media/lua/shared/luautils.lua'))()
assert(loadstring(assert(walkSource:match('(function luautils.walkAdjObject.-\nend)')),'@media/lua/shared/luautils.lua'))()
assert(loadstring(assert(walkSource:match('(luautils.getCorrectSquareForWall = function%(playerObj, square%).-\nend)')),'@media/lua/shared/luautils.lua'))()
local nativeWalk=luautils.walkAdj
local nativeClears=0
local nativeClear=ISTimedActionQueue.clear
ISTimedActionQueue.clear=function(character)
    nativeClears=nativeClears+1
    return nativeClear(character)
end
ISBaseTimedAction.begin = function(self)
    self.action = {forceComplete = function() end, isStarted = function() return true end,
        finished = function() return false end, isForceComplete = function() return false end, getJobDelta = function() return 0 end,
        stopTimedActionAnim=function()end,setLoopedAction=function()end}
end
local function nativeClass(name)
    local class = ISBaseTimedAction:derive(name)
    class.isValid = function() return true end
    class.new = function(self, character, item)
        local action = ISBaseTimedAction.new(self, character); action.item = item; return action
    end
    class.complete = function() return true end
    _G[name] = class; return class
end
for _, name in ipairs({'ISInventoryTransferAction','ISWashClothing','ISEquipWeaponAction','ISUnequipAction',
    'ISWearClothing','ISClothingExtraAction','ISAttachItemHotbar','ISDetachItemHotbar','ISAddItemInRecipe','ISHandcraftAction','ISDumpContentsAction'}) do nativeClass(name) end
nativeClass('ISReadABook')
local nativeReadAnimEvent=function(self) self.fixtureReadEvents=(self.fixtureReadEvents or 0)+1 end
ISReadABook.animEvent=nativeReadAnimEvent
ISInventoryTransferAction.new = function(self, character, item, source, destination)
    local action = ISBaseTimedAction.new(self, character)
    action.item, action.srcContainer, action.destContainer = item, source, destination
    return action
end
ISInventoryTransferAction.setAllowMissingItems = function(self, value) self.allowMissingItems = value end
ISInventoryTransferAction.setOnComplete = function(self, callback, ...)
    self.onCompleteFunc, self.onCompleteArgs = callback, {...}
end
local nativeTransferPath=NativeActionRoot..'/client/TimedActions/ISInventoryTransferAction.lua'
local nativeTransferSource=read(nativeTransferPath)
assert(loadstring(assert(nativeTransferSource:match('(function ISInventoryTransferAction:canMergeAction.-)\n%-%- This is to support returning')),
    '@'..nativeTransferPath))()
local groupedNativePerform=assert(loadstring(assert(nativeTransferSource:match('(function ISInventoryTransferAction:perform%(%).-\nend)'))
    :gsub('function ISInventoryTransferAction:perform%(%)','return function(self)',1),'@'..nativeTransferPath))()
ISInventoryTransferAction.transferItem=function(self,value) value.container=self.destContainer end
for _,name in ipairs({'playTransferCompleteSound','playSourceContainerCloseSound','playDestContainerCloseSound','stopLoopingSound'})do
    ISInventoryTransferAction[name]=function()end
end
ISInventoryTransferAction.stop = function(self) return ISBaseTimedAction.stop(self) end
ISInventoryTransferAction.getNotFullFloorSquare = function() end
local nativeFloorHelper=ISInventoryTransferAction.getNotFullFloorSquare
local transferHelperAdopted=false
ISInventoryTransferAction.perform = function(self)
    if self.fixtureNativeGroup then return groupedNativePerform(self) end
    if self.fixtureRebound then self.item=self.fixtureRebound end
    if not self.fixtureDelay then self.item.container = self.destContainer end
    if self.onCompleteFunc then self.onCompleteFunc(unpack(self.onCompleteArgs)) end
    ISBaseTimedAction.perform(self)
end
local consumed = 0
ISAddItemInRecipe.new = function(self, character, recipe, base, ingredient)
    local action = ISBaseTimedAction.new(self, character)
    action.recipe, action.baseItem, action.usedItem = recipe, base, ingredient; return action
end
ISAddItemInRecipe.complete = function(self) consumed = consumed + 1; return true end
local evolvedSource=read(NativeActionRoot .. '/shared/TimedActions/ISAddItemInRecipe.lua')
assert(loadstring(assert(evolvedSource:match('(function ISAddItemInRecipe:isValidStart%(%).-\nend)'))))()
ISWashClothing.new = function(self, character, sink, item, blood, dirt, noSoap)
    local action = ISBaseTimedAction.new(self, character)
    action.sink, action.item, action.noSoap, action.soaps = sink, item, noSoap, character:getInventory():getSoapList()
    action.maxTime = action:getDuration()
    return action
end
ISWashClothing.getDuration = function(self) return self.noSoap and 750 or 150 end
do
    local source=read(NativeActionRoot .. '/shared/TimedActions/ISWashClothing.lua')
    assert(loadstring(assert(source:match('(function ISWashClothing.GetSoapRemaining.-\nend)')),'@ISWashClothing.lua'))()
end
ISWashClothing.complete = function() consumed = consumed + 1; return true end
ISWashClothing.GetRequiredWater = function() return 1 end
ISWashClothing.GetRequiredSoap = function() return 0 end
ISTransferAction = {GetDropItemOffset = function() end, transferItem = function() end}
ISInventoryTransferUtil = {newInventoryTransferAction = function(character, item, src, dst) return ISInventoryTransferAction:new(character, item, src, dst) end}
ISInventoryPaneContextMenu = {getContainers = function() return list({}) end,
    transferIfNeeded = function(character, item)
        if item:getContainer() ~= character:getInventory() then ISTimedActionQueue.add(ISInventoryTransferAction:new(character,item,item:getContainer(),character:getInventory())) end
    end}
-- UI producers use native queue APIs; their engine effects are applied below.
ISInventoryPaneContextMenu.onGrabItems=function(items,playerNum)
    local player=getSpecificPlayer(playerNum)
    for _,item in ipairs(items) do ISInventoryPaneContextMenu.transferIfNeeded(player,item) end
end
ISEquipWeaponAction.new=function(self,player,item,time,primary,twoHands)
    local action=ISBaseTimedAction.new(self,player)
    action.item,action.primary,action.twoHands=item,primary,twoHands
    return action
end
ISEquipWeaponAction.complete=function(action)
    if action.twoHands then action.character.primary,action.character.secondary=action.item,action.item
    elseif action.primary then action.character.primary=action.item
    else action.character.secondary=action.item end
    return true
end
local unequipSource=read(NativeActionRoot..'/shared/TimedActions/ISUnequipAction.lua')
assert(loadstring(unequipSource,'@media/lua/shared/TimedActions/ISUnequipAction.lua'))()
ISWearClothing.isStopOnWalk=function()return false end
getPlayerHotbar=function()return nil end
ItemTag={WEARABLE='wearable',REPLACE_PRIMARY='replace-primary',FLASHLIGHT='flashlight'}
ItemBodyLocation=setmetatable({},{__index=function(owner,key)rawset(owner,key,key);return key end})
local wearSource=read(NativeActionRoot..'/shared/TimedActions/ISWearClothing.lua')
assert(loadstring(wearSource,'@media/lua/shared/TimedActions/ISWearClothing.lua'))()
getGameFilesInput=function(path)
    local source=read(NativeActionRoot..'/'..path:gsub('^media/lua/',''))
    local cursor=1
    return {close=function()end,readLine=function()
        if cursor>#source then return end
        local boundary=source:find('\n',cursor,true)or #source+1
        local line=source:sub(cursor,boundary-1);cursor=boundary+1;return line
    end}
end
triggerEvent=function()end
sendEquip=function(character)character.equipSyncs=(character.equipSyncs or 0)+1 end
isForceDropHeavyItem=function(value)return value.fixtureHeavy or false end
ISInventoryPaneContextMenu.equipWeapon=function(item,primary,twoHands,playerNum)
    local player=getSpecificPlayer(playerNum)
    ISInventoryPaneContextMenu.transferIfNeeded(player,item)
    ISTimedActionQueue.add(ISEquipWeaponAction:new(player,item,50,primary,twoHands))
end
ISInventoryPaneContextMenu.OnPrimaryWeapon=function(items,playerNum)
    ISInventoryPaneContextMenu.equipWeapon(items[1],true,false,playerNum)
end
local menu = {options = {}}
ISContextMenu = {addOption = function(self, name, target, callback, ...)
    local option = {name = name, target = target, callback = callback, args = {...}}
    self.options[#self.options + 1] = option; return option
end}
setmetatable(menu, {__index = ISContextMenu})
ISButton, ISInventoryPane = {}, {}
ISWorldObjectContextMenu = {}
PZAPI = {ModOptions = {create = function()
    return {addTickBox = function() return {value = false} end, addComboBox = function() return {addItem = function() end} end}
end}}
local enabled, dead, doNotReequip = true, false, true
PZSurvivorToolkit = {Settings = {actionQueue = function() return enabled end}}
assert(loadfile(ProjectRoot .. '/PZSurvivorToolkit/42/media/lua/client/PZSurvivorToolkit/ActionQueueDefinitions.lua'))()
assert(loadfile(ProjectRoot .. '/PZSurvivorToolkit/42/media/lua/client/PZSurvivorToolkit/ActionQueueOperations.lua'))()
local operations, definitions = PZSurvivorToolkit.ActionQueueOperations, PZSurvivorToolkit.ActionQueueDefinitions
local sharedApproach=assert(loadfile(ProjectRoot..'/PZSurvivorToolkit/42/media/lua/client/PZSurvivorToolkit/ActionQueueApproach.lua'))()
assert(sharedApproach.install()and sharedApproach.nativeHelper(luautils,'walkAdj',luautils.walkAdj)==nativeWalk)
nativeWalk=luautils.walkAdj
local nativeWalkObject=luautils.walkAdjObject
local adoptReturns, returnAdoptions = operations.adoptReturnMethods, 0
operations.adoptReturnMethods = function(...)
    assert(adoptReturns(...), 'actual Better Containers wrappers must remain recognized native returns')
    returnAdoptions = returnAdoptions + 1
    return true
end
local paths = {
    WashFix = '3460812542/mods/WashingMenusImproved/42.15',
    NeatUI_Equipment = '3790656296/mods/NeatUI_Equipment/42.20',
    Project_Cook = '3490188370/mods/Project_Cook/common',
    Neat_Crafting = '3502080466/mods/Neat_Crafting/common',
    MPFastForward = '3738738086/mods/MPFastForward/42',
    EURY_CONTAINERS = '3586216562/mods/BetterContainers/42.23',
}
ISInventoryPage={onBackpackRightMouseDown=function() end}
local floorSource=read(NativeActionRoot..'/client/ISUI/ISInventoryPage.lua')
assert(loadstring(assert(floorSource:match('(function ISInventoryPage.GetFloorContainer%(playerNum%).-\nend)')),'@ISInventoryPage.lua'))()
local nativeFloorGetter,previousOrigin=ISInventoryPage.GetFloorContainer,getFilenameOfClosure
-- Model only vanilla refreshBackpacks' world-item -> cached-floor association; source ownership remains pinned.
local nativeFloorRefresh=function(self)
    self.refreshCount=(self.refreshCount or 0)+1
    local floor=ISInventoryPage.GetFloorContainer(self.player)
    floor.values=self.worldItems or {}
    for _,value in ipairs(floor.values)do value.container=floor end
end
ISInventoryPage.refreshBackpacks=nativeFloorRefresh
getFilenameOfClosure=function(callback)
    if callback==nativeFloorGetter then return 'ISInventoryPage.lua' end
    local source=debug and debug.getinfo(callback,'S').source
    if source and (source:match('/PJCK_Config%.lua$') or source:match('/ISWearClothing%.lua$') or source:match('/ISUnequipAction%.lua$') or source:match('/ISHotbar%.lua$') or source:match('/ISPlayerData%.lua$')) then return source end
    if previousOrigin then return previousOrigin(callback) end
end
ISInventoryPage.floorContainer={{class='ItemContainer',getType=function()return 'floor'end,
    getParent=function()end,getContainingItem=function()end}}
local containerGuards={}
PZSurvivorToolkit.ActionQueuePolicy={skipUnavailableHygiene=function() end,
    hygieneUnavailable=function() return false end, adoptReadAnimEvent=function(previous,replacement)
    return previous==nativeReadAnimEvent and ISReadABook.animEvent==replacement
end, adoptTransferFloorHelper=function(previous,replacement)
    transferHelperAdopted=previous==nativeFloorHelper and ISInventoryTransferAction.getNotFullFloorSquare==replacement
    return transferHelperAdopted
end, adoptTransferMethods=function(previous,replacement,guard)
    for _,name in ipairs({'isValid','start','perform','stop'}) do
        assert(type(previous[name])=='function' and ISInventoryTransferAction[name]==replacement[name])
    end
    assert(guard()); containerGuards[#containerGuards+1]=guard; return true
end, addContainerResources=function(result,container)
    if not instanceof(container,'ItemContainer') then return end
    local parent=container:getParent()
    if parent and not instanceof(parent,'IsoGameCharacter') then result.targets[parent]=true end
    local owner=container.getContainingItem and container:getContainingItem()
    if instanceof(owner,'InventoryContainer') then
        result.containerOwners=result.containerOwners or {}; result.containerOwners[owner:getID()]=true
        result.itemTypes[owner:getFullType()]=true
    end
end, isOrdinaryTransfer=function(action)
    for _,guard in ipairs(containerGuards) do if not guard() then return false end end
    for _,container in ipairs({action.srcContainer,action.destContainer}) do
        if not instanceof(container,'ItemContainer') then return false end
        local kind=container:getType()
        if kind=='floor' or kind=='proximityInv' or kind=='twistInv_corpses' then return false end
        local owner=container:getContainingItem()
        if owner and (not instanceof(owner,'InventoryContainer') or owner:getContainer()~=action.character:getInventory()) then return false end
    end
    return true
end}
MPFastForward={isConflictModActive=function() return false end}
getActivatedMods = function() return {contains = function(_, id) return paths[id] ~= nil end} end
getModFileReader = function(id, path)
    local source = id=='PZSurvivorToolkit'and read(ProjectRoot..'/PZSurvivorToolkit/42/'..path)
        or read(NativeWishlistWorkshopRoot .. '/' .. paths[id] .. '/' .. path)
    local cursor = 1
    return {close = function() end, readLine = function()
        if cursor > #source then return end
        local boundary = source:find('\n', cursor, true) or #source + 1
        local line = source:sub(cursor, boundary - 1); cursor = boundary + 1; return line
    end}
end
local Outfit = {
    skipsHotbar = function() return true end, isOutfitLocation = function() return true end,
    isHotbarLocation = function() return false end, locationKey = function(value) return value end,
    itemLocationKey = function() return 'Torso' end, isBag = function() return false end,
    location = function(value) return value end,
    providesAttachments = function() return false end,
}
local Gather = {build = function() return {} end, find = function(_, descriptor) return descriptor.item, 'container', descriptor.item:getContainer() end}
local projectCookUiOriginal = {}
local loaded = {}
require = function(module)
    if module == 'PZSurvivorToolkit/ActionQueueTransferRequests' then
        return PZSurvivorToolkit.ActionQueueTransferRequests or assert(loadfile(ProjectRoot .. '/PZSurvivorToolkit/42/media/lua/client/' .. module .. '.lua'))()
    end
    if module == 'PZSurvivorToolkit/ActionQueueTransferOutcome' then
        return assert(loadfile(ProjectRoot .. '/PZSurvivorToolkit/42/media/lua/shared/' .. module .. '.lua'))()
    end
    if module == 'PZSurvivorToolkit/ActionQueueSettlement' then
        return PZSurvivorToolkit.ActionQueueSettlement or dofile(ProjectRoot .. '/PZSurvivorToolkit/42/media/lua/client/PZSurvivorToolkit/ActionQueueSettlement.lua')
    end
    if module == "PZSurvivorToolkit/WashBagSoap" or module == "PZSurvivorToolkit/WashMenuSelection"
        or module == "PZSurvivorToolkit/ActionQueueMembership" or module == "PZSurvivorToolkit/ActionQueueNeatCraft" then
        return assert(loadfile(ProjectRoot .. "/PZSurvivorToolkit/42/media/lua/client/" .. module .. ".lua"))()
    end
    if module == 'PZSurvivorToolkit/QuartermasterCraftContainers' then
        craftContainers = craftContainers or assert(loadfile(ProjectRoot .. '/PZSurvivorToolkit/42/media/lua/client/' .. module .. '.lua'))()
        return craftContainers
    end
    if module == 'PZSurvivorToolkit/ActionQueueClothing' then return PZSurvivorToolkit.ActionQueueClothing or dofile(ProjectRoot..'/PZSurvivorToolkit/42/media/lua/client/'..module..'.lua')end
    if module == 'PZSurvivorToolkit/SourceProof' then return assert(loadfile(ProjectRoot .. '/PZSurvivorToolkit/42/media/lua/shared/PZSurvivorToolkit/SourceProof.lua'))() end
    if loaded[module] then return loaded[module] end
    if module == 'TimedActions/ISDropWorldItemAction' then
        local path = 'shared/' .. module .. '.lua'
        assert(loadstring(read(NativeActionRoot .. '/' .. path), '@' .. path))()
        loaded[module] = ISDropWorldItemAction
        return ISDropWorldItemAction
    end
    if module == 'NeatEquipment/NEQ_Outfit' then return Outfit end
    if module == 'NeatEquipment/NEQ_Gather' then return Gather end
    if module == 'NeatEquipment/NEQ_Categories' then return {SLOTS = {}} end
    if module == 'NeatEquipment/NEQ_State' then return {wardrobeSwapContainers = false} end
    if module=='BetterContainers/_Options' then return {} end
    if module=='BetterContainers/_IO/IniWriter' then return {makeFeature=function() return {get=function() return {} end} end} end
    local id, branch
    if module:match('^NeatEquipment/') then id, branch = 'NeatUI_Equipment', 'client/'
    elseif module == 'Neat_Crafting/NC_ReturnPlacedItemAction' then id, branch = 'Neat_Crafting', 'shared/'
    elseif module == 'Neat_Crafting/NC_CraftActionPanel' or module == 'Neat_Crafting/NC_VanillaInputTransfer'
        or module == 'Neat_Crafting/NC_ReturnToPlace' then id, branch = 'Neat_Crafting', 'client/'
    elseif module == 'Project_Cook/PJCK_CookingEligibility' or module == 'Project_Cook/Compatibility/PJCK_Compat'
        or module == 'Project_Cook/PJCK_ReturnToWorld' or module == 'Project_Cook/CommonUnit/PJCK_UIHelper'
        or module == 'Project_Cook/PJCK_Config' or module:match('^Project_Cook/HandCraftPanel/PJCK_CraftActionPanel') or module:match('^Project_Cook/EvolvedRecipePanel/') then id, branch = 'Project_Cook', 'client/'
    elseif module == 'Project_Cook/PJCK_FrozenCooking' or module == 'Project_Cook/PJCK_EvolvedSpiceGuard'
        or module == 'Project_Cook/PJCK_ReturnPlacedItemAction' then id, branch = 'Project_Cook', 'shared/'
    elseif module:match('^ISUI/WMI_') and module ~= 'ISUI/WMI_Compat_TABAS' then id, branch = 'WashFix', 'client/'
    elseif module == 'TimedActions/ISWashYourself' then return nativeClass('ISWashYourself')
    elseif module == 'TimedActions/WMI_PatchWashClothing' or module == 'TimedActions/WMI_WashYourself' then id, branch = 'WashFix', 'shared/'
    elseif module == 'PZSurvivorToolkit/ActionQueueTransfers' then
        return PZSurvivorToolkit.ActionQueueTransfers or assert(loadfile(ProjectRoot..'/PZSurvivorToolkit/42/media/lua/client/'..module..'.lua'))()
    elseif module == 'PZSurvivorToolkit/ActionQueueLifecycle' then
        if PZSurvivorToolkit.ActionQueueLifecycle then return PZSurvivorToolkit.ActionQueueLifecycle end
        return assert(loadfile(ProjectRoot .. '/PZSurvivorToolkit/42/media/lua/client/PZSurvivorToolkit/ActionQueueLifecycle.lua'))()
    elseif module == 'MPFastForward_ReadFix' then id, branch = 'MPFastForward', 'server/'
    elseif module=='BetterContainers/Helpers' then id,branch='EURY_CONTAINERS','shared/'
    elseif module:match('^BetterContainers/') then id,branch='EURY_CONTAINERS','client/'
    end
    if not id then return end
    local source = read(NativeWishlistWorkshopRoot .. '/' .. paths[id] .. '/media/lua/' .. branch .. module .. '.lua')
    -- Fixture exports expose private state only; the executed action/callback bodies remain upstream.
    if module == 'ISUI/WMI_WashingSubmenus' then
        source = source .. '\nWS.WMI_TestOriginalWashCallback=onWashClothing3\nWS.WMI_TestAggregateWashCallback=WMI_OnWashAll\nWS.WMI_TestBodyWashCallback=_onWashYourselfAndClose\n'
    end
    local result = assert(loadstring(source, (id == 'Neat_Crafting' or id == 'Project_Cook'
        or module == 'ISUI/WMI_WashingSubmenus') and '@'..module..'.lua' or module))()
    if module == 'Project_Cook/EvolvedRecipePanel/PJCK_InputPanel' then projectCookUiOriginal.canAddItem=PJCK_InputPanel.canAddItem end
    loaded[module] = result or true; return result
end
-- Load the real controller before source adapters, matching the game's lifecycle/load order.
local fixturePolicy=PZSurvivorToolkit.ActionQueuePolicy
fixturePolicy.isCraftAction=function() return false end
fixturePolicy.live=function(queue) return not queue.character:isDead() end
fixturePolicy.stoppable=function() return false end
fixturePolicy.resumableWorld=function() return false end
fixturePolicy.replaceStop=function() end
fixturePolicy.adoptBegin=function() end
fixturePolicy.inspect=definitions.inspect
fixturePolicy.matchesNative=function()return false end -- real Policy is used by the planned-return observer regression below
PZSurvivorToolkit.ActionQueueLabels={label=function() end}
assert(loadfile(ProjectRoot .. '/PZSurvivorToolkit/42/media/lua/client/PZSurvivorToolkit/ActionQueueLifecycle.lua'))()
assert(loadfile(ProjectRoot .. '/PZSurvivorToolkit/42/media/lua/client/PZSurvivorToolkit/ActionQueueAcknowledgements.lua'))()
assert(loadfile(ProjectRoot .. '/PZSurvivorToolkit/42/media/lua/client/PZSurvivorToolkit/ActionQueue.lua'))()
local compatSource = read(ProjectRoot .. '/PZSurvivorToolkit/42/media/lua/client/PZSurvivorToolkit/ActionQueueCompat.lua')
-- Stub only the separately tested Carts hook proof; other source callbacks stay real.
local priorCarts=PZSurvivorToolkit.ActionQueueCarts
local lateCartProof={enabled=true,constructors={},unequipConstructors={}}
function lateCartProof.isTransferConstructor(callback)
    local latest=lateCartProof.latest
    return lateCartProof.enabled and lateCartProof.constructors[callback]==true and latest
        and ISInventoryTransferAction.new==latest.new and ISInventoryTransferAction.perform==latest.perform
        and ISInventoryTransferAction.transferItem==latest.transferItem
end
function lateCartProof.isUnequipConstructor(callback)
    local latest=lateCartProof.unequipLatest
    return lateCartProof.enabled and lateCartProof.unequipConstructors[callback]==true and latest
        and ISUnequipAction.new==latest.new and ISUnequipAction.complete==latest.complete
end
lateCartProof.isNonCartItem=function(value)return not value.fixtureCart end
lateCartProof.isNonCartUnequip=function(action)
    return lateCartProof.isNonCartItem(action.item) and action.perform==ISUnequipAction.perform
        and action.complete==ISUnequipAction.complete and action.stop==ISUnequipAction.stop
end
lateCartProof.isReturn=function()return false end
lateCartProof.isTransfer=function()return false end
PZSurvivorToolkit.ActionQueueCarts=lateCartProof
local proofSeams
compatSource,proofSeams=compatSource:gsub('local carts=ready%.SaucedCartsTransfers and Toolkit%.ActionQueueCarts',
    'local carts=Toolkit.ActionQueueCarts')
assert(proofSeams==1,'late-hook fixture must replace only the Carts proof capture')
local compat = assert(loadstring((compatSource:gsub('\nreturn Compat',
    '\nCompat.fixtureRegistries = {records}\nCompat.fixtureScoped = scoped\nCompat.fixtureLoadSource = loadSource\nreturn Compat'))))()
assert(not compat.isInstalled('MPFastForward'),'server wrapper waits for the server loading boundary')
assert(loadfile(ProjectRoot .. '/PZSurvivorToolkit/42/media/lua/server/000_PZSurvivorToolkitReadCompat.lua'))()
for name, available in pairs({WS=WS~=nil, NEQ_Dresser=NEQ_Dresser~=nil,
    PJCK_EvoPanel=PJCK_EvoPanel~=nil, NC_CraftActionPanel=NC_CraftActionPanel~=nil, PJCK_CraftActionPanel=PJCK_CraftActionPanel~=nil}) do
    assert(available, 'selected source not installed: '..name)
end
for id in pairs(paths) do
    local adapter = id == 'Neat_Crafting' and 'Neat_Crafting_Progressive' or id
    assert(compat.isInstalled(adapter), 'source-pinned adapter installed: ' .. adapter)
end
assert(not compat.isInstalled('Neat_Crafting'), 'progressive crafting must not enable legacy handcraft edits')
assert(returnAdoptions == 2, 'both verified transfer patches must update native return recognition')
operations.adoptReturnMethods = adoptReturns
local readFixture={}; ISReadABook.animEvent(readFixture,'ReadAPage',nil)
assert(readFixture.fixtureReadEvents==1,'pinned MPFF animEvent delegates native SP reading once')
local inventory = {class = 'ItemContainer', values = {}}
inventory.getItems = function(self) return list(self.values) end
inventory.getSoapList = function() return list({}) end
inventory.contains = function(self, item) return item.container == self end
inventory.getItemById = function(self, id) for _, item in ipairs(self.values) do if item.id == id and item.container == self then return item end end end
inventory.getParent = function() end
inventory.getType = function() return 'inventory' end
inventory.getContainingItem=function() end
inventory.setDrawDirty=function()end
IsoFlagType={collideW='collideW',collideN='collideN'}
local square = {getX = function() return 0 end, getY = function() return 0 end, getZ = function() return 0 end,
    canReachTo=function() return true end,has=function()return false end}
getCell=function()return{getGridSquare=function()return square end}end
local player = {class = 'IsoPlayer', getInventory = function() return inventory end, getPlayerNum = function() return 0 end,
    getOnlineID = function() return isClient() and 101 or -1 end,
    isDead = function() return dead end, isAsleep = function() return false end, isLocalPlayer = function() return true end,
    isDraggingCorpse = function() return false end, isFarming = function() return false end, getSquare = function() return square end,
    isPlayerMoving=function() return false end, pressedMovement=function() return false end,
    hasTimedActions = function() return false end, getModData = function() return {P4TidyUpMeister = {doNotReequip = doNotReequip}} end,
    getWornItems = function() return list({}) end, getPrimaryHandItem = function(self) return self.primary end,
    getSecondaryHandItem = function(self) return self.secondary end, isEquipped = function() return false end, setIsFarming = function() end,
    isTimedActionInstant = function() return false end, hasTrait = function() return false end,StopAllActionQueue=function()end}
player.setPrimaryHandItem=function(self,value)self.primary=value end
player.setSecondaryHandItem=function(self,value)self.secondary=value end
player.removeWornItem=function()end
MoodleType={UNHAPPY='unhappy',DRUNK='drunk'}
player.getMoodles=function()return {getMoodleLevel=function()return 0 end}end
player.getTimedActionTimeModifier=function()return 1 end
player.getCurrentSquare=player.getSquare
player.getPerkLevel=function() return 0 end
player.getX=function() return 0 end; player.getY=function() return 0 end
getSpecificPlayer = function() return player end
getGameVersion = function() return '42.23.0' end
local sink = {class = 'IsoObject', getSquare = function() return square end, getObjectIndex = function() return 1 end,
    getFluidAmount = function() return 100 end}
player.getHumanVisual = function() return {getBlood=function()return .4 end,getDirt=function()return 0 end} end
BloodBodyPartType = {MAX={index=function()return 1 end},FromIndex=function(index)return index end}
local queue = ISTimedActionQueue.getTimedActionQueue(player)
local completed = queue.onCompleted
queue.onCompleted = function(self, action) if not operations.deferCompletion(self, action) then return completed(self, action) end end
local function tickTidy()
    compat.prune()
    -- Native OnTick housekeeping interleaves with delayed OnPlayerUpdate restore events.
    if #queue.queue==0 then queue:tick() end
    for _, callback in ipairs(events.OnPlayerUpdate or {}) do callback(player) end
end
local function reset()
    queue.queue, queue.current = {}, nil
    tickTidy(); tickTidy()
    inventory.values = {}; enabled, dead, doNotReequip = true, false, true
end
local function item(container, id)
    return {item = true, id = id, container = container, getContainer = function(self) return self.container end,
        getID = function(self) return self.id end, getFullType = function() return 'Base.Test' end,
        getType = function() return 'Test' end, getBloodLevel = function() return 1 end, getDirtiness = function() return 1 end,
        getUnequipSound=function()end,getEquipSound=function()end,
        getItemAfterCleaning = function() end, canBeActivated = function(self) return self.activatable or false end, isActivated = function(self) return self.activated or false end,
        setActivated=function(self,value) self.activated=value; self.activationChanges=(self.activationChanges or 0)+1 end,
        getName = function() return 'test' end, isHidden = function() return false end,
        setJobDelta=function()end, IsInventoryContainer=function()return false end, hasTag=function()return false end,
        getCategory=function(self)return self.class=='Clothing' and 'Clothing' or self.class=='AlarmClockClothing' and 'AlarmClock' or 'Item'end,
        getBodyLocation=function(self)return self.location or ItemBodyLocation.SOCKS end,
        canBeEquipped=function(self)return self.equippedAt end,getClothingItem=function()end,
        isBroken=function(self)return self.broken==true end,getAttachedSlot=function(self)return self.attachedSlot or -1 end,
        getUnequippedWeight=function(self)return self.weight or 0.2 end,
        getEquippedWeight=function(self)return self.equippedWeight or self:getUnequippedWeight()*0.3 end,
        isTwoHandWeapon=function()return false end, isRequiresEquippedBothHands=function()return false end}
end
local function tail()
    local action = ISBaseTimedAction:new(player); ISTimedActionQueue.add(action); return action
end
-- The actual audited source-scope table.insert hook must upgrade a previously
-- saved transfer heading even though it bypasses native enqueue callbacks.
do
    reset()
    local transfer = ISInventoryTransferAction:new(player, item(inventory, 19001), inventory, inventory)
    ISTimedActionQueue.add(transfer)
    local token = transfer.toolkitQueueOperation
    assert(definitions.taskTitle(queue, 1, 1) == 'UI_PZSurvivorToolkit_queue_action_transfer')
    local readAction = ISReadABook:new(player, item(inventory, 19002))
    readAction.toolkitQueueOperation = token
    compat.fixtureScoped({id = 'WashFix', token = token, character = player, queue = queue,
        generation = queue.toolkitOperationGeneration or 0}, function()
        table.insert(queue.queue, readAction)
    end)
    assert(queue.queue[2] == readAction and definitions.taskTitle(queue, 1, 2) == 'ContextMenu_Read',
        'direct audited primary insertion failed to upgrade a saved transfer heading')
    reset()
    transfer = ISInventoryTransferAction:new(player, item(inventory, 19003), inventory, inventory)
    ISTimedActionQueue.add(transfer)
    token = transfer.toolkitQueueOperation
    local custom = ISInventoryTransferAction:new(player, item(inventory, 19004), inventory, inventory)
    custom.toolkitQueueOperation = token
    custom.craftRecipe = {class = 'CraftRecipe', getName = function() return 'direct' end,
        getTranslationName = function() return 'Direct custom transfer' end}
    compat.fixtureScoped({id = 'WashFix', token = token, character = player, queue = queue,
        generation = queue.toolkitOperationGeneration or 0}, function()
        table.insert(queue.queue, 2, custom)
    end)
    assert(definitions.taskTitle(queue, 1, 2) == 'UI_PZSurvivorToolkit_queue_mixed',
        'direct audited custom insertion failed to refresh a saved transfer heading')
    reset()
    transfer = ISInventoryTransferAction:new(player, item(inventory, 19005), inventory, inventory)
    ISTimedActionQueue.add(transfer)
    token = transfer.toolkitQueueOperation
    local preparation = ISBaseTimedAction:new(player)
    preparation.Type, preparation.toolkitQueueOperation = 'ISWalkToTimedAction', token
    compat.fixtureScoped({id = 'WashFix', token = token, character = player, queue = queue,
        generation = queue.toolkitOperationGeneration or 0}, function() table.insert(queue.queue, preparation) end)
    assert(token.presentation.dirty)
    queue:removeFromQueue(transfer)
    assert(definitions.taskTitle(queue, 1, 1) == 'UI_PZSurvivorToolkit_queue_action_transfer'
        and not token.presentation.dirty, 'retaining a higher saved title must still clear lazy invalidation')
    reset()
    local describe, bounds = definitions.describe, operations.bounds
    local descriptions, searches = 0, 0
    definitions.describe = function(...) descriptions = descriptions + 1; return describe(...) end
    operations.bounds = function(...) searches = searches + 1; return bounds(...) end
    for _, count in ipairs({10, 30, 60, 120}) do
        reset(); tail()
        descriptions, searches = 0, 0
        local group = {}
        operations.runWith(group, function()
            compat.fixtureScoped({id = 'WashFix', token = group, character = player, queue = queue,
                generation = queue.toolkitOperationGeneration or 0}, function()
                for i = 1, count do
                    ISTimedActionQueue.add(ISInventoryTransferAction:new(player,
                        item(inventory, 19100 + i), inventory, inventory))
                end
            end)
        end)
        assert(#queue.queue == count + 1 and descriptions == 2 * count - 1 and searches == 0,
            'nested ordinary source adds must not rebuild their growing title range')
        descriptions = 0
        compat.fixtureScoped({id = 'WashFix', token = group, character = player, queue = queue,
            generation = queue.toolkitOperationGeneration or 0}, function()
            for i = 1, count do
                local direct = ISInventoryTransferAction:new(player, item(inventory, 19300 + i), inventory, inventory)
                direct.toolkitQueueOperation = group
                table.insert(queue.queue, direct)
            end
        end)
        assert(descriptions == count and searches == 0, 'raw fixed transfers must inspect only their new member')
        descriptions = 0
        for frame = 1, 100 do definitions.taskTitle(queue, 2, #queue.queue) end
        assert(descriptions == 0, 'raw fixed transfer additions must retain their fixed heading')
        compat.fixtureScoped({id = 'WashFix', token = group, character = player, queue = queue,
            generation = queue.toolkitOperationGeneration or 0}, function()
            for i = 1, count do
                local direct = ISReadABook:new(player, item(inventory, 19500 + i))
                direct.toolkitQueueOperation = group
                table.insert(queue.queue, direct)
            end
        end)
        assert(descriptions == 0 and group.presentation.dirty, 'raw primary additions must invalidate lazily')
        assert(definitions.taskTitle(queue, 2, #queue.queue) == 'ContextMenu_Read')
        assert(descriptions == 3 * count and not group.presentation.dirty and searches == 0,
            'raw primary additions must rebuild their heading once')
        descriptions = 0
        for frame = 1, 100 do definitions.taskTitle(queue, 2, #queue.queue) end
        assert(descriptions == 0, 'a refreshed direct-primary heading must not rebuild each frame')
    end
    definitions.describe, operations.bounds = describe, bounds
    reset()
end
print('Audited direct queue insertion: primary/custom title upgrades and linear raw/native additions passed.')
do
    local ordinary=ISInventoryTransferAction:new(player,item(inventory,22),inventory,inventory)
    assert(fixturePolicy.isOrdinaryTransfer(ordinary),'reviewed Better Containers allows ordinary transfers')
    local helpers=EURY_CONTAINERS
    local staleVehicle=helpers.isStaleVehicleContainer
    helpers.isStaleVehicleContainer=function() return false end
    assert(not fixturePolicy.isOrdinaryTransfer(ordinary),'changed stale-vehicle helper loses transfer permissions')
    helpers.isStaleVehicleContainer=staleVehicle
    EURY_CONTAINERS={isStaleVehicleContainer=staleVehicle}
    assert(not fixturePolicy.isOrdinaryTransfer(ordinary),'changed Helpers owner loses transfer permissions')
    EURY_CONTAINERS=helpers
    assert(fixturePolicy.isOrdinaryTransfer(ordinary),'restored exact Helpers identity remains valid')

    local vehicle={}
    local ancestor={getType=function() return 'TruckBed' end,
        getVehiclePart=function() return {getVehicle=function() return vehicle end} end,
        getContainingItem=function() end,getCapacityWeight=function() return 0 end,getEffectiveCapacity=function() return 10 end}
    local owner={getContainer=function() return ancestor end}
    local destination={getType=function() return 'inventory' end,getContainingItem=function() return owner end}
    ordinary.destContainer=destination
    ordinary.item.getUnequippedWeight=function() return 1 end
    assert(ordinary:isValid(),'live vehicle ancestor accepts the native nested transfer')
    vehicle=nil
    assert(not ordinary:isValid(),'stale vehicle ancestor retains the upstream transfer rejection')

    local reader=getModFileReader
    for _,path in ipairs({'media/lua/client/BetterContainers/Nested.lua','media/lua/shared/BetterContainers/Helpers.lua'}) do
        getModFileReader=function(id,file,...)
            local input=reader(id,file,...)
            if id=='EURY_CONTAINERS' and file==path then
                local readLine=input.readLine;local first=true
                input.readLine=function(...)
                    local line=readLine(...)
                    if first then first=false;return line..' -- changed' end
                    return line
                end
            end
            return input
        end
        assert(not compat.verifySources('EURY_CONTAINERS'),'changed Better Containers source must remain unapproved: '..path)
    end
    getModFileReader=reader
    assert(compat.verifySources('EURY_CONTAINERS'),'exact current Better Containers sources remain approved')
end
-- Temporary source interception must preserve ownership under Kahlua's rawget.
do
 local base,savedRequire,savedRawget=ISBaseTimedAction,require,rawget
 local function own(owner,key)for name,value in pairs(owner)do if name==key then return value end end end
 local owned,meta=own(base,'derive'),getmetatable(base);local inherited=base.derive
 local parent={derive=inherited};parent.__index=parent
 base.derive=nil;setmetatable(base,parent)
 rawget=function(owner,key)
  local value=own(owner,key);if value~=nil then return value end
  local ancestor=getmetatable(owner);if ancestor then return rawget(ancestor,key)end
 end
 assert(rawget(base,'derive')==inherited and own(base,'derive')==nil,'fixture missing native inherited rawget behavior')
 for _,fails in ipairs({false,true})do
  require=function(module)
   assert(module=='fixture/source-loader')
   ISBaseTimedAction:derive('FixtureChild')
   if fails then error('fixture source failure')end
   return{}
  end
  assert(compat.fixtureLoadSource('FixtureSource','fixture/source-loader')==not fails)
  assert(own(base,'derive')==nil and base.derive==inherited,'source load changed ownership of inherited derive')
 end
 require,rawget=savedRequire,savedRawget;setmetatable(base,meta);base.derive=owned
end
local function wash(value)
    menu.options = {}
    compat.fixtureScoped({id='WashFix'},function()
        menu:addOption('Wash', player, WS.WMI_TestOriginalWashCallback, sink, {}, {value}, nil, true, nil)
    end)
    local option = menu.options[1]; option.callback(option.target, unpack(option.args,1,10))
    -- Deep source cases begin at the transfer boundary. Execute a genuine head
    -- approach when it is ready; keep deferred preparation behind other work.
    local approach=queue.queue[1]
    if sharedApproach.isAction(approach)then approach:begin();approach:start();approach:perform()end
    return queue.queue[1]
end
reset()
local front=tail(); local frontClears=nativeClears
local frontBag={class='ItemContainer',getParent=function() end,getType=function() return 'none' end,getContainingItem=function() end}
wash(item(frontBag,21)); local approachCommand,waitingWash=queue.queue[2],queue.queue[3];local back=tail()
assert(queue.queue[1]==front and sharedApproach.isAction(approachCommand)and waitingWash.Type=='ISInventoryTransferAction'
    and approachCommand.toolkitQueueOperation==waitingWash.toolkitQueueOperation and nativeClears==frontClears,
    'real shared walkAdj defers intact native clearing behind unrelated work in the Wash source scope; got '
        ..tostring(approachCommand and approachCommand.Type)..' command='..tostring(operations.isCommand(approachCommand))
        ..' approach='..tostring(sharedApproach.isAction(approachCommand))..' tracked='..tostring(compat.fixtureRegistries[1][approachCommand]~=nil))
assert(luautils.walkAdj==nativeWalk,'Wash callback must leave the shared dispatcher installed')
operations.invalidate(waitingWash.toolkitQueueOperation);table.remove(queue.queue,3);table.remove(queue.queue,2)
assert(queue.queue[1]==front and queue.queue[2]==back,'waiting Wash cancellation preserves both unrelated ends')
-- Run the actual queued native helper at its turn; no temporary keepActions wrapper exists.
reset();front=tail();wash(item(frontBag,22));approachCommand,waitingWash=queue.queue[2],queue.queue[3];back=tail()
queue:removeFromQueue(front);queue.current=approachCommand;frontClears=nativeClears
approachCommand:begin();approachCommand:start();approachCommand:perform()
assert(queue.current==waitingWash and queue.queue[#queue.queue]==back and nativeClears==frontClears and luautils.walkAdjObject==nativeWalkObject,
    'native WashFix approach must preserve its dependent transfer and independent tail: current=' .. tostring(queue.current and queue.current.Type)
        .. ' waiting=' .. tostring(queue.current==waitingWash) .. ' tail=' .. tostring(queue.queue[#queue.queue]==back)
        .. ' clear=' .. tostring(nativeClears-frontClears) .. ' route=' .. tostring(luautils.walkAdjObject==nativeWalkObject))
reset();front=tail();wash(item(frontBag,26));approachCommand=queue.queue[2]
queue:removeFromQueue(front);queue.current=approachCommand
local oldReach=square.canReachTo;square.canReachTo=function()error('native walking failure')end
approachCommand:begin();assert(not pcall(function()approachCommand:start()end));square.canReachTo=oldReach
assert(luautils.walkAdj==nativeWalk,'native routing exception must not replace the shared dispatcher')
reset(); local actorParent={class='IsoGameCharacter'}; local oldParent=inventory.getParent
inventory.getParent=function() return actorParent end
wash(item(frontBag,23)); local ownedTransfer=queue.queue[1]
assert(not definitions.inspect(ownedTransfer).targets[actorParent],'player inventory parent is not a shared world device')
inventory.getParent=oldParent
local foreignWalkCalls=0; luautils.walkAdjObject=function() foreignWalkCalls=foreignWalkCalls+1;return true end
assert(not definitions.inspect(ownedTransfer),'replaced walking helper closes existing source permissions')
reset(); wash(item(frontBag,24))
assert(not definitions.inspect(queue.queue[1]) and foreignWalkCalls==1,'replaced walking helper cannot grant new source permissions')
luautils.walkAdjObject=nativeWalkObject
reset(); enabled=false; front=tail(); frontClears=nativeClears; wash(item(frontBag,25))
assert(queue.queue[1]==front and queue.queue[2].Type=='ISInventoryTransferAction'
    and nativeClears==frontClears and luautils.walkAdjObject==nativeWalkObject,
    'queue-off WashFix preserves existing work through its native keep-actions route')
reset()
local bag = {class = 'ItemContainer', getParent = function() end, getType=function() return 'none' end, getContainingItem=function() end}
local dirty = item(bag, 1)
-- Only an exact reviewed laundering menu selection owns the migrated producer.
do
 local beforeConsumed=consumed
 local function garment(id,container)
  local value=item(container or bag,id);value.class='Clothing';return value
 end
 local function producer(action)return select(2,definitions.inspect(action))end
 local function choose(callback,args,mutate,label)
  menu.options={}
  compat.fixtureScoped({id='WashFix'},function()
   menu:addOption(label or 'Wash fixture',player,callback,unpack(args,1,args.n))
  end)
  local option=menu.options[1]
  if mutate then mutate(option)end
  option.callback(option.target,unpack(option.args,1,10))
  local approach=queue.queue[1]
  if sharedApproach.isAction(approach)then approach:begin();approach:start();approach:perform()end
  return queue.queue[1]
 end
 reset()
 do
  local originalList,originalEquipped,originalBag=inventory.getSoapList,player.isEquipped,bag.getContainingItem
  local worn=item(inventory,28602);worn.class='InventoryContainer';worn.getInventory=function()return bag end
  bag.getContainingItem=function()return worn end
  player.isEquipped=function(_,candidate)return candidate==worn end
  local soap=item(inventory,28600);soap.class='DrainableComboItem';soap.getCurrentUses=function(self)return self.uses end
  local available
  local function issued(editor,label,stock,retry,change,spareBag,all,replannedStock)
   reset();enabled=editor;soap.uses=stock;available=true
   local selected=garment(28601)
   if spareBag then selected.class='InventoryContainer' end
   local pickup
   if all then
    local nativeSoap=ISWashClothing.GetRequiredSoap;ISWashClothing.GetRequiredSoap=function()return 1 end
    local data={washYourself=false,regularItems={selected,garment(28605)},bandageItems={}}
    local function replan() if replannedStock then soap.uses=replannedStock end end
    pickup=choose(WS.WMI_TestAggregateWashCallback,{n=5,sink,list({soap}),data,stock<2,nil},replan,label)
    ISWashClothing.GetRequiredSoap=nativeSoap
    if replannedStock then
     assert(pickup.wmiNoSoap==(replannedStock<2) and pickup.wmiNoSoap~=(stock<2),'current All did not change its menu flag')
    end
   else
    pickup=choose(WS.WMI_TestOriginalWashCallback,{n=6,sink,{}, {selected},nil,true,nil},nil,label)
   end
   if editor and change then assert(definitions.inspect(pickup).knownInputs==false,'late soap choice omitted during pickup')end
   local observed
   inventory.getSoapList=function(_,_,atStart)
    if atStart then
     assert(not observed and queue.queue[1].item==selected and change,'unexpected soap refresh')
     observed=queue.queue[1]
     change(observed)
    end
    return list(available and {soap} or {})
   end
   pickup.fixtureDelay=retry;pickup:perform()
   if retry then
    assert(queue.queue[1].Type=='WMI_WaitForInvUpdate')
    if editor then assert(definitions.inspect(queue.queue[1]).knownInputs==false,'retry lost pending soap choice')end
    selected.container=inventory;inventory.values={selected};queue.queue[1]:perform()
   end
   local wash=queue.queue[1]
   assert((not change or observed==wash) and wash.Type=='ISWashClothing'and wash.item==selected and queue.queue[2].destContainer==bag)
   if not editor then assert(not definitions.inspect(wash))
   elseif spareBag then assert(producer(wash)~='compat.wash-clothing','spare bag inherited ordinary garment rights')
   else assert(producer(wash)=='compat.wash-clothing')end
   return wash
  end
  for _,editor in ipairs({true,false})do
   local group='ContextMenu_All IGUI_PlayerStats_Type (1/2)'
   local wash=issued(editor,group,1,true,function(action)
    assert(not action.noSoap and action.maxTime==150,'last dose was ignored after a bag inventory retry')
    available=false
   end)
   assert(wash.noSoap and wash.maxTime==750 and wash.soaps:size()==0,'missing soap kept its fast duration or stale list')
   wash=issued(editor,'IGUI_ItemCat_Clothing (1/1)',0,false,function(action)
    assert(action.noSoap and action.maxTime==750,'spent soap enabled a fast wash')
    if editor then assert(definitions.inspect(action).knownInputs==false,'late soap choice claimed complete input coverage')end
    soap.uses=1
   end)
   assert(not wash.noSoap and wash.maxTime==150 and wash.soaps:get(0)==soap,'freshly reachable dose not selected')
   wash=issued(editor,group,1,false,function(action)assert(not action.noSoap)end,true)
   assert(not wash.noSoap and wash.maxTime==150,'spare bag in the clothing category lost its last dose')
   wash=issued(editor,'ContextMenu_All',1,false,function(action)
    assert(not action.noSoap and action.maxTime==150,'top-level All ignored the last dose')
   end,false,true)
   assert(not wash.noSoap and wash.soaps:get(0)==soap)
   for stock=1,2 do
    wash=issued(editor,'ContextMenu_All',stock,false,function(action)
     assert(not action.noSoap and action.maxTime==150,'current All plan did not admit its available soap')
     available=false
    end,false,true,3-stock)
    assert(wash.noSoap and wash.maxTime==750 and wash.soaps:size()==0,'replanned All lost its late bag soap check')
   end
   wash=issued(editor,'ContextMenu_WashClothing',1)
   assert(wash.noSoap and wash.maxTime==750,'an individual choice became a bag batch')
  end
  inventory.getSoapList,player.isEquipped,bag.getContainingItem=originalList,originalEquipped,originalBag
  reset()
 end
 local value=garment(28001);local pickup=wash(value);local later=tail()
 assert(producer(pickup)=='compat.wash-clothing','reviewed clothing pickup must select shared completion producer')
 local origin=assert(compat.fixtureRegistries[1][pickup].washOrigin)
 pickup:perform()
 local laundering,returning=queue.queue[1],queue.queue[2]
 assert(producer(laundering)=='compat.wash-clothing'and producer(returning)=='compat.wash-clothing'
  and compat.fixtureRegistries[1][laundering].washOrigin==origin and compat.fixtureRegistries[1][returning].washOrigin==origin,
  'clothing source continuation lost its sealed origin or same-task return')
 assert(queue.queue[3]==later,'fallback completion reordered independent tail')
 laundering:perform();laundering:complete();returning:perform()
 assert(value.container==bag and queue.queue[1]==later,'shared producer fallback without a Java lifecycle lost native return')
 reset();value=garment(28002);pickup=wash(value);pickup.fixtureDelay=true;later=tail();pickup:perform()
 local retry=queue.queue[1]
 assert(producer(retry)=='compat.wash-clothing','private inventory wait lost laundering origin')
 retry:perform();local nextRetry=queue.queue[1]
 assert(producer(nextRetry)=='compat.wash-clothing'and nextRetry~=retry,'recursive raw wait insertion lost laundering origin')
 value.container=inventory;inventory.values={value};nextRetry:perform()
 assert(producer(queue.queue[1])=='compat.wash-clothing'and producer(queue.queue[2])=='compat.wash-clothing'
  and queue.queue[3]==later,'retry did not preserve its native wash/return/tail ordering')
 local size=#queue.queue;retry.onCompleteFunc(unpack(retry.onCompleteArgs));nextRetry.onCompleteFunc(unpack(nextRetry.onCompleteArgs))
 assert(#queue.queue==size,'late duplicate inventory waits replayed the source')
 reset();value=garment(28003);pickup=wash(value);later=tail()
 queue.queue,queue.current={later},later;value.container=inventory;compat.prune()
 assert(not compat.fixtureRegistries[1][pickup],'fixture did not prune completed parent')
 pickup.onCompleteFunc(unpack(pickup.onCompleteArgs))
 assert(producer(queue.queue[1])=='compat.wash-clothing'and queue.queue[3]==later,'pruned asynchronous parent lost its sealed origin')
 pickup.onCompleteFunc(unpack(pickup.onCompleteArgs));assert(#queue.queue==3,'late asynchronous callback applied twice')
 for _,state in ipairs({'cancel','generation','dead','disabled','lost-sink'})do
  reset();value=garment(28004);pickup=wash(value);later=tail()
  if state=='cancel'then operations.invalidate(pickup.toolkitQueueOperation)
  elseif state=='generation'then operations.invalidateQueue(queue)
  elseif state=='dead'then dead=true
  elseif state=='disabled'then enabled=false
  else sink.getObjectIndex=function()return -1 end end
  pickup:perform()
  assert(queue.queue[1]==later and #queue.queue==1,'invalidated laundering callback revived source children: '..state)
  sink.getObjectIndex=function()return 1 end
 end
 -- Ordinary aggregate commands seal the same native clothing effects, not the body action.
 do
  reset();local first=garment(28101);local second=garment(28102)
  local selected={first,second};local data={washYourself=false,regularItems=selected,bandageItems={}}
  local pickup=choose(WS.WMI_TestAggregateWashCallback,{n=5,sink,{},data,false,nil});local later=tail()
  assert(producer(pickup)=='compat.wash-clothing','ordinary All clothing pickup retained legacy completion')
  local sealed=assert(compat.fixtureRegistries[1][pickup].washOrigin)
  assert(sealed.aggregate==data and sealed.selected==selected and sealed.washYourself==false)
  pickup:perform()
  assert(producer(queue.queue[1])=='compat.wash-clothing'and producer(queue.queue[2])=='compat.wash-clothing'
   and compat.fixtureRegistries[1][queue.queue[1]].washOrigin==sealed and queue.queue[#queue.queue]==later,
   'aggregate continuation lost exact origin, return or independent tail')
  operations.invalidate(pickup.toolkitQueueOperation)
  local size=#queue.queue;pickup.onCompleteFunc(unpack(pickup.onCompleteArgs));assert(#queue.queue==size,'aggregate late callback replayed after cancellation')
 end
 for _,change in ipairs({'bandages','extra-data','no-soap','changed-list','named-list','metatable','duplicate','transform'})do
  reset();local first,second=garment(28103),garment(28104)
  local data={washYourself=false,regularItems={first,second},bandageItems={}}
  local mutate
  if change=='bandages'then data.bandageItems={first}
  elseif change=='extra-data'then data.extra=true
  elseif change=='no-soap'then mutate=function(option)option.args[4]=true end
  elseif change=='changed-list'then mutate=function()data.regularItems={first,second}end
  elseif change=='named-list'then data.regularItems.extra=true
  elseif change=='metatable'then mutate=function()setmetatable(data,{})end
  elseif change=='duplicate'then data.regularItems[2]=first
  else second.getItemAfterCleaning=function()return 'Base.Bandage'end end
  local action=choose(WS.WMI_TestAggregateWashCallback,{n=5,sink,{},data,false,nil},mutate)
  assert(action and producer(action)=='compat.selected-chains','unknown aggregate shape migrated: '..change)
 end
 -- Each rejected provenance shape still executes its original native/legacy source callback.
 for _,state in ipairs({'foreign-callback','changed-args','named-list','late-metatable','reordered-list','duplicate','mixed','transform','aggregate'})do
  reset();value=garment(28005)
  local callback=WS.WMI_TestOriginalWashCallback
  local args={n=6,sink,{}, {value},nil,true,nil}
  local mutate
  if state=='foreign-callback'then local native=callback;callback=function(...)return native(...)end
  elseif state=='changed-args'then mutate=function(option)option.args[5]=false end
  elseif state=='named-list'then args[3].extra='foreign metadata'
  elseif state=='late-metatable'then mutate=function(option)setmetatable(option.args[3],{})end
  elseif state=='reordered-list'then
   args[3][2]=garment(28009);mutate=function(option)local v=option.args[3];v[1],v[2]=v[2],v[1]end
  elseif state=='duplicate'then args[3][2]=value
  elseif state=='mixed'then args[3][2]=item(bag,28006)
  elseif state=='transform'then value.getItemAfterCleaning=function()return 'Base.Bandage'end
  elseif state=='aggregate'then callback=WS.WMI_TestAggregateWashCallback;args={n=5,sink,{}, {washYourself=false,regularItems={value},bandageItems={}},true,nil}end
  local action=choose(callback,args,mutate)
  assert(action and producer(action)=='compat.selected-chains','unsupported laundering provenance migrated: '..state)
 end
 reset()
 local body=choose(WS.WMI_TestBodyWashCallback,{n=3,sink,{},nil})
 assert(body.Type=='WMI_WashYourself'and producer(body)==nil,'body washing must retain the default native lifecycle, without any legacy or clothing producer')
 reset();value=garment(28105)
 local mixed={washYourself=true,regularItems={value},bandageItems={}}
 choose(WS.WMI_TestAggregateWashCallback,{n=5,sink,{},mixed,false,nil})
 local bodySeen,pickupSeen=false,false
 for _,action in ipairs(queue.queue)do
  if action.Type=='WMI_WashYourself'then bodySeen=true;assert(producer(action)==nil,'All command replaced native body lifecycle')
  elseif action.Type=='ISInventoryTransferAction'then pickupSeen=true;assert(producer(action)=='compat.wash-clothing','mixed body/clothing All did not migrate its ordinary clothing branch')end
 end
 assert(bodySeen and pickupSeen and queue.queue[#queue.queue].Type=='WMI_WashYourself',
  'mixed All source must append the protected native body branch')
 reset();value=garment(28106);local other=garment(28107)
 mixed={washYourself=false,regularItems={value,other},bandageItems={}}
 choose(WS.WMI_TestAggregateWashCallback,{n=5,sink,{},mixed,false,nil},function()mixed.washYourself=true end)
 local rejectedPickups=0
 for _,action in ipairs(queue.queue)do
  if action.Type=='ISInventoryTransferAction'then
   rejectedPickups=rejectedPickups+1
   assert(producer(action)=='compat.selected-chains','mutated aggregate body flag kept original seal')
  end
 end
 assert(rejectedPickups==2,'mutated All did not exercise both original clothing pickups')
 -- Preparation admission does not grant transformation lifecycle rights.
 for _,queueEnabled in ipairs({false,true})do
  reset();enabled=queueEnabled;local first=garment(28201)
  local bandage=item(bag,28202);bandage.getFullType=function()return 'Base.BandageDirty'end
  bandage.getItemAfterCleaning=function()return 'Base.Bandage'end
  local recurse=inventory.getAllTypeRecurse
  inventory.getAllTypeRecurse=function(_,kind)return list(kind=='Base.BandageDirty'and{bandage}or{})end
  local data={washYourself=true,regularItems={first},bandageItems={bandage}};local clears=nativeClears
  choose(WS.WMI_TestAggregateWashCallback,{n=5,sink,{},data,false,nil})
  inventory.getAllTypeRecurse=recurse
  local bodies,pickups=0,0
  for _,action in ipairs(queue.queue)do
   if action.Type=='WMI_WashYourself'then bodies=bodies+1
   elseif action.Type=='ISInventoryTransferAction'then
    pickups=pickups+1;assert(producer(action)~='compat.wash-clothing','bandage aggregate borrowed ordinary-clothing lifecycle rights')
   end
  end
  assert(bodies==1 and pickups==2,'bandage All preparation discarded body/clothing/bandage siblings')
  assert(nativeClears==clears,'native bandage All cleared earlier work')
 end
 reset();enabled=false;local kept=tail();local clears=nativeClears
 local dirtyCloth=item(bag,28204);dirtyCloth.getFullType=function()return 'Base.BandageDirty'end
 dirtyCloth.getItemAfterCleaning=function()return 'Base.Bandage'end
 local recurse=inventory.getAllTypeRecurse
 inventory.getAllTypeRecurse=function(_,kind)return list(kind=='Base.BandageDirty'and{dirtyCloth}or{})end
 choose(WS.WMI_TestAggregateWashCallback,{n=5,sink,{}, {washYourself=true,regularItems={},bandageItems={dirtyCloth}},false,nil})
 inventory.getAllTypeRecurse=recurse
 assert(queue.queue[1]==kept and nativeClears==clears,'body/bandage-only All invented replacement despite native keep-actions routes')
 reset();enabled=false;local containerItem=item(inventory,28205);containerItem.class='InventoryContainer'
 choose(WS.WMI_TestAggregateWashCallback,{n=5,sink,{}, {washYourself=true,regularItems={containerItem},bandageItems={}},false,nil})
 local bodyCount,containerCount=0,0
 for _,action in ipairs(queue.queue)do
  if action.Type=='WMI_WashYourself'then bodyCount=bodyCount+1
  elseif action.Type=='ISWashClothing'then containerCount=containerCount+1;assert(producer(action)~='compat.wash-clothing','generic All borrowed clothing rights')end
 end
 assert(bodyCount==1 and containerCount==1,'generic washable All discarded its native body sibling')
 -- Build the real upstream menu: tagged generic items enter both inventory paths,
 -- existing category items occur once, and medical transforms stay dedicated.
 do
  reset()
  local getNew,addSubMenu,tooltip=ISContextMenu.getNew,ISContextMenu.addSubMenu,ISWorldObjectContextMenu.addToolTip
  local category,recurse,equipped=inventory.getItemsFromCategory,inventory.getAllTypeRecurse,player.isEquipped
  local bodyWater,fluid=WMI_WashYourself.GetRequiredWater,sink.getFluidAmount
  ISContextMenu.getNew=function()return setmetatable({options={}},{__index=ISContextMenu})end
  ISContextMenu.addSubMenu=function(_,option,submenu)option.fixtureSubmenu=submenu end
  ISWorldObjectContextMenu.addToolTip=function()return{description=''}end
  WMI_WashYourself.GetRequiredWater=function()return 0 end
  sink.getFluidAmount=function()return 100 end
  local function menuItem(id,container,class,tag,soiled,fullType)
   local result=item(container,id);result.class=class
   result.hasTag=function(_,name)return name=='CanBeWashed'and tag or false end
   result.hasBlood=function()return soiled end;result.hasDirt=function()return false end
   result.getBloodLevel=function()return soiled and 1 or 0 end;result.getDirtiness=function()return 0 end
   result.IsClothing=function()return class=='Clothing'end
   result.IsWeapon=function()return false end
   result.IsInventoryContainer=function()return class=='InventoryContainer'end
   result.getDisplayName=function()return tostring(id)end
   if fullType then result.getFullType=function()return fullType end end
   return result
  end
  local carried=menuItem(28210,inventory,'Clothing',true,true)
  local generic=menuItem(28211,inventory,nil,true,false)
  local packed=menuItem(28212,bag,'Clothing',true,true)
  local packedGeneric=menuItem(28213,bag,nil,true,false)
  local bandage=menuItem(28214,inventory,nil,true,false,'Base.BandageDirty')
  bandage.getItemAfterCleaning=function()return 'Base.Bandage'end
  local backpack=menuItem(28215,inventory,'InventoryContainer',false,false)
  local bagValues={packed,packedGeneric}
  backpack.getInventory=function()return{getItems=function()return list(bagValues)end}end
  inventory.values={carried,generic,bandage,backpack}
  inventory.getItemsFromCategory=function(_,kind)
   return list(kind=='Clothing'and{carried}or kind=='Container'and{backpack}or{})
  end
  inventory.getAllTypeRecurse=function(_,kind)return list(kind=='Base.BandageDirty'and{bandage}or{})end
  player.isEquipped=function(_,value)return value==backpack end
  local function build()
   local root=ISContextMenu:getNew()
   WS.WMI_BuildWashMenu(root,{},player,sink,nil)
   local main=assert(root.options[1]and root.options[1].fixtureSubmenu,'actual Wash menu was not built')
   local all
   local individual={}
   local function visit(context)
    for _,option in ipairs(context.options)do
     if option.itemForTexture then
      assert(not individual[option.itemForTexture],'upstream menu duplicated an existing category item')
      individual[option.itemForTexture]=option
     end
     if context==main and option.name=='ContextMenu_All'then all=option end
     if option.fixtureSubmenu then visit(option.fixtureSubmenu)end
    end
   end
   visit(main)
   return assert(all,'actual aggregate All option was not built'),individual
  end
  local all,individual=build()
  local selected=all.args[3];local seen={}
  for _,value in ipairs(selected.regularItems)do
   assert(not seen[value],'actual All input repeated a washable');seen[value]=true
  end
  assert(seen[carried]and seen[generic]and seen[packed]and seen[packedGeneric]and not seen[bandage]
   and #selected.regularItems==4 and selected.bandageItems[1]==bandage,
   'actual All input lost tagged washables or included a dedicated medical transform')
  assert(individual[generic]and individual[packedGeneric]and not individual[bandage],
   'tagged generic items or dedicated medical exclusions did not reach actual individual menus')
  local function invoke(option)
   option.callback(option.target,unpack(option.args,1,10))
   local approach=queue.queue[1]
   if sharedApproach.isAction(approach)then approach:begin();approach:start();approach:perform()end
  end
  invoke(individual[packedGeneric])
  local pickup=queue.queue[1]
  assert(pickup.Type=='ISInventoryTransferAction'and pickup.item==packedGeneric and producer(pickup)~='compat.wash-clothing',
   'actual generic bag option did not enqueue its native pickup')
  pickup:perform()
  assert(queue.queue[1].Type=='ISWashClothing'and queue.queue[1].item==packedGeneric
   and producer(queue.queue[1])~='compat.wash-clothing'and producer(queue.queue[2])~='compat.wash-clothing',
   'generic pickup continuation gained ordinary clothing wash/return authority')
  reset();packedGeneric.container=bag
  inventory.values={carried,generic,backpack}
  inventory.getAllTypeRecurse=function()return list({})end
  all=build();invoke(all)
  local washes,pickups=0,0
  for _,action in ipairs(queue.queue)do
   assert(producer(action)~='compat.wash-clothing','mixed All borrowed ordinary clothing completion authority')
   if action.Type=='ISWashClothing'then washes=washes+1
   elseif action.Type=='ISInventoryTransferAction'then pickups=pickups+1 end
  end
  assert(washes==2 and pickups==2,'actual mixed All did not retain inventory and equipped-bag washables')
  reset();inventory.values={carried,generic,backpack}
  all,individual=build();invoke(assert(individual[packed]))
  assert(queue.queue[1].item==packed and producer(queue.queue[1])=='compat.wash-clothing',
   'ordinary bag clothing lost its reviewed pickup through the public menu')
  ISContextMenu.getNew,ISContextMenu.addSubMenu,ISWorldObjectContextMenu.addToolTip=getNew,addSubMenu,tooltip
  inventory.getItemsFromCategory,inventory.getAllTypeRecurse,player.isEquipped=category,recurse,equipped
  WMI_WashYourself.GetRequiredWater,sink.getFluidAmount=bodyWater,fluid
 end
 reset();enabled=false;value=garment(28203)
 mixed={washYourself=true,regularItems={value},bandageItems={}}
 choose(WS.WMI_TestAggregateWashCallback,{n=5,sink,{},mixed,false,nil},function()value.container=inventory end)
 local bodies,washes=0,0
 for _,action in ipairs(queue.queue)do
  if action.Type=='WMI_WashYourself'then bodies=bodies+1
  elseif action.Type=='ISWashClothing'then washes=washes+1;assert(producer(action)~='compat.wash-clothing','changed container kept an old completion claim')end
 end
 assert(bodies==1 and washes==1,'a changed native input container incorrectly disabled safe batch preparation')
 -- A live Host item may have a fresh instance after the captured menu item was detached.
 reset();local captured,unchanged=garment(28206),garment(28207,inventory)
 local replacement,rival=garment(captured:getID(),inventory),garment(28208,inventory)
 local detached={washYourself=false,regularItems={captured,unchanged},bandageItems={}}
 choose(WS.WMI_TestAggregateWashCallback,{n=5,sink,{},detached,false,nil},function()
  captured.container=nil;inventory.values={replacement,rival,unchanged}
 end)
 assert(#queue.queue==1 and queue.queue[1].Type=='ISWashClothing'and queue.queue[1].item==unchanged
  and producer(queue.queue[1])~='compat.wash-clothing',
  'current All treated a detached menu item or an intervening same-type item as a live selection')
 -- Current WashFix resolves one keep-actions route, then appends the protected body.
 reset();enabled=false;local prior=tail();local clears=nativeClears
 value=garment(28108);mixed={washYourself=true,regularItems={value},bandageItems={}}
 choose(WS.WMI_TestAggregateWashCallback,{n=5,sink,{},mixed,false,nil})
 local pickup,nativeBody=queue.queue[2],queue.queue[3]
 assert(queue.queue[1]==prior and nativeClears==clears and pickup.Type=='ISInventoryTransferAction'and nativeBody.Type=='WMI_WashYourself',
  'queue-off All must preserve old work and keep the native priority order')
 assert(producer(nativeBody)==nil and producer(pickup)==nil,'queue-off All borrowed enabled source contracts')
 reset();enabled=false
 operations.run(function()
  local ok,message=pcall(sharedApproach.runNativeBatch,player,function()error('batch callback failure')end)
  assert(not ok and tostring(message):find('batch callback failure',1,true),'native batch swallowed callback failure')
  local before=nativeClears;luautils.walkAdj(player,square)
  assert(nativeClears==before+1 and #queue.queue==0,'failed native batch leaked deferred preparation to a later callback')
  sharedApproach.runNativeBatch(player,function()
   luautils.walkAdj(player,square);local owned=queue.queue[1];local before=nativeClears
   sharedApproach.runNativeBatch(player,function()luautils.walkAdj(player,square)end)
   assert(queue.queue[1]==owned and #queue.queue==2 and nativeClears==before,'nested native batch erased an earlier sibling')
   local remote=setmetatable({isLocalPlayer=function()return false end},{__index=player})
   local called=false;sharedApproach.runNativeBatch(remote,function()called=true end)
   assert(called and nativeClears==before and queue.queue[1]==owned,'remote batch replaced local work')
   local foreign=setmetatable({},{__index=player});local foreignQueue=ISTimedActionQueue.getTimedActionQueue(foreign)
   luautils.walkAdj(foreign,square)
   assert(nativeClears==before+1 and #foreignQueue.queue==0 and queue.queue[1]==owned,
    'foreign actor inherited deferred preparation from the local batch')
   ISTimedActionQueue.queues[foreign]=nil
  end)
  local function packed(...)return{n=select('#',...),...}end
  local result=packed(sharedApproach.runNativeBatch(player,function()return nil,'native result',nil,4 end))
  assert(result.n==4 and result[1]==nil and result[2]=='native result'and result[3]==nil and result[4]==4,
   'native batch changed the original callback return tuple')
 end)
 reset()
 reset();value=garment(28007)
 WS.WMI_TestOriginalWashCallback(player,sink,{}, {value},nil,true,nil)
 local approach=queue.queue[1]
 if sharedApproach.isAction(approach)then approach:begin();approach:start();approach:perform()end
 assert(producer(queue.queue[1])~='compat.wash-clothing','direct source invocation forged a menu capability')
 reset()
 local dirtyBandage=item(bag,28008);dirtyBandage.getFullType=function()return 'Base.BandageDirty'end
 dirtyBandage.getItemAfterCleaning=function()return 'Base.Bandage'end
 local allTypes=inventory.getAllTypeRecurse
 inventory.getAllTypeRecurse=function(_,kind)return list(kind=='Base.BandageDirty'and{dirtyBandage}or{})end
 assert(WMI_Clean.queueAllDirtyItems(player,sink,true,nil),'actual legacy bandage aggregate did not queue')
 inventory.getAllTypeRecurse=allTypes
 approach=queue.queue[1]
 if sharedApproach.isAction(approach)then approach:begin();approach:start();approach:perform()end
 assert(producer(queue.queue[1])=='compat.selected-chains','transformed/direct-server bandage path migrated with clothing')
 reset();consumed=beforeConsumed
 print('PASS sealed Wash clothing menu origin, raw retries, late/pruned continuation, duplicate/invalidation and legacy subset boundaries')
end

do
    local function count(registry) local n=0; for _ in pairs(registry) do n=n+1 end; return n end
    local records = compat.fixtureRegistries[1]
    for i=1,500 do
        reset(); wash(item(bag,10000+i)); compat.prune()
        assert(count(records)==1, 'completed source actions must not accumulate in registries')
    end
    reset()
    local visits = assert(loadfile(ProjectRoot .. '/tests/support/queue_registry_visits.lua'))()
    local queuedSource = wash(item(bag, 19050))
    -- Release the completed real approach before measuring steady queued-source pruning.
    compat.prune()
    queue.queue, queue.current = {queuedSource}, queuedSource
    for i = 2, 4097 do queue.queue[i] = {} end
    assert(visits(queue.queue, compat.prune) == 1 and records[queuedSource],
        'queued compatibility source must not scan an unrelated long tail')
    table.remove(queue.queue, 1)
    compat.prune()
    assert(not records[queuedSource])
    assert(visits(queue.queue, compat.prune) == 0,
        'an empty source registry must not scan unrelated queued work')
    reset(); dirty=item(bag,1)
    -- Native completion may dispatch this callback after the queue has already released its parent.
    local delayed=wash(dirty); local later=tail()
    queue.queue,queue.current={later},later; dirty.container=inventory
    compat.prune(); assert(not records[delayed])
    delayed.onCompleteFunc(unpack(delayed.onCompleteArgs))
    assert(queue.queue[1].Type=='ISWashClothing' and queue.queue[3]==later,
        'registry cleanup must preserve an outstanding audited source callback')
    delayed.onCompleteFunc(unpack(delayed.onCompleteArgs)); assert(#queue.queue==3, 'late completion remains one-shot')
    for _, state in ipairs({'cancel','dead','replacement','world'}) do
        reset(); local stale=wash(item(bag,11000)); later=tail()
        if state=='cancel' then operations.invalidate(stale.toolkitQueueOperation); queue.queue,queue.current={later},later
        elseif state=='dead' then dead=true
        elseif state=='replacement' then ISTimedActionQueue.queues[player]={queue={later},character=player}
        else ISTimedActionQueue.queues={} end
        compat.prune(); assert(count(records)==0, state..' must release source records')
        stale.onCompleteFunc(unpack(stale.onCompleteArgs))
        assert(queue.queue[#queue.queue]==later, state..' must not append a stale source chain')
        ISTimedActionQueue.queues[player]=queue; dead=false
    end
    reset(); local stale=wash(item(bag,12000)); local later=tail()
    queue.queue,queue.current={later},later; compat.prune()
    for _,callback in ipairs(events.OnMainMenuEnter or {}) do callback() end
    assert(count(records)==0, 'main menu must release the departed world immediately')
    -- Even reusing the same player/queue with its original generation must not revive an old callback.
    stale.onCompleteFunc(unpack(stale.onCompleteArgs))
    assert(#queue.queue==1 and queue.queue[1]==later, 'a new world cannot revive an already pruned source callback')
    reset(); dirty=item(bag,1)
end
local transfer = wash(dirty); local unrelated = tail()
assert(definitions.inspect(transfer), 'verified Wash callback owns its transfer')
transfer:perform()
assert(queue.queue[1].Type == 'ISWashClothing' and queue.queue[2].Type == 'ISInventoryTransferAction' and queue.queue[3] == unrelated)
local washed = queue.queue[1]
assert(washed.toolkitQueueOperation == transfer.toolkitQueueOperation and definitions.inspect(washed))
local soaps=washed.soaps; local unknownCalls=0
washed.soaps={size=function() unknownCalls=unknownCalls+1; return 0 end}
assert(not definitions.inspect(washed) and unknownCalls==0,'replaced non-native soap selector cannot execute during inspection')
washed.soaps=soaps
washed:perform(); washed:complete()
assert(consumed == 1 and queue.queue[2] == unrelated, 'perform does not replace or duplicate native completion')
queue.queue[1]:perform(); assert(dirty.container == bag and queue.queue[1] == unrelated)
transfer.onCompleteFunc(unpack(transfer.onCompleteArgs)); assert(#queue.queue == 1, 'late repeated transfer callback is one-shot')
reset(); dirty=item(bag,16); transfer=wash(dirty); unrelated=tail()
local rebound=item(bag,16); transfer.fixtureRebound=rebound; inventory.values={rebound}; transfer:perform()
assert(queue.queue[1].Type=='ISWashClothing' and queue.queue[1].item==rebound and queue.queue[3]==unrelated,
    'native transfer rebinding the same ID/type retains its audited callback and return chain')
reset(); dirty=item(bag,17); transfer=wash(dirty); unrelated=tail()
transfer.fixtureRebound=item(bag,18); transfer:perform()
assert(queue.queue[1]==unrelated and #queue.queue==1,'a changed item ID cannot borrow a source continuation')
reset(); dirty=item(bag,19); transfer=wash(dirty); unrelated=tail()
rebound=item(bag,19); rebound.getFullType=function() return 'Base.Foreign' end; transfer.fixtureRebound=rebound; transfer:perform()
assert(queue.queue[1]==unrelated,'a changed native item type cannot borrow a source continuation')
for _, state in ipairs({'cancel', 'clear', 'disabled', 'dead', 'lost-sink'}) do
    reset(); dirty = item(bag, 2); transfer = wash(dirty); unrelated = tail()
    if state == 'cancel' then operations.invalidate(transfer.toolkitQueueOperation)
    elseif state == 'clear' then operations.invalidateQueue(queue)
    elseif state == 'disabled' then enabled = false
    elseif state == 'dead' then dead = true
    else sink.getObjectIndex = function() return -1 end end
    transfer:perform()
    assert(queue.queue[1] == unrelated and #queue.queue == 1 and consumed == 1, state .. ' must suppress only the late chain')
    sink.getObjectIndex = function() return 1 end
end
reset(); dirty = item(bag, 3); transfer = wash(dirty); transfer.fixtureDelay = true; unrelated = tail()
transfer:perform()
local wait = queue.queue[1]
assert(wait.Type == 'WMI_WaitForInvUpdate' and definitions.inspect(wait) and queue.queue[2] == unrelated)
wait:perform(); assert(queue.queue[1].Type == 'WMI_WaitForInvUpdate', 'MP retry executes its real callback instead of stalling')
dirty.container = inventory; inventory.values = {dirty}
local successfulWait=queue.queue[1]
successfulWait:perform(); assert(queue.queue[1].Type == 'ISWashClothing' and queue.queue[3] == unrelated)
successfulWait.onCompleteFunc(unpack(successfulWait.onCompleteArgs))
assert(#queue.queue==3 and queue.queue[3]==unrelated,'a repeated private wait result cannot duplicate washing or return')
reset(); enabled=false; dirty=item(bag,20); transfer=wash(dirty); transfer.fixtureDelay=true; unrelated=tail()
assert(not definitions.inspect(transfer),'initially disabled operations retain native callbacks')
transfer:perform(); assert(queue.queue[1].Type=='WMI_WaitForInvUpdate')
dirty.container=inventory; inventory.values={dirty}; queue.queue[1]:perform()
assert(queue.queue[1].Type=='ISWashClothing' and queue.queue[3]==unrelated,'native disabled washing still retries and queues its return before tail')
reset(); dirty = item(bag, 4); transfer = wash(dirty); transfer.fixtureDelay = true; unrelated = tail(); transfer:perform()
wait = queue.queue[1]; operations.invalidate(wait.toolkitQueueOperation); wait:perform()
assert(queue.queue[1] == unrelated, 'cancelled wait cannot schedule another retry')
wait.onCompleteFunc(unpack(wait.onCompleteArgs))
assert(queue.queue[1]==unrelated and #queue.queue==1,'late canceled private wait callback preserves native completion and unrelated tail')
reset();dirty=item(bag,140);transfer=wash(dirty);transfer.fixtureDelay=true;unrelated=tail();transfer:perform()
wait=queue.queue[1]
local waitStart=wait.start
wait.start=function() end
assert(not definitions.inspect(wait),'modified private wait lifecycle remains protected')
wait.start=waitStart
local waitCallback=wait.onCompleteFunc
wait.onCompleteFunc=function() end
assert(not definitions.inspect(wait),'modified private wait callback remains protected')
wait.onCompleteFunc=waitCallback
assert(definitions.inspect(wait),'exact private wait callback and lifecycle restore the verified contract')
reset(); dirty = item(bag, 5); transfer = wash(dirty)
transfer.onCompleteFunc = function() end; assert(not definitions.inspect(transfer), 'replaced callback fails closed')
reset(); dirty = item(bag, 6); transfer = wash(dirty)
transfer.getNotFullFloorSquare = function() end; assert(not definitions.inspect(transfer), 'replaced instance helper fails closed')
reset(); dirty=item(bag,15); transfer=wash(dirty)
transfer.queueList={{items={{getID=function() unknownCalls=unknownCalls+1; return 999 end}}}}
assert(not definitions.inspect(transfer) and unknownCalls==0,'malformed merged inventory entries cannot execute getters')
reset(); dirty = item(inventory, 7); inventory.values = {dirty}
NEQ_Dresser.restore(player, {{item = dirty, key = 'Torso'}})
assert(queue.queue[1].Type == 'ISWearClothing' and definitions.inspect(queue.queue[1]))
reset(); dirty = item(bag, 8)
assert(NEQ_Dresser.wear(player, 0, {worn = {Torso = {item = dirty}}}))
local dress = queue.queue[2]; unrelated = tail(); assert(definitions.inspect(dress).deferred)
queue.queue[1]:perform(); assert(queue.queue[1] == dress)
assert(dress:waitToStart() and not dress:waitToStart()); dress:start()
assert(queue.queue[2].Type == 'ISWearClothing' and queue.queue[3] == unrelated, 'real wardrobe expansion stays before unrelated tail')
reset(); dirty = item(bag, 9); NEQ_Dresser.wear(player,0,{worn={Torso={item=dirty}}}); dress=queue.queue[2]; unrelated=tail()
operations.invalidate(dress.toolkitQueueOperation); dress:begin(); dress:start(); assert(#queue.queue == 3 and queue.queue[3] == unrelated)
assert(compat.isInstalled('Project_Cook_Balance'), 'independent Project Cook balance repair missing')

-- Exercise the progressive adapter with an exact carried return. The current
-- provider owns this job independently of the legacy handcraft callback path.
local function neatReturnVisible(control)
    local tool,pack=item(inventory,501),item(inventory,502)
    local contents={getContainingItem=function()return pack end}
    pack.getItemContainer=function()return contents end
    tool.getIsCraftingConsumed=function()return false end
    tool.getModData=function()return {}end
    local previous=inventory.values
    inventory.values={tool,pack}
    control.player=player
    control.ncReturnEntries={{itemId=tool.id,originalContainer=contents}}
    control.ncReturnEntryItems={[tool.id]=true}
    local jobs=NC_VanillaInputTransfer.activeReturnJobs
    assert(not jobs[player])
    jobs[player]={panel=control,entries=control.ncReturnEntries,index=1}
    local rows=PZSurvivorToolkit.ActionQueueNeatCraft.pendingPutBack(player)
    jobs[player],inventory.values=nil,previous
    if not rows then return false end
    assert(#rows==1 and rows[1].item==tool and rows[1].destination==contents)
    return true
end
do
    local control=setmetatable({},NC_CraftActionPanel)
    ISXuiSkin.RegisterXuiSkinFunctions(control,false)
    local callbacks={onStartFunc=control.onHandcraftActionStart,onCompleteFunc=control.onHandcraftActionComplete,
        onCancelFunc=control.onHandcraftActionCancelled}
    assert(not compat.isCraftOwner('NC_CraftActionPanel',control,callbacks) and neatReturnVisible(control),
        'native Xui methods must retain only the progressive adapter')
    for _,name in ipairs({'onHandcraftActionComplete','refreshAfterCraftBatch'})do
        control[name]=function()error('foreign callback must not run')end
        assert(not neatReturnVisible(control),'unknown instance method retained return authority: '..name)
        control[name]=nil
        assert(neatReturnVisible(control),'original method did not restore the return proof')
    end
end
-- Java HandcraftLogic counts each start and decrements one reference per ordinary stop.
local function projectCookOwner(craftTimes)
    local logic={references=0,starts=0,stops=0,refills=0,sorts=0}
    function logic:startCraftAction()
        self.starts=self.starts+1;self.references=self.references+1
    end
    function logic:stopCraftAction(all)
        self.stops=self.stops+1;self.references=math.max(0,self.references-1)
        if all then self.references=0 end
    end
    function logic:autoPopulateInputs()self.refills=self.refills+1 end
    function logic:sortRecipeList()self.sorts=self.sorts+1 end
    local control=setmetatable({player=player,logic=logic,craftTimes=craftTimes,returnToContainer={},refreshes=0,
        quantityInput={setText=function(self,value)self.text=value end}},PJCK_CraftActionPanel)
    control.HandCraftPanel={updateContainers=function()control.refreshes=control.refreshes+1 end}
    local callbacks={onStartFunc=control.onHandcraftActionStart,onCompleteFunc=control.onHandcraftActionComplete,
        onCancelFunc=control.onHandcraftActionCancelled}
    assert(not compat.isCraftOwner('PJCK_CraftActionPanel',control,callbacks),'balance repair acquired handcraft edit authority')
    return control,logic
end
local previousEnabled=enabled
for _,queueEnabled in ipairs({false,true}) do
    enabled=queueEnabled
    for _,quantity in ipairs({1,2}) do
        local control,logic=projectCookOwner(quantity)
        for i=1,quantity do
            control:onHandcraftActionStart({})
            control:onHandcraftActionComplete()
        end
        local expectedReferences=quantity==2 and not queueEnabled and 1 or 0
        local expectedStops=quantity==2 and queueEnabled and 2 or 1
        assert(logic.references==expectedReferences and logic.stops==expectedStops,
            'Project Cook refcount queue='..tostring(queueEnabled)..' quantity='..quantity
            ..' references='..logic.references..' stops='..logic.stops..' expected='..expectedReferences..'/'..expectedStops)
        assert(logic.starts==quantity and logic.refills==quantity and logic.sorts==quantity and control.refreshes==quantity,
            'actual Project Cook completion and FrozenCooking helpers still run once per craft')
        assert(control.craftTimes==nil and control.quantityInput.text=='1' and control.currentCraftQuantity==1,
            'actual Project Cook completion restores single-craft UI state')
    end
    local control,logic=projectCookOwner(2)
    control:onHandcraftActionStart({});control:onHandcraftActionCancelled()
    assert(logic.references==0 and logic.stops==1 and control.craftTimes==nil,'Project Cook cancellation retains its native stop')
    control:onHandcraftActionComplete()
    assert(logic.references==0 and logic.stops==2,'native stop completion after cancellation gets no extra batch balance')
end
enabled=true
local changedCook,changedLogic=projectCookOwner(2)
changedCook.startHandcraft=function() end
changedCook:onHandcraftActionStart({});changedCook:onHandcraftActionComplete()
assert(changedLogic.references==1 and changedLogic.stops==0,
    'a modified Project Cook instance helper keeps native completion without extra balancing')
enabled=previousEnabled
reset()
bag.isExistYet=function()return true end
bag.isInCharacterInventory=function()return true end
bag.isItemAllowed=function()return true end
bag.hasRoomFor=function()return true end
local function advanceCookStepsUntil(target)
    for _=1,16 do
        local current=assert(queue.queue[1])
        if current==target or current.Type==target then return current end
        assert(current.Type=='ISQueueActionsAction'or current.Type=='PJCK_SequenceWaitAction',
            'unexpected effect before Cook target: '..tostring(current.Type))
        if current.Type=='ISQueueActionsAction'then current:start()end
        current:perform()
    end
    error('native Cook continuation did not reach its target')
end
local panel = setmetatable({player=player,baseItem=item(inventory,12),preCookItems={},inputGroupCache={Ingredient={}}},PJCK_EvoPanel)
local recipe = {getMaxItems=function() return 6 end}
panel.inputGroupCache.Ingredient.none={usableItems={}}
panel:addIngredients({{groupKey='none',panelType='Ingredient',recipeCompatible=true}},recipe,panel.baseItem)
local command,deferred=queue.queue[1],queue.queue[2]; unrelated=tail(); assert(definitions.inspect(command).deferred)
command:start()
assert(queue.queue[2].Type=='PJCK_SequenceWaitAction'and queue.queue[3]==deferred and queue.queue[4]==unrelated
    and definitions.inspect(queue.queue[2]),'missing ingredient lost its native wait or deferred return')
command:perform();advanceCookStepsUntil(unrelated)
reset(); panel:addIngredients({{groupKey='none',panelType='Ingredient',recipeCompatible=true}},recipe,panel.baseItem)
command,deferred=queue.queue[1],queue.queue[2]; unrelated=tail(); operations.invalidate(command.toolkitQueueOperation); command:start()
assert(#queue.queue==3 and queue.queue[2]==deferred and queue.queue[3]==unrelated,'canceled Project Cook command cannot append a wait')
command:perform();advanceCookStepsUntil(unrelated)
-- An actual Project Cook producer can fail after native insertion. Its source
-- callback remains unchanged; inject the failure at the child enqueue boundary.
do
    reset()
    panel:addIngredients({{groupKey='none',panelType='Ingredient',recipeCompatible=true}},recipe,panel.baseItem)
    local failed, deferred = queue.queue[1], queue.queue[2]
    local independent = tail()
    assert(definitions.inspect(failed).deferred)
    local errorValue, attempts, completions = {}, 0, 0
    failed.action.forceComplete = function() completions = completions + 1 end
    local add = ISTimedActionQueue.add
    local injectedAdd = function(action)
        local result = add(action)
        if action.Type == 'PJCK_SequenceWaitAction' then
            attempts = attempts + 1
            error(errorValue)
        end
        return result
    end
    ISTimedActionQueue.add = injectedAdd
    local insert, addAfter, queueActions = table.insert, ISTimedActionQueue.addAfter, ISTimedActionQueue.queueActions
    local ok, failure = pcall(failed.start, failed)
    assert(not ok and failure == errorValue and attempts == 1 and completions == 0,
        'reviewed mod failure was hidden, skipped or completed')
    assert(not queue:isCurrentActionAddingOtherActions() and failed._numAddedActions == nil,
        'reviewed mod failure retained the native insertion boundary')
    assert(ISTimedActionQueue.add == injectedAdd and table.insert == insert
        and ISTimedActionQueue.addAfter == addAfter and ISTimedActionQueue.queueActions == queueActions,
        'reviewed mod failure retained scoped queue hooks')
    failed:start()
    assert(attempts == 1 and completions == 0, 'reviewed mod failure replayed its producer')
    ISTimedActionQueue.add = add
    local following = tail()
    assert(queue.queue[2].Type == 'PJCK_SequenceWaitAction' and queue.queue[3]==deferred
        and queue.queue[4] == independent and queue.queue[5] == following
        and following.toolkitQueueOperation ~= failed.toolkitQueueOperation,
        'reviewed mod failure rolled back a child or captured the independent tail')
end
reset()
local food = item(bag, 13); food.class='Food'
for _, name in ipairs({'isRotten','isBurnt','isFrozen','isCooked','isSpice','IsDrainable','isNoRecipes'}) do food[name]=function() return false end end
food.isFresh=function() return true end
food.getHungerChange=function() return -0.4 end
food.getHungChange=food.getHungerChange
food.getActualWeight=function() return 1 end
food.getScriptItem=function() return {getHungerChange=function() return 40 end,getActualWeight=function() return 1 end} end
recipe.getItemRecipe=function() return {getUse=function() return 5 end} end
recipe.getResultItem=function() return 'Test' end
recipe.getItemsCanBeUse=function() return list({food}) end
local group=panel:getItemGroupKey(food)
panel.inputGroupCache.Ingredient[group]={usableItems={food}}
-- A native-eligible new recipe may inherit labels without having any NEW additions yet.
do
 require('Project_Cook/EvolvedRecipePanel/PJCK_InputPanel');require('Project_Cook/EvolvedRecipePanel/PJCK_CookingInfo')
 local savedEnabled,savedManager,savedContainers,savedPolicy=enabled,RecipeManager,ISInventoryPaneContextMenu.getContainers,PJCK_Config.get().portionPolicy
 local original=assert(projectCookUiOriginal.canAddItem,'actual original InputPanel callback missing')
 local function sourceFood(id,kind,spice)
  local value=item(bag,id);value.class='Food';value.fixtureSpice=spice
  for _,name in ipairs({'isRotten','isBurnt','isFrozen','isCooked','IsDrainable','isNoRecipes'})do
   value[name]=function(self)return self.blocked==name end
  end
  value.isFresh=function()return true end
  value.isSpice=function(self)return self.fixtureSpice end
  value.getFullType=function()return 'Base.'..kind end;value.getType=function()return kind end
  value.getHungerChange=function()return -.4 end;value.getHungChange=value.getHungerChange
  value.getActualWeight=function()return 1 end
  value.getScriptItem=function()return{getHungerChange=function()return 40 end,getActualWeight=function()return 1 end}end
  return value
 end
 local function setup(contained,seasonings)
  reset()
  local topping,spice=sourceFood(31002,'Tomato',false),sourceFood(31003,'Pepper',true)
  local base=sourceFood(31001,'BreadSlices',false);base.container=inventory;base.kind='BreadSlices';base.contained=contained;base.seasonings=seasonings
  base.getType=function(self)return self.kind end;base.getFullType=function(self)return 'Base.'..self.kind end
  base.getFluidContainer=function(self)return self.fixtureFluid end
  base.getExtraItems=function(self)local values={};for i=1,self.contained do values[i]='Base.Cheese'end;return list(values)end
  base.haveExtraItems=function(self)return self.contained>0 end
  base.getSpices=function(self)local values={};for i=1,self.seasonings do values[i]='Base.Salt'end;return list(values)end
  local uiRecipe={getResultItem=function()return 'Sandwich'end,getMaxItems=function()return 4 end,
   getMinimumWater=function(self)return self.minimumWater or 0 end,isAllowFrozenItem=function()return false end,
   getItemRecipe=function()return{getUse=function()return 5 end}end}
  -- Native/Java availability is a boundary input; real source builds the cached usable IDs/profiles.
  uiRecipe.getItemsCanBeUse=function(_,actor,selected,containers)
   assert(actor==player and selected==base and containers,'native availability arguments changed')
   local available={};for _,value in ipairs({topping,spice})do if not value.blocked then available[#available+1]=value end end
   return list(available)
  end
  inventory.values={base}
  RecipeManager={getEvolvedRecipe=function()return list({uiRecipe})end}
  ISInventoryPaneContextMenu.getContainers=function()return list({inventory,bag})end
  local ui=setmetatable({player=player,baseItem=base,recipe=uiRecipe,preCookItems={},switchItems={},
   showPossible={Ingredient=false,Seasoning=false},inputGroupCache={Ingredient={},Seasoning={}},
   inputGroupCacheValid={Ingredient=false,Seasoning=false},Window={getAllItems=function()return list({topping,spice})end}},PJCK_EvoPanel)
  local info=setmetatable({EvoPanel=ui,contentType='',content={},switchRecipeButton={setVisible=function()end}},PJCK_CookingInfo)
  ui.cookingInfoPanel=info
  local input=setmetatable({EvoPanel=ui,panelType='Ingredient'},PJCK_InputPanel)
  local seasoning=setmetatable({EvoPanel=ui,panelType='Seasoning'},PJCK_InputPanel)
  ui.ingredientsPanel,ui.seasoningsPanel=input,seasoning
  info:updateContentType()
  assert(info.contentType=='addOneFirst','real rendering state did not detect BreadSlices -> Sandwich')
  ui:getInputList('Ingredient');ui:getInputList('Seasoning')
  return ui,input,seasoning,info,base,topping,spice,uiRecipe
 end
 for _,queueMode in ipairs({true,false})do
  for _,counts in ipairs({{0,0},{1,0},{2,0},{0,1},{2,1}})do
   local ui,input,seasoning,info,base,topping,spice=setup(counts[1],counts[2]);enabled=queueMode
   assert(ui:isUsableForRecipe(topping,ui.recipe,'Ingredient') and ui:getGroupUseCapacity(topping,'Ingredient')>0,
    'real source native-usability/profile premise missing')
   assert(original(input,topping)==(counts[1]+counts[2]==0),'original actual source did not reproduce inherited-label refusal')
   local inputs,groups,selected=ui.cachedAvailableItems,ui.inputGroupCache,ui.preCookItems
   for _,status in ipairs({'','showNutrition','addOneFirst'})do
    info.contentType=status
    assert(input:canAddItem(topping) and seasoning:canAddItem(spice),'first NEW addition must ignore inherited labels: '..status)
    for _,pendingType in ipairs({'Ingredient','Seasoning'})do
     ui.preCookItems={{panelType=pendingType,groupKey='some-other-selected-group'}}
     assert(not input:canAddItem(topping)and not seasoning:canAddItem(spice),'second NEW pending addition escaped first-result limit: '..status)
    end
    ui.preCookItems=selected
   end
   info.contentType='addOneFirst'
   assert(ui.cachedAvailableItems==inputs and ui.inputGroupCache==groups and base.contained==counts[1]and base.seasonings==counts[2],
    'UI permission changed input caches, contained metadata or selection')
   for _,blocked in ipairs({'isFrozen','isBurnt','isRotten','unusable'})do
    topping.blocked=blocked;ui:invalidateInputCaches();ui:getInputList('Ingredient')
    assert(not input:canAddItem(topping),'native-unavailable ingredient was admitted: '..blocked)
   end
   topping.blocked=nil;ui:invalidateInputCaches();ui:getInputList('Ingredient')
   local data=assert(ui:getCachedGroupData(topping,'Ingredient'))
   local full,total=data.fullUses,data.totalUses;data.fullUses,data.totalUses=0,0
   assert(not input:canAddItem(topping),'empty portion group was admitted')
   data.fullUses,data.totalUses=full,total
   PJCK_Config.get().portionPolicy='full_only';data.fullUses=0
   assert(not input:canAddItem(topping),'full-only portion rule was bypassed')
   data.fullUses=full;PJCK_Config.get().portionPolicy=savedPolicy
   if counts[1]+counts[2]>0 then
    ui.recipe.minimumWater=.5;base.fixtureFluid={getAmount=function()return 0 end,getCapacity=function()return 1 end}
    assert(info:isNeedWater(base,ui.recipe)and input:canAddItem(topping)==original(input,topping),
     'unmet native water prerequisite escaped original UI permission')
    ui.recipe.minimumWater=nil;base.fixtureFluid=nil
   end
   info.contentType='showNutrition';base.kind='Sandwich';base.contained=4
   assert(not input:canAddItem(topping)and input:canAddItem(topping)==original(input,topping),'normal recipe MaxItems behavior changed')
   base.contained=3;assert(input:canAddItem(topping)==original(input,topping),'normal non-transition behavior changed')
  end
 end
 -- Unknown instance/class/config owners must keep the original refusal rather than gain permission.
 for _,changed in ipairs({'input-instance','info-instance','evo-instance','foreign-child','foreign-info','global-input',
  'global-info','global-evo','input-class','info-class','evo-class','config'})do
  local ui,input,seasoning,info,base,topping=setup(2,0)
  local restore
  if changed=='input-instance'then input.getSelectedCount=function()return 0 end
  elseif changed=='info-instance'then info.isAddOneFirst=function()return true end
  elseif changed=='evo-instance'then ui.getCookStatus=function()return 'addOneFirst'end
  elseif changed=='foreign-child'then ui.ingredientsPanel=seasoning
  elseif changed=='foreign-info'then info.EvoPanel={}
  elseif changed=='global-input'then local old=PJCK_InputPanel;PJCK_InputPanel={};restore=function()PJCK_InputPanel=old end
  elseif changed=='global-info'then local old=PJCK_CookingInfo;PJCK_CookingInfo={};restore=function()PJCK_CookingInfo=old end
  elseif changed=='global-evo'then local old=PJCK_EvoPanel;PJCK_EvoPanel={};restore=function()PJCK_EvoPanel=old end
  elseif changed=='input-class'then local old=PJCK_InputPanel.getMaxAvailableCount;PJCK_InputPanel.getMaxAvailableCount=function()return 1 end;restore=function()PJCK_InputPanel.getMaxAvailableCount=old end
  elseif changed=='info-class'then local old=PJCK_CookingInfo.isAddOneFirst;PJCK_CookingInfo.isAddOneFirst=function()return true end;restore=function()PJCK_CookingInfo.isAddOneFirst=old end
  elseif changed=='evo-class'then local old=PJCK_EvoPanel.getCookStatus;PJCK_EvoPanel.getCookStatus=function()return 'addOneFirst'end;restore=function()PJCK_EvoPanel.getCookStatus=old end
  else local old=PJCK_Config.get;PJCK_Config.get=function()return old()end;restore=function()PJCK_Config.get=old end end
  assert(input:canAddItem(topping)==original(input,topping)and not original(input,topping),'unknown '..changed..' gained first-addition permission')
  if restore then restore()end
 end
 reset();enabled,RecipeManager,ISInventoryPaneContextMenu.getContainers=savedEnabled,savedManager,savedContainers
 PJCK_Config.get().portionPolicy=savedPolicy
 print('PASS actual-source Cook rendered first-result permission, inherited metadata, native availability, capacity and unknown-owner guards in both settings')
end

local function cook()
    panel.inputGroupCache={Ingredient={[group]={usableItems={food}}}}
    panel:addIngredients({{groupKey=group,panelType='Ingredient',recipeCompatible=true,recipeUse=5}},recipe,panel.baseItem)
    local first=queue.queue[1]; local book=tail(); first:start()
    assert(queue.queue[2].Type=='ISInventoryTransferAction'and queue.queue[3].Type=='ISQueueActionsAction'
        and queue.queue[4].Type=='ISQueueActionsAction'and queue.queue[5]==book,
        'stock ingredient pickup, retry and deferred return lost sequence order')
    first:perform(); return queue.queue[1],book,first
end
-- Build unavailable rows through the actual UI source before root arrival.
-- Availability and physical item objects are native/Java boundary inputs only.
do
 local savedEnabled=enabled
 for _,queueMode in ipairs({true,false})do
  for _,cacheKind in ipairs({'available','group'})do
   for _,replica in ipairs({'same','clone'})do
   reset();enabled=queueMode;food.container=bag
   local floor={class='ItemContainer',getType=function()return 'floor'end,getParent=function()end,getContainingItem=function()end}
   local stale=item(floor,1200)
   local live=replica=='same'and stale or item(inventory,1200)
   for _,value in ipairs({stale,live})do value.getFullType=function()return 'Base.Pot'end;value.getType=function()return 'Pot'end end
   local scans=0
   local uiRecipe={getItemRecipe=recipe.getItemRecipe,getMaxItems=recipe.getMaxItems}
   function uiRecipe:getItemsCanBeUse(actor,base,containers)
    assert(actor==player and containers,'native availability lost its actor/container arguments')
    scans=scans+1
    return list(base==live and base:getContainer()==inventory and inventory:getItemById(base:getID())==base and {food}or {})
   end
   local requests={{groupKey='another-queued-group',panelType='Ingredient'}}
   local switches={[group]=food}
   local ui=setmetatable({player=player,baseItem=stale,recipe=uiRecipe,baseItemOriginalContainer=floor,
    pendingBaseItemTransferId=1200,pendingBaseItemTransferUntil=6000,
    preCookItems=requests,switchItems=switches,showPossible={Ingredient=false,Seasoning=false},
    inputGroupCache={Ingredient={},Seasoning={}},inputGroupCacheValid={Ingredient=false,Seasoning=false},
    Window={getAllItems=function()return list({food})end}},PJCK_EvoPanel)
   local before=ui:getInputList('Ingredient')
   assert(#before==0 and scans==1 and ui.cachedAvailableItems:size()==0 and ui.inputGroupCacheValid.Ingredient,
    'source did not prime its unavailable floor cache')
   if cacheKind=='available'then ui:invalidateGroupCache('Ingredient')end
   live.container=inventory;inventory.values={live}
   local rows=ui:getInputList('Ingredient')
   assert(#rows==1 and rows[1].usableItems[1]==food and rows[1].usableIds[food:getID()]
    and rows[1].item==food and rows[1].recipeCompatible and rows[1].totalUses>0,
    'same-ID root arrival left the source ingredient UI unavailable: '..cacheKind..' replica='..replica..' queue='..tostring(queueMode))
   assert(scans==2 and ui.baseItem==live and ui.cachedAvailableBaseId==1200 and ui.cachedAvailableRecipe==uiRecipe,
    'source UI did not recompute native availability once against canonical root')
   assert(ui.preCookItems==requests and requests[1].groupKey=='another-queued-group'and ui.switchItems==switches
    and switches[group]==food and ui.baseItemOriginalContainer==floor and ui.recipe==uiRecipe
    and ui.pendingBaseItemTransferUntil==6000,'UI recovery discarded logical requests, selection or return state')
   local available,groups=ui.cachedAvailableItems,ui.inputGroupCache
   assert(ui:getBaseItem()==live and ui:resolveCurrentBaseItem(true)==live,'source getter/resolver lost canonical root')
   ui:getInputList('Ingredient')
   assert(ui.cachedAvailableItems==available and ui.inputGroupCache==groups and scans==2,
    'stable canonical reference repeatedly invalidated input caches')
   assert(ui._toolkitCookRootCache.item==live and ui._toolkitCookRootCache.root==inventory,
    'canonical root proof did not record exact item/container')
   live.container=floor;inventory.values={}
   assert(ui:getBaseItem()==live and ui._toolkitCookRootCache==nil and scans==2,
    'leaving root failed to clear proof or changed original getter/availability behavior')
   live.container=inventory;inventory.values={live}
   local again=ui:getInputList('Ingredient')
   assert(#again==1 and again[1].usableItems[1]==food and scans==3,
    'same exact object returning to root did not create one new cache generation')
   ui:getBaseItem();ui:getInputList('Ingredient')
   assert(scans==3 and ui.preCookItems==requests and ui.switchItems==switches,
    'repeated proof reads rescanned or discarded logical requests')
   end
  end
 end
 reset();enabled=savedEnabled
 print('PASS actual-source same-object/clone root generations recover cached unavailable/valid-empty-group UI exact food after root arrival in both settings')
end

-- Floor packets can leave the selected proxy's container nonnil while the
-- authoritative same-ID replica has already arrived in root. Execute the real
-- producer and native Lua start validator, without refreshing the panel first.
do
 local saved={enabled=enabled,base=panel.baseItem,source=panel.baseItemOriginalContainer,
  pendingId=panel.pendingBaseItemTransferId,deadline=panel.pendingBaseItemTransferUntil,pose=panel.baseItemOriginalWorldPose,
  contains=inventory.contains,consumed=consumed,result=recipe.getResultItem,groups=panel.inputGroupCache,groupValid=panel.inputGroupCacheValid}
 inventory.contains=function(self,target)for _,value in ipairs(self.values)do if value==target then return true end end;return false end
 recipe.getResultItem=function()return 'Pot'end
 local floor={class='ItemContainer',getType=function()return 'floor'end,getParent=function()end,getContainingItem=function()end,
  contains=function()return false end,getItems=function()return list({})end,getItemById=function()end}
 for _,queueMode in ipairs({true,false})do
  reset();enabled=queueMode;food.container=bag;panel.inputGroupCache=saved.groups
  local stale,live=item(floor,12),item(inventory,12)
  for _,value in ipairs({stale,live})do value.getFullType=function()return 'Base.Pot'end;value.getType=function()return 'Pot'end end
  inventory.values={live};panel.baseItem=stale;panel.baseItemOriginalContainer=floor
  panel.pendingBaseItemTransferId=12;panel.pendingBaseItemTransferUntil=6000
  local pickup,book=cook()
  assert(pickup.Type=='ISInventoryTransferAction'and pickup.item==food,'source did not queue ingredient pickup')
  pickup:perform();inventory.values={live,food}
  assert(food:getContainer()==inventory and stale:getContainer()==floor,'fixture did not reach post-pickup stale-floor state')
  local command=queue.queue[1];command:start()
  local add=queue.queue[2]
  if not add or add.Type~='ISAddItemInRecipe'then
   -- Diagnostic RED path: let the unchanged source exhaust its own retry window.
   -- No recipe effect is supplied by the fixture; only wall-clock/UI boundaries
   -- are observed, as in the existing source transfer-timeout regressions.
   assert(ISAddItemInRecipe:new(player,recipe,live,food):isValidStart(),'canonical root recipe was already unusable')
   local priorClock,priorHalo=getTimestampMs,HaloTextHelper
   local now,notices,retries=100,0,0
   getTimestampMs=function()return now end
   HaloTextHelper={addBadText=function()notices=notices+1 end}
   command:perform()
   while queue.queue[1]and queue.queue[1]~=book and retries<80 do
    local action=queue.queue[1];now=now+500;retries=retries+1
    action:start();action:perform()
   end
   getTimestampMs,HaloTextHelper=priorClock,priorHalo
   assert(notices==1 and consumed==saved.consumed and queue.queue[1]==book,
    'source retry failure did not stay bounded without applying recipe effects')
   error('stale-nonnull floor cache: ingredient reached root, native root recipe valid, source retried '..retries..' actions then NotAvailable='..notices..'; queue='..tostring(queueMode))
  end
  assert(add.baseItem==live and add.usedItem==food,'native evolved producer selected a substitute base or ingredient')
  assert(add:isValidStart(),'actual native Lua recipe start rejected canonical root base')
  assert(panel.baseItem==live and panel.recipe==nil and panel.baseItemOriginalContainer==floor
   and panel.pendingBaseItemTransferUntil==6000,'canonicalization changed source selection bookkeeping')
  command:perform();add:perform();add:complete()
  local post=queue.queue[1];assert(post.Type=='ISQueueActionsAction','source post-use command disappeared')
  post:start();post:perform()
  local back=advanceCookStepsUntil('ISInventoryTransferAction')
  assert(back.Type=='ISInventoryTransferAction'and back.item==food and back.destContainer==bag,'source leftover return changed')
  back:perform()
  advanceCookStepsUntil(book)
  assert(food:getContainer()==bag,'source sequence lost the returned ingredient')
  assert(consumed==saved.consumed+1,'source apply did not execute exactly once')
  consumed=saved.consumed
  reset();enabled=queueMode;panel.baseItem=live;panel.baseItemOriginalContainer=floor
  inventory.values={live}
  assert(not panel:queueBaseItemReturn(floor)and #queue.queue==0,
   'a floor container without a saved placement became a direct return destination')
  local total,adjacent,blocked=square.getTotalWeightOfItemsOnFloor,square.isAdjacentTo,square.isBlockedTo
  local traits,gloves=CharacterTrait,player.isWearingAwkwardGloves
  square.getTotalWeightOfItemsOnFloor=function()return 0 end
  square.isAdjacentTo=function()return true end
  square.isBlockedTo=function()return false end
  live.getActualWeight=live.getUnequippedWeight
  CharacterTrait={DEXTROUS='dex',ALL_THUMBS='thumbs'}
  player.isWearingAwkwardGloves=function()return false end
  panel.baseItemOriginalWorldPose={x=0,y=0,z=0,offX=.21,offY=.32,offZ=.43,rotZ=12,extended=true}
  assert(panel:queueBaseItemReturn(floor),'source placement rejected the canonical root pot')
  local returning=queue.queue[1]
  assert(returning.Type=='PJCK_ReturnPlacedItemAction'and returning.item==live and returning.sq==square
   and returning.xoffset==.21 and returning.yoffset==.32 and returning.zoffset==.43
   and returning.rotation==12 and returning.pjckExtendedPlacement,
   'source placement lost the canonical item or remembered pose')
  panel.baseItemOriginalWorldPose=saved.pose
  CharacterTrait,player.isWearingAwkwardGloves=traits,gloves
  square.getTotalWeightOfItemsOnFloor,square.isAdjacentTo,square.isBlockedTo=total,adjacent,blocked
 end
 reset();enabled=saved.enabled;food.container=bag;panel.baseItem=saved.base;panel.baseItemOriginalContainer=saved.source
 panel.pendingBaseItemTransferId,panel.pendingBaseItemTransferUntil=saved.pendingId,saved.deadline
 panel.inputGroupCache,panel.inputGroupCacheValid=saved.groups,saved.groupValid
 inventory.contains,recipe.getResultItem,consumed=saved.contains,saved.result,saved.consumed
 print('PASS actual-source stale-nonnull floor pot -> ingredient pickup -> same-ID root native apply/leftover/return producer in both settings')
end

-- The actual source refresh must keep a selected exact replica, not a wall-clock
-- grace period. Input containers/native bindings are fixture boundary state only.
do
 local savedClock,savedManager,savedContainers,savedActions=getTimestampMs,RecipeManager,ISInventoryPaneContextMenu.getContainers,player.getCharacterActions
 local savedGet,savedRootLookup,savedDead,savedContains=PJCK_Config.get,inventory.getItemById,player.isDead,inventory.contains
 inventory.contains=function(self,target)for _,value in ipairs(self.values)do if value==target then return true end end;return false end
 local now=6001;getTimestampMs=function()return now end
 local parent={class='IsoObject',getSquare=function()return square end,getObjectIndex=function()return 1 end}
 local source={class='ItemContainer',values={}}
 function source:getType()return 'stove'end
 function source:getContainingItem()end
 function source:getParent()return parent end
 function source:getSourceGrid()return square end
 function source:getItems()return list(self.values)end
 function source:contains(target)for _,value in ipairs(self.values)do if value==target then return true end end;return false end
 function source:getItemById(id)for _,value in ipairs(self.values)do if value:getID()==id then return value end end end
 parent.getContainerIndex=function(_,value)return value==source and 0 or -1 end
 parent.getContainerByIndex=function(_,index)return index==0 and source or nil end
 local containers=list({inventory,source})
 ISInventoryPaneContextMenu.getContainers=function()return containers end
 local recipe={};RecipeManager={getEvolvedRecipe=function()return list({recipe})end}
 local function setup(queueMode)
  reset();enabled=queueMode;now=6001;source.values={}
  local old,live=item(nil,600),item(inventory,600)
  local notifications={containers=0,base=0,recipe=0}
  local widget={onUpdateContainers=function()notifications.containers=notifications.containers+1 end,
   onUpdateBaseItem=function()notifications.base=notifications.base+1 end,onUpdateRecipe=function()notifications.recipe=notifications.recipe+1 end}
  local panel=setmetatable({player=player,baseItem=old,recipe=recipe,baseItemOriginalContainer=source,
   pendingBaseItemTransferId=600,pendingBaseItemTransferUntil=6000,pendingBaseItemReplacement=nil,
   ingredientsPanel=widget,seasoningsPanel=widget,preCookItems={},switchItems={},cachedAvailableItems={}},PJCK_EvoPanel)
  return panel,old,live,notifications
 end
 for _,queueMode in ipairs({true,false})do
  for _,preference in ipairs({'false','nil'})do
   local panel,old,live=setup(queueMode);old.container=source;inventory.values={live}
   local result
   if preference=='false'then result=panel:resolveCurrentBaseItem(false)else result=panel:resolveCurrentBaseItem()end
   assert(result==old and panel.baseItem==old,'nonpreferred resolver changed its original nonnil-cache semantics')
  end
  do
   local panel,old,live=setup(queueMode);old.container=source;inventory.values={live}
   assert(panel:resolveCurrentBaseItem(true)==live and panel.baseItemOriginalContainer==source
    and panel.recipe==recipe and panel.pendingBaseItemTransferUntil==6000,'preferred resolver lost exact root identity or source bookkeeping')
  end
  do
   local panel,old=setup(queueMode);old.container=nil;source.values={old}
   assert(panel:resolveCurrentBaseItem(true)==old,'original accessible-source resolver fallback disappeared')
  end
  do
   local panel,old=setup(queueMode)
   local dish=item(inventory,800);dish.getFullType=function()return 'Base.Result'end;inventory.values={dish}
   panel.pendingBaseItemReplacement={expectedId=800,expectedFullType='Base.Result',beforeIds={[600]=true},['until']=12000}
   assert(panel:resolveCurrentBaseItem(true)==dish and panel.baseItemOriginalContainer==source
    and panel.pendingBaseItemReplacement==nil,'original pending native replacement resolver changed')
  end
  do
   local panel,old,live=setup(queueMode);old.container=source;inventory.values={live}
   local callback=PJCK_EvoPanel.resolveCurrentBaseItem
   local calls=0;PJCK_EvoPanel.resolveCurrentBaseItem=function(self,...)calls=calls+1;return callback(self,...)end
   local result=panel:resolveCurrentBaseItem(true)
   PJCK_EvoPanel.resolveCurrentBaseItem=callback
   assert(calls==1 and result==old and panel.baseItem==old,'unreviewed late resolver wrapper obtained canonicalization')
  end
  for _,changed in ipairs({'getBaseItem','getInputList','invalidateInputCaches'})do
   local panel,old,live=setup(queueMode);old.container=source;inventory.values={live}
   panel.inputGroupCacheValid={Ingredient=true,Seasoning=true}
   panel._pjckFoodSafetySignature=panel:getFoodSafetyKnowledgeSignature()
   panel._pjckCompatRevision=PJCK_Compat and PJCK_Compat.getRevision and PJCK_Compat.getRevision()or 0
   local groups=panel.inputGroupCache
   local callback=PJCK_EvoPanel[changed]
   PJCK_EvoPanel[changed]=function(self,...)return callback(self,...)end
   assert(panel:getBaseItem()==old and #panel:getInputList('Ingredient')==0 and panel.baseItem==old
    and panel.inputGroupCache==groups,'unreviewed late UI callback obtained canonicalization: '..changed)
   PJCK_EvoPanel[changed]=callback
  end
  do
   local panel,old,live=setup(queueMode);panel.baseItem=live;inventory.values={live}
   panel:getBaseItem()
   local groups=panel.inputGroupCache
   local getInventory=player.getInventory
   local other={class='ItemContainer',values={live},getItemById=inventory.getItemById,contains=inventory.contains}
   player.getInventory=function()return other end;live.container=other
   local result=panel:getBaseItem()
   player.getInventory=getInventory;live.container=inventory
   assert(result==live and panel._toolkitCookRootCache.root==other and panel.inputGroupCache~=groups,
    'changing actual actor root failed to create a new canonical cache generation')
  end
  for _,timestamp in ipairs({6001,6000})do
   for _,staleRoot in ipairs({false,true})do
    local panel,old,live,notifications=setup(queueMode);now=timestamp
    old.container=staleRoot and inventory or nil;inventory.values={live}
    panel:setContainers(containers)
    assert(panel.baseItem==live and panel.recipe==recipe and panel.baseItemOriginalContainer==source,
     'same-ID/type direct-root replica was cleared at '..timestamp..' queue='..tostring(queueMode))
    assert(panel.pendingBaseItemTransferUntil==6000 and panel.cachedAvailableItems==nil and notifications.containers==2,
     'exact-root normalization changed deadline or skipped source refresh side effects')
    panel:setBaseItem(nil)
    assert(panel.baseItem==nil and panel.recipe==nil and panel.baseItemOriginalContainer==nil,'explicit user clear was suppressed')
   end
  end
  do
   local panel,old,live=setup(queueMode);inventory.values={live}
   local callback=PJCK_EvoPanel.setContainers
   local calls=0
   PJCK_EvoPanel.setContainers=function(self,...)calls=calls+1;return callback(self,...)end
   panel:setContainers(containers)
   PJCK_EvoPanel.setContainers=callback
   assert(calls==1 and panel.baseItem==nil,'unreviewed late class wrapper obtained exact-root normalization')
  end
  -- Original grace-period and visible-source behavior stays authoritative when
  -- no exact root replica is available; this is not a new retry scheduler.
  for _,timestamp in ipairs({6000,6001})do
   local panel,old=setup(queueMode);now=timestamp
   panel:setContainers(containers)
   assert((timestamp==6000 and panel.baseItem==old)or(timestamp==6001 and panel.baseItem==nil),
    'missing-root deadline behavior changed')
  end
  do
   local panel,old=setup(queueMode);old.container=source;source.values={old}
   panel:setContainers(containers)
   assert(panel.baseItem==old and panel.recipe==recipe,'visible source item was cleared at expiry')
  end
  for _,case in ipairs({'missing','wrong-id','wrong-type','wrong-container','nonmember','dead','unknown-panel','unknown-config','new-selection'})do
   local panel,old,live=setup(queueMode)
   if case=='wrong-id'then live.id=601;inventory.values={live}
   elseif case=='wrong-type'then live.getFullType=function()return 'Base.Foreign'end;inventory.values={live}
   elseif case=='wrong-container'then live.container=source;inventory.values={live}
   elseif case=='nonmember'then inventory.getItemById=function()return live end;inventory.values={}
   elseif case=='dead'then inventory.values={live};player.isDead=function()return true end
   elseif case=='unknown-panel'then inventory.values={live};panel.getRecipe=function()return recipe end
   elseif case=='unknown-config'then inventory.values={live};PJCK_Config.get=function()error('unreviewed config getter')end
   elseif case=='new-selection'then
    local replacement=item(inventory,700);inventory.values={live,replacement};panel.baseItem=replacement
   end
   local marker={item=old,root=source};panel._toolkitCookRootCache=marker
   if case~='new-selection'then
    old.container=source
    assert(panel:getBaseItem()==old and panel.baseItem==old,'unproven getter repaired cached proxy: '..case)
    if case=='dead'or case=='unknown-panel'or case=='unknown-config'then
     assert(panel._toolkitCookRootCache==marker,'untrusted/dead owner mutated root proof')
    else assert(panel._toolkitCookRootCache==nil,'missing/foreign exact root retained canonical proof: '..case)end
    assert(panel:resolveCurrentBaseItem(true)==old and panel.baseItem==old,'unproven resolver repaired cached proxy: '..case)
    old.container=nil
   else
    assert(panel:resolveCurrentBaseItem(true):getID()==700,'resolver resurrected previous selection')
   end
   panel:setContainers(containers)
   if case=='new-selection'then assert(panel.baseItem:getID()==700,'old pending replica replaced new user selection')
   else assert(panel.baseItem==nil,'missing/foreign/unreviewed base was resurrected: '..case)end
   PJCK_Config.get,inventory.getItemById,player.isDead=savedGet,savedRootLookup,savedDead
  end
  -- Pending native evolved-recipe replacement retains its original source resolver
  -- and takes precedence even if an old-type replica still exists in root.
  for _,oldStillPresent in ipairs({false,true})do
   local panel,old,live=setup(queueMode)
   local dish=item(inventory,800);dish.getFullType=function()return 'Base.Result'end
   inventory.values=oldStillPresent and {live,dish}or {dish}
   panel.pendingBaseItemReplacement={expectedId=800,expectedFullType='Base.Result',beforeIds={[600]=true},['until']=12000}
   panel:setContainers(containers)
   assert(panel.baseItem==dish and panel.recipe==recipe and panel.baseItemOriginalContainer==source
    and panel.pendingBaseItemReplacement==nil,'native recipe replacement/return bookkeeping changed')
  end
 end
 reset();getTimestampMs,RecipeManager,ISInventoryPaneContextMenu.getContainers,player.getCharacterActions=savedClock,savedManager,savedContainers,savedActions
 inventory.contains=savedContains
 print('PASS actual-source Cook exact root cache, expiry, explicit clear, replacement and unknown callback guards in both settings')
end




local pickup,book,first=cook()
pickup:perform();inventory.values={panel.baseItem,food}
command=queue.queue[1]; command:start()
local addRecipe=queue.queue[2]
assert(addRecipe.Type=='ISAddItemInRecipe' and definitions.inspect(addRecipe).items[food.id]
    and definitions.inspect(addRecipe).items[panel.baseItem.id], 'expanded native evolved action declares both inputs')
assert(addRecipe:isValidStart(),'source expansion satisfies the actual native evolved recipe start validation')
assert(definitions.inspect(addRecipe).cancelOperation==false and definitions.inspect(queue.queue[3]).cancelOperation==false,
    'apply plus its authoritative post-use cleanup is one protected phase')
local count=#queue.queue; command:start(); assert(#queue.queue==count,'a duplicate source command cannot consume again')
command:perform(); addRecipe:perform(); addRecipe:complete()
command=queue.queue[1]; assert(command.Type=='ISQueueActionsAction'); command:start(); command:perform()
local returnedIngredient=advanceCookStepsUntil('ISInventoryTransferAction')
assert(returnedIngredient.item==food and returnedIngredient.destContainer==bag)
returnedIngredient:perform();advanceCookStepsUntil(book)
assert(food.container==bag and consumed==2,'successful real ingredient sequence returns leftovers and consumes once')
reset(); food.container=bag; pickup,book=cook(); pickup.fixtureDelay=true; pickup:perform()
command=queue.queue[1]; command:start(); command:perform()
assert(queue.queue[1].Type=='PJCK_SequenceWaitAction' and queue.queue[2].Type=='ISQueueActionsAction'
    and queue.queue[#queue.queue]==book,'delayed ingredient transfer uses source wait/retry before tail')
wait=queue.queue[1]; operations.invalidate(wait.toolkitQueueOperation); wait:perform(); command=queue.queue[1]; command:start(); command:perform()
advanceCookStepsUntil(book)
assert(consumed==2,'cancelled delayed ingredient retry cannot consume or return future items')
reset(); food.container=inventory; inventory.values={food}; panel.baseItemOriginalContainer=bag; panel.baseItem=food
panel:returnBaseItemToOriginalContainer(); transfer=advanceCookStepsUntil('ISInventoryTransferAction'); unrelated=tail()
assert(definitions.inspect(transfer),'remembered base return callback has source ownership')
operations.invalidate(transfer.toolkitQueueOperation); transfer:perform()
assert(queue.queue[1]==unrelated and food.container==bag and consumed==2,'completed native return survives cancellation without late source effects')
do
    -- Use the selected source's real settings helpers and deferred finalizer, including
    -- replacement/return failures; these checks must not substitute callback bodies.
    local previousClock,previousHalo=getTimestampMs,HaloTextHelper
    local now,notices=100,0
    getTimestampMs=function() return now end
    HaloTextHelper={addBadText=function() notices=notices+1 end}
    assert(PJCK_Config.getBaseItemHandling()=='keep_inventory' and not PJCK_Config.shouldReturnBaseItemToSource(),
        'actual Project Cook config defaults to retaining the base in inventory')
    local foreign={class='ItemContainer',getParent=function() end,getType=function() return 'none' end,getContainingItem=function() end}
    local function settings(value)
        PJCK_Config.get().baseItemHandling=value
        assert(PJCK_Config.shouldReturnBaseItemToSource()==(value=='return_source'))
    end
    local function expand(action)
        assert(queue.queue[1]==action and action.Type=='ISQueueActionsAction')
        action:start()
        local size=#queue.queue
        action:start()
        assert(#queue.queue==size,'repeated source command start cannot duplicate a return or retry')
        action:perform()
    end
    local function finalizer(value,container)
        reset(); now,notices=100,0; settings('return_source')
        panel.baseItem=value or item(inventory,21000)
        inventory.values={panel.baseItem}
        panel.baseItemOriginalContainer=container or bag
        panel.pendingBaseItemReplacement=nil
        panel.inputGroupCache={Ingredient={none={usableItems={}}}}
        panel:addIngredients({{groupKey='none',panelType='Ingredient',recipeCompatible=true}},recipe,panel.baseItem)
        assert(#queue.queue==3,'return-source setting must append a dish return after ingredient cleanup')
        local first,final=queue.queue[1],queue.queue[3]
        local later=tail()
        expand(first)
        assert(queue.queue[1].Type=='PJCK_SequenceWaitAction')
        advanceCookStepsUntil(final)
        assert(queue.queue[2]==later)
        return final,later
    end
    local function waitRetry(later)
        assert(queue.queue[1].Type=='PJCK_SequenceWaitAction' and queue.queue[2].Type=='ISQueueActionsAction'
            and queue.queue[#queue.queue]==later,
            'a bounded return retry stays ahead of independent work')
        queue.queue[1]:perform()
        return queue.queue[1]
    end
    reset(); settings('return_source')
    panel.baseItem=item(inventory,21001); panel.baseItemOriginalContainer=bag
    inventory.values={panel.baseItem}
    assert(panel:queueBaseItemReturn(bag),'new public Project Cook return producer queues its transfer')
    local direct=queue.queue[1]
    assert(definitions.inspect(direct).deferred,'public return lost its checked source command')
    local config=PJCK_Config
    for _,name in ipairs({'get','getBaseItemHandling','shouldReturnBaseItemToSource','load','validate'}) do
        local callback=config[name]
        config[name]=function() error('unreviewed Project Cook setting helper') end
        assert(not definitions.inspect(direct),'changed Project Cook '..name..' helper rejects an existing source contract')
        config[name]=callback
        assert(definitions.inspect(direct),'restoring the exact setting helper restores the source contract')
    end
    PJCK_Config={}
    assert(not definitions.inspect(direct),'replaced Project Cook config table cannot inherit a source contract')
    PJCK_Config=config
    settings('keep_inventory')
    assert(definitions.inspect(direct),'ordinary settings data changes preserve source method identity')
    direct=advanceCookStepsUntil('ISInventoryTransferAction')
    assert(direct.destContainer==bag,'public return changed the exact destination')
    direct:perform()
    assert(panel.baseItem==direct.item and direct.item.container==bag,'native return completion keeps the returned base selected')

    local finish,later=finalizer()
    local base=panel.baseItem
    panel.baseItemOriginalContainer=foreign
    expand(finish)
    local returned=advanceCookStepsUntil('ISInventoryTransferAction')
    assert(returned.Type=='ISInventoryTransferAction' and returned.item==base and returned.destContainer==bag
        and definitions.inspect(returned),'automatic return uses the sequence-captured source and audited transfer')
    returned:perform()
    assert(base.container==bag and panel.baseItem==base and panel.baseItemOriginalContainer==bag and queue.queue[1]==later,
        'automatic return settles once, preserves selection and leaves independent work queued')
    for _,destination in ipairs({bag,foreign}) do
        finish,later=finalizer()
        panel.baseItem.container=destination
        expand(finish)
        assert(queue.queue[1].Type=='PJCK_SequenceWaitAction' and queue.queue[2]==later,
            'already returned and unexpected third-container bases produce no extra transfer')
        queue.queue[1]:perform()
        assert(queue.queue[1]==later and notices==0)
    end

    finish,later=finalizer()
    local stale=panel.baseItem
    stale.container=nil
    expand(finish); finish=waitRetry(later)
    local replacement=item(inventory,stale.id)
    inventory.values={replacement}
    expand(finish)
    returned=advanceCookStepsUntil('ISInventoryTransferAction')
    assert(returned.Type=='ISInventoryTransferAction' and returned.item==replacement and returned.destContainer==bag,
        'base return retry resolves the live inventory replacement instead of returning its stale proxy')
    returned:perform()
    assert(panel.baseItem==replacement and replacement.container==bag and stale.container==nil and queue.queue[1]==later,
        'replacement return preserves the authoritative inventory identity and source endpoint')

    finish,later=finalizer()
    panel.baseItem=nil
    for attempt=1,21 do
        expand(finish)
        if attempt<=20 then
            finish=waitRetry(later)
        else
            assert(queue.queue[1].Type=='PJCK_SequenceWaitAction' and queue.queue[2]==later and notices==1,
                'missing base stops after twenty retries with one sequence notice')
            queue.queue[1]:perform()
        end
    end
    assert(queue.queue[1]==later,'exhausted base return does not clear independent work')
    finish,later=finalizer(); panel.baseItem=nil
    expand(finish); finish=waitRetry(later); now=8101
    expand(finish)
    assert(queue.queue[1].Type=='PJCK_SequenceWaitAction' and queue.queue[2]==later and notices==1,
        'base return also expires at its eight-second deadline before the retry count')
    queue.queue[1]:perform()

    finish,later=finalizer(); panel.baseItem=nil
    expand(finish); finish=waitRetry(later)
    operations.invalidate(finish.toolkitQueueOperation)
    expand(finish)
    assert(queue.queue[1]==later and notices==0,'cancelled base-return retry cannot append another wait, return or notification')

    reset(); settings('keep_inventory'); panel.baseItem=item(inventory,21003); panel.baseItemOriginalContainer=bag
    panel.inputGroupCache={Ingredient={none={usableItems={}}}}
    panel:addIngredients({{groupKey='none',panelType='Ingredient',recipeCompatible=true}},recipe,panel.baseItem)
    assert(#queue.queue==2,'default keep-inventory adds ingredient cleanup without a dish return')

    -- Exercise the actual ingredient retry deadline independently of the return path.
    reset(); now,notices=100,0; food.container=bag; panel.baseItem=item(inventory,21004)
    panel.inputGroupCache={Ingredient={[group]={usableItems={food}}}}
    local delayed,reader=cook(); delayed.fixtureDelay=true; delayed:perform()
    local retry=queue.queue[1]
    expand(retry); retry=waitRetry(reader); now=5101
    expand(retry)
    assert(queue.queue[1].Type=='PJCK_SequenceWaitAction' and queue.queue[#queue.queue]==reader and notices==1,
        'ingredient retry expires at five seconds without consuming or clearing independent work')
    advanceCookStepsUntil(reader)
    assert(food.container==bag and consumed==2)
    reset(); now,notices=100,0; food.container=bag; panel.baseItem=item(inventory,21005)
    panel.inputGroupCache={Ingredient={[group]={usableItems={food}}}}
    delayed,reader=cook(); delayed.fixtureDelay=true; delayed:perform(); retry=queue.queue[1]
    for attempt=1,21 do
        expand(retry)
        if attempt<=20 then retry=waitRetry(reader)
        else
            assert(queue.queue[1].Type=='PJCK_SequenceWaitAction' and queue.queue[#queue.queue]==reader and notices==1,
                'ingredient retries also stop after twenty attempts with one notice')
            advanceCookStepsUntil(reader)
        end
    end
    assert(queue.queue[1]==reader and food.container==bag and consumed==2)
    settings('keep_inventory'); getTimestampMs,HaloTextHelper=previousClock,previousHalo
    reset()
end
bag.isExistYet,bag.isInCharacterInventory,bag.isItemAllowed,bag.hasRoomFor=nil,nil,nil,nil
local hooks={table.insert,ISTimedActionQueue.add,ISTimedActionQueue.addAfter,ISTimedActionQueue.queueActions,ISContextMenu.addOption}
local old=NEQ_Dresser.resolve; NEQ_Dresser.resolve=function() error('changed producer') end
assert(not pcall(function() NEQ_Dresser.wear(player,0,{}) end)); NEQ_Dresser.resolve=old
for i,value in ipairs({table.insert,ISTimedActionQueue.add,ISTimedActionQueue.addAfter,ISTimedActionQueue.queueActions,ISContextMenu.addOption}) do assert(value==hooks[i],'source hooks restore on error') end
-- Exact fixture native actions supply the same known-input contracts the native Policy installs.
local nativeTransferPerform=ISInventoryTransferAction.perform
local pinnedFloorHelper=ISInventoryTransferAction.getNotFullFloorSquare
local unknownInput,dynamicInput
local fixtureContractMethods={}
for _,class in ipairs({ISInventoryTransferAction,ISReadABook}) do
    fixtureContractMethods[class]={}
    for _,name in ipairs({'new','isValid','start','perform','stop','complete','getNotFullFloorSquare'}) do
        fixtureContractMethods[class][name]=class[name]
    end
end
definitions.registerBehavior('fixture.native-tidy-inputs',{types={'ISInventoryTransferAction','ISReadABook'},matches=function(action)
    local class=getmetatable(action); local methods=fixtureContractMethods[class]
    if not methods or action.perform~=methods.perform then return false end
    for name,callback in pairs(methods) do if class[name]~=callback then return false end end
    return true
end,inspect=function(action)
    local value=action.item
    local result={items=value and {[value:getID()]=true} or {},itemTypes=value and {[value:getFullType()]=true} or {},targets={},
        knownInputs=not unknownInput,dynamicInputs=dynamicInput and {['Base.Test']=true} or nil}
    PZSurvivorToolkit.ActionQueuePolicy.addContainerResources(result,action.srcContainer)
    PZSurvivorToolkit.ActionQueuePolicy.addContainerResources(result,action.destContainer)
    return result
end})
-- Disabling native merge boundaries cannot lend an older source record to another task.
do
    local previousRound,previousOnline,previousVehiclePart,previousRootExists=round,player.getOnlineID,inventory.getVehiclePart,inventory.isExistYet
    local actualPolicy,actualExecution,nativeControlEntries
    round=function(value)return value end
    player.getOnlineID=function()return 101 end
    inventory.getVehiclePart=function()end
    for _,retired in ipairs({false,true})do
        reset()
        local first,second=item(bag,27001),item(inventory,27002)
        local pickup=wash(first);pickup:perform()
        local washing=queue.queue[1];washing:perform();washing:complete()
        local action=queue.queue[1]
        assert(action.Type=='ISInventoryTransferAction' and not action.onCompleteFunc
            and compat.fixtureRegistries[1][action].id=='WashFix',
            'actual Wash callback must enqueue its own merge-compatible native return')
        local child=ISInventoryTransferAction:new(player,second,inventory,bag)
        child:setAllowMissingItems(true);ISTimedActionQueue.add(child)
        local token,destination=action.toolkitQueueOperation,child.destContainer
        assert(queue.queue[2]==child and action.item==first and child.item==second and token~=child.toolkitQueueOperation)
        for _,value in ipairs({action,child})do
            value.item.getWeight=function()return 0.05 end
            value.item.getUnequippedWeight=value.item.getWeight
            value.item.getIsCraftingConsumed=function()return false end
            value.queueList={{items={value.item},time=10,type=value.item:getFullType()}}
            value.maxTime,value.fixtureNativeGroup=10,true
        end
        assert(not action:canMergeAction(child),'enabled queue allowed merging different operations')
        enabled=false
        if retired then
            PZSurvivorToolkit.ActionQueue.updateOperationState(queue);compat.prune()
            assert(token.toolkitCancelled,'disabled queue must retire the original operation')
        end
        action:checkQueueList()
        if retired then
            assert(queue.queue[2]==child and child.item==second and #action.queueList[1].items==1,
                'a cancelled transfer absorbed independent work while draining')
        else
            assert(queue:indexOf(child)==-1 and next(child)==nil and action.queueList[1].items[2]==second
                and action.toolkitQueueOperation==token,'native merge lost the foreign member or executor token')
        end
        enabled=true
        if not retired then
            assert(not definitions.inspect(action),'mixed-owner Wash return retained its original edit contract')
        end
        local oldPolicy=PZSurvivorToolkit.ActionQueuePolicy
        local oldBulk=PZSurvivorToolkit.BulkActions
        PZSurvivorToolkit.BulkActions={isGuardedTransfer=function()return false end}
        if not actualPolicy then
            local entries,types={},{}
            for key,value in pairs(definitions.entries)do entries[key]=value end
            for key,values in pairs(definitions.behaviorTypes)do
                types[key]={};for i,value in ipairs(values)do types[key][i]=value end
            end
            local previousExecution=PZSurvivorToolkit.ActionQueueExecution
            actualExecution=assert(loadfile(ProjectRoot..'/PZSurvivorToolkit/42/media/lua/client/PZSurvivorToolkit/ActionQueueExecution.lua'))()
            assert(loadstring(read(NativeActionRoot..'/shared/RadioCom/ISRadioAction.lua'),
                '@'..NativeActionRoot..'/shared/RadioCom/ISRadioAction.lua'))()
            actualPolicy=assert(loadfile(ProjectRoot..'/PZSurvivorToolkit/42/media/lua/client/PZSurvivorToolkit/ActionQueuePolicy.lua'))()
            nativeControlEntries={ISInventoryTransferAction=definitions.entries['native.ISInventoryTransferAction'],
                ISReadABook=definitions.entries['native.ISReadABook'],
                ISEquipWeaponAction=definitions.entries['native.ISEquipWeaponAction'],ISRadioAction=definitions.entries['native.ISRadioAction']}
            PZSurvivorToolkit.ActionQueueExecution=previousExecution
            -- Keep this fixture's deliberate native input contracts; exercise
            -- the real policy decisions without registering a second owner.
            for key in pairs(definitions.entries)do definitions.entries[key]=entries[key] end
            for key in pairs(definitions.behaviorTypes)do definitions.behaviorTypes[key]=types[key] end
        else PZSurvivorToolkit.ActionQueuePolicy=actualPolicy end
        action:begin();queue.current=action
        if not retired then
            assert(actualPolicy.cancelReason(queue,action) and actualPolicy.cancelOperationReason(queue,action),
                'actual Policy must deny cancellation through an old owner of a merged source return')
        end
        PZSurvivorToolkit.ActionQueuePolicy=oldPolicy;PZSurvivorToolkit.BulkActions=oldBulk
        for _,value in ipairs(queue.queue)do value:begin()end
        while queue.queue[1]do queue.queue[1]:perform()end
        tickTidy();tickTidy()
        assert(first.container==destination and second.container==destination,
            'native grouped Wash effects must finish after mixed ownership validation')
    end
    round,player.getOnlineID,inventory.getVehiclePart=previousRound,previousOnline,previousVehiclePart
    inventory.isExistYet=previousRootExists
end
do
    reset();local transfer=wash(item(bag,141))
    assert(select(2,definitions.inspect(transfer))=='compat.selected-chains',
        'unmigrated Wash transfer escaped its existing completion producer')
end
-- Shared native completion owns reviewed laundering effects and child order; fallback stays available.
do
 local lifecycle=PZSurvivorToolkit.ActionQueueLifecycle
 local client,actions,completed=isClient,player.getCharacterActions,queue.onCompleted
 local callbacks=0
 queue.onCompleted=function(self,action)
  if lifecycle.current(player)==action then
   assert(not operations.deferCompletion(self,action),'Wash clothing acquired the legacy completion scope inside shared lifecycle')
   callbacks=callbacks+1
  end
  return completed(self,action)
 end
 local function boundary(action,mp)
  local removed=false;action.action={};queue.current=action
  player.getCharacterActions=function()return list(removed and{}or{action.action})end
  assert(lifecycle.begin(action,'perform'))
  action:perform();lifecycle.finish(action,'perform',true)
  assert(queue.current==action and lifecycle.flush(queue)=='waiting','Wash advanced before its native removal/complete')
  if not mp then
   assert(lifecycle.begin(action,'complete'));action:complete();lifecycle.finish(action,'complete',true)
   assert(lifecycle.flush(queue)=='waiting','SP Wash ignored native removal')
  end
  removed=true
  assert(lifecycle.flush(queue)=='completed'and lifecycle.flush(queue)==nil,'Wash completion did not advance exactly once')
 end
 for _,mp in ipairs({false,true})do
  reset();isClient=function()return mp end
  local value=item(bag,28100);value.class='Clothing'
  local pickup=wash(value);local later=tail();local before=consumed
  assert(select(2,definitions.inspect(pickup))=='compat.wash-clothing','real garment selected the legacy producer')
  boundary(pickup,mp)
  local laundering,returning=queue.queue[1],queue.queue[2]
  assert(laundering.Type=='ISWashClothing'and returning.Type=='ISInventoryTransferAction'and queue.queue[3]==later,
   'native pickup continuation lost wash/return/independent tail order')
  boundary(laundering,mp)
  if mp then laundering:complete()end -- authoritative completion is separately delivered in MP
  assert(consumed==before+1,'laundering did not call its original native completion once')
  boundary(returning,mp)
  assert(value.container==bag and queue.queue[1]==later,'native same-ID return or independent tail was lost')
  pickup.onCompleteFunc(unpack(pickup.onCompleteArgs))
  assert(#queue.queue==1 and consumed==before+1,'late native pickup completion replayed washing')
 end
 assert(callbacks==6,'shared laundering fixture missed a native pickup/wash/return path')
 queue.onCompleted,player.getCharacterActions,isClient=completed,actions,client
 reset()
 print('PASS Wash clothing shared native SP/MP boundary, original once-only effect and same-ID return before independent tail')
end

-- A real reviewed late constructor install must not silently turn laundering back into untracked native work.
do
 local saved={owner=SaucedCarts,client=isClient,events=Events,carts=PZSurvivorToolkit.ActionQueueCarts,
  new=ISInventoryTransferAction.new,perform=ISInventoryTransferAction.perform,transferItem=ISInventoryTransferAction.transferItem,
  start=ISInventoryTransferAction.start,latest=lateCartProof.latest,enabled=lateCartProof.enabled,
  checker=lateCartProof.isTransferConstructor,consumed=consumed}
 local hooks={}
 Events=setmetatable({},{__index=function(owner,name)local event={Add=function(callback)hooks[#hooks+1]=callback end};rawset(owner,name,event);return event end})
 SaucedCarts={safeIsCart=function()return false end,log=function()end,debug=function()end,error=function(message)error(message)end}
 isClient=function()return false end
 local source=read(NativeWishlistWorkshopRoot..'/3651954650/mods/SaucedCarts/42/media/lua/shared/SaucedCarts/CartTransferInterceptor.lua')
 assert(loadstring(source,'@SaucedCarts/CartTransferInterceptor.lua'))()
 local installed=ISInventoryTransferAction.new
 assert(installed~=saved.new and SaucedCarts.CartTransferInterceptor.isInstalled()
  and getFilenameOfClosure(installed):match('CartTransferInterceptor%.lua$'),'actual upstream late transfer constructor did not install')
 Events=saved.events
 local approved={new=installed,perform=saved.perform,transferItem=saved.transferItem}
 lateCartProof.constructors[saved.new],lateCartProof.constructors[installed]=true,true
 local function install()
  PZSurvivorToolkit.ActionQueueCarts=lateCartProof;lateCartProof.enabled=true;lateCartProof.isTransferConstructor=saved.checker
  lateCartProof.latest=approved
  ISInventoryTransferAction.new,ISInventoryTransferAction.perform,ISInventoryTransferAction.transferItem=installed,saved.perform,saved.transferItem
  ISInventoryTransferAction.start=saved.start
 end
 for _,mode in ipairs({'enabled','disabled','revoked','foreign-new','foreign-perform','foreign-start','foreign-api','foreign-owner'})do
  install();reset()
  if mode=='disabled'then enabled=false
  elseif mode=='revoked'then lateCartProof.enabled=false
  elseif mode=='foreign-new'then ISInventoryTransferAction.new=function(...)return installed(...)end
  elseif mode=='foreign-perform'then ISInventoryTransferAction.perform=function(...)return saved.perform(...)end
  elseif mode=='foreign-start'then ISInventoryTransferAction.start=function()end
  elseif mode=='foreign-api'then lateCartProof.isTransferConstructor=function()return true end
  elseif mode=='foreign-owner'then PZSurvivorToolkit.ActionQueueCarts={isTransfer=saved.carts.isTransfer,isReturn=saved.carts.isReturn}end
  local value=item(bag,28201);value.class='Clothing'
  local pickup=wash(value);local later=tail()
  if mode=='enabled'then
   assert(select(2,definitions.inspect(pickup))=='compat.wash-clothing','real approved late constructor lost Wash pickup adoption')
   pickup:perform()
   local laundering,returning=queue.queue[1],queue.queue[2]
   assert(select(2,definitions.inspect(laundering))=='compat.wash-clothing'
    and select(2,definitions.inspect(returning))=='compat.wash-clothing'and queue.queue[3]==later,
    'real late constructor lost audited wash/return callback propagation')
   laundering:perform();laundering:complete();returning:perform()
   assert(value.container==bag and queue.queue[1]==later,'approved late install changed original native return or tail')
  else
   assert(select(2,definitions.inspect(pickup))~='compat.wash-clothing','unknown late binding gained laundering permission: '..mode)
   if mode=='disabled'then
    pickup:perform();local laundering,returning=queue.queue[1],queue.queue[2]
    laundering:perform();laundering:complete();returning:perform()
    assert(value.container==bag and queue.queue[1]==later,'disabled late-install fallback lost native effects/return')
   end
  end
 end
 install();reset()
 local value=item(bag,28202);value.class='Clothing';local pickup=wash(value);local later=tail()
 assert(definitions.inspect(pickup),'positive late-install proof missing before helper mutation')
 ISInventoryTransferAction.start=function()end
 assert(not definitions.inspect(pickup),'late foreign helper retained existing Wash proof')
 pickup:perform();assert(queue.queue[1]==later,'invalidated late binding revived an audited continuation')
 ISInventoryTransferAction.new,ISInventoryTransferAction.perform,ISInventoryTransferAction.transferItem,ISInventoryTransferAction.start=saved.new,saved.perform,saved.transferItem,saved.start
 lateCartProof.latest,lateCartProof.enabled,lateCartProof.isTransferConstructor=saved.latest,saved.enabled,saved.checker
 PZSurvivorToolkit.ActionQueueCarts,SaucedCarts,isClient,Events=saved.carts,saved.owner,saved.client,saved.events
 consumed=saved.consumed;reset()
 print('PASS actual reviewed late transfer installer retains Wash adoption/native fallback and rejects unknown bindings')
end

-- A changed source and an unknown preloaded owner cannot obtain a private baseline.
local oldOperations,oldDefinitions,oldCompat=PZSurvivorToolkit.ActionQueueOperations,PZSurvivorToolkit.ActionQueueDefinitions,PZSurvivorToolkit.ActionQueueCompat
local oldAdd,oldMods,oldReader,oldClass=ISTimedActionQueue.add,getActivatedMods,getModFileReader,NC_CraftActionPanel
PZSurvivorToolkit.ActionQueueOperations={registerProducer=function() end}
PZSurvivorToolkit.ActionQueueDefinitions={registerBehavior=function() end}
getActivatedMods=function() return {contains=function(_,id) return id=='Neat_Crafting' end} end
getModFileReader=function(id,path,...)
    local reader=oldReader(id,path,...); local readLine=reader.readLine; local first=true
    reader.readLine=function(...) local line=readLine(...); if first then first=false; return line..' -- changed' end; return line end
    return reader
end
NC_CraftActionPanel=nil
local refused=assert(loadfile(ProjectRoot..'/PZSurvivorToolkit/42/media/lua/client/PZSurvivorToolkit/ActionQueueCompat.lua'))()
assert(not refused.isInstalled('Neat_Crafting_Progressive') and not refused.isInstalled('Neat_Crafting') and NC_CraftActionPanel==nil,'unknown source version stays native')
getModFileReader=oldReader; NC_CraftActionPanel=oldClass
refused=assert(loadfile(ProjectRoot..'/PZSurvivorToolkit/42/media/lua/client/PZSurvivorToolkit/ActionQueueCompat.lua'))()
assert(not refused.isInstalled('Neat_Crafting_Progressive') and not refused.isInstalled('Neat_Crafting'),'preloaded owner is never adopted by first capture')
PZSurvivorToolkit.ActionQueueOperations,PZSurvivorToolkit.ActionQueueDefinitions,PZSurvivorToolkit.ActionQueueCompat=oldOperations,oldDefinitions,oldCompat
ISTimedActionQueue.add,getActivatedMods,getModFileReader=oldAdd,oldMods,oldReader
if NativeQuartermasterLuaRoot then
    local menuSource=read(NativeQuartermasterLuaRoot..'/client/LootSorter_CraftMenu.lua')
    local debugSource=read(NativeQuartermasterLuaRoot..'/shared/LootSorter_Debug.lua')
    local neatSource=read(NativeWishlistWorkshopRoot..'/'..paths.Neat_Crafting..'/media/lua/client/Neat_Crafting/NC_CraftActionPanel.lua')
    local previousRequire,previousEvents,previousOrigin=require,Events,getFilenameOfClosure
    local previousGetter=ISInventoryPaneContextMenu.getContainers
    local previousDebug,previousLootSorter=isDebugEnabled,LootSorter
    local previousNeat,previousAdapter=NC_CraftActionPanel,PZSurvivorToolkit.ActionQueueNeatCraft
    local function quartermasterNeat(change)
        local starts={}
        Events={OnTick={Add=function() end},OnGameStart={Add=function(callback)starts[#starts+1]=callback end}}
        getActivatedMods=function()return {contains=function(_,id)return id=='Neat_Crafting'or id=='Quartermaster'end}end
        getModFileReader=oldReader
        getFilenameOfClosure=previousOrigin
        require=function(module)
            if module=='Neat_Crafting/NC_CraftActionPanel'then return assert(loadstring(neatSource,'@NC_CraftActionPanel.lua'))()end
            if module=='LootSorter_CraftMenu'then return assert(loadstring(menuSource,'@LootSorter_CraftMenu.lua'))()end
            return previousRequire(module)
        end
        isDebugEnabled=function()return false end
        LootSorter=nil;assert(loadstring(debugSource,'@LootSorter_Debug.lua'))()
        ISInventoryPaneContextMenu.getContainers=previousGetter
        NC_CraftActionPanel=nil
        if change=='preloaded'then require('Neat_Crafting/NC_CraftActionPanel')end
        PZSurvivorToolkit.ActionQueueOperations={registerProducer=function()end}
        PZSurvivorToolkit.ActionQueueDefinitions={registerBehavior=function()end}
        local selected=assert(loadfile(ProjectRoot..'/PZSurvivorToolkit/42/media/lua/client/PZSurvivorToolkit/ActionQueueCompat.lua'))()
        local class=assert(NC_CraftActionPanel)
        if #starts==0 then require('LootSorter_CraftMenu')end -- An unverified auto-loaded module still installs its native hooks.
        if change=='early-callback'then class.onHandcraftActionComplete=function()end
        elseif change=='early-helper'then class.refreshAfterCraftBatch=function()end end
        local before={}
        for name,callback in pairs(class)do before[name]=callback end
        for _,callback in ipairs(starts)do callback()end
        assert(class.prerender~=before.prerender and class.onCraftButtonClick~=before.onCraftButtonClick,
            'actual Quartermaster installer must replace both Neat UI methods')
        if not change then
            for name,callback in pairs(before)do
                assert(name=='prerender'or name=='onCraftButtonClick'or class[name]==callback,
                    'actual Quartermaster installer changed a Neat callback/helper: '..name)
            end
        end
        if change=='late-callback'then class.onHandcraftActionComplete=function()end
        elseif change=='late-helper'then class.refreshAfterCraftBatch=function()end end
        local target=setmetatable({},class)
        ISXuiSkin.RegisterXuiSkinFunctions(target,false)
        local action={onStartFunc=target.onHandcraftActionStart,onCompleteFunc=target.onHandcraftActionComplete,
            onCancelFunc=target.onHandcraftActionCancelled}
        assert(not selected.isCraftOwner('NC_CraftActionPanel',target,action),
            'Quartermaster must not grant generic handcraft edits')
        assert(selected.isInstalled('Neat_Crafting_Progressive')==(change~='preloaded'))
        assert(neatReturnVisible(target)==(change==nil),
            'Quartermaster Neat hooks must retain source/callback/helper guards: '..tostring(change))
    end
    quartermasterNeat()
    for _,change in ipairs({'early-callback','early-helper','late-callback','late-helper','preloaded'})do
        quartermasterNeat(change)
    end
    require,Events,getFilenameOfClosure=previousRequire,previousEvents,previousOrigin
    isDebugEnabled,LootSorter,NC_CraftActionPanel=previousDebug,previousLootSorter,previousNeat
    PZSurvivorToolkit.ActionQueueNeatCraft=previousAdapter
    ISInventoryPaneContextMenu.getContainers=previousGetter
    PZSurvivorToolkit.ActionQueueOperations,PZSurvivorToolkit.ActionQueueDefinitions,PZSurvivorToolkit.ActionQueueCompat=oldOperations,oldDefinitions,oldCompat
    ISTimedActionQueue.add,getActivatedMods,getModFileReader=oldAdd,oldMods,oldReader
end
do
    -- A changed cooking panel and recipe modifiers retain their source refusal guards.
    local previousRequire,previousReader,previousMods=require,getModFileReader,getActivatedMods
    local previousPolicy=PZSurvivorToolkit.ActionQueuePolicy
    local previousOperations,previousDefinitions,previousCompat=PZSurvivorToolkit.ActionQueueOperations,PZSurvivorToolkit.ActionQueueDefinitions,PZSurvivorToolkit.ActionQueueCompat
    local previousAdd,previousAfter,previousToQueue=ISTimedActionQueue.add,ISTimedActionQueue.addAfter,ISTimedActionQueue.addToQueue
    local previousRecipe,previousHandcraft,previousFrozen=ISAddItemInRecipe,ISHandcraftAction,PJCK_FrozenCooking
    local previousPanel=PJCK_CraftActionPanel
    local modulePaths={
        ['Project_Cook/PJCK_FrozenCooking']='shared/Project_Cook/PJCK_FrozenCooking.lua',
        ['Project_Cook/EvolvedRecipePanel/OverrideFoodRelatedAction']='client/Project_Cook/EvolvedRecipePanel/OverrideFoodRelatedAction.lua',
    }
    local panelPath='media/lua/client/Project_Cook/EvolvedRecipePanel/PJCK_EvoPanel.lua'
    local function clone(class)
        local result={};for name,value in pairs(class)do result[name]=value end
        return setmetatable(result,getmetatable(class))
    end
    local function cookingHooks(changed)
        ISAddItemInRecipe,ISHandcraftAction=clone(previousRecipe),clone(previousHandcraft)
        PJCK_FrozenCooking,PJCK_CraftActionPanel=nil,nil
        local loadedHooks={}
        local isolatedTransfers={observeTransfers=function()end}
        getActivatedMods=function()return {contains=function(_,id)return id=='Project_Cook'end}end
        getModFileReader=function(id,path,...)
            local reader=previousReader(id,path,...)
            if id=='Project_Cook'and(path==panelPath or path=='media/lua/'..tostring(changed))then
                local readLine=reader.readLine;local first=true
                reader.readLine=function(...)
                    local line=readLine(...)
                    if first then first=false;return line..' -- changed source'end
                    return line
                end
            end
            return reader
        end
        require=function(module)
            if module=='PZSurvivorToolkit/ActionQueueTransfers'then return isolatedTransfers end
            local path=modulePaths[module]
            if not path then return previousRequire(module)end
            if loadedHooks[module]then return loadedHooks[module]end
            local source=read(NativeWishlistWorkshopRoot..'/'..paths.Project_Cook..'/media/lua/'..path)
            if path==changed then source=source..'\n-- changed source'end
            local result=assert(loadstring(source,'@'..path))()
            loadedHooks[module]=result or true;return result
        end
        PZSurvivorToolkit.ActionQueuePolicy={}
        PZSurvivorToolkit.ActionQueueOperations={registerProducer=function()end}
        PZSurvivorToolkit.ActionQueueDefinitions={registerBehavior=function()end}
        local selected=assert(loadfile(ProjectRoot..'/PZSurvivorToolkit/42/media/lua/client/PZSurvivorToolkit/ActionQueueCompat.lua'))()
        assert(not selected.isInstalled('Project_Cook')and PJCK_CraftActionPanel==nil,
            'changed EvoPanel must not enable the cooking adapter')
        if changed then
            assert(not selected.verifySources('Project_Cook',{{changed,changed:find('FrozenCooking',1,true)and 3756381974 or 3165618111}}),
                'changed recipe modifier source must remain unapproved')
            for module,path in pairs(modulePaths)do if path==changed then assert(not loadedHooks[module],'unapproved modifier was eagerly loaded')end end
        end
        for module in pairs(modulePaths)do require(module)end
    end
    cookingHooks()
    for _,path in pairs(modulePaths)do cookingHooks(path)end
    require,getModFileReader,getActivatedMods=previousRequire,previousReader,previousMods
    ISAddItemInRecipe,ISHandcraftAction,PJCK_FrozenCooking,PJCK_CraftActionPanel=previousRecipe,previousHandcraft,previousFrozen,previousPanel
    PZSurvivorToolkit.ActionQueuePolicy=previousPolicy
    PZSurvivorToolkit.ActionQueueOperations,PZSurvivorToolkit.ActionQueueDefinitions,PZSurvivorToolkit.ActionQueueCompat=previousOperations,previousDefinitions,previousCompat
    ISTimedActionQueue.add,ISTimedActionQueue.addAfter,ISTimedActionQueue.addToQueue=previousAdd,previousAfter,previousToQueue
end
-- An unknown refresh introduced during fresh source loading must remain native;
-- file checksum approval does not bless a callback installed by another loader.
do
 local saved={require=require,mods=getActivatedMods,operations=PZSurvivorToolkit.ActionQueueOperations,
  definitions=PZSurvivorToolkit.ActionQueueDefinitions,compat=PZSurvivorToolkit.ActionQueueCompat,
  panel=PJCK_EvoPanel,craft=PJCK_CraftActionPanel,add=ISTimedActionQueue.add,
  after=ISTimedActionQueue.addAfter,toQueue=ISTimedActionQueue.addToQueue,checkQueue=ISInventoryTransferAction.checkQueueList,
  post=PJCK_postIngredientUse,process=PJCK_processIngredientEntry}
 local injected,expected
 for _,changed in ipairs({'setContainers','resolveCurrentBaseItem','getBaseItem','getInputList','invalidateInputCaches'})do
 getActivatedMods=function()return {contains=function(_,id)return id=='Project_Cook'end}end
 require=function(module)
  if module=='Project_Cook/HandCraftPanel/PJCK_CraftActionPanel'or module=='Project_Cook/EvolvedRecipePanel/PJCK_EvoPanel'then
   local path=NativeWishlistWorkshopRoot..'/'..paths.Project_Cook..'/media/lua/client/'..module..'.lua'
   local result=assert(loadstring(read(path),'@'..module..'.lua'))()
   if module=='Project_Cook/EvolvedRecipePanel/PJCK_EvoPanel'then
    local callback=PJCK_EvoPanel[changed]
    injected=function(self,...)return callback(self,...)end
    PJCK_EvoPanel[changed]=injected
    expected={}
    for _,name in ipairs({'setContainers','resolveCurrentBaseItem','getBaseItem','getInputList'})do expected[name]=PJCK_EvoPanel[name]end
   end
   return result
  end
  return saved.require(module)
 end
 PJCK_EvoPanel,PJCK_CraftActionPanel=nil,nil
 PZSurvivorToolkit.ActionQueueOperations={registerProducer=function()end}
 PZSurvivorToolkit.ActionQueueDefinitions={registerBehavior=function()end}
 local selected=assert(loadfile(ProjectRoot..'/PZSurvivorToolkit/42/media/lua/client/PZSurvivorToolkit/ActionQueueCompat.lua'))()
 assert(injected and not selected.isInstalled('Project_Cook') and selected.isInstalled('Project_Cook_Balance'),
  'unverified evolved callback must block that producer without disabling handcraft balance')
 for name,callback in pairs(expected)do assert(PJCK_EvoPanel[name]==callback,
  'unknown early '..changed..' obtained canonicalizer at '..name)end
 require,getActivatedMods=saved.require,saved.mods
 PZSurvivorToolkit.ActionQueueOperations,PZSurvivorToolkit.ActionQueueDefinitions,PZSurvivorToolkit.ActionQueueCompat=saved.operations,saved.definitions,saved.compat
 PJCK_EvoPanel,PJCK_CraftActionPanel=saved.panel,saved.craft
 ISTimedActionQueue.add,ISTimedActionQueue.addAfter,ISTimedActionQueue.addToQueue=saved.add,saved.after,saved.toQueue
 ISInventoryTransferAction.checkQueueList=saved.checkQueue
 PJCK_postIngredientUse,PJCK_processIngredientEntry=saved.post,saved.process
 end
 print('PASS unknown early Cook refresh/resolver/getter/input/invalidator callbacks remain outside shared canonicalizer')
end

-- Optional UI proof must never weaken the existing evolved/handcraft/return source proof.
do
 local saved={require=require,reader=getModFileReader,mods=getActivatedMods,events=Events,
  operations=PZSurvivorToolkit.ActionQueueOperations,definitions=PZSurvivorToolkit.ActionQueueDefinitions,
  compat=PZSurvivorToolkit.ActionQueueCompat,panel=PJCK_EvoPanel,craft=PJCK_CraftActionPanel,
  input=PJCK_InputPanel,info=PJCK_CookingInfo,add=ISTimedActionQueue.add,after=ISTimedActionQueue.addAfter,
  toQueue=ISTimedActionQueue.addToQueue,checkQueue=ISInventoryTransferAction.checkQueueList,
  post=PJCK_postIngredientUse,process=PJCK_processIngredientEntry}
 local modules={
  ['Project_Cook/HandCraftPanel/PJCK_CraftActionPanel']='client/Project_Cook/HandCraftPanel/PJCK_CraftActionPanel.lua',
  ['Project_Cook/EvolvedRecipePanel/PJCK_EvoPanel']='client/Project_Cook/EvolvedRecipePanel/PJCK_EvoPanel.lua',
  ['Project_Cook/EvolvedRecipePanel/PJCK_InputPanel']='client/Project_Cook/EvolvedRecipePanel/PJCK_InputPanel.lua',
  ['Project_Cook/EvolvedRecipePanel/PJCK_CookingInfo']='client/Project_Cook/EvolvedRecipePanel/PJCK_CookingInfo.lua',
 }
 for _,scenario in ipairs({'known','input-source','info-source','input-early','info-early','info-missing-water','input-extra'})do
  local loadedUi,original,expected={}
  local changed=scenario=='input-source'and 'media/lua/'..modules['Project_Cook/EvolvedRecipePanel/PJCK_InputPanel']
   or scenario=='info-source'and 'media/lua/'..modules['Project_Cook/EvolvedRecipePanel/PJCK_CookingInfo']
  getActivatedMods=function()return{contains=function(_,id)return id=='Project_Cook'end}end
  getModFileReader=function(id,path,...)
   local reader=saved.reader(id,path,...)
   if id=='Project_Cook'and path==changed then
    local readLine,first=reader.readLine,true
    reader.readLine=function(...)
     local line=readLine(...);if first then first=false;return line..' -- changed UI source'end;return line
    end
   end
   return reader
  end
  require=function(module)
   local path=modules[module]
   if not path then return saved.require(module)end
   if loadedUi[module]then return loadedUi[module]end
   local result=assert(loadstring(read(NativeWishlistWorkshopRoot..'/'..paths.Project_Cook..'/media/lua/'..path),'@'..module..'.lua'))()
   if module=='Project_Cook/EvolvedRecipePanel/PJCK_InputPanel'then
    original=PJCK_InputPanel.canAddItem
    if scenario=='input-early'then PJCK_InputPanel.canAddItem=function(self,...)return original(self,...)end
    elseif scenario=='input-extra'then PJCK_InputPanel.unreviewedHelper=function()end end
    expected=PJCK_InputPanel.canAddItem
   elseif module=='Project_Cook/EvolvedRecipePanel/PJCK_CookingInfo'then
    if scenario=='info-early'then
     local callback=PJCK_CookingInfo.isAddOneFirst
     PJCK_CookingInfo.isAddOneFirst=function(self,...)return callback(self,...)end
    elseif scenario=='info-missing-water'then PJCK_CookingInfo.isNeedWater=nil end
   end
   loadedUi[module]=result or true;return result
  end
  Events={OnTick={Add=function()end},OnGameStart={Add=function()end}}
  PJCK_EvoPanel,PJCK_CraftActionPanel,PJCK_InputPanel,PJCK_CookingInfo=nil,nil,nil,nil
  PZSurvivorToolkit.ActionQueueOperations={registerProducer=function()end}
  PZSurvivorToolkit.ActionQueueDefinitions={registerBehavior=function()end}
  local selected=assert(loadfile(ProjectRoot..'/PZSurvivorToolkit/42/media/lua/client/PZSurvivorToolkit/ActionQueueCompat.lua'))()
  assert(selected.isInstalled('Project_Cook'),'optional UI source disabled reviewed cooking core: '..scenario)
  assert(selected.isInstalled('Project_Cook_FirstAddition')==(scenario=='known'),'optional first-addition proof admitted unknown source: '..scenario)
  require('Project_Cook/EvolvedRecipePanel/PJCK_InputPanel')
  if scenario=='known'then assert(PJCK_InputPanel.canAddItem~=original,'known UI source was not adapted')
  else assert(PJCK_InputPanel.canAddItem==expected,'unknown UI callback was replaced: '..scenario)end
 end
 require,getModFileReader,getActivatedMods,Events=saved.require,saved.reader,saved.mods,saved.events
 PZSurvivorToolkit.ActionQueueOperations,PZSurvivorToolkit.ActionQueueDefinitions,PZSurvivorToolkit.ActionQueueCompat=saved.operations,saved.definitions,saved.compat
 PJCK_EvoPanel,PJCK_CraftActionPanel,PJCK_InputPanel,PJCK_CookingInfo=saved.panel,saved.craft,saved.input,saved.info
 ISTimedActionQueue.add,ISTimedActionQueue.addAfter,ISTimedActionQueue.addToQueue=saved.add,saved.after,saved.toQueue
 ISInventoryTransferAction.checkQueueList=saved.checkQueue
 PJCK_postIngredientUse,PJCK_processIngredientEntry=saved.post,saved.process
 print('PASS optional Cook first-addition source/early-closure guards retain original UI and reviewed cooking core')
end

print('Selected mod chain actual-source checks passed.')
-- The numbered Quartermaster entry loads Compat before Policy in the game.
-- Exercise both require-loaded and already-loaded shared repair startup orders.
for _,sharedPreload in ipairs({false,true})do
    local fixture=assert(loadfile(ProjectRoot..'/tests/support/action_queue_native.lua'))()
    for _,path in ipairs({'shared/TimedActions/ISTransferAction.lua','shared/TimedActions/ISEatFoodAction.lua',
        'shared/TimedActions/ISDrinkFluidAction.lua','shared/Fluids/ISFluidContainer.lua','shared/Fluids/ISFluidUtil.lua',
        'shared/Fluids/ISFluidEmptyAction.lua','shared/RadioCom/ISRadioAction.lua','client/TimedActions/WalkToTimedAction.lua',
        'shared/TimedActions/ISToggleStoveAction.lua'})do
        fixture.native(path)
    end
    local cartRoot=NativeWishlistWorkshopRoot..'/3651954650/mods/SaucedCarts/42'
    local modules={}
    local function input(source)
        local cursor=1
        return {close=function()end,readLine=function()
            if cursor>#source then return end
            local boundary=source:find('\n',cursor,true)or #source+1
            local line=source:sub(cursor,boundary-1);cursor=boundary+1;return line
        end}
    end
    getGameFilesInput=function(path)return input(read(NativeActionRoot..'/'..path:gsub('^media/lua/','')))end
    getModFileReader=function(id,path)
        if id=='PZSurvivorToolkit'then return input(read(ProjectRoot..'/PZSurvivorToolkit/42/'..path))end
        assert(id=='SaucedCarts')
        -- Keep unrelated cart transfer installation outside this startup boundary.
        if path~='media/lua/client/SaucedCarts/ConsumeWithCart.lua'and path~='media/lua/shared/SaucedCarts/Core.lua'then return end
        return input(read(cartRoot..'/'..path))
    end
    getFilenameOfClosure=NativeFilenameOfClosure or function(callback)return debug.getinfo(callback,'S').source end
    getDebug=function()return false end
    isClient,isServer=function()return false end,function()return false end
    getActivatedMods=function()return {contains=function(_,id)return id=='SaucedCarts'end}end
    SaucedCarts,LootSorter=nil,{}
    Fluid={Water={}};MoodleType={FOOD_EATEN=1};ItemTag={}
    local nativeEatStart,nativeDrinkStart=ISEatFoodAction.start,ISDrinkFluidAction.start
    Events.OnFillInventoryObjectContextMenu={Add=function()end}
    local policyLoads,consumeLoads=0,0
    local function shared(name)
        return assert(loadfile(ProjectRoot..'/PZSurvivorToolkit/42/media/lua/shared/'..name..'.lua'))()
    end
    local sharedModules={SourceProof=true,DrinkFluidAction=true,DrinkFluidCompletion=true,EmptyFluidAction=true,SetStoveStateAction=true}
    require=function(name)
        if modules[name]~=nil then return modules[name]end
        local suffix=name:match('^PZSurvivorToolkit/(.+)$')
        local result
        if suffix=='ActionQueuePolicy'then
            policyLoads=policyLoads+1
            assert(PZSurvivorToolkit.ActionQueuePolicy==nil and ISEatFoodAction.start==nativeEatStart
                and ISDrinkFluidAction.start==nativeDrinkStart,'early Compat must load Policy before either cart start changes')
            result=fixture.project(suffix)
            assert(result==PZSurvivorToolkit.ActionQueuePolicy and type(result.adoptConsumeStarts)=='function')
        elseif suffix=='Settings'then return PZSurvivorToolkit.Settings
        elseif suffix then
            if sharedModules[suffix]then result=shared(name)else result=fixture.project(suffix)end
        elseif name=='SaucedCarts/Core'then
            result=assert(loadfile(cartRoot..'/media/lua/shared/SaucedCarts/Core.lua'))()
        elseif name=='SaucedCarts/ConsumeWithCart'then
            consumeLoads=consumeLoads+1
            assert(policyLoads==1 and type(PZSurvivorToolkit.ActionQueuePolicy.adoptConsumeStarts)=='function',
                'actual cart producer must not load until real Policy and completion adapters are ready')
            local repair=assert(PZSurvivorToolkit.DrinkFluidCompletion)
            assert(repair.authorizes(ISDrinkFluidAction,'isValid',ISDrinkFluidAction.isValid),
                'completion repair must still own native starts when the producer is required')
            result=assert(loadfile(cartRoot..'/media/lua/client/SaucedCarts/ConsumeWithCart.lua'))()
        else return end
        modules[name]=result or true
        return result
    end
    if sharedPreload then
        local preloaded=require('PZSurvivorToolkit/DrinkFluidCompletion')
        assert(preloaded==PZSurvivorToolkit.DrinkFluidCompletion and PZSurvivorToolkit.ActionQueuePolicy==nil
            and preloaded.authorizes(ISDrinkFluidAction,'isValid',ISDrinkFluidAction.isValid),
            'shared completion must already be installed before any client Policy or compatibility code')
    end
    -- Operations and definitions are Compat's existing prerequisites, not Policy.
    require('PZSurvivorToolkit/ActionQueueOperations')
    require('PZSurvivorToolkit/ActionQueueDefinitions')
    assert(PZSurvivorToolkit.ActionQueuePolicy==nil,'regression must enter before Policy exists')
    local selected=require('PZSurvivorToolkit/ActionQueueCompat')
    assert(policyLoads==1 and consumeLoads==1 and selected.isInstalled('SaucedCarts'),
        'early Compat must install and adopt actual cart starts through lazy Policy loading')
    local repair=PZSurvivorToolkit.DrinkFluidCompletion
    assert(ISDrinkFluidAction.start~=nativeDrinkStart and ISEatFoodAction.start~=nativeEatStart
        and repair.authorizes(ISDrinkFluidAction,'isValid',ISDrinkFluidAction.isValid)
        and repair.authorizes(ISDrinkFluidAction,'updateEat',ISDrinkFluidAction.updateEat),
        'actual cart start adoption must leave both completion wrappers authorized')
    local player=fixture.player;player.class='IsoPlayer';player.isEquipped=function()return false end
    getClassSimpleName=function(value)return value.class end
    local priorInstanceof=instanceof
    instanceof=function(value,kind)return priorInstanceof(value,kind)or type(value)=='table'
        and kind=='InventoryItem'and value.class=='ComboItem'end
    local root={class='ItemContainer'};player.inventory=root
    root.getType=function()return 'none'end;root.isExistYet=function()return true end
    root.getAcceptItemFunction=function()end;root.getOnlyAcceptCategory=function()end
    root.getContainingItem=function()end;root.getParent=function()return player end
    local bottle={class='ComboItem',getID=function()return 917 end,getContainer=function()return root end,
        getWorldItem=function()end,getIsCraftingConsumed=function()return false end,getEquipParent=function()end,
        getAttachedSlot=function()return -1 end,getType=function()return 'WaterBottle'end,getFullType=function()return 'Base.WaterBottle'end,
        getEatType=function()return 'bottle'end}
    root.contains=function(_,item)return item==bottle end
    root.getItemById=function(_,id)return id==917 and bottle or nil end
    local properties={getThirstChange=function()return -.5 end}
    for _,name in ipairs({'getFatigueChange','getHungerChange','getStressChange','getUnhappyChange','getCalories','getCarbohydrates',
        'getLipids','getProteins','getAlcohol','getPoison','getFluReduction','getPainReduction','getEnduranceChange','getFoodSicknessChange'})do
        properties[name]=function()return 0 end
    end
    local fluid={class='FluidContainer',getOwner=function()return bottle end,getAmount=function()return 1 end,
        getCapacity=function()return 1 end,getFilledRatio=function()return 1 end,getCustomDrinkSound=function()return ''end,
        isPureFluid=function(_,kind)return kind==Fluid.Water end,isTainted=function()return false end,isPoisonous=function()return false end,
        getProperties=function()return properties end,isEmpty=function()return false end}
    bottle.getFluidContainer=function()return fluid end
    -- Load the actual controller after early compatibility, including its native
    -- begin/stop wrappers; unrelated target/UI integrations have separate suites.
    require('PZSurvivorToolkit/ActionQueueLabels')
    local selectedRequire=require
    require=function(name)
        if modules[name]~=nil then return modules[name]end
        if name=='PZSurvivorToolkit/ActionQueueLifecycle'or name=='PZSurvivorToolkit/ActionQueueAcknowledgements'then
            return selectedRequire(name)
        end
    end
    fixture.project('ActionQueue')
    require=selectedRequire
    local action=ISDrinkFluidAction:new(player,bottle,1)
    local adapters=PZSurvivorToolkit.ActionQueueItemEditAdapters
    local contract=assert(adapters.drink(action),'pending full drink must retain a complete edit contract after early actual cart adoption')
    assert(contract.complete and contract.resources[2].effects[1].set==0)
    local inspected=PZSurvivorToolkit.ActionQueuePolicy.inspect(action)
    assert(inspected and inspected.edit and inspected.edit.complete,
        'real Policy.inspect must retain the pending full-drink edit after later Queue begin/stop hooks')
    local owner=SaucedCarts;local original=owner.safeIsCart;owner.safeIsCart=function()return false end
    assert(not repair.authorizes(ISDrinkFluidAction,'isValid',ISDrinkFluidAction.isValid)and not adapters.drink(action),
        'actual early-entry helper guard must remain live for completion and pending edits')
    owner.safeIsCart=original
    assert(adapters.drink(action),'restoring the captured helper identity restores the pending native drink contract')
    print('Early Quartermaster Compat: sharedPreload='..tostring(sharedPreload)..', lazy real Policy, actual cart starts, live repair and pending drink inspection passed.')
end
if TestCoverage then TestCoverage('source-contract','passed')end
