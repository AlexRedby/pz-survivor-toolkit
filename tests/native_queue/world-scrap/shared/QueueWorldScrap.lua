local F={}
local P=require 'QueueEnergyPlacement'
function F.same(a,b)
 if type(a)~=type(b)then return false end;if type(a)~='table'then return a==b end
 for k,v in pairs(a)do if not F.same(v,b[k])then return false end end
 for k in pairs(b)do if a[k]==nil then return false end end;return true
end
function F.find(p,id)return p:getInventory():getItemById(id)end
function F.square(ids)return getCell():getGridSquare(ids.target.x,ids.target.y,ids.target.z)end
function F.object(ids)
 local sq=F.square(ids);if not sq then return end
 for n=0,sq:getObjects():size()-1 do local o=sq:getObjects():get(n)
  if o:getModData().WorldScrapOwner==ids.owner then return o end
 end
end
local function world(sq)
 local out={};local list=sq:getWorldObjects()
 for n=0,list:size()-1 do local o=list:get(n);local i=o:getItem();out[#out+1]={id=i:getID(),type=i:getFullType(),x=sq:getX(),y=sq:getY(),z=sq:getZ()}end
 table.sort(out,function(a,b)return a.id<b.id end);return out
end
function F.snapshot(s)
 local p,ids=s.player,s.ids;local root=p:getInventory();local bag=F.find(p,ids.bagId);if not bag then return end
 local rows={};for _,id in ipairs(ids.itemIds)do local i=F.find(p,id);if not i then return end
  rows[#rows+1]={id=id,type=i:getFullType(),container=i:getContainer()==root and'root'or i:getContainer()==bag:getItemContainer()and'bag'or'other',condition=i:getCondition(),uses=(ids.metal and id==ids.hammerId)and i:getCurrentUsesFloat()or false,worn=p:getWornItems():contains(i),pages=(id==ids.tailId or id==ids.leadId)and i:getAlreadyReadPages()or false,totalPages=(id==ids.tailId or id==ids.leadId)and i:getNumberOfPages()or false}
 end
 local o=F.object(ids);local parts={}
 if ids.repair then for _,part in ipairs(ids.repairParts)do local rows={};local list=root:getItems();for n=0,list:size()-1 do local item=list:get(n);if item:getFullType()==part.type then rows[#rows+1]={id=item:getID(),type=item:getFullType(),condition=item:getCondition(),container='root'}end end;table.sort(rows,function(a,b)return a.id<b.id end);parts[#parts+1]={type=part.type,items=rows}end end
 local result={case=ids.case,objectPresent=o~=nil,objectSprite=o and o:getSprite():getName()or false,items=rows,materials=world(F.square(ids)),
  primary=p:getPrimaryHandItem()and p:getPrimaryHandItem():getID()or false,secondary=p:getSecondaryHandItem()and p:getSecondaryHandItem():getID()or false,
  bagWorn=p:getWornItems():contains(bag)}
 if ids.repair then local count=0;if o then for n=0,o:getContainerCount()-1 do count=count+o:getContainerByIndex(n):getItems():size()end end;result.objectContainerCount=o and o:getContainerCount()or false;result.objectContainerItems=count;result.parts=parts;result.objectHealth=o and o:getHealth()or false;result.objectMaxHealth=o and o:getMaxHealth()or false;result.objectIndex=o and o:getObjectIndex()or false end
 return result
end
function F.dispose(s)
 assert(s.verified,'unverified world scrap cleanup');local p=s.player
 local o=F.object(s.ids);if o then o:getSquare():transmitRemoveItemFromSquare(o)end
 for _,row in ipairs(s.final.materials)do local sq=F.square(s.ids);local list=sq:getWorldObjects()
  for n=list:size()-1,0,-1 do local obj=list:get(n);if obj:getItem():getID()==row.id then sq:transmitRemoveItemFromSquare(obj)end end
 end
 p:setPrimaryHandItem(nil);p:setSecondaryHandItem(nil)
 local bag=assert(F.find(p,s.ids.bagId));p:removeWornItem(bag,false)
 for _,id in ipairs(s.ids.itemIds)do local item=F.find(p,id);if item then if p:getWornItems():contains(item)then p:removeWornItem(item,false);if isServer()then sendClothing(p,item:IsClothing()and item:getBodyLocation()or item:canBeEquipped(),nil)end end;local c=item:getContainer();c:Remove(item);if isServer()then sendRemoveItemFromContainer(c,item)end end end
 if s.ids.repair then for _,part in ipairs(s.ids.repairParts)do for _,id in ipairs(part.ids)do local item=F.find(p,id);if item then local c=item:getContainer();c:Remove(item);if isServer()then sendRemoveItemFromContainer(c,item)end end end end end
 -- F.prepare replaces both hands in this tick. The owner can echo an empty Equip after the new seed.
 p:getInventory():Remove(bag)
 if isServer()then
  sendRemoveItemFromContainer(p:getInventory(),bag)
  sendClothing(p,bag:canBeEquipped(),nil)
 end
end
local function repairObject(sq,sprite)
 local props=ISMoveableSpriteProps.new(sprite);local o=IsoThumpable.new(getCell(),sq,sprite,false,{})
 o:setMaxHealth(props:getObjectHealth());o:setHealth(math.floor(o:getMaxHealth()/2));o:setThumpDmg(1);o:setIsThumpable(true);o:setBlockAllTheSquare(true);o:setCanPassThrough(false);o:setHoppable(false)
 assert(o:getHealth()>0 and o:getHealth()<o:getMaxHealth(),'stock repair object health unavailable');o:createContainersFromSpriteProperties();for n=0,o:getContainerCount()-1 do local container=o:getContainerByIndex(n);assert(container:getItems():isEmpty(),'repair target container not empty');container:setExplored(true)end;sq:AddSpecialObject(o);return o
end
local function metalObject(p,sq)
 -- Qualified against the installed stock moveables definition in the mask preflight.
 local o=IsoObject.new(getCell(),sq,'industry_02_0');sq:AddTileObject(o);sq:RecalcProperties()
 local props=ISMoveableSpriteProps.fromObject(o);local result=props:canScrapObject(p)
 assert(result.canScrap and not props.isMultiSprite and props.material=='SmallMetalPlates',
  'stock metal fixture unavailable: craft='..tostring(result.craftValid)..' torch='..tostring(result.haveTool)..' mask='..tostring(result.haveTool2))
 return o
end

function F.prepare(p,case,target,proof,previous)
 assert(not isClient()and P.atCentered(p,target),'authority placement differs');if previous then F.dispose(previous)end
 local root=p:getInventory();local bag=assert(root:AddItem('Base.Bag_Military'));bag:getItemContainer():setExplored(true)
 local repair=string.find(case,'repair-',1,true)==1;local held=case=='held-success'or case=='active-cancel'or case=='repair-held';local borrowed=not held;local metal=string.find(case,'mask-',1,true)==1 or case=='repair-mask'
 if repair then for _,perk in ipairs({Perks.Woodwork,Perks.MetalWelding})do p:setPerkLevelDebug(perk,10);p:getXp():setXPToLevel(perk,10)end end
 local src=borrowed and bag:getItemContainer()or root
 local hammer=assert(src:AddItem(metal and'Base.BlowTorch'or'Base.Hammer'));if metal then hammer:setUsedDelta(1)end;local saw=assert(src:AddItem(metal and'Base.WeldingMask'or'Base.Saw'))
 local book=assert(root:AddItem(repair and'Base.BookMechanic1'or'Base.BookCarpentry1'));book:setAlreadyReadPages(book:getNumberOfPages()-1);p:setAlreadyReadPages(book:getFullType(),book:getNumberOfPages()-1)
 local lead=assert(root:AddItem('Base.BookCooking1'));lead:setAlreadyReadPages(lead:getNumberOfPages()-1);p:setAlreadyReadPages(lead:getFullType(),lead:getNumberOfPages()-1)
 local oldHat=metal and assert(root:AddItem('Base.Hat_CrashHelmetFULL'))or nil;if oldHat and not isServer()then p:setWornItem(oldHat:getBodyLocation(),oldHat);assert(p:isEquippedClothing(oldHat),'conflicting old helmet not worn')end
 local oldPrimary=assert(root:AddItem('Base.Pen'));local oldSecondary=assert(root:AddItem('Base.Pencil'));local override=assert(root:AddItem('Base.Spoon'))
 p:setWornItem(bag:canBeEquipped(),bag);p:setPrimaryHandItem(held and hammer or oldPrimary);p:setSecondaryHandItem(held and saw or oldSecondary)
 local sq=assert(getCell():getGridSquare(target.x+1,target.y,target.z));assert(sq:isFree(false)and sq:getObjects():size()<=1,'target square occupied')
 local o;if repair then o=repairObject(sq,metal and'location_business_office_generic_01_16'or'furniture_seating_indoor_01_56')elseif metal then o=metalObject(p,sq)else o=IsoObject.new(getCell(),sq,'furniture_seating_indoor_01_56');sq:AddTileObject(o)end;sq:RecalcProperties();sq:RecalcAllWithNeighbours(true)
 local cancelled=string.find(case,'cancel',1,true)~=nil
 local ids={case=case,bagId=bag:getID(),hammerId=hammer:getID(),sawId=saw:getID(),tailId=book:getID(),leadId=lead:getID(),owner=case..':'..tostring(book:getID()),oldPrimaryId=oldPrimary:getID(),oldSecondaryId=oldSecondary:getID(),overrideId=override:getID(),
  itemIds={hammer:getID(),saw:getID(),book:getID(),lead:getID(),oldPrimary:getID(),oldSecondary:getID(),override:getID()},target={x=sq:getX(),y=sq:getY(),z=sq:getZ()},placement=target,placementProof=proof,sprite=o:getSprite():getName(),borrowed=borrowed,metal=metal,cancelled=cancelled,repair=repair,mode=repair and'repair'or'scrap',
  editor=not string.find(case,'editor-off',1,true),forceReequip=false,optout=case=='optout-cancel',manual=case=='manual-override'}
 if oldHat then ids.oldHatId=oldHat:getID();ids.itemIds[#ids.itemIds+1]=oldHat:getID()end
 o:getModData().WorldScrapOwner=ids.owner
 local props=repair and ISMoveableSpriteProps.fromObjectForRepair(o)or ISMoveableSpriteProps.fromObject(o)
 ids.material=props.material;assert(metal or ids.material=='Wood','stock chair material differs');ids.dropTypes={}
 if repair then
  ids.rawWeight=props.rawWeight;ids.isMoveable=props.isMoveable==true;ids.material2=props.material2 or false;ids.material3=props.material3 or false;ids.repairParts={};local optional=false
  for _,part in ipairs(props:getAllRepairParts())do
   if part.required or not optional then
    if not part.required then optional=true end
    assert(root:getItemCountRecurse(part.itemType)==0,'repair part already present')
    local row={type=part.itemType,amount=part.amount,required=part.required==true,ids={}}
    for n=1,part.amount+1 do local item=assert(root:AddItem(part.itemType));row.ids[#row.ids+1]=item:getID()end
    ids.repairParts[#ids.repairParts+1]=row
   end
  end
  local result,chance=props:canRepairObject(p);assert(result.canRepair and not props.isMultiSprite and chance==100,'stock repair unavailable '..tostring(result.canRepair)..' chance='..tostring(chance))
  local tool,tool2=props:hasRepairTool(p),props:hasRepairTool(p,true);assert(tool==hammer and tool2==saw,'native repair selected different real tools')
  ids.repairChance=chance;ids.nativePrimaryToolId=tool:getID();ids.nativeSecondaryToolId=tool2:getID()
 else
  local result=props:canScrapObject(p);assert(result.canScrap and not props.isMultiSprite,'stock furniture not scrappable: '..ids.sprite..' material='..tostring(props.material)..' craft='..tostring(result.craftValid)..' tool='..tostring(result.haveTool)..' tool2='..tostring(result.haveTool2))
  local def=ISMoveableDefinitions:getInstance().getScrapDefinition(props.material);if def.unusableItem then ids.dropTypes[#ids.dropTypes+1]=def.unusableItem end
  for _,list in ipairs({def.returnItems,def.returnItemsStatic})do for _,drop in ipairs(list)do ids.dropTypes[#ids.dropTypes+1]=drop.returnItem end end
 end
 local s={player=p,ids=ids};ids.baseline=assert(F.snapshot(s));assert(#ids.baseline.materials==0,'target floor not empty')
 if isServer()then sendAddItemToContainer(root,bag);for _,id in ipairs(ids.itemIds)do local item=F.find(p,id);if item:getContainer()==root then sendAddItemToContainer(root,item)end end;if repair then for _,part in ipairs(ids.repairParts)do for _,id in ipairs(part.ids)do sendAddItemToContainer(root,assert(F.find(p,id)))end end end;sendClothing(p,bag:canBeEquipped(),bag);sendEquip(p);o:transmitCompleteItemToClients();o:transmitModData()end
 return s
end
function F.resolve(p,ids)local s={player=p,ids=ids};if F.same(F.snapshot(s),ids.baseline)then return s end end
function F.diagnose(p,ids)
 local slots={};local list=p:getWornItems();for n=0,list:size()-1 do local row=list:get(n);local item=row:getItem();slots[#slots+1]={slot=tostring(row:getLocation()),id=item:getID(),type=item:getFullType(),inventoryMatch=F.find(p,item:getID())==item}end
 local items={};for _,id in ipairs(ids.itemIds)do local item=F.find(p,id);items[#items+1]={id=id,present=item~=nil,type=item and item:getFullType()or false,uses=item and item:getFullType()=='Base.BlowTorch'and item:getCurrentUsesFloat()or false}end
 return {case=ids.case,snapshot=F.snapshot({player=p,ids=ids})or false,worn=slots,inventory=items,target=ids.target,sprite=ids.sprite}
end
function F.verify(s)
 local a=F.snapshot(s);if not a or not a.bagWorn then return end
 local ids=s.ids;if a.objectPresent~=(ids.repair or ids.cancelled)then return end
 for n,row in ipairs(a.items)do local old=ids.baseline.items[n]
  if row.id~=old.id or row.type~=old.type or row.condition~=old.condition or row.container=='other'then return end
  if(row.id==ids.tailId or ids.case=='held-success'and row.id==ids.leadId)and row.pages~=row.totalPages then return end
 end
 if ids.cancelled and #a.materials~=0 then return end
 a.authority=not isClient();s.final=a;s.verified=true;return a
end
return F
