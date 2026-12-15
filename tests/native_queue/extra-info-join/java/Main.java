package net.alexredby.extrainfojoinfixture;

import java.util.IdentityHashMap;
import java.util.Map;
import java.nio.file.Files;
import java.nio.file.Path;
import me.zed_0xff.zombie_buddy.Accessor;
import me.zed_0xff.zombie_buddy.Patch;
import zombie.characters.IsoPlayer;
import zombie.characters.Capability;
import zombie.characters.CheatType;
import zombie.characters.Role;
import zombie.ZomboidFileSystem;
import zombie.network.GameClient;
import zombie.network.GameServer;
import zombie.network.IConnection;
import zombie.core.network.ByteBufferReader;
import zombie.core.network.ByteBufferWriter;
import zombie.network.packets.connection.ConnectedPacket;

/** Disposable join fixture. Only Seed mutates, once before the first native join send.
 * All packet advice observes native state without changing packets, validation or dispatch. */
public final class Main {
    private static final Map<IsoPlayer, Boolean> seeded = new IdentityHashMap<>();
    private static long sequence;

    public static void main(String[] args) {
        System.out.println("[EXTRA_INFO_JOIN] PROBE active=true");
    }

    private static boolean owned(IsoPlayer player) {
        return player != null && ("client1".equals(player.getUsername()) || "client2".equals(player.getUsername()));
    }

    private static synchronized void row(String event, IsoPlayer player, short id, String details) {
        System.out.println("[EXTRA_INFO_JOIN] EVENT seq=" + (++sequence) + " event=" + event
            + " id=" + id + " name=" + (player == null ? "unresolved" : player.getUsername()) + " " + details);
    }

    public static void seed(IsoPlayer player) {
        if (!GameServer.server || !owned(player) || seeded.putIfAbsent(player, true) != null) return;
        try {
            if (!Files.readString(Path.of(ZomboidFileSystem.instance.getCacheDir(), "extra-info-join-stand.txt"))
                    .equals("disposable-extra-info-join\n")) throw new IllegalStateException("Not a disposable join stand");
        } catch (java.io.IOException error) { throw new IllegalStateException("Not a disposable join stand", error); }
        // Give each disposable actor only its tested power through a fresh native role.
        // Shared roles, ordinary setters and packet validation remain authoritative.
        if (player.isUnlimitedEndurance() || player.isUnlimitedAmmo()
                || player.isExtraInfoFlagSet(CheatType.GOD_MODE) || player.isExtraInfoFlagSet(CheatType.NO_CLIP))
            throw new IllegalStateException("Expected fresh disposable join flags");
        Role role = fixtureRole(player.getUsername());
        player.setRole(role);
        boolean first = "client1".equals(player.getUsername());
        player.setUnlimitedEndurance(first);
        player.setUnlimitedAmmo(!first);
        // ConnectedPacket serializes getCheats() and getExtraInfoFlags() separately.
        player.setExtraInfoFlag(CheatType.GOD_MODE, first);
        player.setExtraInfoFlag(CheatType.NO_CLIP, !first);
        if (player.getRole() != role || player.isUnlimitedEndurance() != first || player.isUnlimitedAmmo() == first
                || player.isExtraInfoFlagSet(CheatType.GOD_MODE) != first
                || player.isExtraInfoFlagSet(CheatType.NO_CLIP) == first) {
            System.out.println("[QUEUE_TEST] FAIL extra-info-join native authority seed did not apply");
            throw new IllegalStateException("Native authority seed did not apply");
        }
        row("SEEDED", player, player.getOnlineID(), flags(player));
    }

    public static Role fixtureRole(String actor) {
        if (!"client1".equals(actor) && !"client2".equals(actor))
            throw new IllegalArgumentException("Foreign fixture role actor");
        Role role = new Role("queue_join_" + actor);
        role.addCapability("client1".equals(actor)
            ? Capability.ToggleUnlimitedEndurance : Capability.ToggleUnlimitedAmmo);
        return role;
    }

    private static String flags(IsoPlayer player) {
        return "role=" + player.getRole().getName() + " endurance=" + player.isUnlimitedEndurance()
            + " ammo=" + player.isUnlimitedAmmo() + " god=" + player.isExtraInfoFlagSet(CheatType.GOD_MODE)
            + " noclip=" + player.isExtraInfoFlagSet(CheatType.NO_CLIP);
    }

    public static void written(ConnectedPacket packet) {
        if (!GameServer.server) return;
        IsoPlayer player = Accessor.tryGet(packet, "player", (IsoPlayer)null);
        Boolean reply = Accessor.tryGet(packet, "reply", (Boolean)null);
        if (owned(player)) row("WRITTEN", player, player.getOnlineID(), "reply=" + reply + " " + flags(player));
    }

    // A joining client can receive the host once during loading and again in the
    // existing-player loop. The duplicate consumes only its ID and leaves packet.player stale.
    private static final Map<ConnectedPacket, IsoPlayer> replays = new IdentityHashMap<>();

    public static void parsed(ConnectedPacket packet, ByteBufferReader reader, int start) {
        if (!GameClient.client) return;
        if (reader.bb.position() == start + Short.BYTES) {
            short id = reader.bb.getShort(start);
            IsoPlayer known = GameClient.IDToPlayerMap.get(id);
            if (!owned(known) || known.getOnlineID() != id || !known.remote) {
                System.out.println("[QUEUE_TEST] FAIL extra-info-join unknown short ConnectedPacket");
                return;
            }
            replays.put(packet, known);
            return;
        }
        connected(packet, null);
    }

    public static void connected(ConnectedPacket packet, Boolean consistent) {
        if (!GameClient.client) return;
        IsoPlayer replay = replays.remove(packet);
        IsoPlayer player = replay != null ? replay : Accessor.tryGet(packet, "player", (IsoPlayer)null);
        if (!owned(player)) {
            System.out.println("[QUEUE_TEST] FAIL extra-info-join unresolved or foreign ConnectedPacket");
            return;
        }
        String event = replay != null ? "REPLAY" : consistent == null ? "CONNECTED" : "VALIDATED";
        row(event, player, player.getOnlineID(),
            "registered=" + (GameClient.IDToPlayerMap.get(player.getOnlineID()) == player)
            + " remote=" + player.remote + (consistent == null ? "" : " consistent=" + consistent)
            + " " + flags(player));
    }

    @Patch(className="zombie.network.GameServer", methodName="sendPlayerConnected", strictMatch=true, warmUp=true)
    public static class Seed {
        @Patch.OnEnter public static void enter(@Patch.Argument(0) IsoPlayer player,
                @Patch.Argument(1) IConnection connection) { seed(player); }
    }
    @Patch(className="zombie.network.packets.connection.ConnectedPacket", methodName="write", strictMatch=true, warmUp=true)
    public static class Written {
        @Patch.OnExit public static void exit(@Patch.This ConnectedPacket packet,
                @Patch.Argument(0) ByteBufferWriter writer) { written(packet); }
    }
    @Patch(className="zombie.network.packets.connection.ConnectedPacket", methodName="parse", strictMatch=true, warmUp=true)
    public static class Connected {
        @Patch.OnEnter public static void enter(@Patch.Argument(0) ByteBufferReader reader,
                @Patch.Argument(1) IConnection connection, @Patch.Local("joinStart") int start) {
            start = reader.bb.position();
        }
        @Patch.OnExit public static void exit(@Patch.This ConnectedPacket packet,
                @Patch.Argument(0) ByteBufferReader reader, @Patch.Argument(1) IConnection connection,
                @Patch.Local("joinStart") int start) {
            parsed(packet, reader, start);
        }
    }
    @Patch(className="zombie.network.packets.connection.ConnectedPacket", methodName="isConsistent", strictMatch=true, warmUp=true)
    public static class Validated {
        @Patch.OnExit public static void exit(@Patch.This ConnectedPacket packet,
                @Patch.Argument(0) IConnection connection, @Patch.Return boolean result) {
            connected(packet, result);
        }
    }
}
