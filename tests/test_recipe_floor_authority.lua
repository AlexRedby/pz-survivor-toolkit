-- Host-only ownership checks for exact ground outputs. The live bank separately
-- exercises the real pickup transaction, NetTimedAction and room geometry.
PZSurvivorToolkit = {}
require = function() end
isClient = function() return false end
isServer = function() return true end
getActivatedMods = function() return {contains=function() return false end} end
local receive
Events = {OnClientCommand={Add=function(callback) receive=callback end}, OnPlayerDeath={Add=function() end}}
local loot = true
SafeHouse = {isSafehouseAllowLoot=function() return loot end}
local world, source, square
local staged, visible, rotation = {}, true, 45
local objects = {size=function() return visible and 1 or 0 end, get=function() return world end,
    contains=function(_, value) return visible and value==world end}
square = {getX=function() return 10 end, getY=function() return 20 end, getZ=function() return 0 end,
    TreatAsSolidFloor=function() return true end, isSolid=function() return false end, isSolidTrans=function() return false end,
    getWorldObjects=function() return objects end}
getCell=function() return {getGridSquare=function(_,x,y,z) if x==10 and y==20 and z==0 then return square end end} end
source={getWorldItem=function() if visible then return world end end, getFullType=function() return 'Base.Sardines' end,
    getWorldXRotation=function() return 0 end,getWorldYRotation=function() return 0 end,
    getWorldZRotation=function() return rotation end,getID=function() return 123 end}
world={getItem=function() return source end,getSquare=function() return square end,
    getOffX=function() return 0.25 end,getOffY=function() return 0.75 end,getOffZ=function() return 0 end}
local root={getItemWithID=function(_,id) return staged[id] end}
source.getContainer=function() return root end
local player={getInventory=function() return root end,getCurrentSquare=function() return square end,
    getOnlineID=function() return 77 end,isDead=function() return false end}
getPlayerByOnlineID=function(id) if id==77 then return player end end
local floor=dofile(ProjectRoot..'/PZSurvivorToolkit/42/media/lua/shared/PZSurvivorToolkit/RecipeFloorAuthority.lua')
local function watch(ticket)
    receive('PZSurvivorToolkitRecipes','FloorSource',player,
        {floorWatch=ticket,id=123,x=10,y=20,z=0,offX=0.99,rx=333})
end
local consumed={{id=123,fullType='Base.Sardines'}}
local function output(id)
    return {getID=function() return id end,getContainer=function() return root end,getWorldItem=function() end}
end
local item, lid=output(321),output(456)
local data={getAllCreatedItems=function() return {size=function() return 1 end,get=function() return item end} end}
watch(1)
assert(not floor.bind(player,1,consumed),'input still on ground')
visible=false
staged[123]=source
assert(not floor.bind(player,1,{{id=234,fullType='Base.Sardines'}}))
assert(not floor.bind(player,1,{consumed[1],consumed[1]}))
rotation=46
assert(not floor.bind(player,1,consumed),'source rotated before pickup')
visible=true
watch(2)
visible=false
local paid=assert(floor.bind(player,2,consumed))
assert(not floor.bind(player,2,consumed),'source ticket reused')
assert(not floor.claim(player,item,square,false,2),'unpaid result')
floor.paid(player,paid,data,lid)
staged[321],staged[456]=item,lid
assert(not floor.claim({},item,square,false,2),'other actor')
assert(not floor.claim(player,item,{},false,2),'other square')
assert(not floor.claim(player,output(321),square,false,2),'lookalike object')
loot=false
assert(not floor.claim(player,item,square,true,2),'closed safehouse')
loot=true
local pose=assert(floor.claim(player,item,square,false,2))
assert(pose.offX==0.25 and pose.rz==46,'client supplied pose')
assert(floor.claim(player,item,square,true,2)==pose)
assert(not floor.claim(player,item,square,true,2),'placement replay')
assert(floor.claim(player,lid,square,true,2)==pose,'separately issued native lid')
assert(not floor.claim(player,lid,square,true,2))
print('Floor source, exact paid result, authority, access and single-use placement passed.')
