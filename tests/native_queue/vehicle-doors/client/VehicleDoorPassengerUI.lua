-- Real installed passenger dashboard, native widget events and native hit tests.
-- Does not move the OS pointer, focus or windows; this is not physical-input coverage.
local P = {}
function P.start()
    local F = require 'VehicleDoorsFixture'
    local YD = require 'YourDash/DashboardCore'
    local config = require 'VehicleDoorPassengerConfig'
    local videoSince
    local stage, scale, nextAt, failed, v = 'prepare', 1, 0, false, nil
    local function pass(name) print('[VEHICLE_DOORS] PASS ' .. name) end
    local function dash() return assert(YourDashPassengerDashboard.instances[0], 'passenger dashboard missing') end
    local function seated()
        assert(getPlayer():getVehicle() == v and v:getSeat(getPlayer()) == 1, 'passenger seat changed')
        assert(v:getPassengerDoor(1) == v:getPartById('DoorFrontRight'), 'wrong passenger door')
        assert(v:getPartById('DoorFrontLeft'):getDoor():isOpen(), 'driver door changed')
    end
    local function queue() return ISTimedActionQueue.getTimedActionQueue(getPlayer()).queue end
    local function tag(state) return 'passenger_' .. YD.GetScaleKey() .. '_' .. state end
    local function shot(state)
        getCore():TakeFullScreenshot('vehicle-doors-' .. tag(state) .. '.png')
        print('[VEHICLE_DOORS] CAPTURE ' .. tag(state) .. ' elapsedMs=' .. (getTimestampMs() - (videoSince or 0)))
    end
    local function overlap(a, b)
        return a:getX() < b:getX() + b:getWidth() and b:getX() < a:getX() + a:getWidth()
            and a:getY() < b:getY() + b:getHeight() and b:getY() < a:getY() + a:getHeight()
    end
    local function hit(button)
        local panel = dash()
        assert(panel:getIsVisible() and UIManager.getUI():contains(panel.javaObject), 'passenger dashboard not managed')
        assert(button:getIsVisible(), 'visible button missing')
        local x, y, w, h = button:getAbsoluteX(), button:getAbsoluteY(), button:getWidth(), button:getHeight()
        assert(w > 0 and h > 0 and x >= 0 and y >= 0 and x + w <= getCore():getScreenWidth()
            and y + h <= getCore():getScreenHeight(), 'button outside viewport')
        assert(button:getX() >= 0 and button:getY() >= 0 and button:getX() + w <= panel:getWidth()
            and button:getY() + h <= panel:getHeight(), 'button outside parent hit bounds')
        for _, point in ipairs({{1, 1}, {w - 1, 1}, {1, h - 1}, {w - 1, h - 1}, {w / 2, h / 2}}) do
            assert(panel:isPointOver(x + point[1], y + point[2]) and button:isPointOver(x + point[1], y + point[2]),
                'native hit-test rejected visible button')
        end
        for _, child in pairs(panel:getChildren()) do
            if child ~= button and child:getIsVisible() then
                assert(not overlap(button, child), 'button overlaps visible passenger child ' .. tostring(child.Type))
            end
        end
        -- Native point testing also considers roots above this dashboard. Record
        -- its managed stack order, and reject any later visible root at the click.
        local stack, found = UIManager.getUI(), false
        for index = 0, stack:size() - 1 do
            local root = stack:get(index)
            if root == panel.javaObject then found = true
            elseif found and root:isVisible() then
                assert(not root:isPointOver(x + w / 2, y + h / 2), 'later UI root covers button center')
            end
        end
        print('[VEHICLE_DOORS] HIT ' .. tag(stage) .. ' x=' .. x .. ' y=' .. y .. ' w=' .. w .. ' h=' .. h)
    end
    local function click(button)
        hit(button)
        local x, y = button:getWidth() / 2, button:getHeight() / 2
        button:onMouseDown(x, y)
        button:onMouseUp(x, y)
    end
    local function later(value) stage = value; nextAt = getTimestampMs() + 900 end
    local function run()
        local player = getPlayer()
        if stage == 'prepare' then
            assert(YourDashPassengerDashboard and #YD.TEXTURE_SIZES == 4, 'installed passenger sizes changed; review fixture')
            if SurvivalGuide and SurvivalGuide.instance then SurvivalGuide.instance:onClose() end
            F.prepare(player); v = F.vehicle
            v:enter(1, player); v:setCharacterPosition(player, 1, 'inside')
            triggerEvent('OnEnterVehicle', player)
            seated(); pass('passenger-seat')
            if config.video then
                assert(type(toolkitVideoStart) == 'function' and toolkitVideoStart(config.output, config.ffmpeg), 'UI recording unavailable')
                videoSince = getTimestampMs()
            end
            YD.SetTextureSizeIndex(scale); later('expanded')
        elseif stage == 'expanded' then
            seated()
            local panel, button = dash(), assert(dash().pzstCloseDoorButton)
            assert(YD.GetScaleKey() == YD.TEXTURE_SIZES[scale].key and not panel.__paxRetracted)
            assert(panel.__YourDashScaleKey == YD.GetScaleKey(), 'unsettled dashboard scale')
            local side = assert(panel.paxMoveSeatBtn, 'native move-to-driver button missing')
            assert(side:getWidth() == ({24, 33, 44, 64})[scale] and button:getWidth() == side:getWidth()
                and button:getHeight() == side:getHeight(), 'incorrect actual passenger shortcut scale')
            assert(button.enable and button.tooltip == getText('ContextMenu_Close_door'), 'open passenger close unavailable')
            hit(button); shot('expanded'); pass(tag('expanded'))
            click(panel.paxToggleBtn); later('retracted')
        elseif stage == 'retracted' then
            seated()
            local panel, button = dash(), dash().pzstCloseDoorButton
            assert(panel.__paxRetracted and not button:getIsVisible() and not button.enable, 'retracted Close Door must be hidden/disabled')
            assert(not button:isPointOver(button:getAbsoluteX() + button:getWidth() / 2,
                button:getAbsoluteY() + button:getHeight() / 2), 'hidden Close Door still hit-testable')
            local before = #queue()
            button:onMouseDown(button:getWidth() / 2, button:getHeight() / 2)
            button:onMouseUp(button:getWidth() / 2, button:getHeight() / 2)
            assert(#queue() == before and v:getPassengerDoor(1):getDoor():isOpen(), 'hidden button acted')
            shot('retracted'); pass(tag('retracted'))
            click(panel.paxToggleBtn); later('restored')
        elseif stage == 'restored' then
            seated()
            local panel, button = dash(), dash().pzstCloseDoorButton
            assert(not panel.__paxRetracted and button.enable and v:getPassengerDoor(1):getDoor():isOpen())
            hit(button); shot('restored'); pass(tag('restored'))
            click(button)
            local count = 0
            for _, action in ipairs(queue()) do
                if action.Type == 'ISCloseVehicleDoor' then
                    count = count + 1
                    assert(action.vehicle == v and action.part == v:getPassengerDoor(1), 'action targets wrong door')
                end
            end
            assert(count == 1, 'visible button did not queue exact passenger close')
            later('closing')
        elseif stage == 'closing' then
            seated()
            if #queue() > 0 or v:getPassengerDoor(1):getDoor():isOpen() then return end
            later('closed')
        elseif stage == 'closed' then
            seated()
            local button = dash().pzstCloseDoorButton
            assert(button:getIsVisible() and not button.enable, 'closed door button not disabled')
            hit(button); shot('closed'); pass(tag('closed'))
            scale = scale + 1
            if scale <= #YD.TEXTURE_SIZES then
                v:getPassengerDoor(1):getDoor():setOpen(true)
                YD.SetTextureSizeIndex(scale); later('expanded')
            else
                if config.video then assert(toolkitVideoStop()); later('video')
                else stage = 'complete'; print('[VEHICLE_DOORS] COMPLETE passenger-ui') end
            end
        elseif stage == 'video' then
            local status = toolkitVideoStatus()
            assert(status.state ~= 'failed', 'UI recording failed')
            if status.state ~= 'completed' then return end
            print('[VEHICLE_DOORS] VIDEO complete file=' .. tostring(status.file) .. ' frames=' .. tostring(status.frames))
            stage = 'complete'; print('[VEHICLE_DOORS] COMPLETE passenger-ui')
        end
    end
    require('QueuePreflight').onTick(Events, function()
        if failed or stage == 'complete' or not isIngameState() or not getPlayer() or not getPlayer():getSquare()
            or getTimestampMs() < nextAt then return end
        nextAt = getTimestampMs() + 100
        local ok, err = pcall(run)
        if not ok then failed = true; print('[VEHICLE_DOORS] FAIL stage=' .. stage .. ' scale=' .. scale .. ' ' .. tostring(err)) end
    end)
end
return P
