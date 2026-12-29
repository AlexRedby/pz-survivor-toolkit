require 'Vehicles/ISUI/ISVehiclePartMenu'
require 'Vehicles/ISUI/ISVehicleMechanics'
require 'Vehicles/TimedActions/ISUninstallVehiclePart'
require 'Vehicles/TimedActions/ISInstallVehiclePart'
require 'PZSurvivorToolkit/ActionQueuePanel'
local F = require 'QueueVehiclePartRestoration'
local Placement = require 'QueueEnergyPlacement'
local Json = require 'QueueHealthEvents'
local config = require 'QueueTestSelection'
if config.cases[1] == 'repair-installed-identity' then
    require('QueueVehicleRepairIdentityClient').start(config)
    return
end
if config.cases[1] == 'equip-repeated-wrench' then
    require('QueueVehicleEquipRepeatClient').start(config)
    return
end
local Toolkit = PZSurvivorToolkit
local ItemAdapters = require 'PZSurvivorToolkit/ActionQueueItemEditAdapters'
local phase, index, since, started, done = 'layout', 1, getTimestampMs(), false, false
local layout, ids, state, authority, previous, receipt, placing, proof
local evidence, body, tail, quiet, lastDiagnostic, storageRefreshed, lastActiveAction
local seen, bodies, owners, ownerCount = {}, {}, {}, 0
local serviceObservation

local function raw(name, value) print('[VEHICLE_PART_RESTORATION] ' .. name .. ' ' .. Json.encode(value)) end
local function queue() return ISTimedActionQueue.getTimedActionQueue(getPlayer()) end
local function empty() return #queue().queue == 0 and not getPlayer():hasTimedActions() end
local function owner(action)
    local operation = action.toolkitQueueOperation
    if not operation then return false end
    if not owners[operation] then ownerCount = ownerCount + 1; owners[operation] = ownerCount end
    return owners[operation]
end
local function diagnostic()
    if not ids or not layout or not getPlayer() then return false end
    local ok, observation = pcall(function()
        local player, square = getPlayer(), getPlayer():getCurrentSquare()
        local storage, object = F.storage(ids)
        local tool = F.find(player, ids.toolId, ids)
        local collected = false
        local byType = VehicleUtils.getItems(player:getPlayerNum())
        for _, item in ipairs(tool and byType[tool:getFullType()] or {}) do
            if item == tool then collected = true end
        end
        return {
            position={x=player:getX(), y=player:getY(), z=player:getZ()},
            square=square and {x=square:getX(), y=square:getY(), z=square:getZ()} or false,
            storage=F.storageDescriptor(ids),
            sourceFacts=storage and {
                originalExposed=ISInventoryPaneContextMenu.getContainers(player):contains(storage),
                physicalReachable=ItemAdapters.worldContainer(storage, player) ~= nil,
                exists=storage:isExistYet(), sprite=object:getSprite():getName(),
                sourceHasRoomFor=tool and storage:hasRoomFor(player, tool) or false,
                rootHasRoomFor=tool and player:getInventory():hasRoomFor(player, tool) or false,
            } or false,
            clientInlet=F.servicePoint(layout) or false, observedClientInlet=layout.clientInlet or false,
            service={x=math.floor(layout.inlet.x), y=math.floor(layout.inlet.y), z=0,
                targetX=layout.inlet.x, targetY=layout.inlet.y},
            tool={id=ids.toolId, collected=collected,
                source=not tool and 'missing' or tool:getContainer() == player:getInventory() and 'root'
                    or storage and tool:getContainer() == storage and 'nearby' or 'other'},
        }
    end)
    return ok and observation or {error=tostring(observation)}
end
local function traceActive()
    local current = queue().current
    if current == lastActiveAction then return end
    if lastActiveAction and lastActiveAction.Type == 'ISPathFindAction'
            and lastActiveAction.goal and lastActiveAction.goal[1] == 'VehicleArea' then
        evidence.afterApproach = diagnostic()
        raw('AFTER_APPROACH', {case=ids.case, observation=evidence.afterApproach})
    end
    lastActiveAction = current
    if current then
        evidence.lastActive = {type=current.Type, owner=owner(current),
            goal=current.goal and current.goal[1] or false, observation=diagnostic()}
        raw('QUEUE_STEP', {case=ids.case, step=evidence.lastActive})
    end
end
local function request(command)
    local args = {case=config.cases[index], layout=layout, proof=proof, attempt=ids and ids.attempt or false}
    if isClient() then
        sendClientCommand('VehiclePartRestorationTest', command, args)
    elseif command == 'Layout' then
        layout = F.layout(getPlayer(), args.case)
        if layout then raw('LAYOUT', layout) end
    elseif command == 'Prepare' then
        authority = F.prepare(getPlayer(), args.case, layout, proof, previous)
        previous = nil
        ids = authority.ids
        raw('PREPARED', ids)
    else
        receipt = F.verify(authority)
        if receipt then raw('AUTHORITY', receipt) end
    end
end
Events.OnServerCommand.Add(function(module, command, args)
    if module ~= 'VehiclePartRestorationTest' or done then return end
    if command == 'Failed' then
        print('[QUEUE_TEST] FAIL vehicle-part-restoration ' .. tostring(args.error)); done = true
    elseif command == 'Layout' then layout = args
    elseif command == 'Prepared' then ids = args
    elseif command == 'Verified' then receipt = args end
end)

local function scan()
    local player = getPlayer()
    local root, bag = player:getInventory(), F.find(player, ids.bagId)
    local storage = F.storage(ids)
    for _, action in ipairs(queue().queue) do
        if not seen[action] then
            seen[action] = true
            evidence.actions[#evidence.actions + 1] = {
                type=action.Type, itemId=action.item and action.item:getID() or false,
                duration=action.maxTime, primary=action.primary == true, owner=owner(action),
                source=action.srcContainer == root and 'root' or bag and action.srcContainer == bag:getItemContainer() and 'bag' or storage and action.srcContainer == storage and 'nearby' or false,
                destination=action.destContainer == root and 'root' or bag and action.destContainer == bag:getItemContainer() and 'bag' or storage and action.destContainer == storage and 'nearby' or false,
            }
        end
        if action.Type == (ids.install and 'ISInstallVehiclePart' or ids.toGround and 'PZSTUninstallToGround' or 'ISUninstallVehiclePart') then
            assert(action.vehicle:getId() == ids.vehicleId and action.part:getId() == ids.part, 'wrong native part target')
            assert(not ids.install or action.item:getID() == ids.batteryId, 'wrong native installation battery')
            if not bodies[action] then
                assert(not body, 'producer created multiple native part bodies')
                bodies[action] = true
                body = action
            end
        end
    end
end

-- The exact install callback lives under the stock type and item submenus.
local function findOption(menu, callback, player, part, battery)
    local found
    for _, candidate in ipairs(menu.options) do
        if (ids.toGround and candidate.pzstCategory == 'vehicle' and candidate.pzstKey == 'uninstallGround' or not ids.toGround and candidate.onSelect == callback) and candidate.target == player and candidate.param1 == part
                and (not battery or candidate.param2 == battery) then
            assert(not found, 'duplicate exact native part menu option')
            found = candidate
        end
        if candidate.subOption then
            local child = menu:getSubMenu(candidate.subOption)
            if child then
                local nested = findOption(child, callback, player, part, battery)
                if nested then
                    assert(not candidate.notAvailable and not found, 'disabled ancestor or duplicate native part option')
                    found = nested
                end
            end
        end
    end
    return found
end

-- Read current closure provenance without wrapping or reinstalling producers.
-- Keep the startup identity so a late override is visible in the same capture.
local startupBindings = {}
local function bindingEntries()
    local entries = {}
    local function add(prefix, object, keys)
        for _, key in ipairs(keys) do
            entries[#entries + 1] = {name=prefix .. '.' .. key, callback=object and object[key]}
        end
    end
    add('partMenu', ISVehiclePartMenu, {'onInstallPart', 'onUninstallPart', 'transferRequiredItems', 'equipRequiredItems', 'toPlayerInventory'})
    add('install', ISInstallVehiclePart, {'new', 'isValid', 'waitToStart', 'start', 'update', 'stop', 'perform', 'complete', 'getDuration'})
    add('uninstall', ISUninstallVehiclePart, {'new', 'isValid', 'waitToStart', 'start', 'update', 'stop', 'perform', 'complete', 'getDuration'})
    add('world', ISWorldObjectContextMenu, {'equip', 'transferIfNeeded'})
    add('vehicleUtils', VehicleUtils, {'getItems', 'getItemScripts'})
    add('mechanics', ISVehicleMechanics, {'doPartContextMenu'})
    add('vehicleParts', Toolkit.ActionQueueVehicleParts, {'install'})
    add('worldScrap', Toolkit.ActionQueueWorldScrap, {'vehiclePart'})
    return entries
end
local function sourceBindings()
    local result = {}
    for _, entry in ipairs(bindingEntries()) do
        local callback = entry.callback
        local row = {name=entry.name, kind=type(callback), source=false, line=false,
            changedSinceStart=callback ~= startupBindings[entry.name]}
        if type(callback) == 'function' then
            if getFilenameOfClosure then
                local ok, value = pcall(getFilenameOfClosure, callback)
                if ok then row.source = tostring(value) end
            end
            if getFirstLineOfClosure then
                local ok, value = pcall(getFirstLineOfClosure, callback)
                if ok then row.line = value end
            end
        end
        result[#result + 1] = row
    end
    return result
end

local function produce()
    local player = getPlayer()
    PZAPI.ModOptions:getOptions('PZSurvivorToolkit'):getOption('ActionQueue'):setValue(true)
    if ids.toGround then PZAPI.ModOptions:getOptions('PZSurvivorToolkit'):getOption('UninstallToGround'):setValue(true) end
    local book = assert(F.find(player, ids.bookId))
    book:setAlreadyReadPages(book:getNumberOfPages() - 1)
    player:setAlreadyReadPages(book:getFullType(), book:getNumberOfPages() - 1)
    evidence = {
        case=ids.case, attempt=ids.attempt, clientPlacement=proof, editor=Toolkit.Settings.actionQueue() == true, noP4=true,
        producer=ids.install and 'onInstallPart' or ids.toGround and 'uninstallToGround' or 'onUninstallPart', actions={}, boundaries={}, mechanicResults={}, approachBoundaries={},
        bodyProgress=false, tailProgress=false, independentTail=false,
    }
    evidence.sourceBindings = sourceBindings()
    raw('BINDINGS', {case=ids.case, callbacks=evidence.sourceBindings,
        automaticRestoration=Toolkit.Settings.automaticRestoration(player),
        mechanicsCheat=player:isMechanicsCheat(), menuCheat=ISVehicleMechanics.cheat == true})
    phase, since = 'running', getTimestampMs()
    local vehicle = assert(F.vehicleFor(ids))
    local part = assert(vehicle:getPartById(ids.part))
    local existing = getPlayerMechanicsUI(player:getPlayerNum())
    assert(not existing or not existing:getIsVisible(), 'unowned mechanics window visible')
    local context = getPlayerContextMenu(player:getPlayerNum())
    assert(not context or not context:getIsVisible(), 'unowned context menu visible')
    local callback = ids.install and ISVehiclePartMenu.onInstallPart or ISVehiclePartMenu.onUninstallPart
    local window = ISVehicleMechanics:new(30, 30, player, vehicle)
    window:initialise(); window:addToUIManager(); window:setVisible(true)
    window:doPartContextMenu(part, 100, 100)
    local battery = ids.install and assert(F.find(player, ids.batteryId)) or nil
    local option = findOption(assert(window.context), callback, player, part, battery)
    raw('MENU', {case=ids.case, callback=evidence.producer, found=option ~= nil,
        enabled=option and not option.notAvailable or false, snapshot=F.snapshot(state)})
    assert(option and not option.notAvailable, 'exact mechanics menu option missing or disabled')
    evidence.menu = {callback=evidence.producer, enabled=true, part=option.param1:getId(),
        playerNum=option.target:getPlayerNum(), pzstCategory=option.pzstCategory or false, pzstKey=option.pzstKey or false, itemId=option.param2 and option.param2:getID() or false}
    option.onSelect(option.target, option.param1, option.param2, option.param3, option.param4, option.param5)
    window.context:hideAndChildren(); window:close()
    scan()
    raw('PRODUCER', {case=ids.case, producer=evidence.producer, actions=evidence.actions})
end

local function submitTail()
    local player = getPlayer()
    local bodyOwner = owner(body)
    assert(type(bodyOwner) == 'number', 'native body not owned before independent reader submission')
    evidence.ownerBeforeTail = bodyOwner
    ISInventoryPaneContextMenu.readItem(assert(F.find(player, ids.bookId)), player:getPlayerNum())
    for _, action in ipairs(queue().queue) do
        if action.Type == 'ISReadABook' and action.item:getID() == ids.bookId then tail = action end
    end
    assert(tail, 'independent native reader absent')
    evidence.independentTail = true
    evidence.tailOwner, evidence.bodyOwner = owner(tail), owner(body)
    raw('TAIL_SUBMITTED', {case=ids.case, bodyOwner=evidence.bodyOwner, tailOwner=evidence.tailOwner})
end
-- Observe the stock authoritative gameplay outcome without replacing the
-- producer, completion method, object-change callback or random generator.
Events.OnMechanicActionDone.Add(function(character, success)
    if done or phase ~= 'running' and phase ~= 'receipt' or not ids or not ids.failedAttempt then return end
    if character ~= getPlayer() or type(success) ~= 'boolean' or not body or not evidence.bodyProgress
            or type(owner(body)) ~= 'number' or #evidence.mechanicResults ~= 0 then
        evidence.mechanicFailure = 'foreign, premature or duplicate native mechanic result'
        return
    end
    local result = {attempt=ids.attempt, playerNum=character:getPlayerNum(), success=success,
        bodyType=body.Type, bodyOwner=owner(body), bodyProgress=evidence.bodyProgress,
        beforeTail=not evidence.tailProgress}
    evidence.mechanicResults[#evidence.mechanicResults + 1] = result
    raw('MECHANIC_RESULT', {case=ids.case, result=result})
end)
assert(Toolkit.ActionQueueLifecycle.registerObserver('vehicle-part-restoration-test', {
    begin=function() return true end,
    finish=function(action, boundary, ok)
        if phase == 'running' and action.character == getPlayer() and action.Type == 'ISPathFindAction'
                and action.goal and action.goal[1] == 'VehicleArea' then
            local result = {phase=boundary, succeeded=ok == true, observation=diagnostic()}
            evidence.approachBoundaries[#evidence.approachBoundaries + 1] = result
            raw('APPROACH_BOUNDARY', {case=ids.case, result=result})
        end
        if phase == 'running' and bodies[action] then
            evidence.boundaries[#evidence.boundaries + 1] = {phase=boundary, succeeded=ok == true,
                itemId=action.item and action.item:getID() or false}
        end
    end,
}))
require('QueuePreflight').onGameStart(Events, function()
    for _, entry in ipairs(bindingEntries()) do startupBindings[entry.name] = entry.callback end
    started = true
    since = getTimestampMs()
end)
require('QueuePreflight').onTick(Events, function()
    if not started or done then return end
    local ok, problem = pcall(function()
        local player = getPlayer()
        if not player then return end
        assert(not evidence or not evidence.mechanicFailure, evidence and evidence.mechanicFailure)
        assert(getTimestampMs() - since < 180000, 'phase timeout ' .. phase)
        if phase == 'layout' then
            if isClient() ~= (config.kind == 'mp') or isClient() and (player:getOnlineID() < 0 or player:getUsername() ~= 'client1') then return end
            assert(not P4TidyUpMeister and not getActivatedMods():contains('P4TidyUpMeister'), 'P4 must be absent')
            assert(not player:isTimedActionInstant(), 'native durations required')
            player:setGodMod(true); player:setGhostMode(true); player:setAutoDrink(false)
            getCore():setOptionAutoDrink(false); getCore():setOptionPauseOnFocusloss(false)
            if SurvivalGuide and SurvivalGuide.instance then SurvivalGuide.instance:setVisible(false) end
            assert(empty())
            if isClient() then phase = 'layout-wait'; request('Layout')
            else request('Layout'); if layout then phase = 'placement' end end
        elseif phase == 'layout-wait' and layout then phase = 'placement'
        elseif phase == 'placement' then
            if isClient() and not getVehicleById(layout.vehicleId) then return end
            if layout.case == 'uninstall-nearby' and not layout.clientInlet then
                local point, now = F.servicePoint(layout), getTimestampMs()
                if not point then return end
                serviceObservation = serviceObservation or {point=point, started=now, since=now}
                assert(now - serviceObservation.started < 10000, 'native client service point did not settle')
                if not F.same(point, serviceObservation.point) then serviceObservation.point, serviceObservation.since = point, now end
                if now - serviceObservation.since < 500 then return end
                F.placeNearby(layout, point)
                layout.clientObservation = {stableMs=now - serviceObservation.since, elapsedMs=now - serviceObservation.started}
                raw('CLIENT_LAYOUT', layout)
            end
            placing = placing or Placement.beginCentered(player, layout.placement)
            proof = Placement.poll(placing)
            if not proof then return end
            phase, since = 'prepared', getTimestampMs(); request('Prepare')
        elseif phase == 'prepared' and ids then
            if ids.failedAttempt then
                player:setPerkLevelDebug(Perks.Mechanics, 1); player:getXp():setXPToLevel(Perks.Mechanics, 1)
                player:learnRecipe('Basic Mechanics')
            end
            state = state or F.resolve(player, ids)
            if not state then
                if not lastDiagnostic or getTimestampMs() - lastDiagnostic > 5000 then
                    raw('BASELINE_WAIT', {case=ids.case, snapshot=F.snapshot({player=player, ids=ids}) or false, expected=ids.baseline})
                    lastDiagnostic = getTimestampMs()
                end
                return
            end
            if ids.storage then
                local storage = assert(F.storage(ids))
                local loot = assert(getPlayerLoot(player:getPlayerNum()))
                -- The authority creates the shelf after arrival. Native update
                -- only discovers new storage when direction or square changes.
                if not storageRefreshed then loot:refreshBackpacks(); storageRefreshed = true end
                local exposed = false
                for _, entry in ipairs(loot.inventoryPane.inventoryPage.backpacks) do
                    if entry.inventory == storage then exposed = true end
                end
                if not exposed then return end
                local tool = assert(F.find(player, ids.toolId, ids))
                local byType, collected = VehicleUtils.getItems(player:getPlayerNum()), false
                for _, item in ipairs(byType[tool:getFullType()] or {}) do
                    if item == tool and item:getContainer() == storage then collected = true end
                end
                assert(collected, 'real mechanics collector did not expose exact nearby tool')
            end
            produce()
        elseif phase == 'running' then
            scan(); traceActive()
            if body and queue().current == body and body.action and body:isStarted() and body:getJobDelta() > 0 then
                local tool = assert(F.find(player, ids.toolId, ids))
                evidence.bodyProgress = true
                evidence.body = {
                    type=body.Type, duration=body.maxTime, owner=owner(body),
                    itemId=body.item and body.item:getID() or false,
                    vehicleId=body.vehicle:getId(), part=body.part:getId(),
                    square={x=player:getCurrentSquare():getX(), y=player:getCurrentSquare():getY(), z=player:getCurrentSquare():getZ()},
                    toolId=tool:getID(), toolSource=tool:getContainer() == player:getInventory() and 'root' or 'other',
                    primary=player:getPrimaryHandItem() and player:getPrimaryHandItem():getID() or false,
                    secondary=player:getSecondaryHandItem() and player:getSecondaryHandItem():getID() or false,
                }
                if not tail then raw('BODY', evidence.body); submitTail() end
            end
            if tail and queue().current == tail and tail.action and tail:isStarted() and tail:getJobDelta() > 0 then
                evidence.tailProgress = true
                if not evidence.tailStart then
                    evidence.tailStart = {snapshot=F.snapshot(state), nativeBodies=1, sourceDiagnostic=diagnostic()}
                    raw('TAIL_START', {case=ids.case, observation=evidence.tailStart})
                end
            end
            if not empty() then quiet = nil; return end
            quiet = quiet or getTimestampMs()
            if getTimestampMs() - quiet < 1200 then return end
            assert(evidence.bodyProgress and evidence.tailProgress, 'native part/reader progress missing')
            if ids.failedAttempt and #evidence.mechanicResults == 0 then return end
            raw('IDLE', {case=ids.case, snapshot=F.snapshot(state), evidence=evidence})
            phase, since = 'receipt', getTimestampMs(); request('Verify')
        elseif phase == 'receipt' then
            if not isClient() and not receipt then request('Verify') end
            if not receipt then return end
            local final = F.verify(state)
            if not final then return end
            local copy = {}
            for key, value in pairs(receipt) do if key ~= 'authority' then copy[key] = value end end
            final.authority = nil
            if not F.same(final, copy) then
                assert(getTimestampMs() - since < 5000, 'authority/client part snapshot differs'); return
            end
            if ids.failedAttempt then
                assert(#evidence.mechanicResults == 1, 'single native mechanic result missing')
                assert(evidence.mechanicResults[1].success == (final.nativeOutcome == 'installed'), 'native mechanic event disagrees with authority')
            end
            evidence.after, evidence.authority = final, receipt
            local retry = ids.failedAttempt and final.nativeOutcome ~= 'undamaged-failure'
            if retry then
                raw('ATTEMPT', {case=ids.case, attempt=ids.attempt, prepared=ids, authority=receipt, evidence=evidence})
                assert(ids.attempt < ids.maxAttempts, 'bounded stock trials did not produce an undamaged failure')
            else raw('EVIDENCE', evidence) end
            if not isClient() then previous = authority end
            if not retry then index = index + 1 end
            if not config.cases[index] then raw('COMPLETE', {cases=config.cases}); done = true; return end
            layout, ids, state, authority, receipt, placing, proof = nil, nil, nil, nil, nil, nil, nil
            evidence, body, tail, quiet, lastDiagnostic, storageRefreshed, lastActiveAction = nil, nil, nil, nil, nil, nil, nil
            seen, bodies, owners, ownerCount = {}, {}, {}, 0
            serviceObservation = nil
            phase, since = 'layout', getTimestampMs()
        end
    end)
    if not ok then
        done = true
        print('[QUEUE_TEST] FAIL vehicle-part-restoration ' .. tostring(problem))
        raw('FAILED', {phase=phase, error=tostring(problem), evidence=evidence or false,
            snapshot=state and F.snapshot(state) or false, diagnostic=diagnostic()})
    end
end)
