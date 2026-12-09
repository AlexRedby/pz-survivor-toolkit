if not isServer() or require('QueueTestSelection').cases[1]~='dashboard-radio-media' then return end
local F = require 'QueueDashboardRadio'
local phases = {'ready','insert','stop-eject','eject','stop-insert','manual-insert'}
local ids, actor, ordinal = nil, nil, 1

Events.OnClientCommand.Add(function(module, command, player)
    if module~=F.module then return end
    local ok, err=pcall(function()
        assert(player:getUsername()=='client1', 'wrong radio test actor')
        if command=='prepare' then
            assert(not actor, 'duplicate radio fixture seed')
            actor, ids=player, F.seed(player)
            F.log('SEED',ids)
            sendServerCommand(player,module,'seed',ids)
            return
        end
        assert(player==actor and command==phases[ordinal], 'radio checkpoint order differs')
        local row=assert(F.snapshot(player,ids),'authority radio snapshot unavailable')
        F.log('AUTHORITY',{phase=command,state=row})
        sendServerCommand(player,module,'verified',{phase=command})
        ordinal=ordinal+1
    end)
    if not ok then
        F.log('FAIL',{error=tostring(err)})
        sendServerCommand(player,module,'failed',{error=tostring(err)})
    end
end)
