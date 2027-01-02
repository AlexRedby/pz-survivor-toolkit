require "PZSurvivorToolkit/ActionQueue"
require "ISUI/ISCollapsableWindow"
require "ISUI/ISScrollingListBox"
local Projection = require "PZSurvivorToolkit/ActionQueueProjection"
local UIStyle = require "PZSurvivorToolkit/UIStyle"

local Toolkit = PZSurvivorToolkit
local Panel = ISCollapsableWindow:derive("PZSurvivorToolkitActionQueuePanel")
local List = ISScrollingListBox:derive("PZSurvivorToolkitActionList")
local panels = {}
-- Native queues are replaced between actions; their windows must not own the user's position.
local positions = {}
Toolkit.ActionQueuePanel = Panel

local function moveDecision(queue, action, target, after)
    local policy = Toolkit.ActionQueuePolicy
    if policy and policy.previewMove then return policy.previewMove(queue, action, target, after) end
    local reason = Toolkit.ActionQueue.moveReason(queue, action, target, after)
    return {allowed = reason == nil, reason = reason}
end

local function cancelDecision(queue, action, whole)
    local policy = Toolkit.ActionQueuePolicy
    if policy and policy.previewCancel then return policy.previewCancel(queue, action, whole) end
    local reason
    if whole then reason = Toolkit.ActionQueue.cancelOperationReason(queue, action)
    else reason = Toolkit.ActionQueue.cancelReason(queue, action) end
    return {allowed = reason == nil, reason = reason}
end

local function cancelsOperation(row)
    return row.header or Toolkit.ActionQueue.isCraftPlanAction(row.item)
        or Toolkit.ActionQueue.isDeferredWorldAction(row.item) or Toolkit.ActionQueue.isCraftAction(row.item)
end

local function hint(key, details)
    local text = getText("UI_PZSurvivorToolkit_queue_" .. key)
    return details and text .. " <LINE> " .. details or text
end

local function editRejected(list, row, reason, decision)
    list.cancelFeedback = {item = row.item, operation = row.operation, header = row.header,
        text = hint(reason or "unavailable", decision and Toolkit.ActionQueueLabels.decisionDetails(decision)),
        at = getTimestampMs and getTimestampMs()}
    list.previewText, list.previousDropText = nil, nil
end

local function feedbackFor(list, row)
    local feedback = list.cancelFeedback
    if not feedback then return end
    local now = getTimestampMs and getTimestampMs()
    if now and feedback.at and (now < feedback.at or now - feedback.at >= 2500) then
        list.cancelFeedback = nil
    elseif row.neatPending then
        if feedback.pending == row.neatPending.entry then return feedback.text end
    elseif feedback.item == row.item and feedback.operation == row.operation and feedback.header == row.header then
        return feedback.text
    end
end

-- Keep only short-lived display text, never a permission, resource or snapshot.
-- The clock refreshes hints for external state changes without repeating their
-- dependency analysis at render frequency. Press/release always evaluate live.
local function currentHint(saved, now, queue, kind, action, whole)
    return now and saved and now >= saved.at and now - saved.at < 250
        and saved.queue == queue and saved.current == queue.current and saved.count == #queue.queue
        and saved.generation == queue.toolkitOperationGeneration
        and saved.cancel == queue.toolkitCancel and saved.groupCancel == queue.toolkitGroupCancel
        and saved.kind == kind and saved.action == action and saved.whole == whole
end

local function preview(list, kind, action, target, after, whole)
    local queue = list.parent.queue
    local now = getTimestampMs and getTimestampMs()
    local saved = list.previewText
    local current = currentHint(saved, now, queue, kind, action, whole)
    if current and saved.target == target and saved.after == after then return saved end
    -- Crossing a row boundary can alternate between two drop hints every
    -- draw. Reuse each only during this drag and never refresh its timestamp.
    local previous = list.previousDropText
    if kind == "move" and list.dragging and list.dragAction == action and target then
        list.previousDropText = current and saved.target and saved or nil
        if currentHint(previous, now, queue, kind, action, whole)
            and previous.target == target and previous.after == after then
            list.previewText = previous
            return previous
        end
    else
        list.previousDropText = nil
    end
    local result = kind == "move" and moveDecision(queue, action, target, after)
        or cancelDecision(queue, action, whole)
    local text = {reason = result.reason, details = Toolkit.ActionQueueLabels.decisionDetails(result)}
    if now then
        text.at, text.queue, text.current, text.count = now, queue, queue.current, #queue.queue
        text.generation, text.cancel, text.groupCancel = queue.toolkitOperationGeneration, queue.toolkitCancel, queue.toolkitGroupCancel
        text.kind, text.action, text.target, text.after, text.whole = kind, action, target, after, whole
        list.previewText = text
    end
    return text
end

function List:cancelX()
    return self.width - 40
end

-- Native tooltips measure the text in prerender and reposition it again in
-- render. Set the desired position after measurement, only for this list.
local function layoutQueueTip(tip)
    tip.queueLayout(tip)
    local list = tip.owner
    local panel = list.parent
    local player = panel.playerNum
    local left, top = getPlayerScreenLeft(player), getPlayerScreenTop(player)
    local right, bottom = left + getPlayerScreenWidth(player), top + getPlayerScreenHeight(player)
    local x, y = panel:getAbsoluteX(), panel:getAbsoluteY()
    local before, after = x - tip.width - 8, x + panel.width + 8
    local anchor = list:getAbsoluteY() + list:getMouseY() + list:getYScroll()
    if before >= left or after + tip.width <= right then
        x = x - left >= right - x - panel.width and before or after
        y = anchor - math.floor(tip.height / 2)
    else
        x = list:getAbsoluteX() + list:getMouseX() - math.floor(tip.width / 2)
        if y - tip.height - 8 >= top then y = y - tip.height - 8
        elseif y + panel.height + 8 + tip.height <= bottom then y = y + panel.height + 8
        else y = anchor - top > bottom - anchor and anchor - tip.height - 16 or anchor + 16 end
    end
    tip:setDesiredPosition(math.max(left, math.min(x, right - tip.width)), math.max(top, math.min(y, bottom - tip.height)))
end

function List:updateTooltip()
    ISScrollingListBox.updateTooltip(self)
    local tip = self.tooltipUI
    if tip and not tip.queueLayout then
        tip.queueLayout, tip.doLayout = tip.doLayout, layoutQueueTip
        tip.defaultMyWidth, tip.maxLineWidth = 0, 248
    end
end

-- Native completion can run after update and before rendering or mouse input.
-- A projected row is usable only while its anchor still occupies that queue slot.
local function pendingBackend()
    local neat = Toolkit.ActionQueueNeatCraft
    if neat and type(neat.pendingPutBack) == "function" and type(neat.keepPendingPutBack) == "function"
        and type(neat.movePendingPutBack) == "function" then return neat end
end

local noPendingRows = {}
local function pendingRows(player)
    local backend = pendingBackend()
    return backend and backend.pendingPutBack(player) or noPendingRows
end

local function samePending(first, second)
    if not (first and second and first.entry == second.entry and first.job == second.job
        and first.item == second.item and first.destination == second.destination and first.segment == second.segment
        and first.origin == second.origin and first.placed == second.placed and first.movable == second.movable
        and first.entryIndex == second.entryIndex and first.placementsBefore == second.placementsBefore) then return false end
    if first.destinationProof == second.destinationProof then return true end
    local backend = pendingBackend()
    return backend and backend.samePutBackDestination
        and backend.samePutBackDestination(first.destinationProof, second.destinationProof)
end

local function pendingTarget(source, target)
    if not source or not target or source.movable == false or target.movable == false
        or source.job ~= target.job or source.segment ~= target.segment then return false end
    local first, last = source, target
    if source.entryIndex > target.entryIndex then first, last = target, source end
    local count = last.placementsBefore - first.placementsBefore + (last.placed and 1 or 0)
    return count == 0 or source.placed or count == last.entryIndex - first.entryIndex
end

local function liveRow(queue, row)
    -- Pending rows are display snapshots. The Neat backend revalidates exact
    -- live authority on release, so rendering and hit tests need no inventory scan.
    if row and row.neatPending then return true end
    return row and row.item and queue.queue[row.first] == row.item
        and row.operation == row.item.toolkitQueueOperation
end

local function pendingMoveAvailable(list, row)
    local previous, following = list.items[row.index - 1], list.items[row.index + 1]
    return previous and pendingTarget(row.neatPending, previous.neatPending)
        or following and pendingTarget(row.neatPending, following.neatPending)
end

function List:rowUnderMouse(x, y)
    if x < 0 or x >= self.width - 14 or y + self:getYScroll() < 0
        or y + self:getYScroll() >= self.height or self:isMouseOverScrollBar() then return end
    local row = self.items[self:rowAt(x, y)]
    if liveRow(self.parent.queue, row) then return row end
end

function List:clearGesture()
    self.pressedCancel, self.dragAction, self.dragging, self.dropTarget = nil, nil, nil, nil
    self.pressedToggle = nil
    self.pressedPendingReturn, self.dragPendingReturn = nil, nil
    self.pressedOperation = nil
    self.dropRow = nil
    self.previewText, self.previousDropText = nil, nil
end

function List:onMouseDown(x, y)
    self:clearGesture()
    self.cancelFeedback = nil
    local row = self:rowUnderMouse(x, y)
    if not row then return end
    if row.neatPending then
        if x >= self:cancelX() then
            self.pressedPendingReturn = row.neatPending
        else
            ISScrollingListBox.onMouseDown(self, x, y)
            if pendingMoveAvailable(self, row) then
                self.dragPendingReturn, self.dragX, self.dragY = row.neatPending, x, y
            end
        end
    elseif row.header and x < 22 then
        self.pressedToggle = row.operation
    elseif x >= self:cancelX() then
        if cancelsOperation(row) then
            local decision = Toolkit.ActionQueuePolicy.evaluateCancel(self.parent.queue, row.item, true)
            local reason, first, last = decision.reason, decision.first, decision.last
            if not reason then
                self.pressedOperation = {item = row.item, operation = row.operation, members = {}}
                for i = first, last do
                    table.insert(self.pressedOperation.members, self.parent.queue.queue[i])
                end
            else
                editRejected(self, row, reason, decision)
            end
        else
            local decision = Toolkit.ActionQueuePolicy.evaluateCancel(self.parent.queue, row.item)
            local reason = decision.reason
            if not reason then self.pressedCancel = row.item
            else editRejected(self, row, reason, decision) end
        end
    else
        ISScrollingListBox.onMouseDown(self, x, y)
        local reason, _, _, _, _, blocker, resource = Toolkit.ActionQueue.moveReason(self.parent.queue, row.item)
        if reason then
            editRejected(self, row, reason, {blocker = blocker, resource = resource})
        else
            self.dragAction, self.dragX, self.dragY = row.item, x, y
        end
    end
    return true
end

function List:onMouseMove(dx, dy)
    ISScrollingListBox.onMouseMove(self, dx, dy)
    if not self.dragAction and not self.dragPendingReturn then return end
    local x, y = self:getMouseX(), self:getMouseY()
    self.dragging = self.dragging or math.abs(x - self.dragX) + math.abs(y - self.dragY) > 5
    local row = self:rowUnderMouse(x, y)
    -- Waiting Neat entries and dispatched timed actions have separate authorities.
    if row and ((not not row.neatPending ~= not not self.dragPendingReturn)
        or self.dragPendingReturn and not pendingTarget(self.dragPendingReturn, row.neatPending)) then row = nil end
    self.dropTarget = row and row.item
    self.dropRow = row
    self.dropAfter = row and y > self:topOfItem(row.index) + row.height / 2
end

function List:onMouseUp(x, y)
    ISScrollingListBox.onMouseUp(self, x, y)
    local row = self:rowUnderMouse(x, y)
    if row and row.neatPending then
        local backend = pendingBackend()
        local accepted
        if backend and samePending(self.pressedPendingReturn, row.neatPending) and x >= self:cancelX() then
            accepted = backend.keepPendingPutBack(self.parent.queue.character, self.pressedPendingReturn)
        elseif backend and self.dragging and pendingTarget(self.dragPendingReturn, row.neatPending) then
            accepted = backend.movePendingPutBack(self.parent.queue.character, self.dragPendingReturn,
                row.neatPending, y > self:topOfItem(row.index) + row.height / 2)
        end
        if accepted == false then
            self.cancelFeedback = {pending = row.neatPending.entry,
                text = getText("UI_PZSurvivorToolkit_queue_return_unavailable"), at = getTimestampMs and getTimestampMs()}
        end
    elseif row and row.header and self.pressedToggle == row.operation and x < 22 then
        self.parent.expanded[row.operation] = not self.parent.expanded[row.operation] or nil
        self.parent:update()
    elseif row and cancelsOperation(row)
        and self.pressedOperation and self.pressedOperation.item == row.item
        and self.pressedOperation.operation == row.operation and x >= self:cancelX() then
        local accepted, reason, decision = Toolkit.ActionQueue.cancelOperation(self.parent.queue, row.item, self.pressedOperation.members)
        if not accepted then editRejected(self, row, reason, decision) end
    elseif row and not row.header and self.pressedCancel == row.item and x >= self:cancelX() then
        local accepted, reason, decision = Toolkit.ActionQueue.cancel(self.parent.queue, row.item)
        if not accepted then editRejected(self, row, reason, decision) end
    elseif row and self.dragging and self.dragAction then
        local accepted, reason = Toolkit.ActionQueue.move(self.parent.queue, self.dragAction, row.item,
            y > self:topOfItem(row.index) + row.height / 2)
        if not accepted then editRejected(self, row, reason) end
    end
    self:clearGesture()
    return true
end

function List:onMouseUpOutside(x, y)
    ISScrollingListBox.onMouseUpOutside(self, x, y)
    self:clearGesture()
end

function Panel.icon(action)
    return Toolkit.ActionQueueLabels.icon(action)
end

function Panel.taskTitle(queue, first, last)
    return Toolkit.ActionQueueLabels.taskTitle(queue, first, last)
end

local function returnBackend()
    local execution = Toolkit.ActionQueueExecution
    if execution and type(execution.blockedReturnInfo) == "function"
        and type(execution.blockedReturns) == "function" and type(execution.keepReturn) == "function" then return execution end
end

function Panel:createReturnButtons()
    if self.keepReturnButton or not returnBackend() then return end
    self.keepReturnButton = ISButton:new(8, self.height - 34, self.width - 50, 24, "", self, Panel.keepFailedReturn)
    self.keepReturnButton:initialise(); self.keepReturnButton:instantiate(); self:addChild(self.keepReturnButton)
    local down = self.keepReturnButton.onMouseDown
    self.keepReturnButton.onMouseDown = function(control, x, y)
        local selected = self.returnEntries and self.returnEntries[self.returnIndex or 1]
        control.returnId, control.returnBackend = selected and selected.id, self.returnBackend
        return down(control, x, y)
    end
    self.nextReturnButton = ISButton:new(self.width - 34, self.height - 34, 24, 24, ">", self, Panel.nextFailedReturn)
    self.nextReturnButton:initialise(); self.nextReturnButton:instantiate(); self:addChild(self.nextReturnButton)
    self.nextReturnButton:setTooltip(getText("UI_PZSurvivorToolkit_queue_return_next"))
    self.keepReturnButton:setVisible(false); self.nextReturnButton:setVisible(false)
end

function Panel:keepFailedReturn(button)
    local id, backend = button.returnId, button.returnBackend
    button.returnId, button.returnBackend = nil, nil
    if id and backend == returnBackend() then
        local accepted = backend.keepReturn(self.queue.character, id)
        self.returnRejected = not accepted
    end
    -- Only display data is invalidated. keepReturn always resolves its own live authority.
    self.returnRevision = nil; self:update()
end

function Panel:nextFailedReturn()
    if self.returnEntries and #self.returnEntries > 1 then
        self.returnIndex = (self.returnIndex or 1) % #self.returnEntries + 1
        self.returnRejected = nil; self:updateBlockedReturns()
    end
end

function Panel:updateBlockedReturns()
    local backend = returnBackend()
    local info = backend and backend.blockedReturnInfo(self.queue.character)
    local visible = info ~= nil and info.count > 0
    if visible then self:createReturnButtons() end
    if self.returnVisible ~= visible then self.returnVisible = visible; self:onResize() end
    if self.keepReturnButton then
        self.keepReturnButton:setVisible(visible)
        self.nextReturnButton:setVisible(visible and info.count > 1)
    end
    if not visible then
        self.returnEntries, self.returnRevision, self.returnBackend, self.returnCount = nil, nil, nil, nil
        self.returnIndex, self.returnRejected, self.returnRenderedIndex, self.returnRenderedRejected = nil, nil, nil, nil
        return
    end
    local changed = self.returnBackend ~= backend or self.returnRevision ~= info.revision or self.returnCount ~= info.count
    if changed then
        local previous = self.returnEntries and self.returnEntries[self.returnIndex or 1]
        self.returnEntries = backend.blockedReturns(self.queue.character)
        self.returnBackend, self.returnRevision, self.returnCount = backend, info.revision, info.count
        self.returnIndex = 1
        if previous then for index, entry in ipairs(self.returnEntries) do if entry.id == previous.id then self.returnIndex = index; break end end end
    end
    self.keepReturnButton:setWidth(self.width - (info.count > 1 and 50 or 16))
    if not changed and self.returnRenderedIndex == self.returnIndex and self.returnRenderedRejected == self.returnRejected then return end
    self.returnRenderedIndex, self.returnRenderedRejected = self.returnIndex, self.returnRejected
    local entry = self.returnEntries[self.returnIndex or 1]
    local title = entry and (entry.title or entry.itemType) or getText("UI_PZSurvivorToolkit_queue_return_item")
    local revoked = entry and entry.state == "revoked"
    self.keepReturnButton:setTitle(getText("UI_PZSurvivorToolkit_queue_return_" .. (revoked and "forget" or "keep"), title, self.returnIndex or 1, info.count))
    self.keepReturnButton:setEnable(entry ~= nil and (entry.state == "blocked" or revoked))
    local reason = revoked and "revoked" or entry and entry.reason
    if reason ~= "revoked" and reason ~= "admission" and reason ~= "server" and reason ~= "unmoved" and reason ~= "producer" then reason = "unavailable" end
    local tooltip = getText("UI_PZSurvivorToolkit_queue_return_" .. reason)
    if self.returnRejected and reason ~= "unavailable" then tooltip = tooltip .. " <LINE> " .. getText("UI_PZSurvivorToolkit_queue_return_unavailable") end
    self.keepReturnButton:setTooltip(tooltip)
end

function Panel:createChildren()
    ISCollapsableWindow.createChildren(self)
    self.closeButton:setVisible(false)
    local top = self:titleBarHeight() + 4
    self.list = List:new(8, top, self.width - 16, self.height - top - 12)
    self.list:initialise()
    self.list:instantiate()
    self.list.itemheight = math.max(32, getTextManager():getFontHeight(UIFont.Small) + 12)
    self.list.font = UIFont.Small
    self.list.doRepaintStencil = true
    self.list.doDrawItem = Panel.drawRow
    self.list.dragTexture = getTexture("media/ui/dragModIcon.png")
    self.list.cancelTexture = self.closeButtonTexture
    self:addChild(self.list)
    if Toolkit.ActionQueueRecovery then
        self.restoreButton = ISButton:new(8, self.height - 34, self.width - 50, 24, "", self, Panel.restoreCancelled)
        self.restoreButton:initialise(); self.restoreButton:instantiate(); self:addChild(self.restoreButton)
        self.forgetButton = ISButton:new(self.width - 34, self.height - 34, 24, 24, "x", self, Panel.forgetCancelled)
        self.forgetButton:initialise(); self.forgetButton:instantiate(); self:addChild(self.forgetButton)
        self.forgetButton:setTooltip(getText("UI_PZSurvivorToolkit_queue_recovery_forget"))
        for _, button in ipairs({self.restoreButton, self.forgetButton}) do
            local down = button.onMouseDown
            button.onMouseDown = function(control, x, y)
                control.recoveryId = self.recoveryView and self.recoveryView.id
                return down(control, x, y)
            end
            button:setVisible(false)
        end
    end
    self:createReturnButtons()
end

function Panel:restoreCancelled(button)
    local view = self.recoveryView
    local expected = button.recoveryId or view and view.id
    if not expected then return end
    Toolkit.ActionQueueRecovery.restore(self.queue.character, expected)
    button.recoveryId = nil; self.recoveryAt = nil; self:update()
end

function Panel:forgetCancelled(button)
    local expected = button.recoveryId or self.recoveryView and self.recoveryView.id
    if expected then Toolkit.ActionQueueRecovery.forget(self.queue.character, expected) end
    button.recoveryId = nil; self.recoveryAt = nil; self:update()
end

function Panel:updateRecovery()
    if not self.restoreButton then return end
    local recovery, player = Toolkit.ActionQueueRecovery, self.queue.character
    local info = recovery.info(player)
    local visible = info ~= nil
    if self.recoveryVisible ~= visible then
        self.recoveryVisible = visible
        self:onResize()
    end
    self.restoreButton:setVisible(visible); self.forgetButton:setVisible(visible)
    if not info then self.recoveryView, self.recoveryAt = nil, nil; return end
    local now = getTimestampMs()
    if not self.recoveryAt or now < self.recoveryAt or now - self.recoveryAt >= 250
        or not self.recoveryView or self.recoveryView.id ~= info.id then
        self.recoveryView, self.recoveryAt = recovery.preview(player), now
    end
    local view = self.recoveryView
    self.restoreButton:setTitle(getText("UI_PZSurvivorToolkit_queue_recovery_restore", info.count))
    self.restoreButton:setEnable(view and view.available == true)
    local tooltip = getText("UI_PZSurvivorToolkit_queue_recovery_tip")
    if info.skipped > 0 then tooltip = tooltip .. " <LINE> " .. getText("UI_PZSurvivorToolkit_queue_recovery_skipped", info.skipped) end
    if view and view.blocked then
        local reason = view.blocked
        if reason ~= "busy" and reason ~= "moving" and reason ~= "settling" then reason = "unavailable" end
        tooltip = tooltip .. " <LINE> " .. getText("UI_PZSurvivorToolkit_queue_recovery_" .. reason)
    end
    self.restoreButton:setTooltip(tooltip)
end

local function rowBackground(list, y, row, alt, hovered, dragged)
    if list.selected == row.index or list.dragging and dragged then
        list:drawRect(0, y, list.width, row.height, 0.3, 0.6, 0.6, 0.6)
    elseif hovered and not list.dragging then
        list:drawRect(0, y, list.width, row.height, 0.22, 0.62, 0.62, 0.62)
    elseif alt then
        list:drawRect(0, y, list.width, row.height, 0.15, 0.5, 0.5, 0.5)
    end
end

-- These rows represent Neat's waiting job entries, never native timed actions.
local function drawPendingRow(list, y, row, alt, hovered)
    local pending = row.neatPending
    rowBackground(list, y, row, alt, hovered, list.dragPendingReturn and samePending(list.dragPendingReturn, pending))
    local cancelX = list:cancelX()
    local hover = hovered and not list.dragging and list:getMouseX() >= cancelX
    local title = pending.item:getDisplayName()
    local prefix = getText(pending.placed and "UI_NC_ReturnToOriginalPlace" or "IGUI_PuttingInContainer") .. ": "
    local label = prefix .. title
    local movable = pendingMoveAvailable(list, row)
    if movable then
        list:drawTextureScaledAspect(list.dragTexture, 3, y + (row.height - 16) / 2, 14, 16, 0.8, 1, 1, 1)
    end
    list:drawTextureScaledAspect(pending.item:getTexture(), 22, y + (row.height - 24) / 2, 24, 24, 1, 1, 1, 1)
    local top = math.max(0, y + list:getYScroll())
    local width, height = cancelX - 56, math.min(row.height, list.height - top)
    local visible = UIStyle.fit(label, width)
    list:setStencilRect(52, top, width, height)
    list:drawText(visible, 52, y + (row.height - getTextManager():getFontHeight(UIFont.Small)) / 2,
        0.85, 0.85, 0.85, 1, UIFont.Small)
    list:clearStencilRect()
    list:repaintStencilRect(52, top, width, height)
    list:drawRect(cancelX, y + 3, 24, row.height - 6, hover and 0.4 or 0.15, 0.7, 0.3, 0.3)
    list:drawTextureScaledAspect(list.cancelTexture, cancelX + 4, y + (row.height - 16) / 2, 16, 16,
        hover and 1 or 0.55, 1, 1, 1)
    local feedback = feedbackFor(list, row)
    if hovered and not list.dragging then
        if feedback then row.tooltip = feedback
        elseif hover then
            row.tooltip = getText("UI_PZSurvivorToolkit_queue_return_keep", title,
                row.neatPendingIndex, list.parent.pendingReturnCount)
        elseif movable and list:getMouseX() < 22 then row.tooltip = hint("drag_tip")
        elseif visible ~= label then
            row.tooltip = visible:sub(1, #prefix) == prefix and title or label
        end
    end
    if list.dragging and list.dragPendingReturn and list.dropRow == row and hovered then
        list:drawRect(0, y + (list.dropAfter and row.height - 2 or 0), cancelX + 24, 2, 1, 0.3, 1, 0.3)
    end
    return y + row.height
end

local function stepPrefix(queue, action, first)
    if queue.current == action then
        local lifecycle = Toolkit.ActionQueueLifecycle
        if lifecycle and lifecycle.waitingForStopOutcome and lifecycle.waitingForStopOutcome(queue, action) then
            return "[" .. hint("canceling") .. "] "
        end
        local settlement = Toolkit.ActionQueueSettlement
        if settlement and settlement.waitingForHandAuthority then
            local waiting, outcome = settlement.waitingForHandAuthority(queue, action)
            if waiting then
                return "[" .. hint(outcome == "unknown" and "outcome_unconfirmed" or "waiting_server") .. "] "
            end
        end
        if action.action then
            local fitness = Toolkit.ActionQueueFitness and Toolkit.ActionQueueFitness.progress(action)
            local fraction = fitness and fitness.fraction or action:getJobDelta()
            return fitness and fitness.stopping and "[...] " or "[" .. tostring(math.floor(fraction * 100)) .. "%] "
        end
    end
    return first and tostring(first) .. ". " or ""
end

local function drawHeader(list, y, row, expanded, batch, textX, right, top, clipHeight)
    local count
    if batch then
        count = getText("UI_PZSurvivorToolkit_queue_" .. batch.unit
            .. (batch.total and "_progress" or "_completed"), batch.completed, batch.total)
    else
        count = getText("UI_PZSurvivorToolkit_queue_steps", row.last - row.first + 1)
    end
    local manager = getTextManager()
    local visibleCount = count
    local countWidth = manager:MeasureStringX(UIFont.Small, count)
    if countWidth + 48 > right - textX then
        visibleCount = batch and (tostring(batch.completed) .. "/" .. tostring(batch.total or "?"))
            or tostring(row.last - row.first + 1)
        countWidth = manager:MeasureStringX(UIFont.Small, visibleCount)
    end
    local titleWidth = math.max(0, right - textX - countWidth - 8)
    local title = UIStyle.fit(row.task, titleWidth)
    local textY = expanded and y + (row.height - manager:getFontHeight(UIFont.Small)) / 2 or y + 5
    if titleWidth > 0 then
        list:setStencilRect(textX, top, titleWidth, clipHeight)
        list:drawText(title, textX, textY, 0.94, 0.94, 0.94, 1, UIFont.Small)
        list:clearStencilRect()
        list:repaintStencilRect(textX, top, titleWidth, clipHeight)
    end
    list:setStencilRect(textX, top, right - textX, clipHeight)
    list:drawTextRight(visibleCount, right, textY, 0.76, 0.76, 0.76, 1, UIFont.Small)
    list:clearStencilRect()
    list:repaintStencilRect(textX, top, right - textX, clipHeight)
    if visibleCount ~= count and list:getMouseX() >= right - countWidth
        and (expanded or list:getMouseY() < y + row.height / 2) then return count end
    if title ~= row.task then return row.task end
end

local function drawStep(list, y, row, action, description, textX, right, top, clipHeight, hovered)
    local queue = list.parent.queue
    local current = queue.current == action
    local text = description.title
    local showNumber = true
    if row.header and row.task == text then
        text = description.target or getText("UI_PZSurvivorToolkit_queue_step_number", row.first)
        showNumber = description.target ~= nil
    elseif description.target then
        text = text .. ": " .. description.target
    end
    local prefix = stepPrefix(queue, action, showNumber and row.first)
    local label = prefix .. text
    local visible = UIStyle.fit(label, right - textX)
    local textY = row.header and y + row.height / 2 or y + (row.height - getTextManager():getFontHeight(UIFont.Small)) / 2
    list:setStencilRect(textX, top, right - textX, clipHeight)
    list:drawText(visible, textX, textY, current and 1 or 0.85, current and 1 or 0.85, current and 1 or 0.85, 1, UIFont.Small)
    list:clearStencilRect()
    list:repaintStencilRect(textX, top, right - textX, clipHeight)
    if hovered and visible ~= label then
        if visible:sub(1, #prefix) ~= prefix then return label end
        if description.target and visible:sub(1, #prefix + #description.title) == prefix .. description.title then
            return description.target
        end
        return text
    end
end

local function drawDrop(list, y, row, mouseRow)
    local target = list.dropRow
    if not target or target ~= mouseRow or target.neatPending then return end
    local first, last = target.groupFirst, target.groupLast
    local neighbor = list.items[row.index + (list.dropAfter and 1 or -1)]
    local edge = list.dropAfter and row.last == last or not list.dropAfter and row.first == first
    local boundary = edge and (not neighbor or neighbor.neatPending or neighbor.first < first or neighbor.first > last)
    if row ~= target and not boundary then return end
    local result = preview(list, "move", list.dragAction, list.dropTarget, list.dropAfter)
    -- A child owns the hover even when the drop line is on a different row.
    if row == target and result.reason then row.tooltip = hint(result.reason, result.details) end
    if boundary then
        list:drawRect(0, y + (list.dropAfter and row.height - 2 or 0), list:cancelX() + 24, 2, 1,
            result.reason and 1 or 0.3, result.reason and 0.3 or 1, 0.3)
    end
end

function Panel.drawRow(list, y, row, alt)
    row.tooltip = nil
    local queue = list.parent.queue
    local offset = y + list:getYScroll()
    if not liveRow(queue, row) or offset + row.height <= 0 or offset >= list.height then return y + row.height end
    -- mouseoverselected can outlive a mouse leave or scroll.
    local mouseRow = list:isMouseOver() and list:rowUnderMouse(list:getMouseX(), list:getMouseY())
    local hovered = mouseRow == row
    if row.neatPending then return drawPendingRow(list, y, row, alt, hovered) end
    local action = row.item
    if row.header and queue.current and queue.current.toolkitQueueOperation == row.operation then
        action = queue.current
    end
    local expanded = row.header and list.parent.expanded[row.operation]
    local child = not row.header and (row.groupLast > row.groupFirst or Toolkit.ActionQueueBatch.isGrouped(row.item))
    local grouped = row.header or child
    local dragged = list.dragAction and list.dragAction.toolkitQueueOperation
    rowBackground(list, y, row, alt, hovered, dragged and action.toolkitQueueOperation == dragged)
    if child then
        list:drawRect(9, y, 1, row.height, 0.45, 0.8, 0.8, 0.8)
        list:drawRect(10, y + math.floor(row.height / 2), 7, 1, 0.45, 0.8, 0.8, 0.8)
    end
    if not expanded and queue.current == action then
        list:drawRect(0, y + 3, 3, row.height - 6, 0.95, 1, 0.65, 0.25)
    end
    local cancelX = list:cancelX()
    local feedback = feedbackFor(list, row)
    local x = hovered and not list.dragging and not feedback and list:getMouseX()
    local cancelHover = x and x >= cancelX
    local toggleHover = x and row.header and x < 22
    local description = Toolkit.ActionQueueLabels.describe(action)
    local iconX, textX = grouped and 42 or 22, grouped and 72 or 52
    -- Hovering a name is a read-only lookup. Only the grip needs a move
    -- preview. A drag can still start anywhere on the body after the live check.
    local move = x and not toggleHover and x < iconX and preview(list, "move", action)
    if row.header then
        list:drawText(expanded and "-" or "+", 7, y + (row.height - 14) / 2,
            1, toggleHover and 0.75 or 1, toggleHover and 0.35 or 1, 1, UIFont.Small)
    end
    list:drawTextureScaledAspect(list.dragTexture, grouped and 23 or 3, y + (row.height - 16) / 2, 14, 16,
        move and move.reason and 0.2 or 0.8, 1, 1, 1)
    list:drawTextureScaledAspect(description.icon(), iconX, y + (row.height - 24) / 2, 24, 24, 1, 1, 1, 1)
    local right, top = cancelX - 4, math.max(0, offset)
    local clipHeight = math.min(row.height, list.height - top)
    local batch, hiddenTask, hiddenStep
    if row.header then
        batch = Toolkit.ActionQueueBatch.progress(queue, row.item)
        hiddenTask = drawHeader(list, y, row, expanded, batch, textX, right, top, clipHeight)
    end
    if not expanded then hiddenStep = drawStep(list, y, row, action, description, textX, right, top, clipHeight, hovered) end
    local whole = cancelHover and cancelsOperation(row)
    local cancel = cancelHover and preview(list, "cancel", whole and row.item or action, nil, nil, whole)
    list:drawRect(cancelX, y + 3, 24, row.height - 6, cancelHover and 0.4 or 0.15, 0.7, 0.3, 0.3)
    list:drawTextureScaledAspect(list.cancelTexture, cancelX + 4, y + (row.height - 16) / 2, 16, 16,
        cancel and (cancel.reason and 0.2 or 1) or 0.55, 1, 1, 1)
    if list.dragging then
        drawDrop(list, y, row, mouseRow)
    elseif hovered and feedback then
        row.tooltip = feedback
    elseif toggleHover then
        row.tooltip = hint(expanded and (batch and "collapse_batch_tip" or "collapse_tip")
            or (batch and "expand_batch_tip" or "expand_tip"))
    elseif cancelHover then
        local key = whole and "cancel_operation_tip" or child and "cancel_step_tip" or "cancel_tip"
        row.tooltip = hint(cancel.reason or key, cancel.details)
    elseif move then
        row.tooltip = hint(move.reason or (grouped and "group" or "drag_tip"), move.details)
    elseif hovered then
        local titleLine = expanded or row.header and list:getMouseY() < y + row.height / 2
        local priority = row.operation and row.operation.toolkitPriorityReason
        if priority and x < textX then row.tooltip = Toolkit.ActionQueueLabels.priorityWaiting(priority)
        elseif hiddenTask and titleLine then row.tooltip = hiddenTask
        elseif hiddenStep and description.details then row.tooltip = hiddenStep .. " <LINE> " .. description.details
        elseif hiddenStep then row.tooltip = hiddenStep
        elseif priority then row.tooltip = Toolkit.ActionQueueLabels.priorityWaiting(priority)
        elseif not expanded then row.tooltip = description.details or hiddenTask end
    end
    return y + row.height
end

function Panel:update(projectedPending)
    -- Native UIManager still ticks hidden roots after refresh clears their view.
    if not self:getIsVisible() then return end
    ISCollapsableWindow.update(self)
    local row = self.list.items[self.list.selected]
    local selected = row and row.item
    local selectedHeader = row and row.header
    local selectedPending = row and row.neatPending and row.neatPending.entry
    self.expanded = self.expanded or {}
    local previousRows = self.list.items
    local projection = Projection.capture(self.queue, self.projection)
    self.projection = projection
    self.currentIndex = projection.currentIndex
    local rebuild = not projection.stable or self.projectedRows ~= previousRows
        or self.projectedRowCount ~= #previousRows
    local rows, rowCount, live = nil, 0, {}
    local cachedGroups = projection.groups
    local groups = projection.native and (cachedGroups or {}) or nil
    -- Compare a fresh projection without allocating a second row table per action.
    -- Once anything changes, retain the matching prefix and build the new suffix.
    local function append(action, token, header, first, last, groupFirst, groupLast, task, pending, pendingIndex)
        rowCount = rowCount + 1
        local previous = previousRows[rowCount]
        if not rows and previous and previous.item == action and previous.operation == token
            and previous.header == header and previous.first == first and previous.last == last
            and previous.groupFirst == groupFirst and previous.groupLast == groupLast
            and previous.task == task and (not pending and not previous.neatPending
                or samePending(pending, previous.neatPending)) and previous.neatPendingIndex == pendingIndex then return end
        if not rows then
            rows = {}
            for index = 1, rowCount - 1 do rows[index] = previousRows[index] end
        end
        rows[rowCount] = {item=action, operation=token, header=header, first=first, last=last,
            groupFirst=groupFirst, groupLast=groupLast, task=task, neatPending=pending, neatPendingIndex=pendingIndex}
    end
    local i, groupCount = 1, 0
    if not projection.native then
        -- Preserve the original single-pass cost for queues the native helper
        -- cannot prove, including ordinary untagged actions from other mods.
        while i <= #self.queue.queue do
            local action = self.queue.queue[i]
            local token, last = action.toolkitQueueOperation, i
            while token and last < #self.queue.queue
                and self.queue.queue[last + 1].toolkitQueueOperation == token do last = last + 1 end
            for index = i, last do
                if self.queue.queue[index] == self.queue.current then self.currentIndex = index end
            end
            if token and self.expanded[token] ~= nil then live[token] = true end
            local grouped = last > i or Toolkit.ActionQueueBatch.isGrouped(action)
            if grouped then append(action, token, true, i, last, i, last, Panel.taskTitle(self.queue, i, last)) end
            if not grouped or self.expanded[token] then
                for index = i, last do
                    append(self.queue.queue[index], token, nil, index, index, i, last)
                end
            end
            groupCount = groupCount + 1
            i = last + 1
        end
    else
        while i <= #self.queue.queue do
            local action = self.queue.queue[i]
            local token, last = action.toolkitQueueOperation, i
            groupCount = groupCount + 1
            local cached = cachedGroups and cachedGroups[groupCount]
            if cached then
                last = cached.last
            else
                while token and last < #self.queue.queue
                    and self.queue.queue[last + 1].toolkitQueueOperation == token do last = last + 1 end
            end
            if token and self.expanded[token] ~= nil then live[token] = true end
            -- Only structure is reused: batch state, expansion and title contracts
            -- can change independently, so keep their per-group checks live.
            local grouped = last > i or not not Toolkit.ActionQueueBatch.isGrouped(action)
            local expanded = grouped and not not self.expanded[token]
            local task = grouped and Panel.taskTitle(self.queue, i, last) or nil
            if cached and (cached.grouped ~= grouped or cached.expanded ~= expanded or cached.task ~= task) then
                rebuild = true
            end
            if groups then
                local group = cached or {last = last}
                group.grouped, group.expanded, group.task = grouped, expanded, task
                groups[groupCount] = group
            end
            if rebuild then
                if grouped then append(action, token, true, i, last, i, last, task) end
                if not grouped or expanded then
                    for index = i, last do
                        append(self.queue.queue[index], token, nil, index, index, i, last)
                    end
                end
            else
                -- Preserve the proven prefix without walking every expanded child.
                rowCount = rowCount + (grouped and 1 or 0) + ((not grouped or expanded) and last - i + 1 or 0)
            end
            i = last + 1
        end
    end
    local pending = projectedPending or pendingRows(self.queue.character)
    self.pendingReturnCount = #pending
    for index, entry in ipairs(pending) do
        append(entry.item, nil, nil, nil, nil, nil, nil, nil, entry, index)
        groupCount = groupCount + 1
    end
    projection.groups = groups
    for token in pairs(self.expanded) do if not live[token] then self.expanded[token] = nil end end
    if rows or #previousRows ~= rowCount then
        if not rows then
            rows = {}
            for index = 1, rowCount do rows[index] = previousRows[index] end
        end
        local scroll = self.list:getYScroll()
        self.list:clearGesture()
        self.list:clear()
        self.list.selected = -1
        local height = 0
        for index, nextRow in ipairs(rows) do
            self.list:addItem("", nextRow.item)
            local added = self.list.items[index]
            added.operation, added.header, added.first, added.last = nextRow.operation, nextRow.header, nextRow.first, nextRow.last
            added.groupFirst, added.groupLast = nextRow.groupFirst, nextRow.groupLast
            added.index, added.task = index, nextRow.task
            added.neatPending, added.neatPendingIndex = nextRow.neatPending, nextRow.neatPendingIndex
            if nextRow.header and not self.expanded[nextRow.operation] then
                added.height = self.list.itemheight + getTextManager():getFontHeight(UIFont.Small) + 2
            end
            height = height + added.height
            if nextRow.item == selected and nextRow.header == selectedHeader
                and (nextRow.neatPending and nextRow.neatPending.entry or nil) == selectedPending then self.list.selected = index end
        end
        self.list:setScrollHeight(height)
        self.list:setYScroll(scroll)
    end
    self.projectedRows, self.projectedRowCount = self.list.items, #self.list.items
    self.title = getText("UI_PZSurvivorToolkit_queue_title", groupCount)
    self:updateRecovery()
    self:updateBlockedReturns()
end

function Panel:clearSnapshots()
    self.projection, self.projectedRows, self.projectedRowCount = nil, nil, nil
    self.currentIndex, self.pendingReturnCount = nil, nil
    self.list:clearGesture()
    self.list.cancelFeedback = nil
    self.list:clear()
    self.expanded = {}
    self.returnEntries, self.returnRevision, self.returnBackend, self.returnCount, self.returnIndex = nil, nil, nil, nil, nil
    self.returnRejected, self.returnRenderedIndex, self.returnRenderedRejected = nil, nil, nil
    if self.keepReturnButton then
        self.keepReturnButton.returnId, self.keepReturnButton.returnBackend = nil, nil
        self.keepReturnButton:setVisible(false); self.nextReturnButton:setVisible(false)
    end
    if self.returnVisible then self.returnVisible = false; self:onResize() end
end

function Panel:onResize()
    ISCollapsableWindow.onResize(self)
    if not self.list then return end
    self.list:setWidth(self.width - 16)
    self.list:setHeight(self.height - self.list.y - 12 - (self.recoveryVisible and 30 or 0) - (self.returnVisible and 30 or 0))
    if self.restoreButton then
        self.restoreButton:setY(self.height - 34); self.restoreButton:setWidth(self.width - 50)
        self.forgetButton:setY(self.height - 34); self.forgetButton:setX(self.width - 34)
    end
    if self.keepReturnButton then
        local y = self.height - 34 - (self.recoveryVisible and 30 or 0)
        self.keepReturnButton:setY(y); self.keepReturnButton:setWidth(self.width - (self.returnCount and self.returnCount > 1 and 50 or 16))
        self.nextReturnButton:setY(y); self.nextReturnButton:setX(self.width - 34)
        self.keepReturnButton.returnId, self.keepReturnButton.returnBackend = nil, nil
    end
    self.list:clearGesture()
end

function Panel.refresh()
    for playerNum = 0, getNumActivePlayers() - 1 do
        local player = getSpecificPlayer(playerNum)
        local queue = player and ISTimedActionQueue.queues[player]
        local recovery = Toolkit.ActionQueueRecovery
        local saved = recovery and player and recovery.info(player)
        local execution = returnBackend()
        local failures = execution and player and execution.blockedReturnInfo(player)
        local failedReturn = failures and failures.count > 0
        local pending = player and pendingRows(player) or noPendingRows
        local pendingReturn = #pending > 0
        if (saved or failedReturn or pendingReturn) and not queue then queue = ISTimedActionQueue.getTimedActionQueue(player) end
        local panel = panels[playerNum]
        if panel and panel.queue ~= queue then
            positions[playerNum] = {x = panel:getX(), y = panel:getY()}
            panel:clearSnapshots()
            panel:removeFromUIManager()
            panels[playerNum], panel = nil, nil
        end
        local visible = Toolkit.Settings.actionQueue() and player and not player:isDead()
            and queue and (#queue.queue > 0 or saved ~= nil or failedReturn or pendingReturn)
        if visible and not panel then
            local position = positions[playerNum]
            local x = position and position.x or getPlayerScreenLeft(playerNum) + math.max(80, getPlayerScreenWidth(playerNum) - 440)
            local y = position and position.y or getPlayerScreenTop(playerNum) + math.max(40, getPlayerScreenHeight(playerNum) - 300)
            panel = Panel:new(x, y, 360, 240)
            panel.queue, panel.playerNum = queue, playerNum
            panel.minimumWidth, panel.minimumHeight = 240, 160
            panel:initialise()
            panel:addToUIManager()
            panels[playerNum] = panel
        end
        if panel then
            panel:setVisible(visible == true)
            if visible then panel:update(pending) end
            if not visible then
                panel:clearSnapshots()
            end
        end
    end
    for playerNum, panel in pairs(panels) do
        if playerNum >= getNumActivePlayers() then
            positions[playerNum] = {x = panel:getX(), y = panel:getY()}
            panel:clearSnapshots()
            panel:removeFromUIManager()
            panels[playerNum] = nil
        end
    end
end

Events.OnTickEvenPaused.Add(Panel.refresh)
