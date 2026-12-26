local C={}
local transfer='ISInventoryTransferAction'
local preparations={[transfer]=true,ISWearClothing=true,ISEquipWeaponAction=true,ISUnequipAction=true}
local grabSequences={grab={transfer,'ISWearClothing','ISUnequipAction'},['grab-torch']={transfer,'ISEquipWeaponAction'}}
local producers={wear='onWearItems',grip='OnPrimaryWeapon',grab='onGrabItems',['grab-torch']='onGrabItems'}

local function equipped(trace,item)
 if trace.item:getID()==trace.ids.maskId then return trace.player:getWornItems():contains(item)end
 return trace.player:getPrimaryHandItem()==item
end
local function endpoint(trace,container)
 if container==trace.bag then return 'bag'end
 if container==trace.player:getInventory()then return 'root'end
 return 'other'
end
local function record(trace,action)
 local item=action.item
 if action.character~=trace.player or not preparations[action.Type]or not item
  or item:getID()~=trace.record.itemId or item:getFullType()~=trace.item:getFullType()then return end
 local row=trace.rows[action]
 if not row then
  row={type=action.Type,itemId=item:getID(),explicit=trace.selecting,starts=0,performs=0,allocated=false}
  if action.Type==transfer then row.source=endpoint(trace,action.srcContainer);row.destination=endpoint(trace,action.destContainer)end
  if action.Type=='ISEquipWeaponAction'then row.primary=action.primary==true;row.twoHands=action.twoHands==true end
  trace.rows[action]=row;trace.record.actions[#trace.record.actions+1]=row
 end
 return row
end
local function checkGuard(trace)
 if not trace.guard then return end
 local item=trace.player:getInventory():getItemById(trace.record.itemId)
 if not item or item:getContainer()~=trace.guard.container or equipped(trace,item)~=trace.guard.equipped then
  trace.record.guardEffects=trace.record.guardEffects+1
 end
 trace.guard=nil
end
local function performedOnce(row)
 return row and row.starts==1 and row.performs==1 and row.allocated
end
local function heaterPaid(trace)
 local root,ids=trace.player:getInventory(),trace.ids
 local torch=root:getItemById(ids.toolId)
 if not trace.bodyPerformed or trace.body.part:getCondition()~=trace.body.targetCondition
  or not torch or torch:getCurrentUses()~=ids.baseline.toolUses-10 then return false end
 for _,itemId in ipairs(ids.partIds)do if root:getItemById(itemId)then return false end end
 return true
end
function C.observe(trace)
 for _,action in ipairs(trace.queue.queue)do record(trace,action)end
 if trace.guard and trace.queue:indexOf(trace.guard.action)==-1 then checkGuard(trace)end
 local grab=grabSequences[trace.record.choice]
 for index,row in ipairs(trace.record.actions)do
  assert(grab and row.type==grab[index]and row.explicit==(index==1)or not grab and row.explicit,
   'unexpected VRO preparation of the explicit item via '..row.type)
 end
 if trace.record.choice=='grab'and trace.record.readyBeforeBody and #trace.queue.queue==0 and not trace.player:hasTimedActions()then
  local removal=trace.record.actions[3]
  assert(performedOnce(removal)and removal.paidBefore and removal.wornBefore,
   'automatic mask removal did not run exactly once after native heater payment')
 end
 assert(trace.record.guardEffects==0,'native deferred gear check changed the explicit item')
end
function C.started(trace,action)
 if action.character~=trace.player then return end
 if action==trace.maskPickup then
  -- The started observer precedes ISBaseTimedAction:begin and its native allocation.
  assert(action.item:getID()==trace.ids.maskId and not trace.maskStarted,'automatic mask pickup changed or restarted')
  trace.maskStarted=true
 end
 checkGuard(trace)
 for _,member in ipairs(trace.queue.queue)do record(trace,member)end
 local row=record(trace,action)
 if row then
  row.starts=row.starts+1
  if trace.record.choice=='grab'and not row.explicit then
   local mask=trace.player:getInventory():getItemById(trace.record.itemId)
   local inRoot=mask and mask:getContainer()==trace.player:getInventory()
   if row.type=='ISWearClothing'then
    row.unwornInRootBefore=inRoot==true and not equipped(trace,mask)
   elseif row.type=='ISUnequipAction'then
    row.wornBefore=inRoot==true and equipped(trace,mask)
    row.paidBefore=heaterPaid(trace)
   end
  end
 end
 if action.Type=='ISQueueActionsAction'then
  local item=trace.player:getInventory():getItemById(trace.record.itemId)
  if item then trace.guard={action=action,container=item:getContainer(),equipped=equipped(trace,item)}end
 end
end
function C.finished(trace,action,boundary,ok)
 if action==trace.body and boundary=='perform'and ok then trace.bodyPerformed=true end
 if action==trace.maskPickup and boundary=='perform'and ok then
  assert(trace.maskStarted and action.action and not trace.record.separateMaskId,'duplicate or unstarted automatic mask pickup')
  trace.record.separateMaskId=action.item:getID()
 end
 local row=record(trace,action)
 -- With the editor off, SP starts the next row inside perform(). Only
 -- complete() puts the manually selected tool in hand. Account for that
 -- exact change while the following command is still waiting to start.
 local guard=trace.guard
 if not isClient()and guard and boundary=='complete'and ok and row and row.explicit
  and row.type=='ISEquipWeaponAction'and not guard.equipped then
  assert(performedOnce(row)and trace.queue.current==guard.action and not guard.action:isStarted()
   and action.item:getContainer()==guard.container and equipped(trace,action.item),
   'manual equip did not complete before the pending gear check')
  guard.equipped=true
  row.completedBeforeCheck=true
 end
 if row and boundary=='perform'and ok then
  row.allocated=action.action~=nil
  row.performs=row.performs+1
 end
 for _,member in ipairs(trace.queue.queue)do record(trace,member)end
end
function C.start(p,ids,choice)
 local q=ISTimedActionQueue.getTimedActionQueue(p)
 assert(#q.queue==0,'pending VRO choice requires an empty queue')
 local root=p:getInventory()
 local item=assert(root:getItemById((choice=='grip'or choice=='grab-torch')and ids.toolId or ids.maskId))
 local bag=assert(root:getItemById(ids.bagId)):getItemContainer()
 local book=assert(root:getItemById(ids.readerId))
 p:setPerkLevelDebug(Perks.Woodwork,0)
 local page=book:getNumberOfPages()-1
 assert(book:getAlreadyReadPages()==page,'VRO holding book lost its page during replication')
 p:setAlreadyReadPages(book:getFullType(),page)
 local menu=ISInventoryPaneContextMenu
 menu.readItem(book,p:getPlayerNum())
 local reader=q.current
 assert(reader and reader.Type=='ISReadABook'and reader.item==book and reader.action and reader.startPage==page,'native reader did not hold the queue')
 local producer=assert(producers[choice])
 local trace={player=p,ids=ids,queue=q,reader=reader,bag=bag,item=item,selecting=true,rows={},
  record={choice=choice,itemId=item:getID(),readerId=book:getID(),producer='ISInventoryPaneContextMenu.'..producer,
   pending=false,guardEffects=0,actions={},readyBeforeBody=false}}
 assert(item:getContainer()==bag and not equipped(trace,item),'explicit VRO choice must start unworn or unheld in its bag')
 menu[producer]({item},p:getPlayerNum())
 for _,action in ipairs(q.queue)do
  local row=record(trace,action)
  if row then assert(action.item==item and not action.action and not action.started,'explicit preparation was not pending')end
 end
 trace.selecting=false
 local fetch,gear=trace.record.actions[1],trace.record.actions[2]
 assert(fetch and fetch.type==transfer and fetch.source=='bag'and fetch.destination=='root',
  'inventory menu did not enqueue the exact transfer from the worn bag')
 if grabSequences[choice]then
  assert(#trace.record.actions==1,'Grab must enqueue only the exact transfer')
 else
  assert(#trace.record.actions==2 and (choice=='wear'and gear.type=='ISWearClothing'
   or choice=='grip'and gear.type=='ISEquipWeaponAction'and gear.primary and not gear.twoHands),
   'inventory menu did not enqueue the explicit equipment action')
 end
 return trace
end
function C.submitted(trace,body)
 trace.body=body
 C.observe(trace)
 assert(trace.queue.current==trace.reader,'native reader no longer holds the pending VRO request')
 local bodyIndex=trace.queue:indexOf(body)
 if trace.record.choice=='grab-torch'then
  -- With the editor off, B42 would merge these adjacent same-bag transfers
  -- and wipe the row that proves the mask belongs to the job.
  local first,second=trace.queue.queue[2],trace.queue.queue[3]
  assert(trace.rows[first]==trace.record.actions[1]and second.Type==transfer and second.item:getID()==trace.ids.maskId
   and second.srcContainer==first.srcContainer and second.destContainer==first.destContainer,
   'expected the manual torch and automatic mask transfers to be adjacent')
  trace.maskPickup=second
 end
 for action,row in pairs(trace.rows)do
  local index=trace.queue:indexOf(action)
  if row.type=='ISUnequipAction'then
   assert(index>bodyIndex,'VRO queued mask removal before the paid body')
  else
   assert(index>1 and index<bodyIndex and not action.action and not action.started,'VRO overtook the explicit equipment choice')
  end
 end
 trace.record.pending=true
end
function C.bodyStarted(trace)
 if trace.record.readyBeforeBody then return end
 local item=assert(trace.player:getInventory():getItemById(trace.record.itemId))
 local fetch,gear=trace.record.actions[1],trace.record.actions[2]
 assert(performedOnce(fetch)and performedOnce(gear),'the exact transfer and gear preparation must run once before the body')
 if trace.record.choice=='grab'then
  assert(gear.unwornInRootBefore,'automatic Wear did not use the already transferred mask')
 elseif trace.record.choice=='grab-torch'then
  assert(trace.record.separateMaskId==trace.ids.maskId,'manual transfer absorbed the automatic mask pickup')
 end
 assert(item:getContainer()==trace.player:getInventory()and equipped(trace,item),'paid VRO body did not inherit the executed explicit choice')
 trace.record.readyBeforeBody=true
end
return C
