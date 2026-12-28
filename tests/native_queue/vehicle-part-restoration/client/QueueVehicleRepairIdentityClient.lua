require 'Vehicles/TimedActions/ISFixVehiclePartAction'
require 'TimedActions/ISReadABook'
require 'TimedActions/ISInventoryTransferAction'

local R = require 'QueueVehicleRepairIdentity'
local Placement = require 'QueueEnergyPlacement'
local Preflight = require 'QueuePreflight'
local Client = {}

local names = {'front', 'uninstall', 'install', 'gate', 'repair', 'cross', 'donor'}

local function row(queue, class, predicate)
    local found
    for _, action in ipairs(queue.queue) do
        if getmetatable(action) == class and predicate(action) then
            assert(not found, 'duplicate native ' .. action.Type)
            found = action
        end
    end
    return assert(found, 'missing native ' .. class.Type)
end

local function live(action)
    return action.action and action:isStarted() and action:getJobDelta() > 0 and action:getJobDelta() < 1
end

local function pending(queue, action)
    return queue:indexOf(action) > 1 and queue.current ~= action and not action.action
end

local function copyQueue(queue)
    local result = {}
    for i, action in ipairs(queue.queue) do result[i] = action end
    return result
end

local function unchanged(queue, before)
    if #queue.queue ~= #before then return false end
    for i, action in ipairs(before) do
        if queue.queue[i] ~= action then return false end
    end
    return true
end

local function source(callback)
    return getFilenameOfClosure(callback):gsub('\\', '/')
end

local function read(queue, player, item)
    ISInventoryPaneContextMenu.readItem(item, player:getPlayerNum())
    local action = row(queue, ISReadABook, function(a) return a.item == item end)
    assert(action:isValid(), 'native reader unavailable ' .. item:getFullType())
    return action
end

local function findOption(menu, old, player, part, fixingNum, fixerNum)
    local found
    for _, option in ipairs(menu.options) do
        local candidate
        if option.onSelect == ISInventoryPaneContextMenu.onFix and option.target == old
                and option.param1 == player:getPlayerNum() and option.param2 == fixingNum
                and option.param3 == fixerNum and option.param4 == part then
            candidate = option
        elseif option.subOption then
            local sub = menu:getSubMenu(option.subOption)
            if sub then candidate = findOption(sub, old, player, part, fixingNum, fixerNum) end
        end
        if candidate then
            assert(not option.notAvailable and not found, 'disabled or duplicate exact Mechanics repair option')
            found = candidate
        end
    end
    return found
end

local function submitRepair(queue, player, part, old, materials, torch)
    local fixing, fixer, fixingNum, fixerNum
    local fixes = FixingManager.getFixes(old)
    for i = 0, fixes:size() - 1 do
        local candidate = fixes:get(i)
        if CleanUI_FixingHelper.getFixingName(candidate) == 'Fix Hood Welding' then
            local fixers = candidate:getFixers()
            for j = 0, fixers:size() - 1 do
                if fixers:get(j):getFixerName() == 'Base.SheetMetal' then
                    fixing, fixer, fixingNum, fixerNum = candidate, fixers:get(j), i, j
                    break
                end
            end
        end
    end
    assert(fixing and fixer:getNumberOfUse() == 1, 'stock hood welding sheet cost differs')
    local global = assert(fixing:getGlobalItem())
    assert(global:getFixerName() == 'Base.BlowTorch' and global:getNumberOfUse() == 2, 'stock hood welding fuel cost differs')
    assert(CleanUI_FixingHelper.getSafeFixing(old, fixingNum) == fixing, 'CleanUI selected a different fixing')
    local required = assert(fixing:getRequiredItems(player, fixer, old))
    local selected, fuel
    for i = 0, required:size() - 1 do
        local item = required:get(i)
        if item == torch then fuel = true
        elseif item == materials[1] or item == materials[2] then
            assert(not selected, 'native fixing selected more than one sheet')
            selected = item
        else error('foreign native fixing input') end
    end
    assert(selected and fuel, 'exact stock hood welding inputs absent')
    local donor = selected == materials[1] and materials[2] or materials[1]
    local existing = getPlayerMechanicsUI(player:getPlayerNum())
    local context = getPlayerContextMenu(player:getPlayerNum())
    assert(not existing or not existing:getIsVisible(), 'unowned mechanics window visible')
    assert(not context or not context:getIsVisible(), 'unowned context menu visible')
    local window = ISVehicleMechanics:new(30, 30, player, part:getVehicle())
    window:initialise()
    window:addToUIManager()
    window:setVisible(true)
    local ok, option = pcall(function()
        window:doPartContextMenu(part, 100, 100)
        local found = assert(findOption(assert(window.context), old, player, part, fixingNum, fixerNum),
            'exact Mechanics welding submenu item absent')
        found.onSelect(found.target, found.param1, found.param2, found.param3, found.param4)
        return found
    end)
    if window.context then window.context:hideAndChildren() end
    window:close()
    assert(ok, option)
    local action = row(queue, ISFixVehiclePartAction, function(a) return a.vehiclePart == part end)
    assert(action.item == old and action.vehiclePart == part and action.vehicle == part:getVehicle()
        and action.fixing == fixing and action.fixer == fixer, 'repair producer did not bind the canonical fitted hood')
    local menu = {
        source=source(ISVehicleMechanics.doPartContextMenu), callback=source(option.onSelect),
        constructor=source(action.new), completion=source(action.complete), lookup=source(CleanUI_FixingHelper.getSafeFixing),
        build=source(ISInventoryPaneContextMenu.buildFixingMenu), enabled=true, item=old:getID(),
        part=part:getId(), vehicleId=part:getVehicle():getId(), recipe='Fix Hood Welding',
        material={id=selected:getID(), type=fixer:getFixerName(), uses=fixer:getNumberOfUse()},
        fuel={id=torch:getID(), type=global:getFixerName(), uses=global:getNumberOfUse()},
        donor={id=donor:getID(), type=donor:getFullType()},
    }
    return action, donor, menu
end

function Client.start(config)
    local toolkit = PZSurvivorToolkit
    local editor, host = config.mode == 'toolkit', config.kind == 'mp'
    local phase, since, started, done = 'layout', getTimestampMs(), false, false
    local authority, actions, progress, mechanics = {}, {}, {}, {}
    local layout, ids, placing, placement, final, evidence, problemFromServer
    local originalRestoration, modifiedRestoration

    local function phaseTo(value)
        phase, since = value, getTimestampMs()
    end

    local function request(command)
        sendClientCommand(R.module, command, {case=R.case, vehicleId=ids and ids.vehicleId,
            old=ids and ids.items.old, replacement=ids and ids.items.replacement})
    end

    local function observedOrder(queue)
        local present = {}
        for _, name in ipairs(names) do present[actions[name]] = name end
        local result = {}
        for _, action in ipairs(queue.queue) do
            if present[action] then result[#result + 1] = present[action] end
        end
        return table.concat(result, ',')
    end

    local function edit(queue, target, after)
        local before, order = copyQueue(queue), observedOrder(queue)
        local allowed, reason = toolkit.ActionQueue.move(queue, actions.repair, actions[target], after)
        return {allowed=allowed, reason=reason or false, unchanged=unchanged(queue, before),
            before=order, after=observedOrder(queue), target=target}
    end

    local function item(player, key) return assert(R.rootItem(player, ids.items[key]), 'exact root item absent ' .. key) end
    local function submit(player, queue)
        local part = assert(R.part(player, ids, not host and authority or nil))
        local old, replacement = assert(part:getInventoryItem()), item(player, 'replacement')
        assert(old:getID() == ids.items.old and old ~= replacement, 'hood changed before native submission')
        assert(part:getVehicle():canUninstallPart(player, part), 'stock hood uninstall unavailable')
        ISVehiclePartMenu.onUninstallPart(player, part)
        -- The GUI hides installation for occupied slots. Its public native
        -- callback queues the same path/equip/body before the earlier uninstall
        -- resolves. The stock install body checks vacancy when admitted.
        ISVehiclePartMenu.onInstallPart(player, part, replacement)
        actions.uninstall = row(queue, ISUninstallVehiclePart, function(a) return a.part == part end)
        actions.install = row(queue, ISInstallVehiclePart, function(a) return a.part == part and a.item == replacement end)
        actions.gate = read(queue, player, item(player, 'gate'))
        local donor
        actions.repair, donor, evidence.menu = submitRepair(queue, player, part, old,
            {item(player, 'materialA'), item(player, 'materialB')}, item(player, 'torch'))
        actions.cross = read(queue, player, item(player, 'cross'))
        local root, destination = player:getInventory(), item(player, 'bag'):getItemContainer()
        actions.donor = ISInventoryTransferAction:new(player, donor, root, destination)
        ISTimedActionQueue.add(actions.donor)
        assert(queue.current == actions.front and live(actions.front)
            and pending(queue, actions.repair) and pending(queue, actions.donor), 'native front no longer protects pending probes')
        local order = observedOrder(queue)
        assert(order == 'front,uninstall,install,gate,repair,cross,donor', 'native submission order differs: ' .. order)
        evidence.reader = {id=actions.cross.item:getID(), type=actions.cross.item:getFullType(),
            source=source(actions.cross.new), independent=actions.cross.item ~= donor
                and actions.cross.item:getFullType() ~= donor:getFullType()
                and actions.cross.item:getFullType() ~= old:getFullType()}
        evidence.producers = {install=source(ISVehiclePartMenu.onInstallPart), uninstall=source(ISVehiclePartMenu.onUninstallPart),
            installBody=source(actions.install.complete), uninstallBody=source(actions.uninstall.complete)}
        evidence.donor = edit(queue, 'donor', true)
        evidence.fitted = edit(queue, 'cross', true)
        if editor and evidence.fitted.allowed then
            evidence.restore = edit(queue, 'cross', false)
        end
        assert(observedOrder(queue) == order, 'fitted probe failed to restore queue order')
        evidence.fittedSnapshot = assert(R.snapshot(player, ids, not host and authority or nil))
        assert(part:getInventoryItem() == old and pending(queue, actions.repair), 'fitted probe lost original hood or unpaid repair')
        phaseTo('swap')
    end

    Events.OnMechanicActionDone.Add(function(character, success)
        if phase == 'swap' and character == getPlayer() then mechanics[#mechanics + 1] = success == true end
    end)
    Events.OnServerCommand.Add(function(module, command, args)
        if module ~= R.module or done then return end
        if command == 'Failed' then problemFromServer = args.error
        elseif command == 'Layout' and phase == 'layout-wait' then layout = args
        elseif command == 'Prepared' and phase == 'prepare-wait' then ids = args
        elseif command == 'Verified' and phase == 'verify-wait' then final = args
        else problemFromServer = 'unexpected repair authority reply ' .. tostring(command) end
    end)
    assert(toolkit.ActionQueueLifecycle.registerObserver('vehicle-repair-identity-test', {
        started=function(action)
            if action == actions.repair then evidence.repairStarts = evidence.repairStarts + 1 end
        end,
        begin=function(action, boundary)
            if action == actions.repair and (boundary == 'complete' or boundary == 'perform') then
                evidence.repairBegins = evidence.repairBegins + 1
            end
            return action == actions.uninstall or action == actions.install or action == actions.repair
        end,
        finish=function(action, boundary, ok)
            if action == actions.repair and (boundary == 'complete' or boundary == 'perform') then
                evidence.repairEffects = evidence.repairEffects + 1
            end
            for _, name in ipairs({'uninstall', 'install'}) do
                if action == actions[name] and ok and (boundary == 'complete' or boundary == 'perform') then
                    progress[name .. 'Finish'] = true
                end
            end
        end,
    }))

    Preflight.onGameStart(Events, function()
        started = true
        phaseTo('layout')
    end)
    Preflight.onTick(Events, function()
        if not started or done or not getPlayer() then return end
        local player = getPlayer()
        local queue = ISTimedActionQueue.getTimedActionQueue(player)
        local ok, problem = pcall(function()
            assert(not problemFromServer, problemFromServer)
            assert(getTimestampMs() - since < 150000, 'repair identity timeout ' .. phase)
            if phase == 'layout' then
                if isClient() ~= host or host and (player:getOnlineID() < 0 or player:getUsername() ~= 'client1') then return end
                if not modifiedRestoration then
                    assert(not P4TidyUpMeister and not getActivatedMods():contains('P4TidyUpMeister'), 'selected pack must exclude P4')
                    assert(getActivatedMods():contains('CleanUI') and not player:isMechanicsCheat()
                        and not ISVehicleMechanics.cheat and not player:isTimedActionInstant(), 'CleanUI and native durations required')
                    assert(#queue.queue == 0 and not player:hasTimedActions(), 'fixture actor is busy')
                    player:setGodMod(true)
                    player:setGhostMode(true)
                    player:setAutoDrink(false)
                    getCore():setOptionAutoDrink(false)
                    getCore():setOptionPauseOnFocusloss(false)
                    if SurvivalGuide and SurvivalGuide.instance then SurvivalGuide.instance:setVisible(false) end
                    PZAPI.ModOptions:getOptions('PZSurvivorToolkit'):getOption('ActionQueue'):setValue(editor)
                    assert(toolkit.Settings.actionQueue() == editor, 'selected editor mode differs')
                    local data = player:getModData()
                    originalRestoration, modifiedRestoration = data.P4TidyUpMeister, true
                    data.P4TidyUpMeister = {doNotReequip=true}
                    assert(not toolkit.Settings.automaticRestoration(player), 'fixture must use ordinary mechanics jobs')
                end
                if host then
                    phaseTo('layout-wait')
                    request('Layout')
                else
                    layout = R.layout(authority, player)
                    if layout then R.raw('LAYOUT', layout); phaseTo('placement') end
                end
            elseif phase == 'layout-wait' then
                if layout then phaseTo('placement') end
            elseif phase == 'placement' then
                placing = placing or Placement.beginCentered(player, layout.placement)
                placement = Placement.poll(placing)
                if not placement then return end
                if host then
                    phaseTo('prepare-wait')
                    request('Prepare')
                else
                    ids = R.prepare(authority, player, layout, placement)
                    R.raw('PREPARED', ids)
                    phaseTo('baseline')
                end
            elseif phase == 'prepare-wait' then
                if ids then R.train(player); phaseTo('baseline') end
            elseif phase == 'baseline' then
                local actual = R.snapshot(player, ids, not host and authority or nil)
                if not R.same(actual, ids.baseline) then return end
                assert(#queue.queue == 0 and Placement.atCentered(player, ids.placement), 'client baseline not quiet')
                for _, spec in ipairs(R.items) do
                    if spec[3] then player:setAlreadyReadPages(spec[2], actual.readers[spec[1]].pages) end
                end
                evidence = {case=R.case, editor=editor, cleanUI=true, noP4=true, automaticRestoration=false,
                    placement=placement, baseline=actual, repairStarts=0, repairBegins=0, repairEffects=0, progress=progress, mechanics=mechanics}
                actions.front = read(queue, player, item(player, 'front'))
                phaseTo('front')
            elseif phase == 'front' then
                if queue.current == actions.front and live(actions.front) then progress.front = true; submit(player, queue) end
            elseif phase == 'swap' then
                assert(pending(queue, actions.repair) and pending(queue, actions.donor)
                    and evidence.repairStarts == 0 and evidence.repairBegins == 0 and evidence.repairEffects == 0, 'unpaid repair or donor left the pending queue')
                for _, name in ipairs({'uninstall', 'install'}) do
                    if queue.current == actions[name] and live(actions[name]) then progress[name] = true end
                end
                if queue.current ~= actions.gate or not live(actions.gate) then return end
                local startingPage = ids.baseline.readers.gate
                local ratio = startingPage.pages / startingPage.total
                local delta = actions.gate:getJobDelta()
                local elapsed = math.max(0, (delta - ratio) / (1 - ratio))
                assert(elapsed < 0.75, 'replacement did not settle within the native reader safety window')
                local actual = R.snapshot(player, ids, not host and authority or nil)
                if not R.matchesSwap(actual, R.expected(ids, false)) or #mechanics < 2 then return end
                local part = assert(R.part(player, ids, not host and authority or nil))
                local stale = actions.repair
                assert(stale.vehiclePart == part and stale.vehicle == part:getVehicle()
                    and stale.item ~= part:getInventoryItem() and stale.item:getID() == ids.items.old
                    and part:getInventoryItem():getID() == ids.items.replacement, 'repair target is not the displaced original')
                evidence.gate = {id=actions.gate.item:getID(), delta=delta, elapsed=elapsed, current=true}
                evidence.swap, evidence.stale = actual, edit(queue, 'cross', true)
                evidence.staleItem = stale.item:getID()
                -- This must run even when the probe unexpectedly allows the
                -- move. The still-running gate keeps both tested rows unpaid.
                assert(pending(queue, actions.donor) and pending(queue, stale), 'probe touched native admission')
                queue:removeFromQueue(actions.donor)
                if editor then
                    local cancelled, reason = toolkit.ActionQueue.cancelOperation(queue, stale)
                    evidence.cancellation = {method='editor', accepted=cancelled, reason=reason or false}
                    if not cancelled and pending(queue, stale) then queue:removeFromQueue(stale) end
                else
                    queue:removeFromQueue(stale)
                    evidence.cancellation = {method='fixture', accepted=queue:indexOf(stale) == -1, reason=false}
                end
                assert(queue.current == actions.gate and queue:indexOf(stale) == -1
                    and queue:indexOf(actions.donor) == -1 and pending(queue, actions.cross), 'cleanup touched retained work')
                evidence.retained = observedOrder(queue)
                R.raw('CUT', {case=R.case, gate=evidence.gate, stale=evidence.stale, cancellation=evidence.cancellation,
                    retained=evidence.retained, repairStarts=evidence.repairStarts, repairBegins=evidence.repairBegins, repairEffects=evidence.repairEffects})
                phaseTo('tail')
            elseif phase == 'tail' then
                if queue.current == actions.cross and live(actions.cross) then progress.cross = true end
                if #queue.queue ~= 0 or player:hasTimedActions() then return end
                evidence.after = assert(R.snapshot(player, ids, not host and authority or nil))
                assert(R.same(evidence.after, R.expected(ids, true)), 'retained reader or native physical invariants differ')
                assert(progress.cross and evidence.repairStarts == 0 and evidence.repairBegins == 0 and evidence.repairEffects == 0, 'cross did not run or stale repair reached native lifecycle')
                if host then
                    phaseTo('verify-wait')
                    request('Verify')
                else
                    final = assert(R.snapshot(player, ids, authority))
                    R.raw('AUTHORITY', final)
                    phaseTo('done')
                end
            elseif phase == 'verify-wait' then
                if final then phaseTo('done') end
            elseif phase == 'done' then
                assert(R.same(evidence.after, final), 'client post-state differs from game authority')
                evidence.authority = final
                R.raw('EVIDENCE', evidence)
                R.raw('COMPLETE', {cases={R.case}})
                player:getModData().P4TidyUpMeister = originalRestoration
                done = true
            end
        end)
        if not ok then
            done = true
            -- Abort the disposable queue before a failing assertion can let the
            -- stale native row pass the reader. No native action is completed here.
            if phase == 'front' or phase == 'swap' then ISTimedActionQueue.clear(player) end
            if modifiedRestoration then player:getModData().P4TidyUpMeister = originalRestoration end
            print('[QUEUE_TEST] FAIL vehicle-part-restoration repair client ' .. tostring(problem))
            R.raw('FAILED', {phase=phase, error=tostring(problem), evidence=evidence or false})
        end
    end)
end

return Client
