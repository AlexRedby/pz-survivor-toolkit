-- Single-player milking ends through forceStop on the tick *after* a
-- successful dose. Observe that dose and the actual native stop separately.
-- Host already uses forceComplete on the server and perform on the client.
local Toolkit = PZSurvivorToolkit
local Lifecycle = Toolkit.ActionQueueLifecycle
local receipt, stopping, revoked = {}, {}, {}

local function float32(value)
    local color = Color.new()
    color:set(value, 0, 0, 1)
    return color:getR()
end

-- Milk All may choose a new vessel during milk(). Its first stock candidate
-- can even be full while a different type has space. Keep the whole eligible
-- set for All, or only the selected type for an explicit choice.
local function snapshot(action, terminal)
    local actor, animal = action.character, action.animal
    local root, data = actor:getInventory(), animal:getData()
    local kind = data:getBreed():getMilkType()
    local fluid = Fluid.Get(kind)
    local bucket = action.bucket
    if not fluid or (action.all ~= nil and type(action.all) ~= 'boolean') or not (action.all or bucket) then return end
    local choices = root:getAvailableFluidContainer(kind)
    local vessels, full, selected = {}, true, false
    for i = 0, choices:size()-1 do
        local item = choices:get(i)
        if action.all or item:getFullType() == bucket:getFullType() then
            local component = item:getFluidContainer()
            if item:getContainer() ~= root or not component then return end
            local filled = component:isFull()
            vessels[#vessels+1] = {
                item=item, id=item:getID(), component=component, capacity=component:getCapacity(),
                amount=component:getAmount(), milk=component:getSpecificFluidAmount(fluid), full=filled,
            }
            if item == bucket then selected = true end
            if not filled then full = false end
        end
    end
    if #vessels == 0 then return end
    if bucket and not selected then
        -- Stock switches by type before checking the remaining milk. On
        -- exhaustion that unused fallback may contain another fluid. It is
        -- never payment and the original vessel must still be present.
        if not terminal or terminal.milk >= .1 or not terminal.bucket or not terminal.bucket:getFluidContainer():isFull()
            or bucket:getContainer() ~= root or bucket:getFullType() ~= terminal.bucket:getFullType()
            or bucket:getFluidContainer():isFull() then return end
    end
    return {root=root, data=data, kind=kind, milk=data:getMilkQuantity(), all=action.all, bucket=bucket,
        vessels=vessels, full=full}
end

-- Only a native change in the actual destination may pay for a dose.
-- The cow is debited by the clamped float gain, including a partial bottle.
local function matches(before, after, dose)
    if not after or before.data ~= after.data or before.root ~= after.root
        or before.kind ~= after.kind or before.all ~= after.all or #before.vessels ~= #after.vessels then return false end
    local gain
    for i, old in ipairs(before.vessels) do
        local new = after.vessels[i]
        if old.item ~= new.item or old.id ~= new.id or old.component ~= new.component
            or old.capacity ~= new.capacity then return false end
        if dose and new.item == after.bucket then
            if gain or old.full or new.milk <= old.milk or new.amount <= old.amount
                or new.amount > float32(old.amount + float32(.1)) then return false end
            gain = float32(new.amount - old.amount)
        elseif new.amount ~= old.amount or new.milk ~= old.milk or new.full ~= old.full then
            return false
        end
    end
    if not dose then return before.milk == after.milk end
    return gain and before.milk >= .1 and after.milk < before.milk and after.milk == float32(before.milk - gain)
end

local function install(native, hooks, candidate, unchanged)
    if isClient() or isServer() then return end
    local scope

    local function begin(action, paid)
        if paid == revoked or paid == stopping then return end
        local queue, actor, animal, current = candidate(action)
        local token = action.toolkitQueueOperation
        if not queue or token and (type(token) ~= 'table' or token.toolkitCancelled) then return end
        local before = snapshot(action)
        if not before then return end
        if paid and (paid.queue ~= queue or paid.list ~= queue.queue or paid.generation ~= queue.toolkitOperationGeneration
            or paid.actor ~= actor or paid.animal ~= animal
            or paid.current ~= current or paid.token ~= action.toolkitQueueOperation
            or paid.after.bucket ~= action.bucket or not matches(paid.after, before)) then return end
        return {action=action, queue=queue, actor=actor, animal=animal, current=current, before=before,
            list=queue.queue, generation=queue.toolkitOperationGeneration, token=token, paid=paid ~= nil}
    end

    local function credit(step)
        local action = step.action
        if step.stopping or not step.calm or candidate(action) ~= step.queue
            or action.character ~= step.actor or action.animal ~= step.animal or action.action ~= step.current then return end
        local after = snapshot(action)
        if matches(step.before, after, true) then
            step.before, step.after = nil, after
            action[receipt] = step
        end
    end

    local function naturalStop(step)
        local action, queue, before = step.action, step.queue, step.before
        if not step.paid or not step.calm or not (before.milk < .1 or before.full) then return end
        local tail = queue.queue[2]
        if not tail or tail == action or tail.character ~= step.actor or tail.action then return end
        local token = tail.toolkitQueueOperation
        if token ~= nil and type(token) ~= 'table' then return end
        local selected = action.bucket
        local function validate()
            local actor, animal = step.actor, step.animal
            return not isClient() and not isServer() and unchanged(action)
                and action.character == actor and action.animal == animal and action.action == step.current
                and actor:getSquare() ~= nil and animal:getSquare() ~= nil and animal:getHealth() > 0
                and native.isValid(action) and action.bucket == selected and selected ~= nil
                and queue.queue == step.list and queue.toolkitOperationGeneration == step.generation
                and queue.queue[2] == tail and tail.character == actor and not tail.action
                and not (step.token and step.token.toolkitCancelled) and not (token and token.toolkitCancelled)
                and action.toolkitQueueOperation == step.token and tail.toolkitQueueOperation == token
                and select(2, Toolkit.ActionQueueOperations.bounds(queue, action)) == 1
                and matches(before, snapshot(action, before))
        end
        step.admitted = Lifecycle.prepareStop(queue, action, 'native-milking-ended', 'action', {
            guarded=true, validate=validate, admit=function()
                return candidate(action) == queue and validate()
            end,
        })
    end

    hooks.milk = function(action)
        if isClient() or isServer() then return native.milk(action) end
        local paid, previous = action[receipt], scope
        if paid == revoked and not previous then return native.milk(action) end
        -- A missing observation invalidates the rest of this action. Later
        -- doses still belong to the game but cannot start a second proof.
        action[receipt] = revoked
        local ok, step = pcall(begin, action, paid)
        scope = ok and step or nil
        local success, result = pcall(native.milk, action)
        scope = previous
        if not success then
            if ok and step and step.admitted then Lifecycle.invalidateStop(step.queue, action) end
            error(result, 0)
        end
        if ok and step then pcall(credit, step) end
        return result
    end

    hooks.stress = function(action)
        local stressed = native.stress(action)
        if scope and scope.action == action then scope.calm = scope.calm == nil and stressed == false end
        return stressed
    end

    hooks.forceStop = function(action, ...)
        action[receipt] = revoked
        if scope and scope.action == action and not scope.stopping then
            scope.stopping = true
            pcall(naturalStop, scope)
            if scope.admitted then action[receipt] = stopping end
        end
        return native.forceStop(action, ...)
    end

    hooks.stop = function(action, ...)
        local admitted = action[receipt] == stopping
        action[receipt] = nil
        if not admitted then return native.stop(action, ...) end
        return Lifecycle.runStop(action, native.stop, ...)
    end
end

return install
