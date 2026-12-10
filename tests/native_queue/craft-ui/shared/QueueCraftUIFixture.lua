local Fixture={}
local WaitingBatch=require 'QueueNeatWaitingBatch'
local function merged(case)return require('QueueNeatMergedFixture').isCase(case)end
local function fixedPutBack(case)return case=='neat-move-active-fixed-world-tool'end
local Evolved=require 'QueueCookEvolvedFixture'
local Placement=require 'QueueNeatPlacement'
local Shelf=require 'QueueCraftUIBorrowedSource'
local Volume=require 'QueueCraftUIVolume'
local Channel=require 'QueueCraftUIChannel'
local World=require 'QueueNeatWorldSource'
local ReturnSources=require 'QueueNeatPendingSources'
local function sandwich(c)return c=='cook-sandwich-plain-joined'or c=='cook-sandwich-enriched-joined'end
local function pool(case)return case:find('missing-batch-pool',1,true)~=nil end
local function all(case)return WaitingBatch.all(case)or case=='neat-cancel-all-later'or case=='neat-cancel-all-waiting'or case=='neat-cancel-all-pickup'or case=='neat-cancel-all-later-pickup'or World.isCase(case)end
local function failure(case)return case:find('cancel-active',1,true)~=nil or pool(case)or case=='neat-cancel-preparation'or case=='neat-cancel-pickup'or require('QueueNeatFluidFixture').pickupCase(case)or require('QueueNeatOutputFixture').pickupCase(case)or case=='neat-cancel-body'or require('QueueNeatRoutedOutput').cancelCase(case)or require('QueueNeatFluidFixture').bodyCase(case)or case=='neat-cancel-waiting'or case=='neat-cancel-waiting-output-bag'or case=='neat-cancel-waiting-fluid'or Placement.waitingCase(case)or case=='neat-cancel-batch-waiting'or case=='neat-cancel-batch-after-first'or case=='neat-cancel-batch-later'or(all(case)and not WaitingBatch.isCase(case))end
local function list(container)
 local result={}
 for i=0,container:getItems():size()-1 do result[#result+1]=container:getItems():get(i)end
 return result
end
local function uses(item)return instanceof(item,'DrainableComboItem')and item:getCurrentUses()or 0 end
local function metadata(item)
 return {id=item:getID(),kind=item:getFullType(),condition=item:getCondition(),uses=uses(item)}
end
local function unchanged(item,meta)
 return item and item:getID()==meta.id and item:getFullType()==meta.kind
  and item:getCondition()==meta.condition and uses(item)==meta.uses
end
local function count(container,id)
 local result=0
 for _,item in ipairs(list(container))do
  if item:getID()==id then result=result+1 end
  if instanceof(item,'InventoryContainer')then result=result+count(item:getItemContainer(),id)end
 end
 return result
end
function Fixture.wornBookEndpoint(player,ids)
 local root=player:getInventory();local bag=Shelf.object(ids.shelf,player)
 local source=bag and Shelf.container(bag)
 local book=root:getItemById(ids.book)
 local value={bookCount=count(root,ids.book),sourceBagId=bag and bag:getID()or false,
  sourceWorn=bag and Shelf.present(bag,player)or false,
  sourceCount=source and count(source,ids.book)or 0,
  rootCount=book and book:getContainer()==root and 1 or 0}
 if ids.shelf.outerBag then
  local outer=bag and bag:getContainer():getContainingItem()
  value.outerBagId=outer and outer:getID()or false
  value.sourceNested=outer and outer:getID()==ids.shelf.outerBag and bag:getContainer()==outer:getItemContainer()or false
 end
 return value
end
function Fixture.sparePresent(player,meta)
 local root=player:getInventory();local item=root:getItemById(meta.id)
 return unchanged(item,meta)and item:getContainer()==root and count(root,meta.id)==1
end
local function sameReceipt(a,b)
 if type(a)~=type(b)then return false end
 if type(a)~='table'then return a==b end
 for k,v in pairs(a)do if not sameReceipt(v,b[k])then return false end end
 for k in pairs(b)do if a[k]==nil then return false end end
 return true
end
local function cleanupMergedWorld(state)
 local metas={}
 for _,meta in ipairs(state.materialMeta)do metas[meta.id]=meta end
 local shelves={}
 for slot,spec in ipairs(state.cleanupWorldSources)do
  local source=assert(World.fixed(spec,state.player,state.worldContainers[slot]),'UI previous craft shelf changed before cleanup')
  assert(source:getItems():size()==#spec.sourceIds,'UI previous craft shelf has unexpected contents')
  for _,id in ipairs(spec.sourceIds)do
   local item=source:getItemById(id)
   assert(unchanged(item,assert(metas[id]))and item:getContainer()==source,'UI previous shelf material changed before cleanup')
  end
  shelves[slot]=assert(World.object(spec))
 end
 for _,shelf in ipairs(shelves)do shelf:getSquare():transmitRemoveItemFromSquare(shelf)end
end
function Fixture.prepare(player,case,previous,cancelPending)
 if previous and ReturnSources.isCase(previous.case)then ReturnSources.cleanup(previous);previous=nil end
 if previous and sandwich(previous.case)then require('QueueCookSandwichFixture').cleanup(previous);previous=nil end
 if previous and Evolved.isCase(previous.case)then
  assert(previous.player==player and previous.verified==true,'previous evolved case was not verified')
  local frozen=assert(previous.frozenReceipt,'previous evolved receipt missing')
  assert(sameReceipt(Evolved.verify(previous),frozen),'previous evolved exact resources changed')
  -- Keep frozen evolved results in this disposable world; subsequent cases use new IDs.
  previous=nil
 end
 if previous then
  assert(previous.player==player and previous.verified==true and type(previous.cleanupRootItems)=='table'
   and type(previous.cleanupBags)=='table'and #previous.cleanupBags==2,'UI previous cleanup state is not verified')
  local root=player:getInventory();local targets,seen={},{}
  local function owned(meta)
   assert(not seen[meta.id],'UI cleanup identity duplicated')
   for _,id in ipairs(previous.baselineOutputIds)do assert(meta.id~=id,'UI cleanup cannot remove a baseline output')end
   for _,spare in ipairs(previous.sparePlanks or {})do assert(meta.id~=spare.id,'UI cleanup cannot remove a pre-existing spare')end
   seen[meta.id]=true
  end
  local function validate(meta)
   owned(meta)
   local item=root:getItemById(meta.id)
   assert(Fixture.sparePresent(player,meta)and not player:isEquipped(item),
    'UI previous owned item changed or remains equipped before cleanup')
   targets[#targets+1]=item
   return item
  end
  for _,meta in ipairs(previous.cleanupRootItems)do validate(meta)end
  for _,entry in ipairs(previous.cleanupBags)do
   local bag=validate(entry.meta)
   assert(instanceof(bag,'InventoryContainer'),'UI cleanup bag type differs')
   local source=bag:getItemContainer();local contents=list(source)
   assert(#contents==(entry.tool and 1 or 0)+(entry.borrowedBook and 1 or 0)+(entry.nestedBookBag and 1 or 0)+(entry.fluidInput and 1 or 0)+#(entry.outputs or {}),'UI cleanup bag has unexpected contents')
   if entry.tool then
    local tool=source:getItemById(entry.tool.id);owned(entry.tool)
    assert(unchanged(tool,entry.tool)and tool:getContainer()==source and count(root,tool:getID())==1
     and not player:isEquipped(tool),'UI cleanup source tool changed')
   end
   if entry.fluidInput then
    owned(entry.fluidInput)
    assert(require('QueueNeatFluidFixture').verify(player,entry.fluidInput),'UI cleanup fluid input changed')
   end
   for _,meta in ipairs(entry.outputs or {})do
    owned(meta);local item=source:getItemById(meta.id)
    assert(unchanged(item,meta)and item:getContainer()==source and count(root,meta.id)==1,'UI cleanup routed output changed')
   end
   if entry.nestedBookBag then
    local nested=entry.nestedBookBag;owned(nested.meta);owned(nested.book)
    local inner=source:getItemById(nested.meta.id)
    assert(unchanged(inner,nested.meta)and instanceof(inner,'InventoryContainer')and inner:getContainer()==source
     and count(root,inner:getID())==1,'UI cleanup nested book bag changed')
    local books=inner:getItemContainer();local book=books:getItemById(nested.book.id)
    assert(books:getItems():size()==1 and unchanged(book,nested.book)and book:getContainer()==books
     and count(root,book:getID())==1,'UI cleanup nested borrowed book changed')
   end
   if entry.borrowedBook then
    owned(entry.borrowedBook)
    local book=source:getItemById(entry.borrowedBook.id)
    assert(unchanged(book,entry.borrowedBook)and book:getContainer()==source and count(root,book:getID())==1,
     'UI cleanup borrowed book changed')
   end
  end
  require('QueueNeatRoutedOutput').cleanup(previous)
  Volume.cleanup(previous)
  Channel.cleanup(previous)
  Shelf.cleanup(previous)
  if previous.cleanupWorldSources then cleanupMergedWorld(previous)
  elseif fixedPutBack(previous.case)or require('QueueNeatWaitingWorld').isCase(previous.case)then require('QueueNeatWaitingWorld').cleanup(previous)
  else World.cleanup(previous)end
  if previous.placement and previous.verifiedPlacementPose then Placement.cleanup(previous.placement,previous.verifiedPlacementPose)end
  for _,item in ipairs(targets)do
   root:Remove(item);if isServer()then sendRemoveItemFromContainer(root,item)end
  end
 end
 Placement.configureTiming(player,case)
 if merged(case)then return require('QueueNeatMergedFixture').prepare(player,case)end
 if sandwich(case)then return require('QueueCookSandwichFixture').prepare(player,case)end
 if Evolved.isCase(case)then return Evolved.prepare(player,case,cancelPending)end
 local state={player=player,case=case,materials={},bags={},toolMeta={},baselineOutputIds={}}
 local root=player:getInventory();state.root=root
 if failure(case)then
  state.materialMeta={};state.sparePlanks={}
  for _,item in ipairs(list(root))do
   if item:getFullType()=='Base.Plank'then state.sparePlanks[#state.sparePlanks+1]=metadata(item)end
  end
  table.sort(state.sparePlanks,function(a,b)return a.id<b.id end)
 end
 for _,item in ipairs(list(root))do
  if item:getFullType()=='Base.WoodenStick2'then state.baselineOutputIds[#state.baselineOutputIds+1]=item:getID()end
 end
 for i,kind in ipairs({'Base.Hammer','Base.Saw'})do
  local bag=assert(root:AddItem('Base.Bag_Schoolbag'));state.bags[i]=bag:getID()
  local tool
  if ReturnSources.isCase(case)then tool=ReturnSources.prepareTool(state,bag,i,kind)
  elseif fixedPutBack(case)or World.isCase(case)or require('QueueNeatWaitingWorld').isCase(case)then
   state.worldSources=state.worldSources or {};state.worldContainers=state.worldContainers or {}
   tool,state.worldSources[i],state.worldContainers[i]=World.prepare(player,kind,i,state.worldSources[1])
  elseif i==1 and Placement.isCase(case)then tool,state.placement=Placement.prepare(player,case,kind)
  else tool=assert((case=='neat-cancel-all-pickup'and root or bag:getItemContainer()):AddItem(kind))end
  state.toolMeta[i]={id=tool:getID(),kind=kind,condition=tool:getCondition(),uses=uses(tool)}
  require('QueueNeatFluidFixture').prepare(state,bag,i)
  if isServer()and not(Shelf.bagCase(case)and i==1)then sendAddItemToContainer(root,bag)end
  if isServer()and case=='neat-cancel-all-pickup'then sendAddItemToContainer(root,tool)end
 end
 for i=1,WaitingBatch.isCase(case)and WaitingBatch.count(case)or(case=='neat-cancel-batch-later'or all(case))and 3 or(case:match('^context')or case=='neat-cancel-preparation'or case=='neat-complete-preparation'or case=='neat-keep-tool-return'or fixedPutBack(case)or case=='neat-move-active-return'or case=='neat-move-active-return-tail'or case=='neat-edit-pending-returns'or ReturnSources.isCase(case)or Placement.keptCase(case)or Placement.movingCase(case)or Placement.activeCase(case)or case=='neat-cancel-pickup'or require('QueueNeatFluidFixture').pickupCase(case)or require('QueueNeatOutputFixture').pickupCase(case)or case=='neat-cancel-body'or require('QueueNeatRoutedOutput').cancelCase(case)or require('QueueNeatFluidFixture').bodyCase(case)or case=='neat-cancel-waiting'or case=='neat-cancel-waiting-output-bag'or case=='neat-cancel-waiting-fluid'or Placement.waitingCase(case)or case=='neat-move-waiting'or require('QueueNeatFluidFixture').moveCase(case)or require('QueueNeatOutputFixture').moveCase(case)or require('QueueNeatRoutedOutput').isCase(case)or require('QueueNeatWaitingPlacement').isCase(case)or require('QueueNeatWaitingWorld').isCase(case)or Shelf.beforeReading(case))and 1 or 2 do
  local source=case=='neat-cancel-all-pickup'and i==1 and root:getItemById(state.bags[1]):getItemContainer()or root
  local item=assert(source:AddItem(all(case)and i>1 and 'Base.TreeBranch2'or 'Base.Plank'));state.materials[i]=item:getID()
  if source~=root then state.materialSource={id=item:getID(),bag=state.bags[1]}end
  if state.materialMeta then state.materialMeta[i]=metadata(item)end
  if isServer()then sendAddItemToContainer(source,item)end
 end
 if WaitingBatch.isCase(case)or case=='neat-move-waiting'or require('QueueNeatFluidFixture').moveCase(case)or require('QueueNeatOutputFixture').moveCase(case)or require('QueueNeatRoutedOutput').isCase(case)or require('QueueNeatWaitingPlacement').isCase(case)or require('QueueNeatWaitingWorld').isCase(case)then
  local book=assert(root:AddItem('Base.BookMechanic1'));state.activeBook=book:getID()
  book:setAlreadyReadPages(book:getNumberOfPages()-1)
  player:setAlreadyReadPages(book:getFullType(),book:getNumberOfPages()-1)
  if isServer()then sendAddItemToContainer(root,book)end
 end
 local book
 if Shelf.isCase(case)then state.shelf,book,state.shelfSpec=Shelf.prepare(player,case,state.bags)
 else book=assert(root:AddItem('Base.BookCarpentry1'))end
 require('QueueNeatRoutedOutput').prepare(state)
 if Volume.isCase(case)then Volume.prepare(state)end
 if Channel.isCase(case)then Channel.prepare(state)end
 state.book=book:getID()
 -- Host publishes native page progress in eight-page animation intervals.
 local initial=book:getNumberOfPages()-(Shelf.beforeReading(case)and 12 or 1)
 book:setAlreadyReadPages(initial)
 player:setAlreadyReadPages(book:getFullType(),initial)
 if Shelf.beforeReading(case)then
  state.reading={initialPages=initial,total=book:getNumberOfPages()}
  player:setPerkLevelDebug(Perks.Woodwork,0)
 end
 if isServer()then
  if Shelf.bagCase(case)then
   local outer=state.shelfSpec.outerBag and assert(root:getItemById(state.shelfSpec.outerBag))or state.shelf
   sendAddItemToContainer(root,outer);sendClothing(player,outer:canBeEquipped(),outer)
  elseif Shelf.floorCase(case)then book:getWorldItem():transmitCompleteItemToClients()
  elseif state.shelf then state.shelf:transmitCompleteItemToClients()else sendAddItemToContainer(root,book)end
 end
 return state
end
function Fixture.descriptor(state)
 if merged(state.case)then return require('QueueNeatMergedFixture').descriptor(state)end
 if sandwich(state.case)then return require('QueueCookSandwichFixture').descriptor(state)end
 if Evolved.isCase(state.case)then return Evolved.descriptor(state)end
 local value={case=state.case,materials=state.materials,bags=state.bags,toolMeta=state.toolMeta,
  book=state.book,baselineOutputIds=state.baselineOutputIds,returnSources=state.returnSources,placement=state.placement,activeBook=state.activeBook,
  reading=state.reading,shelf=state.shelfSpec,volume=state.volume,channel=state.channel,materialSource=state.materialSource,worldSources=state.worldSources,fluidInput=state.fluidInput,outputRouting=state.outputRouting}
 if Placement.activeCase(state.case)then value.playerId=state.player:getOnlineID()end
 if failure(state.case)then
  value.materialMeta=state.materialMeta;value.sparePlanks=state.sparePlanks;value.playerId=state.player:getOnlineID()
 end
 return value
end
function Fixture.resolve(player,ids)
 Placement.configureTiming(player,ids.case)
 if merged(ids.case)then return require('QueueNeatMergedFixture').resolve(player,ids)end
 if sandwich(ids.case)then return require('QueueCookSandwichFixture').resolve(player,ids)end
 if Evolved.isCase(ids.case)then return Evolved.resolve(player,ids)end
 if ids.fluidInput and not require('QueueNeatFluidFixture').verify(player,ids.fluidInput)then return end
 if not require('QueueNeatRoutedOutput').ready(player,ids.outputRouting)then return end
 if ids.returnSources and not ReturnSources.place(player,ids.returnSources)then return end
 local root=player:getInventory();local containers=ArrayList.new();containers:add(root)
 for _,id in ipairs(ids.bags)do
  local bag=root:getItemById(id);if not bag then return end
  containers:add(bag:getItemContainer())
 end
 for _,id in ipairs(ids.materials)do if not root:getItemById(id)then return end end
 local placed
 for i,meta in ipairs(ids.toolMeta)do
  if ids.returnSources then
   local source=ReturnSources.source(player,ids.returnSources,i)
   local item=source and source:getItemById(meta.id)
   if not item or item:getContainer()~=source then return end
   containers:add(source)
  elseif ids.worldSources then
   local source=World.fixed(ids.worldSources[i],player)
   local item=source and source:getItemById(meta.id)
   if not item or item:getContainer()~=source then return end
   containers:add(source)
  elseif ids.placement and meta.id==ids.placement.id then
   placed=Placement.find(ids.placement.pose,meta.id)
   if not Placement.matches(Placement.pose(placed),ids.placement.pose)then return end
   if ids.placement.ballast and not Placement.find(ids.placement.pose,ids.placement.ballast)then return end
  elseif not root:getItemById(meta.id)then return end
 end
 if Shelf.floorCase(ids.case)then getPlayerLoot(player:getPlayerNum()):refreshBackpacks()end
 local shelf=ids.shelf and Shelf.object(ids.shelf,player)
 if ids.shelf and(not shelf or not root:getItemById(ids.shelf.tail))then return end
 local book=Shelf.floorCase(ids.case)and Shelf.floorBook(ids.shelf)or ids.shelf and Shelf.container(shelf):getItemById(ids.book)or root:getItemById(ids.book);if not book or ids.activeBook and not root:getItemById(ids.activeBook)then return end
 local tv=ids.volume and Volume.object(ids.volume)or ids.channel and Channel.object(ids.channel)
 if (ids.volume or ids.channel)and not tv then return end
 return {root=root,containers=containers,book=book,placed=placed,shelf=shelf,tv=tv,worldSources=ids.worldSources}
end
function Fixture.clearPlacementBlocker(state)
 assert(state.case=='neat-placed-recovery'and not state.blockedPlacement,'unexpected Neat placement recovery')
 state.blockedPlacement=Placement.clearBlocker(state.player,state.placement)
 return state.blockedPlacement
end
function Fixture.removePool(state)
 assert(pool(state.case)and not state.poolRemoval and #state.materialMeta==2,'unexpected UI shared-pool removal')
 local items={}
 for i,meta in ipairs(state.materialMeta)do
  local item=state.root:getItemById(meta.id)
  assert(unchanged(item,meta)and item:getContainer()==state.root and count(state.root,meta.id)==1,'UI pool material changed before removal')
  items[i]=item
 end
 local spare=assert(state.root:AddItem('Base.Plank'));state.introducedSpare=metadata(spare)
 assert(Fixture.sparePresent(state.player,state.introducedSpare),'UI introduced spare is not unique at root')
 if isServer()then sendAddItemToContainer(state.root,spare)end
 for _,item in ipairs(items)do
  state.root:Remove(item)
  if isServer()then sendRemoveItemFromContainer(state.root,item)end
 end
 state.poolRemoval={case=state.case,removedMaterials=state.materialMeta,introducedSpare=state.introducedSpare}
 return state.poolRemoval
end
function Fixture.verify(state)
 if merged(state.case)then
  local fixture=require 'QueueNeatMergedFixture'
  local receipt,reason=fixture.verify(state)
  if receipt and fixture.laterInputReady(state.case)then
   local root=state.player:getInventory()
   local cleanup,bags={},{}
   local function capture(id)
    cleanup[#cleanup+1]=metadata(assert(root:getItemById(id)))
   end
   for _,material in ipairs(receipt.materialStates)do if material.rootCount==1 then capture(material.id)end end
   for _,tool in ipairs(receipt.resources)do if tool.rootCount==1 then capture(tool.id)end end
   for _,id in ipairs(receipt.outputIds)do capture(id)end
   capture(receipt.bookId)
   for i,id in ipairs(state.bags)do bags[i]={meta=metadata(assert(root:getItemById(id)))}end
   state.cleanupRootItems,state.cleanupBags,state.cleanupWorldSources=cleanup,bags,receipt.worldSources
   state.verified=true
  end
  return receipt,reason
 end
 if sandwich(state.case)then return require('QueueCookSandwichFixture').verify(state)end
 if Evolved.isCase(state.case)then return Evolved.verify(state)end
 local root=state.player:getInventory();local baseline={};local outputIds={}
 local batchCount=(state.case=='neat-cancel-batch-later'or state.case=='neat-cancel-all-later')and 2 or state.case=='neat-cancel-batch-after-first'and 1 or nil
 local bodyFluid=require('QueueNeatFluidFixture').bodyCase(state.case)
 if bodyFluid then batchCount=count(root,state.materials[1])==0 and 1 or 0 end
 local materialStates,consumed={},0
 local spentMaterials,survivingMaterials,removedMaterials={},{},{}
 if failure(state.case)then
  if pool(state.case)then
   if not state.poolRemoval then return nil,'UI shared pool has no removal receipt'end
   if not Fixture.sparePresent(state.player,state.introducedSpare)then return nil,'UI introduced spare changed or was substituted'end
  end
  for _,meta in ipairs(state.materialMeta)do
   local item=root:getItemById(meta.id);local number=count(root,meta.id)
   local status=pool(state.case)and 'removed'or batchCount and number==0 and 'spent'or 'surviving'
   if status=='spent'then
    consumed=consumed+1;spentMaterials[#spentMaterials+1]=meta
   elseif status=='removed'then
    if number~=0 then return nil,'UI exact removed pool material remains'end
    removedMaterials[#removedMaterials+1]=meta
   else
    if not unchanged(item,meta)or item:getContainer()~=root or number~=1 then return nil,'UI surviving exact material changed'end
    survivingMaterials[#survivingMaterials+1]=meta
   end
   materialStates[#materialStates+1]={id=meta.id,kind=meta.kind,condition=meta.condition,uses=meta.uses,state=status}
  end
  for _,meta in ipairs(state.sparePlanks)do
   local item=root:getItemById(meta.id)
   if not unchanged(item,meta)or item:getContainer()~=root or count(root,meta.id)~=1 then return nil,'UI substituted or changed a spare Plank'end
  end
 else
  for _,id in ipairs(state.materials)do if count(root,id)~=0 then return nil,'UI craft input remains'end end
  consumed=#state.materials
 end
 for _,id in ipairs(state.baselineOutputIds)do
  local item=root:getItemById(id)
  if not item or item:getFullType()~='Base.WoodenStick2'or item:getContainer()~=root or count(root,id)~=1 then return nil,'UI baseline output changed'end
  baseline[id]=true
 end
 local outputSource=root
 if require('QueueNeatOutputFixture').moveCase(state.case)then outputSource=assert(root:getItemById(state.bags[1])):getItemContainer()end
 local nativeOutputs=state.outputRouting and require('QueueNeatRoutedOutput').outputs(state.player,state.outputRouting)or list(outputSource)
 for _,item in ipairs(nativeOutputs)do
  if item:getFullType()=='Base.WoodenStick2'and not baseline[item:getID()]then
   if not state.outputRouting and(item:getContainer()~=outputSource or count(root,item:getID())~=1)then return nil,'UI output identity/endpoint differs'end
   outputIds[#outputIds+1]=item:getID()
  end
 end
 local expected=batchCount or failure(state.case)and 0 or #state.materials
 if batchCount and consumed~=batchCount then return nil,'Neat batch exact original plank payment differs'end
 if not pool(state.case)and #outputIds~=expected then return nil,'UI craft output count differs: '..#outputIds..' actual, '..expected..' expected'end
 table.sort(outputIds)
 local resources,returned,rootTools,bags={},0,{},{}
 local placementResult
 local returnSources,returnResources
 if state.returnSources then
  local result,reason=ReturnSources.verify(state)
  if not result then return nil,reason end
  returnSources,returnResources=result,reason
 end
 for i,meta in ipairs(state.toolMeta)do
  local bag=root:getItemById(state.bags[i]);local tool=root:getItemById(meta.id)
  if not bag or not instanceof(bag,'InventoryContainer')or bag:getContainer()~=root or count(root,bag:getID())~=1 then
   return nil,'UI exact source changed'
  end
  if state.placement and meta.id==state.placement.id then
   local actual=tool or Placement.find(state.placement.pose,meta.id)
   if not Placement.timingMatches(state.player,actual,state.placement)then return nil,'Neat placement native timing inputs changed'end
  end
  if state.returnSources then
   resources[i]=returnResources[i];returned=returned+1;bags[#bags+1]={meta=metadata(bag)}
  elseif state.placement and meta.id==state.placement.id and Placement.retainedCase(state.case,state.player,state.placement)then
   placementResult=Placement.keptSnapshot(state.player,state.placement)
   if not placementResult or not unchanged(tool,meta)or count(root,meta.id)~=1 then return nil,'Neat kept placed tool identity or hint differs'end
   rootTools[#rootTools+1]=metadata(tool)
   bags[#bags+1]={meta=metadata(bag)}
   resources[i]={id=meta.id,kind=meta.kind,condition=meta.condition,uses=meta.uses,sourceCount=0,rootCount=1}
  elseif state.placement and meta.id==state.placement.id then
   local worldTool=Placement.find(state.placement.pose,meta.id)
   local pose=Placement.pose(worldTool)
   if not unchanged(worldTool,meta)or count(root,meta.id)~=0 or not pose then return nil,'Neat authoritative tool identity differs'end
   if Placement.waitingCase(state.case)then
    placementResult=Placement.waitingSnapshot(state.player,state.placement)
    if not placementResult then return nil,'Neat waiting placed tool pose or endpoint changed'end
    state.verifiedPlacementPose=placementResult.pose
   else
    local renderOffsets=Placement.recalculate(worldTool)
    state.verifiedPlacementPose=renderOffsets.after
    placementResult={id=meta.id,pose=pose,blocked=state.blockedPlacement,renderOffsets=renderOffsets,
     storedHintCleared=worldTool:getModData().NeatCraftingReturnToPlace==nil}
    if Placement.movingCase(state.case)then
     local sq=state.player:getCurrentSquare();local origin=state.placement.pose
     placementResult.sameTile=sq and sq:getX()==origin.x and sq:getY()==origin.y and sq:getZ()==origin.z or false
     if not placementResult.sameTile then return nil,'pending placement authority left original square'end
    end
   end
   returned=returned+1
   resources[i]={id=meta.id,kind=meta.kind,condition=meta.condition,uses=meta.uses,sourceCount=0,rootCount=0,worldCount=1}
   bags[#bags+1]={meta=metadata(bag)}
  elseif state.worldSources then
   local source=World.fixed(state.worldSources[i],state.player)
   tool=tool or source and source:getItemById(meta.id)
   if not unchanged(tool,meta)then return nil,'world pickup exact tool changed'end
   local sourceCount=source and count(source,meta.id)or 0;local rootCount=tool:getContainer()==root and 1 or 0
   if count(root,meta.id)~=rootCount or sourceCount+rootCount~=1 then return nil,'world pickup exact tool endpoint differs'end
   if rootCount==1 then rootTools[#rootTools+1]=metadata(tool)end
   bags[#bags+1]={meta=metadata(bag)};returned=returned+sourceCount
   resources[i]={id=meta.id,kind=meta.kind,condition=meta.condition,uses=meta.uses,sourceCount=sourceCount,rootCount=rootCount}
  else
   if not unchanged(tool,meta)or count(root,meta.id)~=1 then return nil,'UI exact tool changed'end
   local sourceCount=count(bag:getItemContainer(),tool:getID());local rootCount=tool:getContainer()==root and 1 or 0
   if sourceCount+rootCount~=1 then return nil,'UI exact tool endpoint differs'end
   if rootCount==1 then rootTools[#rootTools+1]=metadata(tool)end
   bags[#bags+1]={meta=metadata(bag),tool=sourceCount==1 and metadata(tool)or nil}
   returned=returned+sourceCount
   resources[i]={id=meta.id,kind=meta.kind,condition=meta.condition,uses=meta.uses,sourceCount=sourceCount,rootCount=rootCount}
  end
 end
 local source=state.shelf and Shelf.container(state.shelf)
 local bagSource=Shelf.bagCase(state.case)
 local floorSource=Shelf.floorCase(state.case)
 local book=root:getItemById(state.book)or(floorSource and Shelf.floorBook(state.shelfSpec))or source and source:getItemById(state.book)
 local worldCount=floorSource and(Shelf.floorBook(state.shelfSpec)and 1 or 0)or source and not bagSource and count(source,state.book)or 0
 local rootCount=count(root,state.book)
 local expectedWorld=state.shelfSpec and state.shelfSpec.variant=='normal'
 if not book or book:getFullType()~='Base.BookCarpentry1'or rootCount+worldCount~=1
  or not floorSource and book:getContainer()~=(expectedWorld and source or root)then return nil,'UI independent book changed'end
 local value={case=state.case,materialIds=state.materials,consumed=consumed,outputIds=outputIds,outputs=#outputIds,
  resources=resources,toolsReturned=returned,bookId=book:getID(),tailRead=book:getAlreadyReadPages()==book:getNumberOfPages(),
  placement=placementResult,returnSources=returnSources}
 if state.worldSources then
  local result,reason
  if fixedPutBack(state.case)or require('QueueNeatWaitingWorld').isCase(state.case)then result,reason=require('QueueNeatWaitingWorld').verify(state)
  else result,reason=World.verify(state)end
  if not result then return nil,reason end
  value.worldSources=result
 end
 if state.reading then
  value.bookPages=book:getAlreadyReadPages()
  value.characterPages=state.player:getAlreadyReadPages(book:getFullType())
 end
 if state.shelf then
  local independent=root:getItemById(state.shelfSpec.tail)
  if not independent or independent:getFullType()~='Base.BookMechanic1'or independent:getContainer()~=root
   or count(root,independent:getID())~=1 then return nil,'shelf independent tail identity changed'end
  value.shelfResult={bookCount=rootCount+worldCount,bookContainer=expectedWorld and(bagSource and'bag'or'world')or'root',
   sourcePresent=Shelf.present(state.shelf,state.player),independentBookId=independent:getID(),
   independentRead=independent:getAlreadyReadPages()==independent:getNumberOfPages(),intervention=state.shelfIntervention or false}
  if floorSource then
   value.shelfResult.floorEndpoint=Shelf.floorEndpoint(state.player,Fixture.descriptor(state))
   local endpoint=value.shelfResult.floorEndpoint
   if endpoint.bookId~=state.book or endpoint.worldCount~=1 or endpoint.rootCount~=0 or not endpoint.sameSquare
    or not sameReceipt(endpoint.pose,state.shelfSpec.pose)then return nil,'borrowed floor book origin or pose changed'end
  end
  if bagSource then
   value.shelfResult.sourceBagId=state.shelf:getID()
   value.shelfResult.sourceWorn=Shelf.present(state.shelf,state.player)
   value.shelfResult.sourceCount=count(source,state.book)
   value.shelfResult.rootCount=book:getContainer()==root and 1 or 0
   local outerId=state.shelfSpec.outerBag or state.shelf:getID()
   if outerId~=state.bags[1]or not value.shelfResult.sourceWorn
    or value.shelfResult.sourceCount~=1 or value.shelfResult.rootCount~=0 then return nil,'borrowed worn bag endpoint changed'end
   if Shelf.nestedCase(state.case)then
    local endpoint=Fixture.wornBookEndpoint(state.player,Fixture.descriptor(state))
    value.shelfResult.outerBagId=endpoint.outerBagId;value.shelfResult.sourceNested=endpoint.sourceNested
    if endpoint.outerBagId~=state.shelfSpec.outerBag or not endpoint.sourceNested then return nil,'borrowed nested bag endpoint changed'end
    bags[1].nestedBookBag={meta=metadata(state.shelf),book=metadata(book)}
   else bags[1].borrowedBook=metadata(book)end
  end
 end
 if state.volume then
  local result,reason=Volume.verify(state);if not result then return nil,reason end
  value.volumeResult=result
 end
 if state.channel then
  local result,reason=Channel.verify(state);if not result then return nil,reason end
  value.channelResult=result
 end
 if state.activeBook then
  local active=root:getItemById(state.activeBook)
  if not active or active:getFullType()~='Base.BookMechanic1'or active:getContainer()~=root or count(root,state.activeBook)~=1 then
   return nil,'Neat independent current book changed'
  end
  value.activeBookId=state.activeBook;value.activeRead=active:getAlreadyReadPages()==active:getNumberOfPages()
 end
 if failure(state.case)then
  value.materialStates=materialStates;value.sparePlanks=state.sparePlanks
 end
 if pool(state.case)then
  value.introducedSpare=state.introducedSpare
  value.spentMaterials=spentMaterials;value.survivingMaterials=survivingMaterials;value.removedMaterials=removedMaterials
  value.outputPlankCounts={}
  for _,id in ipairs(outputIds)do
   value.outputPlankCounts[#value.outputPlankCounts+1]=root:getItemById(id):getModData()['Base.Plank']or 0
  end
 end
 if bodyFluid then
  value.bodyOutcome=consumed==1 and 'completed'or 'canceled'
  value.bodyReturned=consumed==1 and resources[1].sourceCount==1 and resources[2].sourceCount==1
 end
 if state.fluidInput then
  local fluid=require('QueueNeatFluidFixture')
  value.fluidInput=bodyFluid and fluid.bodySnapshot(state.player,state.fluidInput,consumed==1,value.bodyReturned)or (fluid.moveCase(state.case)and fluid.completed or fluid.verify)(state.player,state.fluidInput)
  if not value.fluidInput then return nil,'Neat waiting exact fluid identity, contents or source changed'end
  if not bodyFluid or value.bodyReturned then bags[1].fluidInput=value.fluidInput end
 end
 if require('QueueNeatOutputFixture').moveCase(state.case)or require('QueueNeatOutputFixture').pickupCase(state.case)then
  value.outputBag=require('QueueNeatOutputFixture').endpoint(state.player,{bags=state.bags,toolMeta=state.toolMeta,baselineOutputIds=state.baselineOutputIds},outputIds)
  bags[1].outputs={}
  for _,id in ipairs(outputIds)do bags[1].outputs[#bags[1].outputs+1]=metadata(root:getItemById(id))end
 end
 if state.outputRouting then value.outputRouting=require('QueueNeatRoutedOutput').endpoint(state.player,state.outputRouting,outputIds);state.verifiedOutputIds=outputIds end
 local cleanup={}
 if bodyFluid and not value.bodyReturned then cleanup[#cleanup+1]=metadata(assert(root:getItemById(state.fluidInput.id)))end
 for _,meta in ipairs(materialStates)do
  if meta.state=='surviving'then cleanup[#cleanup+1]=metadata(root:getItemById(meta.id))end
 end
 if state.introducedSpare then cleanup[#cleanup+1]=metadata(root:getItemById(state.introducedSpare.id))end
 if outputSource==root and not state.outputRouting then for _,id in ipairs(outputIds)do cleanup[#cleanup+1]=metadata(root:getItemById(id))end end
 if book:getContainer()==root then cleanup[#cleanup+1]=metadata(book)end
 if state.shelf then cleanup[#cleanup+1]=metadata(root:getItemById(state.shelfSpec.tail))end
 if state.activeBook then cleanup[#cleanup+1]=metadata(root:getItemById(state.activeBook))end
 for _,meta in ipairs(rootTools)do cleanup[#cleanup+1]=meta end
 state.cleanupRootItems=cleanup;state.cleanupBags=bags
 state.verified=true
 return value
end
return Fixture
