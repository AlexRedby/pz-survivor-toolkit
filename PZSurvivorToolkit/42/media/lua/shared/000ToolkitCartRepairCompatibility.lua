if not getActivatedMods():contains("SaucedCarts") then return end

require "SaucedCarts/TimedActions/ISCartRepairAction"
local Proof = require "PZSurvivorToolkit/SourceProof"
local action = ISCartRepairAction
local findMaterial = action and action.findRepairItem
if not Proof.closure(findMaterial, "ISCartRepairAction.lua")
    or not Proof.matches("media/lua/shared/SaucedCarts/TimedActions/ISCartRepairAction.lua",
        4275474108, "SaucedCarts", true) then return end

-- RepairMenu already selects from nested bags. Resolve its same item ID on
-- both VMs, while keeping the original lookup for materials stored in the cart.
function action:findRepairItem()
    local inventory = self.character:getInventory()
    return (inventory and inventory:getItemById(self.repairItemId)) or findMaterial(self)
end
