local Server = {}
function Server.start(config)
    local R = require 'QueueVehicleRepairIdentity'
    local Placement = require 'QueueEnergyPlacement'

    local state, phase, pending = {}, 'Layout', nil

    local function fail(player, problem)
        print('[QUEUE_TEST] FAIL vehicle-part-restoration repair authority ' .. tostring(problem))
        pending, phase = nil, 'failed'
        sendServerCommand(player, R.module, 'Failed', {error=tostring(problem)})
    end

    Events.OnClientCommand.Add(function(module, command, player, args)
        if module ~= R.module then return end
        local ok, problem = pcall(function()
            assert(player:getUsername() == 'client1' and player:getOnlineID() >= 0 and args.case == R.case
                and command == phase and not pending and (not state.player or state.player == player),
                'foreign repair identity request')
            pending = {player=player, since=getTimestampMs()}
            if command == 'Prepare' then
                pending.arrival = Placement.observeCentered(player, state.layout.placement)
            elseif command == 'Verify' then
                assert(args.vehicleId == state.ids.vehicleId and args.old == state.ids.items.old
                    and args.replacement == state.ids.items.replacement, 'foreign hood identities')
            end
        end)
        if not ok then fail(player, problem) end
    end)

    Events.OnTick.Add(function()
        if not pending and (phase ~= 'Verify' or state.swapObserved) then return end
        local player = pending and pending.player or state.player
        local ok, problem = pcall(function()
            if phase == 'Verify' and not state.swapObserved then
                local ids = state.ids
                local part = R.part(player, ids, state)
                local fitted = part and part:getInventoryItem()
                if part and not fitted then state.vacancyObserved = true end
                if fitted and fitted:getID() == ids.items.replacement then
                    local snapshot = R.snapshot(player, ids, state)
                    if snapshot and R.same(R.physical(snapshot), state.expectedSwap) then
                        R.raw('AUTHORITY_SWAP', {identity=R.hostIdentity(player, ids), snapshot=snapshot,
                            beforeVerify=not pending, vacancyObserved=state.vacancyObserved == true})
                        state.swapObserved = true
                    end
                end
            end
            if not pending then return end
            assert(getTimestampMs() - pending.since < 30000, 'repair authority timeout ' .. phase)
            if phase == 'Layout' then
                state.layout = R.layout(state, player)
                if not state.layout then return end
                R.raw('LAYOUT', state.layout)
                sendServerCommand(player, R.module, 'Layout', state.layout)
                phase = 'Prepare'
            elseif phase == 'Prepare' then
                local proof = Placement.poll(pending.arrival)
                if not proof then return end
                state.ids = R.prepare(state, player, state.layout, proof, R.repairSource(config))
                state.player = player
                state.ids.hostIdentity = R.hostIdentity(player, state.ids)
                state.expectedSwap = R.physical(R.expected(state.ids, false))
                R.raw('PREPARED', state.ids)
                sendServerCommand(player, R.module, 'Prepared', state.ids)
                phase = 'Verify'
            elseif phase == 'Verify' then
                local snapshot = R.snapshot(player, state.ids, state)
                if not R.same(snapshot, R.expected(state.ids, true)) then return end
                assert(state.swapObserved, 'authority swap was not observed')
                local receipt = {identity=R.hostIdentity(player, state.ids), snapshot=snapshot}
                R.raw('AUTHORITY', receipt)
                sendServerCommand(player, R.module, 'Verified', receipt)
                phase = 'done'
            end
            pending = nil
        end)
        if not ok then fail(player, problem) end
    end)
end
return Server
