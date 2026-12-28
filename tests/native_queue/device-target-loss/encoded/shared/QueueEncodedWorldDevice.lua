local F={case='tv-post-encode-replace',module='EncodedWorldDeviceTest'}
function F.log(name,value)
 print('[ENCODED_WORLD_DEVICE] '..name..' '..require('QueueHealthEvents').encode(value))
end
function F.square(point)
 local square=getCell():getGridSquare(point.x,point.y,point.z)
 assert(square,'fixture square unloaded')
 return square
end
function F.offset(point,x,y)
 return {x=point.x+x,y=point.y+y,z=point.z}
end
function F.find(where,key)
 local found
 local list=F.square(where):getObjects()
 for i=0,list:size()-1 do
  local object=list:get(i)
  if object:getModData().encodedWorldDevice==key then
   assert(not found,'duplicate fixture world object');found=object
  end
 end
 return found
end
function F.spec(origin,key,index,bookId,bookPages)
 return {origin=origin,target=F.offset(origin,-1,0),control=F.offset(origin,1,0),
  generator=F.offset(origin,0,1),key=key,index=index,bookId=bookId,bookPages=bookPages}
end
function F.closes(value,wanted)
 return type(value)=='number' and math.abs(value-wanted)<.0001
end
F.bookType='Base.BookForaging1'
return F
