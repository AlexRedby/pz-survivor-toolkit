if not isServer() then return end
local F = require 'QueueVehiclePartRestoration'
local Placement = require 'QueueEnergyPlacement'
local Json = require 'QueueHealthEvents'
local config = require 'QueueTestSelection'
if config.cases[1] == 'repair-installed-identity' then
    require('QueueVehicleRepairIdentityServer').start(config)
    return
end
if config.cases[1] == 'equip-repeated-wrench' then
    require('QueueVehicleEquipRepeatServer').start()
    return
end
local index, state, previous, pending = 1, nil, nil, nil
local function raw(name, value) print('[VEHICLE_PART_RESTORATION] ' .. name .. ' ' .. Json.encode(value)) end
local function fail(player, problem)
    print('[QUEUE_TEST] FAIL vehicle-part-restoration server ' .. tostring(problem))
    sendServerCommand(player, 'VehiclePartRestorationTest', 'Failed', {error=tostring(problem)})
    pending = nil
end
Events.OnClientCommand.Add(function(module, command, player, args)
    if module ~= 'VehiclePartRestorationTest' then return end
    local ok, problem = pcall(function()
        assert(player:getUsername() == 'client1' and args.case == config.cases[index] and not pending, 'actor/order differs')
        assert(command == 'Layout' or command == 'Prepare' or command == 'Verify', 'foreign request')
        if command == 'Verify' then assert(state and args.attempt == state.ids.attempt, 'foreign trial result request') end
        pending = {command=command, player=player, args=args, since=getTimestampMs()}
        if command == 'Prepare' then pending.arrival = Placement.observeCentered(player, args.layout.placement) end
    end)
    if not ok then fail(player, problem) end
end)
Events.OnTick.Add(function()
    if not pending then return end
    local player = pending.player
    local ok, problem = pcall(function()
        assert(getTimestampMs() - pending.since < 25000, 'authority timeout ' .. pending.command)
        if pending.command == 'Layout' then
            local layout = F.layout(player, pending.args.case)
            if not layout then return end
            raw('LAYOUT', layout)
            sendServerCommand(player, 'VehiclePartRestorationTest', 'Layout', layout)
            pending = nil
        elseif pending.command == 'Prepare' then
            local proof = Placement.poll(pending.arrival)
            if not proof then return end
            state = F.prepare(player, pending.args.case, pending.args.layout, proof, previous)
            previous = nil
            raw('PREPARED', state.ids)
            sendServerCommand(player, 'VehiclePartRestorationTest', 'Prepared', state.ids)
            pending = nil
        else
            local final = F.verify(state)
            if not final then return end
            raw('AUTHORITY', final)
            sendServerCommand(player, 'VehiclePartRestorationTest', 'Verified', final)
            previous, state, pending = state, nil, nil
            if not previous.ids.failedAttempt or final.nativeOutcome == 'undamaged-failure' then index = index + 1 end
        end
    end)
    if not ok then fail(player, problem) end
end)
