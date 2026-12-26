-- Native rod metadata and exact paid inventory receipts, observed on both processes.
local Base=require 'QueueRestorationInventory'
local F={}
local function hotbarCase(case)return case=='fishing-line-hotbar'end
local function lineCase(case)return case=='fishing-line'or hotbarCase(case)end
local function cancel(case)return case=='fishing-cancel'or case=='fishing-force-reequip'end
local types={['Base.FishingRod']=true,['Base.DogfoodOpen']=true,['Base.MinnowLure']=true,['Base.FishingHook']=true,
 ['Base.Paperclip']=true,['Base.Twine']=true,['Base.FishingLine']=true,['Base.Book']=true,['Base.Pencil']=true,['Base.WaterBottle']=true}
function F.hotbar(player,rod,spec)
 local items=player:getAttachedItems();local count=0
 for i=0,items:size()-1 do
  local entry=items:get(i)
  if entry:getItem()==rod or tostring(entry:getLocation())==spec.model then count=count+1 end
 end
 return {slotIndex=rod:getAttachedSlot(),slotType=rod:getAttachedSlotType()or false,model=rod:getAttachedToModel()or false,
  attached=player:getAttachedItem(spec.model)==rod,attachedCount=count}
end
function F.snapshot(s)
 local p,ids=s.player,s.ids;local inv=p:getInventory()
 local bag,other=Base.find(p,ids.bagId),Base.find(p,ids.otherBagId)
 local rod=Base.find(p,ids.rodId)
 if not bag or not other or not rod then return end
 local rows={}
 local function scan(container)
  local items=container:getItems()
  for i=0,items:size()-1 do local item=items:get(i)
   if types[item:getFullType()]then
    local r={id=item:getID(),type=item:getFullType(),favorite=item:isFavorite(),count=item:getCount(),
     container=container==inv and 'root' or container==bag:getItemContainer()and'bag'or container==other:getItemContainer()and'other'or'foreign'}
    if instanceof(item,'Food')then r.hunger=item:getHungChange()end
    if instanceof(item,'DrainableComboItem')then r.delta=item:getCurrentUsesFloat();r.uses=item:getCurrentUses();r.useDelta=item:getUseDelta()end
    local fluid=item:getFluidContainer();if fluid then r.amount=fluid:getAmount()end
    rows[#rows+1]=r
   end
   if instanceof(item,'InventoryContainer')then scan(item:getItemContainer())end
  end
 end
 scan(inv);table.sort(rows,function(a,b)return a.id<b.id end)
 local md=rod:getModData()
 return{case=ids.case,bagId=ids.bagId,otherBagId=ids.otherBagId,worn=p:getWornItems():contains(bag),otherWorn=p:getWornItems():contains(other),
  primary=p:getPrimaryHandItem()and p:getPrimaryHandItem():getID()or false,
  secondary=p:getSecondaryHandItem()and p:getSecondaryHandItem():getID()or false,
  lure=md.fishing_Lure or false,hook=md.fishing_HookType or false,line=md.fishing_LineType or false,
  lineCondition=md.fishing_LineCondition or false,items=rows,hotbar=ids.hotbar and F.hotbar(p,rod,ids.hotbar)or nil}
end
function F.prepare(p,case,at,proof)
 assert(not isClient()and not p:getPrimaryHandItem()and not p:getSecondaryHandItem(),'fishing seed requires authority and empty hands')
 local inv=p:getInventory();local other=assert(inv:AddItem('Base.Bag_FannyPackFront'));local bag=assert(inv:AddItem(hotbarCase(case)and'Base.Bag_NormalHikingBag'or'Base.Bag_Military'))
 assert(not p:getWornItem(bag:canBeEquipped())and not p:getWornItem(other:canBeEquipped()),'fishing bag slots occupied')
 local ids={case=case,placement=at,placementProof=proof,bagId=bag:getID(),otherBagId=other:getID(),owned={}}
 local function add(key,kind,container)
  local item=assert(container:AddItem(kind));item:setFavorite(true);ids[key]=item:getID();ids.owned[tostring(item:getID())]=true;return item
 end
 bag:getItemContainer():setExplored(true);other:getItemContainer():setExplored(true)
 local rod=add('rodId','Base.FishingRod',hotbarCase(case)and inv or bag:getItemContainer());local md=rod:getModData()
 md.fishing_Lure=case=='fishing-remove'and'Base.MinnowLure'or nil
 md.fishing_HookType='Base.Paperclip';md.fishing_LineType='Base.Twine';md.fishing_LineCondition=.5
 local kind=case=='fishing-food'and'Base.DogfoodOpen'or (lineCase(case)or cancel(case))and'Base.FishingLine'or case=='fishing-hook'and'Base.FishingHook'or'Base.MinnowLure'
 if case~='fishing-remove'then
  local input=add('inputId',kind,other:getItemContainer());if (lineCase(case)or cancel(case))then input:setUsedDelta(1)elseif case=='fishing-food'then input:setHungChange(-.2)end
 end
 add('decoyId',kind,bag:getItemContainer())
 local primary=add('primaryId','Base.Book',inv);local secondary=add('secondaryId','Base.Pencil',inv)
 local tail=add('tailId','Base.WaterBottle',inv);tail:getFluidContainer():Empty();tail:getFluidContainer():addFluid(Fluid.Water,1)
 p:setWornItem(bag:canBeEquipped(),bag);p:setWornItem(other:canBeEquipped(),other)
 p:setPrimaryHandItem(primary);p:setSecondaryHandItem(secondary)
 if hotbarCase(case)then
  local spec={slotIndex=1,slotType='Back',model='Shovel Back with Bag'}
  assert(rod:getAttachmentType()=='Shovel'and bag:getAttachmentReplacement()=='Bag','native fishing Back/Shovel shape differs')
  assert(F.hotbar(p,rod,spec).attachedCount==0,'native fishing Back model occupied')
  local items=inv:getItems()
  for i=0,items:size()-1 do assert(items:get(i):getAttachedSlot()~=spec.slotIndex,'native fishing Back slot occupied')end
  p:setAttachedItem(spec.model,rod)
  rod:setAttachedSlot(spec.slotIndex);rod:setAttachedSlotType(spec.slotType);rod:setAttachedToModel(spec.model)
  ids.hotbar=spec
 end
 if isServer()then
  local items=inv:getItems();for i=0,items:size()-1 do local item=items:get(i)
   if item==bag or item==other or ids.owned[tostring(item:getID())]then sendAddItemToContainer(inv,item)end
  end
  sendClothing(p,bag:canBeEquipped(),bag);sendClothing(p,other:canBeEquipped(),other);sendEquip(p)
 end
 local s={player=p,ids=ids};ids.baseline=assert(F.snapshot(s));return s
end
function F.resolve(p,ids)
 local s={player=p,ids=ids};local r=F.snapshot(s)
 if r and ids.hotbar and isClient()and not Base.same(r.hotbar,ids.baseline.hotbar)then
  local initial,spec=r.hotbar,ids.hotbar
  r.hotbar=ids.baseline.hotbar
  if not Base.same(r,ids.baseline)then return end
  assert(initial.attachedCount==0 and not p:hasTimedActions(),'fishing hotbar replica setup is not vacant and idle')
  local rod=assert(p:getInventory():getItemById(ids.rodId))
  local bar=assert(getPlayerHotbar(p:getPlayerNum()))
  bar:refresh();bar:reloadIcons()
  local slot=assert(bar.availableSlot[spec.slotIndex])
  local occupant=bar.attachedItems[spec.slotIndex]
  assert(slot.slotType==spec.slotType and slot.def.attachments.Shovel=='Shovel Back'
   and bar.replacements and bar.replacements.Shovel==spec.model and (not occupant or occupant==rod),
   'native replica fishing Back/Shovel definition differs')
  -- The server's attachment packet skips the local player. Seed its exact
  -- inventory replica through the native setup path before either menu call.
  bar:attachItem(rod,slot.def.attachments.Shovel,spec.slotIndex,slot.def,false)
  r=F.snapshot(s)
 end
 if r and Base.same(r,ids.baseline)then return s end
end
function F.verify(s)
 local r=F.snapshot(s);if not r then return end
 local ids=s.ids;local before=ids.baseline
 local primary,secondary=ids.primaryId,ids.secondaryId
 if cancel(ids.case)then primary,secondary=ids.rodId,ids.inputId end
 if ids.hotbar then primary=ids.rodId end
 if not r.worn or not r.otherWorn or r.primary~=primary or r.secondary~=secondary then return end
 if ids.hotbar then
  local spec,attachment=ids.hotbar,r.hotbar
  if attachment.slotIndex~=spec.slotIndex or attachment.slotType~=spec.slotType or attachment.model~=spec.model
    or attachment.attached or attachment.attachedCount~=0 then return end
 end
 if cancel(ids.case)then
  local expected={};for key,value in pairs(before)do expected[key]=value end
  expected.primary,expected.secondary=primary,secondary;expected.items={}
  for _,item in ipairs(before.items)do
   local row={};for key,value in pairs(item)do row[key]=value end
   if row.id==ids.rodId or row.id==ids.inputId then row.container='root'end
   expected.items[#expected.items+1]=row
  end
  if not Base.same(r,expected)then return end
  r.authority=not isClient();s.final=r;s.verified=true;return r
 end
 local initial,after={},{};for _,v in ipairs(before.items)do initial[v.id]=v end;for _,v in ipairs(r.items)do after[v.id]=v end
 local consumed=ids.case=='fishing-attach'or ids.case=='fishing-hook'
 for id,item in pairs(initial)do
  if id==ids.tailId then if not after[id]or after[id].amount~=0 then return end
  elseif id==ids.inputId then
   if consumed then if after[id]then return end
   else local expected={};for k,v in pairs(item)do expected[k]=v end;if ids.case=='fishing-food'then expected.hunger=after[id]and after[id].hunger
     if not expected.hunger or math.abs(expected.hunger-(item.hunger+.05))>.000001 then return end
    else
     -- B42 stores discrete uses: setUsedDelta rounds the requested fraction.
     expected.uses=math.floor(math.max(0,item.delta-.125)/item.useDelta+.5)
     expected.delta=after[id]and after[id].delta
     if not expected.delta or expected.uses>=item.uses or expected.uses<=0
      or math.abs(expected.delta-expected.uses*item.useDelta)>.000001 then return end
    end
    if not Base.same(expected,after[id])then return end
   end
  elseif not Base.same(item,after[id])then return end
 end
 local added={};for id,item in pairs(after)do if not initial[id]then added[#added+1]=item end end
 if ids.case=='fishing-remove'then
  if r.lure or #added~=1 or added[1].type~='Base.MinnowLure'or added[1].container~='root'or added[1].count~=1 then return end
 elseif #added~=0 then return end
 if(ids.case=='fishing-attach'or ids.case=='fishing-food')and r.lure~=(ids.case=='fishing-food'and'Base.DogfoodOpen'or'Base.MinnowLure')then return end
 if ids.case=='fishing-hook'and r.hook~='Base.FishingHook'then return end
 if lineCase(ids.case)and(r.line~='Base.FishingLine'or r.lineCondition~=1)then return end
 if ids.case~='fishing-hook'and r.hook~=before.hook then return end
 if not lineCase(ids.case)and(r.line~=before.line or r.lineCondition~=before.lineCondition)then return end
 if (ids.case=='fishing-hook'or lineCase(ids.case))and r.lure~=before.lure then return end
 r.authority=not isClient();s.final=r;s.verified=true;return r
end
function F.dispose(s)
 assert(s.verified,'unverified fishing cleanup');local p,ids=s.player,s.ids;local inv=p:getInventory()
 assert((p:getPrimaryHandItem()and p:getPrimaryHandItem():getID()or false)==s.final.primary and(p:getSecondaryHandItem()and p:getSecondaryHandItem():getID()or false)==s.final.secondary,'fishing final hand identity differs')
 p:setPrimaryHandItem(nil);p:setSecondaryHandItem(nil)
 if ids.hotbar then
  local rod=assert(inv:getItemById(ids.rodId))
  rod:setAttachedSlot(-1);rod:setAttachedSlotType(nil);rod:setAttachedToModel(nil)
 end
 for _,id in ipairs({ids.bagId,ids.otherBagId})do local bag=assert(Base.find(p,id));p:removeWornItem(bag,false)
  if isServer()then sendClothing(p,bag:canBeEquipped(),nil)end
 end
 local remove={}
 for _,row in ipairs(s.final.items)do local item=assert(Base.find(p,row.id))
  if item:getContainer()==inv then assert(ids.owned[tostring(row.id)]or ids.case=='fishing-remove'and row.type=='Base.MinnowLure','foreign fishing cleanup');remove[#remove+1]=item end
 end
 remove[#remove+1]=assert(Base.find(p,ids.bagId));remove[#remove+1]=assert(Base.find(p,ids.otherBagId))
 for _,item in ipairs(remove)do inv:Remove(item);if isServer()then sendRemoveItemFromContainer(inv,item)end end
 if isServer()then sendEquip(p)end
end
return F
