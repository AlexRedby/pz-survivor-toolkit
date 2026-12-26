-- Observe the installed VRO repair producer. Restore its kept gear and the
-- exact detached target borrowed from fixed storage after the paid repair.
local Toolkit=PZSurvivorToolkit
local Proof=require 'PZSurvivorToolkit/SourceProof'
local Repair={}
Toolkit.ActionQueueVRORepair=Repair
local installed
local methods={'new','isValid','waitToStart','start','update','stop','perform'}
local file='zzz_VRO_Fixing.lua'
local function pack(...)return {n=select('#',...),...}end
local function uses(item)
 if instanceof(item,'DrainableComboItem')then
  if item.getDrainableUsesInt then return item:getDrainableUsesInt()end
  return item:getCurrentUses()
 end
 return 1
end
local Preparation=require 'PZSurvivorToolkit/ActionQueueToolPreparation'
local ref,same,inRoot=Preparation.reference,Preparation.matches,Preparation.inRoot
local function torch(item)return item and item:getFullType()=='Base.BlowTorch'end
local function handResource(item)
 return item and (torch(item)or item:getFullType()=='VRO.FixAFlat')
end
local function typeCounts(root,counts)
 local out={}
 for kind in pairs(counts)do
  local found=ArrayList.new();root:getAllTypeRecurse(kind,found)
  local total=0
  for i=0,found:size()-1 do total=total+uses(found:get(i))end
  out[kind]=total
 end
 return out
end
local function bundle(target,bundle,consume)
 if bundle==nil then return true end
 if type(bundle)~='table'then return false end
 for _,entry in ipairs(bundle)do
  local item=entry.item
  if not item or not item.getID or not item.getFullType then return false end
  local kind=item:getFullType()
  if consume then
   local count=tonumber(entry.takeUses)
   if not count or count<=0 then return false end
   target.materials[item]=true
   target.counts[kind]=(target.counts[kind]or 0)+(instanceof(item,'DrainableComboItem')and count or 1)
  else target.kept[item]=ref(item)end
 end
 return true
end
local function selected(actor,part,fixing,fixer,index,broken,fx,gl,keep,fixedStorage)
 local target={object=part or broken,part=part,broken=broken,fixing=fixing,fixer=fixer,index=index,
  fx=fx,gl=gl,keep=keep,materials={},kept={},counts={},preparations={}}
 if not target.object or type(fixing)~='table'or type(fixer)~='table'
  or type(index)~='number'or not bundle(target,fx,true)or not bundle(target,gl,true)
  or not bundle(target,keep,false)then return end
 if not part and broken then
  local source=broken:getContainer()
  if source~=actor:getInventory() and fixedStorage(source,actor)then
   target.origin,target.selected=source,ref(broken)
  end
 end
 return target
end
-- A detached part fetched from storage can be the next repair's target.
-- VRO names that part in brokenItem when the ordinary item field is absent.
local function keepItem(pending,_,saved,worldParent)
 return worldParent and pending.Type=='VRO_DoFixAction'and not pending.item
  and Preparation.referencesItem(pending.brokenItem,saved)
end
-- A mod can replace an entry in place. VRO charges any stack of this type.
local function staged(bundle,kind)
 if not bundle then return false end
 for _,entry in ipairs(bundle)do
  local item=type(entry)=='table'and entry.item
  if not item or not item.getFullType or item:getFullType()==kind then return true end
 end
 return false
end

-- Keep detached targets, global keep transfers and consumed stacks native.
-- Only a separate, unambiguous equip or wear request can reuse a prior choice.
local function gearRequest(target,saved,body)
 local item=saved.item
 local request=target.preparations[item]
 -- On Host a completed pickup can update saved.item in queued tables
 -- without replacing the original key in the menu's preparation map.
 if not request and body and isClient()and item==inRoot(body.character:getInventory(),saved)then
  for original,entry in pairs(target.preparations)do
   if entry.item==saved.item and same(original,saved)and same(entry.item,entry) then
    if request then return false end
    item,request=original,entry
   end
  end
 end
 if not request or item==target.broken or target.kept[item]or saved.kind=='VRO.FixAFlat'
  or target.counts[saved.kind]and not torch(item)then return false end
 if not body then return true end
 if not request.slot then return false end
 if torch(item)then
  -- VRO pays from the primary hand when that hand names a torch.
  local charge=tonumber(body.torchUses)
  if request.slot~='expectedPrimary'or not (charge and charge>0)then return false end
 elseif staged(body.fixerBundle,saved.kind)or staged(body.globalBundle,saved.kind)then return false end
 local function selected(value)
  return same(value,saved)and (value==item or isClient()and value==inRoot(body.character:getInventory(),saved))
 end
 if request.slot=='wear'then
  if not item:IsClothing()then return false end
  for _,entry in ipairs(body.keepFlagTargets or {})do if selected(entry.item)then return true end end
  return false
 end
 return selected(body[request.slot])
end
local function makeBinding(callback,current,class,target,fixedStorage)
 local binding={callback=callback,current=current,class=class,methods=methods,body='VRO_DoFixAction',keepItem=keepItem,gearRequest=gearRequest}
 if target.origin then
  binding.worldSource=function(source,actor)
   if source==target.origin then return fixedStorage(source,actor)end
  end
 end
 binding.preparation=function(action,value)
  if value~=target then return false end
  local item=action.item
  if action.Type=='ISQueueActionsAction'and action.toolkitQueueApproach==true
   and Proof.closure(action.addActionsFunction,'ActionQueueApproach.lua')then return 'ignore'end
  if action.Type=='ISPathFindAction'and target.part then
   local goal=action.goal
   if goal and goal[1]=='VehicleArea'and goal[2]==target.part:getVehicle()then return 'ignore'end
   return false
  end
  if action.Type=='ISInventoryTransferAction'then
   if item==target.broken then
    if target.origin and action.srcContainer==target.origin then return 'gear'end
    return 'ignore'
   end
   -- Consumables are staged. A selected torch also owns an equipment loan.
   if target.materials[item]and not handResource(item)then return 'ignore'end
  elseif action.Type~='ISEquipWeaponAction'and action.Type~='ISWearClothing'then return false end
  if not item or item==target.broken or target.materials[item]and not handResource(item)then return false end
  if action.Type=='ISEquipWeaponAction'and (action.twoHands or action.fromHotbar or action.alwaysTurnOn)then return false end
  local saved=target.preparations[item]or ref(item)
  if action.Type~='ISInventoryTransferAction'then
   -- Keep ambiguous multi-slot requests on VRO's native path.
   if saved.slot~=nil then saved.slot=false
   elseif action.Type=='ISWearClothing'then saved.slot='wear'
   else saved.slot=action.primary and 'expectedPrimary'or 'expectedSecondary'end
  end
  target.preparations[item]=saved
  return 'gear'
 end
 binding.matchesBody=function(action,value)
  local broken=action.brokenItem
  local sameBroken=broken==target.broken or target.selected and isClient()
   and broken~=nil and broken==inRoot(action.character:getInventory(),target.selected)
  if value~=target or action.part~=target.part or not sameBroken
   or action.fixing~=target.fixing or action.fixer~=target.fixer or action.fixerIndex~=target.index
   or action.fixerBundle~=target.fx or action.globalBundle~=target.gl then return false end
  local gear={}
  if action.expectedPrimary then gear[action.expectedPrimary]=true end
  if action.expectedSecondary then gear[action.expectedSecondary]=true end
  for _,entry in ipairs(action.keepFlagTargets or {})do gear[entry.item]=true end
  local function selectedGear(saved)
   if gear[saved.item]and same(saved.item,saved)then return true end
   if not isClient()then return false end
   local item=inRoot(action.character:getInventory(),saved)
   return item and gear[item]==true
  end
  -- MP preparation may rebind body fields after enqueue. Match the immutable
  -- selected ID/type, allowing only the actor's current canonical root object;
  -- an unrelated equal-kind tool or an unowned stale proxy never satisfies it.
  for _,saved in pairs(target.preparations)do if not selectedGear(saved)then return false end end
  for _,saved in pairs(target.kept)do if not selectedGear(saved)then return false end end
  target.gear=gear
  return true
 end
 binding.observeStarted=function(action,value)
  if not binding.matchesBody(action,value)then return end
  local actor=action.character
  local root=actor:getInventory()
  local item=inRoot(root,target.selected)
  if target.selected and not item then return end
  item=item or target.object
  local snapshot={root=root,counts=typeCounts(root,target.counts),condition=item:getCondition(),
   target=target.object,part=target.part,broken=target.broken and ref(target.broken)}
  snapshot.torchUses=tonumber(action.torchUses)or 0
  if snapshot.torchUses>0 then
   local primary=torch(action.expectedPrimary)
   local expected,item
   if primary then expected=action.expectedPrimary;item=actor:getPrimaryHandItem()
   else expected=action.expectedSecondary;item=actor:getSecondaryHandItem()end
   if not torch(expected)then return end
   local selected
   for _,items in ipairs({target.preparations,target.kept})do
    for _,saved in pairs(items)do if same(expected,saved)then selected=saved;break end end
    if selected then break end
   end
   if not selected then return end
   -- A hand proxy alone cannot prove root ownership.
   if not torch(item)or inRoot(root,selected)~=item then return end
   snapshot.torch=ref(item);snapshot.torchBefore=uses(item)
   if snapshot.torchBefore<snapshot.torchUses then return end
  end
  if target.part then
   snapshot.vehicle=target.part:getVehicle()
   local mounted=target.part:getInventoryItem()
   snapshot.partItem=mounted and ref(mounted)
  elseif not same(target.broken,snapshot.broken)then return end
  return snapshot
 end
 binding.paid=function(action,value,snapshot)
  if not snapshot or value~=target or not current()or not binding.matchesBody(action,value)
   or action.character:getInventory()~=snapshot.root or target.object~=snapshot.target then return false end
  if target.part then
   if target.part:getVehicle()~=snapshot.vehicle then return false end
   local partItem=target.part:getInventoryItem()
   if snapshot.partItem and not same(partItem,snapshot.partItem)or not snapshot.partItem and partItem then return false end
  elseif not same(target.broken,snapshot.broken)then return false end
  -- Host transfers may replace the crate proxy. Read the repaired condition
  -- only from the same item now owned by this actor.
  local item=inRoot(snapshot.root,target.selected)
  if target.selected and not item then return false end
  item=item or target.object
  if item:getCondition()==snapshot.condition then return false end
  if snapshot.torch then
   local item=inRoot(snapshot.root,snapshot.torch)
   if not item or uses(item)~=snapshot.torchBefore-snapshot.torchUses then return false end
  end
  local now=typeCounts(snapshot.root,target.counts)
  for kind,count in pairs(target.counts)do
   if kind~='Base.BlowTorch'and now[kind]~=snapshot.counts[kind]-count then return false end
  end
  return true
 end
 return binding
end
function Repair.install()
 if installed then return installed.current()end
 local vro,menu,scrap=VRO,ISVehicleMechanics,Toolkit.ActionQueueWorldScrap
 local event=Events and Events.OnFillInventoryObjectContextMenu
 local adapters=Toolkit.ActionQueueItemEditAdapters
 local fixedStorage=adapters and adapters.fixedStorage
 if not Proof.closure(fixedStorage,'ActionQueueItemEditAdapters.lua')
  or not Proof.closure(adapters.worldContainer,'ActionQueueItemEditAdapters.lua')then return false end
 if not vro or not menu or not scrap or not event or type(event.Remove)~='function'
  or not getActivatedMods():contains('VehicleRepairOverhaul')
  or not Proof.closure(scrap.vroRepair,'ActionQueueWorldScrap.lua')or type(getFirstLineOfClosure)~='function'then return false end
 local mechanics=Proof.own(menu,'doPartContextMenu')
 local handler=vro.handlers and Proof.own(vro.handlers,'invMenu')
 local class=vro.DoFixAction
 if not class or type(mechanics)~='function'
  or not Proof.closure(handler,file)or getFirstLineOfClosure(handler)~=2556 then return false end
 for _,entry in ipairs({
  {'client/zzz_VRO_Fixing.lua',3381299437},{'client/VRO_NearbyInventory.lua',824115373},
  {'shared/TimedActions/VRO_DoFixAction.lua',3637576269},{'server/VRO_VehicleCommands.lua',2597432070},
  {'shared/VRO/Core.lua',73540333},
 })do if not Proof.matches('media/lua/'..entry[1],entry[2],'VehicleRepairOverhaul',true)then return false end end
 for _,key in ipairs(methods)do if not Proof.closure(class[key],'VRO_DoFixAction.lua')then return false end end
 local near=require 'VRO_NearbyInventory'
 local watch=Proof.captureBindings({{owner=_G,keys={'VRO','ISVehicleMechanics','getFirstLineOfClosure','getActivatedMods'}},
  {owner=vro,keys={'DoFixAction','handlers'}},{owner=class,keys=methods},
  {owner=near,keys={'stageBundlesThen','queueItemToPlayer','getEffectiveInventory'}},
  {owner=Toolkit,keys={'ActionQueueWorldScrap','ActionQueueItemEditAdapters'}},{owner=scrap,keys={'vroRepair'}},
  {owner=adapters,keys={'fixedStorage','worldContainer'}},
  {owner=event,keys={'Add','Remove'}}})
 if not watch then return false end
 local mechanicsWrapper,inventoryWrapper
 local function current()
  -- Outer mechanics decorators only produce UI. Exact native option and body
  -- proofs below own preparation; a later decorator may retain this observer.
  return watch()and vro.handlers.invMenu==inventoryWrapper
 end
 local function submenu(context,option)
  local sub=option.subOption
  if type(sub)=='number'and type(context.getSubMenu)=='function'then sub=context:getSubMenu(sub)end
  return type(sub)=='table'and sub or nil
 end
 local function visit(context,seen,changed)
  if type(context)~='table'or seen[context]then return end
  seen[context]=true
  for _,option in ipairs(context.options or {})do
   if type(option)=='table'and (not changed or changed[option])then
   visit(submenu(context,option),seen)
   local callback=option.onSelect
   if Proof.closure(callback,file,'transient')then
    local line=getFirstLineOfClosure(callback)
    if line==2157 or line==2500 then
     local wrapped
     wrapped=function(actor,...)
      local args=pack(...)
      if not current()or option.onSelect~=wrapped or option.target~=actor then return callback(actor,unpack(args,1,args.n))end
      local offset=line==2157 and 1 or 0
      local target=selected(actor,offset==1 and args[1]or nil,args[offset+1],args[offset+2],args[offset+3],
       args[offset+4],args[offset+5],args[offset+6],args[offset+7],fixedStorage)
      if not target then return callback(actor,unpack(args,1,args.n))end
      local binding=makeBinding(callback,current,class,target,fixedStorage)
      return scrap.vroRepair(callback,actor,target,binding,actor,unpack(args,1,args.n))
     end
     option.onSelect=wrapped
    end
   end
   end
  end
 end
 mechanicsWrapper=function(self,...)
  local result=pack(mechanics(self,...))
  if current()then visit(self.context,{})end
  return unpack(result,1,result.n)
 end
 inventoryWrapper=function(player,context,...)
  -- This producer only appends repair entries. Preserve an existing parent
  -- while avoiding closure metadata work on unchanged inventory menus.
  local before={}
  for _,option in ipairs(type(context)=='table'and context.options or {})do
   if type(option)=='table'then
    local sub=submenu(context,option)
    before[option]={sub=sub,count=sub and #(sub.options or {})}
   end
  end
  local result=pack(handler(player,context,...))
  if current()and type(context)=='table'then
   local changed
   for _,option in ipairs(context.options or {})do
    if type(option)=='table'then
     local old,sub=before[option],submenu(context,option)
     if not old or old.sub~=sub or old.count~=(sub and #(sub.options or {}))then
      changed=changed or {}
      changed[option]=true
     end
    end
   end
   if changed then visit(context,{},changed)end
  end
  return unpack(result,1,result.n)
 end
 menu.doPartContextMenu=mechanicsWrapper
 event.Remove(handler);vro.handlers.invMenu=inventoryWrapper;event.Add(inventoryWrapper)
 installed={current=current}
 return current()
end
return Repair
