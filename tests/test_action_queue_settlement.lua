toolkitLuaMetatableMatches=assert(loadfile((ProjectRoot or '.')..'/tests/support/source_binding.lua'))()
-- Shared settlement owns cancellation bookkeeping, never item/equipment effects.
local function setup(client, outcomeOverride, delayedMetadata)
    toolkitLeafTransferFacts = nil
    local root = {items = {}}
    function root:getItemById(id) return self.items[id] end
    local player = {getInventory = function() return root end, isDead = function(self) return self.dead == true end,
        getPlayerNum = function() return 0 end, getOnlineID = function() return 101 end}
    local token = {}
    local current = {character = player, toolkitQueueOperation = token, action = {}}
    local tail = {character = player, toolkitQueueOperation = {}}
    local queue = {character = player, current = current, queue = {current, tail}}
    local source = {exists = true, reachable = true, items = {}}
    function source:isExistYet() return self.exists end
    function source:getItemById(id) return self.items[id] end
    local constructions, guards, discards, releases = 0, 0, {}, 0
    PZSurvivorToolkit = {
        Settings = {actionQueue = function() return player.queueEnabled ~= false end},
        ActionQueueOperations = {isTransfer = function(action) return action.Type == 'ISInventoryTransferAction' end},
        ActionQueuePolicy = {isCarriedContainer = function(destination) return destination.carried == true end},
        BulkActions = {guardTransfer = function() guards = guards + 1 end}}
    ISTimedActionQueue = {queues = {[player] = queue}, getTimedActionQueue = function(character)
        return ISTimedActionQueue.queues[character]
    end}
    ISInventoryPaneContextMenu = {getContainers = function() return {contains = function(_, destination) return destination.reachable end} end}
    ISInventoryTransferUtil = {newInventoryTransferAction = function(character, item, from, to)
        constructions = constructions + 1
        return {Type = 'ISInventoryTransferAction', character = character, item = item, srcContainer = from, destContainer = to,
            setAllowMissingItems = function(self, value) self.allowMissingItems = value end}
    end}
    local clock, receive = 100, nil
    getTimestampMs = function() return clock end
    getSpecificPlayer = function(slot) if slot == 0 then return player end end
    Events = {OnServerCommand = {Add = function(callback) receive = callback end}}
    isClient = function() return client == true end
    local transaction = {done = true, rejected = false, calls = 0, byId = {}}
    isItemTransactionDone = function(id)
        transaction.calls = transaction.calls + 1
        transaction.lastId = id
        local state = transaction.byId[id] or transaction
        return state.done
    end
    isItemTransactionRejected = function(id)
        transaction.calls = transaction.calls + 1
        transaction.lastId = id
        local state = transaction.byId[id] or transaction
        return state.rejected
    end
    createItemTransaction = function() error('settlement must never create an item transaction') end
    removeItemTransaction = function() error('settlement must never remove an item transaction') end
    instanceof = function(value, kind) return type(value) == 'table' and value.class == kind end
    local loaded, actualOutcome = {}, nil
    local metadataAccessor = NativeFilenameOfClosure or function(callback)return debug.getinfo(callback,'S').source end
    getFilenameOfClosure = metadataAccessor
    if delayedMetadata then getFilenameOfClosure = nil end
    require = function(name)
        if name == 'PZSurvivorToolkit/ActionQueueSettlement' then return PZSurvivorToolkit.ActionQueueSettlement end
        if name == 'PZSurvivorToolkit/ActionQueueTransferRequests' then
            return PZSurvivorToolkit.ActionQueueTransferRequests or assert(loadfile(ProjectRoot .. '/PZSurvivorToolkit/42/media/lua/client/' .. name .. '.lua'))()
        end
        if name == 'PZSurvivorToolkit/ActionQueueTransferOutcome' then
            if not actualOutcome then
                actualOutcome = assert(loadfile(ProjectRoot .. '/PZSurvivorToolkit/42/media/lua/shared/' .. name .. '.lua'))()
                loaded[name] = actualOutcome
                if outcomeOverride then loaded[name] = outcomeOverride(actualOutcome) end
            end
            return loaded[name]
        end
        if name == 'PZSurvivorToolkit/SourceProof' then
            if not loaded[name]then loaded[name]=assert(loadfile(ProjectRoot..'/PZSurvivorToolkit/42/media/lua/shared/PZSurvivorToolkit/SourceProof.lua'))()end
            return loaded[name]
        end
        if name == 'PZSurvivorToolkit/ActionQueueAcknowledgements' then
            if not loaded[name] then
                loaded[name] = assert(loadfile(ProjectRoot .. '/PZSurvivorToolkit/42/media/lua/client/' .. name .. '.lua'))()
            end
            return loaded[name]
        end
    end
    local acknowledgements = require('PZSurvivorToolkit/ActionQueueAcknowledgements')
    local function receipt(action, state, receiptToken, transaction)
        receive('PZSurvivorToolkitActions', 'State', {protocol = 1, player = 101,
            transaction = transaction or action.toolkitNativeTransaction, kind = action.toolkitNativeKind,
            token = receiptToken or '11111111-1111-4111-8111-111111111111', state = state})
    end
    local settlement = assert(loadfile(ProjectRoot .. '/PZSurvivorToolkit/42/media/lua/client/PZSurvivorToolkit/ActionQueueSettlement.lua'))()
    local function item(id, container)
        local value = {id = id, container = container, class = 'InventoryItem'}
        function value:getID() return self.id end
        function value:getFullType() return self.fullType or 'Base.Test' end
        function value:getContainer() return self.container end
        function value:getIsCraftingConsumed() return self.consumed end
        return value
    end
    local function action()
        return {character = player, toolkitQueueOperation = token}
    end
    local function discard(value, completed)
        if completed then assert(value == current); releases = releases + 1
        else discards[#discards + 1] = value end
    end
    return {root = root, player = player, token = token, current = current, tail = tail, queue = queue,
        source = source, item = item, action = action, discard = discard, settlement = settlement,
        acknowledgements = acknowledgements, receipt = receipt, transaction = transaction, outcome = actualOutcome, metadataAccessor = metadataAccessor,
        sourceProof = loaded['PZSurvivorToolkit/SourceProof'], requests = PZSurvivorToolkit.ActionQueueTransferRequests,
        advance = function(ms) clock = clock + ms end,
        counts = function() return constructions, guards, #discards, releases end}
end

-- Load the real coordinator against this fixture's real private loan ledger.
local function ownReturns(s, handles, onEnqueued)
    if not s.restoration then
        s.restoration = assert(loadfile(ProjectRoot .. '/PZSurvivorToolkit/42/media/lua/client/PZSurvivorToolkit/ActionQueueRestoration.lua'))()
    end
    return s.restoration.borrowedReturns(handles, onEnqueued)
end

-- Invalid typed maps cannot silently erase a later owner's read dependency.
for _,reads in ipairs({false,1,'unknown',setmetatable({[181]=true},{}),{[181]=false},{[181]='yes'},{[math.huge]=true}})do
    local s=setup()
    local scope=s.settlement.deferred(s.player,s.token)
    local action=s.action()
    s.settlement.remember(scope,action,{knownInputs=true,items={},locationReads=reads})
    assert(scope.tasks[s.token].unknownInputs,'invalid location-read map acquired independent ownership')
end

-- Deferred native producers retain historical ownership even after their source
-- actions have left the queue. They do not inherit permission to replay effects.
do
    local s = setup()
    local first, second = s.item(21, s.root), s.item(22, s.root)
    local other = {}
    s.token.toolkitPickups = {[first] = s.source}
    other.toolkitPickups = {[second] = s.source}
    local scope = s.settlement.deferred(s.player, s.token)
    assert(scope.character == s.player and scope.token == s.token and scope.queue == s.queue
        and scope.generation == 0 and scope.phase == 'prepare' and not scope.mixed)
    local original = s.action()
    local contract = {knownInputs = true, items = {[21] = true}, containerOwners = {[91] = true}, locationReads = {[71] = true}}
    s.settlement.remember(scope, original, contract)
    -- A repeated accepted action cannot gain new claims from later mutation.
    contract.items[22], contract.containerOwners[92], contract.locationReads[72] = true, true, true
    s.token.toolkitPickups[first] = {}
    s.settlement.remember(scope, original, contract)
    assert(scope.tasks[s.token].items[21] and scope.tasks[s.token].items[91] and scope.tasks[s.token].items[71]
        and not scope.tasks[s.token].items[22] and not scope.tasks[s.token].items[92] and not scope.tasks[s.token].items[72],
        'remember must snapshot claims once per accepted source action')
    local following = {character = s.player, toolkitQueueOperation = other}
    s.settlement.remember(scope, following, {knownInputs = true, items = {[22] = true}})
    assert(scope.mixed and s.settlement.owner(scope, 21, 'Base.Test', s.source) == s.token
        and s.settlement.owner(scope, 22, 'Base.Test', s.source) == other)
    for action in pairs(scope.seen) do scope.seen[action] = nil end
    s.queue.queue, s.queue.current = {}, nil
    assert(s.settlement.owner(scope, 21, 'Base.Test', s.source) == s.token,
        'pruning source membership must not discard its delayed pickup history')
    assert(not s.settlement.owner(scope, 21, 'Base.Other', s.source)
        and not s.settlement.owner(scope, 21, 'Base.Test', {})
        and not s.settlement.owner(scope, 999, 'Base.Test', s.source),
        'a pickup owner requires the same ID, full type and original destination')
    local shared = s.settlement.context(scope)
    local again = s.settlement.context(scope)
    local unique = s.settlement.context(scope, s.token)
    assert(shared.settlement == scope and shared.character == s.player and shared.queue == s.queue
        and shared.generation == 0 and shared.sharedCleanup and shared.token == again.token
        and shared.token ~= s.token and shared.token ~= other,
        'mixed delayed cleanup needs one stable independent restore token')
    assert(unique.token == s.token and not unique.sharedCleanup)
    local unknown = s.settlement.context(scope, {})
    assert(not unknown,
        'an unrecognized requested owner cannot acquire exclusive cleanup')
    local required, optional = s.settlement.obligation(shared), s.settlement.obligation(unique)
    local unlabelled = {}; for key, value in pairs(shared) do unlabelled[key] = value end
    unlabelled.sharedCleanup = nil
    assert(s.settlement.required(s.settlement.obligation(unlabelled)),
        'required cleanup derives from the private shared owner, not a copied presentation flag')
    assert(s.settlement.required(required) and not s.settlement.required(optional)
        and not s.settlement.required({sharedCleanup = true}),
        'only a private shared cleanup obligation is required')
    s.token.toolkitCancelled = true
    other.toolkitCancelled = true
    assert(not s.settlement.isLive(unique) and s.settlement.isLive(shared),
        'cancelling a unique owner must leave shared native cleanup live')
    assert(first.container == s.root and second.container == s.root and s.counts() == 0,
        'deferred ownership bookkeeping must not construct or replay native effects')
end

for _, mode in ipairs({'shared-item', 'container-owner', 'missing-contract', 'unknown-inputs', 'dynamic-inputs',
    'dynamic-types', 'same-pickup'}) do
    local s = setup(); local value = s.item(31, s.root)
    s.token.toolkitPickups = {[value] = s.source}
    local scope = s.settlement.deferred(s.player, s.token)
    s.settlement.remember(scope, s.current, {knownInputs = true, items = {[31] = true}})
    local other = {}
    local contract = {knownInputs = true, items = {}}
    if mode == 'shared-item' then contract.items[31] = true
    elseif mode == 'container-owner' then contract.containerOwners = {[31] = true}
    elseif mode == 'missing-contract' then contract = nil
    elseif mode == 'unknown-inputs' then contract.knownInputs = false
    elseif mode == 'dynamic-inputs' then contract.dynamicInputs = {['Base.Test'] = true}
    elseif mode == 'dynamic-types' then contract.dynamicInputsByType = {['Base.Test'] = true}
    else other.toolkitPickups = {[value] = s.source} end
    s.settlement.remember(scope, {character = s.player, toolkitQueueOperation = other}, contract)
    assert(not s.settlement.owner(scope, 31, 'Base.Test', s.source),
        mode .. ': another task claim must prevent exclusive pickup ownership')
    local context = s.settlement.context(scope)
    s.token.toolkitCancelled = true
    assert(context.sharedCleanup and s.settlement.isLive(context),
        mode .. ': ambiguous native cleanup must survive cancellation of one task')
end

for _, mode in ipairs({'destination', 'full-type'}) do
    local s = setup(); local original, conflicting = s.item(32, s.root), s.item(32, s.root)
    local destination = s.source
    if mode == 'destination' then destination = {} else conflicting.fullType = 'Base.Other' end
    s.token.toolkitPickups = {[original] = s.source}
    local scope = s.settlement.deferred(s.player, s.token)
    s.settlement.remember(scope, s.current, {knownInputs = true, items = {[32] = true}})
    s.token.toolkitPickups = {[conflicting] = destination}
    s.settlement.remember(scope, s.action(), {knownInputs = true, items = {[32] = true}})
    assert(not s.settlement.owner(scope, 32, 'Base.Test', s.source)
        and not s.settlement.owner(scope, 32, conflicting:getFullType(), destination),
        mode .. ': conflicting same-ID pickup history cannot select an arbitrary exclusive owner')
end

for _, mode in ipairs({'closed', 'generation', 'replacement', 'world', 'dead', 'disabled',
    'cancelled', 'context-owner', 'context-queue', 'context-generation', 'context-character', 'forged'}) do
    local s = setup()
    local scope = s.settlement.deferred(s.player, s.token)
    s.settlement.remember(scope, s.current, {knownInputs = true, items = {}})
    local context = s.settlement.context(scope)
    assert(s.settlement.isLive(context), mode .. ': initial context must be live')
    if mode == 'closed' then s.settlement.close(scope)
    elseif mode == 'generation' then s.queue.toolkitOperationGeneration = 1
    elseif mode == 'replacement' then ISTimedActionQueue.queues[s.player] = {character = s.player, queue = {}}
    elseif mode == 'world' then ISTimedActionQueue.queues = {}
    elseif mode == 'dead' then s.player.dead = true
    elseif mode == 'disabled' then s.player.queueEnabled = false
    elseif mode == 'cancelled' then s.token.toolkitCancelled = true
    elseif mode == 'context-owner' then context.token = {}
    elseif mode == 'context-queue' then context.queue = {}
    elseif mode == 'context-generation' then context.generation = 1
    elseif mode == 'context-character' then context.character = {}
    else context = {settlement = {}, character = s.player, queue = s.queue, generation = 0, token = s.token} end
    assert(not s.settlement.isLive(context), mode .. ': stale or unproven deferred context must not adopt native work')
    if mode == 'closed' then
        assert(not s.settlement.isLive(s.settlement.context(scope)),
            'rebuilding a context cannot reopen a retired deferred scope')
    end
end

do
    local s = setup()
    local old = s.item(10, nil)
    local live = s.item(10, s.root)
    s.root.items[10] = live
    s.token.toolkitPickups = {[old] = s.source}
    local first, body, second = s.action(), s.action(), s.action()
    first.restore, second.restore = true, true
    local nativeReturn = s.action()
    nativeReturn.Type, nativeReturn.item = 'ISInventoryTransferAction', live
    nativeReturn.srcContainer, nativeReturn.destContainer, nativeReturn.allowMissingItems = s.root, s.source, true
    s.queue.queue = {s.current, first, body, nativeReturn, second, s.tail}
    s.settlement.register('fixture-equipment', {retain = function(value) return value.restore == true end})
    local request = {action = s.current, token = s.token}
    assert(s.settlement.finish(s.queue, request, s.discard))
    local returned = s.queue.queue[4]
    assert(#s.queue.queue == 5 and s.queue.queue[1] == s.current and s.queue.queue[2] == first
        and s.queue.queue[3] == second and s.queue.queue[5] == s.tail,
        'retained native cleanup must keep its order before the unchanged independent tail')
    assert(returned.item == live and returned.srcContainer == s.root and returned.destContainer == s.source
        and returned.allowMissingItems and old.container == nil and live.container == s.root,
        'resolve the exact surviving object once; settlement itself cannot move or recreate it')
    local n, guards, dropped, released = s.counts()
    assert(n == 1 and guards == 1 and dropped == 2 and released == 1)
    for _, value in ipairs({first, second, returned}) do
        assert(s.settlement.isCleanup(value) and value.toolkitQueueOperation ~= s.token)
    end
    assert(not s.settlement.isCleanup(s.tail) and not s.settlement.isCleanup({toolkitQueueReturn = true}))
    assert(request.settlement.phase == 'scheduled' and #request.settlement.obligations == 3
        and request.settlement.obligations[1].kind == 'cleanup'
        and request.settlement.obligations[3].kind == 'return'
        and request.settlement.obligations[3].itemId == 10)
    assert(not s.settlement.finish(s.queue, request, s.discard), 'a repeated completion cannot settle or allocate twice')
    local n2, _, dropped2, released2 = s.counts()
    assert(n2 == n and dropped2 == dropped and released2 == released and #s.queue.queue == 5)
end

for _, mode in ipairs({'absent', 'consumed', 'nested', 'unreachable', 'removed-source'}) do
    local s = setup(); local old, live = s.item(11, nil), s.item(11, s.root)
    s.root.items[11] = live; s.token.toolkitPickups = {[old] = s.source}
    local body = s.action(); s.queue.queue = {s.current, body, s.tail}
    if mode == 'absent' then s.root.items[11] = nil
    elseif mode == 'consumed' then live.consumed = true
    elseif mode == 'nested' then live.container = {}
    elseif mode == 'unreachable' then s.source.reachable = false
    else s.source.exists = false end
    assert(s.settlement.finish(s.queue, {action = s.current, token = s.token}, s.discard))
    local n, _, dropped, released = s.counts()
    assert(n == 0 and dropped == 1 and released == 1 and #s.queue.queue == 2 and s.queue.queue[2] == s.tail,
        mode .. ': unavailable returns must not recreate resources or discard the independent tail')
end

-- A generic return needs one unambiguous ID/type/source tuple. Other returns
-- and the independent tail must survive when one item's history is unsafe.
for _, conflict in ipairs({'live-type', 'pickup-type', 'pickup-source', 'queued-type', 'queued-source'}) do
    local s = setup()
    local old, duplicate = s.item(61, nil), s.item(61, nil)
    local live, other = s.item(61, s.root), s.item(62, s.root)
    s.root.items[61], s.root.items[62] = live, other
    s.token.toolkitPickups = {[old] = s.source, [other] = s.source}
    local alternative = {isExistYet = function() return true end, reachable = true}
    local body = s.action()
    s.queue.queue = {s.current, body, s.tail}
    if conflict == 'live-type' then live.fullType = 'Base.Other'
    elseif conflict:match('^pickup') then
        if conflict == 'pickup-type' then duplicate.fullType = 'Base.Other' end
        s.token.toolkitPickups[duplicate] = conflict == 'pickup-source' and alternative or s.source
    else
        if conflict == 'queued-type' then duplicate.fullType = 'Base.Other' end
        local nativeReturn = s.action()
        nativeReturn.Type, nativeReturn.item = 'ISInventoryTransferAction', duplicate
        nativeReturn.srcContainer = s.root
        nativeReturn.destContainer = conflict == 'queued-source' and alternative or s.source
        nativeReturn.allowMissingItems = true
        table.insert(s.queue.queue, 3, nativeReturn)
    end
    assert(s.settlement.finish(s.queue, {action = s.current, token = s.token}, s.discard))
    assert(#s.queue.queue == 3 and s.queue.queue[1] == s.current and s.queue.queue[3] == s.tail
        and s.queue.queue[2].item == other and s.queue.queue[2].destContainer == s.source
        and s.counts() == 1,
        conflict .. ': ambiguous or changed-type returns must be skipped without losing a safe return or the tail')
    assert(live.container == s.root and other.container == s.root,
        conflict .. ': settlement must not execute either native transfer')
end

do
    local s = setup()
    local old, duplicate, live = s.item(63, nil), s.item(63, nil), s.item(63, s.root)
    s.root.items[63] = live
    s.token.toolkitPickups = {[old] = s.source, [duplicate] = s.source}
    local nativeReturn = s.action()
    nativeReturn.Type, nativeReturn.item = 'ISInventoryTransferAction', old
    nativeReturn.srcContainer, nativeReturn.destContainer, nativeReturn.allowMissingItems = s.root, s.source, true
    s.queue.queue = {s.current, nativeReturn, s.tail}
    assert(s.settlement.finish(s.queue, {action = s.current, token = s.token}, s.discard))
    local returned = s.queue.queue[2]
    assert(#s.queue.queue == 3 and s.queue.queue[3] == s.tail and returned.item == live
        and returned.srcContainer == s.root and returned.destContainer == s.source and s.counts() == 1,
        'duplicate exact tuples must produce one return using the surviving same-ID/same-type proxy')
    assert(old.container == nil and duplicate.container == nil and live.container == s.root,
        'deduplication must not revive stale proxies or execute the return')
end

do
    local s = setup(); local live = s.item(12, s.root); s.root.items[12] = live
    s.token.toolkitPickups = {[live] = s.source}
    local cleanup = s.action(); s.queue.queue = {s.current, cleanup, s.tail}
    local calls = 0
    s.settlement.register('fixture-owned-prop', {retain = function() error('superseded registration must not run') end})
    s.settlement.register('fixture-owned-prop', {retain = function(value) calls = calls + 1; return value == cleanup end,
        ownsPickup = function(current, id) return current == s.current and id == 12 end})
    assert(s.settlement.finish(s.queue, {action = s.current, token = s.token}, s.discard))
    local n = s.counts()
    assert(n == 0 and calls == 1 and s.queue.queue[2] == cleanup and s.queue.queue[3] == s.tail,
        'the family that already owns a prop return must not receive another generic transfer')
end

for _, mode in ipairs({'head', 'owner', 'token'}) do
    local s = setup(); local body = s.action(); s.queue.queue = {s.current, body, s.tail}
    local request = {action = s.current, token = s.token}
    if mode == 'head' then s.queue.current = s.tail
    elseif mode == 'owner' then s.current.character = {}
    else request.token = {} end
    assert(not s.settlement.finish(s.queue, request, s.discard))
    local n, _, dropped, released = s.counts()
    assert(n == 0 and dropped == 0 and released == 0 and #s.queue.queue == 3 and not request.settlement,
        mode .. ': stale settlement ownership cannot touch another native operation')
end
-- A completion receipt and the observed native effect are independent gates.
for _, order in ipairs({'receipt-first', 'effect-first'}) do
    local s = setup(true)
    local action = s.current
    action.toolkitNativeTransaction, action.toolkitNativeKind = 7, 'fixture'
    s.receipt(action, 'started')
    local proof = s.settlement.captureEffect(action)
    assert(proof and s.settlement.effectState(proof, false) == 'waiting')
    s.queue.current, s.queue.queue = nil, {}
    if order == 'receipt-first' then
        s.receipt(action, 'completed')
        assert(s.settlement.effectState(proof, false) == 'waiting'
            and not s.settlement.confirmEffect(proof, false), 'receipt alone cannot prove the native effect')
    else
        assert(s.settlement.effectState(proof, true) == 'waiting'
            and not s.settlement.confirmEffect(proof, true), 'an observed effect alone cannot prove completion')
        s.receipt(action, 'completed')
    end
    assert(s.settlement.effectState(proof, true) == 'completed'
        and s.settlement.confirmEffect(proof, true), order .. ': correlated completion must survive leaving the queue')
    s.receipt(action, 'completed')
    assert(not s.settlement.confirmEffect(proof, true), 'duplicate receipts cannot grant another confirmation')
    assert(s.counts() == 0, 'effect correlation cannot construct or replay any native effect')
end

for _, terminal in ipairs({'canceled', 'rejected'}) do
    local s = setup(true); local action = s.current
    action.toolkitNativeTransaction, action.toolkitNativeKind = 8, 'fixture'
    s.receipt(action, 'started')
    local proof = s.settlement.captureEffect(action)
    s.queue.current, s.queue.queue = nil, {}
    s.receipt(action, terminal)
    assert(s.settlement.effectState(proof, true) == terminal and not s.settlement.confirmEffect(proof, true),
        terminal .. ': an inventory effect cannot override the authoritative terminal result')
end

for _, mutation in ipairs({'native', 'transaction', 'kind', 'character', 'generation', 'queue', 'reset', 'module', 'observe', 'receipt-token', 'receipt-state'}) do
    local s = setup(true); local action = s.current
    action.toolkitNativeTransaction, action.toolkitNativeKind = 9, 'fixture'
    s.receipt(action, 'started')
    local proof = s.settlement.captureEffect(action)
    if mutation == 'native' then action.action = {}
    elseif mutation == 'transaction' then action.toolkitNativeTransaction = 10
    elseif mutation == 'kind' then action.toolkitNativeKind = 'other'
    elseif mutation == 'character' then action.character = {}
    elseif mutation == 'generation' then s.queue.toolkitOperationGeneration = 1
    elseif mutation == 'queue' then ISTimedActionQueue.queues[s.player] = {character = s.player, queue = {}}
    elseif mutation == 'reset' then s.acknowledgements.reset(s.queue)
    elseif mutation == 'observe' then s.acknowledgements.observe = function() return 'completed' end
    elseif mutation == 'receipt-token' then s.acknowledgements.capture(action).token = '22222222-2222-4222-8222-222222222222'
    elseif mutation == 'receipt-state' then s.acknowledgements.capture(action).state = 'completed'
    else PZSurvivorToolkit.ActionQueueAcknowledgements = {capture = s.acknowledgements.capture, observe = s.acknowledgements.observe} end
    assert(not s.settlement.confirmEffect(proof, true), mutation .. ': changed receipt ancestry must fail closed')
    s.advance(30001)
    assert(s.settlement.effectState(proof, true) == 'unavailable'
        and not s.settlement.confirmEffect(proof, true), mutation .. ': invalid proof cannot wait indefinitely')
end

do
    local s = setup(true); local action = s.current
    action.toolkitNativeTransaction, action.toolkitNativeKind = 11, 'fixture'
    local proof = s.settlement.captureEffect(action)
    s.queue.current, s.queue.queue = nil, {}
    s.receipt(action, 'started'); s.receipt(action, 'completed')
    assert(not s.settlement.confirmEffect(proof, true), 'a late receipt cannot attach after unproven action left its queue')
    s.advance(30001)
    assert(s.settlement.effectState(proof, true) == 'unavailable')
end

do
    local s = setup(true); local action = s.current
    action.toolkitNativeTransaction, action.toolkitNativeKind = 12, 'fixture'
    s.receipt(action, 'started')
    local oldProof = s.settlement.captureEffect(action)
    s.acknowledgements.reset(s.queue)
    local nextAction = {character = s.player, action = {}, toolkitNativeTransaction = 12, toolkitNativeKind = 'fixture'}
    s.queue.current, s.queue.queue = nextAction, {nextAction}
    s.receipt(nextAction, 'started', '22222222-2222-4222-8222-222222222222')
    local nextProof = s.settlement.captureEffect(nextAction)
    s.receipt(nextAction, 'completed', '11111111-1111-4111-8111-111111111111')
    assert(not s.settlement.confirmEffect(oldProof, true) and not s.settlement.confirmEffect(nextProof, true),
        'reused signed-byte ID cannot consume a stale transaction token')
    s.receipt(nextAction, 'completed', '22222222-2222-4222-8222-222222222222')
    assert(s.settlement.confirmEffect(nextProof, true) and not s.settlement.confirmEffect(oldProof, true))
end

do
    local s = setup(true); local action = s.current
    action.toolkitNativeTransaction, action.toolkitNativeKind = 13, 'fixture'
    local proof = s.settlement.captureEffect(action)
    assert(s.settlement.effectState(proof, true) == 'waiting')
    s.receipt(action, 'started')
    assert(s.settlement.effectState(proof, false) == 'waiting', 'Started can bind only while exact native ownership remains current')
    s.queue.current, s.queue.queue = nil, {}
    s.receipt(action, 'completed')
    assert(s.settlement.confirmEffect(proof, true), 'a boundary preceding Started lost its later correlated completion')
end

do
    local s = setup(true); local action = s.current
    action.toolkitNativeTransaction, action.toolkitNativeKind = 14, 'fixture'
    s.receipt(action, 'started')
    local proof = s.settlement.captureEffect(action)
    s.queue.current, s.queue.queue = nil, {}
    s.advance(30001)
    assert(s.settlement.effectState(proof, true) == 'unavailable', 'a missing terminal receipt must expire')
    s.receipt(action, 'completed')
    assert(s.settlement.effectState(proof, true) == 'unavailable' and not s.settlement.confirmEffect(proof, true),
        'a late completed receipt and visible effect cannot revive a proof already retired at timeout')
end

for _, client in ipairs({false, true}) do
    local s = setup(client)
    s.player.queueEnabled = false
    local missing = s.settlement.captureEffect(s.current)
    assert(s.settlement.effectState(missing, false) == 'unavailable',
        'an unmarked native callback cannot wait for an unrelated later effect')
    local proof = s.settlement.captureEffect(s.current)
    local copied = {}; for key, value in pairs(proof) do copied[key] = value end
    assert(not s.settlement.confirmEffect(copied, true), 'a copied public proof cannot mint another effect confirmation')
    assert(s.settlement.effectState(proof, true) == 'completed' and s.settlement.confirmEffect(proof, true),
        'explicit native effect proof must remain available with queue management disabled')
    assert(not s.settlement.confirmEffect(proof, true) and not s.settlement.confirmEffect({}, true),
        'unmarked proof must also be private and once-only')
end
-- Native inventory transfers use their own item transaction protocol. Observe
-- one native group's outcome before perform removes it; never execute that payload.
local function returnFixture(client, outcomeOverride, delayedMetadata)
    local s = setup(client, outcomeOverride, delayedMetadata)
    local value = s.item(81, s.root)
    s.root.items[81] = value
    local scope = s.settlement.deferred(s.player, s.token)
    s.returnScope = scope
    s.settlement.remember(scope, s.current, {knownInputs = true, items = {[81] = true}})
    s.obligation = s.settlement.obligation(s.settlement.context(scope))
    local action = s.current
    action.Type, action.item = 'ISInventoryTransferAction', value
    action.srcContainer, action.destContainer = s.root, s.source
    action.transactionId, action.queueList = 17, {{items = {value}}}
    s.guardLive = true
    s.guard = function() return s.guardLive end
    s.finishReturn = function(succeeded)
        action.queueList = {} -- the native singleton perform consumed its batch
        return s.settlement.finishReturn(s.obligation, succeeded)
    end
    s.observeDestination = function(replacement)
        local observed = replacement or value
        s.root.items[81] = nil
        value.container = nil
        observed.container = s.source
        s.source.items[81] = observed
        return observed
    end
    return s
end

-- Moving evidence into a shared module must not hide an unknown dependency
-- behind source-owned Settlement wrappers or expose private callbacks/records.
local outcomeExports = {'sameMember', 'retained', 'authorityReader', 'observer', 'atSource'}
for _, name in ipairs(outcomeExports) do
    for _, replacement in ipairs({'missing', 'false', 'foreign'}) do
        local unknownCalls = 0
        local s = returnFixture(false, function(actual)
            local supplied = {}
            for _, key in ipairs(outcomeExports) do supplied[key] = actual[key] end
            if replacement == 'missing' then supplied[name] = nil
            elseif replacement == 'false' then supplied[name] = false
            else supplied[name] = function()
                unknownCalls = unknownCalls + 1
                error('unknown Outcome export received a callback or private record')
            end end
            return supplied
        end)
        assert(unknownCalls == 0, name .. ': validate all exports before calling factories')
        assert(not s.settlement.beginReturn(s.current, s.obligation, s.guard),
            name .. '/' .. replacement .. ': unknown transfer evidence must fail closed')
        assert(s.settlement.returnState(s.obligation) ~= 'completed' and unknownCalls == 0)
    end
end
for _, shape in ipairs({'inherited-table', 'inherited-getter', 'own-with-metatable'}) do
    local getters, factories = 0, 0
    local s = returnFixture(false, function(actual)
        local supplied = {}
        if shape == 'own-with-metatable' then
            for _, name in ipairs(outcomeExports) do supplied[name] = actual[name] end
        end
        local inherited = actual
        if shape ~= 'inherited-table' then inherited = function()
            getters = getters + 1
            return function() factories = factories + 1; error('unknown Outcome factory') end
        end end
        return setmetatable(supplied, {__index = inherited})
    end)
    assert(getters == 0 and factories == 0, shape .. ': reject metadata before reading fields')
    assert(not s.settlement.beginReturn(s.current, s.obligation, s.guard)
        and s.settlement.returnState(s.obligation) ~= 'completed', shape .. ': inherited evidence cannot grant a return')
    assert(getters == 0 and factories == 0, shape .. ': unknown getters/factories must remain untouched')
end
for _, client in ipairs({false, true}) do
    local s = returnFixture(client)
    for _, name in ipairs(outcomeExports) do
        s.outcome[name] = function() error('captured Outcome exports must not be reread') end
    end
    assert(s.settlement.beginReturn(s.current, s.obligation, s.guard))
    s.current.transactionId = 0; s.observeDestination()
    assert(s.finishReturn(true) and s.settlement.returnState(s.obligation) == 'completed',
        'later public export reassignment must not replace the verified private bindings')
    assert(s.counts() == 0, 'captured transfer evidence must not execute or replay an item effect')
end

-- Metadata can appear after the module loaded. Only successful, complete
-- validation may replace the bootstrap bindings with direct evidence methods.
do
    local s = returnFixture(false, nil, true)
    assert(not s.settlement.beginReturn(s.current, s.obligation, s.guard)
        and s.settlement.returnState(s.obligation) == nil,
        'missing closure metadata must neither bind nor capture a return')
    local metadataCalls, outcomeCallbacks = 0, {}
    for _, name in ipairs(outcomeExports) do outcomeCallbacks[s.outcome[name]] = true end
    getFilenameOfClosure = function(callback)
        if outcomeCallbacks[callback] then metadataCalls = metadataCalls + 1 end
        return s.metadataAccessor(callback)
    end
    assert(s.settlement.beginReturn(s.current, s.obligation, s.guard) and metadataCalls == 5,
        'late metadata must validate every actual Outcome export exactly once')
    s.current.transactionId = 0; s.observeDestination()
    assert(s.finishReturn(true) and s.settlement.returnState(s.obligation) == 'completed')
    assert(metadataCalls == 5, 'successful binding must keep direct methods without metadata polling')
end
do
    local factoryCalls = {authority = 0, observer = 0}
    local s = returnFixture(true, function(actual)
        -- Test-only source-owned delegates make factory entry observable while
        -- retaining the actual factory bodies and actual SourceProof metadata.
        local delegate = assert(loadstring([[
            local factory, calls, key = ...
            return function(...)
                calls[key] = calls[key] + 1
                return factory(...)
            end
        ]], '@fixture/ActionQueueTransferOutcome.lua'))
        actual.authorityReader = delegate(actual.authorityReader, factoryCalls, 'authority')
        actual.observer = delegate(actual.observer, factoryCalls, 'observer')
        return actual
    end, true)
    local metadataCalls, outcomeCallbacks = 0, {}
    for _, name in ipairs(outcomeExports) do outcomeCallbacks[s.outcome[name]] = true end
    getFilenameOfClosure = function(callback)
        if outcomeCallbacks[callback] then
            metadataCalls = metadataCalls + 1
            assert(factoryCalls.authority == 0 and factoryCalls.observer == 0,
                'all source checks must finish before factories receive private arguments')
            assert(not s.settlement.beginReturn(s.current, s.obligation, s.guard)
                and s.settlement.returnState(s.obligation) == nil,
                'metadata reentry must not expose a partially bound private attempt')
        end
        return s.metadataAccessor(callback)
    end
    assert(s.settlement.beginReturn(s.current, s.obligation, s.guard) and metadataCalls == 5)
    assert(factoryCalls.authority == 1 and factoryCalls.observer == 1,
        'metadata reentry must not repeat either factory')
    s.current.transactionId = 0; s.observeDestination()
    assert(s.finishReturn(true) and s.settlement.returnState(s.obligation) == 'completed')
    assert(s.settlement.returnState(s.obligation) == 'completed' and metadataCalls == 5
        and factoryCalls.authority == 1 and factoryCalls.observer == 1,
        'successful direct bindings must not reenter metadata or repeat factories')
end

do
    local foreignFactories, foreignObservations, fakeChecks = 0, 0, 0
    local s = returnFixture(false, function(actual)
        actual.observer = function()
            foreignFactories = foreignFactories + 1
            return function() foreignObservations = foreignObservations + 1; return 'completed' end
        end
        return actual
    end, true)
    local realClosure = s.sourceProof.closure
    local metadataCalls, outcomeCallbacks = 0, {}
    for _, name in ipairs(outcomeExports) do outcomeCallbacks[s.outcome[name]] = true end
    getFilenameOfClosure = function(callback)
        local filename = s.metadataAccessor(callback)
        if outcomeCallbacks[callback] then
            metadataCalls = metadataCalls + 1
            if metadataCalls == 1 then
                s.sourceProof.closure = function() fakeChecks = fakeChecks + 1; return true end
            end
        end
        return filename
    end
    assert(not s.settlement.beginReturn(s.current, s.obligation, s.guard),
        'metadata callback cannot replace source checks and admit a foreign observer')
    assert(s.settlement.returnState(s.obligation) == nil and foreignFactories == 0
        and foreignObservations == 0 and fakeChecks == 0 and metadataCalls > 0,
        'captured source checks must never call the replacement or expose private arguments')
    local reads = metadataCalls
    s.sourceProof.closure = realClosure
    assert(not s.settlement.beginReturn(s.current, s.obligation, s.guard)
        and s.settlement.returnState(s.obligation) == nil and metadataCalls == reads
        and foreignFactories == 0 and foreignObservations == 0,
        'a failed source binding must stay closed after the accessor restores its helper')
end

for _, client in ipairs({false, true}) do
    for _, timing in ipairs({'late-effect', 'late-finish', 'effect-at-finish'}) do
        local s = returnFixture(client)
        assert(s.settlement.beginReturn(s.current, s.obligation, s.guard))
        s.current.transactionId = 0
        if timing == 'late-effect' then
            assert(s.finishReturn(true))
            s.advance(30001)
            s.observeDestination()
        elseif timing == 'late-finish' then
            s.advance(30001)
            s.observeDestination()
            assert(s.finishReturn(true))
        else
            s.observeDestination()
            assert(s.finishReturn(true))
            s.advance(30001)
        end
        -- No polling occurs between capture and this first explicit late read.
        local expected = timing == 'effect-at-finish' and 'completed' or 'unavailable'
        assert(s.settlement.returnState(s.obligation) == expected,
            timing .. ': observation deadline must expire without polling while preserving effect earned at native finish')
        assert(s.counts() == 0 and s.queue.queue[2] == s.tail,
            timing .. ': timeout observation cannot change native effects or unrelated queue work')
    end
end

for _, client in ipairs({false, true}) do
    for _, order in ipairs({'effect-first', 'finish-first'}) do
        local s = returnFixture(client)
        local settlement, action, obligation = s.settlement, s.current, s.obligation
        assert(settlement.returnState(obligation) == nil and not settlement.finishReturn(obligation, true),
            'an uncaptured obligation has no native outcome')
        assert(settlement.beginReturn(action, obligation, s.guard))
        assert(not settlement.beginReturn(action, obligation, s.guard), 'duplicate begin cannot replace the captured transaction')
        assert(settlement.returnState(obligation) == 'waiting')
        local copied = {}; for key, value in pairs(obligation) do copied[key] = value end
        assert(settlement.returnState(copied) == nil and not settlement.finishReturn(copied, true),
            'a copied obligation cannot observe or finish the exact native return')
        action.transactionId = 0 -- native perform retires its original transaction
        if order == 'effect-first' then
            s.observeDestination()
            assert(settlement.returnState(obligation) == 'waiting', 'visible effect still needs its completed callback')
        end
        assert(s.finishReturn(true))
        assert(not settlement.finishReturn(obligation, true), 'duplicate finish cannot mint another completion')
        if order == 'finish-first' then
            assert(settlement.returnState(obligation) == 'waiting', 'callback success still needs the exact inventory effect')
            -- A client replica may have a new Java proxy for the same identity.
            s.observeDestination(s.item(81, nil))
        end
        s.queue.current, s.queue.queue = s.tail, {s.tail}
        assert(settlement.returnState(obligation) == 'completed'
            and settlement.returnState(obligation) == 'completed', order .. ': exact completion must remain readable after native advancement')
        assert(s.counts() == 0 and #s.queue.queue == 1 and s.queue.queue[1] == s.tail,
            'return observation cannot construct effects or advance/discard unrelated work')
        assert(client and s.transaction.calls == 2 or not client and s.transaction.calls == 0,
            'capture transaction predicates exactly once, only for client transfers')
    end
end

-- A native group may retain the older Java proxy after Host rebinds action.item.
for _, client in ipairs({false, true}) do
    local s = returnFixture(client)
    s.current.queueList[1].items[1] = s.item(81, nil)
    assert(s.settlement.beginReturn(s.current, s.obligation, s.guard),
        'same-ID/same-type native group proxy must retain its return observation')
    s.current.transactionId = 0
    s.observeDestination()
    assert(s.finishReturn(true) and s.settlement.returnState(s.obligation) == 'completed'
        and s.counts() == 0, 'proxy replacement must preserve exact effects without executing a transfer')
end

for _, outcome in ipairs({'rejected', 'absent', 'unconfirmed'}) do
    local s = returnFixture(true)
    s.transaction.done = outcome == 'absent'
    s.transaction.rejected = outcome ~= 'unconfirmed'
    assert(s.settlement.beginReturn(s.current, s.obligation, s.guard))
    s.current.transactionId = 0
    assert(s.finishReturn(true))
    s.observeDestination()
    local expected = outcome == 'rejected' and 'rejected' or 'unavailable'
    assert(s.settlement.returnState(s.obligation) == expected,
        outcome .. ': callback and destination replica cannot invent native transaction success')
    s.transaction.done, s.transaction.rejected = true, false
    assert(s.settlement.returnState(s.obligation) == expected and s.transaction.calls == 2,
        outcome .. ': later helper values cannot revive a retired transaction')
    assert(s.counts() == 0 and s.queue.queue[2] == s.tail)
end

for _, client in ipairs({false, true}) do
    local s = returnFixture(client)
    assert(s.settlement.beginReturn(s.current, s.obligation, s.guard))
    assert(s.finishReturn(false))
    s.observeDestination()
    assert(s.settlement.returnState(s.obligation) == 'unavailable'
        and not s.settlement.finishReturn(s.obligation, true), 'failed native callback cannot become completed later')
end

for _, shape in ipairs({'no-groups', 'duplicate-across-groups', 'no-items', 'duplicate-id', 'conflicting-type', 'oversized', 'sparse', 'interior-hole', 'fractional-id', 'positive-infinity-id', 'negative-infinity-id', 'nan-id', 'different-id', 'different-type', 'no-native', 'foreign-obligation', 'guard'}) do
    local s = returnFixture(true)
    local action = s.current
    if shape == 'no-groups' then action.queueList = {}
    elseif shape == 'duplicate-across-groups' then action.queueList[2] = {items = {s.item(81, s.root)}}
    elseif shape == 'no-items' then action.queueList[1].items = {}
    elseif shape == 'duplicate-id' then action.queueList[1].items[2] = s.item(81, s.root)
    elseif shape == 'conflicting-type' then
        local duplicate = s.item(81, s.root); duplicate.fullType = 'Base.Other'
        action.queueList[1].items[2] = duplicate
    elseif shape == 'oversized' then
        for i = 2, 21 do action.queueList[1].items[i] = s.item(80 + i, s.root) end
    elseif shape == 'sparse' then action.queueList[1].items[3] = s.item(83, s.root)
    elseif shape == 'interior-hole' then
        action.queueList[1].items = {action.item, s.item(82, s.root), s.item(83, s.root), s.item(84, s.root)}
        action.queueList[1].items[2] = nil
        assert(#action.queueList[1].items == 4, 'interior-hole regression needs a nontrivial Lua array boundary')
    elseif shape == 'fractional-id' then action.queueList[1].items[2] = s.item(82.5, s.root)
    elseif shape == 'positive-infinity-id' then action.queueList[1].items[2] = s.item(math.huge, s.root)
    elseif shape == 'negative-infinity-id' then action.queueList[1].items[2] = s.item(-math.huge, s.root)
    elseif shape == 'nan-id' then action.queueList[1].items[2] = s.item(0 / 0, s.root)
    elseif shape == 'different-id' then action.queueList[1].items[1] = s.item(82, s.root)
    elseif shape == 'different-type' then
        local member = s.item(81, s.root); member.fullType = 'Base.Other'
        action.queueList[1].items[1] = member
    elseif shape == 'no-native' then action.action = nil
    elseif shape == 'foreign-obligation' then s.obligation = {phase = 'cleanup', token = s.token}
    else s.guardLive = false end
    assert(not s.settlement.beginReturn(action, s.obligation, s.guard)
        and s.settlement.returnState(s.obligation) == nil, shape .. ': unsupported returns must not acquire an observation')
    assert(s.transaction.calls == 0 and s.counts() == 0, shape .. ': unsupported capture must not touch transaction/effects')
end

for _, transaction in ipairs({0, 1.5, '17', false}) do
    local s = returnFixture(true)
    s.current.transactionId = transaction
    local captured = s.settlement.beginReturn(s.current, s.obligation, s.guard)
    if captured then
        s.finishReturn(true); s.observeDestination()
        assert(s.settlement.returnState(s.obligation) == 'unavailable')
    else assert(s.settlement.returnState(s.obligation) == nil) end
    assert(s.transaction.calls == 0, 'invalid transaction IDs must not query native predicates')
end

for _, mode in ipairs({'missing', 'wrong-id', 'wrong-type', 'wrong-container', 'source-duplicate', 'consumed'}) do
    local s = returnFixture(true)
    assert(s.settlement.beginReturn(s.current, s.obligation, s.guard))
    assert(s.finishReturn(true))
    local observed = s.item(81, s.source)
    s.root.items[81] = nil
    if mode ~= 'missing' then s.source.items[81] = observed end
    if mode == 'wrong-id' then observed.id = 82
    elseif mode == 'wrong-type' then observed.fullType = 'Base.Other'
    elseif mode == 'wrong-container' then observed.container = {}
    elseif mode == 'source-duplicate' then s.root.items[81] = s.item(81, s.root)
    elseif mode == 'consumed' then observed.consumed = true end
    assert(s.settlement.returnState(s.obligation) ~= 'completed', mode .. ': exact destination and removal proof are both required')
    s.advance(30001)
    assert(s.settlement.returnState(s.obligation) == 'unavailable', mode .. ': missing exact effect must expire')
    s.observeDestination()
    assert(s.settlement.returnState(s.obligation) == 'unavailable', mode .. ': an expired observation cannot revive')
end

for _, afterCompleted in ipairs({false, true}) do
    for _, mutation in ipairs({'native', 'character', 'online', 'slot', 'local-player', 'queue', 'generation', 'dead',
        'src', 'dest', 'root-replacement', 'item-id', 'item-type', 'transaction', 'done-helper', 'rejected-helper', 'source-guard', 'closed'}) do
        local s = returnFixture(true)
        local action = s.current
        assert(s.settlement.beginReturn(action, s.obligation, s.guard))
        assert(s.finishReturn(true))
        if afterCompleted then
            s.observeDestination()
            assert(s.settlement.returnState(s.obligation) == 'completed')
        end
        if mutation == 'native' then action.action = {}
        elseif mutation == 'character' then action.character = {}
        elseif mutation == 'online' then s.player.getOnlineID = function() return 102 end
        elseif mutation == 'slot' then s.player.getPlayerNum = function() return 1 end
        elseif mutation == 'local-player' then getSpecificPlayer = function() return {} end
        elseif mutation == 'queue' then ISTimedActionQueue.queues[s.player] = {}
        elseif mutation == 'generation' then s.queue.toolkitOperationGeneration = 1
        elseif mutation == 'dead' then s.player.dead = true
        elseif mutation == 'src' then action.srcContainer = {}
        elseif mutation == 'dest' then action.destContainer = {}
        elseif mutation == 'root-replacement' then s.player.getInventory = function() return {} end
        elseif mutation == 'item-id' then action.item.id = 82
        elseif mutation == 'item-type' then action.item.fullType = 'Base.Other'
        elseif mutation == 'transaction' then action.transactionId = 18
        elseif mutation == 'done-helper' then isItemTransactionDone = function() return true end
        elseif mutation == 'rejected-helper' then isItemTransactionRejected = function() return false end
        elseif mutation == 'closed' then s.settlement.close(s.returnScope)
        else s.guardLive = false end
        assert(s.settlement.returnState(s.obligation) == 'unavailable', mutation .. ': stale ancestry must fail even after completed was observed')
        assert(s.counts() == 0 and s.queue.queue[2] == s.tail, mutation .. ': invalidation must preserve unrelated work')
    end
end

do
    local s = returnFixture(true)
    assert(s.settlement.beginReturn(s.current, s.obligation, s.guard))
    -- A remaining group means native reset for another transaction; this proof
    -- cannot silently claim that whole action's work completed.
    assert(s.settlement.finishReturn(s.obligation, true))
    s.observeDestination()
    assert(s.settlement.returnState(s.obligation) == 'unavailable', 'a continuing native batch is not a completed singleton return')
    s.current.queueList = {}
    assert(s.settlement.returnState(s.obligation) == 'unavailable', 'clearing a later batch cannot revive an unsupported completion')
end

do
    local s = returnFixture(false)
    isItemTransactionDone, isItemTransactionRejected = nil, nil
    assert(s.settlement.beginReturn(s.current, s.obligation, s.guard))
    assert(s.finishReturn(true))
    s.observeDestination()
    assert(s.settlement.returnState(s.obligation) == 'completed', 'SP return observation must not require client transaction helpers')
end

local function batchReturnFixture(client, beforeMerge)
    local s = returnFixture(client)
    s.members = {s.current.item, s.item(82, s.root)}
    s.root.items[82] = s.members[2]
    if not beforeMerge then s.current.queueList[1].items[2] = s.members[2] end
    -- The observer may tolerate a native-selected member, while ordinary source
    -- matching still requires the original item when no member is supplied.
    s.guard = function(action, member)
        return s.guardLive and action == s.current and action.item
            and action.item:getID() == (member and member.id or 81)
            and action.item:getFullType() == (member and member.fullType or 'Base.Test')
    end
    s.move = function(index, replacement)
        local original = s.members[index]
        local observed = replacement or original
        s.root.items[original:getID()] = nil
        original.container = nil
        observed.container = s.source
        s.source.items[original:getID()] = observed
        return observed
    end
    return s
end

local function assertReturnItems(s, first, second)
    local items = s.settlement.returnItems(s.obligation)
    assert(#items == 2 and items[1].id == 81 and items[1].fullType == 'Base.Test'
        and items[2].id == 82 and items[2].fullType == 'Base.Test'
        and items[1].state == first and items[2].state == second,
        'native group must preserve exact identities and independent member states')
    assert(s.counts() == 0 and s.queue.queue[2] == s.tail,
        'native group observation cannot replay effects or edit unrelated work')
    return items
end

do
    local s = batchReturnFixture(false)
    local mutatingGuard = function(action, member)
        local accepted = s.guard(action, member)
        if member then
            member.completed = true
            member.id, member.fullType = 999, 'Base.Other'
        end
        return accepted
    end
    assert(s.settlement.beginReturn(s.current, s.obligation, mutatingGuard))
    assert(s.finishReturn(true))
    assertReturnItems(s, 'waiting', 'waiting')
    s.current.item = s.members[2]
    assertReturnItems(s, 'waiting', 'waiting')
    assert(s.root.items[81] == s.members[1] and s.root.items[82] == s.members[2],
        'guard callback cannot mint native effects or mutate the private item ledger')
    s.move(1); s.move(2)
    assert(s.settlement.returnState(s.obligation) == 'completed')
    assertReturnItems(s, 'completed', 'completed')
end

for _, client in ipairs({false, true}) do
    local s = batchReturnFixture(client)
    -- Replication may leave older proxies in the native group.
    s.current.queueList[1].items = {s.item(81, nil), s.item(82, nil)}
    assert(s.settlement.beginReturn(s.current, s.obligation, s.guard))
    assertReturnItems(s, 'waiting', 'waiting')
    local copied = {}; for key, value in pairs(s.obligation) do copied[key] = value end
    assert(s.settlement.returnItems(copied) == nil, 'copied obligations cannot expose the native ledger')
    s.current.item = s.item(82, nil)
    s.current.transactionId = 0
    s.move(1, s.item(81, nil)); s.move(2, s.item(82, nil))
    assertReturnItems(s, 'waiting', 'waiting')
    assert(s.finishReturn(true) and s.settlement.returnState(s.obligation) == 'completed',
        'native selection of a captured nonoriginal member must preserve the group result')
    local public = assertReturnItems(s, 'completed', 'completed')
    public[1].id, public[1].fullType, public[1].state = 999, 'Base.Other', 'unavailable'
    public[2], public[3] = nil, {id = 83, state = 'completed'}
    assertReturnItems(s, 'completed', 'completed')
    assert(client and s.transaction.calls == 2 or not client and s.transaction.calls == 0,
        'one group must capture its native transaction predicates exactly once')
    s.queue.toolkitOperationGeneration = 1
    assertReturnItems(s, 'unavailable', 'unavailable')
end

do
    local s = batchReturnFixture(false)
    for i = 3, 20 do
        s.members[i] = s.item(80 + i, s.root)
        s.root.items[80 + i] = s.members[i]
        s.current.queueList[1].items[i] = s.members[i]
    end
    assert(s.settlement.beginReturn(s.current, s.obligation, s.guard), 'native maximum group size remains supported')
    for i = 1, 20 do s.move(i) end
    s.current.item = s.members[20]
    assert(s.finishReturn(true) and s.settlement.returnState(s.obligation) == 'completed')
    local items = s.settlement.returnItems(s.obligation)
    assert(#items == 20 and s.counts() == 0)
    for i, member in ipairs(items) do
        assert(member.id == 80 + i and member.fullType == 'Base.Test' and member.state == 'completed')
    end
end

for _, client in ipairs({false, true}) do
    for _, outcome in ipairs({'delayed-sibling', 'missing-sibling', 'late-finish', 'failed-callback'}) do
        local s = batchReturnFixture(client)
        assert(s.settlement.beginReturn(s.current, s.obligation, s.guard))
        s.current.item, s.current.transactionId = s.members[2], 0
        s.move(1)
        if outcome == 'late-finish' then s.advance(30001) end
        assert(s.finishReturn(outcome ~= 'failed-callback'))
        if outcome == 'late-finish' or outcome == 'failed-callback' then
            assertReturnItems(s, 'unavailable', 'unavailable')
        else
            assert(s.settlement.returnState(s.obligation) == 'waiting')
            assertReturnItems(s, 'completed', 'waiting')
            if outcome == 'delayed-sibling' then
                s.move(2, s.item(82, nil))
                assert(s.settlement.returnState(s.obligation) == 'completed')
                assertReturnItems(s, 'completed', 'completed')
            else
                s.advance(30001)
                assert(s.settlement.returnState(s.obligation) == 'unavailable')
                assertReturnItems(s, 'completed', 'unavailable')
                s.move(2)
                assertReturnItems(s, 'completed', 'unavailable')
            end
        end
    end
end

-- A server batch may have a paid prefix while its terminal reply is absent.
-- These Lua endpoint doubles verify owner policy, independently of the actual
-- native server mutation regression: physical presence is not a paired outcome.
do
    local s = batchReturnFixture(true)
    s.transaction.done, s.transaction.rejected = true, true
    assert(s.settlement.beginReturn(s.current, s.obligation, s.guard))
    s.current.item, s.current.transactionId = s.members[2], 0
    s.move(1)
    local otherInventory = {items = {[82] = s.members[2]}}
    s.root.items[82], s.members[2].container = nil, otherInventory
    assert(s.finishReturn(true) and s.settlement.returnState(s.obligation) == 'unavailable',
        'Lua completion and a paid prefix cannot turn missing native authority into success')
    assertReturnItems(s, 'unavailable', 'unavailable')
    assert(s.source.items[81] == s.members[1] and s.root.items[81] == nil
        and s.root.items[82] == nil and otherInventory.items[82] == s.members[2] and s.source.items[82] == nil,
        'unknown batch outcome must preserve the paid prefix and externally moved unspent member')
    s.transaction.rejected = false
    otherInventory.items[82] = nil
    s.members[2].container, s.source.items[82] = s.source, s.members[2]
    assertReturnItems(s, 'unavailable', 'unavailable')
    local constructed, guarded, discarded, released = s.counts()
    assert(constructed == 0 and guarded == 0 and discarded == 0 and released == 0,
        'late outcome/effect must not replay, synthesize cleanup or release an unknown batch')
end

for _, badEffect in ipairs({'wrong-type', 'consumed', 'source-duplicate'}) do
    local s = batchReturnFixture(true)
    assert(s.settlement.beginReturn(s.current, s.obligation, s.guard))
    s.current.item, s.current.transactionId = s.item(82, nil), 0
    s.move(1)
    local observed = s.move(2, s.item(82, nil))
    if badEffect == 'wrong-type' then observed.fullType = 'Base.Other'
    elseif badEffect == 'consumed' then observed.consumed = true
    else s.root.items[82] = s.item(82, s.root) end
    assert(s.finishReturn(true))
    assertReturnItems(s, 'completed', 'waiting')
    s.advance(30001)
    assertReturnItems(s, 'completed', 'unavailable')
end

for _, outcome in ipairs({'rejected', 'absent', 'unconfirmed'}) do
    local s = batchReturnFixture(true)
    s.transaction.done, s.transaction.rejected = outcome == 'absent', outcome ~= 'unconfirmed'
    assert(s.settlement.beginReturn(s.current, s.obligation, s.guard))
    s.current.item, s.current.transactionId = s.members[2], 0
    s.move(1); s.move(2)
    assert(s.finishReturn(true))
    local expected = outcome == 'rejected' and 'rejected' or 'unavailable'
    assertReturnItems(s, expected, expected)
    assert(s.transaction.calls == 2, 'visible members cannot replace missing native group authority')
end

for _, mutation in ipairs({'unknown-member', 'wrong-member-type', 'generation', 'guard', 'closed'}) do
    local s = batchReturnFixture(true)
    assert(s.settlement.beginReturn(s.current, s.obligation, s.guard))
    s.current.item, s.current.transactionId = s.members[2], 0
    s.move(1)
    assert(s.finishReturn(true))
    assertReturnItems(s, 'completed', 'waiting')
    if mutation == 'unknown-member' then s.current.item = s.item(83, nil)
    elseif mutation == 'wrong-member-type' then s.current.item = s.item(82, nil); s.current.item.fullType = 'Base.Other'
    elseif mutation == 'generation' then s.queue.toolkitOperationGeneration = 1
    elseif mutation == 'closed' then s.settlement.close(s.returnScope)
    else s.guardLive = false end
    assert(s.settlement.returnState(s.obligation) == 'unavailable')
    assertReturnItems(s, 'unavailable', 'unavailable')
end

do
    local s = batchReturnFixture(false, true)
    assert(s.settlement.beginReturn(s.current, s.obligation, s.guard))
    s.current.queueList[1].items[2] = s.members[2]
    assert(s.settlement.refreshReturn(s.current, s.obligation), 'SP merge may expand its exact original first group')
    assert(not s.settlement.refreshReturn(s.current, s.obligation), 'one native merge observation cannot refresh twice')
    s.current.item = s.members[2]
    s.move(1); s.move(2)
    assert(s.finishReturn(true) and s.settlement.returnState(s.obligation) == 'completed')
    assertReturnItems(s, 'completed', 'completed')
end

do
    local s = batchReturnFixture(false, true)
    assert(s.settlement.beginReturn(s.current, s.obligation, s.guard))
    s.advance(30001)
    s.current.queueList[1].items[2] = s.members[2]
    s.settlement.refreshReturn(s.current, s.obligation)
    s.current.item = s.members[2]
    s.move(1); s.move(2)
    assert(s.finishReturn(true) and s.settlement.returnState(s.obligation) == 'unavailable',
        'late merge observation must not restart the captured group deadline')
    assertReturnItems(s, 'unavailable', 'unavailable')
end

for _, invalid in ipairs({'finished', 'not-current', 'not-first', 'native', 'guard', 'wrong-first-id', 'wrong-first-type', 'shrink'}) do
    local s = batchReturnFixture(false, invalid ~= 'shrink')
    assert(s.settlement.beginReturn(s.current, s.obligation, s.guard))
    s.current.queueList[1].items[2] = s.members[2]
    if invalid == 'finished' then s.finishReturn(true)
    elseif invalid == 'not-current' then s.queue.current = s.tail
    elseif invalid == 'not-first' then s.queue.queue[1] = s.tail
    elseif invalid == 'native' then s.current.action = {}
    elseif invalid == 'guard' then s.guardLive = false
    elseif invalid == 'wrong-first-id' then s.current.queueList[1].items[1] = s.item(83, s.root)
    elseif invalid == 'wrong-first-type' then
        s.current.queueList[1].items[1] = s.item(81, s.root)
        s.current.queueList[1].items[1].fullType = 'Base.Other'
    elseif invalid == 'shrink' then s.current.queueList[1].items[2] = nil end
    assert(not s.settlement.refreshReturn(s.current, s.obligation), invalid .. ': unsupported merge cannot expand the captured group')
    assert(s.counts() == 0, 'rejected refresh cannot mutate native effects')
end

-- A native executor can consume several groups while retaining its Lua table
-- and Java action. Only its exact observed handoff may start a new attempt.
local function sequenceReturnFixture(client)
    local s = batchReturnFixture(client)
    s.members[3] = s.item(83, s.root)
    s.root.items[83] = s.members[3]
    s.groups = {s.current.queueList[1], {items = {s.members[3]}}}
    s.current.queueList[2] = s.groups[2]
    s.transaction.byId[17] = {done = true, rejected = false}
    s.transaction.byId[18] = {done = true, rejected = false}
    s.consume = function(nextTransaction)
        local consumed = table.remove(s.current.queueList, 1)
        s.current.item = consumed.items[#consumed.items]
        local nextGroup = s.current.queueList[1]
        if nextGroup then s.current.item = nextGroup.items[1] end
        s.current.transactionId = nextGroup and (nextTransaction or 18) or 0
        return s.settlement.finishReturn(s.obligation, true)
    end
    s.begin = function() return s.settlement.beginReturn(s.current, s.obligation, s.guard) end
    s.history = function() return s.settlement.returnAttempts(s.obligation) end
    s.unchanged = function()
        assert(s.counts() == 0 and s.queue.queue[2] == s.tail,
            'attempt observation must not construct, transfer, cancel or reorder native work')
    end
    return s
end

for _, client in ipairs({false, true}) do
    local s = sequenceReturnFixture(client)
    local native = s.current.action
    assert(s.begin() and not s.begin())
    local queries = s.transaction.calls
    assert(s.settlement.returnMatches(s.current, s.obligation))
    assert(s.transaction.calls == queries and #s.history() == 1,
        'matching the bound cursor is a pure observation and cannot capture another attempt')
    s.move(1); s.move(2)
    assert(s.consume() and s.settlement.returnState(s.obligation) == 'waiting',
        'successful first group must await the exact native continuation')
    assert(s.current.action == native and s.settlement.returnMatches(s.current, s.obligation))
    assert(s.begin() and not s.begin(), 'same native pointer must permit exactly one next attempt')
    s.move(3)
    assert(s.consume() and s.settlement.returnState(s.obligation) == 'completed')
    local history = s.history()
    assert(#history == 2 and history[1].ordinal == 1 and history[2].ordinal == 2
        and history[1].phase == 'perform' and history[2].phase == 'perform'
        and history[1].state == 'completed' and history[2].state == 'completed'
        and history[1].transaction == (client and 17 or 0) and history[2].transaction == (client and 18 or 0)
        and history[1].authority == (client and 'completed' or 'native')
        and #history[1].items == 2 and #history[2].items == 1
        and history[1].items[1].id == 81 and history[1].items[2].id == 82 and history[2].items[1].id == 83)
    assert(client and s.transaction.calls == 4 or not client and s.transaction.calls == 0)
    assert(not s.settlement.returnMatches(s.tail, s.obligation) and not s.begin())
    history[1].items[1].id, history[1].items[1].state = 999, 'unavailable'
    history[1].state, history[2], history[3] = 'rejected', nil, {ordinal = 3}
    local fresh = s.history()
    assert(#fresh == 2 and fresh[1].state == 'completed' and fresh[1].items[1].id == 81
        and fresh[1].items[1].state == 'completed', 'attempt history must expose fresh immutable value copies')
    local copied = {}; for key, value in pairs(s.obligation) do copied[key] = value end
    assert(s.settlement.returnAttempts(copied) == nil
        and not s.settlement.returnMatches(s.current, copied), 'history cannot forge the private observation capability')
    s.unchanged()
end

for _, client in ipairs({false, true}) do
    for _, sibling in ipairs({'timely', 'expired'}) do
        local s = sequenceReturnFixture(client)
        assert(s.begin()); s.move(1); assert(s.consume())
        s.advance(20000)
        assert(s.begin()); s.move(3); assert(s.consume())
        if sibling == 'timely' then
            s.move(2)
            assert(s.settlement.returnState(s.obligation) == 'completed',
                'first group replication may settle while a later group has already finished')
        else
            s.advance(10001)
            assert(s.settlement.returnState(s.obligation) == 'unavailable')
        end
        local history, items = s.history(), s.settlement.returnItems(s.obligation)
        assert(history[1].items[1].state == 'completed' and history[2].items[1].state == 'completed'
            and items[1].state == 'completed' and items[3].state == 'completed')
        assert(history[1].items[2].state == (sibling == 'timely' and 'completed' or 'unavailable'),
            'each group deadline must preserve earned siblings and later successful groups')
        if sibling == 'expired' then
            s.move(2)
            assert(s.history()[1].items[2].state == 'unavailable', 'expired old group must not revive from a late effect')
        end
        s.unchanged()
    end
end

for _, client in ipairs({false, true}) do
    local s = sequenceReturnFixture(client)
    assert(s.begin()); s.move(1); s.move(2); assert(s.consume())
    s.advance(31000)
    assert(s.begin()); assert(s.consume())
    assert(s.settlement.returnState(s.obligation) == 'waiting')
    s.advance(1000); s.move(3)
    assert(s.settlement.returnState(s.obligation) == 'completed'
        and s.history()[2].state == 'completed',
        'later attempt deadline must start at its own perform boundary, after the earlier deadline')
    s.unchanged()
end

for _, client in ipairs({false, true}) do
    local s = sequenceReturnFixture(client)
    assert(s.begin()); s.move(1); assert(s.consume())
    assert(s.begin()); s.move(3); assert(s.consume())
    s.queue.toolkitOperationGeneration = 1
    assert(s.settlement.returnState(s.obligation) == 'unavailable')
    s.move(2)
    local history = s.history()
    assert(history[1].items[1].state == 'completed' and history[1].items[2].state == 'unavailable'
        and history[2].items[1].state == 'completed',
        'stale archival reads must retain earned effects without upgrading later stale replication')
    for _, member in ipairs(s.settlement.returnItems(s.obligation)) do
        assert(member.state == 'unavailable', 'archival effects must not grant live queue rights')
    end
    s.unchanged()
end

for _, outcome in ipairs({'rejected', 'absent', 'unconfirmed'}) do
    local s = sequenceReturnFixture(true)
    assert(s.begin()); s.move(1); s.move(2); assert(s.consume())
    s.transaction.byId[18] = {done = outcome == 'absent', rejected = outcome ~= 'unconfirmed'}
    assert(s.begin()); s.move(3); assert(s.consume())
    local expected = outcome == 'rejected' and 'rejected' or 'unavailable'
    assert(s.settlement.returnState(s.obligation) == expected)
    local history = s.history()
    assert(history[1].state == 'completed' and history[1].items[1].state == 'completed'
        and history[1].items[2].state == 'completed' and history[2].state == expected
        and history[2].items[1].state == expected,
        outcome .. ': later transaction failure cannot erase earlier exact committed effects')
    s.transaction.byId[17], s.transaction.byId[18] = {done = false, rejected = true}, {done = true, rejected = false}
    assert(s.history()[1].state == 'completed' and s.history()[2].state == expected and s.transaction.calls == 4,
        'finished attempts must never query removed or reused native transaction IDs')
    s.unchanged()
end

for _, client in ipairs({false, true}) do
    for _, outcome in ipairs({'completed', 'rejected', 'absent', 'unconfirmed'}) do
      for _, visible in ipairs({false, true}) do
        local s = sequenceReturnFixture(client)
        assert(s.begin()); s.move(1); s.move(2); assert(s.consume())
        s.transaction.byId[18] = {done = outcome == 'completed' or outcome == 'absent',
            rejected = outcome == 'rejected' or outcome == 'absent'}
        -- A committed Host transaction can already have replicated before stop.
        -- This test moves it explicitly; the observer must never execute it.
        if visible then s.move(3) end
        assert(s.settlement.stopReturn(s.current, s.obligation, s.guard))
        assert(not s.settlement.stopReturn(s.current, s.obligation, s.guard)
            and not s.begin(), 'stop cannot allocate a duplicate attempt or restart native work')
        local history = s.history()
        local stopped = client and outcome == 'rejected' and 'rejected' or 'unavailable'
        assert(#history == 2 and history[1].phase == 'perform' and history[1].state == 'completed'
            and history[2].phase == 'stop' and history[2].state == stopped
            and history[2].items[1].state == (client and visible and outcome == 'completed' and 'completed' or stopped)
            and s.settlement.returnState(s.obligation) == stopped,
            outcome .. ': stop records exact authority and earned Host effects without normal completion')
        local calls = s.transaction.calls
        s.current.transactionId = 0 -- native stop removes its transaction next
        s.queue.toolkitOperationGeneration = 1
        assert(s.settlement.returnState(s.obligation) == 'unavailable'
            and not s.settlement.returnMatches(s.current, s.obligation))
        history = s.history()
        assert(history[1].state == 'completed' and history[1].items[1].state == 'completed'
            and history[2].phase == 'stop' and s.transaction.calls == calls,
            'reset may revoke live rights but cannot erase or requery historical attempts')
        local items = s.settlement.returnItems(s.obligation)
        for _, member in ipairs(items) do assert(member.state == 'unavailable') end
        s.unchanged()
      end
    end
end

for _, mutation in ipairs({'group-ref', 'group-members', 'item-id', 'item-type', 'transaction', 'native', 'current',
    'head', 'generation', 'queue', 'source-guard', 'done-helper', 'rejected-helper', 'create-helper', 'remove-helper'}) do
    local s = sequenceReturnFixture(true)
    assert(s.begin()); s.move(1); s.move(2); assert(s.consume())
    local calls = s.transaction.calls
    if mutation == 'group-ref' then s.current.queueList[1] = {items = {s.members[3]}}
    elseif mutation == 'group-members' then s.current.queueList[1].items[2] = s.item(84, s.root)
    elseif mutation == 'item-id' then s.current.item = s.item(84, s.root)
    elseif mutation == 'item-type' then s.current.item = s.item(83, s.root); s.current.item.fullType = 'Base.Other'
    elseif mutation == 'transaction' then s.current.transactionId = 19
    elseif mutation == 'native' then s.current.action = {}
    elseif mutation == 'current' then s.queue.current = s.tail
    elseif mutation == 'head' then s.queue.queue[1] = s.tail
    elseif mutation == 'generation' then s.queue.toolkitOperationGeneration = 1
    elseif mutation == 'queue' then ISTimedActionQueue.queues[s.player] = {}
    elseif mutation == 'source-guard' then s.guardLive = false
    elseif mutation == 'done-helper' then isItemTransactionDone = function() error('foreign done helper') end
    elseif mutation == 'rejected-helper' then isItemTransactionRejected = function() error('foreign rejected helper') end
    elseif mutation == 'create-helper' then createItemTransaction = function() error('foreign create helper') end
    else removeItemTransaction = function() error('foreign remove helper') end
    end
    assert(not s.begin() and s.transaction.calls == calls,
        mutation .. ': unproven continuation must not allocate or query a new attempt')
    local history = s.history()
    assert(#history == 1 and history[1].state == 'completed' and history[1].items[1].state == 'completed',
        mutation .. ': invalid cursor cannot rewrite already-earned historical effects')
    assert(s.counts() == 0, mutation .. ': rejected continuation cannot execute native work')
end

for _, outcome in ipairs({'completed', 'rejected'}) do
    local s = sequenceReturnFixture(true)
    assert(s.begin()); s.move(1); s.move(2); assert(s.consume(17))
    -- Native byte IDs can wrap/reuse while the same executor continues.
    s.transaction.byId[17] = {done = outcome == 'completed', rejected = outcome == 'rejected'}
    assert(s.begin()); s.move(3); assert(s.consume())
    local history = s.history()
    assert(#history == 2 and history[1].transaction == 17 and history[2].transaction == 17
        and history[1].state == 'completed' and history[2].state == outcome
        and s.transaction.calls == 4, 'numeric transaction reuse must bind a fresh ordinal without requerying old authority')
    s.unchanged()
end

for _, client in ipairs({false, true}) do
    local s = sequenceReturnFixture(client)
    assert(s.begin())
    local added = s.item(84, s.root)
    s.root.items[84] = added
    if client then
        table.remove(s.current.queueList, 1)
        s.current.item = s.members[2]
    end
    s.groups[2].items[2] = added
    assert(s.settlement.refreshReturn(s.current, s.obligation), 'native merge may append exact future group members')
    assert(not s.settlement.refreshReturn(s.current, s.obligation), 'one attempt may accept its native merge only once')
    s.move(1); s.move(2)
    if client then
        s.current.item, s.current.transactionId = s.members[3], 18
        assert(s.settlement.finishReturn(s.obligation, true))
    else assert(s.consume()) end
    assert(s.begin()); s.move(3)
    s.root.items[84], added.container, s.source.items[84] = nil, s.source, added
    assert(s.consume() and s.settlement.returnState(s.obligation) == 'completed')
    local history = s.history()
    assert(#history[1].items == 2 and #history[2].items == 2 and history[2].items[2].id == 84
        and history[2].items[2].state == 'completed', 'Host post-consumption merge cannot attach future members to the old receipt')
    s.unchanged()
end

for _, client in ipairs({false, true}) do
    local s = sequenceReturnFixture(client)
    assert(s.begin())
    s.members[4] = s.item(84, s.root)
    s.root.items[84] = s.members[4]
    if client then
        table.remove(s.current.queueList, 1)
        s.current.item = s.members[2]
    end
    s.current.queueList[#s.current.queueList + 1] = {items = {s.members[4]}}
    assert(s.settlement.refreshReturn(s.current, s.obligation), 'native merge may append a whole future group')
    s.move(1); s.move(2)
    if client then
        s.current.item, s.current.transactionId = s.members[3], 18
        assert(s.settlement.finishReturn(s.obligation, true))
    else assert(s.consume()) end
    assert(s.begin()); s.move(3); assert(s.consume(19))
    assert(s.begin()); s.move(4); assert(s.consume())
    local history = s.history()
    assert(s.settlement.returnState(s.obligation) == 'completed' and #history == 3
        and history[3].items[1].id == 84 and history[3].items[1].state == 'completed',
        'new future groups require their own callback and authority attempt')
    s.unchanged()
end

for _, client in ipairs({false, true}) do
    local s = sequenceReturnFixture(client)
    assert(s.begin()); s.move(1); s.move(2); assert(s.consume())
    s.queue.current, s.queue.queue = s.tail, {s.tail}
    assert(s.settlement.returnState(s.obligation) == 'unavailable',
        'a disappeared native continuation must not wait forever or regain a live capability')
    local history = s.history()
    assert(history[1].state == 'completed' and history[1].items[1].state == 'completed',
        'unexpected advancement must preserve the immutable earned history')
end
-- Kahlua exposes pairs but no global next; use its actual available boundary.
local savedNext = next
next = nil
-- Pickup claims are candidates until the exact native attempt earns an effect.
local function pickupFixture(client, ids, carried)
    local s = setup(client)
    if carried then
        local owner=s.item(901,s.root);owner.class='InventoryContainer'
        owner.getInventory=function()return s.source end
        s.source.class='ItemContainer';s.source.getContainingItem=function()return owner end
        s.root.items[901]=owner;s.sourceOwner=owner
    end
    s.root.isExistYet = function() return true end
    s.scope = s.settlement.deferred(s.player, s.token)
    s.pickups, s.members, s.owners = {}, {}, {}
    s.guard = function(action, member)
        return s.guardLive ~= false and action.character == s.player and action.item
            and (not member or action.item:getID() == member.id and action.item:getFullType() == member.fullType)
    end
    for index, id in ipairs(ids or {181}) do
        local owner, value = index == 1 and s.token or {}, s.item(id, s.source)
        s.source.items[id] = value
        local action = {Type = 'ISInventoryTransferAction', character = s.player, toolkitQueueOperation = owner,
            item = value, srcContainer = s.source, destContainer = s.root, action = {},
            queueList = {{items = {value}}}, transactionId = 17 + index - 1}
        owner.toolkitPickups = {[value] = s.source}
        s.settlement.remember(s.scope, action, {knownInputs = true, items = {[id] = true}})
        s.settlement.preparePickup(s.scope, action)
        s.pickups[index], s.members[index], s.owners[index] = action, value, owner
    end
    s.pickup = s.pickups[1]
    s.queue.current, s.queue.queue = s.pickup, {}
    for _, action in ipairs(s.pickups) do s.queue.queue[#s.queue.queue + 1] = action end
    s.queue.queue[#s.queue.queue + 1] = s.tail
    s.mergePickup = function(separateGroup)
        s.settlement.beforePickupMerge(s.scope, s.pickup, s.guard)
        if separateGroup then s.pickup.queueList[#s.pickup.queueList + 1] = {items = {s.members[2]}}
        else s.pickup.queueList[1].items[#s.pickup.queueList[1].items + 1] = s.members[2] end
        assert(table.remove(s.queue.queue, 2) == s.pickups[2], 'fixture must remove the actual native child')
        for key in pairs(s.pickups[2]) do s.pickups[2][key] = nil end
        s.settlement.refreshPickup(s.scope, s.pickup)
    end
    s.movePickup = function(index, replacement)
        local old = s.members[index]
        local live = replacement or old
        s.source.items[old:getID()], old.container = nil, nil
        live.container, s.root.items[old:getID()] = s.root, live
        return live
    end
    s.finishPickup = function(succeeded)
        s.pickup.queueList, s.pickup.transactionId = {}, 0
        local result = s.settlement.finishPickup(s.scope, s.pickup, succeeded)
        s.settlement.poll(s.scope)
        return result
    end
    s.makeReturn = function()
        local action = {Type = 'ISInventoryTransferAction', character = s.player,
            toolkitQueueOperation = {}, item = s.members[1], srcContainer = s.root, destContainer = s.source,
            action = {}, transactionId = 71, queueList = {{items = s.members}}}
        s.queue.current, s.queue.queue = action, {action, s.tail}
        s.returnObligation = s.settlement.obligation(s.settlement.context(s.scope))
        assert(s.returnObligation and s.settlement.beginReturn(action, s.returnObligation, s.guard))
        s.returnAction = action
    end
    s.completeReturn = function()
        for _, value in ipairs(s.members) do
            local live = s.root:getItemById(value:getID())
            if live then live.container, s.root.items[value:getID()], s.source.items[value:getID()] = s.source, nil, live end
        end
        s.returnAction.item, s.returnAction.queueList, s.returnAction.transactionId = s.members[#s.members], {}, 0
        assert(s.settlement.finishReturn(s.returnObligation, true))
    end
    return s
end
-- Explicitly cancelling one pending return retains the exact earned item while
-- the body keeps running. Later body cancellation cannot recreate that return.
local function pendingReturnFixture(client, unearned, carried)
    local s = pickupFixture(client,nil,carried)
    assert(s.settlement.beginPickup(s.scope, s.pickup, s.guard))
    s.movePickup(1)
    if not unearned then assert(s.finishPickup(true)) end
    s.current.Type = 'ISReadABook'
    local action = {Type = 'ISInventoryTransferAction', character = s.player, toolkitQueueOperation = s.token,
        item = s.members[1], srcContainer = s.root, destContainer = s.source, allowMissingItems = true}
    s.settlement.track(s.current, 'body'); s.settlement.track(action, 'body')
    s.queue.current, s.queue.queue = s.current, {s.current, action, s.tail}
    PZSurvivorToolkit.ActionQueuePolicy.matchesNative = function(value) return value == action and s.nativeLive ~= false end
    s.returnGuard = function(value, member)
        return s.returnGuardLive ~= false and value == action and member.id == 181 and member.fullType == 'Base.Test'
    end
    s.pendingReturn = action
    return s
end
-- Host pickup replication may leave a pending native return holding its old
-- proxy. Preview resolves only the private earned loan and never rewrites it.
local function pendingReplicaReturnFixture(client)
    local s = pendingReturnFixture(client)
    s.requestedItem = s.pendingReturn.item
    s.carriedItem = s.item(s.requestedItem:getID(), s.root)
    s.requestedItem.container = nil
    s.root.items[s.carriedItem:getID()] = s.carriedItem
    s.pendingReturn.queueList = {{items = {s.requestedItem}}}
    return s
end
do
    local s = pendingReplicaReturnFixture(true)
    local action, requested, carried = s.pendingReturn, s.requestedItem, s.carriedItem
    local group, members = action.queueList[1], action.queueList[1].items
    local authorityReads = s.transaction.calls
    assert(s.settlement.canWaivePendingReturn(action, s.returnGuard),
        'Host exact earned return must resolve its current direct-root replica')
    local handle = assert(s.settlement.pendingReturnWaiver(action, s.returnGuard))
    assert(action.item == requested and action.queueList[1] == group and group.items == members
        and members[1] == requested and s.root.items[181] == carried
        and s.settlement.operationState(s.current).borrowings[1].state == 'active' and s.counts() == 0,
        'Host replica preview changed native item/group, debt or inventory')
    local oldIntent, retained = PZSurvivorToolkit.ActionQueueTidyIntent, nil
    PZSurvivorToolkit.ActionQueueTidyIntent = {keepReturn = function(actual, capability)
        assert(actual.item == requested and members[1] == requested,
            'P4 publication must see the original native item/group binding')
        retained = assert(s.settlement.returnRetention(capability, actual))
        assert(retained.item == carried and retained.requestedItem == requested)
        return true
    end}
    assert(s.settlement.waivePendingReturn(handle, action, s.returnGuard))
    assert(retained.item == carried and action.item == carried and members[1] == requested
        and s.root.items[181] == carried and requested:getContainer() == nil and s.counts() == 0
        and s.transaction.calls == authorityReads,
        'Host committed Keep must publish the exact carried member without native work')
    PZSurvivorToolkit.ActionQueueTidyIntent = oldIntent
end
for _, change in ipairs({'sp', 'requested-id', 'requested-type', 'carried-id', 'carried-type', 'consumed',
    'nested', 'duplicate', 'nested-duplicate', 'stale-duplicate', 'unearned', 'native', 'native-error', 'guard', 'guard-error'}) do
    local s = pendingReplicaReturnFixture(change ~= 'sp')
    local action, requested, carried = s.pendingReturn, s.requestedItem, s.carriedItem
    if change == 'requested-id' then requested.id = 999
    elseif change == 'requested-type' then requested.fullType = 'Base.Other'
    elseif change == 'carried-id' then carried.id = 999
    elseif change == 'carried-type' then carried.fullType = 'Base.Other'
    elseif change == 'consumed' then carried.consumed = true
    elseif change == 'nested' then carried.container = {}
    elseif change == 'duplicate' then s.source.items[181] = s.item(181, s.source)
    elseif change == 'nested-duplicate' then s.source.items[181] = s.item(181, {})
    elseif change == 'stale-duplicate' then s.source.items[181] = s.item(181, nil)
    elseif change == 'unearned' then
        -- Possession and a queued return cannot substitute for its private receipt.
        s = pendingReturnFixture(true, true)
        action, requested = s.pendingReturn, s.pendingReturn.item
        carried = s.item(181, s.root); requested.container = nil; s.root.items[181] = carried
    elseif change == 'native' then s.nativeLive = false
    elseif change == 'native-error' then PZSurvivorToolkit.ActionQueuePolicy.matchesNative = function() error('unavailable source') end
    elseif change == 'guard' then s.returnGuardLive = false
    elseif change == 'guard-error' then s.returnGuard = function() error('unavailable guard') end end
    assert(not s.settlement.canWaivePendingReturn(action, s.returnGuard)
        and not s.settlement.pendingReturnWaiver(action, s.returnGuard), change .. ': unsupported replica acquired Keep')
    assert(action.item == requested and s.root.items[181] == carried
        and s.settlement.operationState(s.current).borrowings[1].state ~= 'waived' and s.counts() == 0,
        change .. ': rejected replica preview changed the native action or debt')
end
for _, change in ipairs({'replacement', 'requested-replacement', 'destination', 'source', 'token', 'generation',
    'native-start', 'current-native', 'list', 'step-start', 'shared', 'owner', 'guard-replacement', 'late-missing', 'late-consumed',
    'late-duplicate', 'late-endpoint', 'late-generation', 'late-forcecancel', 'getter-replacement'}) do
    local s = pendingReplicaReturnFixture(true)
    local action, requested, carried = s.pendingReturn, s.requestedItem, s.carriedItem
    local reenter, originalGuard = nil, s.returnGuard
    s.returnGuard = function(...)
        local valid = originalGuard(...)
        if reenter then reenter() end
        return valid
    end
    local handle = assert(s.settlement.pendingReturnWaiver(action, s.returnGuard))
    local guard = s.returnGuard
    local late
    if change == 'replacement' then s.root.items[181] = s.item(181, s.root)
    elseif change == 'requested-replacement' then action.item = s.item(181, nil)
    elseif change == 'destination' then action.destContainer = {}
    elseif change == 'source' then action.srcContainer = {}
    elseif change == 'token' then action.toolkitQueueOperation = {}
    elseif change == 'generation' then s.queue.toolkitOperationGeneration = 1
    elseif change == 'native-start' then action.action = {}
    elseif change == 'current-native' then s.current.action = {}
    elseif change == 'list' then s.queue.queue = {s.current, action, s.tail}
    elseif change == 'step-start' then s.settlement.started(action)
    elseif change == 'shared' then s.settlement.remember(s.scope, {character = s.player, toolkitQueueOperation = {}}, {items = {[181] = true}})
    elseif change == 'owner' then s.scope.tasks[s.token] = nil
    elseif change == 'guard-replacement' then guard = function() return true end
    elseif change == 'getter-replacement' then
        local calls = 0
        carried.getIsCraftingConsumed = function()
            calls = calls + 1
            if calls == 2 then s.root.items[181] = s.item(181, s.root) end
            return false
        end
    else late = change end
    if late then
        -- The exact guard identity captured by the capability remains unchanged.
        reenter = function()
            if late == 'late-missing' then s.root.items[181] = nil
            elseif late == 'late-consumed' then carried.consumed = true
            elseif late == 'late-duplicate' then s.source.items[181] = s.item(181, s.source)
            elseif late == 'late-endpoint' then action.destContainer = {}
            elseif late == 'late-generation' then s.queue.toolkitOperationGeneration = 1
            elseif late == 'late-forcecancel' then action.forceCancel = function() error('foreign cancel must not run') end end
        end
    end
    local before = action.item
    assert(not s.settlement.waivePendingReturn(handle, action, guard), change .. ': stale Host capability waived debt')
    assert(action.item == before and s.counts() == 0, change .. ': rejection rebound or constructed native work')
    local state = s.settlement.operationState(s.current)
    assert(not state or state.borrowings[1].state == 'active', change .. ': rejected commit changed its earned loan')
end
-- The final exact lookup is a callback boundary too: it cannot replace a
-- source-proven native group/handler/owner after the reviewed guard returned.
for _, change in ipairs({'groups', 'group', 'items', 'member', 'append', 'allow-missing', 'forcecancel',
    'complete', 'native', 'token', 'list', 'claim'}) do
    local s = pendingReplicaReturnFixture(true)
    local action, requested = s.pendingReturn, s.requestedItem
    local handle = assert(s.settlement.pendingReturnWaiver(action, s.returnGuard))
    local lookup, calls = s.root.getItemById, 0
    s.root.getItemById = function(self, id)
        calls = calls + 1
        if calls == 4 then
            if change == 'groups' then action.queueList = {{items = {requested}}}
            elseif change == 'group' then action.queueList[1] = {items = {requested}}
            elseif change == 'items' then action.queueList[1].items = {requested}
            elseif change == 'member' then action.queueList[1].items[1] = s.item(181, nil)
            elseif change == 'append' then action.queueList[1].items[2] = requested
            elseif change == 'allow-missing' then action.allowMissingItems = false
            elseif change == 'forcecancel' then action.forceCancel = function() error('foreign cancel') end
            elseif change == 'complete' then action.onCompleteFunc = function() error('foreign completion') end
            elseif change == 'native' then s.current.action = {}
            elseif change == 'token' then action.toolkitQueueOperation = {}
            elseif change == 'list' then s.queue.queue = {s.current, action, s.tail}
            elseif change == 'claim' then s.scope.tasks[{}] = {items = {[181] = true}, pickups = {}, actions = {}} end
        end
        return lookup(self, id)
    end
    assert(not s.settlement.waivePendingReturn(handle, action, s.returnGuard) and calls == 4,
        change .. ': final lookup mutation escaped source/group freshness')
    assert(action.item == requested and s.settlement.operationState(s.current).borrowings[1].state == 'active'
        and s.counts() == 0, change .. ': rejected lookup changed item/debt or constructed work')
end
-- Ordinary exact-reference waivers keep their existing single native lookup
-- and rights even outside the newly bounded Host replacement slice.
for _, client in ipairs({false, true}) do
    local s = pendingReturnFixture(client)
    while #s.queue.queue < 33 do s.queue.queue[#s.queue.queue + 1] = s.action() end
    local lookup, calls = s.root.getItemById, 0
    s.root.getItemById = function(self, id) calls = calls + 1; return lookup(self, id) end
    s.source.getItemById = function() error('strict exact-reference waiver must not inspect destination') end
    assert(s.settlement.canWaivePendingReturn(s.pendingReturn, s.returnGuard) and calls == 1,
        'legacy exact-reference waiver acquired replica snapshots/lookups/bounds')
end
for _, limit in ipairs({'queue', 'claims'}) do
    local s = pendingReplicaReturnFixture(true)
    if limit == 'queue' then while #s.queue.queue < 33 do s.queue.queue[#s.queue.queue + 1] = s.action() end
    else for _ = 1, 129 do s.scope.tasks[{}] = {items = {}, pickups = {}, actions = {}} end end
    assert(not s.settlement.canWaivePendingReturn(s.pendingReturn, s.returnGuard),
        limit .. ': Host replacement capability must fail closed outside its bounded slice')
    assert(s.pendingReturn.item == s.requestedItem and s.counts() == 0)
end
for _, failure in ipairs({'reject', 'error', 'changed-item', 'changed-endpoint', 'replaced-carried'}) do
    local s = pendingReplicaReturnFixture(true)
    local action, requested, carried = s.pendingReturn, s.requestedItem, s.carriedItem
    local handle = assert(s.settlement.pendingReturnWaiver(action, s.returnGuard))
    local oldIntent, foreign = PZSurvivorToolkit.ActionQueueTidyIntent, s.item(181, nil)
    PZSurvivorToolkit.ActionQueueTidyIntent = {keepReturn = function(actual, capability)
        assert(actual.item == requested)
        local retained = assert(s.settlement.returnRetention(capability, actual))
        assert(retained.item == carried and retained.requestedItem == requested)
        if failure == 'error' then error('fixture unavailable integration') end
        if failure == 'changed-item' then actual.item = foreign
        elseif failure == 'changed-endpoint' then actual.destContainer = {}
        elseif failure == 'replaced-carried' then s.root.items[181] = s.item(181, s.root) end
        return false
    end}
    assert(not s.settlement.waivePendingReturn(handle, action, s.returnGuard), failure .. ': publication failure was committed')
    assert(action.item == (failure == 'changed-item' and foreign or requested)
        and s.settlement.operationState(s.current).borrowings[1].state == 'active'
        and not s.settlement.returnRetention(handle, action) and s.counts() == 0,
        failure .. ': publication rollback lost the original binding/debt or overwrote a foreign binding')
    PZSurvivorToolkit.ActionQueueTidyIntent = oldIntent
end
do
    local s = pendingReplicaReturnFixture(true)
    local action, requested, foreign = s.pendingReturn, s.requestedItem, s.item(181, nil)
    local handle = assert(s.settlement.pendingReturnWaiver(action, s.returnGuard))
    local oldIntent = PZSurvivorToolkit.ActionQueueTidyIntent
    PZSurvivorToolkit.ActionQueueTidyIntent = {keepReturn = function(actual, capability)
        assert(actual.item == requested and s.settlement.returnRetention(capability, actual).item == s.carriedItem)
        actual.item = foreign
        return true
    end}
    assert(s.settlement.waivePendingReturn(handle, action, s.returnGuard) and action.item == foreign
        and s.settlement.operationState(s.current).borrowings[1].state == 'waived',
        'successful publication must not overwrite a callback-owned item binding')
    PZSurvivorToolkit.ActionQueueTidyIntent = oldIntent
end
-- Once trusted publication succeeds, a following Host refresh cannot turn
-- that committed Keep back into an owed return. No post-publication read runs.
do
    local s = pendingReplicaReturnFixture(true)
    local action, requested, carried = s.pendingReturn, s.requestedItem, s.carriedItem
    local handle = assert(s.settlement.pendingReturnWaiver(action, s.returnGuard))
    local oldIntent, lookup = PZSurvivorToolkit.ActionQueueTidyIntent, s.root.getItemById
    local published, refreshed = nil, s.item(181, s.root)
    PZSurvivorToolkit.ActionQueueTidyIntent = {keepReturn = function(actual, capability)
        published = assert(s.settlement.returnRetention(capability, actual)).item
        s.root.items[181], carried.container = refreshed, nil
        s.root.getItemById = function() error('successful publication must be the last callback boundary') end
        return true
    end}
    assert(s.settlement.waivePendingReturn(handle, action, s.returnGuard))
    s.root.getItemById = lookup
    assert(published == carried and action.item == carried and action.queueList[1].items[1] == requested
        and s.root.items[181] == refreshed and s.settlement.operationState(s.current).borrowings[1].state == 'waived')
    table.remove(s.queue.queue, 2)
    s.token.toolkitCancelled = true
    assert(s.settlement.finish(s.queue, {action = s.current, token = s.token}, s.discard))
    assert(s.counts() == 0 and s.queue.queue[2] == s.tail and s.root.items[181] == refreshed,
        'a committed Host Keep was retroactively reactivated by another exact replica')
    PZSurvivorToolkit.ActionQueueTidyIntent = oldIntent
end
print('Pending return Keep: Host exact live replica, strict SP, fresh dual identity, guard reentry and publication rollback passed.')
for _, client in ipairs({false, true}) do
    local s = pendingReturnFixture(client)
    local action = s.pendingReturn
    local handle = s.settlement.pendingReturnWaiver(action, s.returnGuard)
    assert(handle and s.settlement.canWaivePendingReturn(action, s.returnGuard)
        and s.settlement.operationState(s.current).borrowings[1].state == 'active',
        'preview must not waive an earned obligation')
    assert(s.settlement.waivePendingReturn(handle, action, s.returnGuard))
    assert(not s.settlement.waivePendingReturn(handle, action, s.returnGuard)
        and not s.settlement.pendingReturnWaiver(action, s.returnGuard), 'the exact loan can be waived only once')
    assert(s.queue.current == s.current and s.queue.queue[2] == action and s.root.items[181] == action.item
        and action.item:getContainer() == s.root and s.counts() == 0,
        'waiving a loan must not schedule, remove, transfer or release any native work')
    table.remove(s.queue.queue, 2)
    assert(s.settlement.operationState(s.current).borrowings[1].state == 'waived')
    s.token.toolkitCancelled = true
    assert(s.settlement.finish(s.queue, {action = s.current, token = s.token}, s.discard))
    assert(s.counts() == 0 and s.queue.queue[2] == s.tail and s.root.items[181] == action.item,
        'later cancellation must not resurrect a waived loan from its legacy pickup hint')
end
-- A committed keep intent crosses to the existing restoration integration only
-- at the synchronous private boundary; neither preview nor history can replay it.
for _, client in ipairs({false, true}) do
    local s = pendingReturnFixture(client)
    local action = s.pendingReturn
    local handle = s.settlement.pendingReturnWaiver(action, s.returnGuard)
    assert(not s.settlement.returnRetention({}, action) and not s.settlement.returnRetention(handle, action))
    local oldIntent = PZSurvivorToolkit.ActionQueueTidyIntent
    local receipt, calls
    calls = 0
    PZSurvivorToolkit.ActionQueueTidyIntent = {keepReturn = function(actual, capability)
        calls = calls + 1
        assert(actual == action and capability == handle)
        assert(not s.settlement.returnRetention(capability, s.current))
        receipt = assert(s.settlement.returnRetention(capability, actual))
        assert(not s.settlement.returnRetention(capability, actual), 'a committed keep receipt is one-use')
        return true
    end}
    assert(s.settlement.waivePendingReturn(handle, action, s.returnGuard))
    assert(calls == 1 and receipt.character == action.character and receipt.queue == s.queue
        and receipt.generation == (s.queue.toolkitOperationGeneration or 0)
        and receipt.item == action.item and receipt.source == s.root and receipt.destination == action.destContainer)
    assert(not s.settlement.returnRetention(handle, action)
        and not s.settlement.waivePendingReturn(handle, action, s.returnGuard),
        'a historical waiver cannot re-arm a later restoration session')
    PZSurvivorToolkit.ActionQueueTidyIntent = oldIntent
end
for _, failure in ipairs({'reject', 'error'}) do
    local s = pendingReturnFixture(false)
    local action = s.pendingReturn
    local handle = s.settlement.pendingReturnWaiver(action, s.returnGuard)
    local oldIntent = PZSurvivorToolkit.ActionQueueTidyIntent
    PZSurvivorToolkit.ActionQueueTidyIntent = {keepReturn = function(actual, capability)
        assert(s.settlement.returnRetention(capability, actual))
        if failure == 'error' then error('fixture unavailable integration') end
        return false
    end}
    assert(not s.settlement.waivePendingReturn(handle, action, s.returnGuard)
        and s.settlement.operationState(s.current).borrowings[1].state == 'active'
        and s.queue.queue[2] == action and s.counts() == 0,
        'unavailable restoration integration must not partially waive/remove the return')
    assert(not s.settlement.returnRetention(handle, action))
    PZSurvivorToolkit.ActionQueueTidyIntent = {keepReturn = function(actual, capability)
        return s.settlement.returnRetention(capability, actual) ~= nil
    end}
    assert(s.settlement.waivePendingReturn(handle, action, s.returnGuard), 'failed publication must preserve the usable original cancellation')
    PZSurvivorToolkit.ActionQueueTidyIntent = oldIntent
end
for _, client in ipairs({false, true}) do
    local s = pendingReturnFixture(client, true)
    assert(not s.settlement.canWaivePendingReturn(s.pendingReturn, s.returnGuard)
        and not s.settlement.pendingReturnWaiver(s.pendingReturn, s.returnGuard),
        'physical possession alone cannot waive an unearned native borrowing')
end
for _, client in ipairs({false, true}) do
    for _, mutation in ipairs({'native', 'guard', 'guard-error', 'started', 'native-start', 'step-start', 'required',
        'shared', 'destination', 'source', 'item', 'actor', 'generation', 'queue', 'removed', 'stop', 'token-stop', 'copy'}) do
        local s = pendingReturnFixture(client)
        local action = s.pendingReturn
        local handle = s.settlement.pendingReturnWaiver(action, s.returnGuard)
        assert(handle)
        if mutation == 'native' then s.nativeLive = false
        elseif mutation == 'guard' then s.returnGuardLive = false
        elseif mutation == 'guard-error' then s.returnGuard = function() error('changed guard') end
        elseif mutation == 'started' then action.started = true
        elseif mutation == 'native-start' then action.action = {}
        elseif mutation == 'step-start' then s.settlement.started(action)
        elseif mutation == 'required' then
            PZSurvivorToolkit.ActionQueuePolicy.inspect = function() return {} end
            local preparation = s.settlement.track(s.pickup, 'prepare')
            assert(s.settlement.cleanup(action, preparation))
        elseif mutation == 'shared' then
            s.settlement.remember(s.scope, {character = s.player, toolkitQueueOperation = {}}, {items = {[181] = true}})
        elseif mutation == 'destination' then action.destContainer = {}
        elseif mutation == 'source' then action.srcContainer = {}
        elseif mutation == 'item' then action.item = s.item(181, s.root); s.root.items[181] = action.item
        elseif mutation == 'actor' then action.character = {}
        elseif mutation == 'generation' then s.queue.toolkitOperationGeneration = 1
        elseif mutation == 'queue' then ISTimedActionQueue.queues[s.player] = {character = s.player, queue = {}}
        elseif mutation == 'removed' then table.remove(s.queue.queue, 2)
        elseif mutation == 'stop' then s.queue.toolkitGroupCancel = {}
        elseif mutation == 'token-stop' then s.token.toolkitCancelled = true
        elseif mutation == 'copy' then local copied = {}; for key, value in pairs(action) do copied[key] = value end; action = copied end
        assert(not s.settlement.waivePendingReturn(handle, action, s.returnGuard), mutation .. ': stale capability must not waive')
        local state = s.settlement.operationState(s.current)
        assert(not state or state.borrowings[1].state == 'active', mutation .. ': rejection altered its earned loan')
        assert(s.counts() == 0, mutation .. ': rejection must not construct cleanup')
    end
end
for _, client in ipairs({false, true}) do
    local s = pendingReturnFixture(client)
    local oldReturn = s.pendingReturn
    local handle = s.settlement.pendingReturnWaiver(oldReturn, s.returnGuard)
    assert(not s.settlement.waivePendingReturn({}, oldReturn, s.returnGuard)
        and not s.settlement.waivePendingReturn(handle, oldReturn, function() return true end),
        'neither a fabricated handle nor another caller proof can waive a borrowing')
    assert(s.settlement.waivePendingReturn(handle, oldReturn, s.returnGuard))
    -- A separate later native departure and pickup opens a genuinely new loan.
    -- Its fresh receipt must earn cleanup independently of the old user intent.
    local value = oldReturn.item
    s.root.items[181], s.source.items[181], value.container = nil, value, s.source
    local pickup = {Type = 'ISInventoryTransferAction', character = s.player, toolkitQueueOperation = s.token,
        item = value, srcContainer = s.source, destContainer = s.root, action = {}, transactionId = 91,
        queueList = {{items = {value}}}}
    s.settlement.remember(s.scope, pickup, {knownInputs = true, items = {[181] = true}})
    assert(s.settlement.preparePickup(s.scope, pickup))
    s.queue.current, s.queue.queue = pickup, {pickup, s.current, s.tail}
    assert(s.settlement.beginPickup(s.scope, pickup, s.guard))
    s.source.items[181], s.root.items[181], value.container = nil, value, s.root
    pickup.queueList, pickup.transactionId = {}, 0
    assert(s.settlement.finishPickup(s.scope, pickup, true))
    s.queue.current, s.queue.queue = s.current, {s.current, s.tail}
    local state = s.settlement.operationState(s.current)
    assert(state.borrowings[1].state == 'waived' and state.borrowings[2].state == 'active',
        'the old intent must not contaminate a distinct earned borrowing')
    assert(s.settlement.finish(s.queue, {action = s.current, token = s.token}, s.discard))
    assert(s.counts() == 1 and s.queue.queue[2].item == value and s.queue.queue[3] == s.tail,
        'a fresh exact loan needs its own required return despite the historical waiver')
end
for _, client in ipairs({false, true}) do
    local s = pendingReturnFixture(client)
    local secondItem = s.item(182, s.source); s.source.items[182] = secondItem
    local second = {Type = 'ISInventoryTransferAction', character = s.player, toolkitQueueOperation = s.token,
        item = secondItem, srcContainer = s.source, destContainer = s.root, action = {}, transactionId = 19,
        queueList = {{items = {secondItem}}}}
    s.settlement.remember(s.scope, second, {knownInputs = true, items = {[182] = true}})
    assert(s.settlement.preparePickup(s.scope, second))
    s.queue.current, s.queue.queue = second, {second, s.current, s.pendingReturn, s.tail}
    assert(s.settlement.beginPickup(s.scope, second, s.guard))
    s.source.items[182], s.root.items[182], secondItem.container = nil, secondItem, s.root
    second.queueList, second.transactionId = {}, 0
    assert(s.settlement.finishPickup(s.scope, second, true))
    s.queue.current, s.queue.queue = s.current, {s.current, s.pendingReturn, s.tail}
    local handle = s.settlement.pendingReturnWaiver(s.pendingReturn, s.returnGuard)
    assert(handle and s.settlement.waivePendingReturn(handle, s.pendingReturn, s.returnGuard))
    table.remove(s.queue.queue, 2)
    assert(s.settlement.finish(s.queue, {action = s.current, token = s.token}, s.discard))
    assert(s.counts() == 1 and s.queue.queue[2].item == secondItem and s.queue.queue[3] == s.tail,
        'waiving one loan must preserve required settlement for another exact item')
    assert(s.settlement.operationState(s.current).borrowings[1].state == 'waived'
        and s.settlement.operationState(s.current).borrowings[2].state == 'active')
end
local function assertOwnership(s, expected, owners, shared)
    local facts = s.settlement.returnOwnership(s.returnObligation)
    assert(#facts == #s.members, 'ownership diagnostics must retain every observed native member')
    for index, fact in ipairs(facts) do
        assert(fact.id == s.members[index]:getID() and fact.fullType == s.members[index]:getFullType()
            and fact.state == expected[index], 'return ownership lost the exact native member identity/state')
        assert(fact.owner == owners[index] and fact.shared == (not owners[index] or shared == true),
            'original pickup owner and shared cleanup classification must remain independent')
        if owners[index] then
            assert(fact.pickupAttempt == 1 and fact.pickupTransaction == (isClient() and 17 or 0)
                and fact.pickupAuthority == (isClient() and 'completed' or 'native'),
                'owned member must cite its exact earned native pickup attempt')
        else
            assert(fact.pickupAttempt == nil and fact.pickupTransaction == nil and fact.pickupAuthority == nil,
                'unbound member cannot borrow authority from its executor')
        end
    end
    assert(s.counts() == 0 and s.queue.queue[2] == s.tail,
        'pickup observation cannot construct effects, change native scheduling or consume the tail')
    return facts
end
for _, client in ipairs({false, true}) do
    local s = pickupFixture(client)
    assert(s.settlement.beginPickup(s.scope, s.pickup, s.guard))
    assert(s.settlement.pickupMatches(s.scope, s.pickup))
    s.movePickup(1, s.item(181, nil)); assert(s.finishPickup(true))
    for action in pairs(s.scope.seen) do s.scope.seen[action] = nil end
    s.makeReturn(); assertOwnership(s, {'active'}, {s.token})
    local copied = s.settlement.returnOwnership(s.returnObligation)
    copied[1].id, copied[1].state, copied[1].owner, copied[1].shared = 999, 'completed', {}, true
    assertOwnership(s, {'active'}, {s.token})
    s.completeReturn(); assertOwnership(s, {'completed'}, {s.token})
end
-- Equipment readers retain exact current items and the proven queued writers;
-- unrelated borrowed items stay exclusive. Actor read scopes cannot create effects.
for _, client in ipairs({false, true}) do
    for _, mode in ipairs({'unrelated', 'future-gear', 'reader-first', 'other-actor', 'same-owner-reader', 'location-reader'}) do
        local s = pickupFixture(client)
        local readerOwner = mode=='same-owner-reader' and s.token or {}
        local reader = {character=s.player,toolkitQueueOperation=readerOwner}
        local writer = {character=s.player,toolkitQueueOperation=s.token}
        local readerContract = {items={[999]=true}, equipment=mode=='other-actor' and {} or s.player}
        if mode=='location-reader' then readerContract.locationReads={[181]=true} end
        local writerContract = {items={[mode=='unrelated' and 998 or 181]=true},hands=s.player}
        if mode=='reader-first' then
            s.settlement.remember(s.scope,reader,readerContract)
            s.settlement.remember(s.scope,writer,writerContract)
        else
            s.settlement.remember(s.scope,writer,writerContract)
            s.settlement.remember(s.scope,reader,readerContract)
        end
        -- Mutating an accepted read/write descriptor cannot widen later claims.
        readerContract.equipment=nil;writerContract.items[777]=true
        assert(not s.scope.equipmentItems[777])
        local shared=mode=='future-gear' or mode=='reader-first' or mode=='location-reader'
        assert((s.settlement.owner(s.scope,181,'Base.Test',s.source)==nil)==shared,
            'legacy cleanup ownership lost equipment read/write scope: '..mode)
        assert(s.settlement.beginPickup(s.scope,s.pickup,s.guard))
        s.movePickup(1);assert(s.finishPickup(true));s.makeReturn()
        assertOwnership(s,{'active'},{s.token},shared)
        s.completeReturn();assertOwnership(s,{'completed'},{s.token},shared)
    end
end

-- SP discovers merged membership during perform; Host already merged in start.
for _, client in ipairs({false, true}) do
    local s = pickupFixture(client, {181, 182})
    if client then s.mergePickup() end
    assert(s.settlement.beginPickup(s.scope, s.pickup, s.guard))
    if not client then s.mergePickup() end
    s.movePickup(1); s.movePickup(2, s.item(182, nil)); assert(s.finishPickup(true))
    s.makeReturn()
    assert(s.returnAction.toolkitQueueOperation ~= s.owners[1]
        and s.returnAction.toolkitQueueOperation ~= s.owners[2], 'fixture requires an unrelated executor token')
    assertOwnership(s, {'active', 'active'}, s.owners)
    s.completeReturn(); assertOwnership(s, {'completed', 'completed'}, s.owners)
end
for _, competing in ipairs({'same-item', 'unknown', 'dynamic'}) do
    local s = pickupFixture(true)
    local contract = {knownInputs = true, items = {}}
    if competing == 'same-item' then contract.items[181] = true
    elseif competing == 'unknown' then contract.knownInputs = false
    else contract.dynamicInputs = {['Base.Test'] = true} end
    s.settlement.remember(s.scope, {character = s.player, toolkitQueueOperation = {}}, contract)
    assert(s.settlement.beginPickup(s.scope, s.pickup, s.guard))
    s.movePickup(1); assert(s.finishPickup(true)); s.makeReturn()
    assertOwnership(s, {'active'}, {s.token}, true)
    s.completeReturn(); assertOwnership(s, {'completed'}, {s.token}, true)
end
for _, client in ipairs({false, true}) do
    for _, outcome in ipairs({'no-callback', 'failed', 'missing', 'wrong-type', 'source-duplicate', 'expired'}) do
        local s = pickupFixture(client)
        assert(s.settlement.beginPickup(s.scope, s.pickup, s.guard))
        if outcome == 'expired' then s.advance(30001) end
        if outcome ~= 'missing' then
            local live = s.movePickup(1, s.item(181, nil))
            if outcome == 'wrong-type' then live.fullType = 'Base.Other'
            elseif outcome == 'source-duplicate' then s.source.items[181] = s.item(181, s.source) end
        end
        if outcome ~= 'no-callback' then s.finishPickup(outcome ~= 'failed') end
        s.settlement.poll(s.scope)
        s.advance(30001); s.settlement.poll(s.scope)
        s.movePickup(1, s.item(181, nil)); s.settlement.poll(s.scope)
        s.makeReturn(); assertOwnership(s, {'unbound'}, {})
    end
end
for _, outcome in ipairs({'rejected', 'absent', 'pending'}) do
    local s = pickupFixture(true)
    s.transaction.done, s.transaction.rejected = outcome == 'absent', outcome ~= 'pending'
    assert(s.settlement.beginPickup(s.scope, s.pickup, s.guard))
    s.movePickup(1); s.finishPickup(true)
    s.transaction.done, s.transaction.rejected = true, false
    s.settlement.poll(s.scope); s.makeReturn(); assertOwnership(s, {'unbound'}, {})
end
for _, client in ipairs({false, true}) do
    local s = pickupFixture(client)
    assert(s.settlement.beginPickup(s.scope, s.pickup, s.guard))
    assert(s.finishPickup(true))
    s.movePickup(1, s.item(181, nil)); s.settlement.poll(s.scope)
    s.makeReturn(); assertOwnership(s, {'active'}, {s.token})
end
-- The exact successful sibling remains earned when another member expires.
for _, client in ipairs({false, true}) do
    local s = pickupFixture(client, {181, 182})
    if client then s.mergePickup() end
    assert(s.settlement.beginPickup(s.scope, s.pickup, s.guard))
    if not client then s.mergePickup() end
    s.movePickup(1); s.finishPickup(true)
    s.advance(30001); s.settlement.poll(s.scope)
    s.movePickup(2); s.settlement.poll(s.scope)
    s.makeReturn(); assertOwnership(s, {'active', 'unbound'}, {s.token})
end
for _, boundary in ipairs({'cancel-before-effect', 'cancel-after-effect', 'generation', 'replacement', 'dead', 'closed'}) do
    local s = pickupFixture(true)
    assert(s.settlement.beginPickup(s.scope, s.pickup, s.guard))
    if boundary == 'cancel-after-effect' then s.movePickup(1); s.finishPickup(true) end
    if boundary:match('^cancel') then s.token.toolkitCancelled = true
    elseif boundary == 'generation' then s.queue.toolkitOperationGeneration = 1
    elseif boundary == 'replacement' then ISTimedActionQueue.queues[s.player] = {character = s.player, queue = {}}
    elseif boundary == 'dead' then s.player.dead = true
    else s.settlement.close(s.scope) end
    if boundary ~= 'cancel-after-effect' then s.movePickup(1); s.finishPickup(true) end
    s.settlement.poll(s.scope)
    if boundary:match('^cancel') then
        s.settlement.remember(s.scope, {character = s.player, toolkitQueueOperation = {}}, {knownInputs = true, items = {}})
        s.makeReturn(); assertOwnership(s, {'active'}, {s.token})
    else
        s.player.dead = false; ISTimedActionQueue.queues[s.player] = s.queue
        s.scope = s.settlement.deferred(s.player, {})
        s.makeReturn(); assertOwnership(s, {'unbound'}, {})
    end
end
-- Unresolved repeated borrowing cannot select an owner by iteration order.
for _, client in ipairs({false, true}) do
    local s = pickupFixture(client)
    local second = {Type = 'ISInventoryTransferAction', character = s.player, toolkitQueueOperation = {},
        item = s.item(181, s.source), srcContainer = s.source, destContainer = s.root,
        action = {}, transactionId = 18}
    second.queueList = {{items = {second.item}}}
    s.settlement.remember(s.scope, second, {knownInputs = true, items = {[181] = true}})
    s.settlement.preparePickup(s.scope, second)
    assert(s.settlement.beginPickup(s.scope, s.pickup, s.guard))
    s.movePickup(1); s.finishPickup(true)
    s.makeReturn(); assertOwnership(s, {'unbound'}, {})
end
do
    local s = returnFixture(true)
    assert(s.settlement.beginReturn(s.current, s.obligation, s.guard))
    local facts = s.settlement.returnOwnership(s.obligation)
    assert(#facts == 1 and facts[1].id == 81 and facts[1].state == 'unbound' and facts[1].owner == nil)
    facts[1].owner, facts[1].state, facts[1].pickupAuthority = s.token, 'active', 'completed'
    s.current.transactionId = 0; s.observeDestination(); assert(s.finishReturn(true))
    facts = s.settlement.returnOwnership(s.obligation)
    assert(facts[1].state == 'unbound' and facts[1].owner == nil and s.settlement.returnState(s.obligation) == 'completed',
        'legacy native return may complete without minting a pickup obligation from copied diagnostics')
end
-- Ordered groups on the same executor keep distinct native receipt ordinals.
for _, client in ipairs({false, true}) do
    local s = pickupFixture(client, {181, 182})
    if client then s.mergePickup(true) end
    assert(s.settlement.beginPickup(s.scope, s.pickup, s.guard))
    if not client then s.mergePickup(true) end
    s.movePickup(1)
    table.remove(s.pickup.queueList, 1)
    if client then assert(s.settlement.refreshPickup(s.scope, s.pickup)) end
    s.pickup.item, s.pickup.transactionId = s.members[2], 18
    assert(s.settlement.finishPickup(s.scope, s.pickup, true))
    assert(s.settlement.beginPickup(s.scope, s.pickup, s.guard))
    s.movePickup(2); s.pickup.queueList, s.pickup.transactionId = {}, 0
    assert(s.settlement.finishPickup(s.scope, s.pickup, true))
    s.settlement.poll(s.scope); s.makeReturn()
    local facts = s.settlement.returnOwnership(s.returnObligation)
    assert(#facts == 2 and facts[1].owner == s.owners[1] and facts[2].owner == s.owners[2]
        and facts[1].state == 'active' and facts[2].state == 'active'
        and facts[1].pickupAttempt == 1 and facts[2].pickupAttempt == 2
        and facts[1].pickupTransaction == (client and 17 or 0)
        and facts[2].pickupTransaction == (client and 18 or 0),
        'later pickup group must cite its own attempt/transaction without inheriting executor ownership')
end
-- An outbound native transfer starts a new borrowing boundary even while an
-- old successful pickup callback still awaits its exact replicated effect.
for _, client in ipairs({false, true}) do
    local s = pickupFixture(client)
    assert(s.settlement.beginPickup(s.scope, s.pickup, s.guard))
    assert(s.finishPickup(true))
    local outbound = {character = s.player, srcContainer = s.root, destContainer = s.source,
        item = s.members[1], queueList = {{items = {s.members[1]}}}}
    s.settlement.departure(s.scope, outbound)
    s.movePickup(1, s.item(181, nil))
    s.settlement.poll(s.scope)
    s.makeReturn(); assertOwnership(s, {'unbound'}, {})
end
-- One activated candidate binds to one native return proof. A concurrent
-- observer cannot borrow either its live ownership or its later completion.
for _, client in ipairs({false, true}) do
    local s = pickupFixture(client)
    assert(s.settlement.beginPickup(s.scope, s.pickup, s.guard))
    s.movePickup(1); assert(s.finishPickup(true))
    s.makeReturn(); assertOwnership(s, {'active'}, {s.token})
    local firstAction, firstObligation = s.returnAction, s.returnObligation
    s.makeReturn(); assertOwnership(s, {'unbound'}, {})
    local secondObligation = s.returnObligation
    local first = s.settlement.returnOwnership(firstObligation)
    assert(first[1].state == 'active' and first[1].owner == s.token,
        'second observer must not revoke or complete the first exact return proof')
    s.returnAction, s.returnObligation = firstAction, firstObligation
    s.queue.current, s.queue.queue = firstAction, {firstAction, s.tail}
    s.completeReturn(); assertOwnership(s, {'completed'}, {s.token})
    local second = s.settlement.returnOwnership(secondObligation)
    assert(#second == 1 and second[1].state == 'unbound' and second[1].owner == nil
        and second[1].pickupAttempt == nil and second[1].pickupAuthority == nil,
        'another return proof cannot inherit completion or authority from a shared candidate')
end
-- A matching queued candidate cannot lend ownership without an actual merge.
for _, client in ipairs({false, true}) do
    for _, preflight in ipairs({false, true}) do
        local s = pickupFixture(client, {181, 182})
        if not client then assert(s.settlement.beginPickup(s.scope, s.pickup, s.guard)) end
        if preflight then s.settlement.beforePickupMerge(s.scope, s.pickup, s.guard) end
        s.pickup.queueList[1].items[2] = s.members[2]
        -- Its exact child remains queued and intact despite matching membership.
        s.settlement.refreshPickup(s.scope, s.pickup)
        if client then assert(s.settlement.beginPickup(s.scope, s.pickup, s.guard)) end
        assert(s.queue.queue[2] == s.pickups[2] and s.pickups[2].character == s.player)
        s.movePickup(1); s.movePickup(2); assert(s.finishPickup(true))
        s.makeReturn(); assertOwnership(s, {'active', 'unbound'}, {s.token})
    end
end
for _,client in ipairs({false,true}) do
    local s=pickupFixture(client)
    assert(s.settlement.beginPickup(s.scope,s.pickup,s.guard))
    s.movePickup(1);assert(s.finishPickup(true));s.makeReturn();s.completeReturn()
    assertOwnership(s,{'completed'},{s.token})
    s.settlement.close(s.scope)
    assertOwnership(s,{'completed'},{s.token})
end
for _,client in ipairs({false,true}) do
    local s=pickupFixture(client)
    -- Ordinary producer pickup provenance may be absent from the legacy map.
    -- The sealed native source action, not that intent map, earns ownership.
    s.scope.tasks[s.token].pickups={};s.token.toolkitPickups={}
    s.settlement.remember(s.scope,{character=s.player,toolkitQueueOperation={}},{items={}})
    assert(s.settlement.owner(s.scope,181,'Base.Test',s.source)==nil)
    assert(s.settlement.beginPickup(s.scope,s.pickup,s.guard))
    s.movePickup(1);assert(s.finishPickup(true));s.makeReturn()
    assertOwnership(s,{'active'},{s.token})
    s.completeReturn();s.settlement.close(s.scope)
    assertOwnership(s,{'completed'},{s.token})
end
next = savedNext
-- Persistent phases require the exact native receipt and its observed effect,
-- never source membership. Diagnostics and copied handles grant no authority.
for _, client in ipairs({false, true}) do
    for _, outcome in ipairs({'completed', 'rejected', 'unobserved', 'different-action', 'copied', 'reset'}) do
        local s = setup(client)
        PZSurvivorToolkit.ActionQueuePolicy.inspect = function() return {} end
        local removal, restore = s.action(), s.action()
        removal.action = {}
        s.queue.current, s.queue.queue = removal, {removal, s.current, restore, s.tail}
        if client then
            removal.toolkitNativeTransaction, removal.toolkitNativeKind = 51, 'ISUnequipAction'
            s.receipt(removal, 'started')
        end
        local handle = s.settlement.track(removal, 'prepare')
        assert(handle == s.settlement.track(removal, 'body'), 'enqueue cannot replace the reviewed preparation role')
        assert(s.settlement.cleanup(restore, handle))
        local other = s.action(); other.action = {}
        local proof = s.settlement.captureEffect(outcome == 'different-action' and other or removal)
        if outcome ~= 'different-action' then assert(s.settlement.bindEffect(handle, proof)) end
        local credit = handle
        if outcome == 'copied' then credit = {}; for key, value in pairs(handle) do credit[key] = value end end
        if outcome == 'reset' then s.queue.toolkitOperationGeneration = 1 end
        if client then s.receipt(removal, outcome == 'rejected' and 'rejected' or 'completed') end
        local earned = s.settlement.earn(credit, proof, outcome ~= 'unobserved')
        assert(earned == (outcome == 'completed' or not client and outcome == 'rejected'),
            outcome .. ': effect proof must belong to the original live step')
        if earned or outcome ~= 'unobserved' then
            assert(not s.settlement.earn(credit, proof, true), 'an earned or invalid step cannot be credited twice')
        end
        if outcome ~= 'reset' then
            local state = s.settlement.operationState(removal)
            assert(state.steps[1].phase == 'prepare')
            state.steps[1].state = 'earned' -- value copy cannot pay the real obligation
            s.queue.current, s.queue.queue = s.current, {s.current, restore, s.tail} -- source removal is already pruned
            local request = {action = s.current, token = s.token}
            assert(s.settlement.finish(s.queue, request, s.discard))
            assert((s.queue.queue[2] == restore) == earned,
                outcome .. ': only a confirmed preparation retains restoration after source pruning')
            assert(s.queue.queue[#s.queue.queue] == s.tail)
            assert(not s.settlement.finish(s.queue, {action = s.current, token = s.token}, s.discard),
                'a new request object cannot settle the same operation twice')
        else
            assert(not s.settlement.operationState(removal), 'a reset permanently retires the old operation seal')
            assert(not s.settlement.track(s.current, 'body'), 'an old token cannot acquire a new generation')
        end
    end
end

-- The independent tail waits for late authority AND exact replication. A
-- rejected preparation is isolated; missing authority times out without replay.
for _, outcome in ipairs({'completed', 'rejected', 'timeout'}) do
    local s = setup(true)
    local removal = s.action(); removal.action = {}
    s.queue.current, s.queue.queue = removal, {removal, s.current, s.tail}
    removal.toolkitNativeTransaction, removal.toolkitNativeKind = 52, 'ISUnequipAction'
    s.receipt(removal, 'started')
    local handle = s.settlement.track(removal, 'prepare')
    local proof = s.settlement.captureEffect(removal)
    assert(s.settlement.bindEffect(handle, proof))
    s.queue.current, s.queue.queue = s.current, {s.current, s.tail}
    s.queue.toolkitGroupCancel = {action = s.current, token = s.token}
    assert(s.settlement.cancellationState(s.queue, s.current) == 'waiting')
    assert(not s.settlement.finish(s.queue, s.queue.toolkitGroupCancel, s.discard)
        and s.queue.queue[2] == s.tail and s.counts() == 0,
        'an uncertain preparation cannot schedule cleanup or release its tail')
    if outcome == 'timeout' then
        s.advance(30001)
        assert(s.settlement.cancellationState(s.queue, s.current) == 'failed')
    else
        s.receipt(removal, outcome)
        if outcome == 'completed' then
            assert(s.settlement.cancellationState(s.queue, s.current) == 'waiting',
                'authority alone cannot stand in for exact local replication')
            assert(s.settlement.earn(handle, proof, true))
        end
        assert(s.settlement.cancellationState(s.queue, s.current) == 'ready')
    end
end

-- Cancellation planning consumes the exact earned P4 episode. A legacy hint
-- may not resurrect an already-returned, shared, rejected or unresolved pickup.
for _, client in ipairs({false, true}) do
    for _, outcome in ipairs(client and {'earned', 'shared', 'returned', 'rejected', 'unresolved'}
        or {'earned', 'shared', 'returned', 'unresolved'}) do
        local s = pickupFixture(client)
        if outcome == 'shared' then
            s.settlement.remember(s.scope, {character = s.player, toolkitQueueOperation = {}}, {items = {[181] = true}})
        end
        if client and outcome == 'rejected' then s.transaction.done, s.transaction.rejected = false, true end
        assert(s.settlement.beginPickup(s.scope, s.pickup, s.guard))
        if outcome ~= 'unresolved' and outcome ~= 'rejected' then s.movePickup(1) end
        assert(s.finishPickup(true))
        if outcome == 'returned' then s.makeReturn(); s.completeReturn() end
        s.queue.current, s.queue.queue = s.current, {s.current, s.tail}
        s.token.toolkitCancelled = true
        local request = {action = s.current, token = s.token}
        s.queue.toolkitGroupCancel = request
        if outcome == 'unresolved' then
            assert(s.settlement.cancellationState(s.queue, s.current) == 'waiting')
            s.advance(30001)
            assert(s.settlement.cancellationState(s.queue, s.current) == 'failed')
        else
            assert(s.settlement.finish(s.queue, request, s.discard), outcome .. ': isolated cancellation must settle')
            local n = s.counts()
            assert(n == (outcome == 'earned' and 1 or 0), outcome .. ': only exclusively earned borrowing creates a return')
            assert(s.queue.queue[#s.queue.queue] == s.tail)
            if outcome == 'earned' then
                local action = s.queue.queue[2]
                s.queue.current = action; table.remove(s.queue.queue, 1)
                action.action, action.transactionId = {}, 80
                action.queueList = {{items = {action.item}}}
                s.transaction.done, s.transaction.rejected = true, false
                assert(s.settlement.beginPlannedReturn(action, s.guard))
                assert(s.settlement.requiredStep(action))
                local copy = {}; for key, value in pairs(action) do copy[key] = value end
                assert(not s.settlement.requiredStep(copy), 'copied cleanup presentation cannot acquire required ownership')
                action.queueList, action.transactionId = {}, 0
                assert(s.settlement.finishPlannedReturn(action, true))
                assert(s.settlement.completionState(s.queue, action) == 'waiting',
                    'retokenized return cannot release its tail before exact endpoint replication')
                s.root.items[181], s.members[1].container, s.source.items[181] = nil, s.source, s.members[1]
                assert(s.settlement.completionState(s.queue, action) == 'ready')
                assert(s.settlement.operationState(s.current).borrowings[1].state == 'completed',
                    'native return receipt retires the same borrowed episode')
            end
        end
    end
end
-- The common observer must see a real start, successful callback, exact live
-- effect and (in Host) sealed receipt, even on the normal non-cancelled path.
for _, client in ipairs({false, true}) do
    for _, outcome in ipairs({'completed', 'rejected', 'missing-start', 'unmarked', 'callback-failure', 'changed-guard', 'timeout', 'empty'}) do
        local s = setup(client)
        local observer, transfers
        PZSurvivorToolkit.ActionQueueLifecycle = {registerObserver = function(_, value) observer = value; return true end}
        PZSurvivorToolkit.ActionQueueTransfers = {observeTransfers = function(_, _, value) transfers = value end}
        PZSurvivorToolkit.ActionQueuePolicy.inspect = function() return {} end
        local action = s.action(); action.Type, action.action = 'ISUnequipAction', {}
        s.queue.current, s.queue.queue = action, {action, s.tail}
        local guard, changed, captures = true, false, 0
        local handle = s.settlement.observePreparation(action, {
            guard = function(value) return value == action and guard end,
            capture = function() captures = captures + 1; if outcome ~= 'empty' then return {original = true} end end,
            observed = function(_, before) assert(before.original); return changed end,
        })
        assert(handle and observer and transfers and not s.settlement.earned(handle))
        local restore = s.action(); restore.Type = 'ISQueueActionsAction'
        assert(s.settlement.cleanupAfter(restore, {handle}))
        if outcome ~= 'missing-start' then s.settlement.started(action); observer.started(action) end
        if client and outcome ~= 'unmarked' then
            action.toolkitNativeTransaction, action.toolkitNativeKind = 71, action.Type
            s.receipt(action, 'started')
        end
        observer.begin(action, 'perform')
        changed = true
        if outcome == 'changed-guard' then guard = false end
        observer.finish(action, 'perform', outcome ~= 'callback-failure')
        if not client then observer.finish(action, 'complete', outcome ~= 'callback-failure') end
        if outcome == 'changed-guard' then guard = false end
        if client and outcome ~= 'unmarked' then
            if outcome ~= 'timeout' then s.receipt(action, outcome == 'rejected' and 'rejected' or 'completed')
            else s.advance(30001) end
        end
        local expected = outcome == 'empty' and 'ready'
            or (outcome == 'completed' or not client and (outcome == 'rejected' or outcome == 'timeout' or outcome == 'unmarked')) and 'ready'
            or client and outcome == 'rejected' and 'ready' or 'failed'
        assert(s.settlement.completionState(s.queue, action) == expected, outcome .. ': normal continuation proof gate')
        local earned = expected == 'ready' and outcome ~= 'empty' and not (client and outcome == 'rejected')
        assert(s.settlement.earned(handle) == earned, outcome .. ': only actual preparation earns restoration')
        assert(captures == (outcome == 'missing-start' and 0 or 1))
        local copy = {}; for key, value in pairs(handle) do copy[key] = value end
        assert(not s.settlement.earned(copy))
        s.queue.current, s.queue.queue = restore, {restore, s.tail}
        local child = s.action(); child.Type = 'ISEquipWeaponAction'
        assert(s.settlement.inheritCleanup(child, restore) == earned)
        assert(s.settlement.requiredStep(child) == earned)
        s.queue.toolkitOperationGeneration = 1
        assert(not s.settlement.earned(handle) and not s.settlement.requiredStep(child))
    end
end

-- A late Host terminal and its exact local effect gate NORMAL continuation too.
do
    local s = setup(true)
    local observer
    PZSurvivorToolkit.ActionQueueLifecycle = {registerObserver = function(_, value) observer = value; return true end}
    PZSurvivorToolkit.ActionQueueTransfers = {observeTransfers = function() end}
    local action = s.action(); action.Type, action.action = 'ISUnequipAction', {}
    s.queue.current, s.queue.queue = action, {action, s.tail}
    local observed = false
    local handle = s.settlement.observePreparation(action, {guard = function() return true end,
        capture = function() return {} end, observed = function() return observed end})
    s.settlement.started(action); observer.started(action)
    action.toolkitNativeTransaction, action.toolkitNativeKind = 72, action.Type
    observer.begin(action, 'perform'); observer.finish(action, 'perform', true)
    assert(s.settlement.completionState(s.queue, action) == 'waiting')
    s.receipt(action, 'started'); s.receipt(action, 'completed')
    assert(s.settlement.completionState(s.queue, action) == 'waiting' and not s.settlement.earned(handle))
    observed = true
    assert(s.settlement.completionState(s.queue, action) == 'ready' and s.settlement.earned(handle))
end

-- Cleanup observation must keep its earned cleanup ownership. Merely queueing
-- a native restore, its callback, a terminal ACK or replicated hands alone cannot
-- release the following return/tail. No producer is enabled by this API.
local function cleanupEffectFixture(client)
    local s = setup(client)
    PZSurvivorToolkit.ActionQueuePolicy.inspect = function() return {} end
    local preparation = s.action(); preparation.Type, preparation.action = 'ISUnequipAction', {}
    s.queue.current, s.queue.queue = preparation, {preparation, s.tail}
    if client then
        preparation.toolkitNativeTransaction, preparation.toolkitNativeKind = 81, preparation.Type
        s.receipt(preparation, 'started')
    end
    local paid = s.settlement.track(preparation, 'prepare')
    local proof = s.settlement.captureEffect(preparation)
    assert(s.settlement.bindEffect(paid, proof))
    if client then s.receipt(preparation, 'completed') end
    assert(s.settlement.earn(paid, proof, true))
    local action = s.action(); action.Type = 'ISEquipWeaponAction'
    assert(s.settlement.cleanupAfter(action, {paid}))
    local observer
    PZSurvivorToolkit.ActionQueueLifecycle = {registerObserver = function(_, value) observer = value; return true end}
    PZSurvivorToolkit.ActionQueueTransfers = {observeTransfers = function() end}
    local state = {effect = false, guard = true, captures = 0}
    local specification = {
        guard = function(value) return value == action and state.guard end,
        capture = function() state.captures = state.captures + 1; if not state.empty then return {original = true} end end,
        observed = function(_, before) assert(before.original); return state.effect end,
    }
    s.queue.current, s.queue.queue = action, {action, s.tail}
    return s, action, state, specification, function() return observer end
end
for _, client in ipairs({false, true}) do
    for _, outcome in ipairs({'completed', 'rejected', 'missing-start', 'callback-failure', 'changed-guard', 'empty', 'reset'}) do
        local s, action, state, specification, observed = cleanupEffectFixture(client)
        local handle = assert(s.settlement.observeCleanupEffect(action, specification))
        assert(handle == s.settlement.track(action, 'body'), 'cleanup observer replaced its private step')
        assert(not s.settlement.observeCleanupEffect(action, specification), 'cleanup observer registered twice')
        local steps = s.settlement.operationState(action).steps
        assert(steps[2].phase == 'cleanup' and steps[2].observedCleanup and not steps[2].observedPreparation,
            'cleanup observation demoted its role or erased prerequisites')
        action.action = {}
        state.empty = outcome == 'empty'
        local observer = observed()
        if outcome ~= 'missing-start' then s.settlement.started(action); observer.started(action) end
        if client then
            action.toolkitNativeTransaction, action.toolkitNativeKind = 82, action.Type
            s.receipt(action, 'started')
        end
        observer.begin(action, 'perform')
        state.effect = true
        if outcome == 'changed-guard' then state.guard = false end
        observer.finish(action, 'perform', outcome ~= 'callback-failure')
        if not client then observer.finish(action, 'complete', outcome ~= 'callback-failure') end
        if client then s.receipt(action, outcome == 'rejected' and 'rejected' or 'completed') end
        if outcome == 'reset' then s.queue.toolkitOperationGeneration = 1 end
        local expected = (outcome == 'completed' or outcome == 'rejected') and 'ready' or 'failed'
        -- A reset retires the private operation, so normal lookup makes no
        -- claim. It must never leave an earned handle for a new generation.
        if outcome ~= 'reset' then
            assert(s.settlement.completionState(s.queue, action) == expected, outcome .. ': cleanup completion gate')
        end
        assert(s.settlement.earned(handle) == (outcome == 'completed' or not client and outcome == 'rejected'),
            outcome .. ': cleanup earned without its exact native effect and outcome')
        assert(state.captures == (outcome == 'missing-start' and 0 or 1))
    end
end
-- Cancellation retains required cleanup under a FRESH operation. Observation
-- handles bound to the retired owner cannot authorize that new execution. A
-- future producer must enroll its children at their actual cleanup boundary.
do
    local s, action, _, specification = cleanupEffectFixture(false)
    local old = assert(s.settlement.observeCleanupEffect(action, specification))
    s.queue.current, s.queue.queue = s.current, {s.current, action, s.tail}
    assert(s.settlement.finish(s.queue, {action = s.current, token = s.token}, s.discard))
    assert(s.queue.queue[2] == action and s.settlement.requiredStep(action)
        and not s.settlement.earned(old), 'cancellation lost cleanup or revived its old effect handle')
    local state = s.settlement.operationState(action)
    assert(state.steps[1].phase == 'cleanup' and not state.steps[1].observedCleanup)
    local fresh = assert(s.settlement.observeCleanupEffect(action, specification))
    assert(fresh ~= old and not s.settlement.earned(fresh), 'fresh cleanup borrowed retired observation authority')
end
-- Host completion may arrive before hand replication, or the physical hand
-- write may precede authority. Both halves must meet at this same exact step.
for _, first in ipairs({'receipt', 'effect'}) do
    local s, action, state, specification, observed = cleanupEffectFixture(true)
    local handle = assert(s.settlement.observeCleanupEffect(action, specification))
    action.action = {}; s.settlement.started(action); observed().started(action)
    action.toolkitNativeTransaction, action.toolkitNativeKind = 83, action.Type
    s.receipt(action, 'started'); observed().begin(action, 'perform'); observed().finish(action, 'perform', true)
    if first == 'receipt' then s.receipt(action, 'completed') else state.effect = true end
    assert(s.settlement.completionState(s.queue, action) == 'waiting' and not s.settlement.earned(handle),
        first .. ': only half the restore outcome released continuation')
    if first == 'effect' then s.receipt(action, 'completed') else state.effect = true end
    assert(s.settlement.completionState(s.queue, action) == 'ready' and s.settlement.earned(handle))
end
-- A native stop is not a completed hand restoration. This API grants no
-- successor permission when native stopped-action advancement takes its own
-- path; a future producer needs a separate owned failure/dependency barrier.
for _, client in ipairs({false, true}) do
    local s, action, _, specification, observed = cleanupEffectFixture(client)
    local handle = assert(s.settlement.observeCleanupEffect(action, specification))
    action.action = {}; s.settlement.started(action); observed().started(action)
    if client then
        action.toolkitNativeTransaction, action.toolkitNativeKind = 84, action.Type
        s.receipt(action, 'started')
    end
    assert(not observed().begin(action, 'stop'))
    observed().finish(action, 'stop', true)
    if client then s.receipt(action, 'canceled') end
    assert(not s.settlement.earned(handle), 'native stop was mistaken for restored hands')
end
-- Installing the common observer may invoke metadata/registration callbacks.
-- They cannot replace the admitted action, private role or source specification
-- between the first ownership check and publishing the observation.
for _, mutation in ipairs({'kind', 'role', 'owner', 'source', 'specification', 'specification-meta'}) do
    local s, action, _, specification = cleanupEffectFixture(false)
    local original = PZSurvivorToolkit.ActionQueueLifecycle.registerObserver
    PZSurvivorToolkit.ActionQueueLifecycle.registerObserver = function(...)
        local result = original(...)
        if mutation == 'kind' then action.Type = 'ISUnequipAction'
        elseif mutation == 'role' then s.settlement.track(action, 'prepare')
        elseif mutation == 'owner' then action.toolkitQueueOperation = {}
        elseif mutation == 'source' then PZSurvivorToolkit.ActionQueuePolicy.inspect = function() return nil end
        elseif mutation == 'specification-meta' then
            specification.guard = nil
            setmetatable(specification, {__index = function() error('replacement specification getter executed') end})
        else specification.guard = function() return true end end
        return result
    end
    assert(not s.settlement.observeCleanupEffect(action, specification), mutation .. ': registration reentry bound stale cleanup')
end
for _, invalid in ipairs({'body', 'unearned', 'transfer', 'allocated', 'started', 'changed-kind'}) do
    local s, action, _, specification = cleanupEffectFixture(false)
    if invalid == 'body' then action = s.action(); action.Type = 'ISEquipWeaponAction'
    elseif invalid == 'unearned' then
        action = s.action(); action.Type = 'ISEquipWeaponAction'
        assert(s.settlement.cleanupAfter(action, {}))
    elseif invalid == 'transfer' then action.Type = 'ISInventoryTransferAction'
    elseif invalid == 'allocated' then action.action = {}
    elseif invalid == 'started' then s.settlement.started(action)
    else action.Type = 'ISUnequipAction' end
    assert(not s.settlement.observeCleanupEffect(action, specification), invalid .. ': manufactured cleanup observation')
end

-- Normal and cancelled cleanup consume the same private borrowing episode.
-- Scheduling a return is not payment and cannot schedule it a second time.
for _, client in ipairs({false, true}) do
    for _, cancelled in ipairs({false, true}) do
        local s = setup(client)
        s.root.isExistYet = function() return true end
        local observer, events
        PZSurvivorToolkit.ActionQueueLifecycle = {registerObserver = function(_, value) observer = value; return true end}
        PZSurvivorToolkit.ActionQueueTransfers = {observeTransfers = function(_, _, value) events = value end}
        PZSurvivorToolkit.ActionQueuePolicy.inspect = function() return {} end
        ISTimedActionQueue.add = function(action) table.insert(s.queue.queue, 2, action) end
        local value = s.item(191, s.source); s.source.items[191] = value
        local pickup = s.action()
        pickup.Type, pickup.action, pickup.item = 'ISInventoryTransferAction', {}, value
        pickup.srcContainer, pickup.destContainer = s.source, s.root
        pickup.queueList, pickup.transactionId = {{items = {value}}}, 21
        s.queue.current, s.queue.queue = pickup, {pickup, s.current, s.tail}
        local handle = s.settlement.observePreparation(pickup, {guard = function(action) return action == pickup end,
            capture = function() return {source = s.source} end, observed = function() return value.container == s.root end})
        assert(handle)
        s.settlement.started(pickup); observer.started(pickup)
        assert(events.begin(pickup))
        pickup.queueList, pickup.transactionId = {}, 0
        assert(events.finish(pickup, true))
        assert(s.settlement.completionState(s.queue, pickup) == 'waiting')
        s.source.items[191], s.root.items[191], value.container = nil, value, s.root
        assert(s.settlement.completionState(s.queue, pickup) == 'ready' and s.settlement.earned(handle))
        local restoration = s.action(); restoration.Type = 'ISQueueActionsAction'
        assert(s.settlement.cleanupAfter(restoration, {handle}))
        if cancelled then
            s.queue.current, s.queue.queue = s.current, {s.current, restoration, s.tail}
            assert(s.settlement.finish(s.queue, {action = s.current, token = s.token}, s.discard))
            assert(s.queue.queue[2] == restoration and s.queue.queue[3].Type == 'ISInventoryTransferAction')
            s.queue.current = restoration; table.remove(s.queue.queue, 1)
            assert(ownReturns(s, {handle}) == 0, 'retained command must not duplicate a planned return')
        else
            s.queue.current, s.queue.queue = restoration, {restoration, s.tail}
            local foreign = {character = s.player, toolkitQueueOperation = {}, Type = 'ISQueueActionsAction'}
            local foreignEffect = {character = s.player, toolkitQueueOperation = foreign.toolkitQueueOperation, action = {}}
            s.queue.current, s.queue.queue = foreignEffect, {foreignEffect, s.tail}
            local foreignHandle = s.settlement.track(foreignEffect, 'prepare')
            local receipt = s.settlement.captureEffect(foreignEffect)
            if client then
                foreignEffect.toolkitNativeTransaction, foreignEffect.toolkitNativeKind = 81, 'ISUnequipAction'
                s.receipt(foreignEffect, 'started'); receipt = s.settlement.captureEffect(foreignEffect)
                s.receipt(foreignEffect, 'completed')
            end
            assert(s.settlement.earn(foreignHandle, receipt, true))
            assert(s.settlement.cleanup(foreign, foreignHandle))
            s.queue.current, s.queue.queue = foreign, {foreign, s.tail}
            assert(ownReturns(s, {handle}) == 0, 'an unrelated required command cannot consume another operation borrowing')
            s.queue.current, s.queue.queue = restoration, {restoration, s.tail}
            local action
            assert(ownReturns(s, {handle, handle}, function(value) action = value end) == 1)
            assert(action and s.settlement.requiredStep(action) and action.toolkitQueueOperation == s.token)
            assert(ownReturns(s, {handle}) == 0)
        end
        assert(s.counts() == 1 and value.container == s.root,
            'return scheduling must not synthesize item transfer or spend a confirmed borrowing')
        assert(s.settlement.operationState(pickup).borrowings[1].state == 'active')
    end
end

-- A producer consumes opaque earned handles, not item hints or inventory diffs.
local function ownedBatchFixture(client)
    local s = setup(client)
    s.root.isExistYet = function() return true end
    s.source.carried = true
    local bag = s.item(201, s.root)
    bag.fullType = 'Base.Bag_Schoolbag'
    bag.getInventory = function() return s.source end
    s.root.items[201] = bag
    s.source.getContainingItem = function() return bag end
    local scope = s.settlement.deferred(s.player, s.token)
    local handles, items = {}, {}
    for index = 1, 2 do
        local value = s.item(201 + index, s.source)
        s.source.items[value.id], items[index] = value, value
        local pickup = s.action()
        pickup.Type, pickup.action, pickup.item = 'ISInventoryTransferAction', {}, value
        pickup.srcContainer, pickup.destContainer = s.source, s.root
        pickup.queueList, pickup.transactionId = {{items = {value}}}, 21 + index
        s.queue.current, s.queue.queue = pickup, {pickup, s.current, s.tail}
        assert(s.settlement.remember(scope, pickup, {knownInputs = true, items = {[value.id] = true}}))
        assert(s.settlement.preparePickup(scope, pickup))
        handles[index] = s.settlement.track(pickup, 'prepare')
        assert(s.settlement.beginPickup(scope, pickup, function() return true end))
        s.source.items[value.id], s.root.items[value.id], value.container = nil, value, s.root
        pickup.queueList, pickup.transactionId = {}, 0
        assert(s.settlement.finishPickup(scope, pickup, true) and s.settlement.earned(handles[index]))
    end
    local parent = s.action(); parent.Type = 'ISQueueActionsAction'
    PZSurvivorToolkit.ActionQueuePolicy.inspect = function() return {} end
    assert(s.settlement.cleanupAfter(parent, handles))
    s.queue.current, s.queue.queue = parent, {parent, s.tail}
    local enqueued = {}
    ISTimedActionQueue.add = function(action)
        enqueued[#enqueued + 1] = action
        table.insert(s.queue.queue, #enqueued + 1, action)
    end
    s.handles, s.items, s.bag, s.scope, s.parent, s.enqueued = handles, items, bag, scope, parent, enqueued
    return s
end

for _, client in ipairs({false, true}) do
    for _, mode in ipairs({'normal', 'caller-mutation', 'reentry', 'source-lost', 'destination-lost', 'callback-error', 'cancel-editor-off'}) do
        local s = ownedBatchFixture(client)
        local handles = {s.handles[1], s.handles[1], s.handles[2]}
        if mode == 'cancel-editor-off' then
            -- Cancellation cannot preplan a return while its carried owner is
            -- temporarily missing. The admitted cleanup later recovers it.
            s.root.items[201] = nil
            s.queue.current, s.queue.queue = s.current, {s.current, s.parent, s.tail}
            PZSurvivorToolkit.ActionQueuePolicy.editUnchanged = function(q, snapshot) return q == s.queue and snapshot == q end
            PZSurvivorToolkit.ActionQueueOperations.invalidateQueue = function(q)
                q.toolkitOperationGeneration = (q.toolkitOperationGeneration or 0) + 1
                for _, action in ipairs(q.queue) do action.toolkitQueueOperation.toolkitCancelled = true end
            end
            local request = {action = s.current, token = s.token}
            assert(s.settlement.admitCancellation(s.queue, request, {allowed = true, first = 1, snapshot = s.queue}))
            s.queue.toolkitGroupCancel, s.token.toolkitCancelled = request, true
            assert(s.settlement.finish(s.queue, request, s.discard))
            assert(s.counts() == 0 and s.queue.queue[2] == s.parent)
            s.root.items[201] = s.bag
            s.settlement.completeCancellation(s.queue, s.current)
            s.queue.current = s.parent; table.remove(s.queue.queue, 1)
            s.queue.toolkitGroupCancel = nil
            s.settlement.bindCancellation(s.parent)
            s.player.queueEnabled = false
            s.settlement.invalidateEditor(s.queue)
        end
        local sourceMethod = s.settlement.enqueueBorrowedReturn
        local callbacks = 0
        local function annotate(action)
            callbacks = callbacks + 1
            assert(s.enqueued[callbacks] == action and s.settlement.requiredStep(action),
                'family annotation lost its existing after-enqueue, already-bound boundary')
            assert(action.item == s.items[callbacks], 'borrowed returns changed preparation order')
            if callbacks ~= 1 then return end
            if mode == 'caller-mutation' then handles[2], handles[3], handles[4] = {}, nil, {}
            elseif mode == 'reentry' then assert(ownReturns(s, {s.handles[1]}) == 0)
            elseif mode == 'source-lost' then s.settlement.enqueueBorrowedReturn = function() error('foreign producer executed') end
            elseif mode == 'destination-lost' then s.root.items[201] = nil
            elseif mode == 'callback-error' then error('annotation failed') end
        end
        if mode == 'callback-error' then
            local ok, message = pcall(ownReturns, s, handles, annotate)
            assert(not ok and tostring(message):find('annotation failed', 1, true))
            assert(s.counts() == 1 and ownReturns(s, {s.handles[1]}) == 0,
                'an annotation error must not replay the already-enqueued native return')
        else
            local count, reason = ownReturns(s, handles, annotate)
            local partial = mode == 'source-lost' or mode == 'destination-lost'
            assert(count == (partial and 1 or 2) and callbacks == count, mode .. ': producer batch changed')
            assert(reason == (mode == 'source-lost' and 'source_changed' or nil))
            assert(s.counts() == count, 'a duplicate handle constructed another native action')
        end
        s.settlement.enqueueBorrowedReturn = sourceMethod
        for _, item in ipairs(s.items) do
            assert(item.container == s.root and s.root.items[item.id] == item and s.source.items[item.id] == nil,
                'scheduling a return paid or replayed its native transfer')
        end
    end
end

for _, mode in ipairs({'sparse', 'named', 'batch-meta', 'handle-meta', 'bad-element', 'bad-callback',
    'global-owner', 'settlement-owner', 'export', 'proof-export', 'producer-owner', 'producer-export', 'forged'}) do
    local s = ownedBatchFixture(false)
    ownReturns(s, {}) -- load real coordinator before changing dependencies
    local handles, callback = {s.handles[1]}, nil
    local toolkit, original, restore = PZSurvivorToolkit
    if mode == 'sparse' then handles = {[2] = s.handles[1]}
    elseif mode == 'named' then handles.extra = true
    elseif mode == 'batch-meta' then setmetatable(handles, {})
    elseif mode == 'handle-meta' then handles = {setmetatable({}, {})}
    elseif mode == 'bad-element' then handles = {false}
    elseif mode == 'bad-callback' then callback = {}
    elseif mode == 'global-owner' then PZSurvivorToolkit = {}; restore = function() PZSurvivorToolkit = toolkit end
    elseif mode == 'settlement-owner' then toolkit.ActionQueueSettlement = {}; restore = function() toolkit.ActionQueueSettlement = s.settlement end
    elseif mode == 'export' then
        original = s.settlement.enqueueBorrowedReturn
        s.settlement.enqueueBorrowedReturn = function() error('foreign return producer executed') end
        restore = function() s.settlement.enqueueBorrowedReturn = original end
    elseif mode == 'proof-export' then
        original = s.sourceProof.closure
        s.sourceProof.closure = function() error('foreign source checker executed') end
        restore = function() s.sourceProof.closure = original end
    elseif mode == 'producer-owner' then toolkit.ActionQueueRestoration = {}; restore = function() toolkit.ActionQueueRestoration = s.restoration end
    elseif mode == 'producer-export' then
        original = s.restoration.borrowedReturns
        s.restoration.borrowedReturns = function() error('foreign coordinator executed') end
        restore = function() s.restoration.borrowedReturns = original end
    else handles = {{}} end
    -- Keep the originally captured entrypoint even when its public export changes.
    local entry = mode == 'producer-export' and original or s.restoration.borrowedReturns
    local count, reason = entry(handles, callback)
    if restore then restore() end
    assert(mode == 'forged' and count == 0 or mode ~= 'forged' and count == nil and reason,
        mode .. ': invalid source/batch gained producer authority')
    assert(s.counts() == 0 and #s.enqueued == 0, mode .. ': rejected batch performed partial work')
end
print('Owned restoration batches: private earned loans, native order, mutation/reentry, source loss and admitted editor-off cleanup passed.')

-- P4 sees synchronous enqueue first. Family preparation must reuse its exact
-- borrowing episode, including P4's foreign-task claims and transaction history.
for _, client in ipairs({false, true}) do
    for _, shared in ipairs({false, true}) do
        local s = pickupFixture(client)
        local observer, listeners = nil, {}
        ISInventoryTransferAction = {}
        setmetatable(s.pickup, ISInventoryTransferAction)
        PZSurvivorToolkit.ActionQueueLifecycle = {registerObserver = function(_, value) observer = value; return true end}
        PZSurvivorToolkit.ActionQueueTransfers = {observeTransfers = function(callback, canObserve, events)
            listeners[#listeners + 1] = {callback = callback, events = events}
        end}
        PZSurvivorToolkit.ActionQueuePolicy.inspect = function() return {} end
        PZSurvivorToolkit.ActionQueuePolicy.matchesNative = s.guard
        PZSurvivorToolkit.ActionQueuePolicy.isOrdinaryTransfer = function() return true end
        ISTimedActionQueue.add = function(action) table.insert(s.queue.queue, 2, action) end
        local constructor = ISInventoryTransferUtil.newInventoryTransferAction
        ISInventoryTransferUtil.newInventoryTransferAction = function(...)
            local action = constructor(...)
            action.action, action.transactionId, action.queueList = {}, 71, {{items = {action.item}}}
            return setmetatable(action, ISInventoryTransferAction)
        end
        local function event(name, action, ...)
            local accepted = false
            for _, listener in ipairs(listeners) do
                local callback = listener.events and listener.events[name]
                if callback and callback(action, ...) then accepted = true end
            end
            return accepted
        end
        local function merge(action)
            event('merging', action)
            for _, listener in ipairs(listeners) do listener.callback(action) end
        end
        if shared then
            local reader = {character = s.player, toolkitQueueOperation = {}}
            assert(s.settlement.remember(s.scope, reader, {knownInputs = true, items = {[181] = true}}))
        end
        local handle = s.settlement.observePreparation(s.pickup, {guard = s.guard,
            capture = function() return {source = s.source} end,
            observed = function() return s.members[1].container == s.root end})
        assert(handle and #s.settlement.operationState(s.pickup).borrowings == 1,
            'family observation duplicated the P4 native pickup episode')
        s.settlement.started(s.pickup); observer.started(s.pickup)
        assert(event('begin', s.pickup)); merge(s.pickup)
        s.movePickup(1)
        s.pickup.queueList, s.pickup.transactionId = {}, 0
        assert(event('finish', s.pickup, true))
        assert(s.settlement.completionState(s.queue, s.pickup) == 'ready' and s.settlement.earned(handle))
        local state = s.settlement.operationState(s.pickup)
        assert(#state.borrowings == 1 and state.borrowings[1].state == 'active',
            'shared observers did not earn one exact native pickup')
        local restoration = s.action(); restoration.Type = 'ISQueueActionsAction'
        assert(s.settlement.cleanupAfter(restoration, {handle}))
        s.queue.current, s.queue.queue = restoration, {restoration, s.tail}
        local returning = s.settlement.enqueueBorrowedReturn(handle)
        assert(not s.settlement.enqueueBorrowedReturn(handle), 'one pickup scheduled a duplicate return')
        if shared then
            assert(not returning and s.counts() == 0,
                'family observation lost P4 foreign-task ownership and created an exclusive return')
        else
            assert(returning and s.counts() == 1 and s.queue.queue[2] == returning,
                'the single shared native pickup must schedule one exact return')
            s.queue.current, s.queue.queue = returning, {returning, s.tail}
            assert(event('begin', returning)); merge(returning)
            local value = s.members[1]
            s.root.items[181], s.source.items[181], value.container = nil, value, s.source
            returning.queueList, returning.transactionId = {}, 0
            assert(event('finish', returning, true))
            assert(s.settlement.completionState(s.queue, returning) == 'ready')
            state = s.settlement.operationState(s.pickup)
            assert(#state.borrowings == 1 and state.borrowings[1].state == 'completed' and s.counts() == 1,
                'the shared pickup and return did not close one exact borrowing episode')
        end
    end
end

-- A stale or changed pre-enqueue binding cannot be replaced with a fresh claim.
for _, changed in ipairs({'source', 'generation', 'retired'}) do
    local s = pickupFixture(false)
    PZSurvivorToolkit.ActionQueueLifecycle = {registerObserver = function() return true end}
    PZSurvivorToolkit.ActionQueueTransfers = {observeTransfers = function() end}
    if changed == 'source' then s.pickup.srcContainer = {}
    elseif changed == 'generation' then s.scope.generation = s.scope.generation + 1
    else s.settlement.close(s.scope) end
    assert(not s.settlement.observePreparation(s.pickup, {guard = s.guard,
        capture = function() return {} end, observed = function() return true end}),
        changed .. ': a mismatched existing pickup acquired preparation proof')
    assert(#s.settlement.operationState(s.pickup).borrowings == 1,
        changed .. ': rejecting reuse created a replacement borrowing episode')
end

-- Floor cleanup is an earned-drop capability, not a generic floor edit grant.
-- Native transfer authority and exact replication still gate the following work.
for _, client in ipairs({false, true}) do
    for _, outcome in ipairs({'completed', 'unearned', 'wrong-world', 'different-item', 'changed-binding', 'rejected', 'timeout', 'reset'}) do
        local s = setup(client)
        s.root.isExistYet = function() return true end
        s.source.getType = function() return 'floor' end
        local observer
        PZSurvivorToolkit.ActionQueueLifecycle = {registerObserver = function(_, value) observer = value; return true end}
        PZSurvivorToolkit.ActionQueueTransfers = {observeTransfers = function() end}
        local value = s.item(211, s.root);s.root.items[211] = value
        local world, square = {}, {}
        world.getItem = function() return value end
        world.getSquare = function() return square end
        square.getWorldObjects = function() return {contains = function(_, item) return item == world end} end
        value.getWorldItem = function() return world end
        local drop = s.action();drop.Type, drop.action, drop.item = 'ISDropWorldItemAction', {}, value
        s.queue.current, s.queue.queue = drop, {drop, s.tail}
        local handle = s.settlement.observePreparation(drop, {guard = function() return true end,
            capture = function() return {square = square} end, observed = function() return value.container == s.source end})
        s.settlement.started(drop);observer.started(drop)
        if client then drop.toolkitNativeTransaction,drop.toolkitNativeKind = 75,drop.Type;s.receipt(drop,'started') end
        observer.begin(drop,'perform')
        s.root.items[211],s.source.items[211],value.container = nil,value,s.source
        if outcome ~= 'unearned' then
            if client then s.receipt(drop,'completed') end
            observer.finish(drop,client and 'perform' or 'complete',true)
            assert(s.settlement.earned(handle))
        end
        local parent = s.action();parent.Type = 'ISQueueActionsAction'
        assert(s.settlement.cleanup(parent,handle))
        s.queue.current,s.queue.queue = parent,{parent,s.tail}
        local action = s.action();action.Type,action.action,action.item = 'ISInventoryTransferAction',{},value
        action.srcContainer,action.destContainer,action.queueList,action.transactionId = s.source,s.root,{{items={value}}},19
        local policy=PZSurvivorToolkit.ActionQueuePolicy
        policy.inspect=function(current)
            if current.Type == 'ISInventoryTransferAction' then return s.settlement.isCleanupPickup(current) and {} or nil end
            return {}
        end
        policy.matchesCleanupPickupBinding=function(current) return outcome~='changed-binding' and current==action end
        policy.matchesNative=function(current) return s.settlement.isCleanupPickup(current) end
        policy.isOrdinaryTransfer=function() return false end
        if outcome=='wrong-world' then world.getSquare=function() return {} end end
        if outcome=='different-item' then action.item=s.item(212,s.source);action.item.getWorldItem=function() return world end end
        local allowed=outcome~='unearned' and outcome~='wrong-world' and outcome~='different-item' and outcome~='changed-binding'
        assert(s.settlement.observeCleanupTransfer(action,parent)==allowed,outcome..': only exact earned floor recovery may be observed')
        assert(s.settlement.isCleanupPickup(action)==allowed)
        local copy={};for key,v in pairs(action)do copy[key]=v end
        assert(not s.settlement.isCleanupPickup(copy),'copied safe fields cannot authorize a floor pickup')
        if allowed then
            s.queue.current,s.queue.queue=action,{action,s.tail}
            if outcome=='rejected' and client then s.transaction.done,s.transaction.rejected=false,true end
            assert(s.settlement.beginPlannedReturn(action,policy.matchesNative))
            action.queueList,action.transactionId={},0
            assert(s.settlement.finishPlannedReturn(action,true))
            if outcome=='reset' then
                s.queue.toolkitOperationGeneration=1
                assert(not s.settlement.isCleanupPickup(action) and not s.settlement.requiredStep(action)
                    and not s.settlement.operationState(action) and not s.settlement.plannedReturnMatches(action))
            elseif outcome=='rejected' and client then
                assert(s.settlement.completionState(s.queue,action)=='ready','a rejected native cleanup is isolated, never replayed')
            else
                assert(s.settlement.completionState(s.queue,action)=='waiting','native completion alone cannot replace replica proof')
                if outcome=='timeout' then s.advance(30001);assert(s.settlement.completionState(s.queue,action)=='failed')
                else
                    s.source.items[211],s.root.items[211],value.container=nil,value,s.root
                    assert(s.settlement.completionState(s.queue,action)=='ready')
                    local state=s.settlement.operationState(action)
                    local step=state.steps[#state.steps]
                    assert(step.phase=='cleanup' and step.state=='earned' and step.plannedTransfer and step.transferDirection=='pickup')
                    assert(#state.borrowings==0,'recovering a grounded bag must not borrow it back from the floor')
                end
            end
        end
    end
end

-- A source container can be reidentified only through its private exact owner
-- after native pickup replaces that bag's Java/container replica.
for _, client in ipairs({false,true}) do
    for _, ownerState in ipairs({'replaced','different-type','not-carried','missing'})do
        local s=setup(client)
        s.root.isExistYet=function()return true end
        local oldOwner=s.item(221,s.root);oldOwner.fullType='Base.Bag_Schoolbag'
        oldOwner.getInventory=function()return s.source end
        s.source.getContainingItem=function()return oldOwner end
        s.root.items[221]=oldOwner
        local value=s.item(222,s.source);s.source.items[222]=value
        local pickup=s.action();pickup.Type,pickup.action,pickup.item='ISInventoryTransferAction',{},value
        pickup.srcContainer,pickup.destContainer,pickup.queueList,pickup.transactionId=s.source,s.root,{{items={value}}},20
        local scope=s.settlement.deferred(s.player,s.token)
        assert(s.settlement.remember(scope,pickup,{knownInputs=true,items={[222]=true}}))
        assert(s.settlement.preparePickup(scope,pickup))
        local handle=s.settlement.track(pickup,'prepare')
        s.queue.current,s.queue.queue=pickup,{pickup,s.tail}
        local guard=function()return true end
        assert(s.settlement.beginPickup(scope,pickup,guard))
        s.source.items[222],s.root.items[222],value.container=nil,value,s.root
        pickup.queueList,pickup.transactionId={},0
        assert(s.settlement.finishPickup(scope,pickup,true) and s.settlement.earned(handle))
        local fresh={items={},carried=ownerState~='not-carried',isExistYet=function()return true end}
        fresh.getItemById=function(self,id)return self.items[id]end
        local owner=s.item(221,s.root);owner.fullType=ownerState=='different-type' and 'Base.Bag_Other' or 'Base.Bag_Schoolbag'
        owner.getInventory=function()return fresh end
        s.root.items[221]=ownerState~='missing' and owner or nil
        local parent=s.action();parent.Type='ISQueueActionsAction'
        PZSurvivorToolkit.ActionQueuePolicy.inspect=function()return {}end
        assert(s.settlement.cleanup(parent,handle))
        s.queue.current,s.queue.queue=parent,{parent,s.tail}
        ISTimedActionQueue.add=function(action)table.insert(s.queue.queue,2,action)end
        if ownerState=='replaced' then
            -- A cancelled workout cannot return its prop while its bag is still
            -- on the ground. Its retained restoration later recovers that owner.
            s.root.items[221]=nil
            s.queue.current,s.queue.queue=s.current,{s.current,parent,s.tail}
            assert(s.settlement.finish(s.queue,{action=s.current,token=s.token},s.discard))
            assert(s.counts()==0 and s.queue.queue[2]==parent)
            s.root.items[221]=owner
            s.queue.current,s.queue.queue=parent,{parent,s.tail}
            local child={Type='ISQueueActionsAction',character=s.player,toolkitQueueOperation=parent.toolkitQueueOperation}
            assert(s.settlement.remember(scope,child,{knownInputs=true,items={[222]=true}}))
            assert(not s.settlement.enqueueBorrowedReturn(handle),'an unproved new-token claim remains shared')
            assert(s.settlement.inheritCleanup(child,parent))
        end
        local action
        local scheduled=ownReturns(s,{handle},function(value)action=value end)
        assert(scheduled==(ownerState=='replaced' and 1 or 0),ownerState..': source owner proof must remain exact and carried')
        if action then
            assert(action.destContainer==fresh and action.destContainer~=s.source)
            s.queue.current,s.queue.queue=action,{action,s.tail}
            action.action,action.transactionId,action.queueList={},21,{{items={value}}}
            assert(s.settlement.beginPlannedReturn(action,guard))
            s.root.items[222],fresh.items[222],value.container=nil,value,fresh
            action.queueList,action.transactionId={},0
            assert(s.settlement.finishPlannedReturn(action,true))
            assert(s.settlement.completionState(s.queue,action)=='ready')
            assert(s.settlement.operationState(pickup).borrowings[1].state=='completed')
        end
    end
end

-- A genuine accepted cancellation may settle old receipts across editor-only
-- invalidation. Optional deferred contexts and unrelated actions cannot use it.
for _, client in ipairs({false, true}) do
    for _, timing in ipairs({'before-finish', 'during-return', 'twice'}) do
        local s = pendingReturnFixture(client)
        local T = PZSurvivorToolkit
        T.ActionQueuePolicy.editUnchanged = function(q, snapshot) return q == s.queue and snapshot == s.queue end
        T.ActionQueueOperations.invalidateQueue = function(q)
            q.toolkitOperationGeneration = (q.toolkitOperationGeneration or 0) + 1
            for _, action in ipairs(q.queue) do action.toolkitQueueOperation.toolkitCancelled = true end
        end
        local context = s.settlement.context(s.scope)
        local request = {action = s.current, token = s.token}
        assert(s.settlement.admitCancellation(s.queue, request, {allowed=true,first=1,snapshot=s.queue}))
        s.queue.toolkitGroupCancel, s.token.toolkitCancelled = request, true
        local function disable()
            s.player.queueEnabled = false
            s.settlement.invalidateEditor(s.queue)
            assert(not s.settlement.isLive(context), 'admitted cleanup revived an optional deferred context')
        end
        if timing ~= 'during-return' then disable() end
        assert(s.settlement.finish(s.queue, request, s.discard), timing .. ': exact borrowing did not settle')
        local action = s.queue.queue[2]
        assert(action ~= s.tail and action ~= s.pendingReturn and action.item == s.members[1]
            and action.destContainer == s.source and s.queue.queue[3] == s.tail
            and s.settlement.requiredStep(action), 'admitted cleanup lost its private exact-return proof')
        s.settlement.completeCancellation(s.queue,s.current)
        table.remove(s.queue.queue,1); s.queue.current = action; s.queue.toolkitGroupCancel = nil
        action.action,action.transactionId,action.queueList = {},71,{{items={action.item}}}
        s.settlement.bindCancellation(action)
        if timing ~= 'before-finish' then disable() end
        assert(s.settlement.drainingAction(action) and not s.settlement.drainingAction(s.tail))
        assert(s.settlement.beginPlannedReturn(action,s.guard), timing .. ': native cleanup could not bind its original scope')
        s.root.items[181],s.source.items[181],action.item.container = nil,action.item,s.source
        action.queueList,action.transactionId = {},0
        assert(s.settlement.finishPlannedReturn(action,true)
            and s.settlement.completionState(s.queue,action) == 'ready', timing .. ': exact return was not observed once')
        assert(not s.settlement.finish(s.queue,request,s.discard), 'a settled cancellation ran twice')
        s.settlement.completeCancellation(s.queue,action)
        table.remove(s.queue.queue,1); s.queue.current=s.tail
        assert(not s.settlement.drainingAction(s.tail) and not s.settlement.drainingAction(action),
            'cleanup authority escaped into independent work')
    end
end

-- Closing the optional P4 producer session must not revoke debt captured at
-- actual cancellation admission. Exercise the real generation-pruning callback,
-- not a second implementation of its close decision.
do
    local path = ProjectRoot .. '/PZSurvivorToolkit/42/media/lua/client/PZSurvivorToolkit/ActionQueueCompat.lua'
    local source
    if NativeReadText then source = NativeReadText(path)
    else local file = assert(io.open(path)); source = file:read('*a'); file:close() end
    source = source:gsub('\r', '')
    local body = assert(source:match('function Compat%.prune%(%)\n(.-)\nend\nEvents%.OnTick%.Add%(Compat%.prune%)'),
        'actual Compat.prune source boundary changed')
    local prune = assert((loadstring or load)('return function(records,repairedFloors,sessions,Membership,Settlement,ISTimedActionQueue)\n'
        .. body .. '\nend'))()
    local function admit(s)
        local T = PZSurvivorToolkit
        T.ActionQueuePolicy.editUnchanged = function(q, snapshot) return q == s.queue and snapshot == s.queue end
        T.ActionQueueOperations.invalidateQueue = function(q)
            q.toolkitOperationGeneration = (q.toolkitOperationGeneration or 0) + 1
            for _, action in ipairs(q.queue) do action.toolkitQueueOperation.toolkitCancelled = true end
        end
        local request = {action=s.current,token=s.token}
        assert(s.settlement.admitCancellation(s.queue,request,{allowed=true,first=1,snapshot=s.queue}))
        s.queue.toolkitGroupCancel,s.token.toolkitCancelled=request,true
        s.player.queueEnabled=false;s.settlement.invalidateEditor(s.queue)
        return request
    end
    local function revoked(s,context)
        assert(s.scope.phase=='retired'and not s.settlement.isLive(context)
            and not s.settlement.context(s.scope),'closed producer regained an optional context')
        local value=s.item(182,s.source);s.source.items[182]=value
        local action={Type='ISInventoryTransferAction',character=s.player,toolkitQueueOperation=s.token,
            item=value,srcContainer=s.source,destContainer=s.root,action={},queueList={{items={value}}}}
        assert(not s.settlement.remember(s.scope,action,{knownInputs=true,items={[182]=true}})
            and not s.settlement.preparePickup(s.scope,action),
            'retired producer admitted new pickup work through the cancellation drain')
        assert(not s.settlement.owner(s.scope,181,'Base.Test',s.source),
            'retired producer regained optional pickup ownership')
    end
    local function close(s,path,context)
        if path=='compat-prune'then
            local sessions={[s.player]=s.scope}
            local membership={find=function()
                local queued={};for _,action in ipairs(s.queue.queue)do queued[action]=true end;return queued
            end}
            prune({},{},sessions,membership,s.settlement,ISTimedActionQueue)
            assert(sessions[s.player]==nil,'generation-invalidated P4 session was not pruned')
        else s.settlement.close(s.scope) end -- disabled producer update closes this same scope
        revoked(s,context)
    end
    for _,client in ipairs({false,true})do
        for _,path in ipairs({'compat-prune','producer-close'})do
            for _,timing in ipairs({'before-finish','after-construction','during-return'})do
                local s=pendingReturnFixture(client)
                local context=assert(s.settlement.context(s.scope));local request=admit(s)
                if timing=='before-finish'then close(s,path,context)end
                assert(s.settlement.finish(s.queue,request,s.discard),path..': admitted cancellation did not settle')
                local action=s.queue.queue[2]
                assert(s.counts()==1 and action~=s.tail and action~=s.pendingReturn and action.item==s.members[1]
                    and action.destContainer==s.source and s.queue.queue[3]==s.tail and s.settlement.requiredStep(action),
                    path..' '..timing..': closing the producer lost its already-earned exact return')
                if timing=='after-construction'then close(s,path,context)end
                s.settlement.completeCancellation(s.queue,s.current)
                table.remove(s.queue.queue,1);s.queue.current=action;s.queue.toolkitGroupCancel=nil
                action.action,action.transactionId,action.queueList={},71,{{items={action.item}}}
                s.settlement.bindCancellation(action)
                assert(s.settlement.beginPlannedReturn(action,s.guard),path..': retired source rejected its exact admitted cleanup')
                if timing=='during-return'then close(s,path,context)end
                -- Re-enabling the editor cannot revive a retired producer or
                -- let it enqueue another pickup while the debt is still live.
                s.player.queueEnabled=true;revoked(s,context)
                s.root.items[181],s.source.items[181],action.item.container=nil,action.item,s.source
                action.queueList,action.transactionId={},0
                assert(s.settlement.finishPlannedReturn(action,true)
                    and s.settlement.completionState(s.queue,action)=='ready',path..': native return failed after producer close')
                assert(not s.settlement.finishPlannedReturn(action,true)and not s.settlement.finish(s.queue,request,s.discard)
                    and s.counts()==1,'retired producer replayed a settled return')
                s.settlement.completeCancellation(s.queue,action)
                table.remove(s.queue.queue,1);s.queue.current=s.tail
                assert(s.queue.queue[1]==s.tail and not s.settlement.drainingAction(s.tail)
                    and s.source.items[181]==s.members[1]and s.root.items[181]==nil,
                    'exact return did not precede unrelated native tail work')
                revoked(s,context)
            end
        end
    end
    for _,mutation in ipairs({'closed-before-admission','reset','dead','queue','native','request','generation'})do
        local s=pendingReturnFixture(false)
        local context=assert(s.settlement.context(s.scope))
        if mutation=='closed-before-admission'then s.settlement.close(s.scope)end
        local request=admit(s)
        s.settlement.close(s.scope);revoked(s,context)
        if mutation=='reset'then s.settlement.resetCancellation(s.queue)
        elseif mutation=='dead'then s.player.dead=true
        elseif mutation=='queue'then ISTimedActionQueue.queues[s.player]={}
        elseif mutation=='native'then s.current.action={}
        elseif mutation=='request'then s.queue.toolkitGroupCancel={action=s.current,token=s.token}
        elseif mutation=='generation'then s.queue.toolkitOperationGeneration=2 end
        s.settlement.finish(s.queue,request,s.discard)
        assert(s.counts()==0 and not s.settlement.requiredStep(s.pendingReturn),
            mutation..': a closed or revoked drain acquired new return authority')
        s.player.queueEnabled=true;revoked(s,context)
    end
end

-- The actual Compat observer resolves its admitted pickup even after the
-- optional producer registry has detached the retired session.
do
    local path=ProjectRoot..'/PZSurvivorToolkit/42/media/lua/client/PZSurvivorToolkit/ActionQueueCompat.lua'
    local source
    if NativeReadText then source=NativeReadText(path)
    else local file=assert(io.open(path));source=file:read('*a');file:close()end
    source=source:gsub('\r','')
    local lookup=assert(source:match('(local function pickupScope%(action%).-\n        end)'))
    local finish=assert(source:match('finish = function%(action, succeeded%)\n(                local session = pickupScope%(action%)[^\n]*\n                return session and Settlement.finishPickup%(session, action, succeeded%) or false)\n            end'))
    local factory=assert(loadstring('local sessions,Settlement=...; '..lookup..'\nreturn function(action,succeeded)\n'..finish..'\nend'))
    for _,client in ipairs({false,true})do
        for _,mode in ipairs({'finish','reset','native','unrelated','new-producer'})do
            local s=pickupFixture(client)
            assert(s.settlement.beginPickup(s.scope,s.pickup,s.guard))
            local T=PZSurvivorToolkit
            T.ActionQueuePolicy.editUnchanged=function()return true end
            T.ActionQueueOperations.invalidateQueue=function(q)q.toolkitOperationGeneration=(q.toolkitOperationGeneration or 0)+1 end
            local request={action=s.pickup,token=s.token}
            assert(s.settlement.admitCancellation(s.queue,request,{allowed=true,first=1,snapshot={}}))
            s.queue.toolkitGroupCancel=request;s.token.toolkitCancelled=true;s.player.queueEnabled=false
            s.settlement.invalidateEditor(s.queue);s.settlement.close(s.scope)
            local sessions={}
            if mode=='new-producer'then
                s.player.queueEnabled=true
                sessions[s.player]=s.settlement.deferred(s.player,{})
            end
            local callback=factory(sessions,s.settlement)
            s.movePickup(1);s.pickup.queueList={};s.pickup.transactionId=0
            if mode=='reset'then s.settlement.resetCancellation(s.queue)
            elseif mode=='native'then s.pickup.action={}
            elseif mode=='unrelated'then
                local foreign={character=s.player,action={},toolkitQueueOperation={}}
                assert(not s.settlement.admittedPickupScope(foreign),'foreign action borrowed the admitted observer')
            end
            local valid=mode=='finish'or mode=='unrelated'or mode=='new-producer'
            assert((s.settlement.admittedPickupScope(s.pickup)==s.scope)==valid,
                mode..': retired producer observation escaped its exact admitted native episode')
            assert((callback(s.pickup,true)==true)==valid,mode..': actual Compat finish lost or invented its exact observer')
            if valid then
                assert(s.settlement.cancellationState(s.queue,s.pickup)=='ready',
                    'a closed producer left its completed native preparation waiting forever')
                assert(s.settlement.finish(s.queue,request,function(member,completed)
                    assert(completed and member==s.pickup,'unexpected native work was discarded')
                end))
                assert(#s.queue.queue==3 and s.queue.queue[2].item==s.members[1]
                    and s.queue.queue[2].destContainer==s.source and s.queue.queue[3]==s.tail,
                    'the exact acknowledged pickup did not earn one return before the independent tail')
            end
            assert(s.scope.phase=='retired'and not s.settlement.context(s.scope),
                'retained observation reopened an optional producer')
        end
    end
end

-- Cleanup can be constructed before editor invalidation and allocated after
-- it. A second toggle must keep its exact native Started receipt, not grant
-- arbitrary intermediate generations or a replaced Java episode.
do
    local s=pendingReturnFixture(true)
    PZSurvivorToolkit.ActionQueuePolicy.editUnchanged=function()return true end
    PZSurvivorToolkit.ActionQueueOperations.invalidateQueue=function(q)
        q.toolkitOperationGeneration=(q.toolkitOperationGeneration or 0)+1
    end
    local request={action=s.current,token=s.token}
    assert(s.settlement.admitCancellation(s.queue,request,{allowed=true,first=1,snapshot={}}))
    s.queue.toolkitGroupCancel=request;s.token.toolkitCancelled=true;s.player.queueEnabled=false
    assert(s.settlement.finish(s.queue,request,s.discard))
    local action=s.queue.queue[2]
    s.settlement.completeCancellation(s.queue,s.current)
    table.remove(s.queue.queue,1);s.queue.current=action;s.queue.toolkitGroupCancel=nil
    s.settlement.invalidateEditor(s.queue)
    action.action={};s.settlement.bindCancellation(action)
    action.toolkitNativeTransaction,action.toolkitNativeKind=31,'ISInventoryTransferAction'
    s.receipt(action,'started');local receipt=assert(s.acknowledgements.capture(action))
    s.player.queueEnabled=true;s.player.queueEnabled=false;s.settlement.invalidateEditor(s.queue)
    assert(s.queue.toolkitOperationGeneration==2 and s.settlement.cancellationGeneration(action,1)
        and s.acknowledgements.state(action,receipt)=='started',
        'second toggle revoked the cleanup receipt allocated after its first invalidation')
    assert(not s.settlement.cancellationGeneration(action,3),'cleanup accepted an unobserved generation')
    s.receipt(action,'completed');assert(s.acknowledgements.state(action,receipt)=='completed')
    action.action={}
    assert(not s.settlement.cancellationGeneration(action,1)and not s.acknowledgements.capture(action),
        'replaced native cleanup reused its old Started receipt')
end

print('Native cleanup receipt generations: second toggle retains only its allocated native episode; replacement revokes it.')
print('Shared settlement: persistent phases, earned-only cleanup, late isolation and exact native P4 returns passed.')

-- Exact earned return execution uses the same private borrowing and outcome
-- records as cancellation, including no-effect admission/server/SP results.
local function returnExecutionFixture(client,unearned,carried)
    local s=pendingReturnFixture(client,unearned,carried)
    local action=s.pendingReturn
    s.player.isPlayerMoving=function()return false end
    s.player.pressedMovement=function()return false end
    s.stack=true
    s.player.getCharacterActions=function()return {contains=function(_,native)return s.stack and native==action.action end}end
    s.queue.indexOf=function(self,member)for index,value in ipairs(self.queue)do if value==member then return index end end;return -1 end
    action.queueList={{items={action.item}}};action.transactionId=0;action.started=false
    action.item.getDisplayName=function()return 'Borrowed test book'end
    QueueReturnExecutionFixture=s
    local guard=assert(loadstring([[return function(action,reference)
        local s=QueueReturnExecutionFixture
        return action==s.pendingReturn and s.nativeLive~=false
            and (not reference or reference.id==action.item:getID()and reference.fullType==action.item:getFullType())
    end]],'@fixture/ActionQueueExecution.lua'))()
    PZSurvivorToolkit.ActionQueueExecution={matches=guard}
    s.executionGuard=guard
    PZSurvivorToolkit.ActionQueuePolicy.returnFailureIndependent=assert(loadstring([[return function(queue,action)
        return not QueueReturnExecutionFixture.unsafeTail
    end]],'@fixture/ActionQueuePolicy.lua'))()
    return s
end
do
    local s = returnExecutionFixture(true)
    local action, requested = s.pendingReturn, s.pendingReturn.item
    local carried = s.item(181, s.root)
    s.root.items[181], requested.container = carried, nil
    assert(s.settlement.canWaivePendingReturn(action, s.returnGuard)
        and s.settlement.pendingReturnWaiver(action, s.returnGuard), 'Host replica Keep fixture lost earned ownership')
    assert(not s.settlement.returnExecutionSupported(action, s.executionGuard)
        and not s.settlement.authorizeReturnRetention(action, s.executionGuard),
        'waiver-only Host replica resolution must never expand execution/capacity capabilities')
    assert(action.item == requested and action.queueList[1].items[1] == requested
        and s.root.items[181] == carried and s.counts() == 0,
        'rejected strict execution rebound the Host item or constructed a transfer')
end
-- Exercise the real private request admission callback, not a replacement
-- Settlement observer. This seam models only the before-call receipt getters:
-- it cannot claim a Java receipt or establish submission/transaction authority.
do
    local path=ProjectRoot..'/PZSurvivorToolkit/42/media/lua/client/PZSurvivorToolkit/ActionQueueItemEditAdapters.lua'
    local source
    if NativeReadText then source=NativeReadText(path)
    else local file=assert(io.open(path));source=file:read('*a');file:close()end
    source=source:gsub('\r','')
    local memberSource=assert(source:match('(function Adapters.matchesTransferMember%(action,member%).-\nend)'))
    local memberFactory=assert(loadstring('local Adapters={}; '..memberSource..'\nreturn Adapters.matchesTransferMember',
        '@fixture/ActionQueueItemEditAdapters.lua'))
    local intercept=assert(loadstring([[return function(original,captured)
        return function(action,guard,before,after)
            captured.action,captured.guard,captured.before,captured.after=action,guard,before,after
            return original(action,guard,before,after)
        end
    end]],'@fixture/ActionQueueTransferRequests.lua'))()
    for _,change in ipairs({'same','old-proxy','wrong-id','wrong-type','foreign-container','consumed','duplicate',
        'sp-old-proxy','module-replaced','checker-replaced','getter-consumed','getter-duplicate'})do
        local s=returnExecutionFixture(change~='sp-old-proxy');local action=s.pendingReturn
        local captured={};s.requests.prepare=intercept(s.requests.prepare,captured)
        local memberMatches=memberFactory()
        PZSurvivorToolkit.ActionQueueItemEditAdapters={matchesTransferMember=memberMatches}
        s.queue.current,s.queue.queue=action,{action,s.tail}
        assert(s.settlement.prepareReturnExecution(action,s.executionGuard),'request fixture failed its real earned-owner preparation')
        assert(captured.action==action and type(captured.before)=='function'and type(captured.after)=='function'
            and s.requests.pending[s.player]==action,'test seam did not delegate the real private request preparation')
        local live=action.item
        local member=change=='same'and live or s.item(live:getID(),nil)
        if change=='wrong-id'then member.id=live:getID()+1
        elseif change=='wrong-type'then member.fullType='Base.Other'
        elseif change=='foreign-container'then member.container=s.source
        elseif change=='consumed'then live.consumed=true
        elseif change=='duplicate'then s.source.items[live:getID()]=s.item(live:getID(),s.source)end
        local group=action.queueList[1];local items=group.items;items[1]=member
        local memberValid=change~='wrong-id'and change~='wrong-type'and change~='foreign-container'and change~='sp-old-proxy'
        assert(memberMatches(action,member)==memberValid,change..': source-owned Host member binding changed')
        action.action={}
        local receipt={getSource=function()return s.root end,getDestination=function()return s.source end,
            getItems=function()return items end,getBoundary=function()return 'start'end}
        if change=='module-replaced'or change=='checker-replaced'then
            assert(captured.guard(action)and captured.before(action,receipt),'alias checker binding was never established')
            if change=='module-replaced'then PZSurvivorToolkit.ActionQueueItemEditAdapters={matchesTransferMember=memberMatches}
            else PZSurvivorToolkit.ActionQueueItemEditAdapters.matchesTransferMember=memberFactory()end
        elseif change=='getter-consumed'or change=='getter-duplicate'then
            local originalType=member.getFullType
            member.getFullType=function(self)
                if change=='getter-consumed'then live.consumed=true
                else s.source.items[live:getID()]=s.item(live:getID(),s.source)end
                return originalType(self)
            end
        end
        assert(captured.guard(action),'actual request guard lost its prepared current owner')
        local request=captured.before(action,receipt)
        local observed=s.settlement.nativeRequestState(action)
        local accepted=change=='same'or change=='old-proxy'
        if accepted then
            assert(request and request.sourceExact==true and observed and observed.phase=='before'and observed.sourceExact==true,
                change..': supported Host singleton member lost the actual private native request observation')
        else
            assert((not request or request.sourceExact~=true)and(not observed or observed.sourceExact~=true),
                change..': unsupported member or changed physical source acquired exact request evidence')
        end
        assert(action.item==live and action.queueList[1]==group and group.items==items and items[1]==member
            and s.root.items[live:getID()]==live and s.queue.queue[1]==action and s.queue.queue[2]==s.tail and s.counts()==0,
            change..': observing request admission changed native members, effects or independent work')
        assert(not observed or observed.nativeHandle==false and observed.paired==false,
            'a before-call receipt double fabricated native transaction authority')
    end
end
-- Candidate-shaped work without a private earned loan must not inspect the
-- suffix or invoke an action guard, even for large queues. Queue bounds also
-- reject earned candidates before membership or inventory lookup.
for _,size in ipairs({1,32,33,200,1000})do
    local s=returnExecutionFixture(false);local action=s.pendingReturn
    local values={}
    for i=1,size do values[i]={character=s.player,Type='ISInventoryTransferAction',allowMissingItems=true,
        toolkitQueueOperation={},item=action.item,srcContainer=s.root,destContainer=s.source}end
    s.queue.queue=values;s.queue.current=values[1]
    for _,member in ipairs(values)do s.settlement.track(member,'body')end
    PZSurvivorToolkit.ActionQueuePolicy.returnFailureIndependent=assert(loadstring([[return function()
        error('ineligible candidates must not inspect the suffix')
    end]],'@fixture/ActionQueuePolicy.lua'))()
    s.root.getItemById=function()error('ineligible candidates must not inspect inventory')end
    for _,member in ipairs(values)do
        local supported,reason=s.settlement.returnExecutionSupported(member,s.executionGuard)
        assert(not supported and (size<=32 or reason=='unsupported_queue_size'))
    end
end
do
    local s=returnExecutionFixture(false,true)
    PZSurvivorToolkit.ActionQueuePolicy.matchesNative=function()error('unearned loan must not inspect source binding')end
    s.root.getItemById=function()error('unearned loan must not inspect inventory')end
    assert(not s.settlement.returnExecutionSupported(s.pendingReturn,s.executionGuard),
        'an existing unearned private borrowing must be rejected before source/endpoint proof')
end
do
    local s=returnExecutionFixture(false);local action=s.pendingReturn
    for i=1,129 do s.scope.tasks[{}]={pickups={},actions={},items={}}end
    PZSurvivorToolkit.ActionQueuePolicy.returnFailureIndependent=assert(loadstring([[return function()
        error('exhausted borrowing budget must not inspect the suffix')
    end]],'@fixture/ActionQueuePolicy.lua'))()
    local supported,reason=s.settlement.returnExecutionSupported(action,s.executionGuard)
    assert(not supported and reason=='unsupported_borrowing_work','private ledger work must be bounded and fail closed')
end
-- Eligibility callbacks can change the world after the private loan was read.
-- Fresh entry evidence must reject without binding a planned return/episode.
for _, client in ipairs({false, true}) do
    for _, changed in ipairs({'missing', 'proxy', 'consumed', 'duplicate', 'actor', 'source', 'destination', 'type', 'token', 'generation', 'lookup-error', 'settings-mutation'}) do
        local s = returnExecutionFixture(client)
        local action, original = s.pendingReturn, s.pendingReturn.item
        local originalType, originalLookup = original.getFullType, s.root.getItemById
        local originalToken, originalGeneration = action.toolkitQueueOperation, s.queue.toolkitOperationGeneration
        local originalEnabled = PZSurvivorToolkit.Settings.actionQueue
        s.queue.current, s.queue.queue = action, {action, s.tail}
        QueueReturnExecutionMutation = function()
            if changed == 'missing' then s.root.items[181] = nil
            elseif changed == 'proxy' then
                local proxy = {}; for key, value in pairs(original) do proxy[key] = value end
                action.item = proxy
            elseif changed == 'consumed' then original.consumed = true
            elseif changed == 'duplicate' then
                s.source.items[181] = {getContainer = function() return s.source end}
            elseif changed == 'actor' then action.character = {}
            elseif changed == 'source' then action.srcContainer = {}
            elseif changed == 'destination' then action.destContainer = {getItemById = function() return nil end}
            elseif changed == 'type' then original.getFullType = function() return 'Base.Other' end
            elseif changed == 'token' then action.toolkitQueueOperation = {}
            elseif changed == 'generation' then s.queue.toolkitOperationGeneration = 91
            elseif changed == 'lookup-error' then s.root.getItemById = function() error('unavailable source lookup') end
            elseif changed == 'settings-mutation' then
                PZSurvivorToolkit.Settings.actionQueue = function() original.consumed = true; return true end
            end
        end
        PZSurvivorToolkit.ActionQueuePolicy.returnFailureIndependent = assert(loadstring([[return function()
            QueueReturnExecutionMutation(); return true
        end]], '@fixture/ActionQueuePolicy.lua'))()
        assert(not s.settlement.prepareReturnExecution(action, s.executionGuard),
            changed .. ': callback changed the source binding before execution preparation')
        assert(s.requests.pending[s.player] == nil, 'a declined entry published a native request watch')
        assert(not s.settlement.blockedReturnInfo(s.player), 'declining entry must not fabricate a failed-return debt')
        assert(s.queue.queue[1] == action and s.queue.queue[2] == s.tail and s.counts() == 0,
            'declining optional evidence must not mutate native work or the independent tail')
        -- A failed evidence read must not consume/bind the private episode.
        PZSurvivorToolkit.Settings.actionQueue = originalEnabled
        original.consumed, original.getFullType = false, originalType
        s.root.items[181], s.root.getItemById, s.source.items[181] = original, originalLookup, nil
        action.character, action.item, action.srcContainer, action.destContainer = s.player, original, s.root, s.source
        action.toolkitQueueOperation, s.queue.toolkitOperationGeneration = originalToken, originalGeneration
        QueueReturnExecutionMutation = function() end
        assert(s.settlement.prepareReturnExecution(action, s.executionGuard),
            changed .. ': declined source evidence must leave a later fresh preparation available')
        QueueReturnExecutionMutation = nil
    end
end

-- Once source facts are confirmed, committing the private entry must not
-- reopen tracking/settings callbacks or reread IDs from the action item.
for _, client in ipairs({false, true}) do
    local s = returnExecutionFixture(client)
    local action, original = s.pendingReturn, s.pendingReturn.item
    local enabled, id, kind, consumed = PZSurvivorToolkit.Settings.actionQueue,
        original.getID, original.getFullType, original.getIsCraftingConsumed
    s.queue.current, s.queue.queue = action, {action, s.tail}
    QueueReturnExecutionMutation = function()
        local function forbidden() error('callback/getter after final source evidence') end
        original.getIsCraftingConsumed = function()
            original.getID, original.getFullType = forbidden, forbidden
            PZSurvivorToolkit.Settings.actionQueue = forbidden
            return false
        end
    end
    PZSurvivorToolkit.ActionQueuePolicy.returnFailureIndependent = assert(loadstring([[return function()
        QueueReturnExecutionMutation(); return true
    end]], '@fixture/ActionQueuePolicy.lua'))()
    s.outcome.atSource = function() error('late public helper replacement') end
    assert(s.settlement.prepareReturnExecution(action, s.executionGuard),
        'fresh entry must commit without reopening callbacks or live item getters')
    PZSurvivorToolkit.Settings.actionQueue = enabled
    original.getID, original.getFullType, original.getIsCraftingConsumed = id, kind, consumed
    QueueReturnExecutionMutation = function() end
    local state = s.settlement.operationState(action)
    assert(state and state.steps[#state.steps].phase == 'cleanup', 'captured entry must retain native cleanup tracking')
    assert(not s.settlement.prepareReturnExecution(action, s.executionGuard))
    QueueReturnExecutionMutation = nil
end

-- A nested fresh preparation owns its binding; an outer stale visit cannot
-- overwrite that obligation after a source getter returns.
for _, client in ipairs({false, true}) do
    local s = returnExecutionFixture(client)
    local action, lookup, nested = s.pendingReturn, s.root.getItemById, nil
    s.queue.current, s.queue.queue = action, {action, s.tail}
    QueueReturnExecutionMutation = function()
        QueueReturnExecutionMutation = function() end
        s.root.getItemById = function(self, id)
            self.getItemById = lookup
            nested = s.settlement.prepareReturnExecution(action, s.executionGuard)
            return lookup(self, id)
        end
    end
    PZSurvivorToolkit.ActionQueuePolicy.returnFailureIndependent = assert(loadstring([[return function()
        QueueReturnExecutionMutation(); return true
    end]], '@fixture/ActionQueuePolicy.lua'))()
    assert(not s.settlement.prepareReturnExecution(action, s.executionGuard) and nested == true,
        'outer source visit must not overwrite a nested execution binding')
    assert(not s.settlement.prepareReturnExecution(action, s.executionGuard), 'the nested binding must still be single-use')
    QueueReturnExecutionMutation = nil
end

-- Footer Keep publishes through the real one-use retention reader too. Its
-- already-failed native return uses the original strict proof without a view,
-- even after the producer closes and the independent tail becomes current.
for _, client in ipairs({false, true}) do
    for _, change in ipairs({'normal', 'closed', 'stale-item', 'stale-endpoint', 'reject', 'error'}) do
        local s = returnExecutionFixture(client)
        local action, guard = s.pendingReturn, s.executionGuard
        s.queue.current, s.queue.queue = action, {action, s.tail}
        assert(s.settlement.prepareReturnExecution(action, guard))
        s.settlement.started(action)
        action.action = {isStarted = function() return false end}; s.stack = false
        assert(s.settlement.rejectReturnExecution(action, 'admission', guard))
        if change == 'closed' then s.settlement.close(s.scope) end
        s.queue.current, s.queue.queue = s.tail, {s.tail}
        local id = s.settlement.blockedReturns(s.player)[1].id
        local oldIntent, retained = PZSurvivorToolkit.ActionQueueTidyIntent, nil
        PZSurvivorToolkit.ActionQueueTidyIntent = {keepReturn = function(actual, capability)
            assert(actual == action and not s.settlement.returnRetention({}, actual)
                and not s.settlement.returnRetention(capability, s.tail))
            if change == 'stale-item' then s.root.items[181] = s.item(181, s.root)
            elseif change == 'stale-endpoint' then actual.destContainer = {} end
            retained = s.settlement.returnRetention(capability, actual)
            if change == 'stale-item' or change == 'stale-endpoint' then assert(not retained); return false end
            assert(retained and retained.item == actual.item and retained.requestedItem == nil
                and retained.character == s.player and retained.queue == s.queue
                and retained.source == s.root and retained.destination == s.source)
            assert(not s.settlement.returnRetention(capability, actual), 'footer retention DTO must be one-use')
            if change == 'error' then error('footer publication unavailable') end
            return change ~= 'reject'
        end}
        local kept = s.settlement.keepReturn(s.player, id)
        local success = change == 'normal' or change == 'closed'
        assert(kept == success, change .. ': failed-return strict publication changed')
        assert(s.settlement.blockedReturnInfo(s.player).count == (success and 0 or 1)
            and s.settlement.operationState(action).borrowings[1].state == (success and 'waived' or 'active')
            and s.queue.current == s.tail and s.counts() == 0,
            change .. ': footer publication lost rollback/debt or constructed native work')
        PZSurvivorToolkit.ActionQueueTidyIntent = oldIntent
    end
end
print('Failed-return footer Keep: real strict one-use DTO, closed producer, post-native tail and rejected publication passed.')
for _,client in ipairs({false,true})do
    local s=returnExecutionFixture(client);local action=s.pendingReturn;local guard=s.executionGuard
    assert(s.settlement.returnExecutionSupported(action,guard),'earned pending return lacks execution descriptor')
    assert(not s.settlement.prepareReturnExecution(action,guard),'preview/pending membership cannot start an episode')
    s.queue.current,s.queue.queue=action,{action,s.tail}
    assert(s.settlement.prepareReturnExecution(action,guard),'current earned return must bind before allocation')
    assert(s.requests.pending[s.player] == action, 'confirmed entry did not publish its staged request watch')
    action.toolkitNativeRequest = {phase='submitted',transaction=71,sourceExact=true}
    assert(not s.settlement.nativeRequestState(action), 'public flags fabricated a native request observation')
    assert(not s.settlement.prepareReturnExecution(action,guard),'one episode cannot bind twice')
    s.settlement.started(action)
    action.action={isStarted=function()return false end};s.stack=false
    assert(s.settlement.rejectReturnExecution(action,'admission',guard),'never-started refusal must isolate exact return')
    assert(s.requests.pending[s.player] == nil, 'a known native refusal retained the request watch')
    assert(not s.settlement.rejectReturnExecution(action,'admission',guard),'rejection must publish at most one debt')
    local info=s.settlement.blockedReturnInfo(s.player);local debts=s.settlement.blockedReturns(s.player)
    assert(info.count==1 and #debts==1 and debts[1].itemId==181 and debts[1].reason=='admission')
    debts[1].itemId=999
    assert(s.settlement.blockedReturns(s.player)[1].itemId==181,'UI copies must not mutate proof')
    assert(s.settlement.completionState(s.queue,action)=='ready','known refusal must not stall independent work')
    assert(s.settlement.keepReturn(s.player,info and s.settlement.blockedReturns(s.player)[1].id))
    assert(s.settlement.blockedReturnInfo(s.player).count==0 and s.root.items[181]==action.item
        and s.queue.queue[2]==s.tail and s.counts()==0,'keeping debt must not transfer, rebuild or drop independent work')
end
for _,state in ipairs({'rejected','absent','completed','unresolved','duplicated-effect'})do
    local s=returnExecutionFixture(true);local action=s.pendingReturn;local guard=s.executionGuard
    s.queue.current,s.queue.queue=action,{action,s.tail}
    assert(s.settlement.prepareReturnExecution(action,guard))
    action.action={isStarted=function()return true end};action.started=true;action.transactionId=71
    s.transaction.byId[71]={done=state=='absent'or state=='completed',rejected=state=='absent'or state=='rejected'or state=='duplicated-effect'}
    if state=='duplicated-effect'then s.source.items[181]={container=s.source,getContainer=function(self)return self.container end}end
    local rejected=s.settlement.rejectReturnExecution(action,'server',guard)
    assert(rejected==(state=='rejected'),state..': only positive rejection with no observed effects may isolate')
    local info=s.settlement.blockedReturnInfo(s.player)
    assert((info and info.count or 0)==(rejected and 1 or 0))
    if rejected then assert(s.settlement.completionState(s.queue,action)=='ready')end
end
for _,moved in ipairs({false,true})do
    local s=returnExecutionFixture(false);local action=s.pendingReturn;local guard=s.executionGuard
    s.queue.current,s.queue.queue=action,{action,s.tail};assert(s.settlement.prepareReturnExecution(action,guard))
    action.action={isStarted=function()return true end};action.started=true
    assert(s.settlement.beginPlannedReturn(action,guard))
    if moved then s.root.items[181],s.source.items[181],action.item.container=nil,action.item,s.source end
    action.queueList={};action.started=false
    assert(s.settlement.finishPlannedReturn(action,true));assert(s.requests.pending[s.player] == nil);s.stack=false
    assert(s.settlement.rejectReturnExecution(action,'unmoved',guard)==not moved)
    assert(s.settlement.completionState(s.queue,action)=='ready')
    if moved then assert(not s.settlement.blockedReturnInfo(s.player),'confirmed native return created a debt')end
end
for _,changed in ipairs({'native-started','transaction','still-stacked','generation','source','consumed','dependent-tail'})do
    local s=returnExecutionFixture(false);local action=s.pendingReturn;local guard=s.executionGuard
    s.queue.current,s.queue.queue=action,{action,s.tail};assert(s.settlement.prepareReturnExecution(action,guard))
    action.action={isStarted=function()return changed=='native-started'end};s.stack=false
    if changed=='transaction'then action.transactionId=5
    elseif changed=='still-stacked'then s.stack=true
    elseif changed=='generation'then s.queue.toolkitOperationGeneration=1
    elseif changed=='source'then action.srcContainer={}
    elseif changed=='consumed'then action.item.consumed=true
    elseif changed=='dependent-tail'then s.unsafeTail=true end
    assert(not s.settlement.rejectReturnExecution(action,'admission',guard),changed..': unsafe admission cannot create a debt')
end
-- Cancelling the reader creates a required native cleanup step, but its
-- original exact optional-return intent must survive that scheduling boundary.
for _,client in ipairs({false,true})do
    local s=returnExecutionFixture(client);local old=s.pendingReturn;local guard=s.executionGuard
    PZSurvivorToolkit.ActionQueuePolicy.editUnchanged=function()return true end
    PZSurvivorToolkit.ActionQueueExecution.admitEditMember=function(action)
        return s.settlement.authorizeReturnRetention(action,guard)
    end
    local request={action=s.current,token=s.token}
    assert(s.settlement.admitCancellation(s.queue,request,{allowed=true,first=1,last=2,snapshot={}}))
    s.queue.toolkitGroupCancel=request;s.token.toolkitCancelled=true
    assert(s.settlement.finish(s.queue,request,s.discard))
    local returning=s.queue.queue[2]
    assert(returning~=old and returning.Type=='ISInventoryTransferAction','fixture must use the scheduled native cleanup')
    s.queue.toolkitGroupCancel=nil;s.queue.current,s.queue.queue=returning,{returning,s.tail}
    s.pendingReturn=returning;returning.queueList={{items={returning.item}}};returning.transactionId=0;returning.started=false
    assert(s.settlement.returnExecutionSupported(returning,guard),'scheduled optional return lost its isolation contract')
    assert(s.settlement.prepareReturnExecution(returning,guard),'scheduled optional return cannot bind')
    returning.action={isStarted=function()return false end};s.stack=false
    assert(s.settlement.rejectReturnExecution(returning,'admission',guard),'scheduled cleanup failure cancelled independent work')
    assert(s.settlement.completionState(s.queue,returning)=='ready')
    local failure=s.settlement.blockedReturns(s.player)[1]
    assert(failure and s.settlement.keepReturn(s.player,failure.id),'scheduled debt cannot retain the exact item')
    assert(s.root.items[181]==returning.item and s.queue.queue[2]==s.tail)
end
-- Reset revokes execution rights, while a historical notice can be explicitly
-- forgotten without looking up or mutating any current item/borrow state.
do
    local s=returnExecutionFixture(false);local action=s.pendingReturn;local guard=s.executionGuard
    s.queue.current,s.queue.queue=action,{action,s.tail};assert(s.settlement.prepareReturnExecution(action,guard))
    action.action={isStarted=function()return false end};s.stack=false
    assert(s.settlement.rejectReturnExecution(action,'admission',guard))
    local failure=s.settlement.blockedReturns(s.player)[1]
    s.settlement.resetReturnFailures(s.queue)
    s.root.getItemById=function()error('forgetting history must not inspect inventory')end
    assert(s.settlement.keepReturn(s.player,failure.id))
    assert(s.settlement.blockedReturnInfo(s.player).count==0)
end
print('Shared return execution: earned-only binding, native admission/rejection/no-effect outcomes, private debts and no replay passed.')

-- A private failed episode fences only the same source-reviewed idle return.
-- It is not Keep, a transferable descriptor or permission to replay the item.
local function blockedRestorationFixture(carried)
    local s=returnExecutionFixture(false,false,carried);local action=s.pendingReturn
    if not carried then s.source.getContainingItem=function()end end
    s.player.hasTimedActions=function()return false end
    s.queue.current,s.queue.queue=action,{action,s.tail}
    assert(s.settlement.prepareReturnExecution(action,s.executionGuard))
    action.action={isStarted=function()return false end};s.stack=false
    assert(s.settlement.rejectReturnExecution(action,'admission',s.executionGuard))
    s.queue.current,s.queue.queue=nil,{}
    ISInventoryTransferAction={Type='ISInventoryTransferAction'};ISInventoryTransferAction.__index=ISInventoryTransferAction
    s.restoring=setmetatable({Type='ISInventoryTransferAction',character=s.player,item=action.item,
        srcContainer=s.root,destContainer=s.source,queueList={{items={action.item}}}},ISInventoryTransferAction)
    return s
end
for _,carried in ipairs({false,true})do
    local s=blockedRestorationFixture(carried)
    assert(s.settlement.returnRestorationBlocked(s.restoring))
    assert(s.settlement.returnRestorationBlocked(s.restoring),'fence must remain stable while a choice is pending')
    assert(s.settlement.operationState(s.pendingReturn).borrowings[1].state=='active'
        and s.settlement.blockedReturns(s.player)[1].state=='blocked'and s.counts()==0,
        'suppression must not waive, transfer or publish Keep')
    local id=s.settlement.blockedReturns(s.player)[1].id
    assert(s.settlement.keepReturn(s.player,id))
    assert(not s.settlement.returnRestorationBlocked(s.restoring),'committed Keep must consume the debt fence')
end
for _,change in ipairs({'generation','queue','item','destination','native','complete','stop','guard','consumed','started','batched','reset','dead','owner','ancestry-cycle'})do
    local s=blockedRestorationFixture(true);local action=s.restoring
    if change=='generation'then s.queue.toolkitOperationGeneration=1
    elseif change=='queue'then ISTimedActionQueue.queues[s.player]={character=s.player,queue={}}
    elseif change=='item'then action.item=s.item(action.item:getID(),s.root);action.queueList[1].items[1]=action.item
    elseif change=='destination'then action.destContainer={}
    elseif change=='native'then s.pendingReturn.action={}
    elseif change=='complete'then s.pendingReturn.onCompleteFunc=function()end
    elseif change=='stop'then s.pendingReturn.stop=function()end
    elseif change=='guard'then s.pendingReturn.toolkitTransferGuard={}
    elseif change=='consumed'then action.item.consumed=true
    elseif change=='started'then action.action={}
    elseif change=='batched'then action.queueList[1].items[2]=s.item(902,s.root)
    elseif change=='reset'then s.settlement.resetReturnFailures(s.queue)
    elseif change=='dead'then s.player.dead=true
    elseif change=='owner'then s.root.items[901]=s.item(901,s.root)
    elseif change=='ancestry-cycle'then s.sourceOwner.container=s.source end
    assert(not s.settlement.returnRestorationBlocked(action),change..': changed restoration borrowed the fence')
end
print('Blocked return fence: exact native episode/item/endpoints/owner, idle scope, no waiver and reset/death denial passed.')

-- Editor off revokes only optional failure notice authority. Re-enable exposes
-- Forget, which must not read the item or publish an old Keep intent.
do
    local s=blockedRestorationFixture(false)
    local notice=assert(s.settlement.blockedReturns(s.player)[1])
    PZSurvivorToolkit.ActionQueueOperations.invalidateQueue=function(queue)
        queue.toolkitOperationGeneration=(queue.toolkitOperationGeneration or 0)+1
    end
    s.player.queueEnabled=false;s.settlement.invalidateEditor(s.queue)
    assert(s.settlement.blockedReturns(s.player)[1].state=='revoked')
    s.player.queueEnabled=true
    s.root.getItemById=function()error('Forget after editor toggle must not inspect old inventory')end
    PZSurvivorToolkit.ActionQueueTidyIntent={keepReturn=function()error('Forget must not publish old Keep intent')end}
    assert(s.settlement.keepReturn(s.player,notice.id))
    assert(s.settlement.blockedReturnInfo(s.player).count==0)
end
print('Editor invalidation revokes failed-return rights; re-enabled Forget has no item lookup or waiver.')

-- The hot hint must ignore history/off/stale contexts without walking debt or
-- inventory, while the UI continues to expose the same historical notices.
for _,mode in ipairs({'active','off','generation','queue','revoked','kept'})do
    local s=blockedRestorationFixture(false)
    local before=s.settlement.blockedReturnInfo(s.player)
    local id=s.settlement.blockedReturns(s.player)[1].id
    if mode=='off'then s.player.queueEnabled=false
    elseif mode=='generation'then s.queue.toolkitOperationGeneration=1
    elseif mode=='queue'then ISTimedActionQueue.queues[s.player]={character=s.player,queue={}}
    elseif mode=='revoked'then s.settlement.resetReturnFailures(s.queue)
    elseif mode=='kept'then assert(s.settlement.keepReturn(s.player,id))end
    local info=s.settlement.blockedReturnInfo(s.player)
    assert(info.count==(mode=='kept'and 0 or before.count),'active hint must not alter UI history count')
    s.player.getInventory=function()error('active hint must not read inventory')end
    local original=ipairs;ipairs=function()error('active hint must not traverse debt')end
    local ok,present=pcall(s.settlement.hasActiveBlockedReturn,s.player)
    ipairs=original
    assert(ok and present==(mode=='active'),mode..': wrong O(1) blocked return hint')
    assert(s.settlement.blockedReturnInfo(s.player).revision==info.revision,'read-only hint changed UI revision')
end
print('Active failure hint: O(1), current queue/generation only, no historical/off scan or inventory lookup.')

-- A rejected pickup cannot erase earlier earned/preparation work merely because
-- those actions already left the shrinking native queue.
for _,scenario in ipairs({'fresh','missing-unstarted','earlier-mutation','earlier-walk','earlier-approach','foreign-command','wrong-approach-source','earned','required','foreign-member','started-member'})do
 local s=setup(true);local settlement=s.settlement
 s.queue.indexOf=function(self,action)for i,v in ipairs(self.queue)do if v==action then return i end end;return -1 end
 PZSurvivorToolkit.ActionQueuePolicy.matchesNative=function()return true end
 local command=scenario=='earlier-approach'or scenario=='foreign-command'or scenario=='wrong-approach-source'
 local prior={character=s.player,toolkitQueueOperation=s.token,Type=command and'ISQueueActionsAction'or scenario=='earlier-walk'and'ISWalkToTimedAction'or'ISEquipWeaponAction'}
 s.current.srcContainer=s.source
 if command then
  PZSurvivorToolkit.ActionQueueApproach={isContainer=assert(loadstring('return function(action,container,actor)return action.approach==true and container==action.container and actor==action.character end','@/fixture/ActionQueueApproach.lua'))()}
  prior.approach=scenario~='foreign-command';prior.container=scenario=='wrong-approach-source'and{}or s.source
 end
 if scenario=='earlier-mutation'or scenario=='earlier-walk'or command then settlement.started(prior)end
 if scenario=='missing-unstarted'then settlement.track(prior,'body')end
 local handle=settlement.track(s.current,'prepare');settlement.started(s.current)
 local child={character=s.player,toolkitQueueOperation=s.token}
 settlement.track(child,'body');s.queue.queue={s.current,child}
 if scenario=='earned'then
  local receipt=settlement.captureEffect(s.current)
  -- The SP native effect seam is exercised independently elsewhere; attach an
  -- actual admitted Started receipt here to reject pre-existing effect evidence.
  s.current.toolkitNativeTransaction,s.current.toolkitNativeKind=90,'Test'
  s.receipt(s.current,'started');receipt=settlement.captureEffect(s.current)
  assert(settlement.bindEffect(handle,receipt))
 elseif scenario=='required'then
  local cleanup={character=s.player,toolkitQueueOperation=s.token,Type='ISUnequipAction'}
  settlement.cleanup(cleanup,handle)
  settlement.started(cleanup) -- Any started cleanup is already outside untouched ownership.
 elseif scenario=='foreign-member'then child.toolkitQueueOperation={}
 elseif scenario=='started-member'then settlement.started(child)end
 local expected=scenario=='fresh'or scenario=='earlier-walk'or scenario=='earlier-approach'
 assert(settlement.rejectedPickupUntouched(s.current,{child})==expected,scenario..': private rejected-pickup ownership differs')
end
print('Rejected pickup private ownership: fresh scope only, native completed walk retained, earlier mutation/receipt/cleanup/foreign or started descendants denied.')

-- Fresh edit cleanup reads the native-earned private history without polling it
-- or turning an observation into a constructor, provider call or edit permission.
local function editCleanupFixture(client, carried, unearned)
    local s = pendingReturnFixture(client, unearned, carried)
    s.current.item = s.members[1]
    local function tagged(source, file)
        return assert(loadstring(source, '@fixture/' .. file))()
    end
    PZSurvivorToolkit.ActionQueuePolicy.isCarriedContainer = tagged([[return function(container)
        return container.carried == true
    end]], 'ActionQueuePolicy.lua')
    PZSurvivorToolkit.ActionQueueItemEditAdapters = {worldContainer = tagged([[return function(container)
        return container.reachable and {container} or nil
    end]], 'ActionQueueItemEditAdapters.lua')}
    if carried then s.source.carried = true end
    for key, value in pairs(s.token) do
        if type(key) == 'table' and type(value) == 'function' then
            local record = value(s.token)
            if record and record.borrowings then s.record = record; break end
        end
    end
    s.candidate = assert(s.record and s.record.borrowings[1].candidate)
    s.observe = function()
        local result, private = s.settlement.observeEditCleanup(s.queue, s.current)
        assert(private == nil, 'public observation leaked its private return')
        return result
    end
    return s
end
local function cleanupDisposition(s, expected)
    local result = s.observe()
    assert(result.status == 'observed' and result.fresh == true, 'fresh cleanup observation unavailable')
    assert(result.borrowings[1].disposition == expected, expected .. ': unexpected borrowing disposition')
    return result
end
for _, client in ipairs({false, true}) do
    for _, carried in ipairs({false, true}) do
        local s = editCleanupFixture(client, carried)
        local calls, nativeReads = 0, s.transaction.calls
        local function forbidden() calls = calls + 1; error('fresh observation crossed execution boundary') end
        ISInventoryTransferUtil.newInventoryTransferAction = forbidden
        ISInventoryPaneContextMenu.getContainers = forbidden
        PZSurvivorToolkit.Settings.actionQueue = forbidden
        PZSurvivorToolkit.ActionQueuePolicy.inspect = forbidden
        s.settlement.returnState, s.settlement.poll = forbidden, forbidden
        isItemTransactionDone, isItemTransactionRejected, getTimestampMs = forbidden, forbidden, forbidden
        local phase, state, stepState = s.record.phase, s.candidate.phase, s.candidate.step.state
        local first, second = cleanupDisposition(s, 'synthesize-return'), cleanupDisposition(s, 'synthesize-return')
        local value = first.borrowings[1]
        assert(value.id == 181 and value.fullType == 'Base.Test' and value.item == s.members[1]
            and value.source == s.root and value.destination == s.source and not first.legacyHints)
        assert(first ~= second and first.steps ~= second.steps and value ~= second.borrowings[1])
        assert(first.allowed == nil and first.capacity == nil and first.record == nil and first.scope == nil)
        assert(value.scope == nil and value.candidate == nil and value.step == nil and value.proof == nil and value.handle == nil)
        value.item, value.disposition, value.sourceOwner = {}, 'settled', {}
        assert(s.candidate.phase == state and s.record.phase == phase and s.candidate.step.state == stepState
            and s.pendingReturn.item == s.members[1] and s.queue.queue[2] == s.pendingReturn
            and s.queue.queue[3] == s.tail and s.counts() == 0 and s.transaction.calls == nativeReads and calls == 0)
        local metadata, leaked = s.settlement.editLedger(s.queue, s.current)
        assert(metadata.status == 'observed' and metadata.fresh == nil and leaked == nil
            and metadata.borrowings[1].disposition == nil and metadata.legacyHints,
            'metadata-only public API acquired fresh semantics or leaked its private record')
    end
end
for _, mode in ipairs({'unearned', 'shared-item', 'unknown-input', 'equipment-input', 'conflicting-pickup',
    'closed', 'wrong-generation', 'wrong-actor', 'missing-owner-task', 'returning', 'planned', 'ambiguous',
    'unavailable', 'missing', 'consumed', 'nested', 'type', 'duplicate', 'unreachable', 'removed-source',
    'foreign-carried', 'foreign-world', 'missing-native'}) do
    local s = editCleanupFixture(true, false, mode == 'unearned')
    if mode == 'shared-item' then s.settlement.remember(s.scope, {character = s.player, toolkitQueueOperation = {}}, {items = {[181] = true}})
    elseif mode == 'unknown-input' then s.settlement.remember(s.scope, {character = s.player, toolkitQueueOperation = {}}, {knownInputs = false})
    elseif mode == 'equipment-input' then
        s.scope.equipmentItems[181] = true
        s.settlement.remember(s.scope, {character = s.player, toolkitQueueOperation = {}}, {items = {}, equipment = s.player})
    elseif mode == 'conflicting-pickup' then s.scope.tasks[s.token].pickups[181].container = {}
    elseif mode == 'closed' then s.settlement.close(s.scope)
    elseif mode == 'wrong-generation' then s.scope.generation = 1
    elseif mode == 'wrong-actor' then s.scope.character = {}
    elseif mode == 'missing-owner-task' then s.scope.tasks[s.token] = nil
    elseif mode == 'returning' then s.candidate.returning = {}
    elseif mode == 'planned' then s.candidate.plannedReturn = s.pendingReturn
    elseif mode == 'ambiguous' then s.candidate.ambiguous = true
    elseif mode == 'unavailable' then s.candidate.phase = 'unavailable'
    elseif mode == 'missing' then s.root.items[181] = nil
    elseif mode == 'consumed' then s.members[1].consumed = true
    elseif mode == 'nested' then s.members[1].container = {}
    elseif mode == 'type' then s.members[1].fullType = 'Base.Other'
    elseif mode == 'duplicate' then s.source.items[181] = s.item(181, s.source)
    elseif mode == 'unreachable' then s.source.reachable = false
    elseif mode == 'removed-source' then s.source.exists = false
    elseif mode == 'foreign-carried' then
        PZSurvivorToolkit.ActionQueuePolicy.isCarriedContainer = function() error('foreign carried checker executed') end
        PZSurvivorToolkit.ActionQueueItemEditAdapters.worldContainer = nil
    elseif mode == 'foreign-world' then
        PZSurvivorToolkit.ActionQueueItemEditAdapters.worldContainer = function() error('foreign world checker executed') end
    elseif mode == 'missing-native' then s.current.action = nil end
    local result = s.observe()
    assert(result.status == 'unhandled' or result.borrowings[1].disposition == 'unresolved', mode .. ': unproved loan became a synthetic return')
    assert(s.counts() == 0 and s.queue.queue[2] == s.pendingReturn, mode .. ': observation constructed or reordered native work')
end
-- Historical receipts cover old enqueue hints in every state. Only a receipt's
-- own irreversible settled phase can say no new cleanup remains.
for _, state in ipairs({'prepare', 'active', 'unavailable', 'completed', 'waived'}) do
    local s = editCleanupFixture(false)
    s.candidate.phase = state
    local result = cleanupDisposition(s, (state == 'completed' or state == 'waived') and 'settled'
        or state == 'active' and 'synthesize-return' or 'unresolved')
    assert(not result.legacyHints, state .. ': private history did not fence old enqueue hints')
    s.token.toolkitPickups[s.item(991, nil)] = s.source
    assert(s.observe().legacyHints, 'uncovered enqueue hint disappeared')
end
-- Host can replace both a received item and its carried bag/container replica;
-- the captured exact owner must still be carried, and the native pending action
-- keeps its original object until a separate source-reviewed commit.
for _, client in ipairs({false, true}) do
    local s = editCleanupFixture(client, true)
    local oldItem, oldOwner = s.members[1], s.sourceOwner
    local liveItem, liveOwner = s.item(181, s.root), s.item(901, s.root)
    liveOwner.class = 'InventoryContainer'
    local destination = {items = {}, carried = true, isExistYet = function() return true end}
    destination.getItemById = function(self, id) return self.items[id] end
    liveOwner.getInventory = function() return destination end
    s.root.items[181], oldItem.container = liveItem, nil
    s.root.items[901], oldOwner.container = liveOwner, nil
    local value = cleanupDisposition(s, 'synthesize-return').borrowings[1]
    assert(value.item == liveItem and value.destination == destination and s.pendingReturn.item == oldItem)
    liveOwner.container = nil
    cleanupDisposition(s, 'unresolved')
    liveOwner.container, liveOwner.fullType = s.root, 'Base.Other'
    cleanupDisposition(s, 'unresolved')
end
for _, mode in ipairs({'current', 'native', 'list', 'tail', 'generation', 'token', 'scope', 'shared', 'candidate',
    'step', 'provider', 'world-binding', 'carried-binding', 'root', 'owner', 'late-missing', 'late-consumed', 'late-duplicate'}) do
    local s = editCleanupFixture(true, mode == 'owner')
    local original = s.root.getItemById
    local fired = false
    s.root.getItemById = function(self, id)
        local item = original(self, id)
        if not fired then
            fired = true
            if mode == 'current' then s.queue.current = s.tail
            elseif mode == 'native' then s.current.action = {}
            elseif mode == 'list' then s.queue.queue = {s.current, s.pendingReturn, s.tail}
            elseif mode == 'tail' then s.queue.queue[3] = {}
            elseif mode == 'generation' then s.queue.toolkitOperationGeneration = 9
            elseif mode == 'token' then s.current.toolkitQueueOperation = {}
            elseif mode == 'scope' then s.scope.phase = 'retired'
            elseif mode == 'shared' then s.scope.tasks[{}] = {items = {[181] = true}, pickups = {}}
            elseif mode == 'candidate' then s.candidate.plannedReturn = s.pendingReturn
            elseif mode == 'step' then s.candidate.step.state = 'pending'
            elseif mode == 'provider' then s.settlement.register('reentrant', {retain = function() error('provider ran') end})
            elseif mode == 'world-binding' then PZSurvivorToolkit.ActionQueueItemEditAdapters.worldContainer = function() error('replacement ran') end
            elseif mode == 'carried-binding' then PZSurvivorToolkit.ActionQueuePolicy.isCarriedContainer = function() error('replacement ran') end
            elseif mode == 'root' then s.player.getInventory = function() return {} end
            elseif mode == 'owner' then s.sourceOwner.container = nil
            elseif mode == 'late-missing' then s.root.items[181] = nil
            elseif mode == 'late-consumed' then s.members[1].consumed = true
            elseif mode == 'late-duplicate' then s.source.items[181] = s.item(181, s.source) end
        end
        return item
    end
    local result = s.observe()
    assert(result.status == 'unhandled' or result.borrowings[1].disposition == 'unresolved', mode .. ': getter reentry escaped freshness')
end
-- Native getters at the last read still cannot mutate closed bindings unnoticed.
for _, mode in ipairs({'list', 'scope', 'sharing', 'candidate', 'owner', 'duplicate', 'death', 'actor-slot', 'source-actor'}) do
    local s = editCleanupFixture(false, mode == 'owner')
    local item = s.members[1]
    item.getIsCraftingConsumed = function()
        if mode == 'list' then s.queue.queue = {s.current, s.pendingReturn, s.tail}
        elseif mode == 'scope' then s.scope.phase = 'retired'
        elseif mode == 'sharing' then s.scope.tasks[{}] = {items = {[181] = true}, pickups = {}}
        elseif mode == 'candidate' then s.candidate.phase = 'waived'
        elseif mode == 'owner' then s.sourceOwner.container = nil
        elseif mode == 'duplicate' then s.source.items[181] = s.item(181, s.source)
        elseif mode == 'death' then s.player.dead = true
        elseif mode == 'actor-slot' then getSpecificPlayer = function() return {} end
        elseif mode == 'source-actor' then s.pickup.character = {} end
        return false
    end
    local result = s.observe()
    assert(result.status == 'unhandled' or result.borrowings[1].disposition == 'unresolved', mode .. ': final getter escaped freshness')
end
for _, terminal in ipairs({'returned', 'waived'}) do
    local s = editCleanupFixture(true)
    if terminal == 'returned' then
        s.makeReturn(); s.completeReturn()
        s.queue.current, s.queue.queue = s.current, {s.current, s.pendingReturn, s.tail}
    else
        local waiver = assert(s.settlement.pendingReturnWaiver(s.pendingReturn, s.returnGuard))
        assert(s.settlement.waivePendingReturn(waiver, s.pendingReturn, s.returnGuard))
    end
    local result = cleanupDisposition(s, 'settled')
    assert(not result.legacyHints and result.borrowings[1].item == nil,
        terminal .. ': a terminal native-earned episode acquired a new synthetic return')
end
do
    local s = editCleanupFixture(false)
    s.settlement.register('legacy', {retain = function() error('observation called legacy provider') end,
        ownsPickup = function() error('observation called legacy provider ownership') end})
    local result = cleanupDisposition(s, 'synthesize-return')
    assert(result.providersPresent, 'unknown provider disposition must remain visible to the reducer')
end
for _, mode in ipairs({'queue', 'borrowings', 'combined', 'tasks'}) do
    local s = editCleanupFixture(false)
    if mode == 'queue' then for _ = 4, 33 do s.queue.queue[#s.queue.queue + 1] = {} end
    elseif mode == 'borrowings' then
        for index = 2, 33 do s.record.borrowings[index] = s.record.borrowings[1] end
    elseif mode == 'combined' then
        for _ = 4, 32 do s.settlement.track(s.action(), 'body') end
        s.record.steps[3].prerequisites = {}
        for index = 1, 40 do s.record.steps[3].prerequisites[index] = s.record.steps[1] end
        assert(s.settlement.editLedger(s.queue, s.current).status == 'observed',
            'combined cutoff fixture must remain below each standalone metadata bound')
    else
        for _ = 1, 129 do s.scope.tasks[{}] = {items = {}, pickups = {}} end
    end
    local result = s.observe()
    assert(result.status == 'unhandled' and not result.borrowings and not result.steps and not result.fresh,
        mode .. ': cutoff exposed a partial fresh ledger')
end
do
    local s = editCleanupFixture(false)
    local value = s.item(182, s.source)
    s.source.items[182] = value
    local pickup = {Type = 'ISInventoryTransferAction', character = s.player, toolkitQueueOperation = s.token,
        item = value, srcContainer = s.source, destContainer = s.root, action = {}, queueList = {{items = {value}}}, transactionId = 22}
    s.settlement.remember(s.scope, pickup, {knownInputs = true, items = {[182] = true}})
    assert(s.settlement.preparePickup(s.scope, pickup))
    s.queue.current, s.queue.queue = pickup, {pickup, s.tail}
    assert(s.settlement.beginPickup(s.scope, pickup, s.guard))
    value.container, s.source.items[182], s.root.items[182] = s.root, nil, value
    pickup.queueList, pickup.transactionId = {}, 0
    assert(s.settlement.finishPickup(s.scope, pickup, true))
    s.settlement.poll(s.scope)
    s.queue.current, s.queue.queue = s.current, {s.current, s.pendingReturn, s.tail}
    local result = s.observe()
    assert(result.status == 'observed' and #result.borrowings == 2
        and result.borrowings[1].disposition == 'unresolved' and result.borrowings[2].disposition == 'unresolved',
        'multiple outstanding earned loans require a wider fresh dependency contract')
end
do
    local s = editCleanupFixture(false)
    local equalityCalls = 0
    local equality = {__eq = function()
        equalityCalls = equalityCalls + 1
        return true
    end}
    local originalClass, replacementClass = setmetatable({}, equality), setmetatable({}, equality)
    setmetatable(s.current, originalClass)
    local item, getContainer = s.members[1], s.members[1].getContainer
    item.getContainer = function(self)
        setmetatable(s.current, replacementClass)
        return getContainer(self)
    end
    local result = s.observe()
    assert(result.status == 'unhandled' and equalityCalls == 0,
        'fresh final watch must compare class identities without invoking an equality callback')
end
for _, duplicateRead in ipairs({1, 2}) do
    local s = editCleanupFixture(false)
    local nestedContainer = {}
    local nestedDuplicate = s.item(181, nestedContainer)
    local reads = 0
    s.source.getItemById = function(_, id)
        assert(id == 181)
        reads = reads + 1
        if reads == duplicateRead then return nestedDuplicate end
    end
    cleanupDisposition(s, 'unresolved')
    assert(reads == duplicateRead and s.counts() == 0,
        'either recursive endpoint lookup must reject a same-ID duplicate nested below the destination')
end
print('Fresh edit cleanup: earned native history, exact endpoints, covered hints, replicas, bounded work and mutation-free freshness passed.')


-- Composition seam: the Kotlin checks establish the physical DTO/no-callback
-- contract; these checks establish ordering and private/source freshness here.
local function jointReturnFixture()
    local s = editCleanupFixture(false)
    local binder = assert(loadstring([[return function(action, current)
        assert(action == JointReturnCase.pendingReturn and current == JointReturnCase.current)
        JointReturnCase.events[#JointReturnCase.events + 1] = 'binding'
        if JointReturnCase.bind then JointReturnCase.bind() end
        return function()
            JointReturnCase.events[#JointReturnCase.events + 1] = 'lease'
            return action.item == JointReturnCase.members[1] and action.transactionId == nil
        end
    end]], '@fixture/ActionQueueItemEditAdapters.lua'))()
    JointReturnCase = s
    s.events = {}
    PZSurvivorToolkit.ActionQueueItemEditAdapters.deferredTransferBinding = binder
    toolkitLeafTransferFacts = function(actor, item, source, destination, id, fullType)
        s.events[#s.events + 1] = 'native'
        assert(actor == s.player and item == s.members[1] and source == s.root and destination == s.source)
        if s.native then s.native() end
        if s.reject then return end
        return {schema = 2, item = item, source = source, destination = destination,
            location = source, id = id, fullType = fullType}
    end
    return s
end
do
    local s = jointReturnFixture()
    local metadata = getFilenameOfClosure
    local armed = false
    getFilenameOfClosure = function(callback)
        assert(not armed, 'metadata after final native facts')
        return metadata(callback)
    end
    s.native = function()
        armed = true
        local function forbidden() error('getter after final native facts') end
        s.player.isDead, s.player.getInventory, s.player.getPlayerNum = forbidden, forbidden, forbidden
        s.root.getItemById, s.source.getItemById, getSpecificPlayer = forbidden, forbidden, forbidden
        s.members[1].getID, s.members[1].getFullType, s.members[1].getContainer = forbidden, forbidden, forbidden
        ISInventoryTransferUtil.newInventoryTransferAction = forbidden
    end
    local result = cleanupDisposition(s, 'synthesize-return')
    assert(result.borrowings[1].effect == 'native-leaf-location')
    assert(table.concat(s.events, ',') == 'binding,native,lease', 'joint return boundary order changed')
    assert(s.counts() == 0 and s.queue.queue[2] == s.pendingReturn and s.queue.queue[3] == s.tail)
end
for _, mode in ipairs({'unsupported', 'source-missing', 'source-replaced', 'native-replaced', 'private-change', 'member-change', 'source-error'}) do
    local s = jointReturnFixture()
    if mode == 'unsupported' then s.reject = true
    elseif mode == 'source-missing' then PZSurvivorToolkit.ActionQueueItemEditAdapters.deferredTransferBinding = nil
    elseif mode == 'source-replaced' then s.bind = function()
        PZSurvivorToolkit.ActionQueueItemEditAdapters.deferredTransferBinding = function() error('replacement called') end
    end
    elseif mode == 'native-replaced' then s.bind = function() toolkitLeafTransferFacts = function() error('replacement called') end end
    elseif mode == 'private-change' then s.native = function() s.candidate.phase = 'waived' end
    elseif mode == 'member-change' then s.native = function() s.pendingReturn.item = {} end
    else s.bind = function() error('unsupported source lease') end end
    local result = s.observe()
    assert(result.status == 'unhandled' or result.borrowings[1].effect == nil, mode .. ': unsupported/stale facts compiled an effect')
    assert(s.counts() == 0, 'observation constructed a native return')
end
for _, mode in ipairs({'policy', 'adapters', 'toolkit'}) do
    local s = jointReturnFixture()
    local calls = 0
    local function forbidden() calls = calls + 1; error('late module lookup callback') end
    s.native = function()
        local owner, key = PZSurvivorToolkit.ActionQueuePolicy, 'isCarriedContainer'
        if mode == 'adapters' then owner, key = PZSurvivorToolkit.ActionQueueItemEditAdapters, 'deferredTransferBinding'
        elseif mode == 'toolkit' then owner, key = PZSurvivorToolkit, 'ActionQueueSettlement' end
        owner[key] = nil
        setmetatable(owner, {__index = forbidden})
    end
    local result = s.observe()
    assert(result.status == 'unhandled' and calls == 0, mode .. ': final freshness dispatched a removed own field')
end
print('Joint return composition: final native boundary, source lease, private reentry and conservative fallback passed.')

-- The native engine/queue seams are explicit doubles here; the private loan,
-- insertion capability, pending waiver and failure ledger are the real owner.
do
    local function source(code, name, state)
        return assert(loadstring('return function(s) '..code..' end', '@/fixture/'..name))()(state)
    end
    local function fixture(client)
        local s=setup(client);s.live=true;s.executable=true;s.beginAllowed=true;s.beginCalls=0
        s.root.isExistYet=function()return true end
        ISInventoryTransferAction={}
        s.value=s.item(181,s.source);s.source.items[181]=s.value
        s.pickup={Type='ISInventoryTransferAction',character=s.player,toolkitQueueOperation=s.token,
            item=s.value,srcContainer=s.source,destContainer=s.root,action={},transactionId=17,
            queueList={{items={s.value}}}}
        s.body={Type='ISWringClothing',character=s.player,toolkitQueueOperation=s.token,item=s.value}
        setmetatable(s.pickup,ISInventoryTransferAction)
        s.queue.current,s.queue.queue=s.pickup,{s.pickup,s.body,s.tail}
        s.queue.indexOf=function(self,action)for index,value in ipairs(self.queue)do if value==action then return index end end;return -1 end
        s.player.getCharacterActions=function()return {contains=function()return false end}end
        local listeners={}
        PZSurvivorToolkit.ActionQueueLifecycle={registerObserver=function(_,observer)s.observer=observer;return true end}
        PZSurvivorToolkit.ActionQueueTransfers={observeTransfers=function(callback,canObserve,events)
            listeners[#listeners+1]={events=events}
        end}
        PZSurvivorToolkit.ActionQueuePolicy.matchesNative=function()return true end
        PZSurvivorToolkit.ActionQueuePolicy.isOrdinaryTransfer=function()return true end
        PZSurvivorToolkit.ActionQueueExecution=source([[return {
            inspect=function()if s.executable then return {}end end,
            begin=function()s.beginCalls=s.beginCalls+1;if s.beginCallback then s.beginCallback()end;return s.beginAllowed end,
        }]],'ActionQueueExecution.lua',s)
        PZSurvivorToolkit.ActionQueueOperations.insertOptionalReturn=source([[return function(body,action,lease)
            if not lease()then return end
            if s.insertCallback then s.insertCallback(action)end
            if not lease()then return end
            table.insert(s.queue.queue,3,action);s.settlement.track(action,'body')
            if lease()then return action end
        end]],'ActionQueueOperations.lua',s)
        local constructor=ISInventoryTransferUtil.newInventoryTransferAction
        ISInventoryTransferUtil.newInventoryTransferAction=function(...)
            if s.constructorCallback then s.constructorCallback()end
            local action=constructor(...);action.transactionId=0;action.queueList={{items={action.item}}}
            return setmetatable(action,ISInventoryTransferAction)
        end
        local function event(name,...)
            for _,listener in ipairs(listeners)do if listener.events[name]then listener.events[name](s.pickup,...)end end
        end
        s.guard=function()return s.live end
        s.handle=assert(s.settlement.observePreparation(s.pickup,{guard=s.guard,
            capture=function()return {source=s.source}end,observed=function()return false end}))
        s.settlement.track(s.body,'body')
        s.lease=source([[return function(pickup,body,phase)
            if s.leaseCallback then s.leaseCallback(phase)end
            return s.live and pickup==s.pickup and body==s.body
        end]],'ActionQueueRestoration.lua',s)
        s.earn=function()
            s.settlement.started(s.pickup);s.observer.started(s.pickup);event('begin')
            s.source.items[181],s.root.items[181],s.value.container=nil,s.value,s.root
            s.pickup.queueList,s.pickup.transactionId={},0;event('finish',true)
            assert(s.settlement.completionState(s.queue,s.pickup)=='ready')
        end
        s.schedule=function()
            s.observer.settled(s.pickup)
            local action=s.queue.queue[3]
            return action and action.Type=='ISInventoryTransferAction'and action or nil
        end
        s.bodyDone=function()
            table.remove(s.queue.queue,1);s.queue.current=s.body;s.observer.settled(s.body)
        end
        return s
    end
    for _,client in ipairs({false,true})do
        local s=fixture(client)
        assert(s.settlement.planOptionalReturn(s.body,s.lease))
        assert(not s.settlement.planOptionalReturn(s.body,s.lease),'duplicate plan accepted')
        assert(s.counts()==0 and #s.queue.queue==3,'plan eagerly constructed or queued a return')
        s.earn();local returned=assert(s.schedule(),'earned pickup did not stage its optional return')
        s.observer.settled(s.pickup)
        assert(s.counts()==1 and s.queue.queue[2]==s.body and s.queue.queue[3]==returned and s.queue.queue[4]==s.tail)
        local state=s.settlement.operationState(s.body)
        assert(not s.settlement.requiredStep(returned)and not s.settlement.isCleanup(returned))
        for _,step in ipairs(state.steps)do assert(not step.plannedTransfer,'optional planning prebound execution authority')end
        table.remove(s.queue.queue,1);s.queue.current=s.body;s.body.action={}
        assert(s.settlement.canWaivePendingReturn(returned,s.guard),'generated return lost ordinary pending Keep')
        local waiver=assert(s.settlement.pendingReturnWaiver(returned,s.guard))
        assert(s.settlement.waivePendingReturn(waiver,returned,s.guard))
        assert(s.settlement.operationState(s.body).borrowings[1].state=='waived'and s.queue.current==s.body)
    end
    for _,change in ipairs({'guard','owner','body','source','shared','reset','constructor-reentry','insert-failure'})do
        local s=fixture(false);assert(s.settlement.planOptionalReturn(s.body,s.lease));s.earn()
        if change=='guard'then s.live=false
        elseif change=='owner'then s.body.toolkitQueueOperation={}
        elseif change=='body'then s.body.action={}
        elseif change=='source'then s.value.container=s.source;s.root.items[181]=nil
        elseif change=='shared'then
            local foreign={character=s.player,toolkitQueueOperation={}}
            -- Same-operation extra queued work is also outside the singleton slice.
            foreign.toolkitQueueOperation=s.token;table.insert(s.queue.queue,3,foreign)
        elseif change=='reset'then s.queue.toolkitOperationGeneration=1
        elseif change=='constructor-reentry'then s.constructorCallback=function()s.observer.settled(s.pickup)end
        else s.insertCallback=function()s.live=false end end
        local returned=s.schedule()
        assert(change=='constructor-reentry'and returned and s.counts()==1 or change~='constructor-reentry'and not returned,
            change..': invalid or repeated plan emitted native work')
    end
    do
        local s=fixture(false)
        local inspector=source([[return function()return {knownInputs=false}end]],'ActionQueueDefinitions.lua',s)
        assert(s.settlement.rememberPreparation(s.body,inspector))
        assert(not s.settlement.planOptionalReturn(s.body,s.lease),'known body claims erased an earlier unknown-input fence')
    end
    do
        local s=fixture(false);local nested
        s.leaseCallback=function(phase)
            if phase=='plan'and nested==nil then
                nested=false;nested=s.settlement.planOptionalReturn(s.body,s.lease)
            end
        end
        assert(s.settlement.planOptionalReturn(s.body,s.lease)and nested==false,'registration callback minted a second plan')
    end
    do
        local s=fixture(false);s.pickup.action=nil;assert(s.settlement.planOptionalReturn(s.body,s.lease))
        table.remove(s.queue.queue,2);table.remove(s.queue.queue,1);s.queue.current=s.tail
        s.token.toolkitCancelled=true
        s.settlement.discardUnstartedPickups(s.queue,s.token,{s.pickup,s.body})
        assert(s.settlement.operationState(s.body).optionalReturnState=='revoked',
            'removed unstarted group retained its optional plan without a queue reset')
        assert(not s.schedule(),'removed unearned group scheduled restoration')
    end
    do
        local s=fixture(false)
        assert(s.settlement.advanceOptionalReturns(s.queue,{}),'unused optional provider intercepted a native completion')
        assert(s.settlement.planOptionalReturn(s.body,s.lease));s.earn();assert(s.schedule())
        assert(s.settlement.advanceOptionalReturns(s.queue,{}),'unmanaged next body inherited a private return episode fence')
    end
    -- A failed staging lease is not a completed body. Keep its missing-return
    -- diagnostic private until the same body actually earns a terminal result.
    for _,completed in ipairs({true,false})do
        local s=fixture(false)
        assert(s.settlement.planOptionalReturn(s.body,s.lease));s.earn();s.live=false
        assert(not s.schedule()and s.counts()==0 and #s.settlement.blockedReturns(s.player)==0,
            'failed optional staging published a return debt before its body completed')
        table.remove(s.queue.queue,1);s.queue.current=s.body;s.body.action={}
        s.settlement.started(s.body)
        if completed then s.observer.settled(s.body)
        else s.settlement.resetReturnFailures(s.queue)end
        local debts=s.settlement.blockedReturns(s.player)
        if completed then
            assert(#debts==1 and debts[1].itemId==s.value:getID()and debts[1].reason=='producer'and debts[1].state=='blocked',
                'completed body lost its deferred real staging failure')
        else
            assert(#debts==0,'interrupted body converted an earlier staging failure into return debt')
        end
        assert(s.counts()==0 and s.queue.queue[2]==s.tail and s.value.container==s.root
            and s.root.items[s.value:getID()]==s.value and s.source.items[s.value:getID()]==nil,
            'deferred staging failure constructed native work or changed the paid pickup')
    end
    -- Queue.cancelQueue revokes the optional ledger before invalidating tokens
    -- and wiping its native queue. Model that external reset seam directly;
    -- the reset never sends an editor cancellation or a body completion.
    for _,outcome in ipairs({'completed','blocked','unfinished'})do
        local completed=outcome~='unfinished'
        local s=fixture(false)
        assert(s.settlement.planOptionalReturn(s.body,s.lease));s.earn()
        local returned=assert(s.schedule())
        table.remove(s.queue.queue,1);s.queue.current=s.body;s.body.action={}
        s.settlement.started(s.body)
        assert(#s.settlement.blockedReturns(s.player)==0 and s.value.container==s.root
            and returned.action==nil,'earned pickup invented a body completion or early return debt')
        local existing
        -- Completion earns a return even before any admission failure exists.
        if completed then s.observer.settled(s.body)end
        if outcome=='blocked'then
            -- Failed admission creates a real notice before the external reset.
            s.beginAllowed=false
            assert(s.settlement.advanceOptionalReturns(s.queue,s.body))
            table.remove(s.queue.queue,1);s.queue.current=returned
            local handled,allowed=s.settlement.beginOptionalReturn(returned)
            assert(handled and not allowed and s.settlement.holdsOptionalReturn(s.queue,returned))
            local debts=s.settlement.blockedReturns(s.player);existing=debts[1]
            assert(#debts==1 and existing.itemId==s.value:getID()and existing.state=='blocked'
                and existing.reason=='producer','completed body failed to retain its real refused-return debt')
        end
        s.settlement.resetReturnFailures(s.queue)
        s.queue.toolkitOperationGeneration=(s.queue.toolkitOperationGeneration or 0)+1
        s.token.toolkitCancelled=true;s.queue.queue={};s.queue.current=nil
        -- Repeated native clear/reset must neither mint nor duplicate history.
        s.settlement.resetReturnFailures(s.queue)
        local debts=s.settlement.blockedReturns(s.player)
        if completed then
            assert(#debts==1 and debts[1].itemId==s.value:getID()and debts[1].reason=='producer'and debts[1].state=='revoked'
                and(not existing or debts[1].id==existing.id),
                'external reset erased or duplicated the genuine completed-body return obligation')
        else
            assert(#debts==0,'external reset invented producer/revoked debt for an unfinished optional body')
        end
        assert(s.value.container==s.root and s.source.items[s.value:getID()]==nil
            and s.root.items[s.value:getID()]==s.value and returned.action==nil and s.counts()==1,
            'external reset moved, reconstructed or replayed the exact paid pickup/optional return')
    end
    for _,change in ipairs({'none','guard','shared-consumer','begin-failure','begin-reentry','reset','fields','copied'})do
        local s=fixture(false);assert(s.settlement.planOptionalReturn(s.body,s.lease));s.earn()
        local returned=assert(s.schedule());s.bodyDone()
        if change=='guard'then s.live=false
        elseif change=='shared-consumer'then s.executable=false
        elseif change=='begin-failure'then s.beginAllowed=false
        elseif change=='begin-reentry'then s.beginCallback=function()s.live=false end
        elseif change=='reset'then s.settlement.resetReturnFailures(s.queue);s.queue.toolkitOperationGeneration=1
        elseif change=='fields'then returned.character={};returned.toolkitQueueOperation={}
        elseif change=='copied'then
            local copy={};for key,value in pairs(returned)do copy[key]=value end;setmetatable(copy,ISInventoryTransferAction)
            s.queue.queue[2]=copy
            assert(not s.settlement.advanceOptionalReturns(s.queue,s.body),'copied seal acquired the original action capability')
            s.queue.queue[2]=returned
        end
        if change=='begin-failure'or change=='begin-reentry'then
            assert(s.settlement.advanceOptionalReturns(s.queue,s.body))
            table.remove(s.queue.queue,1);s.queue.current=returned
            local handled,allowed=s.settlement.beginOptionalReturn(returned)
            assert(handled and not allowed and s.settlement.holdsOptionalReturn(s.queue,returned),'failed begin fell through to native allocation')
            assert(not s.settlement.releaseHeldOptionalReturn(s.queue,returned),'unpaid held debt was silently retired')
            local debt=s.settlement.blockedReturns(s.player);assert(#debt==1)
            assert(s.settlement.keepReturn(s.player,debt[1].id),'held debt Keep unavailable')
            assert(s.settlement.releaseHeldOptionalReturn(s.queue,returned),'Keep did not release the exact held native-less request')
        else
            assert(s.settlement.advanceOptionalReturns(s.queue,s.body))
            if change=='none'or change=='copied'then
                assert(s.queue.queue[2]==returned)
                table.remove(s.queue.queue,1);s.queue.current=returned
                local handled,allowed=s.settlement.beginOptionalReturn(returned)
                assert(handled and allowed and s.beginCalls==1,'managed begin failed or dispatched twice')
            else
                assert(s.queue.queue[2]==s.tail and returned.action==nil,'unproved return or independent tail was executed/erased')
                local debts=s.settlement.blockedReturns(s.player);assert(#debts==1,'unallocated debt disappeared')
                if change~='reset'then assert(s.settlement.keepReturn(s.player,debts[1].id),'exact unallocated debt cannot be explicitly kept')end
            end
        end
    end
end
print('Optional producer: earned-only staging, one-use native insertion, pending Keep, preallocation disposition and unallocated debts passed.')

-- Shared private-ledger fixtures for the focused return-success vectors.
if ReturnSuccessVectors then
    ReturnSuccessVectors({setup=setup,ownedBatchFixture=ownedBatchFixture,cleanupEffectFixture=cleanupEffectFixture,ownReturns=ownReturns})
end
