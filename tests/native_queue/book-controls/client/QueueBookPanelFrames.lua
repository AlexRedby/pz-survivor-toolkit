-- Disposable coordinates affect only this list. The UI manager drives the
-- native list prerender, including hit tests, Toolkit drawing and text reuse.
local M = {}
local phases = {'idle','cancel','drag','changing','drag','cancel','idle'}
local perPhase = 16

local function rowFor(list, action)
    for _, row in ipairs(list.items) do
        if row.item == action or row.header and row.operation == action.toolkitQueueOperation then
            return row
        end
    end
    error('panel frame target missing: '..action.Type)
end

local function attach(panel, mark, toolkit, q, reader, volume, equip, clock, cost)
    panel:addToUIManager()
    panel:update()
    local list = panel.list
    list:setYScroll(0)
    local policy = toolkit.ActionQueuePolicy
    local move, cancel = policy.previewMove, policy.previewCancel
    local draw = list.prerender
    local items, native, generation = q.queue, reader.action, q.toolkitOperationGeneration
    local original, samples = {}, {}
    for i, action in ipairs(items) do
        original[i] = {action, action.action, action.toolkitQueueOperation}
    end
    local function unchanged()
        assert(q.queue == items and #items == #original and q.current == reader and reader.action == native
            and q.toolkitOperationGeneration == generation and not q.toolkitCancel and not q.toolkitGroupCancel,
            'panel sampling lost the live reader or queue')
        for i, entry in ipairs(original) do
            local action = items[i]
            assert(action == entry[1] and action.action == entry[2] and action.toolkitQueueOperation == entry[3],
                'queue member changed during panel sampling')
        end
    end

    local x, y, over = 0, 0, false
    list.isMouseOver = function() return over end
    list.getMouseX = function() return x end
    list.getMouseY = function() return y end
    local current, finished, failure
    local function observe(name, fn, ...)
        local start = clock()
        local result = fn(...)
        current.previewMs = current.previewMs + (clock() - start)
        current.calls = current.calls + 1
        current.method = name
        current.reason = result.reason or false
        return result
    end
    local function previewMove(...) return observe('move', move, ...) end
    local function previewCancel(...) return observe('cancel', cancel, ...) end

    local function sample()
        unchanged()
        assert(not list:isVScrollBarVisible() and list.doDrawItem == toolkit.ActionQueuePanel.drawRow,
            'unexpected panel layout or drawing callback')
        local frame, previous, work, interval = mark()
        assert(frame, 'UI draw outside unique game frame')
        if current then
            assert(previous == current.frame and work > 0 and interval >= work, 'incomplete native game frame')
            current.frameMs, current.intervalMs = work, interval
        end
        local index = #samples + 1
        local phase = phases[math.floor((index-1)/perPhase)+1]
        if not phase then finished = true; return end
        local dragging = phase == 'drag' or phase == 'changing'
        local alternate = phase == 'changing' and index%2 == 1
        local target = rowFor(list, alternate and equip or reader)
        over = phase ~= 'idle'
        current = {frame=frame, phase=phase, target=over and (alternate and 'equip' or 'reader') or false,
            method=false, calls=0, previewMs=0, reason=false}
        samples[index] = current
        local before = clock()
        if dragging and not list.dragAction then
            local from = rowFor(list, volume)
            x, y = 35, list:topOfItem(from.index) + from.height/2
            assert(list:rowUnderMouse(x,y) == from and list:onMouseDown(x,y) and list.dragAction == from.item,
                'fixture volume press not captured')
        elseif not dragging and list.dragAction then
            list:onMouseUpOutside(-1,-1)
        end
        if over then
            local oldX, oldY = x, y
            x = dragging and 35 or list:cancelX()+12
            y = list:topOfItem(target.index) + 2
            assert(list:rowUnderMouse(x,y) == target, 'unexpected hit test')
            list:onMouseMove(x-oldX,y-oldY)
            assert(not dragging or list.dragging and list.dropRow == target and not list.dropAfter,
                'drag did not target requested row')
        else
            list:onMouseMoveOutside(-1,-1)
        end
        current.inputMs = clock() - before
        -- Delegate only during this list draw. Restore even if a callback fails.
        assert(policy.previewMove == move and policy.previewCancel == cancel, 'preview binding changed')
        local cpu, bytes, collections, gcMs
        if cost then cpu, bytes, collections, gcMs = cost() end
        local started = clock()
        policy.previewMove, policy.previewCancel = previewMove, previewCancel
        local ok, problem = pcall(draw, list)
        policy.previewMove, policy.previewCancel = move, cancel
        current.drawMs = clock() - started
        assert(ok, tostring(problem))
        if cost then
            local nowCpu, nowBytes, nowCollections, nowGc = cost()
            assert(cpu and nowCpu, 'JVM draw costs unavailable')
            current.cost = {threadCpuNs=nowCpu-cpu, threadBytes=nowBytes-bytes,
                jvmCollections=nowCollections-collections, jvmCollectionMs=nowGc-gcMs}
        end
        if over then
            local hint = list.previewText
            assert(hint and hint.kind == (dragging and 'move' or 'cancel')
                and (dragging and hint.target == target.item or not dragging and hint.action == reader and hint.whole),
                'missing preview for target')
            current.hint = hint.reason or false
        end
    end
    list.prerender = function()
        if finished or failure then return end
        local ok, problem = pcall(sample)
        if not ok then failure = tostring(problem) end
    end
    return function(abort)
        if not abort and not failure and not finished then return end
        if list.prerender == draw then return end
        list.prerender = draw
        list:clearGesture()
        if list.tooltipUI and list.tooltipUI:getIsVisible() then
            list.tooltipUI:setVisible(false)
            list.tooltipUI:removeFromUIManager()
        end
        panel:removeFromUIManager()
        assert(not failure, tostring(failure))
        if abort then return end
        unchanged()
        assert(policy.previewMove == move and policy.previewCancel == cancel and not list.dragAction,
            'panel observation failed to release preview or gesture')
        return {source='GameWindow.frameStep', input='fixture-list-coordinates', timer='System.nanoTime',
            queueCount=#items, beforeTimingBank=true, restored=true, samples=samples}
    end
end
-- The outer tick cannot call the poller's abort path until setup returns.
function M.start(toolkit, q, player, reader, volume, equip, clock, costs)
    local mark = assert(bookControlsMarkFrame, 'native frame observer missing')
    assert(type(mark) == 'function', 'unexpected frame observer')
    local panel = toolkit.ActionQueuePanel:new(80,80,460,640)
    panel.queue, panel.playerNum = q, player:getPlayerNum()
    panel:initialise()
    local cost = costs and assert(bookControlsPanelCost, 'native draw counters missing')
    local ok, poll = pcall(attach, panel, mark, toolkit, q, reader, volume, equip, clock, cost)
    if not ok then
        panel:removeFromUIManager()
        error(poll, 0)
    end
    return poll
end

return M
