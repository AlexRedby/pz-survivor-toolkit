-- Authority setup only. Body observation/verification never repairs paid gear.
local F={};local P=require 'QueueEnergyPlacement';local Layout=require 'QueueVehicleServiceLayout'
local function id(item)return item and item:getID()or false end
function F.same(a,b)
 if type(a)~=type(b)then return false end;if type(a)~='table'then return a==b end
 for k,v in pairs(a)do if not F.same(v,b[k])then return false end end
 for k in pairs(b)do if a[k]==nil then return false end end;return true
end
function F.find(p,wanted)return p:getInventory():getItemById(wanted)end
function F.layout(p,case)
 if not F.layoutState or F.layoutState.case~=case then F.layoutState={case=case}end
 local layout=Layout.forWreck(F.layoutState,p,case);if layout then F.vehicle=F.layoutState.vehicle end;return layout
end
function F.square(ids)return getCell():getGridSquare(ids.target.x,ids.target.y,ids.target.z)end
local function drops(ids)
 local square=F.square(ids);if not square then return end;local rows={};local values=square:getWorldObjects()
 for n=0,values:size()-1 do local object=values:get(n);local item=object:getItem()
  rows[#rows+1]={id=id(item),type=item:getFullType(),count=item:getCount(),x=square:getX(),y=square:getY(),z=square:getZ()}
 end;table.sort(rows,function(a,b)return a.id<b.id end);return rows
end
function F.snapshot(state)
 local p,s=state.player,state.ids;local root=p:getInventory();local bag=F.find(p,s.items.bag.id);if not bag then return end
 local rows={};for name,spec in pairs(s.items)do local item=F.find(p,spec.id);if not item then return end
  rows[name]={id=id(item),type=item:getFullType(),container=item:getContainer()==root and'root'or item:getContainer()==bag:getItemContainer()and'bag'or'other',
   condition=item:getCondition(),favorite=item:isFavorite(),count=item:getCount(),
   uses=name=='torch'and item:getCurrentUses()or false,amount=name=='torch'and item:getCurrentUsesFloat()or false}
 end
 local worn={};local values=p:getWornItems()
 for n=0,values:size()-1 do local row=values:get(n);worn[#worn+1]={id=id(row:getItem()),location=tostring(row:getLocation())}end
 table.sort(worn,function(a,b)return a.location<b.location end)
 local mask,hat,book=F.find(p,s.items.mask.id),F.find(p,s.items.hat.id),F.find(p,s.items.book.id)
 local vehicle=state.vehicle;if not vehicle then return end
 return {case=s.case,items=rows,worn=worn,hatWorn=p:getWornItems():contains(hat),maskWorn=p:getWornItems():contains(mask),bagWorn=p:getWornItems():contains(bag),
  hatReference=not p:getWornItems():contains(hat)or p:getWornItem(hat:getBodyLocation())==hat,
  maskReference=not p:getWornItems():contains(mask)or p:getWornItem(mask:getBodyLocation())==mask,
  primary=id(p:getPrimaryHandItem()),secondary=id(p:getSecondaryHandItem()),pages=book:getAlreadyReadPages(),totalPages=book:getNumberOfPages(),
  vehicle={trackedId=s.vehicleId,script=vehicle:getScriptName(),removed=vehicle:isRemovedFromWorld(),inCell=getCell():getVehicles():contains(vehicle),lookupSame=getVehicleById(s.vehicleId)==vehicle},drops=drops(s)}
end
function F.dispose(state)
 assert(state.verified,'unverified wreck fixture cleanup');local p,s=state.player,state.ids
 for _,row in ipairs(state.final.drops)do local square=F.square(s);local values=square:getWorldObjects()
  for n=values:size()-1,0,-1 do local object=values:get(n);if object:getItem():getID()==row.id then square:transmitRemoveItemFromSquare(object)end end
 end
 local owned={};for name,spec in pairs(s.items)do if name~='bag'then owned[#owned+1]=spec end end;owned[#owned+1]=s.items.bag
 for _,spec in ipairs(owned)do local item=F.find(p,spec.id)
  if item then
   if p:getWornItems():contains(item)then p:removeWornItem(item,false);if isServer()then sendClothing(p,item:IsClothing()and item:getBodyLocation()or item:canBeEquipped(),nil)end end
   if p:getPrimaryHandItem()==item then p:setPrimaryHandItem(nil)end;if p:getSecondaryHandItem()==item then p:setSecondaryHandItem(nil)end
   local container=item:getContainer();container:Remove(item);if isServer()then sendRemoveItemFromContainer(container,item)end
  end
 end
 if not state.vehicle:isRemovedFromWorld()then state.vehicle:permanentlyRemove()end
end
function F.prepare(p,case,layout,proof,previous)
 assert(not isClient()and P.at(p,layout.placement),'native wreck authority placement differs');if previous then F.dispose(previous)end
 local vehicle=assert(F.vehicle);assert(vehicle:getScriptName()=='Base.CarNormalBurnt'and vehicle:getId()==layout.vehicleId and not vehicle:isRemovedFromWorld(),'wrong stock wreck target')
 local root=p:getInventory();local ids={case=case,stop=case=='force-stop',actor=p:getOnlineID(),vehicleId=layout.vehicleId,script=layout.script,target=layout.target,placement=layout.placement,placementProof=proof,items={},duration=800}
 local function seed(name,kind,container)local item=assert((container or root):AddItem(kind));item:setFavorite(true);ids.items[name]={id=id(item),type=kind};return item end
 local bag=seed('bag','Base.Bag_Military');bag:getItemContainer():setExplored(true)
 local torch=seed('torch','Base.BlowTorch',bag:getItemContainer());torch:setCurrentUses(torch:getMaxUses());assert(torch:getCurrentUses()==10 and torch:getMaxUses()==10 and torch:isKeepOnDeplete())
 local mask=seed('mask','Base.WeldingMask',bag:getItemContainer());local hat=seed('hat','Base.Hat_CrashHelmetFULL')
 local primary=seed('primary','Base.Hammer');local secondary=seed('secondary','Base.Screwdriver');local book=seed('book','Base.BookMechanic1')
 book:setAlreadyReadPages(book:getNumberOfPages()-1);p:setAlreadyReadPages(book:getFullType(),book:getNumberOfPages()-1)
 p:setPerkLevelDebug(Perks.Mechanics,0);p:setPerkLevelDebug(Perks.MetalWelding,0)
 local remove={};local worn=p:getWornItems()
 for n=0,worn:size()-1 do local row=worn:get(n);local slot=tostring(row:getLocation()):lower();if slot:find('hat',1,true)or slot:find('head',1,true)or slot:find('mask',1,true)then remove[#remove+1]={item=row:getItem(),location=row:getLocation()}end end
 for _,row in ipairs(remove)do p:removeWornItem(row.item,false);if isServer()then sendClothing(p,row.location,nil)end end
 p:setWornItem(bag:canBeEquipped(),bag);p:setWornItem(hat:getBodyLocation(),hat);p:setPrimaryHandItem(primary);p:setSecondaryHandItem(secondary)
 ids.hatLocation=tostring(hat:getBodyLocation());ids.maskLocation=tostring(mask:getBodyLocation());ids.bagLocation=tostring(bag:canBeEquipped())
 if isServer()then sendAddItemToContainer(root,bag);for _,spec in pairs(ids.items)do local item=F.find(p,spec.id);if item~=bag and item:getContainer()==root then sendAddItemToContainer(root,item)end end;sendClothing(p,bag:canBeEquipped(),bag);sendClothing(p,hat:getBodyLocation(),hat);sendEquip(p)end
 local state={player=p,ids=ids,vehicle=vehicle};ids.baseline=assert(F.snapshot(state));assert(#ids.baseline.drops==0,'wreck target floor was not clean');return state
end
local resolved
function F.resolve(p,ids)
 local vehicle=isClient()and getVehicleById(ids.vehicleId)or F.vehicle;if not vehicle then return end
 local state={player=p,ids=ids,vehicle=vehicle};local actual=F.snapshot(state)
 if not actual then
  local missing={}
  for name,spec in pairs(ids.items)do if not F.find(p,spec.id)then missing[#missing+1]=name end end
  table.sort(missing);return nil,{missing=missing}
 end
 if isClient() and resolved~=ids then
  local bag=F.find(p,ids.items.bag.id);local hat=F.find(p,ids.items.hat.id);local book=F.find(p,ids.items.book.id)
  p:setWornItem(bag:canBeEquipped(),bag);p:setWornItem(hat:getBodyLocation(),hat)
  p:setPrimaryHandItem(F.find(p,ids.items.primary.id));p:setSecondaryHandItem(F.find(p,ids.items.secondary.id))
  book:setAlreadyReadPages(ids.baseline.pages);p:setAlreadyReadPages(book:getFullType(),ids.baseline.pages)
  p:resetModel();p:updateHandEquips()
  resolved=ids;actual=F.snapshot(state)
 end
 if F.same(actual,ids.baseline)then return state end
 return nil,actual
end
function F.verify(state)
 local v=F.snapshot(state);if not v then return end;local s=state.ids
 if v.vehicle.removed~=not s.stop or v.vehicle.inCell~=s.stop or v.pages~=v.totalPages then return end
 if s.stop then
  if v.hatWorn or not v.maskWorn or v.primary~=s.items.torch.id or v.items.torch.container~='root'or v.items.mask.container~='root'or v.items.torch.uses~=10 then return end
 else
  if not v.hatWorn or v.maskWorn or v.primary~=s.items.primary.id or v.items.torch.container~='bag'or v.items.mask.container~='bag'or v.items.torch.uses~=0 then return end
 end
 state.verified=true;state.final=v;v.authority=not isClient();return v
end
return F
