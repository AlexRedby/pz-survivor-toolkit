local C={}
local names={['fishing-food']='addLure',['fishing-attach']='addLure',['fishing-remove']='removeLure',['fishing-hook']='changeHook',['fishing-line']='changeLine'}
local bodies={['fishing-food']='AIAttachLureAction',['fishing-attach']='AIAttachLureAction',['fishing-remove']='AIRemoveLureAction',['fishing-hook']='ISChangeFishingRodEquip',['fishing-line']='ISChangeFishingRodEquip'}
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
-- Passive observations only: no restoration predicates or controller calls.
function C.tick(s,evidence,queue)
 local p=s.player;local rod=p:getInventory():getItemById(s.ids.rodId)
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
 return trace and{rows=trace.rows,omitted=trace.omitted}or false
end
function C.produce(s,evidence)
 C.tick(s,evidence,ISTimedActionQueue.getTimedActionQueue(s.player))
 local p,ids=s.player,s.ids;local inv=p:getInventory()
 local rod=assert(inv:getItemById(ids.rodId));local input=ids.inputId and assert(inv:getItemById(ids.inputId))or nil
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
 return{producer='ISInventoryPaneContextMenu.createMenu/'..names[ids.case],bodyType=bodies[ids.case],
  expectedBodyItemId=ids.inputId or ids.rodId,menuSource=source,menuBoundOriginal=true,menuExact=true,selectedRodId=ids.rodId,selectedInputId=ids.inputId or false}
end
function C.done(s,evidence)
 C.tick(s,evidence,ISTimedActionQueue.getTimedActionQueue(s.player))
 local p=s.player;local key=isMultiplayer()and p:getUsername()or p:getPlayerNum()
 evidence.fishingManagerReleased=Fishing.ManagerInstances[key]==nil
 assert(evidence.fishingManagerReleased,'fishing manager survived restored primary hand')
end
return C
