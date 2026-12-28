package net.alexredby.queuepeersprobe;

import java.util.ArrayList;
import java.util.IdentityHashMap;
import java.util.List;
import java.util.Set;
import me.zed_0xff.zombie_buddy.Accessor;
import se.krka.kahlua.vm.JavaFunction;
import se.krka.kahlua.vm.KahluaTable;
import zombie.Lua.LuaManager;
import zombie.characters.IsoPlayer;
import zombie.core.Transaction.TransactionState;
import zombie.core.network.ByteBufferWriter;
import zombie.core.raknet.UdpConnection;
import zombie.inventory.InventoryItem;
import zombie.inventory.ItemContainer;
import zombie.network.GameClient;
import zombie.network.GameServer;
import zombie.network.fields.ContainerID;
import zombie.network.packets.ItemTransactionPacket;

/** Read-only timing and serialization samples for the owned singleton book requests. */
public final class ContentionCosts {
    private static final Set<String> CASES = Set.of("disjoint-returns", "shared-capacity", "contested-pickup");
    private static final int MAX_ATTEMPTS = 12;
    private static final int MAX_WRITES = 3;
    private static volatile Window window;
    private static KahluaTable exportedEnvironment;

    private record Spec(IsoPlayer actor, int item, ItemContainer shelf) {
        String direction(ItemContainer source, ItemContainer destination) {
            if (source == shelf && destination == actor.getInventory()) return "pickup";
            if (source == actor.getInventory() && destination == shelf) return "return";
            return null;
        }
    }

    private static final class Window {
        final String scenario, token, role;
        final int index;
        final long origin = System.nanoTime();
        final List<Spec> specs;
        final List<Attempt> attempts = new ArrayList<>();
        final IdentityHashMap<ItemTransactionPacket, Attempt> serverPackets = new IdentityHashMap<>();
        boolean overloaded;
        Window(String scenario, String token, int index, String role, List<Spec> specs) {
            this.scenario = scenario;
            this.token = token;
            this.index = index;
            this.role = role;
            this.specs = specs;
        }
    }

    public static final class Attempt {
        private final Spec spec;
        private final String direction;
        private final List<Encoded> encoded = new ArrayList<>();
        private final long beginOffset;
        private long started, duration;
        private int transaction;
        private boolean completed, failed;
        private Byte requestWritten;
        private Attempt(Spec spec, String direction, long beginOffset) {
            this.spec = spec;
            this.direction = direction;
            this.beginOffset = beginOffset;
        }
    }

    public record Write(Attempt attempt, TransactionState state, int position) {}
    private record Encoded(String state, int payloadBytes, long atOffset) {}

    private ContentionCosts() {}

    public static boolean active() { return window != null; }

    private static <T> T get(Object owner, String field, T fallback) {
        return Accessor.tryGet(owner, field, fallback);
    }

    private static Spec spec(Object actor, Object item, Object shelf) {
        if (!(actor instanceof IsoPlayer player) || !(item instanceof Double id) || id != Math.rint(id)
                || id <= 0 || id > Integer.MAX_VALUE || !(shelf instanceof ItemContainer container)
                || container == player.getInventory()
                || !Set.of("client1", "client2").contains(player.getUsername())) return null;
        return new Spec(player, id.intValue(), container);
    }

    public static synchronized boolean arm(String scenario, String token, int index, Object firstActor,
            Object firstItem, Object firstShelf, Object secondActor, Object secondItem, Object secondShelf) {
        if (window != null || !CASES.contains(scenario) || token == null || !token.matches("[A-Za-z0-9_:-]{1,128}")
                || index < 1 || index > CASES.size()) return false;
        var first = spec(firstActor, firstItem, firstShelf);
        if (first == null) return false;
        if (GameServer.server && !GameClient.client) {
            var second = spec(secondActor, secondItem, secondShelf);
            if (second == null || first.actor().getUsername().equals(second.actor().getUsername())) return false;
            window = new Window(scenario, token, index, "server", List.of(first, second));
        } else if (GameClient.client && !GameServer.server && secondActor == null && first.actor().isLocalPlayer()) {
            window = new Window(scenario, token, index, first.actor().getUsername(), List.of(first));
        } else return false;
        return true;
    }

    private static Attempt identify(Window active, IsoPlayer actor, Integer id,
            ItemContainer source, ItemContainer destination) {
        if (id == null) return null;
        for (var spec : active.specs) {
            if (spec.actor() != actor || spec.item() != id) continue;
            String direction = spec.direction(source, destination);
            if (direction == null) {
                active.overloaded = true;
                return null;
            }
            if (active.attempts.size() >= MAX_ATTEMPTS) {
                active.overloaded = true;
                return null;
            }
            var attempt = new Attempt(spec, direction, System.nanoTime() - active.origin);
            active.attempts.add(attempt);
            return attempt;
        }
        return null;
    }

    public static synchronized Attempt beginClient(IsoPlayer actor, List<InventoryItem> items,
            ItemContainer source, ItemContainer destination) {
        var active = window;
        if (active == null || !GameClient.client || GameServer.server || items == null) return null;
        if (items.size() != 1) {
            for (var spec : active.specs) if (spec.actor() == actor && items.stream().anyMatch(
                    item -> item != null && item.getID() == spec.item())) active.overloaded = true;
            return null;
        }
        var item = items.getFirst();
        return identify(active, actor, item == null ? null : item.getID(), source, destination);
    }

    public static synchronized Attempt beginServer(ItemTransactionPacket packet, UdpConnection connection) {
        var active = window;
        if (active == null || !GameServer.server || GameClient.client || packet == null
                || get(packet, "state", (TransactionState) null) != TransactionState.Request) return null;
        IsoPlayer actor = Main.owner(packet);
        if (actor == null || connection == null || GameServer.getConnectionFromPlayer(actor) != connection) return null;
        List<?> entries = get(packet, "entries", (List<?>) null);
        if (entries == null || entries.size() != 1) {
            if (entries != null) for (var spec : active.specs) if (spec.actor() == actor && entries.stream().anyMatch(
                    entry -> Integer.valueOf(spec.item()).equals(get(entry, "itemId", (Integer) null)))) active.overloaded = true;
            return null;
        }
        var entry = entries.getFirst();
        ContainerID source = get(entry, "sourceId", (ContainerID) null), destination = get(entry, "destinationId", (ContainerID) null);
        var selected = identify(active, actor, get(entry, "itemId", (Integer) null),
                source == null ? null : source.getContainer(), destination == null ? null : destination.getContainer());
        if (selected == null) return null;
        Byte id = get(packet, "id", (Byte) null);
        if (id == null || id == 0 || active.serverPackets.putIfAbsent(packet, selected) != null) {
            active.overloaded = true;
            return null;
        }
        selected.transaction = id;
        start(selected);
        return selected;
    }

    public static void start(Attempt attempt) {
        if (attempt != null) attempt.started = System.nanoTime();
    }

    public static synchronized void finishClient(Attempt attempt, byte id, Throwable error) {
        if (attempt != null) {
            attempt.duration = System.nanoTime() - attempt.started;
            attempt.transaction = id;
            attempt.failed = error != null || attempt.requestWritten != null && attempt.requestWritten != id;
            attempt.completed = true;
        }
    }

    public static synchronized void finishServer(Attempt attempt, Throwable error) {
        if (attempt != null) {
            attempt.duration = System.nanoTime() - attempt.started;
            attempt.failed = error != null;
            attempt.completed = true;
        }
    }

    public static synchronized Write beginWrite(ItemTransactionPacket packet, ByteBufferWriter writer, Attempt client) {
        var active = window;
        if (active == null || packet == null || writer == null) return null;
        var selected = GameServer.server ? active.serverPackets.get(packet) : client;
        if (selected == null) return null;
        var state = get(packet, "state", (TransactionState) null);
        if (!GameServer.server) {
            List<?> entries = get(packet, "entries", (List<?>) null);
            Byte id = get(packet, "id", (Byte) null);
            if (state != TransactionState.Request || Main.owner(packet) != selected.spec.actor() || entries == null
                    || entries.size() != 1 || !Integer.valueOf(selected.spec.item()).equals(
                        get(entries.getFirst(), "itemId", (Integer) null)) || id == null || id == 0 || selected.requestWritten != null) {
                active.overloaded = true;
                return null;
            }
            selected.requestWritten = id;
        }
        return new Write(selected, state, writer.position());
    }

    public static synchronized void finishWrite(Write write, ByteBufferWriter writer, Throwable error) {
        var active = window;
        if (write == null || active == null || !active.attempts.contains(write.attempt())) return;
        int bytes = writer.position() - write.position();
        if (error != null || write.state() == null || bytes <= 0 || write.attempt().encoded.size() >= MAX_WRITES) {
            active.overloaded = true;
            return;
        }
        write.attempt().encoded.add(new Encoded(write.state().name(), bytes, System.nanoTime() - active.origin));
    }

    private static KahluaTable table() { return LuaManager.platform.newTable(); }

    public static synchronized KahluaTable take(String token) {
        var active = window;
        if (active == null || !active.token.equals(token)) return null;
        window = null;
        var result = table();
        result.rawset("case", active.scenario);
        result.rawset("token", active.token);
        result.rawset("index", (double) active.index);
        result.rawset("role", active.role);
        result.rawset("sourceExact", true);
        result.rawset("overloaded", active.overloaded);
        var attempts = table();
        result.rawset("attempts", attempts);
        for (var sample : active.attempts) {
            var row = table();
            attempts.rawset(attempts.len() + 1, row);
            row.rawset("actor", sample.spec.actor().getUsername());
            row.rawset("onlineId", (double) sample.spec.actor().getOnlineID());
            row.rawset("item", (double) sample.spec.item());
            row.rawset("direction", sample.direction);
            row.rawset("transaction", (double) sample.transaction);
            row.rawset("beginOffsetNs", (double) sample.beginOffset);
            row.rawset("durationNs", (double) sample.duration);
            row.rawset("completed", sample.completed);
            row.rawset("failed", sample.failed);
            var packets = table();
            row.rawset("encoded", packets);
            for (var encoded : sample.encoded) {
                var receipt = table();
                packets.rawset(packets.len() + 1, receipt);
                receipt.rawset("state", encoded.state());
                receipt.rawset("payloadBytes", (double) encoded.payloadBytes());
                receipt.rawset("atOffsetNs", (double) encoded.atOffset());
            }
        }
        return result;
    }

    public static synchronized void bindings(boolean sourceExact) {
        var environment = LuaManager.env;
        if (!sourceExact || environment == null || environment == exportedEnvironment) return;
        environment.rawset("queuePeersContentionArm", (JavaFunction) (frame, count) -> frame.push(
                (count == 6 || count == 9) && frame.get(0) instanceof String scenario
                && frame.get(1) instanceof String token && frame.get(2) instanceof Double index && index == Math.rint(index)
                && index >= 1 && index <= CASES.size()
                && arm(scenario, token, index.intValue(), frame.get(3), frame.get(4), frame.get(5),
                        count == 9 ? frame.get(6) : null, count == 9 ? frame.get(7) : null, count == 9 ? frame.get(8) : null)));
        environment.rawset("queuePeersContentionTake", (JavaFunction) (frame, count) -> frame.push(
                count == 1 && frame.get(0) instanceof String token ? take(token) : null));
        exportedEnvironment = environment;
    }
}
