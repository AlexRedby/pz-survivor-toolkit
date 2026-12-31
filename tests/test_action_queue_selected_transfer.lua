-- Real selected transfer callbacks, queue policy and private loan. Only the
-- Java world, UI preferences and transaction delivery are modeled here.
local inputs={
    {'EURY_CONTAINERS','shared','BetterContainers/Helpers',NativeBCHelpersSource},
    {'EURY_CONTAINERS','client','BetterContainers/Proximity',NativeBCProximitySource},
    {'EURY_CONTAINERS','client','BetterContainers/Proximity/Proximity_ISInventoryTransferAction',NativeBCTransferSource},
    {'EURY_CONTAINERS','client','BetterContainers/Nested',NativeBCNestedSource},
    {'SaucedCarts','shared','SaucedCarts/Core',CartBindingCoreSource},
    {'SaucedCarts','shared','SaucedCarts/CartData',CartBindingDataSource},
    {'SaucedCarts','shared','SaucedCarts/Network',CartBindingNetworkSource},
    {'SaucedCarts','shared','SaucedCarts/TimedActions/ISCartTransferAction',CartBindingActionSource},
    {'SaucedCarts','shared','SaucedCarts/CartTransferInterceptor',CartBindingInterceptorSource},
    {'SaucedCarts','client','SaucedCarts/Restrictions/TransferRestrictions',CartBindingRestrictionsSource},
    {'SaucedCarts','client','SaucedCarts/CartState/VisualUpdateQueue',CartBindingVisualSource},
}
local sources={}
local function missing()
    if TestCoverage then TestCoverage('selected-loan','skipped','Pass --game and a lock with Better Containers, CleanUI and SaucedCarts.')end
end
if not NativeActionRoot or not CleanUIInventoryPaneSource or not NativeCleanUIInventoryContextSource then return missing()end
for _,input in ipairs(inputs)do
    local mod,branch,module,source=unpack(input)
    if type(source)~='string'then return missing()end
    sources[module]={mod=mod,path='media/lua/'..branch..'/'..module..'.lua',source=source:gsub('\r','')}
end

local create=assert(loadfile(ProjectRoot..'/tests/support/borrowing_composition.lua'))()
local function shared(env,loaded)
    assert(not env.ISInventoryTransferAction)
    env.LuaEventManager={AddEvent=function()end}
    env.getTexture=function()end
    env.SandboxVars.SaucedCarts={EnableMod=true}
    env.getPlayer=function()return env.getSpecificPlayer(0)end
    -- Nested declares preferences on load. Do not start the file migration.
    loaded['BetterContainers/_IO/IniWriter']={makeFeature=function()return {}end}
    env.require('SaucedCarts/CartData')
    env.require('SaucedCarts/CartTransferInterceptor')
    assert(not env.SaucedCarts.CartTransferInterceptor.isInstalled())
end

local function run(client)
    local f=create(client,{anchored=true,beforeTransferLoad=shared,externalSources=sources,
        activeMods={EURY_CONTAINERS=true,SaucedCarts=true,CleanUI=true},
        cleanUISelectorSource=CleanUIInventoryPaneSource,cleanUIContextSource=NativeCleanUIInventoryContextSource})
    local e,q=f.env,f.queue
    local t=e.PZSurvivorToolkit
    for _,callback in ipairs(f.events.OnGameStart)do callback()end
    assert(e.SaucedCarts.CartTransferInterceptor.isInstalled())
    local carts=assert(t.ActionQueueCarts)
    assert(t.ActionQueueCompat.isInstalled('EURY_CONTAINERS') and not e.TurnOffFridges)
    assert(carts.status())
    assert(carts.isTransferConstructor(e.ISInventoryTransferAction.new))
    local book=f.book(101)
    e.ISInventoryPaneContextMenu.onLiteratureItems({book},0)
    local approach,pickup,reader,returned=unpack(q.queue)
    assert(#q.queue==4 and t.ActionQueueApproach.isContainer(approach,f.source,f.player))
    local execution=assert(t.ActionQueueExecution)
    assert(not execution.inspect(returned))
    f.start(approach);f.dispatch(approach,'perform')
    f.start(pickup);f.deliver(pickup);f.dispatch(pickup,'perform')
    assert(q.current==reader and q.queue[2]==returned and book.container==f.inventory)
    local debt=assert(t.ActionQueueSettlement.operationState(reader))
    assert(#debt.borrowings==1 and debt.borrowings[1].state=='active')
    local transfer=e.ISInventoryTransferAction
    local expected={
        new='TransferRestrictions.lua',perform='VisualUpdateQueue.lua',
        start='Proximity_ISInventoryTransferAction.lua',stop='Proximity_ISInventoryTransferAction.lua',
        isValid='Nested.lua',transferItem=client and 'CartTransferInterceptor.lua' or 'ISInventoryTransferAction.lua',
    }
    for key,name in pairs(expected)do
        assert(e.getFilenameOfClosure(transfer[key]):match('[^/]+$')==name,'unreviewed transfer callback: '..key)
    end
    f.start(reader)
    local reads,late=0,nil
    -- Model just the no-cart, empty-hand Java reply for this exact shelf.
    -- The public observer must obtain and recheck all Lua leases itself.
    e.toolkitLeafTransferFacts=function(actor,item,src,dst,id,name)
        assert(actor==f.player and item==book and src==f.inventory and dst==f.source)
        assert(item:getID()==id and item:getFullType()==name and item.container==src and src:getItemById(id)==item)
        assert(dst:getParent()==f.world and f.world:getContainerByIndex(0)==dst and not actor:getPrimaryHandItem())
        reads=reads+1
        if late then late()end
        return {schema=2,item=item,id=id,fullType=name,source=src,destination=dst,location=src,
            sourceParentTypes=false,destinationParentTypes={dst:getType()},primaryItemContainerKnown=true}
    end
    local intent={kind='cancel',action=reader,whole=true}
    local function effect()
        local result=t.ActionQueuePolicy.observeActiveEdit(q,intent)
        assert(result.allowed==nil and q.current==reader and q.queue[2]==returned and not returned.action)
        assert(book.container==f.inventory and not q.toolkitCancel)
        for _,node in ipairs(result.nodes or {})do
            if node.kind=='return' then
                assert(node.synthetic and node.item==book and node.source==f.inventory and node.destination==f.source)
                return node.edit
            end
        end
    end
    local function qualified()
        local before=reads
        local edit=assert(effect(),'earned book return effect unavailable')
        assert(reads==before+1 and edit.complete and edit.capacity=='external' and #edit.resources==1)
        local location=edit.resources[1]
        assert(location.domain=='item' and location.key==book:getID() and location.facts.item==book
            and location.facts.location==f.inventory and location.requires[1].field=='location'
            and location.requires[1].equal==f.inventory and location.effects[1].field=='location'
            and location.effects[1].set==f.source)
        local descriptor=assert(execution.inspect(returned))
        assert(execution.capacityDeferred(returned,descriptor))
        return descriptor
    end
    -- Every source must invalidate the effect. Only the matching native and
    -- ordinary-transfer guards also participate in the capacity decision.
    local function changed(owner,key,executionGuard)
        local original=assert(owner[key])
        local calls=0
        local function replacement()calls=calls+1;error('unexpected call to '..key)end
        local descriptor=qualified()
        local before=reads
        late=function()owner[key]=replacement end
        assert(not effect() and reads==before+1 and owner[key]==replacement,'late change survived: '..key)
        late=nil
        assert(not effect() and reads==before+1,'untrusted source reached the Java read: '..key)
        if executionGuard then
            assert(not execution.capacityDeferred(returned,descriptor) and not execution.inspect(returned))
        end
        owner[key]=original
        assert(calls==0,'untrusted callback executed')
    end
    changed(transfer,'new',true)
    changed(transfer,'perform',true)
    changed(transfer,'transferItem',true)
    changed(e.ISTransferAction,'transferItem')
    changed(e.require('BetterContainers/Proximity'),'isLockedForPlayer',true)
    changed(e.SaucedCarts,'isCart',true)
    changed(carts,'transferBinding')
    changed(t.ActionQueueCompat,'transferBinding')
    changed(t.ActionQueuePolicy,'transferBinding')
    changed(t.ActionQueueOperations,'adoptReturnHooks')
    qualified()
    f.dispatch(reader,'perform')
    assert(q.current==returned)
    f.start(returned);f.deliver(returned);f.dispatch(returned,'perform')
    assert(book.container==f.source and #q.queue==0)
end
run(false)
run(true)
if TestCoverage then TestCoverage('selected-loan','passed')end
