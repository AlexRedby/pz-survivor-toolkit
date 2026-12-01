-- A stock pump and generator in the disposable fixture world; no producer/body overrides.
local S={sprite='location_shop_fossoil_01_12'}
function S.isCase(case)return case=='station-editor-on'or case=='station-editor-off'end
local function tile(square)return{x=square:getX(),y=square:getY(),z=square:getZ()}end
local function square(where)
 local result=getCell():getGridSquare(where.x,where.y,where.z)
 assert(result,'station square unloaded')
 return result
end
local function clear(s)return s and s:getFloor()and s:isFree(false)and not s:isVehicleIntersecting()and s:getObjects():size()==1 end
local function choose(origin,minRadius,maxRadius,accept)
 for radius=minRadius,maxRadius do for dx=-radius,radius do for dy=-radius,radius do
  if math.max(math.abs(dx),math.abs(dy))==radius then
   local s=getCell():getGridSquare(math.floor(origin.x)+dx,math.floor(origin.y)+dy,origin.z)
   if clear(s)and accept(s)then return tile(s)end
  end
 end end end
 error('no clear native station fixture square')
end
function S.layout(vehicle,layout)
 -- Leave collision clearance for the Host replica while staying inside the
 -- stock part menu's four-tile interaction radius. The path action approaches the inlet.
 layout.placement=choose(layout.inlet,1,3,function(s)
  local x,y=s:getX()+.5,s:getY()+.5
  local dx,dy=x-vehicle:getX(),y-vehicle:getY()
  local distanceSquared=dx*dx+dy*dy
  return distanceSquared>=8 and distanceSquared<12
     and dx*(layout.inlet.x-vehicle:getX())+dy*(layout.inlet.y-vehicle:getY())>0
     and not vehicle:circleIntersects(x,y,s:getZ(),1)
 end)
 -- Keep the solid pump and generator out of the walking lane to the inlet.
 local function outsideApproach(s)
  local x,y=s:getX()+.5,s:getY()+.5
  local nearPlayer=(x-layout.placement.x-.5)^2+(y-layout.placement.y-.5)^2
  local nearInlet=(x-layout.inlet.x)^2+(y-layout.inlet.y)^2
  return nearPlayer>=4 and nearInlet>=4 and not vehicle:circleIntersects(x,y,s:getZ(),.8)
 end
 layout.pump=choose(layout.inlet,2,2,outsideApproach)
 layout.generator=choose(layout.pump,3,5,outsideApproach)
end
function S.identity(object)
 local value=tile(assert(object:getSquare()));value.objectIndex=object:getObjectIndex();value.sprite=object:getSprite():getName();return value
end
function S.object(ids)
 local where=ids.pump;local s=getCell():getGridSquare(where.x,where.y,where.z);if not s then return end
 local objects=s:getObjects();if where.objectIndex<0 or where.objectIndex>=objects:size()then return end
 local object=objects:get(where.objectIndex)
 if object:getSprite()and object:getSprite():getName()==where.sprite then return object end
end
function S.snapshot(ids)
 local pump=S.object(ids);if not pump then return end;local s=pump:getSquare();local identity=S.identity(pump)
 identity.fuel=pump:getPipedFuelAmount();identity.spriteFuelAmount=tonumber(pump:getSprite():getProperties():get('fuelAmount'))
 identity.gridPower=s:hasGridPower();identity.generatorPower=s:haveElectricity()
 identity.powered=(SandboxVars.AllowExteriorGenerator and identity.generatorPower or identity.gridPower)==true
 return identity
end
function S.prepare(state,layout)
 assert(not isClient()and SandboxVars.AllowExteriorGenerator==true and SandboxVars.FuelStationGasInfinite==false,'finite powered station sandbox required')
 local pumpSquare= square(layout.pump);assert(clear(pumpSquare),'station pump position changed')
 local pump=IsoObject.new(getCell(),pumpSquare,assert(getSprite(S.sprite)));pumpSquare:AddTileObject(pump)
 -- setPipedFuelAmount transmits mod data, so publish the object first.
 if isServer()then pump:transmitCompleteItemToClients()end
 pump:setPipedFuelAmount(16)
 local generator=IsoGenerator.new(assert(instanceItem('Base.Generator')),getCell(),square(layout.generator))
 generator:setCondition(100);generator:setFuel(10);generator:setActivated(true)
 pumpSquare:RecalcProperties();pumpSquare:RecalcAllWithNeighbours(true)
 state.pump,state.generator=pump,generator;local ids=state.ids
 ids.pump=S.identity(pump);ids.stockJerryCanLitres=Vehicles.JerryCanLitres;ids.fuelStationGasInfinite=SandboxVars.FuelStationGasInfinite
 assert(ids.stockJerryCanLitres==10,'unreviewed stock pump litres conversion')
 local observed=assert(S.snapshot(ids));assert(observed.powered and observed.spriteFuelAmount==20000 and observed.fuel==16,'native powered finite pump seed failed')
end
function S.dispose(state)
 local generator=assert(state.generator);generator:setActivated(false)
 for _,object in ipairs({assert(state.pump),generator})do
  object:getSquare():transmitRemoveItemFromSquare(object)
  if object:getObjectIndex()>=0 then object:removeFromWorld();object:removeFromSquare()end
 end
end
return S
