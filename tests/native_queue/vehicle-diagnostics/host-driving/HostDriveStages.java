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
    private static final String[] NAMES = {"chunk", "fill", "cell", "bake", "translucent", "floor", "fog"};
    private static volatile Thread owner;
    private static Path file;
    private static long[] start, end;
    private static int[] stage, x, y, level, backlog;
    private static String[] type, caller;
    private static int used, openBake, dropped;
    private static long cleanVisits;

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
        try (var out = Files.newBufferedWriter(file)) {
            out.write("stage,start_ns,end_ns,chunk_x,chunk_y,level,queued,container,caller\n");
            for (int i = 0; i < used; i++) {
                if (end[i] < start[i]) {
                    dropped++;
                    continue;
                }
                out.write(NAMES[stage[i]] + "," + start[i] + "," + end[i] + "," +
                    x[i] + "," + y[i] + "," + level[i] + "," + backlog[i] + "," +
                    field(type[i]) + "," + field(caller[i]) + "\n");
            }
        }
        System.out.println("[HOST_DRIVE] STAGES rows=" + used + " cleanVisits=" + cleanVisits + " dropped=" + dropped);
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
