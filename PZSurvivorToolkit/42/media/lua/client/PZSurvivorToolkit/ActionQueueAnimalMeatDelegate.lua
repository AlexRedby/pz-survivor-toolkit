-- Observe the selected WPANC wrapper without replacing it or replaying recovery.
local Proof=require 'PZSurvivorToolkit/SourceProof'
local Delegate={}
function Delegate.capture(class)
    local mod='WildernessProgressionArcheryNexusCompanion'
    local wp=WPANC
    local recovery=wp and Proof.own(wp,'ArrowRecovery')
    local callback=class and Proof.own(class,'complete')
    local predecessor=recovery and Proof.own(recovery,'removeMeatPredecessor')
    local facts,api=toolkitLuaCaptureFactsMatch,toolkitLuaCaptureFactsApiMatches
    local unpacker=table.unpack or unpack
    if not recovery or callback~=Proof.own(recovery,'removeMeatWrapper')
        or not getActivatedMods():contains(mod) or type(facts)~='function' or type(api)~='function'
        or not api(facts) or not Proof.closure(callback,'WPANC_ArrowRecoveryServer.lua')
        or not Proof.closure(predecessor,'ISRemoveMeatFromAnimal.lua')
        or not Proof.matches('media/lua/server/WPANC_ArrowRecoveryServer.lua',4055608426,mod,true) then return end
    local native={fingerprint='b8ed9e11f0ab3a1dd4b4fe0f193439d690b43047709afa14c09a99347997942b',
        parameters=1,upvalues=0,captures={}}
    -- Full native compilation: wrapper slots are Recovery, predecessor,
    -- unpackArguments and isAuthoritative. Include its nested pcall body.
    local recipe={fingerprint='30683385b742775308ea8eb63b8af395f933235453e744b01e52459f09e56bd9',
        parameters=1,upvalues=4,vararg=true,captures={
            {slot=0,test='identity',value=recovery},
            {slot=1,test='identity',value=predecessor},
            {slot=1,test='closure',recipe=native},
            {slot=2,test='identity',value=unpacker},
            {slot=3,test='closure',recipe={fingerprint='c5ce6dafe931ff96927002fe3a484e663a7d07726d46b6337572ab2833b0e500',
                parameters=0,upvalues=0,captures={}}},
        }}
    local watch=Proof.captureBindings({
        {owner=_G,keys={'WPANC','toolkitLuaCaptureFactsMatch','toolkitLuaCaptureFactsApiMatches','unpack','isClient','pcall','error'}},
        {owner=table,keys={'unpack'}},{owner=wp,keys={'ArrowRecovery'}},
        {owner=recovery,keys={'removeMeatWrapper','removeMeatPredecessor','consumeAnimalRecovery'}},
        {owner=class,keys={'complete'}},
    })
    if not watch then return end
    local function current()
        return watch() and WPANC==wp and wp.ArrowRecovery==recovery
            and class.complete==callback and recovery.removeMeatWrapper==callback
            and recovery.removeMeatPredecessor==predecessor
            and toolkitLuaCaptureFactsMatch==facts and toolkitLuaCaptureFactsApiMatches==api
            and (table.unpack or unpack)==unpacker and api(facts)==true and facts(callback,recipe)==true
    end
    if not current() then return end
    return current
end
return Delegate
