-- Run the installed definitions and action with doubles at the Java boundary.
if not NativeActionRoot then
    if TestCoverage then TestCoverage('source-contract', 'skipped', 'Native makeup synchronization requires game sources.') end
    return
end

local fixture = assert(loadfile(ProjectRoot .. '/tests/support/action_queue_native.lua'))()
fixture.native('shared/Definitions/MakeUpDefinitions.lua')
fixture.native('shared/TimedActions/ISApplyMakeUp.lua')

local slot = 'base:makeup_eyes'
local selectedType = 'Base.MakeUp_Crow'
local function setup(uses, replace)
    local player, inventory = fixture.player, fixture.player:getInventory()
    local calls, items = {}, {}
    local previous = replace and {} or nil
    local worn, selected = previous, nil
    local kit = {uses = uses, container = inventory}
    player.primary = kit
    items[kit] = true
    if previous then items[previous] = true end

    function inventory:AddItem(item)
        items[item] = true
        calls[#calls + 1] = 'add'
    end
    function inventory:contains(item) return items[item] == true end
    function inventory:Remove(item)
        assert(item == previous and items[item], 'wrong item removed from inventory')
        items[item] = nil
        calls[#calls + 1] = 'remove'
    end
    function player:getWornItem(location) return location == slot and worn or nil end
    function player:setWornItem(location, item)
        assert(location == slot and item == selected, 'wrong makeup equipped')
        worn = item
        calls[#calls + 1] = 'wear'
    end
    function kit:getMakeUpType() return 'Eyes' end
    function kit:UseAndSync()
        assert(self == kit and self.container == inventory, 'wrong makeup supply used')
        calls[#calls + 1] = 'use-and-sync'
        self.uses = self.uses - 1
        -- DrainableComboItem's server path synchronizes remaining uses or removes the depleted kit.
        if self.uses == 0 then
            player.primary = nil
            items[self] = nil
            calls[#calls + 1] = 'sync-depletion'
            self.container = nil
        else
            calls[#calls + 1] = 'sync-uses'
        end
    end

    instanceItem = function(kind)
        assert(kind == selectedType, 'wrong cosmetic created')
        selected = {getBodyLocation = function() return slot end}
        calls[#calls + 1] = 'create'
        return selected
    end
    sendAddItemToContainer = function(container, item)
        assert(container == inventory and item == selected and items[item], 'wrong cosmetic sent to inventory')
        calls[#calls + 1] = 'sync-add'
    end
    sendRemoveItemFromContainer = function(container, item)
        assert(container == inventory and item == previous and items[item], 'wrong cosmetic sent for removal')
        calls[#calls + 1] = 'sync-remove'
    end
    sendClothing = function(character, location, item)
        assert(character == player and location == slot and item == worn and item == selected, 'wrong worn makeup sent')
        calls[#calls + 1] = 'sync-wear'
    end

    return player, kit, calls, function()
        assert(selected and worn == selected and items[selected], 'selected makeup was not installed')
        if previous then assert(not items[previous], 'previous makeup remained in inventory') end
        if kit.uses == 0 then
            assert(not items[kit] and not kit.container and not player.primary, 'depleted held kit remained equipped')
        else
            assert(items[kit] and kit.container == inventory and player.primary == kit, 'usable kit was removed')
        end
    end
end

local player, kit, calls, check = setup(2, false)
assert(ISApplyMakeUp:new(player, kit, selectedType):complete() == true)
assert(kit.uses == 1 and table.concat(calls, ' ') == 'create add sync-add wear sync-wear use-and-sync sync-uses')
check()

player, kit, calls, check = setup(1, true)
assert(ISApplyMakeUp:new(player, kit, selectedType):complete() == true)
assert(kit.uses == 0 and table.concat(calls, ' ') ==
    'create add sync-add sync-remove remove wear sync-wear use-and-sync sync-depletion')
check()

player, kit, calls = setup(1, false)
assert(ISApplyMakeUp:new(player, kit, 'Base.MakeUp_CamoFullFace1'):complete() == false, 'incompatible kit was accepted')
assert(ISApplyMakeUp:new(player, nil, selectedType):complete() == false, 'missing kit was accepted')
assert(kit.uses == 1 and #calls == 0, 'rejected makeup changed inventory or consumed the kit')

print('Native makeup completion synchronized the selected cosmetic, its replacement and kit use.')
if TestCoverage then TestCoverage('source-contract', 'passed') end
