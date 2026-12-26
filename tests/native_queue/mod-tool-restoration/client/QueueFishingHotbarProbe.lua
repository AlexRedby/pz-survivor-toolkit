local Fishing=require 'QueueFishingRestoration'
local Toolkit=PZSurvivorToolkit
local acknowledgements=Toolkit.ActionQueueAcknowledgements
local H={}
local watched

local function handId(item)return item and item:getID()or false end

local function equip(trace,action)
 if action.character~=trace.player or action.Type~='ISEquipWeaponAction' or not action.item then return end
 local id=action.item:getID()
 if id~=trace.ids.rodId and id~=trace.ids.secondaryId then return end
 return trace.equips[action],id
end

local function receipt(trace)
 if not isClient()or not trace.manual then return end
 trace.receipt=trace.receipt or acknowledgements.capture(trace.manual)
 local r=trace.receipt
 local state=r and acknowledgements.observe(trace.manual,r)
 if state then
  trace.record.receipt={protocol=1,player=trace.player:getOnlineID(),transaction=r.transaction,kind=r.kind,token=r.token,state=state}
 end
end

assert(Toolkit.ActionQueueLifecycle.registerObserver('fixture-fishing-hotbar',{
 started=function(action)
  local trace=watched
  if not trace or action.character~=trace.player then return end
  local row,id=equip(trace,action)
  if id then
   if not row then
    row={itemId=id,explicit=trace.selecting,stage=trace.bodyStarted and'afterBody'or'beforeBody',
     starts=0,performs=0,completes=0,allocated=false,primary=action.primary==true,twoHands=action.twoHands==true,
     fromHotbar=action.fromHotbar==true}
    trace.equips[action]=row
    trace.record.actions[#trace.record.actions+1]=row
   end
   row.starts=row.starts+1
  elseif action==trace.body then trace.bodyStarted=true
  elseif action.Type=='ISDrinkFluidAction'and action.item and action.item:getID()==trace.ids.tailId then
   trace.record.tailStarts=trace.record.tailStarts+1
   trace.record.tailAfterBody=trace.bodyStarted==true
  end
 end,
 begin=function(action,phase)
  local trace=watched
  if not trace then return false end
  local row=equip(trace,action)
  if row and phase=='perform'then
   trace.allocations[action]=action.action
   row.allocated=action.action~=nil
   if action==trace.manual then receipt(trace)end
  end
  return row~=nil or action==trace.body
 end,
 finish=function(action,phase,succeeded)
  local trace=watched
  if not trace or not succeeded then return end
  local row=equip(trace,action)
  if row and action.action and action.action==trace.allocations[action]then
   if phase=='perform'then row.performs=row.performs+1 end
   if phase=='complete'then row.completes=row.completes+1 end
  elseif action==trace.body and phase==(isClient()and'perform'or'complete')then
   trace.record.bodyFinishes=trace.record.bodyFinishes+1
  end
 end,
}))

function H.select(s,rod,evidence)
 local p,ids=s.player,s.ids
 local queue=ISTimedActionQueue.getTimedActionQueue(p)
 local hotbar=assert(getPlayerHotbar(p:getPlayerNum()),'native fishing hotbar missing')
 hotbar:refresh();hotbar:reloadIcons()
 local spec=ids.hotbar
 local slot=assert(hotbar.availableSlot[spec.slotIndex],'native fishing Back slot missing')
 assert(hotbar:getThisSlotIndex(spec.slotType)==spec.slotIndex and slot.slotType==spec.slotType
   and slot.def.attachments.Shovel=='Shovel Back'and hotbar.replacements and hotbar.replacements.Shovel==spec.model
   and hotbar.attachedItems[spec.slotIndex]==rod and rod:getAttachmentType()=='Shovel'
   and rod:getContainer()==p:getInventory()and not p:isHandItem(rod),'native fishing Back/Shovel definition, icon or root differs')
 assert(#queue.queue==0 and not p:hasTimedActions(),'manual fishing grip requires an idle native queue')
 local record={producer='ISInventoryPaneContextMenu.OnPrimaryWeapon',pending=false,readyBeforeBody=false,
  actions={},bodyFinishes=0,tailStarts=0,tailAfterBody=false,receipt=false}
 local trace={player=p,ids=ids,queue=queue,hotbar=hotbar,rod=rod,
  selecting=true,equips={},allocations={},record=record}
 watched=trace;s.hotbarProbe=trace;evidence.hotbarEquip=record
 ISInventoryPaneContextMenu.OnPrimaryWeapon({rod},p:getPlayerNum())
 trace.selecting=false
 local manual=queue.current
 assert(#queue.queue==1 and queue.queue[1]==manual and manual and manual.Type=='ISEquipWeaponAction'
   and manual.item==rod and manual.primary and not manual.twoHands and manual.fromHotbar
   and manual.hotbar==hotbar and manual.maxTimeInit==50 and manual.action
   and manual.maxTime>1 and manual:getJobDelta()==0,'inventory Equip Primary did not start exactly one native Back detach')
 local source=assert(getFilenameOfClosure(manual.perform))
 assert(source:match('ISEquipWeaponAction.lua$'),'manual fishing equip has foreign perform source')
 trace.manual=manual;record.performSource=source
end

function H.submitted(s,body)
 local trace=s.hotbarProbe
 local p,ids,manual=trace.player,trace.ids,trace.manual
 local attach=Fishing.hotbar(p,trace.rod,ids.hotbar)
 local row=trace.equips[manual]
 assert(trace.queue.current==manual and trace.queue.queue[1]==manual and trace.queue:indexOf(body)>1
  and manual:getJobDelta()==0 and row and row.explicit and row.performs==0 and row.completes==0
  and not body.action and handId(p:getPrimaryHandItem())==ids.primaryId and handId(p:getSecondaryHandItem())==ids.secondaryId
  and attach.attached and attach.attachedCount==1,'manual grip had already taken effect when the line menu submitted')
 trace.body=body
 trace.record.pending=true
end

function H.tick(s)
 local trace=s.hotbarProbe
 if not trace then return end
 receipt(trace)
 local body=trace.body
 if not body or trace.record.readyBeforeBody or trace.queue.current~=body
  or not body:isStarted()or body:getJobDelta()<=0 then return end
 local p,ids,record=trace.player,trace.ids,trace.record
 local attach=Fishing.hotbar(p,trace.rod,ids.hotbar)
 local manual=trace.equips[trace.manual]
 local input=assert(p:getInventory():getItemById(ids.inputId),'selected line missing at native start')
 record.beforeBody={primary=handId(p:getPrimaryHandItem()),secondary=handId(p:getSecondaryHandItem()),hotbar=attach}
 assert(manual.starts==1 and manual.performs==1 and manual.allocated and manual.completes==(isClient()and 0 or 1)
  and p:getPrimaryHandItem()==trace.rod and p:getSecondaryHandItem()==input
  and input:getContainer()==p:getInventory()and input:getFullType()=='Base.FishingLine'
  and not attach.attached and attach.attachedCount==0,'native line work did not inherit the paid manual grip')
 for _,row in ipairs(record.actions)do
  assert(row.stage~='beforeBody'or row==manual,'fishing started an extra Equip before native line work')
 end
 record.readyBeforeBody=true
end

function H.done(s)
 local trace=s.hotbarProbe
 local record,spec=trace.record,trace.ids.hotbar
 assert(record.pending and record.readyBeforeBody and record.bodyFinishes==1
  and record.tailStarts==1 and record.tailAfterBody,'native fishing body or independent drink did not run once')
 if isClient()then
  if not record.receipt or record.receipt.state=='started'then return false end
  assert(record.receipt.kind=='ISEquipWeaponAction'and record.receipt.state=='completed','Host manual equip did not complete')
 end
 local before,normalize,pencil=0,0,0
 for _,row in ipairs(record.actions)do
  assert(row.starts==1 and row.performs==1 and row.allocated and row.completes==(isClient()and 0 or 1),
   'native fishing or restoration Equip did not complete exactly once')
  if row.stage=='beforeBody'then
   assert(row==trace.equips[trace.manual]and row.explicit,'unexpected native Equip before changing the line')
   before=before+1
  elseif row.itemId==trace.ids.rodId then
   assert(not row.explicit and row.primary and not row.twoHands,'native rod normalization differs')
   normalize=normalize+1
  else
   assert(not row.explicit and not row.primary and not row.twoHands,'native secondary restoration differs')
   pencil=pencil+1
  end
 end
 assert(before==1 and normalize==1 and pencil==1,'native fishing grip or post-body restoration count differs')
 assert(trace.hotbar.attachedItems[spec.slotIndex]==trace.rod,'held fishing rod lost its native Back icon')
 record.finalIconId=trace.rod:getID()
 watched=nil
 return true
end
return H
