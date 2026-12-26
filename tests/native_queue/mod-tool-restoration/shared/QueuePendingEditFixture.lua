local F={}
local function skills(actor)
 for _,perk in ipairs({Perks.Woodwork,Perks.Doctor})do actor:setPerkLevelDebug(perk,0)end
end
function F.seed(actor)
 local readers,root={},actor:getInventory()
 for _,kind in ipairs({'Base.BookCarpentry1','Base.BookFirstAid1'})do
  local book=assert(root:AddItem(kind));local pages=book:getNumberOfPages()
  assert(pages>1,'native skill book has no reading duration')
  book:setAlreadyReadPages(pages-1);actor:setAlreadyReadPages(kind,pages-1)
  readers[#readers+1]={id=book:getID(),type=kind,pages=pages}
  if isServer()then sendAddItemToContainer(root,book)end
 end
 skills(actor)
 return readers
end
function F.resolve(actor,readers)
 if not readers then return true end
 local root=actor:getInventory()
 for _,reader in ipairs(readers)do
  local book=root:getItemById(reader.id)
  if not book or book:getContainer()~=root or book:getFullType()~=reader.type or book:getAlreadyReadPages()~=reader.pages-1 then return false end
  actor:setAlreadyReadPages(reader.type,reader.pages-1)
 end
 skills(actor)
 return true
end
function F.dispose(actor,readers)
 local root=actor:getInventory()
 for _,reader in ipairs(readers or{})do
  local book=assert(root:getItemById(reader.id))
  assert(book:getContainer()==root)
  root:Remove(book)
  if isServer()then sendRemoveItemFromContainer(root,book)end
 end
end
function F.pages(actor,readers)
 local result,root={},actor:getInventory()
 for _,reader in ipairs(readers)do
  local book=assert(root:getItemById(reader.id))
  result[#result+1]=book:getAlreadyReadPages()
 end
 return result
end
function F.edit(actor,readers,editor,kind,selectAction,selected,spare,afterMovedCancel)
 local toolkit=PZSurvivorToolkit;local queue=ISTimedActionQueue.getTimedActionQueue(actor)
 local operations=toolkit.ActionQueueOperations
 local anchors={}
 assert(#queue.queue==0,'pending edit needs an empty setup')
 for _,reader in ipairs(readers)do
  local book=assert(actor:getInventory():getItemById(reader.id))
  local action=ISReadABook:new(actor,book)
  anchors[#anchors+1]=action
  operations.runWith({},ISTimedActionQueue.add,action)
 end
 assert(queue.current==anchors[1]and queue.queue[2]==anchors[2],'native pending anchors differ')
 selectAction()
 local pending=queue.queue[3]
 local afterCancel
 if editor then
  local function checkSelection(action)
   local contract=assert(toolkit.ActionQueuePolicy.inspect(action))
   assert(contract.items[selected] and not contract.items[spare],'pending command selected the wrong input')
  end
  assert(#queue.queue==3 and pending.toolkitWorldOperation==kind,'waiting command added native steps early')
  checkSelection(pending)
  local function moveBeforeReader(command)
   assert(toolkit.ActionQueue.move(queue,command,anchors[2]),'waiting command did not move before the second reader')
   assert(queue.current==anchors[1]and queue.queue[2]==command and queue.queue[3]==anchors[2],'moving command changed the active reader')
   checkSelection(command)
  end
  if afterMovedCancel then moveBeforeReader(pending)end
  assert(toolkit.ActionQueue.cancel(queue,pending)and #queue.queue==2 and queue.current==anchors[1]
   and queue.queue[2]==anchors[2],'waiting command did not cancel atomically')
  if afterMovedCancel then afterCancel=afterMovedCancel()end
  selectAction();local moved=queue.queue[3]
  assert(#queue.queue==3 and moved~=pending and moved.toolkitWorldOperation==kind,'waiting command was not queued again')
  moveBeforeReader(moved)
 else assert(#queue.queue>3 and pending.toolkitWorldOperation~=kind,'queue-off action was deferred')end
 return {queueOn=editor,canceled=editor,moved=editor,activeReader=readers[1].id,waitingReader=readers[2].id,spareId=spare,
  afterCancel=afterCancel}
end
return F
