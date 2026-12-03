require 'ISUI/Animal/ISAnimalContextMenu'
require 'TimedActions/Animals/ISLureAnimal'
local F=require 'QueueLureRestoration'
local Proof=require 'PZSurvivorToolkit/SourceProof'
local C={};local observed
local methods={'new','isValid','waitToStart','update','luredAnimal','start','stopSound','stop','perform','serverStop','complete','animEvent','serverStart','getDuration','forceStop'}
local function id(item)return item and item:getID()or false end
local function find(menu,callback,p,item,animal)
 local result
 for _,option in ipairs(menu.options)do
  if option.onSelect==callback and option.target==animal and option.param1==p and option.param2==item then
   assert(not result,'duplicate exact native lure option');result=option
  end
  if option.subOption then local child=find(menu:getSubMenu(option.subOption),callback,p,item,animal)
   if child then assert(not result,'duplicate lure submenu');result=child end
  end
 end
 return result
end
local function intact(o)
 assert(AnimalContextMenu.onLure==o.producer,'installed lure producer changed')
 for _,name in ipairs(methods)do assert(ISLureAnimal[name]==o.methods[name],'native lure method changed '..name)end
end
Events.OnServerCommand.Add(function(module,command,args)
 local o=observed
 if not o or module~='PZSurvivorToolkitActions'or command~='State'or args.protocol~=1 or args.kind~='ISLureAnimal'
  or args.player~=o.player:getOnlineID()then return end
 o.wire[#o.wire+1]={protocol=args.protocol,player=args.player,kind=args.kind,token=args.token,transaction=args.transaction,state=args.state,lureOutcome=args.lureOutcome or false}
end)
function C.produce(state,evidence)
 local p,ids=state.player,state.ids;local animal=assert(F.target(ids));local item=assert(p:getInventory():getItemById(ids.toolId))
 assert(not observed and not p:isTimedActionInstant(),'ordinary indefinite native lure required')
 assert(Proof.matches('media/lua/client/ISUI/Animal/ISAnimalContextMenu.lua',767223807,nil,true)
  and Proof.matches('media/lua/shared/TimedActions/Animals/ISLureAnimal.lua',2594680686,nil,true),'native lure source changed')
 assert(item:getContainer()==p:getInventory()and animal:getPossibleLuringItems(p):contains(item),
  'native animal menu requires the exact lure carrot in player pockets')
 local callback=assert(AnimalContextMenu.onLure)
 assert(Proof.closure(callback,'ActionQueueLureRestoration.lua'),'lure own-return producer missing')
 local menu=assert(ISContextMenu.get(p:getPlayerNum(),0,0))
 AnimalContextMenu.doMenu(p:getPlayerNum(),menu,animal,false)
 local option=assert(find(menu,callback,p,item,animal),'actual animal world menu has no exact pocket-carrot lure option')
 assert(not option.notAvailable,'native lure option disabled')
 observed={player=p,ids=ids,producer=callback,methods={},wire={}}
 for _,name in ipairs(methods)do observed.methods[name]=ISLureAnimal[name]end
 evidence.menu={exact=true,nativeWorldMenu=true,entrypoint='AnimalContextMenu.doMenu/onLure',source=getFilenameOfClosure(callback),
  inputId=item:getID(),targetId=animal:getAnimalID(),root=item:getContainer()==p:getInventory()}
 option.onSelect(option.target,option.param1,option.param2,option.param3,option.param4)
 menu:hideAndChildren()
 for _,action in ipairs(ISTimedActionQueue.getTimedActionQueue(p).queue)do
  if action.Type=='ISLureAnimal'then assert(not observed.body,'duplicate lure body');observed.body=action end
 end
 local body=assert(observed.body,'native menu queued no lure body')
 assert(getmetatable(body)==ISLureAnimal and body.animal==animal and body.item==item and body.maxTime==-1
  and body.timerCheck==200 and body.luringTick==100,'native lure inputs or indefinite timing differ')
 return{producer='AnimalContextMenu.doMenu/onLure',bodyType='ISLureAnimal',expectedBodyItemId=ids.toolId}
end
function C.tick(state,evidence,queue)
 local o=assert(observed);intact(o);local action=queue.current
 if not action or not action.action or not action:isStarted()then return end
 if action==o.body then
  assert(not o.native or o.native==action.action,'native lure allocation replaced');o.native=action.action
  evidence.nativeRef=tostring(o.native);evidence.bodyDuration=action.maxTime;evidence.bodyProgress=true;evidence.bodyItemId=id(action.item)
  o.receipt=o.receipt or isClient()and PZSurvivorToolkit.ActionQueueAcknowledgements.capture(action)or nil
  local row=assert(F.snapshot(state))
  if not evidence.running then
   evidence.usedTool=id(state.player:getPrimaryHandItem());evidence.usedTarget=action.animal==F.target(state.ids)
   evidence.bodyHands={primary=evidence.usedTool,secondary=id(state.player:getSecondaryHandItem())};evidence.running=row
  end
  evidence.observedTicks=(evidence.observedTicks or 0)+1
  if row.animal.lured then
   evidence.registeredTarget=true;evidence.closestDistance=math.min(evidence.closestDistance or row.animal.distance,row.animal.distance)
  end
  if state.ids.case=='animal-lure-stop'and not evidence.stoppedByPlayer and row.animal.lured and row.animal.distance>4
   and(not isClient()or o.receipt)then
   assert(row.tool==state.ids.toolId and row.food==state.ids.baseline.food,'native lure already paid before stop')
   evidence.beforeStop=row;evidence.stoppedByPlayer=true;action:forceStop()
  end
 elseif action.Type=='ISDrinkFluidAction'and id(action.item)==state.ids.tailId then
  evidence.tailProgress=true;if not evidence.beforeTail then evidence.beforeTail=F.snapshot(state)end
 end
end
function C.done(state,evidence,bodyAction,bodyReceipt)
 local o=assert(observed);intact(o)
 assert(bodyAction==o.body and evidence.usedTarget and evidence.usedTool==state.ids.toolId,'exact native lure body was not observed')
 if isClient()then
  local record=o.receipt or bodyReceipt;local ack=PZSurvivorToolkit.ActionQueueAcknowledgements
  local terminal=record and ack.observe(bodyAction,record)
  local rows={};for _,row in ipairs(o.wire)do if record and row.transaction==record.transaction and row.token==record.token then rows[#rows+1]=row end end
  local expected=state.ids.case=='animal-lure-stop'and'canceled'or'completed';local wire=rows[#rows]
  if not wire or wire.state~=expected then o.deadline=o.deadline or getTimestampMs()+5000;if getTimestampMs()<o.deadline then return false end end
  evidence.lureReceipt=record and{transaction=record.transaction,token=record.token,kind=record.kind}or false
  evidence.lureTerminal=terminal or false;evidence.lureOutcome=record and ack.lureOutcome(bodyAction,record)or false
  evidence.lureReceipts=rows
 end
 evidence.nativeMethodsUnchanged=true;observed=nil
end
return C
