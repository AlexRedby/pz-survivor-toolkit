if not isServer() then return end

local observed = {}
local finished = false

Events.OnClientCommand.Add(function(module, command, player, args)
    if module ~= 'ExtraInfoJoinTest' then return end
    local ok, problem = pcall(function()
        assert(not finished and command == 'Observed', 'unexpected join fixture command')
        local actor = player:getUsername()
        assert((actor == 'client1' or actor == 'client2') and not observed[actor],
            'foreign or duplicate observation')
        assert(type(args) == 'table' and type(args.players) == 'table', 'join observation missing')
        local serverPlayers = {}
        for _, name in ipairs({'client1', 'client2'}) do
            local row = args.players[name]
            assert(type(row) == 'table' and type(row.id) == 'number', 'missing online identity')
            local authority = getPlayerByOnlineID(row.id)
            assert(authority and authority:getUsername() == name and row.name == name,
                'online ID points to the wrong actor')
            local state = {
                name = authority:getUsername(), id = authority:getOnlineID(),
                role = authority:getRole():getName(),
                endurance = authority:isUnlimitedEndurance(), ammo = authority:isUnlimitedAmmo(),
                god = authority:isExtraInfoFlagSet(CheatType.GOD_MODE),
                noclip = authority:isExtraInfoFlagSet(CheatType.NO_CLIP),
            }
            assert(row.role == 'queue_join_' .. name and row.role == state.role, 'authority join role differs')
            assert(row.endurance == (name == 'client1') and row.ammo == (name == 'client2')
                and row.god == (name == 'client1') and row.noclip == (name == 'client2'),
                'client join flags differ')
            assert(state.endurance == row.endurance and state.ammo == row.ammo
                and state.god == row.god and state.noclip == row.noclip, 'authority join flags changed')
            serverPlayers[name] = state
        end
        observed[actor] = player
        if observed.client1 and observed.client2 then
            finished = true
            print('[EXTRA_INFO_JOIN] AUTHORITY ' .. require('QueueHealthEvents').encode({players = serverPlayers}))
            for _, peer in pairs(observed) do
                sendServerCommand(peer, module, 'Accepted', {})
            end
        end
    end)
    if not ok then
        print('[QUEUE_TEST] FAIL extra-info-join server ' .. tostring(problem))
        sendServerCommand(player, module, 'Failed', {error = tostring(problem)})
    end
end)
