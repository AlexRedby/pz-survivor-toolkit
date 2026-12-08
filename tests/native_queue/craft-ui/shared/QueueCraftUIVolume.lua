-- Disposable powered TV for crossing a pending native SetVolume operation.
local F={}
function F.isTailCase(case)return case=='neat-move-active-return-tail'end
function F.isCase(case)return case=='neat-before-reading-shelf-volume'or F.isTailCase(case)end
function F.object(spec)
 local square=getCell():getGridSquare(spec.x,spec.y,spec.z)
 if square then for i=0,square:getObjects():size()-1 do local value=square:getObjects():get(i)
  if value:getObjectIndex()==spec.index and instanceof(value,'IsoTelevision')then return value end
 end end
end
function F.poweredTVScene(state)
 local square=assert(state.player:getSquare());local x,y,z=square:getX(),square:getY(),square:getZ()
 local tvSquare=assert(getCell():getGridSquare(x-1,y,z))
 local generator=IsoGenerator.new(assert(instanceItem('Base.Generator')),getCell(),assert(getCell():getGridSquare(x,y+1,z)))
 generator:setCondition(100);generator:setFuel(10);generator:setActivated(true)
 local tv=IsoTelevision.new(getCell(),tvSquare,assert(getSprite('appliances_television_01_4')));tvSquare:AddSpecialObject(tv)
 return tv,generator,tvSquare
end
function F.prepare(state)
 local tv,generator,tvSquare=F.poweredTVScene(state)
 local data=assert(tv:getDeviceData());data:setIsBatteryPowered(false);data:setIsPortable(false);data:setPower(1)
 data:setTurnedOnRaw(true);data:setDeviceVolumeRaw(.5);getGameTime():setTimeOfDay(12)
 assert(data:canBePoweredHere()and tvSquare:haveElectricity(),'craft volume TV power absent')
 if isServer()then tv:transmitCompleteItemToClients()end
 state.tv,state.generator=tv,generator
 state.volume={x=tvSquare:getX(),y=tvSquare:getY(),z=tvSquare:getZ(),index=tv:getObjectIndex(),initial=.5,target=.25}
end
function F.verify(state)
 local tv=F.object(state.volume)
 if tv~=state.tv or not tv:getDeviceData():getIsTurnedOn()or tv:getDeviceData():getDeviceVolume()~=state.volume.target then
  return nil,'craft volume exact authoritative TV effect differs'
 end
 return {volume=tv:getDeviceData():getDeviceVolume(),powered=tv:getDeviceData():getIsTurnedOn()}
end
function F.cleanup(state)
 if not state.volume then return end
 assert(F.verify(state),'craft volume cleanup lost exact TV result')
 for _,value in ipairs({state.tv,state.generator})do
  assert(value:getSquare()and value:getSquare():getObjects():contains(value),'craft volume cleanup fixture missing')
  value:getSquare():transmitRemoveItemFromSquare(value)
 end
end
return F
