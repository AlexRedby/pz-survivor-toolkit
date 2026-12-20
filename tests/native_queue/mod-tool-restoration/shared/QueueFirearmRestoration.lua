-- Real native firearm effects and exact borrowed gear, shared by client and authority.
local Base=require 'QueueMedicalMusicRestoration'
local P=require 'QueueEnergyPlacement'
local F={}
function F.grouped(case)return case=='firearm-rack-eject-rack'end
function F.refused(case)return case:match('^firearm%-return%-refused')~=nil end
function F.equip(case)return case=='firearm-return-equip'or case=='firearm-return-refused-equip'end
function F.unload(case)return case=='firearm-return-unload'or case=='firearm-return-refused-unload'end
function F.reselect(case)return F.equip(case)or F.unload(case)end
function F.chamber(case)return case=='firearm-reload-chamber'or F.reselect(case)or F.refused(case)end
function F.stopStage(case)return case:match('^firearm%-insert%-stop%-(%a+)')end
function F.force(case)return case:match('%-force$')~=nil end
function F.insert(case)return F.stopStage(case)~=nil or case=='firearm-insert'or case=='firearm-radial-insert'or case=='firearm-smart-reload'end
local function ammo(gun)
 return{count=gun:getCurrentAmmoCount(),roundChambered=gun:isRoundChambered(),spentRoundChambered=gun:isSpentRoundChambered(),
  spentRoundCount=gun:getSpentRoundCount(),containsClip=gun:isContainsClip(),jammed=gun:isJammed()}
end
local function seedReloading(player,level)
 local perk=Perks.Reloading;local xp=player:getXp()
 assert(xp:getPerkBoost(perk)==0 and xp:getMultiplier(perk)<=1,'chamber fixture requires unboosted Reloading XP')
 xp:setXPToLevel(perk,level);player:setPerkLevelDebug(perk,level)
 return xp:getXP(perk)
end
function F.chamberReward(s)
 if not F.chamber(s.ids.case)then return end
 local perk=Perks.Reloading
 return{case=s.ids.case,level=s.player:getPerkLevel(perk),before=s.ids.reloadXP,after=s.player:getXp():getXP(perk)}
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
   if ids.types[item:getFullType()]then
    local row={id=item:getID(),type=item:getFullType(),favorite=item:isFavorite(),condition=item:getCondition(),
     container=container==inv and'root'or container==bag:getItemContainer()and'bag'or container==other:getItemContainer()and'other'or'foreign'}
    if instanceof(item,'HandWeapon')then row.ammunition=ammo(item)
    elseif item:getFullType()==ids.magazineType then row.count=item:getCurrentAmmoCount()end
    local fluid=item:getFluidContainer();if fluid then row.amount=fluid:getAmount()end
    rows[#rows+1]=row
   end
   if instanceof(item,'InventoryContainer')then scan(item:getItemContainer())end
  end
 end
 scan(inv);table.sort(rows,function(a,b)return a.id<b.id end)
 return{case=ids.case,bagId=ids.bagId,otherBagId=ids.otherBagId,worn=p:getWornItems():contains(bag),otherWorn=p:getWornItems():contains(other),
  primary=p:getPrimaryHandItem()and p:getPrimaryHandItem():getID()or false,
  secondary=p:getSecondaryHandItem()and p:getSecondaryHandItem():getID()or false,items=rows}
end
function F.prepare(p,case,at,proof)
 assert(not isClient()and P.atCentered(p,at)and not p:getPrimaryHandItem()and not p:getSecondaryHandItem(),'firearm seed authority, placement or hands differ')
 if not isServer()then getSandboxOptions():getOptionByName('FirearmJamMultiplier'):setValue(0);getSandboxOptions():toLua()end
 assert(SandboxVars.FirearmJamMultiplier==0,'firearm test sandbox native jam multiplier differs')
 local inv=p:getInventory();local bag=assert(inv:AddItem('Base.Bag_Military'));local other=assert(inv:AddItem('Base.Bag_FannyPackFront'))
 assert(not p:getWornItem(bag:canBeEquipped())and not p:getWornItem(other:canBeEquipped()),'firearm bag slots occupied')
 bag:getItemContainer():setExplored(true);other:getItemContainer():setExplored(true)
 local ids={case=case,placement=P.target(at),placementProof=proof,bagId=bag:getID(),otherBagId=other:getID(),owned={},bulletIds={},types={}}
 local function add(key,kind,container)
  local item=assert(container:AddItem(kind));item:setFavorite(true);if key then ids[key]=item:getID()end
  ids.types[kind]=true;ids.owned[tostring(item:getID())]=true;return item
 end
 local revolver=case=='firearm-reload'or case=='firearm-unload'
 local held=case=='firearm-radial-insert'
 local gunType=F.chamber(case)and'Base.Shotgun'or revolver and'Base.Revolver_Short'or'Base.Pistol'
 local gun=add('gunId',gunType,held and inv or bag:getItemContainer())
 local decoy=add('decoyId',gun:getFullType(),other:getItemContainer())
 for _,item in ipairs({gun,decoy})do
  item:setCurrentAmmoCount(0);item:setRoundChambered(false);item:setSpentRoundChambered(false);item:setSpentRoundCount(0);item:setContainsClip(false);item:setJammed(false)
 end
 ids.gunType=gun:getFullType();ids.ammoType=gun:getAmmoType():getItemKey();ids.types[ids.ammoType]=true
 ids.magazineType='Base.9mmClip';ids.types[ids.magazineType]=true
 if F.insert(case)then
  local mag=add('magazineId',ids.magazineType,other:getItemContainer());mag:setCurrentAmmoCount(3)
  assert(gun:getMagazineType()==ids.magazineType and gun:getBestMagazine(p)==mag,'native exact magazine selection differs')
  if case=='firearm-smart-reload'then gun:setContainsClip(true);gun:setCurrentAmmoCount(1)end
 elseif case=='firearm-eject'or case=='firearm-rack'or F.grouped(case)then gun:setContainsClip(true);gun:setCurrentAmmoCount(3)
 elseif case=='firearm-reload'then
  assert(not gun:getMagazineType()and not gun:haveChamber(),'native reload control must be a non-chamber revolver')
  for i=1,2 do local bullet=add(nil,ids.ammoType,other:getItemContainer());ids.bulletIds[#ids.bulletIds+1]=bullet:getID()end
 elseif F.chamber(case)then
  assert(not gun:getMagazineType()and gun:haveChamber()and gun:isRackAfterShoot(),'native chamber reload requires an integral feed and a chamber')
  ids.reloadLevel=5;ids.reloadXP=seedReloading(p,ids.reloadLevel);ids.tubeCapacity=gun:getMaxAmmo()
  gun:setCurrentAmmoCount(ids.tubeCapacity-1)
  -- The menu transfers only enough rounds to fill the tube. Keep the spare
  -- loose round available in the root for the native chamber continuation.
  for i=1,2 do
   local shell=add(nil,ids.ammoType,inv);assert(shell:getCurrentUses()==1,'chamber fixture needs single-use native shells')
   ids.bulletIds[i]=shell:getID()
  end
 elseif case=='firearm-unload'then assert(not gun:getMagazineType()and not gun:haveChamber(),'native unload control must be a non-chamber revolver');gun:setCurrentAmmoCount(2)
 else error('unsupported firearm case')end
 if not held then add('primaryId','Base.Book',inv)else ids.primaryId=ids.gunId end
 add('secondaryId','Base.Pencil',inv)
 local tail=add('tailId','Base.WaterBottle',inv);tail:getFluidContainer():Empty();tail:getFluidContainer():addFluid(Fluid.Water,1)
 p:setWornItem(bag:canBeEquipped(),bag);p:setWornItem(other:canBeEquipped(),other)
 p:setPrimaryHandItem(assert(inv:getItemWithIDRecursiv(ids.primaryId)));p:setSecondaryHandItem(assert(inv:getItemWithIDRecursiv(ids.secondaryId)))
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
 if row and Base.same(row,ids.baseline)then
  if isClient()and F.chamber(ids.case)then
   assert(seedReloading(p,ids.reloadLevel)==ids.reloadXP,'client and authority Reloading baseline differ')
  end
  return s
 end
end
function F.verify(s)
 local row=F.snapshot(s);if not row then return end
 local ids=s.ids
 if F.stopStage(ids.case)then
  local stage=F.stopStage(ids.case);local expected={};for k,v in pairs(ids.baseline)do expected[k]=v end
  if stage~='prep'then
   if row.secondary~=false and row.secondary~=ids.secondaryId then return end
   expected.primary=ids.gunId;expected.secondary=row.secondary
  end
  expected.items={}
  for _,item in ipairs(ids.baseline.items)do
   if stage~='rack'or item.id~=ids.magazineId then
    local copy={};for k,v in pairs(item)do copy[k]=v end
    if item.id==ids.gunId or item.id==ids.magazineId then copy.container='root'end
    if stage=='rack'and item.id==ids.gunId then
     copy.ammunition={};for k,v in pairs(item.ammunition)do copy.ammunition[k]=v end
     copy.ammunition.count=3;copy.ammunition.containsClip=true
    end
    expected.items[#expected.items+1]=copy
   end
  end
  if not Base.same(row,expected)then return end
  row.authority=not isClient();s.verified=true;s.final=row;return row
 end
 local expected={};for key,value in pairs(ids.baseline)do expected[key]=value end
 local equip,unload=F.equip(ids.case),F.unload(ids.case)
 if equip then expected.primary=ids.gunId;expected.secondary=ids.gunId end
 expected.items={};local known={};local consumed={}
 if F.insert(ids.case)then consumed[ids.magazineId]=true end
 if ids.case=='firearm-reload'or F.chamber(ids.case)then for _,id in ipairs(ids.bulletIds)do consumed[id]=true end end
 for _,item in ipairs(ids.baseline.items)do
  known[item.id]=true
  if not consumed[item.id]then
   local copy={};for key,value in pairs(item)do copy[key]=value end
   if item.id==ids.tailId then copy.amount=0 end
   if item.id==ids.gunId then
    copy.ammunition={};for key,value in pairs(item.ammunition)do copy.ammunition[key]=value end
    local a=copy.ammunition
    if F.insert(ids.case)or ids.case=='firearm-rack'then a.count=2;a.roundChambered=true;a.containsClip=true
    elseif ids.case=='firearm-eject'or F.grouped(ids.case)then a.count=0;a.containsClip=false;a.roundChambered=false
    elseif ids.case=='firearm-reload'then a.count=2
    elseif F.chamber(ids.case)then
     if equip or F.refused(ids.case)then copy.container='root'end
     a.count=unload and 0 or ids.tubeCapacity;a.roundChambered=true
    elseif ids.case=='firearm-unload'then a.count=0 end
   end
   expected.items[#expected.items+1]=copy
  end
 end
 local outputs={};for _,item in ipairs(row.items)do if not known[item.id]then outputs[#outputs+1]=item end end
 local count=unload and ids.tubeCapacity or F.grouped(ids.case)and 2 or(ids.case=='firearm-eject'or ids.case=='firearm-smart-reload')and 1 or ids.case=='firearm-unload'and 2 or 0
 if #outputs~=count then return end
 local clips,bullets=0,0
 for _,item in ipairs(outputs)do
  if item.container~='root'or item.favorite~=false or item.condition<=0 then return end
  if F.grouped(ids.case)then
   if item.type==ids.magazineType and item.count==2 then clips=clips+1
   elseif item.type==ids.ammoType then bullets=bullets+1 else return end
  elseif ids.case=='firearm-eject'or ids.case=='firearm-smart-reload'then if item.type~=ids.magazineType or item.count~=(ids.case=='firearm-smart-reload'and 1 or 3)then return end
  elseif item.type~=ids.ammoType then return end
  expected.items[#expected.items+1]=item
 end
 if F.grouped(ids.case)and(clips~=1 or bullets~=1)then return end
 table.sort(expected.items,function(a,b)return a.id<b.id end)
 if not Base.same(row,expected)then return end
 for _,item in ipairs(outputs)do ids.owned[tostring(item.id)]=true end
 row.authority=not isClient();s.verified=true;s.final=row;return row
end
function F.groupedPaid(s,ordinal)
 if not F.grouped(s.ids.case)or ordinal<1 or ordinal>3 then return end
 local row=F.snapshot(s);if not row then return end
 local ids=s.ids
 if row.primary~=ids.gunId or(row.secondary~=false and row.secondary~=ids.secondaryId)then return end
 local expected={};for k,v in pairs(ids.baseline)do expected[k]=v end
 expected.primary=ids.gunId;expected.secondary=row.secondary;expected.items={}
 local known={}
 for _,item in ipairs(ids.baseline.items)do
  known[item.id]=true;local copy={};for k,v in pairs(item)do copy[k]=v end
  if item.id==ids.gunId then
   copy.container='root';copy.ammunition={};for k,v in pairs(item.ammunition)do copy.ammunition[k]=v end
   copy.ammunition.count=ordinal==1 and 3 or ordinal==2 and 2 or 0;copy.ammunition.containsClip=ordinal<3;copy.ammunition.roundChambered=ordinal>1
  end
  expected.items[#expected.items+1]=copy
 end
 local clips,bullets=0,0
 for _,item in ipairs(row.items)do if not known[item.id]then
  if item.container~='root'or item.favorite~=false or item.condition<=0 then return end
  if item.type==ids.magazineType and item.count==2 then clips=clips+1
  elseif item.type==ids.ammoType then bullets=bullets+1 else return end
  expected.items[#expected.items+1]=item
 end end
 if clips~=(ordinal==3 and 1 or 0)or bullets~=0 then return end
 table.sort(expected.items,function(a,b)return a.id<b.id end)
 if Base.same(row,expected)then return row end
end
function F.dispose(s)
 assert(s.verified,'unverified firearm cleanup');local p,ids=s.player,s.ids;local inv=p:getInventory()
 assert(p:getPrimaryHandItem()and p:getPrimaryHandItem():getID()==s.final.primary and(p:getSecondaryHandItem()and p:getSecondaryHandItem():getID()or false)==s.final.secondary,'firearm final hand identity differs')
 p:setPrimaryHandItem(nil);p:setSecondaryHandItem(nil)
 local remove={}
 for _,row in ipairs(s.final.items)do
  assert(ids.owned[tostring(row.id)],'foreign firearm cleanup')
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
