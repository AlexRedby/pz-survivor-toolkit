-- Shared stock menu/cursor/body/independent-reader admission, no effects simulated.
local N={}
function N.admit(p,ids,placement,F)
 local q=ISTimedActionQueue.getTimedActionQueue(p)
 local tool=assert(p:getInventory():getItemById(ids.tool))
 ISWorldObjectContextMenu.onRemoveFire({},F.square(ids),tool,p)
 local cursor=assert(getCell():getDrag(p:getPlayerNum()),'stock extinguish menu did not create cursor')
 assert(getmetatable(cursor)==ISExtinguishCursor and cursor.extinguisher==tool,'stock extinguish cursor identity differs')
 assert(cursor:isValidArea(placement.x,placement.y,placement.z),'stock extinguish cursor rejects live target')
 assert(cursor:walkTo(placement.x,placement.y,placement.z),'stock extinguish walk failed')
 cursor:create(placement.x,placement.y,placement.z,false,nil)
 getCell():setDrag(nil,p:getPlayerNum())
 local body,tail
 for _,a in ipairs(q.queue)do
  assert(a.Type~='ISWalkToTimedAction','valid initial extinguish position produced movement')
  if a.Type=='ISPutOutFire'then assert(not body);body=a end
 end
 assert(body and body.item==tool and body:getDuration()==50 and body.usesPerSquare==(ids.usesPerSquare or 1),'stock extinguish body differs')
 ISInventoryPaneContextMenu.readItem(assert(p:getInventory():getItemById(ids.book)),p:getPlayerNum())
 for _,a in ipairs(q.queue)do if a.Type=='ISReadABook'and a.item:getID()==ids.book then tail=a end end
 assert(tail and tail.toolkitQueueOperation~=body.toolkitQueueOperation,'independent native reader missing')
 return body,tail
end
return N
