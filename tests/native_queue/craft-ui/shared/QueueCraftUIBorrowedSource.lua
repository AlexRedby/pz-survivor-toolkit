-- Shared native literature fixture for shelf and exact carried bag sources.
local Shelf=require 'QueueCraftUIShelf'
local F={}
for key,value in pairs(Shelf)do F[key]=value end
function F.floorCase(case)return case=='neat-before-reading-floor'end
function F.nestedCase(case)return case=='neat-before-reading-nested-bag'end
function F.bagCase(case)return case=='neat-before-reading-worn-bag'or F.nestedCase(case)end
function F.isCase(case)return F.bagCase(case)or F.floorCase(case)or Shelf.isCase(case)end
function F.beforeReading(case)return case=='neat-before-reading'or F.isCase(case)end
function F.floorBook(spec)
 local square=getCell():getGridSquare(spec.x,spec.y,spec.z);if not square then return end
 local found
 for i=0,square:getWorldObjects():size()-1 do
  local world=square:getWorldObjects():get(i);local item=world:getItem()
  if item and item:getID()==spec.book then
   assert(not found and item:getWorldItem()==world and world:getItem()==item,'floor book identity duplicated or noncanonical')
   found=item
  end
 end
 return found
end
function F.floorPose(book)
 local world=book and book:getWorldItem();local square=world and world:getSquare()
 if not square or not square:getWorldObjects():contains(world)then return false end
 return {x=square:getX(),y=square:getY(),z=square:getZ(),offX=world:getOffX(),offY=world:getOffY(),offZ=world:getOffZ(),
  rx=book:getWorldXRotation(),ry=book:getWorldYRotation(),rz=book:getWorldZRotation(),
  extended=world:isExtendedPlacement(),persistent=world:isIgnoreRemoveSandbox()}
end
function F.floorEndpoint(player,ids)
 local book=F.floorBook(ids.shelf);local held=player:getInventory():getItemById(ids.book)
 return {bookId=book and book:getID()or false,worldCount=book and 1 or 0,rootCount=held and 1 or 0,
  pose=F.floorPose(book),sameSquare=F.present(ids.shelf,player)}
end
function F.container(source)
 if type(source)=='table'and source.floor then return not isServer()and ISInventoryPage.GetFloorContainer(getPlayer():getPlayerNum())or nil end
 return instanceof(source,'InventoryContainer')and source:getItemContainer()or source:getContainer()
end
function F.present(source,player)
 if type(source)=='table'and source.floor then
  local square=getCell():getGridSquare(source.x,source.y,source.z)
  return square~=nil and player:getCurrentSquare()==square
 end
 if not instanceof(source,'InventoryContainer')then return Shelf.present(source)end
 local root=player:getInventory();local parent=source:getContainer()
 local outer=parent and parent:getContainingItem()
 if outer then
  return instanceof(outer,'InventoryContainer')and outer:getItemContainer()==parent
   and parent:getItemById(source:getID())==source and outer:getContainer()==root
   and root:getItemById(outer:getID())==outer and player:getWornItem(outer:canBeEquipped())==outer
 end
 return parent==root and root:getItemById(source:getID())==source
  and player:getWornItem(source:canBeEquipped())==source
end
function F.object(spec,player)
 if spec.floor then return F.floorBook(spec)and spec or nil end
 if not spec.bag then return Shelf.object(spec)end
 local root=player:getInventory();local bag=root:getItemById(spec.bag)
 local outer=spec.outerBag and root:getItemById(spec.outerBag)or bag
 if bag and outer and instanceof(bag,'InventoryContainer')and instanceof(outer,'InventoryContainer')
  and outer:getContainer()==root and tostring(outer:canBeEquipped())==spec.location
  and bag:getContainer()==(spec.outerBag and outer:getItemContainer()or root)then return bag end
end
function F.prepare(player,case,bags)
 if F.floorCase(case)then
  local square=assert(player:getCurrentSquare());local book=assert(instanceItem('Base.BookCarpentry1'))
  square:AddWorldInventoryItem(book,.23,.34,0,false)
  book:setWorldXRotation(23);book:setWorldYRotation(17);book:setWorldZRotation(37)
  local world=assert(book:getWorldItem());world:setExtendedPlacement(true);world:setIgnoreRemoveSandbox(false)
  local tail=assert(player:getInventory():AddItem('Base.BookMechanic1'))
  tail:setAlreadyReadPages(tail:getNumberOfPages()-1);player:setAlreadyReadPages(tail:getFullType(),tail:getNumberOfPages()-1)
  if isServer()then sendAddItemToContainer(player:getInventory(),tail)end
  local spec={floor=true,x=square:getX(),y=square:getY(),z=square:getZ(),book=book:getID(),
   tail=tail:getID(),variant='normal',pose=F.floorPose(book)}
  return spec,book,spec
 end
 if not F.bagCase(case)then return Shelf.prepare(player,case)end
 local bag=assert(player:getInventory():getItemById(bags[1]));local location=bag:canBeEquipped()
 assert(location and not player:getWornItem(location),'borrowed source bag slot already occupied')
 player:setWornItem(location,bag)
 local outer=bag
 if F.nestedCase(case)then bag=assert(outer:getItemContainer():AddItem('Base.Bag_Schoolbag'))end
 local source=bag:getItemContainer();source:setExplored(true)
 local book=assert(source:AddItem('Base.BookCarpentry1'))
 local tail=assert(player:getInventory():AddItem('Base.BookMechanic1'))
 tail:setAlreadyReadPages(tail:getNumberOfPages()-1);player:setAlreadyReadPages(tail:getFullType(),tail:getNumberOfPages()-1)
 if isServer()then sendAddItemToContainer(player:getInventory(),tail)end
 return bag,book,{bag=bag:getID(),outerBag=F.nestedCase(case)and outer:getID()or nil,
  location=tostring(location),tail=tail:getID(),variant='normal'}
end
function F.cleanup(state)
 if F.floorCase(state.case)then
  local book=assert(F.floorBook(state.shelfSpec),'floor cleanup lost exact original book')
  book:getWorldItem():getSquare():transmitRemoveItemFromSquare(book:getWorldItem());return
 end
 if not F.bagCase(state.case)then Shelf.cleanup(state)end
 -- Bag/book/tool contents are validated together by the ordinary owned-bag cleanup.
end
return F
