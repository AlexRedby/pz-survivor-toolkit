local config=require 'QueueTestSelection'
local Placement=require 'QueueEnergyPlacement'
local JSON=require 'QueueHealthEvents'
local F={case='world-food-replacement',module='FoodReplacementTest'}
local function role()return isServer() and 'server' or isClient() and 'client' or 'sp' end
function F.emit(event,value)
 value.suite,value.case,value.kind,value.mode,value.role='food-cooling',F.case,config.kind,config.mode,role()
 print('[FOOD_COOLING_TEST] '..event..' '..JSON.encode(value))
end
local function sortedIds(container)
 local result={}
 local items=container:getItems()
 for i=0,items:size()-1 do result[#result+1]=items:get(i):getID() end
 table.sort(result)
 return result
end
local function equal(a,b)
 if #a~=#b then return false end
 for i,id in ipairs(a) do if b[i]~=id then return false end end
 return true
end
local function square(target,dx)
 return getCell():getGridSquare(target.x+dx,target.y,target.z)
end
local function crateAt(identity)
 local at=square(identity,0)
 if not at or identity.index<0 or identity.index>=at:getObjects():size() then return end
 local object=at:getObjects():get(identity.index)
 if object and object:getModData().FoodReplacementFixture==identity.marker then return object end
end
local function seedBook(player,kind,remaining)
 local item=assert(player:getInventory():AddItem(kind))
 local total=item:getNumberOfPages()
 assert(total>remaining)
 local pages=total-remaining
 item:setAlreadyReadPages(pages);player:setAlreadyReadPages(kind,pages)
 if isServer() then sendAddItemToContainer(player:getInventory(),item) end
 return {id=item:getID(),type=kind,pages=pages,total=total}
end
function F.prepare(player,origin,proof)
 assert(not isClient() and Placement.at(player,origin))
 local root=player:getInventory()
 local target=assert(square(origin,1))
 assert(target:isFree(false) and target:getSpecialObjects():isEmpty(),'occupied test crate square')
 local crate=IsoThumpable.new(getCell(),target,'carpentry_01_16',false,{})
 crate:setBlockAllTheSquare(true);crate:setIsContainer(true)
 local storage=assert(crate:getContainer())
 storage:setType('crate');storage:setCapacity(100);storage:setExplored(true)
 local marker='food-replacement:'..getTimestampMs()
 crate:getModData().FoodReplacementFixture=marker
 target:AddSpecialObject(crate)
 local ice=assert(storage:AddItem('Base.Icecream'))
 assert(not ice:isCookable() and ice:getReplaceOnRotten()=='Base.IcecreamMelted')
 ice:setAge(.1);ice:setLastAged(getGameTime():getWorldAgeHours())
 local control=assert(storage:AddItem('Base.Cereal'));assert(not control:getReplaceOnRotten())
 local ids={origin=origin,proof=proof,crate={x=target:getX(),y=target:getY(),z=target:getZ(),index=crate:getObjectIndex(),marker=marker},
    ice=ice:getID(),control=control:getID(),remaining=control:getHungChange(),originalRoot=sortedIds(root)}
 ids.anchor=seedBook(player,'Base.BookCarpentry1',5)
 ids.tail=seedBook(player,'Base.BookCooking1',1)
 if isServer() then crate:transmitCompleteItemToClients();crate:transmitModData() end
 return {player=player,ids=ids,crate=crate,storage=storage,root=root}
end
function F.resolve(player,ids)
 local crate=crateAt(ids.crate)
 if not crate then return end
 local s={player=player,ids=ids,crate=crate,storage=crate:getContainer(),root=player:getInventory()}
 if not s.storage or not s.storage:getItemById(ids.ice) or not s.storage:getItemById(ids.control) then return end
 for _,book in ipairs({ids.anchor,ids.tail}) do
  local item=s.root:getItemById(book.id)
  if not item then return end
  assert(item:getFullType()==book.type and item:getAlreadyReadPages()==book.pages)
  player:setAlreadyReadPages(book.type,book.pages)
 end
 return s
end
function F.snapshot(s)
 assert(crateAt(s.ids.crate)==s.crate and s.crate:getContainer()==s.storage and Placement.at(s.player,s.ids.origin))
 local ice,control,endpoint,melted
 for _,entry in ipairs({{name='crate',container=s.storage},{name='root',container=s.root}}) do
  local items=entry.container:getItems()
  for i=0,items:size()-1 do
   local item=items:get(i)
   local id,kind=item:getID(),item:getFullType()
   if id==s.ids.ice then assert(not ice and kind=='Base.Icecream');ice=entry.name
   elseif id==s.ids.control then assert(not control and kind=='Base.Cereal');control,endpoint=item,entry.name
   elseif kind=='Base.IcecreamMelted' and entry.name=='crate' then assert(not melted);melted=id end
  end
 end
 local tail=assert(s.root:getItemById(s.ids.tail.id))
 return {ice=ice or false,control=s.ids.control,controlLocation=endpoint or false,
    controlHunger=control and control:getHungChange() or false,melted=melted or false,
    crateIds=sortedIds(s.storage),rootIds=sortedIds(s.root),pages=tail:getAlreadyReadPages(),
    characterPages=s.player:getAlreadyReadPages(s.ids.tail.type),
    temperature=s.storage:getTemperature(),customTemperature=s.storage:getCustomTemperature()}
end
function F.arm(s)
 assert(not isClient() and not s.armed)
 local before=F.snapshot(s);assert(before.ice=='crate' and before.controlLocation=='crate' and not before.melted)
 local ice=assert(s.storage:getItemById(s.ids.ice))
 local world=getGameTime():getWorldAgeHours()
 local cutoff=ice:getOffAgeMax()
 assert(cutoff>0 and cutoff<1000000000)
 ice:setAge(cutoff-.0125);ice:setLastAged(world)
 s.armed={id=ice:getID(),age=ice:getAge(),cutoff=cutoff,world=world}
 return s.armed
end
function F.pickup(s)
 local value=F.snapshot(s)
 if value.controlLocation=='root' and value.controlHunger==s.ids.remaining then return value end
end
function F.verify(s)
 local value=F.snapshot(s)
 if value.ice or not value.melted or value.melted==s.ids.ice or value.melted==s.ids.control
    or value.controlLocation~='crate' or value.controlHunger~=s.ids.remaining
    or value.pages~=s.ids.tail.total or value.characterPages~=s.ids.tail.total then return end
 local expected={value.melted,s.ids.control};table.sort(expected)
 if not equal(value.crateIds,expected) then return end
 local root={s.ids.anchor.id,s.ids.tail.id}
 for _,id in ipairs(s.ids.originalRoot) do root[#root+1]=id end
 table.sort(root)
 if not equal(value.rootIds,root) then return end
 s.verified=value
 return value
end
function F.cleanup(s)
 assert(not isClient() and s.verified and F.verify(s))
 for _,book in ipairs({s.ids.anchor,s.ids.tail}) do
  local item=assert(s.root:getItemById(book.id))
  assert(item:getFullType()==book.type)
  s.root:Remove(item)
  if isServer() then sendRemoveItemFromContainer(s.root,item) end
 end
 local tile=assert(s.crate:getSquare())
 tile:transmitRemoveItemFromSquare(s.crate)
 if s.crate:getObjectIndex()>=0 then s.crate:removeFromWorld();s.crate:removeFromSquare() end
 return {rootIds=sortedIds(s.root),crateAbsent=not crateAt(s.ids.crate)}
end
function F.cleaned(player,ids)
 return not crateAt(ids.crate) and equal(sortedIds(player:getInventory()),ids.originalRoot)
end
function F.complete()
 F.emit('COMPLETE',{phases=1,restored=true})
end
return F
