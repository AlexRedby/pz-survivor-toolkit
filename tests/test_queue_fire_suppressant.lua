-- Check the authority envelope, stock output conservation and typed fluid API.
local root=ProjectRoot or '.'
local nativeRequire=require
local modules={QueueHealthEvents={encode=function()return '{}'end},['FireFighting/FireFighting']=true}
require=function(name)return modules[name]or nativeRequire(name)end
modules.QueueFireExtinguisher=assert(loadfile(root..'/tests/native_queue/fire/shared/QueueFireExtinguisher.lua'))()
modules.QueueFirePlacement={authority=function(_,_,_,target)return target end}
local host=true
isClient=function()return false end
isServer=function()return host end
instanceof=function(value,class)return value.class==class end
IsoFlagType={burning='burning'}
Fluid={Water='Water',TaintedWater='TaintedWater'}
ZomboidGlobals={fireFightingFluidContainerMillilitresPerUse=100}
local function list(items)
 return{size=function()return #items end,get=function(_,i)return items[i+1]end,isEmpty=function()return #items==0 end}
end
local nextID=0
local function container(owner)
 local c={items={}}
 function c:getContainingItem()return owner end
 function c:isItemAllowed(item)return owner and owner.kind=='Base.Bag_DuffelBag'and item.kind=='Base.CanteenCowboy'end
 function c:hasRoomFor(p,item)return self:isItemAllowed(item)and #self.items==0 and owner.container==p:getInventory()end
 function c:getItems()return list(self.items)end
 function c:getItemById(id)
  for _,item in ipairs(self.items)do
   if item.id==id then return item end
   if item.class=='InventoryContainer'then local found=item.contents:getItemById(id);if found then return found end end
  end
 end
 function c:AddItem(kind)
  nextID=nextID+1
  local item={id=nextID,kind=kind,container=self,condition=1,uses=0,read=0}
  if kind=='Base.Sandbag'or kind=='Base.Dirtbag'or kind=='Base.Gravelbag'then item.class='DrainableComboItem'
  elseif kind=='Base.CanteenCowboy'or kind=='Base.KnapsackSprayer'or kind=='Base.KnapsackSprayer_Stowed'
   or kind=='Base.Shoulderpads_Football'then item.class='Clothing'
  elseif kind=='Base.Bag_HydrationBackpack'or kind=='Base.EmptySandbag'or kind=='Base.Bag_DuffelBag'or kind=='Base.Bag_Satchel'then
   item.class='InventoryContainer';item.contents=container(item)
  else item.class='InventoryItem'end
  function item:getBodyLocation()
   if self.kind=='Base.Shoulderpads_Football'then return 'base:sportshoulderpad'end
   return self.kind=='Base.CanteenCowboy'and 'base:satchel'or 'base:back'
  end
  function item:canBeEquipped()return self.kind=='Base.Bag_Satchel'and 'base:satchel'or 'base:back'end
  function item:getID()return self.id end
  function item:getFullType()return self.kind end
  function item:getCondition()return self.condition end
  function item:getContainer()return self.container end
  function item:getItemContainer()return self.contents end
  function item:setCurrentUses(value)self.uses=value end
  function item:getCurrentUses()return self.uses end
  function item:getFluidContainer()return self.fluid end
  if item.class=='DrainableComboItem'then function item:getReplaceOnDepleteFullType()return 'Base.EmptySandbag'end end
  function item:getNumberOfPages()return 20 end
  function item:setAlreadyReadPages(value)self.read=value end
  function item:getAlreadyReadPages()return self.read end
  function item:isWaterSource()return self.fluid and self.fluid.amount>=1 end
  if kind=='Base.WaterBottle'or kind=='Base.BucketEmpty'or kind=='Base.CanteenCowboy'or kind=='Base.Bag_HydrationBackpack'or kind=='Base.KnapsackSprayer'or kind=='Base.KnapsackSprayer_Stowed'then
   local fc={amount=0}
   function fc:Empty()self.amount=0;self.kind=nil end
   function fc:addFluid(kind,amount)self.kind=kind;self.amount=amount end
   function fc:getAmount()return self.amount end
   function fc:getPrimaryFluid()if self.amount>0 then return{getFluidTypeString=function()return self.kind end}end end
   item.fluid=fc
  end
  self.items[#self.items+1]=item;return item
 end
 return c
end
FireFighting={isExtinguisher=function(item)return item.class=='DrainableComboItem'and item.uses>=1 or item:isWaterSource()end,
 getExtinguisherUses=function(item)return item.fluid and 10 or 1 end}
local squares={}
local function square(x,y,z)
 local key=x..','..y..','..z
 if not squares[key]then
  local sq={objects={},burning=false}
  function sq:getObjects()return list(self.objects)end
  function sq:has()return self.burning end
  function sq:stopFire()self.objects={};self.burning=false end
  squares[key]=sq
 end
 return squares[key]
end
local cell={getGridSquare=function(_,x,y,z)return square(x,y,z)end}
getCell=function()return cell end
stopFire=function(sq)sq:stopFire()end
IsoFireManager={StartFire=function(_,sq,_,_,life)
 assert(not host or life<=3000,'Host fire lifetime cannot roundtrip StartFirePacket')
 local fire={class='IsoFire'}
 function fire:isPermanent()return false end
 function fire:setSpreadDelay()end
 function fire:setLife(value)assert(value==life)end
 function fire:getObjectIndex()return 0 end
 sq.burning=true;sq.objects[#sq.objects+1]=fire
end}
sendAddItemToContainer=function()end
sendClothing=function()end
getPlayerInventory=function(index)assert(index==0);return{refreshBackpacks=function()end}end
local locations={}
function locations:isExclusive(a,b)
 return a=='base:back'and b=='base:sportshoulderpad'or a=='base:sportshoulderpad'and b=='base:back'
end
local function actor()
 local p={inventory=container(),worn={}}
 function p:getPlayerNum()return 0 end
 function p:getBodyLocationGroup()return locations end
 function p:getWornItem(slot)return self.worn[slot]end
 function p:setWornItem(slot,item)self.worn[slot]=item end
 function p:getWornItems()return{contains=function(_,item)for _,value in pairs(self.worn)do if value==item then return true end end;return false end}end
 function p:getInventory()return self.inventory end
 function p:getUsername()return 'fixture' end
 function p:setGodMod()end
 function p:setGhostMode()end
 function p:setAlreadyReadPages()end
 function p:getPrimaryHandItem()return self.primary end
 function p:getSecondaryHandItem()return self.secondary end
 function p:setPrimaryHandItem(item)self.primary=item end
 function p:setSecondaryHandItem(item)self.secondary=item end
 return p
end
local F=assert(loadfile(root..'/tests/native_queue/fire/shared/QueueFireSuppressant.lua'))()
local function remove(c,item)
 for i,value in ipairs(c.items)do if value==item then table.remove(c.items,i);item.container=nil;return end end
 error('missing exact fixture item')
end
for _,network in ipairs({true,false})do
 host=network
 for case,spec in pairs(F.cases)do
  squares={}
  local p=actor();local inv=p:getInventory();local stale=inv:AddItem('Base.EmptySandbag')
  local ids=F.prepare(p,case,{x=1,y=2,z=0},{},1)
  assert(#ids.fires==(spec.fires or 1)and #ids.baseline.outputs==0,'wrong native target/output baseline')
  local tool=assert(inv:getItemById(ids.tool))
  if spec.worn then
   assert(ids.baseline.worn.slotItem==ids.tool and ids.baseline.worn.worn)
   -- Owning Host client initializes the exact slot after resource replication.
   p:setWornItem(spec.worn,nil)
   isClient=function()return true end;F.initializeLoadout(p,ids);isClient=function()return false end
   assert(p:getWornItem(spec.worn)==tool,'owner loadout omitted exact worn source')
   if not spec.active then p:setWornItem(spec.worn,nil)end -- native ISEquipWeaponAction.complete
  end
  p:setPrimaryHandItem(tool)
  if spec.stop then
   inv:getItemById(ids.book):setAlreadyReadPages(20)
   assert(not F.verify(p,case),'early stop accepted a reader that did not stop')
   inv:getItemById(ids.book):setAlreadyReadPages(19)
   -- A stop keeps the stock tool equipped, both hands and every resource intact.
  else
   for _,position in ipairs(ids.fires)do F.square(position):stopFire()end
   if spec.fluid then tool.fluid.amount=spec.remaining or spec.amount-(spec.fires or 1)
   elseif spec.last then remove(inv,tool);p:setPrimaryHandItem(inv:AddItem('Base.EmptySandbag'))
   else tool.uses=tool.uses-1 end
   assert(not F.verify(p,case),'authority accepted success before old grip/reader completion')
   if not spec.laterTransfer then
    p:setPrimaryHandItem(assert(inv:getItemById(spec.laterPrimary and ids.replacement or spec.active and ids.tool or ids.oldPrimary)))
   end
   inv:getItemById(ids.book):setAlreadyReadPages(20)
   if spec.laterTransfer then
    local bag=assert(inv:getItemById(ids.destination))
    local dest=bag:getItemContainer()
    assert(p:getPrimaryHandItem()==tool and p:getWornItem('base:back')==bag and dest:hasRoomFor(p,tool))
    p:setPrimaryHandItem(nil)
    assert(not F.verify(p,case),'authority accepted unequip without the requested transfer')
    remove(inv,tool);tool.container=dest;dest.items[#dest.items+1]=tool
    p:setWornItem(spec.worn,tool)
    assert(not F.verify(p,case),'authority accepted a transferred tool still worn')
    p:setWornItem(spec.worn,nil)
   elseif spec.laterWear then
    local choice=assert(inv:getItemById(ids.choice))
    p:setWornItem(spec.worn,tool)
    assert(not F.verify(p,case),'authority accepted the old tool instead of the later choice')
    p:setWornItem(spec.worn,nil)
    assert(not F.verify(p,case),'authority accepted a missing later choice')
    p:setWornItem(ids.choiceSlot,choice)
   elseif spec.worn then
    if not spec.active then assert(not F.verify(p,case),'authority accepted success before worn slot restoration')end
    p:setWornItem(spec.worn,tool)
    if spec.contents then
     local content=tool:getItemContainer():getItemById(ids.content.id)
     content.condition=content.condition+1
     assert(not F.verify(p,case),'authority accepted changed exact backpack content')
     content.condition=content.condition-1
     local extra=tool:getItemContainer():AddItem('Base.Eraser')
     assert(not F.verify(p,case),'authority accepted additional backpack content')
     remove(tool:getItemContainer(),extra)
    end
   end
   if spec.fluid then
    local amount=tool.fluid.amount;tool.fluid.amount=amount+.1
    assert(not F.verify(p,case),'authority accepted an incorrect exact fluid debit')
    tool.fluid.amount=amount
   elseif spec.last then
    local duplicate=inv:AddItem('Base.EmptySandbag')
    assert(not F.verify(p,case),'authority accepted duplicate native outputs')
    remove(inv,duplicate)
   end
  end
  local result,reason=F.verify(p,case)
  assert(result,reason)
  assert(result.after.secondary==ids.oldSecondary and inv:getItemById(stale.id)==stale,'untouched stock inventory changed')
 end
end
print('Fire suppressant authority checks passed: typed water, exact debits, real target rows, sack output conservation and old grip.')

-- The stock client packet rewrites the Lua body and its nested item references.
-- An exact paid receipt can authorize that replacement, never a lookalike.
do
 local p=actor()
 local inv=p:getInventory()
 inv.contains=function(self,item)return item and item:getContainer()==self end
 inv.getItemWithIDRecursiv=inv.getItemById
 local tool=inv:AddItem('Base.Dirtbag')
 tool:setCurrentUses(1)
 tool.isKeepOnDeplete=function()return false end
 local area={square(1,2,0)}
 local function noop()end
 ISPutOutFire={}
 for _,key in ipairs({'new','isValid','start','stop','update','perform','complete','useItem','getDuration'})do
  ISPutOutFire[key]=noop
 end
 ISExtinguishCursor={create=noop,getSquares=function()return area end,getTopLeftOfSquares=function(_,...)return ... end}
 ISWorldObjectContextMenu={equip2=noop}
 FireFighting.getExtinguisher=noop
 FireFighting.getWaterUsesInteger=noop
 getActivatedMods=function()return{contains=function()return false end}end
 isClient=function()return true end
 modules['TimedActions/ISPutOutFire']=true
 modules['PZSurvivorToolkit/SourceProof']={own=function(owner,key)return owner[key]end,
  closure=function(fn)return type(fn)=='function'end,matches=function()return true end,
  captureBindings=function()return function()return true end end}
 local binding,target
 local proof
 PZSurvivorToolkit={
  ActionQueueRestoration={prepareOwnHandIntent=function()return true end},
  ActionQueueWorldScrap={extinguisher=function(_,_,value,owner)target,binding=value,owner end},
  ActionQueueAcknowledgements={extinguishOutcome=function()return 'completed'end,extinguishPayment=function()return proof end},
  Settings={automaticRestoration=function()return true end},
 }
 local toolkit=root..'/PZSurvivorToolkit/42/media/lua/client/PZSurvivorToolkit/'
 modules['PZSurvivorToolkit/ActionQueueToolPreparation']=assert(loadfile(toolkit..'ActionQueueToolPreparation.lua'))()
 local restoration=assert(loadfile(toolkit..'ActionQueueExtinguisherRestoration.lua'))()
 assert(restoration.install())
 local cursor=setmetatable({character=p,extinguisher=tool},{__index=ISExtinguishCursor})
 cursor:create(1,2,0)
 assert(binding and target.input.id==tool:getID())
 p:setPrimaryHandItem(tool)
 local body={character=p,item=tool,usesPerSquare=1,squares=area,isValid=function()return false end}
 local started=assert(binding.observeStarted(body,target))
 remove(inv,tool)
 p:setPrimaryHandItem(nil)
 local replacement=inv:AddItem('Base.EmptySandbag')
 local lookalike=inv:AddItem('Base.EmptySandbag')
 body.item,target.input.item=replacement,replacement
 local visible,replica=binding.resultVisible(body,target,started)
 assert(visible and replica==replacement,'stock replacement did not preserve the admitted stop race')
 proof={itemId=tool:getID(),fullType=tool:getFullType(),kind='uses',usesPerSquare=1,squares=1,
  remainingUses=0,replacementId=lookalike:getID(),replacementType='Base.EmptySandbag'}
 assert(not binding.paid(body,target,started,'started'),'pre-terminal replica earned a return')
 assert(not binding.paid(body,target,started,'completed'),'wrong empty sack earned a return')
 proof.replacementId=replacement:getID()
 assert(binding.paid(body,target,started,'completed'),'exact authority replacement did not earn a return')
 assert(started.spent.id==tool:getID() and started.replacement==replacement)

 -- A worn water source earns a slot only when it was worn on admission.
 -- Native Wear must wait for the real grip and reject an occupied slot.
 ItemTag={REPLACE_PRIMARY='replacePrimary',WEARABLE='wearable'}
 ItemBodyLocation={SATCHEL='base:satchel',BACK='base:back'}
 getClassSimpleName=function(item)return item.class end
 p.isEquippedClothing=function(self,item)return self:getWornItems():contains(item)end
 p.getClothingItem_Back=function(self)return self:getWornItem(ItemBodyLocation.BACK)end
 PZSurvivorToolkit.ActionQueueClothing={clothingWornState=function(a,slot)
  return true,a.character:getWornItem(slot)
 end}
 local canteen=inv:AddItem('Base.CanteenCowboy')
 canteen:getFluidContainer():addFluid('Water',1.5)
 canteen.getAttachedSlot=function()return -1 end
 canteen.isBroken=function()return false end
 canteen.isForceDropHeavyItem=function()return false end
 canteen.hasTag=function()return false end
 canteen.getCategory=function()return 'Clothing'end
 local satchel=ItemBodyLocation.SATCHEL
 p:setWornItem(satchel,canteen)
 cursor.extinguisher=canteen
 cursor:create(1,2,0)
 local gear={character=p,item=canteen}
 assert(binding.captureWorn(gear,target,canteen)==satchel)
 p:setWornItem(satchel,nil);p:setPrimaryHandItem(canteen)
 assert(not binding.mayRestoreWorn(gear,target,canteen,satchel))
 p:setPrimaryHandItem(nil);p:setWornItem(satchel,lookalike)
 assert(not binding.mayRestoreWorn(gear,target,canteen,satchel))
 p:setWornItem(satchel,nil)
 assert(binding.mayRestoreWorn(gear,target,canteen,satchel))
end
print('Fire suppressant client accepted only the exact replicated replacement for the paid original sack.')
