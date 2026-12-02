import java.lang.reflect.Field;
import java.lang.reflect.Proxy;
import java.util.concurrent.atomic.AtomicInteger;
import java.nio.ByteBuffer;
import java.security.MessageDigest;
import java.util.HexFormat;
import sun.misc.Unsafe;
import zombie.characters.IsoPlayer;
import zombie.characterTextures.BloodBodyPartType;
import zombie.core.network.ByteBufferReader;
import zombie.core.network.ByteBufferWriter;
import zombie.core.skinnedmodel.visual.ItemVisual;
import zombie.core.skinnedmodel.visual.ItemVisuals;
import zombie.network.GameClient;
import zombie.network.GameServer;
import zombie.network.IConnection;
import zombie.network.fields.character.ConnectionPlayer;
import zombie.network.packets.SyncVisualsPacket;

public class NativeChecks {
 // Expose an unknown hash only to the fixture loader; native signed game classes
 // remain loaded from the original signed JAR and are never copied or rewritten.
 public static class Unsupported {
  public static void main(String[] args)throws Exception{
   var urls=new java.net.URL[]{NativeChecks.class.getProtectionDomain().getCodeSource().getLocation(),net.alexredby.visualtrace.Main.class.getProtectionDomain().getCodeSource().getLocation(),IsoPlayer.class.getProtectionDomain().getCodeSource().getLocation()};
   try(var loader=new java.net.URLClassLoader(urls,NativeChecks.class.getClassLoader()){
    @Override public Class<?> loadClass(String name,boolean resolve)throws ClassNotFoundException{
     if(!name.startsWith("java.")&&!name.startsWith("javax.")&&!name.startsWith("jdk.")&&!name.startsWith("sun.")){
      Class<?> c=findLoadedClass(name);
      if(c==null)try{c=findClass(name);}catch(ClassNotFoundException ignored){}
      if(c!=null){if(resolve)resolveClass(c);return c;}
     }
     return super.loadClass(name,resolve);
    }
    @Override public java.io.InputStream getResourceAsStream(String name){
     if(name.equals("zombie/network/fields/character/Player.class"))return new java.io.ByteArrayInputStream(new byte[]{0});
     return super.getResourceAsStream(name);
    }
   }){loader.loadClass("NativeChecks").getMethod("main",String[].class).invoke(null,(Object)new String[]{"unsupported"});}
  }
 }
 public static class Patient extends IsoPlayer {
  ItemVisuals visuals;
  public Patient(){super(null);}
  @Override public boolean isLocalPlayer(){return true;}
  @Override public void getItemVisuals(ItemVisuals out){out.clear();out.addAll(visuals);}
 }
 static final short ID=42;
 static final BloodBodyPartType PART=BloodBodyPartType.FromIndex(0);
 static Field field(Class<?> c,String n)throws Exception{Field f=c.getDeclaredField(n);f.setAccessible(true);return f;}
 static void require(boolean v,String why){if(!v)throw new AssertionError(why);}
 static Patient patient(int n,boolean reverse)throws Exception{
  Field uf=field(Unsafe.class,"theUnsafe");Unsafe u=(Unsafe)uf.get(null);
  Patient p=(Patient)u.allocateInstance(Patient.class);p.onlineId=ID;field(IsoPlayer.class,"playerIndex").setInt(p,2);p.visuals=new ItemVisuals();
  for(int x=0;x<n;x++){int i=reverse?n-1-x:x;ItemVisual v=new ItemVisual();v.setItemType("Base.Trace"+i);v.setBlood(PART,(i+1)/10f);v.setDirt(PART,(i+1)/20f);if(i==0)v.setBasicPatch(PART);p.visuals.add(v);}
  return p;
 }
 static SyncVisualsPacket packet(Patient p)throws Exception{
  SyncVisualsPacket packet=new SyncVisualsPacket();packet.set(p);return packet;
 }
 static byte[] write(Patient p)throws Exception{ByteBuffer b=ByteBuffer.allocate(8192);b.position(5);packet(p).write(new ByteBufferWriter(b));byte[] bytes=new byte[b.position()-5];b.flip();b.position(5);b.get(bytes);return bytes;}
 static ByteBufferReader reader(byte[] wire){ByteBuffer b=ByteBuffer.allocate(wire.length+5);b.position(5);b.put(wire);b.flip();b.position(5);return new ByteBufferReader(b);}
 static void connectionCase(String phase)throws Exception{
  GameServer.server=false;GameClient.client=true;
  Patient source=patient(8,false);byte[] wire=write(source);
  require(ByteBuffer.wrap(wire).getShort()==2,"native client ID was not local slot");
  Patient target=patient(8,false);AtomicInteger lookups=new AtomicInteger();
  IConnection connection=(IConnection)Proxy.newProxyInstance(NativeChecks.class.getClassLoader(),new Class<?>[]{IConnection.class},(p,m,a)->{
   if(m.getName().equals("getPlayerAt")){require((int)a[0]==2,"wrong connection slot");lookups.incrementAndGet();return target;}
   throw new AssertionError("unexpected connection callback: "+m.getName());
  });
  GameServer.server=true;GameClient.client=false;
  ByteBufferReader r=reader(wire);SyncVisualsPacket parsed=new SyncVisualsPacket();parsed.parse(r,connection);
  ConnectionPlayer id=(ConnectionPlayer)field(SyncVisualsPacket.class,"player").get(parsed);
  require(id.getId()==ID&&id.getPlayer()==target,"server did not resolve slot to native online identity");
  require(lookups.get()==1&&parsed.isConsistent(connection)&&!r.bb.hasRemaining(),"trace changed native resolution/cursor");
  System.out.println("CONNECTION_IDENTITY_PASS phase="+phase+" wireId=2 resolvedId="+id.getId());
  GameServer.server=false;GameClient.client=true;
 }
 static String digest(byte[] b)throws Exception{return HexFormat.of().formatHex(MessageDigest.getInstance("SHA-256").digest(b));}
 static void cases(String phase)throws Exception{
  GameServer.server=true;GameClient.client=false;
  Patient source=patient(8,false);byte[] wire=write(source);
  GameServer.server=false;GameClient.client=true;
  require(wire[2]==8,"wrong native count");
  Patient target=patient(7,false);target.visuals.get(0).setBlood(PART,.93f);target.visuals.get(0).setLeatherPatch(PART);
  float oldBlood=target.visuals.get(0).getBlood(PART),oldLeather=target.visuals.get(0).getLeatherPatch(PART),oldBasic=target.visuals.get(0).getBasicPatch(PART);
  GameClient.IDToPlayerMap.put(ID,target);SyncVisualsPacket mismatch=new SyncVisualsPacket();ByteBufferReader r=reader(wire);mismatch.parse(r,null);
  require(!mismatch.isConsistent(null),"native count mismatch accepted");require(r.bb.position()==8,"native mismatch parsed body");
  require(target.visuals.get(0).getBlood(PART)==oldBlood&&target.visuals.get(0).getLeatherPatch(PART)==oldLeather&&target.visuals.get(0).getBasicPatch(PART)==oldBasic,"mismatch mutated blood/patch");
  Patient equal=patient(8,false);for(ItemVisual v:equal.visuals){v.setBlood(PART,0);v.removePatch(PART.index());}
  GameClient.IDToPlayerMap.put(ID,equal);SyncVisualsPacket valid=new SyncVisualsPacket();r=reader(wire);valid.parse(r,null);
  require(valid.isConsistent(null),"equal native count rejected");require(!r.bb.hasRemaining(),"valid payload incomplete");
  for(int i=0;i<8;i++)require(equal.visuals.get(i).getBlood(PART)==source.visuals.get(i).getBlood(PART),"valid blood effect lost "+i);
  require(equal.visuals.get(0).getBasicPatch(PART)==source.visuals.get(0).getBasicPatch(PART),"valid basic patch effect lost");
  Patient swapped=patient(8,true);GameClient.IDToPlayerMap.put(ID,swapped);SyncVisualsPacket positional=new SyncVisualsPacket();r=reader(wire);positional.parse(r,null);
  require(positional.isConsistent(null)&&!r.bb.hasRemaining(),"same count swapped packet rejected");
  require(swapped.visuals.get(0).getItemType().equals("Base.Trace7"),"parser changed identities");
  require(swapped.visuals.get(0).getBlood(PART)==source.visuals.get(0).getBlood(PART),"parser did not demonstrate positional application");
  require(swapped.visuals.get(0).getBasicPatch(PART)>0,"positionally wrong clothing did not receive patch");
  System.out.println("NATIVE_CASES_PASS phase="+phase+" bytes="+wire.length+" count="+wire[2]+" sha256="+digest(wire)+" mismatchConsumed=3 equalConsumed="+wire.length+" swappedIdentity=Base.Trace7<-Base.Trace0");
 }
 public static void main(String[] args)throws Exception{
  zombie.core.random.RandStandard.INSTANCE.init();zombie.core.random.RandLua.INSTANCE.init();
  boolean unsupported=args.length>0&&args[0].equals("unsupported");
  require(net.alexredby.visualtrace.Main.SUPPORTED!=unsupported,"trace hash guard mismatch");
  ByteBuffer probe=ByteBuffer.wrap(new byte[]{9,0,1,0,8,2});probe.position(1);
  String summary=net.alexredby.visualtrace.Main.wire(probe,1,6);
  require(probe.position()==1,"trace moved wire buffer position");
  String incoming=net.alexredby.visualtrace.Main.incoming(new ByteBufferReader(probe));
  require(probe.position()==1&&probe.limit()==6,"trace moved incoming buffer bounds");
  require(incoming.contains("\"wireId\":1")&&incoming.contains("\"count\":0"),"trace decoded wrong header");
  System.out.println("JSON_CHECK {\"quoted\":"+net.alexredby.visualtrace.Main.q("quote\"\\\n\t")+",\"wire\":"+summary+"}");
  cases("original");
  connectionCase("original");
  me.zed_0xff.zombie_buddy.PatchEngine.applyPatches("net.alexredby.visualtrace",NativeChecks.class.getClassLoader());
  cases("woven");
  connectionCase("woven");
  try {
   new SyncVisualsPacket().write(new ByteBufferWriter(ByteBuffer.allocate(16)));
   throw new AssertionError("trace suppressed native write NPE");
  } catch(NullPointerException expected) {
   require(expected.getMessage().contains("getItemVisuals"),"unrelated native exception: "+expected);
  }
  System.out.println("NATIVE_FAILURE_PRESERVED_PASS");
  if(unsupported){
   require(net.alexredby.visualtrace.Main.lines.get()==0,"unsupported trace was enabled");
   // Refusal must happen before even dereferencing advice arguments.
   net.alexredby.visualtrace.Main.VisualWrite.enter(null,0);
   net.alexredby.visualtrace.Main.VisualWrite.exit(null,null,0,null);
   net.alexredby.visualtrace.Main.VisualParse.enter(null,null,0);
   net.alexredby.visualtrace.Main.VisualParse.exit(null,null,0,null);
   net.alexredby.visualtrace.Main.ClothingParse.enter(null,null);
   net.alexredby.visualtrace.Main.ClothingParse.exit(null,null);
   net.alexredby.visualtrace.Main.ClothingProcess.enter(null);
   net.alexredby.visualtrace.Main.ClothingProcess.exit(null,null);
   net.alexredby.visualtrace.Main.BandageAdd.enter(null,null);
   net.alexredby.visualtrace.Main.BandageAdd.exit(null,null,null,null);
   net.alexredby.visualtrace.Main.BandageRemove.enter(null,null);
   net.alexredby.visualtrace.Main.BandageRemove.exit(null,null,null,null);
   System.out.println("UNSUPPORTED_REFUSAL_PASS");
  }
 }
}
