-- The client and server match the same native action before reporting its hand state.
local config = require 'QueueTestSelection'
local Point = { enabled = config.options and config.options.equip_host_observation == true }
if Point.enabled then
    assert(config.kind == 'mp' and config.cases[1] == 'equip-edit', 'Host hand point needs the Equip bank')
end

function Point.matches(point, query)
    return type(point) == 'table' and point.schema == 1 and point.scope == 'server-native-active-action-point'
        and point.player == query.player and point.transaction == query.transaction and point.token == query.token
        and point.kind == query.kind and point.state == 'accepted' and point.packetCorrelated == false
        and point.rootMembershipVerified == false and point.effectsVerified == false and point.editAuthority == false
end

return Point
