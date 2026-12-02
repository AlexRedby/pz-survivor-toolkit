-- Observe the chosen native drying episode without replacing any class method.
local F=require 'QueueFieldRestoration'
local T=PZSurvivorToolkit
local L={}
local active
local methods={'new','isValid','update','useAndDry','start','stop','perform','complete','serverStart','animEvent','getDuration'}
local function q(s)return ISTimedActionQueue.getTimedActionQueue(s.player)end
local function intact(s)
 for name,callback in pairs(s.methods)do assert(ISDryMyself[name]==callback and s.body[name]==callback,'native drying callback changed '..name)end
end
local function tail(s)
 if s.tail then return s.tail end
 for _,action in ipairs(q(s).queue)do
  if action.Type=='ISDrinkFluidAction'and action.item and action.item:getID()==s.ids.tailId then
   assert(not s.tail,'duplicate independent drying tail');s.tail=action
  end
 end
 return s.tail
end
local function bind(s,action,native)
 assert(action==s.body and action.character==s.player and action.action==native and native~=nil,'drying episode identity differs')
 assert(not s.native or s.native==native,'drying native episode replaced');s.native=native
 intact(s)
 local e=s.evidence;local item=action.item
 e.nativeDrying.nativeRef=tostring(native)
 if action:isStarted()then
  e.nativeDrying.started=true;e.bodyDuration=e.bodyDuration or action.maxTime
  e.bodyItemId=e.bodyItemId or item and item:getID()or false
  if not e.bodyProgress then
   local delta=action:getJobDelta()
   if delta>0 then e.bodyProgress=true
   elseif delta==0 then
    local snapshot=F.snapshot(s)
    local paid=snapshot and(snapshot.input and snapshot.input.uses<s.ids.baseline.input.uses or #snapshot.outputs==1)
    if paid then
     -- Native Use may invalidate a one-charge towel on its first update.
     e.bodyProgress=true;e.nativeDrying.paidUseAtZeroDelta=true
    end
   end
  end
 end
end
local function observe(callback)
 return function(...)
  if not active then return end
  local ok,result=pcall(callback,...);if not ok then active.failure=tostring(result);return false end
  return result==true
 end
end
assert(T.ActionQueueLifecycle.registerObserver('fixture-field-drying',{
 started=observe(function(action)
  local s=active;if action.character~=s.player then return end
  if action.Type=='ISDrinkFluidAction'and action.item and action.item:getID()==s.ids.tailId then
   assert(not s.tail or s.tail==action,'independent drying tail replaced');s.tail=action
   s.evidence.nativeDrying.tailStarted=true
  end
 end),
 begin=observe(function(action,phase)
  local s=active;if action~=s.body or(phase~='perform'and phase~='complete')then return end
  bind(s,action,action.action)
  local e=s.evidence.nativeDrying;e.events[#e.events+1]={boundary='begin',phase=phase,succeeded=false,nativeRef=tostring(s.native)}
  return true
 end),
 finish=observe(function(action,phase,succeeded)
  local s=active;if action~=s.body or(phase~='perform'and phase~='complete')then return end
  bind(s,action,action.action)
  local e=s.evidence.nativeDrying;e.events[#e.events+1]={boundary='finish',phase=phase,succeeded=succeeded==true,nativeRef=tostring(s.native)}
  if phase=='perform'and succeeded then
   e.performed=true;e.tailDisposition='retained'
  end
  return true
 end),
}))
function fieldRestorationNativeStop(action,native,boundary,succeeded,details)
 local s=active;if not s or action~=s.body then return end
 bind(s,action,native)
 assert(details.source=='disposable-jvm-stop'and details.probeClass=='net.alexredby.fieldstopprobe.Main'
  and details.nativeClass=='zombie.characters.CharacterTimedActions.LuaTimedActionNew'and details.callbackUnchanged==true,'drying stop probe source differs')
 local e=s.evidence.nativeDrying
 if boundary=='entry'then
  assert(#e.stops==0 and not succeeded and not details.callbackObserved and not details.callbackSucceeded,'duplicate or invalid drying stop entry')
 else
  assert(boundary=='returned'and #e.stops==1 and succeeded==true and details.callbackObserved==true and details.callbackSucceeded==true,'native drying stop did not succeed')
  e.stopped=true
  local independent=tail(s);assert(independent,'native drying stop lost its captured tail')
  e.tailDisposition=q(s):indexOf(independent)~=-1 and'retained'or'removed'
 end
 local row={boundary=boundary,phase='stop',succeeded=succeeded==true,nativeRef=tostring(native)}
 for key,value in pairs(details)do row[key]=value end
 e.stops[#e.stops+1]=row
end
function L.begin(state,evidence)
 active=nil;if state.ids.ground then return end
 local s={player=state.player,ids=state.ids,body=assert(state.body),evidence=evidence,methods={}}
 for _,name in ipairs(methods)do
  local callback=assert(ISDryMyself[name],'native drying method missing '..name)
  local filename=getFilenameOfClosure(callback)
  assert(type(filename)=='string'and filename:gsub('\\','/'):match('([^/]+)$')=='ISDryMyself.lua','foreign drying callback source '..name)
  s.methods[name]=callback
 end
 evidence.nativeDrying={type='ISDryMyself',inputId=state.ids.inputId,stopSource=getFilenameOfClosure(s.methods.stop),performSource=getFilenameOfClosure(s.methods.perform),stopRequest=false,events={},stops={},started=false,performed=false,stopped=false,tailStarted=false}
 active=s
end
function L.tick(state,evidence)
 local s=active;if not s or s.ids~=state.ids then return end
 assert(not s.failure,s.failure);intact(s);tail(s)
 if q(s).current==s.body and s.body.action then bind(s,s.body,s.body.action)end
end
function L.done(state,evidence)
 if state.fieldLifecycleDone then assert(state.towelTerminal,'completed drying terminal disappeared');return true end
 local s=assert(active,'drying lifecycle scene missing');L.tick(state,evidence)
 local e=evidence.nativeDrying
 assert(e.started and s.native and s.body.action==s.native and not s.player:getCharacterActions():contains(s.native)
  and q(s):indexOf(s.body)==-1,'chosen drying episode has not drained')
 assert(e.performed~=e.stopped,'drying lacks one unambiguous native terminal')
 assert(not e.stopped or #e.stops==2,'drying stop callback evidence missing')
 assert(state.ids.case~='towel-stop'or e.stopped and e.tailDisposition=='removed','movement stop did not remove the original tail')
 local disposition=state.ids.case~='towel-stop'and(e.performed or evidence.editor==true)and'retained'or'removed'
 assert(e.tailDisposition==disposition,'native drying lost its contractually independent tail')
 local expected=disposition=='retained'
 assert(e.tailStarted==expected and evidence.tailProgress==expected,'drying actual tail differs from native terminal disposition')
 e.callbacksUntouched=true;e.nativeDrained=true
 local snapshot=assert(F.snapshot(state));local output=snapshot.outputs[1]
 local terminal={source='chosen-native-drying',outcome=e.performed and'performed'or'stopped',nativeRef=tostring(s.native),
  inputId=state.ids.inputId,outputId=output and output.id or false,tailDisposition=e.tailDisposition,editor=evidence.editor}
 F.publishTerminal(state,terminal)
 state.fieldLifecycleDone=true;active=nil
 return true
end
return L
