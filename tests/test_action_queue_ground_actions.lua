-- Stock B42 producers/body effects with the actual Toolkit loan pipeline.
-- Java world storage, sound and Host transport remain explicit offline bounds.
if not NativeActionRoot then
    if TestCoverage then TestCoverage('source-contract','skipped','Ground actions require installed game Lua.') end
    return
end
local create=assert(loadfile(ProjectRoot..'/tests/support/borrowing_composition.lua'))()
local function read(path)
    if NativeReadText then return NativeReadText(path):gsub('\r','')end
    local file=assert(io.open(path));local source=file:read('*a');file:close()
    return source:gsub('\r','')
end
local function fixture(kind,client,options)
    options=options or {}
    local f=create(client,{p4=false,carried=true,queue=options.editor~=false,
        cleanUISelectorSource=CleanUIInventoryPaneSource,cleanUIContextSource=CleanUIInventoryContextMenuSource,
        beforeQueueLoad=function(e,native,nativeFunction)
            e.triggerEvent=function()end;e.sendEquip=function()end
            nativeFunction('shared/luautils.lua','function luautils.walkAdj(')
            nativeFunction('shared/luautils.lua','luautils.getCorrectSquareForWall = function(')
            nativeFunction('client/ISUI/ISWorldObjectContextMenu.lua','function ISWorldObjectContextMenu.transferIfNeeded(')
            nativeFunction('client/ISUI/ISWorldObjectContextMenu.lua','ISWorldObjectContextMenu.equip = function(')
            if not CleanUIInventoryContextMenuSource then
                nativeFunction('client/ISUI/ISInventoryPaneContextMenu.lua','ISInventoryPaneContextMenu.wearItem = function(')
            end
            -- Private native predicates keep their exact bodies; expose them
            -- only in this extraction harness, where the full menu is absent.
            for _,name in ipairs({'predicatePickAxe','predicateRemoveStump','predicateMaulOrPickAxe'}) do
                local path=NativeActionRoot..'/client/ISUI/ISWorldObjectContextMenu.lua'
                local source=read(path)
                nativeFunction('client/ISUI/ISWorldObjectContextMenu.lua','function '..name..'(',
                    source:gsub('local function '..name..'%(','function '..name..'('))
            end
            for _,method in ipairs({'onFillGrave','onRemoveGroundCoverItemStump','onRemoveGroundCoverItemPickAxe',
                'onRemoveGroundCoverItemHammerOrPickAxe','doRemoveGrass'}) do
                nativeFunction('client/ISUI/ISWorldObjectContextMenu.lua','ISWorldObjectContextMenu.'..method..' = function(')
            end
            for _,name in ipairs({'ISFillGrave','ISPickAxeGroundCoverItem','ISRemoveGrass'}) do
                native('shared/TimedActions/'..name..'.lua')
            end
            e.ISMoveableSpriteProps={}
        end})
    local e,p=f.env,f.player
    e.require('PZSurvivorToolkit/ActionQueueTidyIntent')
    e.require('PZSurvivorToolkit/ActionQueueWorldScrap')
    local ground=e.require('PZSurvivorToolkit/ActionQueueGroundActions')
    local primary=f.tool(3101,'Base.Pen',f.inventory)
    local secondary=f.tool(3102,'Base.Pencil',f.inventory)
    local tool=f.tool(3103,kind=='grave' and 'Base.Shovel' or 'Base.PickAxe',options.held and f.inventory or f.source)
    tool.class='HandWeapon';tool.getCategory=function()return 'Weapon'end
    tool.isTwoHandWeapon=function()return true end;tool.getSwingAnim=function()return 'PickAxe'end
    tool.getCondition=function()return 10 end
    tool.hasTag=function(_,tag)return tag==e.ItemTag.PICK_AXE or tag==e.ItemTag.REMOVE_STUMP end
    tool.damageCheck=function()f.damage=(f.damage or 0)+1 end
    p.primary,p.secondary=options.held and tool or primary,options.held and tool or secondary
    p.isEquipped=function(self,item)return self.primary==item or self.secondary==item end
    p.isSecondaryHandItem=function(self,item)return self.secondary==item end
    local getWorn=p.getWornItems
    p.getWornItems=function(self)
        local worn=getWorn(self)
        worn.contains=function(_,item)
            for index=0,worn:size()-1 do if worn:getItemByIndex(index)==item then return true end end
            return false
        end
        return worn
    end
    p.faceThisObject=function()end;p.faceLocation=function()end;p.stopOrTriggerSound=function()end
    p.isBuildCheat=function()return false end;p.getPerkLevel=function()return 0 end
    p.addBackMuscleStrain=function()end
    e.Perks={Strength='Strength',Farming='Farming'}
    e.BuildingHelper={getShovelAnim=function()return 'Shovel'end}
    e.addSound=function()end;e.ISInventoryPage={}
    e.IsoFlagType={canBeRemoved='canBeRemoved'}
    if options.manual then
        f.origin.has=function()return false end
        assert(e.require('PZSurvivorToolkit/ActionQueueApproach').install())
    else
        e.luautils.walkAdj=function()return not options.unreachable end
    end
    e.luautils.split=function(value)
        local out={};for part in value:gmatch('[^_]+')do out[#out+1]=part end;return out
    end
    e.ZombRand=function()return 2 end;e.sendAddItemsToContainer=function()end
    local square,other=f.origin,f.adjacent
    local function object(sq,index)
        local o={class='IsoObject',index=index or 0,data={spriteType=sq==square and 'sprite1' or 'sprite2'},
            sprite='location_community_cemetary_01_32'}
        o.getSquare=function()return sq end;o.getObjectIndex=function(self)return self.index end
        o.getName=function()return 'EmptyGraves'end;o.getModData=function(self)return self.data end
        o.getNorth=function()return false end
        o.getSprite=function(self)return {getName=function()return self.sprite end}end
        o.getSpriteName=function(self)return self.sprite end
        o.setSpriteFromName=function(self,name)self.sprite=name;f.payments=(f.payments or 0)+1 end
        o.transmitModData=function()end;o.transmitUpdatedSpriteToClients=function()end
        o.getProperty=function()return 'bigRock'end;o.isStump=function()return kind=='stump'end
        o.hasProperty=function(_,tag)return tag==e.IsoFlagType.canBeRemoved end
        return o
    end
    local target,second=object(square),object(other)
    square.getSpecialObjects=function()return f.list({target})end
    other.getSpecialObjects=function()return f.list({second})end
    square.getObjects=function()return f.list(target.index>=0 and {target}or{})end
    square.playSound=function()end
    square.SpawnWorldInventoryItem=function(_,fullType)
        f.outputs=f.outputs or {};f.outputs[#f.outputs+1]=fullType
    end
    square.transmitRemoveItemFromSquare=function(_,item)assert(item==target);target.index=-1;f.payments=(f.payments or 0)+1 end
    f.inventory.getFirstEvalRecurse=function(_,predicate)if predicate(tool)then return tool end end
    local oldCell=e.getCell()
    local oldGrid=oldCell.getGridSquare
    oldCell.getGridSquare=function(_,x,y,z)
        if x==square:getX()and y==square:getY()and z==square:getZ()then return square end
        -- Native grave sprite1 uses x-1; the fixture's second square supplies it.
        if x==square:getX()-1 and y==square:getY()and z==square:getZ()then return other end
        return oldGrid(oldCell,x,y,z)
    end
    e.getCell=function()return oldCell end
    e.PZSurvivorToolkit.Settings.forceReequip=function()return options.force==true end
    local original=e.ISWorldObjectContextMenu.onFillGrave
    local grass=e.ISWorldObjectContextMenu.doRemoveGrass
    ground.install()
    assert(e.ISWorldObjectContextMenu.onFillGrave~=original,'ground producer did not bind')
    assert(e.ISWorldObjectContextMenu.doRemoveGrass==grass,'bare-hand producer gained restoration')
    local method=kind=='grave' and 'onFillGrave' or kind=='stump' and 'onRemoveGroundCoverItemStump'
        or kind=='rock' and 'onRemoveGroundCoverItemHammerOrPickAxe' or 'onRemoveGroundCoverItemPickAxe'
    if options.manual then f.pickup,f.equip=f.queueManualEquip(tool,options.manual=='both')end
    if options.context then f.getUp=f.queueGetUpOption(e.ISWorldObjectContextMenu[method],{},0,target)
    elseif kind=='grass'then e.ISWorldObjectContextMenu.doRemoveGrass(p,square)
    elseif kind=='grave'then e.ISWorldObjectContextMenu[method](target,0,tool)
    else e.ISWorldObjectContextMenu[method]({},0,target)end
    local body
    for _,row in ipairs(f.queue.queue)do
        if row.Type=='ISFillGrave'or row.Type=='ISPickAxeGroundCoverItem'or row.Type=='ISRemoveGrass'then body=row end
    end
    local function step()
        local row=assert(f.queue.current)
        if f.getUp and row.Type=='ISPickAxeGroundCoverItem'then body=row end
        if f.pickup and (options.editor or f.getUp) and row.item==tool then
            if row.Type=='ISInventoryTransferAction'then assert(row==f.pickup,'ground work repeated the manual pickup')end
            if row.Type=='ISEquipWeaponAction'then assert(not row:isAlreadyEquipped(),'ground work repeated a satisfied grip')end
        end
        if row.Type=='ISQueueActionsAction' then
            row:waitToStart()
            assert(not row:waitToStart(),'paid ground result did not release cleanup')
        end
        f.start(row)
        if row==body then e.PZSurvivorToolkit.ActionQueueLifecycle.started(row)end
        if row.Type=='ISQueueActionsAction'then
            row:update();if row.action.forced then f.dispatch(row,'perform')end
            return
        end
        if row.Type=='ISInventoryTransferAction'then
            if client then f.deliver(row)end
            f.dispatch(row,'perform');return
        end
        local completed
        if client then
            if not row.toolkitNativeTransaction then
                f.transaction=(f.transaction or 20)+1
                row.toolkitNativeTransaction,row.toolkitNativeKind=f.transaction,row.Type
                f.acknowledge(row,'started')
            end
            local _,success=f.phase(row,'complete')
            completed=success
            if row==body then assert(success,'native ground effect failed')end
            f.acknowledge(row,completed and 'completed' or 'rejected')
        end
        f.dispatch(row,'perform')
    end
    f.newTool=f.tool;f.step=step;f.body=body;f.tool=tool;f.primary=primary;f.secondary=secondary
    f.target=target;f.second=second;f.kind=kind
    return f
end
local function drain(f,untilAction)
    for _=1,80 do if not f.queue.current or f.queue.current==untilAction then return end;f.step()end
    error('ground action cleanup did not finish')
end
for _,client in ipairs({false,true})do
    for _,editor in ipairs({true,false})do
        local f=fixture('rock',client,{manual='both',editor=editor,context=true})
        assert(f.getUp and not f.body,'the rock option did not defer its menu callback')
        drain(f)
        assert(f.payments==1 and f.target.index==-1 and f.tool.container==f.inventory
            and f.player.primary==f.tool and f.player.secondary==f.tool,'world menu lost the manually equipped pickaxe')
    end
    -- Direct callback producers can select the tool while manual work is still queued.
    for _,grip in ipairs({'primary','both'})do
        for _,editor in ipairs({true,false})do
            local f=fixture('pickaxe',client,{manual=grip,editor=editor})
            local book=f.book(3111,f.inventory)
            f.env.ISInventoryPaneContextMenu.readItem(book,0)
            assert((f.queue:indexOf(f.equip)>0)==editor and (f.queue:indexOf(f.pickup)>0)==editor)
            drain(f,f.body)
            assert(f.queue.current==f.body and f.player.primary==f.tool and f.player.secondary==f.tool,
                'ground work requires the selected tool in both hands')
            drain(f)
            local expected=editor and grip=='both' and f.tool or f.secondary
            assert(f.tool.container==(editor and f.inventory or f.source)
                and f.player.primary==(editor and f.tool or f.primary) and f.player.secondary==expected
                and f.payments==1 and f.target.index==-1
                and f.player.readItem==book and f.player.readCount==1,'manual pickaxe grip interrupted ground work or reading')
        end
    end
    for _,kind in ipairs({'grave','stump','pickaxe','rock'})do
        for _,editor in ipairs({false,true})do
            local f=fixture(kind,client,{editor=editor})
            assert(f.body)
            drain(f)
            assert(f.tool.container==f.source,'native selected tool was not returned: '..kind..' '..tostring(client)..' '..tostring(editor))
            assert(f.player.primary==f.primary and f.player.secondary==f.secondary,'prior grip was not restored')
            assert(f.payments==(kind=='grave' and 2 or 1),'native world effect changed or replayed')
            if kind=='grave'then assert(f.target.data.filled and f.second.data.filled)else assert(f.target.index==-1)end
            if kind=='stump'then assert(#f.outputs==1 and f.outputs[1]=='Base.UnusableWood','native stump material was lost or replayed')end
        end
        local held=fixture(kind,client,{held=true})
        drain(held)
        assert(held.tool.container==held.inventory and held.player.primary==held.tool and held.player.secondary==held.tool,
            'manually held tool gained a return')
        local blocked=fixture(kind,client,{unreachable=true})
        drain(blocked)
        assert(not blocked.body and not blocked.payments and blocked.tool.container==blocked.source)
    end
end
-- The native grave action can fill both halves even without a matching
-- secondary grip. That effect alone does not earn a tool return.
for _,client in ipairs({false,true})do
    local f=fixture('grave',client)
    local other=f.newTool(3104,f.tool:getFullType(),f.inventory)
    f.afterEquip(f.tool,function() f.player.secondary=other end)
    drain(f,f.body)
    assert(f.player.secondary==other,'shovel substitution did not reach grave filling')
    drain(f)
    assert(f.payments==2 and f.tool.container==f.inventory and f.player.primary==f.tool and f.player.secondary==other,
        'grave filling restored a shovel without its two-handed grip')
end
-- Native Stop keeps its prepared tool grip and location, including when the
-- former ForceReequip option is enabled and Host confirms cancellation.
for _,client in ipairs({false,true})do
    for _,kind in ipairs({'grave','pickaxe'})do
        local f=fixture(kind,client,{force=true})
        drain(f,f.body)
        f.start(f.body)
        f.env.PZSurvivorToolkit.ActionQueueLifecycle.started(f.body)
        if client then
            f.body.toolkitNativeTransaction,f.body.toolkitNativeKind=60,f.body.Type
            f.acknowledge(f.body,'started')
        end
        local tickBoundary=#(f.events.OnTick or {})
        f.body:forceStop();f.stop(f.body,client)
        local function poll()
            local callbacks={}
            for index=tickBoundary+1,#(f.events.OnTick or {})do callbacks[#callbacks+1]=f.events.OnTick[index]end
            for _,callback in ipairs(callbacks)do callback()end
        end
        poll()
        if client then
            assert(not f.queue.current and f.player.primary==f.tool,'Host force restore skipped canceled authority')
            f.acknowledge(f.body,'canceled');poll()
        end
        drain(f)
        assert(not f.payments and f.tool.container==f.inventory,'forced native stop returned a loan or paid the body')
        assert(f.player.primary==f.tool and f.player.secondary==f.tool,
            'forced native stop restored prior grip: '..kind..' '..tostring(client))
    end
end
-- A newer explicit equipment request has authority even while it waits behind
-- the body's cleanup. Selecting the borrowed tool itself keeps that exact loan.
for _,client in ipairs({false,true})do
    for _,kind in ipairs({'grave','pickaxe'})do
        for _,retain in ipairs({false,true})do
            local f=fixture(kind,client)
            drain(f,f.body)
            local selected=retain and f.tool or f.newTool(3104,'Base.Spoon',f.inventory)
            f.env.ISInventoryPaneContextMenu.OnPrimaryWeapon({selected},0)
            drain(f)
            assert(f.player.primary==selected,'older ground cleanup overrode newer primary request')
            assert(f.player.secondary==f.secondary,'new primary choice blocked independent secondary restoration: '..kind..' '..tostring(client)..' '..tostring(retain))
            assert(f.tool.container==(retain and f.inventory or f.source),'new primary choice lost the selected tool location')
            assert(f.payments==(kind=='grave' and 2 or 1),'explicit equipment choice replayed ground effect')
        end
        local f=fixture(kind,client)
        drain(f,f.body)
        f.start(f.body)
        if client then
            f.body.toolkitNativeTransaction,f.body.toolkitNativeKind=60,f.body.Type
            f.acknowledge(f.body,'started')
        end
        f.body:forceStop();f.stop(f.body)
        drain(f)
        assert(not f.payments and f.tool.container==f.inventory,'stopped unpaid body earned a return or world effect')
        assert(f.player.primary==f.tool and f.player.secondary==f.tool,'ordinary cancellation restored the old grip')
    end
end
-- A queued native unequip owns release of the temporary grip. Automatic
-- cleanup cannot perform it early or put away the tool that it still needs.
for _,client in ipairs({false,true})do
    local f=fixture('grave',client)
    drain(f,f.body)
    local unequip=f.env.ISUnequipAction:new(f.player,f.tool,50)
    f.env.ISTimedActionQueue.add(unequip)
    drain(f,unequip)
    assert(f.queue.current==unequip and f.player.primary==f.tool and f.tool.container==f.inventory,
        'automatic cleanup invalidated the later exact native unequip')
    drain(f)
    assert(not f.player.primary and not f.player.secondary and f.tool.container==f.inventory,
        'the selected native unequip did not retain the tool at root')
    assert(f.payments==2,'explicit unequip duplicated or lost the paid ground effect')
end
-- Bare-hand grass removal never borrows a tool or requests real hand changes.
-- Use the unchanged body completion with a small Java AddItems boundary.
local grass=fixture('grass',false)
grass.inventory.AddItems=function()grass.yield=true;return grass.list({})end
drain(grass)
assert(grass.yield and grass.player.primary==grass.primary and grass.player.secondary==grass.secondary)
assert(grass.tool.container==grass.source and grass.payments==1)
local heldGrass=fixture('grass',false,{held=true})
heldGrass.inventory.AddItems=function()return heldGrass.list({})end
drain(heldGrass)
assert(heldGrass.player.primary==heldGrass.tool and heldGrass.player.secondary==heldGrass.tool,
    'bare-hand grass animation changed a manually equipped tool')
if TestCoverage then TestCoverage('source-contract','passed')end
