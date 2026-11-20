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
 local rows={};for _,id in ipairs({ids.hammerId,ids.sawId,ids.tailId,ids.leadId})do local i=F.find(p,id);if not i then return end
  rows[#rows+1]={id=id,type=i:getFullType(),container=i:getContainer()==root and'root'or i:getContainer()==bag:getItemContainer()and'bag'or'other',condition=i:getCondition(),pages=(id==ids.tailId or id==ids.leadId)and i:getAlreadyReadPages()or false,totalPages=(id==ids.tailId or id==ids.leadId)and i:getNumberOfPages()or false}
 end
 local o=F.object(ids);local materials=world(F.square(ids))
 return {case=ids.case,objectPresent=o~=nil,objectSprite=o and o:getSprite():getName()or false,items=rows,materials=materials,
  primary=p:getPrimaryHandItem()and p:getPrimaryHandItem():getID()or false,secondary=p:getSecondaryHandItem()and p:getSecondaryHandItem():getID()or false,
  bagWorn=p:getWornItems():contains(bag)}
end
function F.dispose(s)
 assert(s.verified,'unverified world scrap cleanup');local p=s.player
 local o=F.object(s.ids);if o then o:getSquare():transmitRemoveItemFromSquare(o)end
 for _,row in ipairs(s.final.materials)do local sq=F.square(s.ids);local list=sq:getWorldObjects()
  for n=list:size()-1,0,-1 do local obj=list:get(n);if obj:getItem():getID()==row.id then sq:transmitRemoveItemFromSquare(obj)end end
 end
 p:setPrimaryHandItem(nil);p:setSecondaryHandItem(nil)
 local bag=assert(F.find(p,s.ids.bagId));p:removeWornItem(bag,false)
 for _,id in ipairs({s.ids.hammerId,s.ids.sawId,s.ids.tailId,s.ids.leadId,s.ids.bagId})do local item=F.find(p,id);if item then local c=item:getContainer();c:Remove(item);if isServer()then sendRemoveItemFromContainer(c,item)end end end
 if isServer()then sendClothing(p,bag:canBeEquipped(),nil);sendEquip(p)end
end
function F.prepare(p,case,target,proof,previous)
 assert(not isClient()and P.atCentered(p,target),'authority placement differs');if previous then F.dispose(previous)end
 local root=p:getInventory();local bag=assert(root:AddItem('Base.Bag_Military'));bag:getItemContainer():setExplored(true)
 local borrowed=case=='borrowed-success';local src=borrowed and bag:getItemContainer()or root
 local hammer=assert(src:AddItem('Base.Hammer'));local saw=assert(src:AddItem('Base.Saw'));local book=assert(root:AddItem('Base.BookCarpentry1'))
 book:setAlreadyReadPages(book:getNumberOfPages()-1);p:setAlreadyReadPages(book:getFullType(),book:getNumberOfPages()-1)
 local lead=assert(root:AddItem('Base.BookCooking1'));lead:setAlreadyReadPages(lead:getNumberOfPages()-1);p:setAlreadyReadPages(lead:getFullType(),lead:getNumberOfPages()-1)
 p:setWornItem(bag:canBeEquipped(),bag);if borrowed then p:setPrimaryHandItem(nil);p:setSecondaryHandItem(nil)else p:setPrimaryHandItem(hammer);p:setSecondaryHandItem(saw)end
 local sq=assert(getCell():getGridSquare(target.x+1,target.y,target.z));assert(sq:isFree(false)and sq:getObjects():size()<=1,'target square occupied')
 local o=IsoObject.new(getCell(),sq,'furniture_seating_indoor_01_56');sq:AddTileObject(o);sq:RecalcProperties();sq:RecalcAllWithNeighbours(true)
 local ids={case=case,bagId=bag:getID(),hammerId=hammer:getID(),sawId=saw:getID(),tailId=book:getID(),leadId=lead:getID(),owner=case..':'..tostring(book:getID()),
  target={x=sq:getX(),y=sq:getY(),z=sq:getZ()},placement=target,placementProof=proof,sprite=o:getSprite():getName(),borrowed=borrowed}
 o:getModData().WorldScrapOwner=ids.owner
 local props=ISMoveableSpriteProps.fromObject(o);local result=props:canScrapObject(p);assert(result.canScrap and not props.isMultiSprite,'stock furniture not scrappable')
 ids.material=props.material;assert(ids.material=='Wood','stock table material differs')
 local s={player=p,ids=ids};ids.baseline=assert(F.snapshot(s));assert(#ids.baseline.materials==0,'target floor not empty')
 if isServer()then sendAddItemToContainer(root,bag);sendAddItemToContainer(root,book);sendAddItemToContainer(root,lead);if not borrowed then sendAddItemToContainer(root,hammer);sendAddItemToContainer(root,saw)end;sendClothing(p,bag:canBeEquipped(),bag);sendEquip(p);o:transmitCompleteItemToClients();o:transmitModData()end
 return s
end
function F.resolve(p,ids)local s={player=p,ids=ids};if F.same(F.snapshot(s),ids.baseline)then return s end end
function F.verify(s)
 local a=F.snapshot(s);if not a or not a.bagWorn then return end
 local ids=s.ids;local cancel=ids.case=='active-cancel'
 if a.objectPresent~=cancel or not ids.borrowed and(a.primary~=ids.hammerId or a.secondary~=ids.sawId)then return end
 if cancel then if #a.materials~=0 then return end end
 for n,row in ipairs(a.items)do local old=ids.baseline.items[n]
  if row.id~=old.id or row.type~=old.type or (ids.borrowed and row.container~='root'and row.container~='bag'or not ids.borrowed and row.container~='root')or row.condition~=old.condition then return end
  if(row.id==ids.tailId or ids.case=='held-success'and row.id==ids.leadId)and row.pages~=row.totalPages then return end
 end
 for _,row in ipairs(a.materials)do if row.type~='Base.Plank'and row.type~='Base.UnusableWood'and row.type~='Base.Screws'then return end end
 a.authority=not isClient();s.final=a;s.verified=true;return a
end
return F
