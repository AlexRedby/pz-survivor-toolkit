local config=require 'QueueTestSelection'
if config.cases[1]~='animal-milk-peers' then return end
local F={case='animal-milk-peers',module='AnimalMilkPeers',variant=config.options.milk_peer_variant or 'full'}
local base=require 'QueueAnimalRestoration'
local JSON=require 'QueueHealthEvents'
function F.raw(event,value)
 print('[MOD_TOOL_RESTORATION] '..event..' '..JSON.encode(value))
end
F.blocked=base.blocked
F.target=base.target

function F.pose(animal)
 return {blocked=F.blocked(animal),x=animal:getX(),y=animal:getY(),z=animal:getZ(),
   running=animal:getVariableBoolean('animalRunning')}
end

local function vessel(player,kind,fluid,space)
 local root=player:getInventory()
 local item=assert(root:AddItem(kind))
 local container=assert(item:getFluidContainer())
 container:Empty()
 if space then container:addFluid(fluid,container:getCapacity()-space) end
 sendAddItemToContainer(root,item)
 return item:getID()
end

function F.seed(players,targets,localProof,replicaProof)
 local host,guest=players.client1,players.client2
 local ids={case=F.case,variant=F.variant,placement=targets.client1,localProof=localProof,replicaProof=replicaProof,
   actors={client1=host:getOnlineID(),client2=guest:getOnlineID()}}
 base.seedTarget(host,ids)
 local animal=assert(F.target(ids))
 -- The actors start west and east. Give each a flank so the native
 -- nearest-side selection does not send both walks to the same point.
 animal:setDir(IsoDirections.N)
 animal:setForwardDirection(0,-1)
 local data=animal:getData()
 local stock=F.variant=='late' and 12 or 3
 data:setAge(1000);data:setMaxMilkActual(stock)
 assert(animal:getUsedGene('milkInc')):setCurrentValue(0)
 data:setMilkQuantity(stock)
 animal:changeStress(-100);animal:setDebugAcceptance(guest,90)
 assert(animal:canBeMilked() and data:getMilkInc()==0 and animal:getStress()<40)
 local fluid=data:getBreed():getMilkType()
 local hostTool
 if F.variant=='feed' then
  animal:getStats():set(CharacterStat.HUNGER,.8)
  local food=assert(host:getInventory():AddItem('Base.Carrots'))
  sendAddItemToContainer(host:getInventory(),food)
  hostTool=food:getID()
 else
  hostTool=vessel(host,F.variant=='full' and 'Base.WaterBottle' or 'Base.Bucket',fluid,F.variant=='full' and .05 or nil)
 end
 ids.tools={client1=hostTool,client2=vessel(guest,'Base.Bucket',fluid)}
 ids.fluid=fluid
 return {animal=animal,players=players,ids=ids}
end

function F.tool(player,ids,role)
 local inventory=player:getInventory()
 local item=inventory:getItemById(ids.tools[role])
 if not item or item:getContainer()~=inventory then return end
 local expected=role=='client2' and 'Base.Bucket' or F.variant=='feed' and 'Base.Carrots'
   or F.variant=='full' and 'Base.WaterBottle' or 'Base.Bucket'
 if item:getFullType()==expected then return item end
end

function F.amount(player,ids,role)
 local item=F.tool(player,ids,role)
 if role=='client1' and F.variant=='feed' then
  return {id=ids.tools[role],present=item~=nil,hunger=item and item:getHungerChange() or false}
 end
 local fluid=assert(assert(item,'missing owned milk vessel'):getFluidContainer())
 return {id=item:getID(),present=true,amount=fluid:getAmount(),capacity=fluid:getCapacity(),full=fluid:isFull(),
   milk=fluid:getSpecificFluidAmount(Fluid.Get(ids.fluid))}
end

function F.snapshot(state)
 local animal,ids=state.animal,state.ids
 assert(animal:getAnimalID()==ids.targetId and animal:isExistInTheWorld() and not animal:isDead(),'cow disappeared')
 return {targetId=animal:getAnimalID(),at=getTimestampMs(),pose=F.pose(animal),milk=animal:getData():getMilkQuantity(),
   cowHunger=F.variant=='feed' and animal:getStats():get(CharacterStat.HUNGER) or false,
   client1=F.amount(state.players.client1,ids,'client1'),client2=F.amount(state.players.client2,ids,'client2')}
end
return F
