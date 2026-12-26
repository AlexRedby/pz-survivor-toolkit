-- Run the installed VRO staging, repair and server callbacks. Holding the
-- command between perform() and dispatch lets the inventory change as on Host.
if not (VROCoreSource and VRONearbySource and VRODoFixSource and VROCommandSource and VRORecipesSource) then
    if TestCoverage then TestCoverage('source-contract', 'skipped', 'Vehicle Repair Overhaul sources required') end
    return
end

local function list(items)
    return {size=function() return #items end, get=function(_, i) return items[i+1] end,
        isEmpty=function() return #items==0 end, add=function(_, it) items[#items+1]=it end}
end

local function container()
    local c = {items={}}
    function c:getItems() return list(self.items) end
    function c:AddItem(it) self.items[#self.items+1]=it; it.container=self end
    function c:Remove(it)
        for i, other in ipairs(self.items) do
            if other==it then table.remove(self.items, i); it.container=nil; return end
        end
    end
    function c:getAllTypeRecurse(kind, found)
        for _, it in ipairs(self.items) do
            if it.kind==kind then found:add(it) end
            if it.inventory then it.inventory:getAllTypeRecurse(kind, found) end
        end
    end
    return c
end

local function item(id, kind, location, uses)
    local it = {id=id, kind=kind, uses=uses, condition=25, repairs=0}
    function it:getID() return self.id end
    function it:getFullType() return self.kind end
    function it:getContainer() return self.container end
    function it:getInventory() return self.inventory end
    function it:getCurrentUses() return self.uses end
    function it:Use() assert(self.uses>0); self.uses=self.uses-1 end
    function it:getCondition() return self.condition end
    function it:setCondition(value) self.condition=value end
    function it:getHaveBeenRepaired() return self.repairs end
    function it:setHaveBeenRepaired(value) self.repairs=value end
    location:AddItem(it)
    return it
end

local function run(refuse)
    local root, shelf, pouch = container(), container(), container()
    local actor = {getInventory=function() return root end, getPrimaryHandItem=function() end,
        getSecondaryHandItem=function() end, getPerkLevel=function() return 3 end}
    item(1,'Base.Bag',root).inventory = pouch
    local chosen = item(3,'Base.DuctTape',shelf,6)
    local otherTank = item(4,'Base.BigGasTank1',root)
    local target = item(5,'Base.BigGasTank1',root)
    otherTank.condition=5
    local queued, request, dispatch = {}, nil, nil
    local base = {derive=function() return {} end,
        new=function(class) return setmetatable({}, {__index=class}) end,
        perform=function(action) action.finished=true end}
    local env = setmetatable({
        ISBaseTimedAction=base, ArrayList={new=function() return list({}) end},
        instanceof=function(it, name) return name=='DrainableComboItem' and it.uses~=nil end,
        ISTimedActionQueue={add=function(row) queued[#queued+1]=row end},
        ISInventoryTransferAction={new=function(_, who, it, src, dst)
            assert(who==actor)
            return {item=it,source=src,destination=dst}
        end},
        isClient=function() return false end, getDebug=function() return false end,
        Events={OnClientCommand={Add=function(handler) dispatch=handler end}},
        Perks={Mechanics='Mechanics'}, ZombRand=function() return 99 end, addXp=function() end,
        getText=function(key) return key end,
        sendClientCommand=function(who, module, command, args)
            assert(who==actor and not request)
            request={module,command,args}
        end,
    }, {__index=_G})
    env._G=env
    env.require=function(name) if name=='VRO/Core' then return assert(env.VRO) end end
    local function loadSource(source, name)
        local chunk=assert(loadstring(source,'@'..name))
        return setfenv(chunk,env)()
    end
    loadSource(VROCoreSource,'VRO/Core.lua')
    local nearby=loadSource(VRONearbySource,'VRO_NearbyInventory.lua')
    loadSource(VRODoFixSource,'TimedActions/VRO_DoFixAction.lua')
    loadSource(VROCommandSource,'VRO_VehicleCommands.lua')
    local fixing, fixer, index
    for _, recipe in ipairs(loadSource(VRORecipesSource,'VRO_Recipes.lua').recipes) do
        if recipe.name=='Fix Gas Tank' then
            fixing=recipe
            for i, entry in ipairs(recipe.fixers) do
                if entry.item==chosen.kind then fixer,index=entry,i end
            end
        end
    end
    assert(fixer and fixer.uses==4, 'review the installed gas-tank recipe')
    local square={}
    square.getX=function() return 0 end
    square.getY,square.getZ=square.getX,square.getX
    square.getObjects=function() return list({{getContainer=function() return shelf end}}) end
    actor.getSquare=function() return square end
    env.getCell=function() return {getGridSquare=function(_,x,y)
        if x==0 and y==0 then return square end
    end} end
    local candidates=list({})
    nearby.getEffectiveInventory(actor):getAllTypeRecurse(fixer.item,candidates)
    assert(candidates:isEmpty(), 'nearby selection must respect the disabled setting')
    env.VRO.UseNearbyContainers=function() return true end
    nearby.getEffectiveInventory(actor):getAllTypeRecurse(fixer.item,candidates)
    assert(candidates:size()==1 and candidates:get(0)==chosen)
    local bundle={{item=candidates:get(0),takeUses=fixer.uses}}
    assert(nearby.stageBundlesThen(actor, {bundle}, function()
        queued[#queued+1]=env.VRO.DoFixAction:new{character=actor, brokenItem=target,
            fixing=fixing,fixer=fixer,fixerIndex=index,fixerBundle=bundle,jobType='Repair'}
    end))
    assert(#queued==2 and queued[1].item==chosen and queued[1].source==shelf and queued[1].destination==root)
    shelf:Remove(chosen)
    root:AddItem(chosen)
    -- Another roll reaches the carried bag after selection. The server sees
    -- it before the staged roll during recursive traversal.
    local spare = item(2,'Base.DuctTape',pouch,3)
    queued[2]:perform()
    assert(queued[2].finished and request and request[1]=='VRO_vehicle' and request[2]=='doFixInventory')
    assert(request[3].itemId==target.id and request[3].consumeMap[chosen.kind]==4)
    assert(target.condition==25 and chosen.uses==6 and spare.uses==3, 'client perform paid for or applied the repair')
    if refuse then
        root:Remove(chosen)
        shelf:AddItem(chosen)
    end
    dispatch(request[1],request[2],actor,request[3])
    assert(otherTank.condition==5)
    if refuse then
        local ready=false
        assert(nearby.stageBundlesThen(actor, {{{item=spare,takeUses=1}}}, function() ready=true end))
        assert(ready and #queued==2, 'material in a carried bag unexpectedly required a pickup')
        assert(target.condition==25 and target.repairs==0 and chosen.uses==6 and spare.uses==3,
            'returning the staged material too early must make this underfunded repair fail')
    else
        assert(target.condition>25 and target.repairs==1 and spare.container==nil and chosen.uses==5,
            'the server must debit four uses across its recursive inventory, not necessarily from the selected roll')
    end
end

run(false)
run(true)
-- The producer observer is tested separately from native queue execution here:
-- its private binding is captured at the real menu selection boundary, while
-- the real VRO action/server above establish dispatch and payment ordering.
if VROFixingSource then
 local roots=ToolkitLuaRoots or {ToolkitLuaRoot or ProjectRoot..'/PZSurvivorToolkit/42/media/lua'}
 local function readModule(name)
  for index=#roots,1,-1 do
   local path=roots[index]..'/client/PZSurvivorToolkit/'..name..'.lua'
   if NativeFileExists then
    if NativeFileExists(path)then return NativeReadText(path)end
   else
    local file=io.open(path)
    if file then local source=file:read('*a');file:close();return source end
   end
  end
  error('missing '..name..' in selected Toolkit source')
 end
 local adapterSource=readModule('ActionQueueVRORepair')
 local toolSource=readModule('ActionQueueToolPreparation')
 local function bindingCase(installed,resourceKind)
  local root,bag=container(),container()
  function root:getItemById(id)
   for _,it in ipairs(self.items)do if it.id==id then return it end end
  end
  local actor={getInventory=function()return root end,getPrimaryHandItem=function(self)return self.primary end,
   getSecondaryHandItem=function(self)return self.secondary end}
  local broken=item(30,'Base.Tire',root)
  local gear=item(31,resourceKind or 'Base.Wrench',bag,resourceKind and 8 or nil)
  local material=item(32,'Base.DuctTape',root,6)
  local parts={{item=material,takeUses=2}}
  local globals=resourceKind=='Base.BlowTorch'and {{item=gear,takeUses=3}}or nil
  if resourceKind=='VRO.FixAFlat'then parts={{item=gear,takeUses=1}}end
  local fixing,fixer={},{}
  local part=installed and {getCondition=function()return broken.condition end,
   getVehicle=function()return actor.vehicle end,getInventoryItem=function()return broken end}or nil
  actor.vehicle={}
  local target,bind,forwarded
  local env={}
  for k,v in pairs(_G)do env[k]=v end
  env._G=env
  local function execute(source,name)
   local chunk=assert(loadstring(source,'@'..name));setfenv(chunk,env);return chunk()
  end
  local metadata={}
  env.getFirstLineOfClosure=function(fn)return metadata[fn]or debug.getinfo(fn,'S').linedefined end
  local near={}
  local class={}
  for _,name in ipairs({'new','isValid','waitToStart','start','update','stop','perform'})do class[name]=function()end end
  env.VRO={DoFixAction=class,handlers={}}
  env.ISVehicleMechanics={}
  env.Events={OnFillInventoryObjectContextMenu={Add=function()end,Remove=function()end}}
  local callback=function(who,...)
   assert(who==actor,'native selection lost its actor')
   forwarded={...}
  end
  metadata[callback]=installed and 2157 or 2500
  local option={target=actor,onSelect=callback}
  local context={options={option}}
  env.ISVehicleMechanics.doPartContextMenu=function(self)self.context=context end
  metadata[env.ISVehicleMechanics.doPartContextMenu]=1877
  env.VRO.handlers.invMenu=function()end;metadata[env.VRO.handlers.invMenu]=2556
  env.getActivatedMods=function()return {contains=function(_,id)return id=='VehicleRepairOverhaul'end}end
  env.ArrayList={new=function()return list({})end}
  env.instanceof=function(it,kind)return kind=='DrainableComboItem'and it.uses~=nil end
  env.isClient=function()return false end
  local closureReads=0
  local adapters={fixedStorage=function()return false end,worldContainer=function()return false end}
  local proof={own=function(owner,key)return owner[key]end,matches=function()return true end,
   closure=function(fn,name)
    closureReads=closureReads+1
    return name=='zzz_VRO_Fixing.lua'and metadata[fn]~=nil
     or name=='VRO_DoFixAction.lua'and type(fn)=='function'
     or name=='ActionQueueWorldScrap.lua'and fn~=nil
     or name=='ActionQueueItemEditAdapters.lua'and (fn==adapters.fixedStorage or fn==adapters.worldContainer)
   end,captureBindings=function()return function()return true end end}
  local scrap={vroRepair=function(native,who,value,binding,...)
   assert(who==actor);target,bind=value,binding
   return native(...)
  end}
  env.PZSurvivorToolkit={ActionQueueWorldScrap=scrap}
  local preparation=execute(toolSource,'ActionQueueToolPreparation.lua')
  env.require=function(name)
   if name=='PZSurvivorToolkit/ActionQueueToolPreparation'then return preparation end
   if name=='PZSurvivorToolkit/SourceProof'then return proof end
   if name=='VRO_NearbyInventory'then return near end
  end
  local repair=execute(adapterSource,'ActionQueueVRORepair.lua')
  assert(not repair.install(),'generic repair accepted missing storage boundary proof')
  env.PZSurvivorToolkit.ActionQueueItemEditAdapters=adapters
  assert(repair.install())
  local untouched={options={{target=actor,onSelect=callback,subOption=17}},getSubMenu=function()end}
  local reads=closureReads
  env.VRO.handlers.invMenu(0,untouched,{})
  assert(closureReads==reads and untouched.options[1].onSelect==callback,'unchanged inventory menu triggered native callback inspection')
  local mechanics={}
  env.ISVehicleMechanics.doPartContextMenu(mechanics)
  assert(option.onSelect~=callback)
  if installed then option.onSelect(actor,part,fixing,fixer,1,broken,parts,globals,nil)
  else option.onSelect(actor,fixing,fixer,1,broken,parts,globals,nil)end
  assert(target and bind and forwarded[installed and 1 or 4]==(installed and part or broken))
  local transfer={Type='ISInventoryTransferAction',item=gear}
  assert(bind.preparation(transfer,target)=='gear')
  if resourceKind~='VRO.FixAFlat'then
   assert(bind.preparation({Type='ISInventoryTransferAction',item=material},target)=='ignore')
  end
  assert(bind.preparation({Type='ISInventoryTransferAction',item=broken},target)=='ignore')
  assert(bind.preparation({Type='ISEquipWeaponAction',item=gear,primary=true},target)=='gear')
  local action={character=actor,part=part,brokenItem=broken,fixing=fixing,fixer=fixer,fixerIndex=1,
   fixerBundle=parts,globalBundle=globals,expectedPrimary=gear,torchUses=resourceKind=='Base.BlowTorch'and 3 or 0,
   keepFlagTargets={{item=gear,flags={}}}}
  assert(bind.matchesBody(action,target))
  bag:Remove(gear);root:AddItem(gear);actor.primary=gear
  local snapshot=assert(bind.observeStarted(action,target))
  assert(not bind.paid(action,target,snapshot),'dispatch alone authorized borrowed gear return')
  broken.condition=24
  assert(not bind.paid(action,target,snapshot),'repair outcome alone authorized unpaid gear return')
  if resourceKind=='Base.BlowTorch'then
   material.uses=4
   assert(not bind.paid(action,target,snapshot),'parts payment allowed early torch return')
   gear.uses=5
  elseif resourceKind=='VRO.FixAFlat'then gear.uses=7
  else material.uses=4 end
  assert(bind.paid(action,target,snapshot),'observed exact payment and repair outcome failed to release kept gear')
  if resourceKind=='Base.BlowTorch'then
   local impostor=item(gear.id,gear.kind,root,5)
   root:Remove(gear)
   assert(not bind.paid(action,target,snapshot),'same-ID foreign SP torch earned return')
   root:Remove(impostor);root:AddItem(gear)
  end
  action.fixerIndex=2
  assert(not bind.paid(action,target,snapshot),'mutated repair selection retained payment authority')
  action.fixerIndex=1

  -- Exercise the same selected request with stale hand and payment details.
  local selected=preparation.reference(gear)
  local function eligible()
   return bind.gearRequest(target,selected)and bind.gearRequest(target,selected,action)
  end
  assert(not bind.gearRequest(target,preparation.reference(broken)),'detached repair target became optional gear')
  assert(not bind.gearRequest(target,preparation.reference(material)),'staged material became optional gear')
  if resourceKind=='VRO.FixAFlat'then
   assert(not eligible(),'consumed sealant became optional gear')
  else
   assert(eligible(),'exact retained hand gear could not reuse an earlier choice')
   local other=item(33,'Base.DuctTape',bag,6)
   assert(bind.preparation({Type='ISEquipWeaponAction',item=other,primary=true},target)=='gear')
   assert(not bind.gearRequest(target,preparation.reference(other)),'another stack could pay the material cost')
   target.kept[gear]=selected
   assert(not eligible(),'staged global keep transfer became optional gear')
   target.kept[gear]=nil
   local second=item(34,gear.kind,bag,gear.uses)
   action.expectedPrimary=second
   assert(not eligible(),'a different selected tool matched the old request')
   action.expectedPrimary=nil;action.expectedSecondary=gear
   assert(not eligible(),'the opposite hand matched the old request')
   action.expectedPrimary=gear;action.expectedSecondary=nil
   if resourceKind=='Base.BlowTorch'then
    assert(bind.preparation({Type='ISEquipWeaponAction',item=second,primary=false},target)=='gear')
    action.expectedSecondary=second
    assert(not bind.gearRequest(target,preparation.reference(second),action),
     'a non-paying secondary torch satisfied the work request')
    action.expectedSecondary=nil
    action.torchUses=0
    assert(not eligible(),'an unrelated torch in a bundle became optional gear')
    action.torchUses=3
   else
    parts[1].item=second
    assert(not eligible(),'a changed payment bundle lost its native transfer')
    parts[1].item=material
   end
   assert(bind.preparation({Type='ISEquipWeaponAction',item=gear,primary=false},target)=='gear')
   assert(not eligible(),'conflicting requests shared an equipment slot')
  end

  -- Host updates the inventory item in queued records independently of
  -- the table key used when the repair was submitted.
  local mask=item(35,'Base.WeldingMask',bag)
  mask.IsClothing=function()return true end
  assert(bind.preparation({Type='ISInventoryTransferAction',item=mask},target)=='gear')
  local wearing=preparation.reference(mask)
  assert(bind.gearRequest(target,wearing))
  assert(bind.preparation({Type='ISWearClothing',item=mask},target)=='gear')
  bag:Remove(mask)
  local received=item(mask.id,mask.kind,root)
  received.IsClothing=mask.IsClothing
  wearing.item=received
  action.keepFlagTargets[2]={item=received}
  assert(not bind.gearRequest(target,wearing,action),'foreign SP mask answered a queued Wear')
  env.isClient=function()return true end
  assert(not bind.gearRequest(target,wearing,action),'an unrelated same-ID record claimed the mask')
  target.preparations[mask].item=received
  assert(bind.gearRequest(target,wearing,action),'Host lost a queued mask after replacing its bag item')
  action.keepFlagTargets[2].item=item(mask.id,mask.kind,bag)
  assert(not bind.gearRequest(target,wearing,action),'unowned Host mask matched the received item')
  action.keepFlagTargets[2].item=received
  root:Remove(received)
  assert(not bind.gearRequest(target,wearing,action),'missing root receipt answered a queued Wear')
  env.isClient=function()return false end
 end
 for _,installed in ipairs({false,true})do
  bindingCase(installed)
  bindingCase(installed,'Base.BlowTorch')
  bindingCase(installed,'VRO.FixAFlat')
 end
end

if NativeActionRoot and VROFixingSource then
 assert(loadfile(ProjectRoot..'/tests/support/vro_generic_composition.lua'))()()
end
if TestCoverage then TestCoverage('source-contract','passed') end
print('PASS VRO gas tank: exact repair target, recursive material debit, server refusal after early return')
