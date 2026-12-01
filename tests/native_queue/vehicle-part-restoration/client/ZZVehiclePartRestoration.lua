require 'Vehicles/ISUI/ISVehiclePartMenu'
require 'Vehicles/ISUI/ISVehicleMechanics'
require 'Vehicles/TimedActions/ISUninstallVehiclePart'
require 'Vehicles/TimedActions/ISInstallVehiclePart'
require 'PZSurvivorToolkit/ActionQueuePanel'
local F = require 'QueueVehiclePartRestoration'
local Placement = require 'QueueEnergyPlacement'
local Json = require 'QueueHealthEvents'
local config = require 'QueueTestSelection'
local Toolkit = PZSurvivorToolkit
local phase, index, since, started, done = 'layout', 1, getTimestampMs(), false, false
local layout, ids, state, authority, previous, receipt, placing, proof
local evidence, body, tail, quiet, lastDiagnostic
local seen, bodies, owners, ownerCount = {}, {}, {}, 0

local function raw(name, value) print('[VEHICLE_PART_RESTORATION] ' .. name .. ' ' .. Json.encode(value)) end
local function queue() return ISTimedActionQueue.getTimedActionQueue(getPlayer()) end
local function empty() return #queue().queue == 0 and not getPlayer():hasTimedActions() end
local function owner(action)
    local operation = action.toolkitQueueOperation
    if not operation then return false end
    if not owners[operation] then ownerCount = ownerCount + 1; owners[operation] = ownerCount end
    return owners[operation]
end
local function request(command)
    local args = {case=config.cases[index], layout=layout, proof=proof}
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
    for _, action in ipairs(queue().queue) do
        if not seen[action] then
            seen[action] = true
            evidence.actions[#evidence.actions + 1] = {
                type=action.Type, itemId=action.item and action.item:getID() or false,
                duration=action.maxTime, primary=action.primary == true, owner=owner(action),
                source=action.srcContainer == root and 'root' or bag and action.srcContainer == bag:getItemContainer() and 'bag' or false,
                destination=action.destContainer == root and 'root' or bag and action.destContainer == bag:getItemContainer() and 'bag' or false,
            }
        end
        if action.Type == (ids.install and 'ISInstallVehiclePart' or 'ISUninstallVehiclePart') then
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
        if candidate.onSelect == callback and candidate.target == player and candidate.param1 == part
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
    local book = assert(F.find(player, ids.bookId))
    book:setAlreadyReadPages(book:getNumberOfPages() - 1)
    player:setAlreadyReadPages(book:getFullType(), book:getNumberOfPages() - 1)
    evidence = {
        case=ids.case, clientPlacement=proof, editor=Toolkit.Settings.actionQueue() == true, noP4=true,
        producer=ids.install and 'onInstallPart' or 'onUninstallPart', actions={}, boundaries={},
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
    assert(option and not option.notAvailable, 'native part menu option missing or disabled with screwdriver in worn bag')
    evidence.menu = {callback=evidence.producer, enabled=true, part=option.param1:getId(),
        playerNum=option.target:getPlayerNum(), itemId=option.param2 and option.param2:getID() or false}
    option.onSelect(option.target, option.param1, option.param2, option.param3, option.param4, option.param5)
    window.context:hideAndChildren(); window:close()
    scan()
    raw('PRODUCER', {case=ids.case, producer=evidence.producer, actions=evidence.actions})
end

local function submitTail()
    local player = getPlayer()
    ISInventoryPaneContextMenu.readItem(assert(F.find(player, ids.bookId)), player:getPlayerNum())
    for _, action in ipairs(queue().queue) do
        if action.Type == 'ISReadABook' and action.item:getID() == ids.bookId then tail = action end
    end
    assert(tail, 'independent native reader absent')
    evidence.independentTail = true
    evidence.tailOwner, evidence.bodyOwner = owner(tail), owner(body)
    raw('TAIL_SUBMITTED', {case=ids.case, bodyOwner=evidence.bodyOwner, tailOwner=evidence.tailOwner})
end
assert(Toolkit.ActionQueueLifecycle.registerObserver('vehicle-part-restoration-test', {
    begin=function() return true end,
    finish=function(action, boundary, ok)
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
Events.OnTick.Add(function()
    if not started or done then return end
    local ok, problem = pcall(function()
        local player = getPlayer()
        if not player then return end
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
            placing = placing or Placement.beginCentered(player, layout.placement)
            proof = Placement.poll(placing)
            if not proof then return end
            phase, since = 'prepared', getTimestampMs(); request('Prepare')
        elseif phase == 'prepared' and ids then
            state = state or F.resolve(player, ids)
            if not state then
                if not lastDiagnostic or getTimestampMs() - lastDiagnostic > 5000 then
                    raw('BASELINE_WAIT', {case=ids.case, snapshot=F.snapshot({player=player, ids=ids}) or false, expected=ids.baseline})
                    lastDiagnostic = getTimestampMs()
                end
                return
            end
            produce()
        elseif phase == 'running' then
            scan()
            if body and queue().current == body and body.action and body:isStarted() and body:getJobDelta() > 0 then
                local tool = assert(F.find(player, ids.toolId))
                evidence.bodyProgress = true
                evidence.body = {
                    type=body.Type, duration=body.maxTime, owner=owner(body),
                    itemId=body.item and body.item:getID() or false,
                    vehicleId=body.vehicle:getId(), part=body.part:getId(),
                    toolId=tool:getID(), toolSource=tool:getContainer() == player:getInventory() and 'root' or 'other',
                    primary=player:getPrimaryHandItem() and player:getPrimaryHandItem():getID() or false,
                    secondary=player:getSecondaryHandItem() and player:getSecondaryHandItem():getID() or false,
                }
                if not tail then raw('BODY', evidence.body); submitTail() end
            end
            if tail and queue().current == tail and tail.action and tail:isStarted() and tail:getJobDelta() > 0 then
                evidence.tailProgress = true
                if not evidence.tailStart then
                    evidence.tailStart = {snapshot=F.snapshot(state), nativeBodies=1}
                    raw('TAIL_START', {case=ids.case, observation=evidence.tailStart})
                end
            end
            if not empty() then quiet = nil; return end
            quiet = quiet or getTimestampMs()
            if getTimestampMs() - quiet < 1200 then return end
            assert(evidence.bodyProgress and evidence.tailProgress, 'native part/reader progress missing')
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
            evidence.after, evidence.authority = final, receipt
            raw('EVIDENCE', evidence)
            if not isClient() then previous = authority end
            index = index + 1
            if not config.cases[index] then raw('COMPLETE', {cases=config.cases}); done = true; return end
            layout, ids, state, authority, receipt, placing, proof = nil, nil, nil, nil, nil, nil, nil
            evidence, body, tail, quiet, lastDiagnostic = nil, nil, nil, nil, nil
            seen, bodies, owners, ownerCount = {}, {}, {}, 0
            phase, since = 'layout', getTimestampMs()
        end
    end)
    if not ok then
        done = true
        print('[QUEUE_TEST] FAIL vehicle-part-restoration ' .. tostring(problem))
        raw('FAILED', {phase=phase, error=tostring(problem), evidence=evidence or false,
            snapshot=state and F.snapshot(state) or false})
    end
end)
