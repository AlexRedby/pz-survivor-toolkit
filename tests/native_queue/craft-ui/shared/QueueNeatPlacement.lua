local Placement={}

function Placement.isCase(case)
 return case=='neat-placed-auto' or case=='neat-placed-recovery' or Placement.waitingCase(case) or case=='neat-move-waiting-placed-tool' or Placement.keptCase(case) or Placement.movingCase(case) or Placement.activeCase(case)
end

function Placement.movingCase(case)return case=='neat-move-pending-placed-tool'end

function Placement.slowActiveKeptCase(case)return case=='neat-keep-active-placed-tool-slow'end
function Placement.activeKeptCase(case)return case=='neat-keep-active-placed-tool'or Placement.slowActiveKeptCase(case)end
function Placement.deferredCase(case)return case=='neat-defer-active-placed-tool'end
function Placement.activeMovingCase(case)return case=='neat-move-active-placed-tool'or Placement.deferredCase(case)end
function Placement.activeCase(case)return Placement.activeKeptCase(case)or Placement.activeMovingCase(case)end

local timingTraits={}
function Placement.configureTiming(player,case)
 if not Placement.slowActiveKeptCase(case)and not timingTraits[player]then return end
 local traits=player:getCharacterTraits()
 if Placement.slowActiveKeptCase(case)then
  assert(isClient()or isServer(),'slow active placement is a Host-only fixture')
  if not timingTraits[player]then timingTraits[player]={allThumbs=player:hasTrait(CharacterTrait.ALL_THUMBS),
   dextrous=player:hasTrait(CharacterTrait.DEXTROUS)}end
  traits:remove(CharacterTrait.DEXTROUS);traits:add(CharacterTrait.ALL_THUMBS)
 elseif timingTraits[player]then
  local previous=timingTraits[player];timingTraits[player]=nil
  if not previous.allThumbs then traits:remove(CharacterTrait.ALL_THUMBS)end
  if previous.dextrous then traits:add(CharacterTrait.DEXTROUS)end
 end
end
function Placement.timingMatches(player,item,spec)
 return not spec.timing or item and item:getActualWeight()==spec.timing.actualWeight
  and player:hasTrait(CharacterTrait.ALL_THUMBS)==spec.timing.allThumbs
  and player:hasTrait(CharacterTrait.DEXTROUS)==spec.timing.dextrous
end

function Placement.retainedCase(case,player,spec)
 if Placement.keptCase(case)then return true end
 if not Placement.activeKeptCase(case)then return false end
 if not isClient()and not isServer()then return true end
 return player and spec and Placement.keptSnapshot(player,spec)~=nil
end

function Placement.keptCase(case)return case=='neat-keep-pending-placed-tool'end

function Placement.keptSnapshot(player,spec,withHint)
 local item=player:getInventory():getItemById(spec.id)
 if not item or item:getContainer()~=player:getInventory() or item:getWorldItem() or Placement.find(spec.pose,spec.id)then return end
 local result={id=spec.id,rootCount=1,worldCount=0}
 if withHint then
  local hint=NC_ReturnToPlace.getSavedOrigin(item)
  if type(hint)~='table' or hint.version~=1 or not Placement.matches(hint,spec.pose)then return end
  result.hint={};for k,v in pairs(hint)do result.hint[k]=v end
 end
 return result
end

function Placement.waitingCase(case)
 return case=='neat-cancel-waiting-placed-tool'
end

-- Waiting cancellation must preserve the world item without invoking a return
-- or a render-offset repair that could conceal a changed native placement.
function Placement.waitingSnapshot(player,spec)
 local item=Placement.find(spec.pose,spec.id)
 local pose=Placement.pose(item)
 if not Placement.matches(pose,spec.pose) or player:getInventory():getItemById(spec.id) then return end
 return {id=spec.id,pose=pose,rootAbsent=true,worldCount=1}
end

function Placement.square(pose)
 return getCell():getGridSquare(pose.x,pose.y,pose.z)
end

function Placement.pose(item)
 local world=item and item:getWorldItem()
 local sq=world and world:getSquare()
 if not sq or not sq:getWorldObjects():contains(world) or world:getItem()~=item then return end
 return {x=sq:getX(),y=sq:getY(),z=sq:getZ(),offX=world:getOffX(),offY=world:getOffY(),offZ=world:getOffZ(),
  rotX=item:getWorldXRotation(),rotY=item:getWorldYRotation(),rotZ=item:getWorldZRotation(),
  extendedPlacement=world:isExtendedPlacement(),ignoreRemoveSandbox=world:isIgnoreRemoveSandbox()}
end

-- Exercise the native consumer that can snap non-extended items onto surfaces.
-- Keep both observations so a later repair cannot hide an incorrect return.
function Placement.recalculate(item)
 local before=Placement.pose(item)
 if not before then return end
 item:getWorldItem():getSquare():fixPlacedItemRenderOffsets()
 return {before=before,after=Placement.pose(item)}
end

function Placement.matches(actual,expected)
 if not actual then return false end
 for k,v in pairs(expected)do
  local a=actual[k]
  if type(a)~=type(v) then return false end
  if type(v)=='number' then
   if math.abs(a-v)>.0001 then return false end
  elseif a~=v then return false end
 end
 return true
end

function Placement.find(pose,id)
 local sq=Placement.square(pose)
 if not sq then return end
 local worlds=sq:getWorldObjects()
 local item
 for i=0,worlds:size()-1 do
  local candidate=worlds:get(i):getItem()
  if candidate and candidate:getID()==id then
   assert(not item,'duplicate Neat floor identity')
   item=candidate
  end
 end
 return item
end

local function remove(item)
 local world=assert(item:getWorldItem())
 local sq=assert(world:getSquare())
 sq:transmitRemoveItemFromSquare(world)
 if sq:getWorldObjects():contains(world)then sq:removeWorldObject(world)end
 item:setWorldItem(nil)
end

function Placement.prepare(player,case,kind)
 local sq=assert(player:getCurrentSquare())
 local tool=assert(instanceItem(kind))
 -- Seed a real world item with the pose fields used by the 3D placement cursor.
 sq:AddWorldInventoryItem(tool,.23,.34,.12,false)
 tool:setWorldXRotation(23);tool:setWorldYRotation(17);tool:setWorldZRotation(37)
 local world=assert(tool:getWorldItem())
 world:setExtendedPlacement(true);world:setIgnoreRemoveSandbox(true)
 local spec={id=tool:getID(),pose=assert(Placement.pose(tool))}
 if Placement.slowActiveKeptCase(case)then spec.timing={actualWeight=tool:getActualWeight(),allThumbs=true,dextrous=false}end
 if isServer()then world:transmitCompleteItemToClients()end
 if case=='neat-placed-recovery'then
  local ballast=assert(instanceItem('Base.Log'))
  ballast:setActualWeight(55);ballast:setWeight(55);ballast:setCustomWeight(true)
  sq:AddWorldInventoryItem(ballast,.72,.68,0,false)
  spec.ballast=ballast:getID()
  assert(sq:getTotalWeightOfItemsOnFloor()>50,'Neat original square is not full')
  if isServer()then ballast:getWorldItem():transmitCompleteItemToClients()end
 end
 return tool,spec
end

function Placement.blocked(player,spec)
 local sq=Placement.square(spec.pose)
 local item=player:getInventory():getItemById(spec.id)
 if not sq or not item or item:getContainer()~=player:getInventory() or item:getWorldItem()
  or Placement.find(spec.pose,spec.id) or not Placement.find(spec.pose,spec.ballast) then return end
 local weight=sq:getTotalWeightOfItemsOnFloor()
 local toolWeight=item:getUnequippedWeight()
 if weight+toolWeight<=50 then return end
 return {id=spec.id,ballast=spec.ballast,weight=weight,toolWeight=toolWeight}
end

function Placement.clearBlocker(player,spec)
 local value=assert(Placement.blocked(player,spec),'Neat blocked authority did not retain the same tool')
 remove(assert(Placement.find(spec.pose,spec.ballast)))
 return value
end

function Placement.cleanup(spec,verifiedPose)
 local item=assert(Placement.find(spec.pose,spec.id),'verified Neat tool is absent during cleanup')
 assert(verifiedPose and Placement.matches(Placement.pose(item),verifiedPose),'verified Neat placement changed before cleanup')
 assert(not spec.ballast or not Placement.find(spec.pose,spec.ballast),'Neat ballast was not removed')
 remove(item)
end

return Placement
