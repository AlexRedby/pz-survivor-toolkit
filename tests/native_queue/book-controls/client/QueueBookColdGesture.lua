-- Observe public decisions from before enqueue, including incidental previews
-- on the normal panel. The fixture never replays a press or calls a warmup.
local Cold = {}
function Cold.start(toolkit, clock)
    local policy, queue = toolkit.ActionQueuePolicy, toolkit.ActionQueue
    local probe = {priorCalls=0, previews=0, decisions={}}
    local originals, wrappers = {}, {}
    local function observe(name, original)
        return function(...)
            if name=='previewMove' or name=='previewCancel' then
                probe.previews=probe.previews+1
                return original(...)
            end
            if not probe.handler then
                probe.priorCalls=probe.priorCalls+1
                return original(...)
            end
            local started=clock()
            local value=original(...)
            local finished=clock()
            probe.decisions[#probe.decisions+1]={
                method=name, handler=probe.handler, startedMs=started, finishedMs=finished,
                allowed=value.allowed==true, reason=value.reason or false,
            }
            return value
        end
    end
    for _,name in ipairs({'previewMove','previewCancel','evaluateMove','evaluateCancel'}) do
        originals[name]=assert(policy[name])
        wrappers[name]=observe(name,originals[name])
    end
    -- The drag press asks the queue alias for a reason tuple. Preserve all
    -- return values, including leading and trailing nils.
    local moveReason=assert(queue.moveReason)
    local function dragPress(...)
        if not probe.handler then
            probe.priorCalls=probe.priorCalls+1
            return moveReason(...)
        end
        local started=clock()
        local function record(...)
            local reason=...
            probe.decisions[#probe.decisions+1]={
                method='moveReason', handler=probe.handler, startedMs=started, finishedMs=clock(),
                allowed=not reason, reason=reason or false,
            }
            return ...
        end
        return record(moveReason(...))
    end
    for name,wrapper in pairs(wrappers) do policy[name]=wrapper end
    queue.moveReason=dragPress
    function probe.restore()
        local intact=true
        for name,wrapper in pairs(wrappers) do
            if policy[name]==wrapper then policy[name]=originals[name] else intact=false end
        end
        if queue.moveReason==dragPress then queue.moveReason=moveReason else intact=false end
        return intact
    end
    function probe.finish()
        assert(probe.restore(),'cold gesture observer replaced during measurement')
        assert(probe.priorCalls==0 and probe.previews==0,'queue gesture already warmed')
        return {from='before-enqueue', priorCalls=probe.priorCalls, previews=probe.previews,
            decisions=probe.decisions, restored=true}
    end
    return probe
end
return Cold
