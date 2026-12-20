package net.alexredby.hostdrivefixture;

import java.io.IOException;
import java.nio.file.Files;
import java.nio.file.Path;
import me.zed_0xff.zombie_buddy.Patch;
import se.krka.kahlua.vm.LuaClosure;
import zombie.iso.IsoGridSquare;

/** Client-only LoadGridsquare measurements within a native chunk admission.
 * Keep event envelopes for both sampled and uninstrumented callback lists.
 * No per-listener CPU reads, Lua wrappers, per-object lookups or game RNG. */
public final class HostDriveGrid {
    private static volatile Thread owner;
    private static Path file;
    private static final int CAP = 250000, WIDTH = 12;
    private static long[] start, wall, callbackTime;
    private static int[] x, y, z, objects, mask;
    private static LuaClosure[] listeners;
    private static long began;
    private static int next, current, running, errors, count, random;
    private static boolean admission;

    static void start(Path cache) {
        file = cache.resolve("grid.csv");
        HostDriveCosts.begin(cache);
        start = new long[CAP];
        wall = new long[CAP];
        callbackTime = new long[CAP * WIDTH];
        x = new int[CAP];
        y = new int[CAP];
        z = new int[CAP];
        objects = new int[CAP];
        mask = new int[CAP];
        listeners = new LuaClosure[WIDTH];
        random = 1871549;
        next = current = running = errors = count = 0;
        admission = false;
        owner = Thread.currentThread();
    }

    public static void admission(boolean active) {
        if (Thread.currentThread() != owner) return;
        if (active == admission || current != 0) errors++;
        admission = active;
    }

    public static int square(Object[] args) {
        if (!admission || Thread.currentThread() != owner) return 0;
        if (current != 0 || next == CAP || args == null || args.length == 0
                || !(args[0] instanceof IsoGridSquare sq)) {
            errors++;
            return 0;
        }
        int i = next++;
        x[i] = sq.getX();
        y[i] = sq.getY();
        z[i] = sq.getZ();
        objects[i] = sq.getObjects().size();
        random = 1664525 * random + 1013904223;
        mask[i] = random < 0 ? -1 : 0;
        current = i + 1;
        start[i] = System.nanoTime();
        return current;
    }

    public static void closeSquare(int token) {
        wall[token - 1] = System.nanoTime() - start[token - 1];
        if (token != current || running != 0) errors++;
        current = 0;
    }

    public static int beginCallback(Object fn) {
        if (current == 0 || running != 0 || Thread.currentThread() != owner || mask[current - 1] < 0) return 0;
        if (!(fn instanceof LuaClosure closure)) { errors++; return 0; }
        int id = 0;
        while (id < count && listeners[id] != closure) id++;
        if (id == WIDTH) { errors++; return 0; }
        if (id == count) listeners[count++] = closure;
        mask[current - 1] |= 1 << id;
        running = id + 1;
        began = System.nanoTime();
        return running;
    }

    public static void endCallback(int token) {
        long elapsed = System.nanoTime() - began;
        if (token != running || current == 0) errors++;
        else callbackTime[(current - 1) * WIDTH + token - 1] += elapsed;
        running = 0;
    }

    public static int mainLoad() {
        if (!admission || Thread.currentThread() != owner) return 0;
        int token = HostDriveStages.enter(38, null, 0);
        HostDriveCosts.openLoad(token);
        return token;
    }

    @Patch(className="zombie.iso.IsoChunk", methodName="loadInMainThread", strictMatch=true)
    public static class MainLoad {
        @Patch.OnEnter public static void enter(@Patch.Local("gridLoad") int token) {
            token = HostDriveGrid.mainLoad();
        }
        @Patch.OnExit(onThrowable=Throwable.class) public static void exit(@Patch.Local("gridLoad") int token) {
            HostDriveStages.finishMeasured(token);
            HostDriveCosts.closeLoad(token);
        }
    }

    static void finish() throws IOException {
        if (owner == null) return;
        if (Thread.currentThread() != owner || errors != 0 || current != 0 || running != 0 || admission
                || next == 0 || count == 0) throw new IllegalStateException("Incomplete Host grid probe " + errors);
        HostDriveCosts.finish();
        owner = null;
        try (var out = Files.newBufferedWriter(file)) {
            out.write("start_ns,wall_ns,x,y,z,objects,mask");
            for (int j = 0; j < count; ++j) {
                var p = listeners[j].prototype;
                var origin = p.origin;
                String name = origin.filename() == null ? origin.file() : origin.filename();
                name = name.replace('\\', '/');
                int line = p.lines != null && p.lines.length != 0 ? p.lines[0] : -1;
                out.write("," + j + "_" + name.substring(name.lastIndexOf('/') + 1).replaceAll("[^A-Za-z0-9._-]", "_") + "_" + line);
            }
            out.newLine();
            for (int i = 0; i < next; ++i) {
                out.write(start[i]+","+wall[i]+","+x[i]+","+y[i]+","+z[i]+","+objects[i]+","+mask[i]);
                for (int j = 0; j < count; ++j) out.write("," + callbackTime[i * WIDTH + j]);
                out.newLine();
            }
        }
        listeners = null;
        System.out.println("[HOST_DRIVE] GRID squares=" + next + " listeners=" + count);
    }
}
