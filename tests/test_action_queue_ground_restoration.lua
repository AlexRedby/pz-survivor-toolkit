-- Installed cursor and timed-action bodies run unchanged. Inventory storage,
-- terrain sprites and Host transport remain explicit offline Java boundaries.
if not NativeActionRoot then
    if TestCoverage then TestCoverage('source-contract','skipped','Ground restoration requires --game or --native-action-root.')end
    return
end
local create=assert(loadfile(ProjectRoot..'/tests/support/borrowing_composition.lua'))()
local function text(path)
    if NativeReadText then return NativeReadText(path):gsub('\r','')end
    local file=assert(io.open(path));local value=file:read('*a');file:close();return value:gsub('\r','')
end
local shovelScript=assert(text(NativeActionRoot..'/../scripts/generated/items/weapon.txt'):match('item Shovel%s*(%b{})'))
assert(shovelScript:find('TwoHandWeapon = true',1,true)and shovelScript:find('base:takedirt',1,true),
    'native two-handed ground shovel script contract changed')
local sackScript=assert(text(NativeActionRoot..'/../scripts/generated/items/container.txt'):match('item EmptySandbag%s*(%b{})'))
assert(sackScript:find('ItemType = base:container',1,true)and sackScript:find('base:holddirt',1,true),
    'native empty ground sack script contract changed')
local drainables=text(NativeActionRoot..'/../scripts/generated/items/drainable.txt')
for _,kind in ipairs({'Dirtbag','Sandbag','Gravelbag'})do
    local block=assert(drainables:match('item '..kind..'%s*(%b{})'))
    assert(block:find('ItemType = base:drainable',1,true)and block:find('UseDelta = 0.25',1,true),
        'native ground sack dose/identity contract changed')
end
local function prep(options)
    options=options or {}
    local controls={enabled=true,force=options.force==true}
    local f=create(options.client==true,{p4=false,carried=true,queue=options.editor~=false,
        cleanUISelectorSource=CleanUIInventoryPaneSource,cleanUIContextSource=CleanUIInventoryContextMenuSource,
        beforeQueueLoad=function(e,native,nativeFunction)
            e.triggerEvent=function()end;e.sendEquip=function()end
            e.PZSurvivorToolkit.Settings.automaticRestoration=function()return controls.enabled end
            e.PZSurvivorToolkit.Settings.forceReequip=function()return controls.force end
            nativeFunction('client/ISUI/ISWorldObjectContextMenu.lua','function ISWorldObjectContextMenu.transferIfNeeded(')
            nativeFunction('client/ISUI/ISWorldObjectContextMenu.lua','ISWorldObjectContextMenu.equip = function(')
            if not CleanUIInventoryContextMenuSource then
                nativeFunction('client/ISUI/ISInventoryPaneContextMenu.lua','ISInventoryPaneContextMenu.wearItem = function(')
            end
            e.ISMoveableSpriteProps={}
            native('server/BuildingObjects/ISBuildingObject.lua')
            native('server/BuildingObjects/ISShovelGroundCursor.lua')
            native('shared/BuildingObjects/TimedActions/ISShovelGround.lua')
            -- Model the marker shipped only with the native AddItem bridge.
            e.ISShovelGround.toolkitGroundResults=true
        end})
    local e,p=f.env,f.player
    f.client=options.client==true;f.controls=controls
    e.require('PZSurvivorToolkit/ActionQueueTidyIntent')
    local scrap=e.require('PZSurvivorToolkit/ActionQueueWorldScrap')
    local primary=f.tool(2101,'Base.Pen',f.inventory)
    local secondary=not options.emptySecondary and f.tool(2102,'Base.Pencil',f.inventory)or nil
    local shovel=f.tool(2103,'Base.Shovel',options.grip and f.inventory or f.source)
    shovel.class='HandWeapon';shovel.getCategory=function()return 'Weapon'end
    shovel.isTwoHandWeapon=function()return true end;shovel.getSwingAnim=function()return 'Shovel'end
    shovel.hasTag=function(_,tag)return tag==e.ItemTag.TAKE_DIRT end
    local groundType=options.kind or 'dirt'
    local fullTypes={dirt='Base.Dirtbag',sand='Base.Sandbag',gravel='Base.Gravelbag',clay='Base.Claybag'}
    local fullType=fullTypes[groundType]
    local function fillable(item,used)
        item.used=used
        item.getCurrentUsesFloat=function(self)return self.used end;item.getUseDelta=function()return 0.25 end
        item.setUsedDelta=function(self,value)self.used=value;f.fillPayments=(f.fillPayments or 0)+1 end
        return item
    end
    local sack=fillable(f.tool(2104,options.partial and fullType or 'Base.EmptySandbag',
        options.heldSack and f.inventory or f.source),options.partial and 0.25 or 0)
    sack.class=options.partial and 'DrainableComboItem'or'InventoryContainer'
    sack.hasTag=function(_,tag)return not options.partial and tag==e.ItemTag.HOLD_DIRT end
    sack.getInventory=function()return {isEmpty=function()return true end}end
    if options.grip=='primary'then primary=shovel elseif options.grip=='secondary'then secondary=shovel
    elseif options.grip=='both'then primary,secondary=shovel,shovel end
    if options.heldSack then secondary=sack end
    p.primary,p.secondary=primary,secondary
    p.isEquipped=function(self,item)return self.primary==item or self.secondary==item end
    p.isPrimaryHandItem=function(self,item)return self.primary==item end
    p.isSecondaryHandItem=function(self,item)return self.secondary==item end
    p.removeFromHands=function(self,item)if self.primary==item then self.primary=nil end;if self.secondary==item then self.secondary=nil end end
    p.faceThisObject=function()end
    e.BuildingHelper={getShovelAnim=function(item)assert(item==shovel);return 'Shovel'end}
    e.addSound=function()end;e.wormCheck=function()end
    e.IsoFlagType={canBeRemoved='canBeRemoved',vegitation='vegitation'};e.IsoObjectType={tree='tree'}
    e.CFarmingSystem={}
    e.luautils.stringStarts=function(value,prefix)return value:sub(1,#prefix)==prefix end
    e.luautils.walkAdj=function(actor,square)assert(actor==p and (square==f.origin or square==f.adjacent));return true end
    e.getWorld=function()return {getCell=e.getCell}end;e.showDebugInfoInChat=function()end
    local sprites={dirt='blends_natural_01_16',sand='blends_natural_01_0',gravel='floors_exterior_natural_01_13',clay='blends_natural_01_96'}
    e.getSprite=function(name)return {getName=function()return name end,getProperties=function()return {has=function()return false end}end}end
    local function plot(square,kind)
        local object={class='IsoObject',data={},sprite=e.getSprite(sprites[kind or groundType])}
        object.getSquare=function()return square end;object.getObjectIndex=function(self)return square.ground==self and 0 or -1 end
        object.hasModData=function()return true end;object.getModData=function(self)return self.data end
        object.getSprite=function(self)return self.sprite end;object.setSprite=function(self,sprite)self.sprite=sprite end
        object.RemoveAttachedAnims=function()end;object.transmitModData=function()end
        object.transmitUpdatedSpriteToClients=function(self)
            assert(p.primary==shovel and shovel.container==f.inventory,'native ground payment preceded shovel preparation')
            self.payments=(self.payments or 0)+1
        end
        square.ground=object
        square.getObjects=function()return f.list(square.ground and {square.ground}or{})end
        square.getNextNonItemObjectIndex=function(_,index)return index==0 and square.ground and 0 or -1 end
        square.transmitRemoveItemFromSquare=function()error('fixture ground has no vegetation')end
        return object
    end
    f.plot=plot;f.ground=plot(f.origin)
    local candidates={sack,shovel,primary,secondary}
    local function addMaterialSack(id,used)
        local item=fillable(f.tool(id,fullType,f.inventory),used)
        item.class='DrainableComboItem'
        candidates[#candidates+1]=item
        return item
    end
    f.addMaterialSack=addMaterialSack
    -- A same-type existing item must never be inferred as this conversion's
    -- successor. Keep it full so the native next-click selector ignores it.
    f.decoy=addMaterialSack(2199,1)
    local function available(item)return item and (item.container==f.inventory or item.container==f.source)end
    f.inventory.getFirstEvalRecurse=function(_,predicate)
        for _,item in ipairs(candidates)do if available(item)and predicate(item)then return item end end
    end
    f.inventory.getBestEvalArgRecurse=function(_,predicate,comparator,arg)
        local best
        for _,item in ipairs(candidates)do
            if available(item)and predicate(item,arg)and (not best or comparator(item,best)>0)then best=item end
        end
        return best
    end
    local originalAdd=f.inventory.AddItem
    f.inventory.AddItem=function(container,item)
        if type(item)~='string'then return originalAdd(container,item)end
        assert(item==fullType and not f.output,'native ground manufactured an unexpected or duplicate output')
        f.output=addMaterialSack(2200,groundType=='clay'and 1 or 0)
        return f.output
    end
    -- The source patch runs after native fill/equipment at this call site.
    -- Exercise both ends of the real receipt protocol, with modeled transport.
    local sendEquip=e.sendEquip
    e.sendEquip=function(actor)
        if sendEquip then sendEquip(actor)end
        local body=f.queue.current
        if not body or body.Type~='ISShovelGround' or not f.output or options.missingResult then return end
        local results=e.require('PZSurvivorToolkit/GroundSackResults')
        if not f.client then results.created(body,f.output);return end
        local server,send=e.isServer,e.sendServerCommand
        e.isServer=function()return true end
        e.sendServerCommand=function(recipient,module,command,args)
            assert(recipient==p and not f.deliverResult,'duplicate or misdirected sack receipt')
            f.deliverResult=function()
                for _,callback in ipairs(f.events.OnServerCommand or {})do callback(module,command,args)end
            end
        end
        results.created(body,f.output)
        e.isServer,e.sendServerCommand=server,send
        assert(f.deliverResult,'server did not identify the paid sack')
        if not options.deferResult then f.deliverResult()end
    end
    f.inventory.Remove=function(container,item)assert(item==sack and item.container==container);item.container=nil;f.sackRemovals=(f.sackRemovals or 0)+1 end
    e.sendRemoveItemFromContainer=function(_,item)assert(item==sack)end
    e.sendAddItemToContainer=function(_,item)assert(item==f.output)end;e.sendItemStats=function()end
    e.getPlayerLoot=function()return {refreshBackpacks=function()end,selectButtonForContainer=function()end,setForceSelectedContainer=function()end}end
    f.nativeCreate=e.ISShovelGroundCursor.create
    scrap.installGround()
    local cursor=e.ISShovelGroundCursor:new('','',p,groundType)
    f.enqueue=function(square)
        square=square or f.origin
        cursor:create(square:getX(),square:getY(),square:getZ(),false,nil)
        for _,action in ipairs(f.queue.queue)do if action.toolkitWorldOperation=='shovelGround'then return action end end
    end
    f.shovel,f.sack,f.originalPrimary,f.originalSecondary=shovel,sack,primary,secondary
    f.fullType,f.groundType=fullType,groundType
    return f
end
local function drive(f,untilAction)
    for step=1,60 do
        local a=f.queue.current
        if not a or a==untilAction then return end
        f.start(a)
        if a.Type=='ISQueueActionsAction'then
            a:update();if a.action.forced then f.dispatch(a,'perform')end
        elseif a.Type=='ISInventoryTransferAction'then
            for iteration=1,20 do
                if f.client then f.deliver(a)end
                f.phase(a,'perform');if not f.client then f.phase(a,'complete')end
                if #a.queueList==0 then f.remove(a);f.queue:tick();break end
                assert(iteration<20 and f.queue.current==a and a:isValid(),'native ground merged transfer failed to settle')
            end
        else
            if f.client and a.Type=='ISEquipWeaponAction'then local ok=a:complete();f.acknowledge(a,ok and'completed'or'rejected')end
            if f.client and a.Type=='ISShovelGround'then
                f.transaction=(f.transaction or 110)+1
                a.toolkitNativeTransaction,a.toolkitNativeKind=f.transaction,a.Type
                f.acknowledge(a,'started');assert(a:complete())
            end
            f.dispatch(a,'perform')
            if f.client and a.Type=='ISShovelGround'then f.acknowledge(a,'completed')end
        end
    end
    error('native ground chain did not settle')
end
local function reader(f)
    local book=f.book(2105,f.inventory)
    f.env.ISInventoryPaneContextMenu.readItem(book,0)
    return f.queue.queue[#f.queue.queue],book
end
local function assertReader(f,tail,book)
    assert(f.queue.current==tail,'ground restoration discarded independent reading')
    if f.client then assert(tail:complete())end
    drive(f)
    assert(f.player.readItem==book and f.player.readCount==1,'ground chain skipped or replayed reading')
end
local function body(f,gate)
    drive(f,gate);f.start(gate);gate:update();assert(gate.action.forced,'native ground target gate did not finish')
    f.dispatch(gate,'perform')
    local a=f.queue.current
    assert(a and a.Type=='ISShovelGround'and a.sandTile==f.ground and a.emptyBag==f.sack,'native ground gate lost its selected body')
    return a
end
-- The approach queue can follow the wrapped cursor only while Toolkit
-- still owns create. A later wrapper must not inherit the native contract.
do
    local f=prep()
    local cursor=f.env.ISShovelGroundCursor
    local scrap=f.env.require('PZSurvivorToolkit/ActionQueueWorldScrap')
    local wrapper=cursor.create
    assert(wrapper~=f.nativeCreate and scrap.nativeGroundCreate(wrapper)==f.nativeCreate,
        'ground approach lost the original native cursor')
    cursor.create=function()end
    assert(not scrap.nativeGroundCreate(wrapper) and not scrap.nativeGroundCreate(cursor.create),
        'ground approach accepted a stale or foreign cursor wrapper')
end
for _,editor in ipairs({true,false})do
for _,partial in ipairs({false,true})do
for _,kind in ipairs({'dirt','sand','gravel'})do
for _,grip in ipairs({false,'primary','secondary','both'})do
    local f=prep({editor=editor,partial=partial,kind=kind,grip=grip})
    assert(f.enqueue(),'native ground cursor did not produce a target gate')
    local tail,book=reader(f)
    drive(f,tail)
    assert(f.ground.payments==1 and f.ground.data.shovelled,'native ground body skipped or replayed terrain payment')
    if partial then
        assert(not f.output and not f.sackRemovals and f.sack.used==0.5 and f.sack.container==f.source,
            'partial ground sack changed identity, paid twice or lost its borrowed origin')
    else
        assert(f.sackRemovals==1 and not f.sack.container and f.output and f.output.container==f.source
            and f.output.used==(kind=='clay'and 1 or 0.25),'empty ground sack was resurrected or its real replacement lost')
    end
    assert(f.decoy.container==f.inventory,'ground conversion returned a same-type decoy')
    assert(f.shovel.container==(grip and f.inventory or f.source)
        and f.player.primary==f.originalPrimary and f.player.secondary==f.originalSecondary,
        'ground completion lost shovel ownership or exact original hand grips')
    assertReader(f,tail,book)
end
end
end
end
-- Displaced original sacks follow only their scoped native replacement. A
-- missing result leaves the genuine output in root without borrowing a decoy.
for _,editor in ipairs({true,false})do
for _,held in ipairs({false,true})do
for _,missing in ipairs({false,true})do
    local f=prep({editor=editor,heldSack=held,missingResult=missing})
    f.enqueue();local tail,book=reader(f)
    drive(f,tail)
    assert(f.sackRemovals==1 and not f.sack.container and f.output
        and f.output.container==((held or missing)and f.inventory or f.source)
        and f.decoy.container==f.inventory,'ground conversion lost its scoped replacement or returned a decoy')
    assert(f.player.primary==f.originalPrimary
        and f.player.secondary==(held and not missing and f.output or not held and f.originalSecondary or nil),
        'ground conversion resurrected its consumed sack or lost its earned successor grip')
    assertReader(f,tail,book)
end
end
end
-- The next player click must select its bag after the earlier paid operation,
-- and keep the originally selected terrain object rather than a replacement.
for _,editor in ipairs({true,false})do
for _,client in ipairs({false,true})do
for _,selection in ipairs({'different','same','replaced','shovelled','fuller'})do
    local f=prep({editor=editor,client=client})
    local fullerSack
    if selection=='fuller'then
        f.env.sendItemStats=function(item)
            -- The fuller sack enters the inventory after the first fill, before the queued click selects.
            if item==f.output and item.used==0.25 then fullerSack=f.addMaterialSack(2201,0.75) end
        end
    end
    f.enqueue();local second=selection=='same'and f.ground or f.plot(f.adjacent)
    f.enqueue(selection=='same'and f.origin or f.adjacent)
    local replacement=selection=='replaced'and f.plot(f.adjacent)or nil
    if selection=='shovelled'then second.data.shovelled=true end
    local tail,book=reader(f)
    drive(f,tail)
    local secondPayments=(selection=='different'or selection=='same'or selection=='fuller')and 1 or nil
    assert(f.ground.payments==1 and second.payments==secondPayments,
        'ground series repeated a paid tile or lost a distinct target')
    if selection=='fuller'then
        assert(f.output and f.output.container==f.source and not f.sack.container and fullerSack and fullerSack.used==1
            and fullerSack.container==f.inventory and f.fillPayments==2,
            'queued ground selection did not fill the newly available fuller sack or misplaced the first filled sack')
    end
    assert(f.output and f.output.used==(selection=='different'and 0.5 or 0.25)and f.sackRemovals==1,
        'next ground click reused consumed input or duplicated a replacement')
    if replacement then assert(f.adjacent.ground==replacement and not replacement.payments,'ground series paid a replacement target')end
    assert(f.shovel.container==f.source and f.player.primary==f.originalPrimary and f.player.secondary==f.originalSecondary,
        'ground series stranded preparation or lost independent hand grips: editor='..tostring(editor)..' client='..tostring(client)..' selection='..selection..' tool='..tostring(f.shovel.container==f.source)..' primary='..tostring(f.player.primary==f.originalPrimary)..' secondary='..tostring(f.player.secondary==f.originalSecondary))
    assertReader(f,tail,book)
end
end
end
-- Losing the target during paid pickup/equip must unwind preparations without
-- executing the native body's more permissive sprite-only validator.
for _,editor in ipairs({true,false})do
for _,stale in ipairs({'replaced','shovelled','material'})do
    local f=prep({editor=editor,partial=true})
    local gate=assert(f.enqueue());local tail,book=reader(f)
    drive(f,gate)
    local replacement
    if stale=='replaced'then replacement=f.plot(f.origin)
    elseif stale=='shovelled'then f.ground.data.shovelled=true
    else f.ground.sprite=f.env.getSprite('blends_natural_01_0')end
    drive(f,tail)
    assert(not f.ground.payments and (not replacement or not replacement.payments)and f.sack.used==0.25
        and f.sack.container==f.source and f.shovel.container==f.source
        and f.player.primary==f.originalPrimary and f.player.secondary==f.originalSecondary,
        'stale ground target paid a replacement or stranded already acquired preparations')
    assertReader(f,tail,book)
end
end
-- A replicated world/item effect is not a Host completion receipt. Cleanup
-- waits for this action's exact terminal, retaining the shovel until then.
for _,editor in ipairs({true,false})do
for _,partial in ipairs({false,true})do
    local f=prep({editor=editor,client=true,partial=partial})
    local gate=assert(f.enqueue());local tail,book=reader(f)
    local a=body(f,gate);f.start(a)
    a.toolkitNativeTransaction,a.toolkitNativeKind=118,'ISShovelGround';f.acknowledge(a,'started')
    assert(a:complete());f.dispatch(a,'perform')
    local cleanup=f.queue.current
    assert(cleanup~=tail and cleanup.Type=='ISQueueActionsAction'and cleanup:waitToStart()and cleanup:waitToStart()
        and f.shovel.container==f.inventory and f.player.primary==f.shovel and not f.player.readItem,
        'Host ground world replication earned restoration before the exact terminal')
    f.acknowledge(a,'completed');drive(f,tail)
    assert(f.ground.payments==1 and f.shovel.container==f.source
        and f.player.primary==f.originalPrimary and f.player.secondary==f.originalSecondary,
        'Host ground terminal lost its paid effect or exact hand restoration')
    assertReader(f,tail,book)
end
end
-- Done and the terminal can precede the separate filled-sack packet. Wait
-- for its exact successor, or release unrelated work after the bounded wait.
for _,editor in ipairs({true,false})do
for _,missing in ipairs({false,true})do
    local f=prep({editor=editor,client=true,deferResult=true,missingResult=missing})
    local gate=assert(f.enqueue());local tail,book=reader(f)
    local a=body(f,gate);f.start(a)
    a.toolkitNativeTransaction,a.toolkitNativeKind=118,'ISShovelGround';f.acknowledge(a,'started')
    assert(a:complete());f.dispatch(a,'perform');f.acknowledge(a,'completed')
    local cleanup=f.queue.current
    assert(cleanup~=tail and cleanup:waitToStart()and f.output.container==f.inventory
        and f.shovel.container==f.inventory and not f.player.readItem,
        'Host ground terminal invented an output identity before the conversion packet')
    if missing then f.advance(5001)else f.deliverResult()end
    drive(f,tail)
    assert(f.output.container==(missing and f.inventory or f.source)and f.decoy.container==f.inventory
        and f.shovel.container==f.source and f.player.primary==f.originalPrimary
        and f.player.secondary==f.originalSecondary,
        'Host delayed/missing conversion receipt lost bounded exact-output restoration')
    assertReader(f,tail,book)
end
end
-- A filled successor may be heavier than its consumed input. Refusing the
-- successor's original container must keep it in root and still settle hands.
for _,editor in ipairs({true,false})do
    local f=prep({editor=editor})
    local gate=assert(f.enqueue());local tail,book=reader(f)
    drive(f,gate)
    f.source.hasRoomFor=function(_,first,second)return (second or first)~=f.output end
    drive(f,tail)
    assert(f.output and f.output.container==f.inventory and f.decoy.container==f.inventory
        and f.shovel.container==f.source and f.player.primary==f.originalPrimary
        and f.player.secondary==f.originalSecondary,'ground successor capacity refusal stranded hands or moved a decoy')
    assertReader(f,tail,book)
end
-- Native Stop never earns an optional return, even after someone else changes
-- that tile or the obsolete ForceReequip option was enabled.
for _,editor in ipairs({true,false})do
for _,client in ipairs({false,true})do
for _,force in ipairs({false,true})do
    local f=prep({editor=editor,client=client,force=force,partial=true})
    local gate=assert(f.enqueue());reader(f)
    local a=body(f,gate);f.start(a)
    if client then a.toolkitNativeTransaction,a.toolkitNativeKind=119,'ISShovelGround';f.acknowledge(a,'started')end
    f.ground.data.shovelled=true
    f.phase(a,'stop');f.remove(a)
    if client then f.acknowledge(a,'canceled')end
    f.queue:tick();drive(f)
    assert(not f.ground.payments and not f.fillPayments and f.sack.used==0.25
        and f.sack.container==f.inventory and f.shovel.container==f.inventory
        and f.player.primary==f.shovel
        and f.player.secondary==f.shovel
        and not f.player.readItem and not f.queue.current,'canceled ground action manufactured payment or automatically restored borrowed gear')
end
end
end
if TestCoverage then TestCoverage('source-contract','passed')end
print('PASS source-backed ground cursor, exact terrain series, sack identity, shovel grips, Host receipts, queue-disabled restoration and cancellation')
