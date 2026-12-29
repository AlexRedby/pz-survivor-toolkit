package toolkit.warehousewalking;

import java.io.IOException;
import java.net.InetSocketAddress;
import java.nio.ByteBuffer;
import java.nio.file.*;
import java.security.MessageDigest;
import java.util.*;
import java.util.concurrent.TimeUnit;
import se.krka.kahlua.integration.annotations.LuaMethod;
import se.krka.kahlua.vm.*;
import zombie.Lua.LuaManager;
import zombie.ZomboidFileSystem;
import zombie.characters.IsoPlayer;
import zombie.core.network.ByteBufferWriter;
import zombie.core.raknet.UdpConnection;
import zombie.network.*;

/** Private stand's initial-protocol fence. Never changes a PacketType setting. */
public final class OrderedCommands {
    static final String MODULE="WarehouseWalkingTest", MARKER="warehouse-walking-ordered.txt";
    static final String MAGIC="PZWarehouseWalkingProfile/ordered-command-v1";
    static final int PRIORITY=1, RELIABILITY=3, MAX_BYTES=524288;
    static final Map<String,Integer> CLIENT_CHANNELS=Map.of("Prepare",0,"Baseline",0,"Normalized",0);
    static final Map<String,Integer> SERVER_CHANNELS=Map.of("CaptureBaseline",0,"Normalize",0,"Prepared",1,"Abortd",1,"Done",1);
    static final Map<String,String> NATIVE_HASHES=Map.ofEntries(
        Map.entry("zombie/network/GameClient.class","08c052bf05be12d688eab22215ce0d10514296a5e76c0a553e7975f717cd5ec1"),
        Map.entry("zombie/network/GameServer.class","d984675913b7b4e65734f6ff44cbbee9733ec1aa2f8855dc0fdc39eeb8fc9f9c"),
        Map.entry("zombie/network/PacketTypes$PacketType.class","c1de02024a0266cc138d88bf09af11adc441f7f02140200505328272c988551a"),
        Map.entry("zombie/core/raknet/UdpConnection.class","7ba6e858dae572c91d23b1ce9c2825ff8c155e95115650734782771ae756b097"),
        Map.entry("zombie/network/IConnection.class","dbb3bf66fd3c64aa74ba57ec774606bb8101645f9ebdd0adae791d86c97acdd9"),
        Map.entry("zombie/network/PacketsCache.class","e3c50b9d34c6d109d8e7709e775a4e78675edacf35f5e3ec6fdf734ea37c8949"),
        Map.entry("zombie/network/anticheats/Result.class","7ca6f4c12dd74aeecc6f5820ff7e931ecb1c66fb9119b8fb6b4539d2494ad84c"),
        Map.entry("zombie/core/network/ByteBufferWriter.class","b8f4a1aeace9d91b7b252965a52afe6dfaa32bd2569fbd875eaf5aeb89470b6a"),
        Map.entry("zombie/core/network/ByteBufferReader.class","1c2731f2a49b57d2ad895069d499705f8492e3cb6ac275a8f1163b4940e370ff"),
        Map.entry("zombie/network/TableNetworkUtils.class","fcb9a858322f2604ce8717f41043fe428535b72d717386f7b2d9ee399a01283a"),
        Map.entry("zombie/network/packets/SyncClothingPacket.class","3d1b919ba7e7d5043e0f651fc3c6307780c0a2426b6cdeaa8065a4e911bc0500"),
        Map.entry("zombie/network/packets/INetworkPacket.class","af36db0879cbb5baefa20e83e9588ea37ce22398f1da601da565621902935fee"),
        Map.entry("zombie/network/packets/AddInventoryItemToContainerPacket.class","8504c7054d10c39c125bc8318daa13bba7313f8052c6b577a63049b77a5aa105"),
        Map.entry("zombie/network/packets/RemoveInventoryItemFromContainerPacket.class","8ada34b5a01230daedf61bfe5db725e6705acd1ea3d4f325b6d3409d86cd10e7"),
        Map.entry("zombie/network/packets/AddItemToMapPacket.class","5d4063f11363d087813f0a650aca808aa6251433a902c6c0746fd83749868829"),
        Map.entry("zombie/network/packets/ObjectModDataPacket.class","a97a999f4772f9d5bea657bf9683ef07989ee0c5cbb8e3dcaeaebfd4504b7a8c"),
        Map.entry("zombie/network/packets/RemoveItemFromSquarePacket.class","1ed0acef92debd7b150879cfa49ba4f6ddcecd88ceae9ea983b1cd93d99e2b27"));
    private static boolean nativeVerified;
    private OrderedCommands() {}
    static void require(boolean condition,String reason){if(!condition)throw new IllegalStateException("Private ordered warehouse command: "+reason);}
    static String digest(String resource)throws Exception {
        try(var input=OrderedCommands.class.getClassLoader().getResourceAsStream(resource)) {
            require(input!=null,"missing class resource");
            return HexFormat.of().formatHex(MessageDigest.getInstance("SHA-256").digest(input.readAllBytes()));
        }
    }
    static void verifyNative()throws Exception {
        if(nativeVerified)return;
        for(var entry:NATIVE_HASHES.entrySet())require(digest(entry.getKey()).equals(entry.getValue()),"unsupported native bytecode: "+entry.getKey());
        nativeVerified=true;
    }
    static void selection(KahluaTable value) {
        require(value!=null&&"warehouse-walking".equals(value.rawget("suite"))&&"mp".equals(value.rawget("kind"))
            &&"toolkit".equals(value.rawget("mode")),"selection differs");
        Object cases=value.rawget("cases");
        require(cases instanceof KahluaTable rows&&rows.len()==1&&"walk".equals(rows.rawget(1.0)),"case differs");
    }
    static String marker(Path cache,List<String> lines,String ownDigest) {
        require(lines.size()==4&&MAGIC.equals(lines.get(0))&&cache.toString().equals(lines.get(1))
            &&ownDigest.equals(lines.get(3)),"owned cache/class marker differs");
        String role=lines.get(2);require(Set.of("server","client1","client2").contains(role),"marker role differs");return role;
    }
    static String smallFile(Path path)throws IOException {
        require(Files.isRegularFile(path,LinkOption.NOFOLLOW_LINKS)&&Files.size(path)<=2048,"private marker missing/unbounded");
        return Files.readString(path).trim();
    }
    static void ownership(boolean server,String role,String username,boolean context,boolean owned,boolean loopback,boolean coopHost) {
        require(context&&owned&&loopback,"native role/actor/loopback ownership differs");
        require(Set.of("client1","client2").contains(username),"actor role differs");
        // Menu Host deliberately launches its separate coop JVM from client1's
        // private cache. It must prove both native coop and the live selection;
        // merely copying a client marker cannot authorize a server process.
        require(server?("server".equals(role)||coopHost&&"client1".equals(role)):role.equals(username),"cache/actor role differs");
    }
    static boolean coopHost(boolean server,boolean nativeCoop,Object options) {
        return server&&nativeCoop&&options instanceof KahluaTable selected&&Boolean.TRUE.equals(selected.rawget("mp_host"));
    }
    private static UdpConnection gate(boolean server,IsoPlayer player)throws Exception {
        require(LuaManager.thread!=null&&LuaManager.thread.debugOwnerThread==Thread.currentThread(),"Lua owner thread required");
        require(player!=null,"actor missing");
        Object config=LuaManager.env==null?null:LuaManager.env.rawget("QueueTestSelection");
        selection(config instanceof KahluaTable table?table:null);
        Path cache=Path.of(ZomboidFileSystem.instance.getCacheDir()).toRealPath(),lua=cache.resolve("Lua");
        String role=marker(cache,List.of(smallFile(lua.resolve(MARKER)).split("\\R")),digest("toolkit/warehousewalking/OrderedCommands.class"));
        require(role.equals(smallFile(lua.resolve("smoke-user.txt")))&&"toolkit".equals(smallFile(lua.resolve("queue-mode.txt")))
            &&"warehouse-walking".equals(smallFile(lua.resolve("queue-scenario.txt")))&&"mp".equals(smallFile(lua.resolve("queue-health-kind.txt")))
            &&"walk".equals(smallFile(lua.resolve("queue-health-start.txt"))),"private selection markers differ");
        UdpConnection connection=server?GameServer.getConnectionFromPlayer(player):GameClient.connection;
        boolean owned=false;
        int playerIndex=player.getIndex();
        if(server&&GameServer.IDToPlayerMap.get(player.getOnlineID())==player&&connection!=null) {
            for(int index=0;index<4;index++)if(connection.getPlayerAt(index)==player)owned=true;
        } else if(!server&&player.isLocalPlayer()&&playerIndex>=0&&playerIndex<IsoPlayer.players.length
            &&IsoPlayer.players[playerIndex]==player&&GameClient.IDToPlayerMap.get(player.getOnlineID())==player)owned=true;
        InetSocketAddress address=connection==null?null:connection.getInetSocketAddress();
        Object options=((KahluaTable)config).rawget("options");
        boolean coopHost=coopHost(server,GameServer.coop,options);
        ownership(server,role,player.getUsername(),server?GameServer.server&&!GameClient.client:GameClient.client&&!GameServer.server,
            owned,address!=null&&address.getAddress()!=null&&address.getAddress().isLoopbackAddress(),coopHost);
        verifyNative();return connection;
    }
    private static boolean token(Object value){return value instanceof String text&&text.length()<128&&text.matches("warehouse-walking:[0-9]+:-?[0-9]+");}
    static void protocol(boolean server,String actorRole,String module,String command,KahluaTable args) {
        require(MODULE.equals(module)&&(server?SERVER_CHANNELS:CLIENT_CHANNELS).containsKey(command),"module/initial command differs");
        require(args!=null,"initial payload missing");
        if(!server) {
            require("walk".equals(args.rawget("case"))&&Double.valueOf(1).equals(args.rawget("index")),"client case/index differs");
            if("Prepare".equals(command))require(args.rawget("token")==null,"Prepare token must be absent");
            else {
                require(token(args.rawget("token"))&&args.rawget("baseline") instanceof KahluaTable,"baseline/token differs");
                if("Normalized".equals(command))require(args.rawget("proof") instanceof KahluaTable proof
                    &&Boolean.TRUE.equals(proof.rawget("rootEmpty"))&&Boolean.TRUE.equals(proof.rawget("equipmentEmpty"))
                    &&Boolean.TRUE.equals(proof.rawget("originalsStashed")),"normalization proof differs");
            }
        } else if(Set.of("CaptureBaseline","Abortd","Done").contains(command))require(token(args.rawget("token")),"capture/cleanup token differs");
        else require(actorRole.equals(args.rawget("role"))&&args.rawget("ids") instanceof KahluaTable ids&&token(ids.rawget("token")),"server role/token differs");
    }
    static void data(KahluaTable table,IdentityHashMap<KahluaTable,Boolean> path,int[] entries,int depth) {
        require(depth<=16&&path.put(table,Boolean.TRUE)==null,"cyclic/deep payload");
        var values=table.iterator();
        while(values.advance()) {
            require(++entries[0]<=65536,"payload entry bound exceeded");
            Object key=values.getKey(),value=values.getValue();
            require((key instanceof String text&&!text.isEmpty()&&text.length()<=256)
                ||key instanceof Double number&&Double.isFinite(number),"unsupported payload key");
            require(TableNetworkUtils.canSave(key,value),"native serializer cannot preserve payload");
            if(value instanceof KahluaTable child)data(child,path,entries,depth+1);
            else require(value instanceof Boolean||value instanceof Double number&&Double.isFinite(number)
                ||value instanceof String text&&text.length()<=16384,"unsupported payload value");
        }
        path.remove(table);
    }
    static ByteBuffer encode(boolean server,int playerNum,String module,String command,KahluaTable args)throws IOException {
        if(args!=null)data(args,new IdentityHashMap<>(),new int[1],0);
        ByteBuffer bytes=ByteBuffer.allocate(MAX_BYTES);var writer=new ByteBufferWriter(bytes);
        PacketTypes.PacketType.ClientCommand.doPacket(writer);
        if(!server){require(playerNum>=-1&&playerNum<4,"native player index differs");writer.putByte((byte)playerNum);}
        writer.putUTF(module);writer.putUTF(command);boolean present=args!=null&&!args.isEmpty();writer.putBoolean(present);
        if(present)TableNetworkUtils.save(args,writer);
        bytes.flip();return bytes;
    }
    static int channel(boolean server,String command) {
        Integer channel=(server?SERVER_CHANNELS:CLIENT_CHANNELS).get(command);
        require(channel!=null,"command channel absent");return channel;
    }
    static void dispatch(IConnection connection,ByteBuffer encoded,int channel) {
        require(channel==0||channel==1,"command channel differs");
        try {
            ByteBufferWriter writer=connection.startPacket();writer.put(encoded);
            // Match PacketType.send's client rate check while the packet lock is held.
            if (GameClient.client) {
                long nowMs = TimeUnit.NANOSECONDS.toMillis(System.nanoTime());
                require(connection.validateRate(PacketTypes.PacketType.ClientCommand, nowMs).isAccepted(),
                        "native client command rate rejected");
            }
            connection.endPacket(PRIORITY,RELIABILITY,(byte)channel);
        } catch(Throwable error) {
            connection.cancelPacket();throw error;
        }
    }
    private static void send(boolean server,IsoPlayer player,String module,String command,KahluaTable args)throws Exception {
        UdpConnection connection=gate(server,player);protocol(server,player.getUsername(),module,command,args);
        // Validate and seal the entire native payload before acquiring the live
        // network buffer. Serialization cannot dispatch a truncated packet.
        ByteBuffer encoded=encode(server,player.getIndex(),module,command,args);dispatch(connection,encoded,channel(server,command));
    }
    @LuaMethod(name="warehouseWalkingOrderedClient",global=true)
    public static boolean client(IsoPlayer player,String module,String command,KahluaTable args)throws Exception{send(false,player,module,command,args);return true;}
    @LuaMethod(name="warehouseWalkingOrderedServer",global=true)
    public static boolean server(IsoPlayer player,String module,String command,KahluaTable args)throws Exception{send(true,player,module,command,args);return true;}
}
