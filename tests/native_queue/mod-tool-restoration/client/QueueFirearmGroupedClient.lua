-- Three independently selected native inventory commands; observers never drive effects.
local F=require 'QueueFirearmRestoration'
local Base=require 'QueueMedicalMusicRestoration'
local C={}
local current
local kinds={'ISRackFirearm','ISEjectMagazine','ISRackFirearm'}
local callbacks={'onRackGun','onEjectMagazine','onRackGun'}
local function hands(p)
 local a,b=p:getPrimaryHandItem(),p:getSecondaryHandItem()
 return{primary=a and a:getID()or false,secondary=b and b:getID()or false,
  canonicalPrimary=a~=nil and p:getInventory():getItemById(a:getID())==a}
end
local function track(action)
 local s=current;if not s or action.character~=s.player then return end
 for i,body in ipairs(s.groupedBodies)do if action==body then return s.evidence.groupedNative[i]end end
end
local function find(menu,callback,p,gun)
 local found
 for _,option in ipairs(menu.options)do
  if option.onSelect==callback and option.target==p and option.param1==gun then assert(not found,'duplicate grouped native option');found=option end
  if option.subOption then local nested=find(menu:getSubMenu(option.subOption),callback,p,gun)
   if nested then assert(not found,'duplicate grouped nested native option');found=nested end
  end
 end
 return found
end
assert(PZSurvivorToolkit.ActionQueueLifecycle.registerObserver('fixture-firearm-grouped',{
 started=function(action)
  local s=current;if not s or action.character~=s.player then return end
  local e=s.evidence
  if action.Type=='ISEquipWeaponAction'then
   e.equipStarts[#e.equipStarts+1]={itemId=action.item and action.item:getID()or false,primary=action.primary==true,twoHands=action.twoHands==true,at=getTimestampMs()}
  elseif action.Type=='ISInventoryTransferAction'and action.item and action.item:getID()==s.ids.gunId and action.srcContainer==s.player:getInventory()then
   assert(not e.returnGate,'duplicate grouped gun return')
   e.returnGate={at=getTimestampMs(),allCompleted=e.groupedNative[3].completed==true,source=tostring(action.srcContainer),destination=tostring(action.destContainer)}
  end
  local row=track(action);if not row then return end
  row.started=true;row.startedAt=getTimestampMs();row.nativeRef=action.action and tostring(action.action)or false;row.handsAtStart=hands(s.player)
 end,
 begin=function(action,boundary)
  local row=track(action);if not row or boundary~='perform'then return false end
  row.performRef=action.action and tostring(action.action)or false;return true
 end,
 finish=function(action,boundary,succeeded)
  local row=track(action);if not row or boundary~='perform'then return end
  row.completed=succeeded==true and row.nativeRef~=false and row.performRef==row.nativeRef
  row.finishedAt=getTimestampMs();row.elapsedMs=row.startedAt and row.finishedAt-row.startedAt or 0;row.handsAtFinish=hands(current.player)
 end,
}))
Events.OnServerCommand.Add(function(module,command,args)
 local s=current
 if not s or module~='ModToolRestorationTest'or command~='GroupedPaid'or args.case~=s.ids.case then return end
 local row=assert(s.evidence.groupedNative[args.ordinal]);assert(not row.authorityPaid,'duplicate grouped authority boundary')
 row.authorityPaid=args
end)
function C.produce(s,e)
 local p,ids=s.player,s.ids;local inv=p:getInventory();local gun=assert(inv:getItemWithIDRecursiv(ids.gunId))
 assert(F.grouped(ids.case)and SandboxVars.FirearmJamMultiplier==0,'grouped firearm case or jam setup differs')
 s.evidence=e;s.groupedBodies={};e.groupedNative={};e.menuChoices={};e.equipStarts={};current=s
 local queue=ISTimedActionQueue.getTimedActionQueue(p)
 for i,name in ipairs(callbacks)do
  assert(Base.same(F.snapshot(s),ids.baseline),'grouped choices must precede every pickup and ammunition effect')
  local callback=assert(ISInventoryPaneContextMenu[name])
  local menu=ISInventoryPaneContextMenu.createMenu(p:getPlayerNum(),true,{gun},0,0,getPlayerInventory(p:getPlayerNum()).inventoryPane)
  -- Each real menu exposes both applicable original choices, including the later rack.
  for _,available in ipairs({'onRackGun','onEjectMagazine'})do
   local option=assert(find(menu,ISInventoryPaneContextMenu[available],p,gun),'original grouped native option missing')
   assert(not option.notAvailable,'original grouped native option unavailable')
  end
  local option=assert(find(menu,callback,p,gun));local source=assert(getFilenameOfClosure(callback))
  assert(source:match('ActionQueueFirearmRestoration.lua$'),'grouped native menu binding differs')
  local prior={};for _,action in ipairs(queue.queue)do prior[action]=true end
  option.onSelect(option.target,option.param1,option.param2,option.param3,option.param4,option.param5,option.param6,option.param7,option.param8);menu:hideAndChildren()
  local body
  for _,action in ipairs(queue.queue)do if not prior[action]and action.Type==kinds[i]and action.gun==gun then assert(not body,'duplicate grouped native body');body=action end end
  body=assert(body,'actual grouped menu failed to queue native body');s.groupedBodies[i]=body
  local complete=assert(getFilenameOfClosure(body.complete));local perform=assert(getFilenameOfClosure(body.perform))
  assert(complete:match(body.Type..'.lua$')and perform:match(body.Type..'.lua$'),'grouped native body replaced')
  e.groupedNative[i]={ordinal=i,type=body.Type,itemId=ids.gunId,actionRef=tostring(body),operationRef=tostring(body.toolkitQueueOperation),nativeSource=complete,performSource=perform}
  e.menuChoices[i]={ordinal=i,callback=name,type=body.Type,itemId=ids.gunId,actionRef=tostring(body),menuSource=source,available=true,before=F.snapshot(s)}
 end
 return{producer='ISInventoryPaneContextMenu.createMenu/onRackGun,onEjectMagazine,onRackGun',jamMultiplier=SandboxVars.FirearmJamMultiplier,
  bodyType='ISRackFirearm',expectedBodyItemId=ids.gunId,selectedGunId=ids.gunId,selectedMagazineId=false,
  menuExact=true,menuSource=e.menuChoices[1].menuSource,bodySource=e.groupedNative[1].nativeSource,
  noP4=not P4TidyUpMeister and not getActivatedMods():contains('P4TidyUpMeister')}
end
function C.tick(s,e,queue)
 local action=queue.current;local row=action and track(action)
 if row and action.action and action:isStarted()then
  -- The lifecycle start can precede the engine's assignment of action.action.
  row.nativeRef=row.nativeRef or tostring(action.action)
  row.runningTicks=(row.runningTicks or 0)+1
  e.bodyProgress=true;e.bodyDuration=action.maxTime;e.bodyItemId=s.ids.gunId
  if not row.paidRunning then
   local snapshot=F.groupedPaid(s,row.ordinal)
   if snapshot then
    row.paidRunning={at=getTimestampMs(),current=true,started=true,nativeRef=tostring(action.action),snapshot=snapshot}
   end
  end
  if isClient()and row.paidRunning and not row.paidRunning.receipt then
   local receipt=PZSurvivorToolkit.ActionQueueAcknowledgements.capture(action)
   if receipt and PZSurvivorToolkit.ActionQueueAcknowledgements.observe(action,receipt)=='started'then
    row.paidRunning.receipt={protocol=1,player=s.player:getOnlineID(),transaction=receipt.transaction,kind=receipt.kind,token=receipt.token,state=receipt.state}
   end
  end
 end
 if action and action.Type=='ISDrinkFluidAction'and action.item and action.item:getID()==s.ids.tailId and action.action and action:isStarted()and not e.tailGate then
  local gun=assert(s.player:getInventory():getItemWithIDRecursiv(s.ids.gunId));local bag=assert(Base.find(s.player,s.ids.bagId))
  e.tailGate={at=getTimestampMs(),hands=hands(s.player),gunReturned=gun:getContainer()==bag:getItemContainer(),childCompleted=e.groupedNative[3].completed==true}
 end
end
function C.done(s,e)
 for _,row in ipairs(e.groupedNative)do
  assert(row.started and row.completed and(row.runningTicks or 0)>0 and row.elapsedMs>0 and row.paidRunning,'grouped native body lacks real paid running boundary')
  if isClient()then assert(row.authorityPaid and row.paidRunning.receipt,'grouped native body lacks authoritative paid snapshot or receipt')end
 end
 assert(e.returnGate and e.returnGate.allCompleted and e.tailGate and e.tailGate.gunReturned and e.tailGate.childCompleted,'grouped return or tail overtook native bodies')
 assert(e.tailGate.hands.primary==s.ids.primaryId and e.tailGate.hands.secondary==s.ids.secondaryId,'grouped tail preceded original hand restoration')
 current=nil
end
function C.diagnostics(s)return{grouped=s.evidence and s.evidence.groupedNative or false,tail=s.evidence and s.evidence.tailGate or false}end
return C
