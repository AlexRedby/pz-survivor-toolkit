-- Exact paid towel and filled-sack observations on each process.
local F={}
local filled={gravel='Base.Gravelbag',dirt='Base.Dirtbag',sand='Base.Sandbag'}
local function terrain(at)
 local square=getCell():getGridSquare(at.x,at.y,at.z)
 if not square then return end
 return ISShovelGroundCursor.GetDirtGravelSand(square)
end
local function chooseGround(origin)
 for distance=1,12 do
  for dx=-distance,distance do for dy=-distance,distance do
   if math.abs(dx)+math.abs(dy)==distance then
    local at={x=origin.x+dx,y=origin.y+dy,z=origin.z}
    local kind,object=terrain(at)
    if filled[kind] and object:getSquare():isFree(false) then
     at.kind,at.index=kind,object:getObjectIndex()
     return at
    end
   end
  end end
 end
 error('No loaded diggable ground near field fixture')
end
local function groundChanged(at)
 local square=getCell():getGridSquare(at.x,at.y,at.z)
 if not square or at.index<0 or at.index>=square:getObjects():size()then return false end
 local object=square:getObjects():get(at.index)
 return object:hasModData() and object:getModData().shovelled==true or false
end
function F.wet(player)
 local parts=player:getBodyDamage():getBodyParts()
 for i=0,parts:size()-1 do parts:get(i):setWetness(80) end
 player:getStats():set(CharacterStat.WETNESS,80)
end
function F.snapshot(state)
 local p,ids=state.player,state.ids
 local inv=p:getInventory()
 local bag=inv:getItemById(ids.bagId)
 local tail=inv:getItemById(ids.tailId)
 if not bag or not tail then return end
 local function row(item)
  if not item then return false end
  local owner=item:getContainer()
  return {id=item:getID(),type=item:getFullType(),source=owner==bag:getItemContainer() and 'bag' or owner==inv and 'root' or 'other',
   uses=instanceof(item,'DrainableComboItem') and item:getCurrentUses() or false}
 end
 local outputs=ArrayList.new()
 inv:getAllTypeRecurse(ids.outputType,outputs)
 local result={}
 for i=0,outputs:size()-1 do result[#result+1]=row(outputs:get(i)) end
 table.sort(result,function(a,b)return a.id<b.id end)
 return {case=ids.case,bagId=ids.bagId,worn=p:getWornItems():contains(bag),
  input=row(inv:getItemById(ids.inputId)),tool=ids.toolId and row(inv:getItemById(ids.toolId)) or false,
  outputs=result,tailId=tail:getID(),tailAmount=tail:getFluidContainer():getAmount(),
  primary=p:getPrimaryHandItem() and p:getPrimaryHandItem():getID() or false,
  secondary=p:getSecondaryHandItem() and p:getSecondaryHandItem():getID() or false,
  shovelled=ids.ground and groundChanged(ids.ground) or false,terminal=state.towelTerminal or false}
end
function F.prepare(p,case,at,proof)
 local inv=p:getInventory()
 local ground=case=='ground-fill' and chooseGround(at) or nil
 local outputType=ground and filled[ground.kind] or 'Base.BathTowelWet'
 assert(not inv:getFirstTypeRecurse(outputType),'foreign output in field fixture')
 local bag=assert(inv:AddItem('Base.Bag_Military'))
 assert(not p:getWornItem(bag:canBeEquipped()) and not p:getPrimaryHandItem() and not p:getSecondaryHandItem(),'field setup requires empty bag slot and hands')
 local storage=bag:getItemContainer();storage:setExplored(true)
 local input=assert(storage:AddItem(ground and 'Base.EmptySandbag' or 'Base.BathTowel'))
 local tool=ground and assert(storage:AddItem('Base.Shovel'))
 if not ground then
  input:setUsedDelta(case=='towel-deplete' and input:getUseDelta() or 1)
  F.wet(p)
 end
 local tail=assert(inv:AddItem('Base.WaterBottle'))
 local fluid=tail:getFluidContainer();fluid:Empty();fluid:addFluid(Fluid.Water,1)
 p:setWornItem(bag:canBeEquipped(),bag)
 if isServer() then
  sendAddItemToContainer(inv,bag);sendAddItemToContainer(inv,tail);sendClothing(p,bag:canBeEquipped(),bag)
 end
 local ids={case=case,placement=at,placementProof=proof,bagId=bag:getID(),inputId=input:getID(),outputType=outputType,
  ground=ground,toolId=tool and tool:getID(),tailId=tail:getID()}
 local state={player=p,ids=ids}
 ids.baseline=assert(F.snapshot(state))
 return state
end
function F.resolve(p,ids)
 local state={player=p,ids=ids}
 local row=F.snapshot(state)
 if row and row.worn and row.input and row.input.source=='bag' and row.input.id==ids.inputId
  and row.input.uses==ids.baseline.input.uses and (not ids.toolId or row.tool and row.tool.source=='bag')
  and (not ids.ground or terrain(ids.ground)==ids.ground.kind) then return state end
end
function F.acceptTerminal(state,value)
 assert(not state.ids.ground and type(value)=='table'and value.source=='chosen-native-drying'and value.inputId==state.ids.inputId
  and type(value.nativeRef)=='string'and value.nativeRef~=''and type(value.editor)=='boolean'
  and(value.outcome=='performed'or value.outcome=='stopped')and(value.tailDisposition=='retained'or value.tailDisposition=='removed'),
  'invalid chosen drying terminal')
 local keys={source=true,outcome=true,nativeRef=true,inputId=true,outputId=true,tailDisposition=true,editor=true}
 for key in pairs(value)do assert(keys[key],'unknown drying terminal field')end
 if state.towelTerminal then
  for key in pairs(keys)do assert(state.towelTerminal[key]==value[key],'conflicting chosen drying terminal')end
  return false
 end
 state.towelTerminal=value;return true
end
function F.publishTerminal(state,terminal)
 -- The existing Verify request carries this fact alongside its exact scene.
 return F.acceptTerminal(state,terminal)
end
function F.verify(state)
 local r=F.snapshot(state)
 if not r or not r.worn or r.primary or r.secondary then return end
 local ids=state.ids
 local terminal=state.towelTerminal
 if not ids.ground then
  if not terminal then return end
  local expected=ids.case~='towel-stop'and(terminal.outcome=='performed'or terminal.editor==true)and'retained'or'removed'
  if terminal.tailDisposition~=expected then return end
 end
 if ids.case=='towel-stop' then
  if terminal.outcome~='stopped'or terminal.tailDisposition~='removed'then return end
  if not r.input or r.input.source~='root' or r.input.uses<=0 or r.input.uses>=ids.baseline.input.uses
   or #r.outputs~=0 or r.tailAmount~=ids.baseline.tailAmount then return end
 else
  local output=r.outputs[1]
  local completed=ids.ground or terminal.outcome=='performed'
  local source=completed and'bag'or'root'
  local tailAmount=ids.ground or terminal.tailDisposition=='retained'
  if r.input or #r.outputs~=1 or not output or output.id==ids.inputId or output.source~=source
   or r.tailAmount~=(tailAmount and 0 or ids.baseline.tailAmount)then return end
  if not ids.ground and terminal.outputId~=output.id then return end
  if ids.ground and (not r.tool or r.tool.source~='bag' or not r.shovelled or output.uses~=1) then return end
 end
 r.authority=not isClient()
 state.final=r;state.verified=true
 return r
end
function F.dispose(state)
 assert(state.verified,'unverified field fixture cleanup')
 local p,ids=state.player,state.ids
 local inv=p:getInventory();local bag=assert(inv:getItemById(ids.bagId))
 local owned={[ids.inputId]=true}
 if ids.toolId then owned[ids.toolId]=true end
 for _,row in ipairs(state.final.outputs)do owned[row.id]=true end
 local items=bag:getItemContainer():getItems()
 for i=0,items:size()-1 do assert(owned[items:get(i):getID()],'foreign item in field fixture bag') end
 -- A wet towel keeps sending server stat updates as it dries. Retire owned
 -- contents from the cell before unlinking their disposable parent bag.
 for i=0,items:size()-1 do getCell():addToProcessItemsRemove(items:get(i)) end
 if ids.case=='towel-stop' then
  local input=assert(inv:getItemById(ids.inputId))
  assert(input:getFullType()=='Base.BathTowel' and not p:isEquipped(input),'interrupted towel identity or location changed')
  getCell():addToProcessItemsRemove(input)
  inv:Remove(input);if isServer()then sendRemoveItemFromContainer(inv,input)end
 end
 for _,row in ipairs(state.final.outputs)do if row.source=='root'then
  local item=assert(inv:getItemById(row.id));assert(item:getFullType()==ids.outputType and not p:isEquipped(item),'interrupted wet towel identity changed')
  getCell():addToProcessItemsRemove(item);inv:Remove(item);if isServer()then sendRemoveItemFromContainer(inv,item)end
 end end
 p:removeWornItem(bag,false)
 if isServer()then sendClothing(p,bag:canBeEquipped(),nil)end
 for _,item in ipairs({bag,assert(inv:getItemById(ids.tailId))}) do
  inv:Remove(item);if isServer() then sendRemoveItemFromContainer(inv,item)end
 end
end
return F
