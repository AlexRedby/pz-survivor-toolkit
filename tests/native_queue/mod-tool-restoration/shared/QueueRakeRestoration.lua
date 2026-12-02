-- Disposable setup only; the stock rake action owns pickup and all outputs.
local Loadout=require 'QueueRestorationLoadout'
local Inventory=require 'QueueMedicalMusicRestoration'
local F={}
local watched={['Base.Dung_Cow']=true,['Base.Dung_Chicken']=true,['Base.Stone2']=true}
local function id(item)return item and item:getID()or false end
local function square(at)return getSquare(at.x,at.y,at.z)end
function F.target(ids)return square(ids.rake.area)end
local function all(container,rows,source)
 local items=container:getItems()
 for i=0,items:size()-1 do
  local item=items:get(i)
  if watched[item:getFullType()]then rows[#rows+1]={id=item:getID(),type=item:getFullType(),source=source,x=false,y=false,z=false}end
  if instanceof(item,'InventoryContainer')then all(item:getItemContainer(),rows,'bag')end
 end
end
function F.snapshot(state)
 local p,ids=state.player,state.ids;local root=p:getInventory()
 local bag,tail,tool=root:getItemById(ids.bagId),root:getItemById(ids.tailId),root:getItemById(ids.toolId)
 if not bag or not tail or not tool then return end
 local rows,dirty={},{};all(root,rows,'root')
 local at=ids.rake.area
 for x=at.x-1,at.x+2 do for y=at.y,at.y+2 do
  local sq=getSquare(x,y,at.z);if not sq then return end
  dirty[#dirty+1]={x=x,y=y,z=at.z,dung=sq:checkHaveDung()}
  local items=sq:getWorldObjects()
  for i=0,items:size()-1 do
   local item=items:get(i):getItem()
   -- All floor objects are counted, so pickup cannot hide an unrelated item.
   rows[#rows+1]={id=item:getID(),type=item:getFullType(),source='floor',x=x,y=y,z=at.z}
  end
 end end
 table.sort(rows,function(a,b)return a.id<b.id end)
 return{case=ids.case,primary=id(p:getPrimaryHandItem()),secondary=id(p:getSecondaryHandItem()),worn=p:getWornItems():contains(bag),
  tool=tool:getID(),type=tool:getFullType(),condition=tool:getCondition(),jobDelta=tool:getJobDelta(),
  source=tool:getContainer()==root and'root'or tool:getContainer()==bag:getItemContainer()and'bag'or'other',
  tailAmount=tail:getFluidContainer():getAmount(),items=rows,dirty=dirty}
end
function F.prepare(p,case,at,proof)
 assert(case=='animal-rake'or case=='animal-rake-stop','unknown rake fixture')
 local ids=Loadout.prepare(p,case,at,proof,'Base.Rake','Base.Screwdriver')
 ids.actor=p:getOnlineID()
 local area={x=at.x-1,y=at.y-1,z=at.z}
 ids.rake={area=area,radius=3,seeds={}}
 for x=area.x-1,area.x+2 do for y=area.y,area.y+2 do
  local sq=assert(getSquare(x,y,area.z),'rake fixture area not loaded')
  assert(sq:getFloor()and sq:isFree(false)and sq:getWorldObjects():isEmpty(),'fresh rake fixture floor unavailable')
 end end
 local function put(kind,x,y,role)
  local sq=getSquare(x,y,area.z)
  local item=assert(sq:AddWorldInventoryItem(kind,.5,.5,0),'rake floor seed failed')
  local world=assert(item:getWorldItem());assert(world:getItem()==item,'rake floor identity missing')
  ids.rake.seeds[#ids.rake.seeds+1]={id=item:getID(),type=kind,source='floor',x=x,y=y,z=area.z,role=role}
 end
 put('Base.Dung_Cow',area.x,area.y,'pickup')
 put('Base.Dung_Chicken',area.x+2,area.y+2,'pickup')
 put('Base.Stone2',area.x+1,area.y,'inside-control')
 put('Base.Dung_Cow',area.x-1,area.y,'outside-control')
 local tool=assert(p:getInventory():getItemById(ids.toolId))
 assert(tool:hasTag(ItemTag.TAKE_DUNG)and not tool:isBroken(),'native rake menu prerequisite missing')
 local state={player=p,ids=ids};ids.baseline=assert(F.snapshot(state))
 assert(ids.baseline.source=='bag'and ids.baseline.jobDelta==0,'rake seed input differs')
 return state
end
local waitingIds,waitingSince,reported
function F.resolve(p,ids)
 local state={player=p,ids=ids}
 local snapshot=F.snapshot(state)
 if Inventory.same(snapshot,ids.baseline)then
  waitingIds,waitingSince,reported=nil,nil,nil
  return state
 end
 if waitingIds~=ids then waitingIds,waitingSince,reported=ids,getTimestampMs(),false end
 if not reported and getTimestampMs()-waitingSince>5000 then
  local json=require 'QueueHealthEvents'
  print('[MOD_TOOL_RESTORATION] RAKE_SEED_WAIT '..json.encode({case=ids.case,observed=snapshot or false}))
  reported=true
 end
end
function F.verify(state)
 local row=F.snapshot(state);if not row then return end
 row.authority=not isClient();state.final=row;return row
end
function F.dispose(state)
 assert(state.final,'unverified rake cleanup')
 local root=state.player:getInventory()
 -- Remove only owned seed identities, never arbitrary nearby items.
 for _,seed in ipairs(state.ids.rake.seeds)do
  local sq=square(seed);local worlds=sq:getWorldObjects();local world
  for i=0,worlds:size()-1 do if worlds:get(i):getItem():getID()==seed.id then world=worlds:get(i);break end end
  if world then sq:transmitRemoveItemFromSquare(world)
  else
   local item=root:getItemById(seed.id)
   assert(item and item:getContainer()==root,'rake seed cleanup identity disappeared')
   root:Remove(item);if isServer()then sendRemoveItemFromContainer(root,item)end
  end
 end
 Loadout.dispose(state.player,state.ids)
end
return F
