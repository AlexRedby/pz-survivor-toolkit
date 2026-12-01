package net.alexredby.extrainfojoinfixture;

import java.util.IdentityHashMap;
import java.util.Map;
import java.nio.file.Files;
import java.nio.file.Path;
import me.zed_0xff.zombie_buddy.Accessor;
import me.zed_0xff.zombie_buddy.Patch;
import zombie.characters.IsoPlayer;
import zombie.characters.Capability;
import zombie.characters.Role;
import zombie.ZomboidFileSystem;
import zombie.network.GameClient;
import zombie.network.GameServer;
import zombie.network.IConnection;
import zombie.core.network.ByteBufferReader;
import zombie.core.raknet.UdpConnection;
import zombie.network.fields.character.OnlinePlayer;
import zombie.network.packets.ExtraInfoPacket;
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
        if (player.isUnlimitedEndurance() || player.isUnlimitedAmmo())
            throw new IllegalStateException("Expected fresh disposable join flags");
        Role role = fixtureRole(player.getUsername());
        player.setRole(role);
        player.setUnlimitedEndurance("client1".equals(player.getUsername()));
        player.setUnlimitedAmmo("client2".equals(player.getUsername()));
        if (player.getRole() != role
                || player.isUnlimitedEndurance() != "client1".equals(player.getUsername())
                || player.isUnlimitedAmmo() != "client2".equals(player.getUsername())) {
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
            + " ammo=" + player.isUnlimitedAmmo();
    }

    public static void connected(ConnectedPacket packet) {
        if (!GameClient.client) return;
        IsoPlayer player = Accessor.tryGet(packet, "player", (IsoPlayer)null);
        if (owned(player)) row("CONNECTED", player, player.getOnlineID(), "registered="
            + (GameClient.IDToPlayerMap.get(player.getOnlineID()) == player) + " " + flags(player));
    }

    public static void extra(ExtraInfoPacket packet, String event, Boolean consistent) {
        if (!GameClient.client) return;
        OnlinePlayer field = Accessor.tryGet(packet, "player", (OnlinePlayer)null);
        if (field == null) throw new IllegalStateException("ExtraInfo player field unavailable");
        IsoPlayer player = field.getPlayer();
        Boolean endurance = Accessor.tryGet(packet, "unlimitedEndurance", (Boolean)null);
        Boolean ammo = Accessor.tryGet(packet, "unlimitedAmmo", (Boolean)null);
        Boolean forced = Accessor.tryGet(packet, "isForced", (Boolean)null);
        Role role = Accessor.tryGet(packet, "role", (Role)null);
        if (endurance == null || ammo == null || forced == null || role == null)
            throw new IllegalStateException("ExtraInfo flags unavailable");
        row(event, player, field.getId(), "resolved=" + (player != null)
            + " forced=" + forced + " role=" + role.getName() + " endurance=" + endurance + " ammo=" + ammo
            + (consistent == null ? "" : " consistent=" + consistent)
            + (player == null ? "" : " actualRole=" + player.getRole().getName()
                + " actualEndurance=" + player.isUnlimitedEndurance() + " actualAmmo=" + player.isUnlimitedAmmo()));
    }

    @Patch(className="zombie.network.GameServer", methodName="sendPlayerConnected", strictMatch=true, warmUp=true)
    public static class Seed {
        @Patch.OnEnter public static void enter(@Patch.Argument(0) IsoPlayer player,
                @Patch.Argument(1) IConnection connection) { seed(player); }
    }
    @Patch(className="zombie.network.packets.connection.ConnectedPacket", methodName="parse", strictMatch=true, warmUp=true)
    public static class Connected {
        @Patch.OnExit public static void exit(@Patch.This ConnectedPacket packet,
                @Patch.Argument(0) ByteBufferReader reader, @Patch.Argument(1) IConnection connection) {
            connected(packet);
        }
    }
    @Patch(className="zombie.network.packets.ExtraInfoPacket", methodName="parse", strictMatch=true, warmUp=true)
    public static class Parsed {
        @Patch.OnExit public static void exit(@Patch.This ExtraInfoPacket packet,
                @Patch.Argument(0) ByteBufferReader reader, @Patch.Argument(1) IConnection connection) {
            extra(packet, "EXTRA_PARSED", null);
        }
    }
    @Patch(className="zombie.network.packets.ExtraInfoPacket", methodName="isConsistent", strictMatch=true, warmUp=true)
    public static class Validated {
        @Patch.OnExit public static void exit(@Patch.This ExtraInfoPacket packet,
                @Patch.Argument(0) IConnection connection, @Patch.Return boolean result) {
            extra(packet, "EXTRA_VALIDATED", result);
        }
    }
    @Patch(className="zombie.network.packets.ExtraInfoPacket", methodName="processClient", strictMatch=true, warmUp=true)
    public static class Applied {
        @Patch.OnExit public static void exit(@Patch.This ExtraInfoPacket packet,
                @Patch.Argument(0) UdpConnection connection) { extra(packet, "EXTRA_APPLIED", null); }
    }
}
