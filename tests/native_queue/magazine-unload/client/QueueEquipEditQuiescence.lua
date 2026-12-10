-- Observe the native idle boundary and public Toolkit settlement diagnostics.
local M={}
function M.new(toolkit,player,empty,proof,events)
 local settlement=assert(toolkit.ActionQueueSettlement,'Toolkit settlement observation unavailable')
 local operation,blocked=settlement.operationState,settlement.hasActiveBlockedReturn
 local activated=getActivatedMods
 assert(type(activated)=='function'and proof.closure(operation,'ActionQueueSettlement.lua')
  and proof.closure(blocked,'ActionQueueSettlement.lua'),'Toolkit settlement source bindings unavailable')
 local function provider()
  return P4TidyUpMeister~=nil,activated():contains('P4TidyUpMeister')
 end
 local loaded,selected=provider()
 assert(not loaded and selected==false,'P4 is loaded or selected during the Equip check')
 local guard=assert(proof.captureBindings({{owner=_G,keys={'getActivatedMods'}},
  {owner=toolkit,keys={'ActionQueueSettlement'}},{owner=settlement,keys={'operationState','hasActiveBlockedReturn'}}}))
 local idleUpdates=0
 events.OnPlayerUpdate.Add(function(character)
  if character==player then idleUpdates=guard()and empty()and idleUpdates+1 or 0 end
 end)
 local observer={}
 function observer.reset()idleUpdates=0 end
 function observer.diagnose(tracks)
  local value={bindingsCurrent=guard()==true,idlePlayerUpdates=idleUpdates,queueEmpty=empty(),privateTablesObserved=false,operations={}}
  if not value.bindingsCurrent then return value end
  value.p4Loaded,value.p4Selected=provider();value.activeBlockedReturn=blocked(player)
  local count=0
  for action in pairs(tracks)do
   count=count+1;if count>8 then value.truncated=true;break end
   value.operations[#value.operations+1]={type=action.Type,item=action.item and action.item:getID()or false,state=operation(action)or false}
  end
  return value
 end
 function observer.read(tracks)
  if not guard()or idleUpdates<6 or not empty()or blocked(player)~=false then return end
  local p4Loaded,p4Selected=provider()
  if p4Loaded or p4Selected~=false then return end
  local retained,borrowings,seen=0,0,0
  for action in pairs(tracks)do
   seen=seen+1;assert(seen<=8,'fixture action observation bound exceeded')
   local state=operation(action)
   if state then
    if type(state)~='table'or type(state.borrowings)~='table'or #state.borrowings>32 then return end
    retained=retained+1
    for _,loan in ipairs(state.borrowings)do
     borrowings=borrowings+1
     if type(loan)~='table'or loan.state~='completed'and loan.state~='waived'then return end
    end
   end
  end
  if not guard()or not empty()or blocked(player)~=false then return end
  return{sourceVerified=true,p4Loaded=p4Loaded,p4Selected=p4Selected,idlePlayerUpdates=idleUpdates,
   observer='ActionQueueSettlement.operationState',retainedOperations=retained,observedBorrowings=borrowings,
   outstandingBorrowings=0,activeBlockedReturn=false,privateTablesObserved=false}
 end
 return observer
end
return M
