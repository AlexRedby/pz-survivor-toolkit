local M={}
-- Include every nearby zombie and every actually visible zombie, even beyond
-- the local envelope. Shooting separately bounds the equipped gun's range.
local radius=32
local function scan(owned,log,observe)
    local p=getSpecificPlayer(0);local list=getCell():getZombieList()
    local row={cellCount=list:size(),radius=radius,foreign={},owned=0,nearest=-1}
    for index=0,list:size()-1 do
        local zombie=list:get(index)
        local distance=math.sqrt((zombie:getX()-p:getX())^2+(zombie:getY()-p:getY())^2)
        if row.nearest<0 or distance<row.nearest then row.nearest=distance end
        local visible=stexFixtureVisible(zombie)
        if zombie==owned then row.owned=row.owned+1
        elseif distance<=radius or visible then
            row.foreign[#row.foreign+1]={x=zombie:getX(),y=zombie:getY(),z=zombie:getZ(),distance=distance,visible=visible}
        end
    end
    if log or #row.foreign>0 then print('[STEX_TEST] SCENE_SNAPSHOT '..require('QueueHealthEvents').encode(row))end
    if not observe then
        assert(#row.foreign==0,'unexpected native zombie in the local or visible target scene')
        assert(row.owned==(owned and 1 or 0),'owned native target identity missing')
    end
    return row
end
function M.empty()
    return scan(nil,false)
end
function M.observe()return scan(nil,true,true)end
function M.clearAt(square,margin)
    local list=getCell():getZombieList()
    for index=0,list:size()-1 do
        local zombie=list:get(index)
        if (zombie:getX()-square:getX()-.5)^2+(zombie:getY()-square:getY()-.5)^2<=(radius+margin)^2 then return false end
    end
    return true
end
function M.profile()
    assert(not isClient()and not isServer()and getWorld():getWorld()=='QueueStartup','isolated SP target world required')
    assert(not getDebug(),'target scene must use ordinary non-debug spawning')
    local values={}
    for key,value in pairs({Zombies=5,['ZombieConfig.PopulationMultiplier']=0,['ZombieConfig.PopulationStartMultiplier']=0})do
        local option=assert(getSandboxOptions():getOptionByName(key),'native target sandbox option missing '..key)
        assert(option:getValue()==value,'native target sandbox value differs '..key)
        values[key]=option:getValue()
    end
    assert(SandboxVars.Zombies==5 and SandboxVars.ZombieConfig.PopulationMultiplier==0
        and SandboxVars.ZombieConfig.PopulationStartMultiplier==0,'target sandbox Lua/native values disagree')
    assert(stexFixtureZombiesEnabled(),'native engine still disables controlled targets')
    return values
end
function M.verify()
    local values=M.profile()
    local observed=scan(nil,true)
    assert(getSpecificPlayer(0):getStats():getNumVisibleZombies()==0,'native visibility counter is not empty before target creation')
    local row={sandbox=values,nativeEnabled=true,debug=false,preexisting=0,radius=radius,
        cellPreexisting=observed.cellCount,nearestPreexisting=observed.nearest}
    print('[STEX_TEST] TARGET_SCENE '..require('QueueHealthEvents').encode(row))
    return row
end
function M.owned(zombie)
    scan(zombie,false)
end
return M
