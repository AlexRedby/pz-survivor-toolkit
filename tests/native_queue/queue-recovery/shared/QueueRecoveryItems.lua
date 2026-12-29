local Fixture = {}
local config=require 'QueueTestSelection'
local Placement = require 'QueueEnergyPlacement'
local consumables={active='Base.Cereal',food='Base.Cereal',decoy='Base.Cereal',drink='Base.WaterBottle',tail='Base.BookCooking1'}
local handcraft={active='Base.Cereal',craft='Base.Sheet',decoy='Base.Sheet',tail='Base.BookCooking1'}

function Fixture.isItemCase(case)
 return case=='untouched-consumption' or case=='untouched-handcraft'
end

local observedDrink=config.kind=='mp' and config.cases and config.cases[1]=='untouched-consumption'
Fixture.observedDrink=observedDrink

function Fixture.inventoryMenu(case)
 return case=='untouched-handcraft' and config.options and config.options.handcraft_inventory_menu==true
end
function Fixture.inventoryLoss(case)
 return Fixture.inventoryMenu(case) and config.options.handcraft_inventory_loss or false
end

local function confirmLoss(state,boundary,decoy)
 local root=state.player:getInventory()
 local sheetId,decoyId=state.ids.items.craft.id,state.ids.items.decoy.id
 assert(not root:getItemById(sheetId) and root:getItemById(decoyId)==decoy and decoy:getContainer()==root,
  'fixture loss changed wrong Sheet')
 local receipt={case=state.ids.case,boundary=boundary,sheetId=sheetId,decoyId=decoyId,exactRemoval=true}
 state.loss=receipt
 return receipt
end

function Fixture.loseSheet(state,boundary,localAuthority)
 assert(boundary and Fixture.inventoryLoss(state.ids.case)==boundary and state.baseline and not state.loss,
  'unauthorized or repeated fixture loss')
 -- In SP both observations share one inventory. Remove the Sheet once and
 -- check the same physical change from the independently recorded baseline.
 if localAuthority then
  assert(not isClient() and not isServer() and localAuthority~=state and not localAuthority.loss
   and localAuthority.player==state.player and localAuthority.ids==state.ids
   and Fixture.same(localAuthority.baseline,state.baseline),'different local authority baseline')
 end
 local root=state.player:getInventory()
 local sheetId,decoyId=state.ids.items.craft.id,state.ids.items.decoy.id
 local sheet,decoy=root:getItemById(sheetId),root:getItemById(decoyId)
 assert(sheet and decoy and sheet~=decoy and sheet:getContainer()==root and decoy:getContainer()==root
  and sheet:getFullType()=='Base.Sheet' and decoy:getFullType()=='Base.Sheet','fixture loss needs the exact root Sheet and decoy')
 root:Remove(sheet)
 local receipt=confirmLoss(state,boundary,decoy)
 if localAuthority then return receipt,confirmLoss(localAuthority,boundary,decoy) end
 return receipt
end

local portion = .25
Fixture.portion = portion

function Fixture.same(a,b)
 if type(a)~=type(b) then return false end
 if type(a)~='table' then return a==b end
 for k,v in pairs(a) do if not Fixture.same(v,b[k]) then return false end end
 for k in pairs(b) do if a[k]==nil then return false end end
 return true
end

local function close(a,b)
 return type(a)=='number' and type(b)=='number' and math.abs(a-b)<.00001
end

local function hands(player)
 local primary,secondary=player:getPrimaryHandItem(),player:getSecondaryHandItem()
 return {primary=primary and primary:getID() or false,secondary=secondary and secondary:getID() or false}
end

local function collect(container,ids)
 local values=container:getItems()
 for i=0,values:size()-1 do
  local value=values:get(i)
  ids[#ids+1]=value:getID()
  if instanceof(value,'InventoryContainer') then collect(value:getItemContainer(),ids) end
 end
end

function Fixture.snapshot(state)
 local player,spec=state.player,state.ids
 local root=player:getInventory()
 local carried={}
 collect(root,carried)
 table.sort(carried)
 local row={case=spec.case,carried=carried,hands=hands(player),items={}}
 local craft=spec.case=='untouched-handcraft'
 if craft then
  row.output=false
  local items=root:getItems()
  for i=0,items:size()-1 do
   local output=items:get(i)
   if output:getFullType()=='Base.SheetRope' then
    if row.output then return end
    row.output={id=output:getID(),type=output:getFullType()}
   end
  end
 end
 for name,identity in pairs(spec.items) do
  local item=root:getItemById(identity.id)
  if not item and name=='craft' and (row.output or state.loss) then
   row.items[name]=false
  elseif not item or item:getContainer()~=root or item:getFullType()~=identity.type then return
  else
   local rowItem={id=item:getID(),type=item:getFullType(),favorite=item:isFavorite()}
   if name=='drink' then
    local fluid=item:getFluidContainer()
    if not fluid or not fluid:isPureFluid(Fluid.Water) then return end
    rowItem.amount,rowItem.capacity=fluid:getAmount(),fluid:getCapacity()
   elseif name=='tail' then
    rowItem.pages,rowItem.total=item:getAlreadyReadPages(),item:getNumberOfPages()
    rowItem.characterPages=player:getAlreadyReadPages(identity.type)
   elseif instanceof(item,'Food') then
    rowItem.remaining,rowItem.base=item:getHungChange(),item:getBaseHunger()
   end
   row.items[name]=rowItem
  end
 end
 return row
end

local function sameIdentities(a,b)
 if not a or not b or not Fixture.same(a.carried,b.carried) or not Fixture.same(a.hands,b.hands) then return false end
 for name,item in pairs(a.items) do
  local other=b.items[name]
  if not item or not other or other.id~=item.id or other.type~=item.type or other.favorite~=item.favorite then return false end
 end
 return true
end

function Fixture.prepare(player,case,mode,target,proof)
 assert(Fixture.isItemCase(case) and not isClient() and Placement.at(player,target))
 local types=case=='untouched-handcraft' and handcraft or consumables
 assert(proof.mode==(isServer() and 'replica' or 'local'),'consumable recovery authority placement differs')
 local root=player:getInventory()
 local spec={case=case,mode=mode,origin=Placement.target(target),placementProof=proof,items={}}
 for name,kind in pairs(types) do
  local item=assert(root:AddItem(kind))
  if name=='drink' then
   local fluid=assert(item:getFluidContainer())
   fluid:Empty()
   fluid:addFluid(Fluid.Water,fluid:getCapacity()*.5)
  elseif name=='tail' then
   local remaining=item:getNumberOfPages()-1
   assert(remaining>0)
   item:setAlreadyReadPages(remaining)
   player:setAlreadyReadPages(kind,remaining)
  end
  spec.items[name]={id=item:getID(),type=kind}
  if isServer() then sendAddItemToContainer(root,item) end
 end
 player:setAutoDrink(false)
 player:getStats():set(CharacterStat.HUNGER,.8)
 player:getStats():set(CharacterStat.THIRST,.8)
 player:getBodyDamage():setHealthFromFoodTimer(0)
 player:getMoodles():Update()
 local state={player=player,ids=spec}
 if observedDrink then
  assert(queueRecoveryWatchDrink(player,root:getItemById(spec.items.drink.id)),'server drink observer unavailable')
 end
 spec.input=assert(Fixture.snapshot(state),'item recovery seeds unavailable')
 assert(not spec.input.output,'craft fixture requires an initially empty sheet-rope output set')
 return state
end

function Fixture.resolve(player,spec)
 local root=player:getInventory()
 local tail=root:getItemById(spec.items.tail.id)
 if not tail then return end
 player:setAlreadyReadPages(spec.items.tail.type,spec.input.items.tail.pages)
 local state={player=player,ids=spec}
 if Fixture.same(Fixture.snapshot(state),spec.input) then return state end
end

function Fixture.baseline(state)
 local row=Fixture.snapshot(state)
 local original=state.ids.input
 if not sameIdentities(row,original) then return end
 if row.output then return end
 local active=row.items.active
 if active.base~=original.items.active.base or active.remaining<active.base or active.remaining>=0 then return end
 for name,item in pairs(row.items) do
  if name~='active' and not Fixture.same(item,original.items[name]) then return end
 end
 state.baseline=row
 return row
end

local function drinkAmount(state,original)
 if not observedDrink then return original.amount*(1-portion) end
 local debit=state.drinkDebit
 if not debit or debit.actor~='client1' or debit.id~=original.id or debit.initial~=original.amount then return end
 if state.ids.mode=='native' then
  if debit.actions==0 and debit.portion==0 and debit.events==0 and debit.peak==0 and debit.after==original.amount then
   return original.amount
  end
  return
 end
 if debit.actions~=1 or debit.events<=0 or debit.portion~=portion or debit.peak<=0
     or not close(debit.after,original.amount*(1-portion*debit.peak)) then return end
 -- B42.23 completes at 1 but a later-than-planned drinkFluid tick can already
 -- have debited more. Require the exact measured amount within the Host cap.
 local peak=math.max(1,debit.peak)
 if original.amount*portion*(peak-1)>.01 then return end
 return original.amount*(1-portion*peak)
end

function Fixture.verify(state)
 local row,baseline=Fixture.snapshot(state),state.baseline
 if not row or not baseline then return nil,row end
 if state.ids.case=='untouched-handcraft' and state.ids.mode=='toolkit' then
  if (state.loss and row.output~=false or not state.loss and not row.output)
      or row.items.craft~=false or not Fixture.same(row.hands,baseline.hands) then return nil,row end
  local expected={}
  for _,id in ipairs(baseline.carried) do
   if row.output and id==row.output.id then return nil,row end
   if id~=baseline.items.craft.id then expected[#expected+1]=id end
  end
  if row.output then expected[#expected+1]=row.output.id end
  table.sort(expected)
  if not Fixture.same(row.carried,expected) or not Fixture.same(row.items.active,baseline.items.active)
      or not Fixture.same(row.items.decoy,baseline.items.decoy) then return nil,row end
  local tail,original=row.items.tail,baseline.items.tail
  if tail.id~=original.id or tail.type~=original.type or tail.favorite~=original.favorite or tail.total~=original.total
      or tail.pages~=tail.total or tail.characterPages~=tail.total then return nil,row end
  return row
 end
 if not sameIdentities(row,baseline) then return nil,row end
 if state.ids.mode=='native' then
  if observedDrink and not drinkAmount(state,baseline.items.drink) then return nil,row end
  if Fixture.same(row,baseline) then return row end
  return nil,row
 end
 local expected=baseline.items
 local actual=row.items
 if not Fixture.same(actual.active,expected.active) or not Fixture.same(actual.decoy,expected.decoy)
    or actual.food.base~=expected.food.base
    or not close(actual.food.remaining,expected.food.remaining-expected.food.base*portion)
    or actual.drink.capacity~=expected.drink.capacity or not close(actual.drink.amount,drinkAmount(state,expected.drink))
    or actual.tail.total~=expected.tail.total or actual.tail.pages~=actual.tail.total
    or actual.tail.characterPages~=actual.tail.total then return nil,row end
 return row
end

return Fixture
