if not NativeActionRoot then if TestCoverage then TestCoverage('source-contract','skipped','Queue edit policy SKIP (pass --game).')end; return end
local f=assert(loadfile(ProjectRoot..'/tests/support/action_queue_native.lua'))()
f.native('shared/RadioCom/ISRadioAction.lua')
getFilenameOfClosure=NativeFilenameOfClosure or function(callback)return debug.getinfo(callback,'S').source end
getGameFilesInput=function(path)
    local file=assert(io.open(NativeActionRoot..'/'..path:gsub('^media/lua/','')))
    return {readLine=function()local line=file:read('*l');return line and line:gsub('\r$','')end,close=function()file:close()end}
end
local previousRequire=require
local modules={}
require=function(name)
    if name=='PZSurvivorToolkit/ActionQueueEditModel' or name=='PZSurvivorToolkit/ActionQueueEditAdapters' then
        if not modules[name] then modules[name]=f.project(name:match('/([^/]+)$')) end
        return modules[name]
    end
    return previousRequire(name)
end
isClient=function()return false end
f.project('ActionQueueOperations');f.project('ActionQueueDefinitions')
local policy=f.project('ActionQueuePolicy')
local definitions=PZSurvivorToolkit.ActionQueueDefinitions
local StateAction=ISBaseTimedAction:derive('FixtureStateAction')
local effects=0
function StateAction:complete()
    effects=effects+1
    if self.value~=nil then self.target.on=self.value end
    return true
end
local inspectionHook
local function stateContract(action)
    if inspectionHook then inspectionHook(action) end
    local result={items={},itemTypes={},targets=action.declaredOnly and {} or {[action.target]=true},cancelWaiting=true,
        edit={version=action.version or 1,complete=true,capacity=action.externalCapacity and 'external' or 'unchanged',resources={{
            domain='fixture',key=action.target,facts={on=action.target.on},
            requires=action.needsOn and {{field='on',equal=true}} or {},
            effects=action.value~=nil and {{field='on',set=action.value}} or {},
        }}}}
    if action.unknown then result.edit=nil end
    if action.declaration~=nil then result.edit=action.declaration end
    return result
end
definitions.registerBehavior('fixture.state', {types={'FixtureStateAction'},
    matches=function(action)return getmetatable(action)==StateAction and action.complete==StateAction.complete end,
    inspect=stateContract})
local head=f.action(ISReadABook,{item=f.item('Base.BookCarpentry1')})
local target={on=false}
local function command(value,needsOn)
    return f.action(StateAction,{target=target,value=value,needsOn=needsOn})
end
local on,off,use=command(true),command(false),command(nil,true)
local queue=f.queue(head,on,off)
local decision=policy.evaluateMove(queue,off,on)
assert(decision.allowed and decision.to==2,'same-target setters may change their final result')
assert(effects==0 and target.on==false and queue.queue[2]==on,'inspection cannot execute or reorder')
queue=f.queue(head,off,on,use)
decision=policy.evaluateMove(queue,off,on,true)
assert(not decision.allowed and decision.reason=='edit_required_state' and decision.blocker==use and decision.resource==target,
    'projection must include unchanged downstream state consumers')
use.declaredOnly=true
assert(policy.evaluateMove(queue,off,on,true).reason=='edit_required_state',
    'declarative resource identity must discover suffix dependencies without duplicate legacy footprints')
use.declaredOnly=nil
assert(queue.queue[2]==off and queue.queue[3]==on and effects==0 and target.on==false)
queue=f.queue(head,use,on)
assert(policy.evaluateMove(queue,on,use).allowed,'the proposed order may repair an already-invalid queue')
queue=f.queue(head,on,use)
assert(policy.evaluateCancel(queue,on,true).reason=='edit_required_state','cannot remove a required producer')
queue=f.queue(head,off,on,use)
assert(policy.evaluateCancel(queue,off,true).allowed,'a redundant setter can be removed before the same-target consumer')
queue=f.queue(head,use,on)
assert(policy.evaluateCancel(queue,use,true).allowed,'removal does not execute or require the removed action')
-- Unknown semantics retain the conservative shared-target restriction.
off.version=2
queue=f.queue(head,on,off)
assert(not policy.evaluateMove(queue,off,on).allowed)
on.declaredOnly,off.declaredOnly,use.declaredOnly=true,true,true
queue=f.queue(head,off,on,use)
assert(policy.evaluateMove(queue,off,on,true).reason=='edit_unknown',
    'unsupported declarations cannot escape through a legacy footprint without the declared resources')
on.declaredOnly,off.declaredOnly,use.declaredOnly=nil,nil,nil
off.version=nil
local missing=command(true);missing.unknown=true
queue=f.queue(head,on,missing,off)
assert(not policy.evaluateMove(queue,off,on).allowed,'unknown connected semantics cannot be silently skipped')
queue=f.queue(on,off,use)
assert(not policy.evaluateMove(queue,use,off).allowed,'an active prefix cannot be projected as unstarted work')
-- A stale decision cannot survive a lifecycle/member/ownership change.
queue=f.queue(head,on,off)
decision=policy.evaluateMove(queue,off,on)
assert(policy.editUnchanged(queue,decision.snapshot))
queue.toolkitOperationGeneration=1
assert(not policy.editUnchanged(queue,decision.snapshot))
queue.toolkitOperationGeneration=nil
on.toolkitQueueOperation.toolkitStarted=true
assert(not policy.editUnchanged(queue,decision.snapshot))
on.toolkitQueueOperation.toolkitStarted=nil
assert(policy.editUnchanged(queue,decision.snapshot))
local originalToken=on.toolkitQueueOperation
on.toolkitQueueOperation={}
assert(not policy.editUnchanged(queue,decision.snapshot))
on.toolkitQueueOperation=originalToken
inspectionHook=function(action)
    if action==off then queue.toolkitOperationGeneration=2 end
end
assert(policy.evaluateMove(queue,off,on).reason=='unavailable','reentrant inspection invalidates the whole decision')
inspectionHook=nil;queue.toolkitOperationGeneration=nil
-- Queue commands re-evaluate before applying, rather than trusting an earlier UI decision.
f.project('ActionQueueLabels')
local Queue=f.project('ActionQueue')
-- A missing declaration can still use the legacy rules. An invalid one
-- must never turn into permission just because no legacy target was named.
do
    local selected,other=command(false),command(true)
    selected.declaredOnly,other.declaredOnly=true,true
    local q=f.queue(head,other,selected)
    selected.unknown=true
    assert(policy.evaluateMove(q,selected,other).allowed and policy.evaluateCancel(q,selected,true).allowed)
    selected.unknown=nil
    local token=selected.toolkitQueueOperation
    local invalid={false,true,'bad',{version=1,complete=true,capacity='invented',resources={}},
        {version=1,complete=false,capacity='unchanged',resources={}},
        {version=1,complete=true,capacity='external',resources=true},
        setmetatable({}, {__index=function()error('must not inspect inherited declarations')end})}
    for i=1,#invalid do
        selected.declaration=invalid[i]
        local move=policy.evaluateMove(q,selected,other)
        local cancel=policy.evaluateCancel(q,selected,true)
        assert(not move.allowed and not cancel.allowed and move.reason=='edit_unknown' and cancel.reason=='edit_unknown',
            'malformed edit declaration accepted or misdiagnosed at '..i)
        assert(not Queue.move(q,selected,other) and not Queue.cancelOperation(q,selected))
        assert(#q.queue==3 and q.queue[1]==head and q.queue[2]==other and q.queue[3]==selected
            and selected.toolkitQueueOperation==token and not token.toolkitCancelled and effects==0)
    end
end
queue=f.queue(head,on,off)
assert(Queue.move(queue,off,on))
assert(queue.queue[2]==off and queue.queue[3]==on and effects==0)
queue.queue[2]:complete();queue.queue[3]:complete()
assert(target.on==true and effects==2,'only the native executor applies the newly chosen outcome')
target.on=false;effects=0
queue=f.queue(head,on,use)
local oldToken=on.toolkitQueueOperation
assert(not Queue.cancelOperation(queue,on))
assert(#queue.queue==3 and queue.queue[2]==on and not oldToken.toolkitCancelled and effects==0)
queue=f.queue(head,off,on,use)
assert(Queue.cancelOperation(queue,off))
assert(#queue.queue==3 and queue.queue[2]==on and queue.queue[3]==use and effects==0 and not target.on)
off=command(false)
-- Linked steps remain one atomic edit unit.
local a,b=command(false),command(true)
b.toolkitQueueOperation=a.toolkitQueueOperation
local c=command(false)
queue=f.queue(head,a,b,c)
assert(Queue.move(queue,a,c,true))
assert(queue.queue[2]==c and queue.queue[3]==a and queue.queue[4]==b)
-- Last-moment mutation after evaluation (diagnostics/hooks) must be rejected before table.remove/invalidate.
local record=policy.record
queue=f.queue(head,on,off)
policy.record=function()queue.toolkitOperationGeneration=9 end
assert(not Queue.move(queue,off,on) and queue.queue[2]==on and queue.queue[3]==off)
queue=f.queue(head,command(false),on,use)
local removable=queue.queue[2]
assert(not Queue.cancelOperation(queue,removable) and queue.queue[2]==removable and not removable.toolkitQueueOperation.toolkitCancelled)
policy.record=record
target.on=true
queue=f.queue(head,on,use)
policy.record=function()target.on=false end
assert(not Queue.move(queue,use,on) and queue.queue[2]==on,
    'resource conditions are read again after diagnostic/preparation hooks')
policy.record=record
queue=f.queue(head,command(false),on,use)
removable=queue.queue[2]
policy.record=function()removable.forceCancel=function()error('changed cancellation callback must not execute')end end
assert(not Queue.cancelOperation(queue,removable) and queue.queue[2]==removable,
    'cancellation handlers are validated again before removal')
policy.record=record
queue=f.queue(head,on,use)
decision=policy.evaluateMove(queue,on,use,true)
ISTimedActionQueue.queues[f.player]={}
assert(not policy.editUnchanged(queue,decision.snapshot),'a replaced owner queue revokes its old edit snapshot')
-- Location/effect approval must never bypass the separate conservative weight gate,
-- including a single later transfer which is outside the edited resource component.
do
    local root=f.player.inventory
    f.player.class='IsoPlayer'
    root.class='ItemContainer'
    root.getType=function()return 'inventory'end
    root.getContainingItem=function()end
    root.getParent=function()end
    root.getAcceptItemFunction=function()end
    root.getOnlyAcceptCategory=function()end
    root.getCapacityWeight=function()return root.load or 0 end
    root.getItems=function()return {size=function()return 0 end,get=function()end}end
    root.getEffectiveCapacity=function()return 50 end
    local bag=f.item('Base.Bag_DuffelBag');bag.class='InventoryContainer'
    local container={class='ItemContainer',getType=function()return 'bag'end,
        getContainingItem=function()return bag end,getParent=function()end,getAcceptItemFunction=function()end,
        getCapacityWeight=function()return 0 end,getEffectiveCapacity=function()return 50 end}
    container.getItems=function()return {size=function()return 0 end,get=function()end}end
    local item=f.item('Base.Nails')
    item.getType=function()return 'Nails'end
    item.getUnequippedWeight=function()return 2 end
    local transfer=f.action(ISInventoryTransferAction,{item=item,srcContainer=root,destContainer=container})
    local first,second=command(false),command(true)
    first.externalCapacity,second.externalCapacity=true,true
    queue=f.queue(head,first,second,transfer)
    assert(policy.evaluateMove(queue,second,first).reason=='container_capacity'
        and policy.evaluateCancel(queue,first,true).reason=='container_capacity',
        'an external contract does not prove the unknown weight effects of its prefix, even at empty loads')
    assert(not Queue.move(queue,second,first) and queue.queue[2]==first,
        'an external capacity requirement cannot be bypassed by a successful state projection')
end

local waitingTVSetting
-- Actual native controls/media: property-only crossings do not erase VHS
-- inventory effects. Full component requirements decide playback/power edits.
do
    f.native('shared/TimedActions/ISDeviceBatteryAction.lua')
    f.native('shared/TimedActions/ISDeviceMediaAction.lua')
    local media=f.project('ActionQueueMedia');assert(media.install())
    local root=f.player.inventory;root.class='ItemContainer'
    local tv={class='IsoTelevision'}
    local square={class='IsoGridSquare'}
    local data={class='DeviceData',on=true,volume=0.5,channel=200,mic=false,media=false}
    tv.getObjectIndex=function()return 0 end;tv.getSquare=function()return square end
    tv.getDeviceData=function()return data end;square.getDeviceData=tv.getDeviceData
    data.getParent=function()return tv end;data.getMediaType=function()return 1 end
    data.isIsoDevice=function()return true end;data.isVehicleDevice=function()return false end
    data.getIsTurnedOn=function()return data.on end;data.getPower=function()return 1 end
    data.getDeviceVolume=function()return data.volume end;data.getChannel=function()return data.channel end
    data.getMicIsMuted=function()return data.mic end;data.getMinChannelRange=function()return 100 end
    data.getMaxChannelRange=function()return 1000 end;data.getIsBatteryPowered=function()return false end
    data.canBePoweredHere=function()return data.powerable~=false end;data.hasMedia=function()return data.media end
    data.isPlayingMedia=function()return false end
    local tape=f.item('Base.VHS_Retail')
    tape.isRecordedMedia=function()return true end;tape.getMediaType=function()return 1 end
    local function control(mode,value)return f.action(ISRadioAction,ISRadioAction:new(mode,f.player,tv,value))end
    waitingTVSetting=function(mode)
        local values={SetChannel=300,SetVolume=0.25}
        return control(mode,values[mode]),data
    end
    local function cassette(remove)return ISDeviceMediaAction:new(f.player,remove,not remove and tape or nil,square)end
    for _,remove in ipairs({false,true})do
        data.media=remove
        for mode,value in pairs({SetVolume=0.25,SetChannel=300,MuteMicrophone=true,MuteVolume=true,UnMuteVolume=0.4})do
            data.volume=mode=='UnMuteVolume'and 0 or 0.5
            local setting,step=control(mode,value),cassette(remove)
            local q=f.queue(head,step,setting)
            assert(policy.evaluateMove(q,setting,step).allowed,'property before media: '..mode)
            q=f.queue(head,setting,step)
            assert(policy.evaluateMove(q,step,setting).allowed,'media before property: '..mode)
            assert(policy.evaluateCancel(q,setting,true).allowed,'unrelated pending setter cancellation')
            step.action={}
            assert(not policy.evaluateMove(q,setting,step,true).allowed,'active media cannot inherit pair independence')
            step.action=nil
            step.complete=function()error('foreign media must not execute')end
            assert(not policy.evaluateMove(q,setting,step,true).allowed,'foreign media callbacks revoke the pair proof')
        end
        for _,mode in ipairs({'ToggleOnOff','TogglePlayMedia'})do
            local step,setting=cassette(remove),control(mode)
            local q=f.queue(head,step,setting)
            local decision=policy.evaluateMove(q,setting,step)
            if mode=='ToggleOnOff'or remove then
                assert(decision.allowed,'native power/media independence or playback-before-eject must remain legal')
            else
                assert(not decision.allowed and decision.reason=='edit_required_state','playback needs its media producer')
            end
        end
    end
    data.media=true
    -- Native Start/Stop only affects media state/counters. Property setters do
    -- not predict that asynchronous toggle, but may cross it in either direction.
    for mode,value in pairs({SetVolume=0.25,SetChannel=300,MuteMicrophone=true,MuteVolume=true,UnMuteVolume=0.4})do
        data.volume=mode=='UnMuteVolume'and 0 or 0.5
        local setting,play=control(mode,value),control('TogglePlayMedia')
        local q=f.queue(head,play,setting)
        assert(policy.evaluateMove(q,setting,play).allowed,'property before playback: '..mode)
        q=f.queue(head,setting,play)
        assert(policy.evaluateMove(q,play,setting).allowed,'playback before property: '..mode)
        assert(policy.evaluateCancel(q,setting,true).allowed,'playback cannot block independent property cancellation')
        play.action={}
        assert(not policy.evaluateMove(q,setting,play,true).allowed,'active playback stays protected')
        play.action=nil
        play.performTogglePlayMedia=function()error('foreign playback must not run')end
        assert(not policy.evaluateMove(q,setting,play,true).allowed,'foreign playback revokes pair independence')
    end
    -- Ejection may cross an independent active reader in either UI direction.
    -- Reading's insertion-only receipt must not shadow the ordinary eject barrier.
    do
        data.media=true
        local step=cassette(true)
        head.action={isStarted=function()return true end,finished=function()return false end,
            isForceComplete=function()return false end}
        local q=f.queue(head,step)
        local promoted=policy.evaluateMove(q,step,head)
        assert(promoted.allowed and promoted.preempt,'eject can precede an independent active reader')
        local demoted=policy.evaluateMove(q,head,step,true)
        assert(demoted.allowed and demoted.demote,'active reader can move below pending eject')
        local reading=f.project('ActionQueueReading')
        reading.capture(q,2,2)
        assert(step.toolkitReadingMove==nil,'eject keeps its ordinary native completion receipt')
        head.action,head.toolkitReadingMove=nil,nil
    end
    local power,volume=control('ToggleOnOff'),control('SetVolume',0.25)
    data.on=false
    local q=f.queue(head,power,volume)
    assert(policy.evaluateMove(q,volume,power).reason=='edit_required_state')
    assert(policy.evaluateCancel(q,power,true).reason=='edit_required_state')
    q=f.queue(head,volume,power)
    assert(policy.evaluateMove(q,power,volume).allowed,'native TV power-on can move before its setter')
    data.on=true
    assert(policy.evaluateMove(q,power,volume).reason=='edit_required_state','same move now turns off before setter')
end

do
    -- A producer can prove its original waiting membership and publish a
    -- move-only footprint. The shared policy still owns crossing and commits.
    local previousSkillBook = SkillBook
    SkillBook = {Woodwork = {}}
    local readerItem = f.item('Base.BookCarpentry1')
    readerItem.getSkillTrained = function() return 'Woodwork' end
    readerItem.getLearnedRecipes = function() end
    readerItem.hasModData = function() return false end
    local inventory, previousLookup = f.player.inventory, f.player.inventory.getItemById
    inventory.getItemById = function(_, id) return id == readerItem:getID() and readerItem or nil end
    local reader = f.action(ISReadABook, {item = readerItem})
    local Waiting = ISBaseTimedAction:derive('FixturePreparedWaitingOrder')
    definitions.registerBehavior('fixture.waiting-order', {
        types = {Waiting.Type},
        matches = function(action) return getmetatable(action) == Waiting end,
        inspect = function(action, context)
            return {knownInputs = false, unknownOutputs = true, items = action.inputs, targets = {},
                waitingOrder = context and context.movePlanning and not action.disabled,
                waitingOnlyMove = action.waitingOnlyMove, movedBatchAnchor = action.movedBatchAnchor}
        end,
    })
    local first, barrier = f.action(Waiting, {inputs = {}}), f.action(Waiting, {inputs = {}})
    first.toolkitQueueOperation = barrier.toolkitQueueOperation
    local q = f.queue(head, first, barrier, reader)
    local neat, moves = PZSurvivorToolkit.ActionQueueNeatCraft, 0
    barrier.movedBatchAnchor = barrier
    PZSurvivorToolkit.ActionQueueNeatCraft = {keepMovedBatchPosition = function(queue, anchor)
        assert(queue == q and anchor == barrier, 'committed move lost the original batch anchor')
        moves = moves + 1
        return true
    end}
    assert(policy.previewMove(q, barrier, reader, true).reason == nil and moves == 0,
        'preview must not claim the batch position')
    assert(Queue.move(q, barrier, reader, true), 'a selected child moves the intact waiting range down')
    assert(q.current == head and q.queue[2] == reader and q.queue[3] == first and q.queue[4] == barrier)
    assert(Queue.move(q, barrier, reader, false), 'the intact waiting range can move back up')
    assert(q.current == head and q.queue[2] == first and q.queue[3] == barrier and q.queue[4] == reader)
    assert(Queue.move(q, reader, first, false), 'the independent reader can also cross the waiting range')
    assert(q.queue[2] == reader and q.queue[3] == first and q.queue[4] == barrier)
    assert(moves == 3, 'moving the batch or moving the reader across it must commit the same anchor')
    assert(Queue.move(q, barrier, barrier) and moves == 3, 'a no-op move must leave the batch position unclaimed')
    PZSurvivorToolkit.ActionQueueNeatCraft, barrier.movedBatchAnchor = neat, nil
    assert(not Queue.move(q, barrier, head, false), 'the waiting range cannot preempt an unqualified current reader')
    assert(not Queue.move(q, head, barrier, true), 'lowering an unqualified reader cannot bypass the pending boundary')
    barrier.inputs[readerItem:getID()] = true
    assert(policy.evaluateMove(q, barrier, reader).reason == 'move_shared_item',
        'exact shared inputs still take precedence over a move-only footprint')
    assert(not Queue.move(q, reader, barrier, true), 'the shared dependency is symmetric')
    barrier.inputs[readerItem:getID()] = nil
    readerItem.getLearnedRecipes = function() return {isEmpty = function() return false end} end
    assert(not Queue.move(q, barrier, reader), 'a recipe-teaching reader is not an independent crossing')
    readerItem.getLearnedRecipes = function() end
    reader.item = f.item('Base.Hammer')
    assert(not Queue.move(q, barrier, reader), 'an unsupported reading item is refused without calling literature methods')
    reader.item = readerItem
    q = f.queue(head, on, first, barrier)
    assert(not Queue.move(q, barrier, on) and not Queue.move(q, on, barrier, true),
        'a state-writing neighbor cannot commute with waiting recipe effects through either move direction')
    local stopCalls = 0
    reader.action = {isStarted = function() return true end, finished = function() return false end,
        isForceComplete = function() return false end, forceStop = function() stopCalls = stopCalls + 1 end}
    for _, lowerReader in ipairs({false, true}) do
        local selected, destination = barrier, reader
        if lowerReader then selected, destination = reader, barrier end
        q = f.queue(reader, first, barrier, on)
        local decision = policy.evaluateMove(q, selected, destination, lowerReader)
        assert(decision.allowed and decision.preempt, 'either gesture can suspend an active independent skill reader')
        assert(Queue.move(q, selected, destination, lowerReader), 'qualified active edit must commit')
        assert(q.current == reader and q.toolkitCancel == reader and q.toolkitResume == barrier
            and reader.toolkitReadingMove and q.queue[1] == reader
            and q.queue[2] == first and q.queue[3] == barrier and q.queue[4] == on,
            'stop must keep the original current and anchor its resumption after the intact waiting range')
    end
    assert(stopCalls == 2, 'each authorized gesture requests one native stop')
    q = f.queue(reader, first, barrier)
    isClient = function() return true end
    assert(not Queue.move(q, barrier, reader, false) and not Queue.move(q, reader, barrier, true),
        'Host needs a correlated native start before requesting a stop')
    local originalAcknowledgements = PZSurvivorToolkit.ActionQueueAcknowledgements
    local receipt = {}
    PZSurvivorToolkit.ActionQueueAcknowledgements = {
        capture = function(action) if action == reader then return receipt end end,
        state = function(_, result) if result == receipt then return 'started' end end,
    }
    local previousPages = f.player.getAlreadyReadPages
    f.player.getAlreadyReadPages = function() return 20 end
    readerItem.getAlreadyReadPages = function() return 21 end
    assert(not Queue.move(q, barrier, reader, false) and not Queue.move(q, reader, barrier, true),
        'Host must wait for the matching native checkpoint before stopping the reader')
    f.player.getAlreadyReadPages = previousPages
    PZSurvivorToolkit.ActionQueueAcknowledgements = originalAcknowledgements
    isClient = function() return false end
    barrier.waitingOnlyMove = true
    assert(not policy.evaluateMove(q, barrier, reader, false).allowed
        and not policy.evaluateMove(q, reader, barrier, true).allowed,
        'a waiting-only craft cannot preempt or demote an active reader')
    barrier.waitingOnlyMove = nil
    barrier.inputs[readerItem:getID()] = true
    assert(policy.evaluateMove(q, barrier, reader, false).reason == 'move_shared_item'
        and policy.evaluateMove(q, reader, barrier, true).reason == 'move_shared_item',
        'neither active gesture can bypass the shared item guard')
    barrier.inputs[readerItem:getID()] = nil
    readerItem.getLearnedRecipes = function() return {isEmpty = function() return false end} end
    assert(not Queue.move(q, barrier, reader, false) and not Queue.move(q, reader, barrier, true),
        'recipe-teaching readers cannot be suspended across waiting recipe effects')
    readerItem.getLearnedRecipes = function() end
    q = f.queue(reader, on, first, barrier)
    assert(not Queue.move(q, barrier, reader, false) and not Queue.move(q, reader, barrier, true),
        'unproved intervening effects still prevent active preemption')
    for _,mode in ipairs({'SetVolume','SetChannel'}) do
        for _,lower in ipairs({false,true}) do
            local command,data=waitingTVSetting(mode)
            local selected,target=barrier,reader
            if lower then selected,target=reader,barrier end
            q=f.queue(reader,command,first,barrier)
            local move=policy.evaluateMove(q,selected,target,lower)
            assert(move.allowed and move.preempt,'trusted native '..mode..' can separate a reader from its waiting craft')
            data.on=false
            assert(not policy.evaluateMove(q,selected,target,lower).allowed,'an off TV request must stay in its native place')
            data.on=true
            command.onCompleteFunc=function()error('foreign TV callback must not execute')end
            assert(not policy.evaluateMove(q,selected,target,lower).allowed,'unreviewed TV completion effects remain protected')
            command.onCompleteFunc=nil
            if mode=='SetChannel' then
                local channel=command.secondaryItem
                command.secondaryItem=1001
                assert(not policy.evaluateMove(q,selected,target,lower).allowed,'an out-of-range channel retained preemption')
                command.secondaryItem=channel
            end
            local another=waitingTVSetting(mode)
            another.toolkitQueueOperation=command.toolkitQueueOperation
            q=f.queue(reader,command,another,first,barrier)
            assert(not policy.evaluateMove(q,selected,target,lower).allowed,'a compound TV operation needs its own proof')
            q=f.queue(reader,command,first,barrier)
            assert(Queue.move(q,selected,target,lower),'qualified TV crossing must commit')
            assert(q.current==reader and q.toolkitResume==barrier and
                (lower and q.queue[2]==command and q.queue[3]==first and q.queue[4]==barrier
                    or not lower and q.queue[2]==first and q.queue[3]==barrier and q.queue[4]==command),
                'lowering moves the TV command with the craft, raising leaves it behind the resumed reader')
        end
    end
    for _,lower in ipairs({false,true}) do
        local power,data=waitingTVSetting('ToggleOnOff')
        local channel=waitingTVSetting('SetChannel')
        local selected,target=barrier,reader
        if lower then selected,target=reader,barrier end
        data.on=false
        q=f.queue(reader,channel,power,first,barrier)
        assert(not policy.evaluateMove(q,selected,target,lower).allowed,'channel cannot run before its queued power-on')
        q=f.queue(reader,power,channel,first,barrier)
        local move=policy.evaluateMove(q,selected,target,lower)
        assert(move.allowed and move.preempt and not data.on,
            'an original TV power-on then channel change qualifies without mutating the live TV')
        data.on=true
        assert(not policy.evaluateMove(q,selected,target,lower).allowed,'a power-off cannot enable the next channel change')
        data.on=false
        data.powerable=false
        assert(not policy.evaluateMove(q,selected,target,lower).allowed,'unavailable mains power cannot enable the next channel change')
        data.powerable=nil
        power.onCompleteFunc=function()error('a foreign power callback must not execute')end
        assert(not policy.evaluateMove(q,selected,target,lower).allowed,'foreign power callbacks remain protected')
        power.onCompleteFunc=nil
        assert(Queue.move(q,selected,target,lower),'qualified ordered TV crossing must commit')
        assert(q.current==reader and q.toolkitResume==barrier and
            (lower and q.queue[2]==power and q.queue[3]==channel and q.queue[4]==first and q.queue[5]==barrier
                or not lower and q.queue[2]==first and q.queue[3]==barrier and q.queue[4]==power and q.queue[5]==channel),
            'both gestures keep the original TV command order and reading anchor')
        data.on=true
    end
    local shelf = {class='ItemContainer',getParent=function()end}
    local returning = f.action(ISInventoryTransferAction, {item = readerItem, srcContainer = inventory, destContainer = shelf})
    local power,channel=waitingTVSetting('ToggleOnOff'),waitingTVSetting('SetChannel')
    q=f.queue(returning,power,channel)
    assert(policy.returnFailureIndependent(q,returning),'the exact stationary TV commands survive an independent return failure')
    shelf.getParent=function()return power.device end
    assert(not policy.returnFailureIndependent(q,returning),'a return failure cannot ignore a shared device target')
    shelf.getParent=function()end
    power.onCompleteFunc=function()error('a foreign power callback must not execute')end
    assert(not policy.returnFailureIndependent(q,returning),'return failure cannot assume a foreign power callback is independent')
    power.onCompleteFunc=nil
    returning.toolkitQueueOperation = reader.toolkitQueueOperation
    q = f.queue(reader, returning, first, barrier)
    assert(not Queue.move(q, barrier, reader, false) and not Queue.move(q, reader, barrier, true),
        'a borrowed reader with an inventory return requires a separate active edit proof')
    barrier.disabled = true
    q = f.queue(reader, first, barrier)
    assert(not Queue.move(q, barrier, reader, false) and not Queue.move(q, reader, barrier, true),
        'neither active gesture can move a partially qualified waiting operation')
    reader.action = nil
    q = f.queue(head, reader, first, barrier)
    assert(not Queue.move(q, first, reader), 'an unqualified group member denies the whole move')
    inventory.getItemById, SkillBook = previousLookup, previousSkillBook
end

print('Queue edit policy: changed outcomes, downstream prerequisites, removal, fallback, native execution and stale edits passed.')
if TestCoverage then TestCoverage('source-contract','passed')end
