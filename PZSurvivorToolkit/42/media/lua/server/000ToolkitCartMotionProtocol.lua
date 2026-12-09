if not isServer() or not getActivatedMods():contains("SaucedCarts") then return end

-- Reply to the native command sender. This only reports local patch support;
-- equipment, cart identity and speed are still checked by the server.
local protocol = "PZSTCartMotion"
local command = "MovementV1"
Events.OnClientCommand.Add(function(module, name, actor, args)
    if module ~= protocol or name ~= command or not actor or type(args) ~= "table" then return end
    local serial = args.serial
    if type(serial) ~= "number" or serial < 1 or serial > 2147483647 or serial ~= math.floor(serial)
        or getPlayerByOnlineID(actor:getOnlineID()) ~= actor then return end
    sendServerCommand(actor, protocol, command, {
        serial = serial, actor = actor:getOnlineID(),
        supported = toolkitCartMotionSupported ~= nil and toolkitCartMotionSupported(true) == true,
    })
end)
