local Field=require 'QueueFieldRestoration'
local C={}
local Lifecycle=require 'QueueFieldLifecycle'
function C.produce(state,evidence)
 local p,ids=state.player,state.ids
 local input=p:getInventory():getItemById(ids.inputId)
 if not input then return false end
 local producer,body
 if ids.ground then
  local at=ids.ground
  local cursor=ISShovelGroundCursor:new('floors_exterior_natural_01_13','floors_exterior_natural_01_13',p,at.kind)
  local square=getCell():getGridSquare(at.x,at.y,at.z)
  if not square or not cursor:isValid(square) then return false end
  local fullType,selected=cursor:getEmptyItem()
  assert(selected==input and fullType==ids.outputType,'native cursor selected another sack')
  cursor:create(at.x,at.y,at.z,false,nil)
  producer,body='ISShovelGroundCursor.create','ISShovelGround'
 else
  Field.wet(p)
  if isClient() then syncPlayerStats(p,SyncPlayerStatsPacket.getBitMaskForStat(CharacterStat.WETNESS))end
  evidence.initialWetness=p:getStats():get(CharacterStat.WETNESS)
  ISInventoryPaneContextMenu.onDryMyself({input},p:getPlayerNum())
  producer,body='ISInventoryPaneContextMenu.onDryMyself','ISDryMyself'
 end
 local q=ISTimedActionQueue.getTimedActionQueue(p)
 for _,action in ipairs(q.queue)do
  if action.Type==body then
   local selected=action.emptyBag or action.item
   assert(not state.body and selected and selected:getID()==ids.inputId,'wrong field action input')
   state.body=action
  end
 end
 -- The ground producer materializes its body after approach and equip.
 if not ids.ground then assert(state.body,'drying did not queue its timed action');Lifecycle.begin(state,evidence)end
 return {producer=producer,bodyType=body,selectedInputId=ids.inputId,
  expectedBodyItemId=ids.ground and ids.inputId or nil}
end
function C.tick(state,evidence,q)
 local p,ids=state.player,state.ids
 if not ids.ground then Lifecycle.tick(state,evidence)end
 if ids.case=='towel-stop' and not evidence.stoppedAfterUses and q.current==state.body and evidence.bodyProgress and state.body:isStarted()then
  local input=p:getInventory():getItemById(ids.inputId)
  if input and input:getContainer()==p:getInventory() and input:getCurrentUses()>0
    and input:getCurrentUses()<ids.baseline.input.uses then
   evidence.stoppedAfterUses=input:getCurrentUses()
   evidence.nativeDrying.stopRequest='IsoPlayer.StopAllActionQueueWalking'
   p:StopAllActionQueueWalking()
  end
 end
end
function C.done(state,evidence)
 if not state.ids.ground then
  evidence.finalWetness=state.player:getStats():get(CharacterStat.WETNESS)
  return Lifecycle.done(state,evidence)
 end
 return true
end
return C
