-- The stock composter already publishes replacement items. Its surviving
-- drainable uses plain Use(), so publish the authoritative remaining charge
-- through the same item-fields path as UseAndSync().
if not isServer() or isClient() then return end
require 'TimedActions/ISAddCompost'
local Proof=require 'PZSurvivorToolkit/SourceProof'
local class=ISAddCompost
local complete=Proof.own(class,'complete')
if not Proof.closure(complete,'ISAddCompost.lua')
    or not Proof.matches('media/lua/shared/TimedActions/ISAddCompost.lua',3422330463,nil,true) then return end

class.complete=function(action)
    local item,actor=action.item,action.character
    local root=actor and actor:getInventory()
    if getmetatable(action)~=class or not root or not instanceof(item,'DrainableComboItem')
        or item:getFullType()~='Base.CompostBag' or item:getContainer()~=root
        or root:getItemWithID(item:getID())~=item then return complete(action) end
    local before=item:getCurrentUses()
    local result=complete(action)
    if result==true and item:getContainer()==root and root:getItemWithID(item:getID())==item
        and item:getCurrentUses()<before then item:syncItemFields() end
    return result
end
