-- Actual Workshop alarm submenu, native transfer/callbacks and Toolkit restoration.
-- Java/server inventory delivery and UI objects are modeled; no live Host claim.
local checks={'radial-contract'}
if not NativeActionRoot or not SmartRadialAlarmSource then
    for _,id in ipairs(checks)do
        if TestCoverage then TestCoverage(id,'skipped','Native and Smart Radial Workshop sources are required.')end
    end
    return
end
local create=assert(loadfile(ProjectRoot..'/tests/support/borrowing_composition.lua'))()
local labels={set='IGUI_SetAlarm',enable='UI_Alarm UI_On',disable='UI_Alarm UI_Off',stop='ContextMenu_StopAlarm'}
local function setup(client,location,queueEnabled)
    local dialogs={}
    local f=create(client,{queue=queueEnabled,alarm=true,activeMods={SmartRadialMenu=true},
        externalSources={SRMSliceActions={mod='SmartRadialMenu',path='media/lua/client/SRMSliceActions.lua',source=SmartRadialAlarmSource}},
        carried=location~='shelf',anchored=location=='shelf',
        beforeQueueLoad=function(e,native,nativeFunction)
            native('shared/TimedActions/ISStopAlarmClockAction.lua')
            for _,name in ipairs({'onSetAlarm','onStopAlarm','onMoveItemsTo'})do
                nativeFunction('client/ISUI/ISInventoryPaneContextMenu.lua','ISInventoryPaneContextMenu.'..name..' = function(')
            end
            e.ISAlarmClockDialog={new=function(_,_,_,_,_,_,item)
                local modal={alarm=item,initialise=function()end,addToUIManager=function()end}
                dialogs[#dialogs+1]=modal;return modal
            end}
            e.JoypadState={players={}}
        end})
    local e=f.env
    f.inventory.containsRecursive=function(_,item)
        local container=item:getContainer()
        return container and container:isInCharacterInventory(f.player)or false
    end
    if location=='shelf'then
        local loot=e.getPlayerLoot()
        loot.backpacks={{inventory=f.source}};e.getPlayerLoot=function()return loot end
    end
    e.SRMRadialMenu={Textures={},playerNotAvailable=function()return false end,colorText=function(value)return value end}
    e.SRMRecipeUtils={addRecipeSlicesToSubmenu=function()end}
    e.Colors={White={}}
    local chunk=assert(loadstring(SmartRadialAlarmSource,'@media/lua/client/SRMSliceActions.lua'))
    setfenv(chunk,e);chunk() -- Keep the complete upstream builder and its private helpers.
    f.player.isEquipped=function(_,item)return f.player.primary==item or f.player.secondary==item end
    f.player.isPrimaryHandItem=function(_,item)return f.player.primary==item end
    f.player.isSecondaryHandItem=function(_,item)return f.player.secondary==item end
    f.player.getBodyDamage=function()return {getBodyPart=function()return {
        getPain=function()return 0 end,isDeepWounded=function()return false end,getFractureTime=function()return 0 end,getSplintFactor=function()return 1 end}end}end
    local function clock(id,set,ringing,container)
        local item=f.tool(id,'Base.AlarmClock2',container or (location=='root'and f.inventory or f.source))
        item.class='AlarmClock';item.alarmSet=set;item.ringing=ringing;item.synced=0;item.stopped=0
        item.isAlarmSet=function(self)return self.alarmSet end
        item.setAlarmSet=function(self,value)self.alarmSet=value end
        item.isRinging=function(self)return self.ringing end
        item.stopRinging=function(self)self.ringing=false;self.stopped=self.stopped+1 end
        item.syncAlarmClock=function(self)self.synced=self.synced+1 end
        item.syncStopRinging=function(self)self.synced=self.synced+1 end
        item.getAlarmSquare=function()return f.player.square end
        item.isInPlayerInventory=function(self)return self.container:isInCharacterInventory(f.player)end
        item.getClothingItemExtraOption=function()end
        item.getReplaceOnUse=function()end;item.getReplaceType=function()end;item.getScriptItem=function()end
        return item
    end
    local function menu(item,items)
        local slices={}
        local submenu={addSlice=function(_,label,_,callback,sliceItem)
            slices[label:match('^[^\n]+')]={callback=callback,item=sliceItem}
        end}
        local parent={createSubMenu=function(_,callback)callback(submenu)end}
        e.SRMRadialMenu.alarmAction(f.player,item,parent,nil,items or {item})
        return slices
    end
    local function drain(untilAction)
        local limit=0
        while #f.queue.queue>0 and (not untilAction or f.queue.current~=untilAction)do
            limit=limit+1;assert(limit<20,'unexpected radial/restore queue loop')
            local action=assert(f.queue.current)
            if not action.action.started then
                if action.Type=='ISQueueActionsAction'and action:waitToStart()then
                    assert(not action:waitToStart(),'return command started before its native receipt gate')
                end
                f.start(action)
                if action.Type=='ISQueueActionsAction'then
                    action:update();assert(action.action.forced,'settled radial command did not complete')
                end
            end
            if action.Type=='ISInventoryTransferAction'then f.deliver(action)end
            if client and (action.Type=='ISStopAlarmClockAction'or action.Type=='ISEquipWeaponAction')then
                -- The native complete runs on the authority. Model that delivery
                -- separately; client perform itself never gets this effect.
                assert(action:complete())
            end
            f.dispatch(action,'perform')
            if client and action.Type=='ISStopAlarmClockAction'then
                local gate=f.queue.current
                if gate and gate.Type=='ISQueueActionsAction'then
                    assert(gate:waitToStart()and gate:waitToStart()and action.alarm.container==f.inventory,
                        'Host cleanup must wait for the terminal native stop receipt')
                end
                f.acknowledge(action,'completed')
            end
        end
    end
    local function idle()
        for _=1,4 do
            for _,callback in ipairs(f.events.OnPlayerUpdate or {})do callback(f.player)end
            drain()
        end
    end
    return f,clock,menu,drain,idle,dialogs
end
local function run(client,location,choice,queueEnabled)
    local f,clock,menu,drain,idle,dialogs=setup(client,location,queueEnabled)
    local set=choice=='disable'or choice=='stop'
    local item=clock(701,set,choice=='stop')
    local slices=menu(item)
    assert(slices[labels.set]and slices[labels.enable]and slices[labels.disable])
    assert((slices[labels.stop]~=nil)==(choice=='stop'),'Stop slice must require a ringing clock')
    slices[labels[choice]].callback()
    local pickup=f.queue.queue[1]
    if location~='root'then
        assert(pickup and pickup.Type=='ISInventoryTransferAction'and pickup.item==item
            and pickup.srcContainer==f.source and pickup.destContainer==f.inventory and pickup.onCompleteFunc,
            'actual radial choice must enqueue its ordinary transfer with custom completion callback')
        assert(#dialogs==0 and item.alarmSet==set and item.ringing==(choice=='stop'),
            'radial callback mutated an item before inventory delivery')
    else
        assert(choice=='stop'and pickup.Type=='ISStopAlarmClockAction'or not pickup,
            'root clock acquired an unnecessary pickup')
    end
    drain()
    if choice=='set'then assert(#dialogs==1 and dialogs[1].alarm==item,'Set must open the exact native dialog')
    elseif choice=='enable'then assert(item.alarmSet and item.synced==1,'Enable must change/sync once')
    elseif choice=='disable'then assert(not item.alarmSet and item.synced==1,'Disable must change/sync once')
    else assert(not item.ringing and item.stopped==1 and item.synced==1,'Stop must complete/sync once')end
    idle()
    local returns=choice=='stop'and location~='root'
    assert(item.container==(returns and f.source or f.inventory),
        'unexpected Toolkit radial '..choice..' outcome at '..location)
    assert(#f.effects==(location=='root'and 0 or returns and 2 or 1),'pickup/return effects repeated or missing')
    if client and choice=='stop'then
        local debt
        for _,effect in ipairs(f.effects)do if effect.destination==f.source then debt=effect end end
        assert(location=='root'or debt,'Host receipt did not release the exact earned return')
    end
    assert(f.player.primary==nil and f.player.secondary==nil,'alarm choice changed hands')
end
for _,client in ipairs({false,true})do
    for _,location in ipairs({'bag','shelf','root'})do
        for _,choice in ipairs({'set','enable','disable','stop'})do
            for _,queueEnabled in ipairs({false,true})do run(client,location,choice,queueEnabled)end
        end
    end
end
if TestCoverage then TestCoverage('radial-contract','passed')end
local function borrowClock(f,menu,item)
    menu(item)[labels.stop].callback()
    local pickup=assert(f.queue.current)
    f.start(pickup);f.deliver(pickup);f.dispatch(pickup,'perform')
    assert(f.queue.current.Type=='ISStopAlarmClockAction'and item.container==f.inventory)
end

-- Filtering is upstream behavior: no-op enable/disable never fetch a clock,
-- and Stop deduplicates only the ringing members of an actual group.
for _,client in ipairs({false,true})do
    do
        for _,choice in ipairs({'enable','disable'})do
            local f,clock,menu,drain,idle=setup(client,'bag')
            local noOp=clock(711,choice=='enable',false)
            menu(noOp)[labels[choice]].callback()
            drain();idle()
            assert(noOp.container==f.source and #f.effects==0 and noOp.synced==0,
                'upstream no-op choice fetched or modified an already matching clock')
        end
        local f,clock,menu,drain,idle=setup(client,'bag')
        local ringing,quiet=clock(712,true,true),clock(713,false,false)
        menu(ringing,{ringing,quiet,ringing})[labels.stop].callback()
        drain();idle()
        assert(ringing.container==f.source and quiet.container==f.source and #f.effects==2
            and ringing.stopped==1 and quiet.stopped==0 and quiet.synced==0,
            'group Stop must fetch/stop/return only the unique ringing clock')
        f,clock,menu,drain,idle=setup(client,'shelf')
        f.env.getPlayerLoot().backpacks={}
        local hidden=clock(714,true,true)
        menu(hidden)[labels.stop].callback()
        drain();idle()
        assert(hidden.container==f.inventory and #f.effects==1 and hidden.stopped==1,
            'closed source must preserve the paid stop without inventing an accessible return')
        f,clock,menu,drain,idle=setup(client,'shelf')
        local closing=clock(715,true,true)
        borrowClock(f,menu,closing)
        f.env.getPlayerLoot().backpacks={}
        drain();idle()
        assert(closing.container==f.inventory and #f.effects==1 and closing.stopped==1,
            'source closed after pickup must not receive a late clock return')
    end
end
-- Reenter on the destination lookup after the initial capacity check.
local function duringLookup(source,callback)
    local room,exists=source.hasRoomFor,source.isExistYet
    source.hasRoomFor=function(self,...)
        self.hasRoomFor=room
        self.isExistYet=function(container)
            container.isExistYet=exists
            callback()
            return exists(container)
        end
        return room(self,...)
    end
end

-- A later explicit native menu command owns the same clock. Automatic cleanup
-- must not run in front of that pending choice or steal its exact item.
for _,client in ipairs({false,true})do
    for _,editor in ipairs({false,true})do
        for _,choice in ipairs({'equip','move','reselect'})do
            local f,clock,menu,drain,idle=setup(client,'bag',editor)
            local item=clock(721,true,true)
            borrowClock(f,menu,item)
            local _,destination=f.createCarriedBag(9002)
            local manual
            if choice=='move'then
                f.env.ISInventoryPaneContextMenu.onMoveItemsTo({item},destination,0)
            else
                local selected=choice=='reselect'and clock(723,false,false,f.inventory)or item
                f.env.ISInventoryPaneContextMenu.OnPrimaryWeapon({selected},0)
                manual=f.queue.queue[#f.queue.queue]
                assert(manual.Type=='ISEquipWeaponAction'and manual.item==selected)
                if choice=='reselect'then
                    duringLookup(f.source,function()manual.item=item end)
                end
            end
            local tailItem=f.book(722,f.inventory)
            f.env.ISInventoryPaneContextMenu.readItem(tailItem,0)
            local tail=f.queue.queue[#f.queue.queue]
            assert(tail.Type=='ISReadABook','native independent reading tail missing')
            drain();idle()
            assert(item.container==(choice=='move'and destination or f.inventory)
                and f.player.primary==(manual and item or nil)
                and item.stopped==1 and #f.effects==(choice=='move'and 2 or 1)
                and tailItem.container==f.inventory and #f.queue.queue==0,
                'radial return stole an exact clock from its later explicit native command or blocked the tail')
            if not client then assert(f.player.readCount==1,'independent reading tail did not complete once')end
        end
    end
end
-- An alternate object for the same ID and type is a valid pending
-- reference only on Host. Inspect the result before the next equip starts.
for _,client in ipairs({false,true})do
    local f,clock,menu,drain=setup(client,'bag',true)
    local item=clock(725,true,true)
    borrowClock(f,menu,item)
    f.env.ISInventoryPaneContextMenu.OnPrimaryWeapon({item},0)
    local manual=f.queue.queue[#f.queue.queue]
    assert(manual.Type=='ISEquipWeaponAction'and manual.item==item)
    manual.item=setmetatable({},{__index=item})
    drain(manual)
    assert(f.queue.current==manual and item.stopped==1 and item.container==(client and f.inventory or f.source),
        'radial cleanup confused a Host clock reference with a different SP object')
end

-- The loot panel can close after its container list has been read.
for _,client in ipairs({false,true})do
    local f,clock,menu,drain,idle=setup(client,'shelf')
    local item=clock(724,true,true)
    borrowClock(f,menu,item)
    local loot=f.env.getPlayerLoot()
    duringLookup(f.source,function()loot.backpacks={}end)
    drain();idle()
    assert(#loot.backpacks==0 and item.container==f.inventory and item.stopped==1 and #f.effects==1,
        'clock returned to a shelf closed during destination lookup')
end
print('PASS actual Smart Radial alarm builder/callbacks: Toolkit returns Stop only; other choices retain the clock')
