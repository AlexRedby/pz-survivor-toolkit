local M={}
local nextToken,responses=0,{}
local function zombieById(id)
    local zombies=getCell():getZombieList()
    for i=0,zombies:size()-1 do
        local zombie=zombies:get(i)
        if zombie:getOnlineID()==id then return zombie end
    end
end

Events.OnServerCommand.Add(function(module,command,args)
    if module~='STExperienceRewards' or command~='Receipt'then return end
    local response=responses[args.token]
    if not response then return end
    response.value=args.value
    response.error=args.error
end)

function M.request(command,args)
    nextToken=nextToken+1
    responses[nextToken]={sent=getTimestampMs(),command=command}
    sendClientCommand('STExperienceRewards',command,{token=nextToken,args=args or {}})
    return nextToken
end

function M.poll(token)
    local response=assert(responses[token],'unknown Host reward receipt')
    assert(not response.error,response.error)
    if response.value then return response.value end
    assert(response.command=='JoinRewards'or getTimestampMs()-response.sent<120000,
        'Host reward receipt deadline '..response.command)
end

function M.beginXP(case,phase)
    return {start=M.request('XPBaseline',{case=case,phase=phase})}
end
function M.xpBaseline(token)
    local receipt=M.poll(token.start)
    return receipt and receipt.baseline
end
function M.finishXP(token,delta)
    token.finish=M.request('XPFinish',{baselineToken=token.start,delta=delta})
end
function M.xpEvidence(token)
    return M.poll(token.finish)
end

function M.targetBegin(kind,square,options)
    return {start=M.request('TargetStart',{kind=kind,x=square:getX(),y=square:getY(),z=square:getZ(),
        phase=options and options.phase})}
end
function M.targetPoll(token)
    local receipt=M.poll(token.start)
    if not receipt then return end
    token.receipt=receipt
    return zombieById(receipt.targetId)
end
function M.targetRemove(token)
    if token and not token.finish then token.finish=M.request('TargetRemove',{targetToken=token.start})end
end
function M.targetRemoved(token)
    local removed=M.poll(token.finish)
    return removed and removed.removed and not zombieById(removed.targetId)
end
return M
