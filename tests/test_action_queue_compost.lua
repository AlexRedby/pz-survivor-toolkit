-- The result receipt must name the inventory object created by native complete.
if not NativeActionRoot then
    if TestCoverage then TestCoverage('source-contract','skipped','Native compost action unavailable.') end
    return
end
local server, receipts, issued = false, {}, 400
local env = setmetatable({}, {__index=_G})
local function class(self,name)
    local c = setmetatable({Type=name}, {__index=self})
    c.__index = c
    return c
end
env.ISBaseTimedAction={derive=class,new=function(self,character)return setmetatable({character=character},self)end}
local inputType, outputType='Base.EmptySandbag','Base.CompostBag'
local function item(kind)
    issued=issued+1
    return {id=issued, kind=kind, getID=function(s)return s.id end, getFullType=function(s)return s.kind end,
        getType=function(s)return s.kind:sub(6)end, getUseDelta=function()return .25 end,
        setUsedDelta=function(s,n)s.used=n end,getContainer=function(s)return s.container end,
        isFavorite=function()return false end}
end
env.instanceItem=item
env.ScriptManager={instance={FindItem=function()return item(outputType)end}}
env.sendRemoveItemFromContainer=function()end
env.sendAddItemToContainer=function()end
env.isServer=function() return server end
env.isClient=function() return false end
local proof=assert(loadfile(ProjectRoot..'/tests/support/action_queue_source.lua'))()
local clientRoot=ProjectRoot..'/PZSurvivorToolkit/42/media/lua/client/PZSurvivorToolkit/'
env.getFilenameOfClosure=NativeFilenameOfClosure or function(fn)return debug.getinfo(fn,'S').source end
-- Kahlua keeps entries strongly reachable even with a weak mode on the metatable.
env.setmetatable=function(value, meta)
    if meta and meta.__mode then
        local strong={}
        for key, entry in pairs(meta) do if key~='__mode' then strong[key]=entry end end
        meta=strong
    end
    return setmetatable(value,meta)
end
local collect
env.require=function(name)
    if name=='PZSurvivorToolkit/SourceProof' then return proof end
    if name=='PZSurvivorToolkit/CompostCollection' then return collect end
    if name=='PZSurvivorToolkit/ActionQueueRowLink' or name=='PZSurvivorToolkit/ActionQueueToolPreparation' then
        return setfenv(assert(loadfile(clientRoot..name:match('[^/]+$')..'.lua')),env)()
    end
end
setfenv(assert(loadfile(NativeActionRoot..'/shared/TimedActions/ISGetCompost.lua')),env)()
collect=setfenv(assert(loadfile(ProjectRoot..'/PZSurvivorToolkit/42/media/lua/shared/PZSurvivorToolkit/CompostCollection.lua')),env)()
local root={}
function root:getItemById(id)return self[id]end
function root:contains(i)return self[i.id]==i end
function root:AddItem(i)self[i.id]=i;i.container=self end
function root:Remove(i)self[i.id]=nil;i.container=nil end
local square={x=0, getX=function(s)return s.x end, getY=function()return 0 end,
    getZ=function()return 0 end, canReachTo=function(s)return not s.blocked end}
local target=setmetatable({x=1}, {__index=square})
local actor={isDead=function()return false end,getCurrentSquare=function()return square end,getInventory=function()return root end,getOnlineID=function()return 5 end,
    isTimedActionInstant=function()return false end,removeFromHands=function(s)s.primary=nil end,
    setPrimaryHandItem=function(s,i)s.primary=i end,getPrimaryHandItem=function(s)return s.primary end}
local pile={getSquare=function()return target end,getObjectIndex=function()return 0 end,getCompost=function(s)return s.amount end,setCompost=function(s,n)s.amount=n end,
    sync=function()end,updateSprite=function()end}
env.instanceof=function(object,kind)
    return object==pile and kind=='IsoCompost'
        or kind=='InventoryItem' and type(object)=='table' and object.id~=nil
end
collect.onCollected=function(who,args)assert(not server and who==actor);receipts[#receipts+1]=args end
env.sendServerCommand=function(who,module,command,args)
    assert(server and who==actor and module=='PZSurvivorToolkitCompost' and command=='Collected' and args.actor==5)
    receipts[#receipts+1]=args
end
for _,host in ipairs({false,true}) do
    server=host
    local input,decoy=item(inputType),item(outputType)
    root:AddItem(input);root:AddItem(decoy);decoy.used=.25
    local act=collect:new(actor,pile,input)
    local before=#receipts
    pile.amount=0
    assert(not act:complete() and root:contains(input) and #receipts==before)
    pile.amount=35
    target.x=3
    assert(not act:complete() and root:contains(input) and pile.amount==35)
    target.x=1;square.blocked=true
    assert(not act:complete() and root:contains(input) and pile.amount==35)
    square.blocked=false
    assert(act:complete() and not root:contains(input) and pile.amount==25)
    assert(root:contains(decoy) and decoy.used==.25 and #receipts==before+1)
    local receipt=receipts[#receipts]
    assert(receipt.input==input.id and receipt.output~=decoy.id and root:getItemById(receipt.output)==actor.primary and actor.primary.used==1)
    assert(not act:complete() and pile.amount==25 and #receipts==before+1)
end
do
    local install, observer
    env.Events={OnPressWalkTo={Add=function()end},OnServerCommand={Add=function()end},
        OnGameStart={Add=function(callback)install=callback end}}
    setfenv(assert(loadfile(NativeActionRoot..'/client/ISUI/ISWorldObjectContextMenu.lua')),env)()
    local original=env.ISWorldObjectContextMenu.onGetCompost
    local personal={P4TidyUpMeister={doNotReequip=false}}
    actor.getModData=function()return personal end
    actor.getSecondaryHandItem=function()end
    actor.isEquipped=function(_,i)return actor.primary==i end
    local q={queue={},toolkitOperationGeneration=1}
    local token
    env.ISTimedActionQueue={queues={[actor]=q},add=function(action)
        action.toolkitQueueOperation=token
        q.queue[#q.queue+1]=action
    end}
    local bagSource={getItemById=root.getItemById,AddItem=root.AddItem,Remove=root.Remove,
        isItemAllowed=function()return true end,hasRoomFor=function()return true end}
    local bag={getInventory=function()return bagSource end}
    bagSource.getContainingItem=function()return bag end
    env.luautils={walkAdj=function()return true end,
        haveToBeTransfered=function(player,i)return i:getContainer()~=player:getInventory() end}
    env.ISInventoryTransferAction={}
    env.ISEquipWeaponAction={new=function(self,player,i,_,primary,twoHands)
        return setmetatable({character=player,item=i,primary=primary,twoHands=twoHands},self)
    end}
    local anyHand=1
    local toolkit={Settings={automaticRestoration=function(player)
        return player:getModData().P4TidyUpMeister.doNotReequip~=true
    end},ActionQueueTidyIntent={handRequestRevision=function(_,both)return both and anyHand or 1 end},
        ActionQueuePolicy={isCarriedContainer=function(container)return container==bagSource end,
            matchesNative=function(action)return getmetatable(action)==env.ISInventoryTransferAction end}}
    env.PZSurvivorToolkit=toolkit
    env.ISInventoryTransferUtil={newInventoryTransferAction=function(player,item,from,to)
        return setmetatable({character=player,item=item,srcContainer=from,destContainer=to,
            queueList={{items={item}}},setAllowMissingItems=function()end},env.ISInventoryTransferAction)
    end}
    toolkit.ActionQueueLifecycle={registerObserver=function(name,callbacks)
        assert(name=='compost-sack')
        observer=callbacks
        return true
    end}
    toolkit.ActionQueueOperations={
        runWith=function(operation,fn)token=operation;fn();token=nil end,
        command=function(player,callback,_,options)return {character=player,run=callback,ready=options.ready} end,
    }
    toolkit.ActionQueueSettlement={captureEffect=function(action)return action end,confirmEffect=function(_,ok)return ok end}
    setfenv(assert(loadfile(clientRoot..'ActionQueueCompost.lua')),env)()
    install()
    local onGetCompost=env.ISWorldObjectContextMenu.onGetCompost
    assert(onGetCompost~=original and observer,'native compost menu did not bind')
    local function run(retirement, weak)
        local input,decoy=item(inputType),item(outputType)
        bagSource:AddItem(input)
        root:AddItem(decoy)
        local previous=item('Base.Hammer')
        root:AddItem(previous)
        actor.primary=previous
        pile.amount=35
        personal.P4TidyUpMeister.doNotReequip=false
        onGetCompost(pile,input,actor)
        local pickup,equip,body,command=unpack(q.queue)
        assert(#q.queue==4 and getmetatable(body)==collect and command.run,'compost operation was not enrolled')
        weak[1],weak[2],weak[3],weak[4],weak[5]=pickup,equip,body,command,pickup.toolkitQueueOperation
        if retirement=='reset' then
            q.toolkitOperationGeneration=q.toolkitOperationGeneration+1
            bagSource:Remove(input)
        else
            q.current=pickup
            assert(observer.begin(pickup,'perform'),'exact sack pickup did not begin settlement')
            bagSource:Remove(input)
            root:AddItem(input)
            observer.finish(pickup,'perform',true)
            q.current=equip
            observer.started(equip)
            actor.primary=input

            local copy=setmetatable({},getmetatable(body))
            for key, value in pairs(body) do copy[key]=value end
            q.current=copy
            collect.onCollected(actor,{input=input.id,output=decoy.id})
            q.current=body
            assert(body:complete())
            local output=actor.primary
            assert(output~=decoy and root:contains(output) and not root:contains(input) and pile.amount==25)

            q.queue={command}
            q.current=command
            personal.P4TidyUpMeister.doNotReequip=retirement=='opted out'
            -- A new off-hand request can precede the physical hand change.
            if retirement=='secondary request' then anyHand=anyHand+1 end
            -- A recursive inventory lookup can still see an item in a bag.
            if retirement=='nested output' then output.container=bagSource end
            assert(command.ready())
            command.run()
            if retirement=='finished' then
                local restore,transfer=q.queue[2],q.queue[3]
                assert(restore and restore.item==previous and restore.primary and not restore.twoHands)
                assert(transfer and transfer.item==output and transfer.destContainer==bagSource,
                    'paid exact compost output lost its eligible origin return')
            else
                assert(#q.queue==1,'unexpected compost hand or bag return after '..retirement)
            end
        end
        q.queue={}
        q.current=nil
    end
    server=false
    for _,retirement in ipairs({'finished','opted out','secondary request','nested output','reset'}) do
        local weak=setmetatable({},{__mode='v'})
        run(retirement,weak)
        collectgarbage('collect')
        assert(env.ISWorldObjectContextMenu.onGetCompost==onGetCompost)
        assert(next(weak)==nil,'compost queue retained action rows or their operation after '..retirement)
    end
end
if TestCoverage then TestCoverage('source-contract','passed') end
print('PASS native compost consumes one sack, identifies its exact filled result and never pays twice')
