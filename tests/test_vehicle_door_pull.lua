if not NativeActionRoot then
    if TestCoverage then TestCoverage('source-contract','skipped','Pass --native-action-root for native vehicle lifecycle checks.') end
    return
end
require = function() end
local function derive(self,name)
    local c={Type=name,derive=derive};c.__index=c
    return setmetatable(c,{__index=self})
end
ISBaseObject={derive=derive}
local function native(path)
    local text
    if NativeReadText then text=NativeReadText(NativeActionRoot..'/'..path)
    else local f=assert(io.open(NativeActionRoot..'/'..path));text=f:read('*a');f:close()end
    assert(loadstring(text))()
end
native('shared/TimedActions/ISBaseTimedAction.lua')
native('shared/Vehicles/TimedActions/ISOpenVehicleDoor.lua')
native('client/Vehicles/TimedActions/ISEnterVehicle.lua')
native('client/Vehicles/TimedActions/ISExitVehicle.lua')
native('shared/Vehicles/TimedActions/ISCloseVehicleDoor.lua')
native('client/Vehicles/TimedActions/ISPathFindAction.lua')
local complete=ISOpenVehicleDoor.complete
local nativeEnterWait=ISEnterVehicle.waitToStart
ISEnterVehicle.waitToStart=function(self)
    if self.priorWait then return true end
    return nativeEnterWait(self)
end
local starts,ticks={},{}
Events={OnGameStart={Add=function(f)starts[#starts+1]=f end},OnTick={Add=function(f)ticks[#ticks+1]=f end}}
local disconnect
Events.OnDisconnect={Add=function(f) disconnect=f end}
PZSurvivorToolkit={}
ISTimedActionQueue={queues={}}
function ISTimedActionQueue.getTimedActionQueue(actor)return ISTimedActionQueue.queues[actor]end
ISLogSystem={logAction=function()end}
isClient=function()return false end
isServer=function()return true end
triggerEvent=function()end
local beginCount,cancelCount,opened,awaits=0,0,0,0
local pending,awaitEntry=true,true
local active={}
toolkitDoorPullBegin=function(actor,car,part,enter)
    assert(enter == ISTimedActionQueue.queues[actor].queue[2])
    beginCount=beginCount+1;active[actor]=car;return true
end
toolkitDoorPullReachPending=function()return pending end
toolkitDoorPullReaching=function()return true end
toolkitDoorPullOpen=function(actor,car)
    assert(active[actor]==car and car.played=='Open','bridge must follow native panel playback');opened=opened+1;return true
end
toolkitDoorPullAwaitEntry=function()awaits=awaits+1;return awaitEntry end
toolkitDoorPullHandoff=function(actor,car,action)
    assert(active[actor] == car and action == ISTimedActionQueue.queues[actor].current.action)
    return true
end
toolkitDoorPullCancel=function(actor)active[actor]=nil;cancelCount=cancelCount+1 end
assert(loadfile(ProjectRoot..'/PZSurvivorToolkit/42/media/lua/client/PZSurvivorToolkit/VehicleDoorTransitions.lua'))()
for _,f in ipairs(starts)do f()end
local function fixture()
    local actor={}
    function actor:isDead()return self.dead end
    function actor:getVehicle()return self.vehicle end
    function actor:PlayAnim()self.idles=(self.idles or 0)+1 end
    function actor:getSpriteDef()return {isFinished=function()return false end}end
    function actor:setIsFarming()end
    function actor:isAiming()return false end
    function actor:ClearVariable()end
    function actor:SetVariable()end
    function actor:DistToSquared()return 0 end
    function actor:triggerMusicIntensityEvent()end
    function actor:getPrimaryHandItem()return nil end
    function actor:getSecondaryHandItem()return nil end
    local door={open=false,locked=false}
    function door:isOpen()return self.open end
    function door:isLocked()return self.locked end
    function door:setOpen(v)self.open=v end
    local part={}
    function part:getDoor()return door end
    function part:getInventoryItem()return {}end
    function part:getId()return 'DoorFrontLeft'end
    function part:getContainerSeatNumber()return -1 end
    local car={}
    function car:getPassengerDoor(seat)if seat==0 then return part end end
    function car:getScript()return {getFullName=function()return self.script or 'Base.CarNormal'end}end
    function car:playPartAnim(_,name)self.played=name end
    function car:playPartSound()end
    function car:playPassengerAnim()end
    function car:transmitPartDoor()self.transmits=(self.transmits or 0)+1 end
    function car:isPreviouslyEntered()return true end
    function car:getPassengerPosition()return {getOffset=function()return {}end}end
    function car:getWorldPos()end
    function car:enter(_,a)a.vehicle=self end
    function car:exit(a)a.vehicle=nil end
    function car:playPassengerSound()end
    function car:setCharacterPosition()end
    function car:transmitCharacterPosition()end
    Vector3f={new=function()return {x=function()return 0 end,y=function()return 0 end}end}
    local open=ISOpenVehicleDoor:new(actor,car,part)
    open.selectContainerInLootWindow=function()end
    open.action={setOverrideAnimation=function()end,setAllowedWhileDraggingCorpses=function()end,setTime=function()end}
    local enter=ISEnterVehicle:new(actor,car,0)
    enter.action={setBlockMovementEtc=function()end}
    local q={queue={open,enter},current=open}
    function q:onCompleted(action)
        assert(self.queue[1]==action);table.remove(self.queue,1);self.current=self.queue[1]
    end
    function q:resetQueue()self.queue={};self.current=nil end
    ISTimedActionQueue.queues[actor]=q
    return actor,car,door,open,enter,q
end
local actor,car,door,open,enter,q=fixture()
assert(open:waitToStart() and open:waitToStart() and beginCount==1,'one admitted current pair begins once')
pending=false
assert(not open:waitToStart())
open:start();assert(opened==1 and not door.open,'start must leave native completion authoritative')
open:update();assert(awaits==1 and actor.idles==1,'native update remains active during exterior movement')
assert(open:complete() and door.open and car.transmits==1,'native complete opens/transmits once')
open:perform();assert(q.current==enter and active[actor]==car)
enter.priorWait=true
local beforeAwait=awaits
assert(enter:waitToStart() and awaits==beforeAwait+1,'native/mod wait retains precedence while exterior motion continues')
enter.priorWait=nil
assert(enter:waitToStart(),'entry remains outside while movement is pending')
awaitEntry=false
assert(not enter:waitToStart())
enter:start();assert(actor.vehicle==car and active[actor]==car,'retain anchor through native seat transition')
for _,f in ipairs(ticks)do f()end
assert(active[actor]==car,'seated native entry still owns its anchor')
enter:perform();assert(not active[actor] and cancelCount==1,'retire after native transfer completion')
assert(ISOpenVehicleDoor.complete==complete,'server/SP authoritative completion is untouched')
local function reject(change)
    local a,c,d,o,e,queue=fixture();local before=beginCount
    change(a,c,d,o,e,queue);assert(not o:waitToStart() and beginCount==before)
end
reject(function(a,c,d,o,e,q)q.current=e end)
reject(function(a,c,d,o,e,q)q.queue[1]=e end)
reject(function(a,c,d,o,e,q)q.queue[2]=nil end)
reject(function(a,c,d,o,e)e.seat=1 end)
reject(function(a,c,d,o,e)e.vehicle={}end)
reject(function(a,c,d)d.open=true end)
reject(function(a,c,d)d.locked=true end)
reject(function(a,c)c.script='Base.StepVan'end)
reject(function(a,c)DAMN={vehicleIsManaged=function()return true end}end);DAMN=nil
pending=true
local a,c,d,o,e,queue=fixture();assert(o:waitToStart());queue.queue[2]=nil
for _,f in ipairs(ticks)do f()end
assert(not active[a],'pending pair removal cleans exterior state')
local a2,c2,d2,o2,e2,q2=fixture();assert(o2:waitToStart())
local a3,c3,d3,o3,e3,q3=fixture();assert(o3:waitToStart())
e2:forceCancel();assert(not active[a2] and active[a3]==c3,'one actor cancellation cannot clear another actor')
o3:interruptWaitToStart();assert(not active[a3])
local a4,c4,d4,o4,e4,q4=fixture();assert(o4:waitToStart());o4:stop()
assert(not active[a4] and #q4.queue==0,'native stop still resets its own queue')
local a5,c5,d5,o5=fixture();assert(o5:waitToStart());a5.dead=true
for _,f in ipairs(ticks)do f()end
assert(not active[a5],'death cleans a waiting reach')
-- Source-backed native Exit/PathFind/Close choreography, with the Java geometry
-- boundary represented by explicit move/skip/ready/failure receipts.
local exitBegin, exitCancel, walkingOK, closePending = 'move', 0, true, 'ready'
local exitBeginCalls=0
local reservations = {}
toolkitDoorExitCloseBegin = function(a, c, part, action, close)
    assert(action and close == ISTimedActionQueue.queues[a].queue[2])
    exitBeginCalls=exitBeginCalls+1
    reservations[a] = c
    return exitBegin
end
toolkitDoorExitCloseWaypoint = function()return {x=function()return 9 end,y=function()return 8 end,z=function()return 0 end}end
toolkitDoorExitCloseWalk = function(a,c,walk)
    assert(ISTimedActionQueue.queues[a].queue[2]==walk and walk.goal[1]=='LocationF')
    return true
end
toolkitDoorExitCloseWalking = function(a,c)return reservations[a]==c and walkingOK end
toolkitDoorExitClosePending = function(a,c)return reservations[a]==c and closePending or 'skip' end
toolkitDoorExitCloseCancel = function(a)reservations[a]=nil;exitCancel=exitCancel+1 end
function ISTimedActionQueue.addAfter(previous, action)
    local q = ISTimedActionQueue.queues[previous.character]
    for i, a in ipairs(q.queue) do
        if a==previous then table.insert(q.queue,i+1,action);return q,action end
    end
end
local function exitFixture()
    local a,c,d = fixture()
    a.vehicle=c;d.open=true
    function c:getSeat(actor)return actor.vehicle==self and 0 or -1 end
    function c:getX()return 9 end
    function c:getY()return 8 end
    function c:playActorAnim()self.actorAnimation=true end
    function c:updateHasExtendOffsetForExitEnd()end
    function a:faceLocation()self.faced=true end
    function a:shouldBeTurning()return self.turning end
    function a:pressedMovement()return false end
    function a:pressedCancelAction()return false end
    function a:setPath2()end
    function a:clearVariable()end
    function a:GetVariable()return false end
    local path={result='Succeeded'}
    function path:update()return self.result end
    function path:pathToLocationF(x,y,z)self.target={x,y,z}end
    function path:cancel()self.cancelled=true end
    function a:getPathFindBehavior2()return path end
    local exit=ISExitVehicle:new(a)
    local close=ISCloseVehicleDoor:new(a,c,c:getPassengerDoor(0))
    local tail={character=a}
    local function bridge()
        local o={time=0}
        function o:setBlockMovementEtc()end
        function o:setOverrideAnimation()end
        function o:setAllowedWhileDraggingCorpses()end
        function o:setPathfinding()end
        function o:setTime(t)self.time=t end
        function o:forceStop()self.stopped=true end
        function o:forceComplete()self.completed=true end
        return o
    end
    exit.action,close.action=bridge(),bridge()
    local q={queue={exit,close,tail},current=exit}
    function q:onCompleted(action)
        assert(self.queue[1]==action)
        table.remove(self.queue,1);self.current=self.queue[1]
        if self.current and self.current.Type=='ISPathFindAction' then self.current.action=bridge()end
    end
    function q:removeFromQueue(action)
        for i,v in ipairs(self.queue)do if v==action then table.remove(self.queue,i);break end end
    end
    function q:resetQueue()
        for _,action in ipairs(self.queue)do if action.forceCancel then action:forceCancel()end end
        self.queue={};self.current=nil
    end
    ISTimedActionQueue.queues[a]=q
    return a,c,d,exit,close,q,tail,path
end
BehaviorResult={Failed='Failed',Succeeded='Succeeded'}
instanceof=function()return true end
local ea,ec,ed,ex,cl,eq,tail,path=exitFixture()
ex:start()
local walk=eq.queue[2]
assert(walk.Type=='ISPathFindAction' and eq.queue[3]==cl and cl.maxTime==-1)
assert(ea.vehicle==ec and reservations[ea]==ec,'reservation precedes native exit')
ex:perform()
assert(ea.vehicle==nil and eq.current==walk and reservations[ea]==ec)
assert(walk:isValid())
walk:start();assert(path.target[1]==9 and path.target[2]==8)
walk:update();assert(walk.action.completed)
walk:perform();assert(eq.current==cl)
closePending='wait';assert(cl:waitToStart() and not ec.played and cl.action.time==-1)
closePending='ready';ea.turning=true;assert(cl:waitToStart() and ea.faced and not ec.played)
ea.turning=false;assert(not cl:waitToStart())
cl:start();assert(ec.played=='Close' and reservations[ea]==nil and cl.action.time==4)
cl:perform();assert(eq.current==tail and ed.open,'native perform must not pay complete early')
assert(cl:complete() and not ed.open,'native complete owns the one door mutation')
exitBegin='skip'
local a,c,d,e,close,q,t=exitFixture();e:start()
assert(q.queue[2]==t and d.open and not c.played and not reservations[a],'blocked pair removes only Close')
exitBegin='move'
local a,c,d,e,close,q,t=exitFixture();e:start();e:perform();q.current:perform()
closePending='skip';assert(close:waitToStart())
assert(close.action.stopped and q.current==t and #q.queue==1 and d.open and not c.played,
    'late rejection advances only the unstarted Close without effects')
closePending='ready'
local a,c,d,e,close,q,t=exitFixture();e:start();e:perform()
walkingOK=false;local w=q.current;assert(not w:isValid());w:update();assert(w.action.stopped)
w:stop();assert(#q.queue==0 and not reservations[a] and d.open and not c.played,'native walk failure retains open door')
walkingOK=true
local a,c,d,e,close,q=exitFixture();e:start();e:interruptWaitToStart()
assert(not reservations[a],'exit interruption releases only its own reservation')
local a,c,d,e,close,q=exitFixture();local a2,c2,d2,e2,close2,q2=exitFixture()
e:start();e2:start();close:forceCancel()
assert(not reservations[a] and reservations[a2]==c2,'actor states are isolated')
close2:forceCancel()
local a,c,d,e,close,q,t=exitFixture()
q:removeFromQueue(close)
local before=exitBeginCalls
e:start();assert(exitBeginCalls==before and q.queue[2]==t,'synchronous Exit can precede Close insertion')
table.insert(q.queue,2,close)
e:update();assert(exitBeginCalls==before+1 and q.queue[2].Type=='ISPathFindAction' and q.queue[3]==close)
e:update();assert(exitBeginCalls==before+1,'an admitted native transaction is never retried')
e:perform()
local walk=q.current
walk:forceCancel();q:removeFromQueue(walk);q.current=close
assert(close:waitToStart() and close.action.stopped and q.current==t and not c.played and d.open,
    'scoped foreign cancellation cannot let a surviving paired Close bypass the safety gate')
exitBegin=nil
local a,c,d,e,close,q=exitFixture();e:start()
assert(q.queue[2]==close and close.maxTime==0,'unrecognized native pair remains unchanged')
print('Native post-exit close lifecycle passed: checked path insertion, facing, scoped skip, native paid effects and interruptions.')

do
    local a,car,door,open=fixture()
    pending=true
    assert(open:waitToStart() and active[a]==car)
    local before=cancelCount
    disconnect()
    disconnect()
    assert(not active[a] and cancelCount==before+1 and not door.open,
        'disconnect must release the pull once without opening the door')
end
print('Vehicle door pull native lifecycle passed: exact pair ownership, native effects, transfer anchor, cancellation and split actors.')
if TestCoverage then TestCoverage('source-contract','passed')end
