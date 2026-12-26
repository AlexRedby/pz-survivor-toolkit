-- Execute unchanged B42 stock producers/bodies with Queue and Settlement.
-- Inventory/world/sound and Host packet delivery are explicit doubles.
if not NativeActionRoot then
    if TestCoverage then TestCoverage('source-contract','skipped','Construction tool checks require installed game Lua.') end
    return
end
local create=assert(loadfile(ProjectRoot..'/tests/support/borrowing_composition.lua'))()
local function fixture(kind,client,options)
    options=options or {}
    local f=create(client,{carried=true,queue=options.editor~=false,
        cleanUISelectorSource=CleanUIInventoryPaneSource,cleanUIContextSource=CleanUIInventoryContextMenuSource,
        beforeQueueLoad=function(e,native,nativeFunction)
            e.triggerEvent=function()end;e.sendEquip=function()end
            nativeFunction('shared/luautils.lua','function luautils.walkAdj(')
            nativeFunction('shared/luautils.lua','luautils.getCorrectSquareForWall = function(')
            local path=NativeActionRoot..'/client/ISUI/ISWorldObjectContextMenu.lua'
            local file=assert(io.open(path));local source=file:read('*a'):gsub('\r','');file:close()
            for _,name in ipairs({'predicateNotBroken','predicateRemoveBarricade','predicateBlowTorch'}) do
                nativeFunction('client/ISUI/ISWorldObjectContextMenu.lua','function '..name..'(',
                    source:gsub('local function '..name..'%(','function '..name..'('))
            end
            nativeFunction('client/ISUI/ISWorldObjectContextMenu.lua','function ISWorldObjectContextMenu.transferIfNeeded(')
            nativeFunction('client/ISUI/ISWorldObjectContextMenu.lua','ISWorldObjectContextMenu.equip = function(')
            if not CleanUIInventoryContextMenuSource then
                nativeFunction('client/ISUI/ISInventoryPaneContextMenu.lua','ISInventoryPaneContextMenu.wearItem = function(')
            end
            for _,key in ipairs({'onUnbarricade','onUnbarricadeMetal','onUnbarricadeMetalBar','onPlumbItem'}) do
                nativeFunction('client/ISUI/ISWorldObjectContextMenu.lua','ISWorldObjectContextMenu.'..key..' = function(')
            end
            for _,name in ipairs({'ISDestroyStuffAction','ISUnbarricadeAction','ISPlumbItem'}) do native('shared/TimedActions/'..name..'.lua') end
            e.ISBuildingObject=e.ISBaseObject:derive('ISBuildingObject')
            native('server/BuildingObjects/ISDestroyCursor.lua')
            e.ISMoveableSpriteProps={}
        end})
    local e,p=f.env,f.player
    if options.restoration==false then p:getModData().P4TidyUpMeister.doNotReequip=true end
    e.require('PZSurvivorToolkit/ActionQueueTidyIntent')
    e.require('PZSurvivorToolkit/ActionQueueWorldScrap')
    local binding=e.require('PZSurvivorToolkit/ActionQueueConstruction')
    local primary=not options.empty and f.tool(3501,'Base.Pen',f.inventory) or nil
    local secondary=not options.empty and f.tool(3502,'Base.Pencil',f.inventory) or nil
    local tool=f.tool(3503,kind=='plumb' and 'Base.PipeWrench' or kind=='plank' and 'Base.Crowbar'
        or kind=='destroy' and 'Base.Sledgehammer' or 'Base.BlowTorch',options.held and f.inventory or f.source)
    if kind=='destroy' or kind=='plank' or kind=='plumb' then
        tool.class='HandWeapon';tool.getCategory=function()return 'Weapon'end
        tool.isTwoHandWeapon=function()return kind=='destroy' end
        tool.getSwingAnim=function()return 'Bat'end
        tool.getCondition=function()return 10 end
    end
    tool.hasTag=function(_,tag)return kind=='plank' and (tag==e.ItemTag.REMOVE_BARRICADE or tag==e.ItemTag.CROWBAR)
        or kind=='destroy' and tag==e.ItemTag.SLEDGEHAMMER or kind=='plumb' and tag==e.ItemTag.PIPE_WRENCH end
    tool.uses=options.final and 1 or 5
    tool.getCurrentUses=function(self)return self.uses end
    tool.damageCheck=function()f.damage=(f.damage or 0)+1;return false end
    tool.Use=function(self)
        self.uses=self.uses-1;f.uses=(f.uses or 0)+1
        -- Stock Base.BlowTorch KeepOnDeplete=true retains the exact empty tool.
    end
    p.primary,p.secondary=options.held and tool or primary,secondary
    if options.shared then primary.class='HandWeapon';primary.isTwoHandWeapon=function()return true end;primary.getSwingAnim=function()return 'Bat'end;p.secondary=primary end
    p.isEquipped=function(self,item)return self.primary==item or self.secondary==item end
    p.isSecondaryHandItem=function(self,item)return self.secondary==item end
    p.faceThisObject=function()end;p.isBuildCheat=function()return false end
    p.getWeldingSoundMod=function()return 1 end;p.stopOrTriggerSound=function()end
    p.hasEquipped=function(self,name)return self.primary and self.primary:getType()==name end
    p.hasEquippedTag=function(self,tag)return self.primary and self.primary:hasTag(tag) end
    local worn=p:getWornItems()
    worn.contains=function()return false end
    p.getWornItems=function()return worn end
    p.clearVariable=function()end;p.SetVariable=function()end;p.isTurning=function()return false end
    e.ISBuildMenu={cheat=false};e.Perks={Woodwork='Woodwork',Strength='Strength'}
    e.IsoFlagType={solidfloor='solidfloor',cutW='cutW',cutN='cutN'}
    e.IsoObjectChange={STATE='state',USES_EXTERNAL_WATER_SOURCE='external'}
    e.showDebugInfoInChat=function()end;e.addSound=function()end;e.sendAddItemToContainer=function()end;e.addXp=function()end;e.addXpNoMultiplier=function()end
    e.instanceItem=function()return {setCondition=function()end}end
    e.buildUtil={setHaveConstruction=function()end}
    for _,key in ipairs({'getStairObjects','getDoubleDoorObjects','getGarageDoorObjects','getGraveObjects'}) do e.buildUtil[key]=function()return {}end end
    e.getServerOptions=function()return {getBoolean=function()return false end}end
    e.SCampfireSystem={instance={getLuaObjectOnSquare=function()end}}
    e.IsoThumpable={GetBreakFurnitureSound=function()return 'break'end}
    e.luautils.walkAdjWindowOrDoor=function()return not options.unreachable end
    local all={tool};if primary then all[#all+1]=primary end;if secondary then all[#all+1]=secondary end
    f.inventory.getItemWithIDRecursiv=function(_,id)
        for _,item in ipairs(all)do if item:getID()==id and item.container then return item end end
    end
    f.inventory.getFirstEvalRecurse=function(_,predicate)
        for _,item in ipairs(all)do if item and item.container and predicate(item)then return item end end
    end
    f.inventory.getFirstTypeEvalRecurse=function(self,name,predicate)
        return self:getFirstEvalRecurse(function(item)return item:getType()==name and predicate(item)end)
    end
    f.inventory.getFirstTagEvalRecurse=function(self,tag,predicate)
        return self:getFirstEvalRecurse(function(item)return item:hasTag(tag) and predicate(item)end)
    end
    local addItem=f.inventory.AddItem
    f.inventory.AddItem=function(self,item)if item.item then return addItem(self,item)end;f.outputs=(f.outputs or 0)+1;return item end
    local square=f.origin
    square.has=function()return false end
    if options.unreachable then
        square.canReachTo=function()return false end
        e.AdjacentFreeTileFinder.Find=function()end
    end
    local props={has=function()return false end,get=function()end}
    local sprite={getProperties=function()return props end,getName=function()return 'fixture_sprite'end}
    local object={class=kind=='plank' or kind=='metal' or kind=='bar' and 'BarricadeAble' or 'IsoObject',index=0,data={canBeWaterPiped=true},external=false}
    if kind=='plank' or kind=='metal' or kind=='bar' then object.class='BarricadeAble' end
    object.getSquare=function()return square end;object.getObjectIndex=function(self)return self.index end
    object.getSprite=function()return sprite end;object.getProperties=function()return props end
    object.getModData=function(self)return self.data end
    object.getUsesExternalWaterSource=function(self)return self.external end
    object.setUsesExternalWaterSource=function(self,value)self.external=value;f.plumbWrites=(f.plumbWrites or 0)+1 end
    object.transmitModData=function()end;object.sendObjectChange=function()end;object.dumpContentsInSquare=function()f.dumped=true end
    square.getWall=function()end;square.getObjects=function()return f.list({object})end
    square.transmitRemoveItemFromSquare=function(_,value)value.index=-1;f.removed=(f.removed or 0)+1 end
    e.sledgeDestroy=function(value)square:transmitRemoveItemFromSquare(value)end
    local b={planks=options.planks or 2,metal=kind=='metal',bar=kind=='bar'}
    b.isMetal=function(self)return self.metal end;b.isMetalBar=function(self)return self.bar end
    b.getNumPlanks=function(self)return self.planks end
    b.removePlank=function(self)self.planks=self.planks-1;return {}end
    b.removeMetal=function(self)self.metal=false;return {}end
    b.removeMetalBar=function(self)self.bar=false;return {getCondition=function()return 8 end}end
    b.sendObjectChange=function()end
    object.getBarricadeForCharacter=function()if b.planks>0 and kind=='plank' or b.metal or b.bar then return b end end
    object.isBarricaded=function(self)return self:getBarricadeForCharacter()~=nil end
    if options.foreign then e.ISPlumbItem.perform=function()end end
    if options.approach then assert(e.require('PZSurvivorToolkit/ActionQueueApproach').install())end
    binding.install()
    if options.manual then f.pickup,f.equip=f.queueManualEquip(tool)end
    if kind=='destroy' then
        e.ISDestroyCursor.__index=e.ISDestroyCursor
        local cursor=setmetatable({character=p,sledgehammer=tool,objectIndex=1,cornerCounter=0},e.ISDestroyCursor)
        -- Native selector itself requires full world properties; bind its original
        -- method identity while providing the selected square through the cell.
        e.getCell=function()return {getGridSquare=function()return square end}end
        e.getWorld=function()return {getCell=e.getCell}end
        cursor.renderX,cursor.renderY,cursor.renderZ=0,0,0
        square.isCouldSee=function()return true end
        object.hasProperty=function()return false end;object.getType=function()return 'object'end
        object.getZ=function()return 0 end
        e.IsoObjectType={doorFrW='doorFrW',doorFrN='doorFrN'}
        e.IsoCell={isBasementWallAdjacentToTheVoid_North=function()return false end,isBasementWallAdjacentToTheVoid_West=function()return false end}
        e.luautils.stringStarts=function(value,prefix)return value:sub(1,#prefix)==prefix end
        cursor:create(0,0,0,false,'fixture_sprite')
    else
        local method=kind=='plumb' and 'onPlumbItem' or kind=='plank' and 'onUnbarricade'
            or kind=='metal' and 'onUnbarricadeMetal' or 'onUnbarricadeMetalBar'
        if options.context then f.getUp=f.queueGetUpOption(e.ISWorldObjectContextMenu[method],{},0,object)
        elseif kind=='plumb' then e.ISWorldObjectContextMenu[method]({},0,object)
        else e.ISWorldObjectContextMenu[method]({},object,0)end
    end
    local body
    for _,a in ipairs(f.queue.queue) do
        if a.Type==(kind=='plumb' and 'ISPlumbItem' or kind=='destroy' and 'ISDestroyStuffAction' or 'ISUnbarricadeAction')then body=a end
    end
    if options.stale then
        local original=e.ISPlumbItem.complete;e.ISPlumbItem.complete=function(self)return original(self)end
    end
    if f.getUp then assert(not body,'plumbing ran before the get-up callback')
    elseif not options.unreachable then assert(body,'stock construction producer lost body')end
    if body then assert(body.maxTime==(kind=='plumb' and 100 or kind=='destroy' and 300 or 200),'native duration changed')end
    f.makeTool=f.tool
    f.body,f.tool,f.primary,f.secondary,f.object,f.barricade=body,tool,primary,options.shared and primary or secondary,object,b
    f.options,f.kind,f.client=options,kind,client
    return f
end
local function step(f)
    local a=assert(f.queue.current)
    if a.Type=='ISInventoryTransferAction' then
        if f.pickup and (f.options.editor or f.getUp) and a.item==f.tool then assert(a==f.pickup,'construction repeated the manual pickup')end
        f.advance(1000)
    end
    for attempt=1,3 do if not a:waitToStart()then break end;assert(attempt<3)end
    if a.Type=='ISEquipWeaponAction' then
        if a.item==f.tool then assert(not a.twoHands,'stock construction primary request became shared')end
        assert(not a:isAlreadyEquipped())
    end
    f.start(a)
    if f.client then
        if a.Type=='ISInventoryTransferAction' then if a.transactionId~=0 then f.deliver(a)end
        elseif a.Type=='ISEquipWeaponAction' then assert(a:complete());f.acknowledge(a,'completed')
        elseif a.Type=='ISReadABook' then assert(a:complete()) -- authoritative reading effect
        elseif a.Type=='ISUnequipAction' or a==f.body or a.Type=='ISPlumbItem' then
            f.nextTransaction=(f.nextTransaction or 70)+1
            a.toolkitNativeTransaction,a.toolkitNativeKind=f.nextTransaction,a.Type
            f.acknowledge(a,'started')
            if a==f.body and (f.kind=='metal' or f.kind=='bar') then
                -- Client perform owns torch Use before authority replication
                -- removes the local barricade. Do not invent a server debit.
                f.phase(a,'perform');assert(a:complete());f.acknowledge(a,'completed')
                f.remove(a);f.queue:tick();return
            end
            assert(a:complete());f.acknowledge(a,'completed')
        end
    end
    f.dispatch(a,'perform')
end
local function drive(f)
    for _=1,40 do if not f.queue.current then return end;step(f)end
    error('stock construction chain did not settle')
end
for _,client in ipairs({false,true})do
for _,editor in ipairs({false,true})do
for _,kind in ipairs({'plumb','plank','metal','bar','destroy'})do
    local f=fixture(kind,client,{editor=editor})
    drive(f)
    assert(f.tool.container==f.source,'borrowed construction tool not returned: '..kind..'/'..tostring(client))
    assert(f.player.primary==f.primary and f.player.secondary==f.secondary,'construction lost original grip: '..kind)
    if kind=='plumb' then assert(f.object.external and f.plumbWrites==1)
    elseif kind=='destroy' then assert(f.object.index==-1 and f.removed==1 and f.damage==1)
    elseif kind=='plank' then assert(f.barricade.planks==1 and f.outputs==1 and not f.uses)
    else assert(f.uses==1 and f.tool.uses==4 and f.outputs==(kind=='bar' and 3 or 1))end
end
end
end
for _,client in ipairs({false,true})do
    for _,editor in ipairs({true,false})do
        for _,context in ipairs({true,false})do
            local f=fixture('plumb',client,{manual=true,editor=editor,approach=true,context=context})
            local book=f.book(3514,f.inventory)
            f.env.ISInventoryPaneContextMenu.readItem(book,0)
            -- A direct call uses walkAdj immediately. The world menu waits
            -- for the manual equip before it invokes the same callback.
            local kept=context or editor
            assert((f.queue:indexOf(f.equip)>0)==kept and (f.queue:indexOf(f.pickup)>0)==kept)
            drive(f)
            assert(f.object.external and f.plumbWrites==1 and f.player.readItem==book and f.player.readCount==1,
                'manual wrench request interrupted plumbing or reading')
            assert(f.player.primary==(kept and f.tool or f.primary) and f.player.secondary==f.secondary
                and f.tool.container==(kept and f.inventory or f.source),'wrench return lost track of the surviving request')
        end
    end
    local disabled=fixture('plumb',client,{restoration=false});drive(disabled)
    local state=disabled.env.PZSurvivorToolkit.ActionQueueSettlement.operationState(disabled.body)
    assert(disabled.object.external and disabled.plumbWrites==1 and #disabled.effects==1
        and disabled.tool.container==disabled.inventory and disabled.player.primary==disabled.tool
        and disabled.player.secondary==disabled.secondary and (not state or #state.borrowings==0),
        'disabled personal restoration changed native plumbing or acquired tool cleanup')
end
-- With the editor enabled walkAdj is captured by the real approach
-- dispatcher. Follow-up sinks get no extra equip for a held wrench.
local function queueSink(f)
    local sink={}
    for key,value in pairs(f.object)do sink[key]=value end
    sink.data={canBeWaterPiped=true}
    local rows=f.queue.queue
    local before=#rows
    f.env.ISWorldObjectContextMenu.onPlumbItem({},0,sink)
    local approach,body=rows[before+1],rows[before+2]
    assert(#rows==before+2 and f.env.PZSurvivorToolkit.ActionQueueApproach.isAction(approach)
        and body.Type=='ISPlumbItem' and body.wrench==f.tool, 'stock follow-up did not use the held wrench')
    return sink,body
end
local function nextSink(client, variant)
    local f=fixture('plumb',client,{approach=true})
    for _=1,20 do if f.queue.current==f.body then break end;step(f) end
    assert(f.queue.current==f.body and f.player.primary==f.tool, 'first sink lost its wrench')
    local sink,body=queueSink(f)
    local lastSink,lastBody
    local manual
    if variant=='chain' then
        lastSink,lastBody=queueSink(f)
    elseif variant=='removed' then
        local rows=f.queue.queue
        table.remove(rows);table.remove(rows)
    elseif variant=='blocked' then
        sink:getSquare().canReachTo=function()return false end
        f.env.AdjacentFreeTileFinder.Find=function()end
    elseif variant=='manual' then
        manual=f.makeTool(3512,'Base.Screwdriver',f.inventory)
        f.env.ISInventoryPaneContextMenu.OnPrimaryWeapon({manual},0)
    end
    local book=f.book(3511,f.inventory)
    f.env.ISInventoryPaneContextMenu.readItem(book,0)
    for _=1,32 do
        if not f.queue.current then break end
        if lastSink and not lastSink.external then
            assert(f.player.primary==f.tool and f.tool.container==f.inventory and #f.effects==1,
                'released the borrowed wrench before the final connection')
        end
        local current=f.queue.current
        if current==body or current==lastBody then
            assert(current:isValid() and f.player.primary==f.tool, 'earlier cleanup released the next sink wrench')
        end
        step(f)
    end
    local expected=variant~='removed' and variant~='blocked'
    assert(f.player.readItem==book and f.player.readCount==1 and not f.queue.current
        and f.object.external and sink.external==expected
        and (not lastSink or lastSink.external)
        and f.plumbWrites==(lastSink and 3 or expected and 2 or 1), 'lost or repeated a connection or unrelated action')
    assert(f.tool.container==f.source and f.player.primary==(manual or f.primary) and f.player.secondary==f.secondary,
        'lost the final wrench return or chosen hands')
    if lastSink then
        assert(#f.effects==2 and f.effects[1].item==f.tool and f.effects[1].destination==f.inventory
            and f.effects[2].item==f.tool and f.effects[2].destination==f.source,
            'the three connections did not share one pickup and one return')
    end
end
for _,client in ipairs({false,true})do
    for _,variant in ipairs({'ordinary','chain','removed','blocked','manual'})do nextSink(client,variant)end
end

local foreign=fixture('plumb',false,{foreign=true});drive(foreign)
assert(foreign.tool.container==foreign.inventory,'foreign body acquired cleanup')
local blocked=fixture('plank',false,{unreachable=true})
assert(not blocked.body and not blocked.queue.current and blocked.tool.container==blocked.source,'failed approach borrowed a tool')
-- The queue can defer walkAdj until the approach command runs.
for _,editor in ipairs({false,true})do
    local sink=fixture('plumb',false,{unreachable=true,editor=editor})
    drive(sink)
    assert(not sink.plumbWrites and #sink.effects==0 and sink.tool.container==sink.source
        and sink.player.primary==sink.primary and sink.player.secondary==sink.secondary,
        'failed approach borrowed a wrench or connected an unreachable sink')
end
local last=fixture('plank',false,{planks=1});drive(last)
assert(not last.object:getBarricadeForCharacter() and last.tool.container==last.source,'final native plank lost tool cleanup')
for _,client in ipairs({false,true})do
    local final=fixture('metal',client,{final=true});drive(final)
    assert(final.tool.container==final.source and final.tool.uses==0 and final.uses==1
        and final.player.primary==final.primary and final.player.secondary==final.secondary,
        'final torch charge lost the retained empty tool or paid prior grip')
    for _,mode in ipairs({'empty','held','shared'})do
        local f=fixture('plumb',client,{[mode]=true});drive(f)
        assert(f.player.primary==(mode=='held' and f.tool or f.primary) and f.player.secondary==f.secondary,
            'native plumbing lost '..mode..' grip')
        assert(f.tool.container==(mode=='held' and f.inventory or f.source),'native plumbing lost '..mode..' tool location')
    end
end
local stale=fixture('plumb',false,{stale=true});drive(stale)
assert(stale.tool.container==stale.inventory,'stale source released borrowed-tool cleanup')
local function source(path)
    if NativeReadText then return NativeReadText(NativeActionRoot..'/'..path):gsub('\r','')end
    local f=assert(io.open(NativeActionRoot..'/'..path));local s=f:read('*a');f:close();return s:gsub('\r','')
end
local drainables=source('../scripts/generated/items/drainable.txt')
local torch=assert(drainables:match('item BlowTorch%s*(%b{})'))
assert(torch:find('KeepOnDeplete = true',1,true),'native BlowTorch depletion contract changed')
if TestCoverage then TestCoverage('source-contract','passed')end
print('Stock construction producers: borrowed demolition/plumbing tools, native world outcomes and torch debit, original hands and provider/source controls passed.')
