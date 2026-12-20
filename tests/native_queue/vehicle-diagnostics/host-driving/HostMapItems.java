package net.alexredby.hostdrivefixture;

import java.io.IOException;
import java.lang.reflect.Field;
import java.nio.file.Files;
import java.nio.file.Path;
import me.zed_0xff.zombie_buddy.Patch;
import zombie.iso.IsoGridSquare;
import zombie.iso.IsoObject;
import zombie.iso.objects.IsoWorldInventoryObject;
import zombie.network.packets.AddItemToMapPacket;

/** One disposable Host capture. Never retain packets, items or squares. */
public final class HostMapItems {
    private static volatile Thread owner;
    private static HostMapItems trace;
    private final Path file;
    private final boolean server;
    private final Field object;
    private static final int CAP = 32768;
    private final long[] start = new long[CAP], end = new long[CAP], cpu = new long[CAP];
    private final int[] x = new int[CAP], y = new int[CAP], z = new int[CAP], id = new int[CAP], parent = new int[CAP];
    private final String[] stage = new String[CAP], kind = new String[CAP], type = new String[CAP];
    private int used, current, neighbour, trash, houses, errors;
    private volatile boolean foreign;

    private HostMapItems(Path cache, boolean server) {
        this.server = server;
        file = cache.resolve("host-map-" + (server ? "server" : "client") + ".tsv");
        try {
            object = AddItemToMapPacket.class.getDeclaredField("obj");
            object.setAccessible(true);
        } catch (ReflectiveOperationException e) {
            throw new IllegalStateException("Unsupported map item packet", e);
        }
    }

    static void begin(Path cache, boolean server) {
        if (!Files.isRegularFile(cache.resolve("host-map-items.txt"))) return;
        trace = new HostMapItems(cache, server);
        owner = Thread.currentThread();
    }

    private int open(String label, int container) {
        if (used == CAP) { errors++; return 0; }
        int i = used++;
        stage[i] = label;
        parent[i] = container;
        start[i] = System.nanoTime();
        cpu[i] = Main.cpu();
        return i + 1;
    }

    private void close(int token, Throwable failure) {
        int i = token - 1;
        long now = Main.cpu();
        end[i] = System.nanoTime();
        if (failure != null || cpu[i] < 0 || now < cpu[i]) errors++;
        cpu[i] = now - cpu[i];
    }

    private void coords(int i, IsoGridSquare square) {
        if (square == null) return;
        x[i] = square.getX();
        y[i] = square.getY();
        z[i] = square.getZ();
    }

    public static int packet(String label, boolean writing) {
        Thread thread = owner;
        if (thread == null) return 0;
        var t = trace;
        if (t == null || writing != t.server) return 0;
        if (thread != Thread.currentThread()) { t.foreign = true; return 0; }
        if (t.current != 0) { t.errors++; return 0; }
        return t.current = t.open(writing && t.trash > 0 ? "trashed" : label, 0);
    }

    public static void done(int token, AddItemToMapPacket packet, Throwable failure) {
        if (token == 0) return;
        var t = trace;
        t.close(token, failure);
        if (t.current != token || t.neighbour != 0) t.errors++;
        t.current = 0;
        if (failure != null) return;
        try {
            IsoObject obj = (IsoObject) t.object.get(packet);
            if (obj == null) { t.errors++; return; }
            int i = token - 1;
            t.kind[i] = obj.getClass().getSimpleName();
            t.coords(i, obj.getSquare());
            if (obj instanceof IsoWorldInventoryObject ground) {
                var item = ground.getItem();
                if (item != null) {
                    t.id[i] = item.getID();
                    t.type[i] = item.getFullType();
                }
            }
        } catch (IllegalAccessException | RuntimeException e) {
            t.errors++;
        }
    }

    public static int square(IsoGridSquare square) {
        if (owner != Thread.currentThread()) return 0;
        var t = trace;
        if (t.server || t.current == 0) return 0;
        if (t.neighbour != 0) { t.errors++; return 0; }
        int token = t.open("neighbour", t.current);
        if (token != 0) t.coords(token - 1, square);
        return t.neighbour = token;
    }

    public static void squareDone(int token, Throwable failure) {
        if (token == 0) return;
        var t = trace;
        t.close(token, failure);
        if (t.neighbour != token) t.errors++;
        t.neighbour = 0;
    }

    public static void building(int change) {
        if (owner == Thread.currentThread() && trace.server) {
            trace.trash += change;
            if (change > 0) trace.houses++;
        }
    }

    static void finish() throws IOException {
        var t = trace;
        if (t == null) return;
        owner = null;
        trace = null;
        if (t.foreign || t.current != 0 || t.neighbour != 0 || t.trash != 0) t.errors++;
        try (var out = Files.newBufferedWriter(t.file)) {
            out.write("stage\tparent\tstart_ns\tend_ns\tcpu_ns\tx\ty\tz\tkind\tid\ttype\n");
            for (int i = 0; i < t.used; i++) {
                out.write(t.stage[i] + "\t" + t.parent[i] + "\t" + t.start[i] + "\t" + t.end[i] + "\t"
                    + t.cpu[i] + "\t" + t.x[i] + "\t" + t.y[i] + "\t" + t.z[i] + "\t"
                    + (t.kind[i] == null ? "" : t.kind[i]) + "\t" + t.id[i] + "\t"
                    + (t.type[i] == null ? "" : t.type[i]) + "\n");
            }
        }
        System.out.println("[HOST_DRIVE] MAP_ITEMS rows=" + t.used + " errors=" + t.errors + " houses=" + t.houses);
    }

    @Patch(className="zombie.randomizedWorld.randomizedBuilding.RBTrashed", methodName="trashHouse", strictMatch=true)
    public static class Trashed {
        @Patch.OnEnter public static void enter(@Patch.Argument(0) zombie.iso.BuildingDef building) {
            HostMapItems.building(1);
        }
        @Patch.OnExit(onThrowable=Throwable.class) public static void leave() { HostMapItems.building(-1); }
    }

    @Patch(className="zombie.iso.IsoGridSquare", methodName="RecalcAllWithNeighbours", strictMatch=true)
    public static class Neighbours {
        @Patch.OnEnter public static void enter(@Patch.This IsoGridSquare square,
                @Patch.Argument(0) boolean force, @Patch.Argument(1) IsoGridSquare.GetSquare lookup,
                @Patch.Local("token") int token) {
            token = HostMapItems.square(square);
        }
        @Patch.OnExit(onThrowable=Throwable.class) public static void leave(@Patch.Local("token") int token,
                @Patch.Thrown Throwable failure) {
            HostMapItems.squareDone(token, failure);
        }
    }

    @Patch(className="zombie.network.packets.AddItemToMapPacket", methodName="write", strictMatch=true)
    public static class Write {
        @Patch.OnEnter public static void enter(@Patch.Argument(0) zombie.core.network.ByteBufferWriter out,
                @Patch.Local("token") int token) {
            token = HostMapItems.packet("write", true);
        }
        @Patch.OnExit(onThrowable=Throwable.class) public static void leave(@Patch.Local("token") int token,
                @Patch.This AddItemToMapPacket packet, @Patch.Thrown Throwable failure) {
            HostMapItems.done(token, packet, failure);
        }
    }

    @Patch(className="zombie.network.packets.AddItemToMapPacket", methodName="parse", strictMatch=true)
    public static class Parse {
        @Patch.OnEnter public static void enter(@Patch.Argument(0) zombie.core.network.ByteBufferReader in,
                @Patch.Argument(1) zombie.network.IConnection connection, @Patch.Local("token") int token) {
            token = HostMapItems.packet("parse", false);
        }
        @Patch.OnExit(onThrowable=Throwable.class) public static void leave(@Patch.Local("token") int token,
                @Patch.This AddItemToMapPacket packet, @Patch.Thrown Throwable failure) {
            HostMapItems.done(token, packet, failure);
        }
    }

    @Patch(className="zombie.network.packets.AddItemToMapPacket", methodName="processClient", strictMatch=true)
    public static class Process {
        @Patch.OnEnter public static void enter(@Patch.Argument(0) zombie.core.raknet.UdpConnection connection,
                @Patch.Local("token") int token) {
            token = HostMapItems.packet("process", false);
        }
        @Patch.OnExit(onThrowable=Throwable.class) public static void leave(@Patch.Local("token") int token,
                @Patch.This AddItemToMapPacket packet, @Patch.Thrown Throwable failure) {
            HostMapItems.done(token, packet, failure);
        }
    }
}
