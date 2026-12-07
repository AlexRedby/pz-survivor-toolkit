-- Shared native literature fixture for a shelf or an existing directly worn tool bag.
local Shelf=require 'QueueCraftUIShelf'
local F={}
for key,value in pairs(Shelf)do F[key]=value end
function F.bagCase(case)return case=='neat-before-reading-worn-bag'end
function F.isCase(case)return F.bagCase(case)or Shelf.isCase(case)end
function F.beforeReading(case)return case=='neat-before-reading'or F.isCase(case)end
function F.container(source)
 return instanceof(source,'InventoryContainer')and source:getItemContainer()or source:getContainer()
end
function F.present(source,player)
 if not instanceof(source,'InventoryContainer')then return Shelf.present(source)end
 local root=player:getInventory()
 return source:getContainer()==root and root:getItemById(source:getID())==source
  and player:getWornItem(source:canBeEquipped())==source
end
function F.object(spec,player)
 if not spec.bag then return Shelf.object(spec)end
 local bag=player:getInventory():getItemById(spec.bag)
 if bag and instanceof(bag,'InventoryContainer')and bag:getContainer()==player:getInventory()
  and tostring(bag:canBeEquipped())==spec.location then return bag end
end
function F.prepare(player,case,bags)
 if not F.bagCase(case)then return Shelf.prepare(player,case)end
 local bag=assert(player:getInventory():getItemById(bags[1]));local location=bag:canBeEquipped()
 assert(location and not player:getWornItem(location),'borrowed source bag slot already occupied')
 player:setWornItem(location,bag)
 local source=bag:getItemContainer();source:setExplored(true)
 local book=assert(source:AddItem('Base.BookCarpentry1'))
 local tail=assert(player:getInventory():AddItem('Base.BookMechanic1'))
 tail:setAlreadyReadPages(tail:getNumberOfPages()-1);player:setAlreadyReadPages(tail:getFullType(),tail:getNumberOfPages()-1)
 if isServer()then sendAddItemToContainer(player:getInventory(),tail)end
 return bag,book,{bag=bag:getID(),location=tostring(location),tail=tail:getID(),variant='normal'}
end
function F.cleanup(state)
 if not F.bagCase(state.case)then Shelf.cleanup(state)end
 -- Bag/book/tool contents are validated together by the ordinary owned-bag cleanup.
end
return F
