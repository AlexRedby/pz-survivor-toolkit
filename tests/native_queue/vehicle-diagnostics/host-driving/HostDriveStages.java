package net.alexredby.hostdrivefixture;

import java.io.IOException;
import java.nio.file.Files;
import java.nio.file.Path;
import me.zed_0xff.zombie_buddy.Patch;
import zombie.inventory.ItemContainer;
import zombie.iso.IsoCamera;
import zombie.iso.IsoChunk;
import zombie.iso.fboRenderChunk.FBORenderChunk;

/** Bounded, owner-thread evidence for the disposable menu Host drive only. */
public final class HostDriveStages {
    private static boolean detail;
    private static final StackWalker WALKER = StackWalker.getInstance();
    private static final String[] NAMES = {"chunk", "fill", "cell", "bake", "translucent", "floor", "fog",
        "logic", "render", "ui_render", "network", "ui_update", "on_tick", "callback", "ui_lua", "cull_zombies",
        "ui_frame", "grid_stacks", "visibility_checks", "prepare_chunks", "occlusion", "lighting",
        "draw_tiles", "exterior_walls", "cutaways", "ui_require",
        "animal_packet", "animal_init", "animal_load", "state_parse", "node_parse", "find_dirs", "find_files",
        "zombie_packet", "zombie_fresh", "zombie_reuse", "character_callbacks", "zombie_states", "chunk_main_load", "zombie_callbacks",
        "zombie_key_attempt", "zombie_key_check", "zombie_nearest_building"};
    private static volatile Thread owner;
    private static boolean renderProbe;
    private static int uiPhase, uiRandom, uiCall;
    private static String[] widget;
    private static Path file;
    private static long[] start, end, cpuNs, allocated;
    private static final com.sun.management.ThreadMXBean MEMORY =
        java.lang.management.ManagementFactory.getPlatformMXBean(com.sun.management.ThreadMXBean.class);
    private static boolean canMeasureAllocation;
    private static boolean measuringFridge;
    private static long callbackCpu, callbackBytes;
    private static int[] stage, x, y, level, backlog, minLevel, maxLevel;
    private static long[] dirtyMask, probeNs;
    private static String[] type, caller;
    private static int used, openBake, dropped;
    private static long cleanVisits;

    // Only the outer Lua call from an OnTick dispatch. The total OnTick span
    // includes tiny callbacks too. Record calls >=100 us and all TOF_Light ticks without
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
    // Restrict allocation sampling to the selected fridge observer. Reading
    // the management counters for every tiny Lua call would distort OnTick.
    public static long callbackBegin(Object function) {
        if (Thread.currentThread() != owner || !inTick || inCallback) return 0;
        callbacks++;
        inCallback = true;
        measuringFridge = false;
        if (function instanceof se.krka.kahlua.vm.LuaClosure closure && closure.prototype != null) {
            var p = closure.prototype;
            String source = p.origin.filename() == null ? p.origin.file() : p.origin.filename();
            measuringFridge = source != null && source.endsWith("TOF_Light.lua");
        }
        if (measuringFridge) {
            callbackBytes = canMeasureAllocation ? MEMORY.getCurrentThreadAllocatedBytes() : -1;
            callbackCpu = Main.cpu();
        }
        return System.nanoTime();
    }
    public static void callbackEnd(long began, Object function) {
        if (began == 0 || Thread.currentThread() != owner) return;
        long ended = System.nanoTime();
        inCallback = false;
        if (!measuringFridge && ended - began < 100_000L) return;
        long cost = measuringFridge && callbackCpu >= 0 ? Main.cpu() - callbackCpu : -1;
        long bytes = measuringFridge && callbackBytes >= 0 ? MEMORY.getCurrentThreadAllocatedBytes() - callbackBytes : -1;
        int token = enter(13, null, 0);
        if (token == 0) return;
        int i = token - 1;
        cpuNs[i] = cost;
        allocated[i] = bytes;
        start[i] = began;
        end[i] = ended;
        if (function instanceof se.krka.kahlua.vm.LuaClosure closure && closure.prototype != null) {
            var p = closure.prototype;
            type[i] = p.origin.filename() == null ? p.origin.file() : p.origin.filename();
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
                @Patch.Argument(1) Object function, @Patch.Argument(2) Object args,
                @Patch.Local("began") long began, @Patch.Local("zombieBegin") long zombieBegin,
                @Patch.Local("gridListener") int gridListener) {
            gridListener = HostDriveGrid.beginCallback(function);
            if (gridListener != 0) return;
            zombieBegin = HostDriveActors.beginCallback(function);
            if (zombieBegin == 0) began = callbackBegin(function);
        }
        @Patch.OnExit(onThrowable=Throwable.class) public static void exit(@Patch.Local("began") long began,
                @Patch.Local("zombieBegin") long zombieBegin, @Patch.Local("gridListener") int gridListener,
                @Patch.Argument(1) Object function) {
            if (gridListener != 0) HostDriveGrid.endCallback(gridListener);
            else if (zombieBegin != 0) HostDriveActors.endCallback(zombieBegin);
            else callbackEnd(began, function);
        }
    }

    static void begin(Path cache, boolean server) {
        if (owner != null) throw new IllegalStateException("Stage capture already active");
        file = cache.resolve(server ? "host-stages-server.csv" : "host-stages-client.csv");
        detail = !server && Files.isRegularFile(cache.resolve("host-render-detail.txt"));
        int capacity = detail ? 450_000 : 200_000;
        start = new long[capacity];
        end = new long[capacity];
        cpuNs = new long[capacity];
        allocated = new long[capacity];
        minLevel = new int[capacity];
        maxLevel = new int[capacity];
        dirtyMask = new long[capacity];
        probeNs = new long[capacity];
        canMeasureAllocation = MEMORY != null && MEMORY.isThreadAllocatedMemorySupported()
            && MEMORY.isThreadAllocatedMemoryEnabled();
        stage = new int[capacity];
        x = new int[capacity];
        y = new int[capacity];
        level = new int[capacity];
        backlog = new int[capacity];
        type = new String[capacity];
        caller = new String[capacity];
        used = openBake = dropped = 0;
        cleanVisits = 0;
        inTick = inCallback = false;
        callbacks = brakingAt = 0;
        actorClient = !server && Files.isRegularFile(cache.resolve("host-animal-trial.txt"));
        animalDepth = zombiePacket = zombieCreation = 0;
        if (actorClient) HostDriveActors.start(cache);
        HostMapItems.begin(cache, server);
        slotTrial = actorClient ? HostZombieSlots.open(cache) : null;
        if (actorClient && Files.isRegularFile(cache.resolve("host-grid-probe.txt")))
            HostDriveGrid.start(cache);
        owner = Thread.currentThread();
        renderProbe = !server && Files.isRegularFile(cache.resolve("host-render-enabled.txt"));
        widget = renderProbe ? new String[capacity] : null;
        uiRandom = 0x6459a2c3;
        uiPhase = uiCall = 0;
        HostDriveLighting.begin(cache, server);
    }

    public static int enter(int kind, IsoChunk chunk, int z) {
        if (Thread.currentThread() != owner) return 0;
        if (used == start.length) {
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
        // Select entire UI passes with a private PRNG. A fixed stride can
        // alias UIManager's update cadence. Keep the unobserved passes too.
        if (renderProbe && (kind == 9 || kind == 11)) {
            if (uiPhase != 0) dropped++;
            uiRandom = uiRandom * 1664525 + 1013904223;
            // The dashboard alone can open over a thousand nested VM frames.
            int shift = detail && kind == 9 ? 27 : 28;
            uiPhase = (uiRandom >>> shift) == 0 ? index + 1 : -(index + 1);
            caller[index] = uiPhase > 0 ? "sample" : "reference";
        }
        allocated[index] = (kind == 14 || kind == 16 || kind >= ANIMAL_PACKET) && canMeasureAllocation ? MEMORY.getCurrentThreadAllocatedBytes() : -1;
        // Per-closure CPU queries can double sampled UI time. Bound CPU
        // attribution to the outer dispatch, using elapsed and bytes inside it.
        cpuNs[index] = kind <= 5 || kind == 10 || kind == 14 || kind == 15 || kind >= 17 ||
            (renderProbe && (kind == 9 || kind == 11)) ? Main.cpu() : -1;
        start[index] = System.nanoTime();
        return index + 1;
    }

    public static void leave(int token) {
        if (token == 0 || Thread.currentThread() != owner) return;
        int i = token - 1;
        end[i] = System.nanoTime();
        if (cpuNs[i] >= 0) cpuNs[i] = Main.cpu() - cpuNs[i];
        if (renderProbe && (stage[i] == 9 || stage[i] == 11)) {
            if (Math.abs(uiPhase) != token || uiCall != 0) dropped++;
            uiPhase = 0;
        }
    }

    // UIElement invokes prerender, render and update via pcallvoid(thread, fn, self).
    // Only charge the outer dispatch, including any nested Java/Lua work.
    public static int uiBegin(Object function, Object receiver) {
        if (Thread.currentThread() != owner || uiPhase <= 0 || uiCall != 0 ||
                !(function instanceof se.krka.kahlua.vm.LuaClosure closure)) return 0;
        uiCall = enter(14, null, 0);
        if (uiCall != 0 && detail && receiver != null &&
                receiver.getClass() == se.krka.kahlua.j2se.KahluaTableImpl.class) {
            var table = (se.krka.kahlua.vm.KahluaTable)receiver;
            Object label = table.rawget("Type");
            if ("ISInventoryPage".equals(label) || "ISVehicleDashboard".equals(label)) {
                Object character = table.rawget("onCharacter");
                widget[uiCall - 1] = label + (character instanceof Boolean b ? (b ? "/player" : "/loot") : "");
                HostDriveDetail.begin(closure);
            }
        }
        return uiCall;
    }

    static void incomplete() { dropped++; }

    // Observe all UI passes for this specific import, independent of Lua sampling.
    static int optionsLookup(String module) {
        if (Thread.currentThread() != owner || uiPhase == 0 || !"BetterContainers/_Options".equals(module))
            return 0;
        var thread = zombie.Lua.LuaManager.thread;
        var coroutine = thread == null ? null : thread.currentCoroutine;
        int token = enter(25, null, 0);
        if (token != 0 && coroutine != null) {
            for (int j = coroutine.getCallframeTop() - 1; j >= 0; j--) {
                var frame = coroutine.getCallFrame(j);
                if (frame == null || frame.closure == null) continue;
                labelLua(token - 1, frame.closure);
                break;
            }
        }
        return token;
    }

    static int nested(se.krka.kahlua.vm.LuaClosure closure) {
        int token = enter(16, null, 0);
        if (token != 0) {
            labelLua(token - 1, closure);
            widget[token - 1] = widget[uiCall - 1];
        }
        return token;
    }

    private static void labelLua(int i, se.krka.kahlua.vm.LuaClosure closure) {
        var p = closure.prototype;
        type[i] = p.origin.filename() == null ? p.origin.file() : p.origin.filename();
        caller[i] = p.name;
        level[i] = p.lines != null && p.lines.length != 0 ? p.lines[0] : -1;
    }

    public static void finishMeasured(int token) {
        if (token == 0) return;
        leave(token);
        int i = token - 1;
        if (allocated[i] >= 0) allocated[i] = MEMORY.getCurrentThreadAllocatedBytes() - allocated[i];
    }

    public static void uiEnd(int token, Object function, Object receiver) {
        if (token == 0 || Thread.currentThread() != owner) return;
        if (detail) HostDriveDetail.end();
        finishMeasured(token);
        int i = token - 1;
        labelLua(i, (se.krka.kahlua.vm.LuaClosure)function);
        // Never invoke a Lua accessor or use the receiver's text as a label.
        if (widget[i] == null && receiver != null && receiver.getClass() == se.krka.kahlua.j2se.KahluaTableImpl.class &&
                ((se.krka.kahlua.vm.KahluaTable)receiver).rawget("Type") instanceof String label)
            widget[i] = label;
        uiCall = 0;
    }

    @Patch(className="se.krka.kahlua.integration.LuaCaller", methodName="pcallvoid", strictMatch=true)
    public static class UiCallback {
        @Patch.OnEnter public static void before(@Patch.Argument(0) se.krka.kahlua.vm.KahluaThread thread,
                @Patch.Argument(1) Object function, @Patch.Argument(2) Object receiver, @Patch.Local("uiToken") int token) {
            token = uiBegin(function, receiver);
        }
        @Patch.OnExit(onThrowable=Throwable.class) public static void exit(@Patch.Local("uiToken") int token,
                @Patch.Argument(1) Object function, @Patch.Argument(2) Object receiver) {
            uiEnd(token, function, receiver);
        }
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

    public static void beginLevel(IsoChunk chunk, int z, float zoom, boolean dirty) {
        if (Thread.currentThread() != owner) return;
        if (openBake != 0) dropped++;
        openBake = 0;
        if (!dirty) {
            cleanVisits++;
            return;
        }
        // The manager just selected this player's FBO. Two levels
        // can share a mask. Observe it before the top level clears the flags.
        // isDirty reads an existing zoom entry without allocating or clearing it.
        long before = System.nanoTime();
        var levels = chunk.getRenderLevels(IsoCamera.frameState.playerIndex);
        long mask = 0;
        for (long bit = FBORenderChunk.DIRTY_BLOOD; bit <= FBORenderChunk.DIRTY_REDO_CUTAWAYS; bit <<= 1) {
            if (levels.isDirty(z, bit, zoom)) mask |= bit;
        }
        // Retain known bits and tag any unclassified flags with the sign bit.
        if (levels.isDirty(z, ~(2 * FBORenderChunk.DIRTY_REDO_CUTAWAYS - 1), zoom)) mask |= Long.MIN_VALUE;
        int bottom = levels.getMinLevel(z), top = levels.getMaxLevel(z);
        long elapsed = System.nanoTime() - before;
        openBake = enter(3, chunk, z);
        if (openBake == 0) return;
        int i = openBake - 1;
        minLevel[i] = bottom;
        maxLevel[i] = top;
        dirtyMask[i] = mask;
        probeNs[i] = elapsed;
        HostDriveLighting.beginLevel(openBake, chunk, z, zoom, bottom, top, mask);
    }

    public static void endLevel(IsoChunk chunk, int z) {
        if (Thread.currentThread() != owner || openBake == 0) return;
        int index = openBake - 1;
        leave(openBake);
        HostDriveLighting.endLevel(openBake);
        if (x[index] != chunk.wx || y[index] != chunk.wy || level[index] != z) dropped++;
        openBake = 0;
    }

    private static String field(String value) {
        if (value == null) return "";
        return "\"" + value.replace("\"", "\"\"").replace('\n', ' ').replace('\r', ' ') + "\"";
    }

    static void finish() throws IOException {
        if (Thread.currentThread() != owner) throw new IllegalStateException("Unexpected stage owner");
        if (animalDepth != 0 || zombiePacket != 0 || zombieCreation != 0) dropped++;
        owner = null;
        HostDriveLighting.finish();
        HostDriveActors.finish();
        HostDriveGrid.finish();
        HostMapItems.finish();
        if (slotTrial != null) {
            slotTrial.finish();
            slotTrial = null;
        }
        System.out.println("[HOST_DRIVE] CALLBACKS observed=" + callbacks);
        int trailing = 0;
        try (var out = Files.newBufferedWriter(file)) {
            out.write("stage,start_ns,end_ns,chunk_x,chunk_y,level,queued,container,caller,cpu_ns,allocated_bytes,fbo_bottom,fbo_top,dirty_mask,probe_ns" + (renderProbe ? ",widget" : "") + "\n");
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
                    field(type[i]) + "," + field(caller[i]) + "," + cpuNs[i] + "," + allocated[i] + "," +
                    minLevel[i] + "," + maxLevel[i] + "," + dirtyMask[i] + "," + probeNs[i] + (renderProbe ? "," + field(widget[i]) : "") + "\n");
            }
        }
        System.out.println("[HOST_DRIVE] STAGES rows=" + (used - trailing) + " afterBrakingOpen=" + trailing + " cleanVisits=" + cleanVisits + " dropped=" + dropped);
        if (dropped != 0) throw new IllegalStateException("Incomplete Host stage capture");
    }

    @Patch(className="zombie.iso.IsoChunk", methodName="doLoadGridsquare", strictMatch=true)
    public static class Admission {
        @Patch.OnEnter public static void enterChunk(@Patch.This IsoChunk chunk, @Patch.Local("token") int token) {
            token = HostDriveStages.enter(0, chunk, 0);
            if (token != 0) HostDriveGrid.admission(true);
        }
        @Patch.OnExit(onThrowable=Throwable.class) public static void exit(@Patch.Local("token") int token) {
            if (token != 0) HostDriveGrid.admission(false);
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
                @Patch.Argument(2) float zoom, @Patch.Return boolean dirty) {
            beginLevel(chunk, z, zoom, dirty);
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

    @Patch(className="zombie.iso.IsoWorld", methodName="sceneCullZombies", strictMatch=true)
    public static class CullZombies {
        @Patch.OnEnter public static void before(@Patch.Local("token") int token) {
            token = HostDriveStages.enter(15, null, 0);
        }
        @Patch.OnExit(onThrowable=Throwable.class) public static void exit(@Patch.Local("token") int token) {
            leave(token);
        }
    }

    // The strict matcher needs all arguments even if only timings are read.
    @Patch(className="zombie.iso.fboRenderChunk.FBORenderCell", methodName="renderTranslucentObjects", strictMatch=true)
    public static class Translucent {
        @Patch.OnEnter public static void before(@Patch.Argument(0) int player, @Patch.Argument(1) int z,
                @Patch.Argument(2) zombie.core.opengl.Shader shader, @Patch.Argument(3) zombie.core.opengl.Shader other,
                @Patch.Argument(4) long flags, @Patch.Local("token") int token) {
            token = HostDriveStages.enter(4, null, 0);
        }
        @Patch.OnExit(onThrowable=Throwable.class) public static void exit(@Patch.Local("token") int token) {
            leave(token);
        }
    }

    @Patch(className="zombie.iso.fboRenderChunk.FBORenderCell", methodName="renderTranslucentFloorObjects", strictMatch=true)
    public static class Floor {
        @Patch.OnEnter public static void before(@Patch.Argument(0) int player, @Patch.Argument(1) int z,
                @Patch.Argument(2) zombie.core.opengl.Shader shader, @Patch.Argument(3) zombie.core.opengl.Shader other,
                @Patch.Argument(4) long flags, @Patch.Local("token") int token) {
            token = HostDriveStages.enter(5, null, 0);
        }
        @Patch.OnExit(onThrowable=Throwable.class) public static void exit(@Patch.Local("token") int token) {
            leave(token);
        }
    }

    @Patch(className="zombie.iso.fboRenderChunk.FBORenderCell", methodName="renderFog", strictMatch=true)
    public static class Fog {
        @Patch.OnEnter public static void before(@Patch.Argument(0) int level, @Patch.Local("token") int token) {
            token = HostDriveStages.enter(6, null, 0);
        }
        @Patch.OnExit(onThrowable=Throwable.class) public static void exit(@Patch.Local("token") int token) {
            leave(token);
        }
    }

    // Only the packet is a root. Nested work includes unrelated engine helpers
    // such as resolveAllFiles, which must never be measured outside a packet.
    private static final int ANIMAL_PACKET = 26;
    private static volatile boolean actorClient;
    private static int animalDepth;

    public static int animalBegin(int kind, String label, int option) {
        if (Thread.currentThread() != owner || !actorClient) return 0;
        if (animalDepth == 0 && kind != ANIMAL_PACKET) return 0;
        int token = enter(kind, null, 0);
        if (token > 0) {
            type[token - 1] = label;
            level[token - 1] = option;
            backlog[token - 1] = animalDepth++;
        }
        return token;
    }

    public static void finishInit(int token, zombie.characters.animals.IsoAnimal animal) {
        if (token == 0) return;
        animalEnd(token);
        if (animal.adef != null) type[token - 1] = animal.adef.animset;
        x[token - 1] = (int)animal.getX();
        y[token - 1] = (int)animal.getY();
    }

    public static void animalEnd(int token) {
        if (token == 0 || Thread.currentThread() != owner) return;
        finishMeasured(token);
        if (--animalDepth != backlog[token - 1]) dropped++;
    }

    @Patch(className="zombie.network.packets.character.AnimalUpdatePacket", methodName="parse", strictMatch=true)
    public static class AnimalTimingPacket {
        @Patch.OnEnter public static void before(@Patch.Argument(0) zombie.core.network.ByteBufferReader arg0, @Patch.Argument(1) zombie.network.IConnection arg1, @Patch.Local("token") int token) {
            token = HostDriveStages.animalBegin(26, null, 0);
        }
        @Patch.OnExit(onThrowable=Throwable.class) public static void exit(@Patch.Local("token") int token) {
            HostDriveStages.animalEnd(token);
        }
    }

    @Patch(className="zombie.characters.animals.IsoAnimal", methodName="init", strictMatch=true)
    public static class AnimalTimingInit {
        @Patch.OnEnter public static void before(@Patch.Argument(0) zombie.characters.animals.datas.AnimalBreed arg0, @Patch.Local("token") int token) {
            token = HostDriveStages.animalBegin(27, null, 0);
        }
        @Patch.OnExit(onThrowable=Throwable.class) public static void exit(@Patch.This zombie.characters.animals.IsoAnimal animal,
                @Patch.Local("token") int token) {
            HostDriveStages.finishInit(token, animal);
        }
    }

    @Patch(className="zombie.characters.animals.IsoAnimal", methodName="load", strictMatch=true)
    public static class AnimalTimingLoad {
        @Patch.OnEnter public static void before(@Patch.Argument(0) java.nio.ByteBuffer arg0, @Patch.Argument(1) int arg1, @Patch.Argument(2) boolean arg2, @Patch.Local("token") int token) {
            token = HostDriveStages.animalBegin(28, null, 0);
        }
        @Patch.OnExit(onThrowable=Throwable.class) public static void exit(@Patch.Local("token") int token) {
            HostDriveStages.animalEnd(token);
        }
    }

    @Patch(className="zombie.core.skinnedmodel.advancedanimation.AnimState", methodName="Parse", strictMatch=true)
    public static class AnimalTimingState {
        @Patch.OnEnter public static void before(@Patch.Argument(0) String arg0, @Patch.Argument(1) String arg1, @Patch.Local("token") int token) {
            token = HostDriveStages.animalBegin(29, arg0, 0);
        }
        @Patch.OnExit(onThrowable=Throwable.class) public static void exit(@Patch.Local("token") int token) {
            HostDriveStages.animalEnd(token);
        }
    }

    @Patch(className="zombie.core.skinnedmodel.advancedanimation.AnimNode", methodName="Parse", strictMatch=true)
    public static class AnimalTimingNode {
        @Patch.OnEnter public static void before(@Patch.Argument(0) String arg0, @Patch.Local("token") int token) {
            token = HostDriveStages.animalBegin(30, null, 0);
        }
        @Patch.OnExit(onThrowable=Throwable.class) public static void exit(@Patch.Local("token") int token) {
            HostDriveStages.animalEnd(token);
        }
    }

    @Patch(className="zombie.ZomboidFileSystem", methodName="resolveAllDirectories", strictMatch=true)
    public static class AnimalTimingDirectories {
        @Patch.OnEnter public static void before(@Patch.Argument(0) String arg0, @Patch.Argument(1) java.io.FileFilter arg1, @Patch.Argument(2) boolean arg2, @Patch.Local("token") int token) {
            token = HostDriveStages.animalBegin(31, null, arg2 ? 1 : 0);
        }
        @Patch.OnExit(onThrowable=Throwable.class) public static void exit(@Patch.Local("token") int token) {
            HostDriveStages.animalEnd(token);
        }
    }

    @Patch(className="zombie.ZomboidFileSystem", methodName="resolveAllFiles", strictMatch=true)
    public static class AnimalTimingFiles {
        @Patch.OnEnter public static void before(@Patch.Argument(0) String arg0, @Patch.Argument(1) java.io.FileFilter arg1, @Patch.Argument(2) boolean arg2, @Patch.Local("token") int token) {
            token = HostDriveStages.animalBegin(32, null, arg2 ? 1 : 0);
        }
        @Patch.OnExit(onThrowable=Throwable.class) public static void exit(@Patch.Local("token") int token) {
            HostDriveStages.animalEnd(token);
        }
    }

    private static final int ZOMBIE_PACKET = 33, FRESH = 34, REUSE = 35;
    private static int zombiePacket, zombieCreation;
    private static HostZombieSlots slotTrial;

    static boolean inZombiePacket() {
        return zombiePacket != 0 && Thread.currentThread() == owner;
    }

    public static int startZombiePacket() {
        if (Thread.currentThread() != owner || !actorClient) return 0;
        if (zombiePacket != 0) { incomplete(); return 0; }
        return zombiePacket = enter(ZOMBIE_PACKET, null, 0);
    }

    public static void finishZombiePacket(int token) {
        if (token == 0) return;
        finishMeasured(token);
        if (token != zombiePacket || zombieCreation != 0) incomplete();
        zombiePacket = 0;
    }

    // On this build the pool loses exactly one object for reuse. Observe the
    // size on both boundaries. Reject a mismatch rather than guess a label.
    public static int startZombie(zombie.VirtualZombieManager manager) {
        if (Thread.currentThread() != owner || zombiePacket == 0) return 0;
        if (zombieCreation != 0) { incomplete(); return 0; }
        int size = manager.reusableZombiesSize();
        zombieCreation = enter(size == 0 ? FRESH : REUSE, null, 0);
        if (zombieCreation != 0) backlog[zombieCreation - 1] = size;
        return zombieCreation;
    }

    public static void finishZombie(int token, zombie.VirtualZombieManager manager, zombie.characters.IsoZombie result) {
        if (token == 0) return;
        finishMeasured(token);
        int i = token - 1;
        level[i] = manager.reusableZombiesSize();
        boolean valid = token == zombieCreation && result != null
                && level[i] == backlog[i] - (stage[i] == REUSE ? 1 : 0);
        zombieCreation = 0;
        // An empty square list can produce a normal null before registration.
        // Invalidate the capture without masking that return or a constructor failure.
        if (!valid) {
            incomplete();
            slotTrial = null;
        } else if (stage[i] == FRESH && slotTrial != null) {
            slotTrial.complete();
        }
    }

    public static int zombieStep(int kind) {
        return Thread.currentThread() == owner && zombieCreation != 0 ? enter(kind, null, 0) : 0;
    }

    @Patch(className="zombie.popman.NetworkZombieSimulator", methodName="receivePacket", strictMatch=true)
    public static class ZombieTimingPacket {
        @Patch.OnEnter public static void before(@Patch.Argument(0) zombie.core.network.ByteBufferReader data,
                @Patch.Argument(1) zombie.network.IConnection connection, @Patch.Local("token") int token) {
            token = HostDriveStages.startZombiePacket();
        }
        @Patch.OnExit(onThrowable=Throwable.class) public static void exit(@Patch.Local("token") int token) {
            HostDriveStages.finishZombiePacket(token);
        }
    }

    @Patch(className="zombie.VirtualZombieManager", methodName="createZombieOutsideWorld", strictMatch=true)
    public static class ZombieTimingArrival {
        @Patch.OnEnter public static void before(@Patch.This zombie.VirtualZombieManager manager,
                @Patch.Argument(0) zombie.iso.IsoDirections direction, @Patch.Argument(1) boolean flag,
                @Patch.Argument(2) int outfit, @Patch.Local("token") int token) {
            token = HostDriveStages.startZombie(manager);
        }
        @Patch.OnExit(onThrowable=Throwable.class) public static void exit(@Patch.This zombie.VirtualZombieManager manager,
                @Patch.Local("token") int token, @Patch.Return zombie.characters.IsoZombie result) {
            HostDriveStages.finishZombie(token, manager, result);
        }
    }

    public static int startRegistration(zombie.characters.IsoGameCharacter actor, boolean zombie)
            throws IllegalAccessException {
        int token = zombieStep(zombie ? 39 : 36);
        if (token != 0 && slotTrial != null) {
            if (stage[zombieCreation - 1] != FRESH) throw new IllegalStateException("Registration during reuse");
            slotTrial.enter(actor, zombie);
        }
        return token;
    }

    public static void endRegistration(int token, zombie.characters.IsoGameCharacter actor, boolean zombie,
            Throwable failure) throws IllegalAccessException {
        if (token != 0 && slotTrial != null) slotTrial.exit(actor, zombie, failure);
        finishMeasured(token);
    }

    @Patch(className="zombie.characters.IsoGameCharacter", methodName="registerVariableCallbacks", strictMatch=true)
    public static class ZombieTimingCallbacks {
        @Patch.OnEnter public static void before(@Patch.This zombie.characters.IsoGameCharacter actor,
                @Patch.Local("token") int token) throws IllegalAccessException {
            token = HostDriveStages.startRegistration(actor, false);
        }
        @Patch.OnExit(onThrowable=Throwable.class) public static void exit(@Patch.This zombie.characters.IsoGameCharacter actor,
                @Patch.Local("token") int token, @Patch.Thrown Throwable failure) throws IllegalAccessException {
            HostDriveStages.endRegistration(token, actor, false, failure);
        }
    }

    @Patch(className="zombie.characters.IsoZombie", methodName="registerVariableCallbacks", strictMatch=true)
    public static class ZombieTimingBindings {
        @Patch.OnEnter public static void before(@Patch.This zombie.characters.IsoZombie actor,
                @Patch.Local("token") int token) throws IllegalAccessException {
            token = HostDriveStages.startRegistration(actor, true);
        }
        @Patch.OnExit(onThrowable=Throwable.class) public static void exit(@Patch.This zombie.characters.IsoZombie actor,
                @Patch.Local("token") int token, @Patch.Thrown Throwable failure) throws IllegalAccessException {
            HostDriveStages.endRegistration(token, actor, true, failure);
        }
    }

    @Patch(className="zombie.characters.IsoZombie", methodName="initializeStates", strictMatch=true)
    public static class ZombieTimingStates {
        @Patch.OnEnter public static void before(@Patch.Local("token") int token) {
            token = HostDriveStages.zombieStep(37);
        }
        @Patch.OnExit(onThrowable=Throwable.class) public static void exit(@Patch.Local("token") int token) {
            HostDriveStages.finishMeasured(token);
        }
    }
}
