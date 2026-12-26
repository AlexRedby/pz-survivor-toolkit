-- Real stock confirmation producer and kill body. Java death/replication and
-- Host receipts are explicit offline boundaries, not in-game coverage.
if not NativeActionRoot then
    if TestCoverage then TestCoverage('source-contract','skipped','Slaughter requires installed game Lua.')end
    return
end
local create=assert(loadfile(ProjectRoot..'/tests/support/borrowing_composition.lua'))()
local function fixture(client,options)
    options=options or {}
    local f=create(client,{p4=false,carried=true,queue=options.editor~=false,
        cleanUISelectorSource=CleanUIInventoryPaneSource,cleanUIContextSource=CleanUIInventoryContextMenuSource,
        beforeQueueLoad=function(e,native,nativeFunction)
            e.triggerEvent=function()end;e.sendEquip=function()end
            nativeFunction('client/ISUI/ISWorldObjectContextMenu.lua','function ISWorldObjectContextMenu.transferIfNeeded(')
            nativeFunction('client/ISUI/ISWorldObjectContextMenu.lua','ISWorldObjectContextMenu.equip = function(')
            if not CleanUIInventoryContextMenuSource then
                nativeFunction('client/ISUI/ISInventoryPaneContextMenu.lua','ISInventoryPaneContextMenu.wearItem = function(')
            end
            e.AnimalContextMenu={}
            e.predicateNotBroken=function(item)return not item:isBroken()end
            nativeFunction('client/ISUI/Animal/ISAnimalContextMenu.lua','function AnimalContextMenu:onKillAnimalConfirm(')
            native('shared/TimedActions/Animals/ISKillAnimal.lua')
            e.ISMoveableSpriteProps={}
        end})
    local e,p=f.env,f.player
    e.require('PZSurvivorToolkit/ActionQueueTidyIntent');e.require('PZSurvivorToolkit/ActionQueueWorldScrap')
    local primary=f.tool(3801,'Base.Pen',f.inventory)
    local secondary=f.tool(3802,'Base.Pencil',f.inventory)
    local tool=f.tool(3803,options.two and'Base.Axe'or'Base.HuntingKnife',f.inventory)
    tool.class='HandWeapon';tool.getCategory=function()return 'Weapon'end
    tool.getSwingAnim=function()return 'Stab'end;tool.getCondition=function()return 10 end
    tool.isBroken=function()return false end;tool.isTwoHandWeapon=function()return options.two==true end
    tool.hasTag=function(_,tag)return tag==e.ItemTag.KILL_ANIMAL end
    local broken=f.tool(3804,'Base.HuntingKnife',f.inventory)
    broken.isBroken=function()return true end;broken.hasTag=tool.hasTag
    local carried=f.tool(3805,'Base.HuntingKnife',f.source)
    carried.isBroken=tool.isBroken;carried.hasTag=tool.hasTag
    f.inventory.getAllTagEval=function(_,tag,predicate)
        assert(tag==e.ItemTag.KILL_ANIMAL)
        local values={}
        for _,item in ipairs({broken,tool})do
            if item:getContainer()==f.inventory and item:hasTag(tag)and predicate(item)then values[#values+1]=item end
        end
        return f.list(values)
    end
    p.primary,p.secondary=options.held and tool or primary,options.held and options.two and tool or secondary
    p.isEquipped=function(self,item)return self.primary==item or self.secondary==item end
    p.isSecondaryHandItem=function(self,item)return self.secondary==item end
    p.faceThisObject=function()end;p.shouldBeTurning=function()return false end
    p.DistToSquared=function()return options.invalid and 25 or 1 end
    e.luautils.walkAdj=function()return not options.unreachable end
    local animal={class='IsoAnimal',health=1,present=true}
    animal.getSquare=function(self)if self.present and not options.noSquare then return f.origin end end
    animal.isExistInTheWorld=function(self)return self.present and not options.flagFalse end
    f.origin.getAnimals=function()
        f.squareReads=(f.squareReads or 0)+1
        if options.membership=='nil' then return end
        return f.list(options.membership=='exact' and{animal}or options.membership=='other'and{{class='IsoAnimal'}}or{})
    end
    animal.canBeKilledWithoutWeapon=function()return options.noTool==true end
    animal.getHealth=function(self)return self.health end
    animal.getX=function()return 0 end;animal.getY=function()return 0 end
    animal.setHealth=function(self,value)if not options.invincible then self.health=value end end
    animal.killed=function(self,actor)assert(actor==p);f.kills=(f.kills or 0)+1 end
    animal.getBehavior=function()return {setBlockMovement=function(_,value)f.blocked=value end}end
    if options.inventory then
        animal.class='AnimalInventoryItem';animal.getAnimal=function()return {}end
        e.ISKillAnimalInInventory={new=function(_,actor,item)
            assert(actor==p and item==animal);f.inventoryKill=true
            return e.ISBaseTimedAction:new(actor)
        end}
    end
    e.PZSurvivorToolkit.Settings.forceReequip=function()return true end
    local kill=e.require('PZSurvivorToolkit/ActionQueueKillRestoration')
    local callback=e.AnimalContextMenu.onKillAnimalConfirm
    if options.sourceChanged then
        local input=e.getGameFilesInput
        e.getGameFilesInput=function(path)
            local reader=input(path)
            if path~='media/lua/shared/TimedActions/Animals/ISKillAnimal.lua'then return reader end
            local read,extra=reader.readLine,false
            reader.readLine=function(self)
                local line=read(self)
                if line~=nil then return line end
                if not extra then extra=true;return '-- foreign body'end
            end
            return reader
        end
    end
    kill.install()
    assert((e.AnimalContextMenu.onKillAnimalConfirm~=callback)==(not options.sourceChanged),
        'slaughter source gate failed')
    e.AnimalContextMenu:onKillAnimalConfirm({internal=options.no and'NO'or'YES',parent={animal=animal,playerObj=p}})
    local body,equip
    for _,row in ipairs(f.queue.queue)do
        if row.Type=='ISKillAnimal'then body=row end
        if row.Type=='ISEquipWeaponAction'then equip=row end
        assert(row.Type~='ISInventoryTransferAction','native slaughter fetched a bag weapon')
    end
    assert((body~=nil)==(not options.no and not options.unreachable and not options.inventory),'stock slaughter body admission changed')
    if body then assert(body.animal==animal and body.weapon==nil,'stock slaughter target/shape changed')end
    local function receipt(state)
        body.toolkitNativeTransaction,body.toolkitNativeKind=62,body.Type
        for _,callback in ipairs(f.events.OnServerCommand or {})do
            callback('PZSurvivorToolkitActions','State',{protocol=1,player=p:getOnlineID(),transaction=62,kind=body.Type,
                token='00000000-0000-0000-0000-000000000001',state=state})
        end
    end
    local function step()
        local row=assert(f.queue.current)
        if row.Type=='ISQueueActionsAction'then
            row:waitToStart();row:waitToStart()
            if row:waitToStart()then f.advance(30001)end
        end
        f.start(row)
        if row==body then e.PZSurvivorToolkit.ActionQueueLifecycle.started(row);return end
        if row.Type=='ISQueueActionsAction'then row:update();if row.action.forced then f.dispatch(row,'perform')end;return end
        if client then
            if not row.toolkitNativeTransaction then
                f.transaction=(f.transaction or 30)+1;row.toolkitNativeTransaction,row.toolkitNativeKind=f.transaction,row.Type
                f.acknowledge(row,'started')
            end
            assert(row:complete());f.acknowledge(row,'completed')
        end
        f.dispatch(row,'perform')
    end
    f.newTool=f.tool
    f.step,f.receipt,f.body,f.tool,f.primary,f.secondary,f.animal,f.equip=step,receipt,body,tool,primary,secondary,animal,equip
    return f
end
local function drain(f,untilBody)
    for _=1,60 do if not f.queue.current or untilBody and f.queue.current==f.body then return end;f.step()end
    error('slaughter chain failed to settle')
end
local function start(f)
    drain(f,true);f.start(f.body)
    f.env.PZSurvivorToolkit.ActionQueueLifecycle.started(f.body)
    if f.env.isClient()then f.receipt('started')end
end
local function complete(f)
    if f.env.isClient()then assert(f.body:complete());f.receipt('completed')end
    f.dispatch(f.body,'perform');drain(f)
end
for _,client in ipairs({false,true})do
    for _,editor in ipairs({false,true})do
        for _,two in ipairs({false,true})do
            local f=fixture(client,{editor=editor,two=two})
            start(f)
            assert(f.player.primary==f.tool and(not two or f.player.secondary==f.tool),'native slaughter grip was changed')
            complete(f)
            assert(f.kills==1 and f.animal.health==0,'slaughter was replayed or target survived')
            assert(f.player.primary==f.primary and f.player.secondary==f.secondary,'paid slaughter lost original grip')
            assert(f.tool.container==f.inventory,'pocket slaughter weapon moved containers')
            assert(not f.squareReads,'fast native presence unexpectedly scanned square animals')
        end
    end
    for _,options in ipairs({{held=true},{noTool=true},{invincible=true},{sourceChanged=true}})do
        local f=fixture(client,options);start(f);complete(f)
        local expected=options.noTool and f.primary or f.tool
        assert(f.player.primary==expected,'unsupported/unpaid slaughter manufactured hand restoration')
        if options.invincible then assert(f.animal.health==1,'invincible test unexpectedly paid')end
    end
    for _,membership in ipairs({'exact','other','empty','nil'})do
        local f=fixture(client,{flagFalse=true,membership=membership})
        start(f);complete(f)
        assert(f.squareReads==1,'square animal identity fallback was repeated after Started')
        assert(f.player.primary==(membership=='exact'and f.primary or f.tool),
            'square presence fallback accepted missing/replacement identity or rejected the exact animal')
    end
    local noSquare=fixture(client,{flagFalse=true,membership='exact',noSquare=true})
    start(noSquare);complete(noSquare)
    assert(not noSquare.squareReads and noSquare.player.primary==noSquare.tool,'nil native square acquired slaughter return')
    -- A different tool at Started cannot earn a return, even if the original
    -- grip is back by the time the native action completes.
    for _,two in ipairs({false,true})do
        local changed=fixture(client,{two=two})
        local hand=two and 'secondary' or 'primary'
        local other=changed.newTool(3806,changed.tool:getFullType(),changed.inventory)
        changed.afterEquip(changed.tool,function()changed.player[hand]=other end)
        start(changed)
        assert(changed.player[hand]==other,'tool substitution did not reach slaughter start')
        changed.player[hand]=changed.tool
        complete(changed)
        assert(changed.kills==1 and changed.player.primary==changed.tool
            and changed.player.secondary==(two and changed.tool or changed.secondary),
            'temporary '..hand..' substitution earned slaughter restoration')
    end
    local stopped=fixture(client);start(stopped)
    stopped.body:forceStop();stopped.stop(stopped.body,client);if client then stopped.receipt('canceled')end;drain(stopped)
    assert(stopped.player.primary==stopped.tool and not stopped.kills,'interrupted slaughter earned return or killed animal')
    local explicit=fixture(client);start(explicit)
    explicit.env.ISInventoryPaneContextMenu.OnPrimaryWeapon({explicit.tool},0)
    complete(explicit)
    assert(explicit.player.primary==explicit.tool,'slaughter return overrode newer explicit hand intent')
    local foreignEquip=fixture(client)
    local equipComplete=foreignEquip.equip.complete
    foreignEquip.equip.complete=function(action,...)return equipComplete(action,...)end
    drain(foreignEquip,true)
    assert(not foreignEquip.body.action and not foreignEquip.kills and foreignEquip.player.primary==foreignEquip.tool,
        'foreign pending equip admitted a native slaughter result or hand return')
    local changed=fixture(client);start(changed)
    local other={};for key,value in pairs(changed.animal)do other[key]=value end
    changed.body.animal=other;complete(changed)
    assert(changed.player.primary==changed.tool and changed.animal.health==1,'replacement animal paid original slaughter')
    local invalid=fixture(client,{invalid=true});start(invalid)
    assert(not invalid.body:isValid(),'out-of-range slaughter unexpectedly valid')
    invalid.body:forceStop();invalid.stop(invalid.body,client)
    if client then invalid.receipt('canceled')end;drain(invalid)
    assert(not invalid.kills and invalid.player.primary==invalid.tool,'invalid slaughter acquired a result or return')
    local foreign=fixture(client);start(foreign)
    foreign.body.kill=function(action)action.animal:setHealth(0)end
    complete(foreign)
    assert(foreign.player.primary==foreign.tool,'foreign per-instance slaughter body earned a return')
    local hands=fixture(client);start(hands);hands.player.primary=hands.primary;complete(hands)
    assert(hands.player.primary==hands.primary and hands.player.secondary==hands.secondary,'changed grip was overwritten')
end
for _,options in ipairs({{no=true},{unreachable=true}})do
    local f=fixture(false,options);drain(f)
    assert(not f.kills and f.player.primary==(options.no and f.primary or f.tool),'missing native body acquired restoration')
end
do
    local f=fixture(false,{inventory=true})
    assert(f.inventoryKill and f.player.primary==f.primary and f.player.secondary==f.secondary,
        'inventory animal confirmation acquired world slaughter preparation')
end
-- Dead state may replicate after Done. Preserve the existing shared wait;
-- authenticate only the original reference, without replaying native kill.
do
    local f=fixture(true);start(f);f.receipt('completed');f.dispatch(f.body,'perform')
    local command=assert(f.queue.current)
    assert(command.Type=='ISQueueActionsAction'and command:waitToStart()and command:waitToStart(),'Host slaughter did not await replicated death')
    f.animal.health=0;f.animal.present=false;drain(f)
    assert(f.player.primary==f.primary and not f.kills,'late dead state lost return or replayed slaughter')
end
-- Synchronous SP completion with no dead state is a definitive failure;
-- independent queue work must not wait for an impossible replication update.
do
    local f=fixture(false,{invincible=true});start(f);f.dispatch(f.body,'perform')
    local command=assert(f.queue.current)
    assert(command.Type=='ISQueueActionsAction'and command:waitToStart()and not command:waitToStart(),
        'unpaid synchronous slaughter delayed independent work')
    drain(f)
    assert(f.animal.health==1 and f.player.primary==f.tool,'unpaid SP result earned a return')
end
-- A completed Host receipt alone cannot pay for an unobserved disappearance.
do
    local f=fixture(true);start(f);f.animal.present=false
    f.receipt('completed');f.dispatch(f.body,'perform');drain(f)
    assert(f.animal.health==1 and f.player.primary==f.tool,'missing Host replica was mistaken for successful slaughter')
end
if TestCoverage then TestCoverage('source-contract','passed')end
