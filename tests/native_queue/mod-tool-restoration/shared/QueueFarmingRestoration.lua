-- Test-only native farming seed and authority/client physical observations.
local Base=require 'QueueMedicalMusicRestoration'
local F={}
local config=require 'QueueTestSelection'
local function water(case)return string.sub(case,1,13)=='farming-water'end
local function cancel(case)return string.sub(case,1,20)=='farming-water-cancel'end
local kinds={['farming-water']='Base.WaterBottle',['farming-water-control']='Base.WaterBottle',['farming-fertilize']='Base.Fertilizer',['farming-compost']='Base.CompostBag',
 ['farming-remove']='Base.Shovel',['farming-cure-mildew']='Base.GardeningSprayMilk',['farming-cure-flies']='Base.GardeningSprayCigarettes'}
for _,case in ipairs({'farming-water-cancel','farming-water-cancel-force','farming-water-cancel-choice'})do kinds[case]='Base.WaterBottle'end
kinds['farming-dig']='Base.Shovel';kinds['farming-add-compost']='Base.CompostBag';kinds['farming-compost-last-use']='Base.CompostBag'
function F.composter(ids)
 local at=ids.composter;if not at then return end
 local square=getCell():getGridSquare(at.x,at.y,at.z);if not square then return end
 local object=square:getObjects():get(at.index)
 if object and instanceof(object,'IsoCompost')then return object end
end
local function plantAt(ids)
 local at=ids.farm;local system=isClient()and CFarmingSystem.instance or SFarmingSystem.instance
 return system:getLuaObjectAt(at.x,at.y,at.z)
end
local function plantRow(ids)
 local plant=plantAt(ids)
 if not plant then return false end
 if isClient()then plant:updateFromIsoObject()end
 return{state=plant.state,type=plant.typeOfSeed,water=plant.waterLvl,fertilizer=plant.fertilizer,
  compost=plant.compost==true,mildew=plant.mildewLvl,flies=plant.fliesLvl}
end
function F.snapshot(s)
 local p,ids=s.player,s.ids;local inv=p:getInventory();local bag=Base.find(p,ids.bagId);local other=Base.find(p,ids.otherBagId)
 if not bag or not other then return end
 local rows={}
 local function scan(container)
  local items=container:getItems()
  for i=0,items:size()-1 do local item=items:get(i)
   if item:getFullType()==kinds[ids.case]or item:getFullType()=='Base.WaterBottle'or item:getFullType()=='Base.Book'or item:getFullType()=='Base.Pencil'or item:getFullType()=='Base.Magazine'or item:getFullType()=='Base.EmptySandbag'then
    local row={id=item:getID(),type=item:getFullType(),favorite=item:isFavorite(),count=item:getCount(),condition=item:getCondition(),
     container=container==inv and'root'or container==bag:getItemContainer()and'bag'or container==other:getItemContainer()and'other'or'foreign'}
    if instanceof(item,'DrainableComboItem')then row.uses=item:getCurrentUses();row.delta=item:getCurrentUsesFloat();row.useDelta=item:getUseDelta()end
    local fluid=item:getFluidContainer();if fluid then row.amount=fluid:getAmount()end
    rows[#rows+1]=row
   end
   if instanceof(item,'InventoryContainer')then scan(item:getItemContainer())end
  end
 end
 scan(inv);table.sort(rows,function(a,b)return a.id<b.id end)
 return{case=ids.case,bagId=ids.bagId,otherBagId=ids.otherBagId,worn=p:getWornItems():contains(bag),otherWorn=p:getWornItems():contains(other),
  primary=p:getPrimaryHandItem()and p:getPrimaryHandItem():getID()or false,secondary=p:getSecondaryHandItem()and p:getSecondaryHandItem():getID()or false,
  plant=plantRow(ids),items=rows,compostLevel=ids.composter and F.composter(ids)and F.composter(ids):getCompost()or false}
end
local function choose(at,case)
 for distance=1,10 do for dx=-distance,distance do for dy=-distance,distance do
  if math.abs(dx)+math.abs(dy)==distance then
   local square=getCell():getGridSquare(at.x+dx,at.y+dy,at.z)
   if square and square:isFree(false)and not SFarmingSystem.instance:getLuaObjectOnSquare(square)and square:getFloor()and square:isOutside()and not square:hasGrave()and(case~='farming-dig'or square:getZ()==0 and ISShovelGroundCursor.GetDirtGravelSand(square)=='dirt')then return square end
  end
 end end end
 error('No loaded unowned outdoor farming square')
end
function F.prepare(p,case,at,proof)
 assert(not isClient()and not p:getPrimaryHandItem()and not p:getSecondaryHandItem(),'farming seed requires authority and empty hands')
 local square=choose(at,case)
 if case~='farming-dig'and case~='farming-add-compost'then
  SFarmingSystem.instance:plow(square)
  local plant=assert(SFarmingSystem.instance:getLuaObjectOnSquare(square));plant:seed('Tomato')
  plant.waterLvl=40;plant.fertilizer=0;plant.compost=false;plant.mildewLvl=30;plant.fliesLvl=30
  plant.nextGrowing=SFarmingSystem.instance.hoursElapsed+1000;plant:saveData()
 end
 local inv=p:getInventory();local bag=assert(inv:AddItem('Base.Bag_Military'));local other=assert(inv:AddItem('Base.Bag_FannyPackFront'))
 assert(not p:getWornItem(bag:canBeEquipped())and not p:getWornItem(other:canBeEquipped()),'farming bag slot occupied')
 bag:getItemContainer():setExplored(true);other:getItemContainer():setExplored(true)
 local ids={case=case,kind=config.kind,placement=at,placementProof=proof,bagId=bag:getID(),otherBagId=other:getID(),owned={},
  farm={x=square:getX(),y=square:getY(),z=square:getZ()},skill=p:getPerkLevel(Perks.Farming),waterDose=ZomboidGlobals.farmingFluidContainerMillilitresPerUse/1000}
 local function add(key,kind,container)
  local item=assert(container:AddItem(kind));item:setFavorite(true);ids[key]=item:getID();ids.owned[tostring(item:getID())]=true;return item
 end
 local input=add('inputId',kinds[case],water(case)and inv or bag:getItemContainer())
 local decoy=add('decoyId',kinds[case],other:getItemContainer())
 for _,item in ipairs({input,decoy})do
  if instanceof(item,'DrainableComboItem')then item:setUsedDelta(case=='farming-compost-last-use'and item==input and item:getUseDelta()or 1)end
  if water(case)then item:getFluidContainer():Empty();item:getFluidContainer():addFluid(Fluid.Water,1)end
 end
 if case=='farming-water-cancel-choice'then add('manualId','Base.Magazine',inv)end
 local primary=add('primaryId','Base.Book',inv)
 local secondary=add('secondaryId','Base.Pencil',inv)
 local tail=add('tailId','Base.WaterBottle',inv);tail:getFluidContainer():Empty();tail:getFluidContainer():addFluid(Fluid.Water,1)
 if case=='farming-add-compost'then
  local object=IsoCompost.new(getCell(),square,'carpentry_02_124');square:AddSpecialObject(object);object:setCompost(97.5);object:updateSprite()
  if isServer()then object:transmitCompleteItemToClients();object:syncCompost()end
  ids.composter={x=square:getX(),y=square:getY(),z=square:getZ(),index=object:getObjectIndex()}
 end
 p:setWornItem(bag:canBeEquipped(),bag);p:setWornItem(other:canBeEquipped(),other);p:setPrimaryHandItem(primary);p:setSecondaryHandItem(secondary)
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
 local r=F.snapshot(s);if not r then return end
 local ids=s.ids;local before=ids.baseline
 for _,key in ipairs({'case','bagId','otherBagId','worn','otherWorn','secondary'})do if r[key]~=before[key]then return end end
 local primary=ids.case=='farming-water-control'or ids.case=='farming-water-cancel'or ids.case=='farming-water-cancel-force'
 primary=primary and ids.inputId or ids.case=='farming-water-cancel-choice'and ids.manualId or before.primary
 if r.primary~=primary then return end
 local waterUses=not cancel(ids.case)and ids.kind=='mp'and 2 or 1
 if r.compostLevel~=(ids.composter and 100 or false)then return end
 local initial,after={},{};for _,item in ipairs(before.items)do initial[item.id]=item end;for _,item in ipairs(r.items)do after[item.id]=item end
 for id,item in pairs(initial)do
  local current=after[id]
  if ids.case=='farming-compost-last-use'and id==ids.inputId then if current then return end
  else
  if not current then return end
  local expected={};for key,value in pairs(item)do expected[key]=value end
  if id==ids.tailId then expected.amount=cancel(ids.case)and 1 or 0
  elseif id==ids.inputId then
   if water(ids.case)then expected.amount=current.amount;if math.abs(current.amount-(item.amount-ids.waterDose*waterUses))>.0001 then return end
   elseif ids.case~='farming-remove'and ids.case~='farming-dig'then
    expected.uses=item.uses-1;expected.delta=current.delta
    if math.abs(current.delta-expected.uses*item.useDelta)>.000001 then return end
   end
  end
  if not Base.same(current,expected)then return end
  end
 end
 if ids.case=='farming-compost-last-use'then
  local output
  for id,item in pairs(after)do if not initial[id]then if output then return end;output=item end end
  if not output or output.type~='Base.EmptySandbag'or output.container~='root'or output.count~=1 then return end
 end
 if #r.items~=#before.items then return end
 local expected={}
 if before.plant then for key,value in pairs(before.plant)do expected[key]=value end else expected=false end
 if water(ids.case)then expected.water=40+10*waterUses
 elseif ids.case=='farming-fertilize'then expected.fertilizer=1
 elseif ids.case=='farming-dig'then expected={state='plow',type='none',water=0,fertilizer=0,compost=false,mildew=0,flies=0}
 elseif ids.case=='farming-compost'or ids.case=='farming-compost-last-use'then expected.compost=true
 elseif ids.case=='farming-remove'then expected=false
 elseif ids.case=='farming-cure-mildew'then expected.mildew=math.max(0,30-10-ids.skill)
 elseif ids.case=='farming-cure-flies'then expected.flies=math.max(0,30-10-ids.skill)end
 if not Base.same(r.plant,expected)then return end
 r.authority=not isClient();s.final=r;s.verified=true;return r
end
function F.dispose(s)
 assert(s.verified,'unverified farming cleanup');local p,ids=s.player,s.ids;local inv=p:getInventory()
 local compost=F.composter(ids);if compost then compost:getSquare():transmitRemoveItemFromSquare(compost)end
 local plant=plantAt(ids);if plant then SFarmingSystem.instance:removePlant(plant)end
 p:setPrimaryHandItem(nil);p:setSecondaryHandItem(nil)
 for _,id in ipairs({ids.bagId,ids.otherBagId})do local bag=assert(Base.find(p,id));local contents=bag:getItemContainer():getItems()
  for i=0,contents:size()-1 do assert(ids.owned[tostring(contents:get(i):getID())],'foreign farming bag content')end
  p:removeWornItem(bag,false)
  if isServer()then sendClothing(p,bag:canBeEquipped(),nil)end
 end
 local remove={};for _,row in ipairs(s.final.items)do local item=assert(Base.find(p,row.id));assert(ids.owned[tostring(row.id)]or ids.case=='farming-compost-last-use'and row.type=='Base.EmptySandbag','foreign farming cleanup item')
  if item:getContainer()==inv then remove[#remove+1]=item end
 end
 remove[#remove+1]=assert(Base.find(p,ids.bagId));remove[#remove+1]=assert(Base.find(p,ids.otherBagId))
 for _,item in ipairs(remove)do inv:Remove(item);if isServer()then sendRemoveItemFromContainer(inv,item)end end
 if isServer()then sendEquip(p)end
end
return F
