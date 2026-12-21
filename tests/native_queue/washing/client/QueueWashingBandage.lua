local Proof=require 'PZSurvivorToolkit/SourceProof'
local M={}
local methods={'new','start','perform','complete','stop','isValid','getDuration'}
local transfer={new={'ISInventoryTransferAction.lua','CartTransferInterceptor.lua','TransferRestrictions.lua'},start={'ISInventoryTransferAction.lua','Proximity_ISInventoryTransferAction.lua'},
 perform={'ISInventoryTransferAction.lua','CartTransferInterceptor.lua','VisualUpdateQueue.lua'},complete={},stop={'ISInventoryTransferAction.lua','Proximity_ISInventoryTransferAction.lua'},
 isValid={'ISInventoryTransferAction.lua','Proximity_ISInventoryTransferAction.lua','Nested.lua'},getDuration={'ISBaseTimedAction.lua'}}
local wash={new={'WMI_PatchWashClothing.lua'},start={'ISWashClothing.lua'},perform={'ISWashClothing.lua'},complete={'WMI_PatchWashClothing.lua'},
 stop={'ISWashClothing.lua'},isValid={'WMI_PatchWashClothing.lua'},getDuration={'ISWashClothing.lua'}}
-- Prototype recipes come from the installed Build 42.23 Kahlua compiler.
-- Only the fixture observes these closures. It never adopts queue ownership.
local compatSource='ActionQueueCompat.lua'
local bandageSource='WMI_CleanBandagesContext.lua'
local submenuSource='WMI_WashingSubmenus.lua'
local captureFacts,verifyFacts=toolkitLuaCaptureFactsMatch,toolkitLuaCaptureFactsApiMatches
local function recipe(hash,parameters,upvalues,vararg,captures)
 return{fingerprint=hash,parameters=parameters,upvalues=upvalues,vararg=vararg,captures=captures or{}}
end
local function identity(slot,value)return{slot=slot,test='identity',value=value}end
local function capturedField(slot,key,value)return{slot=slot,test='field',key=key,predicate={test='identity',value=value}}end
local function capturedClosure(slot,proof)return{slot=slot,test='closure',recipe=proof}end
local function matches(callback,filename,proof)
 return toolkitLuaCaptureFactsMatch==captureFacts and toolkitLuaCaptureFactsApiMatches==verifyFacts
  and type(captureFacts)=='function'and type(verifyFacts)=='function'and verifyFacts(captureFacts)==true
  and Proof.closure(callback,filename,'transient')and captureFacts(callback,proof)==true
end
local function exactArgs(action,source)
 local args=action.onCompleteArgs
 if type(args)~='table'or getmetatable(args)or args[1]~=action then return false end
 if source and (args[2]~=source or args[3]~=true)then return false end
 for i=source and 4 or 2,8 do if args[i]~=nil then return false end end
 return true
end
local function exactItem(action,state,input)
 local item=action.item
 return state~=nil and input~=nil and item~=nil and action.character==state.player
  and item:getID()==input.id and item:getFullType()==input.kind
end
local function nativeStart(start)
 return Proof.closure(start,'ISInventoryTransferAction.lua')
  or Proof.closure(start,'Proximity_ISInventoryTransferAction.lua')
    and PZSurvivorToolkit.ActionQueueCompat.verifySources('EURY_CONTAINERS')
end
function M.reviewedBandagePickup(action,state,input)
 if action.Type~='ISInventoryTransferAction'or getmetatable(action)~=ISInventoryTransferAction
  or not exactItem(action,state,input)or action.srcContainer~=state.source or action.destContainer~=state.root
  or action.wmiFullType~=input.kind or not exactArgs(action,state.source)
  or not nativeStart(ISInventoryTransferAction.start)then return false end
 if action.wmiSelectedId~=nil then
  return action.wmiSelectedId==input.id and action.wmiBeforeIds==nil and Proof.own(action,'start')==nil
   and action.start==ISInventoryTransferAction.start
   and matches(action.onCompleteFunc,bandageSource,recipe('cc1b5f7b58d2ee03a4e22aa1fdda92359f5880c9984857d6ecad895ef6fa4dbf',3,9,false))
 end
 return matches(action.start,bandageSource,recipe('61db46dd94df4e8b263960179cd3d511e2564b8443558e4678b568a1185477e9',1,2,false,
   {identity(1,ISInventoryTransferAction.start)}))
  and matches(action.onCompleteFunc,bandageSource,recipe('4998790dcde1d54047eb6cba76683c61eb1e06054e8008e20f4691e719691ddb',3,10,false))
end
local function reviewedBagPickup(action,state,input)
 if not exactItem(action,state,input)or action.srcContainer~=state.source or action.destContainer~=state.root
  or action.wmiOriginalContainer~=state.source or action.wmiExpectedFullType~=input.kind
  or action.wmiWillTransform~=false or action.wmiRequireAdjSink~=true or action.allowMissingItems~=false
  or not exactArgs(action)then return false end
 local bound=action.wmiSelectedId~=nil
 if bound and (action.wmiSelectedId~=input.id or action.wmiBeforeInvIds~=nil)
  or not bound and type(action.wmiBeforeInvIds)~='table'then return false end
 local queueWash=bound and '98b485795056012028a9e317188286d00334ebac20230d9ee6b3cc86e064fff2'
  or '796c7adad4d9f2dd1c626cba10bbe9b2f84656bad7befc8eb2641811755beb0e'
 local original=recipe('b256d8c1d900bace91de585c1b497b42166d2a0c12bc8d03f973d65b80373bdb',1,1,false,
  {capturedClosure(0,recipe(queueWash,2,7,false))})
 if matches(action.onCompleteFunc,submenuSource,original)then return true end
 local scope=recipe('4fdd62c1518863e9c74b578a4c5b7338079663ae3fb769c8135fe9917a0bb023',2,9,true)
 return matches(action.onCompleteFunc,compatSource,
  recipe('10473f7a811d0062340701f46f04d4694e5e48b8794381d9b456fcf5c9fda4c7',0,3,true,
  {capturedClosure(0,scope),capturedField(1,'transfer',action),capturedField(1,'root',state.root),
   capturedField(1,'character',state.player),capturedField(1,'sink',state.sink),capturedClosure(2,original)}))
end
local function reviewedBagWash(action,state,input,pickup)
 return pickup~=nil and exactItem(action,state,input)and action.sink==state.sink
  and action.item:getContainer()==state.root and not action.wmiReturnContainer and not action.wmiWaterOverride
  and ISWashClothing.begin==ISBaseTimedAction.begin
  and matches(action.begin,compatSource,recipe('9f437ef863d5043df029a13f700f9daa4904a56514d819373b5d76f462e4e09c',1,10,true,
   {identity(1,action),identity(3,ISWashClothing),capturedField(9,'transfer',pickup),
    capturedField(9,'root',state.root),capturedField(9,'character',state.player),capturedField(9,'sink',state.sink)}))
end
function M.reviewedFallback(action,state,garment,bandage,priorPickup)
 local kind=action.Type;local owner=_G[kind];local expected=kind=='ISInventoryTransferAction'and transfer or kind=='ISWashClothing'and wash
 local origins={};local facts={classMatches=type(owner)=='table'and getmetatable(action)==owner,constructorMatches=type(owner)=='table'and action.new==owner.new or false,
  classCompleteNil=type(owner)=='table'and owner.complete==nil or false,instanceCompleteNil=action.complete==nil,approvedConstructor=false}
 for _,name in ipairs(methods)do
  local ok,value=pcall(getFilenameOfClosure,action[name]);origins[name]=ok and tostring(value)or 'not-closure'
 end
 local function reject()return false,origins,facts end
 if type(owner)~='table'or not expected or getmetatable(action)~=owner then return reject()end
 local bandagePickup=bandage~=nil and M.reviewedBandagePickup(action,state,bandage)
 local bagPickup=kind=='ISInventoryTransferAction'and reviewedBagPickup(action,state,garment)
 local bagWash=kind=='ISWashClothing'and action.begin~=owner.begin and reviewedBagWash(action,state,garment,priorPickup)
 if kind=='ISInventoryTransferAction'and bandage and not bandagePickup then return reject()end
 if kind=='ISWashClothing'and action.begin~=owner.begin and not bagWash then return reject()end
 for _,name in ipairs(methods)do
  local callback=action[name];local found=kind=='ISWashClothing'and name=='complete'and require('PZSurvivorToolkit/WashWaterRule').matchesComplete(callback)
  if kind=='ISInventoryTransferAction'and name=='complete'then found=facts.classCompleteNil and facts.instanceCompleteNil end
  if name=='start'and bandagePickup and action.wmiSelectedId==nil then found=true end
  for _,filename in ipairs(name=='complete'and kind=='ISWashClothing'and{}or expected[name])do if Proof.closure(callback,filename)then
   found=true
   if filename=='CartTransferInterceptor.lua'or filename=='VisualUpdateQueue.lua'or filename=='TransferRestrictions.lua'then
    local carts=PZSurvivorToolkit.ActionQueueCarts;if not carts or not carts.status or carts.status()~=true then return reject()end
   elseif (filename=='Proximity_ISInventoryTransferAction.lua'or filename=='Nested.lua')and not PZSurvivorToolkit.ActionQueueCompat.verifySources('EURY_CONTAINERS')then return reject()end
   break
  end end
  if not found then return reject()end
  if kind=='ISInventoryTransferAction'and name=='new'then
   local carts=PZSurvivorToolkit.ActionQueueCarts
   facts.approvedConstructor=carts and carts.isTransferConstructor and carts.isTransferConstructor(callback)==true or false
   if not facts.approvedConstructor and Proof.closure(callback,'ISInventoryTransferAction.lua')then
    facts.approvedConstructor=Proof.matches('media/lua/client/TimedActions/ISInventoryTransferAction.lua',3739549534,nil,true)
     and Proof.matches('media/lua/shared/TimedActions/ISBaseTimedAction.lua',3104185167,nil,true)
   end
   if not facts.approvedConstructor then return reject()end
  end
  if callback~=owner[name]and not(name=='start'and bandagePickup and action.wmiSelectedId==nil)then return reject()end
 end
 for name,value in pairs(action)do
  if type(value)=='function'and name~='start'and not(name=='onCompleteFunc'and (bandagePickup or bagPickup))
   and not(name=='begin'and bagWash)then return reject()end
 end
 if action.onCompleteFunc and not (bandagePickup or bagPickup)then return reject()end
 if action.onStartFunc or action.onCancelFunc or action.onFailFunc or action.additionalTest or action.retriggerLastAction then return reject()end
 facts.bagPickup=bagPickup==true
 facts.bagWash=bagWash==true
 return true,origins,facts
end
return M
