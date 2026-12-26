local F = require 'VehicleDoorsFixture'
Events.OnClientCommand.Add(function(module, command, player, args)
    if module ~= 'VehiclePoseTest' then return end
    local ok,err=pcall(function()
        assert(player:getUsername()=='client1')
        if command=='prepare' then
            local spawned=F.prepare(player)
            sendServerCommand(player,module,'vehicle',{id=spawned})
        elseif command=='check' then
            local v=assert(F.vehicle)
            assert(v:getId()==args.id)
            assert(v:getSeat(player)==args.seat, 'Authoritative seat mismatch')
            assert(player:getVehicle()==(args.seat>=0 and v or nil), 'Authoritative vehicle mismatch')
            assert(vehicleStartupContents(v)==args.contents, 'Vehicle container item IDs/types differ between server and client')
            print('[VEHICLE_POSE] CONTENTS ' .. args.name .. ' ' .. args.contents)
            print('[VEHICLE_POSE] AUTHORITY ' .. args.name)
            sendServerCommand(player,module,'checked',{name=args.name})
        end
    end)
    if not ok then print('[VEHICLE_POSE] FAIL server ' .. tostring(err)) end
end)
