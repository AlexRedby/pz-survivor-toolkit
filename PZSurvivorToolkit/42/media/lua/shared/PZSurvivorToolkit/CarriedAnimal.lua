-- Only a live animal carried in both hands has this inventory identity.
return function(player)
    if not player or player:isDead() then return end
    local holder = player:getPrimaryHandItem()
    if not holder or holder ~= player:getSecondaryHandItem() or not instanceof(holder, 'AnimalInventoryItem')
        or holder:getContainer() ~= player:getInventory()
        or player:getInventory():getItemWithID(holder:getID()) ~= holder then return end
    local animal = holder:getAnimal()
    if not instanceof(animal, 'IsoAnimal') or animal:isExistInTheWorld()
        or animal:isDead() or animal:getVehicle() then return end
    return holder, animal
end
