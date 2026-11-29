-- Exercise the installed declarations as a whole. A new tool role must be
-- qualified before treating its item as a retained tool or paid material.
if not (VRORecipesSource and VROPartListsSource and VSOCraftRecipes and VSOCraftInputs
    and VSOCraftRewards and NativeActionRoot) then
    if TestCoverage then TestCoverage('source-contract','skipped','Requires --game, --vro-source and --vso-source') end
    return
end

local function run(source,name,env)
    local chunk=assert(loadstring(source,'@'..name))
    return setfenv(chunk,env)()
end

local function verifyRepairSelectors()
    local known={
        primary={['Base.BlowTorch']=true,['VRO.FixAFlat']=true},
        primaryTag={Hammer=true,Screwdriver=true,SewingNeedle=true,Wrench=true},
        wearTag={WeldingMask=true},
    }
    local recipes=run(VRORecipesSource,'VRO_Recipes.lua',{}).recipes
    local seen,cutters={},{}
    for _,recipe in ipairs(recipes) do
        for _,fixer in ipairs(recipe.fixers) do
            for _,owner in ipairs({recipe,fixer}) do
                local function inspectGlobal(entry)
                    if entry and entry.consume==false then
                        assert(not entry.tag and not entry.item and table.concat(entry.tags,'/')=='Scissors/SharpKnife'
                            and table.concat(entry.flags,'/')=='IsNotDull/MayDegradeLight','unreviewed retained VRO tool')
                        for _,tag in ipairs(entry.tags) do cutters[tag]=true end
                    end
                end
                inspectGlobal(owner.globalItem)
                for _,entry in ipairs(owner.globalItems or {}) do inspectGlobal(entry) end
            end
            for _,declaration in ipairs({recipe.equip or {},fixer.equip or {}}) do
                for slot,value in pairs(declaration) do
                    if slot~='showModel' and slot~='flags' then
                        assert(known[slot] and known[slot][value], 'unreviewed VRO repair selector '..slot..' '..tostring(value))
                        seen[value]=true
                    end
                end
            end
        end
    end
    assert(cutters.Scissors and cutters.SharpKnife,'missing retained VRO cutting tools')
    for _,values in pairs(known) do
        for name in pairs(values) do assert(seen[name],'review obsolete VRO tool coverage: '..name) end
    end
end

local function javaList(items)
    return {size=function() return #items end,get=function(_,i) return items[i+1] end,
        contains=function(_,v) for _,item in ipairs(items) do if v==item then return true end end return false end}
end

-- Real craft UI and native put-back callbacks. RecipeData and Java inventory
-- actions are modeled at the boundary; the checks concern queued moves only.
local function verifyCraftMenu(tools)
    local root,bag,gear={}, {}, {}
    local actor={getInventory=function() return root end,hasTrait=function() return false end}
    local rows={}
    local env=setmetatable({require=function() end, ISPanelJoypad={derive=function()return {} end},
        getTextManager=function()return {getFontHeight=function() return 12 end}end, UIFont={},
        CharacterTrait={},instanceof=function(it,kind) return type(it)=='table' and kind=='InventoryItem' end,
        DebugType={CraftLogic='craft'},log=function()end,
        ISTimedActionQueue={add=function(row) rows[#rows+1]=row end}}, {__index=_G})
    local function loadNative(relative)
        local chunk=assert(loadfile(NativeActionRoot..'/'..relative))
        setfenv(chunk,env)()
    end
    loadNative('client/Entity/ISUI/CraftRecipe/ISWidgetHandCraftControl.lua')
    loadNative('client/ISUI/ISCraftingUI.lua')
    env.ISInventoryPaneContextMenu={transferIfNeeded=function(_,item)
        rows[#rows+1]={item=item,src=item:getContainer(),dest=root}
    end}
    env.ISInventoryTransferUtil={newInventoryTransferAction=function(_,item,src,dest)
        return {item=item,src=src,dest=dest,setAllowMissingItems=function(self,value) self.allowMissing=value end}
    end}
    for _,name in ipairs(tools) do gear[#gear+1]={name=name,getContainer=function()return bag end} end
    -- Java CraftRecipeData.getAllPutBackInputItems excludes dontPutBack inputs.
    -- These recipes have no such flag. Destroyed parts get an allow-missing
    -- native row and make no physical return when they no longer exist.
    gear[#gear+1]={name='vehicle part',getContainer=function()return bag end}
    local items=javaList(gear)
    local data={getAllInputItems=function()return items end,getAllPutBackInputItems=function()return items end}
    local body={setOnStart=function()end,setOnComplete=function()end,setOnCancel=function()end}
    env.ISEntityUI={HandcraftStartMultiple=function()return {body}end}
    local logic={isCraftActionInProgress=function()return false end,getRecipeData=function()return data end,
        isUsingRecipeAtHandBenefit=function()return false end,updateManualInputAllowedItemTypes=function()end,
        getRecipe=function()return {isCanBeDoneFromFloor=function()return false end}end}
    env.ISWidgetHandCraftControl.startHandcraft({logic=logic,player=actor},false)
    assert(#rows==2*#gear+1 and rows[#gear+1]==body)
    for i,item in ipairs(gear) do
        local pickup,putback=rows[i],rows[#gear+1+i]
        assert(pickup.item==item and pickup.src==bag and pickup.dest==root)
        assert(putback.item==item and putback.src==root and putback.dest==bag and putback.allowMissing)
    end
end

local definitions,injected,profiles={}, {}, {}
local vro={}
local partLists=run(VROPartListsSource,'VRO_PartLists.lua',setmetatable({require=function()return vro end},{__index=_G}))
local env=setmetatable({isServer=function()return false end,
    require=function(name) if name=='VRO_PartLists' then return partLists end return vro end,
    Events={OnInitWorld={},OnGameStart={Add=function()end}},
    ScriptManager={instance={getItem=function(_,name)return name end,
        getCraftRecipe=function(_,name)return definitions[name] end}}},{__index=_G})
run(VSOCraftRewards,'VRO_SalvageOnCreate.lua',env)
for name,block in VSOCraftRecipes:gmatch('craftRecipe%s+([%w_]+)%s*(%b{})') do
    local inputs=assert(block:match('inputs%s*(%b{})'))
    local callback=assert(block:match('OnCreate%s*=%s*RecipeCodeOnCreate%.([%w_]+)'))
    assert(type(env.RecipeCodeOnCreate[callback])=='function' and block:match('outputs%s*{%s*}'),name)
    local player={getPlayerNum=function()return 0 end}
    local selectedKey=assert(callback:match('^SalvageModuleReturns(.+)$'))
    for _,client in ipairs({false,true}) do
        local payments=0
        env.isClient=function() return client end
        env.instanceof=function(value,kind) return value==player and kind=='IsoPlayer' end
        env.getSpecificPlayer=function(index) assert(index==0);return player end
        env.sendClientCommand=function(actor,module,command,args)
            assert(client and actor==player and module=='vro_salvage' and command=='doReturns'
                and args.recipe==selectedKey and args.playerIndex==0)
            payments=payments+1
        end
        env.VRO_Salvage_Server_DoReturns=function(actor,key)
            assert(not client and actor==player and key==selectedKey)
            payments=payments+1
        end
        env.RecipeCodeOnCreate[callback](nil,nil,player)
        assert(payments==1,'expected a single native salvage reward for '..name)
    end
    local tools={}
    for line in inputs:gmatch('[^\r\n]+') do
        if line:match('^%s*item%s') then
            assert(not line:find('DontPutBack',1,true),name)
            local tag=line:match('tags%[([^%]]+)%]%s*mode:keep')
            local fuel=line:match('item%s+[2-5]%s+%[Base%.BlowTorch%]%s*,')
            assert(fuel or tag=='WeldingMask' or tag=='Saw' or tag=='Scissors;SharpKnife',
                'unreviewed salvage input: '..line)
            if tag=='Saw' or tag=='Scissors;SharpKnife' then
                assert(line:find('MayDegradeLight',1,true),'missing native tool wear for '..name)
            end
            tools[#tools+1]=tag or 'Base.BlowTorch'
        end
    end
    assert(#tools>0 and not definitions[name],name)
    profiles[table.concat(tools,'/')]=tools
    definitions[name]={Load=function(_,key,script)
        assert(key==name and script:find('mode:destroy',1,true) and not injected[name],name)
        injected[name]=true
    end}
end
local inject
env.Events.OnInitWorld.Add=function(callback) inject=callback end
run(VSOCraftInputs,'PartSalvageRecipeHandler.lua',env)
assert(inject)()
for name in pairs(definitions) do assert(injected[name],'missing consumed part for '..name) end
assert(profiles['Base.BlowTorch/WeldingMask'] and profiles.Saw and profiles['Scissors;SharpKnife'])
for _,tools in pairs(profiles) do verifyCraftMenu(tools) end
verifyRepairSelectors()
if TestCoverage then TestCoverage('source-contract','passed') end
print('PASS installed VRO repair selectors, salvage tool profiles, destroyed parts and native craft put-back ordering')
