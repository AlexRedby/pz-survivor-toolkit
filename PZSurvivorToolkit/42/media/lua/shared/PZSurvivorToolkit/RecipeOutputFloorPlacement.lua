local BookPlacement=require 'PZSurvivorToolkit/FloorBookPlacement'
local Floor=require 'PZSurvivorToolkit/RecipeFloorAuthority'

-- Reuse the existing native Drop timing/network path and pose-preserving commit.
-- Special drops (radio objects and lit lights) require stock replacement effects
-- and are deliberately outside this ordinary recipe-output contract.
local Placement=BookPlacement:derive('PZSurvivorToolkitReturnRecipeOutput')
PZSurvivorToolkitReturnRecipeOutput=Placement
local committing={}
local function within(value,low,high)
    return type(value)=='number' and value>=low and value<=high
end
local function apply(self,pose)
    self.xoffset,self.yoffset,self.zoffset=pose.offX,pose.offY,pose.offZ
    self.rotationX,self.rotationY,self.rotation=pose.rx,pose.ry,pose.rz
end
function Placement:isValid()
    local actor,item,square=self.character,self.item,self.sq
    if not actor or not item or not Floor.reachable(actor,square) then return false end
    local root=actor:getInventory()
    local held=root:getItemWithID(item:getID())
    if not held or held:getFullType()~=item:getFullType() or held:getContainer()~=root or held:getWorldItem()
        or held:isFavorite() or actor:isEquipped(held) then return false end
    local class=getClassSimpleName(held)
    if class~='Food' and class~='ComboItem' then return false end
    if isServer() then
        local pose=self[committing] or Floor.claim(actor,held,square,false,self.floorWatch)
        if not pose then return false end
        apply(self,pose)
    elseif isClient() and (type(self.floorWatch)~='number' or self.floorWatch<=0 or self.floorWatch%1~=0) then
        return false
    end
    if not within(self.xoffset,0,1) or not within(self.yoffset,0,1) or not within(self.zoffset,0,1)
        or not within(self.rotationX,-360,360) or not within(self.rotationY,-360,360)
        or not within(self.rotation,-360,360) or self.extended~=false or self.persistent~=true then return false end
    self.item=held
    return ISDropWorldItemAction.isValid(self)
end
function Placement:complete()
    if not self:isValid() then return false end
    if isServer() then
        local pose=Floor.claim(self.character,self.item,self.sq,true,self.floorWatch)
        if not pose then return false end
        apply(self,pose)
        self[committing]=pose
    end
    local ok,result=pcall(BookPlacement.complete,self)
    self[committing]=nil
    if not ok then error(result,0) end
    return result
end
function Placement:new(character,item,sq,xoffset,yoffset,zoffset,rotation,rotationX,rotationY,floorWatch)
    local action=BookPlacement.new(self,character,item,sq,xoffset,yoffset,zoffset,rotation,rotationX,rotationY,false,true)
    action.floorWatch=floorWatch
    return action
end
return Placement
