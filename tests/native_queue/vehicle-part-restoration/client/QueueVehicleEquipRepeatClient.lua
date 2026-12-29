require 'ISUI/ISWorldObjectContextMenu'
require 'TimedActions/ISEquipWeaponAction'
require 'TimedActions/ISInventoryTransferAction'

local E = require 'QueueVehicleEquipRepeat'
local Preflight = require 'QueuePreflight'
local Client = {}
local order = {'paid', 'first', 'repeatEquip', 'tail'}

local function source(callback)
    return getFilenameOfClosure(callback):gsub('\\', '/')
end

function Client.start(config)
    local toolkit = PZSurvivorToolkit
    local editor, host = config.mode == 'toolkit', config.kind == 'mp'
    local phase, since, quiet, done = 'setup', getTimestampMs(), nil, false
    local player, queue, prepared, authority, failure, original, configured
    local actions, tracked, tokens, evidence = {}, {}, {}, {case=E.case, editor=editor, rows={}}

    local function phaseTo(value)
        phase, since = value, getTimestampMs()
    end

    local function snapshot()
        return E.snapshot(player, prepared.ids)
    end

    local function observe(action, event, succeeded)
        local row = tracked[action]
        if not row or phase ~= 'running' then return end
        assert(toolkit.Settings.actionQueue() == editor, 'repeated equip mode changed')
        row.events[#row.events + 1] = {event=event, succeeded=succeeded, time=getTimestampMs(), effect=snapshot()}
        return true
    end

    assert(toolkit.ActionQueueLifecycle.registerObserver('vehicle-repeated-wrench-test', {
        started=function(action) observe(action, 'admit') end,
        begin=function(action, boundary) return observe(action, boundary .. '-begin') end,
        finish=function(action, boundary, succeeded) observe(action, boundary .. '-finish', succeeded == true) end,
    }))

    Events.OnServerCommand.Add(function(module, command, args)
        if done then return end
        if module == E.module then
            if command == 'Prepared' and phase == 'prepare' then prepared = args
            elseif command == 'Verified' and phase == 'authority' then authority = args
            elseif command == 'Failed' then failure = args.error end
        elseif module == 'PZSurvivorToolkitActions' and command == 'State' and player
                and args.protocol == 1 and args.player == player:getOnlineID() and args.kind == 'ISEquipWeaponAction'
                and type(args.token) == 'string' and #args.token == 36 then
            local row = tokens[args.token]
            if args.state == 'started' then
                for _, name in ipairs({'first', 'repeatEquip'}) do
                    local action = actions[name]
                    if action and action.toolkitNativeKind == args.kind and action.toolkitNativeTransaction == args.transaction then
                        if row then return end
                        row = tracked[action]
                    end
                end
                if row then tokens[args.token] = row end
            end
            if row and (args.state == 'started' or row.wire[1].transaction == args.transaction) then
                row.wire[#row.wire + 1] = {state=args.state, token=args.token, transaction=args.transaction, player=args.player}
            end
        end
    end)

    local function track(name, action)
        local row = {type=action.Type, item=action.item:getID(), constructor=source(action.new), events={}, wire={}}
        actions[name], tracked[action], evidence.rows[name] = action, row, row
        return row
    end

    local function submit(items)
        local root, destination = player:getInventory(), items.bag:getItemContainer()
        local function transfer(name)
            local action = ISInventoryTransferAction:new(player, items[name], root, destination)
            track(name, action)
            ISTimedActionQueue.add(action)
            assert(action.srcContainer == root and action.destContainer == destination, 'wrong transfer endpoints')
        end
        local function equip(name)
            local before = #queue.queue
            local primary = player:getPrimaryHandItem()
            assert(primary ~= items.wrench, 'wrench already held at equip submission')
            assert(ISWorldObjectContextMenu.equip(player, primary, items.wrench, true) == items.wrench, 'wrong stock equip selection')
            local action = queue.queue[before + 1]
            assert(#queue.queue == before + 1 and getmetatable(action) == ISEquipWeaponAction
                and action.item == items.wrench and action.primary and not action.twoHands and not action.action,
                'stock menu did not leave one pending exact equip')
            local row = track(name, action)
            row.primary, row.twoHands = true, false
        end
        phaseTo('running')
        transfer('paid')
        equip('first')
        equip('repeatEquip')
        transfer('tail')
        assert(queue.current == actions.paid and #queue.queue == #order and actions.first ~= actions.repeatEquip,
            'repeated equip queue shape differs')
        for index, name in ipairs(order) do assert(queue.queue[index] == actions[name], 'repeated equip order differs') end
        evidence.order = order
        evidence.producer = source(ISWorldObjectContextMenu.equip)
    end

    local started = false
    Preflight.onGameStart(Events, function() started = true; phaseTo('setup') end)
    Preflight.onTick(Events, function()
        if not started or done or not getPlayer() then return end
        local ok, problem = pcall(function()
            assert(not failure, failure)
            assert(getTimestampMs() - since < 90000, 'repeated equip timed out at ' .. phase)
            if phase == 'setup' then
                player = getPlayer()
                if isClient() ~= host or host and (player:getOnlineID() < 0 or player:getUsername() ~= 'client1') then return end
                queue = ISTimedActionQueue.getTimedActionQueue(player)
                assert(#queue.queue == 0 and not player:hasTimedActions() and not player:isTimedActionInstant(), 'fixture actor is busy or instant')
                assert(not getActivatedMods():contains('P4TidyUpMeister'), 'stand requires no P4')
                player:setGodMod(true)
                player:setGhostMode(true)
                player:setAutoDrink(false)
                getCore():setOptionAutoDrink(false)
                getCore():setOptionPauseOnFocusloss(false)
                PZAPI.ModOptions:getOptions('PZSurvivorToolkit'):getOption('ActionQueue'):setValue(editor)
                local data = player:getModData()
                original, configured = data.P4TidyUpMeister, true
                data.P4TidyUpMeister = {doNotReequip=true}
                assert(toolkit.Settings.actionQueue() == editor and not toolkit.Settings.automaticRestoration(player), 'fixture settings differ')
                phaseTo('prepare')
                if host then sendClientCommand(E.module, 'Prepare', {case=E.case})
                else prepared = E.prepare(player); E.raw('PREPARED', prepared) end
            elseif phase == 'prepare' then
                if not prepared then return end
                local state, items = snapshot()
                for key, row in pairs(state.items) do
                    if row.copies ~= 1 or row.source ~= 'root' or row.type ~= prepared.baseline.items[key].type then return end
                end
                if state.primary ~= prepared.baseline.primary or state.secondary ~= prepared.baseline.secondary then return end
                evidence.baseline = state
                submit(items)
            elseif phase == 'running' then
                local current = queue.current
                local row = tracked[current]
                if row and not row.nativeStarted and current.action and current:isStarted() then
                    row.nativeStarted = true
                    observe(current, 'running')
                end
                if #queue.queue ~= 0 or player:hasTimedActions() then quiet = nil; return end
                quiet = quiet or getTimestampMs()
                if getTimestampMs() - quiet < 2500 then return end
                for name, action in pairs(actions) do
                    local native = action.action
                    evidence.rows[name].nativeEnd = native and {
                        started=native:isStarted(), finished=native:finished(), forced=native:isForceComplete(),
                    } or false
                end
                evidence.after = snapshot()
                E.raw('LOCAL', evidence.after)
                phaseTo('authority')
                if host then sendClientCommand(E.module, 'Verify', {case=E.case, wrench=prepared.ids.wrench})
                else authority = snapshot(); E.raw('AUTHORITY', authority) end
            elseif phase == 'authority' and authority then
                evidence.authority = authority
                E.raw('EVIDENCE', evidence)
                E.raw('COMPLETE', {cases={E.case}})
                player:getModData().P4TidyUpMeister = original
                done = true
            end
        end)
        if not ok then
            done = true
            if configured then player:getModData().P4TidyUpMeister = original end
            if phase == 'running' then ISTimedActionQueue.clear(player) end
            print('[QUEUE_TEST] FAIL vehicle-part-restoration repeated equip client ' .. tostring(problem))
            E.raw('FAILED', {phase=phase, error=tostring(problem), evidence=evidence})
        end
    end)
end

return Client
