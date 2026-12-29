if not NativeActionRoot then
    if TestCoverage then TestCoverage('native-contracts','skipped','Recovery adapters SKIP (pass --game or --native-action-root).') end
    if TestCoverage then TestCoverage('constructor-call-trace','skipped','Recovery adapters SKIP (pass --game or --native-action-root).') end
    if TestCoverage then TestCoverage('custom-light-switch','skipped','Recovery adapters SKIP (pass --game or --native-action-root).') end
    return
end
local customLightSwitchSource=CustomLightSwitchSource or os and os.getenv and os.getenv('PZ_CUSTOM_LIGHT_SWITCH_SOURCE')
local function read(path)
    if NativeReadText then return NativeReadText(path):gsub('\r','') end
    local f=assert(io.open(path));local text=f:read('*a');f:close();return text:gsub('\r','')
end
local function reader(text)
    local position=1
    return {close=function()end,readLine=function()
        if position>#text then return end
        local boundary=text:find('\n',position,true)or #text+1
        local line=text:sub(position,boundary-1);position=boundary+1;return line
    end}
end
local function setup(changed,binding,loadQueue,lightSwitch,loadCraft)
    local f=assert(loadfile(ProjectRoot..'/tests/support/action_queue_native.lua'))()
    f.native('shared/TimedActions/ISTransferAction.lua');f.native('shared/TimedActions/ISEatFoodAction.lua')
    f.native('shared/TimedActions/ISDrinkFluidAction.lua');f.native('shared/RadioCom/ISRadioAction.lua')
    f.native('client/TimedActions/WalkToTimedAction.lua')
    f.native('shared/TimedActions/ISDeviceBatteryAction.lua');f.native('shared/TimedActions/ISDeviceMediaAction.lua')
    isClient,isServer=function()return false end,function()return false end
    getFilenameOfClosure=NativeFilenameOfClosure or function(callback)return debug.getinfo(callback,'S').source end
    getGameFilesInput=function(path)
        if changed=='reader'then return {readLine=12,close=function()end}end
        local text=read(NativeActionRoot..'/'..path:gsub('^media/lua/',''))
        if changed and path:find(changed,1,true)then text=text..'-- changed source\n'end
        return reader(text)
    end
    getModFileReader=function(id,path)
        if id=='CustomLightSwitch'then
            assert(customLightSwitchSource,'CustomLightSwitch checks require PZ_CUSTOM_LIGHT_SWITCH_SOURCE')
            assert(path=='media/lua/shared/TimedActions/CustomLightSwitch_ReadFix.lua')
            local text=read(customLightSwitchSource)
            if changed=='custom-source'then text=text..'-- changed source\n'end
            return reader(text)
        end
        return reader(read(ProjectRoot..'/PZSurvivorToolkit/42/'..path))
    end
    getTimestampMs=function()return 1 end
    getCore=function()return {getGameMode=function()return 'Sandbox'end}end
    getSandboxOptions=function()return {getOptionByName=function()return {getValue=function()return 2 end}end}end
    getGameTime=function()return {getMinutesPerDay=function()return 60 end}end
    CharacterTrait={DEXTROUS=1,ALL_THUMBS=2,ILLITERATE=3,FAST_READER=4,SLOW_READER=5}
    ItemTag={FAST_READ='fastread',SMOKABLE='smokable',SPOON='spoon',FORK='fork'};ItemBodyLocation={EYES=1}
    MoodleType={FOOD_EATEN=1};Fluid={Water={}}
    isDebugEnabled=function()return false end
    f.player.getMoodles=function(self)return {getMoodleLevel=function()return self.fullness or 0 end}end
    f.player.getBodyDamage=function()return {getHealthFromFoodTimer=function()return 0 end,
        getStandardHealthFromFoodTime=function()return 1800 end}end
    SkillBook={Woodwork={perk=1,maxMultiplier1=3}}
    local state={writes=0,items={},nextId=0,squares={},itemVisits=0,lookups=0}
    f.player.class='IsoPlayer';f.player.getVehicle=function(self)return self.vehicle end
    f.player.hasTrait=function()return false end;f.player.isWearingAwkwardGloves=function()return false end
    f.player.isEquipped=function()return false end;f.player.isSitting=function()return false end
    f.player.getPerkLevel=function()return 0 end
    f.player.getWornItems=function()return {getItem=function()end}end
    f.player.getAlreadyReadPages=function(_,kind)return state.pages and state.pages[kind]or 0 end
    f.player.setAlreadyReadPages=function(_,kind,value)state.writes=state.writes+1;state.pages=state.pages or {};state.pages[kind]=value end
    local originalInstanceof=instanceof
    instanceof=function(value,kind)
        return originalInstanceof(value,kind)or type(value)=='table'and
            (kind=='InventoryItem'and(value.class=='Literature'or value.class=='ComboItem'or value.class=='Food'or value.class=='InventoryContainer')
                or kind=='IsoGameCharacter'and value.class=='IsoPlayer')
    end
    getClassSimpleName=function(value)
        if value==f.containsTransferID then return 'LuaJavaInvoker' end
        return type(value)=='table'and value.class or 'KahluaClosure'
    end
    local function square(x)
        local s={class='IsoGridSquare',x=x or 0}
        s.getX=function(self)return self.x end;s.getY=function()return 0 end;s.getZ=function()return 0 end
        s.getObjects=function()return {contains=function(_,object)return object:getSquare()==s and not object.gone end}end
        s.getDeviceData=function(self)return self.deviceData end
        state.squares[s.x]=s
        return s
    end
    local origin=square(0)
    f.player.getCurrentSquare=function()return origin end
    getCell=function()return {getGridSquare=function(_,x,y,z)if y==0 and z==0 then return state.squares[x]end end}end
    local function container(world)
        local c={class='ItemContainer',world=world,capacity=50,load=0}
        c.getType=function(self)return self.world and 'crate'or 'none'end
        c.getContainingItem=function()end;c.getVehiclePart=function()end;c.getAcceptItemFunction=function()end;c.getOnlyAcceptCategory=function()end
        c.isExistYet=function(self)return not self.gone end;c.isVehicleSeat=function()return false end
        c.isInCharacterInventory=function(self)return not self.world end
        c.getCapacityWeight=function(self)return self.load end;c.getEffectiveCapacity=function(self)return self.capacity end
        c.getMaxWeight=function(self)return self.capacity end
        c.contains=function(self,item)return item.container==self end
        c.getFirstTagEvalRecurse=function()end;c.getFirstTypeEvalRecurse=function()end
        c.getItemById=function(self,id)
            state.lookups=state.lookups+1
            local values=self:getItems()
            for index=0,values:size()-1 do
                local value=values:get(index)
                if value.id==id then return value end
                if value.class=='InventoryContainer'and value.nested then
                    local found=value.nested:getItemById(id)
                    if found then return found end
                end
            end
        end
        c.getItems=function(self)
            local values={};for _,item in ipairs(state.items)do if item.container==self then values[#values+1]=item end end
            return {size=function()return #values end,get=function(_,i)state.itemVisits=state.itemVisits+1;return values[i+1]end}
        end
        c.isRemoveItemAllowed=function()return true end;c.isItemAllowed=function()return true end
        c.getSourceGrid=function()return world and origin or nil end
        local parent={class='IsoObject',getSquare=function()return origin end,getContainerCount=function()return 1 end,
            getContainerByIndex=function()return c end}
        c.getParent=function()return world and parent or f.player end
        c.getOutermostContainer=function(self)return self end
        return c
    end
    local root,world=container(),container(true);f.player.inventory=root
    local function item(kind,where)
        state.nextId=state.nextId+1
        local value={class='ComboItem',id=state.nextId,kind=kind or 'Base.VHS',container=where or root,weight=1,media=7,pages=100}
        value.getID=function(self)return self.id end;value.getFullType=function(self)return self.kind end
        value.getType=function(self)return self.kind:match('[^.]+$')end
        value.getContainer=function(self)return self.container end
        value.getNumberOfPages=function(self)return self.pages end;value.getSkillTrained=function()return 'Woodwork'end
        value.getLvlSkillTrained=function()return 1 end;value.getMaxLevelTrained=function()return 2 end
        value.getAlreadyReadPages=function(self)return self.readPages or 0 end
        value.setAlreadyReadPages=function(self,pages)self.readPages=pages;state.writes=state.writes+1 end
        value.hasTag=function()return false end
        value.getIsCraftingConsumed=function(self)return self.consumed or false end
        value.getWorldItem=function()end;value.getEquipParent=function()end;value.getAttachedSlot=function()return -1 end
        value.getFluidContainer=function()end;value.isFavorite=function()return false end
        value.getActualWeight=function(self)return self.weight end;value.getUnequippedWeight=function(self)return self.weight end
        value.isRecordedMedia=function()return true end;value.getMediaType=function()return 1 end
        value.getRecordedMediaIndex=function(self)return self.media end
        state.items[#state.items+1]=value
        return value
    end
    local function food(where)
        local value=item('Base.Cereal',where)
        value.class,value.hunger,value.base='Food',-.26,-.26
        value.getEatType=function(self)return self.eatType or 'EatBox'end
        value.getHungChange=function(self)return self.hunger end;value.getHungerChange=value.getHungChange
        value.getBaseHunger=function(self)return self.base end
        value.getEatTime=function()return 0 end;value.getUses=function()return 1 end
        value.isDisappearOnUse=function()return true end
        for _,name in ipairs({'getCustomEatSound','getReplaceOnUse','getOnEat','getOnCooked','getReplaceOnCooked',
            'getReplaceOnRotten','getRequireInHandOrInventory','getCustomMenuOption'})do value[name]=function()end end
        for _,name in ipairs({'isCooked','isCookable','haveExtraItems','isKeepOnDeplete','isTainted','isAlcoholic',
            'isBurnt','isRotten','isbDangerousUncooked'})do value[name]=function()return false end end
        value.getPoisonPower=function()return 0 end;value.getReduceInfectionPower=function()return 0 end
        local script={isCantEat=function()return false end,getOpeningRecipe=function()end,getOnBreak=function()end,
            getReplaceOnUse=function()end,getReplaceOnDeplete=function()end}
        value.getScriptItem=function()return script end
        return value
    end
    local function water(where)
        local value=item('Base.WaterBottle',where)
        local properties={getThirstChange=function()return -.1 end}
        for _,name in ipairs({'getFatigueChange','getHungerChange','getStressChange','getUnhappyChange',
            'getCalories','getCarbohydrates','getLipids','getProteins','getAlcohol','getPoison',
            'getFluReduction','getPainReduction','getEnduranceChange','getFoodSicknessChange'})do
            properties[name]=function()return 0 end
        end
        local fluid={class='FluidContainer',amount=.5,capacity=1}
        fluid.getOwner=function()return value end;fluid.getAmount=function(self)return self.amount end
        fluid.getCapacity=function(self)return self.capacity end;fluid.getFilledRatio=function(self)return self.amount/self.capacity end
        fluid.isEmpty=function(self)return self.amount==0 end
        fluid.isPureFluid=function(self,kind)return kind==Fluid.Water and not self.mixed end
        fluid.isTainted=function(self)return self.tainted or false end
        fluid.isPoisonous=function()return false end
        fluid.getProperties=function()return properties end;fluid.getCustomDrinkSound=function()return ''end
        value.getFluidContainer=function()return fluid end;value.getEatType=function()return 'bottle'end
        value.syncItemFields=function()end
        return value,fluid
    end
    local function tv(kind)
        local s=square(1)
        local d={class='DeviceData',on=true,power=1,volume=0.5,channel=200,mic=false,media=false,playing=false}
        local t={class=kind or 'IsoTelevision'}
        t.getObjectIndex=function(self)return self.gone and -1 or 0 end;t.getSquare=function(self)return not self.noSquare and s or nil end
        t.getDeviceData=function()return d end
        d.getParent=function(self)return self.wrongParent or t end;d.isIsoDevice=function()return true end;d.isVehicleDevice=function()return false end
        d.getIsTurnedOn=function(self)return self.on end;d.getPower=function(self)return self.power end
        d.getDeviceVolume=function(self)return self.volume end;d.getChannel=function(self)return self.channel end;d.getMicIsMuted=function(self)return self.mic end
        d.getIsBatteryPowered=function()return false end;d.canBePoweredHere=function(self)return self.powerable~=false end
        d.getMinChannelRange=function()return 100 end;d.getMaxChannelRange=function()return 1000 end
        d.getMediaType=function()return 1 end;d.hasMedia=function(self)return self.media~=false end
        d.getMediaIndex=function(self)return self.media or -1 end;d.isPlayingMedia=function(self)return self.playing end
        for _,name in ipairs({'setIsTurnedOn','setDeviceVolume','setChannel','setMicIsMuted','removeMediaItem','addMediaItem','StartPlayMedia','StopPlayMedia'})do
            d[name]=function()state.writes=state.writes+1;error('planning executed a device effect: '..name)end
        end
        s.deviceData=d
        return t,d,s
    end
    -- Shared mods run before client Policy snapshots the actual action bindings.
    if lightSwitch then assert(loadstring(read(assert(customLightSwitchSource)),'@'..customLightSwitchSource))()end
    local definitions=f.project('ActionQueueDefinitions')
    local operations=f.project('ActionQueueOperations')
    local radio=f.project('ActionQueueEditAdapters')
    local drinkRepair=f.project('DrinkFluidCompletion')
    local requireRepair=require
    require=function(module)
        if module=='PZSurvivorToolkit/DrinkFluidCompletion'then return drinkRepair end
        return requireRepair(module)
    end
    local itemAdapters=f.project('ActionQueueItemEditAdapters')
    local weights=PZSurvivorToolkit.ActionQueueWeights or f.project('ActionQueueWeights')
    local savedRequire=require
    require=function(module)
        if module=='PZSurvivorToolkit/ActionQueueItemEditAdapters'then return itemAdapters end
        if module=='PZSurvivorToolkit/ActionQueueEditAdapters'then return radio end
        if module=='PZSurvivorToolkit/ActionQueueWeights'then return weights end
        return savedRequire(module)
    end
    if loadCraft then
        f.native('shared/TimedActions/ISFixAction.lua')
        f.native('shared/TimedActions/ISCraftAction.lua')
        f.native('shared/Entity/TimedActions/ISHandcraftAction.lua')
        Events.OnPostSave,Events.OnElectricityChanged=Events.OnTick,Events.OnTick
        getTextManager=function()return {getFontHeight=function()return 12 end}end
        UIFont={Small='Small'};ISToolTip=ISBaseObject:derive('ISToolTip')
        f.native('client/Entity/ISEntityUI.lua')
        f.native('client/ISUI/ISInventoryPaneContextMenu.lua')
        getFirstLineOfClosure=NativeFirstLineOfClosure or function(callback)return debug.getinfo(callback,'S').linedefined+1 end
        convertToPZNetTable=function(value)return value end
        ResourceType={Item='Item'}
        HandcraftLogic={new=function(player)
            state.craftOwners=(state.craftOwners or 0)+1
            local owner={class='HandcraftLogic',stops=0}
            local function none()end
            owner.findCraftSurface,owner.getIsoObject,owner.getCraftBench=none,none,none
            owner.setIsoObject=function(_,object)assert(not object)end
            owner.getPlayer=function()return player end
            owner.getContainers=function(self)return self.containers end
            owner.setContainers=function(self,containers)self.containers=containers end
            owner.getRecipe=function(self)return self.recipe end
            owner.setRecipeFromContextClick=function(self,recipe,item)self.recipe,self.item=recipe,item end
            owner.isManualSelectInputs=function()return true end
            owner.isUsingRecipeAtHandBenefit=function()return false end
            owner.canPerformCurrentRecipe=function(self)return self.item:getContainer()==player:getInventory()end
            owner.getRecipeData=function(self)return self end
            owner.getAllInputItems=function(self)return ArrayList.new(self.item)end
            owner.getAllPutBackInputItems=function()return ArrayList.new()end
            owner.getVariableInputRatio=function()return 1 end
            owner.getManualInputsFor=function(self,_,items)items:add(self.item);return items end
            owner.getCraftActionTable=function(self)return self.pending end
            owner.isCraftActionInProgress=function(self)return self.pending~=nil end
            owner.startCraftAction=function(self,action)assert(not self.pending);self.pending=action end
            owner.stopCraftAction=function(self,cancelled)
                assert(self.pending)
                self.pending,self.cancelled=nil,cancelled
                self.stops=self.stops+1
            end
            return owner
        end}
        Actions={addOrDropItem=function()error('preview must not add craft output')end}
        log=function()end;DebugType={CraftLogic='CraftLogic'}
        f.player.hasAwkwardHands=function()return false end
        f.player.isLocalPlayer=function()return true end
        f.player.isDraggingCorpse=function()return false end
        f.player.isFarming=function()return false end
        f.player.getPrimaryHandItem=function(self)return self.primary end
        f.player.getSecondaryHandItem=function(self)return self.secondary end
        f.project('ActionQueueCraft')
    end
    f.project('ActionQueueEditModel')
    local policy=f.project('ActionQueuePolicy');policy.installContracts()
    if loadQueue then f.project('ActionQueueLabels');f.project('ActionQueue')end
    getActivatedMods=function()return {contains=function()return binding==true end}end
    if binding then assert(loadfile(ProjectRoot..'/PZSurvivorToolkit/42/media/lua/shared/PZSurvivorToolkit/TVMediaAction.lua'))()end
    local media=f.project('ActionQueueMedia')
    local installed=media.install()
    if changed~='ISBaseTimedAction.lua'and changed~='reader'then assert(installed,'actual media sources must install')end
    local recovery=f.project('ActionQueueRecoveryAdapters')
    local actualPlan=recovery.plan
    recovery.plan=function(records,character)
        local valid=recovery.validate(records,character)
        local actions,reason=actualPlan(records,character)
        assert((valid~=nil)==(actions~=nil),'validation and construction project the same live dependencies')
        return actions,reason
    end
    local function radioAction(mode,value,target)return ISRadioAction:new(mode,f.player,target,value)end
    local function mediaAction(tape,target,remove)return ISDeviceMediaAction:new(f.player,remove==true,tape,target:getSquare())end
    local function book(where)
        local b=item('Base.BookCarpentry1',where);b.class='Literature'
        local action=ISReadABook:new(f.player,b)
        return action,b
    end
    return {f=f,recovery=recovery,operations=operations,state=state,root=root,world=world,item=item,tv=tv,square=square,
        radio=radioAction,media=mediaAction,book=book,itemAdapters=itemAdapters,container=container,food=food,water=water}
end
local function capture(s,action,active)
    local record,reason=s.recovery.capture(action,active)
    assert(record,reason or 'capture failed')
    assert(record.action==nil and record.toolkitQueueOperation==nil and record.receipt==nil)
    return record
end

-- Untouched supported bodies require their exact live input and execute through
-- a fresh native constructor. Preview and Restore planning pay nothing.
for _,client in ipairs({false,true})do
    local s=setup();isClient=function()return client end
    local player=s.f.player
    local cereal=s.food();local bottle,fluid=s.water()
    local eat=ISEatFoodAction:new(player,cereal,.25)
    local drink=ISDrinkFluidAction:new(player,bottle,.5)
    local foodIntent,drinkIntent=capture(s,eat),capture(s,drink)
    local function plan(...)return s.recovery.plan({...},player)end
    assert(foodIntent.kind=='food'and foodIntent.portion==.25 and foodIntent.singleton)
    assert(drinkIntent.kind=='drink'and drinkIntent.fluidAmount==.5 and drinkIntent.singleton)
    assert(not s.recovery.capture(eat,true)and not s.recovery.capture(drink,true))
    eat.toolkitQueueOperation={toolkitStarted=true};assert(not s.recovery.capture(eat));eat.toolkitQueueOperation=nil
    drink.action={};assert(not s.recovery.capture(drink));drink.action=nil
    assert(not plan(foodIntent,foodIntent)and not plan(drinkIntent,drinkIntent),'unproved repeated doses stay unavailable')
    local planned=assert(plan(foodIntent,drinkIntent))
    assert(planned[1].Type=='ISQueueActionsAction'and planned[2].Type=='ISQueueActionsAction')
    local recaptured=capture(s,planned[1]);assert(recaptured.itemId==foodIntent.itemId and recaptured.portion==.25)
    local adds={}
    ISTimedActionQueue.add=function(action)adds[#adds+1]=action end
    player.Eat=function(_,item,portion,withTool)
        assert(item==cereal and portion==.25 and not withTool)
        s.state.writes=s.state.writes+1
    end
    player.DrinkFluid=function(_,item,portion,withTool)
        assert(item==bottle and portion==.5 and not withTool)
        s.state.writes=s.state.writes+1
        fluid.amount=fluid.amount*(1-portion)
    end
    local execute=function(command)command.addActionsFunction(player,unpack(command.args))end
    assert(s.state.writes==0)
    execute(planned[1]);execute(planned[2]);assert(#adds==2 and s.state.writes==0)
    assert(adds[1]~=eat and adds[1].item==cereal and adds[1].percentage==.25)
    assert(adds[2]~=drink and adds[2].item==bottle and adds[2].startRatio==.5 and adds[2].endRatio==.25)
    assert(adds[1]:complete() and adds[2]:complete() and s.state.writes==2 and fluid.amount==.25)

    local current=ISDrinkFluidAction:new(player,bottle,.5)
    fluid.amount=.125
    assert(not s.recovery.capture(current),'a pending drink prepared against an older fill is not rebased')
    assert(not plan(drinkIntent),'changed water amount blocks restore')
    fluid.amount=.5;fluid.tainted=true;assert(not plan(drinkIntent));fluid.tainted=false
    cereal.hunger=-.18;assert(not plan(foodIntent),'changed food quantity blocks restore');cereal.hunger=cereal.base
    cereal.container=s.world;assert(not plan(foodIntent));cereal.container=s.root
    player.fullness=3;assert(not plan(foodIntent));player.fullness=0
    local duplicate=s.food();duplicate.id=cereal.id;assert(not plan(foodIntent),'ambiguous live ID blocks restore')
    duplicate.container=nil
    cereal.eatType='2hand';assert(not plan(foodIntent));cereal.eatType=nil
    local changed=assert(plan(foodIntent));cereal.container=nil
    execute(changed[1]);assert(#adds==2,'execution skips an input lost after Restore')
    cereal.container=s.root
    local fresh=s.food();fresh.id=cereal.id;cereal.container=nil
    execute(assert(plan(foodIntent))[1]);assert(#adds==3 and adds[3].item==fresh,'matching live replica is selected by ID')
    local modified=assert(plan(foodIntent))
    ISEatFoodAction.new=function()error('unknown constructor must not run')end
    assert(not plan(foodIntent));execute(modified[1]);assert(#adds==3)
end

-- Stock sheet rope is an exact single-item handcraft. Replay only the
-- immutable recipe intent and the selected sheet's live ID.
do
    local s=setup(nil,nil,nil,nil,true)
    local player=s.f.player
    local function list(...)
        local values={...}
        return {class='List',size=function()return #values end,get=function(_,i)return values[i+1]end,
            contains=function(_,value)for _,item in ipairs(values)do if item==value then return true end end;return false end,
            add=function(_,item)values[#values+1]=item end}
    end
    ArrayList={new=list}
    local script={class='Item',getItemType=function()return 'base:normal'end,getReplaceOnUse=function()end,
        getReplaceOnDeplete=function()end,getOnBreak=function()end,hasComponents=function()return false end}
    local function sheet()
        local value=s.item('Base.Sheet')
        value.getCurrentUses=function()return 1 end
        value.getScriptItem=function()return script end;value.isBroken=function()return false end
        return value
    end
    local material=sheet()
    local input={containsItem=function(_,value)return value==script end,getResourceType=function()return ResourceType.Item end}
    local body=[[craftRecipe CraftSheetRope {
        timedAction = Making,
        time = 50,
        Tags = InHandCraft;CanBeDoneInDark,
        inputs {item 1 [Base.Sheet],} outputs {item 1 Base.SheetRope,}
    }]]
    local actionScript={}
    local recipe={class='CraftRecipe',getScriptObjectFullType=function()return 'Base.CraftSheetRope'end,
        getLoadedScriptBodies=function()return list('pz-vanilla',body)end,getTime=function()return 50 end,
        getTags=function()end,getTimedActionScript=function()return actionScript end,
        isCanBeDoneFromFloor=function()return false end,isAnySurfaceCraft=function()return false end,
        getInputs=function()return list(input)end,getIndexForIO=function(_,value)assert(value==input);return 0 end,
        getIOForIndex=function(_,index)if index==0 then return input end end}
    local resolved=recipe
    getScriptManager=function()return {getCraftRecipe=function(_,name)assert(name=='CraftSheetRope');return resolved end}end
    local function native(item,containers)
        return ISHandcraftAction:new(player,recipe,containers or list(s.root),nil,nil,{[0]=list(item)},list(item),nil,1,0)
    end
    local old=native(material)
    local intent=capture(s,old)
    assert(intent.kind=='handcraft' and intent.itemId==material.id and intent.singleton and not intent.craftRecipe)
    assert(not s.recovery.capture(old,true))
    old.actionScript={};assert(not s.recovery.capture(old),'a replaced timed action script cannot be reconstructed')
    old.actionScript=nil;assert(not s.recovery.capture(old),'a removed timed action script cannot be reconstructed')
    old.actionScript=actionScript
    old.craftStarted=true;assert(not s.recovery.capture(old));old.craftStarted=false
    old.onCompleteFunc=function()error('UI completion must stay with cancelled owner')end
    assert(not s.recovery.capture(old));old.onCompleteFunc=nil
    assert(not s.recovery.capture(native(material,list(s.root,s.world))))
    local automatic=native(material);automatic.manualInputs=nil;assert(not s.recovery.capture(automatic))
    local function plan(...)return s.recovery.plan({...},player)end

    -- The stock inventory producer ties the completion callback to one pending body.
    getPlayerInventory=function()return {inventoryPane={inventoryPage={backpacks={{inventory=s.root}}}}}end
    getPlayerLoot=function()return {inventoryPane={inventoryPage={backpacks={}}}}end
    ISCraftingUI={ReturnItemsToOriginalContainer=function(_,items)assert(#items==0)end}
    local priorRequire=require
    local refill=s.f.project('TorchRefill')
    require=function(name)
        if name=='PZSurvivorToolkit/TorchRefill'then return refill end
        return priorRequire(name)
    end
    local menu=s.f.project('TorchRefillReturn')
    require=priorRequire
    assert(menu.install())
    local anchor={character=player,begin=function()end}
    local queue=s.f.queue(anchor)
    ISInventoryPaneContextMenu.OnNewCraft(material,recipe,0,false)
    local waiting=assert(queue.queue[2],'stock inventory producer did not enqueue a body')
    local owner=waiting.onCompleteTarget
    local context=capture(s,waiting)
    assert(context.kind=='inventory-handcraft' and not plan(context),'a pending menu owner has no cancellation proof')
    local copied={}
    for key,value in pairs(context)do copied[key]=value end
    assert(not plan(copied),'copying the record must not bypass owner cancellation')
    local craft=PZSurvivorToolkit.ActionQueueCraft
    local impostor=native(material)
    impostor.force=false
    impostor:setOnComplete(waiting.onCompleteFunc,owner)
    assert(not s.recovery.capture(impostor),'the stock callback does not prove inventory provenance')
    assert(craft.cancelWaiting(waiting) and craft.cancelWaiting(waiting))
    queue:removeFromQueue(waiting)
    assert(not owner:getCraftActionTable() and owner.cancelled and owner.stops==1)
    assert(not plan(copied),'a copied record cannot inherit the original cancellation proof')
    local menuCommand=assert(plan(context))[1]
    assert(s.state.craftOwners==1,'planning must leave native owner allocation to execution')
    local recaptured=capture(s,menuCommand)
    assert(recaptured.itemId==material:getID() and plan(recaptured),'an untouched replay command remains recoverable')
    local otherSheet=sheet()
    context.itemId=otherSheet:getID()
    assert(not plan(context),'a cancelled selection cannot authorize a different sheet')
    context.itemId=material:getID()
    local tail={character=player,begin=function(self)self.began=true end,
        isValidStart=function()return true end}
    local function expand(command,completeIfEmpty)
        tail.began=false
        command.toolkitQueueOperation={}
        local executionQueue=s.f.queue(command,tail)
        command.action={forceComplete=function()
            if completeIfEmpty and executionQueue.queue[2]==tail then executionQueue:onCompleted(command)end
        end}
        command:start()
        return executionQueue
    end
    local tampered=assert(plan(context))[1]
    tampered.toolkitQueueCommand.snapshot.itemId=otherSheet:getID()
    assert(expand(tampered,true).current==tail and tail.began and s.state.craftOwners==1,
        'changing a planned command must not bind or consume a different sheet')
    for _,binding in ipairs({{ISInventoryPaneContextMenu,'OnNewCraftComplete'},{ISTimedActionQueue,'add'}})do
        local target,key=unpack(binding)
        local callback=target[key]
        local command=assert(plan(context))[1]
        target[key]=function()error('replaced inventory binding must not execute')end
        assert(not plan(context),'restore accepted replaced inventory binding '..key)
        assert(expand(command,true).current==tail and tail.began and s.state.craftOwners==1,
            'deferred command accepted replaced inventory binding '..key)
        target[key]=callback
    end
    material.container=nil
    assert(expand(menuCommand,true).current==tail and tail.began and s.state.craftOwners==1 and otherSheet.container==s.root,
        'losing the selected sheet before rebinding must skip the craft and preserve the independent suffix')
    material.container=s.root
    local rebindCommand=assert(plan(context))[1]
    local restored=expand(rebindCommand,false)
    local rebound=assert(restored.queue[2])
    local freshOwner=assert(rebound.onCompleteTarget)
    assert(freshOwner~=owner and freshOwner:getCraftActionTable()==rebound and rebound.items:get(0)==material
        and rebound.toolkitQueueOperation==rebindCommand.toolkitQueueOperation and restored.queue[3]==tail)
    assert(not s.recovery.rejectMenuCraftBeforeStart(restored,rebound),'the guard requires the current queue head')
    restored:removeFromQueue(rebindCommand)
    restored.current=rebound
    assert(not s.recovery.rejectMenuCraftBeforeStart(restored,rebound),'the selected sheet is still in inventory')
    material.container=nil
    assert(s.recovery.rejectMenuCraftBeforeStart(restored,rebound) and freshOwner.cancelled and freshOwner.stops==1
        and not freshOwner:getCraftActionTable() and not rebound.action and restored.queue[2]==tail
        and otherSheet.container==s.root,
        'losing the bound sheet must clean the fresh owner before allocation and keep the independent suffix')
    material.container=s.root

    -- Retagging a direct craft must not confer the inventory producer's
    -- right to skip a missing Sheet and continue the independent suffix.
    local forged={}
    for key,value in pairs(intent)do forged[key]=value end
    forged.kind='inventory-handcraft';forged.inventoryCraftIntent={}
    assert(not plan(forged) and not s.recovery.validate({forged},player))
    assert(not plan(intent,intent),'cannot consume the same craft input twice')
    local commands=assert(plan(intent))
    assert(s.state.writes==0)
    local adds={}
    ISTimedActionQueue.add=function(action)adds[#adds+1]=action end
    local function execute(command)command.addActionsFunction(player,unpack(command.args))end
    local replica=sheet();replica.id=material.id;material.container=nil
    execute(commands[1])
    local fresh=assert(adds[1])
    assert(fresh~=old and fresh.craftRecipe==recipe and fresh.actionScript==actionScript and fresh.manualInputs~=old.manualInputs
        and fresh.manualInputs[0]:get(0)==replica and fresh.containers:get(0)==s.root and not fresh.onCompleteFunc)
    local deferred=assert(plan(intent))[1]
    player.primary=s.item('Base.Nails');execute(deferred);assert(#adds==1 and not plan(intent));player.primary=nil
    replica.container=s.world;assert(not plan(intent));replica.container=s.root
    local oldBody=body
    body=body:gsub('Base.SheetRope','Base.Twine')
    assert(not plan(intent));execute(deferred);assert(#adds==1)
    body=oldBody
    local untouched=native(replica)
    assert(capture(s,untouched).itemId==intent.itemId)
    local function assertChangedMethod(owner,name)
        local original=rawget(owner,name)
        owner[name]=function()error('foreign craft method must never execute: '..name)end
        assert(not s.recovery.capture(untouched),'capture must reject changed craft method: '..name)
        assert(not plan(intent),'restore must reject changed craft method: '..name)
        execute(deferred);assert(#adds==1,'deferred restore must skip changed craft method: '..name)
        owner[name]=original
    end
    assertChangedMethod(ISHandcraftAction,'isValidStart')
    assertChangedMethod(ISHandcraftAction,'forceComplete')
    assertChangedMethod(ISBaseTimedAction,'isValidStart')
    assertChangedMethod(ISBaseTimedAction,'perform')
    local constructor=ISHandcraftAction.new
    ISHandcraftAction.new=function()error('foreign craft constructor must never execute')end
    assert(not plan(intent));execute(deferred);assert(#adds==1)
    ISHandcraftAction.new=constructor
    HandcraftLogic.new=function()error('replaced craft logic must never execute')end
    assert(not plan(intent));execute(deferred);assert(#adds==1)
    resolved=nil;assert(not plan(intent))
end

-- Preview scans the live inventory once, independent of the number of records,
-- and never allocates discarded deferred command actions.
do
    local s=setup()
    for _=1,4800 do s.item('Base.Nails')end
    local records={}
    for _=1,500 do records[#records+1]=capture(s,s.book())end
    local command,constructor=s.operations.command,ISQueueActionsAction.new
    local constructed=0
    -- A passive call hook preserves the factory identity required by validation.
    local trace=debug and debug.sethook and debug.getinfo
    if trace then
        debug.sethook(function(event)
            if event=='call'then
                local callback=debug.getinfo(2,'f').func
                if callback==command or callback==constructor then constructed=constructed+1 end
            end
        end,'c')
    end
    local writes=s.state.writes
    s.state.itemVisits,s.state.lookups=0,0
    for _=1,8 do assert(s.recovery.validate(records,s.f.player))end
    if trace then debug.sethook() end
    assert(constructed==0 and s.state.writes==writes,'validation has no constructor or saved-page effects')
    if trace then
        if TestCoverage then TestCoverage('constructor-call-trace','passed') end
    else
        if TestCoverage then TestCoverage('constructor-call-trace','skipped','Recovery constructor call trace SKIP (debug hooks unavailable).') end
    end
    assert(s.state.lookups==0 and s.state.itemVisits==8*#s.state.items,
        'preview work scales with inventory size rather than records times inventory size')
    local action=s.book();local record=capture(s,action)
    assert(s.recovery.validate({record},s.f.player))
    action.item.container=nil
    assert(not s.recovery.plan({record},s.f.player),'fresh construction cannot reuse preview item identities')
end

-- A small history keeps native early termination: unrelated suffixes are not
-- scanned once every distinct requested ID has its first recursive match.
do
    local s=setup();local record=capture(s,s.book())
    for _=1,4800 do s.item('Base.Nails')end
    s.state.itemVisits,s.state.lookups=0,0
    for _=1,8 do assert(s.recovery.validate({record},s.f.player))end
    assert(s.state.itemVisits==8 and s.state.lookups==0,'one first-item read visits only that item per preview')
    s.state.itemVisits=0
    assert(s.recovery.validate({record,record},s.f.player)and s.state.itemVisits==1,
        'early termination counts distinct requested IDs rather than records')
    local missingAction,missingItem=s.book();local missing=capture(s,missingAction)
    missingItem.container=nil
    s.state.itemVisits=0
    assert(not s.recovery.validate({record,missing},s.f.player)and s.state.itemVisits==4801,
        'an absent requested ID requires the complete candidate traversal despite an earlier match')
    assert(not s.recovery.plan({record,missing},s.f.player),'fresh construction retains missing-ID rejection')
end

-- Native recursive first-match order and direct-root witnesses remain authoritative.
do
    local s=setup()
    local nested=s.container()
    local bag=s.item('Base.Bag');bag.class='InventoryContainer';bag.nested=nested
    bag.getItemContainer=function(self)return self.nested end
    local hidden=s.item('Base.BookCarpentry1',nested)
    local action,direct=s.book();local record=capture(s,action)
    hidden.id=direct.id
    assert(not s.recovery.validate({record},s.f.player),'an earlier nested ID hides a later direct root witness')
    assert(not s.recovery.plan({record},s.f.player))
    assert(table.remove(s.state.items,1)==bag);s.state.items[#s.state.items+1]=bag
    assert(s.recovery.validate({record},s.f.player)and s.recovery.plan({record},s.f.player),
        'a direct item encountered before the duplicate nested ID remains the native first match')
    hidden.id=-1
    assert(s.recovery.validate({record},s.f.player))
    local conflict=s.item(direct.kind,s.world);conflict.id=direct.id
    local pickup=capture(s,ISInventoryTransferAction:new(s.f.player,conflict,s.world,s.root))
    assert(not s.recovery.validate({record,pickup},s.f.player),'different objects with one ID across endpoints conflict')
    -- Replacement after capture is supported, but its type and direct location
    -- must be reproven on every invocation rather than cached from the preview.
    direct.container=nil
    local replacement=s.item(record.itemType);replacement.class='Literature';replacement.id=record.itemId
    assert(s.recovery.validate({record},s.f.player)and s.recovery.plan({record},s.f.player))
    replacement.kind='Base.Other'
    assert(not s.recovery.validate({record},s.f.player)and not s.recovery.plan({record},s.f.player))
end

-- Planning and recapturing a recovered read are pure; its actual constructor is delayed.
do
    local s=setup();local action,book=s.book()
    action.action={isStarted=function()return true end}
    s.state.pages={['Base.BookCarpentry1']=25}
    local record=capture(s,action,true)
    local writes=s.state.writes
    local planned=assert(s.recovery.plan({record},s.f.player))
    assert(s.state.writes==writes and #planned==1 and planned[1].Type=='ISQueueActionsAction')
    local again=capture(s,planned[1],false)
    assert(again~=record and again.kind=='read'and again.itemId==book.id)
    local nextPlan=assert(s.recovery.plan({again},s.f.player))
    assert(nextPlan[1]~=planned[1]and nextPlan[1].toolkitQueueOperation==nil)
    -- Run only the owned deferred callback; native constructor must honor saved pages now.
    local added;ISTimedActionQueue.add=function(value)added=value end
    nextPlan[1].addActionsFunction(s.f.player,unpack(nextPlan[1].args))
    assert(added and added.Type=='ISReadABook'and added.startPage==25 and added~=action and s.state.writes>writes)
    s.state.pages['Base.BookCarpentry1']=100
    assert(not s.recovery.plan({record},s.f.player),'completed persistent books are not replayed')
end
do
    local s=setup();local action,book=s.book()
    book.getSkillTrained=function()return 'unknown'end
    assert(not s.recovery.capture(action,true),'active non-skill literature has no audited resume')
    assert(s.recovery.capture(action,false),'never-started positive-page reading can be reconstructed')
    action.onCompleteFunc=function()error('capture invoked a callback')end
    assert(not s.recovery.capture(action,false),'callback-bearing reading is unsupported')
end

-- Real controls are projected in order without mutating their actual device.
do
    local s=setup();local tv,data=s.tv();data.on=false
    local records={capture(s,s.radio('ToggleOnOff',nil,tv)),capture(s,s.radio('SetVolume',0.25,tv)),
        capture(s,s.radio('MuteVolume',nil,tv)),capture(s,s.radio('UnMuteVolume',0.4,tv)),
        capture(s,s.radio('SetChannel',300,tv)),capture(s,s.radio('MuteMicrophone',false,tv))}
    local planned=assert(s.recovery.plan(records,s.f.player))
    assert(#planned==6 and data.on==false and data.volume==0.5 and data.channel==200 and s.state.writes==0)
    assert(planned[2].secondaryItem==0.25 and planned[6].secondaryItem==false and planned[1].maxTime==30)
    s.state.itemVisits=0
    assert(s.recovery.validate(records,s.f.player)and s.state.itemVisits==0,'device-only projection does not inspect unrelated inventory')
    assert(not s.recovery.plan({records[2]},s.f.player),'a pending setter cannot assume the TV is on')
    data.on=true
    assert(not s.recovery.plan({records[4]},s.f.player),'unmute requires projected zero volume')
    data.power=0
    assert(not s.recovery.plan({records[2]},s.f.player),'setters retain their native power requirement')
    data.power=1;data.powerable=false
    assert(not s.recovery.plan({records[1]},s.f.player),'mains powerability is live')
    data.powerable=true;tv.gone=true
    assert(not s.recovery.plan(records,s.f.player),'gone exact target cannot recover')
end
do
    local s=setup();local tv,data=s.tv('IsoRadio')
    assert(s.recovery.plan({capture(s,s.radio('SetVolume',0.3,tv))},s.f.player))
    assert(not s.recovery.capture(s.radio('ToggleOnOff',nil,tv)),'battery/radio power toggles remain unsupported')
    assert(not s.recovery.capture(s.radio('SetVolume',0.3,tv),true),'active controls are never replayed')
    assert(not s.recovery.capture(s.radio('AddHeadphones',s.item(),tv)),'paid equipment is unsupported')
end

-- TV insert/play/eject use projected media, including the installed ownership wrapper.
for _,binding in ipairs({false,true})do
    local s=setup(nil,binding);local tv,data=s.tv();local tape=s.item()
    local insert=capture(s,s.media(tape,tv,false))
    local play=capture(s,s.radio('TogglePlayMedia',nil,tv))
    local eject=capture(s,s.media(nil,tv,true))
    local planned=assert(s.recovery.plan({insert,play,eject},s.f.player))
    assert(#planned==3 and planned[1].secondaryItem==tape and planned[3].isRemove==true
        and tape.container==s.root and data.media==false and s.state.writes==0)
    assert(not s.recovery.plan({play},s.f.player),'play needs a real or preceding inserted cassette')
    assert(not s.recovery.plan({eject},s.f.player),'empty-at-capture eject needs the captured prefix insertion')
    assert(not s.recovery.plan({insert,insert},s.f.player),'one exact tape cannot be debited twice')
    data.media=11
    local occupiedEject=capture(s,s.media(nil,tv,true))
    assert(s.recovery.plan({occupiedEject,insert},s.f.player),'prior eject can make room for a real tape')
    data.media=12
    assert(not s.recovery.plan({occupiedEject},s.f.player),'a different live VHS is not the old ejection target')
    assert(not s.recovery.capture(s.media(tape,tv,false),true),'active media has uncertain paid effects')
end

-- Pending singleton transfers use the actual native constructor and existing helper guards.
do
    local s=setup();local tv,data=s.tv();local tape=s.item('Base.VHS',s.world)
    local transfer=ISInventoryTransferAction:new(s.f.player,tape,s.world,s.root)
    local pickup=capture(s,transfer)
    local insert=capture(s,s.media(tape,tv,false))
    local play=capture(s,s.radio('TogglePlayMedia',nil,tv))
    local planned=assert(s.recovery.plan({pickup,insert,play},s.f.player))
    assert(#planned==3 and planned[1]~=transfer and planned[1].queueList~=transfer.queueList
        and planned[1].maxTime==transfer.maxTime and tape.container==s.world and s.state.writes==0)
    assert(not s.recovery.plan({insert,play},s.f.player),'projected pickup is required before insertion')
    s.root.capacity=1
    assert(not s.recovery.plan({pickup,insert},s.f.player),'planned media consumption cannot finance the pickup')
    s.root.capacity=50
    data.media=4
    local eject=capture(s,s.media(nil,tv,true))
    assert(not s.recovery.plan({eject,pickup},s.f.player),'unproven ejection output cannot certify later pickup capacity')
    transfer.queueList[1].items[2]=s.item()
    assert(not s.recovery.capture(transfer),'merged native transfer membership is unsupported')
end
do
    local s=setup();local item=s.item('Base.A',s.world)
    local original=ISInventoryTransferAction:new(s.f.player,item,s.world,s.root)
    local record=capture(s,original)
    item.weight=2
    local planned=assert(s.recovery.plan({record},s.f.player))
    local fresh=ISInventoryTransferAction:new(s.f.player,item,s.world,s.root)
    assert(planned[1].maxTime==fresh.maxTime and planned[1].maxTime~=original.maxTime,'transfer duration uses current native constructor inputs')
end
do
    local s=setup();local action,book=s.book(s.world)
    local pickup=capture(s,ISInventoryTransferAction:new(s.f.player,book,s.world,s.root))
    local reading=capture(s,action)
    local writes=s.state.writes
    assert(s.recovery.plan({pickup,reading},s.f.player),'projected existing book pickup satisfies reading')
    assert(s.state.writes==writes and book.container==s.world)
    assert(not s.recovery.plan({reading},s.f.player),'reading cannot invent the absent pickup')
    book.container=nil
    assert(not s.recovery.plan({pickup,reading},s.f.player),'missing item cannot be substituted')
end
do
    local s=setup();local a,b=s.item('Base.A',s.world),s.item('Base.B',s.world)
    local ra=capture(s,ISInventoryTransferAction:new(s.f.player,a,s.world,s.root))
    local rb=capture(s,ISInventoryTransferAction:new(s.f.player,b,s.world,s.root))
    s.root.capacity=1.5
    assert(s.recovery.plan({ra},s.f.player)and not s.recovery.plan({ra,rb},s.f.player),'cumulative incoming load is bounded')
end

do
    local s=setup();local target=s.square(5)
    local walk=ISWalkToTimedAction:new(s.f.player,target)
    local record=capture(s,walk)
    local planned=assert(s.recovery.plan({record},s.f.player))
    assert(planned[1]~=walk and planned[1].location==target and planned[1].maxTime==-1 and planned[1].stopOnRun==false)
    assert(not s.recovery.capture(walk,true),'active movement is not an audited paid-state resume')
    walk.additionalTest=function()error('capture invoked walk callback')end
    assert(not s.recovery.capture(walk),'walk callbacks cannot reconstruct arbitrary follow-up actions')
    s.state.squares[5]=s.square(5)
    assert(not s.recovery.plan({record},s.f.player),'replacement square identity is rejected')
end

-- Production hook order installs Queue's begin/stop before Media and Recovery.
do
    local s=setup(nil,true,true);local action=s.book();local tv=s.tv()
    local records={capture(s,action),capture(s,s.radio('SetVolume',0.3,tv)),capture(s,s.media(s.item(),tv,false))}
    local writes=s.state.writes
    assert(s.recovery.plan(records,s.f.player),'actual Queue/Policy begin and stop adoption retains recovery')
    assert(s.state.writes==writes,'production hooks do not make a read preview effectful')
end

-- The live shared command factory must retain the construction authority used
-- by validation. A later foreign factory cannot run during preview or Restore.
for _,variant in ipairs({'missing','foreign'})do
    local s=setup();local action=s.book();local record=capture(s,action)
    local calls=0
    if variant=='missing'then s.operations.command=nil
    else s.operations.command=function()calls=calls+1;return {}end end
    assert(not s.recovery.validate({record},s.f.player),'changed command factory revokes validation')
    assert(not s.recovery.plan({record},s.f.player)and calls==0,'changed command factory is rejected before invocation')
end

-- A locally replaced command lifecycle must not escape the deferred-read guard.
do
    local s=setup();local action=s.book();local record=capture(s,action)
    local writes=s.state.writes
    ISQueueActionsAction.isValid=function()s.state.writes=s.state.writes+1;error('foreign command validity must not execute')end
    assert(not s.recovery.validate({record},s.f.player),'validation retains the canonical command lifecycle proof')
    assert(not s.recovery.plan({record},s.f.player),'canonical command lifecycle is required after command construction')
    assert(s.state.writes==writes)
end

if customLightSwitchSource then
    local s=setup(nil,false,true,true)
    local action,book=s.book();local record=capture(s,action)
    action.action={isStarted=function()return true end}
    local active=capture(s,action,true)
    local writes=s.state.writes
    local planned=assert(s.recovery.plan({active},s.f.player))
    assert(s.recovery.plan({record},s.f.player)and s.state.writes==writes,'exact upstream complete wrapper retains pure active/pending reconstruction')
    local wrapper=ISReadABook.complete
    local added;ISTimedActionQueue.add=function(value)added=value end
    planned[1].addActionsFunction(s.f.player,unpack(planned[1].args))
    assert(added and added.complete==wrapper,'reconstructed native reading keeps the real installed completion wrapper')
    local paid,syncs,items=0,0,0
    addXpMultiplier=function()paid=paid+1 end
    sendSyncPlayerFields=function()syncs=syncs+1 end
    syncItemFields=function()items=items+1 end
    book.setJobDelta=function()end;book.getLearnedRecipes=function()end;book.hasModData=function()return false end
    s.f.player.getXp=function()return {getMultiplier=function()return 3 end}end
    s.f.player.isRecipeActuallyKnown=function()error('ordinary skill book must not enter the magazine recipe branch')end
    HaloTextHelper={addGoodText=function()error('ordinary skill book must not announce the magazine recipe')end}
    assert(added:complete()==true and paid==1 and syncs==1 and items==1 and book.readPages==100,
        'actual upstream wrapper delegates the native completion once without its magazine effects')
    book.kind='Base.Mag_LightSwitch'
    assert(not s.recovery.capture(action,true)and not s.recovery.capture(action,false),'the special magazine branch is unsupported')
    local generic,genericItem=s.book();genericItem.getSkillTrained=function()return 'unknown'end
    assert(not s.recovery.capture(generic,true),'generic active literature remains uncertain under the wrapper')
    for _,changed in ipairs({'custom-source','unknown-wrapper'})do
        local other=setup(changed=='custom-source'and changed or nil,false,true,true)
        local reading=other.book();local captured
        if changed=='unknown-wrapper'then
            captured=capture(other,reading)
            ISReadABook.complete=function()error('unknown wrapper must not execute')end
            assert(not other.recovery.plan({captured},other.f.player),'a later unknown completion wrapper revokes the plan')
        end
        assert(not other.recovery.capture(reading),'changed/unknown completion proof is rejected')
    end
    print('Recovery CustomLightSwitch: actual source, native delegation, pure reconstruction, magazine exclusion and closed changed wrappers passed.')
    if TestCoverage then TestCoverage('custom-light-switch','passed') end
else
    if TestCoverage then TestCoverage('custom-light-switch','skipped','Recovery CustomLightSwitch SKIP (set PZ_CUSTOM_LIGHT_SWITCH_SOURCE to the upstream CustomLightSwitch_ReadFix.lua).') end
end

-- Source/callback failures are closed before any new constructor can execute.
for _,file in ipairs({'ISReadABook.lua','WalkToTimedAction.lua','ISBaseTimedAction.lua'})do
    local s=setup(file);local action=s.book()
    local walk=ISWalkToTimedAction:new(s.f.player,s.square(5))
    if file~='WalkToTimedAction.lua'then assert(not s.recovery.capture(action))end
    if file~='ISReadABook.lua'then assert(not s.recovery.capture(walk))end
end
do
    local s=setup('reader');local book=s.book();local tv=s.tv()
    local writes=s.state.writes
    assert(not s.recovery.capture(book)and not s.recovery.capture(s.radio('SetVolume',0.2,tv)))
    assert(not s.recovery.capture(s.media(s.item(),tv,false)))
    assert(s.state.writes==writes,'malformed source readers fail without item or device effects')
end
for _,kind in ipairs({'read','walk','radio','media','transfer'})do
    local s=setup();local tv=s.tv();local action
    if kind=='read'then action=s.book()
    elseif kind=='walk'then action=ISWalkToTimedAction:new(s.f.player,s.square(5))
    elseif kind=='radio'then action=s.radio('SetVolume',0.2,tv)
    elseif kind=='media'then action=s.media(s.item(),tv,false)
    else action=ISInventoryTransferAction:new(s.f.player,s.item('Base.A',s.world),s.world,s.root)end
    local record=capture(s,action)
    local class=getmetatable(action)
    local writes=s.state.writes
    class.new=function()s.state.writes=s.state.writes+1;error('foreign constructor must not execute')end
    assert(not s.recovery.plan({record},s.f.player),kind..' changed constructor is rejected before invocation')
    assert(s.state.writes==writes,kind..' rejected constructor has no effects')
end
do
    local s=setup();local tv=s.tv()
    local record=capture(s,s.media(s.item(),tv,false))
    ISDeviceBatteryAction.getDeviceDataFromParameter=function()s.state.writes=s.state.writes+1;error('foreign helper')end
    assert(not s.recovery.plan({record},s.f.player)and s.state.writes==0,'changed constructor helper is rejected without effects')
end
print('Recovery adapters: actual native reconstruction, pure preview, projected TV/item dependencies, repeated recovery and closed unsupported effects passed.')

if TestCoverage then TestCoverage('native-contracts','passed') end
