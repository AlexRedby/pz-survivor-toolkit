-- Native producers retain materials and world effects. Only their exact paid
-- result releases the shared borrowed-tool/grip cleanup.
local Toolkit=PZSurvivorToolkit
local Proof=require 'PZSurvivorToolkit/SourceProof'
local Preparation = require 'PZSurvivorToolkit/ActionQueueToolPreparation'
local selectTool, root, classify = Preparation.choose, Preparation.root, Preparation.classifyFixed
local Construction={}
Toolkit.ActionQueueConstruction=Construction
local bindings={}
local methods={'new','isValid','update','start','stop','perform','complete','getDuration'}
local profiles={onUnbarricade={'ISUnbarricadeAction','plank',53646505},
    onUnbarricadeMetal={'ISUnbarricadeAction','metal',53646505},
    onUnbarricadeMetalBar={'ISUnbarricadeAction','bar',53646505},
    onPlumbItem={'ISPlumbItem','plumb',717055295},
    create={'ISDestroyStuffAction','destroy',198526348}}
local function eligible(t,item)
    local effect=t.effect
    if effect=='plank' and (item:isBroken() or not item:hasTag(ItemTag.REMOVE_BARRICADE))
        or (effect=='metal' or effect=='bar') and (item:getType()~='BlowTorch' or item:getCurrentUses()<1)
        or effect=='destroy' and (item:isBroken() or item:getType()~=t.toolType)
        or effect=='plumb' and (item:isBroken() or item:getType()~='PipeWrench' and not item:hasTag(ItemTag.PIPE_WRENCH)) then return false end
    return true
end
local function choose(t,item)
    return selectTool(t,item,eligible)
end
local function constructionGrip(action,target)
    return action.primary==true and (not action.twoHands
        or target.effect=='destroy' and action.item:isRequiresEquippedBothHands())
end
local function preparation(action,target)
    return classify(action,target,constructionGrip,choose)
end
local function matchesBody(a,t)
    if a.character~=t.actor then return false end
    if t.body then return a==t.body and (t.effect=='destroy' or t.effect=='plumb' and a.itemToPipe==t.object and choose(t,a.wrench) or t.effect~='plumb' and a.item==t.object) end
    if t.effect=='plumb' then
        if a.itemToPipe~=t.object or not choose(t,a.wrench) then return false end
    elseif a.item~=t.object then return false end
    if t.effect=='destroy' and a.cornerCounter~=t.corner then return false end
    t.body=a
    return true
end
local function present(t)
    return t.object:getObjectIndex()>=0 and t.object:getSquare()==t.square
end
-- Native walkAdj replaces the queue unless the dispatcher captured this
-- exact approach. Only the stock unmodified wrench request can reuse it.
local function reusesWrench(action,target,path,item,primary)
    local approach=Toolkit.ActionQueueApproach
    if not path or not primary or action.wrench~=item or item:isBroken() or not matchesBody(action,target)
        or not present(target) or target.object:getModData().canBeWaterPiped~=true
        or path.character~=target.actor or not approach or not Proof.closure(approach.isAction,'ActionQueueApproach.lua')
        or not approach.isAction(path) then return false end
    local request=path.toolkitQueueCommand.snapshot
    return request.binding.owner==luautils and request.binding.name=='walkAdj' and request.args.n==2
        and request.args[1]==target.actor and request.args[2]==target.square
end
local function observeStarted(a,t)
    local tool=t.actor:getPrimaryHandItem()
    if not choose(t,tool) or Preparation.heldPrimary(t)~=tool or not matchesBody(a,t)
        or not present(t) then return end
    if t.effect=='plumb' then
        if t.object:getModData().canBeWaterPiped~=true then return end
        return {tool=tool}
    elseif t.effect=='destroy' then
        return {tool=tool,replacement=a:getCornerWallSprite(t.object:getSprite())}
    end
    local b=t.object:getBarricadeForCharacter(t.actor)
    if not b or b:isMetal()~=(t.effect=='metal') or b:isMetalBar()~=(t.effect=='bar') then return end
    local s={tool=tool,barricade=b,planks=b:getNumPlanks()}
    if t.effect=='plank' then if s.planks<=0 then return end
    else s.remainder=tool:getCurrentUses()-1 end
    return s
end
local function paid(a,t,s,outcome)
    if not t.binding.current() or not matchesBody(a,t) then return false end
    local effect=t.effect
    if effect=='destroy' then return root(t)~=nil and (t.object:getObjectIndex()==-1
        or s.replacement~=nil and t.object:getSprite():getName()==s.replacement) end
    if not present(t) then return false end
    if effect=='plumb' then return a.itemToPipe==t.object and root(t)~=nil
        and t.object:getModData().canBeWaterPiped==false
        and (t.binding.mains or t.object:getUsesExternalWaterSource()==true) end
    local b=t.object:getBarricadeForCharacter(t.actor)
    if effect=='plank' then return root(t)~=nil and (s.planks==1 and not b
        or b==s.barricade and b:getNumPlanks()==s.planks-1) end
    if b and (b~=s.barricade or effect=='metal' and b:isMetal() or effect=='bar' and b:isMetalBar()) then return false end
    local tool=root(t)
    if not tool then return false end
    local uses=tool:getCurrentUses()
    -- Metal is removed by server complete. Client perform can see the
    -- already-removed barricade and leave the torch unchanged.
    return uses==s.remainder or isClient() and outcome=='completed' and uses==s.remainder+1
end
local function bind(owner,key,profile,mains)
    if bindings[key] then return end
    local callback,class=Proof.own(owner,key),_G[profile[1]]
    local source=key=='create' and 'ISDestroyCursor.lua' or 'ISWorldObjectContextMenu.lua'
    if not class or not Proof.closure(callback,source)
        or not Proof.matches('media/lua/shared/TimedActions/'..profile[1]..'.lua',profile[3],nil,true) then return end
    local bodyMethods={}
    for _,name in ipairs(methods) do
        local file=mains and name=='complete' and 'PlumbedSinkMainsFix.lua' or profile[1]..'.lua'
        if not Proof.closure(class[name],file) then return end
        bodyMethods[#bodyMethods+1]=name
    end
    if class.waitToStart and Proof.closure(class.waitToStart,profile[1]..'.lua') then bodyMethods[#bodyMethods+1]='waitToStart' end
    if key=='create' then
        if not Proof.closure(class.getCornerWallSprite,'ISDestroyStuffAction.lua')
            or not Proof.closure(owner.getObjectList,'ISDestroyCursor.lua')
            or not Proof.closure(owner._isWall,'ISDestroyCursor.lua') then return end
        bodyMethods[#bodyMethods+1]='getCornerWallSprite'
    end
    local binding={callback=callback,class=class,body=profile[1],methods=bodyMethods,mains=mains,
        reuses=profile[2]=='plumb' and reusesWrench or nil,
        preparation=preparation,matchesBody=matchesBody,observeStarted=observeStarted,paid=paid}
    local wrapper
    wrapper=function(...)
        local actor,object,corner,toolType
        if key=='create' then
            local cursor=...
            if getmetatable(cursor)~=ISDestroyCursor or cursor.dismantle or ISBuildMenu.cheat
                or not cursor.sledgehammer then return callback(...) end
            actor,object=cursor.character,cursor:getObjectList()[cursor.objectIndex]
            toolType=cursor.sledgehammer:getType()
            corner=cursor:_isWall(object) and cursor.cornerCounter or -1
        elseif key=='onPlumbItem' then actor,object=getSpecificPlayer((select(2,...))),select(3,...)
        else object,actor=select(2,...),getSpecificPlayer((select(3,...))) end
        local scrap=Toolkit.ActionQueueWorldScrap
        if not actor or not object or not scrap or not binding.current() then return callback(...) end
        local target={actor=actor,inventory=actor:getInventory(),object=object,square=object:getSquare(),
            corner=corner,toolType=toolType,effect=profile[2],binding=binding}
        return scrap.construction(callback,actor,target,binding,...)
    end
    binding.wrapper=wrapper
    owner[key]=wrapper
    local watch=Proof.captureBindings({
        {owner=_G,keys={'ISWorldObjectContextMenu','ISDestroyCursor','ISBuildMenu',profile[1]}},
        {owner=ISWorldObjectContextMenu,keys={'equip','transferIfNeeded'}},{owner=class,keys=bodyMethods},
        {owner=ISDestroyCursor or {},keys={'getObjectList','_isWall'}}})
    binding.current=function() return owner[key]==wrapper and watch and watch() end
    if not watch then owner[key]=callback;return end
    bindings[key]=binding
end
function Construction.install()
    if not Toolkit.ActionQueueRestoration.prepareOwnHandIntent() then return end
    local world=ISWorldObjectContextMenu
    if not world or not Proof.matches('media/lua/client/ISUI/ISWorldObjectContextMenu.lua',249023046,nil,true)
        or not Proof.closure(world.equip,'ISWorldObjectContextMenu.lua')
        or not Proof.closure(world.transferIfNeeded,'ISWorldObjectContextMenu.lua') then return end
    for key,profile in pairs(profiles) do
        if key~='create' and key~='onPlumbItem' then bind(world,key,profile) end
    end
    if getActivatedMods():contains('PlumbedSinkMainsFix') then
        -- The selected provider wraps complete at OnGameStart. Capture the
        -- installed callback once both mods have finished that event.
        local function bindPlumbing()
            Events.OnTick.Remove(bindPlumbing)
            if Proof.matches('media/lua/shared/PlumbedSinkMainsFix.lua',539326818,'PlumbedSinkMainsFix',true) then
                bind(world,'onPlumbItem',profiles.onPlumbItem,true)
            end
        end
        Events.OnTick.Add(bindPlumbing)
    else bind(world,'onPlumbItem',profiles.onPlumbItem) end
    if ISDestroyCursor and Proof.matches('media/lua/server/BuildingObjects/ISDestroyCursor.lua',2789597472,nil,true) then
        bind(ISDestroyCursor,'create',profiles.create)
    end
end
function Construction.original(owner,key,callback)
    local b=bindings[key]
    if b and b.wrapper==callback and b.current() then return b.callback end
end
Events.OnGameStart.Add(Construction.install)
return Construction
