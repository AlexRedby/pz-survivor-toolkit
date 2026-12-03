-- Disposable trough and root vessel. Native pouring alone changes their fluid.
require 'FeedingTrough/Definitions/FeedingTroughDefinitions'
local Loadout=require 'QueueRestorationLoadout'
local Inventory=require 'QueueMedicalMusicRestoration'
local F={}
local function id(item)return item and item:getID()or false end
function F.target(ids)
 local at=ids.trough.at;local sq=getSquare(at.x,at.y,at.z)
 if not sq then return end
 local result;local objects=sq:getObjects()
 for i=0,objects:size()-1 do
  local object=objects:get(i)
  if instanceof(object,'IsoFeedingTrough')and object:getModData().queueTrough==ids.trough.marker then
   assert(not result,'duplicate owned trough identity');result=object
  end
 end
 return result
end
function F.snapshot(state)
 local p,ids=state.player,state.ids;local root=p:getInventory()
 local bag,tail=root:getItemById(ids.bagId),root:getItemById(ids.tailId)
 local item=root:getItemWithIDRecursiv(ids.toolId);local trough=F.target(ids)
 if not bag or not tail or not item or not trough then return end
 local fluid,destination=item:getFluidContainer(),trough:getFluidContainer()
 if not fluid or not destination then return end
 return{case=ids.case,primary=id(p:getPrimaryHandItem()),secondary=id(p:getSecondaryHandItem()),worn=p:getWornItems():contains(bag),
  tool=item:getID(),type=item:getFullType(),source=item:getContainer()==root and'root'or item:getContainer()==bag:getItemContainer()and'bag'or'other',
  condition=item:getCondition(),jobDelta=item:getJobDelta(),amount=fluid:getAmount(),water=fluid:isPureFluid(Fluid.Water),
  tailAmount=tail:getFluidContainer():getAmount(),trough={at=ids.trough.at,marker=trough:getModData().queueTrough,
   sprite=trough:getSprite():getName(),capacity=trough:getFluidCapacity(),amount=trough:getFluidAmount(),water=destination:isPureFluid(Fluid.Water),
   food=trough:getContainer()and trough:getContainer():getItems():size()or 0,animals=trough:getLinkedAnimals():size()}}
end
function F.prepare(p,case,at,proof)
 assert(case=='animal-trough'or case=='animal-trough-stop','unknown trough fixture')
 local ids=Loadout.prepare(p,case,at,proof,nil,'Base.Screwdriver')
 ids.actor=p:getOnlineID()
 local root=p:getInventory();local vessel=assert(root:AddItem('Base.WaterBottle'))
 local source=assert(vessel:getFluidContainer());source:Empty();source:addFluid(Fluid.Water,1)
 ids.toolId=vessel:getID()
 if isServer()then sendAddItemToContainer(root,vessel)end
 local location={x=at.x-1,y=at.y,z=at.z};local sq=assert(getSquare(location.x,location.y,location.z))
 assert(sq:getFloor()and sq:isFree(false)and sq:getWorldObjects():isEmpty(),'fresh trough floor unavailable')
 local sprite=FeedingTroughDef.simple.spriteW[1]
 local trough=IsoFeedingTrough.new(sq,sprite,nil)
 trough:setName('FeedingTrough');trough:getModData().queueTrough=ids.toolId
 sq:AddSpecialObject(trough)
 assert(trough:getMasterTrough()==trough,'fixture trough is not master')
 local fluid=assert(trough:getFluidContainer());fluid:Empty();fluid:setRainCatcher(0)
 fluid:addFluid(Fluid.Water,49.5)
 assert(trough:getFluidCapacity()==50 and trough:getFluidAmount()==49.5,'native simple trough capacity differs')
 trough:transmitCompleteItemToClients()
 ids.trough={at=location,marker=ids.toolId,sprite=sprite,units=.5}
 local state={player=p,ids=ids};ids.baseline=assert(F.snapshot(state))
 assert(ids.baseline.source=='root'and ids.baseline.jobDelta==0,'trough root vessel differs')
 return state
end
local waitingIds,waitingSince,reported
function F.resolve(p,ids)
 local state={player=p,ids=ids};local snapshot=F.snapshot(state)
 if Inventory.same(snapshot,ids.baseline)then waitingIds,waitingSince,reported=nil,nil,nil;return state end
 if waitingIds~=ids then waitingIds,waitingSince,reported=ids,getTimestampMs(),false end
 if not reported and getTimestampMs()-waitingSince>5000 then
  print('[MOD_TOOL_RESTORATION] TROUGH_SEED_WAIT '..require('QueueHealthEvents').encode({case=ids.case,observed=snapshot or false}));reported=true
 end
end
function F.verify(state)
 local row=F.snapshot(state);if not row then return end
 row.authority=not isClient();state.final=row;return row
end
function F.dispose(state)
 assert(state.final,'unverified trough cleanup')
 local trough=assert(F.target(state.ids));trough:getSquare():transmitRemoveItemFromSquare(trough)
 Loadout.dispose(state.player,state.ids)
end
return F
