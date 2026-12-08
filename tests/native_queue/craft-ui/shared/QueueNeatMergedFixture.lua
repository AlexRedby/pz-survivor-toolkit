local F={}
local World=require 'QueueNeatWorldSource'
function F.separate(case)return case=='neat-cancel-all-later-separate-pickups'or case=='neat-cancel-all-later-separate-input-ready'end
function F.mixed(case)return case=='neat-cancel-all-later-mixed-pickups'or case=='neat-cancel-all-later-mixed-input-ready'end
function F.worldLater(case)return case=='neat-cancel-all-later-world-pickup'or F.separate(case)or F.mixed(case)end
function F.laterInputReady(case)return case=='neat-cancel-all-later-separate-input-ready'or case=='neat-cancel-all-later-mixed-input-ready'end
function F.inputReady(case)return case=='neat-cancel-all-input-ready'or F.laterInputReady(case)end
function F.multi(case)return case=='neat-cancel-all-multi-item-pickup'or F.inputReady(case)or F.worldLater(case)end
function F.isCase(case)return case=='neat-cancel-all-merged-pickup'or F.multi(case)end
function F.priorCount(case)return F.mixed(case)and 5 or F.separate(case)and 3 or F.multi(case)and 4 or 3 end
function F.pendingCount(case)return F.priorCount(case)end
function F.slotCount(case,index)return index==1 and not F.separate(case)and 2 or 1 end
function F.sourceIndex(case,index)
 if F.mixed(case)then return index>5 and(index-6)%5==4 and 2 or 1 end
 return F.separate(case)and(index-F.priorCount(case)-1)%3==1 and 2 or 1
end
function F.recipe(case)return F.mixed(case)and 'QueueBorrowedToolsAllMixed'or F.separate(case)and 'QueueBorrowedToolsAllSeparate'or F.multi(case)and 'QueueBorrowedToolsAllMultiItem'or 'QueueBorrowedToolsAllMerged'end
-- Separate recipe slots make the next automatic stock allocation naturally
-- heavy singleton, light same-type pair, then a different deferred FullType.
function F.materialKind(case,index)
 if F.mixed(case)then
  if index<=5 then return({'Base.Plank','Base.Paperclip','Base.Paperclip','Base.Screwdriver','Base.Yarn'})[index]end
  return({'Base.TreeBranch2','Base.Nails','Base.Nails','Base.Screws','Base.Rope'})[(index-6)%5+1]
 end
 if F.separate(case)then
  if index<=3 then return({'Base.Plank','Base.Paperclip','Base.Screwdriver'})[index]end
  return({'Base.TreeBranch2','Base.Nails','Base.Screws'})[(index-4)%3+1]
 end
 if not F.multi(case)then return index<=3 and 'Base.Plank'or 'Base.TreeBranch2'end
 if index<=4 then return({'Base.Plank','Base.Paperclip','Base.Paperclip','Base.Screwdriver'})[index]end
 local kinds={'Base.TreeBranch2','Base.Nails','Base.Nails','Base.Screws'}
 return kinds[(index-5)%4+1]
end
function F.selectInput(index,ids,root,items)
 if F.multi(ids.case)then
  local consumedSlots=F.mixed(ids.case)and 4 or 3
  if index<consumedSlots then
   local slots=F.mixed(ids.case)and{{1},{2,3},{4},{5}}or F.separate(ids.case)and{{1},{2},{3}}or{{1},{2,3},{4}}
   for _,i in ipairs(slots[index+1])do local item=assert(root:getItemById(ids.materials[i]));items:add(item)end
  else local item=assert(root:getItemById(ids.toolMeta[index-consumedSlots+1].id));items:add(item)end
 else
  if index==0 then for i=1,3 do local item=assert(root:getItemById(ids.materials[i]));items:add(item)end
  else local item=assert(root:getItemById(ids.toolMeta[index].id));items:add(item)end
 end
end
local function meta(item)return {id=item:getID(),kind=item:getFullType(),condition=item:getCondition(),uses=0}end
local function add(container,kind)
 local item=assert(container:AddItem(kind));if isServer()then sendAddItemToContainer(container,item)end;return item
end
function F.prepare(player,case)
 local root=player:getInventory()
 local s={player=player,case=case,root=root,materials={},materialMeta={},bags={},toolMeta={},baselineOutputIds={},sparePlanks={}}
 for i=0,root:getItems():size()-1 do
  local item=root:getItems():get(i)
  if item:getFullType()=='Base.WoodenStick2'then s.baselineOutputIds[#s.baselineOutputIds+1]=item:getID()end
  if item:getFullType()=='Base.Plank'then s.sparePlanks[#s.sparePlanks+1]=meta(item)end
 end
 table.sort(s.sparePlanks,function(a,b)return a.id<b.id end)
 for i=1,2 do s.bags[i]=add(root,'Base.Bag_Schoolbag'):getID()end
 for _,kind in ipairs({'Base.Hammer','Base.Saw'})do s.toolMeta[#s.toolMeta+1]=meta(add(root,kind))end
 local source=root:getItemById(s.bags[1]):getItemContainer()
 local prior=F.priorCount(case)
 for i=1,prior+2*F.pendingCount(case)do
  local item
  if(F.separate(case)or F.mixed(case))and i>prior then
   s.worldSources=s.worldSources or {};s.worldContainers=s.worldContainers or {}
   local slot=F.sourceIndex(case,i);source=s.worldContainers[slot]
   if not source then
    item,s.worldSources[slot],source=World.prepare(player,F.materialKind(case,i),slot,s.worldSources[1])
    s.worldContainers[slot]=source
   else item=add(source,F.materialKind(case,i))end
  elseif F.worldLater(case)and i==prior+1 then
   s.worldSources={};s.worldContainers={}
   item,s.worldSources[1],source=World.prepare(player,F.materialKind(case,i),1)
   s.worldContainers[1]=source
  else item=add(i<=prior and root or source,F.materialKind(case,i))end
  if not F.multi(case)or item:getFullType()=='Base.TreeBranch2'or F.mixed(case)and item:getFullType()=='Base.Rope'then
   assert(item:getWeight()>0.1,'merged fixture requires separate heavy native groups')
  elseif i>prior then assert(item:getWeight()>0 and item:getWeight()<=0.1,'multi fixture requires native light items')end
  s.materials[i]=item:getID();s.materialMeta[i]=meta(item)
 end
 local book=assert(root:AddItem('Base.BookCarpentry1'));s.book=book:getID()
 book:setAlreadyReadPages(book:getNumberOfPages()-1);player:setAlreadyReadPages(book:getFullType(),book:getNumberOfPages()-1)
 if isServer()then sendAddItemToContainer(root,book)end
 return s
end
function F.descriptor(s)
 return {case=s.case,materials=s.materials,materialMeta=s.materialMeta,bags=s.bags,toolMeta=s.toolMeta,
  book=s.book,baselineOutputIds=s.baselineOutputIds,sparePlanks=s.sparePlanks,worldSources=s.worldSources,playerId=s.player:getOnlineID()}
end
function F.resolve(player,ids)
 local root=player:getInventory();local containers=ArrayList.new();containers:add(root)
 for _,id in ipairs(ids.bags)do local bag=root:getItemById(id);if not bag then return end;containers:add(bag:getItemContainer())end
 local source
 if F.worldLater(ids.case)then
  for _,spec in ipairs(ids.worldSources)do
   source=World.fixed(spec,player);if not source then return end;containers:add(source)
  end
 end
 for i,id in ipairs(ids.materials)do
  local expected=source and i>F.priorCount(ids.case)and World.fixed(ids.worldSources[F.sourceIndex(ids.case,i)],player)or root
  local item=expected:getItemById(id);if not item or source and item:getContainer()~=expected then return end
 end
 for _,m in ipairs(ids.toolMeta)do if not root:getItemById(m.id)then return end end
 local book=root:getItemById(ids.book);if not book then return end
 return {root=root,containers=containers,book=book,worldSources=ids.worldSources}
end
local function matches(item,m)return item and item:getFullType()==m.kind and item:getCondition()==m.condition end
local function count(container,id)
 local n=0
 for i=0,container:getItems():size()-1 do
  local item=container:getItems():get(i)
  if item:getID()==id then n=n+1 end
  if instanceof(item,'InventoryContainer')then n=n+count(item:getItemContainer(),id)end
 end
 return n
end
function F.verify(s)
 local root=s.player:getInventory();local bag=root:getItemById(s.bags[1]);local held=root:getItemById(s.bags[2])
 if not bag or not held or bag:getContainer()~=root or held:getContainer()~=root
  or s.player:getWornItem(bag:canBeEquipped())~=bag then return nil,'merged exact carried source differs'end
 local source=bag:getItemContainer();local sources={}
 if F.worldLater(s.case)then
  for i,spec in ipairs(s.worldSources)do
   sources[i]=World.fixed(spec,s.player,s.worldContainers and s.worldContainers[i])
   if not sources[i]then return nil,'later world fixed source changed'end
  end
  source=sources[1]
 end
 local materials={};local consumed=0;local rootAlternates=0;local prior=F.priorCount(s.case)
 for i,m in ipairs(s.materialMeta)do
  source=sources[F.sourceIndex(s.case,i)]or source
  local item=root:getItemById(m.id)or F.worldLater(s.case)and source:getItemById(m.id)
  local number=count(root,m.id)
  for _,container in ipairs(sources)do number=number+count(container,m.id)end
  if i<=prior then
   if number~=0 then return nil,'merged first craft material remains'end
   consumed=consumed+1;materials[i]={id=m.id,kind=m.kind,state='spent',sourceCount=0,rootCount=0,totalCount=0}
  else
   if not matches(item,m)or number~=1 or item:getIsCraftingConsumed()then return nil,'merged exact alternative changed or was spent'end
   local inRoot=item:getContainer()==root and 1 or 0;local inSource=item:getContainer()==source and 1 or 0
   if inRoot+inSource~=1 then return nil,'merged alternative escaped source/root'end
   rootAlternates=rootAlternates+inRoot
   materials[i]={id=m.id,kind=m.kind,state='surviving',sourceCount=inSource,rootCount=inRoot,totalCount=number}
  end
 end
 if rootAlternates~=(F.laterInputReady(s.case)and F.pendingCount(s.case)or F.separate(s.case)and 2 or F.inputReady(s.case)and 4 or F.multi(s.case)and 3 or 2)then return nil,'merged current group did not settle without future groups'end
 for _,m in ipairs(s.sparePlanks)do if not matches(root:getItemById(m.id),m)or count(root,m.id)~=1 then return nil,'merged spare plank changed'end end
 local resources={}
 for i,m in ipairs(s.toolMeta)do
  local item=root:getItemById(m.id)
  if not matches(item,m)or item:getContainer()~=root or count(root,m.id)~=1 then return nil,'merged keep tool changed'end
  resources[i]={id=m.id,kind=m.kind,condition=m.condition,uses=m.uses,sourceCount=0,rootCount=1}
 end
 local baseline={};for _,id in ipairs(s.baselineOutputIds)do
  local item=root:getItemById(id);if not item or item:getContainer()~=root or item:getFullType()~='Base.WoodenStick2'or count(root,id)~=1 then return nil,'merged baseline output changed'end
  baseline[id]=true
 end
 local outputs={}
 for i=0,root:getItems():size()-1 do local item=root:getItems():get(i)
  if item:getFullType()=='Base.WoodenStick2'and not baseline[item:getID()]then outputs[#outputs+1]=item:getID()end
 end
 table.sort(outputs);if #outputs~=1 then return nil,'merged first output lost or second craft ran'end
 local book=root:getItemById(s.book)
 if not book or book:getContainer()~=root or count(root,s.book)~=1 then return nil,'merged independent book changed'end
 local unspent
 if F.inputReady(s.case)then
  unspent={};for i=prior+1,#s.materials do unspent[#unspent+1]=s.materials[i]end;table.sort(unspent)
 end
 local value={unspentIds=unspent,case=s.case,materialIds=s.materials,materialStates=materials,consumed=consumed,outputIds=outputs,outputs=1,
  resources=resources,toolsReturned=0,bookId=s.book,tailRead=book:getAlreadyReadPages()==book:getNumberOfPages(),sourceBag=s.bags[1],sourceWorn=true}
 if F.worldLater(s.case)then
  value.sourceBag=nil;value.sourceWorn=nil;value.worldSources={}
  for slot,original in ipairs(s.worldSources)do
   local spec={};for key,item in pairs(original)do spec[key]=item end
   spec.sourceIds={};spec.rootIds={}
   for index,entry in ipairs(materials)do
    if index>prior and F.sourceIndex(s.case,index)==slot then
     if entry.sourceCount==1 then spec.sourceIds[#spec.sourceIds+1]=entry.id end
     if entry.rootCount==1 then spec.rootIds[#spec.rootIds+1]=entry.id end
    end
   end
   table.sort(spec.sourceIds);table.sort(spec.rootIds)
   if sources[slot]:getItems():size()~=#spec.sourceIds then return nil,'later world source contains an unexpected item'end
   spec.direct=true;spec.adjacent=true;spec.unlocked=true;spec.reachable=true
   value.worldSources[slot]=spec
  end
 end
 return value
end
return F
