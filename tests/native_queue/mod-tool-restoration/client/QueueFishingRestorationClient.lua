local C={}
local Hotbar
local observed
function C.cancel(case)return case=='fishing-cancel'or case=='fishing-force-reequip'end
PZSurvivorToolkit.ActionQueueLifecycle.registerObserver('fixture-fishing-body',{
 begin=function(action,phase)
  local o=observed
  if not o or action~=o.body then return false end
  if phase=='perform'or phase=='complete'then o.evidence.bodyCommitted=true end
  return true
 end,
})
Events.OnServerCommand.Add(function(module,command,args)
 local o=observed
 if not o or not o.receipt or module~='PZSurvivorToolkitActions'or command~='State'or type(args)~='table'then return end
 local r=o.receipt
 if args.player==o.state.player:getOnlineID()and args.protocol==1 and args.transaction==r.transaction and args.kind==r.kind and args.token==r.token then
  o.evidence.cancelReceipts[#o.evidence.cancelReceipts+1]=args
 end
end)
local names={['fishing-food']='addLure',['fishing-attach']='addLure',['fishing-remove']='removeLure',['fishing-hook']='changeHook',['fishing-line']='changeLine'}
names['fishing-line-hotbar']='changeLine'
names['fishing-cancel']='changeLine';names['fishing-force-reequip']='changeLine'
local bodies={['fishing-food']='AIAttachLureAction',['fishing-attach']='AIAttachLureAction',['fishing-remove']='AIRemoveLureAction',['fishing-hook']='ISChangeFishingRodEquip',['fishing-line']='ISChangeFishingRodEquip'}
bodies['fishing-line-hotbar']='ISChangeFishingRodEquip'
bodies['fishing-cancel']='ISChangeFishingRodEquip';bodies['fishing-force-reequip']='ISChangeFishingRodEquip'
local function find(menu,callback,rod,input)
 local found
 for _,option in ipairs(menu.options)do
  if option.onSelect==callback and option.param1==rod and option.param2==input then assert(not found,'duplicate fishing option');found=option end
  if option.subOption then local next=find(menu:getSubMenu(option.subOption),callback,rod,input)
   if next then assert(not found,'duplicate fishing submenu option');found=next end
  end
 end
 return found
end
-- Observe native preparation and stop through the public action API; no restoration controller calls.
function C.tick(s,evidence,queue)
 local p=s.player
 if s.hotbarProbe then Hotbar.tick(s)end
 if C.cancel(s.ids.case)and observed and observed.state==s then
  local o=observed;local body=o.body
  if o.evidence.canceled then
   o.evidence.nativeDrained=body.action==o.native and not p:getCharacterActions():contains(o.native)and queue:indexOf(body)==-1
   local rod=p:getInventory():getItemById(s.ids.rodId);local input=p:getInventory():getItemById(s.ids.inputId)
   o.evidence.nativeStopCleanup=o.evidence.nativeDrained and rod and input and rod:getJobDelta()==0 and input:getJobDelta()==0 or false
   o.evidence.nativeStop=o.evidence.nativeStopCleanup and not o.evidence.bodyCommitted
  elseif queue.current==body and body.action and body:isStarted()and body:getJobDelta()>0 then
   local acknowledgements=PZSurvivorToolkit.ActionQueueAcknowledgements
   o.receipt=o.receipt or acknowledgements.capture(body)
   if not isClient()or o.receipt and acknowledgements.observe(body,o.receipt)=='started'then
    local delta=body:getJobDelta();assert(delta<.25,'fishing cancellation arrived after early native work')
    local inv=p:getInventory();local rod=assert(inv:getItemById(s.ids.rodId));local input=assert(inv:getItemById(s.ids.inputId))
    assert(rod:getContainer()==inv and input:getContainer()==inv and p:getPrimaryHandItem()==rod and p:getSecondaryHandItem()==input,'cancel before native fishing pickup and equip')
    evidence.cancelBefore=require('QueueFishingRestoration').snapshot(s)
    evidence.cancelDelta=delta;evidence.canceled=true;evidence.cancelEntrypoint='ISBaseTimedAction.forceStop'
    o.native=body.action;evidence.cancelNativeRef=tostring(o.native)
    evidence.cancelStopSource=assert(getFilenameOfClosure(body.stop))
    assert(evidence.cancelStopSource:match('ISChangeFishingRodEquip.lua$'),'fishing stop has foreign source')
    if isClient()then
     local r=o.receipt;evidence.cancelStarted={protocol=1,player=p:getOnlineID(),transaction=r.transaction,kind=r.kind,token=r.token,state=r.state}
    end
    body:forceStop()
   end
  end
 end
 local rod=p:getInventory():getItemById(s.ids.rodId)
 local md=rod and rod:getModData()
 local primary,secondary=p:getPrimaryHandItem(),p:getSecondaryHandItem()
 local row={action=queue.current and queue.current.Type or false,
  primary=primary and primary:getID()or false,secondary=secondary and secondary:getID()or false,
  lure=md and md.fishing_Lure or false,hook=md and md.fishing_HookType or false,
  line=md and md.fishing_LineType or false,lineCondition=md and md.fishing_LineCondition or false}
 local trace=s.fishingTimeline
 if not trace then trace={started=getTimestampMs(),rows={},omitted=0};s.fishingTimeline=trace end
 local previous=trace.rows[#trace.rows];local changed=not previous
 if previous then for key,value in pairs(row)do if previous[key]~=value then changed=true;break end end end
 if not changed then return end
 row.ms=getTimestampMs()-trace.started
 -- Keep the initial state and recent transitions even after a noisy failure.
 if #trace.rows>=32 then table.remove(trace.rows,2);trace.omitted=trace.omitted+1 end
 trace.rows[#trace.rows+1]=row
end
function C.diagnostics(s)
 local trace=s.fishingTimeline
 return trace and{rows=trace.rows,omitted=trace.omitted,hotbarEquip=s.hotbarProbe and s.hotbarProbe.record or nil}or false
end
function C.produce(s,evidence)
 C.tick(s,evidence,ISTimedActionQueue.getTimedActionQueue(s.player))
 local p,ids=s.player,s.ids;local inv=p:getInventory()
 local force=ids.case=='fishing-force-reequip'
 local retired=PZAPI.ModOptions:getOptions('PZSurvivorToolkit'):getOption('ForceReequip')
 if retired then retired:setValue(false) end
 assert(not PZSurvivorToolkit.Settings.forceReequip or not PZSurvivorToolkit.Settings.forceReequip(),'retired forced restoration is active')
 evidence.forceReequip=false;evidence.bodyCommitted=false;evidence.cancelReceipts={}

 local rod=assert(inv:getItemById(ids.rodId));local input=ids.inputId and assert(inv:getItemById(ids.inputId))or nil
 if ids.hotbar then
  Hotbar=require 'QueueFishingHotbarProbe'
  Hotbar.select(s,rod,evidence)
 end
 local callback=assert(ISInventoryPaneContextMenu[names[ids.case]])
 local menu=ISInventoryPaneContextMenu.createMenu(p:getPlayerNum(),true,{rod},0,0,getPlayerInventory(p:getPlayerNum()).inventoryPane)
 local option=assert(find(menu,callback,rod,input),'actual fishing inventory menu exact option missing')
 assert(option.target==p:getPlayerNum()and not option.notAvailable,'fishing option unavailable or actor differs')
 local contract=assert(PZSurvivorToolkit.ActionQueueFishingRestoration,'owned fishing admission missing')
 local original=assert(contract.original(names[ids.case],callback),'fishing wrapper lost its exact native binding')
 local source=assert(getFilenameOfClosure(original));assert(source:match('ISInventoryPaneContextMenu.lua$'),'fishing original callback has foreign source')
 option.onSelect(option.target,option.param1,option.param2,option.param3,option.param4,option.param5,option.param6,option.param7,option.param8)
 menu:hideAndChildren()
 local body
 for _,action in ipairs(ISTimedActionQueue.getTimedActionQueue(p).queue)do if action.Type==bodies[ids.case]then assert(not body,'duplicate fishing body');body=action end end
 assert(body and body.rod==rod and(not input or(body.item or body.lure)==input),'native fishing body exact inputs differ')
 observed={state=s,body=body,evidence=evidence}
 if ids.hotbar then Hotbar.submitted(s,body)end
 return{producer='ISInventoryPaneContextMenu.createMenu/'..names[ids.case],bodyType=bodies[ids.case],
  expectedBodyItemId=ids.inputId or ids.rodId,menuSource=source,menuBoundOriginal=true,menuExact=true,selectedRodId=ids.rodId,selectedInputId=ids.inputId or false}
end
function C.done(s,evidence)
 C.tick(s,evidence,ISTimedActionQueue.getTimedActionQueue(s.player))
 local p=s.player;local key=isMultiplayer()and p:getUsername()or p:getPlayerNum()
 evidence.fishingManagerReleased=Fishing.ManagerInstances[key]==nil
 if s.ids.hotbar then
  assert(not evidence.fishingManagerReleased,'held rod lost its native fishing manager')
  return Hotbar.done(s)
 end
 if C.cancel(s.ids.case)then
  C.tick(s,evidence,ISTimedActionQueue.getTimedActionQueue(p))
  assert(evidence.canceled and evidence.nativeStop and evidence.nativeDrained and evidence.nativeStopCleanup and not evidence.bodyCommitted,'native fishing stop did not drain without committing')
  if isClient()then assert(#evidence.cancelReceipts==1 and evidence.cancelReceipts[1].state=='canceled','native Host canceled receipt missing')end
 end
 assert(evidence.fishingManagerReleased~=C.cancel(s.ids.case),'fishing manager does not match final primary hand')
end
return C
