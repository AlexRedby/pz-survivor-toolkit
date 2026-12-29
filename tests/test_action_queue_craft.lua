if not NativeActionRoot then
    if TestCoverage then TestCoverage('source-contract','skipped','Craft/repair native-contract checks skipped (pass --native-action-root media/lua).')end
    if TestCoverage then TestCoverage('neat-callbacks','skipped','Requires native crafting actions.')end
    return
end
require = function() end
local function derive(self, name)
    local class = {Type = name, derive = derive}; class.__index = class
    return setmetatable(class, {__index = self})
end
ISBaseObject = {derive = derive}
ISPanelJoypad = {derive = derive}
ISPanel = {derive = derive}
UIFont = {Small = 'Small'}
getTextManager = function() return {getFontHeight = function() return 12 end} end
instanceof = function(value, name) return value and value.class == name end
convertToPZNetTable = function(value) return value end
log = function() end
DebugType = {CraftLogic = 'CraftLogic'}
isClient = function() return false end
isServer = function() return false end
showDebugInfoInChat = function() end
getText = function(key) return key end
CharacterTrait = {ALL_THUMBS = 'AllThumbs'}
local function native(path) assert(loadfile(NativeActionRoot .. '/' .. path))() end
native('shared/TimedActions/ISBaseTimedAction.lua')
native('shared/TimedActions/ISFixAction.lua')
native('shared/TimedActions/ISCraftAction.lua')
native('shared/Entity/TimedActions/ISHandcraftAction.lua')
native('client/Entity/ISUI/CraftRecipe/ISWidgetHandCraftControl.lua')
local function read(path)
    if NativeReadText then return NativeReadText(path):gsub("\r", "") end
    local file = assert(io.open(path)); local text = file:read('*a'); file:close()
    return text:gsub('\r', '')
end
ISInventoryPaneContextMenu = {}
assert(loadstring(assert(read(NativeActionRoot .. '/client/ISUI/ISInventoryPaneContextMenu.lua')
    :match('(ISInventoryPaneContextMenu.OnNewCraftComplete = function.-\nend)'))))()
PZSurvivorToolkit = {}
local craft = assert(loadfile(ProjectRoot .. '/PZSurvivorToolkit/42/media/lua/client/PZSurvivorToolkit/ActionQueueCraft.lua'))()
local function list(...)
    local values = {...}
    return {class = 'List', size = function() return #values end, get = function(_, index) return values[index + 1] end}
end
local function item()
    return {class = 'InventoryItem', getName = function() return 'Item' end,
        setJobDelta = function(self, value) self.delta = value end}
end
local target, material, tool = item(), item(), item()
local player = {getInventory = function() return {} end, isTimedActionInstant = function() return false end,
    hasAwkwardHands = function() return false end, hasTrait = function() return false end, isWearingAwkwardGloves = function() return false end}
local recipe = {class = 'CraftRecipe', getTags = function() end, getTimedActionScript = function() return nil end,
    isCanWalk = function() return false end, getTime = function() return 10 end}
local automaticInputs = ISHandcraftAction:new(player, recipe, list(material), target, tool, false, list(material), target, 0.5, 0.25)
assert(automaticInputs.manualInputs == nil, 'native automatic false sentinel must become absent for Java queued-item accounting')
assert(automaticInputs.character == player and automaticInputs.craftRecipe == recipe and automaticInputs.isoObject == target
    and automaticInputs.craftBench == tool and automaticInputs.recipeItem == target
    and automaticInputs.variableInputRatio == 0.5 and automaticInputs.eatPercentage == 0.25,
    'normalizing automatic inputs preserves native constructor arguments and fields')
local manualSelection = {[0] = list(material)}
local manualInputs = ISHandcraftAction:new(player, recipe, {}, nil, nil, manualSelection)
assert(manualInputs.manualInputs == manualSelection, 'manual selected lists retain identity')
assert(ISHandcraftAction:new(player, recipe, {}, nil, nil, nil).manualInputs == nil, 'absent inputs remain absent')
local customCraft = ISHandcraftAction:derive('CustomCraft')
assert(customCraft:new(player, recipe, {}, nil, nil, false).manualInputs == false, 'unknown derived constructors retain native behavior')
local fixing = {getRequiredItems = function() return list(material, tool) end,
    getFixers = function() return list({}) end}
FixingManager = {getFixes = function() return list(fixing) end}
local fix = ISFixAction:new(player, target, 0, 0)
local legacyRecipe = {isCanBeDoneFromFloor = function() return false end,
    isStopOnWalk = function() return true end, isStopOnRun = function() return true end,
    getTimeToMake = function() return 10 end, getName = function() return 'Recipe' end}
local legacy = ISCraftAction:new(player, target, legacyRecipe, {}, {})
local function handcraft()
    return ISHandcraftAction:new(player, recipe, {}, nil, nil, {[0] = list(material, tool)}, list(material), tool)
end
assert(craft.supports(fix) and craft.supports(legacy) and craft.supports(handcraft()))
local items = {}
local known, output = craft.collectItems(fix, items)
assert(not known and output and items[target] and items[material] and items[tool],
    'repair cancellation keeps known overlaps, but completion reselects donors so reordering stays protected')
items = {}; known, output = craft.collectItems(handcraft(), items)
assert(known and output and items[material] and items[tool])
local automatic = handcraft(); automatic.items, automatic.manualInputs = nil, false
assert(craft.supports(automatic) and not craft.collectItems(automatic, {}))
assert(not craft.collectItems(legacy, {}))
local stops = {}
local logic = {class = 'HandcraftLogic', getPlayer = function() return player end,
    stopCraftAction = function(_, all) stops[#stops + 1] = all == true and true or 'one' end}
local function owner(class)
    return setmetatable({player = player, logic = logic, craftTimes = 2}, class)
end
local function withOwner(action, panel)
    action:setOnStart(panel.onHandcraftActionStart, panel)
    action:setOnComplete(panel.onHandcraftActionComplete, panel)
    action:setOnCancel(panel.onHandcraftActionCancelled, panel)
    return action
end
local panel = owner(ISWidgetHandCraftControl)
local a, b = withOwner(handcraft(), panel), withOwner(handcraft(), panel)
a.toolkitQueueOperation = {}; b.toolkitQueueOperation = a.toolkitQueueOperation
assert(craft.supports(a) and craft.callbacksSafe(a))
-- Late UI entry/layout wrappers do not alter the native callbacks of an already built action.
for _, name in ipairs({'createChildren', 'calculateLayout', 'prerender', 'onButtonClick', 'startHandcraft'}) do
    local original, calls = ISWidgetHandCraftControl[name], 0
    local wrapper = function(...) calls = calls + 1; return original(...) end
    ISWidgetHandCraftControl[name] = wrapper
    assert(craft.supports(a) and craft.callbacksSafe(a), 'native class UI wrapper closed callback permission: ' .. name)
    ISWidgetHandCraftControl[name] = original
    panel[name] = wrapper
    assert(craft.supports(a) and craft.callbacksSafe(a), 'native instance UI wrapper closed callback permission: ' .. name)
    panel[name] = nil
    assert(calls == 0, 'checking callback permission must not run UI entry/layout wrappers')
end
for _, name in ipairs({'setCraftQuantity', 'sanitizeCraftQuantity', 'triggerEvent',
        'onHandcraftActionStart', 'onHandcraftActionComplete', 'onHandcraftActionCancelled'}) do
    local original, calls = ISWidgetHandCraftControl[name], 0
    local replacement = function() calls = calls + 1 end
    ISWidgetHandCraftControl[name] = replacement
    assert(not craft.supports(a) and not craft.callbacksSafe(a), 'changed native class callback dependency was trusted: ' .. name)
    ISWidgetHandCraftControl[name] = original
    panel[name] = replacement
    assert(not craft.supports(a) and not craft.callbacksSafe(a), 'changed native instance callback dependency was trusted: ' .. name)
    panel[name] = nil
    assert(calls == 0 and craft.supports(a), 'callback dependency check ran replacement or failed to restore native owner')
end
panel.triggerEvent = function() error('unknown native owner event helper') end
assert(not craft.supports(a), 'native owner helper overrides also close callback permission')
panel.triggerEvent = nil
items = {}; assert(craft.collectItems(a, items) and items[panel])
assert(craft.cancelWaiting(a) and craft.cancelWaiting(b) and #stops == 1 and stops[1] == true)
assert(panel.craftTimes == nil, 'cancel one waiting batch owner once without running completion')
local context = handcraft(); context:setOnComplete(ISInventoryPaneContextMenu.OnNewCraftComplete, logic)
logic.current = context
function logic:getCraftActionTable() return self.current end
function logic:isCraftActionInProgress() return self.current ~= nil end
local stop = logic.stopCraftAction
function logic:stopCraftAction(all)
    self.current = nil
    stop(self, all)
end
local duplicate = handcraft()
duplicate:setOnComplete(ISInventoryPaneContextMenu.OnNewCraftComplete, logic)
assert(not craft.cancelWaiting(duplicate) and logic.current == context and #stops == 1,
    'a copied completion callback must not stop another action')
assert(craft.supports(context) and craft.cancelWaiting(context) and #stops == 2 and not logic.current)
assert(craft.cancelWaiting(context) and #stops == 2, 'repeated cleanup must be idempotent')
assert(not craft.cancelWaiting(duplicate) and #stops == 2, 'an idle owner has no action to cancel')
logic.current = duplicate
assert(not craft.cancelWaiting(context) and logic.current == duplicate and #stops == 2,
    'an old cancellation must not follow the owner to its next action')
logic.current = nil
local complete = ISInventoryPaneContextMenu.OnNewCraftComplete
ISInventoryPaneContextMenu.OnNewCraftComplete = function() end
context.onCompleteFunc = ISInventoryPaneContextMenu.OnNewCraftComplete
assert(not craft.supports(context))
ISInventoryPaneContextMenu.OnNewCraftComplete = complete
local unknown = handcraft(); unknown.onCompleteFunc = function() end
assert(not craft.supports(unknown) and not craft.cancelWaiting(unknown))
legacy.onCompleteFunc = function() error('legacy Craft All must never run') end
assert(not craft.supports(legacy))
local mismatched = withOwner(handcraft(), owner(ISWidgetHandCraftControl))
mismatched.onCompleteTarget = panel
assert(not craft.supports(mismatched))
local replaced = handcraft(); replaced.stop = function() end
assert(not craft.supports(replaced))
local derived = ISHandcraftAction:derive('ISHandcraftAction')
assert(not craft.supports(setmetatable(handcraft(), derived)), 'mod subclass spoofing native Type stays protected')
local active = handcraft(); active.action = {isStarted = function() return true end}
assert(craft.supports(active) and not craft.cancelWaiting(active))
local activePanel = owner(ISWidgetHandCraftControl)
active = withOwner(handcraft(), activePanel)
local activeTail = withOwner(handcraft(), activePanel)
active.toolkitQueueOperation = {}; activeTail.toolkitQueueOperation = active.toolkitQueueOperation
local beforeStop = #stops
assert(craft.nativeStopped(active) and #stops == beforeStop, 'marking native cleanup must not invoke callbacks')
local baseStop = ISBaseTimedAction.stop
ISBaseTimedAction.stop = function(value)
    assert(craft.nativeStopped(value) and #stops == beforeStop, 'native base stop precedes UI cancel/complete')
end
active:stop()
ISBaseTimedAction.stop = baseStop
assert(craft.cancelWaiting(activeTail) and #stops == beforeStop + 2 and activePanel.craftTimes == nil,
    'native stop invokes cancel and complete; waiting tails must not invoke cancel again')
context.onCompleteFunc = complete
assert(not craft.nativeStopped(context), 'context completion does not replace full waiting-owner cleanup')
local previousRequire, requireCalls = require, 0
require = function() requireCalls = requireCalls + 1; error('optional UI must not load') end
local otherPanel = owner({})
local unsupported = withOwner(handcraft(), otherPanel)
unsupported.onStartFunc, unsupported.onCompleteFunc, unsupported.onCancelFunc = function() end, function() end, function() end
assert(not craft.supports(unsupported) and not craft.supports(unsupported) and requireCalls == 0)
require = previousRequire
local badFix = ISFixAction:new(player, target, 0, 0)
badFix.fixing = {getRequiredItems = function() error('stale repair data') end}
assert(not craft.collectItems(badFix, {}))
local badInputs = handcraft(); badInputs.items, badInputs.manualInputs = {}, {[0] = {}}
assert(not craft.collectItems(badInputs, {}))
local reads = 0
badInputs.items = {size = function() reads = reads + 1; error('unknown list callback') end,
    get = function() reads = reads + 1; error('unknown list callback') end}
assert(not craft.collectItems(badInputs, {}) and reads == 0, 'unknown list methods must never execute during inspection')

-- The helper retains the actual native stop/completion paths; only the root queue owns tail preservation.
local resets = 0
local repairs = 0
FixingManager.fixItem = function() repairs = repairs + 1 end
ISTimedActionQueue = {getTimedActionQueue = function() return {resetQueue = function() resets = resets + 1 end} end}
player.setIsFarming = function() end
active = withOwner(handcraft(), owner(ISWidgetHandCraftControl))
active:stop()
fix:stop()
assert(resets == 2 and active.onCancelTarget.craftTimes == nil and target.delta == 0 and repairs == 0)
assert(fix:complete() and repairs == 1, 'native completion alone performs repair')
assert(craft.supports(active) and craft.supports(fix), 'native methods stay unchanged')

if NativeNeatCraftPanelSource then
    NC_CraftActionPanel = ISPanel:derive('NC_CraftActionPanel')
    NC_CraftActionPanel.onHandcraftActionStart = function() error('unverified start') end
    NC_CraftActionPanel.onHandcraftActionComplete = function() error('unverified complete') end
    NC_CraftActionPanel.onHandcraftActionCancelled = function() error('unverified cancel') end
    assert(not craft.supports(withOwner(handcraft(), owner(NC_CraftActionPanel))),
        'initial unknown mod-owner callbacks must not become a trusted first snapshot')
    NC_CraftActionPanel = nil
    assert(loadfile(ProjectRoot .. '/tests/support/action_queue_craft_owner.lua'))()
    local refreshes = 0
    local neat = owner(NC_CraftActionPanel)
    neat.HandCraftPanel = {updateContainers = function() refreshes = refreshes + 1 end}
    neat.queuedCraftActions = {}
    local first, second = withOwner(handcraft(), neat), withOwner(handcraft(), neat)
    first.toolkitQueueOperation = {}; second.toolkitQueueOperation = first.toolkitQueueOperation
    assert(not craft.supports(first) and not craft.cancelWaiting(first) and not craft.cancelWaiting(second))
    assert(refreshes == 0 and neat.craftTimes == 2 and neat.queuedCraftActions,
        'stock callbacks alone must not grant the generic editor Neat cancellation rights')
    neat.refreshAfterCraftBatch = function() error('unknown owner helper') end
    assert(not craft.supports(withOwner(handcraft(), neat)), 'instance helper replacement also closes permission')
    neat.refreshAfterCraftBatch = nil
    local old = NC_CraftActionPanel.onHandcraftActionCancelled
    NC_CraftActionPanel.onHandcraftActionCancelled = function() end
    assert(not craft.supports(withOwner(handcraft(), neat)))
    NC_CraftActionPanel.onHandcraftActionCancelled = old
    if TestCoverage then TestCoverage('neat-callbacks','passed')end
elseif TestCoverage then
    TestCoverage('neat-callbacks','skipped','Requires Neat Crafting sources.')
end

-- Inspect exact IDs and live quantities without executing the recipe.
do
    ResourceType, ItemType = {Item='Item'}, {CONTAINER='Container'}
    local function script(kind)
        return {class='Item',getFullName=function() return kind end,isItemType=function() return false end,
            getReplaceOnUse=function() end,getReplaceOnDeplete=function() end,
            getOnBreak=function() return kind=='Base.Plank' and 'OnBreak.Plank' end}
    end
    local function container()
        return {class='ItemContainer',items={},getItemById=function(self,id) return self.items[id] end}
    end
    local root,bag,floor=container(),container(),container()
    local plainScript={class='Item',isItemType=function() return false end,
        getReplaceOnUse=function() end,getReplaceOnDeplete=function() end,getOnBreak=function() end}
    local function supply(id)
        return {class='InventoryItem',uses=1,script=plainScript,kind=id==202 and 'Base.Hammer' or 'Base.Plank',
            getID=function() return id end,getFullType=function(self) return self.kind end,
            getScriptItem=function(self) return self.script end,getCurrentUses=function(self) return self.uses end}
    end
    local material,tool=supply(101),supply(202)
    local input={class='InputScript',getResourceType=function() return ResourceType.Item end,
        isAcceptsAnyItem=function() return false end,getConsumeFromItemScript=function() end,
        getPossibleInputItems=function() return list(script('Base.Plank')) end,
        getCreateToItemScript=function() end,isReplace=function() return false end,
        getIntAmount=function() return 1 end,isVariableAmount=function() return false end,
        isItemCount=function() return false end,getRelativeScale=function() return 1 end}
    local kept={};for key,value in pairs(input) do kept[key]=value end
    local output={class='OutputScript',getResourceType=function() return ResourceType.Item end,
        getCreateToItemScript=function() end,getPossibleResultItems=function() return list(script('Base.WoodenStick2')) end}
    local manualRecipe={class='CraftRecipe',getTags=function() end,getTimedActionScript=function() end,
        isCanWalk=function() return false end,getTime=function() return 30 end,
        getScriptLines=function() return list('craftRecipe QueueManual { inputs { item 1 Base.Plank, } }') end,
        getInputs=function() return list(input,kept) end,getOutputs=function() return list(output) end,
        getIndexForIO=function(_,value) return value==input and 0 or 2 end,
        getIOForIndex=function(_,index) return index==0 and input or index==2 and kept end}
    local actor=setmetatable({getInventory=function() return root end},{__index=player})
    local function manual()
        return ISHandcraftAction:new(actor,manualRecipe,list(root,bag,floor),nil,nil,
            {[0]=list(material),[2]=list(tool)},list(material,tool))
    end
    root.items[101],bag.items[202]=material,tool
    assert(not craft.canSkip(manual()),'available exact input in a native bag is not lost')
    root.items[101]=nil
    assert(not craft.futureResources(manual()),'native OnBreak still prevents resource prediction')
    assert(craft.canSkip(manual()),'lost pinned material must skip only its pre-native craft operation')
    local replacement=supply(101);root.items[101]=replacement
    assert(not craft.canSkip(manual()),'MP replacement object with the same ID remains available')
    root.items[101]=nil;floor.items[101]=replacement
    assert(not craft.canSkip(manual()),'available exact floor input is not lost')
    floor.items[101]=nil
    local candidate=manual();candidate.action={isStarted=function() return true end}
    assert(not craft.canSkip(candidate),'allocated native actions retain their native/server stop behavior')
    candidate=manual();candidate.craftStarted=true
    assert(not craft.canSkip(candidate),'started craft cannot be skipped from its stale inputs')
    candidate=manual();candidate.craftStarted=nil
    assert(not craft.canSkip(candidate),'unknown craft-start state cannot grant preservation')
    candidate=manual();candidate.manualInputs=false
    assert(not craft.canSkip(candidate),'automatic selection has no pinned input contract')
    assert(not craft.canSkip(fix),'repair actions keep their native selection behavior')
    candidate=manual();candidate.force=true
    assert(not craft.canSkip(candidate),'forced native crafting retains native behavior')
    local calls=0
    candidate=manual();candidate.onCompleteFunc=function() calls=calls+1 end
    assert(not craft.canSkip(candidate) and calls==0,'foreign callbacks are neither trusted nor executed')
    candidate=manual();candidate.manualInputs[99]=list(material)
    assert(not craft.canSkip(candidate),'extra unknown IO selection closes the contract')
    candidate=manual();candidate.manualInputs[2]=nil
    assert(not craft.canSkip(candidate),'partial manual IO selection closes the contract')
    candidate=manual();candidate.manualInputs[2]=list()
    assert(not craft.canSkip(candidate),'empty manual IO selection closes the contract')
    candidate=manual();candidate.manualInputs={}
    assert(not craft.canSkip(candidate),'empty manual selection closes the contract')
    candidate=manual();candidate.manualInputs[2]=list({})
    assert(not craft.canSkip(candidate),'non-item manual entries close the contract')
    candidate=manual();candidate.manualInputs[2]=list(supply('unknown'))
    assert(not craft.canSkip(candidate),'non-native IDs close the contract')
    candidate=manual();candidate.manualInputs[2]={size=function() calls=calls+1;return 1 end}
    assert(not craft.canSkip(candidate) and calls==0,'foreign list getters are never inspected')
    candidate=manual();candidate.containers=list(root,{getItemById=function() calls=calls+1 end})
    assert(not craft.canSkip(candidate) and calls==0,'foreign container getters are never inspected')
    candidate=manual();candidate.containers={size=function() calls=calls+1;return 1 end}
    assert(not craft.canSkip(candidate) and calls==0,'foreign container-list getters are never inspected')
    candidate=manual();candidate.containers=list()
    assert(not craft.canSkip(candidate),'empty declared-container list closes the contract')
    local amount=input.getIntAmount
    for _,value in ipairs({0,2}) do
        input.getIntAmount=function() return value end
        assert(not craft.canSkip(manual()),'optional or incomplete input selection closes the contract')
    end
    input.getIntAmount=amount
    input.isVariableAmount=function() return true end
    assert(not craft.canSkip(manual()),'variable input selection closes the contract')
    input.isVariableAmount=function() return false end
    local io=manualRecipe.getIOForIndex;manualRecipe.getIOForIndex=function() return kept end
    assert(not craft.canSkip(manual()),'mismatched IO index closes the contract')
    manualRecipe.getIOForIndex=io
    local lines=manualRecipe.getScriptLines
    manualRecipe.getScriptLines=function() return list('OnCreate = UnknownCallback') end
    assert(not craft.canSkip(manual()),'recipe callbacks close the existing safe recipe contract')
    manualRecipe.getScriptLines=lines
    candidate=manual();candidate.logic={canPerformCurrentRecipe=function() calls=calls+1;error('must not execute') end}
    assert(craft.canSkip(candidate) and calls==0,'missing-input inspection does not execute recipe logic')

    do
        local scripts=NativeActionRoot..'/../scripts/generated/'
        local sew=assert(read(scripts..'recipes/recipes_tailoring.txt'):match('craftRecipe SewHeadwrap%s*(%b{})'))
        local thread=assert(read(scripts..'items/drainable.txt'):match('item Thread%s*(%b{})'))
        local threadInput=assert(sew:match('item 2 tags%[base:thread;base:twine%],'))
        local burlapAmount=assert(tonumber(sew:match('item 5 %[Base.RippedSheets;(%d+):Base.BurlapPiece%]')))
        local usesPerSkein=assert(tonumber(thread:match('UseDelta%s*=%s*([%d.]+)')))
        assert(thread:find('ItemType = base:drainable',1,true) and thread:find('Tags = base:thread',1,true)
            and thread:find('ConsolidateOption = ContextMenu_Merge',1,true))
        native('shared/TimedActions/ISConsolidateDrainable.lua')

        local function inputCount(amount)
            local slot={};for key,value in pairs(input) do slot[key]=value end
            slot.getIntAmount=function() return amount end
            return slot
        end
        local needle,cloth,skeins=inputCount(1),inputCount(5),inputCount(tonumber(threadInput:match('item (%d+)')))
        local recipeInputs={needle,cloth,skeins}
        local sewRecipe=setmetatable({getScriptLines=function() return list(sew) end,
            getInputs=function() return list(unpack(recipeInputs)) end,
            getIndexForIO=function(_,slot)
                for index,value in ipairs(recipeInputs) do if value==slot then return index-1 end end
            end,getIOForIndex=function(_,index) return recipeInputs[index+1] end},{__index=manualRecipe})
        local function useable(id,kind)
            local value=supply(id);value.kind=kind;root.items[id]=value
            return value
        end
        local stitcher=useable(301,'Base.SewingNeedle')
        local pieces={}
        for id=302,306 do pieces[#pieces+1]=useable(id,'Base.RippedSheets') end
        local function skein(id)
            local value=useable(id,'Base.Thread')
            value.delta=usesPerSkein
            value.getCurrentUsesFloat=function(self) return self.delta end
            value.getCurrentUses=function(self) return math.floor(self.delta/usesPerSkein+.5) end
            value.setUsedDelta=function(self,delta) self.delta=delta end
            value.setJobDelta=function() end
            value.UseAndSync=function() root.items[id]=nil end
            return value
        end
        local from,into=skein(307),skein(308)
        local pending=ISHandcraftAction:new(actor,sewRecipe,list(root),nil,nil,
            {[0]=list(stitcher),[1]=list(unpack(pieces)),[2]=list(from,into)})
        assert(not craft.canSkip(pending),'two current thread uses satisfy the selected recipe')
        local consolidate=ISConsolidateDrainable:new(actor,from,into)
        consolidate.getJobDelta=function() return 1 end
        consolidate:update()
        assert(consolidate:complete() and not root.items[307] and into:getCurrentUses()==2)
        assert(not craft.canSkip(pending),'native consolidation leaves two live uses under one selected ID')
        into:setUsedDelta(usesPerSkein)
        assert(craft.canSkip(pending),'one live unscaled use is insufficient for the exact selection')

        into:setUsedDelta(2*usesPerSkein)
        root.items[302]=nil
        assert(craft.canSkip(pending),'an actually missing independent unscaled cloth input still prevents admission')
        for i=2,#pieces do pieces[i].kind='Base.BurlapPiece' end
        cloth.getRelativeScale=function(_,kind) return kind=='Base.BurlapPiece' and burlapAmount/5 or 1 end
        assert(not craft.canSkip(pending),'a deficit in scaled cloth cannot be proved by counting live IDs')
        for id=301,308 do root.items[id]=nil end
    end

    -- Native batch actions share the whole input pool after earlier members were consumed.
    ItemType.DRAINABLE,ItemType.FOOD='Drainable','Food'
    input.getRelativeScale=function() return 1 end;kept.getRelativeScale=input.getRelativeScale
    InputFlag={MayDegradeHeavy='MayDegradeHeavy',MayDegrade='MayDegrade',MayDegradeLight='MayDegradeLight',
        MayDegradeVeryLight='MayDegradeVeryLight',SharpnessCheck='SharpnessCheck'}
    input.isKeep=function() return false end;kept.isKeep=function() return true end
    input.hasFlag=function() return false end;kept.hasFlag=input.hasFlag
    manualRecipe.isSmithing=function() return false end
    local plain = craft.plainHandcraftResources(manualRecipe)
    assert(plain and plain.dynamicInputs['Base.Plank'] and plain.outputTypes['Base.WoodenStick2'],
        'waiting crossing may ignore unreachable OnBreak hooks on consumed and nondegrading kept inputs')
    kept.hasFlag=function(_,flag) return flag==InputFlag.MayDegrade end
    assert(not craft.plainHandcraftResources(manualRecipe),'waiting crossing must protect reachable kept-item break effects')
    kept.hasFlag=input.hasFlag
    do
        -- The engine keeps a bound carrier while consuming its nested fluid.
        ResourceType.Fluid = 'Fluid'
        local fluid = {getResourceType=function() return ResourceType.Fluid end,
            isVariableAmount=function() return false end, isApplyOnTick=function() return false end}
        local original = kept.getConsumeFromItemScript
        kept.getConsumeFromItemScript = function() return fluid end
        kept.isItemCount = function() return true end
        kept.isApplyOnTick = function() return false end
        local binding = {[kept]=fluid}
        assert(craft.plainHandcraftResources(manualRecipe, binding),
            'a bound stock kept carrier is compatible with waiting-only moves')
        assert(not craft.plainHandcraftResources(manualRecipe)
            and not craft.plainHandcraftResources(manualRecipe, {[input]=fluid}),
            'unbound or wrong-script fluid inputs remain unknown')
        kept.isKeep = function() return false end
        assert(not craft.plainHandcraftResources(manualRecipe, binding),
            'a destroying carrier stays outside waiting-only move')
        kept.isKeep = function() return true end
        fluid.isVariableAmount = function() return true end
        assert(not craft.plainHandcraftResources(manualRecipe, binding),
            'variable fluid use stays outside waiting-only move')
        kept.getConsumeFromItemScript = original
    end
    manualRecipe.getScriptLines=function() return list('OnCreate = UnknownCallback') end
    assert(not craft.plainHandcraftResources(manualRecipe),'waiting crossing must protect recipe callbacks')
    manualRecipe.getScriptLines=lines
    input.getAmount=function() return input:getIntAmount() end;kept.getAmount=function() return kept:getIntAmount() end
    local second,third=supply(102),supply(103)
    local ownerLogic={class='HandcraftLogic',getPlayer=function() return actor end,
        getCraftActionTable=function(self) return self.current end,
        stopCraftAction=function() calls=calls+1;error('inspection must not cancel the owner') end}
    local function pooled(class,...)
        local action=manual();action.manualInputs[0]=list(...)
        return withOwner(action,setmetatable({player=actor,logic=ownerLogic,craftTimes=1},class))
    end
    if NC_CraftActionPanel then
        root.items[101],root.items[102]=nil,nil
        assert(not craft.canSkip(pooled(NC_CraftActionPanel,material,second)),
            'missing pooled inputs cannot authorize generic skipping for a stock Neat action')
    end
    do
        local class=ISWidgetHandCraftControl
        root.items[101],root.items[102],root.items[103]=material,second,third
        local pool=pooled(class,material,second);local selected=pool.manualInputs[0]
        assert(not craft.canSkip(pool),'a verified UI pool with enough items must run normally')
        root.items[101]=nil
        assert(not craft.canSkip(pool),'one consumed pool member cannot abort the remaining craft')
        assert(pool.manualInputs[0]==selected and selected:size()==2 and selected:get(0)==material,
            'pool inspection must not reserve, split or rewrite native selections')
        root.items[102]=nil
        assert(craft.canSkip(pool),'an exhausted verified UI pool skips before native allocation')
        material.uses,second.uses=0,0
        assert(craft.canSkip(pool),'stale use counts of missing retained objects cannot invalidate physical absence')
        material.uses,second.uses=1,1
        root.items[102]=supply(102)
        assert(not craft.canSkip(pool),'same-ID MP replacement remains available in a pool')
        input.getIntAmount=function() return 2 end
        assert(not craft.canSkip(pooled(class,material,second,third)),'two of three selected IDs satisfy an amount of two')
        root.items[103]=nil
        assert(craft.canSkip(pooled(class,material,second,third)),'one remaining selected ID cannot satisfy an amount of two')
        bag.items[102]=root.items[102]
        assert(craft.canSkip(pooled(class,material,second,third)),'an ID visible in root and bag is counted only once')
        bag.items[102]=nil;floor.items[103]=supply(103)
        assert(not craft.canSkip(pooled(class,material,second,third)),'a second exact ID on the floor satisfies the pool')
        floor.items[103]=nil;root.items[102]=nil;input.getIntAmount=amount
        assert(not craft.canSkip(pooled(class,material,material)),'duplicate IDs do not prove a valid native input pool')
        assert(not craft.canSkip(pooled(class,material,supply(101))),'replacement proxies cannot duplicate a selected ID')
        candidate=pooled(class,material,second);candidate.action={}
        assert(not craft.canSkip(candidate),'allocated pooled actions retain the native lifecycle')
        candidate=pooled(class,material,second);candidate.craftStarted=true
        assert(not craft.canSkip(candidate),'a started pool cannot be skipped from stale selections')
        candidate=pooled(class,material,second);candidate.force=true
        assert(not craft.canSkip(candidate),'force does not opt into pooled skipping')
        candidate=pooled(class,material,second);candidate.manualInputs[2]=list()
        assert(not craft.canSkip(candidate),'empty keep selections do not become missing pool requirements')
        candidate=pooled(class,material,second);candidate.manualInputs[99]=list(tool)
        assert(not craft.canSkip(candidate),'unknown IO keys close pooled preservation')
        candidate=pooled(class,material,second);candidate.onCompleteFunc=function() calls=calls+1 end
        assert(not craft.canSkip(candidate),'foreign owner callbacks cannot opt into pooled skipping')
        root.items[102]=second;second.uses=2;input.getIntAmount=function() return 2 end
        assert(not craft.canSkip(pooled(class,material,second,third)),'one multi-use item cannot be undercounted as one pool unit')
        second.uses=1;input.getRelativeScale=function() return 0.5 end
        assert(not craft.canSkip(pooled(class,material,second,third)),'a physically present scaled item cannot be undercounted as one pool unit')
        input.getRelativeScale=kept.getRelativeScale
        local unsupported=supply(102);unsupported.uses=2;root.items[102]=unsupported
        assert(not craft.canSkip(pooled(class,material,second,third)),'MP replacement use counts are checked on the live object')
        unsupported.uses=1;unsupported.kind='Base.Saw'
        assert(not craft.canSkip(pooled(class,material,second,third)),'same-ID replacement of another item type closes pooled preservation')
        unsupported.kind=second.kind;unsupported.script={class='Item',getOnBreak=function() return 'UnknownEffect' end}
        assert(not craft.canSkip(pooled(class,material,second,third)),'same-ID replacement with unsupported script metadata closes pooled preservation')
        input.getIntAmount=amount;root.items[102]=nil
        input.getAmount=function() return 1.5 end
        assert(not craft.canSkip(pooled(class,material,second)),'fractional input amounts are not fixed item counts')
        input.getAmount=function() return input:getIntAmount() end
        for _,kind in ipairs({ItemType.DRAINABLE,ItemType.FOOD,ItemType.CONTAINER}) do
            plainScript.isItemType=function(_,value) return value==kind end
            assert(not craft.canSkip(pooled(class,material,second)),'partial or container inputs stay native')
        end
        plainScript.isItemType=function() return false end
        for _,method in ipairs({'getReplaceOnUse','getReplaceOnDeplete'}) do
            local previous=plainScript[method];plainScript[method]=function() return 'UnknownEffect' end
            assert(not craft.canSkip(pooled(class,material,second)),'replacement/break inputs stay native')
            plainScript[method]=previous
        end
        local onBreak=plainScript.getOnBreak;plainScript.getOnBreak=function() return 'UnknownBreakCallback' end
        assert(craft.canSkip(pooled(class,material,second)),
            'ordinary one-use consumption and nondegrading kept tools do not invoke break callbacks')
        for _,flag in pairs(InputFlag) do
            kept.hasFlag=function(_,value) return value==flag end
            assert(not craft.canSkip(pooled(class,material,second)),
                'a degrading kept tool with a break callback stays native')
        end
        kept.hasFlag=input.hasFlag;manualRecipe.isSmithing=function() return true end
        assert(not craft.canSkip(pooled(class,material,second)),'smithing break callbacks stay native')
        manualRecipe.isSmithing=function() return false end;plainScript.getOnBreak=onBreak
        local create=input.getCreateToItemScript;input.getCreateToItemScript=function() return {} end
        assert(not craft.canSkip(pooled(class,material,second)),'create-to-item inputs stay native')
        input.getCreateToItemScript=create;input.isReplace=function() return true end
        assert(not craft.canSkip(pooled(class,material,second)),'replace inputs stay native')
        input.isReplace=function() return false end;input.isVariableAmount=function() return true end
        assert(not craft.canSkip(pooled(class,material,second)),'variable amounts remain outside pooled preservation')
        input.isVariableAmount=function() return false end
        manualRecipe.getScriptLines=function() return list('OnCreate = UnknownCallback') end
        assert(not craft.canSkip(pooled(class,material,second)),'recipe callbacks still close pooled preservation')
        manualRecipe.getScriptLines=lines
        bag.items[202]=supply(999)
        assert(not craft.canSkip(pooled(class,material,second)),'an exhausted material pool cannot hide a later invalid tool lookup')
        bag.items[202]=tool
    end
    candidate=manual();candidate.manualInputs[0]=list(material,second)
    assert(not craft.canSkip(candidate),'ownerless actions retain the exact-selection contract')
    candidate:setOnComplete(ISInventoryPaneContextMenu.OnNewCraftComplete,ownerLogic)
    ownerLogic.current=candidate
    assert(craft.supports(candidate) and not craft.canSkip(candidate),'context logic retains its exact-selection contract')
    input.getIntAmount=function() return 2 end;candidate.manualInputs[0]=list(material,material)
    assert(craft.canSkip(candidate),'the legacy exact-list context predicate remains unchanged')
    input.getIntAmount=amount
    assert(calls==0,'pooled inspection never executes native UI cleanup or recipe callbacks')
end

print('Craft/repair native identities, callback ownership, waiting UI cleanup and input dependencies passed.')
if TestCoverage then TestCoverage('source-contract','passed')end
