-- Stock external/ground routing of exact native outputs after a waiting move.
local F={}
local World=require 'QueueNeatWorldSource'
function F.isCase(case)return case=='neat-move-waiting-output-smart-store'or case=='neat-move-waiting-output-ground'end
function F.cancelCase(case)return case=='neat-cancel-body-output-ground'end
function F.mode(case)return case=='neat-move-waiting-output-smart-store'and'external'or'ground'end
local function floorItems(spec)
 local square=assert(getCell():getGridSquare(spec.x,spec.y,spec.z));local out={}
 for i=0,square:getWorldObjects():size()-1 do
  local item=square:getWorldObjects():get(i):getItem()
  if item then out[#out+1]=item end
 end
 return out,square
end
local function contents(container)
 local out={}
 for i=0,container:getItems():size()-1 do out[#out+1]=container:getItems():get(i)end
 return out
end
local function sticks(items)
 local ids={}
 for _,item in ipairs(items)do if item:getFullType()=='Base.WoodenStick2'then ids[#ids+1]=item:getID()end end
 table.sort(ids);return ids
end
local function equal(a,b)
 if #a~=#b then return false end
 for i,id in ipairs(a)do if id~=b[i]then return false end end
 return true
end
local function count(container,id)
 local n=0
 for _,item in ipairs(contents(container))do
  if item:getID()==id then n=n+1 end
  if instanceof(item,'InventoryContainer')then n=n+count(item:getItemContainer(),id)end
 end
 return n
end
function F.prepare(state)
 if not F.isCase(state.case)and not F.cancelCase(state.case)then return end
 table.sort(state.baselineOutputIds)
 local square=assert(state.player:getCurrentSquare())
 local spec={mode=F.mode(state.case),x=square:getX(),y=square:getY(),z=square:getZ()}
 spec.floorBaseline=sticks(floorItems(spec))
 if spec.mode=='external'then
  local seed;seed,spec.source,state.outputContainer=World.prepare(state.player,'Base.WoodenStick2',1)
  spec.seed=seed:getID()
 end
 state.outputRouting=spec
end
function F.ready(player,spec,discover)
 if not spec then return true end
 local items,square=floorItems(spec)
 if square~=player:getCurrentSquare()or not equal(sticks(items),spec.floorBaseline)then return false end
 if spec.mode=='external'then
  local source=World.fixed(spec.source,player)
  if not source or not equal(sticks(contents(source)),{spec.seed})then return false end
  if not discover then return true end
  local containers=ISInventoryPaneContextMenu.getContainers(player);local found=false
  for i=0,containers:size()-1 do
   local container=containers:get(i)
   if container==source then found=true
   elseif container~=player:getInventory()and not container:isInCharacterInventory(player)and container:getType()~='floor'then
    assert(#sticks(contents(container))==0,'Smart Store has an ambiguous existing exact-type destination')
   end
  end
  if not found then return false end
 end
 return true
end
function F.select(run,player,ids,panel)
 assert(F.ready(player,ids.outputRouting,true),'routed output destination not naturally exposed by loot UI')
 panel:setOutputDestination(ids.outputRouting.mode)
 local router=assert(NC_OutputDestination);local proof=require 'PZSurvivorToolkit/SourceProof'
 assert(proof.closure(router.beginCraft,'NC_OutputDestination.lua')and proof.closure(router.afterCraft,'NC_OutputDestination.lua')
  and proof.closure(router.onTick,'NC_OutputDestination.lua'),'stock output router source changed')
 run.routedOutput={panel=panel,selection=panel.outputDestination,router=router,beginCraft=router.beginCraft,
  afterCraft=router.afterCraft,onTick=router.onTick,transfers={},actions={},square=player:getCurrentSquare(),walkingStarts=0,spec=ids.outputRouting}
end
function F.unpaid(run,player,ids)
 local data=assert(run.routedOutput);local root=player:getInventory()
 assert(F.ready(player,ids.outputRouting,true)and data.panel.outputDestination==data.selection
  and data.selection.mode==ids.outputRouting.mode and not data.panel._ncOutputCapture and not data.panel._ncOutputPending,
  'waiting move changed output selection, source, floor baseline or router work')
 assert(equal(sticks(contents(root)),ids.baselineOutputIds),'waiting move created an output')
 for _,id in ipairs(ids.materials)do local item=assert(root:getItemById(id));assert(item:getContainer()==root and count(root,id)==1,'waiting move paid material')end
 return {mode=ids.outputRouting.mode,selectionRetained=true,captureAbsent=true,pendingAbsent=true,outputsAbsent=true,destinationRetained=true}
end
function F.event(run,action,stage,succeeded)
 local data=run.routedOutput;if not data then return false end
 if stage=='start'and(action.Type=='ISWalkToTimedAction'or action.Type=='ISPathFindAction'or action.Type=='ISWalkToTimedActionF')then data.walkingStarts=data.walkingStarts+1 end
 if action.Type~='ISInventoryTransferAction'or not action.item or action.item:getFullType()~='Base.WoodenStick2' then return false end
 local source=data.spec.mode=='external'and assert(World.fixed(data.spec.source,action.character))or nil
 assert(action.srcContainer==action.character:getInventory()and(source and action.destContainer==source or not source and action.destContainer:getType()=='floor'),
  'stock routed output transfer endpoint differs')
 local id=action.item:getID();local record=data.actions[id]
 if stage=='start'then
  local groups=action.queueList
  assert(not record and groups and #groups==1 and #groups[1].items==1 and groups[1].items[1]==action.item
   and action.item:getContainer()==action.srcContainer and count(action.srcContainer,id)==1,'stock routed output was repeated or not a singleton original root item')
  record={action=action,proof={id=id,begin=0,finish=0,succeeded=true,rootObserved=true,singleton=true}}
  data.actions[id]=record;data.transfers[#data.transfers+1]=record.proof
 else
  assert(record and record.action==action,'stock routed output action was replaced')
  record.proof[stage]=record.proof[stage]+1
  if stage=='finish'then record.proof.succeeded=record.proof.succeeded and succeeded==true end
 end
 return true
end
function F.outputs(player,spec)
 local items=floorItems(spec)
 if spec.mode=='external'then items=contents(assert(World.fixed(spec.source,player)))end
 local seen={};for _,id in ipairs(spec.mode=='external'and{spec.seed}or spec.floorBaseline)do seen[id]=true end
 local out={};for _,item in ipairs(items)do if item:getFullType()=='Base.WoodenStick2'and not seen[item:getID()]then out[#out+1]=item end end
 return out
end
function F.endpoint(player,spec,outputIds)
 local root=player:getInventory();local outputs=F.outputs(player,spec);local ids=sticks(outputs)
 assert(equal(ids,outputIds),'stock routed native output identities/count differ')
 local records={}
 for _,item in ipairs(outputs)do
  assert(count(root,item:getID())==0,'routed native output also remains in character inventory')
  records[#records+1]={id=item:getID(),kind=item:getFullType(),rootCount=0,destinationCount=1,totalCount=1}
 end
 table.sort(records,function(a,b)return a.id<b.id end)
 local baseline=sticks(floorItems(spec));local wanted={}
 for _,id in ipairs(spec.floorBaseline)do wanted[#wanted+1]=id end
 if spec.mode=='ground'then for _,id in ipairs(outputIds)do wanted[#wanted+1]=id end end
 table.sort(wanted);assert(equal(baseline,wanted),'native output changed pre-existing ground items')
 if spec.mode=='external'then
  local source=assert(World.fixed(spec.source,player));assert(source:getItems():size()==#outputIds+1 and source:getItemById(spec.seed)and source:getItemById(spec.seed):getFullType()=='Base.WoodenStick2','Smart Store changed the seeded original shelf')
 end
 return {mode=spec.mode,destination=spec,outputs=records}
end
function F.finish(run,player,ids,outputIds)
 local data=assert(run.routedOutput);local endpoint=F.endpoint(player,ids.outputRouting,outputIds)
 assert(NC_OutputDestination==data.router and data.router.beginCraft==data.beginCraft and data.router.afterCraft==data.afterCraft
  and data.router.onTick==data.onTick and data.panel.outputDestination==data.selection,'stock routed worker or selection changed')
 assert(not data.panel._ncOutputCapture and not data.panel._ncOutputPending,'stock routed worker did not retire')
 return {routerSourceBound=true,routerUnchanged=true,selectionRetained=true,captureAbsent=true,pendingAbsent=true,
  sameTile=player:getCurrentSquare()==data.square,walkingStarts=data.walkingStarts,endpoint=endpoint,transfers=data.transfers}
end
function F.cleanup(state)
 local spec=state.outputRouting;if not spec then return end
 assert(state.verified,'routed cleanup requires verified native endpoints')
 F.endpoint(state.player,spec,state.verifiedOutputIds)
 if spec.mode=='external'then local object=assert(World.object(spec.source));object:getSquare():transmitRemoveItemFromSquare(object)
 else
  for _,item in ipairs(F.outputs(state.player,spec))do
   local world=assert(item:getWorldItem());local square=assert(world:getSquare())
   square:transmitRemoveItemFromSquare(world)
   if square:getWorldObjects():contains(world)then square:removeWorldObject(world)end
   item:setWorldItem(nil)
  end
 end
end
return F
