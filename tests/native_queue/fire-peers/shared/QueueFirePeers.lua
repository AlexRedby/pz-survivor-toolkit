local E=require 'QueueFireExtinguisher'
local J=require 'QueueHealthEvents'
local F={module='FirePeersTest',roles={'client1','client2'},same=E.same,square=E.square}
function F.emit(event,row)print('[FIRE_PEERS] '..event..' '..J.encode(row))end
function F.identity(seed,row)
 row=row or{};row.case=seed.case;row.index=seed.index;row.token=seed.token;return row
end
function F.actor(seed,role)
 for _,a in ipairs(seed.actors)do if a.role==role then return a end end
 error('missing exact fire peer actor')
end
function F.area(seed)
 local rows={}
 for y=seed.origin.y,seed.origin.y+1 do for x=seed.origin.x,seed.origin.x+1 do
  local fire=E.fire({x=x,y=y,z=seed.origin.z});fire.x=x;fire.y=y;fire.z=seed.origin.z;rows[#rows+1]=fire
 end end
 return rows
end
function F.victim(seed)
 local victim=getPlayerByOnlineID(seed.victim)
 if not victim then return{id=seed.victim,present=false,onFire=false}end
 local square=F.square(seed);local found=0
 for i=0,square:getMovingObjects():size()-1 do if square:getMovingObjects():get(i)==victim then found=found+1 end end
 return{id=victim:getOnlineID(),present=found==1,onFire=victim:isOnFire()}
end
function F.snapshot(p,ids,seed)
 local row=E.snapshot(p,ids);row.area=F.area(seed);row.victim=F.victim(seed);return row
end
function F.addLoadout(p,seed)
 local ids={role=p:getUsername(),onlineId=p:getOnlineID(),x=seed.x,y=seed.y,z=seed.z,resources={}}
 local root=p:getInventory()
 local function add(role,kind)
  local item=assert(root:AddItem(kind));ids[role]=item:getID()
  ids.resources[#ids.resources+1]={role=role,id=item:getID(),kind=kind,condition=item:getCondition(),initialUses=0};return item
 end
 local tool=add('tool','Base.Extinguisher');tool:setCurrentUses(3);ids.resources[1].initialUses=3
 local primary=add('oldPrimary','Base.Pen');local secondary=add('oldSecondary','Base.Pencil');local book=add('book','Base.BookCarpentry1')
 p:setPrimaryHandItem(primary);p:setSecondaryHandItem(secondary)
 book:setAlreadyReadPages(book:getNumberOfPages()-1);p:setAlreadyReadPages(book:getFullType(),book:getNumberOfPages()-1)
 for _,entry in ipairs(ids.resources)do sendAddItemToContainer(root,assert(root:getItemById(entry.id)))end
 return ids
end
function F.initialize(p,ids)
 local root=p:getInventory();for _,r in ipairs(ids.resources)do if not root:getItemById(r.id)then return false end end
 p:setPrimaryHandItem(assert(root:getItemById(ids.oldPrimary)));p:setSecondaryHandItem(assert(root:getItemById(ids.oldSecondary)))
 local book=root:getItemById(ids.book);book:setAlreadyReadPages(book:getNumberOfPages()-1);p:setAlreadyReadPages(book:getFullType(),book:getNumberOfPages()-1)
 return true
end
return F
