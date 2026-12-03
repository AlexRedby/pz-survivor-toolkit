require 'ISUI/ISWorldObjectContextMenu'
require 'TimedActions/ISAddFluidFromItemAction'
local F=require 'QueueTroughRestoration'
local Proof=require 'PZSurvivorToolkit/SourceProof'
local C={};local observed
local methods={'new','isValid','waitToStart','update','serverStart','animEvent','updateAdd','start','stop','perform','complete','getDuration','stopSound'}
local function identity(item)return item and item:getID()or false end
local function find(menu,callback,p,item,trough)
 local result
 for _,option in ipairs(menu.options)do
  if option.onSelect==callback and option.param1==trough and option.param2==item and option.param3==p then
   assert(not result,'duplicate exact trough world option');result=option
  end
  if option.subOption then
   local child=find(menu:getSubMenu(option.subOption),callback,p,item,trough)
   if child then assert(not result,'duplicate exact trough submenu option');result=child end
  end
 end
 return result
end
local function intact(o)
 assert(ISWorldObjectContextMenu.onAddFluidFromItem==o.producer,'installed trough producer changed')
 assert(Proof.closure(o.producer,'ActionQueueTroughRestoration.lua'),'trough restore binding missing')
 for _,name in ipairs(methods)do
  assert(ISAddFluidFromItemAction[name]==o.methods[name]and Proof.closure(o.methods[name],'ISAddFluidFromItemAction.lua'),'native trough method changed '..name)
 end
end
Events.OnServerCommand.Add(function(module,command,args)
 local o=observed
 if not o or module~='PZSurvivorToolkitActions'or command~='State'or args.protocol~=1 or args.kind~='ISAddFluidFromItemAction'
  or args.player~=o.player:getOnlineID()then return end
 o.wire[#o.wire+1]={protocol=args.protocol,player=args.player,kind=args.kind,token=args.token,transaction=args.transaction,state=args.state}
end)
function C.produce(state,evidence)
 local p,ids=state.player,state.ids
 assert(not observed and not p:isTimedActionInstant(),'ordinary native trough pour required')
 local item=assert(p:getInventory():getItemById(ids.toolId));local trough=assert(F.target(ids))
 local callback=assert(ISWorldObjectContextMenu.onAddFluidFromItem)
 assert(Proof.closure(callback,'ActionQueueTroughRestoration.lua'),'trough own-return producer missing')
 -- createMenu delegates to the game's Java world-menu builder; select its
 -- actual enabled exact-target/exact-vessel submenu instead of calling a body.
 local menu=assert(ISWorldObjectContextMenu.createMenu(p:getPlayerNum(),{trough},0,0,false),'native trough world menu missing')
 local option=assert(find(menu,callback,p,item,trough),'Java world menu exact trough vessel option missing')
 assert(not option.notAvailable,'native trough menu option disabled')
 observed={player=p,ids=ids,producer=callback,methods={},wire={}}
 for _,name in ipairs(methods)do observed.methods[name]=ISAddFluidFromItemAction[name]end
 evidence.menu={exact=true,source=getFilenameOfClosure(callback),javaBuilder=true,inputId=item:getID(),
  target=ids.trough.at,marker=trough:getModData().queueTrough,root=item:getContainer()==p:getInventory(),
  worldobjects=type(option.target)=='table'and option.target[1]==trough}
 option.onSelect(option.target,option.param1,option.param2,option.param3,option.param4,option.param5,option.param6,option.param7,option.param8)
 menu:hideAndChildren()
 local queue=ISTimedActionQueue.getTimedActionQueue(p)
 for _,action in ipairs(queue.queue)do if action.Type=='ISAddFluidFromItemAction'then assert(not observed.body,'duplicate native trough body');observed.body=action end end
 local body=assert(observed.body,'native trough pour body missing')
 assert(getmetatable(body)==ISAddFluidFromItemAction and body.itemFrom==item and body.objectTo==trough
  and body.itemFromStartAmount==1 and body.itemFromEndingAmount==.5 and body.addUnits==.5 and body.maxTime==42,'native trough exact body or debit differs')
 evidence.nativePlan={start=body.itemFromStartAmount,ending=body.itemFromEndingAmount,units=body.addUnits}
 return{producer='ISWorldObjectContextMenu.createMenu/onAddFluidFromItem',bodyType='ISAddFluidFromItemAction',expectedBodyItemId=ids.toolId}
end
function C.tick(state,evidence,queue)
 local o=assert(observed);intact(o)
 local action=queue.current
 if not action or not action.action or not action:isStarted()or action:getJobDelta()<=0 then return end
 if action==o.body then
  assert(not o.native or o.native==action.action,'native trough allocation replaced');o.native=action.action
  evidence.nativeRef=tostring(o.native)
  o.receipt=o.receipt or isClient()and PZSurvivorToolkit.ActionQueueAcknowledgements.capture(action)or nil
  if not evidence.usedTool then
   evidence.usedTool=identity(state.player:getPrimaryHandItem());evidence.bodyHands={primary=evidence.usedTool,secondary=identity(state.player:getSecondaryHandItem())}
   evidence.usedTarget=action.objectTo==F.target(state.ids);evidence.running=F.snapshot(state)
  end
  local snapshot=assert(F.snapshot(state))
  if state.ids.case=='animal-trough-stop'and not evidence.stoppedByPlayer and snapshot.amount<1
   and snapshot.trough.amount>state.ids.baseline.trough.amount
   and math.abs((1-snapshot.amount)-(snapshot.trough.amount-state.ids.baseline.trough.amount))<.0001
   and(not isClient()or o.receipt)then
   evidence.stopDelta=action:getJobDelta();assert(evidence.stopDelta<.75,'trough cancellation missed its partial boundary')
   evidence.beforeStop=snapshot;evidence.stoppedByPlayer=true
   action:forceStop()
  end
 elseif action.Type=='ISDrinkFluidAction'and action.item:getID()==state.ids.tailId and not evidence.beforeTail then evidence.beforeTail=F.snapshot(state)end
end
function C.done(state,evidence,bodyAction,bodyReceipt)
 local o=assert(observed);intact(o)
 assert(bodyAction==o.body and evidence.usedTarget and evidence.usedTool==state.ids.toolId,'native trough did not progress with exact vessel/target')
 if isClient()then
  local record=o.receipt or bodyReceipt;local terminal
  if record then terminal=PZSurvivorToolkit.ActionQueueAcknowledgements.observe(bodyAction,record)end
  local receipts={};for _,row in ipairs(o.wire)do
   if record and row.transaction==record.transaction and row.token==record.token then receipts[#receipts+1]=row end
  end
  local expected=state.ids.case=='animal-trough-stop'and'canceled'or'completed';local wire=receipts[#receipts]
  if not wire or wire.state~=expected then o.deadline=o.deadline or getTimestampMs()+5000;if getTimestampMs()<o.deadline then return false end end
  evidence.troughReceipt=record and{transaction=record.transaction,token=record.token,kind=record.kind}or false
  evidence.troughTerminal=terminal or false;evidence.troughReceipts=receipts
 end
 evidence.nativeMethodsUnchanged=true
 observed=nil
end
return C
