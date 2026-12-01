-- Exact native attachment identity and borrowed gear, shared by client and authority.
local Base=require 'QueueMedicalMusicRestoration'
local P=require 'QueueEnergyPlacement'
local F={}
local types={['Base.HuntingRifle']=true,['Base.x2Scope']=true,['Base.Screwdriver']=true,
 ['Base.Book']=true,['Base.Pencil']=true,['Base.WaterBottle']=true}
local function itemRow(item)
 return{id=item:getID(),type=item:getFullType(),favorite=item:isFavorite(),condition=item:getCondition()}
end
function F.snapshot(s)
 local p,ids=s.player,s.ids;local inv=p:getInventory()
 local bag,other=Base.find(p,ids.bagId),Base.find(p,ids.otherBagId)
 local gun=inv:getItemWithIDRecursiv(ids.gunId)
 if not bag or not other or not gun then return end
 local rows={}
 local function scan(container)
  local items=container:getItems()
  for i=0,items:size()-1 do local item=items:get(i)
   if types[item:getFullType()]then
    local row=itemRow(item)
    row.container=container==inv and'root'or container==bag:getItemContainer()and'bag'or container==other:getItemContainer()and'other'or'foreign'
    local fluid=item:getFluidContainer();if fluid then row.amount=fluid:getAmount()end
    rows[#rows+1]=row
   end
   if instanceof(item,'InventoryContainer')then scan(item:getItemContainer())end
  end
 end
 scan(inv);table.sort(rows,function(a,b)return a.id<b.id end)
 local attached=gun:getWeaponPart(ids.partType)
 return{case=ids.case,bagId=ids.bagId,otherBagId=ids.otherBagId,worn=p:getWornItems():contains(bag),otherWorn=p:getWornItems():contains(other),
  primary=p:getPrimaryHandItem()and p:getPrimaryHandItem():getID()or false,
  secondary=p:getSecondaryHandItem()and p:getSecondaryHandItem():getID()or false,
  attachment=attached and itemRow(attached)or false,
  ammunition={count=gun:getCurrentAmmoCount(),roundChambered=gun:isRoundChambered(),spentRoundChambered=gun:isSpentRoundChambered(),
   spentRoundCount=gun:getSpentRoundCount(),containsClip=gun:isContainsClip(),jammed=gun:isJammed()},items=rows}
end
function F.prepare(p,case,at,proof)
 assert(not isClient()and P.atCentered(p,at)and not p:getPrimaryHandItem()and not p:getSecondaryHandItem(),'upgrade seed authority, placement or hands differ')
 local inv=p:getInventory();local bag=assert(inv:AddItem('Base.Bag_Military'));local other=assert(inv:AddItem('Base.Bag_FannyPackFront'))
 assert(not p:getWornItem(bag:canBeEquipped())and not p:getWornItem(other:canBeEquipped()),'upgrade bag slots occupied')
 bag:getItemContainer():setExplored(true);other:getItemContainer():setExplored(true)
 local ids={case=case,placement=P.target(at),placementProof=proof,bagId=bag:getID(),otherBagId=other:getID(),owned={}}
 local function add(key,kind,container)
  local item=assert(container:AddItem(kind));item:setFavorite(true);ids[key]=item:getID();ids.owned[tostring(item:getID())]=true;return item
 end
 local gun=add('gunId','Base.HuntingRifle',bag:getItemContainer())
 add('toolId','Base.Screwdriver',other:getItemContainer())
 local part=add('partId','Base.x2Scope',inv);ids.partType=part:getPartType();ids.part=itemRow(part)
 if case=='upgrade-remove'then
  gun:attachWeaponPart(p,part);inv:Remove(part)
  assert(gun:getWeaponPart(ids.partType)==part,'upgrade native seed attachment identity differs')
 else assert(case=='upgrade-install','unsupported upgrade case')end
 local primary=add('primaryId','Base.Book',inv);local secondary=add('secondaryId','Base.Pencil',inv)
 local tail=add('tailId','Base.WaterBottle',inv);tail:getFluidContainer():Empty();tail:getFluidContainer():addFluid(Fluid.Water,1)
 p:setWornItem(bag:canBeEquipped(),bag);p:setWornItem(other:canBeEquipped(),other)
 p:setPrimaryHandItem(primary);p:setSecondaryHandItem(secondary)
 assert(part:canAttach(p,gun)or case=='upgrade-remove'and part:canDetach(p,gun),'upgrade seed lacks native screwdriver eligibility')
 if isServer()then
  local items=inv:getItems();for i=0,items:size()-1 do local item=items:get(i)
   if item==bag or item==other or ids.owned[tostring(item:getID())]then sendAddItemToContainer(inv,item)end
  end
  sendClothing(p,bag:canBeEquipped(),bag);sendClothing(p,other:canBeEquipped(),other);sendEquip(p)
 end
 local s={player=p,ids=ids};ids.baseline=assert(F.snapshot(s));return s
end
function F.resolve(p,ids)
 local s={player=p,ids=ids};local row=F.snapshot(s)
 if row and Base.same(row,ids.baseline)then return s end
end
function F.verify(s)
 local row=F.snapshot(s);if not row then return end
 local ids=s.ids;local expected={};for key,value in pairs(ids.baseline)do expected[key]=value end
 expected.items={}
 for _,item in ipairs(ids.baseline.items)do
  if not(ids.case=='upgrade-install'and item.id==ids.partId)then
   local copy={};for key,value in pairs(item)do copy[key]=value end
   if item.id==ids.tailId then copy.amount=0 end
   expected.items[#expected.items+1]=copy
  end
 end
 if ids.case=='upgrade-install'then expected.attachment=ids.part
 else
  expected.attachment=false;local part={};for key,value in pairs(ids.part)do part[key]=value end;part.container='root'
  expected.items[#expected.items+1]=part;table.sort(expected.items,function(a,b)return a.id<b.id end)
 end
 if not Base.same(row,expected)then return end
 row.authority=not isClient();s.verified=true;s.final=row;return row
end
function F.dispose(s)
 assert(s.verified,'unverified upgrade cleanup');local p,ids=s.player,s.ids;local inv=p:getInventory()
 assert(p:getPrimaryHandItem()and p:getPrimaryHandItem():getID()==ids.primaryId and p:getSecondaryHandItem()and p:getSecondaryHandItem():getID()==ids.secondaryId,'upgrade final hand identity differs')
 p:setPrimaryHandItem(nil);p:setSecondaryHandItem(nil)
 local remove={}
 for _,row in ipairs(s.final.items)do
  assert(ids.owned[tostring(row.id)],'foreign upgrade cleanup')
  local item=assert(inv:getItemWithIDRecursiv(row.id));if item:getContainer()==inv then remove[#remove+1]=item end
 end
 for _,id in ipairs({ids.bagId,ids.otherBagId})do
  local bag=assert(Base.find(p,id));p:removeWornItem(bag,false)
  if isServer()then sendClothing(p,bag:canBeEquipped(),nil)end
  remove[#remove+1]=bag
 end
 for _,item in ipairs(remove)do inv:Remove(item);if isServer()then sendRemoveItemFromContainer(inv,item)end end
 if isServer()then sendEquip(p)end
end
return F
