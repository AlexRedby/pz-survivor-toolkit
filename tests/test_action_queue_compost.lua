-- The result receipt must name the inventory object created by native complete.
if not NativeActionRoot then
    if TestCoverage then TestCoverage('source-contract','skipped','Native compost action unavailable.') end
    return
end
local server, receipts, issued = false, {}, 400
local env = setmetatable({}, {__index=_G})
local function class(self,name)
    local c = setmetatable({Type=name}, {__index=self})
    c.__index = c
    return c
end
env.ISBaseTimedAction={derive=class,new=function(self,character)return setmetatable({character=character},self)end}
local inputType, outputType='Base.EmptySandbag','Base.CompostBag'
local function item(kind)
    issued=issued+1
    return {id=issued, kind=kind, getID=function(s)return s.id end, getFullType=function(s)return s.kind end,
        getType=function(s)return s.kind:sub(6)end, getUseDelta=function()return .25 end,
        setUsedDelta=function(s,n)s.used=n end}
end
env.instanceItem=item
env.ScriptManager={instance={FindItem=function()return item(outputType)end}}
env.sendRemoveItemFromContainer=function()end
env.sendAddItemToContainer=function()end
env.isServer=function() return server end
env.isClient=function() return false end
env.require=function() return {closure=function()return true end,matches=function()return true end} end
setfenv(assert(loadfile(NativeActionRoot..'/shared/TimedActions/ISGetCompost.lua')),env)()
local collect=setfenv(assert(loadfile(ProjectRoot..'/PZSurvivorToolkit/42/media/lua/shared/PZSurvivorToolkit/CompostCollection.lua')),env)()
local root={}
function root:getItemById(id)return self[id]end
function root:contains(i)return self[i.id]==i end
function root:AddItem(i)self[i.id]=i end
function root:Remove(i)self[i.id]=nil end
local square={x=0, getX=function(s)return s.x end, getY=function()return 0 end,
    getZ=function()return 0 end, canReachTo=function(s)return not s.blocked end}
local target=setmetatable({x=1}, {__index=square})
local actor={isDead=function()return false end,getCurrentSquare=function()return square end,getInventory=function()return root end,getOnlineID=function()return 5 end,
    isTimedActionInstant=function()return false end,removeFromHands=function(s)s.primary=nil end,
    setPrimaryHandItem=function(s,i)s.primary=i end,getPrimaryHandItem=function(s)return s.primary end}
local pile={getSquare=function()return target end,getObjectIndex=function()return 0 end,getCompost=function(s)return s.amount end,setCompost=function(s,n)s.amount=n end,
    sync=function()end,updateSprite=function()end}
env.instanceof=function(object,kind)return object==pile and kind=='IsoCompost' end
collect.onCollected=function(who,args)assert(not server and who==actor);receipts[#receipts+1]=args end
env.sendServerCommand=function(who,module,command,args)
    assert(server and who==actor and module=='PZSurvivorToolkitCompost' and command=='Collected' and args.actor==5)
    receipts[#receipts+1]=args
end
for _,host in ipairs({false,true}) do
    server=host
    local input,decoy=item(inputType),item(outputType)
    root:AddItem(input);root:AddItem(decoy);decoy.used=.25
    local act=collect:new(actor,pile,input)
    local before=#receipts
    pile.amount=0
    assert(not act:complete() and root:contains(input) and #receipts==before)
    pile.amount=35
    target.x=3
    assert(not act:complete() and root:contains(input) and pile.amount==35)
    target.x=1;square.blocked=true
    assert(not act:complete() and root:contains(input) and pile.amount==35)
    square.blocked=false
    assert(act:complete() and not root:contains(input) and pile.amount==25)
    assert(root:contains(decoy) and decoy.used==.25 and #receipts==before+1)
    local receipt=receipts[#receipts]
    assert(receipt.input==input.id and receipt.output~=decoy.id and root:getItemById(receipt.output)==actor.primary and actor.primary.used==1)
    assert(not act:complete() and pile.amount==25 and #receipts==before+1)
end
if TestCoverage then TestCoverage('source-contract','passed') end
print('PASS native compost consumes one sack, identifies its exact filled result and never pays twice')
