-- Observe native queue progress without changing duration, completion or movement.
local Ack=require 'PZSurvivorToolkit/ActionQueueAcknowledgements'
local M={}
local types={inventory={ISCartEquipAction=true},release={ToolkitWoodCartSetdown=true,ToolkitWoodCartDrop=true,ISUnequipAction=true},
 pickup={ToolkitWoodCartPickup=true,ISCartPickupAction=true}}
function M.observe(s,p,q)
 for _,a in ipairs(q.queue) do
  assert(a.character==p,'Foreign native speed menu actor')
  local approach=s.route=='pickup' and a.Type=='ISWalkToTimedActionF'
  assert(approach or types[s.route] and types[s.route][a.Type],'Unexpected native speed menu action')
  s.types[a.Type]=true
  -- A real path preparation has an indefinite native duration. It does not
  -- establish the cart action's positive duration, start or completion.
  if not approach and a.action then
   assert(not s.actual or s.actual==a,'Native speed cart action replaced')
   assert(not s.native or s.native==a.action,'Native speed action instance replaced')
   s.actual=a;s.native=a.action
   local progress=s.native:getJobDelta();local duration=s.native:getTime()
   assert(type(duration)=='number' and duration>0 and type(progress)=='number' and progress>=0 and progress<=1,'Invalid native cart action timing')
   assert(s.maxTime==0 or s.maxTime==duration,'Native cart action duration changed')
   s.started=true;s.maxTime=duration;s.progress=s.progress or progress>0 and progress<1
   if not s.receipt and q.current==a then
    local receipt=Ack.capture(a)
    if receipt then
     local state=Ack.observe(a,receipt)
     assert(state=='started' or state=='completed','Native cart start receipt differs');s.receipt=receipt
    end
   end
  end
 end
end
function M.terminal(s)
 assert(s.started and s.progress and s.actual and s.native and s.actual.action==s.native and s.receipt,'Native cart action start/progress/receipt missing')
 local state=Ack.observe(s.actual,s.receipt)
 assert(state=='started' or state=='completed','Native cart completion receipt revoked or canceled')
 if state~='completed' then return nil end
 local progress=s.native:getJobDelta();local current=s.native:getCurrentTime();local duration=s.native:getTime()
 assert(duration==s.maxTime and type(current)=='number' and current>=0 and type(progress)=='number' and progress>=0 and progress<=1,'Invalid terminal native cart timing')
 local finished,force=s.native:finished(),s.native:isForceComplete()
 assert(type(finished)=='boolean' and type(force)=='boolean','Native cart terminal flags missing')
 return {nativeTime=current,nativeProgress=progress,nativeFinished=finished,nativeForceComplete=force,
  nativeState=state,receiptToken=s.receipt.token,receiptTransaction=s.receipt.transaction,receiptGeneration=s.receipt.generation}
end
return M
