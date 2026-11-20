-- Disposable authority seeds; gameplay pickup/read/return remain native producers.
local F={}
local P=require 'QueueEnergyPlacement'
local function id(item)return item and item:getID()or false end
function F.same(a,b)
 if type(a)~=type(b)then return false end
 if type(a)~='table'then return a==b end
 for k,v in pairs(a)do if not F.same(v,b[k])then return false end end
 for k in pairs(b)do if a[k]==nil then return false end end;return true
end
function F.world(spec)
 local sq=getCell():getGridSquare(spec.x,spec.y,spec.z);if not sq then return end
 local found;local objects=sq:getWorldObjects()
 for i=0,objects:size()-1 do local world=objects:get(i);local item=world:getItem()
  if item and item:getID()==spec.id then assert(not found,'duplicated exact floor ID');found=item end
 end;return found
end
function F.find(s,name)
 local spec=s.ids.items[name];local root=s.player:getInventory():getItemById(spec.id);local world=name~='tail'and F.world(spec)or nil
 if root and world then return end
 return root or world
end
local function pose(item)
 local w=item:getWorldItem();if not w or not w:getSquare()or not w:getSquare():getWorldObjects():contains(w)then return false end
 local sq=w:getSquare()
 assert(w:getItem()==item,'noncanonical exact floor object')
 return{x=sq:getX(),y=sq:getY(),z=sq:getZ(),offX=w:getOffX(),offY=w:getOffY(),offZ=w:getOffZ(),rx=item:getWorldXRotation(),ry=item:getWorldYRotation(),rz=item:getWorldZRotation(),extended=w:isExtendedPlacement(),ignoreRemove=w:isIgnoreRemoveSandbox()}
end
function F.snapshot(s)
 local p=s.player;local root=p:getInventory();local row={case=s.ids.case,actor=p:getOnlineID(),items={},primary=id(p:getPrimaryHandItem()),secondary=id(p:getSecondaryHandItem()),position={x=p:getX(),y=p:getY(),z=p:getZ()}}
 for _,name in ipairs({'front','decoy','tail'})do
  local item=F.find(s,name);if not item then return end
  local inRoot=root:getItemById(item:getID())==item and item:getContainer()==root
  local world=pose(item)
  assert(not(inRoot and world),'exact item duplicated in inventory and world')
  row.items[name]={id=item:getID(),type=item:getFullType(),root=inRoot,pose=world,condition=item:getCondition(),favorite=item:isFavorite(),count=item:getCount(),pages=item:getAlreadyReadPages(),characterPages=name~='decoy'and p:getAlreadyReadPages(item:getFullType())or false,total=item:getNumberOfPages()}
 end;return row
end
function F.prepare(player,case,target,proof,previous)
 assert(not isClient()and P.atCentered(player,target),'floor-book authority placement missing')
 assert(case=='return-success'or case=='out-of-range','unexpected floor-book case')
 if previous then F.dispose(previous)end
 assert(not player:hasTrait(CharacterTrait.DISORGANIZED),'native book return excluded for Disorganized')
 local square=assert(getCell():getGridSquare(target.x,target.y,target.z));local escape
 for dx=-5,5 do for dy=-5,5 do
  if math.max(math.abs(dx),math.abs(dy))==5 then
   local candidate=getCell():getGridSquare(target.x+dx,target.y+dy,target.z)
   if candidate and candidate:isFree(false)and not candidate:getRoom()then escape=escape or{x=candidate:getX(),y=candidate:getY(),z=candidate:getZ()}end
  end
 end end
 assert(escape,'floor-book native walk destination unavailable')
 local ids={case=case,actor=player:getOnlineID(),placement=P.target(target),placementProof=proof,escape=escape,items={}}
 local s={player=player,ids=ids}
 for _,name in ipairs({'front','decoy','tail'})do
  local kind=name=='tail'and'Base.BookCooking1'or'Base.BookCarpentry1';local item=assert(instanceItem(kind));item:setFavorite(false)
  local total=item:getNumberOfPages();local initial=total-2;item:setAlreadyReadPages(name=='decoy'and 0 or initial)
  if name=='tail'then player:getInventory():AddItem(item);if isServer()then sendAddItemToContainer(player:getInventory(),item)end
  else
   item:setWorldZRotation(name=='front'and 37 or 149)
   square:AddWorldInventoryItem(item,name=='front'and .23 or .76,name=='front'and .34 or .68,0,false)
   local world=assert(item:getWorldItem())
   if name=='front'and case=='return-success'then
    item:setWorldXRotation(23);item:setWorldYRotation(17);world:setOffX(0)
   end
   world:setExtendedPlacement(name=='front');world:setIgnoreRemoveSandbox(name=='decoy')
   if isServer()then world:transmitCompleteItemToClients()end
  end
  ids.items[name]={id=item:getID(),type=kind,x=target.x,y=target.y,z=target.z,total=total,initial=name=='decoy'and 0 or initial}
  if name~='decoy'then player:setAlreadyReadPages(kind,initial)end
 end
 player:setPerkLevelDebug(Perks.Woodwork,0);player:setPerkLevelDebug(Perks.Cooking,0)
 ids.baseline=assert(F.snapshot(s));return s
end
function F.resolve(player,ids)
 local s={player=player,ids=ids};local actual=F.snapshot(s);if not actual then return end
 if not P.atCentered(player,ids.placement)then return end
 for _,name in ipairs({'front','decoy','tail'})do local item=F.find(s,name)
  if not item or item:getFullType()~=ids.items[name].type then return end
  if name~='decoy'then item:setAlreadyReadPages(ids.items[name].initial);player:setAlreadyReadPages(item:getFullType(),ids.items[name].initial)end
 end
 player:setPerkLevelDebug(Perks.Woodwork,0);player:setPerkLevelDebug(Perks.Cooking,0)
 local row=F.snapshot(s)
 for _,name in ipairs({'front','decoy','tail'})do if not F.same(row.items[name],ids.baseline.items[name])then return end end
 if row.primary~=ids.baseline.primary or row.secondary~=ids.baseline.secondary then return end
 return s
end
function F.observeAuthority(s)
 if not s or s.borrowedAuthority then return end
 assert(not isClient(),'replica cannot issue authority pickup receipt')
 local row=F.snapshot(s);if not row or not row.items.front.root then return end
 s.borrowedAuthority={at=getTimestampMs(),authority=true,snapshot=row};return s.borrowedAuthority
end
function F.verify(s)
 local row=F.snapshot(s);if not row then return end
 local ids=s.ids;local original=ids.baseline
 if row.actor~=ids.actor or row.primary~=original.primary or row.secondary~=original.secondary then return end
 if not F.same(row.items.decoy,original.items.decoy)then return end
 for _,name in ipairs({'front','tail'})do local item=row.items[name];local base=original.items[name]
  if item.id~=base.id or item.type~=base.type or item.condition~=base.condition or item.favorite~=base.favorite or item.count~=base.count or item.total~=base.total or item.pages~=base.total or item.characterPages~=base.total then return end
 end
 if row.items.tail.root~=true or row.items.tail.pose~=false then return end
 if ids.case=='return-success'then
  if row.items.front.root~=false or not F.same(row.items.front.pose,original.items.front.pose)then return end
 elseif not row.items.front.root or row.items.front.pose~=false or math.max(math.abs(row.position.x-ids.placement.x-.5),math.abs(row.position.y-ids.placement.y-.5))<4 then return end
 if not isClient()and not s.borrowedAuthority then return end
 row.authority=not isClient();if not isClient()then row.borrowedAuthority=s.borrowedAuthority end;return row
end
function F.dispose(s)
 assert(not isClient(),'floor-book cleanup must be authoritative')
 for _,name in ipairs({'front','decoy','tail'})do local item=assert(F.find(s,name));local world=item:getWorldItem()
  if world and world:getSquare()and world:getSquare():getWorldObjects():contains(world)then
   local sq=world:getSquare();sq:transmitRemoveItemFromSquare(world);if sq:getWorldObjects():contains(world)then sq:removeWorldObject(world)end;item:setWorldItem(nil)
  else local root=s.player:getInventory();assert(root:getItemById(item:getID())==item);root:Remove(item);if isServer()then sendRemoveItemFromContainer(root,item)end end
 end
end
return F
