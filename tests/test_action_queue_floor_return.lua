-- Isolate refusal/identity paths which do not justify another live game launch.
local observers, submitted, notes = {}, {}, {}
local world, square, actor, floor, book, root = {}, {}, {}, {}, {}, {}
local present, held, favorite, rejected, multiplayer
local id, xRotation, offsetX = 17, 0, 0.25
local function constant(value) return function() return value end end
local toolkit = {
    ActionQueuePolicy={matchesNative=constant(false), matchesCleanupPickupBinding=constant(true)},
    ActionQueueDefinitions={registerBehavior=function() end},
    ActionQueueLifecycle={registerObserver=function(_, hooks) observers=hooks; return true end},
    ActionQueueSettlement={captureEffect=constant({}), confirmEffect=function(_, physical) return physical end},
    ActionQueueOperations={command=function(character, callback) return {character=character,run=callback} end,
        isCommand=function(action) return action.run ~= nil end,isNativeReturn=constant(true)},
}
local proof = {closure=constant(true), matches=constant(true)}
local queue = {character=actor}
local transfers, readers = {}, {}
local env = setmetatable({
    PZSurvivorToolkit=toolkit, getFirstLineOfClosure=constant(3229),
    getActivatedMods=constant({contains=constant(false)}), instanceof=function(value, kind) return value==book and kind=='Literature' end,
    ISInventoryPage={GetFloorContainer=constant(floor)}, ISTimedActionQueue={queues={[actor]=queue}, add=function(action) submitted[#submitted+1]=action end},
    ISReadABook=readers, ISInventoryTransferAction=transfers,
    ISDropWorldItemAction={new=function(_,player,item,sq,x,y,z,rz,rx,ry,extended,persistent)
        return {actor=player,item=item,sq=sq,x=x,y=y,z=z,rz=rz,rx=rx,ry=ry,extended=extended,persistent=persistent,isValid=constant(true)}
    end},
    getCell=constant({getGridSquare=constant(square)}),
    isClient=function()return multiplayer end, isItemTransactionDone=constant(true), isItemTransactionRejected=function()return rejected end,
    getText=function(_,name) return name end,HaloTextHelper={addText=function(_,v) notes[#notes+1]=v end},
}, {__index=_G})
env.require=function(name)
    if name=='PZSurvivorToolkit/FloorBookPlacement' then return env.ISDropWorldItemAction end
    return proof
end
world.isExtendedPlacement=constant(true);world.isIgnoreRemoveSandbox=constant(false)
local floorReturn = setfenv(assert(loadfile(ProjectRoot..'/PZSurvivorToolkit/42/media/lua/client/PZSurvivorToolkit/ActionQueueFloorReturn.lua')),env)()
floor.getType=constant('floor')
actor.getInventory=constant(root); actor.getPlayerNum=constant(0);actor.getCurrentSquare=constant(square)
actor.isDead=constant(false);actor.isEquipped=constant(false);actor.getVehicle=constant(nil)
square.getX=constant(10);square.getY=constant(12);square.getZ=constant(0)
square.getWorldObjects=constant({contains=function(_,obj)return present and obj==world end})
world.getItem=constant(book);world.getSquare=constant(square);world.getOffX=function()return offsetX end
world.getOffY=constant(.35);world.getOffZ=constant(.1)
book.getWorldXRotation=function()return xRotation end;book.getWorldYRotation=constant(0);book.getWorldZRotation=constant(58)
book.getContainer=function()return held and root or floor end;book.getWorldItem=function()return present and world end
book.getID=constant(id);book.getFullType=constant('Base.BookCarpentry1');book.getDisplayName=constant('Carpentry')
book.isFavorite=function()return favorite end
root.getItemById=function(_,which) if which==id and held then return book end end
local function exercise(mode)
    present,held,favorite,rejected,multiplayer=true,false,false,false,true
    xRotation,offsetX=0,.25
    toolkit.ActionQueuePolicy.matchesCleanupPickupBinding=constant(mode~='foreign')
    local token={}
    local pick=setmetatable({Type='ISInventoryTransferAction',character=actor,item=book,srcContainer=floor,destContainer=root,
        transactionId=13,queueList={{items={book}}}},transfers)
    local read=setmetatable({Type='ISReadABook',character=actor,item=book,toolkitQueueOperation=token},readers)
    local original=setmetatable({Type=pick.Type,character=actor,item=book,srcContainer=root,destContainer=floor,allowMissingItems=true,
        canDropOnFloor=constant(true),floorHasRoomFor=constant(mode~='full')},transfers)
    floorReturn.menuAction(pick,token,true)
    -- Operations stamps the pickup after the menu adapter has observed it.
    pick.toolkitQueueOperation=token
    floorReturn.menuAction(read,token,true)
    local command=assert(floorReturn.menuAction(original,token,true))
    assert(floorReturn.originalReturn(command)==original)
    command.toolkitQueueOperation=token
    queue.current,queue.queue=read,{read,command}
    offsetX=.45 -- the world object was repositioned before the paid pickup
    if mode=='tilted' then xRotation=34 end
    observers.started(pick)
    rejected=mode=='rejected'
    if observers.begin(pick,'perform') then
        present,held=false,true
        observers.finish(pick,'perform',true)
    else
        -- An unrelated acquisition of the same ID is not a paid return.
        present,held=false,true
    end
    if mode=='stale' then queue.toolkitOperationGeneration=(queue.toolkitOperationGeneration or 0)+1 end
    if mode=='favorite' then favorite=true end
    local valid=mode=='paid' or mode=='tilted'
    assert((floorReturn.canRetainReadingReturn(queue,read,command)==true)==valid)
    if valid then
        local resumed=setmetatable({Type=read.Type,character=actor,item=book,toolkitQueueOperation=token},readers)
        floorReturn.rebindReader(command,read,resumed)
        queue.current,queue.queue=resumed,{resumed,command}
        assert(not floorReturn.canRetainReadingReturn(queue,read,command))
        assert(floorReturn.canRetainReadingReturn(queue,resumed,command),'native reader resumption lost its paid floor return')
        queue.queue[2]=nil
        assert(not floorReturn.canRetainReadingReturn(queue,resumed,command),'detached floor command retained move authority')
        queue.queue[2]=command
    end
    local before, priorNotes=#submitted,#notes
    command.run(actor);command.run(actor)
    assert(not floorReturn.canRetainReadingReturn(queue,queue.current,command),'already-used floor return kept move authority')
    if valid then
        local action=submitted[#submitted]
        assert(#submitted==before+1 and action.item==book and action.sq==square and action.x==.45 and action.rz==58 and action.rx==xRotation and action.extended and not action.persistent)
    else
        assert(#submitted==before)
        if mode~='favorite' then assert(#notes==priorNotes+1) end
    end
end
for _,mode in ipairs({'paid','rejected','stale','tilted','favorite','foreign','full'}) do exercise(mode) end
print('PASS only earned, reachable and representable floor returns may submit one placement')

-- Drive the actual authority commit. Rejecting a late change must leave both
-- endpoints untouched; the observer must receive the complete original pose.
local placed, removed, transmitted, emitted
local base = {derive=function() return {} end, isValid=constant(true)}
env.ISDropWorldItemAction=base
env.require=function() end
local placement=setfenv(assert(loadfile(ProjectRoot..'/PZSurvivorToolkit/42/media/lua/shared/PZSurvivorToolkit/FloorBookPlacement.lua')),env)()
local function setter(key)return function(o, value)o[key]=value end end
world.setOffX,world.setOffY,world.setOffZ=setter('x'),setter('y'),setter('z')
world.setExtendedPlacement,world.setIgnoreRemoveSandbox=setter('ext'),setter('persistent')
book.setWorldXRotation,book.setWorldYRotation,book.setWorldZRotation=setter('rx'),setter('ry'),setter('rz')
square.TreatAsSolidFloor=constant(true);square.isSolid=constant(false);square.isSolidTrans=constant(false)
function square:AddWorldInventoryItem(value,x,y,z,broadcast)
    assert(value==book and broadcast==false and held);placed=placed+1
    if not emitted then return nil end
    present=true;return book
end
function root:Remove(value) assert(value==book and held);held=false;removed=removed+1 end
env.sendRemoveItemFromContainer=function(container,value) assert(container==root and value==book and not held) end
function world:transmitCompleteItemToClients()
    assert(not held and self.x==0 and self.y==.75 and self.z==.2 and self.ext and self.persistent==false)
    assert(book.rx==25 and book.ry==17 and book.rz==123)
    transmitted=transmitted+1
end
local action=setmetatable({character=actor,item=book,sq=square,xoffset=0,yoffset=.75,zoffset=.2,
    rotationX=25,rotationY=17,rotation=123,extended=true,persistent=false},{__index=placement})
present,held,favorite=false,true,true
placed,removed,transmitted=0,0,0
assert(not action:complete() and placed==0 and held)
favorite=false;emitted=false
assert(not action:complete() and held and removed==0 and transmitted==0)
emitted=true
assert(action:complete() and not held and removed==1 and transmitted==1)
assert(not action:complete() and removed==1 and transmitted==1)
print('PASS authority keeps original on failed placement and publishes one canonical fully posed result')
