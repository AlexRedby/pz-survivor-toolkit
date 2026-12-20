-- Actual Workshop selection/producer/action and native transfer/equip callbacks.
-- Engine identity/inventory and lifecycle delivery remain offline doubles.
if not NativeActionRoot then
    if TestCoverage then TestCoverage('source-contract','skipped','New Music disassembly requires native game Lua.')end
    return
end
local create=assert(loadfile(ProjectRoot..'/tests/support/borrowing_composition.lua'))()
local originalContains=string.contains
string.contains=originalContains or function(value,part)return value:find(part,1,true)~=nil end
local sources={
    ['ui/shared/NMContextMenusBootstrap']={source=NewMusicBootstrapSource,filename=NewMusicBootstrapSourcePath,
        path='media/lua/client/ui/shared/NMContextMenusBootstrap.lua',mod='NewMusic'},
    ['ui/shared/NMContextMenusHelpers']={source=NewMusicContextHelpersSource,filename=NewMusicContextHelpersSourcePath,
        path='media/lua/client/ui/shared/NMContextMenusHelpers.lua',mod='NewMusic'},
    ['slot/NMDeviceDisassembly']={source=NewMusicDisassemblySource,filename=NewMusicDisassemblySourcePath,
        path='media/lua/shared/slot/NMDeviceDisassembly.lua',mod='NewMusic'},
    ['timedactions/NMDisassembleDeviceAction']={source=NewMusicDisassemblyActionSource,filename=NewMusicDisassemblyActionSourcePath,
        path='media/lua/client/timedactions/NMDisassembleDeviceAction.lua',mod='NewMusic'},
}
local available=NewMusicBootstrapSource and NewMusicContextHelpersSource and NewMusicDisassemblySource and NewMusicDisassemblyActionSource
local function fixture(editor,upstream,client,pocket,beforeInstall)
    local f=create(client,{p4=false,carried=true,queue=editor,
        cleanUISelectorSource=CleanUIInventoryPaneSource,cleanUIContextSource=CleanUIInventoryContextMenuSource,externalSources=upstream and sources or {},
        activeMods=upstream and {NewMusic=true}or {},beforeQueueLoad=function(e,native,nativeFunction)
            e.triggerEvent=function()end;e.sendEquip=function()end
            e.ISMoveableSpriteProps={}
            if not CleanUIInventoryContextMenuSource then
                nativeFunction('client/ISUI/ISInventoryPaneContextMenu.lua','ISInventoryPaneContextMenu.wearItem = function(')
            end
            if upstream then
                e.require('ui/shared/NMContextMenusBootstrap')
                e.require('slot/NMDeviceDisassembly')
                e.require('timedactions/NMDisassembleDeviceAction')
                e.require('ui/shared/NMContextMenusHelpers')
            end
        end})
    local e,p,t=f.env,f.player,f.env.PZSurvivorToolkit
    e.require('PZSurvivorToolkit/ActionQueueTidyIntent')
    local scrap=e.require('PZSurvivorToolkit/ActionQueueWorldScrap')
    local before=e.NMContextMenusEnv and e.NMContextMenusEnv.queueDeviceDisassembleAction
    if beforeInstall then beforeInstall(e.NMContextMenusEnv,scrap.installMusicDisassembly) end
    scrap.installMusicDisassembly()
    if not upstream then
        assert(not e.NMContextMenusEnv and not e.NMDisassembleDeviceAction,
            'absent New Music must not fabricate upstream callbacks or actions')
        return f
    end
    assert(e.NMContextMenusEnv.queueDeviceDisassembleAction~=before,'real New Music producer was not bound')
    local previous=f.tool(1901,'Base.Pen',f.inventory)
    local secondary=f.tool(1902,'Base.Pencil',f.inventory)
    local decoy=not pocket and f.tool(1904,'Base.Screwdriver',f.inventory)or nil
    local selected=f.tool(1903,'Base.Screwdriver',pocket and f.inventory or f.source)
    decoy=decoy or f.tool(1904,'Base.Screwdriver',f.inventory)
    for _,item in ipairs({selected,decoy})do
        item.hasTag=function(_,tag)return tag==e.ItemTag.SCREWDRIVER end
    end
    p.primary,p.secondary=previous,secondary
    p.getDisplayName=function()return 'Fixture Survivor'end
    p.isEquipped=function(self,item)return self.primary==item or self.secondary==item end
    p.getWornItems=function()return {size=function()return 0 end,contains=function()return false end,getItem=function()end}end
    -- Java recursive search retains source insertion order. Both candidates
    -- match equally; only the returned exact item belongs to this operation.
    f.inventory.getFirstTagEvalRecurse=function(root,tag,predicate)
        local function visit(container)
            local items=container:getItems()
            for i=0,items:size()-1 do
                local item=items:get(i)
                if item.hasTag and item:hasTag(tag)and predicate(item)then return item end
                if e.instanceof(item,'InventoryContainer')then
                    local found=visit(item:getInventory());if found then return found end
                end
            end
        end
        return visit(root)
    end
    local device=f.tool(1905,'NewMusic.NM_WalkmanBlue',f.inventory)
    local state={deviceUUID='fixture-device',isOn=true}
    e.NMDeviceProfiles={getForItem=function(item)if item==device then return {deviceType='walkman'}end end}
    e.NMDeviceState={ensure=function()return state end,peek=function()return state end}
    e.NMCore={NetModule='NewMusic',itemId=function(item)return item:getID()end,
        isMPClientRuntime=function()return client==true end}
    local rpc={}
    e.sendClientCommand=function(actor,module,command,args)
        assert(actor==p and module=='NewMusic'and command=='device_disassemble'and args.itemId==device:getID())
        rpc[#rpc+1]=args
    end
    f.rpc,f.client,f.pocket=rpc,client==true,pocket==true
    e.Perks={Electrical='Electrical',MetalWelding='MetalWelding'}
    e.ZombRand=function()return 0 end
    local outputs={}
    e.NMWorldItemVisuals={addItemWithVisual=function(inventory,fullType)
        assert(inventory==f.inventory);outputs[#outputs+1]=fullType
        return f.tool(2000+#outputs,fullType,inventory)
    end}
    f.selected,f.decoy,f.device,f.secondary,f.previous=selected,decoy,device,secondary,previous
    f.outputs,f.deviceState=outputs,state
    assert(e.NMDeviceDisassembly.resolveScrewdriver(p)==selected,'actual Workshop selector did not choose expected exact screwdriver')
    return f
end
-- Missing optional source remains a normal runtime configuration. A complete
-- external-source run below is explicitly skipped rather than fabricated.
for _,editor in ipairs({true,false})do fixture(editor,false)end
if not available then
    string.contains=originalContains
    if TestCoverage then TestCoverage('source-contract','skipped','Workshop New Music input required: --newmusic-source effective content root.')end
    return
end
local function drive(f,untilAction)
    for iteration=1,40 do
        local action=f.queue.current
        if not action or action==untilAction then return end
        if action.Type=='ISInventoryTransferAction'then
            assert(action:isValid(),'unexpected invalid native transfer')
        end
        f.start(action)
        if f.client and action.Type=='ISUnequipAction'then
            f.specialTransaction=(f.specialTransaction or 10)+1
            action.toolkitNativeTransaction,action.toolkitNativeKind=f.specialTransaction,action.Type
            f.acknowledge(action,'started')
        end
        if action.Type=='ISQueueActionsAction'then
            action:update()
            assert(action.action.forced,'cleanup did not finish its native command')
        end
        if f.client and action.Type=='ISInventoryTransferAction'and not action.dontAdd then f.deliver(action)end
        if f.client and action.Type=='ISReadABook'then assert(action:complete())end
        if f.client and (action.Type=='ISEquipWeaponAction'or action.Type=='ISUnequipAction')then
            local ok=action:complete();f.acknowledge(action,ok and 'completed'or'rejected')
        end
        f.dispatch(action,'perform')
    end
    error('New Music restoration did not settle')
end
-- A rejected install must be retryable. Even after installation a replacement
-- selector owns its own tools, including when it forwards to the original.
do
    local f=fixture(true,true,false,false,function(env,install)
        local original=env.queueDeviceDisassembleAction
        local function foreign(...) return original(...) end
        env.queueDeviceDisassembleAction=foreign
        install()
        assert(env.queueDeviceDisassembleAction==foreign,'wrapped a foreign menu callback')
        env.queueDeviceDisassembleAction=original
        local file=sources['slot/NMDeviceDisassembly']
        file.source=NewMusicDisassemblySource..'\n-- unreviewed selector revision'
        install()
        file.source=NewMusicDisassemblySource
        assert(env.queueDeviceDisassembleAction==original,'accepted modified Workshop selector source')
    end)
    local selector=f.env.NMDeviceDisassembly
    local resolve=selector.resolveScrewdriver
    selector.resolveScrewdriver=function(...) return resolve(...) end
    f.env.NMContextMenusEnv.queueDeviceDisassembleAction(f.player,f.device)
    drive(f)
    assert(f.device.container==nil and #f.outputs>0 and f.player.primary==f.selected
        and f.selected.container==f.inventory and f.decoy.container==f.inventory,
        'a replacement selector must keep native disassembly without Toolkit returning its tool')
end
for _,editor in ipairs({true,false})do
for _,scenario in ipairs({{}, {later='replacement'}, {later='selected'}, {later='selected-early'}, {later='selected-primary-early'}, {pocket=true},
    {client=true}, {client=true,later='selected'}, {client=true,later='selected-early'}, {client=true,later='selected-primary-early'}})do
    local later=scenario.later
    local f=fixture(editor,true,scenario.client,scenario.pocket);local e,p,q=f.env,f.player,f.queue
    e.NMContextMenusEnv.queueDeviceDisassembleAction(p,f.device)
    local body,pickup,equip
    for _,action in ipairs(q.queue)do
        if action.Type=='NMDisassembleDeviceAction'then body=action end
        if action.Type=='ISInventoryTransferAction'and action.destContainer==f.inventory then pickup=action end
        if action.Type=='ISEquipWeaponAction'then equip=action end
    end
    assert(body and equip and equip.item==f.selected and (scenario.pocket and not pickup
        or pickup and pickup.item==f.selected and body.toolkitQueueOperation==pickup.toolkitQueueOperation)
        and body.toolkitQueueOperation==equip.toolkitQueueOperation,
        'actual producer lost exact tool selection or preparation ownership')
    local keepSelected=later=='selected'or later=='selected-early'or later=='selected-primary-early'
    local replacement=keepSelected and f.selected or later=='replacement'and f.tool(1906,'Base.Hammer',f.inventory)or nil
    if later=='selected'then
        -- The original pickup has already completed. This explicit hand change
        -- needs no duplicate fetch from the screwdriver's old bag.
        drive(f,body)
        e.ISInventoryPaneContextMenu.OnSecondWeapon({replacement},0)
    elseif later=='selected-early'then e.ISInventoryPaneContextMenu.OnSecondWeapon({replacement},0)
    elseif later=='selected-primary-early'then e.ISInventoryPaneContextMenu.OnPrimaryWeapon({replacement},0)
    elseif later then e.ISInventoryPaneContextMenu.OnPrimaryWeapon({replacement},0)end
    local book=f.book(1907,f.inventory)
    e.ISInventoryPaneContextMenu.readItem(book,0)
    local tail=q.queue[#q.queue]
    drive(f,body)
    assert(p.primary==f.selected and f.selected.container==f.inventory and f.decoy.container==f.inventory,
        'borrowed selected tool was not equipped independently of its equal decoy')
    f.start(body)
    assert(body.screwdriver==(scenario.pocket and f.selected or f.decoy)and body:isValid(),
        'body must re-resolve the equal pocket decoy without changing the originally borrowed tool')
    f.dispatch(body,'perform')
    drive(f,tail)
    if f.client then
        assert(#f.rpc==1 and f.device.container==f.inventory and #f.outputs==0,
            'actual Host branch did not submit the exact device RPC independently of local loot')
    else
        assert(f.device.container==nil and f.deviceState.isOn==false and #f.outputs>0,
            'actual Workshop perform did not dismantle the selected device')
    end
    local retained=keepSelected or scenario.pocket
    assert(f.selected.container==(retained and f.inventory or f.source)and f.decoy.container==f.inventory,
        'cleanup lost the selected screwdriver, later tool intent or moved its equal decoy '..tostring(editor)..'/'..tostring(later)..'/'..tostring(f.client)..'/'..tostring(scenario.pocket)..' tool='..tostring(f.selected.container and f.selected.container.kind)..' primary='..tostring(p.primary and p.primary:getID()))
    assert(p.primary==(later=='selected-primary-early'and f.selected or not keepSelected and replacement or scenario.pocket and f.selected or nil)
        and p.secondary==(keepSelected and later~='selected-primary-early'and f.selected or f.secondary),
        'New Music tool release lost later explicit equipment or unrelated secondary')
    local movements=0
    for _,effect in ipairs(f.effects)do
        assert(effect.item~=f.decoy,'equal unborrowed screwdriver was transferred')
        if effect.item==f.selected then movements=movements+1 end
    end
    assert(movements==(scenario.pocket and 0 or retained and 1 or 2),
        'borrowed screwdriver pickup/return was skipped, replayed or overrode later equipment')
    drive(f)
    assert(p.readItem==book and p.readCount==1 and not q.current,
        'independent reading tail was skipped or replayed '..tostring(editor)..'/'..tostring(later)..'/'..tostring(f.client)..' current='..tostring(q.current and q.current.Type)..' read='..tostring(p.readItem and p.readItem:getID())..' count='..tostring(p.readCount))
end
end
string.contains=originalContains
if TestCoverage then TestCoverage('source-contract','passed')end
print('PASS New Music actual device producer: exact borrowed tool return, equal decoy, later equipment and editor modes')
