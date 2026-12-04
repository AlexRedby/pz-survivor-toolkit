-- Real stock fluid and drainable sack producers share the same SP/Host bank.
local F={cases={
 ['extinguish-water-bottle']={kind='Base.WaterBottle',fluid='Water',amount=1,remaining=0.1},
 ['extinguish-water-bucket']={kind='Base.BucketEmpty',fluid='TaintedWater',amount=2.5,fires=2},
 ['extinguish-water-editor-off']={kind='Base.CanteenCowboy',fluid='Water',amount=1.5,editor=false},
 ['extinguish-water-stop']={kind='Base.WaterBottle',fluid='Water',amount=1,stop=true},
 ['extinguish-water-worn-canteen']={kind='Base.CanteenCowboy',fluid='Water',amount=1.5,worn='base:satchel',class='Clothing'},
 ['extinguish-water-worn-canteen-editor-off']={kind='Base.CanteenCowboy',fluid='Water',amount=1.5,worn='base:satchel',class='Clothing',editor=false},
 ['extinguish-water-worn-canteen-later-primary']={kind='Base.CanteenCowboy',fluid='Water',amount=1.5,worn='base:satchel',class='Clothing',editor=false,laterPrimary=true},
 ['extinguish-water-worn-canteen-later-transfer']={kind='Base.CanteenCowboy',fluid='Water',amount=1.5,worn='base:satchel',class='Clothing',laterTransfer=true},
 ['extinguish-water-worn-canteen-later-wear']={kind='Base.CanteenCowboy',fluid='Water',amount=1.5,worn='base:satchel',class='Clothing',laterWear='Base.Bag_Satchel',choiceClass='InventoryContainer',choiceSlot='base:satchel'},
 ['extinguish-water-worn-canteen-stop']={kind='Base.CanteenCowboy',fluid='Water',amount=1.5,worn='base:satchel',class='Clothing',stop=true},
 ['extinguish-water-worn-hydration']={kind='Base.Bag_HydrationBackpack',fluid='Water',amount=2,worn='base:back',class='InventoryContainer',contents=true},
 ['sprayer-active-use']={kind='Base.KnapsackSprayer',fluid='Water',amount=2,worn='base:back',class='Clothing',active=true},
 ['sprayer-stowed-use']={kind='Base.KnapsackSprayer_Stowed',fluid='Water',amount=2,worn='base:back',class='Clothing'},
 ['extinguish-water-worn-sprayer-later-exclusive']={kind='Base.KnapsackSprayer_Stowed',fluid='Water',amount=2,worn='base:back',class='Clothing',laterWear='Base.Shoulderpads_Football',choiceClass='Clothing',choiceSlot='base:sportshoulderpad',exclusive=true},
 ['extinguish-sandbag']={kind='Base.Sandbag',uses=3},
 ['extinguish-dirtbag-last']={kind='Base.Dirtbag',uses=1,last=true},
 ['extinguish-gravelbag-editor-off']={kind='Base.Gravelbag',uses=3,editor=false},
 ['extinguish-sack-stop']={kind='Base.Sandbag',uses=3,stop=true}}}
local J=require 'QueueHealthEvents'
local sessions={}
F.same=require('QueueFireExtinguisher').same
local function visit(container,fn)
 for i=0,container:getItems():size()-1 do local item=container:getItems():get(i);fn(item,container)
  if instanceof(item,'InventoryContainer')then visit(item:getItemContainer(),fn)end
 end
end
function F.find(root,id)
 local found;visit(root,function(item)if item:getID()==id then assert(not found,'duplicate exact resource');found=item end end);return found
end
function F.square(ids)return assert(getCell():getGridSquare(ids.x,ids.y,ids.z))end
function F.fire(ids)
 local rows={}
 for _,position in ipairs(ids.fires)do
  local sq=F.square(position);local n=0
  for i=0,sq:getObjects():size()-1 do local o=sq:getObjects():get(i)
   if instanceof(o,'IsoFire')and not o:isPermanent()then n=n+1 end
  end
  rows[#rows+1]={x=position.x,y=position.y,z=position.z,burning=sq:has(IsoFlagType.burning),objects=n}
 end
 return rows
end
function F.snapshot(p,ids)
 local root=p:getInventory();local rows,outputs={},{}
 if ids.destination and not F.find(root,ids.destination)or ids.choice and not F.find(root,ids.choice)then return{unreplicated=true}end
 for _,entry in ipairs(ids.resources)do local item=F.find(root,entry.id);local n=0
  visit(root,function(other)if other:getID()==entry.id then n=n+1 end end)
  local fc=item and item:getFluidContainer()
  rows[#rows+1]={id=entry.id,kind=entry.kind,count=n,root=item~=nil and item:getContainer()==root,
   condition=item and item:getCondition()or false,uses=item and instanceof(item,'DrainableComboItem')and item:getCurrentUses()or 0,
   amount=fc and fc:getAmount()or false,fluid=fc and fc:getPrimaryFluid()and fc:getPrimaryFluid():getFluidTypeString()or false}
  if ids.destination then rows[#rows].container=item and item:getContainer():getContainingItem()and item:getContainer():getContainingItem():getID()or false end
 end
 visit(root,function(item,container)
  if item:getFullType()=='Base.EmptySandbag'and not ids.existingOutputs[tostring(item:getID())]then
   outputs[#outputs+1]={id=item:getID(),kind=item:getFullType(),count=1,root=container==root,
    condition=item:getCondition(),empty=item:getItemContainer():getItems():isEmpty()}
  end
 end)
 table.sort(outputs,function(a,b)return a.id<b.id end)
 local book=root:getItemById(ids.book)
 local value={fire=F.fire(ids),resources=rows,outputs=outputs,primary=p:getPrimaryHandItem()and p:getPrimaryHandItem():getID()or false,
  secondary=p:getSecondaryHandItem()and p:getSecondaryHandItem():getID()or false,
  tailRead=book~=nil and book:getAlreadyReadPages()==book:getNumberOfPages()}
 if ids.wornSlot then
  local tool=F.find(root,ids.tool);local slot=tool and(ids.wornClass=='Clothing'and tool:getBodyLocation()or tool:canBeEquipped());local slotItem=slot and p:getWornItem(slot)
  local contents={}
  if tool and instanceof(tool,'InventoryContainer')then
   visit(tool:getItemContainer(),function(item,container)
    local count=0;visit(root,function(other)if other:getID()==item:getID()then count=count+1 end end)
    contents[#contents+1]={id=item:getID(),kind=item:getFullType(),condition=item:getCondition(),count=count,inside=container==tool:getItemContainer()}
   end)
   table.sort(contents,function(a,b)return a.id<b.id end)
  end
  value.worn={slot=ids.wornSlot,slotItem=slotItem and slotItem:getID()or false,
   worn=tool~=nil and p:getWornItems():contains(tool),class=tool and instanceof(tool,ids.wornClass)and ids.wornClass or false,contents=contents}
 end
 if ids.destination then
  local bag=assert(F.find(root,ids.destination));local dest=bag:getItemContainer();local slot=bag:canBeEquipped();local slotItem=p:getWornItem(slot)
  local contents={};visit(dest,function(item)contents[#contents+1]=item:getID()end);table.sort(contents)
  value.destination={id=bag:getID(),root=bag:getContainer()==root,worn=p:getWornItems():contains(bag),slot=tostring(slot),
   slotItem=slotItem and slotItem:getID()or false,contents=contents}
 end
 if ids.choice then
  local choice=assert(F.find(root,ids.choice));local slot=ids.choiceClass=='Clothing'and choice:getBodyLocation()or choice:canBeEquipped()
  local slotItem=p:getWornItem(slot)
  value.choice={slot=ids.choiceSlot,slotItem=slotItem and slotItem:getID()or false,worn=p:getWornItems():contains(choice),exclusive=ids.choiceExclusive}
 end
 return value
end
function F.initializeLoadout(p,ids)
 if ids.destination then
  local bag=assert(F.find(p:getInventory(),ids.destination));local slot=bag:canBeEquipped();p:setWornItem(slot,bag)
  if isClient()or isServer()then sendClothing(p,slot,bag)end
  if not isServer()then assert(getPlayerInventory(p:getPlayerNum())):refreshBackpacks()end
 end
 if not ids.wornSlot then return end
 local tool=assert(p:getInventory():getItemById(ids.tool))
 local slot=ids.wornClass=='Clothing'and tool:getBodyLocation()or tool:canBeEquipped()
 p:setWornItem(slot,tool)
 if isClient()then sendClothing(p,slot,tool)end
end
-- Frozen receipts retain the proved state; release only fixture-owned slots
-- after verification so later cases can reuse the same disposable actor.
function F.cleanupLoadout(p,ids)
 local root=p:getInventory();local owned={};local slots={}
 for _,role in ipairs({'tool','choice','destination'})do
  local item=ids[role]and F.find(root,ids[role])
  if item then
   owned[item]=true;local slot=instanceof(item,'Clothing')and item:getBodyLocation()or instanceof(item,'InventoryContainer')and item:canBeEquipped()
   if slot then slots[slot]=true end
  end
 end
 for slot in pairs(slots)do
  local worn=p:getWornItem(slot);assert(not worn or owned[worn],'fixture cleanup encountered a foreign worn item')
  if worn then p:setWornItem(slot,nil);if isClient()or isServer()then sendClothing(p,slot,nil)end end
 end
end
function F.prepare(p,case,target,proof,trial)
 assert(not isClient()and not sessions[p:getUsername()],'duplicate suppressant preparation')
 require 'FireFighting/FireFighting'
 local spec=assert(F.cases[case]);assert(trial==1)
 local origin=require('QueueFirePlacement').authority(p,case,trial,target,proof)
 p:setGodMod(true);p:setGhostMode(true)
 local ids={case=case,trial=trial,placement=origin,x=origin.x+1,y=origin.y,z=origin.z,
  editor=spec.editor~=false,actionType='ISPutOutFire',nativeDuration=50,resources={},fires={},existingOutputs={}}
 local root=p:getInventory()
 visit(root,function(item)if item:getFullType()=='Base.EmptySandbag'then ids.existingOutputs[tostring(item:getID())]=true end end)
 local function add(role,kind)
  local item=assert(root:AddItem(kind));ids[role]=item:getID()
  ids.resources[#ids.resources+1]={role=role,id=item:getID(),kind=kind,condition=item:getCondition(),initialUses=0}
  return item
 end
 local tool=add('tool',spec.kind)
 if spec.fluid then
  local fc=assert(tool:getFluidContainer(),'stock water container missing fluid component')
  fc:Empty();fc:addFluid(Fluid[spec.fluid],spec.amount)
  assert(not instanceof(tool,'DrainableComboItem')and tool:isWaterSource(),'ordinary fluid source differs')
 else assert(instanceof(tool,'DrainableComboItem'),'stock sack class differs');tool:setCurrentUses(spec.uses)end
 if spec.worn then
  assert(instanceof(tool,spec.class),'worn water class differs')
  local slot=spec.class=='Clothing'and tool:getBodyLocation()or tool:canBeEquipped()
  assert(tostring(slot)==spec.worn and not p:getWornItem(slot),'worn water slot differs or occupied')
  ids.wornSlot=spec.worn;ids.wornClass=spec.class
  if spec.contents then
   local content=assert(tool:getItemContainer():AddItem('Base.Eraser'))
   ids.content={id=content:getID(),kind=content:getFullType(),condition=content:getCondition(),count=1,inside=true}
  end
  F.initializeLoadout(p,ids)
 end
 ids.resources[1].initialUses=spec.uses or 0
 ids.usesPerSquare=spec.fluid and 10 or 1
 assert(ZomboidGlobals.fireFightingFluidContainerMillilitresPerUse==100,'stock water debit changed')
 assert(FireFighting.isExtinguisher(tool)and FireFighting.getExtinguisherUses(tool)==ids.usesPerSquare,'stock source is not selectable')
 ids.replaceOnDeplete=not spec.fluid and tool:getReplaceOnDepleteFullType()or false
 assert(ids.replaceOnDeplete==(not spec.fluid and 'Base.EmptySandbag'or false),'stock replacement differs')
 local primary=add('oldPrimary','Base.Pen');local secondary=add('oldSecondary','Base.Pencil');local book=add('book','Base.BookCarpentry1')
 if spec.laterPrimary then add('replacement','Base.Eraser')end
 if spec.laterTransfer then
  local bag=add('destination','Base.Bag_DuffelBag');assert(instanceof(bag,'InventoryContainer')and tostring(bag:canBeEquipped())=='base:back')
  assert(not p:getWornItem(bag:canBeEquipped()),'destination worn slot occupied');F.initializeLoadout(p,ids)
  local dest=bag:getItemContainer();assert(dest:getItems():isEmpty()and dest:isItemAllowed(tool)and dest:hasRoomFor(p,tool),'destination lacks verified capacity')
 end
 if spec.laterWear then
  local choice=add('choice',spec.laterWear);assert(instanceof(choice,spec.choiceClass),'later worn class differs')
  local slot=spec.choiceClass=='Clothing'and choice:getBodyLocation()or choice:canBeEquipped();assert(tostring(slot)==spec.choiceSlot,'later worn slot differs')
  local toolSlot=spec.class=='Clothing'and tool:getBodyLocation()or tool:canBeEquipped()
  local exclusive=p:getBodyLocationGroup():isExclusive(toolSlot,slot)
  assert(spec.exclusive and slot~=toolSlot and exclusive or not spec.exclusive and slot==toolSlot,'later wear does not claim exact same/exclusive slot')
  assert(not p:getWornItem(slot)or p:getWornItem(slot)==tool,'later wear target occupied')
  ids.choiceClass=spec.choiceClass;ids.choiceSlot=spec.choiceSlot;ids.choiceExclusive=spec.exclusive==true
 end
 p:setPrimaryHandItem(spec.active and tool or primary);p:setSecondaryHandItem(secondary)
 book:setAlreadyReadPages(book:getNumberOfPages()-1);p:setAlreadyReadPages(book:getFullType(),book:getNumberOfPages()-1)
 for index=1,spec.fires or 1 do
  local position={x=ids.x,y=ids.y+index-1,z=ids.z};local sq=F.square(position)
  assert(not sq:has(IsoFlagType.burning),'suppressant square already burns')
  local life=isServer()and 3000 or 100000
  IsoFireManager.StartFire(getCell(),sq,true,100000,life)
  local fire
  for i=0,sq:getObjects():size()-1 do local o=sq:getObjects():get(i)
   if instanceof(o,'IsoFire')and not o:isPermanent()then assert(not fire,'duplicate fixture fire');fire=o end
  end
  assert(fire and sq:has(IsoFlagType.burning),'real native fire creation failed')
  fire:setSpreadDelay(100000);fire:setLife(life);position.objectIndex=fire:getObjectIndex();ids.fires[#ids.fires+1]=position
 end
 ids.baseline=F.snapshot(p,ids)
 if isServer()then for _,entry in ipairs(ids.resources)do sendAddItemToContainer(root,assert(root:getItemById(entry.id)))end end
 if isServer()and ids.wornSlot then sendClothing(p,spec.class=='Clothing'and tool:getBodyLocation()or tool:canBeEquipped(),tool)end
 sessions[p:getUsername()]={ids=ids,player=p}
 print('[FIRE_TEST] PREPARED '..J.encode(ids));return ids
end
function F.verify(p,case)
 local s=assert(sessions[p:getUsername()]);local ids=s.ids;assert(ids.case==case)
 local spec=F.cases[case];local value=F.snapshot(p,ids);local spent=not spec.stop
 for _,fire in ipairs(value.fire)do
  if fire.burning~=(spec.stop==true)or fire.objects~=(spec.stop and 1 or 0)then return nil,'suppressant authoritative fire differs'end
 end
 for i,entry in ipairs(ids.resources)do local row=value.resources[i];local tool=entry.role=='tool';local depleted=tool and spec.last and spent
  if depleted then
   if row.count~=0 or row.root or row.condition~=false or row.uses~=0 or row.amount~=false or row.fluid~=false then return nil,'depleted sack remains'end
  elseif row.count~=1 or row.root~=(not(tool and spec.laterTransfer))or row.condition~=entry.condition
   or row.uses~=(tool and not spec.fluid and(entry.initialUses-(spent and 1 or 0))or 0)then return nil,'exact suppressant resource state differs '..entry.role end
  if ids.destination and row.container~=(tool and ids.destination or false)then return nil,'exact suppressant resource container differs'end
  if tool and spec.fluid then
   local wanted=spent and(spec.remaining or spec.amount-(spec.fires or 1))or spec.amount
   if type(row.amount)~='number'or math.abs(row.amount-wanted)>0.00001
    or(wanted>0 and row.fluid~=spec.fluid)or(wanted==0 and row.fluid~=false and row.fluid~=spec.fluid)then return nil,'exact stock fluid debit differs'end
  end
 end
 if spec.last and spent then
  local output=value.outputs[1]
  if #value.outputs~=1 or output.kind~='Base.EmptySandbag'or output.id==ids.tool or not output.root
   or output.condition~=1 or not output.empty then return nil,'exact stock empty sack output differs'end
 elseif #value.outputs~=0 then return nil,'unexpected empty sack output'end
 local primary=spec.laterPrimary and ids.replacement or(spec.stop or spec.active)and ids.tool or ids.oldPrimary
 if spec.laterTransfer then primary=false end
 if value.primary~=primary or value.secondary~=ids.oldSecondary or value.tailRead~=(not spec.stop)then return nil,'suppressant grip/reader authority differs'end
 if spec.worn then
  local wanted={slot=spec.worn,slotItem=spec.laterWear and not spec.exclusive and ids.choice or not(spec.stop or spec.laterTransfer or spec.laterWear)and ids.tool or false,worn=not(spec.stop or spec.laterTransfer or spec.laterWear),class=spec.class,contents=spec.contents and{ids.content}or{}}
  if not F.same(value.worn,wanted)then return nil,'exact suppressant worn slot/contents differ'end
 end
 if spec.laterTransfer and not F.same(value.destination,{id=ids.destination,root=true,worn=true,slot='base:back',slotItem=ids.destination,contents={ids.tool}})then return nil,'exact carried destination/tool ownership differs'end
 if spec.laterWear and not F.same(value.choice,{slot=ids.choiceSlot,slotItem=ids.choice,worn=true,exclusive=ids.choiceExclusive})then return nil,'exact later manual worn choice differs'end
 local result={case=case,trial=1,before=ids.baseline,after=value,authority=not isClient()}
 print('[FIRE_TEST] AUTHORITY '..J.encode(result));sessions[p:getUsername()]=nil
 F.cleanupLoadout(p,ids)
 if spec.stop then for _,position in ipairs(ids.fires)do if isServer()then stopFire(F.square(position))else F.square(position):stopFire()end end end
 return result
end
return F
