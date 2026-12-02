local Fixture=assert(loadfile(ProjectRoot..'/tests/native_queue/craft/shared/QueueCraftFixture.lua'))()
instanceof=function(item,class) return class=='InventoryContainer' and item.bag end
local function container()
 local c={items={}}
 function c:getItems()
  return {size=function() return #self.items end,get=function(_,index) return self.items[index+1] end}
 end
 function c:getItemById(id)
  for _,item in ipairs(self.items) do
   if item:getID()==id then return item end
   if item.bag then local found=item:getItemContainer():getItemById(id);if found then return found end end
  end
 end
 return c
end
local function item(c,id,kind)
 local value={id=id,container=c,condition=10}
 function value:getID() return self.id end
 function value:getFullType() return kind end
 function value:getContainer() return self.container end
 function value:getCondition()return self.condition end
 c.items[#c.items+1]=value;return value
end
local function move(value, destination)
 local items = value:getContainer().items
 for i, current in ipairs(items) do
  if current == value then
   table.remove(items, i)
   destination.items[#destination.items + 1] = value
   value.container = destination
   return
  end
 end
 error('test inventory does not contain the item being moved')
end
local root=container()
local state={root=root,player={getInventory=function() return root end},bags={},tools={},outputs=0}
for i,kind in ipairs({'Base.Hammer','Base.Saw'}) do
 local bag=item(root,i,'Base.Bag_Schoolbag');bag.bag=true
 local source=container();bag.getItemContainer=function() return source end
 state.bags[i]=bag;state.tools[i]=item(source,10+i,kind)
end
state.material={getID=function() return 20 end}
state.book=item(root,21,'Base.BookCarpentry1');state.book.pages=100
state.book.getNumberOfPages=function() return 100 end
state.book.getAlreadyReadPages=function(self) return self.pages end
local output=item(root,22,'Base.WoodenStick2')
assert(root:getItemById(11)==state.tools[1],'fixture must model native recursive lookup')
local result=assert(Fixture.verify(state))
assert(result.consumed==1 and result.outputs==1 and result.toolsReturned==2 and result.tailRead)
local source=state.bags[2]:getItemContainer()
local duplicate=item(source,11,'Base.Hammer')
local outcome,reason=Fixture.verify(state)
assert(not outcome and reason=='borrowed tool identity duplicated')
table.remove(source.items)
state.tools[1].container=root
assert(not Fixture.verify(state),'a nested lookup cannot prove direct container ownership')
state.tools[1].container=state.bags[1]:getItemContainer()
local material=item(root,20,'Base.Plank')
assert(not Fixture.verify(state),'unconsumed input must not pass')
table.remove(root.items)
state.book.pages=99
assert(not Fixture.verify(state),'unfinished reader must not pass')
state.book.pages=100
local extra=item(root,23,'Base.WoodenStick2')
assert(not Fixture.verify(state),'extra craft output must not pass')
table.remove(root.items)
assert(Fixture.verify(state))
print('Craft fixture: recursive native lookup, exact container/ID conservation, consumption, output and reading passed.')

state.case='cancel-pickup';state.outputs=1
state.materialCondition,state.materialUses=10,0
state.toolMeta={}
for i,tool in ipairs(state.tools)do state.toolMeta[i]={id=tool:getID(),kind=tool:getFullType(),condition=10,uses=0}end
getActivatedMods=function()return {contains=function()return false end}end
item(root,20,'Base.Plank')
for _,tool in ipairs(state.tools)do move(tool,root)end
local aborted=assert(Fixture.verify(state,true))
assert(aborted.consumed==0 and aborted.removed==0 and aborted.outputs==0 and aborted.materialPresent and aborted.toolsReturned==0)
state.tools[1].condition=9;assert(not Fixture.verify(state,true),'abort must conserve tool condition');state.tools[1].condition=10
local firstSource=state.bags[1]:getItemContainer()
move(state.tools[1],firstSource)
local wrongReturn,returnReason=Fixture.verify(state,true)
assert(not wrongReturn and returnReason=='abort exact tool endpoint differs')
state.book.pages=99
aborted=assert(Fixture.verify(state,false));assert(not aborted.tailRead and aborted.toolsReturned==1)
move(state.tools[1],root)
state.case='missing-input'
assert(not Fixture.verify(state,false),'missing-input requires actual authority removal')
function root:Remove(value)for i,entry in ipairs(self.items)do if entry==value then table.remove(self.items,i);return end end end
isServer=function()return false end
local removal=Fixture.removeInput(state)
assert(removal.materialId==20 and removal.removed==1 and not root:getItemById(20))
assert(not pcall(Fixture.removeInput,state),'removal cannot be acknowledged twice')
aborted=assert(Fixture.verify(state,false));assert(aborted.removed==1 and not aborted.materialPresent and not aborted.tailRead)
assert(not Fixture.verify(state,true),'Toolkit abort requires completed independent reading')
state.book.pages=100
aborted=assert(Fixture.verify(state,true));assert(aborted.tailRead and aborted.toolsReturned==0)
item(root,24,'Base.WoodenStick2');assert(not Fixture.verify(state,true),'aborted craft must not produce an output')
print('Craft abort authority: exact tools, preserved/removed inputs, zero outputs and native negative reading passed.')

local nextId,savedPages=100,{}
local function preparedContainer()
 local inventory=container()
 function inventory:AddItem(kind)
  nextId=nextId+1;local value=item(self,nextId,kind)
  if kind=='Base.Bag_Schoolbag' then
   value.bag=true;local source=preparedContainer();value.getItemContainer=function()return source end
  elseif kind:find('Base.Book',1,true)then
   value.getNumberOfPages=function()return 200 end
   value.setAlreadyReadPages=function(self,pages)self.pages=pages end
  end
  return value
 end
 return inventory
end
local preparedRoot=preparedContainer()
local prepared=Fixture.prepare({getInventory=function()return preparedRoot end,
 setAlreadyReadPages=function(_,kind,pages)savedPages[kind]=pages end},'missing-input')
for _,book in ipairs({prepared.book,prepared.blocker})do
 assert(book.pages==book:getNumberOfPages()-1 and savedPages[book:getFullType()]==book.pages,
  'authority must seed both book and character pages before native Host duration/startPage reconstruction')
end
print('Craft preparation: authority seeds the independent reader and blocker at their final native page.')

-- Native output accounting must stay distinct from the explicit authority input removal.
state.case='cancel-craft';state.removed=nil;state.outputs=2;state.outputBaseline={[22]=true,[24]=true};state.sparePlanks={}
item(root,20,'Base.Plank')
local active=assert(Fixture.verify(state,true))
assert(active.consumed==nil and active.outputs==0 and active.accountedPlanks==0 and #active.outputIds==0)
state.case='late-input'
for i,tool in ipairs(state.tools)do move(tool,state.bags[i]:getItemContainer())end
Fixture.removeInput(state)
active=assert(Fixture.verify(state,true))
assert(active.removed==1 and active.outputs==0 and active.accountedPlanks==0,'no output must not invent native accounting')
local created=item(root,25,'Base.WoodenStick2');created.getModData=function()return {['Base.Plank']=1}end
active=assert(Fixture.verify(state,true))
assert(active.removed==1 and active.consumed==nil and active.outputs==1 and active.accountedPlanks==1
 and active.outputIds[1]==25 and active.outputPlankCounts[1]==1,'retain exact new output and native accounting separately')
local spare=item(root,26,'Base.Plank');state.sparePlanks={{id=26,condition=10,uses=0}}
assert(Fixture.verify(state,true))
root:Remove(spare)
assert(not Fixture.verify(state,true),'a recipe cannot silently consume a spare instead of the removed pinned item')
state.sparePlanks={}
root:Remove(output)
assert(not Fixture.verify(state,true),'losing an older baseline output cannot be hidden by a new output')
print('Craft active authority: exact new output IDs, native accounting and explicit removal stay distinct.')

-- Keep-craft authority binds each source bag independently and preserves output accounting.
for keptIndex=1,2 do
 local inventory=container()
 local keptState={case='keep-craft-tool',root=inventory,player={getInventory=function()return inventory end},
  bags={},tools={},toolMeta={},outputs=0,outputBaseline={},sparePlanks={},keptIndex=keptIndex,
  materialCondition=10,materialUses=0,material={getID=function()return 30 end}}
 for i,kind in ipairs({'Base.Saw','Base.HandDrill'})do
  local bag=item(inventory,40+i,'Base.Bag_Schoolbag');bag.bag=true
  local source=container();bag.getItemContainer=function()return source end
  local tool=item(i==keptIndex and inventory or source,50+i,kind)
  keptState.bags[i],keptState.tools[i]=bag,tool
  keptState.toolMeta[i]={id=tool:getID(),kind=kind,condition=10,uses=0}
 end
 local book=item(inventory,60,'Base.BookCarpentry1')
 book.getAlreadyReadPages=function()return 100 end;book.getNumberOfPages=function()return 100 end
 keptState.book=book
 local resultItem=item(inventory,61,'Base.WoodenStick2')
 resultItem.getModData=function()return {['Base.Plank']=1}end
 local receipt=assert(Fixture.verify(keptState,true))
 assert(receipt.consumed==1 and receipt.toolsReturned==1 and receipt.toolsKept==1 and receipt.accountedPlanks==1)
 assert(receipt.resources[keptIndex].rootCount==1 and receipt.resources[3-keptIndex].sourceCount==1
  and receipt.resources[3-keptIndex].sourceId==keptState.bags[3-keptIndex]:getID())
 local retained=keptState.tools[keptIndex];retained.condition=9
 assert(not Fixture.verify(keptState,true),'Keep must preserve original exact tool condition');retained.condition=10
 resultItem.getModData=function()return {['Base.Plank']=2}end
 assert(not Fixture.verify(keptState,true),'Keep must not hide duplicate native material effects')
end
print('Keep craft authority: per-origin tool retention, independent return and single exact output passed.')

-- Walking cases reuse the same authority verifier with exact original bag endpoints.
package.preload.QueueCraftWalkFixture=function()
 return assert(loadfile(ProjectRoot..'/tests/native_queue/craft/shared/QueueCraftWalkFixture.lua'))()
end
for _,case in ipairs({'walk-editor-pinned-tools','walk-editor-keep-saw'})do
 local inventory=container()
 local walkState={case=case,root=inventory,bags={},tools={},toolMeta={},outputBaseline={},sparePlanks={},
  materialCondition=10,materialUses=0}
 walkState.material=item(inventory,80,'Base.Plank')
 local spare=item(inventory,81,'Base.Plank');walkState.sparePlanks={{id=81,condition=10,uses=0}}
 for i,kind in ipairs({'Base.Saw','Base.HandDrill'})do
  local bag=item(inventory,90+i,'Base.Bag_Schoolbag');bag.bag=true
  local source=container();bag.getItemContainer=function()return source end
  local tool=item(inventory,100+i,kind)
  walkState.bags[i],walkState.tools[i]=bag,tool
  walkState.toolMeta[i]={id=tool:getID(),kind=kind,condition=10,uses=0}
 end
 local receipt=assert(Fixture.verify(walkState,true))
 assert(receipt.consumed==0 and receipt.materialPresent and receipt.outputs==0 and #receipt.outputIds==0)
 assert(receipt.toolsReturned==0)
 for i,resource in ipairs(receipt.resources)do
  assert(resource.sourceId==90+i and resource.sourceCount==0 and resource.rootCount==1)
 end
 walkState.material.condition=9;assert(not Fixture.verify(walkState,true),'walking must preserve exact material');walkState.material.condition=10
 spare.condition=9;assert(not Fixture.verify(walkState,true),'walking must preserve spare inputs');spare.condition=10
 local drill=walkState.tools[2]
 move(drill,walkState.bags[2]:getItemContainer())
 local wrongReturn,returnReason=Fixture.verify(walkState,true)
 assert(not wrongReturn and returnReason=='interrupted craft changed an exact tool endpoint')
 move(drill,inventory)
 item(inventory,110,'Base.WoodenStick2');assert(not Fixture.verify(walkState,true),'walking cancellation cannot create output')
end
print('Walking craft authority: exact material, zero output, both borrowed tools retained after interruption passed.')
