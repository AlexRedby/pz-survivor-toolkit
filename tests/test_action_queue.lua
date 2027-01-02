-- Preserve the real editor lifecycle while controlling only the Host receipt.
local function withReceipt(ack, capture, state)
    local result = {}
    for key, value in pairs(ack) do result[key] = value end
    result.capture, result.state = capture, state
    return result
end
local function hasEntry(value)
    for _ in pairs(value) do return true end
    return false
end
-- Native Lua queue/base/book callbacks; Java lifecycle is exercised by the MP smoke.
require = function(name)
    if name == 'PZSurvivorToolkit/ActionQueueTransferRequests' then
        return PZSurvivorToolkit.ActionQueueTransferRequests or assert(loadfile(ProjectRoot .. '/PZSurvivorToolkit/42/media/lua/client/' .. name .. '.lua'))()
    end
    if name == 'PZSurvivorToolkit/ActionQueueTransferOutcome' then
        return assert(loadfile(ProjectRoot .. '/PZSurvivorToolkit/42/media/lua/shared/' .. name .. '.lua'))()
    end
    if name == 'PZSurvivorToolkit/ActionQueueSettlement' then
        return PZSurvivorToolkit.ActionQueueSettlement or dofile(ProjectRoot .. '/PZSurvivorToolkit/42/media/lua/client/PZSurvivorToolkit/ActionQueueSettlement.lua')
    end
    if name == 'PZSurvivorToolkit/ActionQueueGrooming' then
        return PZSurvivorToolkit.ActionQueueGrooming or dofile(ProjectRoot .. '/PZSurvivorToolkit/42/media/lua/client/' .. name .. '.lua')
    end
    if name == 'PZSurvivorToolkit/ActionQueueOutcomeWait' then
        return PZSurvivorToolkit.ActionQueueOutcomeWait or dofile(ProjectRoot .. '/PZSurvivorToolkit/42/media/lua/client/' .. name .. '.lua')
    end
    if name == 'PZSurvivorToolkit/SourceProof' then
        return dofile(ProjectRoot .. '/PZSurvivorToolkit/42/media/lua/shared/' .. name .. '.lua')
    end
    if name == 'PZSurvivorToolkit/InventoryClasses' or name == 'PZSurvivorToolkit/ActionQueueProjection'
        or name == 'PZSurvivorToolkit/UIStyle' then
        return dofile(ProjectRoot .. '/PZSurvivorToolkit/42/media/lua/client/' .. name .. '.lua')
    end
end
isClient = function() return false end
getFilenameOfClosure = NativeFilenameOfClosure or function(callback) return debug.getinfo(callback, 'S').source end
local enabled, activePlayer = true, nil
PZSurvivorToolkit = {Settings = {actionQueue = function() return enabled end}}
getSpecificPlayer = function() return activePlayer end
getText = function(key) return key end
instanceof = function(value, name) return type(value) == 'table' and value.class == name end
local function derive(self, name)
    local t = {Type = name, derive = derive}
    t.__index = t
    return setmetatable(t, {__index = self})
end
ISBaseObject = {derive = derive}
table.wipe = function(t) for k in pairs(t) do t[k] = nil end end
Events = {OnTick = {Add = function() end}}
Events.OnServerCommand = {Add = function() end}
for _, name in ipairs({'ClimbState', 'ClimbDownState', 'ForceOpenState', 'ClimbThroughWindowState','ClimbOverFenceState','ClimbOverWallState','ClimbSheetRopeState',
    'ClimbDownSheetRopeState','CloseWindowState','OpenWindowState'}) do
    _G[name] = {instance = function() return {} end}
end
DebugType = {Action = {warn = function() end}}
ISLogSystem = {logAction = function() end}
if not NativeActionRoot then
    if TestCoverage then TestCoverage('source-contract','skipped','Action queue native-contract checks skipped (pass --native-action-root media/lua).')end
    return
end
local function load(path) assert(loadfile(NativeActionRoot .. '/' .. path))() end
load('shared/TimedActions/ISBaseTimedAction.lua')
load('client/TimedActions/ISTimedActionQueue.lua')
load('client/TimedActions/ISQueueActionsAction.lua')
local nativeResetQueue = ISTimedActionQueue.resetQueue
local function reloadQuartermaster()
    assert(loadfile(NativeQuartermasterLuaRoot .. '/client/LootSorter_WalkAction.lua'))()
end
if NativeQuartermasterLuaRoot then
    load('client/TimedActions/WalkToTimedAction.lua')
    LootSorter = {isDebug = function() return false end, addOrReplaceHandler = function() end}
    reloadQuartermaster()
end
load('shared/TimedActions/ISReadABook.lua')
load('shared/TimedActions/ISCutHair.lua')
load('shared/TimedActions/ISTrimBeard.lua')
load('shared/TimedActions/ISDyeHair.lua')
load('shared/TimedActions/ISUnequipAction.lua')
load('shared/Moveables/ISMoveablesAction.lua')
load('shared/Vehicles/TimedActions/ISRemoveBurntVehicle.lua')
ISInventoryPage = {}
load('client/TimedActions/ISInventoryTransferAction.lua')
ISContextMenu, ISButton, ISInventoryPaneContextMenu = {}, {}, {getContainers=function() return {contains=function() return true end} end}
Events.OnGameStart = {Add = function(fn) fn() end}
assert(loadfile(ProjectRoot .. '/PZSurvivorToolkit/42/media/lua/client/PZSurvivorToolkit/ActionQueueOperations.lua'))()
local operations = PZSurvivorToolkit.ActionQueueOperations
SkillBook, ItemTag, CharacterTrait, ItemBodyLocation = {}, {}, {}, {}
MoodleType = {}
getSandboxOptions = function() return {getOptionByName=function() return {getValue=function() return 2 end} end} end
getGameTime = function() return {getMinutesPerDay=function() return 60 end} end
-- Exercise the native constructor/duration; animation and Java validity are fixture doubles.
ISReadABook.start = function(self) self.character:setReading(true) end
ISReadABook.isValid = function(self) return not self.missing end
ISReadABook.perform = function(self) self.character:setReading(false); ISBaseTimedAction.perform(self) end
local newRead = ISReadABook.new
ISReadABook.new = function(self, character, item)
    local a = newRead(self, character, item)
    return a
end
LuaTimedActionNew = {new = function(t)
    return {table = t, started = false, progress = 0,
        isStarted = function(s) return s.started end,
        forceStop = function(s) s.stopping = true end,
        forceComplete = function(s) s.completing = true end,
        isForceComplete = function(s) return s.completing == true end,
        finished = function(s) return s.done == true end,
        hasStalled = function() return false end,
        getJobDelta = function(s) return s.progress end}
end}
local function player()
    local p = {class = 'IsoPlayer', actions = {}, inventory = {items = {}}, farming = false, reading = false}
    function p.inventory:getItemById(id)
        local item = self.items[id]
        if item and item:getContainer() == self then return item end
    end
    function p:getInventory() return self.inventory end
    function p:getPlayerNum() return 0 end
    function p:isTimedActionInstant() return false end
    function p:getAlreadyReadPages() return self.pages or 12 end
    function p:hasTrait() return false end
    function p:getWornItems() return {getItem=function() end} end
    function p:isSitting() return false end
    function p:getMoodles() return {getMoodleLevel=function() return 0 end} end
    function p:getTimedActionTimeModifier() return 1 end
    function p:isDead() return self.dead == true end
    function p:isAsleep() return false end
    function p:isLocalPlayer() return true end
    function p:isDraggingCorpse() return false end
    function p:isFarming() return self.farming end
    function p:isPlayerMoving() return self.moving == true end
    function p:pressedMovement() return self.moving == true end
    function p:setIsFarming(v) self.farming = v end
    function p:setReading(v) self.reading = v end
    function p:playSound() end
    function p:setTimedActionToRetrigger(v) self.retrigger = v end
    function p:getCharacterActions()
        return {contains = function(_, action) return self.actions[action] == true end}
    end
    function p:StartAction(a) self.actions[a] = true end
    function p:StopAllActionQueue()
        for a in pairs(self.actions) do if a.started then a.table:stop() end end
        self.actions = {}
    end
    activePlayer = p
    return p
end
local nextItemID = 0
local function book(p)
    local a = ISBaseTimedAction.new(ISReadABook, p)
    a.maxTime = 1
    nextItemID = nextItemID + 1
    a.item = {id = nextItemID, container = p.inventory, delta = .5, getNumberOfPages = function() return 100 end,
        getID = function(self) return self.id end, getContainer = function(self) return self.container end,
        getAlreadyReadPages = function(s) return s.pages or 12 end,
        setAlreadyReadPages=function(s,v) s.pages=v end, getFullType=function() return 'Base.BookCarpentry' end,
        getSkillTrained=function() return '' end, hasTag=function() return false end, getType = function() return 'BookCarpentry' end,
        setJobDelta = function(s,v) s.delta = v end, getDisplayName = function() return 'Book' end, getTex = function() return 'book-icon' end,
        class = 'InventoryItem'}
    p.inventory.items[a.item:getID()] = a.item
    return a
end
local completions = {}
local leafType = ISBaseTimedAction:derive('ToolkitTestLeaf')
local function leaf(p, name)
    local a = ISBaseTimedAction.new(leafType, p)
    a.maxTime, a.name, a.toolkitIndependentBulk = 1, name, true
    a.isValid = function(s) return not s.missing end
    a.perform = function(s) completions[#completions+1] = s.name; ISBaseTimedAction.perform(s) end
    return a
end
-- Uses the native updater's perform-before-stop and remove-after-stop ordering.
local function frame(p)
    local q = ISTimedActionQueue.getTimedActionQueue(p)
    local a = q.queue[1]
    if a and a.action and p.actions[a.action] then
        local j = a.action
        if not j.started then j.started = true; a:start() end
        if j.done or j.completing then a:perform() end
        if j.stopping or not a:isValid() then a:stop() end
        if j.stopping or j.done or j.completing or not a:isValid() then p.actions[j] = nil end
    end
    q:tick()
end
assert(loadfile(ProjectRoot .. '/PZSurvivorToolkit/42/media/lua/client/PZSurvivorToolkit/ActionQueueDefinitions.lua'))()
for kind, key in pairs({ToolkitWoodCartPickup='ContextMenu_Grab', ToolkitWoodCartSetdown='ContextMenu_Drop', ToolkitWoodCartDrop='ContextMenu_Drop'}) do
    local shown = PZSurvivorToolkit.ActionQueueDefinitions.describe({Type=kind})
    assert(shown.role=='preparation' and shown.title==getText(key), 'cart interaction lost its queue presentation')
end
assert(loadfile(ProjectRoot .. '/PZSurvivorToolkit/42/media/lua/client/PZSurvivorToolkit/ActionQueueLabels.lua'))()
-- Simulate transfer execution while keeping exact class methods for active-preparation validation.
ISInventoryTransferAction.start = function() end
ISInventoryTransferAction.isValid = function() return true end
ISInventoryTransferAction.stop = function(self) ISBaseTimedAction.stop(self) end
ISInventoryTransferAction.perform = function(self)
    self.item.container = self.destContainer
    ISBaseTimedAction.perform(self)
end
assert(loadfile(ProjectRoot .. '/PZSurvivorToolkit/42/media/lua/client/PZSurvivorToolkit/BulkActions.lua'))()
if not PZSurvivorToolkit.ActionQueueDefinitions then assert(loadfile(ProjectRoot .. '/PZSurvivorToolkit/42/media/lua/client/PZSurvivorToolkit/ActionQueueDefinitions.lua'))() end
assert(loadfile(ProjectRoot .. '/PZSurvivorToolkit/42/media/lua/client/PZSurvivorToolkit/ActionQueuePolicy.lua'))()
assert(loadfile(ProjectRoot .. '/PZSurvivorToolkit/42/media/lua/client/PZSurvivorToolkit/ActionQueueLifecycle.lua'))()
assert(loadfile(ProjectRoot .. '/PZSurvivorToolkit/42/media/lua/client/PZSurvivorToolkit/ActionQueueAcknowledgements.lua'))()
assert(loadfile(ProjectRoot .. '/PZSurvivorToolkit/42/media/lua/client/PZSurvivorToolkit/ActionQueue.lua'))()
local api = PZSurvivorToolkit.ActionQueue
assert(loadfile(ProjectRoot .. "/PZSurvivorToolkit/42/media/lua/client/PZSurvivorToolkit/ActionQueueReading.lua"))()
if NativeQuartermasterLuaRoot then
    for reload = 0, 3 do
        if reload == 3 then
            ISTimedActionQueue.resetQueue = nativeResetQueue
            LootSorter._vanillaResetQueue = nil
        end
        if reload > 0 then reloadQuartermaster() end
        for _, method in ipairs({'resetQueue', 'clearQueue'}) do
            local p = player()
            local action = book(p)
            local q = ISTimedActionQueue.add(action)
            local token = action.toolkitQueueOperation
            local resumed = false
            local pending = operations.attachContinuation(token, p)
            local generation = q.toolkitOperationGeneration or 0
            local cancellations = 0
            action.forceCancel = function()
                assert(token.toolkitCancelled and q.toolkitOperationGeneration == generation + 1,
                    'native cancellation ran before Toolkit invalidation')
                cancellations = cancellations + 1
            end
            q.toolkitCancel, q.toolkitResume, q.toolkitGroupCancel = action, action, {}
            q[method](q)
            assert((q.toolkitOperationGeneration or 0) == generation + 1 and token.toolkitCancelled,
                'Quartermaster reload ' .. reload .. ' bypassed operation invalidation')
            operations.runContinuation(pending, function() resumed = true end)
            assert(not resumed and #q.queue == 0 and cancellations == 1
                and q.current == (method == 'clearQueue' and action or nil)
                and not q.toolkitCancel and not q.toolkitResume and not q.toolkitGroupCancel,
                'reset allowed a canceled continuation to refill the queue')
        end
    end
end
do
    local p = player()
    local parent, child, tail = book(p), book(p), book(p)
    local q = ISTimedActionQueue.add(parent)
    ISTimedActionQueue.add(child); ISTimedActionQueue.add(tail)
    parent._isAddingActions, parent._numAddedActions = true, 1
    child.toolkitQueueOperation = parent.toolkitQueueOperation
    local pending = operations.attachContinuation(parent.toolkitQueueOperation, p)
    local generation, canceled = q.toolkitOperationGeneration or 0, 0
    child.forceCancel = function() canceled = canceled + 1 end
    q:clearQueue()
    assert(#q.queue == 2 and q.queue[1] == parent and q.queue[2] == tail and canceled == 1
        and parent._numAddedActions == 0 and not parent.toolkitQueueOperation.toolkitCancelled
        and (q.toolkitOperationGeneration or 0) == generation, 'expansion clear invalidated its parent or unrelated tail')
    local resumed = false
    operations.runContinuation(pending, function() resumed = true end)
    assert(resumed, 'expansion clear revoked a valid continuation')
end
do
    local idlePlayer=player()
    local idleQueue=ISTimedActionQueue.getTimedActionQueue(idlePlayer)
    local generation=idleQueue.toolkitOperationGeneration or 0
    local resumed=0
    local pending=operations.attachContinuation({},idlePlayer)
    idleQueue:tick();idleQueue:tick()
    assert((idleQueue.toolkitOperationGeneration or 0)==generation,
        'native empty ticks are housekeeping, not explicit queue cancellation')
    operations.runContinuation(pending,function() resumed=resumed+1 end)
    assert(resumed==1,'late continuation survives normal native idle ticks')
    for _,mode in ipairs({'clear','reset','disabled','dead'}) do
        pending=operations.attachContinuation({},idlePlayer)
        generation=idleQueue.toolkitOperationGeneration or 0
        if mode=='clear' then idleQueue:clearQueue()
        elseif mode=='reset' then idleQueue:resetQueue()
        elseif mode=='disabled' then enabled=false;idleQueue:tick()
        else idlePlayer.dead=true;idleQueue:tick() end
        assert((idleQueue.toolkitOperationGeneration or 0)==generation+1,
            mode..' still invalidates an empty queue with pending callbacks')
        operations.runContinuation(pending,function() resumed=resumed+1 end)
        assert(resumed==1,mode..' prevents late continuation from repopulating the empty queue')
        enabled,idlePlayer.dead=true,false
        idleQueue:tick()
    end
end

-- These lifecycle tests use explicit doubles; only the audited fixture classes get contracts.
local fixtureClasses = {[leafType] = true}
local function fixtureResources(action)
    local result = {items = {}, targets = {}, cancelWaiting = false, bulk = action.toolkitIndependentBulk == true,
        preparation = action.Type == "ISInventoryTransferAction" or action.Type == "ISWalkToTimedAction" or action.Type == "ISEquipWeaponAction"}
    for _, key in ipairs({'item','gun','magazine','weapon','primary','secondary'}) do
        local value = action[key]
        if value and instanceof(value, 'InventoryItem') then result.items[value:getID()] = true end
    end
    if action.fixtureScrap then result.interrupt = 'audited-stop' end
    return result
end
PZSurvivorToolkit.ActionQueueDefinitions.registerBehavior('fixture.lifecycle', {
    types = {'ToolkitTestLeaf', 'ISInventoryTransferAction', 'ISEquipWeaponAction', 'ISWalkToTimedAction', 'ISMoveablesAction', 'ISRemoveBurntVehicle'},
    matches = function(action)
        if action.onStartFunc or action.onCompleteFunc or action.onCancelFunc or action.Type == 'ISQueueActionsAction' then return false end
        if action.fixtureScrap then return true end
        return fixtureClasses[getmetatable(action)] and (action.Type == getmetatable(action).Type
            or (getmetatable(action) == leafType and (action.Type == 'ISInventoryTransferAction' or action.Type == 'ISEquipWeaponAction')))
    end,
    inspect = fixtureResources,
})

local p = player()
local a, b, c = book(p), book(p), leaf(p, 'tail')
local q = ISTimedActionQueue.add(a); ISTimedActionQueue.add(b); ISTimedActionQueue.add(c)
frame(p)
assert(api.cancel(q,b) and q.queue[1] == a and q.queue[2] == c and q.current == a)
assert(not api.cancel(q,b), 'stale identity must never cancel another row')
assert(api.cancel(q,a)); assert(q.current == a and q.queue[2] == c)
q:tick(); assert(q.current == a, 'wait for engine stop and packet before resuming')
frame(p)
assert(q.current == c and #q.queue == 1 and not p.reading and a.item.delta == 0)
assert(not q.toolkitCancel and not p.actions[a.action] and p.actions[c.action])
c.action.done = true; frame(p); assert(#q.queue == 0 and completions[1] == 'tail')
-- More than five rows; removal preserves all identities and order.
p = player(); q = ISTimedActionQueue.add(book(p)); local originals = {}
for i=1,20 do originals[i] = book(p); ISTimedActionQueue.add(originals[i]) end
assert(api.cancel(q, originals[10]) and #q.queue == 20)
for i=1,9 do assert(q.queue[i+1] == originals[i]) end
for i=11,20 do assert(q.queue[i] == originals[i]) end
-- Dependencies, callbacks and utility operations are never removed blindly.
local utility = leaf(p, 'transfer'); utility.toolkitIndependentBulk = nil; utility.Type = 'ISInventoryTransferAction'
ISTimedActionQueue.add(utility)
assert(not api.cancel(q, utility) and #q.queue == 21)
local linked = book(p); ISTimedActionQueue.addAfter(originals[1], linked)
assert(api.cancelReason(q, linked) == 'dependent' and api.cancelReason(q, originals[1]) == 'dependent')
local callback = book(p); callback.onCompleteFunc = function() error('must not invoke') end
ISTimedActionQueue.add(callback); assert(api.cancelReason(q, callback) == 'dependent')
local bulk = leaf(p, 'dismantle'); ISTimedActionQueue.add(bulk)
assert(api.cancel(q, bulk), 'independent pending bulk leaf')
bulk = leaf(p, 'dismantle'); ISTimedActionQueue.add(bulk)
local generator = leaf(p, 'generator'); generator.Type = 'ISQueueActionsAction'; generator.toolkitIndependentBulk = nil
ISTimedActionQueue.add(generator); assert(api.cancelReason(q, bulk) == 'dependent')
-- Started transfers/crafts are blocked; no item transaction API is called.
p = player(); a = leaf(p, 'active'); q = ISTimedActionQueue.add(a); frame(p)
assert(api.cancelReason(q, a) == 'active')
-- A deferred world command can be removed before it prepares tools or touches the target.
p=player();q=ISTimedActionQueue.add(book(p))
local deferredWeld=ISQueueActionsAction:new(p,function() error('cancelled command executed') end)
local worldCallback=deferredWeld.addActionsFunction
PZSurvivorToolkit.ActionQueueWorld={isDeferredAction=function(action)
    return (action.toolkitWorldDismantle == true or action.toolkitWorldOperation == 'build')
        and action.addActionsFunction == worldCallback
end}
deferredWeld.toolkitWorldDismantle=true
ISTimedActionQueue.add(deferredWeld)
assert(api.cancel(q,deferredWeld) and #q.queue==1 and not deferredWeld.action)
local forgedWorld=ISQueueActionsAction:new(p,function() error('unverified callback must not execute') end)
forgedWorld.toolkitWorldDismantle=true
ISTimedActionQueue.add(forgedWorld)
assert(api.cancelReason(q,forgedWorld)=='dependent' and not api.cancel(q,forgedWorld))
deferredWeld.toolkitWorldName='Metal Door'
Translator={getMoveableDisplayName=function(name) return 'Translated '..name end}
assert(api.label(deferredWeld)=='ContextMenu_Disassemble: Translated Metal Door')
-- Dismantling stop uses native cleanup without performing scrap/material transactions.
ISInventoryPage.OnObjectHighlighted = function(_, object, highlighted) object.uiHighlight = highlighted end
ISMoveableCursor = {clearCacheForAllPlayers=function() end}
local function weld(character)
    local action = ISBaseTimedAction.new(ISMoveablesAction, character)
    action.fixtureScrap = true
    local target = {highlighted=true, setHighlighted=function(self, _, value) self.highlighted=value end}
    action.mode, action.maxTime, action.playerNum, action.sound = 'scrap', 1, 0, 123
    action.moveProps = {object=target, scrapObjectViaCursor=function() error('cancel must not produce scrap or consume fuel') end}
    action.start = function() end
    action.isValid = function() return true end
    character.stopOrTriggerSound = function(self, sound) self.stoppedSound=sound end
    return action
end
p=player();a,b,c=weld(p),weld(p),weld(p)
q=ISTimedActionQueue.add(a);ISTimedActionQueue.add(b);ISTimedActionQueue.add(c)
assert(api.cancel(q,b) and q.queue[2]==c and b.moveProps.object.highlighted, 'pending cancel never runs stop/complete')
assert(api.cancelReason(q,a)=='starting');frame(p)
assert(not api.move(q,c,a), 'cancellable welding must not enable read-only preemption')
assert(api.cancel(q,a));q:tick();assert(q.current==a and not c.action)
frame(p)
assert(q.current==c and not p.actions[a.action] and not a.moveProps.object.highlighted)
assert(a.moveProps.object.uiHighlight==false and p.stoppedSound==123)
for _,mode in ipairs({'finish','normal','clear','move','dead','respawn','dropped'}) do
    p=player();a,b=weld(p),leaf(p,'weld-'..mode);q=ISTimedActionQueue.add(a);ISTimedActionQueue.add(b);frame(p)
    if mode=='normal' then a:forceStop() else assert(api.cancel(q,a)) end
    if mode=='finish' then a.action.completing=true
    elseif mode=='clear' then ISTimedActionQueue.clear(p)
    elseif mode=='move' then p.moving=true
    elseif mode=='dead' then p.dead=true
    elseif mode=='respawn' then activePlayer=player()
    elseif mode=='dropped' then p.actions={} end
    frame(p)
    assert(not q.toolkitCancel and #q.queue==(mode=='finish' and 1 or 0), 'weld '..mode..' resurrected a tail')
end
print('Native dismantling cancellation: pending/current, sound/highlights, no scrap transaction, completion and stop races passed.')
-- Skip one bulk operation, retaining the next selected weapon's native preparation.
p = player(); q = ISTimedActionQueue.add(book(p))
local first, equip, second = leaf(p,'first-weapon'), leaf(p,'equip'), leaf(p,'second-weapon')
equip.Type, equip.toolkitIndependentBulk, equip.toolkitBulkPreparation = 'ISEquipWeaponAction', nil, true
ISTimedActionQueue.add(first); ISTimedActionQueue.add(equip); ISTimedActionQueue.add(second)
assert(api.cancel(q, first) and q.queue[2] == equip and q.queue[3] == second)
assert(api.cancelReason(q, equip) == 'dependent', 'preparation itself remains protected')
-- Whole waiting operations remove preparation/main/returns atomically, preserving unrelated identities.
local function preparation(character, kind, item)
    local class = ISBaseTimedAction:derive(kind)
    if kind == 'ISInventoryTransferAction' or kind == 'ISWalkToTimedAction' or kind == 'ISEquipWeaponAction' then fixtureClasses[class] = true end
    local action = ISBaseTimedAction.new(class, character)
    action.item = item
    return action
end
p=player();a,d=book(p),book(p);q=ISTimedActionQueue.add(a)
local pickup, read, restore, walk, equip=preparation(p,'ISInventoryTransferAction'),book(p),
    preparation(p,'ISInventoryTransferAction'),preparation(p,'ISWalkToTimedAction'),preparation(p,'ISEquipWeaponAction')
pickup.item,restore.item,equip.item=read.item,read.item,read.item
operations.run(function()
    for _, member in ipairs({walk,pickup,equip,read,restore}) do ISTimedActionQueue.add(member) end
end)
ISTimedActionQueue.add(d)
local originalQueue,currentNative=q.queue,a.action
assert(api.cancelOperationReason(q,pickup)==nil and api.cancelReason(q,pickup)=='dependent')
assert(api.cancelOperation(q,read) and q.queue==originalQueue and #q.queue==2 and q.queue[1]==a and q.queue[2]==d)
assert(q.current==a and a.action==currentNative and not pickup.action and not restore.action)
assert(not api.cancelOperation(q,read), 'removed group identity cannot select a replacement')
-- Native addAfter links are safe only when every member is removed together.
b,c=book(p),book(p);ISTimedActionQueue.add(b);ISTimedActionQueue.addAfter(b,c)
assert(api.cancelReason(q,b)=='dependent' and api.cancelOperation(q,c) and #q.queue==2)
-- A mixed verified batch is eligible; unsupported callbacks/actions and preparation-only groups are protected.
local function pendingGroup(...)
    p=player();q=ISTimedActionQueue.add(book(p))
    local members={...}
    operations.run(function()
        for _, member in ipairs(members) do member.character=p;ISTimedActionQueue.add(member) end
    end)
    return members[1]
end
b=pendingGroup(book(p),leaf(p,'verified-mixed'))
assert(api.cancelOperation(q,b) and #q.queue==1)
b=pendingGroup(preparation(p,'ISWalkToTimedAction'),preparation(p,'ISEquipWeaponAction'))
assert(api.cancelOperationReason(q,b)=='operation_dependent')
b=pendingGroup(book(p),preparation(p,'ModWork'))
assert(api.cancelOperationReason(q,b)=='operation_dependent')
for _, field in ipairs({'onCompleteFunc','onStartFunc','onCancelFunc','forceCancel'}) do
    b=pendingGroup(book(p),book(p));c=q.queue[3]
    assert(not api.cancelOperationReason(q,b))
    c[field]=function() error('protected callback must not execute') end
    assert(api.cancelOperationReason(q,b)=='operation_dependent' and not api.cancelOperation(q,b) and #q.queue==3)
end
b=pendingGroup(preparation(p,'ISInventoryTransferAction'),book(p))
b.onCompleteFunc=function() error('completion is never called for pending removal') end
b.toolkitQueueSafeOnComplete=b.onCompleteFunc
assert(not api.cancelOperation(q,b), 'a copied public completion marker cannot approve an unknown transfer callback')
b=pendingGroup(preparation(p,'ISInventoryTransferAction'),book(p));b.onCompleteFunc=function() end
b.toolkitQueueSafeOnComplete=b.onCompleteFunc;b.onCompleteFunc=function() error('changed callback') end
assert(api.cancelOperationReason(q,b)=='operation_dependent', 'changed callbacks invalidate the exact safety marker')
-- The active group can be cancelled after start; detached started tails stay protected.
p=player();a,b=book(p),book(p)
operations.run(function() q=ISTimedActionQueue.add(a);ISTimedActionQueue.add(b) end)
assert(api.cancelOperationReason(q,b)=='starting')
frame(p);assert(not api.cancelOperationReason(q,b))
a.action.done=true;frame(p);frame(p)
assert(not api.cancelOperationReason(q,b) and #q.queue==1)
b.action=nil;q.current=nil
local placeholder=book(p);placeholder.action={};table.insert(q.queue,1,placeholder)
assert(api.cancelOperationReason(q,b)=='operation_active', 'even an unstarted tail of an already started group remains protected')
-- Split tokens and known external item/world/output dependencies cannot be removed as one operation.
b=pendingGroup(book(p),book(p));c=q.queue[3];d=book(p);ISTimedActionQueue.add(d)
q.queue[3],q.queue[4]=d,c
assert(api.cancelOperationReason(q,b)=='operation_dependent')
b=pendingGroup(book(p),book(p));local use=book(p);use.item=b.item;ISTimedActionQueue.add(use)
assert(api.cancelOperationReason(q,b)=='operation_shared_item')
local function nativeList(item) return {size=function() return 1 end,get=function() return item end} end
for _, field in ipairs({'items','manualInputs'}) do
    b=pendingGroup(book(p),book(p));use=preparation(p,'ISHandcraftAction')
    use[field]=field=='items' and nativeList(b.item) or {[0]=nativeList(b.item)}
    ISTimedActionQueue.add(use)
    assert(api.cancelOperationReason(q,b)=='operation_dependent', 'unverified craft inputs remain protected')
    use[field]={malformed=true}
    assert(api.cancelOperationReason(q,b)=='operation_dependent', 'malformed input lists must fail closed')
end
b=pendingGroup(leaf(p,'output'),book(p));ISTimedActionQueue.add(preparation(p,'ISQueueActionsAction'))
assert(api.cancelOperationReason(q,b)=='operation_dependent', 'unknown output consumers remain protected')
b=pendingGroup(leaf(p,'output'),book(p));use=book(p);use.onCompleteFunc=function() error('later callback dependency') end
ISTimedActionQueue.add(use)
assert(api.cancelOperationReason(q,b)=='operation_dependent', 'later callbacks may depend on an otherwise removable operation output')
b=pendingGroup(book(p),book(p));use=preparation(p,'ModWork');use.items={custom='mod collection'};ISTimedActionQueue.add(use)
assert(not api.cancelOperation(q,b), 'unknown mod actions are barriers even when their item fields look unrelated')
local world={class='IsoObject'}
b=pendingGroup(leaf(p,'scrap'),preparation(p,'ISWalkToTimedAction'));b.toolkitWorldTarget=world
use=preparation(p,'ISActivateGenerator');use.generator=world;ISTimedActionQueue.add(use)
assert(api.cancelOperationReason(q,b)=='operation_dependent')
-- Deferred world groups require their module-owned exact callback validator.
b=pendingGroup(ISQueueActionsAction:new(p,worldCallback),preparation(p,'ISWalkToTimedAction'))
b.toolkitWorldDismantle=true
assert(api.cancelOperation(q,b) and #q.queue==1)
b=pendingGroup(ISQueueActionsAction:new(p,worldCallback),book(p));b.toolkitWorldDismantle=true
b.addActionsFunction=function() error('substituted world callback must not execute') end
assert(api.cancelOperationReason(q,b)=='operation_dependent' and not api.cancelOperation(q,b))
b=pendingGroup(ISQueueActionsAction:new(p,worldCallback),book(p));b.toolkitIndependentBulk=true
assert(api.cancelOperationReason(q,b)=='operation_dependent', 'a bulk marker cannot approve an arbitrary generator')
-- A press snapshot protects against insertion/removal even before the panel refreshes.
b=pendingGroup(book(p),book(p));local snapshot={b,q.queue[3]};ISTimedActionQueue.addAfter(b,book(p))
assert(not api.cancelOperation(q,b,snapshot) and #q.queue==4)
-- Only our verified craft-plan generators support pending whole-plan removal.
local addCraftStep=function() error('a cancelled recipe generator must never expand') end
PZSurvivorToolkit.CraftChainRecipes={addStep=addCraftStep}
local function craftPlaceholder()
    local action=ISQueueActionsAction:new(p,addCraftStep)
    action.toolkitCraftPlanCancellation=true
    return action
end
b=pendingGroup(craftPlaceholder(),craftPlaceholder());d=book(p);ISTimedActionQueue.add(d)
assert(api.cancelOperation(q,b) and #q.queue==2 and q.queue[2]==d)
b=pendingGroup(craftPlaceholder(),craftPlaceholder());c=q.queue[3]
c.addActionsFunction=function() error('substituted generator must never execute') end
assert(api.cancelOperationReason(q,b)=='operation_dependent' and not api.cancelOperation(q,b) and #q.queue==3)
c.addActionsFunction=addCraftStep;c.toolkitCraftPlanCancellation=nil
assert(api.cancelOperationReason(q,b)=='operation_dependent', 'the callback alone does not approve arbitrary native generators')
c.toolkitCraftPlanCancellation=true;c.addActionsFunction=nil;PZSurvivorToolkit.CraftChainRecipes.addStep=nil
assert(api.cancelOperationReason(q,b)=='operation_dependent', 'missing callbacks cannot match a missing provider')
PZSurvivorToolkit.CraftChainRecipes.addStep=addCraftStep
print('Whole-operation cancellation: preparation/returns, linked/mixed groups, active tails, callbacks, external targets and stale snapshots passed.')
-- Pending operations retain all native identities, including pickup/read/return and callbacks.
p = player(); a,b,c = book(p),book(p),book(p)
q = ISTimedActionQueue.add(a); ISTimedActionQueue.add(b); ISTimedActionQueue.add(c); frame(p)
local originalCurrent, nativeQueue = a.action, q.queue
b.forceCancel = function() error('reorder must not cancel') end
assert(not api.move(q,c,b), 'a replaced lifecycle cannot inherit native reorder permission')
b.forceCancel = nil
assert(api.move(q,c,b) and q.queue == nativeQueue and q.queue[2] == c and q.queue[3] == b)
assert(q.current == a and a.action == originalCurrent and not b.action and not c.action)
assert(api.move(q,c,b,true) and q.queue[2] == b and q.queue[3] == c)
assert(not api.move(q,a,c), 'active reading cannot cross another copy with shared native book progress')
local pickup, read, restore = leaf(p,'pickup'),book(p),leaf(p,'return')
pickup.Type,restore.Type='ISInventoryTransferAction','ISInventoryTransferAction'
pickup.item,restore.item=read.item,read.item
operations.run(function()
    ISTimedActionQueue.add(pickup);ISTimedActionQueue.add(read);ISTimedActionQueue.add(restore)
end)
assert(api.move(q,read,b) and q.queue[2]==pickup and q.queue[3]==read and q.queue[4]==restore)
assert(api.move(q,b,read) and q.queue[2]==b and q.queue[3]==pickup, 'target inside group resolves to whole operation')
assert(api.move(q,read,c,true) and q.queue[4]==pickup and q.queue[6]==restore)
local stale=book(p); assert(not api.move(q,b,stale) and not api.move(q,stale,b))
local linkedBook=book(p); ISTimedActionQueue.addAfter(b,linkedBook)
assert(api.move(q,linkedBook,restore,true) and q.queue[6]==b and q.queue[7]==linkedBook, 'addAfter steps move together')
local reused=book(p);reused.item=read.item;ISTimedActionQueue.add(reused)
assert(api.moveReason(q,reused,read)=='move_shared_item','shared-item operation order remains protected')
local callbackMove=leaf(p,'callback');callbackMove.onCompleteFunc=function() error('move must not invoke callbacks') end
ISTimedActionQueue.add(callbackMove);assert(not api.move(q,callbackMove,pickup), 'unknown callbacks are barriers')
local deferred=leaf(p,'deferred');deferred.Type='ISQueueActionsAction'
ISTimedActionQueue.add(deferred);assert(not api.move(q,deferred,callbackMove))
assert(not api.move(q,callbackMove,deferred), 'unowned generators cannot inherit permission from a Type string')
for _,kind in ipairs({'fuel','wreck'}) do
    deferred.toolkitWorldOperation=kind
    assert(api.moveReason(q,deferred,callbackMove)=='move_dependent', 'future vehicle inputs prevent moving its command')
    assert(api.moveReason(q,callbackMove,deferred,true)=='move_dependent', 'other work cannot cross unresolved vehicle inputs')
end
-- Compare the observer's structural sequence with the existing native-stop/
-- constructor path below. Unknown leaf resources intentionally stay unmodeled.
local function observedReadOrder(queue,first,last)
    local savedRequire,savedFilename=require,getFilenameOfClosure
    local oldModel,oldTransition=PZSurvivorToolkit.ActionQueueEditModel,PZSurvivorToolkit.ActionQueueEditTransition
    getFilenameOfClosure=NativeFilenameOfClosure or function(callback)return debug.getinfo(callback,'S').source end
    local prefix=ProjectRoot..'/PZSurvivorToolkit/42/media/lua/'
    local model=assert(loadfile(prefix..'client/PZSurvivorToolkit/ActionQueueEditModel.lua'))()
    require=function(name)
        if name=='PZSurvivorToolkit/ActionQueueEditModel'then return model end
        return savedRequire(name)
    end
    local transition=assert(loadfile(prefix..'client/PZSurvivorToolkit/ActionQueueEditTransition.lua'))()
    local entries={}
    for i,action in ipairs(queue.queue)do entries[i]={action=action,active=i==1}end
    local result=transition.project(entries,{kind='preempt',first=first,last=last,
        checkpoint={version=1,complete=true,capacity='unchanged',resources={}},generation=0})
    require,getFilenameOfClosure=savedRequire,savedFilename
    PZSurvivorToolkit.ActionQueueEditModel,PZSurvivorToolkit.ActionQueueEditTransition=oldModel,oldTransition
    assert(result.status=='observed'and result.projection.status=='unhandled',
        'structural observation must not invent resource contracts for native test leaves')
    return result
end
local function matchesResumedOrder(plan,queue,resumed)
    local position=1
    for _,node in ipairs(plan.nodes)do
        if node.kind~='checkpoint'then
            if node.kind=='resume'then
                assert(queue.queue[position]==resumed and resumed~=node.action and resumed.item==node.action.item)
            else assert(queue.queue[position]==node.action,'observed order differs from actual native reconstruction')end
            position=position+1
        end
    end
    assert(position==#queue.queue+1)
end
-- Interrupt a read only after native stop/removal; a fresh native read preserves saved pages.
p=player();a,b=book(p),book(p)
q=ISTimedActionQueue.add(a);ISTimedActionQueue.add(b);frame(p)
assert(api.moveReason(q,b,a)=='move_shared_book', 'different copies share native reading progress')
p=player();a,b,c=book(p),leaf(p,'walk'),leaf(p,'tv')
q=ISTimedActionQueue.add(a)
operations.run(function() ISTimedActionQueue.add(b);ISTimedActionQueue.add(c) end)
frame(p);p.pages=37
local promotedPlan=observedReadOrder(q,2,3)
assert(api.move(q,c,a) and q.current==a and q.queue[2]==b and q.queue[3]==c)
q:tick();assert(#q.queue==3 and q.current==a, 'no premature read reconstruction')
assert(not api.move(q,c,c), 'in-flight stop blocks edits')
frame(p)
local resumed=q.queue[3]
assert(q.current==b and resumed~=a and resumed.item==a.item and resumed.Type=='ISReadABook')
assert(resumed.startPage==37 and resumed.pageTimer==0 and not resumed.action and not q.toolkitResume)
matchesResumedOrder(promotedPlan,q,resumed)
b.action.done=true;frame(p);c.action.done=true;frame(p)
assert(q.current==resumed and not p.actions[a.action] and p.actions[resumed.action])
-- A natural finish or external stop wins over a requested read resumption.
for _, mode in ipairs({'finish','clear','move','dead','respawn','dropped'}) do
    p=player();a,b=book(p),leaf(p,mode);q=ISTimedActionQueue.add(a);ISTimedActionQueue.add(b);frame(p)
    assert(api.move(q,b,a))
    if mode=='finish' then a.action.completing=true
    elseif mode=='clear' then ISTimedActionQueue.clear(p)
    elseif mode=='move' then p.moving=true
    elseif mode=='dead' then p.dead=true
    elseif mode=='respawn' then activePlayer=player()
    else p.actions={} end
    frame(p)
    assert(not q.toolkitResume and not q.toolkitCancel)
    assert(#q.queue==(mode=='finish' and 1 or 0), mode..' reconstructed a read')
end
print('Native reorder: whole operations, linked steps, shared items, preemption, fresh read and stop races passed.')
-- A finishing read wins the native completion race; never complete it twice.
p = player(); a,b = book(p),leaf(p,'finish-race'); q = ISTimedActionQueue.add(a); ISTimedActionQueue.add(b)
assert(api.cancelReason(q,a) == 'starting'); frame(p)
a.action.done = true; assert(api.cancelReason(q,a) == 'starting'); a.action.done = false
assert(api.cancel(q,a)); a.action.completing = true; frame(p)
assert(q.current == b and #q.queue == 1 and not q.toolkitCancel)
-- Disable-after-click still drains an already accepted stop; no orphaned tail.
p = player(); a,b = book(p),leaf(p,'disabled'); q = ISTimedActionQueue.add(a); ISTimedActionQueue.add(b); frame(p)
assert(api.cancel(q,a)); enabled = false; frame(p); assert(q.current == b)
assert(not api.cancel(q,b)); enabled = true
-- External clear, movement, death/respawn and dropped Java stack cannot resurrect actions.
for _, mode in ipairs({'clear','move','dead','respawn','dropped'}) do
    p = player(); a,b = book(p),leaf(p,mode); q = ISTimedActionQueue.add(a); ISTimedActionQueue.add(b); frame(p)
    assert(api.cancel(q,a))
    if mode == 'clear' then ISTimedActionQueue.clear(p)
    elseif mode == 'move' then p.moving = true
    elseif mode == 'dead' then p.dead = true
    elseif mode == 'respawn' then activePlayer = player()
    else p.actions = {} end
    frame(p)
    assert(#q.queue == 0 and not q.toolkitCancel, mode .. ' retained/resurrected a tail')
end
-- Native invalid isValidStart on the successor retains the game's reset semantics.
p = player(); a,b = book(p),leaf(p,'missing-target'); b.isValidStart = function() return false end
q = ISTimedActionQueue.add(a); ISTimedActionQueue.add(b); frame(p); assert(api.cancel(q,a)); frame(p)
assert(#q.queue == 0 and q.current == nil, 'vanished successor must not be started')
assert(api.label(book(p)):find('Book',1,true))
print('Native queue cancellation: middle/current, 21 rows, callbacks, dependencies, completion race, lifecycle, invalid tail passed.')
-- Fire cleanup runs before native completion starts the remaining return/tail.
do
    local previous=PZSurvivorToolkit.ActionQueueFire
    for _, scenario in ipairs({{true, false}, {false, false}, {false, true}}) do
        local setting, independent = scenario[1], scenario[2]
        enabled=setting;p=player();a,b,c=book(p),book(p),book(p)
        q=ISTimedActionQueue.add(a);ISTimedActionQueue.add(b);ISTimedActionQueue.add(c);frame(p)
        local calls=0
        PZSurvivorToolkit.ActionQueueFire={skipUnavailableReturns=function(queue,action)
            calls=calls+1;assert(queue==q and action==a and q.current==a and q.queue[1]==a and q.queue[2]==b)
            if enabled or independent then table.remove(q.queue,2) end
        end}
        a.action.done=true;frame(p)
        assert(calls==1 and q.current==((setting or independent) and c or b))
    end
    enabled=true;PZSurvivorToolkit.ActionQueueFire=previous
end
-- Family-owned invalidation drops only the failed operation and lets the native stop finish first.
for _, module in ipairs({'ActionQueueGenerators', 'ActionQueueFire'}) do
    local previous = PZSurvivorToolkit[module]
    for _, scenario in ipairs({{true, true}, {false, true}, {true, false}}) do
        local allowed = scenario[1]
        enabled = scenario[2]
        p = player(); a,b,c = book(p),book(p),book(p)
        operations.run(function() q=ISTimedActionQueue.add(a); ISTimedActionQueue.add(b) end)
        ISTimedActionQueue.add(c); frame(p)
        PZSurvivorToolkit[module] = {canSkip = function(action) return allowed and action == a end,
            supports = function() return false end}
        a:forceStop(); frame(p)
        assert(a.toolkitQueueOperation.toolkitCancelled)
        assert(not p.actions[a.action] and not q.toolkitGroupCancel)
        if allowed and enabled then assert(q.current == c and #q.queue == 1 and not c.toolkitQueueOperation.toolkitCancelled)
        else assert(q.current == nil and #q.queue == 0) end
    end
    enabled = true
    PZSurvivorToolkit[module] = previous
end

-- Lost pre-start manual craft work is removed before native start can reset its independent tail.
do
    local previous=PZSurvivorToolkit.ActionQueueCraft
    for _,scenario in ipairs({{true,true},{false,true},{true,false}}) do
        local missing=scenario[1];enabled=scenario[2]
        p=player();a,b,c=book(p),book(p),leaf(p,'independent craft tail')
        operations.run(function() q=ISTimedActionQueue.add(a);ISTimedActionQueue.add(b) end)
        ISTimedActionQueue.add(c);frame(p)
        PZSurvivorToolkit.ActionQueueCraft={supports=function() return false end,collectItems=function() end,
            canSkip=function(action) return missing and action==b end}
        a.action.done=true;frame(p)
        local skipped=missing and enabled
        assert(q.current==(skipped and c or b) and (not enabled or not c.toolkitQueueOperation.toolkitCancelled))
        assert((b.action==nil)==skipped,'skipped manual craft never enters native start')
        assert((a.toolkitQueueOperation.toolkitCancelled==true)==(skipped or not enabled))
    end
    enabled=true;PZSurvivorToolkit.ActionQueueCraft=previous
end

-- The view keeps real action identities across refreshes, hide/show and player replacement.
local ui, refresh, playerCount = {}, nil, 1
local widget = {derive = derive}
function widget:new(x,y,w,h)
    return setmetatable({x=x,y=y,width=w,height=h,items={},selected=-1,scroll=0}, {__index=self})
end
function widget:initialise() if self.createChildren then self:createChildren() end end
function widget:instantiate() end
function widget:titleBarHeight() return 20 end
function widget:addChild(child) child.parent=self end
function widget:addToUIManager() ui[#ui+1]=self end
function widget:removeFromUIManager() self.removed=true end
function widget:setVisible(v) self.visible=v end
function widget:getIsVisible() return self.visible==true end
function widget:setEnable(v) self.enabled=v end
function widget:setTooltip(v) self.tooltip=v end
function widget:update() end
function widget:onResize() end
function widget:setWidth(v) self.width=v end
function widget:setHeight(v) self.height=v end
function widget:setX(v) self.x=v end
function widget:setY(v) self.y=v end
function widget:getX() return self.x end
function widget:getY() return self.y end
function widget:getYScroll() return self.scroll end
function widget:setYScroll(v) self.scroll=v end
function widget:setScrollHeight(v) self.scrollHeight=v end
function widget:clear() self.items={} end
function widget:isMouseOverScrollBar() return self.overScrollbar==true end
function widget:isMouseOver() return self.mouseInside~=false end
function widget:getMouseX() return self.mouseX or 0 end
function widget:getMouseY() return self.mouseY or 0 end
function widget:drawRect(...) self.drawnRects=self.drawnRects or {};self.drawnRects[#self.drawnRects+1]={...} end
function widget:drawText(text) self.drawnTexts=self.drawnTexts or {};self.drawnTexts[#self.drawnTexts+1]=text end
function widget:drawTextRight(text,x) self:drawText(text);self.rightText={text=text,x=x} end
function widget:drawTextureScaledAspect(texture,...)
    self.textureCalls=self.textureCalls or {};self.textureCalls[#self.textureCalls+1]={texture,...}
    assert(not self.clearedClip, 'text clipping must restore the parent stencil before drawing controls')
    assert(texture);self.lastTexture=texture;self.drawnTextures=self.drawnTextures or {};self.drawnTextures[#self.drawnTextures+1]=texture
end
function widget:setStencilRect(x,y,width,height)
    assert(not self.clearedClip, 'nested clipping must restore the previous stencil before clipping again')
    self.clips=self.clips or {};self.clips[#self.clips+1]={x=x,y=y,width=width,height=height}
end
function widget:clearStencilRect() self.clearedClip=self.clips[#self.clips] end
function widget:repaintStencilRect(x,y,width,height)
    local clip=assert(self.clearedClip)
    assert(clip.x==x and clip.y==y and clip.width==width and clip.height==height,
        'nested text masks must repaint exactly the cleared rectangle')
    self.clearedClip=nil
end
function widget:addItem(text, item) self.items[#self.items+1]={item=item,index=#self.items+1,height=self.itemheight} end
ISCollapsableWindow = widget:derive('ISCollapsableWindow')
function ISCollapsableWindow:createChildren() self.closeButton=widget:new(); self.closeButtonTexture="close-icon" end
UIFont = {Small=1}
getTextManager = function() return {getFontHeight=function() return 14 end,
    MeasureStringX=function(_,font,text) return #text end} end
-- Use native variable-height row geometry; Java rendering remains a fixture double.
ISPanelJoypad = widget
load('client/ISUI/ISScrollingListBox.lua')
widget.rowAt,widget.topOfItem=ISScrollingListBox.rowAt,ISScrollingListBox.topOfItem
ISScrollingListBox = widget:derive('ISScrollingListBox')
function ISScrollingListBox:onMouseDown(x,y) self.selected=self:rowAt(x,y) end
function ISScrollingListBox:onMouseUp() end
function ISScrollingListBox:onMouseUpOutside() end
function ISScrollingListBox:onMouseMove() self.mouseoverselected=self:rowAt(self:getMouseX(),self:getMouseY()) end
getTexture=function(path) return path end
getText=function(key,...) local args={...};for i,v in ipairs(args) do args[i]=tostring(v) end;return key .. (#args>0 and '('..table.concat(args,',')..')' or '') end
getNumActivePlayers = function() return playerCount end
getPlayerScreenLeft = function() return 0 end
getPlayerScreenTop = function() return 0 end
getPlayerScreenHeight = function() return 720 end
getPlayerScreenWidth = function() return 1280 end
Events.OnTickEvenPaused = {Add=function(fn) refresh=fn end}
assert(loadfile(ProjectRoot .. '/PZSurvivorToolkit/42/media/lua/client/PZSurvivorToolkit/ActionQueueBatch.lua'))()
assert(loadfile(ProjectRoot .. '/PZSurvivorToolkit/42/media/lua/client/PZSurvivorToolkit/ActionQueuePanel.lua'))()
p = player(); a,b,c = book(p),book(p),book(p)
q = ISTimedActionQueue.add(a); ISTimedActionQueue.add(b); ISTimedActionQueue.add(c)
refresh(); local panel=ui[#ui]; panel:update()
assert(panel.visible and #panel.list.items==3 and not panel.closeButton.visible)
assert(panel:getX()==840 and panel:getY()==420, 'first queue window retains its default position')
assert(panel.list.doRepaintStencil, 'native list viewport must restore its enclosing window stencil')
local list=panel.list
-- The native list owns tooltip creation. Position the measured result inside
-- this player's viewport even if the native tooltip is reused after moving.
do
    local oldTooltip=ISScrollingListBox.updateTooltip
    local oldLeft,oldTop,oldWidth,oldHeight=getPlayerScreenLeft,getPlayerScreenTop,getPlayerScreenWidth,getPlayerScreenHeight
    local left,top,width,height=640,90,960,640
    getPlayerScreenLeft=function()return left end
    getPlayerScreenTop=function()return top end
    getPlayerScreenWidth=function()return width end
    getPlayerScreenHeight=function()return height end
    local measuredWidth,measuredHeight=228,56
    local function layout(self) self.width,self.height=measuredWidth,measuredHeight end
    ISScrollingListBox.updateTooltip=function(self)
        self.tooltipUI=self.tooltipUI or {owner=self,doLayout=layout,
            setDesiredPosition=function(tip,x,y)tip.x,tip.y=x,y end}
    end
    local window={playerNum=1,x=left,y=top,width=360,height=240}
    local probe=setmetatable({parent=window,mouseX=100,mouseY=70,scroll=-60},getmetatable(list))
    function window:getAbsoluteX()return self.x end
    function window:getAbsoluteY()return self.y end
    function probe:getAbsoluteX()return window.x+8 end
    function probe:getAbsoluteY()return window.y+20 end
    local function measure()
        probe:updateTooltip()
        local tip=probe.tooltipUI
        tip:doLayout()
        assert(tip.x>=left and tip.x+tip.width<=left+width and tip.y>=top and tip.y+tip.height<=top+height)
        return tip
    end
    local first=measure()
    assert(first.x>=window.x+window.width and first.y<=probe:getAbsoluteY()+10
        and first.y+first.height>=probe:getAbsoluteY()+10,'a scrolled hint stays beside the hovered row')
    window.x,window.y=left+width-window.width,top+height-window.height
    measuredWidth,measuredHeight=278,106
    local second=measure()
    assert(first==second and second.x+second.width<=window.x,'a newly measured longer hint must stay left of the queue')
    window.x,window.width=left+30,width-60
    local above=measure()
    assert(above.y+above.height<=window.y,'wide queues leave room for the hint above')
    window.y=top
    assert(measure().y>=top+window.height,'wide queues at the top leave room below')
    ISScrollingListBox.updateTooltip=oldTooltip
    getPlayerScreenLeft,getPlayerScreenTop,getPlayerScreenWidth,getPlayerScreenHeight=oldLeft,oldTop,oldWidth,oldHeight
end
local function click(n)
    local x,y=list:cancelX()+12,list:topOfItem(n)+list.items[n].height/2
    list:onMouseDown(x,y);list:onMouseUp(x,y);panel:update()
end
local function drag(from,to,after)
    list:onMouseDown(30,list:topOfItem(from)+list.items[from].height/2)
    list.mouseX,list.mouseY=30,list:topOfItem(to)+(after and list.items[to].height-2 or 2)
    list:onMouseMove(0,1);list:onMouseUp(list.mouseX,list.mouseY);panel:update()
end
assert(PZSurvivorToolkit.ActionQueuePanel.icon(a)=='book-icon')
assert(PZSurvivorToolkit.ActionQueuePanel.icon({craftRecipe={class='CraftRecipe',getIconTexture=function() return 'recipe-icon' end}})=='recipe-icon')
assert(PZSurvivorToolkit.ActionQueuePanel.icon({Type='ISWalkToTimedAction'}):find('Walking',1,true))
assert(PZSurvivorToolkit.ActionQueuePanel.icon({}):find('Icon_Tools',1,true))
assert(PZSurvivorToolkit.ActionQueuePanel.icon({toolkitWorldOperation='fuel',toolkitFuelTake=true}):find('gas_siphon',1,true))
assert(PZSurvivorToolkit.ActionQueuePanel.icon({toolkitWorldOperation='fuel',toolkitFuelTake=false}):find('gas_refuel',1,true))
list.doDrawItem(list,0,list.items[1],false); assert(list.items[1].tooltip)
do
    local reason=assert(api.moveReason(q,a),'the starting action is not movable')
    list.mouseX,list.mouseY=100,16
    list:onMouseDown(100,16)
    assert(not list.dragAction,'a rejected press on the name must not arm a drag')
    list.doDrawItem(list,0,list.items[1],false)
    assert(list.items[1].tooltip:find('UI_PZSurvivorToolkit_queue_'..reason,1,true),
        'pressing a protected name gives the live reason even without hovering the grip')
    list:onMouseUp(100,16)
end
do
    local row=list.items[2]
    local function hoverAt(x)
        list.mouseX,list.mouseY=x,list:topOfItem(2)+16
        list.doDrawItem(list,list:topOfItem(2),row,false)
        return row.tooltip
    end
    assert(hoverAt(8)=='UI_PZSurvivorToolkit_queue_drag_tip','a grip should only explain moving the action')
    assert(hoverAt(list:cancelX()+4)=='UI_PZSurvivorToolkit_queue_cancel_tip','a single cross only cancels that action')
    assert(not hoverAt(100),'a fully readable title needs no tooltip')
    local original=b.item.getDisplayName
    local long=string.rep('Long book ',50)
    b.item.getDisplayName=function()return long end
    assert(hoverAt(100)==long and list.drawnTexts[#list.drawnTexts]:sub(-3)=='...',
        'the full name must be readable without repeating the queue position or drag hint')
    list.mouseInside=false;assert(not hoverAt(100),'leaving the list must hide the last hint')
    list.mouseInside=true;b.item.getDisplayName=original
end
list.selected=3; click(2) -- cancel directly, without selecting the row
assert(#list.items==2 and list.items[2].item==c and list.selected==2)
assert(q.current==a and #q.queue==2)
local d=book(p); ISTimedActionQueue.add(d);panel:update()
drag(3,2,false); assert(q.queue[2]==d and q.queue[3]==c and list.items[list.selected].item==d)
drag(2,3,true); assert(q.queue[2]==c and q.queue[3]==d)
drag(3,1,false); assert(q.queue[1]==a and q.queue[3]==d, 'blocked drop preserves order')
list:onMouseDown(30,list:topOfItem(3)+16);list:onMouseUpOutside(-10,-10)
assert(not list.dragAction and q.queue[3]==d)
list:onMouseDown(list:cancelX()+12,list:topOfItem(2)+16)
assert(api.cancel(q,c));panel:update();list:onMouseUp(list:cancelX()+12,list:topOfItem(2)+16)
assert(q.queue[2]==d, 'queue refresh between press/release must not cancel replacement')
list.overScrollbar=true;click(2);assert(q.queue[2]==d);list.overScrollbar=false
click(1);assert(q.current==a and #q.queue==2, 'starting read is protected even on direct click')
frame(p);click(1);assert(q.toolkitCancel==a);frame(p);panel:update()
assert(q.current==d and #q.queue==1, 'one-click current read cancellation preserves tail')
-- Headers count the current native queue, preserve identities, and never cancel a hidden first step.
p = player();a,b,c,d = book(p),book(p),book(p),book(p)
q = ISTimedActionQueue.add(a)
operations.run(function() ISTimedActionQueue.add(b);ISTimedActionQueue.add(c) end)
ISTimedActionQueue.add(d)
refresh();panel=ui[#ui];panel:update();list=panel.list
local token=b.toolkitQueueOperation
assert(#list.items==3 and list.items[2].header and list.items[2].item==b and list.items[2].last==3)
assert(list.items[2].task=='ContextMenu_Read', 'heading remains separate from the first native action identity')
assert(list.scrollHeight==list.itemheight*3+16, 'native scroll extent includes the taller operation header before restoring the scroll offset')
list.drawnTextures={};list.doDrawItem(list,list:topOfItem(2),list.items[2],false)
assert(list.drawnTextures[#list.drawnTextures]=='close-icon', 'operation headers expose whole-operation cancellation')
list.mouseX,list.mouseY=30,list:topOfItem(2)+16
list.doDrawItem(list,list:topOfItem(2),list.items[2],false)
assert(list.items[2].tooltip=='UI_PZSurvivorToolkit_queue_group')
list.mouseX=9
list.doDrawItem(list,list:topOfItem(2),list.items[2],false)
assert(list.items[2].tooltip=='UI_PZSurvivorToolkit_queue_expand_tip')
local function dropLine(target,after,expected)
    list.dragAction,list.dragging,list.dropTarget,list.dropAfter=d,true,list.items[target].item,after
    list.dropRow=list.items[target]
    list.mouseX,list.mouseY=30,list:topOfItem(target)+(after and list.items[target].height-2 or 2)
    list.drawnRects={}
    for index, row in ipairs(list.items) do list.doDrawItem(list,list:topOfItem(index),row,false) end
    local lines={}
    for _, rect in ipairs(list.drawnRects) do if rect[4]==2 then lines[#lines+1]=rect end end
    assert(#lines==1 and lines[1][2]==list:topOfItem(expected)+(after and list.items[expected].height-2 or 0),
        'drop line must follow the visible whole-operation boundary')
    local message=list.items[target].tooltip
    list:clearGesture()
    return message
end
assert(not dropLine(2,true,2),'allowed drops need only the boundary line')
local function toggle(n)
    local y=list:topOfItem(n)+16
    list:onMouseDown(10,y);assert(not list.dragAction);list:onMouseUp(10,y);panel:update()
end
toggle(2)
assert(#list.items==5 and list.items[3].item==b and list.items[4].item==c and panel.expanded[token])
assert(list.items[2].height==list.itemheight,'expanded groups should show the step on its own row only')
list.mouseX,list.mouseY=9,list:topOfItem(2)+12
list.doDrawItem(list,list:topOfItem(2),list.items[2],false)
assert(list.items[2].tooltip=='UI_PZSurvivorToolkit_queue_collapse_tip')
list.mouseX,list.mouseY=list:cancelX()+5,list:topOfItem(3)+12
list.doDrawItem(list,list:topOfItem(3),list.items[3],false)
assert(list.items[3].tooltip=='UI_PZSurvivorToolkit_queue_cancel_step_tip')
do
    local policy=PZSurvivorToolkit.ActionQueuePolicy
    local old=policy.previewMove
    policy.previewMove=function(queue,source,target,after)
        assert(queue==q and source==d and target==c and not after)
        return {reason='edit_in_flight',blocker=a}
    end
    local message=dropLine(4,false,2)
    assert(message and message:find('queue_edit_in_flight',1,true) and message:find('queue_blocked_by',1,true)
        and not list.items[2].tooltip,'blocked drops explain the restriction at the hovered child, not the group boundary')
    policy.previewMove=old
end
dropLine(4,false,2);dropLine(3,true,4)
toggle(2);assert(#list.items==3 and not panel.expanded[token])
drag(2,3,true)
assert(q.queue[2]==d and q.queue[3]==b and q.queue[4]==c, 'collapsed header drag moves the whole operation')
toggle(3);drag(5,2,false)
assert(q.queue[2]==b and q.queue[3]==c and q.queue[4]==d, 'expanded child drag moves the whole operation')
assert(panel.expanded[token] and list.items[4].item==c)
click(4)
assert(q.queue[2]==b and q.queue[3]==d and #list.items==3, 'expanded cross cancels only its actual step')
-- A dynamic native addAfter expands the same token, retaining the user's expanded state.
local generated=book(p)
ISTimedActionQueue.addAfter(b,generated);panel:update()
assert(list.items[2].header and #list.items==5 and list.items[3].item==b and list.items[4].item==generated)
-- Queue mutation between press/release cancels the gesture, including a header toggle.
list:onMouseDown(10,list:topOfItem(2)+16)
q:removeFromQueue(generated);panel:update();list:onMouseUp(10,list:topOfItem(2)+16)
assert(not list.pressedToggle and not list.items[2].header and panel.expanded[token])
-- Native transfers wipe their action table. Stale tokens cannot preserve a phantom group.
table.wipe(b);panel:update()
assert(not panel.expanded[token] and not list.items[2].operation and not list.items[2].header)
q:removeFromQueue(b);panel:update()
-- A heading describes the remaining work, without keeping removed actions or mistaking preparation for the task.
local taskTitle=PZSurvivorToolkit.ActionQueuePanel.taskTitle
local walk={Type='ISWalkToTimedAction'}
local equip={Type='ISEquipWeaponAction',twoHands=true}
local unload={Type='ISUnloadBulletsFromFirearm'}
local transfer={Type='ISInventoryTransferAction'}
local taskQueue={queue={walk,equip,unload,equip,unload,transfer}}
assert(taskTitle(taskQueue,1,6)=='IGUI_JobType_UnloadBulletsFromFirearm', 'preparation and returns must not name a task')
assert(taskTitle(taskQueue,4,6)=='IGUI_JobType_UnloadBulletsFromFirearm', 'a partly completed batch retains its remaining task')
taskQueue.queue[5]=transfer
assert(taskTitle(taskQueue,4,6)=='UI_PZSurvivorToolkit_queue_action_transfer', 'removed final operation must not leave a stale task heading')
taskQueue.queue={equip,{Type='ISReadABook'},unload,transfer}
assert(taskTitle(taskQueue,1,4)=='UI_PZSurvivorToolkit_queue_mixed', 'different remaining tasks must not impersonate the first task')
assert(taskTitle({queue={walk,equip}},1,2)=='UI_PZSurvivorToolkit_queue_mixed')
local unknown={Type='ModWork'}
assert(taskTitle({queue={walk,unknown,transfer}},1,3)=='UI_PZSurvivorToolkit_queue_action_unknown(ModWork)')
assert(taskTitle({queue={unknown,{Type='OtherModWork'}}},1,2)=='UI_PZSurvivorToolkit_queue_mixed')
local function recipe(name) return {class='CraftRecipe',getName=function() return name end,getTranslationName=function() return 'Recipe '..name end} end
assert(taskTitle({queue={equip,{craftRecipe=recipe('A')},transfer}},1,3)=='Recipe A')
assert(taskTitle({queue={{craftRecipe=recipe('A')},{craftRecipe=recipe('B')}}},1,2)=='UI_PZSurvivorToolkit_queue_mixed')
-- Batch counts describe completed crafts/actions, never outputs or native preparation steps.
p=player();a,b,c,d=book(p),book(p),book(p),book(p)
operations.run(function() q=ISTimedActionQueue.add(a);ISTimedActionQueue.add(b);ISTimedActionQueue.add(c) end)
ISTimedActionQueue.add(d)
local batchToken=a.toolkitQueueOperation
batchToken.toolkitBatch={total=3,completed=0,unit='craft'}
refresh();panel=ui[#ui];panel:update();list=panel.list
assert(#list.items==2 and panel.title=='UI_PZSurvivorToolkit_queue_title(2)')
list.doDrawItem(list,0,list.items[1],false)
assert(list.rightText.text=='UI_PZSurvivorToolkit_queue_craft_progress(0,3)')
assert(list.items[1].tooltip=='UI_PZSurvivorToolkit_queue_expand_batch_tip')
do
    local manager,width=getTextManager,list.width
    getTextManager=function()return {getFontHeight=function()return 14 end,
        MeasureStringX=function(_,_,value) return #value*6 end}end
    list.width=224
    list.mouseX,list.mouseY=list:cancelX()-8,10
    list.doDrawItem(list,0,list.items[1],false)
    assert(list.rightText.text=='0/3' and list.items[1].tooltip=='UI_PZSurvivorToolkit_queue_craft_progress(0,3)',
        'a narrow group must retain both the numeric count and its full explanation')
    list.mouseX=88;list.doDrawItem(list,0,list.items[1],false)
    assert(list.items[1].tooltip==list.items[1].task,'hovering a clipped title must not give the adjacent count')
    getTextManager,list.width,list.mouseX=manager,width,10
end
local batchRow=list.items[1]
list:onMouseDown(10,16)
batchToken.toolkitBatch.completed=1;panel:update()
assert(list.items[1]==batchRow and list.pressedToggle==batchToken, 'progress updates do not rebuild or discard a gesture')
list.doDrawItem(list,0,list.items[1],false)
assert(list.rightText.text=='UI_PZSurvivorToolkit_queue_craft_progress(1,3)')
list:onMouseUp(10,16);panel:update()
assert(panel.expanded[batchToken] and #list.items==5 and panel.title=='UI_PZSurvivorToolkit_queue_title(2)')
q:removeFromQueue(a);q:removeFromQueue(b);batchToken.toolkitBatch.completed=2;panel:update()
assert(list.items[1].header and list.items[1].item==c and list.items[2].item==c,
    'a final native child keeps its batch heading and expansion')
list.doDrawItem(list,0,list.items[1],false)
assert(list.rightText.text=='UI_PZSurvivorToolkit_queue_craft_progress(2,3)')
batchToken.toolkitBatch.unit='action';panel:update();list.doDrawItem(list,0,list.items[1],false)
assert(list.rightText.text=='UI_PZSurvivorToolkit_queue_action_progress(2,3)')
batchToken.toolkitBatch.total=nil;batchToken.toolkitBatch.lazy=true
panel:update();list.doDrawItem(list,0,list.items[1],false)
assert(list.rightText.text=='UI_PZSurvivorToolkit_queue_action_completed(2)', 'unbounded work must not invent a total')
-- Lazy Craft All keeps one header while native continuations replace its only child.
p=player();a=book(p);q=ISTimedActionQueue.add(a)
batchToken=a.toolkitQueueOperation
batchToken.toolkitBatch={completed=0,unit='craft',lazy=true}
refresh();panel=ui[#ui];panel:update();list=panel.list
assert(#list.items==1 and list.items[1].header)
frame(p);toggle(1);b=book(p);ISTimedActionQueue.addAfter(a,b);a.action.done=true;frame(p)
batchToken.toolkitBatch.completed=1;panel:update()
assert(#list.items==2 and list.items[1].header and list.items[2].item==b and panel.expanded[batchToken])
list.doDrawItem(list,0,list.items[1],false)
assert(list.rightText.text=='UI_PZSurvivorToolkit_queue_craft_completed(1)')
local unrelated=book(p);ISTimedActionQueue.add(unrelated);panel:update()
frame(p);click(1);assert(q.toolkitCancel==b);frame(p);panel:update()
assert(#q.queue==1 and q.queue[1]==unrelated, 'one header cross cancels the lazy task and retains unrelated work')
-- A plain one-off craft does not need a batch header.
unrelated.toolkitQueueOperation.toolkitBatch={total=1,completed=0,unit='craft'}
panel:update();assert(#list.items==1 and not list.items[1].header)
print('Queue batch view: dynamic logical counters, unknown totals, singleton continuation headers, expansion and cancellation passed.')
-- Native completion can precede the next projection update and UI refresh.
do
    p=player();a,b=book(p),book(p)
    operations.run(function() q=ISTimedActionQueue.add(a);ISTimedActionQueue.add(b) end)
    refresh();panel=ui[#ui];panel:update();list=panel.list
    frame(p);panel:update();toggle(1)
    local header,child=list.items[1],list.items[2]
    local operation=header.operation
    assert(header.header and panel.currentIndex==1 and panel.expanded[operation])
    -- During the native idle gap the queue may still have its projected members.
    q.current=nil
    list.drawnTexts={}
    list.doDrawItem(list,0,header,false)
    assert(header.tooltip=='UI_PZSurvivorToolkit_queue_collapse_tip' and not table.concat(list.drawnTexts):find('%]',1,true)
        and list.rightText.text=='UI_PZSurvivorToolkit_queue_steps(2)',
        'an idle header must describe remaining work without a nil current action')
    list:onMouseDown(10,16)
    assert(list.pressedToggle==operation)
    q.queue={}
    list.drawnTextures={}
    list.doDrawItem(list,0,header,false)
    list.doDrawItem(list,list:topOfItem(2),child,false)
    assert(#list.drawnTextures==0 and not header.tooltip and not child.tooltip,
        'completed rows must stop rendering controls before the next projection update')
    list:onMouseUp(10,16)
    assert(panel.expanded[operation] and not list.pressedToggle,
        'a stale completed header must not toggle a phantom operation')
    list:onMouseDown(list:cancelX()+12,16)
    assert(not list.pressedCancel and not list.pressedOperation)
    list:onMouseDown(30,list:topOfItem(2)+16)
    assert(not list.dragAction and not list:rowUnderMouse(30,16),
        'stale completed rows must not remain mouse targets')
    panel:update()
    assert(#list.items==0 and not next(panel.expanded), 'the next projection releases completed rows')
end
-- Active headers show the actual current native step and its progress; completed/cancelled steps leave only a remaining count.
p=player();a,b,c=book(p),book(p),book(p)
operations.run(function() q=ISTimedActionQueue.add(a);ISTimedActionQueue.add(b);ISTimedActionQueue.add(c) end)
refresh();panel=ui[#ui];panel:update();list=panel.list
frame(p);a.action.progress=.42
list.drawnTexts={};list.doDrawItem(list,0,list.items[1],false)
assert(list.items[1].header and list.drawnTexts[#list.drawnTexts]=='[42%] Book'
    and list.items[1].tooltip=='UI_PZSurvivorToolkit_queue_expand_tip' and list.lastTexture=='close-icon')
assert(table.concat(list.drawnTexts,'\n'):find('ContextMenu_Read',1,true))
assert(list.rightText.text=='UI_PZSurvivorToolkit_queue_steps(3)')
do
    local previousFitness=PZSurvivorToolkit.ActionQueueFitness
    PZSurvivorToolkit.ActionQueueFitness={progress=function(action)
        if action==a then return {fraction=1,stopping=true} end
    end}
    list.doDrawItem(list,0,list.items[1],false)
    assert(list.drawnTexts[#list.drawnTexts]=='[...] Book',
        'server settlement still renders a running 100 percent workout')
    PZSurvivorToolkit.ActionQueueFitness=previousFitness
end
local title=list.items[1].task
list.items[1].task=string.rep('Long recipe ',50);list.clips={}
list.mouseX,list.mouseY=90,9;list.drawnTexts={}
list.doDrawItem(list,0,list.items[1],false)
assert(list.items[1].tooltip==list.items[1].task and list.drawnTexts[2]:sub(-3)=='...',
    'a clipped task name must be recoverable without a second copy of the current step')
assert(list.clips[1].x+list.clips[1].width <= list.rightText.x-#list.rightText.text-8,
    'a long title must not overlap the separately visible step count')
list.items[1].task=title
assert(not api.cancelOperationReason(q,a), 'current collapsed header offers whole-operation cancellation')
a.action.done=true;frame(p);panel:update()
assert(list.items[1].header and list.items[1].item==b and list.items[1].last==2)
frame(p);b.action.progress=.15
list.doDrawItem(list,0,list.items[1],false)
assert(list.drawnTexts[#list.drawnTexts]=='[15%] Book' and list.rightText.text=='UI_PZSurvivorToolkit_queue_steps(2)')
toggle(1);click(2);assert(q.toolkitCancel==b)
frame(p);panel:update()
assert(#list.items==1 and list.items[1].item==c and not list.items[1].header, 'a cancelled/completed batch tail becomes a normal single row')
local nextBook=book(p);ISTimedActionQueue.add(nextBook);panel:update();d=nextBook
-- getMouseY/onMouseDown use content-space coordinates, including the scroll offset.
list.scroll=-32;list:onMouseDown(30,40)
assert(list.dragAction==d, 'visible scrolled content-space row must be hit')
list:clearGesture()
list.scroll=-16;list:onMouseDown(30,8);assert(not list.dragAction, 'clipped rows cannot be hit')
list.scroll=0;list:onMouseDown(30,16)
panel:setX(125);panel:setY(85)
enabled=false; refresh(); assert(not panel.visible and #panel.list.items==0, 'hidden view must release action snapshots')
assert(not hasEntry(panel.expanded) and not list.dragAction and not list.pressedToggle)
enabled=true; refresh(); assert(panel.visible and ui[#ui]==panel)
assert(panel:getX()==125 and panel:getY()==85, 'feature hide/show retains the moved position')
p.dead=true; refresh(); assert(not panel.visible)
p=player(); ISTimedActionQueue.add(book(p)); refresh()
assert(panel.removed and #panel.list.items==0 and not hasEntry(panel.expanded) and ui[#ui]~=panel and ui[#ui].queue.character==p)
local replaced = ui[#ui]
assert(replaced:getX()==125 and replaced:getY()==85, 'player replacement retains the window position')
replaced:setX(0);replaced:setY(140)
ISTimedActionQueue:new(p); ISTimedActionQueue.add(book(p)); refresh()
assert(replaced.removed and ui[#ui].queue == ISTimedActionQueue.queues[p])
assert(ui[#ui]:getX()==0 and ui[#ui]:getY()==140, 'queue replacement retains the latest position, including zero')
ui[#ui]:update(); ISTimedActionQueue.clear(p); refresh()
assert(not ui[#ui].visible and #ui[#ui].list.items == 0, 'completed/stopped queue must release rows')
local emptyPanel=ui[#ui]
ISTimedActionQueue.queues[p]=nil;refresh()
assert(emptyPanel.removed and #emptyPanel.list.items==0, 'a missing queue still removes its stale window')
ISTimedActionQueue.add(book(p));refresh()
assert(ui[#ui]~=emptyPanel and ui[#ui]:getX()==0 and ui[#ui]:getY()==140,
    'a new queue after an empty/missing queue restores the moved position')
playerCount=0; refresh(); assert(ui[#ui].removed)
-- Each local player keeps an independent position, including removal and rejoining.
do
    local first=player()
    local second=player()
    local specificPlayer=getSpecificPlayer
    getSpecificPlayer=function(index) return index==0 and first or second end
    playerCount=2
    ISTimedActionQueue.add(book(first));ISTimedActionQueue.add(book(second));refresh()
    local firstPanel,secondPanel=ui[#ui-1],ui[#ui]
    assert(firstPanel:getX()==0 and firstPanel:getY()==140, 'removed player slot retains its position')
    assert(secondPanel:getX()==840 and secondPanel:getY()==420, 'another player starts at the default position')
    firstPanel:setX(210);firstPanel:setY(90)
    secondPanel:setX(680);secondPanel:setY(250)
    ISTimedActionQueue:new(first);ISTimedActionQueue.add(book(first))
    ISTimedActionQueue:new(second);ISTimedActionQueue.add(book(second));refresh()
    assert(firstPanel.removed and secondPanel.removed)
    assert(ui[#ui-1]:getX()==210 and ui[#ui-1]:getY()==90)
    assert(ui[#ui]:getX()==680 and ui[#ui]:getY()==250, 'queue replacements do not share player positions')
    playerCount=0;refresh()
    getSpecificPlayer=specificPlayer
end
print('Queue window: moved positions survive hide/show, native queue replacement, missing queues and player-slot removal independently.')
-- The header cross removes every waiting step; child crosses retain their existing individual semantics.
playerCount=1;p=player();a,d=book(p),book(p);q=ISTimedActionQueue.add(a)
pickup,read,restore=preparation(p,'ISInventoryTransferAction'),book(p),preparation(p,'ISInventoryTransferAction')
pickup.item,restore.item=read.item,read.item
operations.run(function() ISTimedActionQueue.add(pickup);ISTimedActionQueue.add(read);ISTimedActionQueue.add(restore) end)
ISTimedActionQueue.add(d);refresh();panel=ui[#ui];panel:update();list=panel.list
list.mouseoverselected,list.mouseX,list.mouseY=2,list:cancelX()+12,list:topOfItem(2)+16
list.doDrawItem(list,list:topOfItem(2),list.items[2],false)
assert(list.items[2].tooltip:find('queue_cancel_operation_tip',1,true), 'header tooltip describes the whole operation')
assert(list.textureCalls[#list.textureCalls][1]==list.cancelTexture and list.textureCalls[#list.textureCalls][6]==1,
    'white cross must describe a hovered live permitted cancellation')
list.mouseX=-10
list.doDrawItem(list,list:topOfItem(2),list.items[2],false)
assert(list.textureCalls[#list.textureCalls][6]==.55,'an unevaluated cross must not claim active permission')
toggle(2);assert(#list.items==6 and api.cancelReason(q,pickup)=='dependent')
list.mouseX,list.mouseY=list:cancelX()+12,list:topOfItem(3)+16
list.doDrawItem(list,list:topOfItem(3),list.items[3],false)
assert(list.textureCalls[#list.textureCalls][6]==.2,'a denied hovered child cross must be visibly disabled')
click(3);assert(#q.queue==5, 'protected pickup child cross cannot cancel preparation alone')
assert(list.cancelFeedback and list.cancelFeedback.text=='UI_PZSurvivorToolkit_queue_dependent',
    'a denied child click must keep its localized rejection instead of silently succeeding')
click(2);assert(#q.queue==2 and q.queue[1]==a and q.queue[2]==d and #list.items==2)
assert(not hasEntry(panel.expanded), 'removed operation must release its expansion token')
-- Group changes and callback changes after mouse-down must be checked again on mouse-up.
b,c=book(p),book(p);operations.run(function() ISTimedActionQueue.add(b);ISTimedActionQueue.add(c) end)
panel:update();local headerIndex=3
local x,y=list:cancelX()+12,list:topOfItem(headerIndex)+16
list:onMouseDown(x,y);assert(list.pressedOperation)
local inserted=book(p);ISTimedActionQueue.addAfter(b,inserted)
list:onMouseUp(x,y);assert(#q.queue==5, 'no refresh is needed to reject a changed operation snapshot')
panel:update();y=list:topOfItem(headerIndex)+16;list:onMouseDown(x,y)
c.onCancelFunc=function() error('changed callback must not run') end
list:onMouseUp(x,y);assert(#q.queue==5, 'a newly attached callback is revalidated at release')
c.onCancelFunc=nil;list:onMouseDown(x,y)
q:removeFromQueue(inserted);panel:update();list:onMouseUp(x,y)
assert(#q.queue==4 and not list.pressedOperation, 'refresh discards a removed-member header gesture')
list:onMouseDown(x,y);assert(list.pressedOperation)
panel:onResize();assert(not list.pressedOperation)
click(headerIndex);assert(#q.queue==2, 'current identities still cancel after a stale gesture is cleared')
-- A single verified recipe placeholder has an operation cross without exposing ordinary craft removal.
b=craftPlaceholder();ISTimedActionQueue.add(b);panel:update()
assert(not list.items[3].header and api.cancelReason(q,b)=='dependent')
list.mouseoverselected,list.mouseX,list.mouseY=3,list:cancelX()+12,list:topOfItem(3)+16
list.doDrawItem(list,list:topOfItem(3),list.items[3],false)
assert(list.items[3].tooltip:find('queue_cancel_operation_tip',1,true))
click(3);assert(#q.queue==2 and q.queue[2]==d)
b=craftPlaceholder();ISTimedActionQueue.add(b);panel:update()
x,y=list:cancelX()+12,list:topOfItem(3)+16;list:onMouseDown(x,y)
b.addActionsFunction=function() error('changed single generator must never run') end
list:onMouseUp(x,y);assert(#q.queue==3, 'single placeholder callback replacement prevents operation routing')
click(3);assert(#q.queue==3, 'an arbitrary native craft generator retains normal protection')
-- Remove the deliberately corrupted test operation before testing an independent UI gesture.
table.remove(q.queue,3)
local placeholderTail=book(p);ISTimedActionQueue.add(placeholderTail)
-- A verified single world placeholder routes through the same complete operation safety check.
b=ISQueueActionsAction:new(p,worldCallback);b.toolkitWorldDismantle=true
ISTimedActionQueue.add(b);panel:update();click(4)
assert(#q.queue==3 and q.queue[2]==d, 'single trusted world command cancels without expansion')
b=ISQueueActionsAction:new(p,worldCallback);b.toolkitWorldDismantle=true
ISTimedActionQueue.add(b);panel:update()
x,y=list:cancelX()+12,list:topOfItem(4)+16;list:onMouseDown(x,y)
b.addActionsFunction=function() error('changed world callback must never expand') end
list:onMouseUp(x,y);assert(#q.queue==4, 'release rechecks a world command callback')
print('Queue view: operation header/child crosses, callback and member revalidation, group drag, dynamic expansion, native scroll geometry and snapshot lifecycle passed.')
-- Idle rendering never asks edit policy for authority, even with many separate
-- operations. Repeated hover frames reuse text; press/release still validate live.
do
    local timestamp=getTimestampMs
    local previewClock=1000
    getTimestampMs=function() return previewClock end
    local policy=PZSurvivorToolkit.ActionQueuePolicy
    local saved,counts,lastPreview={},{}
    for _,name in ipairs({'evaluateMove','evaluateCancel','previewMove','previewCancel','editUnchanged'}) do
        local callback=policy[name];saved[name]=callback
        policy[name]=function(...)
            counts[name]=(counts[name] or 0)+1
            local result=callback(...)
            if name=='previewMove' or name=='previewCancel' then lastPreview=result end
            return result
        end
    end
    local bounds=operations.bounds
    operations.bounds=function(...) counts.bounds=(counts.bounds or 0)+1;return bounds(...) end
    local function draw(view)
        local y=0
        for _,row in ipairs(view.list.items) do y=view.list.doDrawItem(view.list,y,row,false) end
    end
    local view,viewQueue
    for _,size in ipairs({5,60}) do
        local owner=player()
        for index=1,size do operations.run(function()
            for step=1,3 do ISTimedActionQueue.add(book(owner)) end
        end) end
        viewQueue=ISTimedActionQueue.getTimedActionQueue(owner)
        refresh();view=ui[#ui];view:update()
        view.list.mouseX,view.list.mouseY,view.list.mouseoverselected=-10,-10,2
        counts={}
        for update=1,3 do view:update();draw(view) end
        assert(not next(counts),'unhovered rows must perform zero policy, authority-snapshot or operation-bounds work at any queue length')
    end
    local viewList=view.list
    local target=viewList.items[2]
    local x,y=viewList:cancelX()+12,viewList:topOfItem(2)+16
    viewList.mouseX,viewList.mouseY,viewList.mouseoverselected=x,y,2
    viewList.mouseInside=false;counts={};draw(view)
    assert(not next(counts),'stale mouseoverselected outside the list must not trigger previews')
    viewList.mouseInside=true;viewList.mouseX=-1;draw(view)
    assert(not next(counts),'coordinates outside the content must not trigger previews')
    viewList.mouseX=x;viewList.scroll=-viewList:topOfItem(2);counts={};draw(view)
    assert(counts.previewCancel==1 and not counts.previewMove and not counts.evaluateCancel and not counts.editUnchanged,
        'only the hovered cancel control previews, including scrolled rows')
    assert(lastPreview and not lastPreview.reason and lastPreview.allowed==nil and lastPreview.snapshot==nil,
        'a display preview must never carry mutation authority or an edit snapshot')
    assert(target.tooltip:find('queue_cancel_operation_tip',1,true))
    for frame=1,60 do draw(view) end
    assert(counts.previewCancel==1,'stationary hover must not repeat dependency checks at rendering frequency')
    local text=viewList.previewText
    assert(text and not text.allowed and not text.snapshot and not text.blocker and not text.resource,
        'only presentation text and its interaction keys may survive a render')
    previewClock=previewClock+249;draw(view)
    assert(counts.previewCancel==1,'a still-current hint must be reused')
    previewClock=previewClock+1;draw(view)
    assert(counts.previewCancel==2,'external changes receive a bounded hint refresh without queue invalidation')
    local targetAction=target.item
    targetAction.onCancelFunc=function() error('stale preview must not authorize this callback') end
    previewClock=previewClock+250;draw(view)
    assert(target.tooltip:find('queue_edit_unknown',1,true) and target.tooltip:find('queue_blocked_by',1,true),
        'hover must identify the missing callback integration and exact blocking action')
    viewList:onMouseDown(x,y)
    assert(not viewList.pressedOperation,'mouse-down rechecks live callbacks after an allowed preview')
    assert(viewList.cancelFeedback.text:find('queue_edit_unknown',1,true)
        and viewList.cancelFeedback.text:find('queue_blocked_by',1,true)
        and not viewList.cancelFeedback.snapshot and not viewList.cancelFeedback.blocker,
        'rejected press retains explanation text without retaining decision authority')
    targetAction.onCancelFunc=nil
    viewList:onMouseDown(x,y);assert(viewList.pressedOperation)
    targetAction.onCancelFunc=function() error('changed callback must not execute') end
    local remaining=#viewQueue.queue
    counts={};viewList:onMouseUp(x,y)
    assert(#viewQueue.queue==remaining and counts.evaluateCancel==1,
        'mouse-up uses authoritative evaluation again after a previously permitted press')
    assert(viewList.cancelFeedback and viewList.cancelFeedback.text:find('UI_PZSurvivorToolkit_queue_edit_unknown',1,true),
        'a formerly allowed but rejected release must retain the actual localized reason')
    assert(viewList.cancelFeedback.text:find('queue_blocked_by',1,true),
        'release rejection must retain the exact blocker from the authoritative decision')
    targetAction.onCancelFunc=nil
    draw(view)
    assert(target.tooltip==viewList.cancelFeedback.text,'release rejection replaces the hover hint on the same row')
    previewClock=previewClock+2500;draw(view)
    assert(not viewList.cancelFeedback,'rejection text must expire without retaining authority or action history')
    counts={};viewList.mouseX=30;draw(view)
    assert(counts.previewMove==1 and not counts.previewCancel and not counts.evaluateMove,
        'hovering the grip previews movement without cancel or authoritative evaluation')
    counts={};viewList.mouseX=114;previewClock=previewClock+251;draw(view)
    assert(not next(counts) and not target.tooltip,'readable task text needs no permission check or tooltip')
    counts={};viewList.mouseX=10;draw(view)
    assert(not next(counts),'hovering an expand toggle needs no edit decision')
    viewList.dragAction=viewList.items[3].item;viewList.dragX,viewList.dragY=30,0
    viewList.mouseX,viewList.mouseY=30,y;viewList:onMouseMove(0,1)
    counts={};draw(view)
    assert(counts.previewMove==1 and not counts.previewCancel and not counts.evaluateMove,
        'a drag previews its actual operation boundary once without authoritative snapshots')
    local firstHint=viewList.previewText
    local function dragOver(index,offset)
        viewList.mouseY=viewList:topOfItem(index)+offset
        viewList.mouseoverselected=index
        viewList:onMouseMove(0,1)
        draw(view)
        assert(viewList.previewText.target==viewList.items[index].item and viewList.previewText.after==viewList.dropAfter)
    end
    previewClock=previewClock+100
    for pass=1,5 do dragOver(4,16);dragOver(2,16) end
    assert(counts.previewMove==2 and viewList.previewText==firstHint and not counts.evaluateMove,
        'alternating drop targets should reuse their own display hints')
    local previous=viewList.previousDropText
    assert(previous and not previous.allowed and not previous.snapshot and not previous.blocker and not previous.resource)
    previewClock=previewClock+140;dragOver(4,16);dragOver(2,16)
    previewClock=previewClock+11;dragOver(4,16)
    assert(counts.previewMove==2 and viewList.previewText==previous and not viewList.previousDropText,
        'expiry of the foremost hint must not invalidate a younger alternate')
    dragOver(2,16)
    assert(counts.previewMove==3 and viewList.previewText~=firstHint,'swapping targets must not extend a hint lifetime')
    previewClock=previewClock+99
    dragOver(4,16);dragOver(2,16)
    assert(counts.previewMove==4,'each target must expire independently')
    viewQueue.toolkitOperationGeneration=(viewQueue.toolkitOperationGeneration or 0)+1
    dragOver(4,16);dragOver(2,16)
    assert(counts.previewMove==6,'a new operation generation must discard both drop hints')
    dragOver(2,viewList.items[2].height-1)
    assert(counts.previewMove==7,'a different insertion side must not inherit the previous hint')
    viewList.mouseInside=false;counts={};draw(view)
    assert(not next(counts),'a stale drag target outside the list must not trigger a preview')
    viewList.mouseInside=true
    dragOver(4,16);dragOver(2,16);dragOver(4,16)
    local dragged,original=viewList.dragAction,{}
    for i,member in ipairs(viewQueue.queue) do original[i]=member end
    assert(viewList.previousDropText and not viewList.previewText.reason)
    dragged.onCancelFunc=function() error('a changed drag callback must never run') end
    counts={}
    viewList:onMouseUp(viewList.mouseX,viewList.mouseY)
    assert(counts.evaluateMove==1 and not counts.previewMove and #original==#viewQueue.queue,
        'release must revalidate after crossing back to a previously allowed target')
    local rejected=assert(viewList.cancelFeedback,'a stale drop must show its live rejection')
    draw(view)
    assert(viewList.items[4].tooltip==rejected.text and rejected.text:find('queue_edit_unknown',1,true),
        'the live drop rejection must replace the old permitted preview')
    for i,member in ipairs(original) do
        assert(viewQueue.queue[i]==member,'a cached hint must never commit a stale drag')
    end
    dragged.onCancelFunc=nil
    assert(not viewList.previewText and not viewList.previousDropText,'clearing a gesture releases presentation identities too')
    for name,callback in pairs(saved) do policy[name]=callback end
    operations.bounds=bounds
    getTimestampMs=timestamp
end
print('Queue UI performance: idle rows skip permissions/bounds, real hovered controls use snapshot-free previews, and clicks revalidate live changes.')
-- Fresh structural checks must not allocate a replacement projection every frame.
do
    local savedCapture,savedCurrent=toolkitQueueViewSnapshot,toolkitQueueViewCurrentIndex
    toolkitQueueViewSnapshot,toolkitQueueViewCurrentIndex=nil,nil
    local function projection(size)
        local owner=player()
        local queued=ISTimedActionQueue.getTimedActionQueue(owner)
        for index=1,size do
            queued.queue[index]={Type='ProjectionFixture',toolkitQueueOperation={
                presentation={rank=3,title='Fixture task'},
                toolkitBatch={total=1,completed=0,unit='action'}}}
        end
        queued.current=queued.queue[1]
        refresh()
        local view=ui[#ui]
        view:update()
        return view,queued
    end
    local function updateGarbage(view)
        collectgarbage('collect')
        collectgarbage('stop')
        local before=collectgarbage('count')
        local ok,err=pcall(function() for frame=1,20 do view:update() end end)
        local allocated=collectgarbage('count')-before
        collectgarbage('restart')
        assert(ok,err)
        return allocated
    end
    local small=projection(10)
    local smallGarbage=updateGarbage(small)
    local view,queued=projection(1000)
    local firstRows=view.list.items
    local largeGarbage=updateGarbage(view)
    assert(view.list.items==firstRows and largeGarbage < smallGarbage + 64,
        'unchanged queue updates allocate garbage proportional to all queued rows')
    local preserved=view.list.items[1]
    view.list.selected=1;view.list.pressedCancel=queued.queue[1]
    queued.current=queued.queue[1000]
    view:update()
    assert(view.currentIndex==1000 and view.list.items[1]==preserved and view.list.pressedCancel,
        'current-action progress rebuilt unchanged rows or discarded a gesture')
    -- Native/mod writers can edit raw arrays without changing their length or a revision.
    queued.queue[500],queued.queue[501]=queued.queue[501],queued.queue[500]
    view:update()
    assert(view.list.items[500].item==queued.queue[500] and view.list.selected==1 and not view.list.pressedCancel,
        'fresh projection missed a same-length external reorder or retained a stale gesture')
    queued.queue[500].toolkitQueueOperation.toolkitBatch.total=2
    view:update()
    assert(view.list.items[500].header and view.list.items[500].task=='Fixture task',
        'live batch grouping was cached instead of re-evaluated')
    table.remove(queued.queue)
    view:update()
    assert(#view.list.items==999,'a matching row prefix hid removal of the queue tail')
    queued.queue={}
    view:update()
    assert(#view.list.items==0 and not next(view.expanded),'empty projection retained rows or expansion state')
    toolkitQueueViewSnapshot,toolkitQueueViewCurrentIndex=savedCapture,savedCurrent
end
print('Queue projection: unchanged updates retain rows with bounded garbage; raw edits and live grouping remain fresh.')
-- Exercise the native fast-path contract in offline Lua with an explicit API
-- test double. The standalone projection test also runs with the real bridge.
do
    local savedCapture,savedCurrent=toolkitQueueViewSnapshot,toolkitQueueViewCurrentIndex
    local calls=0
    toolkitQueueViewSnapshot=function(values,previous,current)
        calls=calls+1
        local same=previous and previous.values==values and #previous.actions==#values
        for index=1,#values do
            if not previous or previous.actions[index]~=values[index]
                or previous.tokens[index]~=values[index].toolkitQueueOperation then same=false end
        end
        local result=same and previous or {values=values,actions={},tokens={}}
        result.current=nil
        for index=1,#values do
            result.actions[index],result.tokens[index]=values[index],values[index].toolkitQueueOperation
            if values[index]==current then result.current=index end
        end
        return result
    end
    toolkitQueueViewCurrentIndex=function(snapshot) return snapshot.current end
    local owner=player()
    local queued=ISTimedActionQueue.getTimedActionQueue(owner)
    local operation={presentation={rank=3,title='Live task'},toolkitBatch={total=1,completed=0,unit='action'}}
    local first={Type='ProjectionFixture',toolkitQueueOperation=operation}
    local middle={Type='ProjectionFixture',toolkitQueueOperation={}}
    local tail={Type='ProjectionFixture',toolkitQueueOperation={}}
    queued.queue,queued.current={first,middle,tail},first
    refresh()
    local view=ui[#ui]
    view:update();view:update()
    assert(calls>0 and view.projection.stable,'the fast-path regression must actually receive a stable native snapshot')
    local rows=view.list.items
    view.list.selected=2;view.list.pressedCancel=middle
    queued.current=tail
    view:update()
    assert(view.currentIndex==3 and view.list.items==rows and view.list.selected==2 and view.list.pressedCancel==middle,
        'stable singleton rows retain selection and gestures on current-only changes')
    queued.current={};view:update()
    assert(view.currentIndex==nil and view.list.items==rows and view.list.pressedCancel==middle)
    queued.queue[2],queued.queue[3]=tail,middle
    view:update()
    assert(not view.projection.stable and view.list.items[2].item==tail
        and view.list.items[view.list.selected].item==middle and not view.list.pressedCancel,
        'foreign interior reorder must rebuild rows and release a stale gesture')
    local replacement={Type='ProjectionFixture',toolkitQueueOperation={}}
    queued.queue[2]=replacement;view:update()
    assert(view.list.items[2].item==replacement,'same-size foreign replacement must replace the visible row')
    replacement.toolkitQueueOperation=operation;view:update()
    assert(#view.list.items==2 and view.list.items[1].header and view.list.items[1].last==2,
        'foreign retokening must merge the visible operation')
    replacement.toolkitQueueOperation={};view:update()
    assert(#view.list.items==3 and not view.list.items[1].header,'splitting a token must remove the former header')

    operation.toolkitBatch.lazy=true;view:update()
    assert(view.projection.stable and view.list.items[1].header,'live lazy metadata groups a stable singleton')
    local header=view.list.items[1]
    rows=view.list.items;view.list.pressedToggle=operation
    operation.toolkitBatch.completed=2;view:update()
    assert(view.list.items==rows and view.list.items[1]==header and view.list.pressedToggle==operation,
        'live completed counts must preserve stable collapsed rows and gestures')
    view.list.doDrawItem(view.list,0,header,false)
    assert(view.list.rightText.text=='UI_PZSurvivorToolkit_queue_action_progress(2,1)',
        'stable headers must draw the current completed count')
    view.expanded[operation]=true;view:update()
    assert(#view.list.items==4 and view.list.items[1].header and view.list.items[2].item==first)
    rows=view.list.items;view.list.pressedCancel=first
    queued.current=first;view:update()
    assert(view.projection.stable and view.list.items==rows and view.list.pressedCancel==first,
        'stable expanded rows preserve their gesture identities')
    operation.presentation.title='Changed live task';view:update()
    assert(view.projection.stable and view.list.items[1].task=='Changed live task' and not view.list.pressedCancel,
        'live title changes must update an otherwise stable expanded header')
    operation.toolkitBatch.lazy=false;operation.toolkitBatch.total=3;view:update()
    assert(view.list.items[1].header,'a live total keeps the singleton grouped after lazy work ends')
    operation.toolkitBatch.total=1;operation.toolkitBatch.completed=0;view:update()
    assert(#view.list.items==3 and not view.list.items[1].header,'a one-off batch must become a normal row')
    operation.toolkitBatch.completed=1;view:update()
    assert(view.list.items[1].header,'completed history keeps a live singleton batch grouped')
    local appended={Type='ProjectionFixture',toolkitQueueOperation={}}
    queued.queue[4]=appended;view:update()
    assert(view.list.items[#view.list.items].item==appended,'raw append must extend projected rows')
    queued.queue[4]=nil;view:update()
    assert(view.list.items[#view.list.items].item==middle,'raw tail removal must remove its projected row')
    queued.queue={tail};queued.current=tail;view:update()
    assert(#view.list.items==1 and view.list.items[1].item==tail and not hasEntry(view.expanded),
        'array replacement must release removed rows and expansion tokens')
    -- A late view change must advance across every skipped prefix row, including
    -- expanded children, before comparing/rebuilding the changed suffix.
    local prefixToken={presentation={rank=3,title='Prefix task'}}
    local lateToken={presentation={rank=3,title='Late task'}}
    local prefixFirst={Type='ProjectionFixture',toolkitQueueOperation=prefixToken}
    local prefixLast={Type='ProjectionFixture',toolkitQueueOperation=prefixToken}
    local separator={Type='ProjectionFixture',toolkitQueueOperation={}}
    local lateFirst={Type='ProjectionFixture',toolkitQueueOperation=lateToken}
    local lateLast={Type='ProjectionFixture',toolkitQueueOperation=lateToken}
    queued.queue={prefixFirst,prefixLast,separator,lateFirst,lateLast,tail};queued.current=tail
    view.expanded[prefixToken]=true
    view:update();view:update()
    assert(view.projection.stable and #view.list.items==6 and view.currentIndex==6
        and view.list.items[4].item==separator and view.list.items[5].task=='Late task'
        and view.list.items[6].item==tail)
    view.list.selected=6;view.list.pressedCancel=tail
    lateToken.presentation.title='Changed late task';view:update()
    assert(view.projection.stable and #view.list.items==6 and view.currentIndex==6
        and view.list.items[1].header and view.list.items[2].item==prefixFirst
        and view.list.items[3].item==prefixLast and view.list.items[4].item==separator
        and view.list.items[5].task=='Changed late task' and view.list.items[6].item==tail
        and view.list.selected==6 and not view.list.pressedCancel,
        'late title changes must preserve the skipped expanded prefix and trailing selection/current')
    view.expanded[lateToken]=true;view:update()
    assert(view.projection.stable and #view.list.items==8 and view.currentIndex==6
        and view.list.items[4].item==separator and view.list.items[5].header
        and view.list.items[6].item==lateFirst and view.list.items[7].item==lateLast
        and view.list.items[8].item==tail and view.list.selected==8,
        'late expansion must append at the proven prefix row count and retain the trailing row')
    rows=view.list.items;view.list.pressedCancel=tail;view:update()
    assert(view.list.items==rows and view.list.pressedCancel==tail,'stable expanded suffix must retain rows and gestures')
    view.expanded[lateToken]=nil;view:update()
    assert(view.projection.stable and #view.list.items==6 and view.list.items[5].header
        and view.list.items[6].item==tail and view.list.selected==6 and view.currentIndex==6,
        'late collapse must remove only its child rows and keep the native current index')
    view.list.previewText={};view.list.cancelFeedback={};view.list.pressedCancel=tail
    view:clearSnapshots()
    assert(not view.projection and not view.projectedRows and not view.projectedRowCount and not view.currentIndex
        and #view.list.items==0 and not hasEntry(view.expanded) and not view.list.pressedCancel
        and not view.list.previewText and not view.list.cancelFeedback,
        'snapshot cleanup releases native state, rows, expansions and gesture references')
    view:setVisible(false)
    local hiddenCalls=calls
    for frame=1,3 do view:update()end
    assert(calls==hiddenCalls and not view.projection and not view.projectedRows and not view.projectedRowCount and not view.currentIndex
        and #view.list.items==0 and not hasEntry(view.expanded),
        'native updates of a hidden root must not recreate released queue snapshots or rows')
    view:setVisible(true);view:update();view:update()
    assert(calls>hiddenCalls and view.projection.native and view.projection.stable
        and view.currentIndex==6 and view.list.items[#view.list.items].item==tail,
        'showing a previously hidden panel must rebuild the current live projection')
    toolkitQueueViewSnapshot,toolkitQueueViewCurrentIndex=savedCapture,savedCurrent
end
print('Queue projection fast path: foreign writes, live batch/title/expansion, stable gestures and cleanup passed with an API test double.')
-- Audited world work uses the native build stop/transaction path and resumes after urgent work.
load('client/BuildingObjects/TimedActions/ISBuildAction.lua')
local oldWorld = PZSurvivorToolkit.ActionQueueWorld
local removedTransactions, resumedCalls, rebuilt = {}, 0, nil
local acknowledgementClock = 0
getTimestampMs = function() return acknowledgementClock end
removeAction = function(character, transaction, cancelled)
    removedTransactions[#removedTransactions+1] = {transaction, cancelled}
end
local completeBuild = function() end
local function build(character)
    local action = ISBaseTimedAction.new(ISBuildAction, character)
    action.maxTime, action.transactionId, action.trustedBuild = 1, 42, true
    action.onCompleteFunc = completeBuild
    action.item = {ghostSprite=true, onTimedActionStop=function(self) self.stopped=true end}
    action.start = function() end
    action.isValid = function() return true end
    action.perform = function(self) ISBaseTimedAction.perform(self) end
    return action
end
PZSurvivorToolkit.ActionQueueWorld = {
    canResume = function(action)
        if action.mpBuild then return action.ack and action.ack.state == "started", "move_world_transaction" end
        return action.trustedBuild and action.onCompleteFunc == completeBuild
    end,
    buildAcknowledgement = function(action) return action.mpBuild and action.ack end,
    buildState = function(action, ack) return action.ack == ack and ack.state end,
    resume = function(action, ack)
        if action.mpBuild then assert(ack == action.ack and ack.state == "canceled") end
        assert(not action.character.actions[action.action], 'new command must wait for native Java removal')
        resumedCalls = resumedCalls + 1
        return ISQueueActionsAction:new(action.character, function(character)
            rebuilt = build(character)
            ISTimedActionQueue.add(rebuilt)
        end)
    end,
}
p=player();a=build(p);q=ISTimedActionQueue.add(a);frame(p)
b,c=leaf(p,'urgent-world'),book(p);ISTimedActionQueue.add(b);ISTimedActionQueue.add(c)
assert(not api.cancelReason(q,a) and api.move(q,b,a))
assert(q.current==a and q.queue[2]==b and resumedCalls==0)
q:tick();assert(resumedCalls==0 and q.current==a)
frame(p)
assert(resumedCalls==1 and q.current==b and #q.queue==3)
assert(a.item.stopped and a.item.ghostSprite==nil)
assert(#removedTransactions==1 and removedTransactions[1][1]==42 and removedTransactions[1][2]==true)
local deferred=q.queue[2]
assert(deferred.Type=='ISQueueActionsAction' and deferred.toolkitQueueOperation==a.toolkitQueueOperation)
assert(not rebuilt and q.queue[3]==c, 'world preparation must happen after the urgent operation')
b.action.done=true;frame(p);frame(p)
assert(rebuilt and rebuilt~=a and q.current==rebuilt and q.queue[2]==c)
assert(rebuilt.toolkitQueueOperation==a.toolkitQueueOperation and rebuilt.transactionId==42)
assert(rebuilt.action~=a.action and rebuilt.item.ghostSprite, 'fresh native action does not reuse cleared stop state')
-- Multiplayer building cannot be replayed before authoritative cancellation is known.
p=player();a=build(p);a.mpBuild=true;q=ISTimedActionQueue.add(a);frame(p)
b=book(p);ISTimedActionQueue.add(b)
assert(api.moveReason(q,b,a)=="move_world_transaction" and not api.move(q,b,a))
assert(q.queue[1]==a and q.queue[2]==b and not q.toolkitCancel and not a.action.stopped)
refresh();panel=ui[#ui];panel:update();list=panel.list
list.dragAction,list.dragging,list.dropTarget,list.dropAfter=b,true,a,false
list.dropRow=list.items[1];list.mouseX,list.mouseY=30,2
list.doDrawItem(list,0,list.items[1],false)
assert(list.items[1].tooltip:find("queue_move_world_transaction",1,true), "blocked drop must explain the actual target restriction")
list:clearGesture()
-- Matching terminal and Java removal may arrive in either order; completion never repeats world work.
for _, state in ipairs({'canceled', 'completed'}) do
    for _, first in ipairs({'terminal', 'removal'}) do
        p=player();a=build(p);a.mpBuild=true;a.ack={state='started'}
        q=ISTimedActionQueue.add(a);frame(p);b=book(p);c=leaf(p,'mp-tail')
        ISTimedActionQueue.add(b);ISTimedActionQueue.add(c)
        local before=resumedCalls
        assert(api.move(q,b,a) and q.toolkitOutcomeWait)
        if first=='terminal' then
            a.ack.state=state;q:tick()
            assert(q.current==a and resumedCalls==before, 'terminal must wait Java removal')
        else
            frame(p)
            assert(q.current==a and #q.queue==3 and resumedCalls==before, 'local stop must wait terminal')
            a.ack.state=state
        end
        frame(p)
        assert(q.current==b and not q.toolkitOutcomeWait and not q.toolkitCancel)
        if state=='canceled' then
            assert(resumedCalls==before+1 and q.queue[2].Type=='ISQueueActionsAction' and q.queue[3]==c)
        else
            assert(resumedCalls==before and q.queue[2]==c, 'server completion must never replay')
        end
        q:tick();assert(resumedCalls==before+(state=='canceled' and 1 or 0), 'duplicate ticks cannot resume twice')
    end
end
-- Native perform can happen after preemption but before stop/removal; hold its onCompleted callback.
p=player();a=build(p);a.mpBuild=true;a.ack={state='started'}
q=ISTimedActionQueue.add(a);frame(p);b=book(p);ISTimedActionQueue.add(b)
local before=resumedCalls
assert(api.move(q,b,a));a.ack.state='completed';a.action.completing=true
q:onCompleted(a)
assert(q.current==a and q.toolkitOutcomeWait.localCompleted, 'perform cannot start urgent work before Java removes current')
frame(p)
assert(q.current==b and resumedCalls==before and #q.queue==1)
-- Lost terminal, explicit clear, movement and death fail closed without replay or an indefinite wait.
for _, mode in ipairs({'timeout','clear','move','dead','respawn'}) do
    p=player();a=build(p);a.mpBuild=true;a.ack={state='started'}
    q=ISTimedActionQueue.add(a);frame(p);b=book(p);ISTimedActionQueue.add(b)
    before=resumedCalls;assert(api.move(q,b,a));frame(p)
    assert(q.current==a and q.toolkitOutcomeWait)
    if mode=='timeout' then acknowledgementClock=acknowledgementClock+30000
    elseif mode=='clear' then ISTimedActionQueue.clear(p)
    elseif mode=='move' then p.moving=true
    elseif mode=='dead' then p.dead=true
    elseif mode=='respawn' then activePlayer=player() end
    q:tick()
    assert(resumedCalls==before and not q.toolkitOutcomeWait and not q.toolkitCancel)
    if mode=='timeout' or mode=='clear' or mode=='move' then assert(#q.queue==0) end
end
-- Unknown callbacks and untracked build transactions retain native protection.
p=player();a=build(p);q=ISTimedActionQueue.add(a);frame(p);b=book(p);ISTimedActionQueue.add(b)
a.onCompleteFunc=function() error('unknown callback') end
assert(not api.move(q,b,a) and api.cancelReason(q,a)=='dependent')
a.onCompleteFunc=completeBuild;a.trustedBuild=nil
assert(not api.move(q,b,a) and api.cancelReason(q,a)=='dependent')
for _, mode in ipairs({'finish','clear','move','dead','respawn','dropped'}) do
    p=player();a=build(p);q=ISTimedActionQueue.add(a);frame(p)
    b=book(p);ISTimedActionQueue.add(b);local before=resumedCalls
    assert(api.move(q,b,a))
    if mode=='finish' then a.action.completing=true
    elseif mode=='clear' then ISTimedActionQueue.clear(p)
    elseif mode=='move' then p.moving=true
    elseif mode=='dead' then p.dead=true
    elseif mode=='respawn' then activePlayer=player()
    elseif mode=='dropped' then p.actions={} end
    frame(p)
    assert(resumedCalls==before and not q.toolkitCancel, 'world '..mode..' must not resurrect completed/aborted work')
end
PZSurvivorToolkit.ActionQueueWorld=oldWorld
-- Independent deferred targets retain selective cancellation with more world work behind them.
p=player();q=ISTimedActionQueue.add(book(p))
b=ISQueueActionsAction:new(p,worldCallback);b.toolkitWorldDismantle=true;b.toolkitWorldOperation='dismantle'
c=ISQueueActionsAction:new(p,worldCallback);c.toolkitWorldDismantle=true;c.toolkitWorldOperation='dismantle'
b.toolkitWorldTarget,c.toolkitWorldTarget={class='IsoObject'},{class='IsoObject'}
ISTimedActionQueue.add(b);ISTimedActionQueue.add(c)
assert(api.cancelOperation(q,b) and q.queue[2]==c, 'canceling the second door must preserve a third door command')
b=ISQueueActionsAction:new(p,worldCallback);b.toolkitWorldOperation='build'
ISTimedActionQueue.add(b);local another=ISQueueActionsAction:new(p,worldCallback);another.toolkitWorldOperation='build'
ISTimedActionQueue.add(another)
assert(api.cancelOperation(q,b) and q.queue[#q.queue]==another, 'independent waiting builds do not produce inventory inputs for later jobs')
print('World preemption: native build stop/transaction cleanup, lazy fresh preparation, unrelated tail, callback protection and stop races passed.')
-- Native MP scrap validity calls stop before reporting false when replication removes the target.
local priorWorld = PZSurvivorToolkit.ActionQueueWorld
PZSurvivorToolkit.ActionQueueWorld = {targetGone=function(action)
    return action.trackedScrap and not action:isValidObject()
end}
ISMoveableDefinitions={cheat=false}
isClient=function() return false end
local function disappearingScrap(character)
    local action=weld(character)
    action.trackedScrap=true
    action.object=action.moveProps.object
    action.square={getZ=function() return 0 end, getObjects=function()
        return {size=function() return action.gone and 0 or 1 end, get=function() return action.object end}
    end}
    action.isValid=ISMoveablesAction.isValid
    action.isAdjacentToAnySquare=function() return true end
    character.getSquare=function() return action.square end
    character.isMovablesCheat=function() return false end
    return action
end
p=player();a=disappearingScrap(p);b,c=book(p),leaf(p,'retained-after-replication')
q=ISTimedActionQueue.add(a);ISTimedActionQueue.add(b);ISTimedActionQueue.add(c);frame(p)
a.gone=true
assert(not a:isValid() and q.toolkitCancel==a and q.current==a and #q.queue==3)
assert(not a.moveProps.object.highlighted and p.stoppedSound==123)
a:stop();q:tick()
assert(q.current==a and q.queue[2]==b, 'duplicate native stop cannot start the next action before Java removal')
frame(p)
assert(q.current==b and q.queue[2]==c and not q.toolkitCancel and not q.toolkitResume)
assert(not p.actions[a.action] and p.actions[b.action], 'missing target is dropped without invoking scrap completion')
-- An object disappearing during preparation also skips its leaf before native start.
p=player();a=disappearingScrap(p);q=ISTimedActionQueue.add(a);b=book(p);ISTimedActionQueue.add(b)
a.gone=true;assert(not a:isValid() and q.toolkitCancel==a)
p.actions[a.action]=nil;q:tick();assert(q.current==b and not q.toolkitCancel)
for _,mode in ipairs({'moving','dead','disabled','callback','untracked','clear'}) do
    p=player();a=disappearingScrap(p);q=ISTimedActionQueue.add(a);b=book(p);ISTimedActionQueue.add(b);frame(p)
    a.gone=true
    if mode=='moving' then p.moving=true
    elseif mode=='dead' then p.dead=true
    elseif mode=='disabled' then enabled=false
    elseif mode=='callback' then a.onCompleteFunc=function() error('unknown callback invoked') end
    elseif mode=='untracked' then a.trackedScrap=nil
    elseif mode=='clear' then ISTimedActionQueue.clear(p) end
    if mode~='clear' then a:isValid() end
    p.actions[a.action]=nil;q:tick()
    assert(#q.queue==0 and not q.toolkitCancel, 'missing target '..mode..' must retain native abort behavior')
    enabled=true
end
PZSurvivorToolkit.ActionQueueWorld=priorWorld
print('Native missing scrap target: double-stop cleanup, delayed Java removal, retained tail and abort guards passed.')
-- VehicleRemove may precede Done; preserve only the owned native wreck's remaining work.
PZSurvivorToolkit.ActionQueueWorld={wreckTargetGone=function(action)
    return enabled and action.trackedWreck and action.vehicle:isRemovedFromWorld() and not action.onCompleteFunc
end}
local function disappearingWreck(character)
    local action=ISBaseTimedAction.new(ISRemoveBurntVehicle,character)
    action.trackedWreck,action.toolkitWorldOperation,action.maxTime,action.sound=true,'wreck',1,0
    action.vehicle={isRemovedFromWorld=function() return action.gone == true end}
    action.item={hasTag=function() return true end,getCurrentUses=function() return 10 end,setJobDelta=function() end}
    character.getPrimaryHandItem=function() return action.item end
    action.start=function() end
    action.complete=function() error('target removal must never replay wreck completion') end
    return action
end
p=player();a=disappearingWreck(p);q=ISTimedActionQueue.add(a);b,c=book(p),leaf(p,'after-wreck')
ISTimedActionQueue.add(b);ISTimedActionQueue.add(c);frame(p)
assert(api.cancelReason(q,a)=='dependent', 'removed-target recovery must not enable user cancellation')
a.gone=true;assert(not a:isValid());a:stop();a:stop();q:tick()
assert(q.current==a and q.toolkitCancel==a and q.queue[2]==b, 'duplicate stop waits for Java removal')
frame(p)
assert(q.current==b and q.queue[2]==c and not q.toolkitCancel and not p.actions[a.action])
for _,mode in ipairs({'moving','dead','disabled','callback','untracked','not-removed','clear'}) do
    p=player();a=disappearingWreck(p);q=ISTimedActionQueue.add(a);b=book(p);ISTimedActionQueue.add(b);frame(p)
    a.gone=mode~='not-removed'
    if mode=='moving' then p.moving=true
    elseif mode=='dead' then p.dead=true
    elseif mode=='disabled' then enabled=false
    elseif mode=='callback' then a.onCompleteFunc=function() error('unverified callback') end
    elseif mode=='untracked' then a.trackedWreck=nil
    elseif mode=='clear' then ISTimedActionQueue.clear(p) end
    if mode~='clear' then a:stop() end
    p.actions[a.action]=nil;q:tick()
    assert(#q.queue==0 and not q.toolkitCancel, 'wreck '..mode..' must keep native abort behavior')
    enabled=true
end
PZSurvivorToolkit.ActionQueueWorld=priorWorld
print('Native removed wreck: retained tail, delayed Java removal, duplicate stops and abort guards passed.')
-- Cancel an already-started group through its header, with native stop/removal before returns.
local function sourceContainer()
    return {isExistYet=function(self) return not self.gone end}
end
local function transfer(character, item, source, destination)
    local action = ISBaseTimedAction.new(ISInventoryTransferAction, character)
    action.item = item
    action.srcContainer, action.destContainer = source, destination
    action.transactionId = 0
    return action
end
ISInventoryTransferUtil = {newInventoryTransferAction=transfer}
local function borrowed(item, container)
    item.container=container
    item.getContainer=function(self) return self.container end
    item.getIsCraftingConsumed=function(self) return self.consumed==true end
    return item
end
-- Drag active shelf reading down once: preserve the intervening command order and return.
do
    local function scenario()
        local character=player()
        local read=book(character)
        local shelf=sourceContainer()
        borrowed(read.item,character.inventory)
        local returned=transfer(character,read.item,character.inventory,shelf)
        returned.allowMissingItems=true
        local queue
        operations.run(function() queue=ISTimedActionQueue.add(read);ISTimedActionQueue.add(returned) end)
        local power,insert,play=leaf(character,'power'),leaf(character,'insert'),leaf(character,'play')
        ISTimedActionQueue.add(power);ISTimedActionQueue.add(insert);ISTimedActionQueue.add(play)
        frame(character);character.pages=37
        return character,queue,read,returned,power,insert,play,shelf
    end
    local character,queue,read,returned,power,insert,play,shelf=scenario()
    local loweredPlan=observedReadOrder(queue,3,5)
    refresh();panel=ui[#ui];panel:update();list=panel.list
    assert(list.items[1].header and not api.moveReason(queue,read),'active reading header must be draggable')
    drag(1,#list.items,true)
    assert(queue.current==read and queue.queue[2]==power and queue.queue[3]==insert
        and queue.queue[4]==play and queue.queue[5]==returned and queue.toolkitResume==play)
    assert(not api.move(queue,read,power),'stop in progress rejects a second edit')
    queue:tick();assert(queue.current==read and #queue.queue==5,'no construction before native removal')
    frame(character)
    local resumed=queue.queue[4]
    assert(queue.current==power and resumed~=read and resumed.item==read.item and resumed.startPage==37
        and resumed.toolkitQueueOperation==returned.toolkitQueueOperation and queue.queue[5]==returned)
    local first,last=operations.bounds(queue,resumed)
    assert(first==4 and last==5,'resumed reading and shelf return stay one contiguous operation')
    matchesResumedOrder(loweredPlan,queue,resumed)
    for _,command in ipairs({power,insert,play}) do
        assert(queue.current==command);command.action.done=true;frame(character)
    end
    assert(queue.current==resumed and read.item:getContainer()==character.inventory,'return cannot run before continued reading')
    resumed.action.done=true;frame(character)
    assert(queue.current==returned);returned.action.done=true;frame(character)
    assert(#queue.queue==0 and read.item:getContainer()==shelf,'return the original book once')

    for _,mode in ipairs({'missing-book','missing-shelf','changed-callback'}) do
        character,queue,read,returned,power,insert,play,shelf=scenario()
        assert(api.move(queue,read,play,true));frame(character)
        local resumed=queue.queue[4]
        if mode=='missing-shelf' then shelf.gone=true
        else character.inventory.items[read.item:getID()]=nil;read.item.container=nil end
        if mode=='changed-callback' then
            resumed.onCompleteFunc=function()error('unknown callback must not be suppressed')end
            queue.queue={play,resumed,returned};queue.current=play
            PZSurvivorToolkit.ActionQueueReading.skipUnavailable(queue)
            assert(queue.queue[2]==resumed,'unknown callback preserves native failure behavior')
        else
            for _,command in ipairs({power,insert,play}) do command.action.done=true;frame(character) end
            if mode=='missing-book' then assert(#queue.queue==0,'missing book skips only marked read/return without recreation')
            else
                assert(queue.current==resumed);resumed.action.done=true;frame(character)
                assert(#queue.queue==0 and read.item:getContainer()==character.inventory,'lost shelf keeps book carried')
            end
        end
    end

    -- Dropping above a target crosses only earlier whole operations; dropping on oneself is a no-op.
    character,queue,read,returned,power,insert,play=scenario()
    assert(api.move(queue,read,returned,true) and not queue.toolkitCancel)
    assert(api.move(queue,read,play,false));frame(character)
    assert(queue.queue[1]==power and queue.queue[2]==insert and queue.queue[3].item==read.item
        and queue.queue[4]==returned and queue.queue[5]==play)
    for _,mode in ipairs({'callback','shared-book','linked-tape','split','started','unknown'}) do
        character,queue,read,returned,power,insert,play=scenario()
        if mode=='callback' then returned.onCompleteFunc=function()end
        elseif mode=='shared-book' then local copy=book(character);copy.toolkitQueueOperation=insert.toolkitQueueOperation;queue.queue[4]=copy
        elseif mode=='linked-tape' then insert.item=read.item
        elseif mode=='split' then play.toolkitQueueOperation=read.toolkitQueueOperation
        elseif mode=='started' then insert.action={}
        elseif mode=='unknown' then insert.Type='UnknownDeviceAction' end
        assert(not api.move(queue,read,play,true) and queue.current==read and not queue.toolkitCancel,
            'demotion must reject '..mode)
    end
    -- A Host receipt gates reconstruction, and a changed reader constructor cannot be invoked late.
    local ack=PZSurvivorToolkit.ActionQueueAcknowledgements
    for _,outcome in ipairs({'canceled','completed','rejected','changed-constructor'}) do
        character,queue,read,returned,power,insert,play=scenario()
        local receipt={state='started'}
        PZSurvivorToolkit.ActionQueueAcknowledgements=withReceipt(ack,
            function(action) if action==read then return receipt end end,
            function() return receipt.state end)
        assert(api.move(queue,read,play,true));frame(character)
        assert(queue.current==read and #queue.queue==5)
        local constructor=ISReadABook.new
        if outcome=='changed-constructor' then ISReadABook.new=function()error('changed constructor must not run')end end
        receipt.state=outcome=='changed-constructor' and 'canceled' or outcome
        queue:tick();ISReadABook.new=constructor
        assert(queue.current==power and queue.queue[2]==insert and queue.queue[3]==play)
        if outcome=='canceled' then assert(#queue.queue==5 and queue.queue[4].item==read.item and queue.queue[5]==returned)
        else assert(#queue.queue==4 and queue.queue[4]==returned,'terminal action cannot be replayed') end
        queue:tick();assert(queue.current==power,'duplicate terminal must not replay or advance')
    end
    PZSurvivorToolkit.ActionQueueAcknowledgements=ack
    print('Active reading demotion: UI drag, ordered range, saved pages, shelf return, dependencies and Host terminal races passed.')
end
-- Walking must not erase a successful native transfer's deferred completion boundary.
do
    local Lifecycle=PZSurvivorToolkit.ActionQueueLifecycle
    local previousClient=isClient
    for _,client in ipairs({false,true}) do
        isClient=function() return client end
        for _,movement in ipairs({'moving','pressed'}) do
            local character=player()
            local item=book(character).item
            local source=sourceContainer();borrowed(item,source)
            local pickup=transfer(character,item,source,character.inventory)
            pickup.stopOnWalk=false
            local followup=book(character)
            local starts=0
            local startAction=character.StartAction
            character.StartAction=function(self,native)
                if native.table==followup then starts=starts+1 end
                return startAction(self,native)
            end
            local queue=ISTimedActionQueue.add(pickup);ISTimedActionQueue.add(followup)
            frame(character)
            assert(pickup.action.started and not followup.action,'transfer must start before native completion')
            assert(Lifecycle.begin(pickup,'perform'))
            pickup:perform()
            assert(queue.current==pickup and queue.queue[1]==pickup and not followup.action,
                'native perform must defer followup until callbacks and Java removal finish')
            Lifecycle.finish(pickup,'perform',true)
            if not client then
                assert(Lifecycle.begin(pickup,'complete'))
                Lifecycle.finish(pickup,'complete',true)
            end
            if movement=='moving' then character.moving=true
            else character.pressedMovement=function() return true end end
            queue:tick()
            assert(queue.current==pickup and not followup.action and starts==0,
                'walking transfer must wait while its completed Java action is still present')
            character.actions[pickup.action]=nil
            queue:tick()
            assert(queue.current==followup and #queue.queue==1 and starts==1 and followup.action
                and item:getContainer()==character.inventory,
                (client and 'MP' or 'SP')..' '..movement..' lost a successful walking transfer completion')
            queue:tick();queue:tick()
            assert(queue.current==followup and starts==1 and #queue.queue==1,
                'walking completion must start the original followup exactly once')
        end
        for _,abort in ipairs({'reset','clear','stop'}) do
            local character=player()
            local item=book(character).item
            local source=sourceContainer();borrowed(item,source)
            local pickup=transfer(character,item,source,character.inventory)
            pickup.stopOnWalk=false
            local followup=book(character)
            local queue=ISTimedActionQueue.add(pickup);ISTimedActionQueue.add(followup)
            frame(character)
            assert(Lifecycle.begin(pickup,'perform'))
            pickup:perform()
            if abort=='reset' then queue:resetQueue()
            elseif abort=='clear' then queue:clearQueue()
            else pickup:stop() end
            Lifecycle.finish(pickup,'perform',true)
            character.actions[pickup.action]=nil;character.moving=true
            queue:tick()
            -- Native clearQueue empties the queue without clearing its current pointer.
            assert(#queue.queue==0 and queue.current~=followup and not followup.action and Lifecycle.flush(queue)==nil,
                abort..' must invalidate deferred completion rather than resurrecting its followup')
        end
    end
    isClient=previousClient
end
print('Walking native completion: SP/MP callbacks, movement input, Java removal, single followup start and explicit abort guards passed.')
-- Skip unavailable successors without undoing completed pickups or starting returns.
for _,family in ipairs({'ActionQueueGenerators','ActionQueueFire'}) do
    local previous=PZSurvivorToolkit[family]
    for _,sameOperation in ipairs({false,true}) do
        p=player()
        local blocker,missing,linked,ending=book(p),leaf(p,'unavailable successor'),leaf(p,'linked successor'),leaf(p,'independent tail')
        local bag=sourceContainer()
        local item=borrowed(book(p).item,sameOperation and p.inventory or bag)
        local originalReturn=transfer(p,item,p.inventory,bag);originalReturn.allowMissingItems=true
        missing.isValidStart=function() return family=='ActionQueueFire' end
        missing.isValid=function() error('an unavailable successor must never reach native validation') end
        if not sameOperation then q=ISTimedActionQueue.add(blocker) end
        operations.run(function()
            if sameOperation then q=ISTimedActionQueue.add(blocker) end
            ISTimedActionQueue.add(missing);ISTimedActionQueue.addAfter(missing,linked);ISTimedActionQueue.add(originalReturn)
        end)
        ISTimedActionQueue.add(ending);frame(p)
        local token=missing.toolkitQueueOperation
        if sameOperation then token.toolkitPickups={[item]=bag} end
        PZSurvivorToolkit[family]={canSkip=function(action) return action==missing end}
        blocker.action.forceStop=function() error('completion must not stop its already-finished owner') end
        blocker.action.done=true;frame(p)
        assert(token.toolkitCancelled and not missing.action and not linked.action and not originalReturn.action
            and not blocker.action.stopping and not ending.toolkitQueueOperation.toolkitCancelled,
            'an audited unavailable successor must drop its linked operation without stopping the finished owner or independent tail')
        if sameOperation then
            assert(#q.queue==1 and q.current==ending and item.container==p.inventory,
                'an unavailable body must keep its paid pickup carried and start only the independent tail')
        else
            assert(#q.queue==1 and q.current==ending and item.container==bag,
                'a separate unavailable operation must not discard the independent native tail')
        end
    end
    for _,mode in ipairs({'unknown','disabled','allocated','unknown-child'}) do
        p=player()
        local blocker,missing,ending=book(p),leaf(p,'protected invalid successor'),leaf(p,'native reset tail')
        missing.isValidStart=function() return false end
        operations.run(function()
            q=ISTimedActionQueue.add(blocker);ISTimedActionQueue.add(missing)
            if mode=='unknown-child' then
                local child=leaf(p,'foreign linked child');child.onCompleteFunc=function() error('foreign callback must not run') end
                ISTimedActionQueue.addAfter(missing,child)
            end
        end)
        ISTimedActionQueue.add(ending);frame(p)
        if mode=='allocated' then missing.action=LuaTimedActionNew.new(missing) end
        enabled=mode~='disabled'
        PZSurvivorToolkit[family]={canSkip=function(action) return mode~='unknown' and action==missing end}
        blocker.action.done=true;frame(p)
        assert(#q.queue==0 and q.current==nil and not ending.action,
            mode..' invalid successor must retain native reset semantics')
        enabled=true
    end
    PZSurvivorToolkit[family]=previous
end
p=player();a,b,d=book(p),book(p),book(p)
local bag=sourceContainer();borrowed(a.item,bag)
pickup=transfer(p,a.item,bag,p.inventory)
restore=transfer(p,a.item,p.inventory,bag);restore.allowMissingItems=true
operations.run(function()
    q=ISTimedActionQueue.add(pickup);ISTimedActionQueue.add(a);ISTimedActionQueue.add(b);ISTimedActionQueue.add(restore)
end)
ISTimedActionQueue.add(d);frame(p);pickup.action.done=true;frame(p);frame(p)
assert(q.current==a and a.item.container==p.inventory and a.toolkitQueueOperation.toolkitPickups[a.item]==bag)
refresh();panel=ui[#ui];panel:update();list=panel.list
local header=list.items[1];assert(header.header)
local cancelX,cancelY=list:cancelX()+12,list:topOfItem(1)+16
list:onMouseDown(cancelX,cancelY);list:onMouseUp(cancelX,cancelY)
assert(q.toolkitCancel==a and q.toolkitGroupCancel and q.current==a and #q.queue==4)
q:tick();assert(q.current==a and not restore.action)
frame(p)
assert(q.current==d and #q.queue==1 and not q.toolkitGroupCancel and not q.toolkitCancel
    and not restore.action and not b.action and not p.actions[a.action] and a.item.container==p.inventory,
    'header cancellation must stop the body, discard its unstarted returns and keep the paid pickup carried')
-- A running pickup finishes its native transaction before the cancelled body is discarded.
p=player();a,d=book(p),book(p);bag=sourceContainer();borrowed(a.item,bag)
pickup=transfer(p,a.item,bag,p.inventory)
operations.run(function() q=ISTimedActionQueue.add(pickup);ISTimedActionQueue.add(a) end)
ISTimedActionQueue.add(d);frame(p)
assert(api.cancelOperation(q,a) and q.toolkitGroupCancel and not q.toolkitCancel and not pickup.action.stopping)
assert(api.cancelOperationReason(q,a)=='stopping' and not api.move(q,d,pickup))
pickup.action.done=true;frame(p)
assert(not a.action and q.current==d and #q.queue==1 and a.item.container==p.inventory
    and not q.toolkitGroupCancel and not q.toolkitCancel,
    'completed pickup cancellation must retain the actual destination without inventing a return')
-- Completed outputs/consumed inputs are not recreated; removed containers leave surviving items carried.
for _, mode in ipairs({'consumed','missing-source','completion-race','ordinary-clear','movement','death'}) do
    p=player();a,b,d=book(p),book(p),book(p);bag=sourceContainer();borrowed(a.item,p.inventory)
    operations.run(function() q=ISTimedActionQueue.add(a);ISTimedActionQueue.add(b) end)
    a.toolkitQueueOperation.toolkitPickups={[a.item]=bag}
    ISTimedActionQueue.add(d);frame(p)
    assert(api.cancelOperation(q,a))
    if mode=='consumed' then a.item.consumed=true
    elseif mode=='missing-source' then bag.gone=true
    elseif mode=='completion-race' then a.action.completing=true;a.item.consumed=true
    elseif mode=='ordinary-clear' then ISTimedActionQueue.clear(p)
    elseif mode=='movement' then p.moving=true
    elseif mode=='death' then p.dead=true end
    frame(p)
    if mode=='ordinary-clear' or mode=='movement' or mode=='death' then
        assert(#q.queue==0 and not q.toolkitGroupCancel and not q.toolkitCancel, mode.." count="..#q.queue.." group="..tostring(q.toolkitGroupCancel).." cancel="..tostring(q.toolkitCancel))
    else
        assert(q.current==d and #q.queue==1 and not b.action and a.item.container==p.inventory, mode)
    end
end
-- An ordinary native return has no former synthetic-cleanup stop exemption.
p=player();a,d=book(p),book(p);bag=sourceContainer();borrowed(a.item,p.inventory)
local returned=transfer(p,a.item,p.inventory,bag);returned.allowMissingItems=true
operations.run(function() q=ISTimedActionQueue.add(a);ISTimedActionQueue.add(returned) end)
ISTimedActionQueue.add(d);frame(p);a.action.done=true;frame(p)
assert(q.current==returned and not d.action,'successful work must retain its exact queued native return')
frame(p);returned:forceStop();frame(p)
assert(#q.queue==0 and not d.action and a.item.container==p.inventory,
    'an ordinary failed native return must retain native queue reset and leave its item carried')
print('Started-operation cancellation: header, native stop ordering, paid pickup endpoints, consumed inputs, completion races, abort guards and ordinary native-return failure passed.')

-- A mod cannot opt an active preparation into cancellation by copying a native Type.
p=player();a=book(p);bag=sourceContainer();borrowed(a.item,bag)
pickup=transfer(p,a.item,bag,p.inventory)
operations.run(function() q=ISTimedActionQueue.add(pickup);ISTimedActionQueue.add(a) end)
frame(p);local nativePerform=pickup.perform
pickup.perform=function() error('unverified preparation') end
assert(api.cancelOperationReason(q,a)=='operation_dependent' and not api.cancelOperation(q,a))
pickup.perform=nativePerform
PZSurvivorToolkit.BulkActions.guardTransfer(pickup)
assert(not api.cancelOperationReason(q,a), 'the exact Toolkit pickup guard remains supported')
PZSurvivorToolkit.BulkActions.guardTransfer(pickup)
assert(not api.cancelOperationReason(q,a), 'repeated guards must retain exact native stop support')
local safeCompletion = pickup.onCompleteFunc
local foreignCompletion = function() end
pickup.onCompleteFunc = foreignCompletion
PZSurvivorToolkit.BulkActions.guardTransfer(pickup)
assert(pickup.onCompleteFunc == foreignCompletion, 'a later owner keeps its completion callback')
assert(api.cancelOperationReason(q,a) == 'operation_dependent' and not api.cancelOperation(q,a),
    'an unknown completion callback must remain opaque after reapplying the guard')
pickup.onCompleteFunc = safeCompletion

-- Native MP object replacement updates action fields, but pickup-token keys retain the old object.
local function replacementItem(character, original, container)
    local replacement = book(character).item
    character.inventory.items[replacement:getID()] = nil
    replacement.id = original:getID()
    borrowed(replacement, container)
    character.inventory.items[replacement:getID()] = replacement
    return replacement
end
p=player();a,b,d=book(p),book(p),book(p);bag=sourceContainer()
local original=borrowed(a.item,nil)
local replacement=replacementItem(p,original,p.inventory)
a.item=replacement
restore=transfer(p,replacement,p.inventory,bag);restore.allowMissingItems=true
operations.run(function() q=ISTimedActionQueue.add(a);ISTimedActionQueue.add(b);ISTimedActionQueue.add(restore) end)
a.toolkitQueueOperation.toolkitPickups={[original]=bag}
ISTimedActionQueue.add(d);frame(p)
assert(api.cancelOperation(q,a));frame(p)
returned=q.current
assert(returned==d and #q.queue==1 and not restore.action and not b.action
    and replacement.container==p.inventory and original.container==nil,
    'cancellation must keep the live replacement carried without reviving the stale item or native return')
-- A stale pickup-token key cannot synthesize a return for an unfinished body.
p=player();a,b,d=book(p),book(p),book(p);bag=sourceContainer()
original=borrowed(a.item,nil)
replacement=replacementItem(p,original,p.inventory);a.item=replacement
operations.run(function() q=ISTimedActionQueue.add(a);ISTimedActionQueue.add(b) end)
a.toolkitQueueOperation.toolkitPickups={[original]=bag}
ISTimedActionQueue.add(d);frame(p)
assert(api.cancelOperation(q,a));frame(p)
returned=q.current
assert(returned==d and #q.queue==1 and not b.action and replacement.container==p.inventory and original.container==nil,
    'pickup-only stale reference must keep the replacement at its actual endpoint and preserve the independent tail')
for _, mode in ipairs({'absent','consumed','nested'}) do
    p=player();a,b,d=book(p),book(p),book(p);bag=sourceContainer()
    original=borrowed(a.item,nil)
    replacement=replacementItem(p,original,p.inventory);a.item=replacement
    operations.run(function() q=ISTimedActionQueue.add(a);ISTimedActionQueue.add(b) end)
    a.toolkitQueueOperation.toolkitPickups={[original]=bag}
    ISTimedActionQueue.add(d);frame(p)
    if mode=='absent' then p.inventory.items[replacement:getID()]=nil
    elseif mode=='consumed' then replacement.consumed=true
    elseif mode=='nested' then replacement.container=sourceContainer() end
    assert(api.cancelOperation(q,a));frame(p)
    assert(q.current==d and #q.queue==1 and original.container==nil,
        mode .. ': resolve only surviving direct-root items; preserve unrelated work')
end

-- Different native objects with the same ID retain cancellation and reorder dependencies.
p=player();a,b,d=book(p),book(p),book(p)
original=b.item;replacement=replacementItem(p,original,p.inventory);d.item=replacement
q=ISTimedActionQueue.add(a);ISTimedActionQueue.add(b);ISTimedActionQueue.add(d)
assert(api.cancelOperationReason(q,b)=='operation_shared_item')
assert(api.moveReason(q,b,d,true)=='move_shared_item')
p=player();a,b,d=book(p),book(p),book(p);bag=sourceContainer()
original=borrowed(book(p).item,nil);replacement=replacementItem(p,original,p.inventory);d.item=replacement
q=ISTimedActionQueue.add(a);ISTimedActionQueue.add(b);b.toolkitQueueOperation.toolkitPickups={[original]=bag}
ISTimedActionQueue.add(d)
assert(api.cancelOperationReason(q,b)=='operation_shared_item', 'completed pickup dependencies also use stable IDs')

-- UI callback owners are dependency objects, not InventoryItems with native IDs.
local previousCraft=PZSurvivorToolkit.ActionQueueCraft
PZSurvivorToolkit.ActionQueueCraft={supports=function(action) return action.owner~=nil end,
    futureResources=function() end,
    collectItems=function(action, items)
        if action.owner then items[action.owner]=true;return true,true end
        return false,false
    end}
p=player();a,b,d=book(p),book(p),book(p)
local owner={getID=function() error('UI owners must retain reference identity') end}
b.owner,d.owner=owner,owner
q=ISTimedActionQueue.add(a);ISTimedActionQueue.add(b);ISTimedActionQueue.add(d)
assert(api.cancelOperationReason(q,b)=='operation_shared_item' and api.moveReason(q,b,d,true)=='move_shared_item')
d.owner={getID=owner.getID}
assert(not api.cancelOperationReason(q,b) and not api.moveReason(q,b,d,true), 'different UI owners stay independent')
PZSurvivorToolkit.ActionQueueCraft=previousCraft
print('Stable item IDs: cancelled pickup replacements stay carried, absent/consumed/nested items, same-ID dependencies and UI-owner identities passed.')

-- Standard native actions use the same outcome gate as custom build synchronization.
local realAcknowledgements = PZSurvivorToolkit.ActionQueueAcknowledgements
for _, outcome in ipairs({'canceled', 'completed', 'rejected'}) do
    p=player();a=book(p);b=leaf(p,'urgent-native-outcome');c=book(p)
    q=ISTimedActionQueue.add(a);ISTimedActionQueue.add(b);ISTimedActionQueue.add(c);frame(p)
    local receipt={state='started'}
    PZSurvivorToolkit.ActionQueueAcknowledgements=withReceipt(realAcknowledgements,
        function(action) if action==a then return receipt end end,
        function(action, record) if action==a and record==receipt then return record.state end end)
    assert(api.move(q,b,a) and q.toolkitOutcomeWait.generic)
    frame(p)
    assert(q.current==a and q.toolkitCancelStopped and not p.actions[a.action],
        'local stop/removal must still wait for the standard server outcome')
    receipt.state=outcome
    q:tick()
    assert(q.current==b and not q.toolkitOutcomeWait and not q.toolkitCancel)
    assert(#q.queue==(outcome=='canceled' and 3 or 2), 'only confirmed cancellation may replay reading')
    if outcome=='canceled' then
        assert(q.queue[2]~=a and q.queue[2].Type=='ISReadABook' and q.queue[2].item==a.item and q.queue[3]==c)
    else assert(q.queue[2]==c, 'completed/rejected effect was replayed') end
end
PZSurvivorToolkit.ActionQueueAcknowledgements=realAcknowledgements
print('Generic native outcomes: local stop/removal waits for receipt; only canceled resumes, completed/rejected preserve independent tail without replay.')

-- An expired workout can send native stop before its server started message arrives.
-- Keep the stopped Lua action current so only the ordinary sealed receipt may advance it.
do
    local originalAcknowledgements=PZSurvivorToolkit.ActionQueueAcknowledgements
    for _,scenario in ipairs({'late-start','late-terminal','timeout','native','transaction','kind','generation'}) do
        p=player();a,b,c=leaf(p,'stopped-workout'),leaf(p,'restore-equipment'),leaf(p,'independent-tail')
        q=ISTimedActionQueue.add(a);ISTimedActionQueue.add(b);ISTimedActionQueue.add(c);frame(p)
        a.toolkitNativeTransaction,a.toolkitNativeKind=42,'ISFitnessAction'
        local receipt
        PZSurvivorToolkit.ActionQueueAcknowledgements=withReceipt(originalAcknowledgements,
            function(action) if action==a then return receipt end end,
            function(action, record) if action==a and record and record==receipt then return record.state end end)
        q.toolkitCancel=a
        q.toolkitOutcomeWait={generic=true,deadline=acknowledgementClock+30000,pendingStart={
            native=a.action,transaction=42,kind='ISFitnessAction',generation=q.toolkitOperationGeneration or 0}}
        local wait=q.toolkitOutcomeWait
        local before=#completions
        a:forceStop();frame(p)
        assert(q.current==a and #q.queue==3 and q.toolkitCancelStopped and not p.actions[a.action]
            and #completions==before,'native removal advanced cleanup before late authoritative receipt')
        if scenario=='late-start' or scenario=='late-terminal' then
            receipt={state=scenario=='late-start' and 'started' or 'canceled'}
            q:tick()
            assert(wait.acknowledgement==receipt and not wait.pendingStart,'late receipt was not captured by current stopped action')
            if scenario=='late-start' then
                assert(q.current==a and #completions==before,'started receipt advanced stopped workout before terminal')
                receipt.state='canceled';q:tick()
            end
            assert(q.current==b and not q.toolkitOutcomeWait and #completions==before,'late terminal lost cleanup or replayed workout')
            frame(p);b.action.done=true;frame(p)
            assert(q.current==c and completions[#completions]=='restore-equipment','required cleanup did not precede independent tail')
        else
            if scenario=='timeout' then acknowledgementClock=wait.deadline
            elseif scenario=='native' then a.action=LuaTimedActionNew.new(a)
            elseif scenario=='transaction' then a.toolkitNativeTransaction=43
            elseif scenario=='kind' then a.toolkitNativeKind='other'
            elseif scenario=='generation' then q.toolkitOperationGeneration=(q.toolkitOperationGeneration or 0)+1 end
            q:tick()
            assert(#q.queue==0 and not q.toolkitOutcomeWait and #completions==before,
                'uncertain or stale late receipt wait advanced work instead of resetting safely: '..scenario)
        end
    end
    PZSurvivorToolkit.ActionQueueAcknowledgements=originalAcknowledgements
end
print('Late started receipts: native stop is immediate; cleanup/tail wait for terminal and stale identity/timeouts fail closed.')


-- A replicated BBQ effect can invalidate native isValid() before local completion/Done arrives.
do
    load('shared/TimedActions/ISBBQLightFromPetrol.lua')
    local previousFire, previousClient = PZSurvivorToolkit.ActionQueueFire, isClient
    local previousEvent = Events.OnServerCommand.Add
    local receive
    Events.OnServerCommand.Add=function(callback) receive=callback end
    assert(loadfile(ProjectRoot .. '/PZSurvivorToolkit/42/media/lua/client/PZSurvivorToolkit/ActionQueueAcknowledgements.lua'))()
    Events.OnServerCommand.Add=previousEvent
    isClient=function() return true end
    local oldGlobals, oldChange=ZomboidGlobals, IsoObjectChange
    ZomboidGlobals, IsoObjectChange={LightFromPetrolAmount=.1}, {STATE='state'}
    local serial=0
    local function setup(uses, supported)
        serial=serial+1
        local character=player()
        function character:getOnlineID() return 100 end
        function character:stopOrTriggerSound() end
        function character.inventory:contains(item) return item:getContainer()==self end
        local source=sourceContainer()
        local petrol, matches=borrowed(book(character).item,character.inventory),borrowed(book(character).item,character.inventory)
        local fluid={amount=2,getAmount=function(self) return self.amount end,
            adjustAmount=function(self,value) self.amount=value end}
        petrol.getFluidContainer=function() return fluid end
        petrol.getCurrentUsesFloat=function() return fluid.amount end
        matches.uses=uses
        matches.getCurrentUsesFloat=function(self) return self.uses end
        matches.UseAndSync=function(self) self.uses=self.uses-1;if self.uses==0 then self.container=nil end end
        local bbq={lit=false,gone=false,getObjectIndex=function(self) return self.gone and -1 or 1 end,
            isLit=function(self) return self.lit end,hasFuel=function() return true end,
            turnOn=function(self) self.lit=true end,sendObjectChange=function() end}
        local ignition=ISBBQLightFromPetrol:new(character,bbq,matches,petrol)
        ignition.ignoreHandsWounds=true
        local originalReturn=transfer(character,matches,character.inventory,source)
        originalReturn.allowMissingItems=true
        local queue
        operations.run(function() queue=ISTimedActionQueue.add(ignition);ISTimedActionQueue.add(originalReturn) end)
        local token=ignition.toolkitQueueOperation
        token.toolkitPickups={[petrol]=source,[matches]=source}
        local reader=book(character);ISTimedActionQueue.add(reader)
        -- The native action is already started; its real isValid/complete/stop callbacks are exercised below.
        ignition.action.started=true
        ignition.toolkitNativeTransaction,ignition.toolkitNativeKind=serial,'ISBBQLightFromPetrol'
        local args={protocol=1,player=100,transaction=serial,kind=ignition.toolkitNativeKind,
            token=string.format('00000000-0000-0000-0000-%012x',serial),state='started'}
        local function receipt(state) args.state=state;receive('PZSurvivorToolkitActions','State',args) end
        if supported~=false then receipt('started') end
        PZSurvivorToolkit.ActionQueueFire={
            canSkip=function(action) return action==ignition and not action.onCompleteFunc and not action:isValid() end,
            skipUnavailableReturns=function(q,current)
                if current==ignition and q.queue[2]==originalReturn and not character.inventory:contains(matches) then
                    table.remove(q.queue,2)
                end
            end,
        }
        assert(ignition:isValid())
        return character,queue,ignition,originalReturn,reader,token,source,petrol,matches,fluid,bbq,receipt
    end
    for _,scenario in ipairs({'completed-last-use','completed-return','canceled','rejected','unsupported','stale','token-changed','timeout','disabled','moving','unknown-callback'}) do
        local character,queue,ignition,originalReturn,reader,token,source,petrol,matches,fluid,bbq,receipt=
            setup(scenario=='completed-return' and 2 or 1,scenario~='unsupported')
        local completed=scenario=='completed-last-use' or scenario=='completed-return'
        if completed then assert(ignition:complete());assert(bbq.lit and fluid.amount==1.9)
        else bbq.gone=true end
        assert(not ignition:isValid(),'real native BBQ validity must reject the replicated effect/removed target')
        if scenario=='disabled' then enabled=false
        elseif scenario=='moving' then character.moving=true
        elseif scenario=='unknown-callback' then ignition.onCompleteFunc=function() end end
        -- Native Java stop calls Lua before removing the action from characterActions.
        ignition:stop()
        if scenario=='disabled' or scenario=='moving' or scenario=='unknown-callback' then
            assert(#queue.queue==0,'unaudited/disabled/moving stops retain native reset')
        elseif scenario=='unsupported' then
            assert(token.toolkitCancelled and queue.toolkitGroupCancel,'no receipt retains conservative group cleanup')
        else
            assert(queue.toolkitOutcomeWait and not token.toolkitCancelled and not queue.toolkitGroupCancel,
                'correlated stop must wait before canceling a possibly completed Fire operation')
            if scenario=='completed-return' then receipt('completed') end
            queue:tick()
            assert(queue.current==ignition and not originalReturn.action and not reader.action,
                'terminal ACK alone must not cross the native removal boundary')
        end
        character.actions[ignition.action]=nil
        if scenario=='stale' then queue.toolkitOperationGeneration=(queue.toolkitOperationGeneration or 0)+1
        elseif scenario=='token-changed' then ignition.toolkitQueueOperation={}
        elseif scenario=='timeout' then acknowledgementClock=acknowledgementClock+30000
        elseif scenario~='unsupported' and scenario~='disabled' and scenario~='moving' and scenario~='unknown-callback' then
            receipt(completed and 'completed' or scenario)
        end
        queue:tick()
        if completed then
            assert(not token.toolkitCancelled and petrol.container==character.inventory and fluid.amount==1.9,
                'completed server effect must keep spent petrol carried without group rollback')
            if scenario=='completed-return' then
                assert(queue.current==originalReturn and originalReturn.toolkitQueueOperation==token,
                    'completed ACK must preserve the original native return and operation token')
                originalReturn.action.done=true;frame(character)
                assert(matches.container==source)
            end
            assert(queue.current==reader and not queue.toolkitOutcomeWait and not queue.toolkitGroupCancel)
            frame(character);reader.action.done=true;frame(character)
            assert(#queue.queue==0,'independent reading must finish after completed Fire effects and native returns')
        elseif scenario=='canceled' or scenario=='rejected' or scenario=='unsupported' then
            assert(token.toolkitCancelled and not originalReturn.action and queue.current==reader and #queue.queue==1
                and petrol.container==character.inventory and matches.container==character.inventory and fluid.amount==2,
                'canceled/rejected effects must keep paid pickups carried without spending fuel or inventing returns')
        else assert(#queue.queue==0 and not queue.toolkitOutcomeWait,'stale/unsupported ownership must not replay work') end
        enabled=true
    end
    PZSurvivorToolkit.ActionQueueFire=previousFire
    PZSurvivorToolkit.ActionQueueAcknowledgements=realAcknowledgements
    isClient,ZomboidGlobals,IsoObjectChange=previousClient,oldGlobals,oldChange
end
print('Native BBQ stop race: correlated outcomes, native removal, completed-work returns, canceled pickup endpoints and independent reading passed.')

-- Recovery remains reachable after a whole clear, without stale press/release IDs.
do
    local saved={id=101,count=2,skipped=1};local restored,forgotten
    local previousRecovery=PZSurvivorToolkit.ActionQueueRecovery
    PZSurvivorToolkit.ActionQueueRecovery={
        info=function()return saved end,
        preview=function()return saved and {id=saved.id,count=saved.count,available=true}end,
        restore=function(_,id)restored=id;return true end,
        forget=function(_,id)forgotten=id;saved=nil;return true end,
    }
    ISButton=widget:derive('ISButton')
    function ISButton:new(x,y,w,h,title,target,callback)
        local button=widget.new(self,x,y,w,h);button.title,button.target,button.onclick=title,target,callback;return button
    end
    function ISButton:onMouseDown()return true end
    function ISButton:setTitle(title)self.title=title end
    function widget:setY(value)self.y=value end
    p=player();q=ISTimedActionQueue.getTimedActionQueue(p)
    refresh();local view=ui[#ui];view:update()
    assert(view.visible and #view.list.items==0 and view.restoreButton.visible and view.restoreButton.enabled,
        'cancelled history keeps an empty queue window and its restore control visible')
    assert(view.list.height==view.height-view.list.y-42 and view.restoreButton.tooltip:find('recovery_skipped',1,true))
    view.restoreButton:onMouseDown(1,1)
    saved={id=102,count=1,skipped=0};view.recoveryAt=nil;view:update()
    view:restoreCancelled(view.restoreButton)
    assert(restored==101,'a press must retain its original history ID; backend rejects a replacement')
    view.restoreButton:onMouseDown(1,1);view:restoreCancelled(view.restoreButton);assert(restored==102)
    view.forgetButton:onMouseDown(1,1);view:forgetCancelled(view.forgetButton);assert(forgotten==102)
    refresh();assert(not view.visible and not view.restoreButton.visible)
    PZSurvivorToolkit.ActionQueueRecovery=previousRecovery
    print('Queue recovery UI: empty-window access, skipped-task hint, footer layout, one-click restore/forget and stale history press passed.')
end

-- A child return cross keeps the earned borrowed item and leaves its body
-- running. Exercise the real Policy/Queue/Panel/Settlement path together.
do
    -- Earlier legacy fallback checks deliberately had no game-input API. The
    -- optional return requires the actual empty-forceCancel source proof.
    getFilenameOfClosure=NativeFilenameOfClosure or function(callback)return debug.getinfo(callback,'S').source end
    getGameFilesInput=function(path)
        local full=NativeActionRoot..'/'..path:gsub('^media/lua/','')
        local text
        if NativeReadText then text=NativeReadText(full) else
            local file=assert(io.open(full));text=file:read('*a');file:close()
        end
        text=text:gsub('\r','');local position=1
        return {close=function()end,readLine=function()
            if position>#text then return end
            local finish=text:find('\n',position,true)or #text+1
            local line=text:sub(position,finish-1);position=finish+1;return line
        end}
    end
    local function keptReturn(dependent)
        local actor=player();local reading,ending=book(actor),book(actor)
        actor.getOnlineID=function()return 17 end
        actor.inventory.isExistYet=function()return true end
        local source=sourceContainer();borrowed(reading.item,source)
        source.getItemById=function(self,id)
            if id==reading.item:getID() and reading.item:getContainer()==self then return reading.item end
        end
        local fetched=transfer(actor,reading.item,source,actor.inventory)
        local returned=transfer(actor,reading.item,actor.inventory,source);returned.allowMissingItems=true
        fetched.queueList={{items={reading.item}}};returned.queueList={{items={reading.item}}}
        local owner
        operations.run(function()
            owner=ISTimedActionQueue.add(fetched);ISTimedActionQueue.add(reading);ISTimedActionQueue.add(returned)
        end)
        ISTimedActionQueue.add(ending)
        if dependent then ISTimedActionQueue.add(transfer(actor,reading.item,source,actor.inventory)) end
        local settlement=PZSurvivorToolkit.ActionQueueSettlement
        local scope=settlement.deferred(actor,reading.toolkitQueueOperation)
        assert(settlement.remember(scope,fetched,{knownInputs=true,items={[reading.item:getID()]=true}}))
        assert(settlement.preparePickup(scope,fetched))
        frame(actor)
        assert(settlement.beginPickup(scope,fetched,function(value)return value==fetched end))
        fetched.action.done=true;frame(actor);fetched.queueList={}
        assert(settlement.finishPickup(scope,fetched,true))
        frame(actor);assert(owner.current==reading and reading.action:isStarted())
        refresh();panel=ui[#ui];panel:update();list=panel.list;toggle(1)
        local target
        for i,row in ipairs(list.items) do if not row.header and row.item==returned then target=i end end
        local refusal=api.cancelReason(owner,returned)
        if dependent then
            assert(refusal=='operation_shared_item' and not api.cancel(owner,returned)
                and owner.current==reading and not reading.action.stopping and owner:indexOf(returned)~=-1
                and settlement.operationState(reading).borrowings[1].state=='active',
                'a later source-dependent pickup must prevent waiving its required book location')
            return
        end
        local oldIntent=PZSurvivorToolkit.ActionQueueTidyIntent
        PZSurvivorToolkit.ActionQueueTidyIntent={canKeepReturn=function()return false end}
        assert(api.cancelReason(owner,returned)=='dependent' and not api.cancel(owner,returned)
            and owner:indexOf(returned)~=-1 and settlement.operationState(reading).borrowings[1].state=='active',
            'an unavailable restoration integration must deny before changing the earned return')
        PZSurvivorToolkit.ActionQueueTidyIntent=oldIntent
        assert(target and not refusal,'earned pending return cross must be available: '..tostring(refusal)
            ..' native='..tostring(PZSurvivorToolkit.ActionQueuePolicy.matchesNative(returned))
            ..' ledger='..tostring(settlement.canWaivePendingReturn(returned,function()return true end)))
        local native=reading.action
        click(target)
        assert(owner.current==reading and reading.action==native and not native.stopping
            and #owner.queue==2 and owner.queue[2]==ending and owner:indexOf(returned)==-1
            and not reading.toolkitQueueOperation.toolkitCancelled and reading.item:getContainer()==actor.inventory,
            'return cross cancelled the parent or moved/lost its item')
        local state=settlement.operationState(reading)
        assert(state.borrowings[1].state=='waived','explicit keep intent was not sealed to the earned borrowing')
        return actor,owner,reading,ending,source
    end
    keptReturn(true)
    for _,later in ipairs({'finish','cancel-body','cancel-group'}) do
        local actor,owner,reading,ending,source=keptReturn()
        if later=='finish' then reading.action.done=true
        elseif later=='cancel-body' then assert(api.cancel(owner,reading))
        else assert(api.cancelOperation(owner,reading)) end
        frame(actor);frame(actor)
        assert(owner.current==ending and #owner.queue==1 and reading.item:getContainer()==actor.inventory,
            later..': body completion/cancellation resurrected the deliberately cancelled return')
    end
end
print('Borrowed return child cancellation: real UI/Policy/Queue/earned ledger, continuing body and no later return recreation passed.')

-- An accepted edit owns its native stop/transaction even when
-- the optional editor is switched off before those boundaries finish.
do
    local previousClient, previousAcknowledgements = isClient, PZSurvivorToolkit.ActionQueueAcknowledgements
    local previousEvent, receive = Events.OnServerCommand.Add
    Events.OnServerCommand.Add = function(callback) receive = callback end
    assert(loadfile(ProjectRoot .. '/PZSurvivorToolkit/42/media/lua/client/PZSurvivorToolkit/ActionQueueAcknowledgements.lua'))()
    Events.OnServerCommand.Add = previousEvent
    local acknowledgements, serial = PZSurvivorToolkit.ActionQueueAcknowledgements, 0
    local function fixture(preparing, remote)
        enabled = true
        isClient = function() return remote end
        local actor = player()
        function actor:getOnlineID() return 100 end
        local body, sibling, ending = book(actor), book(actor), book(actor)
        local source = sourceContainer()
        borrowed(body.item, preparing and source or actor.inventory)
        local fetched = preparing and transfer(actor, body.item, source, actor.inventory)
        local originalReturn = transfer(actor, body.item, actor.inventory, source)
        originalReturn.allowMissingItems = true
        local owner
        operations.run(function()
            owner = ISTimedActionQueue.add(fetched or body)
            if fetched then ISTimedActionQueue.add(body) end
            ISTimedActionQueue.add(sibling)
            ISTimedActionQueue.add(originalReturn)
        end)
        local token = body.toolkitQueueOperation
        token.toolkitPickups = {[body.item] = source}
        ISTimedActionQueue.add(ending)
        frame(actor)
        local root = owner.current
        local receipt, receiptRecord
        if remote then
            serial = serial + 1
            root.toolkitNativeTransaction, root.toolkitNativeKind = serial, root.Type
            local args = {protocol = 1, player = 100, transaction = serial, kind = root.Type,
                token = string.format('00000000-0000-0000-0000-%012x', serial), state = 'started'}
            receipt = function(state)
                args.state = state
                receive('PZSurvivorToolkitActions', 'State', args)
            end
            receipt('started')
            receiptRecord = assert(acknowledgements.capture(root), 'the drain fixture needs a genuine sealed Started receipt')
        end
        return {actor = actor, queue = owner, root = root, body = body, sibling = sibling, tail = ending,
            item = body.item, itemId = body.item:getID(), source = source, originalReturn = originalReturn, token = token, receipt = receipt,
            fetched = fetched, receiptRecord = receiptRecord}
    end
    local function settled(s, label)
        local value = s.queue.current
        assert(ISTimedActionQueue.queues[s.actor] == s.queue and #s.queue.queue == 1
            and value == s.tail and s.item:getID() == s.itemId and not s.sibling.action
            and not s.originalReturn.action and s.item:getContainer() == s.actor.inventory
            and not s.queue.toolkitGroupCancel and not s.queue.toolkitCancel,
            label .. ': admitted cancellation moved its paid pickup, started a return or lost its independent tail')
        return value
    end
    for _,boundary in ipairs({'stop', 'preparation', 'mp-terminal', 'mp-preparation'}) do
        for _,toggle in ipairs({'enabled', 'disabled', 'reenabled'}) do
            local label = boundary .. '/' .. toggle
            local s = fixture(boundary == 'preparation' or boundary == 'mp-preparation',
                boundary == 'mp-terminal' or boundary == 'mp-preparation')
            local optional = operations.attachContinuation({}, s.actor)
            assert(api.cancelOperation(s.queue, s.body) and s.queue.toolkitGroupCancel,
                label .. ': actual group cancellation was not admitted')
            if s.fetched then
                assert(not s.queue.toolkitCancel and not s.fetched.action.stopping,
                    'accepted preparation must finish its native transfer without forceStop')
            else assert(s.queue.toolkitCancel == s.root and s.root.action.stopping) end
            if s.receipt and not s.fetched then
                frame(s.actor)
                assert(s.queue.current == s.root and s.queue.toolkitCancelStopped
                    and not s.actor.actions[s.root.action] and not s.tail.action,
                    'local MP stop must wait for its terminal receipt after native removal')
            end
            enabled = toggle == 'enabled'
            if s.receipt then
                s.queue:tick()
                assert(s.queue.current == s.root and not s.tail.action,
                    label .. ': changing editor state released a pending MP outcome')
                if s.fetched then
                    for _,name in ipairs({'pressedCancelAction','isRunning','isSprinting','isAiming'}) do
                        s.actor[name]=function()return false end
                    end
                    local lifecycle=PZSurvivorToolkit.ActionQueueLifecycle
                    assert(lifecycle.allowNativeCompletionWait(s.root,s.root.action)
                        and not lifecycle.allowNativeCompletion(s.root,s.root.action),
                        label .. ': accepted preparation lost its exact Started wait')
                    s.receipt('completed')
                    assert(lifecycle.allowNativeCompletion(s.root,s.root.action),
                        label .. ': accepted preparation lost its exact completed ACK')
                    s.fetched.action.done=true;frame(s.actor)
                else s.receipt('canceled');s.queue:tick() end
            else
                if s.fetched then s.fetched.action.done = true end
                frame(s.actor)
            end
            local ending = settled(s, label)
            if s.receipt then
                local terminal = s.fetched and 'completed' or 'canceled'
                -- Disabled-mode cancellation generation lasts only until this
                -- accepted edit drains; no synthetic cleanup extends its life.
                local observed = toggle == 'enabled' and terminal or nil
                assert(s.receiptRecord.state == terminal and acknowledgements.observe(s.root, s.receiptRecord) == observed
                    and not acknowledgements.capture(s.root), label .. ': settled action retained receipt authority outside its exact episode')
                s.receipt(terminal); s.receipt(terminal == 'completed' and 'canceled' or 'completed')
                assert(s.receiptRecord.state == terminal and acknowledgements.observe(s.root, s.receiptRecord) == observed
                    and s.queue.current == ending and #s.queue.queue == 1
                    and s.item:getContainer() == s.actor.inventory,
                    label .. ': duplicate/conflicting terminal replayed work or moved the retained pickup')
            end
            if toggle ~= 'enabled' then
                -- Existing optional producers lose their old generation even
                -- though this exact admitted edit can finish its obligations.
                enabled = true
                local resumed = false
                operations.runContinuation(optional, function() resumed = true end)
                assert(not resumed, label .. ': cancellation drain renewed an optional asynchronous producer')
                enabled = toggle == 'reenabled'
                s.queue:tick()
                assert(s.queue.current == ending and #s.queue.queue == 1 and not s.originalReturn.action
                    and s.item:getContainer() == s.actor.inventory,
                    label .. ': toggling after cancellation recreated dropped work or moved its pickup')
            end
            if s.receipt then
                s.receipt('completed'); s.receipt('canceled')
                assert(s.queue.current == s.tail and #s.queue.queue == 1 and s.item:getContainer() == s.actor.inventory
                    and not acknowledgements.capture(s.root), label .. ': stale terminal revived a retired original action')
            end
            frame(s.actor); s.tail.action.done = true; frame(s.actor)
            assert(#s.queue.queue == 0, label .. ': completed drain retained or replayed native work')
            enabled = true
        end
    end
    for _,revocation in ipairs({'reset', 'generation', 'native', 'request-copy', 'public-forgery'}) do
        local s = fixture(false, false)
        if revocation == 'public-forgery' then
            s.token.toolkitCancelled = true
            s.queue.toolkitGroupCancel = {action = s.root, token = s.token}
            s.root:forceStop()
        else
            assert(api.cancelOperation(s.queue, s.body))
            if revocation == 'request-copy' then
                s.queue.toolkitGroupCancel = {action = s.root, token = s.token}
            end
        end
        enabled = false
        if revocation == 'reset' then s.queue:resetQueue()
        elseif revocation == 'generation' then
            s.queue.toolkitOperationGeneration = (s.queue.toolkitOperationGeneration or 0) + 1
        elseif revocation == 'native' then
            local previous = s.root.action
            s.root.action = LuaTimedActionNew.new(s.root)
            s.actor.actions[previous] = nil
        end
        frame(s.actor)
        assert(#s.queue.queue == 0 and not s.tail.action and not s.originalReturn.action
            and s.item:getContainer() == s.actor.inventory,
            revocation .. ': revoked or forged cancellation acquired disabled cleanup permission')
        enabled = true
    end
    PZSurvivorToolkit.ActionQueueAcknowledgements = previousAcknowledgements
    isClient = previousClient
end
print('Admitted cancellation draining: editor off/on, native stop/preparation, sealed MP outcomes, retained pickup endpoints, independent tails and revocation passed.')

-- The native character-screen producer may have already borrowed scissors while
-- its haircut is still unallocated. Cancel the waiting body without undoing that pickup.
do
    local function text(path)
        if NativeReadText then return NativeReadText(path):gsub('\r','') end
        local file=assert(io.open(path));local source=file:read('*a');file:close();return source:gsub('\r','')
    end
    local source=text(NativeActionRoot..'/client/XpSystem/ISUI/ISCharacterScreen.lua')
    local predicates=assert(source:match('(local function predicateRazor.-)local function predicateDoHairdo'))
    local body=assert(source:match('(ISCharacterScreen%.onTrimBeard = function.-)\nISCharacterScreen%.setDisplayedTraits'))
    local originalWorld,originalEquip,originalDebug,originalInventory=ISWorldObjectContextMenu,ISEquipWeaponAction,getDebug,ISInventoryPaneContextMenu
    ISCharacterScreen={}
    assert(loadstring(predicates..'\n'..body))()
    local inventory=text(NativeActionRoot..'/client/ISUI/ISInventoryPaneContextMenu.lua')
    ISInventoryPaneContextMenu={}
    for key,value in pairs(originalInventory or {})do ISInventoryPaneContextMenu[key]=value end
    assert(loadstring(assert(inventory:match('(function ISInventoryPaneContextMenu%.transferIfNeeded.-)\nISInventoryPaneContextMenu%.onEjectMagazine'))))()
    assert(loadstring(assert(inventory:match('(ISInventoryPaneContextMenu%.onDyeHair = function.-)\nISInventoryPaneContextMenu%.onDryMyself'))))()
    ItemBodyLocation=ItemBodyLocation or {}
    ItemBodyLocation.HAT,ItemBodyLocation.MASK='base:hat','base:mask'
    ISWearClothing={isStopOnWalk=function()return false end}
    getPlayerHotbar=function()end
    isServer=function()return false end
    local world=text(NativeActionRoot..'/client/ISUI/ISWorldObjectContextMenu.lua')
    ISWorldObjectContextMenu={}
    assert(loadstring(assert(world:match('(function ISWorldObjectContextMenu%.transferIfNeeded.-)\n%-%- we equip'))))()
    assert(loadstring(assert(world:match('(ISWorldObjectContextMenu%.equip = function.-)\nISWorldObjectContextMenu%.equip2'))))()
    ISEquipWeaponAction={new=function(_,actor,item)
        return preparation(actor,'ISEquipWeaponAction',item)
    end}
    luautils={haveToBeTransfered=function(actor,item)return item:getContainer()~=actor:getInventory()end}
    getDebug=function()return false end
    getHairStylesInstance=function()return {FindMaleStyle=function(_,name)
        return {getName=function()return name end,isAttachedHair=function()return name=='Attached'end}
    end}end
    local hairStarts=0
    assert(PZSurvivorToolkit.ActionQueueLifecycle.registerObserver('haircut-waiting-proof',{
        started=function(action)if action.Type=='ISCutHair'then hairStarts=hairStarts+1 end end
    }))
    local function scenario(withTool,kind,beard)
        local actor=player();actor.getOnlineID=function()return 19 end
        actor.isFemale=function()return false end;actor.getClothingItem_Head=function()end
        actor.getPrimaryHandItem=function()end
        local head
        if kind=='ISDyeHair'then
            head=book(actor).item
            head.getFullType=function()return beard and'Base.Hat_DustMask'or'Base.Hat_BaseballCap'end
        end
        actor.getWornItem=function(_,location)
            if head and location==(beard and ItemBodyLocation.MASK or ItemBodyLocation.HAT)then return head end
        end
        actor.getVisual=function()return {getNonAttachedHair=function()end}end
        local initial=book(actor);local ending=book(actor)
        local root=actor:getInventory();root.isExistYet=function()return true end
        local source=sourceContainer();local scissors
        if withTool then
            scissors=borrowed(book(actor).item,source)
            scissors.getFullType=function()return kind=='ISTrimBeard'and'Base.Razor'or kind=='ISDyeHair'and'Base.HairDyeCommon'or'Base.Scissors'end
            scissors.getType=function()return kind=='ISTrimBeard'and'Razor'or'Scissors'end;scissors.isBroken=function()return false end
            scissors.hasTag=function()return false end
            source.getItemById=function(_,id)if id==scissors:getID()and scissors:getContainer()==source then return scissors end end
        end
        root.getFirstEvalRecurse=function(_,predicate)if scissors and predicate(scissors)then return scissors end end
        local queue=ISTimedActionQueue.add(initial)
        operations.run(function()
            if kind=='ISTrimBeard'then ISCharacterScreen.onTrimBeard(actor,'')
            elseif kind=='ISDyeHair'then ISInventoryPaneContextMenu.onDyeHair(scissors,actor,beard)
            else ISCharacterScreen.onCutHair(actor,withTool and 'GreasedBack' or 'Attached',withTool and 300 or 100)end
        end)
        local cut=assert(queue.queue[#queue.queue]);assert(cut.Type==kind and (cut.item or cut.hairDye)==scissors)
        if scissors then assert(cut.toolkitQueueOperation.toolkitPickups and cut.toolkitQueueOperation.toolkitPickups[scissors]==source,kind..': actual producer did not retain native pickup provenance')end
        if head then
            local count=0
            for _,member in ipairs(queue.queue)do
                if member.Type=='ISUnequipAction'then count=count+1;assert(member.item==head and not member.action,'wrong or already-started dye headwear preparation')end
            end
            assert(count==1,'actual dye producer omitted its headwear preparation')
        end
        ISTimedActionQueue.add(ending)
        return actor,queue,initial,cut,ending,scissors,source
    end
    -- The source-bound waiting contract must exist before whole-operation removal.
    if PZSurvivorToolkit.ActionQueueGrooming then PZSurvivorToolkit.ActionQueuePolicy.installContracts()end
    for _,spec in ipairs({{'ISCutHair',true},{'ISCutHair',false},{'ISTrimBeard',true},{'ISDyeHair',true,false},{'ISDyeHair',true,true}})do
        local kind,withTool=spec[1],spec[2]
        local actor,queue,initial,cut,ending,scissors,source=scenario(withTool,kind,spec[3])
        if withTool then
            initial.action.done=true;frame(actor);frame(actor)
            assert(queue.current.Type=='ISInventoryTransferAction'and queue.current.item==scissors and queue.current:isStarted())
        end
        assert(not cut.action,'haircut fixture accidentally started its protected body')
        local accepted,reason=api.cancelOperation(queue,cut)
        assert(accepted,'waiting native '..kind..' could not be cancelled after preparation: '..tostring(reason))
        if withTool then
            local pickup=queue.current;pickup.action.done=true;frame(actor)
            assert(queue.current==ending and #queue.queue==1 and scissors:getContainer()==actor.inventory
                and not cut.action,'cancelled waiting grooming must retain its paid tool pickup and start no return')
        else assert(queue.current==initial and queue.queue[2]==ending,'styling cancellation changed the independent queue')end
        assert(hairStarts==0,'cancelled haircut executed native work')
    end
    ISWorldObjectContextMenu,ISEquipWeaponAction,getDebug,ISInventoryPaneContextMenu=originalWorld,originalEquip,originalDebug,originalInventory
end
print('Waiting grooming cancellation: actual haircut/trim/dye producers retain paid tool pickups, no-tool styling and independent tail.')
if TestCoverage then TestCoverage('source-contract','passed')end
