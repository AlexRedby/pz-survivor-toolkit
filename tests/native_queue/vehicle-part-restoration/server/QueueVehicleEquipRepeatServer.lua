local E = require 'QueueVehicleEquipRepeat'
local Server = {}

function Server.start()
    local prepared, actor, finished
    Events.OnClientCommand.Add(function(module, command, player, args)
        if module ~= E.module then return end
        local ok, problem = pcall(function()
            assert(player:getUsername() == 'client1' and args.case == E.case and not finished, 'foreign repeated equip request')
            if command == 'Prepare' then
                assert(not prepared, 'repeated equip fixture already prepared')
                actor, prepared = player, E.prepare(player)
                E.raw('PREPARED', prepared)
                sendServerCommand(player, E.module, 'Prepared', prepared)
            else
                assert(command == 'Verify' and prepared and player == actor
                    and args.wrench == prepared.ids.wrench, 'foreign repeated equip verification')
                local result = E.snapshot(player, prepared.ids)
                E.raw('AUTHORITY', result)
                sendServerCommand(player, E.module, 'Verified', result)
                finished = true
            end
        end)
        if not ok then
            finished = true
            print('[QUEUE_TEST] FAIL vehicle-part-restoration repeated equip authority ' .. tostring(problem))
            sendServerCommand(player, E.module, 'Failed', {error=tostring(problem)})
        end
    end)
end

return Server
