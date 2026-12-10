-- Exact native attachment identity and borrowed gear, shared by client and authority.
local Base=require 'QueueMedicalMusicRestoration'
local P=require 'QueueEnergyPlacement'
local F={}
function F.install(case)return case:match('^upgrade%-install')~=nil end
function F.bulk(case)return case:match('^upgrade%-remove%-bulk')~=nil end
function F.stopStage(case)return case:match('%-stop%-(%a+)')end
function F.force(case)return case:match('%-force$')~=nil end
local types={['Base.HuntingRifle']=true,['Base.x2Scope']=true,['Base.Screwdriver']=true,
 ['Base.AmmoStraps']=true,['Base.Book']=true,['Base.Pencil']=true,['Base.WaterBottle']=true}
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
 local extra=ids.secondPartType and gun:getWeaponPart(ids.secondPartType)
 local row={case=ids.case,bagId=ids.bagId,otherBagId=ids.otherBagId,worn=p:getWornItems():contains(bag),otherWorn=p:getWornItems():contains(other),
  primary=p:getPrimaryHandItem()and p:getPrimaryHandItem():getID()or false,
  secondary=p:getSecondaryHandItem()and p:getSecondaryHandItem():getID()or false,
  attachment=attached and itemRow(attached)or false,
  ammunition={count=gun:getCurrentAmmoCount(),roundChambered=gun:isRoundChambered(),spentRoundChambered=gun:isSpentRoundChambered(),
   spentRoundCount=gun:getSpentRoundCount(),containsClip=gun:isContainsClip(),jammed=gun:isJammed()},items=rows}
 if ids.secondPartType then row.secondAttachment=extra and itemRow(extra)or false end
 return row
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
 if not F.install(case)then
  gun:attachWeaponPart(p,part);inv:Remove(part)
  assert(gun:getWeaponPart(ids.partType)==part,'upgrade native seed attachment identity differs')
 else assert(F.install(case),'unsupported upgrade case')end
 if F.bulk(case)then
  gun:setFavorite(false)
  local second=add('secondPartId','Base.AmmoStraps',inv);ids.secondPartType=second:getPartType();ids.secondPart=itemRow(second)
  assert(ids.secondPartType~=ids.partType,'bulk upgrade seed slots overlap')
  gun:attachWeaponPart(p,second);inv:Remove(second)
  assert(gun:getWeaponPart(ids.secondPartType)==second,'second native seed attachment identity differs')
  ids.partOrder={};local detachable=gun:getDetachableWeaponParts(p)
  for i=0,detachable:size()-1 do ids.partOrder[#ids.partOrder+1]=detachable:get(i):getID()end
  assert(#ids.partOrder==2 and(ids.partOrder[1]==ids.partId or ids.partOrder[1]==ids.secondPartId)
   and ids.partOrder[1]~=ids.partOrder[2],'exact native detachable order differs')
 end
 local options=require('QueueTestSelection').options
 if (case=='upgrade-install'or case=='upgrade-remove')and options.upgrade_pending_edits==true
  or case=='upgrade-remove'and options.upgrade_remove_pending==true then
  ids.readers={}
  for _,kind in ipairs({'Base.BookCarpentry1','Base.BookFirstAid1'})do
   local book=assert(inv:AddItem(kind));local pages=book:getNumberOfPages()
   ids.owned[tostring(book:getID())]=true
   assert(pages>1,'native skill book has no reading duration')
   book:setAlreadyReadPages(pages-1);p:setAlreadyReadPages(kind,pages-1)
   ids.readers[#ids.readers+1]={id=book:getID(),type=kind,pages=pages}
  end
  for _,perk in ipairs({Perks.Woodwork,Perks.Doctor})do p:setPerkLevelDebug(perk,0)end
 end
 local primary=add('primaryId','Base.Book',inv);local secondary=add('secondaryId','Base.Pencil',inv)
 local tail=add('tailId','Base.WaterBottle',inv);tail:getFluidContainer():Empty();tail:getFluidContainer():addFluid(Fluid.Water,1)
 p:setWornItem(bag:canBeEquipped(),bag);p:setWornItem(other:canBeEquipped(),other)
 p:setPrimaryHandItem(primary);p:setSecondaryHandItem(secondary)
 assert(part:canAttach(p,gun)or not F.install(case)and part:canDetach(p,gun),'upgrade seed lacks native screwdriver eligibility')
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
 if not row or not Base.same(row,ids.baseline)then return end
 for _,reader in ipairs(ids.readers or{})do
  local book=p:getInventory():getItemById(reader.id)
  if not book or book:getFullType()~=reader.type or book:getAlreadyReadPages()~=reader.pages-1 then return end
  p:setAlreadyReadPages(reader.type,reader.pages-1)
 end
 if ids.readers then for _,perk in ipairs({Perks.Woodwork,Perks.Doctor})do p:setPerkLevelDebug(perk,0)end end
 return s
end
-- Exact paid prefix; preparation pickups are retained on manual cancellation.
function F.expected(ids,paid,collected,primary,secondary,tail)
 local expected={};for key,value in pairs(ids.baseline)do expected[key]=value end
 expected.primary=primary;expected.secondary=secondary;expected.items={}
 for _,item in ipairs(ids.baseline.items)do
  if not(F.install(ids.case)and paid>0 and item.id==ids.partId)then
   local copy={};for key,value in pairs(item)do copy[key]=value end
   if tail and item.id==ids.tailId then copy.amount=0 end
   if collected and(item.id==ids.gunId or collected~='gun'and item.id==ids.toolId)then copy.container='root'end
   expected.items[#expected.items+1]=copy
  end
 end
 if F.install(ids.case)then expected.attachment=paid>0 and ids.part or false
 else
  for ordinal,id in ipairs(ids.partOrder or{ids.partId})do
   local part=id==ids.partId and ids.part or ids.secondPart
   if paid>=ordinal then
    expected[id==ids.partId and'attachment'or'secondAttachment']=false
    local copy={};for key,value in pairs(part)do copy[key]=value end;copy.container='root'
    expected.items[#expected.items+1]=copy
   end
  end
 end
 table.sort(expected.items,function(a,b)return a.id<b.id end);return expected
end
function F.stopHands(ids,stage)
 return(stage=='prep'or stage=='pickup')and ids.primaryId or ids.toolId,F.install(ids.case)and ids.partId or ids.secondaryId
end
function F.verify(s)
 local row=F.snapshot(s);if not row then return end
 local ids=s.ids;local stage=F.stopStage(ids.case)
 local primary,secondary=ids.primaryId,ids.secondaryId
 if stage then
  primary,secondary=F.stopHands(ids,stage)
  if not F.install(ids.case)and stage~='prep'and stage~='pickup'then
   if row.secondary~=false and row.secondary~=ids.secondaryId then return end
   secondary=row.secondary
  end
 end
 local paid=stage and(stage=='second'and 1 or 0)or(F.bulk(ids.case)and 2 or 1)
 local expected=F.expected(ids,paid,stage=='pickup'and'gun'or stage~=nil,primary,secondary,not stage)
 if not Base.same(row,expected)then return end
 row.authority=not isClient();s.verified=true;s.final=row;return row
end
function F.dispose(s)
 assert(s.verified,'unverified upgrade cleanup');local p,ids=s.player,s.ids;local inv=p:getInventory()
 assert(p:getPrimaryHandItem()and p:getPrimaryHandItem():getID()==s.final.primary and(p:getSecondaryHandItem()and p:getSecondaryHandItem():getID()or false)==s.final.secondary,'upgrade final hand identity differs')
 p:setPrimaryHandItem(nil);p:setSecondaryHandItem(nil)
 local remove={}
 for _,row in ipairs(s.final.items)do
  assert(ids.owned[tostring(row.id)],'foreign upgrade cleanup')
  local item=assert(inv:getItemWithIDRecursiv(row.id));if item:getContainer()==inv then remove[#remove+1]=item end
 end
 for _,reader in ipairs(ids.readers or{})do remove[#remove+1]=assert(inv:getItemById(reader.id))end
 for _,id in ipairs({ids.bagId,ids.otherBagId})do
  local bag=assert(Base.find(p,id));p:removeWornItem(bag,false)
  if isServer()then sendClothing(p,bag:canBeEquipped(),nil)end
  remove[#remove+1]=bag
 end
 for _,item in ipairs(remove)do inv:Remove(item);if isServer()then sendRemoveItemFromContainer(inv,item)end end
 if isServer()then sendEquip(p)end
end
return F
