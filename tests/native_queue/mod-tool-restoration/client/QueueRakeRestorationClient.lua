require 'ISUI/ISWorldObjectContextMenu'
require 'TimedActions/ISPickupDung'
local F=require 'QueueRakeRestoration'
local Proof=require 'PZSurvivorToolkit/SourceProof'
local JSON=require 'QueueHealthEvents'
-- Server-side building classes load after client Lua. Take the native
-- delegate once the world initializes, before Toolkit wraps it at OnGameStart.
local stockTryBuild,stockTryBuildSource
local function captureNativeTryBuild()
 local method=ISBuildingObject and ISBuildingObject.tryBuild
 if method and Proof.closure(method,'ISBuildingObject.lua') then
  stockTryBuild=method
  stockTryBuildSource=getFilenameOfClosure(method)
 end
end
Events.OnGameBoot.Add(captureNativeTryBuild)
Events.OnInitWorld.Add(captureNativeTryBuild)
local C={};local observed
local methods={'new','isValid','start','update','stop','perform','complete','pickUpDung','getDuration'}
local function identity(item)return item and item:getID()or false end
local function find(menu,callback,p,tool)
 local result
 for _,option in ipairs(menu.options)do
  local direct=option.onSelect==callback and option.target==p and option.param1==tool
  local getUp=option.onSelect==ISContextMenu.onGetUpAndThen and option.param1==callback and option.param2==p and option.param3==tool
  if direct or getUp then assert(not result,'duplicate exact rake world option');result=option end
  if option.subOption then
   local child=find(menu:getSubMenu(option.subOption),callback,p,tool)
   if child then assert(not result,'duplicate rake submenu option');result=child end
  end
 end
 return result
end
local function intact(o)
 assert(ISBuildingObject.tryBuild==o.tryBuild and(o.tryBuild==stockTryBuild or Proof.closure(o.tryBuild,'ActionQueueWorld.lua')),'installed rake tryBuild owner changed')
 assert(ISWorldObjectContextMenu.onRakeDung==o.producer and Proof.closure(o.producer,'ISWorldObjectContextMenu.lua'),'native rake producer changed')
 for _,name in ipairs(methods)do assert(ISPickupDung[name]==o.methods[name]and Proof.closure(o.methods[name],'ISPickupDung.lua'),'native rake method changed '..name)end
end
Events.OnServerCommand.Add(function(module,command,args)
 local o=observed
 if not o or module~='PZSurvivorToolkitActions'or command~='State'or args.protocol~=1 or args.kind~='ISPickupDung'
  or args.player~=o.player:getOnlineID()then return end
 o.wire[#o.wire+1]={protocol=args.protocol,player=args.player,kind=args.kind,token=args.token,transaction=args.transaction,state=args.state}
end)
function C.produce(state,evidence)
 local p,ids=state.player,state.ids
 local tool=assert(p:getInventory():getItemById(ids.toolId))
 if not observed then
  assert(not ISBuildMenu.cheat and not p:isTimedActionInstant(),'ordinary native rake required')
  local callback=assert(ISWorldObjectContextMenu.onRakeDung)
  assert(Proof.closure(callback,'ISWorldObjectContextMenu.lua'),'foreign rake menu callback')
  local sq=assert(F.target(ids));local floor=assert(sq:getFloor())
  local menu=assert(ISWorldObjectContextMenu.createMenu(p:getPlayerNum(),{floor},0,0,false),'native rake world menu missing')
  local option=assert(find(menu,callback,p,tool),'native exact rake option missing from world menu')
  assert(not option.notAvailable,'native rake world menu option disabled')
  observed={player=p,ids=ids,producer=callback,methods={},selectedAt=getTimestampMs(),wire={},tryBuild=ISBuildingObject.tryBuild}
  for _,name in ipairs(methods)do observed.methods[name]=ISPickupDung[name]end
  evidence.menu={exact=true,source=getFilenameOfClosure(callback),getUp=option.onSelect==ISContextMenu.onGetUpAndThen,
   getUpSource=option.onSelect==ISContextMenu.onGetUpAndThen and getFilenameOfClosure(option.onSelect)or false,inputId=tool:getID()}
  option.onSelect(option.target,option.param1,option.param2,option.param3,option.param4,option.param5,option.param6,option.param7,option.param8)
  menu:hideAndChildren()
  -- Stock addGetUpOption queues a native wait before installing the cursor.
  return false
 end
 local o=observed;assert(o.ids==ids and o.player==p,'rake selection crossed fixture identity');intact(o)
 local cursor=getCell():getDrag(p:getPlayerNum())
 if not cursor then assert(getTimestampMs()-o.selectedAt<10000,'native rake menu did not install its cursor');return false end
 local area=ids.rake.area;local sq=assert(F.target(ids))
 assert(getmetatable(cursor)==ISPickDungCursor and cursor.character==p and cursor.rake==tool and cursor.radius==ids.rake.radius,'world menu cursor selected another rake or radius')
 -- World's adapter delegates unchanged when the stock cursor skips building.
 -- Keep the exact pre-adapter native delegate and its installed source guard;
 -- a filename alone must not authenticate an arbitrary cursor implementation.
 assert(stockTryBuildSource and Proof.matches('media/lua/server/BuildingObjects/ISBuildingObject.lua',345570861,nil,true),
  'installed native rake tryBuild delegate unavailable or changed')
 local valid=cursor:isValid(sq);local tiles={}
 for _,tile in ipairs(cursor:getSquares(area.x,area.y,area.z))do
  tiles[#tiles+1]={x=tile:getX(),y=tile:getY(),z=tile:getZ(),visible=tile:isCouldSee(p:getPlayerNum()),dung=tile:checkHaveDung()}
 end
 evidence.cursor={type=cursor.Type,inputId=tool:getID(),radius=cursor.radius,x=area.x,y=area.y,z=area.z,valid=valid,
  entrypoint='ISBuildingObject.tryBuild',source=getFilenameOfClosure(cursor.tryBuild),
  owner=cursor.tryBuild==o.tryBuild,skipBuildAction=cursor.skipBuildAction==true,cheat=ISBuildMenu.cheat==true,tiles=tiles,
  delegateSource=stockTryBuildSource,delegateGuard=true,dispatch=o.tryBuild==stockTryBuild and'native'or'toolkit-skip-build'}
 print('[MOD_TOOL_RESTORATION] RAKE_CURSOR '..JSON.encode({case=ids.case,cursor=evidence.cursor}))
 assert(evidence.cursor.owner and cursor.skipBuildAction==true,'rake cursor lost its installed tryBuild or native skipBuildAction path')
 assert(not ISBuildMenu.cheat,'native rake cursor has build cheat enabled')
 assert(valid,'native rake cursor rejected dirty area visibility')
 cursor:tryBuild(area.x,area.y,area.z)
 getCell():setDrag(nil,p:getPlayerNum())
 local queue=ISTimedActionQueue.getTimedActionQueue(p)
 for _,action in ipairs(queue.queue)do if action.Type=='ISPickupDung'then assert(not o.body,'duplicate native rake body');o.body=action end end
 assert(o.body and getmetatable(o.body)==ISPickupDung and o.body.item==tool and o.body.sq==sq and o.body.radius==ids.rake.radius and o.body.maxTime==250,'native rake exact body or duration differs')
 return{producer='ISWorldObjectContextMenu.createMenu/onRakeDung/ISBuildingObject.tryBuild',bodyType='ISPickupDung',expectedBodyItemId=ids.toolId}
end
function C.tick(state,evidence,queue)
 local o=assert(observed);intact(o)
 local action=queue.current
 if not action or not action.action or not action:isStarted()or action:getJobDelta()<=0 then return end
 if action==o.body then
  assert(not o.native or o.native==action.action,'native rake allocation replaced');o.native=action.action
  evidence.nativeRef=tostring(o.native)
  o.receipt=o.receipt or isClient()and PZSurvivorToolkit.ActionQueueAcknowledgements.capture(action)or nil
  if not evidence.usedTool then
   evidence.usedTool=identity(state.player:getPrimaryHandItem());evidence.bodyHands={primary=evidence.usedTool,secondary=identity(state.player:getSecondaryHandItem())}
   evidence.usedTarget=action.sq==F.target(state.ids)and action.radius==state.ids.rake.radius
   evidence.running=F.snapshot(state)
  end
  if state.ids.case=='animal-rake-stop'and not evidence.stoppedByPlayer and(not isClient()or o.receipt)then
   evidence.stopDelta=action:getJobDelta();assert(evidence.stopDelta<.75,'rake cancellation missed its early boundary');evidence.beforeStop=F.snapshot(state);evidence.stoppedByPlayer=true
   action:forceStop()
  end
 elseif action.Type=='ISDrinkFluidAction'and action.item:getID()==state.ids.tailId and not evidence.beforeTail then evidence.beforeTail=F.snapshot(state)end
end
function C.done(state,evidence,bodyAction,bodyReceipt)
 local o=assert(observed);intact(o)
 assert(bodyAction==o.body and evidence.usedTarget and evidence.usedTool==state.ids.toolId,'native rake was not observed on exact input/area')
 if isClient()then
  local record=o.receipt or bodyReceipt;local terminal
  if record then terminal=PZSurvivorToolkit.ActionQueueAcknowledgements.observe(bodyAction,record)end
  local receipts={};for _,row in ipairs(o.wire)do
   if record and row.transaction==record.transaction and row.token==record.token then receipts[#receipts+1]=row end
  end
  local expected=state.ids.case=='animal-rake-stop'and'canceled'or'completed'
  local wire=receipts[#receipts]
  if not wire or wire.state~=expected then
   o.deadline=o.deadline or getTimestampMs()+5000
   if getTimestampMs()<o.deadline then return false end
  end
  evidence.rakeReceipt=record and{transaction=record.transaction,token=record.token,kind=record.kind}or false
  evidence.rakeTerminal=terminal or false;evidence.rakeReceipts=receipts
 end
 evidence.nativeMethodsUnchanged=true
 observed=nil
end
return C
