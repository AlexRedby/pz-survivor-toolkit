-- Test-only native producers and physical receipts for the remaining VRO loans.
local E={}
local explicitChoices={
 ['borrowed-generic-pending-wear']={kind='borrowed-generic-repair',choice='wear'},
 ['borrowed-generic-pending-grip-editor-off']={kind='borrowed-generic-repair',choice='grip'},
 ['borrowed-heater-pending-wear']={kind='borrowed-heater',choice='wear'},
 ['borrowed-whole-salvage-pending-grip']={kind='borrowed-whole-salvage',choice='grip'},
 ['borrowed-heater-pending-grab']={kind='borrowed-heater',choice='grab'},
 ['borrowed-heater-grab-torch-editor-off']={kind='borrowed-heater',choice='grab-torch'},
}
function E.kind(case)
 local explicit=explicitChoices[case]
 return explicit and explicit.kind or case:gsub('%-editor%-off$','')
end
function E.accepts(case)
 local k=E.kind(case)
 return k=='borrowed-heater'or k=='borrowed-heater-cancel-force'or k=='borrowed-generic-repair'or k=='borrowed-whole-salvage'or k=='detached-salvage-kept-tools'
end
function E.skills(p)
 for _,perk in ipairs({Perks.Mechanics,Perks.MetalWelding,Perks.Tailoring})do p:setPerkLevelDebug(perk,4);p:getXp():setXPToLevel(perk,4)end
end
local function id(item)return item and item:getID()or false end
local function uses(item)return item and item.getCurrentUses and item:getCurrentUses()or 0 end
function E.attach(F)
 E.F=F
 local snapshot,valid,prepare,dispose,layout=F.snapshot,F.valid,F.prepare,F.dispose,F.layout
 F.layout=function(p,case)
  if F.ownedVehicle and F.ownedVehicle:isRemovedFromWorld()then F.ownedVehicle=nil end
  return layout(p,case)
 end
 F.snapshot=function(s)if E.accepts(s.ids.case)then return E.snapshot(s)end;return snapshot(s)end
 F.valid=function(ids,a)if E.accepts(ids.case)then return E.valid(ids,a)end;return valid(ids,a)end
 F.prepare=function(p,case,pad,proof,previous)
  if E.accepts(case)then
   if previous then F.dispose(previous)end
   return E.prepare(p,case,pad,proof)
  end
  return prepare(p,case,pad,proof,previous)
 end
 F.dispose=function(s)if E.accepts(s.ids.case)then return E.dispose(s)end;return dispose(s)end
end
local function source(item,bag,root)
 return item:getContainer()==bag:getItemContainer()and'bag'or item:getContainer()==root and'root'or'other'
end
function E.snapshot(s)
 local F,p,ids=E.F,s.player,s.ids;local root=p:getInventory();local bag=F.find(p,ids.bagId);local tool=F.find(p,ids.toolId)
 if not bag or not tool then return end
 local v=F.vehicle(ids);local removed=not v or v:isRemovedFromWorld();local part=not removed and v:getPartById(ids.partId)
 local installed=part and part:getInventoryItem();local mask=ids.maskId and F.find(p,ids.maskId)
 local parts={};for _,itemId in ipairs(ids.partIds)do local item=F.find(p,itemId);parts[#parts+1]={id=itemId,present=item~=nil,type=item and item:getFullType()or false}end
 local ground={};local objects=assert(getCell():getGridSquare(ids.x,ids.y,0)):getWorldObjects()
 for i=0,objects:size()-1 do local item=objects:get(i):getItem();if item then ground[#ground+1]={id=item:getID(),fullType=item:getFullType()}end end
 table.sort(ground,function(a,b)return a.id<b.id end)
 local outputs={};local inventory=root:getItems()
 if E.kind(ids.case)=='detached-salvage-kept-tools'then for i=0,inventory:size()-1 do local item=inventory:get(i)
  if not ids.initialRoot[tostring(item:getID())]then outputs[#outputs+1]={id=item:getID(),fullType=item:getFullType()}end
 end;table.sort(outputs,function(a,b)return a.id<b.id end)end
 return {case=ids.case,vehicleId=ids.vehicleId,removed=removed,partId=ids.partId,condition=part and part:getCondition()or false,
  installedId=id(installed),hbr=installed and installed:getHaveBeenRepaired()or false,
  bagId=ids.bagId,bagWorn=p:getWornItems():contains(bag),toolId=tool:getID(),toolType=tool:getFullType(),toolSource=source(tool,bag,root),
  toolUses=uses(tool),toolCondition=tool:getCondition(),maskId=mask and mask:getID()or false,maskType=mask and mask:getFullType()or false,
  maskSource=mask and source(mask,bag,root)or false,maskWorn=mask and p:getWornItems():contains(mask)or false,maskCondition=mask and mask:getCondition()or false,
  primary=id(p:getPrimaryHandItem()),secondary=id(p:getSecondaryHandItem()),originalPrimaryPresent=F.find(p,ids.primaryId)~=nil,
  parts=parts,ground=ground,outputs=outputs,xp={Mechanics=p:getXp():getXP(Perks.Mechanics),MetalWelding=p:getXp():getXP(Perks.MetalWelding),Tailoring=p:getXp():getXP(Perks.Tailoring)}}
end
function E.valid(ids,a)
 if not a then return false end
 local k=E.kind(ids.case);local b=ids.baseline;local cancel=k=='borrowed-heater-cancel-force';local craft=k=='detached-salvage-kept-tools';local salvage=k=='borrowed-whole-salvage'
 local explicit=explicitChoices[ids.case]
 local retainTorch=cancel or explicit~=nil and (explicit.choice=='grip'or explicit.choice=='grab-torch')
 local retainMask=cancel or explicit~=nil and explicit.choice=='wear'
 local maskInRoot=retainMask or explicit~=nil and explicit.choice=='grab'
 if a.case~=ids.case or a.vehicleId~=ids.vehicleId or a.bagId~=ids.bagId or not a.bagWorn or a.toolId~=ids.toolId or a.toolType~=ids.toolType
  or a.primary~=(retainTorch and ids.toolId or craft and ids.primaryId or false)or a.secondary~=ids.secondaryId or not a.originalPrimaryPresent
  or a.toolSource~=(retainTorch and'root'or'bag')or b.toolUses-a.toolUses~=(cancel and 0 or craft and 0 or k=='borrowed-generic-repair'and 3 or 10)
  or a.toolCondition>b.toolCondition or not craft and a.toolCondition~=b.toolCondition then return false end
 if not craft and(a.maskId~=ids.maskId or a.maskType~='Base.WeldingMask'or a.maskSource~=(maskInRoot and'root'or'bag')or a.maskWorn~=retainMask or a.maskCondition~=b.maskCondition)then return false end
 for i,row in ipairs(a.parts)do if row.id~=ids.partIds[i]or row.present~=cancel or row.type~=(cancel and ids.partTypes[i]or false)then return false end end
 if #a.parts~=#ids.partIds then return false end
 if salvage then
  if not a.removed or #a.ground<=#b.ground then return false end
  local now={};for _,row in ipairs(a.ground)do now[row.id]=row.fullType end
  for _,row in ipairs(b.ground)do if now[row.id]~=row.fullType then return false end end
 elseif craft then
  -- Detached salvage rolls may yield no materials. Native completion, exact
  -- seat consumption, XP and the native kept-tool return prove this case.
  if a.removed then return false end
 elseif a.condition~=(cancel and 40 or k=='borrowed-generic-repair'and 76 or 74)or a.installedId~=b.installedId or a.hbr~=(k=='borrowed-generic-repair'and 1 or false)then return false end
 for _,name in ipairs(craft and{'Tailoring'}or salvage and{'MetalWelding'}or{'Mechanics','MetalWelding'})do
  if cancel and a.xp[name]~=b.xp[name]or not cancel and a.xp[name]<=b.xp[name]then return false end
 end
 return true
end
function E.prepare(p,case,pad,proof)
 assert(not isClient()and require('QueueEnergyPlacement').atCentered(p,pad.placement),'VRO authority placement differs')
 local F=E.F;local k=E.kind(case);local craft=k=='detached-salvage-kept-tools';local generic=k=='borrowed-generic-repair';local salvage=k=='borrowed-whole-salvage'
 local root=p:getInventory();local v=assert(F.ownedVehicle);assert(v:getId()==pad.vehicleId)
 E.skills(p)
 local bag=assert(root:AddItem('Base.Bag_Military'));bag:getItemContainer():setExplored(true)
 local toolType=craft and'Base.Scissors'or'Base.BlowTorch';local tool=assert(bag:getItemContainer():AddItem(toolType))
 assert(root:getFirstTypeRecurse(toolType)==tool,'foreign VRO tool changes native selection')
 local mask=not craft and assert(bag:getItemContainer():AddItem('Base.WeldingMask'))or nil
 if mask then local tag=ItemTag.get(ResourceLocation.of('base:WeldingMask'));assert(root:getFirstTagRecurse(tag)==mask,'foreign welding mask changes native selection')end
 local primary=assert(root:AddItem('Base.Pen'));local secondary=assert(root:AddItem('Base.Pencil'))
 p:setWornItem(bag:canBeEquipped(),bag);p:setPrimaryHandItem(primary);p:setSecondaryHandItem(secondary)
 local partId=generic and'EngineDoor'or'Heater';local part=assert(v:getPartById(partId));part:setCondition(40)
 local installed=part:getInventoryItem();if installed then installed:setCondition(40);installed:setHaveBeenRepaired(0)end
 local types=craft and{'Base.NormalCarSeat1'}or salvage and{}or generic and{'Base.SheetMetal','Base.SheetMetal'}or{'Base.SmallSheetMetal','Base.SmallSheetMetal','Base.SmallSheetMetal'}
 local materials={};for _,kind in ipairs(types)do assert(root:getNumberOfItem(kind,false,true)==0,'foreign repair/craft inputs would hide consumption')end
 for _,kind in ipairs(types)do materials[#materials+1]=assert(root:AddItem(kind))end
 local hood=v:getPartById('EngineDoor');if hood and hood:getDoor()then hood:getDoor():setLocked(false);hood:getDoor():setOpen(false)end
 local ids={case=case,vehicleId=v:getId(),partId=partId,placement=pad.placement,placementProof=proof,bagId=bag:getID(),toolId=tool:getID(),toolType=toolType,
  primaryId=primary:getID(),secondaryId=secondary:getID(),maskId=mask and mask:getID()or false,partIds={},partTypes=types,
  duration=generic and 280 or salvage and 1920 or craft and false or 150,x=v:getSquare():getX(),y=v:getSquare():getY(),initialRoot={}}
 for _,item in ipairs(materials)do ids.partIds[#ids.partIds+1]=item:getID()end
 if explicitChoices[case]then
  local book=assert(root:AddItem('Base.BookCarpentry1'))
  local pages=book:getNumberOfPages()
  assert(pages>1,'native VRO reader needs a real skill book')
  p:setPerkLevelDebug(Perks.Woodwork,0)
  -- On Host the server computes the action duration from the character.
  book:setAlreadyReadPages(pages-1);p:setAlreadyReadPages(book:getFullType(),pages-1)
  ids.readerId=book:getID()
  if isServer()then sendAddItemToContainer(root,book)end
 end
 if craft then ids.duration=assert(getScriptManager():getCraftRecipe('SalvageVehicleSeats')):getTime(p)*5 end
 for i=0,root:getItems():size()-1 do local item=root:getItems():get(i);ids.initialRoot[tostring(item:getID())]=true end
 local s={player=p,ids=ids};ids.baseline=assert(E.snapshot(s))
 if isServer()then
  for _,item in ipairs({bag,primary,secondary})do sendAddItemToContainer(root,item)end
  for _,item in ipairs(materials)do sendAddItemToContainer(root,item)end
  sendClothing(p,bag:canBeEquipped(),bag);sendEquip(p);v:transmitPartCondition(part);v:transmitPartItem(part)
  if hood and hood:getDoor()then v:transmitPartDoor(hood)end
 end
 return s
end
function E.dispose(s)
 assert(s.verified,'unverified VRO cleanup')
 local p,ids,F=s.player,s.ids,E.F;local root=p:getInventory();local bag=assert(F.find(p,ids.bagId))
 p:setPrimaryHandItem(nil);p:setSecondaryHandItem(nil)
 local owned={ids.toolId,ids.primaryId,ids.secondaryId};if ids.maskId then owned[#owned+1]=ids.maskId end
 if ids.readerId then owned[#owned+1]=ids.readerId end
 -- Only the cancelled heater kept the exact sheets created by this case.
 -- Do not let them take part in the next repair's native selection.
 if E.kind(ids.case)=='borrowed-heater-cancel-force'then
  for i,itemId in ipairs(ids.partIds)do
   local part=assert(F.find(p,itemId))
   assert(part:getContainer()==root and part:getFullType()==ids.partTypes[i],'cancelled heater material changed before cleanup')
   owned[#owned+1]=itemId
  end
 end
 for _,itemId in ipairs(owned)do local item=assert(F.find(p,itemId));if p:getWornItems():contains(item)then p:removeWornItem(item,false);if isServer()then sendClothing(p,item:canBeEquipped(),nil)end end
  local pool=item:getContainer();pool:Remove(item);if isServer()then sendRemoveItemFromContainer(pool,item)end
 end
 assert(bag:getItemContainer():getItems():isEmpty(),'foreign VRO bag item prevents cleanup');p:removeWornItem(bag,false);root:Remove(bag)
 if isServer()then sendRemoveItemFromContainer(root,bag);sendClothing(p,bag:canBeEquipped(),nil);sendEquip(p)end
end
local function leaf(menu,predicate)
 local found
 for _,option in ipairs(menu.options or{})do
  if predicate(option)then assert(not found,'duplicate native VRO leaf');found=option end
  if option.subOption then local sub=menu:getSubMenu(option.subOption);local child=sub and leaf(sub,predicate);if child then assert(not found,'duplicate native VRO leaf');found=child end end
 end
 return found
end
function E.start(p,ids)
 require 'Vehicles/ISUI/EHR_ISVehicleMechanics_AddContextMenu'
 require 'zzz_VRO_Fixing'
 local k=E.kind(ids.case);local craft=k=='detached-salvage-kept-tools';local salvage=k=='borrowed-whole-salvage';local generic=k=='borrowed-generic-repair'
 assert(PZSurvivorToolkit.Settings.automaticRestoration(p),'automatic restoration must be enabled')
 local cancel=k=='borrowed-heater-cancel-force';local editor=not ids.case:find('editor%-off')
 E.skills(p)
 local options=PZAPI.ModOptions:getOptions('PZSurvivorToolkit');options:getOption('ActionQueue'):setValue(editor);local retired=options:getOption('ForceReequip');if retired then retired:setValue(false)end
 assert(PZSurvivorToolkit.Settings.actionQueue()==editor and(not PZSurvivorToolkit.Settings.forceReequip or not PZSurvivorToolkit.Settings.forceReequip()))
 local evidence={case=ids.case,editor=editor,forceReequip=false,cancelled=false,noP4=true,menuCallback=true,bodyProgress=false,borrowedAtStart=false,bodyPerformed=false,bodyStopped=false,nativeDuration=ids.duration}
 local explicit=explicitChoices[ids.case]
 local pending=explicit and require('QueueVROPendingChoice').start(p,ids,explicit.choice)
 local v=assert(E.F.vehicle(ids));local menu,window,predicate
 if craft then
  local input=assert(E.F.find(p,ids.partIds[1]));local page=getPlayerInventory(p:getPlayerNum());page:refreshBackpacks()
  menu=assert(ISInventoryPaneContextMenu.createMenu(p:getPlayerNum(),true,{input},150,150,page.inventoryPane))
  local recipe=assert(getScriptManager():getCraftRecipe('SalvageVehicleSeats'))
  predicate=function(o)return o.onSelect==ISInventoryPaneContextMenu.OnNewCraft and o.target==input and o.param1==recipe end
  local logic=HandcraftLogic.new(p,nil,nil);logic:setIsoObject(logic:findCraftSurface(p,2));logic:setContainers(ISInventoryPaneContextMenu.getContainers(p));logic:setRecipeFromContextClick(recipe,input)
  assert(logic:canPerformCurrentRecipe(),'native detached recipe unavailable')
  local kept=logic:getRecipeData():getAllPutBackInputItems();local selected=logic:getRecipeData():getAllInputItems()
  local borrowed=0
  for i=0,kept:size()-1 do local item=kept:get(i)
   if item:getContainer()~=p:getInventory()then
    assert(item:getID()==ids.toolId,'native detached put-back would borrow foreign gear');borrowed=borrowed+1
   end
  end
  -- Native data also lists consumed root inputs without DontPutBack. Only
  -- moved items enter OnNewCraft's returnToContainer list.
  assert(borrowed==1 and kept:contains(assert(E.F.find(p,ids.toolId))),'native detached craft did not mark exact borrowed scissors for put-back')
  local exact={};for i=0,selected:size()-1 do exact[selected:get(i):getID()]=true end
  assert(selected:size()==2 and exact[ids.toolId]and exact[ids.partIds[1]],'native detached craft selected foreign inputs')
  evidence.nativePutBack=true;evidence.recipe='Base.SalvageVehicleSeats'
 elseif salvage then
  menu=ISContextMenu.get(p:getPlayerNum(),150,150);ISVehicleMenu.FillMenuOutsideVehicle(p:getPlayerNum(),menu,v,false)
  predicate=function(o)return o.onSelect==ISVehicleMenu.onVehicleSalvage and o.target==p and o.param1==v end
 else
  local part=assert(v:getPartById(ids.partId));window=ISVehicleMechanics:new(30,30,p,v);window:initialise();window:addToUIManager();window:setVisible(true);window:doPartContextMenu(part,100,100);menu=window.context
  predicate=function(o)return o.target==p and o.param1==part and(generic and type(o.param2)=='table'and o.param2.name=='Fix Hood Welding'and o.param4==1 or not generic and o.onSelect==ISVehicleMechanics.EHR_onRepairHeater)end
 end
 local option=assert(leaf(assert(menu),predicate),'native extended VRO leaf missing');assert(not option.notAvailable,'native extended VRO leaf disabled')
 option.onSelect(option.target,option.param1,option.param2,option.param3,option.param4,option.param5,option.param6,option.param7,option.param8,option.param9,option.param10)
 menu:hideAndChildren();if window then window:close()end
 local bodyType=craft and'ISHandcraftAction'or salvage and'ISVehicleSalvage'or generic and'VRO_DoFixAction'or'EHRRepairHeater'
 local body
 for _,action in ipairs(ISTimedActionQueue.getTimedActionQueue(p).queue)do if action.Type==bodyType then assert(not body,'duplicate extended VRO body');body=action end end
 assert(body and body.character==p,'native extended VRO body missing')
 evidence.constructorDuration=body.maxTime
 assert(evidence.constructorDuration==ids.duration and evidence.constructorDuration>1,'native VRO constructor duration changed')
 if craft then assert(body.craftRecipe:getScriptObjectFullType()==evidence.recipe,'native craft recipe differs')
 elseif salvage then assert(body.vehicle==v,'native salvage vehicle differs')else assert(body.part==v:getPartById(ids.partId),'native repair part differs')end
 return body,evidence,pending
end
function E.observe(p,ids,body,evidence)
 local q=ISTimedActionQueue.getTimedActionQueue(p)
 -- Ordinary native stop does not dispatch the perform/complete observer.
 -- Observe removal of the same native action and the upstream stop cleanup:
 -- its sound/hand override and tool job progress have all been cleared.
 if evidence.cancelled and not evidence.bodyPerformed and q:indexOf(body)==-1
  and body.action and not p:getCharacterActions():contains(body.action)
  and body.stop==EHRRepairHeater.stop and body.sound==nil and body._didOverride==nil
  and E.F.find(p,ids.toolId):getJobDelta()==0 then
  evidence.bodyStopped=true;evidence.nativeStopCleanup=true
 end
 if E.kind(ids.case)=='detached-salvage-kept-tools'then
  local current=q.current;local bag=E.F.find(p,ids.bagId)
  if current and current.Type=='ISInventoryTransferAction'and current.item and current.item:getID()==ids.toolId
   and current.srcContainer==p:getInventory()and bag and current.destContainer==bag:getItemContainer()
   and current.action and current:isStarted()and current:getJobDelta()>0 then evidence.nativeReturnStarted=true end
 end
 if q.current~=body or not body.action or not body:isStarted()or body:getJobDelta()<=0 then return end
 local craft=E.kind(ids.case)=='detached-salvage-kept-tools'
 local tool=assert(E.F.find(p,ids.toolId));assert(tool:getContainer()==p:getInventory(),'exact native VRO tool was not borrowed')
 if not craft then assert(id(p:getPrimaryHandItem())==ids.toolId and p:getWornItems():contains(assert(E.F.find(p,ids.maskId))),'native VRO borrowed gear differs')end
 -- Stock create() applies the actor's moodle/body-temperature adjustment.
 -- Preserve the exact constructor duration above and observe the resulting
 -- native action time rather than imposing an unadjusted fixture duration.
 local duration=body.maxTime;assert(type(duration)=='number'and duration>1,'native VRO duration was bypassed')
 evidence.nativeDuration=duration
 evidence.bodyProgress=true;evidence.borrowedAtStart=true
 if E.kind(ids.case)=='borrowed-heater-cancel-force'and not evidence.cancelled then assert(body:getJobDelta()<.25,'heater cancellation arrived late');evidence.cancelled=true;body:forceStop()end
end
return E
