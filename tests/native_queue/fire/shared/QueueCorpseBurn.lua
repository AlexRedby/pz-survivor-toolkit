-- Real stock human corpse, carried borrowed supplies and native corpse ignition.
local F={cases={['corpse-burn']={},['corpse-burn-last-starter']={last=true},
 ['corpse-burn-stop']={stop=true},['corpse-burn-no-fire']={noFire=true}}}
local J=require 'QueueHealthEvents'
function F.same(a,b)
 if type(a)~=type(b)then return false end
 if type(a)=='number'then return math.abs(a-b)<=.00001 end
 if type(a)~='table'then return a==b end
 for k,v in pairs(a)do if not F.same(v,b[k])then return false end end
 for k in pairs(b)do if a[k]==nil then return false end end;return true
end
local sessions={}
function F.square(ids)return getCell():getGridSquare(ids.x,ids.y,ids.z)end
function F.corpse(ids)
 local sq=F.square(ids);local list=sq and sq:getStaticMovingObjects()
 if list then for i=0,list:size()-1 do local body=list:get(i)
  if instanceof(body,'IsoDeadBody')and body:getObjectIDAsLong()==ids.corpse then return body end
 end end
end
local function count(container,id)
 local total=0;for i=0,container:getItems():size()-1 do local item=container:getItems():get(i)
  if item:getID()==id then total=total+1 end
  if instanceof(item,'InventoryContainer')then total=total+count(item:getItemContainer(),id)end
 end;return total
end
function F.snapshot(p,ids)
 local root=p:getInventory();local bag=root:getItemById(ids.bag);local sq=F.square(ids)
 if not bag or not sq then return end
 local resources={}
 for _,entry in ipairs(ids.resources)do local item=root:getItemById(entry.id);local fluid=item and item:getFluidContainer()
  resources[#resources+1]={id=entry.id,kind=entry.kind,count=count(root,entry.id),
   location=not item and'absent'or item:getContainer()==root and'root'or item:getContainer()==bag:getItemContainer()and'bag'or'other',
   condition=item and item:getCondition()or false,uses=item and instanceof(item,'DrainableComboItem')and item:getCurrentUses()or 0,
   amount=fluid and fluid:getAmount()or 0}
 end
 local fires={};for i=0,sq:getObjects():size()-1 do local object=sq:getObjects():get(i)
  if instanceof(object,'IsoFire')and not object:isPermanent()then fires[#fires+1]=object:getObjectIndex()end
 end
 local body=F.corpse(ids);local book=root:getItemById(ids.book)
 return{corpse=body and body:getObjectIDAsLong()or false,resources=resources,
  fire={objects=fires,water=sq:has(IsoFlagType.water)},
  bagWorn=p:getWornItems():contains(bag),primary=p:getPrimaryHandItem()and p:getPrimaryHandItem():getID()or false,
  secondary=p:getSecondaryHandItem()and p:getSecondaryHandItem():getID()or false,
  tailRead=book~=nil and book:getAlreadyReadPages()==book:getNumberOfPages()}
end
function F.initializeLoadout(p,ids)
 local root=p:getInventory();local bag=assert(root:getItemById(ids.bag))
 p:setWornItem(bag:canBeEquipped(),bag);p:setPrimaryHandItem(assert(root:getItemById(ids.oldPrimary)))
 p:setSecondaryHandItem(assert(root:getItemById(ids.oldSecondary)))
 local book=assert(root:getItemById(ids.book));book:setAlreadyReadPages(book:getNumberOfPages()-1)
 p:setAlreadyReadPages(book:getFullType(),book:getNumberOfPages()-1)
 -- Deliberate native CanAddFire rejection, independently set on each owned replica.
 -- No method, return value or burn completion is replaced by the fixture.
 if F.cases[ids.case].noFire then F.square(ids):getProperties():set(IsoFlagType.water)end
 if isClient()then sendClothing(p,bag:canBeEquipped(),bag);sendEquip(p)end
end
function F.expected(ids,stage,fire,corpse)
 local spec=F.cases[ids.case];local before=stage=='before';local paid=not before and not spec.stop
 local restore=paid and not spec.noFire and stage~='effect'
 local value={corpse=ids.corpse,resources={},fire=fire or ids.baseline.fire,bagWorn=true,
  primary=ids.starter,secondary=ids.petrol,tailRead=stage=='after'and not spec.stop}
 if before or restore then value.primary=ids.oldPrimary;value.secondary=ids.oldSecondary end
 -- Stock Burn removes the exact body after ten burning seconds; cleanup/read may outlast it.
 if not before and not spec.stop and not spec.noFire and stage~='effect'and corpse==false then value.corpse=false end
 if paid and spec.last and not restore then value.primary=false end
 for _,entry in ipairs(ids.resources)do local spent=paid and spec.last and entry.role=='starter'
  local supply=entry.role=='starter'or entry.role=='petrol'
  value.resources[#value.resources+1]={id=entry.id,kind=entry.kind,count=spent and 0 or 1,
   location=spent and'absent'or supply and(before or restore)and'bag'or'root',
   condition=entry.condition,uses=entry.initialUses-(paid and entry.role=='starter'and 1 or 0),
   amount=entry.initialAmount-(paid and entry.role=='petrol'and ids.petrolDebit or 0)}
  if spent then value.resources[#value.resources].condition=false end
 end
 return value
end
local function dispose(s)
 assert(s.verified,'unverified corpse burn cleanup');local p,ids=s.player,s.ids;local sq=assert(F.square(ids))
 if #s.final.fire.objects>0 then if isServer()then stopFire(sq)else sq:stopFire()end end
 local body=F.corpse(ids);if body then sq:removeCorpse(body,false)end
 if F.cases[ids.case].noFire then sq:getProperties():unset(IsoFlagType.water)end
 local root=p:getInventory();local bag=assert(root:getItemById(ids.bag))
 p:setPrimaryHandItem(nil);p:setSecondaryHandItem(nil);p:removeWornItem(bag,false)
 for _,entry in ipairs(ids.resources)do if entry.role~='bag'then local item=root:getItemById(entry.id)
  if item then local container=item:getContainer();container:Remove(item);if isServer()then sendRemoveItemFromContainer(container,item)end end
 end end
 assert(bag:getItemContainer():getItems():isEmpty(),'foreign corpse burn bag contents')
 root:Remove(bag)
 if isServer()then sendClothing(p,bag:canBeEquipped(),nil);sendRemoveItemFromContainer(root,bag);sendEquip(p)end
end
function F.prepare(p,case,target,proof,trial)
 assert(not isClient());local previous=sessions[p:getUsername()]
 if previous then dispose(previous);sessions[p:getUsername()]=nil end
 local spec=assert(F.cases[case]);assert(trial==1)
 local origin=require('QueueFirePlacement').authority(p,case,trial,target,proof)
 p:setGodMod(true);p:setGhostMode(true)
 local ids={case=case,trial=1,placement=origin,x=origin.x+1,y=origin.y,z=origin.z,
  editor=not spec.last,actionType='ISBurnCorpseAction',nativeDuration=110,petrolDebit=ZomboidGlobals.BurnCorpsePetrolAmount,resources={}}
 assert(ids.petrolDebit==.1,'native corpse burn petrol debit changed')
 local sq=assert(F.square(ids));assert(sq:getFloor()and sq:isFree(false)and p:getSquare():canReachTo(sq)
  and sq:getStaticMovingObjects():isEmpty()and not sq:has(IsoFlagType.water)and not sq:haveFire(),'corpse burn square unavailable')
 -- Exact native Tests.burn_corpse seed; AddWorldInventoryItem converts this stock item to IsoDeadBody.
 sq:AddWorldInventoryItem(assert(instanceItem('Base.CorpseMale')),.5,.5,0)
 local list=sq:getStaticMovingObjects();assert(list:size()==1,'native corpse seed differs')
 local body=list:get(0);assert(instanceof(body,'IsoDeadBody')and not body:isAnimal()and body:getStaticMovingObjectIndex()>=0,'native human corpse missing')
 ids.corpse=body:getObjectIDAsLong()
 local root=p:getInventory();assert(not root:getFirstTagRecurse(ItemTag.START_FIRE)and not root:containsTypeRecurse('Matches')
  and not root:containsTypeRecurse('Lighter'),'foreign fire starter would obscure exact native selection')
 local function add(role,kind,container)
  local item=assert((container or root):AddItem(kind));ids[role]=item:getID()
  ids.resources[#ids.resources+1]={role=role,id=item:getID(),kind=kind,condition=item:getCondition(),initialUses=0,initialAmount=0}
  return item
 end
 local bag=add('bag','Base.Bag_Schoolbag');bag:getItemContainer():setExplored(true)
 local starter=add('starter','Base.Matches',bag:getItemContainer());starter:setCurrentUses(spec.last and 1 or 2)
 ids.resources[#ids.resources].initialUses=starter:getCurrentUses()
 local petrol=add('petrol','Base.PetrolCan',bag:getItemContainer());local fluid=assert(petrol:getFluidContainer());fluid:Empty();fluid:addFluid(Fluid.Petrol,2)
 ids.resources[#ids.resources].initialAmount=fluid:getAmount()
 add('oldPrimary','Base.Pen');add('oldSecondary','Base.Pencil');add('book','Base.BookCarpentry1')
 F.initializeLoadout(p,ids);ids.baseline=assert(F.snapshot(p,ids))
 assert(ids.baseline.corpse==ids.corpse and #ids.baseline.fire.objects==0,'corpse burn baseline differs')
 if isServer()then
  -- Native AddWorldInventoryItem already sends the converted corpse to Host clients.
  sendAddItemToContainer(root,bag)
  for _,entry in ipairs(ids.resources)do local item=assert(root:getItemById(entry.id));if item~=bag and item:getContainer()==root then sendAddItemToContainer(root,item)end end
  sendClothing(p,bag:canBeEquipped(),bag);sendEquip(p)
 end
 sessions[p:getUsername()]={ids=ids,player=p}
 print('[FIRE_TEST] PREPARED '..J.encode(ids));return ids
end
function F.verify(p,case)
 local s=assert(sessions[p:getUsername()]);assert(s.ids.case==case and not s.verified)
 local value=F.snapshot(p,s.ids);local spec=F.cases[case]
 if not value then return nil,'corpse burn snapshot missing'end
 if #value.fire.objects~=((spec.stop or spec.noFire)and 0 or 1)
  or value.fire.water~=(spec.noFire==true)then return nil,'native corpse ignition differs'end
 if not F.same(value,F.expected(s.ids,'after',value.fire,value.corpse))then return nil,'corpse burn exact authority resources/grips/reader differ '..J.encode(value)end
 s.verified=true;s.final=value
 local result={case=case,trial=1,before=s.ids.baseline,after=value,authority=not isClient()}
 print('[FIRE_TEST] AUTHORITY '..J.encode(result));return result
end
return F
