-- Bare powered TV for crossing the native channel button's singleton setter.
local F={}
function F.powerCase(case)return case=='neat-before-reading-shelf-power-channel'end
function F.isCase(case)return case=='neat-before-reading-shelf-channel'or F.powerCase(case)end
function F.object(spec)return require('QueueCraftUIVolume').object(spec)end
function F.snapshot(tv)
 local data=assert(tv:getDeviceData())
 return {powered=data:getIsTurnedOn(),power=data:getPower(),powerable=data:canBePoweredHere(),
  volume=data:getDeviceVolume(),channel=data:getChannel(),micMuted=data:getMicIsMuted(),
  hasMedia=data:hasMedia(),mediaIndex=data:getMediaIndex(),mediaType=data:getMediaType(),playing=data:isPlayingMedia()}
end
function F.prepare(state)
 local tv,generator,tvSquare=require('QueueCraftUIVolume').poweredTVScene(state)
 local data=assert(tv:getDeviceData());data:setMediaType(1);data:setIsBatteryPowered(false);data:setIsPortable(false)
 data:setPower(1);data:setMinChannelRange(88000);data:setMaxChannelRange(108000)
 data:setChannelRaw(90000);data:setDeviceVolumeRaw(.5);data:setMicIsMuted(false);data:setTurnedOnRaw(not F.powerCase(state.case))
 local presets=data:getDevicePresets();presets:clearPresets();presets:addPreset('Initial',90000);presets:addPreset('Final',95000)
 getGameTime():setTimeOfDay(12)
 assert(not data:hasMedia()and not data:isPlayingMedia()and data:canBePoweredHere()and tvSquare:haveElectricity(),
  'craft channel TV requires bare powered scene')
 if isServer()then tv:transmitCompleteItemToClients()end
 state.tv,state.generator=tv,generator
 state.channel={x=tvSquare:getX(),y=tvSquare:getY(),z=tvSquare:getZ(),index=tv:getObjectIndex(),
  initial=90000,target=95000,baseline=F.snapshot(tv)}
end
function F.verify(state)
 local tv=F.object(state.channel)
 if tv~=state.tv then return nil,'craft channel exact authoritative TV identity differs'end
 local value=F.snapshot(tv)
 for key,before in pairs(state.channel.baseline)do
  local expected=key=='channel'and state.channel.target or before
  if key=='powered'and F.powerCase(state.case)then expected=true end
  if value[key]~=expected then
   return nil,'craft channel exact authoritative setting differs: '..key
  end
 end
 return value
end
function F.cleanup(state)
 if not state.channel then return end
 assert(F.verify(state),'craft channel cleanup lost exact TV result')
 for _,value in ipairs({state.tv,state.generator})do
  assert(value:getSquare()and value:getSquare():getObjects():contains(value),'craft channel cleanup fixture missing')
  value:getSquare():transmitRemoveItemFromSquare(value)
 end
end
return F
