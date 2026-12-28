local Server = {}
function Server.start()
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
            assert(player:getUsername() == 'client1' and args.case == R.case and command == phase and not pending,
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
        if not pending then return end
        local player = pending.player
        local ok, problem = pcall(function()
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
                state.ids = R.prepare(state, player, state.layout, proof)
                R.raw('PREPARED', state.ids)
                sendServerCommand(player, R.module, 'Prepared', state.ids)
                phase = 'Verify'
            elseif phase == 'Verify' then
                local snapshot = R.snapshot(player, state.ids, state)
                if not R.same(snapshot, R.expected(state.ids, true)) then return end
                R.raw('AUTHORITY', snapshot)
                sendServerCommand(player, R.module, 'Verified', snapshot)
                phase = 'done'
            end
            pending = nil
        end)
        if not ok then fail(player, problem) end
    end)
end
return Server
