local C={}
local bodies={['upgrade-install']='ISUpgradeWeapon',['upgrade-remove']='ISRemoveWeaponUpgrade'}
local callbacks={['upgrade-install']='onUpgradeWeapon',['upgrade-remove']='onRemoveUpgradeWeapon'}
local function bodyMatches(action,ids)
 return action.weapon and action.weapon:getID()==ids.gunId
  and (ids.case=='upgrade-install'and action.part and action.part:getID()==ids.partId
   or ids.case=='upgrade-remove'and action.partType==ids.partType)
end
local function find(menu,callback,weapon,part,player)
 local found
 for _,option in ipairs(menu.options)do
  if option.onSelect==callback and option.target==weapon and option.param1==part and option.param2==player then
   assert(not found,'duplicate exact weapon upgrade option');found=option
  end
  if option.subOption then local nested=find(menu:getSubMenu(option.subOption),callback,weapon,part,player)
   if nested then assert(not found,'duplicate nested upgrade option');found=nested end
  end
 end
 return found
end
function C.produce(s,evidence)
 if require("QueueWeaponUpgradeRestoration").stopStage(s.ids.case)or require("QueueWeaponUpgradeRestoration").bulk(s.ids.case)then return require("QueueWeaponUpgradeLifecycleClient").produce(s,evidence)end
 local p,ids=s.player,s.ids;local inv=p:getInventory();local gun=assert(inv:getItemWithIDRecursiv(ids.gunId),'selected gun missing from carried bag')
 local install=ids.case=='upgrade-install'
 local part=install and inv:getItemById(ids.partId)or gun:getWeaponPart(ids.partType)
 assert(part and part:getID()==ids.partId,'upgrade exact selected part missing')
 local slot=gun:getWeaponPart(ids.partType)
 local partSource=part:getContainer()
 local kind=install and 'installWeaponUpgrade'or'removeWeaponUpgrade'
 local callback=assert(ISInventoryPaneContextMenu[callbacks[ids.case]])
 local menu=ISInventoryPaneContextMenu.createMenu(p:getPlayerNum(),true,{gun},0,0,getPlayerInventory(p:getPlayerNum()).inventoryPane)
 local option=assert(find(menu,callback,gun,part,p),'actual native weapon upgrade option missing')
 assert(not option.notAvailable,'weapon upgrade option unavailable')
 local source=assert(getFilenameOfClosure(callback))
 assert(source:match('ActionQueueWeaponUpgrades.lua$'),'own upgrade menu binding unavailable')
 local T=PZSurvivorToolkit;local queue=ISTimedActionQueue.getTimedActionQueue(p)
 local operations=T.ActionQueueOperations
 local function selectOption()
  operations.runWith({},option.onSelect,option.target,option.param1,option.param2,option.param3,option.param4,option.param5,option.param6,option.param7,option.param8)
 end
 if ids.readers then
  local readers={}
  assert(#queue.queue==0,'pending attachment work needs an empty setup')
  for _,reader in ipairs(ids.readers)do
   local book=assert(inv:getItemById(reader.id))
   local action=ISReadABook:new(p,book)
   readers[#readers+1]=action
   operations.runWith({},ISTimedActionQueue.add,action)
  end
  assert(queue.current==readers[1]and queue.queue[2]==readers[2],'native pending attachment anchors differ')
  selectOption()
  local pending,editor=queue.queue[3],evidence.editor
  if editor then
   assert(#queue.queue==3 and pending.toolkitWorldOperation==kind,'waiting attachment work added native steps early')
   assert(T.ActionQueue.cancel(queue,pending)and #queue.queue==2 and queue.queue[2]==readers[2],'waiting attachment work did not cancel atomically')
   selectOption();local moved=queue.queue[3]
   assert(#queue.queue==3 and moved~=pending and moved.toolkitWorldOperation==kind
    and T.ActionQueue.move(queue,moved,readers[2]),'waiting attachment work did not move before the second reader')
   assert(queue.current==readers[1]and queue.queue[2]==moved and queue.queue[3]==readers[2],'moving attachment work changed the active reader')
  else assert(#queue.queue>3 and pending.toolkitWorldOperation~=kind,'queue-off attachment work was deferred')end
  local tool=assert(inv:getItemWithIDRecursiv(ids.toolId))
  local bag=assert(inv:getItemById(ids.otherBagId))
  assert(gun:getWeaponPart(ids.partType)==slot and part:getContainer()==partSource
   and tool:getContainer()==bag:getItemContainer(),
   'pending edit paid a native effect')
  evidence.pendingEdit={queueOn=editor,canceled=editor,moved=editor,activeReader=ids.readers[1].id,
   waitingReader=ids.readers[2].id,selectedPart=ids.partId,selectedTool=ids.toolId}
 else
  option.onSelect(option.target,option.param1,option.param2,option.param3,option.param4,option.param5,option.param6,option.param7,option.param8)
 end
 menu:hideAndChildren()
 local body
 for _,action in ipairs(ISTimedActionQueue.getTimedActionQueue(p).queue)do
  if action.Type==bodies[ids.case]then assert(not body,'duplicate upgrade body');body=action end
 end
 if not ids.readers or not evidence.editor then
  assert(body and bodyMatches(body,ids)and body.weapon==gun,'native upgrade body exact selection differs')
 else assert(not body,'waiting attachment work has a native body before admission')end
 local bodySource=assert(getFilenameOfClosure(body and body.complete or _G[bodies[ids.case]].complete))
 assert(bodySource:match(bodies[ids.case]..'.lua$'),'native upgrade complete was replaced')
 return{producer='ISInventoryPaneContextMenu.createMenu/'..callbacks[ids.case],bodyType=bodies[ids.case],expectedBodyItemId=ids.gunId,
  selectedGunId=ids.gunId,selectedPartId=ids.partId,menuExact=true,menuSource=source,bodySource=bodySource,noP4=not P4TidyUpMeister and not getActivatedMods():contains('P4TidyUpMeister')}
end
function C.tick(s,evidence,queue)
 local current=queue.current
 local ids=s.ids;local bodyType=bodies[ids.case]
 if ids.readers and not evidence.pendingEdit.readerAtBody and current and current.Type==bodyType and current:isStarted()then
  local inv=s.player:getInventory()
  evidence.pendingEdit.readerAtBody={}
  for _,reader in ipairs(s.ids.readers)do
   local book=assert(inv:getItemById(reader.id))
   evidence.pendingEdit.readerAtBody[#evidence.pendingEdit.readerAtBody+1]=book:getAlreadyReadPages()
  end
 end
 if s.ids.readers and evidence.editor and not evidence.pendingEdit.nativeExpanded then
  local seen={}
  for _,action in ipairs(queue.queue)do
   if action.Type==bodyType then
    assert(bodyMatches(action,ids)
     and getFilenameOfClosure(action.complete):match(bodyType..'.lua$'),'expanded attachment work changed its native body')
    evidence.pendingEdit.nativeExpanded=true
   end
   if action.Type=='ISEquipWeaponAction'or action.Type==bodyType then
    local item=action.weapon or action.item
    seen[#seen+1]={type=action.Type,itemId=item:getID(),duration=action.maxTime}
   end
  end
  if evidence.pendingEdit.nativeExpanded then for _,row in ipairs(seen)do evidence.actions[#evidence.actions+1]=row end end
 end
 if require('QueueWeaponUpgradeRestoration').stopStage(s.ids.case)or require('QueueWeaponUpgradeRestoration').bulk(s.ids.case)then require('QueueWeaponUpgradeLifecycleClient').tick(s,evidence,queue)end
end
function C.done(s,evidence)
 if s.ids.readers then
  assert(not evidence.editor or evidence.pendingEdit.nativeExpanded,'moved attachment work never expanded its native body')
  local inv=s.player:getInventory()
  evidence.pendingEdit.readerPages={}
  for _,reader in ipairs(s.ids.readers)do
   local book=assert(inv:getItemById(reader.id))
   evidence.pendingEdit.readerPages[#evidence.pendingEdit.readerPages+1]=book:getAlreadyReadPages()
  end
 end
 if require('QueueWeaponUpgradeRestoration').stopStage(s.ids.case)or require('QueueWeaponUpgradeRestoration').bulk(s.ids.case)then require('QueueWeaponUpgradeLifecycleClient').done(s,evidence)end
end
return C
