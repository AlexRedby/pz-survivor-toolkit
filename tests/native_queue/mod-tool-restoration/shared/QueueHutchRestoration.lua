-- Disposable real IsoHutch and native supplies; no cleaning effects are mocked.
local Loadout=require 'QueueRestorationLoadout'
local Inventory=require 'QueueMedicalMusicRestoration'
local Setup=require 'QueueAnimalFixSetup'
local F={}
local cases={['animal-hutch']=true,['animal-hutch-stop']=true,['animal-hutch-water-short']=true,['animal-hutch-cleaner-short']=true}
local function id(item)return item and item:getID()or false end
function F.target(ids)
 local at=ids.hutch;local sq=getSquare(at.x,at.y,at.z)
 local object=sq and sq:getObjects():get(at.index)
 if object and instanceof(object,'IsoHutch')then return object end
end
function F.snapshot(state)
 local p,ids=state.player,state.ids;local root=p:getInventory()
 local bag,tool,water,bleach,tail=root:getItemById(ids.bagId),root:getItemById(ids.toolId),root:getItemById(ids.waterId),root:getItemById(ids.bleachId),root:getItemById(ids.tailId)
 local hutch=F.target(ids)
 if not bag or not tool or not water or not bleach or not tail or not hutch then return end
 return{case=ids.case,hutch={x=hutch:getX(),y=hutch:getY(),z=hutch:getZ(),index=hutch:getObjectIndex()},dirt=hutch:getHutchDirt(),
  primary=id(p:getPrimaryHandItem()),secondary=id(p:getSecondaryHandItem()),worn=p:getWornItems():contains(bag),
  tool=tool:getID(),type=tool:getFullType(),condition=tool:getCondition(),jobDelta=tool:getJobDelta(),
  source=tool:getContainer()==root and'root'or tool:getContainer()==bag:getItemContainer()and'bag'or'other',
  water={id=water:getID(),type=water:getFullType(),amount=water:getFluidContainer():getAmount(),root=water:getContainer()==root},
  bleach={id=bleach:getID(),type=bleach:getFullType(),amount=bleach:getFluidContainer():getAmount(),root=bleach:getContainer()==root},
  tailAmount=tail:getFluidContainer():getAmount()}
end
function F.prepare(p,case,at,proof)
 assert(cases[case],'unknown hutch fixture')
 local ids=Loadout.prepare(p,case,at,proof,'Base.Mop','Base.Screwdriver');ids.actor=p:getOnlineID()
 local root=p:getInventory()
 local water=assert(root:AddItem('Base.WaterBottle'));local bleach=assert(root:AddItem('Base.Bleach'))
 local tail=assert(root:getItemById(ids.tailId))
 -- A water tail would silently become a native fallback in the shortage case.
 local fluid=tail:getFluidContainer();fluid:Empty();fluid:addFluid(Fluid.Beer,1)
 water:getFluidContainer():Empty();water:getFluidContainer():addFluid(Fluid.Water,case=='animal-hutch-water-short'and .01 or .1)
 bleach:getFluidContainer():Empty();bleach:getFluidContainer():addFluid(Fluid.Bleach,case=='animal-hutch-cleaner-short'and .002 or .02)
 ids.waterId=water:getID();ids.bleachId=bleach:getID()
 local tool=assert(root:getItemById(ids.toolId));assert(tool:hasTag(ItemTag.CLEAN_STAINS)and not tool:isBroken(),'native hutch mop prerequisite missing')
 local hutch=assert(Setup.hutchNear(p));hutch:setHutchDirt(6)
 ids.hutch={x=hutch:getX(),y=hutch:getY(),z=hutch:getZ(),index=hutch:getObjectIndex()}
 if isServer()then
  hutch:transmitCompleteItemToClients();hutch:sync()
  sendAddItemToContainer(root,water);sendAddItemToContainer(root,bleach);tail:sendSyncEntity(nil)
 end
 assert(root:getFirstWaterFluidSources(true,true)==water and root:getFirstCleaningFluidSources()==bleach,
  'hutch fixture selected a foreign water or cleaner source')
 local state={player=p,ids=ids};ids.baseline=assert(F.snapshot(state));return state
end
local waitingIds,waitingSince,reported
function F.resolve(p,ids)
 local state={player=p,ids=ids};local row=F.snapshot(state)
 if Inventory.same(row,ids.baseline)then waitingIds,waitingSince,reported=nil,nil,nil;return state end
 if waitingIds~=ids then waitingIds,waitingSince,reported=ids,getTimestampMs(),false end
 if not reported and getTimestampMs()-waitingSince>5000 then
  print('[MOD_TOOL_RESTORATION] HUTCH_SEED_WAIT '..require('QueueHealthEvents').encode({case=ids.case,observed=row or false}));reported=true
 end
end
function F.verify(state)local row=F.snapshot(state);if not row then return end;row.authority=not isClient();state.final=row;return row end
function F.dispose(state)
 assert(state.final,'unverified hutch cleanup')
 local root=state.player:getInventory()
 for _,key in ipairs({'waterId','bleachId'})do
  local item=assert(root:getItemById(state.ids[key]));assert(item:getContainer()==root,'hutch supply cleanup source differs')
  root:Remove(item);if isServer()then sendRemoveItemFromContainer(root,item)end
 end
 -- Retain the disposable hutch in the disposable save; removing its main
 -- object alone would leave native slave objects in the footprint.
 Loadout.dispose(state.player,state.ids)
end
return F
