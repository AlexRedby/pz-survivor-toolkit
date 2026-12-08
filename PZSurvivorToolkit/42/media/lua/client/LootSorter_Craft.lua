-- Quartermaster: craft-fetch engine.
-- Given a recipe + desired quantity, the character walks to the designated boxes that hold the
-- missing ingredients, hauls them into the main inventory, then runs the captured recipe
-- with a private HandcraftLogic and the controls' existing batch callbacks.
--
-- The right-click hooks + quantity slider that call in here live in LootSorter_CraftMenu.lua.
-- Depends on LootSorter.gatherBoxes / WalkAction (Core + WalkAction) and these B42 craft APIs:
--   recipe:getInputs() -> input scripts; input:getResourceType()==ResourceType.Item; input:getIntAmount();
--   input:hasFlag(InputFlag.ToolLeft/ToolRight); CraftRecipeManager.getValidInputScriptForItem(recipe,item);
--   CraftRecipeManager.getAllItemsFromContainers(containers,list); ISInventoryPaneContextMenu.getContainers(player);
--   logic:getPossibleCraftCount(true); ISEntityUI.HandcraftStartMultiple(player,logic,force,qty,addToQueue).
require "TimedActions/ISBaseTimedAction"
require "TimedActions/ISTimedActionQueue"
require "TimedActions/ISInventoryTransferAction"
local Containers = require "PZSurvivorToolkit/QuartermasterCraftContainers"
local CraftState = require "PZSurvivorToolkit/QuartermasterCraftState"
local CraftUnits = require "PZSurvivorToolkit/QuartermasterCraftUnits"
local inventoryContainers, withoutCraftContainers = Containers.inventory, Containers.withoutContext

LootSorter = LootSorter or {}
LootSorter.craft = LootSorter.craft or {}
local Craft = LootSorter.craft
local activeRequests = {}

function Craft.active(player)
    return activeRequests[player] ~= nil
end

local function hasCraftAction(player, request)
    local queue = ISTimedActionQueue.queues[player]
    for _, action in ipairs(queue and queue.queue or {}) do
        if action == request.trigger or action.onStartTarget == request.owner then return true end
    end
    return false
end

local function updateRequests()
    for player, request in pairs(activeRequests) do
        local owner = request.owner
        if request.neat and owner.progressiveCraftBatch then owner:recoverAbandonedBatchIfNeeded() end
        if not (request.neat and owner.progressiveCraftBatch) and not hasCraftAction(player, request) then
            activeRequests[player] = nil
        end
    end
end

if Events and Events.OnTick then Events.OnTick.Add(updateRequests) end
if Events and Events.OnMainMenuEnter then
    Events.OnMainMenuEnter.Add(function()
        for _, request in pairs(activeRequests) do
            if request.neat then
                NC_BatchGameSpeed.untrack(request.owner)
                NC_OutputDestination.cancel(request.owner)
            end
        end
        activeRequests = {}
    end)
end

-- The recipe's consumable ITEM inputs (skips fluids / energy / other resource types).
-- Each entry: { input = inputScript, per = amount-needed-per-craft, tool = is-a-tool (kept, not consumed) }.
local function itemInputs(recipe)
    local out = {}
    local ok = pcall(function()
        local inputs = recipe:getInputs()
        for i = 0, inputs:size() - 1 do
            local inp = inputs:get(i)
            if inp:getResourceType() == ResourceType.Item then
                -- Vanilla marks a kept tool with `mode:keep` (isKeep) and leaves ToolLeft/ToolRight
                -- unset, so testing only the flags treated every tool as a consumable -- a batch of N
                -- crafts then fetched N of them. Flags kept as an OR in case a recipe does set them.
                local keep = false
                pcall(function() keep = inp:isKeep() == true end)
                local tool = keep or inp:hasFlag(InputFlag.ToolLeft) or inp:hasFlag(InputFlag.ToolRight)
                local io; pcall(function() io = recipe:getIndexForIO(inp) end)   -- stable numeric id (robust match)
                local entry = CraftUnits.input(inp)
                if entry then
                    entry.tool, entry.io = tool, io
                    out[#out + 1] = entry
                end
            end
        end
    end)
    if not ok then LootSorter.DBG("itemInputs: failed reading recipe inputs") end
    return out
end

-- Which of myInputs (by index) does this item satisfy? nil if none.
-- Matches the input the game reports (getValidInputScriptForItem) to our list by the recipe's stable
-- IO index (getIndexForIO) -- numeric, so it doesn't depend on Kahlua returning the same wrapper object
-- for the same input across calls. Falls back to wrapper identity only if getIndexForIO is unavailable.
local function inputIndexFor(recipe, myInputs, item, player)
    local matched
    pcall(function()
        local inp = CraftRecipeManager.getValidInputScriptForItem(recipe, item, player)
        if not inp then return end
        local io; pcall(function() io = recipe:getIndexForIO(inp) end)
        for idx, e in ipairs(myInputs) do
            local hit
            if io ~= nil and e.io ~= nil then hit = (e.io == io)   -- robust numeric match
            else hit = (e.input == inp) end                        -- fallback: wrapper identity
            if hit then matched = idx break end
        end
    end)
    return matched
end

-- Respect favourited items -- never pull them for a craft.
local function skipItem(it)
    if not it then return true end
    local skip = false
    pcall(function() if it.isFavorite and it:isFavorite() then skip = true end end)
    return skip
end

-- Ordinary crafting containers and designated storage overlap. Build the
-- fetch plan from a physical-item partition: ordinary
-- sources first, then previously unseen storage items in nearest-box order.
local function collectSources(recipe, myInputs, player, boxes)
    local access, seen = {}, {}
    local boxItems, boxMatch = {}, {}
    local needsOrigin = false
    local function candidate(item)
        local idx = inputIndexFor(recipe, myInputs, item, player)
        return idx and CraftUnits.item(myInputs[idx], idx, item)
    end
    pcall(function()
        local containers = inventoryContainers(player)
        local list = CraftRecipeManager.getAllItemsFromContainers(containers, ArrayList.new())
        for i = 0, list:size() - 1 do
            local item = list:get(i)
            if not seen[item] then
                seen[item] = true
                local units = candidate(item)
                if units then
                    access[#access + 1] = units
                    local source = item:getContainer()
                    if source and not source:isInCharacterInventory(player) then needsOrigin = true end
                end
            end
        end
    end)
    for _, box in ipairs(boxes or {}) do
        local items, matches = {}, {}
        pcall(function()
            local list = box.container:getItems()
            for i = 0, list:size() - 1 do
                local item = list:get(i)
                if not seen[item] then
                    seen[item] = true
                    local units = not skipItem(item) and candidate(item)
                    if units then
                        items[#items + 1] = item
                        matches[#matches + 1] = units
                    end
                end
            end
        end)
        boxItems[#boxItems + 1], boxMatch[#boxMatch + 1] = items, matches
    end
    return access, boxItems, boxMatch, needsOrigin
end

local function refreshInputs(owner)
    local available = assert(inventoryContainers(owner.player), "missing reachable craft containers")
    -- setContainers returns whether the item set changed. An unchanged set is valid.
    owner.logic:setContainers(available)
end

function Craft.ensureOrdinaryInputs(panel)
    withoutCraftContainers(function()
        local reachable = assert(inventoryContainers(panel.player), "missing reachable craft containers")
        local current = panel.logic:getContainers()
        for i = 0, current:size() - 1 do
            if not reachable:contains(current:get(i)) then
                panel.logic:setContainers(reachable)
                panel.logic:autoPopulateInputs()
                return
            end
        end
    end)
end

-- These controllers run the stock batch callbacks without owning a live window.
-- Neat also refreshes this controller between crafts and during deferred PutBack.
local function executionOwner(panel, logic, neat)
    local owner = {player = panel.player, logic = logic, allowBatchCraft = panel.allowBatchCraft}
    if neat then
        local destination = panel.outputDestination
        owner.allCompatibleConsumables = panel.allCompatibleConsumables
        owner.outputDestination = destination and {mode = destination.mode, bagId = destination.bagId, bagType = destination.bagType}
        owner.HandCraftPanel = {updateContainers = function() refreshInputs(owner) end}
        return setmetatable(owner, NC_CraftActionPanel)
    end
    -- The vanilla completion handler updates and sanitizes the remaining quantity.
    owner.entryBox = {getInternalText = function(self) return self.text end,
        setText = function(self, value) self.text = value end}
    return setmetatable(owner, ISWidgetHandCraftControl)
end

function Craft.capture(panel, recipe, surface, craftSquare, neat)
    return withoutCraftContainers(function()
        local source = panel.logic
        local bench = source:getCraftBench()
        local target = surface or (bench and source:getIsoObject())
        local logic = HandcraftLogic.new(panel.player, bench, target)
        logic:setRecipe(recipe)
        assert(logic:getRecipe() == recipe, "craft recipe was not selected")
        local inputs = recipe:getInputs()
        for i = 0, inputs:size() - 1 do
            if inputs:get(i):isVariableAmount() then
                logic:setTargetVariableInputRatio(source:getVariableInputRatio())
                break
            end
        end
        logic:setManualSelectInputs(source:isManualSelectInputs())
        logic:copyManualInputsFrom(source)
        local selection = neat and NC_BatchInputSelection.capture(source) or nil
        return {recipe = recipe, target = target, surface = surface, craftSquare = craftSquare, owner = executionOwner(panel, logic, neat),
            selection = selection, neat = neat}
    end)
end

local function startCraft(request)
    local owner = request.owner
    local logic, player = owner.logic, owner.player
    if request.surface and (request.surface:getObjectIndex() < 0 or player:getCurrentSquare() ~= request.craftSquare) then
        return "Quartermaster: the selected crafting surface is unavailable"
    end
    assert(logic:getRecipe() == request.recipe and logic:getIsoObject() == request.target, "craft target changed")
    refreshInputs(owner)
    logic:autoPopulateInputs()
    if request.selection then
        if not NC_BatchInputSelection.apply(logic, request.selection) and not owner.allCompatibleConsumables then
            return "Quartermaster: selected ingredients are unavailable"
        end
        -- Neat records preferred physical instances separately from manual input types.
        for _, lock in ipairs(request.selection) do
            if lock.preferredId then
                local inputs = logic:getRecipeData():getAllInputItems()
                for i = 0, inputs:size() - 1 do
                    local item = inputs:get(i)
                    if item:getID() == lock.preferredId then
                        NC_InputUseFilter.setPreferredItem(logic, lock.script, item)
                        break
                    end
                end
            end
        end
    end
    local count
    if request.neat then count = owner:getMaxCraftCount(true)
    else count = logic:getPossibleCraftCount(true) end
    local qty = math.min(request.qty, count)
    if qty < 1 then return "Quartermaster: not enough ingredients to craft" end
    local reachable = logic:getAllItems()
    local selected = logic:getRecipeData():getAllInputItems()
    for i = 0, selected:size() - 1 do
        if not reachable:contains(selected:get(i)) then return "Quartermaster: selected ingredients are unavailable" end
    end
    if request.neat then
        owner:startHandcraft(false, qty)
    else
        owner.craftTimes = qty
        owner.entryBox:setText(tostring(qty))
        owner:startHandcraft(false)
    end
end

LootSorter.CraftTriggerAction = ISBaseTimedAction:derive("LootSorterCraftTriggerAction")

function LootSorter.CraftTriggerAction:isValid() return true end
function LootSorter.CraftTriggerAction:update() end
function LootSorter.CraftTriggerAction:start() end

function LootSorter.CraftTriggerAction:perform()
    local ok, message = pcall(withoutCraftContainers, startCraft, self.request)
    if not ok then
        LootSorter.DBG("craft preparation failed: " .. tostring(message))
        message = "Quartermaster: craft could not start"
    end
    if message then LootSorter.notify(self.character, message) end
    CraftState.invalidate()
    ISBaseTimedAction.perform(self)
end

function LootSorter.CraftTriggerAction:stop()
    CraftState.invalidate()
    ISBaseTimedAction.stop(self)
end

function LootSorter.CraftTriggerAction:new(character, request)
    local o = ISBaseTimedAction.new(self, character)
    o.stopOnWalk = false
    o.stopOnRun = false
    o.maxTime = 1
    o.request = request
    return o
end

-- For a surface recipe (needs a table/counter), resolve the surface object and remember the tile to
-- craft from. Returns (surface, craftSquare, ok). ok=false => surface required but none is nearby, so
-- the caller should bail. Non-surface (hand-craft) recipes return (nil, nil, true).
-- Robust across UIs: uses the logic's already-found surface if present, else finds one near the player.
function Craft.surfaceFor(player, logic, recipe)
    if not recipe:isAnySurfaceCraft() then return nil, nil, true end
    local surface = logic:getIsoObject() or ISEntityUI.FindCraftSurface(player, 2)
    local square = player:getCurrentSquare()
    return surface, square, surface ~= nil and square ~= nil
end

-- Entry point: walk the boxes, haul the missing ingredients for `qty` crafts into inventory (one pass,
-- no carry-weight cap for v1), then craft. For a surface recipe pass surface+craftSquare (from
-- surfaceFor) and the character walks back to that tile to craft at the table.
function Craft.gatherAndCraft(player, request)
    local recipe, qty = request.recipe, request.qty
    local surface, craftSquare = request.surface, request.craftSquare
    local myInputs = itemInputs(recipe)
    if #myInputs == 0 then LootSorter.notify(player, "Quartermaster: nothing to fetch for this recipe"); return end

    if LootSorter.applyOptions then pcall(LootSorter.applyOptions) end   -- live range/floor settings (parity with sort)

    withoutCraftContainers(function()
        local boxes = LootSorter.gatherBoxesOrWarn(player)
        if not boxes then return end

        local access, boxItems, boxMatch, needsOrigin = collectSources(recipe, myInputs, player, boxes)
        local returnSquare = surface and craftSquare or needsOrigin and player:getCurrentSquare()

        local result = LootSorter.craftPlan.plan(myInputs, qty, access, boxMatch)   -- pure (unit-tested)

        -- queue: walk to each planned box, transfer its reserved picks into the main inventory
        local queued = 0
        for _, trip in ipairs(result.trips) do
            local b = boxes[trip.box]
            local stand
            pcall(function() stand = AdjacentFreeTileFinder.Find(b.square, player) end)
            if stand then
                ISTimedActionQueue.add(LootSorter.WalkAction:new(player, stand))
                for _, itemIdx in ipairs(trip.picks) do
                    local it = boxItems[trip.box][itemIdx]
                    pcall(function()
                        ISTimedActionQueue.add(ISInventoryTransferAction:new(player, it, it:getContainer(), player:getInventory()))
                        queued = queued + 1
                    end)
                end
            else
                LootSorter.DBG("craft: a box was unreachable, skipping it")
            end
        end

        -- Ordinary world ingredients stay at the starting location. Restore that
        -- reach after fetching, just as a surface craft returns to its workbench.
        if returnSquare and (surface or #result.trips > 0) then
            ISTimedActionQueue.add(LootSorter.WalkAction:new(player, returnSquare))
        end

        -- finally the craft trigger (runs once the fetch + walk-back above have completed)
        request.trigger = LootSorter.CraftTriggerAction:new(player, request)
        activeRequests[player] = request
        ISTimedActionQueue.add(request.trigger)
        LootSorter.notify(player, ("Quartermaster: fetching %d item(s), then crafting up to %d"):format(queued, qty))
    end)
end

LootSorter.DBG("craft engine loaded")
