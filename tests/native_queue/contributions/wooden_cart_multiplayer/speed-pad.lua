-- Fresh empty Host floor registry; every removal revalidates exact native identity.
local P=require 'CartMPSpeed'
local M={};local owned={};local area
function M.create(p)
 assert(cartMPSpeedHost(),'Fresh speed Host authority required')
 if area then return area end
 local base=assert(p:getCurrentSquare());local cell=getCell();local x,y=base:getX(),base:getY();local chunks={}
 for a=x-32,x+32 do for b=y-32,y+32 do
  local chunk=cell:getChunkForGridSquare(a,b,0)
  if not chunk or not cell:getGridSquare(a,b,0) then return nil end
  chunks[chunk]=true
  local s=cell:getGridSquare(a,b,7)
  assert(not s or not s:getFloor() and s:getObjects():isEmpty() and s:getSpecialObjects():isEmpty()
   and s:getWorldObjects():isEmpty() and s:getStaticMovingObjects():isEmpty() and s:getMovingObjects():isEmpty()
   and not s:getRoom() and not s:isVehicleIntersecting(),'Speed pad footprint contains foreign state')
 end end
 area={minX=x-31,minY=y-31,size=63,margin=2,z=7,floorSprite='carpentry_02_57',bankVersion=7,
  owner={x=x+16.5,y=y+16.5,z=7},observer={x=x+18.5,y=y+19.5,z=7},
  ownerReturn={x=x+.5,y=y+.5,z=base:getZ()},observerReturn={x=x+2.5,y=y+3.5,z=base:getZ()}}
 for a=area.minX,area.minX+62 do for b=area.minY,area.minY+62 do
  local s=cell:getGridSquare(a,b,7) or cell:createNewGridSquare(a,b,7,true)
  assert(s);cell:setCacheGridSquare(a,b,7,s)
  local f=assert(s:addFloor(area.floorSprite));owned[f]=s
 end end
 for chunk in pairs(chunks) do cell:setCacheChunk(chunk) end
 return area
end
function M.cleanup()
 assert(area and cartMPSpeedHost(),'Owned speed pad cleanup authority required')
 local plan={}
 for f,s in pairs(owned) do
  assert(s:getFloor()==f and f:getSpriteName()==area.floorSprite and s:getObjects():size()==1
   and s:getObjects():get(0)==f and s:getSpecialObjects():isEmpty() and s:getStaticMovingObjects():isEmpty()
   and s:getMovingObjects():isEmpty() and s:getWorldObjects():isEmpty(),'Foreign object or actor on owned speed floor')
  plan[#plan+1]={s,f}
 end
 assert(#plan==63*63,'Owned speed floor count changed')
 for _,entry in ipairs(plan) do assert(entry[1]:transmitRemoveItemFromSquare(entry[2],false)>=0,'Native speed floor removal failed');owned[entry[2]]=nil end
 return #plan
end
function M.gone(spec)
 for x=spec.minX,spec.minX+spec.size-1 do for y=spec.minY,spec.minY+spec.size-1 do
  local s=getCell():getGridSquare(x,y,spec.z)
  if not s or s:getFloor() or not s:getWorldObjects():isEmpty() then return false end
 end end
 return true
end
return M
