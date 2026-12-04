-- Stock movable lamp maintenance. Setup is disposable; all effects use native menus.
local F={cases={['lamp-modify']={},['lamp-modify-editor-off']={editor=false},
 ['lamp-modify-stop']={stop=true},['lamp-battery-control']={battery=true}}}
local J=require 'QueueHealthEvents'
local sessions={}
F.same=require('QueueFireExtinguisher').same
local function count(container,id)
 local n=0;for i=0,container:getItems():size()-1 do local item=container:getItems():get(i)
  if item:getID()==id then n=n+1 end
  if instanceof(item,'InventoryContainer')then n=n+count(item:getItemContainer(),id)end
 end;return n
end
function F.lamp(ids)
 local sq=getCell():getGridSquare(ids.x,ids.y,ids.z);if not sq then return end
 for i=0,sq:getSpecialObjects():size()-1 do local o=sq:getSpecialObjects():get(i)
  if o:getObjectIndex()==ids.objectIndex and instanceof(o,'IsoLightSwitch')
   and o:getSprite():getName()==ids.sprite then return o end
 end
end
local function location(item,root,bag)
 return not item and'absent'or item:getContainer()==root and'root'or
  bag and item:getContainer()==bag:getItemContainer()and'bag'or'other'
end
function F.snapshot(p,ids)
 local root=p:getInventory();local bag=root:getItemById(ids.bag);local lamp=F.lamp(ids)
 if not bag or not lamp then return end
 local rows={}
 for _,entry in ipairs(ids.resources)do local item=root:getItemById(entry.id)
  rows[#rows+1]={id=entry.id,kind=entry.kind,count=count(root,entry.id),location=location(item,root,bag),
   condition=item and item:getCondition()or false,uses=item and instanceof(item,'DrainableComboItem')and item:getCurrentUses()or 0}
 end
 local outputs={}
 if F.cases[ids.case].battery then
  for i=0,root:getItems():size()-1 do local item=root:getItems():get(i)
   if item:getFullType()=='Base.Battery'and item:getID()~=ids.battery then
    outputs[#outputs+1]={id=item:getID(),kind=item:getFullType(),uses=item:getCurrentUses(),condition=item:getCondition()}
   end
  end
 end
 local book=root:getItemById(ids.book)
 return{lamp={objectIndex=lamp:getObjectIndex(),sprite=lamp:getSprite():getName(),canModify=lamp:getCanBeModified(),
   useBattery=lamp:getUseBattery(),hasBattery=lamp:getHasBattery(),power=lamp:getPower(),bulb=lamp:getBulbItem()},
  resources=rows,outputs=outputs,bagWorn=p:getWornItems():contains(bag),
  primary=p:getPrimaryHandItem()and p:getPrimaryHandItem():getID()or false,
  secondary=p:getSecondaryHandItem()and p:getSecondaryHandItem():getID()or false,
  tailRead=book~=nil and book:getAlreadyReadPages()==book:getNumberOfPages()}
end
function F.initializeLoadout(p,ids)
 local root=p:getInventory();local bag=assert(root:getItemById(ids.bag));p:setWornItem(bag:canBeEquipped(),bag)
 p:setPrimaryHandItem(assert(root:getItemById(ids.oldPrimary)));p:setSecondaryHandItem(assert(root:getItemById(ids.oldSecondary)))
 local book=assert(root:getItemById(ids.book));book:setAlreadyReadPages(book:getNumberOfPages()-1)
 p:setAlreadyReadPages(book:getFullType(),book:getNumberOfPages()-1)
 p:setPerkLevelDebug(Perks.Electricity,5);p:getXp():setXPToLevel(Perks.Electricity,5)
 if isClient()then sendClothing(p,bag:canBeEquipped(),bag);sendEquip(p)end
end
local function dispose(s)
 assert(s.verified,'unverified lamp cleanup');local p,ids=s.player,s.ids
 assert(F.same(F.snapshot(p,ids),s.final),'lamp changed after authority verification')
 local root=p:getInventory();local bag=assert(root:getItemById(ids.bag))
 p:setPrimaryHandItem(nil);p:setSecondaryHandItem(nil);p:removeWornItem(bag,false)
 local owned={};for _,entry in ipairs(ids.resources)do owned[entry.id]=true end
 for _,entry in ipairs(s.final.outputs)do owned[entry.id]=true end
 for id in pairs(owned)do if id~=ids.bag then local item=root:getItemById(id)
  if item then local container=item:getContainer();container:Remove(item);if isServer()then sendRemoveItemFromContainer(container,item)end end
 end end
 assert(bag:getItemContainer():getItems():size()==0,'foreign lamp bag contents')
 root:Remove(bag);if isServer()then sendClothing(p,bag:canBeEquipped(),nil);sendRemoveItemFromContainer(root,bag);sendEquip(p)end
 assert(s.lamp==F.lamp(ids)and s.lamp:getModData().QueueLampOwner==p:getUsername(),'foreign lamp cleanup')
 s.lamp:getSquare():transmitRemoveItemFromSquare(s.lamp)
end
function F.prepare(p,case,target,proof,trial)
 assert(not isClient());local previous=sessions[p:getUsername()]
 if previous then dispose(previous);sessions[p:getUsername()]=nil end
 local spec=assert(F.cases[case]);assert(trial==1)
 local origin=require('QueueFirePlacement').authority(p,case,trial,target,proof)
 p:setGodMod(true);p:setGhostMode(true)
 local ids={case=case,trial=1,placement=origin,x=origin.x+1,y=origin.y,z=origin.z,
  editor=spec.editor~=false,actionType='ISLightActions',nativeDuration=spec.battery and 60 or 300,
  sprite='lighting_indoor_01_8',resources={}}
 -- Base.Mov_Lamp1 declares this sprite; use the exact stock Moveables constructor.
 local sq=assert(getCell():getGridSquare(ids.x,ids.y,ids.z));local sprite=assert(getSprite(ids.sprite))
 local lamp=IsoLightSwitch.new(getCell(),sq,sprite,sq:getRoomID());lamp:addLightSourceFromSprite()
 assert(lamp:getCanBeModified()and lamp:hasLightBulb(),'stock movable lamp lacks native light source')
 lamp:setActivated(false);if spec.battery then lamp:setUseBatteryDirect(true)end
 sq:AddSpecialObject(lamp);lamp:getModData().QueueLampOwner=p:getUsername();ids.objectIndex=lamp:getObjectIndex()
 assert(lamp:getUseBattery()==(spec.battery==true)and not lamp:getHasBattery(),'stock lamp initial battery differs')
 local root=p:getInventory()
 local function add(role,kind,container)
  local item=assert((container or root):AddItem(kind));ids[role]=item:getID()
  ids.resources[#ids.resources+1]={role=role,id=item:getID(),kind=kind,condition=item:getCondition(),initialUses=0}
  return item
 end
 local bag=add('bag','Base.Bag_Schoolbag');bag:getItemContainer():setExplored(true)
 if spec.battery then
  assert(not root:containsTypeRecurse('Battery'),'foreign carried battery would obscure native output')
  local battery=add('battery','Base.Battery',bag:getItemContainer());battery:setCurrentUses(4)
  ids.resources[#ids.resources].initialUses=battery:getCurrentUses();ids.installedPower=battery:getCurrentUsesFloat()
  ids.batteryMaxUses=battery:getMaxUses()
 else
  local driver=add('driver','Base.Screwdriver',bag:getItemContainer());local scrap=add('scrap','Base.ElectronicsScrap',bag:getItemContainer())
  assert(root:getFirstTagEvalRecurse(ItemTag.SCREWDRIVER,function(item)return not item:isBroken()end)==driver
   and root:getFirstTypeRecurse('ElectronicsScrap')==scrap,'native menu would choose foreign lamp inputs')
 end
 add('oldPrimary','Base.Pen');add('oldSecondary','Base.Pencil');add('book','Base.BookCarpentry1')
 F.initializeLoadout(p,ids);ids.baseline=assert(F.snapshot(p,ids))
 if isServer()then
  lamp:transmitCompleteItemToClients();sendAddItemToContainer(root,bag)
  for _,entry in ipairs(ids.resources)do local item=assert(root:getItemById(entry.id))
   if item~=bag and item:getContainer()==root then sendAddItemToContainer(root,item)end
  end
  sendClothing(p,bag:canBeEquipped(),bag);sendEquip(p)
 end
 sessions[p:getUsername()]={ids=ids,player=p,lamp=lamp}
 print('[FIRE_TEST] PREPARED '..J.encode(ids));return ids
end
function F.expected(ids,stage)
 local spec=F.cases[ids.case];local baseline=ids.baseline
 local value={};for k,v in pairs(baseline)do value[k]=v end
 value.lamp={};for k,v in pairs(baseline.lamp)do value.lamp[k]=v end
 value.resources={};for n,entry in ipairs(baseline.resources)do
  local row={};for k,v in pairs(entry)do row[k]=v end;value.resources[n]=row
  local role=ids.resources[n].role
  if not spec.battery and stage~='before'then
   if role=='scrap'and not spec.stop then row.count=0;row.location='absent';row.condition=false
   elseif(role=='driver'or role=='scrap')and spec.stop then row.location='root'end
  elseif spec.battery and stage~='before'and role=='battery'then row.count=0;row.location='absent';row.condition=false;row.uses=0 end
 end
 if stage~='before'then
  if not spec.battery then value.lamp.useBattery=not spec.stop end
  value.primary=spec.stop and ids.driver or ids.oldPrimary
  value.secondary=spec.stop and ids.scrap or ids.oldSecondary
  value.tailRead=stage=='after'and not spec.stop
 end
 return value
end
function F.verify(p,case)
 local s=assert(sessions[p:getUsername()]);assert(s.ids.case==case and not s.verified)
 local value=F.snapshot(p,s.ids);local expected=F.expected(s.ids,'after')
 if F.cases[case].battery then
  local outputs=value and value.outputs
  -- IsoLightSwitch creates a new battery and truncates its scaled power to whole uses.
  local uses=math.floor(s.ids.batteryMaxUses*s.ids.installedPower)
  if not outputs or #outputs~=1 or outputs[1].id==s.ids.battery
   or outputs[1].uses~=uses or outputs[1].kind~='Base.Battery'then return nil,'native battery output differs'end
  expected.outputs=outputs
 end
 if not F.same(value,expected)then return nil,'lamp authority effect/resources/grip/reader differs '..J.encode(value)end
 s.verified=true;s.final=value
 local result={case=case,trial=1,before=s.ids.baseline,after=value,authority=not isClient()}
 print('[FIRE_TEST] AUTHORITY '..J.encode(result));return result
end
return F
