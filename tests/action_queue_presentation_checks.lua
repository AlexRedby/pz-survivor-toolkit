-- Loaded by the labels suite with actual EN/RU translation dictionaries.
local definitions = PZSurvivorToolkit.ActionQueueDefinitions
local labels = PZSurvivorToolkit.ActionQueueLabels
local nativeCount = 0
for id, entry in pairs(definitions.entries) do
    if id:sub(1, 7) == 'native.' then
        -- Toolkit continuations reuse this registry and get the same label checks.
        if not id:match('^native%.PZSurvivorToolkit') then nativeCount = nativeCount + 1 end
        assert(entry.presentation and not entry.behavior, 'presentation must not grant behavior')
        for _, kind in ipairs(entry.types) do
            local action = {Type = kind}
            local title = labels.title(action)
            assert(title ~= '' and not title:find(kind, 1, true), 'native technical title: ' .. kind)
            assert(not title:find('%%[1-9]'), 'native unresolved title arguments: ' .. kind)
            if NativeActionRoot then
                for _, language in ipairs({'EN', 'RU'}) do
                    local translations = ActionQueueTranslations[language]
                    assert(translations[entry.presentation.key], language .. ': missing ' .. entry.presentation.key)
                    for _, key in pairs(entry.presentation.modes or {}) do
                        assert(translations[key], language .. ': missing mode ' .. key)
                    end
                end
            end
            assert(definitions.inspect(action) == nil)
        end
    end
end
assert(nativeCount == 284, 'explicit native presentation count must match audited catalog')
if NativeActionRoot then
    assert(ActionTitleSources and #ActionTitleSources.native > 0, 'installed game action catalog is empty')
    for _, kind in ipairs(ActionTitleSources.native) do
        local id = definitions.types[kind]
        assert(id and id:match('^native%.'), 'game action without a native title: ' .. kind)
    end
    for _, kind in ipairs(ActionTitleSources.PZSurvivorToolkit) do
        assert(definitions.types[kind], 'Toolkit action without a title: ' .. kind)
    end
end

local descriptor = {key = 'UI_PZSurvivorToolkit_queue_action_walk'}
definitions.register('test.late', {types = {'LateAction'}, presentation = descriptor})
assert(definitions.resolve({Type = 'LateAction'}) == descriptor)
assert(definitions.behavior({Type = 'LateAction'}) == nil)
local safe = {Type = 'LateAction', verified = true}
local behavior = {types = {'LateAction'}, matches = function(action) return action == safe end,
    inspect = function() return {resources = {}} end}
definitions.registerBehavior('test.late.behavior', behavior)
assert(definitions.inspect(safe).resources)
assert(definitions.inspect({Type = 'LateAction'}) == nil, 'Type match must not grant a contract')
definitions.registerBehavior('test.ambiguous', {types = {'LateAction'}, matches = function(action) return action == safe end,
    inspect = function() error('ambiguous inspector must not run') end})
assert(definitions.inspect(safe) == nil, 'ambiguous behavior must fail closed')
assert(not pcall(definitions.register, 'test.duplicate', {types = {'LateAction'}, presentation = {key = 'x'}}))
assert(not pcall(definitions.register, 'test.late', {types = {'LateAction'}, presentation = {key = 'x'}}))
assert(not pcall(definitions.registerBehavior, 'test.invalid', {matches = function() return true end}))
for _, types in ipairs({false, {}, {""}, {"Duplicate", "Duplicate"}, {false}}) do
    assert(not pcall(definitions.registerBehavior, 'test.invalid-domain', {types = types,
        matches = function() return true end, inspect = function() return {} end}))
end
assert(not definitions.entries['test.invalid-domain'], 'invalid registration must leave no partial entry')
local calls = 0
local contract = {items = {}, targets = {}}
local isolated = {types = {'IsolatedAction'}, matches = function(action)
    calls = calls + 1
    return action.verified
end, inspect = function() return contract end}
definitions.register('test.isolated', {types = {'PresentationOnly'}, presentation = descriptor, behavior = isolated})
definitions.registerBehavior('test.isolated', isolated)
assert(definitions.inspect({Type = 'IsolatedAction', verified = true}) == contract,
    'behavior domains differ from presentation domains and repeated registration stays unique')
assert(calls == 1)
assert(not definitions.inspect({Type = 'PresentationOnly', verified = true}) and calls == 1,
    'a presentation type cannot run the behavior matcher')
assert(not definitions.inspect({Type = 'IsolatedAction'}) and calls == 2, 'type routing still requires the matcher')
assert(not definitions.inspect({Type = 'UnknownType'}) and calls == 2)
assert(not definitions.behavior(nil))

getTexture = function(path) return path end
local function item(text)
    return {class = 'InventoryItem', getDisplayName = function() return text end,
        getTex = function() return text .. ' icon' end}
end
local vehicle = {class = 'BaseVehicle', getScript = function()
    return {getName = function() return 'Car' end, getCarModelName = function() return 'Car' end}
end}
local part = {class = 'VehiclePart', getId = function() return 'Engine' end,
    getVehicle = function() return vehicle end}
local wreck = {Type = 'ISRemoveBurntVehicle', vehicle = vehicle, item = item('Blowtorch')}
assert(not labels.label(wreck):find('Blowtorch', 1, true), 'tool must not replace vehicle target')
assert(not labels.icon(wreck):find('Blowtorch', 1, true), 'tool must not replace vehicle icon')
assert(labels.icon({Type = 'ISWalkToTimedActionF'}):find('Walking', 1, true))
assert(labels.icon({Type = 'ISRadioAction', device = item('Radio')}) == 'Radio icon')
local repair = labels.label({Type = 'ISFixVehiclePartAction', vehiclePart = part, item = item('Donor')})
assert(repair:find(getText('IGUI_VehiclePartEngine'), 1, true) and repair:find(getText('IGUI_VehicleNameCar'), 1, true) and not repair:find('Donor', 1, true))
local function assertTitle(action, key)
    assert(labels.title(action) == getText(key), action.Type .. ': expected ' .. key)
end
assertTitle({Type = 'ISChamberRound'}, 'UI_optionscreen_binding_ChamberRound')
assertTitle({Type = 'ISClimbLadderAction', down = false}, 'ContextMenu_Climb_Ladder')
assertTitle({Type = 'ISClimbLadderAction', down = true}, 'ContextMenu_Climb_Down_Ladder')
assertTitle({Type = 'ISForceOpen'}, 'ContextMenu_Force')
assertTitle({Type = 'ISMakeUpUIAction'}, 'IGUI_SelectMakeUp')
local plug = {Type = 'ISPlugUnplugAction'}
local plugLabel = 'UI_PZSurvivorToolkit_queue_native_ISPlugUnplugAction'
assertTitle(plug, plugLabel)
local probes = 0
plug.object = {index = 1, unplugged = true, getObjectIndex = function(self) return self.index end,
    isUnplugged = function(self) probes = probes + 1; return self.unplugged end}
assertTitle(plug, plugLabel)
assert(probes == 0, 'unverified object getter was called')
plug.object.class = 'IsoObject'
assertTitle(plug, 'ContextMenu_PlugIn')
plug.object.unplugged = false
assertTitle(plug, 'ContextMenu_Unplug')
plug.object.index = -1
assertTitle(plug, plugLabel)
assert(probes == 2, 'direction was read from a removed object')
assertTitle({Type = 'ISReadMapItem'}, 'ContextMenu_CheckMap')

local prefix = 'UI_PZSurvivorToolkit_queue_action_'
assertTitle({Type = 'LootSorterWalkAction'}, prefix .. 'walk')
assertTitle({Type = 'LootSorterCraftTriggerAction'}, prefix .. 'craft')
local deposit = {Type = 'LootSorterDeposit', item = {class = 'InventoryItem', getDisplayName = function() return 'Flour' end}}
assertTitle(deposit, prefix .. 'transfer')
assert(labels.describe(deposit).target == 'Flour')
local media = {Type = 'PZSTVehicleRadioMediaAction', isRemove = false,
    part = {class = 'VehiclePart', getId = function() return 'Radio' end}}
assertTitle(media, prefix .. 'insert_media')
assert(labels.describe(media).target == getText('IGUI_VehiclePartRadio'))
media.isRemove = true
assertTitle(media, prefix .. 'eject_media')
for _, kind in ipairs({'LootSorterWalkAction', 'LootSorterCraftTriggerAction', deposit.Type, media.Type}) do
    assert(definitions.inspect({Type = kind}) == nil, 'title granted an edit contract for ' .. kind)
end
assert(labels.title({Type = 'ISApplyBandage', doIt = true}) ~= labels.title({Type = 'ISApplyBandage', doIt = false}))
assert(labels.title({Type = 'ISStitch', doIt = true}) ~= labels.title({Type = 'ISStitch', doIt = false}))
assert(labels.title({Type = 'ISSplint', doIt = true}) ~= labels.title({Type = 'ISSplint', doIt = false}))
assert(labels.title({Type = 'ISActivateGenerator', activate = true}) ~= labels.title({Type = 'ISActivateGenerator', activate = false}))
assert(labels.title({Type = 'ISLightActions', mode = 'AddLightBulb'}) ~= labels.title({Type = 'ISLightActions', mode = 'RemoveLightBulb'}))
assert(labels.preparation({Type = 'PJCK_SequenceWaitAction'}))
-- Current restoration keeps native transfers; presentation/Type alone grants
-- neither preparation status nor cleanup/edit authority.
assert(not labels.preparation({Type = 'ISInventoryTransferAction'}))
assert(definitions.inspect({Type = 'ISInventoryTransferAction'}) == nil)
for _, kind in ipairs({'P4RestoreAction', 'P4RestoreFloorAction'}) do
    assert(not labels.preparation({Type = kind}), 'retired P4 type must not imply preparation')
    assert(definitions.resolve({Type = kind}) == nil, 'retired P4 type must have no registered presentation')
    assert(definitions.inspect({Type = kind}) == nil, 'retired P4 type must not grant behavior')
end
local token = {}
local craft = {Type = 'ISHandcraftAction', toolkitQueueOperation = token}
local transfer = {Type = 'ISInventoryTransferAction', toolkitQueueOperation = token}
local queue = {queue = {craft, transfer}}
local title = definitions.taskTitle(queue, 1, 2, true)
queue.queue = {transfer}
assert(definitions.taskTitle(queue, 1, 1, true) == title, 'return keeps original operation identity')
queue.queue = {craft, {Type = 'ISReadABook', toolkitQueueOperation = token}, transfer}
assert(definitions.taskTitle(queue, 1, 3, true) ~= title, 'adding main work updates mixed title')
local errorItem = {class = 'InventoryItem', getDisplayName = function() error('deleted item') end,
    getTex = function() error('removed texture') end}
assert(labels.label({Type = 'ISInventoryTransferAction', item = errorItem}))
assert(labels.icon({Type = 'ISInventoryTransferAction', item = errorItem}):find('Icon_Tools', 1, true))
local callbackDescriptor = {key = 'UI_PZSurvivorToolkit_queue_action_walk',
    title = function() return 'Custom title', 'custom' end,
    target = function() return 'Custom target' end,
    icon = function() return 'custom-icon' end,
    details = function() return 'Custom detail' end}
definitions.register('test.callbacks', {types = {'CustomPresentation'}, presentation = callbackDescriptor})
assert(labels.label({Type = 'CustomPresentation'}) == 'Custom title: Custom target')
assert(labels.icon({Type = 'CustomPresentation'}) == 'custom-icon')
assert(labels.describe({Type = 'CustomPresentation'}).details == 'Custom detail')
assert(definitions.inspect({Type = 'CustomPresentation'}) == nil)
definitions.registerBehavior('test.matchError', {types = {'CustomPresentation'}, matches = function() error('removed object') end,
    inspect = function() error('must not run') end})
assert(definitions.inspect({Type = 'CustomPresentation'}) == nil)
assert(definitions.inspect({Type = 'IsolatedAction', verified = true}) == contract,
    'an unrelated matcher exception must not disable this type')
definitions.registerBehavior('test.same-type-error', {types = {'IsolatedAction'},
    matches = function() error('same-type uncertainty') end, inspect = function() error('must not run') end})
assert(not definitions.inspect({Type = 'IsolatedAction', verified = true}),
    'uncertainty inside the applicable domain must still fail closed')
local explanation = labels.decisionDetails({allowed = false,
    blocker = {Type = 'ISReadABook'}, resource = item('Shared item')})
assert(explanation:find('Shared item', 1, true))
assert(labels.decisionDetails({allowed = true, blocker = {Type = 'ISReadABook'}}) == nil)
assert(labels.decisionDetails({allowed = false, resource = 'private-resource-id'}) == nil)
assert(not labels.priorityWaiting('private-developer-state'):find('private-developer-state', 1, true))
assert(labels.title({Type = 'PZSurvivorToolkitSetStoveState', desired = true})
    ~= labels.title({Type = 'PZSurvivorToolkitSetStoveState', desired = false}))
print('Action queue native presentation checks passed.')
