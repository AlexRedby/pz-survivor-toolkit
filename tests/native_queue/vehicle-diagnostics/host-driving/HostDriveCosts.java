package net.alexredby.hostdrivefixture;

import java.io.IOException;
import java.nio.file.Files;
import java.nio.file.Path;
import java.util.Arrays;
import me.zed_0xff.zombie_buddy.Patch;
import zombie.iso.IsoGridSquare;

/** Optional client diagnostics. No wrappers, game RNG or per-cell CPU queries. */
public final class HostDriveCosts {
    private static volatile Thread owner;
    private static HostDriveCosts trace;

    private static final String[] SCOPE = {"other", "collision", "path", "vision"};
    private static final int WIDTH = 9, LIMIT = 4096;
    private final Path file;
    private final long[][] rows = new long[LIMIT][1 + WIDTH * SCOPE.length];
    private final IsoGridSquare[] squares = new IsoGridSquare[8192];
    private final int[] objects = new int[squares.length];
    private final long[] types = new long[squares.length];
    private int seed = 327452, used, load, scope, distinct, active, offset;
    private long[] row;
    private long start;
    private boolean failed;
    private int attempt, check, nearest;

    private HostDriveCosts(Path cache) {
        file = cache.resolve("host-rebuilds.csv");
    }

    static void begin(Path cache) {
        if (!Files.isRegularFile(cache.resolve("host-costs.txt"))) return;
        trace = new HostDriveCosts(cache);
        owner = Thread.currentThread();
    }

    static void openLoad(int token) {
        if (token == 0 || owner != Thread.currentThread()) return;
        var t = trace;
        if (t.load != 0 || t.used == LIMIT) { t.failed = true; return; }
        t.load = token;
        // Keep reference admissions and a counting-only arm to see timer overhead.
        // Selection is independent of the map, game RNG and observed cost.
        t.seed = t.seed * 1664525 + 1013904223;
        var counters = t.rows[t.used++];
        counters[0] = Math.min(t.seed >>> 30, 2);
        t.row = counters[0] == 0 ? null : counters;
    }

    // Called directly from advice woven into zombie.iso.IsoChunk.
    public static void closeLoad(int token) {
        if (token == 0 || owner != Thread.currentThread()) return;
        var t = trace;
        if (t.load != token || t.scope != 0 || t.active != 0) t.failed = true;
        if (t.row != null) Arrays.fill(t.squares, null);
        t.row = null;
        t.load = t.distinct = 0;
    }

    public static void scope(int kind) {
        if (owner != Thread.currentThread()) return;
        var t = trace;
        if (t.row == null) return;
        if ((kind == 0) == (t.scope == 0)) t.failed = true;
        t.scope = kind;
        if (kind != 0) t.row[1 + kind * WIDTH]++;
    }

    public static void enter(IsoGridSquare square) {
        if (owner != Thread.currentThread()) return;
        var t = trace;
        if (t.row == null) return;
        if (t.active != 0 || t.distinct >= t.squares.length - 1) { t.failed = true; return; }
        // Identity, not coordinate equality. References are cleared at load exit.
        int i = (((square.getX() * 311 + square.getY()) * 41 + square.getZ()) * 0x9E3779B9) >>> 19;
        while (t.squares[i] != null && t.squares[i] != square) i = (i + 1) & (t.squares.length - 1);
        t.active = i + 1;
        int base = 1 + t.scope * WIDTH;
        t.row[base + 1]++;
        boolean repeat = t.squares[i] != null;
        if (repeat) {
            t.row[base + 2]++;
            if (square.propertiesDirty) t.row[base + 3]++;
            if (square.hasTypes != t.types[i] || square.getObjects().size() != t.objects[i]) t.row[base + 4]++;
        } else {
            t.squares[i] = square;
            t.distinct++;
        }
        t.offset = base + (repeat ? 7 : 6);
        if (t.row[0] == 2) {
            long before = System.nanoTime();
            long now = System.nanoTime();
            t.row[base + 8] += now - before;
            t.start = now;
        }
    }

    public static void exit(IsoGridSquare square) {
        if (owner != Thread.currentThread()) return;
        var t = trace;
        if (t.row == null) return;
        long end = t.row[0] == 2 ? System.nanoTime() : 0;
        int i = t.active - 1;
        if (i < 0 || t.squares[i] != square) { t.failed = true; return; }
        if (end != 0) t.row[t.offset] += end - t.start;
        if (square.propertiesDirty) t.row[1 + t.scope * WIDTH + 5]++;
        t.types[i] = square.hasTypes;
        t.objects[i] = square.getObjects().size();
        t.active = 0;
    }

    @Patch(className="zombie.iso.IsoGridSquare", methodName="RecalcProperties", strictMatch=true)
    public static class Properties {
        @Patch.OnEnter public static void enter(@Patch.This IsoGridSquare square) { HostDriveCosts.enter(square); }
        @Patch.OnExit(onThrowable=Throwable.class) public static void exit(@Patch.This IsoGridSquare square) {
            HostDriveCosts.exit(square);
        }
    }

    @Patch(className="zombie.iso.IsoGridSquare", methodName="ReCalculateCollide", strictMatch=true)
    public static class Collide {
        @Patch.OnEnter public static void enter(@Patch.Argument(0) IsoGridSquare other,
                @Patch.Argument(1) IsoGridSquare.GetSquare get) { HostDriveCosts.scope(1); }
        @Patch.OnExit(onThrowable=Throwable.class) public static void exit() { HostDriveCosts.scope(0); }
    }

    @Patch(className="zombie.iso.IsoGridSquare", methodName="ReCalculatePathFind", strictMatch=true)
    public static class PathFind {
        @Patch.OnEnter public static void enter(@Patch.Argument(0) IsoGridSquare other,
                @Patch.Argument(1) IsoGridSquare.GetSquare get) { HostDriveCosts.scope(2); }
        @Patch.OnExit(onThrowable=Throwable.class) public static void exit() { HostDriveCosts.scope(0); }
    }

    @Patch(className="zombie.iso.IsoGridSquare", methodName="ReCalculateVisionBlocked", strictMatch=true)
    public static class VisionBlocked {
        @Patch.OnEnter public static void enter(@Patch.Argument(0) IsoGridSquare other,
                @Patch.Argument(1) IsoGridSquare.GetSquare get) { HostDriveCosts.scope(3); }
        @Patch.OnExit(onThrowable=Throwable.class) public static void exit() { HostDriveCosts.scope(0); }
    }

    public static int beginKey(int kind) {
        if (owner != Thread.currentThread() || !HostDriveStages.inZombiePacket()) return 0;
        var t = trace;
        if (kind == 40) {
            if (t.attempt != 0) { t.failed = true; return 0; }
            return t.attempt = HostDriveStages.enter(kind, null, 0);
        }
        if (t.attempt == 0) return 0;
        if (kind == 41) {
            if (t.check != 0) { t.failed = true; return 0; }
            return t.check = HostDriveStages.enter(kind, null, 0);
        }
        if (t.check == 0) return 0;
        if (t.nearest != 0) { t.failed = true; return 0; }
        return t.nearest = HostDriveStages.enter(kind, null, 0);
    }

    public static void endKey(int token) {
        if (token == 0) return;
        var t = trace;
        HostDriveStages.finishMeasured(token);
        if (token == t.nearest) t.nearest = 0;
        else if (token == t.check && t.nearest == 0) t.check = 0;
        else if (token == t.attempt && t.check == 0) t.attempt = 0;
        else t.failed = true;
    }

    @Patch(className="zombie.VirtualZombieManager", methodName="trySpawnBuildingKey", strictMatch=true)
    public static class KeyAttempt {
        @Patch.OnEnter public static void enter(@Patch.Argument(0) zombie.characters.IsoZombie actor,
                @Patch.Local("keyToken") int token) { token = HostDriveCosts.beginKey(40); }
        @Patch.OnExit(onThrowable=Throwable.class) public static void exit(@Patch.Local("keyToken") int token) {
            HostDriveCosts.endKey(token);
        }
    }

    @Patch(className="zombie.VirtualZombieManager", methodName="checkAndSpawnZombieForBuildingKey", strictMatch=true)
    public static class KeyEligibility {
        @Patch.OnEnter public static void enter(@Patch.Argument(0) zombie.characters.IsoZombie actor, @Patch.Argument(1) boolean force,
                @Patch.Local("keyToken") int token) { token = HostDriveCosts.beginKey(41); }
        @Patch.OnExit(onThrowable=Throwable.class) public static void exit(@Patch.Local("keyToken") int token) {
            HostDriveCosts.endKey(token);
        }
    }

    @Patch(className="zombie.AmbientStreamManager", methodName="getNearestBuilding", strictMatch=true)
    public static class KeyNearest {
        @Patch.OnEnter public static void enter(@Patch.Argument(0) float x, @Patch.Argument(1) float y,
                @Patch.Local("keyToken") int token) { token = HostDriveCosts.beginKey(42); }
        @Patch.OnExit(onThrowable=Throwable.class) public static void exit(@Patch.Local("keyToken") int token) {
            HostDriveCosts.endKey(token);
        }
    }

    static void finish() throws IOException {
        var t = trace;
        if (t == null) return;
        if (Thread.currentThread() != owner || t.failed || t.load != 0 || t.used == 0
                || t.attempt != 0 || t.check != 0 || t.nearest != 0)
            throw new IllegalStateException("Incomplete Host cost probe");
        owner = null;
        trace = null;
        try (var out = Files.newBufferedWriter(t.file)) {
            out.write("load,mode,scope,edges,calls,repeats,dirty_repeats,changed,dirty_after,first_ns,repeat_ns,clock_ns\n");
            for (int i = 0; i < t.used; i++) {
                long[] row = t.rows[i];
                for (int j = 0; j < SCOPE.length; j++) {
                    out.write(i + "," + row[0] + "," + SCOPE[j]);
                    for (int k = 0; k < WIDTH; k++) out.write("," + row[1 + j * WIDTH + k]);
                    out.newLine();
                }
            }
        }
        System.out.println("[HOST_DRIVE] COSTS loads=" + t.used);
    }
}
