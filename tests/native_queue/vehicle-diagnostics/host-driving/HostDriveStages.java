package net.alexredby.hostdrivefixture;

import java.io.IOException;
import java.nio.file.Files;
import java.nio.file.Path;
import me.zed_0xff.zombie_buddy.Patch;
import zombie.inventory.ItemContainer;
import zombie.iso.IsoChunk;

/** Bounded, owner-thread evidence for the disposable menu Host drive only. */
public final class HostDriveStages {
    private static final int CAPACITY = 200_000;
    private static final StackWalker WALKER = StackWalker.getInstance();
    private static final String[] NAMES = {"chunk", "fill", "cell", "bake", "translucent", "floor", "fog",
        "logic", "render", "ui_render", "network", "ui_update", "on_tick", "callback"};
    private static volatile Thread owner;
    private static Path file;
    private static long[] start, end;
    private static int[] stage, x, y, level, backlog;
    private static String[] type, caller;
    private static int used, openBake, dropped;
    private static long cleanVisits;

    // Only the outer Lua call from an OnTick dispatch. The total OnTick span
    // includes tiny callbacks too. Record individual calls >=100 us without
    // wrapping/replacing listeners or allocating a row on every invocation.
    private static boolean inTick, inCallback;
    private static long brakingAt, callbacks;
    static void braking() {
        if (Thread.currentThread() == owner && brakingAt == 0) brakingAt = System.nanoTime();
    }
    public static int tickBegin() {
        if (Thread.currentThread() != owner || inTick) return 0;
        int token = enter(12, null, 0);
        inTick = token != 0;
        return token;
    }
    public static void tickEnd(int token) {
        if (token == 0 || Thread.currentThread() != owner) return;
        inTick = false;
        leave(token);
    }
    public static long callbackBegin() {
        if (Thread.currentThread() != owner || !inTick || inCallback) return 0;
        callbacks++;
        inCallback = true;
        return System.nanoTime();
    }
    public static void callbackEnd(long began, Object function) {
        if (began == 0 || Thread.currentThread() != owner) return;
        long ended = System.nanoTime();
        inCallback = false;
        if (ended - began < 100_000L) return;
        int token = enter(13, null, 0);
        if (token == 0) return;
        int i = token - 1;
        start[i] = began;
        end[i] = ended;
        if (function instanceof se.krka.kahlua.vm.LuaClosure closure && closure.prototype != null) {
            var p = closure.prototype;
            type[i] = p.filename == null ? p.file : p.filename;
            caller[i] = p.name;
            level[i] = p.lines != null && p.lines.length != 0 ? p.lines[0] : -1;
        }
    }

    @Patch(className="zombie.gameStates.IngameState", methodName="onTick", strictMatch=true)
    public static class Tick {
        @Patch.OnEnter public static void before(@Patch.Local("token") int token) { token = tickBegin(); }
        @Patch.OnExit(onThrowable=Throwable.class) public static void exit(@Patch.Local("token") int token) { tickEnd(token); }
    }

    @Patch(className="se.krka.kahlua.integration.LuaCaller", methodName="protectedCallVoid", strictMatch=true)
    public static class TickCallback {
        // ZombieBuddy also matches the three-argument scalar overload. Both
        // accept Object here. Binding Object[] prevents class transformation.
        @Patch.OnEnter public static void before(@Patch.Argument(0) se.krka.kahlua.vm.KahluaThread thread,
                @Patch.Argument(1) Object function, @Patch.Argument(2) Object args, @Patch.Local("began") long began) {
            began = callbackBegin();
        }
        @Patch.OnExit(onThrowable=Throwable.class) public static void exit(@Patch.Local("began") long began,
                @Patch.Argument(1) Object function) {
            callbackEnd(began, function);
        }
    }

    static void begin(Path cache, boolean server) {
        if (owner != null) throw new IllegalStateException("Stage capture already active");
        file = cache.resolve(server ? "host-stages-server.csv" : "host-stages-client.csv");
        start = new long[CAPACITY];
        end = new long[CAPACITY];
        stage = new int[CAPACITY];
        x = new int[CAPACITY];
        y = new int[CAPACITY];
        level = new int[CAPACITY];
        backlog = new int[CAPACITY];
        type = new String[CAPACITY];
        caller = new String[CAPACITY];
        used = openBake = dropped = 0;
        cleanVisits = 0;
        inTick = inCallback = false;
        callbacks = brakingAt = 0;
        owner = Thread.currentThread();
    }

    public static int enter(int kind, IsoChunk chunk, int z) {
        if (Thread.currentThread() != owner) return 0;
        if (used == CAPACITY) {
            dropped++;
            return 0;
        }
        int index = used++;
        stage[index] = kind;
        if (chunk != null) {
            x[index] = chunk.wx;
            y[index] = chunk.wy;
            level[index] = z;
            if (kind == 0) backlog[index] = IsoChunk.loadGridSquare.size();
        }
        start[index] = System.nanoTime();
        return index + 1;
    }

    public static void leave(int token) {
        if (token != 0 && Thread.currentThread() == owner) end[token - 1] = System.nanoTime();
    }

    public static void filled(int token, ItemContainer container) {
        if (token == 0 || Thread.currentThread() != owner) return;
        leave(token);
        int index = token - 1;
        type[index] = container == null ? "unknown" : container.getType();
        // Inspect only expensive calls after the timed boundary. The threshold
        // controls observer volume, never which fills contribute to the totals.
        if (end[index] - start[index] >= 1_000_000L) {
            caller[index] = WALKER.walk(stream -> stream
                .dropWhile(frame -> !frame.getMethodName().equals("fillContainer"))
                .skip(1).findFirst().map(f -> f.getClassName() + "." + f.getMethodName())
                .orElse("unknown"));
        }
    }

    public static void beginLevel(IsoChunk chunk, int z, boolean dirty) {
        if (Thread.currentThread() != owner) return;
        if (openBake != 0) dropped++;
        openBake = dirty ? enter(3, chunk, z) : 0;
        if (!dirty) cleanVisits++;
    }

    public static void endLevel(IsoChunk chunk, int z) {
        if (Thread.currentThread() != owner || openBake == 0) return;
        int index = openBake - 1;
        leave(openBake);
        if (x[index] != chunk.wx || y[index] != chunk.wy || level[index] != z) dropped++;
        openBake = 0;
    }

    private static String field(String value) {
        if (value == null) return "";
        return "\"" + value.replace("\"", "\"\"").replace('\n', ' ').replace('\r', ' ') + "\"";
    }

    static void finish() throws IOException {
        if (Thread.currentThread() != owner) throw new IllegalStateException("Unexpected stage owner");
        owner = null;
        System.out.println("[HOST_DRIVE] CALLBACKS observed=" + callbacks);
        int trailing = 0;
        try (var out = Files.newBufferedWriter(file)) {
            out.write("stage,start_ns,end_ns,chunk_x,chunk_y,level,queued,container,caller\n");
            for (int i = 0; i < used; i++) {
                // The final server reply can call finish() from inside the client
                // network update. Never discard an incomplete span from driving.
                if (end[i] == 0 && brakingAt > 0 && start[i] >= brakingAt &&
                        (stage[i] == 7 || stage[i] == 10 || stage[i] == 12)) {
                    trailing++;
                    continue;
                }
                if (end[i] < start[i]) {
                    dropped++;
                    continue;
                }
                out.write(NAMES[stage[i]] + "," + start[i] + "," + end[i] + "," +
                    x[i] + "," + y[i] + "," + level[i] + "," + backlog[i] + "," +
                    field(type[i]) + "," + field(caller[i]) + "\n");
            }
        }
        System.out.println("[HOST_DRIVE] STAGES rows=" + (used - trailing) + " afterBrakingOpen=" + trailing + " cleanVisits=" + cleanVisits + " dropped=" + dropped);
        if (dropped != 0) throw new IllegalStateException("Incomplete Host stage capture");
    }

    @Patch(className="zombie.iso.IsoChunk", methodName="doLoadGridsquare", strictMatch=true)
    public static class Admission {
        @Patch.OnEnter public static void enterChunk(@Patch.This IsoChunk chunk, @Patch.Local("token") int token) {
            token = HostDriveStages.enter(0, chunk, 0);
        }
        @Patch.OnExit(onThrowable=Throwable.class) public static void exit(@Patch.Local("token") int token) {
            leave(token);
        }
    }

    @Patch(className="zombie.inventory.ItemPickerJava", methodName="fillContainer", strictMatch=true)
    public static class Fill {
        @Patch.OnEnter public static void startFill(@Patch.Local("token") int token) {
            token = HostDriveStages.enter(1, null, 0);
        }
        @Patch.OnExit(onThrowable=Throwable.class) public static void exit(@Patch.Local("token") int token,
                @Patch.Argument(0) ItemContainer container) {
            filled(token, container);
        }
    }

    @Patch(className="zombie.iso.fboRenderChunk.FBORenderChunkManager", methodName="beginRenderChunkLevel", strictMatch=true)
    public static class BeginLevel {
        @Patch.OnExit public static void exit(@Patch.Argument(0) IsoChunk chunk, @Patch.Argument(1) int z,
                @Patch.Return boolean dirty) {
            beginLevel(chunk, z, dirty);
        }
    }

    @Patch(className="zombie.iso.fboRenderChunk.FBORenderChunkManager", methodName="endRenderChunkLevel", strictMatch=true)
    public static class EndLevel {
        @Patch.OnEnter public static void before(@Patch.Argument(0) IsoChunk chunk, @Patch.Argument(1) int z) {
            endLevel(chunk, z);
        }
    }

    @Patch(className="zombie.GameWindow", methodName="logic", strictMatch=true)
    public static class Logic {
        @Patch.OnEnter public static void before(@Patch.Local("token") int token) {
            token = HostDriveStages.enter(7, null, 0);
        }
        @Patch.OnExit(onThrowable=Throwable.class) public static void exit(@Patch.Local("token") int token) {
            leave(token);
        }
    }

    @Patch(className="zombie.GameWindow", methodName="renderInternal", strictMatch=true)
    public static class Render {
        @Patch.OnEnter public static void before(@Patch.Local("token") int token) {
            token = HostDriveStages.enter(8, null, 0);
        }
        @Patch.OnExit(onThrowable=Throwable.class) public static void exit(@Patch.Local("token") int token) {
            leave(token);
        }
    }

    @Patch(className="zombie.ui.UIManager", methodName="render", strictMatch=true)
    public static class RenderUI {
        @Patch.OnEnter public static void before(@Patch.Local("token") int token) {
            token = HostDriveStages.enter(9, null, 0);
        }
        @Patch.OnExit(onThrowable=Throwable.class) public static void exit(@Patch.Local("token") int token) {
            leave(token);
        }
    }

    @Patch(className="zombie.network.GameClient", methodName="update", strictMatch=true)
    public static class Network {
        @Patch.OnEnter public static void before(@Patch.Local("token") int token) {
            token = HostDriveStages.enter(10, null, 0);
        }
        @Patch.OnExit(onThrowable=Throwable.class) public static void exit(@Patch.Local("token") int token) {
            leave(token);
        }
    }

    @Patch(className="zombie.ui.UIManager", methodName="update", strictMatch=true)
    public static class UpdateUI {
        @Patch.OnEnter public static void before(@Patch.Local("token") int token) {
            token = HostDriveStages.enter(11, null, 0);
        }
        @Patch.OnExit(onThrowable=Throwable.class) public static void exit(@Patch.Local("token") int token) {
            leave(token);
        }
    }

    @Patch(className="zombie.iso.fboRenderChunk.FBORenderCell", methodName="renderInternal", strictMatch=true)
    public static class Cell {
        @Patch.OnEnter public static void before(@Patch.Local("token") int token) {
            token = HostDriveStages.enter(2, null, 0);
        }
        @Patch.OnExit(onThrowable=Throwable.class) public static void exit(@Patch.Local("token") int token) {
            leave(token);
        }
    }

    @Patch(className="zombie.iso.fboRenderChunk.FBORenderCell", methodName="renderTranslucentObjects", strictMatch=true)
    public static class Translucent {
        @Patch.OnEnter public static void before(@Patch.Local("token") int token) {
            token = HostDriveStages.enter(4, null, 0);
        }
        @Patch.OnExit(onThrowable=Throwable.class) public static void exit(@Patch.Local("token") int token) {
            leave(token);
        }
    }

    @Patch(className="zombie.iso.fboRenderChunk.FBORenderCell", methodName="renderTranslucentFloorObjects", strictMatch=true)
    public static class Floor {
        @Patch.OnEnter public static void before(@Patch.Local("token") int token) {
            token = HostDriveStages.enter(5, null, 0);
        }
        @Patch.OnExit(onThrowable=Throwable.class) public static void exit(@Patch.Local("token") int token) {
            leave(token);
        }
    }

    @Patch(className="zombie.iso.fboRenderChunk.FBORenderCell", methodName="renderFog", strictMatch=true)
    public static class Fog {
        @Patch.OnEnter public static void before(@Patch.Local("token") int token) {
            token = HostDriveStages.enter(6, null, 0);
        }
        @Patch.OnExit(onThrowable=Throwable.class) public static void exit(@Patch.Local("token") int token) {
            leave(token);
        }
    }
}
