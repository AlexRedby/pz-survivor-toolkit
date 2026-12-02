local Point = require 'QueueEquipHostPoint'
if not isServer() or not Point.enabled then return end

local JSON = require 'QueueHealthEvents'
local pending, observed, failure
local function guard(player, fn)
    local ok, reason = pcall(fn)
    if not ok then
        failure = tostring(reason)
        pending = nil
        print('[QUEUE_TEST] FAIL magazine-unload equip-edit server hand point ' .. failure)
        sendServerCommand(player, 'EquipEditTest', 'Failed', {error = failure})
    end
end

Events.OnClientCommand.Add(function(module, command, player, args)
    if module ~= 'EquipEditPointTest' or command ~= 'Observe' or failure then return end
    guard(player, function()
        assert(not pending and not observed, 'duplicate Host hand point query')
        assert(player:getUsername() == 'client1' and type(args) == 'table' and args.segment == 'reorder-two'
            and args.player == player:getOnlineID() and args.kind == 'ISReadABook', 'unexpected Host hand point actor')
        pending = {player = player, args = args, since = getTimestampMs()}
    end)
end)

Events.OnTick.Add(function()
    if not pending then return end
    guard(pending.player, function()
        assert(toolkitNativeHandStateApiMatches and toolkitNativeHandStateApiMatches(toolkitNativeHandState),
            'native hand point API unavailable')
        local point = toolkitNativeHandState(pending.player, pending.args.transaction, pending.args.token)
        if not point then
            assert(getTimestampMs() - pending.since < 10000, 'Host action point unavailable')
            return
        end
        assert(Point.matches(point, pending.args), 'server hand point action mismatch')
        local value = {segment = pending.args.segment, query = pending.args, point = point}
        print('[EQUIP_EDIT] HAND_POINT ' .. JSON.encode(value))
        sendServerCommand(pending.player, 'EquipEditPointTest', 'Observed', value)
        pending = nil
        observed = true
    end)
end)
