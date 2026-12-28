-- Development-only bank. No action executes and no shipped source is changed.
-- Native Kahlua timings are CPU fixture measurements, not live UI/Host latency.
assert(NativeActionRoot and NativeReadText and BenchmarkNanoTime and BenchmarkEmit)
next = nil
local read = NativeReadText
getFilenameOfClosure = NativeFilenameOfClosure
getGameFilesInput = function(path)
    local text = read(NativeActionRoot .. '/' .. path:gsub('^media/lua/', '')):gsub('\r', '')
    local at = 1
    return {close=function()end, readLine=function()
        if at > #text then return end
        local boundary = text:find('\n', at, true) or #text + 1
        local line = text:sub(at, boundary - 1); at = boundary + 1; return line
    end}
end
local f = assert(loadfile(ProjectRoot .. '/tests/support/action_queue_native.lua'))()
f.native('shared/TimedActions/ISTransferAction.lua')
isClient = function()return false end
f.project('ActionQueueOperations'); f.project('ActionQueueDefinitions')
local model = f.project('ActionQueueEditModel')
assert(loadfile(ProjectRoot .. '/tests/test_queue_resource_worklist.lua'))()
local worklist = assert(loadfile(ProjectRoot .. '/tests/support/queue_resource_worklist.lua'))()
local savedRequire = require
require = function(name)
    if name == 'PZSurvivorToolkit/ActionQueueEditModel' then return model end
    return savedRequire(name)
end
local sourcePath = ProjectRoot .. '/PZSurvivorToolkit/42/media/lua/client/PZSurvivorToolkit/ActionQueuePolicy.lua'
local source = read(sourcePath):gsub('\r', '')
local function replaceOnce(text, old, new)
    local first, last = text:find(old, 1, true)
    assert(first and not text:find(old, last + 1, true), 'benchmark source instrumentation anchor changed')
    return text:sub(1, first - 1) .. new .. text:sub(last + 1)
end
-- Explicit in-memory development instrumentation. Both variants use the actual
-- inspector, footprint extraction, final component validation and EditModel.
-- The candidate replaces only the fixed-point connectivity expansion.
_G.QueueResourceBenchmarkWorklist = worklist
local function policyVariant(candidate, counted)
    local definitions=f.project('ActionQueueDefinitions')
    local text = source
    local first = assert(text:find('    -- Capacity validation remains downstream.', 1, true))
    local last = assert(text:find('    local externalCapacity = false', first, true))
    local body=text:sub(first,last-1)
    if candidate then
        body=replaceOnce(body,'    local changed = true',[[
    -- Test each candidate against one original seed at most once. A single
    -- second index probe of the remainder proves a partial star is closed
    -- or hands the full graph to the worklist. Never sweep expanding pairs.
    local eligible,overlap=index~=nil and targetCheckersUnchanged(),false
    local seed,direct,closed,directCount=nil,nil,true,0
    if eligible then
        for member in pairs(component)do
            if seed then closed=false;break end
            seed=member
        end
        for _,member in ipairs(members)do
            if not footprints[member]then eligible=false;break end
            if (not overlap or closed) and not component[member] and mayConnect(index,footprints[member])then
                overlap=true
                if closed and seed then
                    if sharedEditResource(contracts[member],contracts[seed]) or pairConflict(member,seed,context)~=nil then
                        direct=direct or {}
                        direct[member]=true
                        directCount=directCount+1
                    else closed=false end
                else closed=false end
            end
        end
    end
    if eligible and overlap and closed and directCount+1<#members then
        local neighbors
        for _, member in ipairs(members)do
            if member~=seed and not direct[member]then
                if not neighbors then
                    neighbors={items={},owners={},edits={}}
                    for peer in pairs(direct)do addConnectivity(neighbors,footprints[peer])end
                end
                if mayConnect(neighbors,footprints[member])then closed=false;break end
            end
        end
    end
    if overlap and not targetCheckersUnchanged()then eligible=false end
    if eligible and overlap and closed then
        for member in pairs(direct)do component[member]=true end
    elseif eligible and overlap then
        local collected=QueueResourceBenchmarkWorklist.collect(members,footprints,component)
        Policy.benchmarkCounters=collected.counters
        if collected.status=='complete'then component=collected.component
        else eligible=false end
    end
    -- Incomplete, custom or over-budget inputs keep the original policy.
    local changed=not eligible]])
    end
    if counted then
        local function count(anchor,field)
            body=replaceOnce(body,anchor,anchor..' Policy.'..field..'=Policy.'..field..'+1;')
        end
        count('for _, member in ipairs(members) do footprints[member] = connectivityFootprint(member, context) or false','footprintVisits')
        count('for _, member in ipairs(members) do\n','sweepVisits')
        count('for related in pairs(component) do','pairVisits')
        if candidate then
            count('for _,member in ipairs(members)do\n','eligibilityVisits')
            count('if closed and seed then','pairVisits')
            count('for peer in pairs(direct)do','neighborAdds')
            count('for _, member in ipairs(members)do\n','boundaryVisits')
            count('for member in pairs(direct)do component[member]=true','promotionVisits')
        end
        text=replaceOnce(text,'local function mayConnect(index, footprint)',
            'local function mayConnect(index, footprint) Policy.indexProbes=Policy.indexProbes+1;')
        first = assert(text:find('    -- Capacity validation remains downstream.', 1, true))
        last = assert(text:find('    local externalCapacity = false', first, true))
    end
    text=text:sub(1,first-1)..body..text:sub(last)
    text = replaceOnce(text, '\nreturn Policy', '\nPolicy.benchmarkComponent = editComponent\nreturn Policy')
    return assert(loadstring(text, '@' .. sourcePath))(),definitions
end
local baseline,baselineDefinitions=policyVariant(false)
local candidate,candidateDefinitions=policyVariant(true)
local countedBase,countedBaseDefinitions=policyVariant(false,true)
local countedCandidate,countedCandidateDefinitions=policyVariant(true,true)
require = savedRequire
local toolkit = PZSurvivorToolkit
local pairChecks, inspections = 0, 0
local world = {sharesTarget=function()pairChecks=pairChecks+1 end}
local generators = {sharesTarget=function()pairChecks=pairChecks+1 end}
toolkit.ActionQueueWorld, toolkit.ActionQueueGenerators = world, generators
toolkit.ActionQueueCraft = {supports=function()return false end,collectItems=function()end,repairInputs=function()end}
for _, policy in ipairs({baseline,candidate,countedBase,countedCandidate}) do
    policy.registerTargetChecker('world',world,world.sharesTarget)
    policy.registerTargetChecker('generators',generators,generators.sharesTarget)
end
local class = ISBaseTimedAction:derive('QueueResourceBenchmarkFixture')
for _,definitions in ipairs({baselineDefinitions,candidateDefinitions,countedBaseDefinitions,countedCandidateDefinitions})do
definitions.registerBehavior('fixture.queue-resource-benchmark', {
    types={'QueueResourceBenchmarkFixture'},matches=function(action)return getmetatable(action)==class end,
    inspect=function(action)inspections=inspections+1;return action.fixtureContract end})
end
local function action(id, owner)
    local value = f.action(class,{item=f.item('Base.Nails')})
    value.item.id = id
    value.fixtureContract = {items={[id]=true},itemTypes={['Base.Nails']=true},targets={},
        containerOwners=owner and {[owner]=true} or {}, knownInputs=true,cancelWaiting=true,
        edit={version=1,complete=true,capacity='unchanged',resources={
            {domain='item',key=id,facts={ready=false},requires={},effects={{field='ready',set=true}}}}}}
    return value
end
local function scene(kind, count)
    local members = {}
    for i=1,count do members[i]=action(i,kind=='shared-owner' and -1 or nil) end
    if kind=='reverse' then
        for i=1,count-1 do
            local left=members[i].fixtureContract.edit.resources
            left[#left+1]={domain='link',key=i,facts={ready=false},requires={},effects={}}
            local resources=members[i+1].fixtureContract.edit.resources
            resources[#resources+1]={domain='link',key=i,facts={ready=false},requires={},effects={}}
        end
    elseif kind=='owner-mutation' or kind=='partial-star' or kind=='bridged-star' then
        members[count].fixtureContract.items[-1]=true
        local last=kind=='owner-mutation'and count-1 or math.floor(count/2)
        for i=1,last do members[i].fixtureContract.containerOwners[-1]=true end
        if kind=='bridged-star' then
            members[last+1].fixtureContract.containerOwners[last]=true
        end
    elseif kind=='complex' then
        -- A spatial target invalidates the plain-footprint path.
        members[1].fixtureContract.targets[{}]=true
    elseif kind=='unknown' then members[math.max(1,math.floor(count/2))].fixtureContract.knownInputs=false
    end
    local queue=f.queue(); queue.queue=members;queue.current=nil
    return queue,members
end
local function collect(policy,queue,members)
    policy.benchmarkCounters=nil
    return policy.benchmarkComponent(queue,members,{[members[#members]]=true},{contracts={},items={}})
end
local function same(a,b,members)
    assert(a.status==b.status and a.reason==b.reason and a.blocker==b.blocker,'component verdict changed')
    if a.status=='allowed' then
        for _,member in ipairs(members)do
            assert(not not a.component[member]==not not b.component[member],'component membership changed')
        end
        assert(a.externalCapacity==b.externalCapacity)
    end
end
local function quantile(sorted,p)return sorted[math.max(1,math.ceil(#sorted*p))]end
local measurements=0
local function measure(label,callback,stress,prepare,verify)
    local samples=stress and math.min(BenchmarkSamples,3) or BenchmarkSamples
    local warmup=stress and math.min(BenchmarkWarmup,1) or BenchmarkWarmup
    for _=1,warmup do
        if prepare then prepare()end
        callback()
        if verify then verify()end
    end
    local times,bytes={},{}
    for i=1,samples do
        if prepare then prepare()end
        local memoryBefore=BenchmarkAllocatedBytes()
        local before=BenchmarkNanoTime()
        callback()
        local after=BenchmarkNanoTime()
        local memoryAfter=BenchmarkAllocatedBytes()
        if verify then verify()end
        times[i]=(after-before)/1000000
        if memoryBefore and memoryAfter then bytes[i]=memoryAfter-memoryBefore end
    end
    table.sort(times);table.sort(bytes)
    BenchmarkEmit(label..'/samples',samples)
    BenchmarkEmit(label..'/p50_ms',quantile(times,.5))
    BenchmarkEmit(label..'/p95_ms',quantile(times,.95))
    BenchmarkEmit(label..'/p99_ms',quantile(times,.99))
    BenchmarkEmit(label..'/max_ms',times[#times])
    if #bytes>0 then BenchmarkEmit(label..'/p50_alloc_bytes',quantile(bytes,.5))end
    measurements=measurements+1
end
local sections={}
for section in (BenchmarkSections or 'component,edit,model,weights'):gmatch('[^,]+')do sections[section]=true end
local maxSteps=BenchmarkMaxSteps or 1000
BenchmarkEmit('scope','Native Kahlua CPU fixtures; no live UI, gameplay, MP, network or weaker-client performance qualification')
BenchmarkEmit('candidate','Test-only seed overlap check and worklist for complete footprints. Original fallback for missing facts. Weight requests use leaf-first order with and without a guarded snapshot.')
BenchmarkEmit('decision_scope','edit/ times policy evaluation. commit/ includes the public command, rechecks and queue mutation. CPU measurements do not impose a latency threshold.')
BenchmarkEmit('counter_scope','Separate untimed variants count footprint visits, seed eligibility, index probes, original sweeps and pair visits. Worklist counters cover its own traversal. Target callbacks count only world/generator hooks.')
BenchmarkEmit('parity_scope','Only reviewed ordinary fixture footprints are compared; complex/custom production footprints remain unsupported in this test-only candidate.')
if sections.component then
for _,count in ipairs({10,50,200,1000}) do
    if count<=maxSteps then
    for _,kind in ipairs({'independent','shared-owner','reverse','owner-mutation','partial-star','bridged-star','complex','unknown'}) do
        local queue,members=scene(kind,count)
        local expected=collect(baseline,queue,members)
        same(expected,collect(candidate,queue,members),members)
        for index,policy in ipairs({baseline,candidate}) do
            pairChecks,inspections=0,0
            local counted=index==1 and countedBase or countedCandidate
            local fields={'footprintVisits','eligibilityVisits','indexProbes','sweepVisits','pairVisits','promotionVisits',
                          'boundaryVisits','neighborAdds'}
            for _,field in ipairs(fields)do counted[field]=0 end
            same(expected,collect(counted,queue,members),members)
            local label='component/'..kind..'/n'..count..'/'..(index==1 and 'baseline' or 'candidate')
            BenchmarkEmit(label..'/legacy_target_callbacks',pairChecks)
            BenchmarkEmit(label..'/inspections',inspections)
            for _,field in ipairs(fields)do BenchmarkEmit(label..'/'..field,counted[field])end
            if index==2 then
                BenchmarkEmit(label..'/worklist_used',counted.benchmarkCounters~=nil)
                assert((counted.benchmarkCounters~=nil)==(kind=='reverse'or kind=='bridged-star'),'seed overlap eligibility differs')
                if kind=='complex' then
                    assert(counted.sweepVisits>=count,'complex input bypassed the ordinary policy')
                else
                    assert(counted.pairVisits<count and counted.sweepVisits==0 and counted.indexProbes<=2*count,
                           'unexpected initial pair sweep')
                    local promoted=kind=='owner-mutation'and count-1 or kind=='partial-star'and math.floor(count/2)or 0
                    assert(counted.promotionVisits==promoted,'unproven direct promotion')
                end
            end
            if index==2 and counted.benchmarkCounters then
                for _,key in ipairs({'work','references','incidenceVisits','bucketVisits'}) do
                    BenchmarkEmit(label..'/'..key,counted.benchmarkCounters[key] or 0)
                end
            end
            measure(label,function()collect(policy,queue,members)end,count>200)
        end
    end
    end
end
end
-- Public Policy edit paths retain source/native stop checks and full projections.
if sections.edit then
for _,count in ipairs({10,50,200}) do
    if count<=maxSteps then
    for _,kind in ipairs({'independent','reverse'}) do
        local queue,members=scene(kind,count)
        local head=f.action(ISReadABook,{item=f.item('Base.BookFirstAid1')})
        table.insert(members,1,head);queue.current=head
        local target=members[2]
        for index,policy in ipairs({baseline,candidate})do
            local label='edit/'..kind..'/n'..count..'/'..(index==1 and 'baseline' or 'candidate')
            local result=policy.evaluateMove(queue,members[#members],target,false)
            local other=(index==1 and candidate or baseline).evaluateMove(queue,members[#members],target,false)
            for _,key in ipairs({'allowed','reason','blocker','resource','to','first','last'})do
                assert(rawequal(result[key],other[key]),'public edit result changed: '..key)
            end
            BenchmarkEmit(label..'/allowed',tostring(result.allowed))
            BenchmarkEmit(label..'/reason',result.reason or 'none')
            measure(label,function()policy.evaluateMove(queue,members[#members],target,false)end,false)
        end
    end
    end
end
end
-- Exercise the actual pure evaluator separately. A steady snapshot is not
-- native transaction admission and no projected effect mutates the game.
if sections.model then
for _,count in ipairs({10,50,200,1000}) do
    if count<=maxSteps then
    local entries={}
    for i=1,count do entries[i]=action(i).fixtureContract.edit;entries[i]={action=i,edit=entries[i]}end
    assert(model.evaluate(entries).status=='allowed')
    measure('model/n'..count,function()model.evaluate(entries)end,count>200)
    end
end
end
-- Production weight comparisons: plain exact native and factory-sensitive Food,
-- unique nested endpoint requests, not an inflated
-- repeated-call comparison. Java endpoint getters are explicit doubles here;
-- timings isolate Lua traversal and underestimate native getter/bridge cost.
local reads,enumerations=0,0
instanceof=function(value,kind)return type(value)=='table' and (value.class==kind or kind=='InventoryItem' and
    (value.class=='InventoryContainer' or value.class=='Food'))end
getClassSimpleName=function(value)return value.nativeName or value.class end
ItemTag={LIGHT_WHEN_ATTACHED='light'}
local function impure()error('benchmark must not invoke a factory/impure weight getter')end
InventoryItemFactory={CreateItem=impure}
local function list(items)
    return {size=function()return #items end,get=function(_,i)reads=reads+1;return items[i+1]end}
end
local function plain(weight)
    return {class='InventoryItem',nativeName='ComboItem',raw=weight,
        getUnequippedWeight=function(self)return self.raw end,getEquippedWeight=function(self)return self.raw*.3 end,
        getAttachedSlot=function()return -1 end,isFakeEquipped=function()return false end,
        getActualWeightUnmodded=function(self)return self.raw end,getFluidContainer=function()end,
        getWorldItem=function()end,getAmmoType=function()end,getContainer=function(self)return self.container end}
end
local function box(owner)
    return {class='ItemContainer',owner=owner,items={},getContainingItem=function(self)return self.owner end,
        getParent=function(self)return self.parent end,getAcceptItemFunction=function()end,getOnlyAcceptCategory=function()end,
        getItems=function(self)enumerations=enumerations+1;return list(self.items)end,
        getCapacityWeight=function()return 0 end}
end
local function put(item,container)item.container=container;container.items[#container.items+1]=item;return item end
local function weightedScene(count,depth,worn,profile)
    local actor={class='IsoPlayer'};local root=box();root.parent=actor
    actor.getInventory=function()return root end;actor.isEquipped=function(_,item)return item.equipped==true end
    local containers={root};local current=root
    put(plain(1),root) -- existing real-weight witness, no factory
    for i=1,depth do
        local bag=plain(2);bag.class='InventoryContainer';bag.inventory=box(bag);bag.equipped=worn and i==1
        bag.getInventory=function(self)return self.inventory end;bag.getWeightReduction=function()return 80 end
        bag.getUnequippedWeight=impure;bag.getEquippedWeight=impure
        put(bag,current);current=bag.inventory;containers[#containers+1]=current
    end
    for _=1,count do put(plain(.1),current)end
    local food=plain(.5);food.class='Food';food.haveExtraItems=function()return true end
    food.getExtraItems=function()return list({'Base.BenchmarkIngredient'})end
    food.getHungChange=function()return -.06 end;food.getBaseHunger=function()return -.06 end
    food.getReplaceOnUse=function()end;food.getReplaceOnUseFullType=function()end
    food.getUnequippedWeight=impure;food.getEquippedWeight=impure
    if profile=='affected'then put(food,current)end
    if profile=='plain'then
        -- Pinned exact native getter results, not another weight implementation.
        -- Their Java recursion/bridge costs are outside this CPU fixture.
        for _,container in ipairs(containers)do
            container.getCapacityWeight=function()return 7.125 end
            for _,item in ipairs(container.items)do
                if item.class=='InventoryContainer'then
                    item.getUnequippedWeight=function()return 9.25 end
                    item.getEquippedWeight=function()return 3.125 end
                    item.getHotbarEquippedWeight=function()return 4.5 end
                end
            end
        end
    end
    local ingredient={getItemType=function()return 'base:food'end,getHungerChange=function()return -12 end,
        getActualWeight=function()return .2 end,getLuaCreate=function()end,getItemConfig=function()end,
        getItemConfigKey=function()end,hasComponents=function()return false end,getReplaceOnUse=function()end}
    ScriptManager={instance={getItem=function(_,kind)if kind=='Base.BenchmarkIngredient'then return ingredient end end}}
    return actor,containers
end
local weights=assert(loadfile(ProjectRoot..'/PZSurvivorToolkit/42/media/lua/client/PZSurvivorToolkit/ActionQueueWeights.lua'))()
if sections.weights then
assert(loadfile(ProjectRoot..'/tests/test_queue_weight_snapshot.lua'))()
assert(TestQueueWeightSnapshotPassed)
local snapshot=assert(loadfile(ProjectRoot..'/tests/support/queue_weight_snapshot.lua'))()
for _,profile in ipairs({'plain','affected'})do
for _,count in ipairs({100,1000,10000})do
    for _,depth in ipairs({0,1,4,8})do
        for _,worn in ipairs({false,true})do
            local actor,roots=weightedScene(count,depth,worn,profile)
            local containers={}
            for i=#roots,1,-1 do containers[#containers+1]=roots[i] end
            local expected={}
            for _,container in ipairs(containers)do
                local upper,lower=weights.capacity(container,actor)
                assert(type(upper)=='number' and upper>=0,'weight baseline unsupported')
                expected[container]={upper=upper,lower=lower}
            end
            local function capture()
                for _,container in ipairs(containers)do weights.capacity(container,actor)end
            end
            local request={containers=containers}
            local function captureSnapshot()
                local result=snapshot.capture(actor,request)
                assert(result.status=='complete','weight batch unsupported: '..tostring(result.reason))
                return result
            end
            local captured=captureSnapshot()
            for _,container in ipairs(containers)do
                assert(captured.containers[container].upper==expected[container].upper
                    and captured.containers[container].lower==expected[container].lower,'snapshot bounds changed')
            end
            local function guarded()
                local upper,lower=weights.capacity(containers[1],actor)
                local pending=snapshot.remainingAncestors(actor,containers,upper,lower)
                if pending then return snapshot.capture(actor,pending) end
                for i=2,#containers do weights.capacity(containers[i],actor)end
            end
            local remaining=guarded()
            assert((remaining~=nil)==(profile=='affected' and depth>=2),'ancestor route eligibility changed')
            if remaining then
                assert(remaining.status=='complete' and not remaining.containers[containers[1]])
                for i=2,#containers do
                    local c=containers[i]
                    assert(remaining.containers[c].upper==expected[c].upper
                        and remaining.containers[c].lower==expected[c].lower,'routed ancestor bounds changed')
                end
            end
            local labels={'weight-baseline/','weight-snapshot/','weight-guarded/'}
            for index,callback in ipairs({capture,captureSnapshot,guarded})do
                reads,enumerations=0,0;local result=callback()
                local label=labels[index]..profile..'/items'..count..'/depth'..depth..'/'..(worn and 'worn' or 'nested')
                BenchmarkEmit(label..'/item_reads',reads);BenchmarkEmit(label..'/container_enumerations',enumerations)
                if index==3 then BenchmarkEmit(label..'/snapshot_used',result~=nil)end
                if result then
                    for _,key in ipairs({'nodes','edges','itemReads','containerReads','contentsHits','itemWeightHits'})do
                        BenchmarkEmit(label..'/'..key,result.counters[key])
                    end
                end
                measure(label,callback,count>1000)
            end
        end
    end
end
end
-- Compare the qualified hand-release query with the existing native-exact
-- path on the same flat root. These binary fractions sum exactly in binary32
-- at the selected sizes: the held item's 5 -> 1.5 discount is exactly 3.5.
-- The pinned native aggregate has no Java recursion/bridge cost in this CPU
-- fixture; emit the differing getter work rather than treating it as free.
for _,count in ipairs({100,1000,10000})do
    local actor={class='IsoPlayer'}
    local root=box();root.parent=actor
    actor.getInventory=function()return root end
    actor.isEquipped=function(_,item)return item.equipped==true end
    local nativeCalls,termCalls=0,0
    local function tracked(value)
        local item=plain(value)
        local full,equipped=item.getUnequippedWeight,item.getEquippedWeight
        item.getUnequippedWeight=function(self)termCalls=termCalls+1;return full(self)end
        item.getEquippedWeight=function(self)termCalls=termCalls+1;return equipped(self)end
        return item
    end
    local held=put(tracked(5),root);held.equipped=true
    for _=1,count do put(tracked(.125),root)end
    local current=1.5+count*.125
    root.getCapacityWeight=function()nativeCalls=nativeCalls+1;return current end
    for _,qualified in ipairs({false,true})do
        local delta=qualified and 3.5 or nil
        local function capture()return weights.capacity(root,actor,delta)end
        reads,enumerations,nativeCalls,termCalls=0,0,0,0
        local upper,lower=capture()
        if qualified then
            assert(type(upper)=='number'and upper>=current+3.5 and lower==0,'qualified hand-release bound unsupported')
            assert(nativeCalls==0 and termCalls==count+1,'qualified query duplicated native aggregate/term reads')
        else
            assert(upper==current and lower==current and nativeCalls==1 and termCalls==0,'native-exact baseline changed')
        end
        assert(enumerations==1 and reads==count+1,'hand-release query added a root traversal')
        local label='weight-hand-release/'..(qualified and 'qualified'or 'native-exact')..'/items'..(count+1)
        BenchmarkEmit(label..'/item_reads',reads)
        BenchmarkEmit(label..'/container_enumerations',enumerations)
        BenchmarkEmit(label..'/native_aggregate_calls',nativeCalls)
        BenchmarkEmit(label..'/mode_weight_reads',termCalls)
        measure(label,capture,count>1000)
    end
end
-- Getter recursion below is deliberately a Lua double of the native loops,
-- not a measurement of their JVM implementation. Distinguish calls crossing
-- the simulated bridge from work inside a getter so repeated owner reads are
-- visible even though each explicit container walk occurs only once.
for _,count in ipairs({100,1000,10000})do
    for _,depth in ipairs({1,4,8})do
        local actor={class='IsoPlayer'}
        local root=box();root.parent=actor
        actor.getInventory=function()return root end
        actor.isEquipped=function(_,item)return item.equipped==true end
        local nativeDepth,aggregateCalls,bridgeCalls,internalCalls,visits,rawReads=0,0,0,0,0,0
        local function weightCall()
            if nativeDepth==0 then bridgeCalls=bridgeCalls+1 else internalCalls=internalCalls+1 end
        end
        local function contents(container)
            local total=0
            for _,item in ipairs(container.items)do visits=visits+1;total=total+item:getUnequippedWeight()end
            return total
        end
        local function node(value)
            local item=plain(value)
            item.getUnequippedWeight=function(self)weightCall();return self.raw end
            item.getEquippedWeight=function(self)weightCall();return self.raw*.3 end
            item.getActualWeightUnmodded=function(self)rawReads=rawReads+1;return self.raw end
            return item
        end
        local held=put(node(5),root);held.equipped=true
        local container=root
        for index=1,depth do
            local bag=node(5);bag.class='InventoryContainer';bag.nativeName='InventoryContainer'
            bag.inventory=box(bag);bag.equipped=index==1
            bag.getInventory=function(self)return self.inventory end
            bag.getWeightReduction=function()return 75 end
            bag.getUnequippedWeight=function(self)
                weightCall();nativeDepth=nativeDepth+1
                local total=self.raw+contents(self.inventory)
                nativeDepth=nativeDepth-1;return total
            end
            bag.getEquippedWeight=function(self)
                weightCall();nativeDepth=nativeDepth+1
                local total=self.raw*.3+contents(self.inventory)*.25
                nativeDepth=nativeDepth-1;return total
            end
            put(bag,container);container=bag.inventory
        end
        for _=1,count do put(node(.125),container)end
        root.getCapacityWeight=function()
            aggregateCalls=aggregateCalls+1;nativeDepth=nativeDepth+1
            local total=0
            for _,item in ipairs(root.items)do
                visits=visits+1
                total=total+(actor:isEquipped(item)and item:getEquippedWeight()or item:getUnequippedWeight())
            end
            nativeDepth=nativeDepth-1;return total
        end
        local current=root:getCapacityWeight()
        for _,qualified in ipairs({false,true})do
            local delta=qualified and 3.5 or nil
            local function capture()return weights.capacity(root,actor,delta)end
            reads,enumerations=0,0
            aggregateCalls,bridgeCalls,internalCalls,visits,rawReads=0,0,0,0,0
            local upper,lower=capture()
            assert(nativeDepth==0,'simulated getter scope escaped')
            if qualified then
                assert(type(upper)=='number'and upper>=current+3.5 and lower==0 and aggregateCalls==0,'nested hand-release bound unsupported')
            else
                assert(upper==current and lower==current and aggregateCalls==1,'nested native-exact baseline changed')
            end
            assert(enumerations==depth+1 and reads==count+depth+1,'nested hand query added an explicit container traversal')
            local label='weight-hand-release/nested/'..(qualified and 'qualified'or 'native-exact')..'/leaf-items'..count..'/depth'..depth
            for key,value in pairs({item_reads=reads,container_enumerations=enumerations,native_aggregate_calls=aggregateCalls,
                mode_weight_reads=bridgeCalls,simulated_internal_weight_reads=internalCalls,
                simulated_internal_item_visits=visits,base_weight_reads=rawReads})do BenchmarkEmit(label..'/'..key,value)end
            measure(label,capture,count>1000)
        end
    end
end
end
-- Reread the production policy so neither instrumented variant can answer
-- these commands. Model items have distinct IDs. No native action executes.
if sections.edit then
    local fixture=assert(loadfile(ProjectRoot..'/tests/support/action_queue_native.lua'))()
    fixture.native('shared/TimedActions/ISTransferAction.lua')
    fixture.native('shared/RadioCom/ISRadioAction.lua')
    isClient=function()return false end
    isServer=function()return false end
    fixture.useEditAdapters()
    fixture.project('ActionQueueOperations')
    fixture.project('ActionQueueDefinitions')
    fixture.project('ActionQueuePolicy')
    fixture.project('ActionQueueLabels')
    local Queue=fixture.project('ActionQueue')
    BenchmarkEmit('commit_scope','Public move across one neighbor and cancellation. n pending book actions, w actions per edited group. Fresh setup and result checks excluded.')
    local function book(kind)
        return fixture.action(ISReadABook,{item=fixture.item(kind)})
    end
    local function command(name,count,width)
        local queue,list,head,token,expected,first,nextRow,ok,reason
        local function prepare()
            head=book('Base.BookCarpentry1')
            queue=fixture.queue(head)
            list,token,expected=queue.queue,{},{head}
            for i=1,count do
                local row=book('Base.BookFirstAid1')
                list[i+1]=row
                if i<=width then row.toolkitQueueOperation=token end
            end
            first,nextRow=list[2],list[width+2]
            expected[2]=nextRow
            if name=='move' then
                for i=2,width+1 do expected[#expected+1]=list[i]end
            end
            for i=width+3,#list do expected[#expected+1]=list[i]end
        end
        local function run()
            if name=='move' then ok,reason=Queue.move(queue,first,nextRow,true)
            else ok,reason=Queue.cancelOperation(queue,first)end
        end
        local function verify()
            assert(ok,'pending '..name..' was rejected: '..tostring(reason))
            assert(queue.queue==list and queue.current==head and #list==#expected,'changed queue or active head')
            assert((token.toolkitCancelled==true)==(name=='cancel'),'wrong cancellation state')
            for i,member in ipairs(expected)do
                assert(list[i]==member and not member.toolkitQueueOperation.toolkitCancelled,'wrong surviving action')
            end
        end
        measure('commit/'..name..'/n'..count..'/w'..width,run,false,prepare,verify)
    end
    for _,count in ipairs({10,50,200})do
        if count<=maxSteps then
            for _,width in ipairs({1,6})do
                command('move',count,width)
                command('cancel',count,width)
            end
        end
    end
end
assert(measurements>0,'no benchmark cases selected')
BenchmarkEmit('measurements',measurements)
BenchmarkEmit('gate','incomplete: test-only snapshot and worklist CPU comparisons do not qualify live idle/hover/drag/priority, retention, selected-pack Host contention or runtime permissions')
QueueResourceBenchmarkPassed=true
