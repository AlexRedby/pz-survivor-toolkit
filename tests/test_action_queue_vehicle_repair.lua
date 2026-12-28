-- Exercise installed producer/action Lua with explicit Java inventory and part doubles.
-- The fixed repair roll below exposes which references are paid and published.
local function coverage(name, result, detail)
    if TestCoverage then TestCoverage(name, result, detail) end
end

local function read(path)
    if NativeReadText then return NativeReadText(path):gsub('\r','') end
    local file = assert(io.open(path))
    local value = file:read('*a')
    file:close()
    return value:gsub('\r','')
end

local function list(values)
    local result = {class='List'}
    function result:size() return #values end
    function result:get(index) return values[index+1] end
    function result:isEmpty() return #values==0 end
    function result:contains(needle)
        for _,value in ipairs(values) do if value==needle then return true end end
        return false
    end
    function result:add(value) values[#values+1]=value end
    return result
end

local function fixer(name, units)
    return {getFixerName=function()return name end,getNumberOfUse=function()return units end}
end

local function fixture(clean, replacedBeforeClick)
    local f = assert(loadfile(ProjectRoot..'/tests/support/action_queue_native.lua'))()
    assert(loadfile(ProjectRoot..'/tests/support/action_queue_source.lua'))()
    local name='Vehicles/TimedActions/ISFixVehiclePartAction.lua'
    f.native('shared/TimedActions/ISFixAction.lua')
    f.native('shared/TimedActions/ISCraftAction.lua')
    f.native('shared/Entity/TimedActions/ISHandcraftAction.lua')
    f.native('shared/RadioCom/ISRadioAction.lua')
    f.native('shared/TimedActions/ISEquipWeaponAction.lua')
    if clean then
        assert(loadstring(CleanUIRepairHelperSource,'@CleanUI/media/lua/shared/CleanUI/CleanUI_FixingHelper.lua'))()
        assert(loadstring(CleanUIVehicleRepairActionSource,'@CleanUI/media/lua/shared/'..name))()
    else
        f.native('shared/'..name)
    end
    local menuPath='client/ISUI/ISInventoryPaneContextMenu.lua'
    local menu = clean and CleanUIRepairContextSource or read(NativeActionRoot..'/'..menuPath)
    local start = assert(menu:find('ISInventoryPaneContextMenu.onFix = function',1,true))
    local last = assert(menu:find('ISInventoryPaneContextMenu.onDyeHair = function',start,true))
    assert(loadstring(menu:sub(start,last-1),'@'..(clean and 'CleanUI/' or '')..'media/lua/'..menuPath))()
    local selected, events, body, approach
    local actor=f.player
    actor.class='IsoPlayer'
    actor.getVehicle=function()end
    actor.isMechanicsCheat=function()return false end
    local root={class='ItemContainer',items={}}
    actor.inventory=root
    function root:contains(name)
        for _,item in ipairs(self.items) do if item:getFullType()==name then return true end end
        return false
    end
    local function item(kind,id,condition)
        return {class='InventoryItem',id=id,condition=condition,uses=1,
            getID=function(self)return self.id end,getFullType=function()return kind end,
            getName=function()return kind end,getCondition=function(self)return self.condition end,
            getContainer=function(self)return self.container end,setJobDelta=function()end}
    end
    local original=item('Base.EngineDoor1',4001,10)
    local fitted=item('Base.EngineDoor1',4002,80)
    local first=item('Base.SheetMetal',4003)
    local second=item('Base.SheetMetal',4004)
    local torch=item('Base.BlowTorch',4005);torch.uses=5
    first.container,second.container,torch.container=root,root,root
    root.items={first,torch}
    local vehicle={class='BaseVehicle'}
    local part={class='VehiclePart',installed=original,condition=original.condition}
    function part:getInventoryItem() return self.installed end
    function part:getVehicle() return vehicle end
    function part:getId() return 'EngineDoor' end
    function part:getTable(name) assert(name=='install');return {area='Engine'} end
    function part:getArea() return 'Other' end
    function part:setCondition(value) self.condition=value;self.installed.condition=value end
    function part:getMechanicSkillInstaller() return 2 end
    function part:isContainer() return false end
    function part:doInventoryItemStats(value, skill) assert(skill==2);self.statsFrom=value end
    function vehicle:updatePartStats() events[#events+1]='parts' end
    function vehicle:updateBulletStats() events[#events+1]='bullet' end
    function vehicle:transmitPartItem(value) assert(value==part);events[#events+1]='transmit' end
    function vehicle:getPartById(id) if id=='EngineDoor' then return part end end

    local sheetUse,torchUse=fixer('Base.SheetMetal',1),fixer('Base.BlowTorch',2)
    local fixing={getFixers=function()return list({sheetUse})end,getGlobalItem=function()return torchUse end,
        getRequiredItem=function()return list({'Base.EngineDoor1'})end,
        getRequiredItems=function()return list({first,torch})end}
    ArrayList={new=function()return list({})end}
    ScriptManager={instance={getAllFixing=function()return list({fixing})end}}
    FixingManager={getFixes=function(value)
        assert(value:getFullType()=='Base.EngineDoor1')
        return list({fixing})
    end,fixItem=function(value,who,recipe,material)
        assert(who==actor and recipe==fixing and material==sheetUse)
        events[#events+1]='fix'
        local function debit(input)
            for _,resource in ipairs(root.items) do
                if resource:getFullType()==input:getFixerName() then
                    resource.uses=resource.uses-input:getNumberOfUse()
                    break
                end
            end
        end
        value.condition=value.condition+20
        debit(material);debit(recipe:getGlobalItem())
    end}

    ISVehicleMechanics={cheat=false}
    ISPathFindAction={pathToVehicleArea=function(_,who,car,area)
        assert(who==actor and car==vehicle and area=='Engine')
        return {Type='ISPathFindAction'}
    end}
    ISInventoryPaneContextMenu.transferIfNeeded=function(who,items)
        assert(who==actor and not selected)
        selected=items
    end
    local nativeAdd=ISTimedActionQueue.add
    ISTimedActionQueue.add=function(action)
        if action.Type=='ISPathFindAction' then assert(not approach and not body);approach=action
        else assert(approach and not body);body=action end
    end
    -- The stock Mechanics menu passes the installed item plus the exact part.
    if replacedBeforeClick then part.installed,part.condition=fitted,fitted.condition end
    ISInventoryPaneContextMenu.onFix(original,0,0,0,part)
    ISTimedActionQueue.add=nativeAdd
    assert(selected:size()==2 and selected:get(0)==first and selected:get(1)==torch)
    assert(body.item==(replacedBeforeClick and fitted or original) and body.vehiclePart==part and body.vehicle==vehicle
        and body.fixing==fixing and body.fixer==sheetUse and body.fixingNum==0 and body.fixerNum==0)
    body.toolkitQueueOperation={}
    f.project('ActionQueueDefinitions')
    f.project('ActionQueueOperations')
    local craft=f.project('ActionQueueCraft')
    local policy=f.project('ActionQueuePolicy')
    f.project('ActionQueueLabels')
    local queueAPI=f.project('ActionQueue')
    local head=f.action(ISReadABook,{item=f.item('Base.BookMechanic1')})
    local tail=f.action(ISReadABook,{item=f.item('Base.BookMechanic2')})
    local q=f.queue(head,tail,body)
    local function inputs()
        local result = assert(craft.repairInputs(body))
        assert(result['Base.SheetMetal'] and result['Base.BlowTorch'])
        local contract = assert(policy.inspect(body))
        assert(contract.targets[part] and contract.knownInputs==false and contract.unknownOutputs==true)
        assert(contract.dynamicInputs['Base.SheetMetal'] and contract.dynamicInputs['Base.BlowTorch'])
    end
    local function execute()
        events={}
        assert(body:isValid() and body:complete())
        assert(table.concat(events,',')=='fix,parts,bullet,transmit')
    end
    inputs()
    assert(queueAPI.move(q,body,tail) and q.queue[2]==body and q.queue[3]==tail,'independent read crossing changed')
    assert(policy.evaluateCancel(q,body,true).allowed,'an untouched standalone repair remains cancellable')
    return {inputs=inputs,execute=execute,q=q,body=body,tail=tail,part=part,root=root,craft=craft,
        original=original,fitted=fitted,first=first,second=second,torch=torch,policy=policy,queueAPI=queueAPI}
end

if not NativeActionRoot then
    coverage('native-repair-part','skipped','Pass --game for native vehicle repair source.')
else
    for _,clean in ipairs({false,true}) do
        if not clean or CleanUIRepairContextSource and CleanUIVehicleRepairActionSource and CleanUIRepairHelperSource then
            local normal=fixture(clean)
            normal.execute()
            assert(normal.part.installed==normal.original and normal.part.condition==30
                and normal.part.statsFrom==normal.original and normal.first.uses==0 and normal.torch.uses==3)

            -- The menu can outlive the installed item it passed to the producer.
            -- Construction then binds the new part even though preparation used the old one.
            local staleMenu=fixture(clean,true)
            staleMenu.execute()
            assert(staleMenu.original.condition==10 and staleMenu.fitted.condition==100
                and staleMenu.part.statsFrom==staleMenu.fitted and staleMenu.first.uses==0 and staleMenu.torch.uses==3)

            -- A peer or another command replaced the fitted part while the repair was pending.
            -- The type and vehicle slot remain the same; the old object is a different item ID.
            for _,sameId in ipairs({false,true}) do
                local stale=fixture(clean)
                if sameId then stale.fitted.id=stale.original.id end
                stale.part.installed=stale.fitted
                stale.part.condition=stale.fitted.condition
                assert(not stale.craft.repairInputs(stale.body),'a replaced fitted reference qualified for repair edits')
                assert(not stale.queueAPI.move(stale.q,stale.body,stale.tail,true),'a stale repair crossed independent reading')
                assert(stale.policy.evaluateCancel(stale.q,stale.body,true).allowed,'an untouched stale repair lost cancellation')
                assert(stale.first.uses==1 and stale.torch.uses==5 and stale.fitted.condition==80)
            end

            local reentered=fixture(clean)
            local getFixes=FixingManager.getFixes
            FixingManager.getFixes=function(item)
                reentered.part.installed=reentered.fitted
                return getFixes(item)
            end
            assert(not reentered.craft.repairInputs(reentered.body),'installed item changed during recipe inspection')

            -- The type dependency is intentional. The menu fetches today's selected
            -- list; native execution asks FixingManager to choose a current donor.
            local late=fixture(clean)
            late.root.items={late.second,late.torch}
            late.inputs()
            late.execute()
            assert(late.first.uses==1 and late.second.uses==0 and late.torch.uses==3
                and late.part.condition==30,'same-type late selection did not match the native dependency')

            local withoutGlobal=fixture(clean)
            withoutGlobal.root.items={withoutGlobal.first}
            assert(withoutGlobal.body:isValid(),'admission currently checks the main fixer type alone')
            withoutGlobal.execute()
            assert(withoutGlobal.first.uses==0 and withoutGlobal.torch.uses==5 and withoutGlobal.part.condition==30,
                'global material lost after selection has no native completion safeguard')
            coverage(clean and 'clean-ui-repair-part' or 'native-repair-part','passed')
        else
            coverage('clean-ui-repair-part','skipped','Pass --cleanui-inventory-pane for CleanUI vehicle source.')
        end
    end
end
print('Vehicle repair: native and CleanUI producers, stale fitted item, late fixer and missing global material characterized.')
