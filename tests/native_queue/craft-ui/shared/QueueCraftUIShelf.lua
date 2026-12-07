-- Disposable adjacent world source for the native literature producer.
local F={}
function F.isCase(case)return case:match('^neat%-before%-reading%-shelf')~=nil end
function F.beforeReading(case)return case=='neat-before-reading'or F.isCase(case)end
function F.object(spec)
 local square=getCell():getGridSquare(spec.x,spec.y,spec.z)
 if not square then return end
 for i=0,square:getObjects():size()-1 do local object=square:getObjects():get(i)
  if object:getObjectIndex()==spec.index and instanceof(object,'IsoThumpable')then return object end
 end
end
function F.present(shelf)
 local square=shelf:getSquare()
 return square~=nil and square:getObjects():contains(shelf)
end
function F.prepare(player,case)
 local square=assert(player:getSquare());local source=assert(getCell():getGridSquare(square:getX(),square:getY()-1,square:getZ()))
 assert(source:getFloor(),'shelf fixture requires an adjacent floor')
 local shelf=IsoThumpable.new(getCell(),source,'furniture_storage_01_8',false,{})
 shelf:setCanPassThrough(true);shelf:setIsContainer(true);shelf:setName('Craft reading fixture');source:AddSpecialObject(shelf)
 local container=assert(shelf:getContainer());container:setType('shelf');container:setCapacity(100);container:setExplored(true)
 local book=assert(container:AddItem('Base.BookCarpentry1'))
 local tail=assert(player:getInventory():AddItem('Base.BookMechanic1'))
 tail:setAlreadyReadPages(tail:getNumberOfPages()-1);player:setAlreadyReadPages(tail:getFullType(),tail:getNumberOfPages()-1)
 if isServer()then sendAddItemToContainer(player:getInventory(),tail)end
 return shelf,book,{x=source:getX(),y=source:getY(),z=source:getZ(),index=shelf:getObjectIndex(),tail=tail:getID(),
  variant=case:sub(-5)=='-full'and'full'or case:sub(-12)=='-unavailable'and'unavailable'or'normal'}
end
function F.block(state)
 assert(F.isCase(state.case)and not state.shelfIntervention,'unexpected shelf intervention')
 local root=state.player:getInventory();local book=assert(root:getItemById(state.book));local shelf=assert(state.shelf)
 local source=shelf:getContainer();local pages=book:getAlreadyReadPages()
 assert(book:getContainer()==root and F.present(shelf)and pages>state.reading.initialPages and pages<state.reading.total,
  'shelf intervention missed native resumed reading')
 assert(source:hasRoomFor(state.player,book)and not book:isFavorite(),'shelf was already ineligible')
 local variant=state.shelfSpec.variant
 if variant=='full'then source:setCapacity(0)
 elseif variant=='unavailable'then shelf:getSquare():transmitRemoveItemFromSquare(shelf)
 else error('normal shelf cannot be blocked')end
 state.shelfIntervention={variant=variant,bookRoot=true,pages=pages,sourcePresent=F.present(shelf),
  roomBefore=true,roomAfter=F.present(shelf)and source:hasRoomFor(state.player,book)or false,authority=true}
 return state.shelfIntervention
end
function F.cleanup(state)
 if not state.shelf then return end
 if F.present(state.shelf)then
  local source=state.shelf:getContainer();local values=source:getItems()
  assert(values:size()==(state.shelfSpec.variant=='normal'and 1 or 0),'shelf cleanup found foreign contents')
  if values:size()==1 then assert(values:get(0):getID()==state.book,'shelf cleanup book changed')end
  state.shelf:getSquare():transmitRemoveItemFromSquare(state.shelf)
 end
end
return F
