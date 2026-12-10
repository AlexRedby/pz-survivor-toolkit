local F={}
local Placement=require 'QueueNeatPlacement'
function F.isCase(case)return case=='neat-move-waiting-placed-tool'end
function F.unpaid(run,player,ids)
 local snapshot=assert(Placement.waitingSnapshot(player,ids.placement),'Neat waiting move lost the exact unpaid placed tool')
 local item=assert(Placement.find(ids.placement.pose,ids.placement.id))
 if not run.placedInput then
  run.placedInput={item=item,world=item:getWorldItem(),square=player:getCurrentSquare(),walkingStarts=0}
 end
 local original=run.placedInput
 assert(item==original.item and item:getWorldItem()==original.world and player:getCurrentSquare()==original.square,
  'Neat waiting move replaced the original placed tool/world object or moved its actor')
 for _,id in ipairs(ids.materials)do local material=assert(player:getInventory():getItemById(id));assert(material:getContainer()==player:getInventory(),'Neat waiting placed move paid its material')end
 return snapshot
end
function F.started(run,action)
 local original=run.placedInput
 if original and(action.Type=='ISWalkToTimedAction'or action.Type=='ISPathFindAction'or action.Type=='ISWalkToTimedActionF')then
  original.walkingStarts=original.walkingStarts+1
 end
end
function F.returnAction(run,action,ids)
 if action.Type~='NC_ReturnPlacedItemAction'then return false end
 assert(F.isCase(ids.case)and action.item:getID()==ids.placement.id and getmetatable(action)==NC_ReturnPlacedItemAction,
  'Neat waiting move returned a foreign placement')
 local origin=ids.placement.pose;local original=assert(run.placedInput)
 assert(not original.returnAction or original.returnAction==action,'Neat waiting move recreated its placement return')
 original.returnAction=action
 assert(action.sq==Placement.square(origin)and math.abs(action.xoffset-origin.offX)<0.0001
  and math.abs(action.yoffset-origin.offY)<0.0001 and math.abs(action.zoffset-origin.offZ)<0.0001
  and action.ncRotX==origin.rotX and action.ncRotY==origin.rotY and action.rotation==origin.rotZ
  and action.ncIgnoreRemoveSandbox==origin.ignoreRemoveSandbox and action.ncExtendedPlacement==origin.extendedPlacement,
  'Neat waiting move changed its native placement payload')
 return true
end
function F.position(run,player)
 local original=assert(run.placedInput)
 return {sameTile=player:getCurrentSquare()==original.square,walkingStarts=original.walkingStarts}
end
return F
