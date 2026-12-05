if not isServer()then return end
local expected=require('STExperienceDefaults')
local rewards=require('STExperienceHostAuthority')
local states={}
local function xp(p)return{strength=p:getXp():getXP(Perks.Strength),lightfoot=p:getXp():getXP(Perks.Lightfoot)}end
Events.OnServerStarted.Add(function()print('[STEX_TEST] SERVER_READY')end)
Events.OnClientCommand.Add(function(module,command,player,args)
    if module~='STExperienceTest'then return end
    local ok,problem=pcall(function()
        local actor=player:getUsername()
        assert(actor=='client1'or actor=='client2','foreign Host actor')
        if command=='Seed'then
            assert(not states[actor],'duplicate seed request')
            for key,value in pairs(expected)do
                assert(args.defaults[key]==value and SandboxVars.STEXPERIENCE_B42[key]==value,'authority defaults differ '..key)
            end
            local inventory=player:getInventory()
            local ids={}
            while player:getInventoryWeight()<=player:getMaxWeight()*.6 do
                local item=assert(inventory:AddItem('Base.Log'))
                ids[#ids+1]=item:getID();sendAddItemToContainer(inventory,item)
            end
            assert(#ids>0,'fresh actor unexpectedly already overloaded')
            states[actor]={baseline=xp(player),time=getTimestampMs(),ids=ids}
            sendServerCommand(player,module,'Seeded',{ids=ids,baseline=states[actor].baseline})
        elseif command=='Complete'then
            local state=assert(states[actor],'missing actor seed')
            assert(not state.complete and args.movingMs>=16000 and args.distance>=8,'invalid or duplicate movement observation')
            assert(getTimestampMs()-state.time>=28000,'movement duration not plausible')
            local current=xp(player)
            local change={strength=current.strength-state.baseline.strength,lightfoot=current.lightfoot-state.baseline.lightfoot}
            assert(change.strength>=1 and change.lightfoot>=5,'authority XP did not change')
            assert(math.abs(change.strength-args.delta.strength)<.001 and math.abs(change.lightfoot-args.delta.lightfoot)<.001,'client and authority rewards differ')
            state.complete=true
            local row={actor=actor,id=player:getOnlineID(),delta=change,defaults=expected}
            print('[STEX_TEST] AUTHORITY '..require('QueueHealthEvents').encode(row))
            rewards.walkFinished(player,state.ids)
            sendServerCommand(player,module,'Accepted',row)
        else error('unknown authority command')end
    end)
    if not ok then
        print('[QUEUE_TEST] FAIL standardized-experience authority '..tostring(problem))
        sendServerCommand(player,module,'Failed',{error=tostring(problem)})
    end
end)
