local started = false
local done = false
local sent = false
local accepted = false
local since
local stable

local function snapshot(player)
    return {
        name = player:getUsername(),
        id = player:getOnlineID(),
        role = player:getRole():getName(),
        endurance = player:isUnlimitedEndurance(),
        ammo = player:isUnlimitedAmmo(),
        god = player:isExtraInfoFlagSet(CheatType.GOD_MODE),
        noclip = player:isExtraInfoFlagSet(CheatType.NO_CLIP),
    }
end

local function expected(row)
    return row.id >= 0
        and row.role == 'queue_join_' .. row.name
        and row.god == (row.name == 'client1')
        and row.noclip == (row.name == 'client2')
        and row.endurance == (row.name == 'client1')
        and row.ammo == (row.name == 'client2')
end

Events.OnServerCommand.Add(function(module, command, args)
    if module ~= 'ExtraInfoJoinTest' then return end
    if command == 'Accepted' then
        accepted = true
    elseif command == 'Failed' then
        done = true
        print('[QUEUE_TEST] FAIL extra-info-join server ' .. tostring(args.error))
    end
end)

require('QueuePreflight').onGameStart(Events, function()
    started = true
    since = getTimestampMs()
end)

require('QueuePreflight').onTick(Events, function()
    if not started or done then return end
    local ok, problem = pcall(function()
        assert(getTimestampMs() - since < 90000, 'ordinary join flags did not converge')
        if accepted then
            done = true
            print('[EXTRA_INFO_JOIN] COMPLETE case=ordinary-join')
            return
        end
        if sent then return end
        local own = getPlayer()
        if not own or own:isDead() then return end
        local players = getOnlinePlayers()
        local rows = {}
        for i = 0, players:size() - 1 do
            local player = players:get(i)
            local name = player:getUsername()
            if name == 'client1' or name == 'client2' then
                rows[name] = snapshot(player)
            end
        end
        if not rows.client1 or not rows.client2
            or not expected(rows.client1) or not expected(rows.client2) then
            stable = nil
            return
        end
        assert(rows.client1.id ~= rows.client2.id, 'native actor identities overlap')
        stable = stable or getTimestampMs()
        if getTimestampMs() - stable < 1000 then return end
        print('[EXTRA_INFO_JOIN] OBSERVED ' .. require('QueueHealthEvents').encode({
            actor = own:getUsername(),
            players = rows,
        }))
        sendClientCommand('ExtraInfoJoinTest', 'Observed', {players = rows})
        sent = true
    end)
    if not ok then
        done = true
        print('[QUEUE_TEST] FAIL extra-info-join ' .. tostring(problem))
    end
end)
